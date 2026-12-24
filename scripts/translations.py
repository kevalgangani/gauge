#!/usr/bin/env python3
"""Takes the texts from the String Catalogs to one working file per language, and the translations back.

    python3 scripts/translations.py export --work DIR    writes DIR/<code>.jsonl for the seven languages
    python3 scripts/translations.py import --work DIR    puts what DIR's files translate into the catalogs

One line of a working file is one text: what it is (catalog, key, english, comment, plural, placeholders, room)
and what to fill in (translation, note, status). A plural text has one translation per CLDR category of the
language. Exporting again keeps what was filled in; a text whose English or comment changed is marked
"changed" and its old translation moves to "previous". Import writes only filled translations, with state
"translated", and never touches English.
"""
import argparse
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

# The languages Gauge is translated into, with the plural categories CLDR gives each for whole numbers.
LANGUAGES = {
    "hi": ["one", "other"],
    "es": ["one", "many", "other"],
    "de": ["one", "other"],
    "fr": ["one", "many", "other"],
    "pt-BR": ["one", "many", "other"],
    "ja": ["other"],
    "zh-Hans": ["other"],
}

# A format specifier, "%%", a substitution's "%arg", or a placeholder of Gauge's own such as "{n}".
PLACEHOLDER = re.compile(r"%%|%arg|%(?:\d+\$)?(?:#@\w+@|[-+0-9.]*(?:lld|llu|ld|lu|lf|[@dfsu]))|\{\w+\}")
_ROOM = re.compile(r"[Rr]oom (?:is )?for about (\d+) characters(, may wrap onto two lines)?")


def catalogs(root=ROOT):
    """Every String Catalog of the app and the package, as paths from `root`."""
    found = list(root.glob("Packages/GaugeKit/Sources/*/Resources/*.xcstrings"))
    found += root.glob("App/Gauge/*.xcstrings")
    return sorted(path.relative_to(root).as_posix() for path in found)


def module(catalog):
    """The short name of a catalog: the module, "App" or "Info.plist"."""
    parts = catalog.split("/")
    if parts[0] == "App":
        return "Info.plist" if parts[-1] == "InfoPlist.xcstrings" else "App"
    return parts[-3]


def forms(localization):
    """What a localization of a catalog says: a text, or one for each plural category."""
    plural = localization.get("variations", {}).get("plural")
    if plural:
        return {category: form["stringUnit"]["value"] for category, form in plural.items()}
    return localization.get("stringUnit", {}).get("value", "")


def placeholders(text):
    return PLACEHOLDER.findall(text)


def _room(comment):
    found = _ROOM.search(comment)
    if not found:
        return None
    return int(found.group(1)) * (2 if found.group(2) else 1)


def record(catalog, key, entry, language):
    """The line of a working file for `key`, with the translation the catalog already has."""
    localizations = entry.get("localizations", {})
    source = localizations.get("en", {})
    english = forms(source) if source else key
    english = english or key
    comment = entry.get("comment", "")
    target = localizations.get(language, {})
    translated = forms(target) if target else ""
    plural = isinstance(english, dict)
    if plural and not (translated and isinstance(translated, str)):
        translated = _by_category(translated or {}, language)
    result = {
        "catalog": catalog, "key": key, "english": english, "comment": comment, "plural": plural,
        "placeholders": placeholders(english["other"] if plural else english), "room": _room(comment),
        "translation": translated, "note": "", "status": "translated" if target else "todo",
    }
    if "substitutions" in source:
        result["substitutions"] = {
            name: {
                "english": forms(substitution),
                "translation": _substitution(target, name, language),
            }
            for name, substitution in source["substitutions"].items()
        }
    return result


def _by_category(have, language):
    """A form for each category of `language`; what a catalog has beyond them stays, to be reported."""
    return {**dict.fromkeys(LANGUAGES[language], ""), **have}


def _substitution(target, name, language):
    have = target.get("substitutions", {}).get(name)
    return _by_category(forms(have) if have else {}, language)


def records(language, root=ROOT):
    """Every text to translate into `language`, in the order of the catalogs."""
    result = []
    for catalog in catalogs(root):
        strings = json.loads((root / catalog).read_text(encoding="utf-8"))["strings"]
        result += [record(catalog, key, entry, language) for key, entry in strings.items()
                   if entry.get("shouldTranslate", True)]
    return result


