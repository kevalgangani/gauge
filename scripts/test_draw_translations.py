"""Tests of the parts of draw-translations.py that run nothing."""
import importlib.util
import json
import pathlib
import shutil
import tempfile
import unittest

import translations

_SPEC = importlib.util.spec_from_file_location(
    "draw_translations", pathlib.Path(__file__).with_name("draw-translations.py"))
draw = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(draw)


class DrawTranslationsTests(unittest.TestCase):
    def test_only_the_targets_that_write_pictures_are_run(self):
        targets = draw.picture_targets()
        self.assertIn("GaugeUITests", targets)
        self.assertNotIn("SystemKitTests", targets)
        self.assertNotIn("GaugeTestSupport", targets)

    def test_the_translations_go_into_a_copy_and_what_is_wrong_is_left_out(self):
        folder = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, folder)
        root, work, name = folder / "root", folder / "work", "App/Gauge/Localizable.xcstrings"
        (root / name).parent.mkdir(parents=True)
        strings = {"Quit": {"comment": "A button."}, "Open": {"comment": "A button."}}
        (root / name).write_text(json.dumps({"strings": strings}), encoding="utf-8")
        translations.export(work, root)
        lines = translations.read_work(work / "de.jsonl")
        lines[0]["translation"] = "Beenden"
        lines[1].update(translation="Öffnen", english="Opened")
        (work / "de.jsonl").write_text("".join(json.dumps(line) + "\n" for line in lines), encoding="utf-8")

        draw.translated_copy([work], folder / "copy", [name], root)

        copied = json.loads((folder / "copy" / name).read_text(encoding="utf-8"))["strings"]
        self.assertIn("de", copied["Quit"]["localizations"])
        self.assertNotIn("localizations", copied["Open"])
        self.assertNotIn("localizations", json.loads((root / name).read_text(encoding="utf-8"))["strings"]["Quit"])

    def test_the_settings_pages_are_drawn_in_the_language_by_the_apps_tests(self):
        command = draw.app_command(pathlib.Path("/copy"), "pt-BR", pathlib.Path("/out"))
        self.assertIn("-testLanguage pt-BR -testRegion BR", command)
        self.assertIn("TEST_RUNNER_GAUGE_RENDER_DIR=/out/pt-BR", command)


if __name__ == "__main__":
    unittest.main()
