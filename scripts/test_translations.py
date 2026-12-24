"""Tests of translations.py on a made-up repository."""
import json
import pathlib
import shutil
import tempfile
import unittest

import translations

MODULE = "Packages/GaugeKit/Sources/SomeFeature/Resources/Localizable.xcstrings"


def unit(value, state="translated"):
    return {"stringUnit": {"state": state, "value": value}}


def plural(**values):
    return {"variations": {"plural": {name: unit(value) for name, value in values.items()}}}


STRINGS = {
    "Gone": {"comment": "A state."},
    "%lld files": {"comment": "How many. Room for about 12 characters.",
                   "localizations": {"en": plural(one="%lld file", other="%lld files")}},
    "%@, average of %lld": {"comment": "A group.", "localizations": {"en": {
        **unit("%1$@, average of %2$#@count@"),
        "substitutions": {"count": {"argNum": 2, "formatSpecifier": "lld", **plural(one="%arg", other="%arg")}}}}},
    "%@": {"comment": "A name.", "shouldTranslate": False},
}


class TranslationsTests(unittest.TestCase):
    def setUp(self):
        self.root = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        self.work = self.root / "work"
        self.catalog = self.root / MODULE
        self.catalog.parent.mkdir(parents=True)
        self.write(STRINGS)

    def write(self, strings):
        data = {"sourceLanguage": "en", "strings": strings, "version": "1.0"}
        self.catalog.write_text(translations.dump(data, "\n"), encoding="utf-8")

    def lines(self, language):
        return {line["key"]: line for line in translations.read_work(self.work / (language + ".jsonl"))}

    def fill(self, language, key, translation, **more):
        lines = self.lines(language)
        lines[key].update(translation=translation, **more)
        (self.work / (language + ".jsonl")).write_text(
            "".join(json.dumps(line, ensure_ascii=False) + "\n" for line in lines.values()), encoding="utf-8")

    def test_a_working_file_says_what_each_text_is(self):
        translations.export(self.work, self.root)
        lines = self.lines("fr")
        self.assertNotIn("%@", lines)
        self.assertEqual(lines["%lld files"]["translation"], {"one": "", "many": "", "other": ""})
        self.assertEqual(lines["%lld files"]["room"], 12)
        self.assertEqual(lines["%lld files"]["placeholders"], ["%lld"])
        self.assertEqual(self.lines("ja")["%lld files"]["translation"], {"other": ""})
        self.assertEqual(sorted(path.stem for path in self.work.iterdir()), sorted(translations.LANGUAGES))

    def test_out_and_in_again_changes_nothing(self):
        before = self.catalog.read_bytes()
        translations.export(self.work, self.root)
        self.assertEqual(translations.import_work(self.work, self.root), [])
        self.assertEqual(self.catalog.read_bytes(), before)

    def test_translations_go_into_the_catalog_and_come_out_the_same(self):
        translations.export(self.work, self.root)
        self.fill("de", "Gone", "Weg", note="checked", status="checked")
        self.fill("de", "%lld files", {"one": "%lld Datei", "other": "%lld Dateien"})
        lines = self.lines("de")
        substitutions = lines["%@, average of %lld"]["substitutions"]
        substitutions["count"]["translation"] = {"one": "%arg", "other": "%arg"}
        self.fill("de", "%@, average of %lld", "%1$@, Mittel aus %2$#@count@", substitutions=substitutions)
        self.assertEqual(translations.import_work(self.work, self.root), [])

        strings = json.loads(self.catalog.read_text(encoding="utf-8"))["strings"]
        self.assertEqual(strings["Gone"]["localizations"]["de"], unit("Weg"))
        self.assertEqual(strings["%lld files"]["localizations"]["en"], STRINGS["%lld files"]["localizations"]["en"])
        self.assertEqual(
            strings["%@, average of %lld"]["localizations"]["de"]["substitutions"]["count"]["argNum"], 2)
        written = self.catalog.read_bytes()
        translations.export(self.work, self.root)
        self.assertEqual(self.lines("de")["Gone"]["note"], "checked")
        shutil.rmtree(self.work)
        translations.export(self.work, self.root)
        self.assertEqual(self.lines("de")["%lld files"]["translation"], {"one": "%lld Datei", "other": "%lld Dateien"})
        self.assertEqual(translations.import_work(self.work, self.root), [])
        self.assertEqual(self.catalog.read_bytes(), written)

    def test_half_a_plural_or_changed_english_writes_nothing(self):
        translations.export(self.work, self.root)
        self.fill("de", "Gone", "Weg")
        self.fill("de", "%lld files", {"one": "%lld Datei", "other": ""})
        before = self.catalog.read_bytes()
        self.assertEqual(len(translations.import_work(self.work, self.root)), 1)
        self.assertEqual(self.catalog.read_bytes(), before)

        self.fill("de", "%lld files", {"one": "", "other": ""})
        self.write({**STRINGS, "Gone": {"comment": "A state.", "localizations": {"en": unit("Left")}}})
        problems = translations.import_work(self.work, self.root)
        self.assertIn("English changed", problems[0])

    def test_new_and_changed_texts_go_to_their_own_folder_and_back(self):
        translations.export(self.work, self.root)
        self.fill("de", "Gone", "Weg")
        self.fill("de", "%lld files", {"one": "%lld Datei", "other": "%lld Dateien"})
        later = self.root / "work-2"
        changed = {**STRINGS, "Gone": {"comment": "A state of a disk."}, "New": {"comment": "A button."}}
        del changed["%@, average of %lld"]
        self.write(changed)
        translations.export(later, self.root, since=self.work)
        lines = translations.read_work(later / "de.jsonl")
        self.assertEqual([line["key"] for line in lines], ["Gone", "New"])
        with self.assertRaises(ValueError):
            translations.export(self.work, self.root, since=self.work)

        # Nothing filled in yet: the earlier translation of a text with the same English stays.
        self.assertEqual(translations.import_work([self.work, later], self.root), [])
        strings = json.loads(self.catalog.read_text(encoding="utf-8"))["strings"]
        self.assertEqual(strings["Gone"]["localizations"]["de"], unit("Weg"))
        lines[0]["translation"] = "Entfernt"
        (later / "de.jsonl").write_text("".join(json.dumps(line) + "\n" for line in lines), encoding="utf-8")
        self.assertEqual(translations.import_work([self.work, later], self.root), [])
        strings = json.loads(self.catalog.read_text(encoding="utf-8"))["strings"]
        self.assertEqual(strings["Gone"]["localizations"]["de"], unit("Entfernt"))

    def test_a_changed_text_keeps_the_old_translation_aside(self):
        translations.export(self.work, self.root)
        self.fill("de", "Gone", "Weg", status="checked")
        self.write({**STRINGS, "Gone": {"comment": "A state of a disk."}})
        translations.export(self.work, self.root)
        line = self.lines("de")["Gone"]
        self.assertEqual((line["status"], line["translation"], line["previous"]), ("changed", "", "Weg"))

    def stale(self):
        return translations.stale(self.root)

    def import_german(self, **filled):
        translations.export(self.work, self.root)
        for key, translation in filled.items():
            self.fill("de", key, translation)
        self.assertEqual(translations.import_work(self.work, self.root), [])

    def test_the_import_records_the_english_and_a_changed_one_is_noticed(self):
        self.import_german(Gone="Weg")
        self.assertEqual(self.stale(), [])
        strings = json.loads(self.catalog.read_text(encoding="utf-8"))["strings"]
        strings["Gone"]["localizations"]["en"] = unit("Left")
        self.write(strings)
        self.assertIn("English changed", self.stale()[0])

    def test_a_plural_form_that_changed_is_noticed(self):
        self.import_german(**{"%lld files": {"one": "%lld Datei", "other": "%lld Dateien"}})
        strings = json.loads(self.catalog.read_text(encoding="utf-8"))["strings"]
        strings["%lld files"]["localizations"]["en"] = plural(one="%lld document", other="%lld files")
        self.write(strings)
        self.assertIn("English changed", self.stale()[0])

    def test_english_inside_substitutions_counts(self):
        translations.export(self.work, self.root)
        substitutions = self.lines("de")["%@, average of %lld"]["substitutions"]
        substitutions["count"]["translation"] = {"one": "%arg", "other": "%arg"}
        self.fill("de", "%@, average of %lld", "%1$@, Mittel aus %2$#@count@", substitutions=substitutions)
        self.assertEqual(translations.import_work(self.work, self.root), [])
        strings = json.loads(self.catalog.read_text(encoding="utf-8"))["strings"]
        english = strings["%@, average of %lld"]["localizations"]["en"]["substitutions"]["count"]
        english.update(plural(one="%arg sensor", other="%arg sensors"))
        self.write(strings)
        self.assertIn("English changed", self.stale()[0])
        self.assertIn("English changed", translations.import_work(self.work, self.root)[0])
        translations.export(self.work, self.root)
        self.assertEqual(self.lines("de")["%@, average of %lld"]["status"], "changed")

    def test_a_state_that_is_not_translated_is_noticed(self):
        self.import_german(Gone="Weg")
        strings = json.loads(self.catalog.read_text(encoding="utf-8"))["strings"]
        strings["Gone"]["localizations"]["de"] = unit("Weg", state="needs_review")
        self.write(strings)
        self.assertIn("needs_review", self.stale()[0])

    def test_info_plist_and_a_symbolic_key(self):
        info = self.root / "App/Gauge/InfoPlist.xcstrings"
        info.parent.mkdir(parents=True)
        def write(english):
            data = json.loads(info.read_text(encoding="utf-8")) if info.exists() else {
                "sourceLanguage": "en", "version": "1.0", "strings": {"NSUsageDescription": {"localizations": {}}}}
            data["strings"]["NSUsageDescription"]["localizations"]["en"] = unit(english)
            info.write_text(translations.dump(data, "\n"), encoding="utf-8")
        write("Only for the name.")
        self.import_german(NSUsageDescription="Nur fuer den Namen.")
        self.assertEqual(self.stale(), [])
        write("Only for the network's name.")
        self.assertIn("NSUsageDescription", self.stale()[0])

    def test_a_renamed_key_has_no_record_and_the_import_says_the_old_one_is_gone(self):
        self.import_german(Gone="Weg")
        strings = json.loads(self.catalog.read_text(encoding="utf-8"))["strings"]
        strings["Left"] = strings.pop("Gone")
        self.write(strings)
        self.assertIn("no record", self.stale()[0])
        gone = []
        self.assertEqual(translations.import_work(self.work, self.root, gone=gone), [])
        self.assertEqual(len(gone), 1)
        self.assertIn("'Gone'", gone[0])

    def changed_english(self):
        """German is in the catalog, and the English has changed since."""
        self.import_german(Gone="Weg")
        strings = json.loads(self.catalog.read_text(encoding="utf-8"))["strings"]
        strings["Gone"]["localizations"]["en"] = unit("Left")
        self.write(strings)

    def assert_still_to_translate(self, work):
        line = {found["key"]: found for found in translations.read_work(work / "de.jsonl")}["Gone"]
        self.assertEqual((line["status"], line["translation"], line["previous"]), ("changed", "", "Weg"))
        self.assertEqual(translations.import_work(work, self.root), [])
        self.assertIn("English changed", self.stale()[0])

    def test_an_export_to_a_new_folder_does_not_pass_an_old_translation_off_as_new(self):
        self.changed_english()
        translations.export(self.root / "fresh", self.root)
        self.assert_still_to_translate(self.root / "fresh")

    def test_an_export_of_what_is_new_does_not_either(self):
        self.changed_english()
        translations.export(self.root / "later", self.root, since=self.work)
        self.assert_still_to_translate(self.root / "later")


if __name__ == "__main__":
    unittest.main()
