# Contributing to Gauge

Thanks for helping. This guide gets you from clone to pull request. By participating you agree to the [Code of Conduct](CODE_OF_CONDUCT.md).

## Setup

You need an Apple Silicon Mac on macOS 14+ and Xcode 26 or later.

```sh
git clone <your fork>
cd gauge
scripts/bootstrap.sh              # optional: installs SwiftLint via Homebrew
open App/Gauge.xcodeproj          # choose the Gauge scheme, press Run
```

The app is a thin Xcode target. Almost all code lives in the Swift package `Packages/GaugeKit`. Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) first.

## Run the tests

```sh
scripts/test-package.sh
```

It runs `swift test`, passing on arguments such as `--filter`, and fails if a test run ended early: a test that presses an AppKit control can stop the run loop, and `swift test` then reports success with tests never run. Give such a suite the `.survivesRunLoopStops` trait and press the control with `inOwnRunLoop`, both from `GaugeTestSupport`.

The app has tests of its own, in `App/GaugeTests`:

```sh
xcodebuild -project App/Gauge.xcodeproj -scheme Gauge CODE_SIGNING_ALLOWED=NO test
```

Tests never save settings through macOS: use `TestDefaults`, not `UserDefaults(suiteName:)`. Never make or remove real settings domains, not even in a throwaway script: removing many at once uses up the open files of macOS's settings service, and then no app in your account can save its settings. `HostedView` shows a view in a window that never appears, to read and press it, and `ViewRenderer` writes pictures to the folder `GAUGE_RENDER_DIR` names.

If you change how a dropdown, a Settings page or Clipboard's history looks, draw the pictures of the README and the website again with `python3 scripts/draw-docs-pictures.py --scratch ~/gauge-pictures`, and look at each. To draw only some, add `--only dropdowns`, `--only clipboard` or `--only settings`.

Tests use Swift Testing (`import Testing`). Tests that need real hardware (SMC, HID sensors) are tagged `.hardware`; set `GAUGE_SKIP_HARDWARE=1` to skip them, as CI does on virtual machines. Mach and libproc calls work on VMs and are not tagged. Pure logic and models driven by fake readers must be unit-tested. New code needs tests (aim for 80% coverage of readers, models and core logic; views are excluded).

## Manual QA

The app's tests read and press views, but never see the real menu bar. Before a pull request that touches `App/`, run the app from Xcode and check:

- [ ] Each enabled item appears in the menu bar and updates at the chosen interval; clicking it opens its dropdown, which shows data at once.
- [ ] Changing an item's style in Settings updates the menu bar immediately.
- [ ] **Right-click menu:** a right click or Control-click on an item offers the module's command, Edit Dropdown, Change Style, Pause Monitoring and Hide. While paused, items are dimmed and dropdowns say "Paused".
- [ ] **No lockout:** turn off every item in Settings. A single Gauge icon (a gauge symbol) appears instead; its menu has **Gauge Settings** (⌘,) and **Quit Gauge** (⌘Q), and Settings opens in front. Turning an item back on removes the icon.
- [ ] **First launch:** with fresh settings the menu bar stays empty and Welcome opens. Its strip follows the switches with live values, nothing is saved until Continue, and Continue puts the chosen items there.
- [ ] **Welcome again** (General › Welcome window › Show): switches start as the current settings; turning a module off and on again brings back the items it had.
- [ ] **General:** launch at login, update frequency, temperature unit, pause, menu bar order and gaps, history and Clear History, and Edit Shortcuts, where a shortcut that is taken is refused.
- [ ] **Update:** with settings saved by the last release, everything is where it was.
- [ ] **Reopen:** with Gauge running, open it again from Finder or Spotlight. The Settings window opens in front.
- [ ] **Menu bar styles:** for each item, try every style it offers. Everything is template-coloured; the item's width does not change as the value moves (for example 5% to 100%) or shows "—".
- [ ] **Warning:** turn on an item's warning in Settings and set the threshold below the current value; the item turns red. Raise it above the value, or turn it off, and it returns to normal.
- [ ] **Dropdowns:** each opens fitted to its content (no empty space), 320 pt wide, with its title bar's command and gear. On a small display the dropdown stays on screen and its sections scroll under the title bar. A row opens and closes smoothly, and a graph's menu shows recorded history. Switches in a module's Dropdown tab add and remove sections at once.
- [ ] **Combined:** a click on a module's name opens its block, one at a time, and leads on to the module's dropdown and back.
- [ ] **Settings window:** a page per module with its tabs, usable at the smallest window size. On the Dropdown tab the preview follows each change, and the window grows for a long one.
- [ ] **Sound,** if you changed it, on real devices: drag, scroll and swipe on a slider, the volume keys, unplugging headphones, Mic Mute with a headset that connects.
- [ ] **Accessibility and appearance:** check Light and Dark mode, a non-default accent colour, Increase Contrast, Reduce Transparency and Reduce Motion; VoiceOver reads each label and chart.
- [ ] Settings looks right in Light and Dark mode, and closing it removes Gauge from the Dock and app switcher.

## Lint and format

```sh
scripts/lint.sh
```