def read_work(path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def _carried(fresh, old):
    """`fresh` with what was filled into `old`, its line in an earlier working file."""
    if old is None:
        return fresh
    same = old["english"] == fresh["english"] and old["comment"] == fresh["comment"]
    if same:
        kept = {name: old[name] for name in ("translation", "note", "status") if name in old}
        if "substitutions" in old:
            kept["substitutions"] = old["substitutions"]
        return {**fresh, **kept}
    previous = old["translation"] or old.get("previous")
    if not previous or (isinstance(previous, dict) and not any(previous.values())):
        return fresh
    empty = dict.fromkeys(fresh["translation"], "") if fresh["plural"] else ""
    return {**fresh, "translation": empty, "previous": previous, "note": old.get("note", ""), "status": "changed"}


def export(work, root=ROOT):
    work.mkdir(parents=True, exist_ok=True)
    for language in LANGUAGES:
        path = work / (language + ".jsonl")
        old = {(line["catalog"], line["key"]): line for line in read_work(path)} if path.exists() else {}
        lines = [_carried(line, old.get((line["catalog"], line["key"]))) for line in records(language, root)]
        path.write_text("".join(json.dumps(line, ensure_ascii=False) + "\n" for line in lines), encoding="utf-8")


def _filled(translation):
    """Whether a translation is complete, or None if nothing of it is filled in."""
    values = list(translation.values()) if isinstance(translation, dict) else [translation]
    if not any(value.strip() for value in values):
        return None
    return all(value.strip() for value in values)


def _units(values):
    if isinstance(values, dict):
        return {"variations": {"plural": {
            category: {"stringUnit": {"state": "translated", "value": value}} for category, value in values.items()}}}
    return {"stringUnit": {"state": "translated", "value": values}}


def _localization(line, entry):
    localization = _units(line["translation"])
    if "substitutions" in line:
        source = entry["localizations"]["en"]["substitutions"]
        localization["substitutions"] = {
            name: {
                "argNum": source[name]["argNum"], "formatSpecifier": source[name]["formatSpecifier"],
                **_units(part["translation"]),
            }
            for name, part in line["substitutions"].items()
        }
    return localization


def _problem(line, entry, language):
    """Why `line` can't go into the catalog, or None."""
    if entry is None:
        return "the catalog has no such text"
    now = record(line["catalog"], line["key"], entry, language)
    if now["english"] != line["english"]:
        return "the English changed since this file was made; export again"
    parts = [line["translation"], *(part["translation"] for part in line.get("substitutions", {}).values())]
    if not all(_filled(part) for part in parts):
        return "only part of the translation is filled in"
    if now["plural"] != isinstance(line["translation"], dict):
        return "a plural text needs one form for each category, any other text one translation"
    if now["plural"] and set(line["translation"]) != set(LANGUAGES[language]):
        return "the plural forms are not those of the language: %s" % ", ".join(LANGUAGES[language])
    return None


def dump(data, like):
    """`data` as the catalog whose text is `like` is written, so that only what changed differs."""
    text = json.dumps(data, indent=2, separators=(",", " : "), ensure_ascii=False)
    return text + "\n" if like.endswith("\n") else text


def import_work(work, root=ROOT):
    """Writes the working files' translations into the catalogs; returns what stops it, and writes nothing then."""
    loaded = {catalog: (root / catalog).read_text(encoding="utf-8") for catalog in catalogs(root)}
    data = {catalog: json.loads(text) for catalog, text in loaded.items()}
    problems, changed = [], set()
    for language in LANGUAGES:
        path = work / (language + ".jsonl")
        for line in read_work(path) if path.exists() else []:
            if _filled(line["translation"]) is None:
                continue
            entry = data.get(line["catalog"], {}).get("strings", {}).get(line["key"])
            problem = _problem(line, entry, language)
            if problem:
                problems.append("%s: %s %r: %s" % (path.name, module(line["catalog"]), line["key"], problem))
                continue
            localizations = entry.get("localizations", {})
            new = _localization(line, entry)
            if localizations.get(language) != new:
                entry["localizations"] = dict(sorted({**localizations, language: new}.items()))
                changed.add(line["catalog"])
    if not problems:
        for catalog in changed:
            (root / catalog).write_text(dump(data[catalog], loaded[catalog]), encoding="utf-8")
    return problems


def main(arguments):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("action", choices=["export", "import"])
    parser.add_argument("--work", type=pathlib.Path, required=True, help="the folder of the working files")
    parsed = parser.parse_args(arguments)
    if parsed.action == "export":
        export(parsed.work)
        return 0
    problems = import_work(parsed.work)
    for problem in problems:
        print(problem, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
