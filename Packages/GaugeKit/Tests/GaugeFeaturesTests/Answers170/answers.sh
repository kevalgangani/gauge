#!/usr/bin/env bash
# Prints what Gauge 1.7.0 shows for the settings in Support/MenuBarOf170.swift: the table `menuBar` of
# MenuBarOf170Tests. Run it after changing those settings or the fixture, and paste what it prints.
#
# It builds the release's own code in a temporary folder, with the shared description, the fixture and
# PrintAnswers.swift added to its tests. Nothing in this repository or in anyone's settings changes.
set -euo pipefail

release=v1.7.0
here="$(cd "$(dirname "$0")" && pwd)"
tests="$(dirname "$(dirname "$here")")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

git -C "$(git -C "$here" rev-parse --show-toplevel)" archive "$release:Packages/GaugeKit" | tar -x -C "$work"
target="$work/Tests/GaugeFeaturesTests"
cp "$here/PrintAnswers.swift" "$here/../Support/MenuBarOf170.swift" "$target/"
cp "$tests/GaugeTestSupport/SavedSettings.swift" "$tests/../Sources/GaugeCore/MemoryDefaults.swift" "$target/"
cp -R "$tests/GaugeTestSupport/Fixtures" "$target/"
perl -0pi -e 's/name: "GaugeFeaturesTests", dependencies: \["GaugeFeatures", "GaugeUI"\]/name: "GaugeFeaturesTests",
            dependencies: ["GaugeFeatures", "GaugeCore", "GaugeUI", "SystemKit", "CPUFeature", "DiskFeature",
                "SensorsFeature", "BatteryFeature"],
            resources: [.copy("Fixtures")]/' "$work/Package.swift"

log="$work/log.txt"
if ! swift test --jobs 4 --package-path "$work" --filter PrintAnswers >"$log" 2>&1; then
    tail -40 "$log" >&2
    exit 1
fi
sed -n 's/^ANSWER //p' "$log"
