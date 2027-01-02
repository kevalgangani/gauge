"""Each rule of check-translations.py on a wrong translation made up for it, and on a right one."""
import contextlib
import importlib.util
import io
import json
import pathlib
import plistlib
import re
import shutil
import tempfile
import unittest

import translation_menus
import translation_rules as rules
import translations

_SPEC = importlib.util.spec_from_file_location(
    "check_translations", pathlib.Path(__file__).with_name("check-translations.py"))
check = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(check)

N = "\u00a0"


def line(english, translation, comment="", key=None, module="SomeFeature", **more):
    plural = isinstance(english, dict)
    return {
        "catalog": "Packages/GaugeKit/Sources/%s/Resources/Localizable.xcstrings" % module,
        "key": key or (english["other"] if plural else english), "english": english, "comment": comment,
        "plural": plural, "room": translations._room(comment), "translation": translation,
        "status": "translated", **more,
    }


FILES = {"one": "%lld file", "other": "%lld files"}


class RuleTests(unittest.TestCase):
    def found(self, rule, language, english, translation, **more):
        return [(severity, name) for severity, name, _ in rule(line(english, translation, **more), language)]

    def wrong(self, rule, name, *cases):
        for language, english, translation in cases:
            with self.subTest(language=language, translation=translation):
                self.assertIn(("fail", name), self.found(rule, language, english, translation))

    def right(self, *cases):
        for language, english, translation in cases:
            with self.subTest(language=language, translation=translation):
                self.assertEqual(check.rules.check_line(line(english, translation), language), [])

    def test_nothing_is_missing(self):
        self.wrong(rules.shape, "missing", ("de", "Quit", ""), ("fr", FILES, {"one": "a", "many": "", "other": "b"}))

    def test_plural_forms_are_those_of_the_language(self):
        self.wrong(
            rules.shape, "plural",
            ("fr", FILES, {"one": "%lld a", "other": "%lld b"}),
            ("ja", FILES, {"one": "%lld a", "other": "%lld a"}),
            ("de", FILES, "%lld Dateien"),
            ("de", "Quit", {"one": "a", "other": "b"}))
        self.right(("ja", FILES, {"other": "%lld個"}), ("de", FILES, {"one": "%lld Datei", "other": "%lld Dateien"}))

    def test_nothing_is_left_in_english(self):
        self.wrong(rules.same, "same", ("de", "Quit Gauge", "Quit Gauge"))
        self.wrong(rules.same, "same:other", ("ja", FILES, {"other": "%lld files"}))
        self.assertEqual(self.found(rules.same, "ja", "Quit Gauge", "Quit the Gauge"), [("warn", "same")])
        self.assertEqual(self.found(rules.same, "de", "%@, %@", "%@, %@"), [])

    def test_each_plural_form_is_held_against_both_english_ones(self):
        """The English plural is left in the form for one as easily as the singular, and the other way round."""
        self.wrong(rules.same, "same:one", ("de", FILES, {"one": "%lld file", "other": "%lld Dateien"}))
        self.wrong(rules.same, "number", ("de", FILES, {"one": "%lld files", "other": "%lld Dateien"}),
                   ("de", FILES, {"one": "%lld Datei", "other": "%lld file"}), ("ja", FILES, {"other": "%lld file"}))
        part = {"count": {"english": FILES, "translation": {"one": "%lld files", "other": "%lld files"}}}
        found = rules.same(line("%1$@: %2$#@count@", "%1$@: %2$#@count@", substitutions=part), "de")
        self.assertEqual([name for _, name, _ in found], ["number", "same:other"])

    def test_an_exception_excuses_only_the_form_it_names(self):
        """Portuguese says "item" too, but not "items"."""
        items = {"one": "%lld item", "other": "%lld items"}

        def failures(one, other, rule):
            text = line(items, {"one": one, "many": "%lld de itens", "other": other})
            with contextlib.redirect_stdout(io.StringIO()):
                return check.report("pt-BR", check.check_language([text], "pt-BR", {}), {("pt-BR", rule, "%lld items")})

        self.assertEqual(failures("%lld item", "%lld itens", "same:one"), (0, 0))
        self.assertEqual(failures("%lld item", "%lld items", "same:one"), (1, 0))
        self.assertEqual(failures("%lld items", "%lld itens", "same:one"), (1, 0))
        self.assertEqual(failures("%lld item", "%lld itens", "same"), (1, 0))

    def test_placeholders_stay(self):
        self.wrong(
            rules.placeholders, "placeholders",
            ("de", "Back to %@", "Zurück"),
            ("de", "%lld windows", "%d Fenster"),
            ("de", "%@ of %@", "%@ von %@"),
            ("de", "%@ of %lld", "%lld von %@"),
            ("de", "%@ of %lld", "%1$@ von %lld"),
            ("de", "Battery {n}", "Batterie n"),
            ("de", "**%@** now", "%@ jetzt"),
            ("de", "See [Options](tab:options).", "Siehe [Optionen](tab:other)."),
            ("de", "%lld ms", "%lld ms, 5 % mehr"),
            ("hi", FILES, {"one": "फ़ाइल", "other": "%lld फ़ाइलें"}))
        for translation in ("%2$lld in %1$@", "%1$@: %2$lld"):
            self.assertEqual(self.found(rules.placeholders, "de", "%@ of %lld", translation), [])
        self.assertEqual(self.found(rules.placeholders, "de", "%@ of %@", "%2$@ von %1$@"), [])

    def test_each_plural_form_is_held_against_the_english_of_its_number(self):
        """A form takes the number where the English form does, and not where it says it in words."""
        moved = {"one": "The selected file goes into it.", "other": "The %lld selected files go into it."}
        self.right(
            ("de", moved, {"one": "Die ausgewählte Datei kommt hinein.", "other": "Die %lld Dateien kommen hinein."}),
            ("fr", moved, {"one": "Le fichier y va.", "many": "Les %lld fichiers y vont.",
                           "other": "Les %lld fichiers y vont."}),
            ("ja", moved, {"other": "%lld項目が入ります。"}))
        self.wrong(
            rules.placeholders, "placeholders",
            ("de", moved, {"one": "%lld Datei kommt hinein.", "other": "Die %lld Dateien kommen hinein."}),
            ("de", moved, {"one": "Die Datei kommt hinein.", "other": "Die Dateien kommen hinein."}),
            ("fr", moved, {"one": "Le fichier y va.", "many": "Les fichiers y vont.",
                           "other": "Les %lld fichiers y vont."}))
        part = {"count": {"english": {"one": "a file", "other": "%arg files"},
                          "translation": {"one": "eine Datei", "other": "%arg Dateien"}}}
        text = line("%1$@: %2$#@count@", "%1$@: %2$#@count@", substitutions=part)
        self.assertEqual(rules.placeholders(text, "de"), [])

    def test_substitution_keeps_its_arg(self):
        part = {"count": {"english": {"one": "%arg", "other": "%arg"}, "translation": {"one": "n", "other": "%arg"}}}
        found = rules.placeholders(line("%1$@: %2$#@count@", "%1$@: %2$#@count@", substitutions=part), "de")
        self.assertEqual(found[0][1], "placeholders")

    def test_typography(self):
        self.wrong(
            rules.typography, "typography",
            ("de", "Loading…", "Lädt..."),
            ("de", "Loading…", "Lädt…"),
            ("de", "Quit “%@”", "„%@” beenden"),
            ("de", "%@ GB", "%@ GB"),
            ("de", "A state", "Ein  Zustand"),
            ("es", "Quit “%@”", "Salir de «%@»"),
            ("es", "%lld%% used", "%lld%% usado"),
            ("fr", "Time: %@", "Durée : %@"),
            ("fr", "Quit?", "Quitter?"),
            ("fr", "Quit “%@”", f"Quitter «%@»"),
            ("fr", "An app", f"L'app"),
            ("fr", "%@ W", "%@ W"),
            ("pt-BR", "%lld%% used", "%lld %% usado"),
            ("pt-BR", "%@ GB", "%@GB"),
            ("hi", "It is on.", "यह चालू है."),
            ("hi", "Turn off Wi-Fi.", "बंद करें Wi-Fi।"),
            ("hi", "Time: %@", "समय: %@"),
            ("ja", "It is on.", "オンです."),
            ("ja", "Open Settings", "設定 open"),
            ("ja", "Quit now?", "終了しますか？"),
            ("zh-Hans", "On, off", "开,关"),
            ("zh-Hans", "Open Gauge", "打开 Gauge"),
            ('de', 'The "a" key', 'Die "a"-Taste'))
        self.right(
            ("de", "Loading…", f"Lädt{N}…"), ("de", "Quit “%@”", "„%@“ beenden"), ("de", "%@ GB", f"%@{N}GB"),
            ("fr", "Time: %@", f"Durée{N}: %@"), ("fr", "Quit “%@”?", f"Quitter «{N}%@{N}»{N}?"),
            ("fr", "%lld%% at 2:15", f"%lld{N}%% à 2:15"), ("es", "%lld%% used", f"%lld{N}%% usado"),
            ("pt-BR", "%lld%% used", "%lld%% usado"), ("hi", "It is on.", "यह चालू है।"),
            ("hi", "Time left: %@", "शेष समय : %@"), ("ja", "It is on.", "オンです。"),
            ("zh-Hans", "Open Gauge", "打开Gauge"), ("zh-Hans", "On, off.", "开，关。"))

    def test_a_translation_ends_like_the_english(self):
        self.wrong(
            rules.typography, "ending",
            ("de", "Quit", "Beenden."), ("de", "It is on.", "Es ist an"), ("es", "Name:", "Nombre"),
            ("ja", "Loading…", "読み込み中"), ("zh-Hans", "Quit?", "退出。"))
        self.right(("es", "Left", "Izq."), ("es", "Right", "Der."), ("es", "Pages", "Págs."),
                   ("pt-BR", "Temperature", "Temp."), ("fr", "Down", "Récep."))
        self.right(("de", "Hours", "Std."), ("ja", "Name:", "名前:"), ("zh-Hans", "It is on (all).", "开启（全部）。"))

    def test_one_form_of_address(self):
        self.wrong(
            rules.address, "address",
            ("de", "Your Mac", "Dein Mac, wenn Sie wollen"), ("de", "Open it", "Öffnen Sie es"),
            ("es", "You can", "Usted puede"), ("fr", "You can", "Tu peux"), ("pt-BR", "You can", "Tu podes"),
            ("hi", "You can", "तुम कर सकते हो"), ("zh-Hans", "You can", "您可以"))
        self.assertEqual(self.found(rules.address, "de", "It is on.", "Sie ist an."), [("warn", "address")])
        self.right(("hi", "Crores", "करोड़"), ("fr", "Total", "Totalité"), ("es", "You can", "Puedes"))

    def test_a_text_fits_the_room_of_its_comment(self):
        comment = "A label. Room for about 10 characters."
        self.assertEqual(self.found(rules.room, "de", "Quit", "Beenden!!!!", comment=comment), [("warn", "room")])
        self.assertEqual(self.found(rules.room, "de", "Quit", "Vollständig beenden", comment=comment),
                         [("fail", "room")])
        self.assertEqual(self.found(rules.room, "ja", "Quit", "終了終了終了終", comment=comment), [("fail", "room")])
        self.assertEqual(self.found(rules.room, "hi", "Quit", "बंद करें", comment=comment), [])


