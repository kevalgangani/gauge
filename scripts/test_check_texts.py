#!/usr/bin/env python3
"""Tests for check-texts.py: one per kind of mistake it is there to catch."""
import importlib.util
import json
import pathlib
import plistlib
import tempfile
import unittest

_spec = importlib.util.spec_from_file_location("check_texts", pathlib.Path(__file__).with_name("check-texts.py"))
check_texts = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check_texts)


def entry(comment="Title of a tile.", **more):
    return dict(more, **({"comment": comment} if comment else {}))


class CheckTextsTests(unittest.TestCase):
    def problems(self, source, strings, name="View.swift", later=(), catalog="Resources/Localizable.xcstrings", files=None):
        with tempfile.TemporaryDirectory() as folder:
            module = pathlib.Path(folder, "SomeFeature")
            (module / "Resources").mkdir(parents=True)
            (module / catalog).write_text(json.dumps({"strings": strings}))
            (module / name).write_text(source)
            for path, text in (files or {}).items():
                (module / path).write_text(text)
            return check_texts.check_module(module, later=later)

    def assert_one(self, problems, *parts):
        self.assertEqual(len(problems), 1, problems)
        for part in parts:
            self.assertIn(part, problems[0])

    def test_a_module_with_a_view_is_checked_though_it_has_no_catalog(self):
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder) / "Row.swift"
            path.write_text("import Foundation\n", encoding="utf-8")
            self.assertFalse(check_texts.has_texts(path.parent))
            path.write_text("import SwiftUI\n", encoding="utf-8")
            self.assertTrue(check_texts.has_texts(path.parent))

    def test_a_text_in_a_view_that_is_not_in_the_catalog_fails(self):
        self.assert_one(self.problems('Text("now", bundle: .module)', {}), "View.swift:1", "not in the catalog", "now")

    def test_a_text_given_without_a_wrapper_that_is_not_in_the_catalog_fails(self):
        self.assert_one(self.problems('tile(title: "Health")', {}), "not in the catalog", "Health")

    def test_a_catalog_text_nobody_uses_fails(self):
        self.assert_one(self.problems("", {"Gone": entry()}), "not used", "Gone")

    def test_a_catalog_text_without_a_comment_fails(self):
        self.assert_one(self.problems('Text("Load")', {"Load": entry(comment=None)}), "no comment", "Load")

    def test_a_number_without_plural_forms_fails(self):
        self.assert_one(self.problems(r'Text("\(count) files")', {"%lld files": entry()}), "plural", "%lld files")

    def test_a_number_with_plural_forms_passes(self):
        strings = {"%lld files": entry(localizations={"en": {"variations": {"plural": {}}}})}
        self.assertEqual(self.problems(r'Text("\(count) files")', strings), [])

    def test_a_key_with_its_own_english_value_is_found_by_its_key(self):
        source = 'String(localized: "Normal size", defaultValue: "Normal", bundle: .module)'
        english = {"en": {"stringUnit": {"state": "translated", "value": "Normal"}}}
        self.assertEqual(self.problems(source, {"Normal size": entry(localizations=english)}), [])
        self.assert_one(self.problems(source, {"Normal size": entry()}), "English", "Normal size")

    def test_names_logs_symbols_and_previews_are_not_texts(self):
        source = '''
        let id = "gauge.cpu"
        let image = Image(systemName: "checkmark")
        let api = "CGSNewConnection"
        Self.logger.error("Power report failed: \\(error)")
        let log = FailureTransitionLog(category: "memory", subject: "Swap usage")
        Text(verbatim: "Total")
        throw StorageError.capacityUnavailable(mountPoint: "/", reason: "no root file system mounted")
        let kind = "Mouse" // not a text: the report's word
        #Preview("Loading, light") { View() }
        // "A comment"
        '''
        self.assertEqual(self.problems(source, {}), [])

    def test_a_mark_after_a_line_does_not_hide_the_next_lines_text(self):
        source = 'let kind = "Mouse"  // not a text: a key\nText("Gone missing")'
        self.assert_one(self.problems(source, {}), "Gone missing")

    def test_a_statement_for_a_database_is_not_a_text(self):
        source = '''
        run("SELECT name FROM clips WHERE id = ?")
        run("INSERT INTO clips(name) VALUES (?)")
        run("PRAGMA user_version = \\(version)")
        '''
        self.assertEqual(self.problems(source, {}), [])

    def test_a_text_that_starts_like_a_statement_is_one(self):
        self.assert_one(self.problems('row(title: "Select a disk")', {}), "Select a disk")
        self.assert_one(self.problems('row(title: "UPDATE available")', {}), "UPDATE available")
        self.assert_one(self.problems('Text("SELECT name FROM clips")', {}), "SELECT name")

    def test_an_entry_translators_skip_needs_no_use(self):
        kept = entry(shouldTranslate=False)
        self.assertEqual(self.problems("", {"%@": kept}), [])

    def test_a_multiline_text_is_read_as_the_compiler_reads_it(self):
        source = 'Text("""\n    One sentence \\\n    over two lines.\n    """, bundle: .module)'
        self.assertEqual(self.problems(source, {"One sentence over two lines.": entry()}), [])

    def test_the_apps_catalog_beside_its_sources_is_read(self):
        problems = self.problems('Text("Load")', {"Load": entry(comment=None)}, catalog="Localizable.xcstrings")
        self.assert_one(problems, "no comment", "Load")

    def test_a_file_left_for_later_is_not_checked_but_still_uses_its_texts(self):
        source = 'Text("Load"); Text("Not there")'
        self.assertEqual(self.problems(source, {"Load": entry(comment=None)}, name="Later.swift", later={"Later.swift"}), [])

    def test_a_label_named_in_a_json_table_is_a_text(self):
        table = {"Resources/Labels.json": json.dumps({"rules": [{"label": "Die {n}"}, {"label": ""}]})}
        self.assert_one(self.problems("", {}, files=table), "not in the catalog", "Die {n}")
        self.assertEqual(self.problems("", {"Die {n}": entry()}, files=table), [])

    def test_what_stops_the_program_says_is_not_a_text(self):
        source = 'fatalError("init(coder:) is not supported"); assertionFailure("Should not happen")'
        self.assertEqual(self.problems(source, {}), [])

    def test_a_reason_for_a_permission_needs_its_translatable_copy(self):
        with tempfile.TemporaryDirectory() as folder:
            app = pathlib.Path(folder)
            (app / "Info.plist").write_bytes(plistlib.dumps({"NSSomeUsageDescription": "Why.", "CFBundleName": "A"}))
            self.assert_one(check_texts.check_info_plist(app), "NSSomeUsageDescription", "not in")
            english = {"en": {"stringUnit": {"state": "translated", "value": "Other."}}}
            (app / "InfoPlist.xcstrings").write_text(
                json.dumps({"strings": {"NSSomeUsageDescription": entry(localizations=english)}}))
            self.assert_one(check_texts.check_info_plist(app), "NSSomeUsageDescription", "English")

            # The export adds the app's name and copyright line; they need a comment like any text.
            english["en"]["stringUnit"]["value"] = "Why."
            strings = {"NSSomeUsageDescription": entry(localizations=english), "CFBundleName": entry()}
            (app / "InfoPlist.xcstrings").write_text(json.dumps({"strings": strings}))
            self.assertEqual(check_texts.check_info_plist(app), [])
            strings["CFBundleName"] = {}
            (app / "InfoPlist.xcstrings").write_text(json.dumps({"strings": strings}))
            self.assert_one(check_texts.check_info_plist(app), "CFBundleName", "no comment")


if __name__ == "__main__":
    unittest.main()
