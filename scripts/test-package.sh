#!/usr/bin/env bash
# Runs the package tests and fails when a test run ended early.
#
# Each test target runs in a process of its own. A test that stops the main run loop, as pressing
# an AppKit control can, ends that process at once with exit code 0, so `swift test` succeeds with
# tests never run. This also asks every target that should have run for its "Test run with ...
# passed" line. Arguments, such as --filter, are passed on to `swift test`.
set -euo pipefail
cd "$(dirname "$0")/.."

package=Packages/GaugeKit
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

status=0
swift test --package-path "$package" "$@" 2>&1 | tee "$work/log" || status=$?

# Every test by name, as "Target.Suite/test()": the output of a run doesn't name its target.
if ! swift test list --package-path "$package" --skip-build >"$work/list" 2>/dev/null; then
    echo "error: the tests could not be listed, so the run can't be checked" >&2
    exit $((status == 0 ? 1 : status))
fi

# The filters and skips among the arguments, to know which targets had something to run.
filters=() skips=()
previous=""
for argument in "$@"; do
    case "$argument" in
    --filter=*) filters+=("${argument#*=}") ;;
    --skip=*) skips+=("${argument#*=}") ;;
    *)
        if [[ "$previous" == --filter ]]; then filters+=("$argument"); fi
        if [[ "$previous" == --skip ]]; then skips+=("$argument"); fi
        ;;
    esac
    previous="$argument"
done

if ((${#filters[@]} + ${#skips[@]} == 0)); then
    perl -0ne 'print "$1\n" while /\.testTarget\(\s*name:\s*"([^"]+)"/g' "$package/Package.swift" >"$work/expected"
else
    cp "$work/list" "$work/selected"
    if ((${#filters[@]})); then
        printf '%s\n' "${filters[@]}" >"$work/filters"
        grep -E -f "$work/filters" "$work/list" >"$work/selected" || true
    fi
    if ((${#skips[@]})); then
        printf '%s\n' "${skips[@]}" >"$work/skips"
        grep -v -E -f "$work/skips" "$work/selected" >"$work/kept" || true
        mv "$work/kept" "$work/selected"
    fi
    cut -d. -f1 "$work/selected" >"$work/expected"
fi

# A target's part of the output starts with "Test run started.". It is told apart by the names of
# the tests it started: each counts for the targets that have a test of that name.
awk '
    NR == FNR {
        target = $0; sub(/\..*/, "", target)
        name = $0; sub(/^[^.]*\./, "", name); sub(/.*\//, "", name)
        if (!((name, target) in has)) { has[name, target] = 1; owners[name] = owners[name] " " target }
        next
    }
    function finish(    target, best) {
        for (target in votes) if (best == "" || votes[target] > votes[best]) best = target
        if (passed && best != "") print best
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
' "$work/list" "$work/log" >"$work/passed"

missing="$(sort -u "$work/expected" | comm -23 - <(sort -u "$work/passed"))"
if [[ ! -s "$work/expected" ]]; then
    echo "error: no test target had a test to run" >&2
    exit 1
fi
if [[ -n "$missing" ]]; then
    echo "error: no \"Test run with ... passed\" line from:" >&2
    printf '  %s\n' $missing >&2
    exit $((status == 0 ? 1 : status))
fi
if ((status == 0)); then
    echo "Every test target that ran reported that it passed: $(sort -u "$work/expected" | wc -l | tr -d ' ')."
fi
exit "$status"
