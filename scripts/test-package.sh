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
    # Nothing is built any more, so they needn't wait for each other.
    runs=()
    for index in "${!parts[@]}"; do
        read -ra part <<<"${parts[index]}"
        "scripts/$(basename "$0")" ${only[@]+"${only[@]}"} --skip-build --ignore-lock "${part[@]}" \
            >"$work/$index" 2>&1 &
        runs+=($!)
    done
    status=0 failed=()
    for index in "${!parts[@]}"; do
        code=0
        wait "${runs[index]}" || code=$?
        echo "== Part $((index + 1)) of ${#parts[@]}: ${parts[index]}"
        cat "$work/$index"
        ((code == 0)) || { status=$code && failed+=("$((index + 1))"); }
    done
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
swift test list --package-path "$package" --skip-build ${places[@]+"${places[@]}"} >"$work/list" 2>/dev/null ||
    fail "the tests could not be listed, so the run can't be checked"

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