class AcrossTextsTests(unittest.TestCase):
    def test_the_same_english_and_comment_is_said_one_way(self):
        lines = [line("Quit", "Beenden", "A button."), line("Quit", "Verlassen", "A button.", module="Other"),
                 line("Quit", "Ende", "A state.")]
        self.assertEqual([found[1] for _, found in check.consistency(lines)], ["consistency"])

    def test_two_choices_of_a_menu_have_two_names(self):
        lines = [line("Never", "Nie", module="One"), line("Off", "nie", module="Two")]
        menus = [("Limit", [("One", "Never"), ("Two", "Off")])]
        self.assertEqual([found[:2] for _, found in check.same_name(lines, menus)], [("fail", "menu")])
        together = [line("Never", "Nie"), line("Off", "Nie")]
        self.assertEqual([found[:2] for _, found in check.same_name(together, [])], [("warn", "menu")])

    def test_every_choice_of_a_menu_is_a_text_of_its_catalog(self):
        have = {(translations.module(found["catalog"]), found["key"]) for found in translations.records("de")}
        for name, items in translation_menus.MENUS:
            self.assertEqual([item for item in items if item not in have], [], name)

    def test_a_missing_glossary_word_is_reported_and_not_failed(self):
        folder = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, folder)
        path = folder / "glossary.csv"
        path.write_text("term,de\nMemory,Speicher\nMemory pressure,Speicherdruck\nDisk (short),Disk\n",
                        encoding="utf-8")
        terms = check.read_glossary(path, "de")
        self.assertEqual(check.glossary(line("Memory pressure", "Speicherdruck"), terms), [])
        found = check.glossary(line("Disks and memory", "Platten und Arbeitsplatz"), terms)
        self.assertEqual([finding[:2] for finding in found], [("warn", "glossary")] * 2)


