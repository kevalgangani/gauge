#!/usr/bin/env python3
"""Checks the translations of the seven languages, as nobody here can read them.

    python3 scripts/check-translations.py                     what the catalogs have (lint runs this)
    python3 scripts/check-translations.py --complete          before a release: nothing may be missing
    python3 scripts/check-translations.py --work DIR          the working files, before they are imported
    ... --language de                                         one language only

Failures make it exit 1; warnings are for a person or a second translator to look at. A failure that is
right as it is goes into scripts/translation-exceptions.csv: language ("*" for all), rule, English, reason.
The rule is the one in the finding's brackets; for a plural text left in English it names the form, "same:one".
A translation in a catalog also fails when it isn't "translated". A missing translation, and one whose English
has changed since, are warnings, as somebody who adds a text can't write seven translations; with --complete
they fail too.
While no catalog has a translation, there is nothing to check.
"""
import argparse
import csv
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

import translation_menus  # noqa: E402
import translation_rules as rules  # noqa: E402
import translations  # noqa: E402

EXCEPTIONS = "scripts/translation-exceptions.csv"
GLOSSARY = "translation/glossary.csv"


def read_exceptions(path):
    """{(language, rule, English)} of the findings that are right as they are."""
    if not path.exists():
        return set()
    rows = list(csv.DictReader(path.read_text(encoding="utf-8").splitlines()))
    unreasoned = [row["english"] for row in rows if not (row["reason"] or "").strip()]
    if unreasoned:
        sys.exit("%s: no reason given for %s" % (path.name, ", ".join(map(repr, unreasoned))))
    return {(row["language"], row["rule"], row["english"]) for row in rows}


def _bare_term(text):
    return re.sub(r"\s*[(（].*?[)）]", "", text).strip(" …\u00a0")


def read_glossary(path, language):
    """{English term: the words the glossary gives for it}, longest term first."""
    if not path.exists():
        return {}
    terms = {}
    for row in csv.DictReader(path.read_text(encoding="utf-8-sig").splitlines()):
        english, word = _bare_term(row["term"]), _bare_term(row[language])
        if english and word and not re.search(r"\d", english):
            terms.setdefault(english.casefold(), set()).add(word.casefold())
    return dict(sorted(terms.items(), key=lambda item: -len(item[0])))


def english_of(line):
    english = line["english"]
    return english["other"] if isinstance(english, dict) else english


def glossary(line, terms):
    """A glossary term in the English whose word the translation lacks; inflection makes this a warning."""
    english = english_of(line).casefold()
    have = " ".join(value for _, value in rules.pairs(line)).casefold()
    findings = []
    for term, words in terms.items():
        pattern = r"(?<![\w-])%s(?:e?s)?(?![\w-])" % re.escape(term)
        if have.strip() and re.search(pattern, english):
            # A longer term stands for the shorter ones inside it.
            english = re.sub(pattern, " | ", english)
            if not any(word in have for word in words):
                findings.append(rules.warn("glossary", "%r should be %s" % (term, " or ".join(sorted(words)))))
    return findings


def _said(line):
    """A line's translation as one value to compare."""
    value = [line["translation"], line.get("substitutions", {})]
    return json.dumps(value, ensure_ascii=False, sort_keys=True).casefold()


def consistency(lines):
    """The same English with the same comment said in two ways; findings as (line, finding)."""
    first, findings = {}, []
    for line in lines:
        key = (json.dumps(line["english"], sort_keys=True), line["comment"])
        other = first.setdefault(key, line)
        if _said(other) != _said(line):
            findings.append((line, rules.fail("consistency", "%r is %s here and %s in %s" % (
                english_of(line), line["translation"], other["translation"], translations.module(other["catalog"])))))
    return findings


def same_name(lines, menus):
    """Two English texts that become one translation: in a menu a failure, else in a catalog a warning."""
    by_name = {(translations.module(line["catalog"]), line["key"]): line for line in lines}
    groups = [("fail", name, [by_name[item] for item in items if item in by_name]) for name, items in menus]
    groups += [("warn", "the %s catalog" % module, [line for (owner, _), line in by_name.items() if owner == module])
               for module in dict.fromkeys(owner for owner, _ in by_name)]
    findings, reported = [], set()
    for severity, name, members in groups:
        first = {}
        for line in members:
            said = line["translation"]
            if not isinstance(said, str) or not said.strip():
                continue
            other = first.setdefault(said.casefold(), line)
            pair = (other["key"], line["key"])
            if english_of(other).casefold() != english_of(line).casefold() and pair not in reported:
                reported.add(pair)
                finding = (severity, "menu", "%r and %r are both %r in %s" % (
                    english_of(other), english_of(line), said, name))
                findings.append((line, finding))
    return findings