This runs the toolchain's `swift format lint --strict` (configured in `.swift-format`), `swiftlint --strict` (configured in `.swiftlint.yml`), the checks of the texts and translations (next section) and those scripts' own tests. Fix formatting with `swift format format -i -r <path>`. Main rules: no force-unwrap or force-try outside tests, files of at most 400 lines, functions of at most 50 lines, `///` doc comments on every `public` symbol.

## Texts and translations

Gauge's texts are written in English and translated into Hindi, Spanish, German, French, Brazilian Portuguese, Japanese and Simplified Chinese. Each module and the app have a String Catalog (`Localizable.xcstrings`) with their texts, a comment for translators on each, and the translations.

Two scripts watch over them, and `scripts/lint.sh` runs both:

- `scripts/check-texts.py` compares the code with the catalogs: a text that is missing or unused, has no comment, or counts something without plural forms.
- `scripts/check-translations.py` looks at the translations. It fails on one that lacks a placeholder or a plural form, or breaks a rule of its language, such as its quotation marks. It only warns about one that is missing or was made from other English.

**You don't have to translate what you write.** Add your text in English with its comment, and say in the pull request that it is new. The maintainers add the missing translations before a release, whose workflow fails without them (`scripts/check-translations.py --complete`).

**Mend a word.** Find it, change it in the catalog under the language's code, and check that language:

```sh
grep -rl "The wrong text" App Packages/GaugeKit/Sources --include="*.xcstrings"
python3 scripts/check-translations.py --language de
```

The same text can be in several catalogs. If you don't work with code, report the word instead: Settings → About → Wrong word or translation, or [this form](https://github.com/kevalgangani/gauge/issues/new?template=translation.yml).

**Translate new or changed texts.** The scripts write one file for each language, a text to a line, and take them back. Keep the folder outside the repository.

```sh
python3 scripts/translations.py export --work ~/gauge-texts
# In de.jsonl, fill in "translation" where "status" is "todo" or "changed".
python3 scripts/check-translations.py --work ~/gauge-texts --language de
python3 scripts/translations.py import --work ~/gauge-texts
```

If you change an English text, its translations have to be made again: the check names them, and the exported files have the old ones under "previous".

**Add a language.** Open an issue first. It takes all of the roughly 1,200 texts, since a release fails on a missing one, and somebody who reads the language well.

1. Name it in `LANGUAGES` in `scripts/translations.py`, with its [plural categories](https://www.unicode.org/cldr/charts/latest/supplemental/language_plural_rules.html); in `WRONG_QUOTES` in `scripts/translation_rules.py`; in `REGIONS` in `scripts/draw-translations.py`; and in Xcode, in the project's Localizations and in `CFBundleLocalizations` in `App/Gauge/Info.plist`. `python3 scripts/test_check_translations.py` says what is missing; three of its tests count the languages.
2. Export, translate, check and import, as above.
3. Look at it. This draws the dropdowns in that language, without the app; with `--app` it prepares the Settings pages instead. `--work` draws files that aren't imported yet.

   ```sh
   python3 scripts/draw-translations.py --out ~/gauge-pictures --language de
   ```

## Code guidelines

- Swift 6 language mode; keep strict concurrency clean.
- Prefer Apple frameworks and maintained packages (Foundation `FormatStyle`, `swift-collections`) over hand-written code. Hand-write only what nothing maintained provides.
- Native look only: standard SwiftUI controls, SF Symbols, system fonts and semantic colors. No custom theming.
- Never copy code, assets, names or data from closed-source apps.
- Any new private or undocumented API must be isolated in `SystemKit`, fail gracefully, and be documented in [docs/PRIVATE_APIS.md](docs/PRIVATE_APIS.md).
- No telemetry, and no network access except Sparkle's update check (after consent), the opt-in public-address lookup in `NetworkFeature` (geojs.io) and the opt-in link previews in `ClipboardFeature`. Don't add others.

## Workflow

1. Fork and create a branch from `main` (for example `feat/gpu-feature`).
2. Make focused commits using [Conventional Commits](https://www.conventionalcommits.org/): `feat:`, `fix:`, `refactor:`, `docs:`, `test:`, `chore:`, `perf:`, `ci:`, for example `fix(cpu): clamp load to 100%`.
3. Add an entry under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md). It is required for every user-visible change.
4. Make sure `scripts/test-package.sh` and `scripts/lint.sh` pass, then open a pull request and fill in the checklist.
5. Pull requests are squash-merged, so the PR title should itself be a Conventional Commit.

## Good first issues

- Sensor labels for your Mac model, following [docs/SENSOR_LABELS.md](docs/SENSOR_LABELS.md) (measure on your own Mac; never copy another app's data).
- A new feature module, following [docs/ADDING_A_FEATURE.md](docs/ADDING_A_FEATURE.md).
- A wrong or clumsy word in a language you speak (see [Texts and translations](#texts-and-translations)).
- Tests for untested edge cases, documentation fixes, accessibility improvements.

A good first issue is small, has a clear definition of done, names the files involved, and can be verified without special hardware. If you are unsure whether an idea fits, open an issue first.

## Maintainer note: social preview

The image shown when the repository is shared is a repository setting, not a file. In GitHub, go to **Settings > General > Social preview**, choose **Edit > Upload an image**, and select `brand/social/github-social-preview.png` (1280 x 640).

## Reporting security problems

Do not use public issues; see [SECURITY.md](SECURITY.md).
