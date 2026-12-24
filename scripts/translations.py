#!/usr/bin/env python3
"""Takes the texts from the String Catalogs to one working file per language, and the translations back.

    python3 scripts/translations.py export --work DIR    writes DIR/<code>.jsonl for the seven languages
    python3 scripts/translations.py export --work NEW --since DIR
                                                         writes only what DIR's files don't have as it is now
    python3 scripts/translations.py import --work DIR    puts what DIR's files translate into the catalogs;
                                                         with a second --work, its lines stand for the first's

One line of a working file is one text: what it is (catalog, key, english, comment, plural, placeholders, room)
and what to fill in (translation, note, status). A plural text has one translation per CLDR category of the
language. Exporting again keeps what was filled in; a text whose English or comment changed is marked
"changed" and its old translation moves to "previous". Import writes only filled translations, with state
"translated", and never touches English. It records the English each translation was made from in
scripts/translation-sources.jsonl, so that a change of the English afterwards is noticed (`stale`, run by lint).
"""
import argparse
import itertools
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


def source_english(line):
    """All the English of a text, what stands in its substitutions too."""
    if "substitutions" not in line:
        return line["english"]
    return {"text": line["english"],
            "substitutions": {name: part["english"] for name, part in line["substitutions"].items()}}


def read_work(path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def _carried(fresh, old):
    """`fresh` with what was filled into `old`, its line in an earlier working file."""
    if old is None:
        return fresh
    same = source_english(old) == source_english(fresh) and old["comment"] == fresh["comment"]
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


def _new_or_changed(lines, before):
    """The lines that the working file `before` doesn't have with this English and comment."""
    had = {(line["catalog"], line["key"]): (source_english(line), line["comment"]) for line in read_work(before)}
    return [line for line in lines
            if had.get((line["catalog"], line["key"])) != (source_english(line), line["comment"])]


ENGLISH_CHANGED = "the English changed since it was translated"


def _why_not_current(line, localization, recorded):
    """Why the translation a catalog has for `line` can't be trusted, or None."""
    states = sorted({str(state) for state in _states(localization)} - {"translated"})
    if states:
        return "its state is %s" % ", ".join(states)
    if recorded is None:
        return "no record of the English it was made from; import it"
    return None if recorded == source_english(line) else ENGLISH_CHANGED


def _to_translate_again(line, strings, sources, language):
    """`line` as "changed" where the catalog's translation was not made from this English: else an import
    of the exported file would record it as if it had been."""
    localization = strings[line["catalog"]][line["key"]].get("localizations", {}).get(language)
    recorded = sources.get((line["catalog"], line["key"], language))
    if not localization or not _why_not_current(line, localization, recorded):
        return line
    empty = dict.fromkeys(line["translation"], "") if line["plural"] else ""
    result = {**line, "translation": empty, "previous": line["translation"], "status": "changed"}
    if "substitutions" in line:
        result["substitutions"] = {
            name: {**part, "translation": dict.fromkeys(part["translation"], "")}
            for name, part in line["substitutions"].items()}
    return result


def export(work, root=ROOT, since=None):
    """Writes the working files; with `since`, a folder of earlier ones, only what is new or changed."""
    if since and since.resolve() == work.resolve():
        raise ValueError("the files to compare with would be overwritten; give another folder")
    work.mkdir(parents=True, exist_ok=True)
    sources = read_sources(root)
    strings = {catalog: json.loads((root / catalog).read_text(encoding="utf-8"))["strings"]
               for catalog in catalogs(root)}
    for language in LANGUAGES:
        path = work / (language + ".jsonl")
        old = {(line["catalog"], line["key"]): line for line in read_work(path)} if path.exists() else {}
        lines = [_to_translate_again(line, strings, sources, language) for line in records(language, root)]
        if since:
            lines = _new_or_changed(lines, since / (language + ".jsonl"))
        lines = [_carried(line, old.get((line["catalog"], line["key"]))) for line in lines]
        path.write_text("".join(json.dumps(line, ensure_ascii=False) + "\n" for line in lines), encoding="utf-8")


def read_folders(folders, language):
    """A language's lines from several folders of working files. A later folder's line stands for an
    earlier one if it is filled in or its English is another; else what was filled in earlier stays."""
    lines = {}
    for folder in folders:
        path = folder / (language + ".jsonl")
        for line in read_work(path) if path.exists() else []:
            key = (line["catalog"], line["key"])
            old = lines.get(key)
            if old is None or source_english(old) != source_english(line) or _filled(line["translation"]) is not None:
                lines[key] = line
    return list(lines.values())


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
    now = record(line["catalog"], line["key"], entry, language)
    if source_english(now) != source_english(line):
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


SOURCES = "scripts/translation-sources.jsonl"


def read_sources(root):
    """{(catalog, key, language): the English that language's translation was made from}."""
    path = root / SOURCES
    records_ = read_work(path) if path.exists() else []
    return {(row["catalog"], row["key"], language): row["english"]
            for row in records_ for language in row["languages"]}


def write_sources(root, sources):
    order = list(LANGUAGES)

    def text(item):
        return json.dumps(item[1], ensure_ascii=False, sort_keys=True)

    rows = []
    for (catalog, key), group in itertools.groupby(sorted(sources.items()), lambda item: item[0][:2]):
        for _, same in itertools.groupby(sorted(group, key=text), text):
            same = list(same)
            rows.append({"catalog": catalog, "key": key, "english": same[0][1],
                         "languages": sorted((item[0][2] for item in same), key=order.index)})
    (root / SOURCES).parent.mkdir(exist_ok=True)
    (root / SOURCES).write_text(
        "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows), encoding="utf-8")


def _states(localization):
    """The state of every text in a localization, its plural forms and substitutions too."""
    if isinstance(localization, dict):
        for name, value in localization.items():
            yield from [value.get("state")] if name == "stringUnit" else _states(value)


def stale(root=ROOT):
    """`outdated`, each as one line to print."""
    return ["%s: %s %r: %s" % (language, module(catalog), key, why) for language, catalog, key, why in outdated(root)]


def outdated(root=ROOT):
    """(language, catalog, key, why) of every translation in the catalogs that can't be trusted: not
    "translated", or made from other English."""
    sources = read_sources(root)
    for catalog in catalogs(root):
        strings = json.loads((root / catalog).read_text(encoding="utf-8"))["strings"]
        for key, entry in strings.items():
            if not entry.get("shouldTranslate", True):
                continue
            for language, localization in entry.get("localizations", {}).items():
                if language not in LANGUAGES:
                    continue
                line = record(catalog, key, entry, language)
                why = _why_not_current(line, localization, sources.get((catalog, key, language)))
                if why:
                    yield language, catalog, key, why


def import_work(work, root=ROOT, partial=False, gone=None):
    """Writes the translations of `work`, a folder or a list of them, into the catalogs.

    Returns what stops it, and writes nothing then; with `partial` the good lines are written all the same.
    A line whose text the catalogs no longer have is passed over, and named in `gone` if a list is given.
    """
    folders = work if isinstance(work, list) else [work]
    loaded = {catalog: (root / catalog).read_text(encoding="utf-8") for catalog in catalogs(root)}
    data = {catalog: json.loads(text) for catalog, text in loaded.items()}
    problems, changed, sources = [], set(), read_sources(root)
    for language in LANGUAGES:
        for line in read_folders(folders, language):
            entry = data.get(line["catalog"], {}).get("strings", {}).get(line["key"])
            if _filled(line["translation"]) is None:
                continue
            if entry is None:
                if gone is not None:
                    gone.append("%s: %s %r" % (language, module(line["catalog"]), line["key"]))
                continue
            problem = _problem(line, entry, language)
            if problem:
                problems.append("%s: %s %r: %s" % (language, module(line["catalog"]), line["key"], problem))
            else:
                sources[(line["catalog"], line["key"], language)] = source_english(line)
                if _put(entry, language, _localization(line, entry)):
                    changed.add(line["catalog"])
    if partial or not problems:
        for catalog in changed:
            (root / catalog).write_text(dump(data[catalog], loaded[catalog]), encoding="utf-8")
        write_sources(root, {(catalog, key, language): english
                              for (catalog, key, language), english in sources.items()
                              if key in data.get(catalog, {}).get("strings", {})})
    return problems


def _put(entry, language, new):
    """Gives `entry` its localization, and says whether that changed it."""
    localizations = entry.get("localizations", {})
    if localizations.get(language) == new:
        return False
    entry["localizations"] = dict(sorted({**localizations, language: new}.items()))
    return True


def main(arguments):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("action", choices=["export", "import"])
    parser.add_argument("--work", type=pathlib.Path, required=True, action="append",
                        help="the folder of the working files; import takes several, the later ones first")
    parser.add_argument("--since", type=pathlib.Path, help="export only what these earlier files don't have")
    parsed = parser.parse_args(arguments)
    if parsed.action == "export":
        if len(parsed.work) > 1:
            parser.error("export writes one folder")
        export(parsed.work[0], since=parsed.since)
        return 0
    gone = []
    problems = import_work(parsed.work, gone=gone)
    for text in sorted({found.split(": ", 1)[1] for found in gone}):
        print("passed over, no catalog has this text any more: " + text, file=sys.stderr)
    for problem in problems:
        print(problem, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