def untranslated(line):
    """Whether nothing at all is filled in; some plural forms without the others are a mistake."""
    said = [value for _, value in rules.pairs(line)]
    return not any(value.strip() for value in said)


def check_language(lines, language, terms, menus=None):
    """Every finding of one language's lines, as (line, finding); a line without a translation has one."""
    translated = [line for line in lines if not untranslated(line)]
    findings = [(line, rules.fail("missing", "no translation")) for line in lines if untranslated(line)]
    findings += [(line, finding) for line in translated
                 for finding in rules.check_line(line, language) + glossary(line, terms)]
    findings += consistency(translated)
    findings += same_name(translated, translation_menus.MENUS if menus is None else menus)
    return findings


def soften(findings, changed):
    """What an addition or a change of the English leaves to whoever translates it, as warnings: a missing
    translation, and how one of other English is worded. Its placeholders and plural forms still count."""
    def left(line, severity, rule):
        other_english = (line["catalog"], line["key"]) in changed
        return severity == "fail" and (rule == "missing" and untranslated(line)
                                       or other_english and rule not in ("placeholders", "plural", "missing"))

    return [(line, ("warn" if left(line, severity, rule) else severity, rule, message))
            for line, (severity, rule, message) in findings]


def report(language, findings, exceptions):
    """Prints the findings that aren't excepted, and returns how many failures and warnings they are."""
    counts = {"fail": 0, "warn": 0}
    for line, (severity, rule, message) in findings:
        if {(language, rule, english_of(line)), ("*", rule, english_of(line))} & exceptions:
            continue
        counts[severity] += 1
        print("%s %s %s %r [%s] %s" % (
            severity.upper(), language, translations.module(line["catalog"]), line["key"], rule, message))
    return counts["fail"], counts["warn"]


def print_longest(lines, language, count=10):
    """The translations that grew most against their English, of those no room is named for."""
    grown = []
    for line in lines:
        taken, english = rules.longest(line)
        if not line["room"] and english >= 6 and taken > english:
            grown.append((taken / english, taken, english, translations.module(line["catalog"]), line["key"]))
    for ratio, taken, english, module, key in sorted(grown, reverse=True)[:count]:
        print("LONG %s %s %r: %d characters for %d (%.1f times)" % (language, module, key, taken, english, ratio))


def lines_to_check(root, work, only):
    """{language: lines} of what there is to check."""
    languages = [only] if only else list(translations.LANGUAGES)
    if work:
        lines = {language: translations.read_folders(work, language) for language in languages}
        return {language: found for language, found in lines.items() if found}
    lines = {language: translations.records(language, root) for language in translations.LANGUAGES}
    if not any(line["status"] == "translated" for language in lines.values() for line in language):
        return {}
    return {language: lines[language] for language in languages}


def main(arguments, root=translations.ROOT):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--work", type=pathlib.Path, action="append",
                        help="check the working files of this folder; a second one's lines stand for the first's")
    parser.add_argument("--language", choices=list(translations.LANGUAGES))
    parser.add_argument("--glossary", type=pathlib.Path, default=root / GLOSSARY)
    parser.add_argument("--complete", action="store_true",
                        help="fail on a missing translation and on changed English too, as a release must")
    parsed = parser.parse_args(arguments)
    checked = lines_to_check(root, parsed.work, parsed.language)
    if not checked and not parsed.work and translations.read_sources(root):
        print("FAIL no catalog has a translation, though %s records some." % translations.SOURCES)
        return 1
    if not checked:
        print("Translations: none yet.")
        return 0
    if not parsed.glossary.exists():
        print("Translations: no glossary at %s, its words aren't checked." % parsed.glossary)
    exceptions = read_exceptions(root / EXCEPTIONS)
    failures = warnings = 0
    outdated = [] if parsed.work else list(translations.outdated(root))
    for language, lines in checked.items():
        terms = read_glossary(parsed.glossary, language)
        findings = check_language(lines, language, terms)
        if not parsed.complete:
            findings = soften(findings, {(catalog, key) for other, catalog, key, why in outdated
                                         if other == language and why == translations.ENGLISH_CHANGED})
        failed, warned = report(language, findings, exceptions)
        print_longest(lines, language)
        failures, warnings = failures + failed, warnings + warned
    # Exceptions don't reach these: a translation of other English is never right as it is.
    for language, catalog, key, why in outdated:
        if parsed.language in (None, language):
            fails = parsed.complete or why != translations.ENGLISH_CHANGED
            print("%s %s: %s %r: %s" % ("FAIL" if fails else "WARN", language, translations.module(catalog), key, why))
            failures, warnings = failures + fails, warnings + (not fails)
    print("Translations: %d failures and %d warnings in %d languages." % (failures, warnings, len(checked)))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
