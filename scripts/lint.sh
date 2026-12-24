#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# CI and the maintainers use this SwiftLint version; others may report different rules.
expected_swiftlint="0.65.1"
actual_swiftlint="$(swiftlint version)"
echo "SwiftLint ${actual_swiftlint}"
if [[ "${actual_swiftlint}" != "${expected_swiftlint}" ]]; then
    echo "warning: expected SwiftLint ${expected_swiftlint}; results may differ from CI" >&2
fi

swift format lint --strict -r App Packages/GaugeKit/Sources Packages/GaugeKit/Tests
swiftlint --strict
# Texts a translator can work from: all in the catalogs, each with a comment.
python3 scripts/test_check_texts.py
python3 scripts/check-texts.py
# The translations: nobody here reads the seven languages, so what a script can catch, it catches.
python3 scripts/test_translations.py
python3 scripts/test_check_translations.py
python3 scripts/test_draw_translations.py
python3 scripts/check-translations.py
