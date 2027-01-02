#!/usr/bin/env bash
# Runs the package tests and fails when a test run ended early.
#
# Each test target runs in a process of its own. A test that stops the main run loop, as pressing
# an AppKit control can, ends that process at once with exit code 0, so `swift test` succeeds with
# tests never run. This also counts the "Test run with ... passed" lines: there must be one for
# every target with a test to run. Arguments, such as --filter, are passed on to `swift test`.
#
# Without arguments all tests run, in several processes at once: most of them need the main thread,
# so within one process they wait for each other. CI runs each half on a machine of its own, with
# GAUGE_TEST_HALF=clipboard or GAUGE_TEST_HALF=others.
set -euo pipefail
cd "$(dirname "$0")/.."

package=Packages/GaugeKit
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# The process `$1` and all that it has started.
family() {
    echo "$1"
    for child in $(pgrep -P "$1"); do family "$child"; done
}

# A part shows its output only once it is over. So one that prints nothing for a while, as a test in it is stuck,
# has the tests that still run listed, and where they are. It isn't stopped.
report_silence() {
    local most="${GAUGE_TEST_SILENCE:-120}" told=" " index pid
    while sleep 2; do
        for index in "${!runs[@]}"; do
            kill -0 "${runs[index]}" 2>/dev/null && [[ "$told" != *" $index "* ]] || continue
            (($(date +%s) - $(stat -f %m "$work/$index") >= most)) || continue
            told+="$index "
            echo "== Part $((index + 1)) has printed nothing for $most seconds. These tests still run:"
            awk '
                / Test [^ ]+\(.*\) started\.$/ { sub(/^.* Test /, ""); sub(/ started\.$/, ""); open[$0]++ }
                / Test [^ ]+\(.*\) (with .* )?(passed|failed) after / {
                    sub(/^.* Test /, ""); sub(/ (with .* )?(passed|failed) after .*$/, ""); open[$0]--
                }
                END { for (name in open) if (open[name] > 0) print "  " name }
            ' "$work/$index"
            for pid in $(family "${runs[index]}"); do
                [[ "$(ps -o comm= -p "$pid")" == *swiftpm-testing* ]] || continue
                sample "$pid" 1 -mayDie -file "$work/sample" >/dev/null 2>&1 || true
                head -n 250 "$work/sample" 2>/dev/null || true
            done
        done
    done
}

if (($# == 0)); then
    half="${GAUGE_TEST_HALF:-all}"
    # Parts that take about as long as each other. The last of each half has whatever the others don't,
    # so that no test is left out.
    clips='^ClipboardFeatureTests\.'
    parts=()
    if [[ "$half" != others ]]; then
        parts+=("--filter ${clips}Clip" "--filter ${clips}(C[^l]|P)" "--filter $clips --skip ${clips}(Clip|C[^l]|P)")
    fi
    if [[ "$half" != clipboard ]]; then
        apart='^(Sound|Switcher|Network|GaugeFeatures)'
        parts+=("--filter $apart" "--skip ${clips} --skip $apart")
    fi
    if [[ "$half" == clipboard ]]; then
        # Its own tests need only a third of the package built.
        swift build --package-path "$package" --product ClipboardFeatureTests
        only=(--test-product ClipboardFeatureTests)
    else
        swift build --package-path "$package" --build-tests
        only=()
    fi
    # What runs in the background doesn't hear of Ctrl-C.
    trap 'trap - INT TERM; kill 0' INT TERM
    # Each start of `swift test` makes the link .build/debug again, and two at once get in each other's way. So
    # the tests are listed once for all parts, and each part starts when the tests of the one before it run.
    swift test list --package-path "$package" --skip-build ${only[@]+"${only[@]}"} >"$work/tests"
    export GAUGE_TEST_LIST="$work/tests"
    runs=()
    for index in "${!parts[@]}"; do
        read -ra part <<<"${parts[index]}"
        "scripts/$(basename "$0")" ${only[@]+"${only[@]}"} --skip-build --ignore-lock "${part[@]}" \
            >"$work/$index" 2>&1 &
        runs+=($!)
        for ((waited = 0; waited < 300; waited++)); do
            if grep -q 'Test run started' "$work/$index" || ! kill -0 "${runs[index]}" 2>/dev/null; then break; fi
            sleep 0.1
        done
    done
    report_silence &
    watcher=$!
    status=0 failed=()
    for index in "${!parts[@]}"; do
        code=0
        wait "${runs[index]}" || code=$?
        echo "== Part $((index + 1)) of ${#parts[@]}: ${parts[index]}"
        cat "$work/$index"
        ((code == 0)) || { status=$code && failed+=("$((index + 1))"); }
    done
    kill "$watcher" 2>/dev/null || true
    if ((status)); then
        echo "error: these parts failed: ${failed[*]}" >&2
        for index in "${failed[@]}"; do grep -E '✘ Test .* recorded an issue|^error: ' "$work/$((index - 1))" >&2 || true; done
    else
        echo "All ${#parts[@]} parts passed."
    fi
    exit "$status"
fi

# The filters and skips say which targets have something to run. The options that say where and how
# to build also go to `swift test list`, so it lists what was run.
filters=() skips=() places=()
previous=""
for argument in "$@"; do
    case "$argument" in
    --filter=*) filters+=("${argument#*=}") ;;
    --skip=*) skips+=("${argument#*=}") ;;
    --ignore-lock | --test-product=* | --scratch-path=* | --build-path=* | --configuration=* | --build-system=*) places+=("$argument") ;;
    *)
        case "$previous" in
        --filter) filters+=("$argument") ;;
        --skip) skips+=("$argument") ;;
        --test-product | --scratch-path | --build-path | --configuration | -c | --build-system) places+=("$previous" "$argument") ;;
        esac
        ;;
    esac
    previous="$argument"