class ProjectTests(unittest.TestCase):
    def test_the_app_and_the_project_name_every_language(self):
        languages = ["en", *translations.LANGUAGES]
        info = plistlib.loads((translations.ROOT / "App/Gauge/Info.plist").read_bytes())
        self.assertEqual(info["CFBundleLocalizations"], languages)
        project = (translations.ROOT / "App/Gauge.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
        regions = re.search(r"knownRegions = \((.*?)\);", project, re.S).group(1)
        self.assertEqual([region.strip(' \t\n"') for region in regions.split(",") if region.strip()], ["Base", *languages])


class CommandTests(unittest.TestCase):
    def setUp(self):
        self.root = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        self.catalog = self.root / "Packages/GaugeKit/Sources/SomeFeature/Resources/Localizable.xcstrings"
        self.catalog.parent.mkdir(parents=True)
        (self.root / "scripts").mkdir()

    def run_check(self, localizations, exceptions="", recorded="Quit Gauge", arguments=(), state="translated"):
        entry = {"comment": "A button.", "localizations": {
            language: {"stringUnit": {"state": state, "value": value}}
            for language, value in localizations.items()}}
        self.catalog.write_text(json.dumps({"strings": {"Quit Gauge": entry}}), encoding="utf-8")
        catalog = self.catalog.relative_to(self.root).as_posix()
        if localizations:
            translations.write_sources(
                self.root, {(catalog, "Quit Gauge", language): recorded for language in localizations})
        (self.root / check.EXCEPTIONS).write_text("language,rule,english,reason\n" + exceptions, encoding="utf-8")
        with contextlib.redirect_stdout(io.StringIO()) as printed:
            status = check.main(list(arguments), self.root)
        return status, printed.getvalue()

    def test_nothing_to_check_while_nothing_is_translated(self):
        self.assertEqual(self.run_check({})[0], 0)

    def test_translations_that_were_recorded_may_not_all_be_gone(self):
        catalog = self.catalog.relative_to(self.root).as_posix()
        translations.write_sources(self.root, {(catalog, "Quit Gauge", "de"): "Quit Gauge"})
        status, printed = self.run_check({})
        self.assertEqual(status, 1)
        self.assertIn("no catalog has a translation", printed)

    def test_a_missing_translation_fails_only_with_complete(self):
        """Somebody who adds an English text can't write seven translations of it."""
        status, printed = self.run_check({"de": "Gauge beenden"})
        self.assertEqual(status, 0)
        self.assertEqual(printed.count("WARN"), printed.count("[missing]"))
        self.assertEqual(printed.count("[missing]"), 6)
        status, printed = self.run_check({"de": "Gauge beenden"}, arguments=["--complete"])
        self.assertEqual(status, 1)
        self.assertEqual(printed.count("[missing]"), 6)

    def test_changed_english_fails_only_with_complete_whatever_the_exceptions_say(self):
        everywhere = dict.fromkeys(translations.LANGUAGES, "Quit Gauge")
        excepted = "*,same,Quit Gauge,A name\n*,ending,Quit Gauge,no\n"
        status, printed = self.run_check(everywhere, excepted, "Quit")
        self.assertEqual(status, 0)
        self.assertEqual(printed.count("the English changed"), 7)
        status, printed = self.run_check(everywhere, excepted, "Quit", arguments=["--complete"])
        self.assertEqual(status, 1)
        self.assertEqual(printed.count("FAIL"), 7)

    def test_rules_about_wording_wait_until_changed_english_is_translated_again(self):
        """Left in English, or ending unlike the new English, which the old translation was not made from."""
        everywhere = dict.fromkeys(translations.LANGUAGES, "Quit Gauge")
        self.assertEqual(self.run_check(everywhere, recorded="Quit")[0], 0)

    def test_placeholders_and_states_fail_without_complete(self):
        everywhere = dict.fromkeys(translations.LANGUAGES, "Quit %@")
        status, printed = self.run_check(everywhere, recorded="Quit")
        self.assertEqual(status, 1)
        self.assertIn("[placeholders]", printed)
        everywhere = dict.fromkeys(translations.LANGUAGES, "Quit Gauge")
        excepted = "*,same,Quit Gauge,A name\n*,ending,Quit Gauge,no\n"
        status, printed = self.run_check(everywhere, excepted, state="needs_review")
        self.assertEqual(status, 1)
        self.assertEqual(printed.count("its state is needs_review"), 7)

    def test_a_release_asks_for_every_translation(self):
        command = "python3 scripts/check-translations.py --complete"
        workflow = (translations.ROOT / ".github/workflows/release.yml").read_text(encoding="utf-8")
        self.assertIn(command, workflow)
        releasing = (translations.ROOT / "docs/RELEASING.md").read_text(encoding="utf-8")
        steps = releasing.split("## 2. Making a release", 1)[1]
        self.assertIn(command, steps.split("\n2. ", 1)[0])

    def test_an_exception_needs_a_reason_and_then_counts(self):
        everywhere = dict.fromkeys(translations.LANGUAGES, "Quit Gauge")
        self.assertEqual(self.run_check(everywhere, "*,same,Quit Gauge,A name\n*,ending,Quit Gauge,no\n")[0], 0)
        with self.assertRaises(SystemExit):
            self.run_check(everywhere, "*,same,Quit Gauge,\n")


if __name__ == "__main__":
    unittest.main()
