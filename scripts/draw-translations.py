#!/usr/bin/env python3
"""Draws Gauge's dropdowns and rows in another language from the working files, without starting the app.

    python3 scripts/draw-translations.py --out OUT [--language de ...] [--work DIR ...]

builds the package's tests once, lays each language's translations into a copy of the built bundles and
runs the tests that write pictures, into OUT/<code>/. The repository and its catalogs stay as they are.
The tests also check English texts, so they fail in another language; only a test run that stops is an error.

    python3 scripts/draw-translations.py --out OUT --language de --app

prepares the Settings pages with their tabs, which only the app's test host can draw: a copy of the
repository with the translations in its catalogs, and the command to run. It does not run it.
"""
import argparse
import os
import pathlib
import re
import shutil
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

import translations  # noqa: E402

ROOT = translations.ROOT
PACKAGE = ROOT / "Packages/GaugeKit"
REGIONS = {"hi": "IN", "es": "ES", "de": "DE", "fr": "FR", "pt-BR": "BR", "ja": "JP", "zh-Hans": "CN"}
_WRITES_PICTURES = re.compile(r"ViewRenderer\.(?:save|write)\(|WindowRenderer\.write\(|GAUGE_RENDER_DIR")
_APP_SUITES = ("SettingsPicturesTests", "AppPagePicturesTests")


def output(*command, **options):
    return subprocess.run(command, check=True, capture_output=True, text=True, **options).stdout.strip()


def picture_targets(package=PACKAGE):
    """The test targets of the package that write pictures."""
    return sorted(
        folder.name for folder in (package / "Tests").iterdir()
        if folder.name.endswith("Tests")
        and any(_WRITES_PICTURES.search(path.read_text(encoding="utf-8")) for path in folder.rglob("*.swift")))


