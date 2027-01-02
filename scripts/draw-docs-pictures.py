#!/usr/bin/env python3
"""Draws the pictures of the README and the website again, in light and dark, after the app's looks changed.

    python3 scripts/draw-docs-pictures.py --scratch DIR             all of them
    ... --only dropdowns                                            or --only clipboard, or --only settings

They are the app's own views and windows on a made-up Mac, drawn by the tests in scripts/docs-pictures. The
script runs those in a copy of the repository in DIR, which it keeps, so the next time is quick. Then it puts
each picture where one of that name is: docs/images and site/src/assets have both looks. For a new
picture, put any file of its name there first. Gauge itself isn't started, also not for its Settings pages: the
copy has the app's code as a part of the package. All windows are beside the screens, where nobody sees them.
Look at each picture before you commit it.
"""
import argparse
import os
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TEMPLATES = ROOT / "scripts/docs-pictures"
SUPPORT = "Packages/GaugeKit/Tests/GaugeFeaturesTests/Support"

# Which test target each file joins, in the copy.
DROPDOWN_FILES = {
    "DocsDropdowns.swift": "Packages/GaugeKit/Tests/GaugeFeaturesTests",
    "DocsSound.swift": "Packages/GaugeKit/Tests/SoundFeatureTests",
}
CLIPBOARD_TESTS = "Packages/GaugeKit/Tests/ClipboardFeatureTests"
# The app's code and what its Settings pages need to be drawn, as two more targets of the package in the copy.
APP_SOURCES = "Packages/GaugeKit/Sources/Gauge"
SETTINGS_TESTS = "Packages/GaugeKit/Tests/DocsSettingsTests"
# What starts the app, its updater, for which the package would need Sparkle, and what has a stand-in.
LEFT_OUT = ("GaugeApp.swift", "AppDelegate.swift", "SparkleUpdater.swift", "TestHost.swift")
# The suites of each kind of picture.
SUITES = {"dropdowns": "DocsDropdowns|DocsSound", "clipboard": "DocsPanel", "settings": "DocsSettings"}
# How many pixels wide the Settings pictures of the README are, which shows them 260 points wide.
README_WIDTH = 936
MADE_UP = ("MadeUpAudio.swift", "MadeUpModules.swift", "MadeUpReaders.swift", "MadeUpReadings.swift")
STAND_INS = ("QuietActivator.swift", "MemoryHotkeyStore.swift", "Updates/FakeUpdater.swift",
             "Welcome/FakeLoginItem.swift", "NothingLost/StandInMac.swift")
FEATURES = ("CPU", "GPU", "Memory", "Sensors", "Network", "Disk", "Battery", "Bluetooth", "KeepAwake", "Clock",
            "Sound", "Switcher", "CopyText", "Clipboard")
TARGETS = """
package.targets += [
    .target(name: "Gauge", dependencies: ["GaugeCore", "GaugeUI", "GaugeFeatures", "HistoryKit", "HotkeyKit"]),
    .testTarget(
        name: "DocsSettingsTests",
        dependencies: ["Gauge", "GaugeCore", "GaugeUI", "HistoryKit", "HotkeyKit", "SystemKit", "GaugeTestSupport",
                       %s]),
]
""" % ", ".join('"%sFeature"' % name for name in FEATURES)


def place(contents, target):
    """Writes a file unless the same is there, so that nothing is built again for it."""
    if not target.exists() or target.read_bytes() != contents:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(contents)


def copy_repository(copy):
    """The repository as it is now, changes not committed included, with the picture tests in their targets."""
    listed = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "App/Gauge", "Packages"], cwd=ROOT,
                            check=True, capture_output=True, text=True).stdout.splitlines()
    wanted = {}
    for name in listed:
        source = ROOT / name
        if name.startswith("App/"):
            if source.suffix != ".swift" or source.name in LEFT_OUT:
                continue
            name = APP_SOURCES + name.removeprefix("App/Gauge")
        if source.is_file():
            wanted[copy / name] = source
    for name, folder in DROPDOWN_FILES.items():
        wanted[copy / folder / name] = TEMPLATES / name
        wanted[copy / folder / "PictureFrame.swift"] = TEMPLATES / "PictureFrame.swift"
    for folder, name in ((CLIPBOARD_TESTS, "DocsPanel.swift"), (SETTINGS_TESTS, "DocsSettings.swift")):
        wanted[copy / folder / name] = TEMPLATES / name
        wanted[copy / folder / "PictureFrame.swift"] = TEMPLATES / "PictureFrame.swift"
    for folder, names in ((ROOT / SUPPORT, MADE_UP), (ROOT / "App/GaugeTests", STAND_INS)):
        for name in names:
            wanted[copy / SETTINGS_TESTS / pathlib.Path(name).name] = folder / name
    wanted[copy / APP_SOURCES / "TestHost.swift"] = TEMPLATES / "TestHost.swift"
    for path in (copy / "Packages").rglob("*"):
        if path.is_file() and ".build" not in path.parts and path not in wanted:
            path.unlink()
    manifest = copy / "Packages/GaugeKit/Package.swift"
    for target, source in wanted.items():
        place(source.read_bytes() + (TARGETS.encode() if target == manifest else b""), target)


def draw(copy, pictures, kinds):
    """Each kind in a process of its own: for a look, a suite sets that of the whole process."""
    for kind in kinds:
        subprocess.run(
            ["swift", "test", "--package-path", "Packages/GaugeKit", "--jobs", "4", "--filter", SUITES[kind]],
            cwd=copy, check=True, env={**os.environ, "GAUGE_RENDER_DIR": str(pictures), "GAUGE_SKIP_HARDWARE": "1"})


def put_in_place(pictures):
    """Replaces the pictures that have one of the same name in `pictures`; returns their names.

    The README shows the Settings window so small that half of a Retina screen's pixels are enough there."""
    replaced = []
    for folder, looks in ((ROOT / "docs/images", {"": "light", "-dark": "dark"}),
                          (ROOT / "site/src/assets", {"": "light", "-dark": "dark"})):
        for drawn in sorted(pictures.glob("*-light.png")):
            name = drawn.name.removesuffix("-light.png")
            for suffix, look in looks.items():
                target = folder / (name + suffix + ".png")
                if target.exists():
                    shutil.copyfile(pictures / ("%s-%s.png" % (name, look)), target)
                    if folder.name == "images" and name.startswith("settings-"):
                        subprocess.run(["sips", "--resampleWidth", str(README_WIDTH), target], check=True,
                                       stdout=subprocess.DEVNULL)
                    replaced.append(target.relative_to(ROOT).as_posix())
    return replaced


def main(arguments):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--scratch", type=pathlib.Path, required=True, help="a folder outside the repository")
    parser.add_argument("--only", choices=list(SUITES))
    parsed = parser.parse_args(arguments)
    scratch = parsed.scratch.resolve()
    if scratch.is_relative_to(ROOT):
        sys.exit("the folder must be outside the repository")
    pictures = scratch / "pictures"
    shutil.rmtree(pictures, ignore_errors=True)
    pictures.mkdir(parents=True)
    copy_repository(scratch / "copy")
    draw(scratch / "copy", pictures, [parsed.only] if parsed.only else list(SUITES))
    for name in put_in_place(pictures):
        print("drawn: " + name)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