done

# Swift Testing starts all tests of a target at once. With a thousand of them on the few cores of a CI
# machine each waits for all the others, until its time limit has passed. So only as many as there are cores.
export SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH="${SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH:-$(sysctl -n hw.ncpu)}"

status=0
swift test --package-path "$package" "$@" 2>&1 | tee "$work/log" || status=$?

fail() {
    echo "error: $1" >&2
    exit $((status == 0 ? 1 : status))
}

# Every test by name, as "Target.Suite/test()".
if [[ -n "${GAUGE_TEST_LIST:-}" ]]; then
    cp "$GAUGE_TEST_LIST" "$work/list"
else
    swift test list --package-path "$package" --skip-build ${places[@]+"${places[@]}"} >"$work/list" 2>/dev/null ||
        fail "the tests could not be listed, so the run can't be checked"
fi

# Only Swift Testing tests, which end in ")", print the line that is counted.
grep ')$' "$work/list" >"$work/selected" || true
if ((${#filters[@]})); then
    printf '%s\n' "${filters[@]}" >"$work/filters"
    grep -E -f "$work/filters" "$work/selected" >"$work/kept" || true
    mv "$work/kept" "$work/selected"
fi
if ((${#skips[@]})); then
    printf '%s\n' "${skips[@]}" >"$work/skips"
    grep -v -E -f "$work/skips" "$work/selected" >"$work/kept" || true
    mv "$work/kept" "$work/selected"
fi
expected=$(cut -d. -f1 "$work/selected" | sort -u | wc -l | tr -d ' ')
((expected > 0)) || fail "no test was selected to run; check --filter and --skip"

# A target with nothing selected may report "0 tests", which mustn't stand in for another.
passed=$(grep 'Test run with .* passed after' "$work/log" | grep -c -v 'with 0 tests' || true)

if ((passed < expected)); then
    echo "error: $expected test targets had tests to run, but only $passed reported that they passed." >&2
    # A guess at which: the output doesn't name targets, so go by the tests that were started in a
    # part with no "passed" line. Nothing is said if the names don't tell.
    awk '
        NR == FNR {
            target = $0; sub(/\..*/, "", target)
            name = $0; sub(/.*[.\/]/, "", name)
            owners[name] = owners[name] " " target
            next
        }
        function finish(    target, best) {
            for (target in votes) if (best == "" || votes[target] > votes[best]) best = target
            if (!passed && best != "") print "  probably missing: " best
            for (target in votes) delete votes[target]
            passed = 0
        }
        /Test run started\./ { finish(); next }
        /Test run with .* passed after/ { passed = 1; next }
        / Test .* started\.$/ && !/ Test case / {
            name = $0; sub(/^.* Test /, "", name); sub(/ started\.$/, "", name)
            count = split(owners[name], found, " ")
            for (i = 1; i <= count; i++) votes[found[i]] += 1 / count
        }
        END { finish() }
    ' "$work/selected" "$work/log" >&2
    exit $((status == 0 ? 1 : status))
fi
if ((status == 0)); then
    echo "Every test target with tests to run reported that it passed: $expected."
fi
exit "$status"
