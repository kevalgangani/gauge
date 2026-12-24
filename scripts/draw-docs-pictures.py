#!/usr/bin/env python3
"""Draws the pictures of the README and the website again, in light and dark, after the app's looks changed.

    python3 scripts/draw-docs-pictures.py --scratch DIR             all of them
    ... --only dropdowns                                            or --only settings

They are the app's own views and windows on a made-up Mac, drawn by the tests in scripts/docs-pictures. The
script runs those in a copy of the repository in DIR, which it keeps, so the next time is quick. Then it puts
each picture where one of that name is: docs/images and site/src/assets have both looks. For a new
picture, put any file of its name there first. The Settings pages start the test copy of Gauge.
Look at each picture before you commit it: in a window that isn't on a screen, macOS sometimes cuts the highlight
of the first or the last tab. Then draw again.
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
# The app's tests don't have the made-up Mac of the package's.
MADE_UP = ("MadeUpAudio.swift", "MadeUpModules.swift", "MadeUpReaders.swift", "MadeUpReadings.swift")


def place(source, target):
    """Copies a file unless the same is there, so that nothing is built again for it."""
    if not target.exists() or target.read_bytes() != source.read_bytes():
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)


def copy_repository(copy):
    """The repository as it is now, changes not committed included, with the picture tests in their targets."""
    listed = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "App", "Packages"], cwd=ROOT,
                            check=True, capture_output=True, text=True).stdout.splitlines()
    wanted = {copy / name: ROOT / name for name in listed if (ROOT / name).is_file()}
    for name, folder in DROPDOWN_FILES.items():
        wanted[copy / folder / name] = TEMPLATES / name
        wanted[copy / folder / "PictureFrame.swift"] = TEMPLATES / "PictureFrame.swift"
    for name in ("DocsSettings.swift", "PictureFrame.swift"):
        wanted[copy / "App/GaugeTests/DocsPictures" / name] = TEMPLATES / name
    for name in MADE_UP:
        wanted[copy / "App/GaugeTests/DocsPictures" / name] = ROOT / SUPPORT / name
    for part in ("App", "Packages"):
        for path in (copy / part).rglob("*"):
            if path.is_file() and ".build" not in path.parts and path not in wanted:
                path.unlink()
    for target, source in wanted.items():
        place(source, target)


def draw_dropdowns(copy, pictures):
    subprocess.run(
        ["swift", "test", "--package-path", "Packages/GaugeKit", "--jobs", "4",
         "--filter", "DocsDropdowns|DocsSound"],
        cwd=copy, check=True, env={**os.environ, "GAUGE_RENDER_DIR": str(pictures), "GAUGE_SKIP_HARDWARE": "1"})


def draw_settings(copy, pictures):
    subprocess.run(
        ["xcodebuild", "test", "-project", "App/Gauge.xcodeproj", "-scheme", "Gauge", "-jobs", "4", "-quiet",
         "-derivedDataPath", str(copy.parent / "derived"), "-only-testing:GaugeTests/DocsSettings",
         "CODE_SIGNING_ALLOWED=NO"],
        cwd=copy, check=True, env={**os.environ, "TEST_RUNNER_GAUGE_RENDER_DIR": str(pictures)})


def put_in_place(pictures):
    """Replaces the pictures that have one of the same name in `pictures`; returns their names."""
    replaced = []
    for folder, looks in ((ROOT / "docs/images", {"": "light", "-dark": "dark"}),
                          (ROOT / "site/src/assets", {"": "light", "-dark": "dark"})):
        for drawn in sorted(pictures.glob("*-light.png")):
            name = drawn.name.removesuffix("-light.png")
            for suffix, look in looks.items():
                target = folder / (name + suffix + ".png")
                if target.exists():
                    shutil.copyfile(pictures / ("%s-%s.png" % (name, look)), target)
                    replaced.append(target.relative_to(ROOT).as_posix())
    return replaced


def main(arguments):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--scratch", type=pathlib.Path, required=True, help="a folder outside the repository")
    parser.add_argument("--only", choices=["dropdowns", "settings"])
    parsed = parser.parse_args(arguments)
    scratch = parsed.scratch.resolve()
    if scratch.is_relative_to(ROOT):
        sys.exit("the folder must be outside the repository")
    pictures = scratch / "pictures"
    shutil.rmtree(pictures, ignore_errors=True)
    pictures.mkdir(parents=True)
    copy_repository(scratch / "copy")
    if parsed.only != "settings":
        draw_dropdowns(scratch / "copy", pictures)
    if parsed.only != "dropdowns":
        draw_settings(scratch / "copy", pictures)
    for name in put_in_place(pictures):
        print("drawn: " + name)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