def translated_copy(folders, destination, files, root=ROOT):
    """Copies `files` of the repository to `destination` and writes the translations into its catalogs."""
    for name in files:
        (destination / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(root / name, destination / name)
    for problem in translations.import_work(folders, destination, partial=True):
        print("left out: " + problem, file=sys.stderr)


def overlay(catalogs, language, products, scratch):
    """Compiles each module's catalog in `catalogs` and adds the language to its bundles in `products`."""
    for catalog in translations.catalogs(catalogs):
        if not catalog.startswith("Packages/"):
            continue
        module = translations.module(catalog)
        compiled = scratch / module
        output("xcrun", "xcstringstool", "compile", str(catalogs / catalog), "--language", language,
               "--output-directory", str(compiled))
        folder = compiled / (language + ".lproj")
        if not folder.exists():
            continue
        for bundle in products.rglob("GaugeKit_%s.bundle" % module):
            shutil.copytree(folder, bundle / "Contents/Resources" / folder.name, dirs_exist_ok=True)


def runner(scratch):
    """A copy of the test runner in a folder that names the languages, as an app's bundle does: texts are
    otherwise looked up in English whatever the process's language."""
    swift = pathlib.Path(output("xcrun", "--find", "swift"))
    folder = scratch / "runner"
    folder.mkdir(parents=True, exist_ok=True)
    for language in ["en", *translations.LANGUAGES]:
        (folder / (language + ".lproj")).mkdir(exist_ok=True)
    return pathlib.Path(shutil.copy2(swift.parent.parent / "libexec/swift/pm/swiftpm-testing-helper", folder))


def run_target(helper, products, target, language, pictures, only):
    """Runs one test target in `language`; returns whether it ran to its end."""
    binary = products / (target + ".xctest") / "Contents/MacOS" / target
    platform = pathlib.Path(output("xcrun", "--sdk", "macosx", "--show-sdk-platform-path"))
    environment = {
        **os.environ, "GAUGE_RENDER_DIR": str(pictures), "GAUGE_SKIP_HARDWARE": "1",
        "DYLD_FRAMEWORK_PATH": "%s:%s" % (platform / "Developer/Library/Frameworks", products / "PackageFrameworks"),
        "DYLD_LIBRARY_PATH": str(platform / "Developer/usr/lib"),
    }
    command = [str(helper), "--test-bundle-path", str(binary), str(binary), "--testing-library", "swift-testing"]
    command += ["--filter", only] if only else []
    command += ["-AppleLanguages", "(%s)" % language,
                "-AppleLocale", "%s_%s" % (language.split("-")[0], REGIONS[language])]
    result = subprocess.run(command, env=environment, capture_output=True, text=True, timeout=900, check=False)
    return "Test run with" in result.stdout + result.stderr


def draw(folders, out, languages, only, build):
    if build:
        subprocess.run(["swift", "build", "--build-tests", "--jobs", "4"], cwd=PACKAGE, check=True)
    built = pathlib.Path(output("swift", "build", "--show-bin-path", cwd=PACKAGE))
    scratch = out / ".scratch"
    stopped = []
    for language in languages:
        shutil.rmtree(scratch, ignore_errors=True)
        translated_copy(folders, scratch / "catalogs", translations.catalogs())
        products = scratch / "products"
        # Clones the files where the disk can, so the copy costs no room and the build stays as it is.
        output("cp", "-Rc", str(built), str(products))
        overlay(scratch / "catalogs", language, products, scratch / "compiled")
        helper = runner(scratch)
        pictures = out / language
        pictures.mkdir(parents=True, exist_ok=True)
        for target in picture_targets():
            if not run_target(helper, products, target, language, pictures, only):
                stopped.append("%s %s" % (language, target))
        print("%s: %d pictures in %s" % (language, len(list(pictures.glob("*.png"))), pictures))
    shutil.rmtree(scratch, ignore_errors=True)
    for name in stopped:
        print("the test run stopped early: " + name, file=sys.stderr)
    return 1 if stopped else 0


def app_command(repository, language, out):
    """The command that draws the Settings pages of the prepared copy `repository`."""
    return " ".join(
        ["TEST_RUNNER_GAUGE_RENDER_DIR=%s" % (out / language), "xcodebuild test",
         "-project %s -scheme Gauge -jobs 4" % (repository / "App/Gauge.xcodeproj"),
         "-derivedDataPath %s" % (out / "app-derived"),
         "-testLanguage %s -testRegion %s" % (language, REGIONS[language])]
        + ["-only-testing:GaugeTests/%s" % suite for suite in _APP_SUITES])


def prepare_app(folders, out, language):
    repository = out / ("app-" + language)
    shutil.rmtree(repository, ignore_errors=True)
    listed = output("git", "ls-files", "-co", "--exclude-standard", cwd=ROOT).splitlines()
    translated_copy(folders, repository, [name for name in listed if (ROOT / name).is_file()])
    (out / language).mkdir(parents=True, exist_ok=True)
    print("Not run: it starts the test copy of Gauge. Run it in the queue of the app tests, then delete %s.\n"
          % (out / "app-derived"))
    print(app_command(repository, language, out))


def main(arguments):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--work", type=pathlib.Path, action="append", default=[],
                        help="working files not imported yet; else what the catalogs have is drawn")
    parser.add_argument("--out", type=pathlib.Path, required=True)
    parser.add_argument("--language", action="append", choices=list(translations.LANGUAGES))
    parser.add_argument("--filter", help="only the tests whose name matches")
    parser.add_argument("--no-build", action="store_true", help="draw with the tests as they were last built")
    parser.add_argument("--app", action="store_true", help="prepare the Settings pages; run nothing")
    parsed = parser.parse_args(arguments)
    out = parsed.out.resolve()
    languages = parsed.language or list(translations.LANGUAGES)
    folders = [folder.resolve() for folder in parsed.work]
    if parsed.app:
        for language in languages:
            prepare_app(folders, out, language)
        return 0
    return draw(folders, out, languages, parsed.filter, not parsed.no_build)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
