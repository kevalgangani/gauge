#!/usr/bin/env python3
"""Tests for check-texts.py: one per kind of mistake it is there to catch."""
import importlib.util
import json
import pathlib
import tempfile
import unittest

_spec = importlib.util.spec_from_file_location("check_texts", pathlib.Path(__file__).with_name("check-texts.py"))
check_texts = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check_texts)


def entry(comment="Title of a tile.", **more):
    return dict(more, **({"comment": comment} if comment else {}))


class CheckTextsTests(unittest.TestCase):
    def problems(self, source, strings, name="View.swift"):
        with tempfile.TemporaryDirectory() as folder:
            module = pathlib.Path(folder, "SomeFeature")
            (module / "Resources").mkdir(parents=True)
            (module / "Resources/Localizable.xcstrings").write_text(json.dumps({"strings": strings}))
            (module / name).write_text(source)
            return check_texts.check_module(module)

    def assert_one(self, problems, *parts):
        self.assertEqual(len(problems), 1, problems)
        for part in parts:
            self.assertIn(part, problems[0])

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
        let kind = "Mouse" // not a text: the report's word
        #Preview("Loading, light") { View() }
        // "A comment"
        '''
        self.assertEqual(self.problems(source, {}), [])

    def test_a_multiline_text_is_read_as_the_compiler_reads_it(self):
        source = 'Text("""\n    One sentence \\\n    over two lines.\n    """, bundle: .module)'
        self.assertEqual(self.problems(source, {"One sentence over two lines.": entry()}), [])


if __name__ == "__main__":
    unittest.main()
