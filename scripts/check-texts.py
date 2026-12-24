#!/usr/bin/env python3
"""Compares the texts in each module's code with its String Catalog, so none reaches a translator half done.

Fails on a text that is not in the catalog, a catalog text nobody uses, a text without a comment, a number
without plural forms, and an English value that differs from the code's. It reads the sources and needs no
build, so lint can run it. A literal that reads like words and is none (a key of another program's report)
says so with a `// not a text: why` comment, on its line or on the line above.
"""
import json
import pathlib
import re
import sys

SOURCES = pathlib.Path(__file__).resolve().parent.parent / "Packages/GaugeKit/Sources"

# Modules whose texts are not ready for translation yet. Take a module out once it passes; new ones are checked.
NOT_READY = {"DiskFeature", "GaugeCore", "GaugeUI", "NetworkFeature", "SensorsFeature", "SoundFeature"}

# Texts with a number whose words are the same for every number in en, hi, es, de, fr, pt-BR, ja and zh-Hans.
NO_PLURAL = {
    ("SwitcherFeature", "%lld of %lld"),
    # A number that names one thing rather than counting several.
    ("CPUFeature", "%@ core %lld"),
    ("CPUFeature", "Core %lld"),
    ("CPUFeature", "Efficiency core %lld"),
    ("CPUFeature", "Performance core %lld"),
    ("CPUFeature", "Super core %lld"),
    ("ClockFeature", "%@, week %lld"),
    ("ClockFeature", "Week %lld"),
    ("SwitcherFeature", "Key %lld"),
    # The number before another program's own name for a kind of core, which stays as it is.
    ("CPUFeature", "%lld %@"),
    ("SwitcherFeature", "%lld ms"),
}

_SHOWN = re.compile(
    r"(?:LocalizedStringResource|\bString\(\s*localized:|\bText|\bButton|\bLabel|\bToggle|\bPicker|\bSection|"
    r"\bresource|\.help|\.accessibility(?:Label|Hint|Value)|\.navigationTitle)\s*(?:\(\s*)?$")
_NOT_SHOWN = re.compile(
    r"(?:\b(?:verbatim|systemName|systemImage|symbolName|category|subject|debugDescription|defaultValue):|"
    r"#Preview\(|\bfunction\(|\b(?:valueMissing|serviceNotFound)\(|"
    r"(?:\b[lL]ogger|Log\.logger\([^()]*\))\s*\.(?:debug|info|notice|warning|error|fault|log)\()\s*$")
_DEFAULT_VALUE = re.compile(r"\"§\"\s*,\s*defaultValue:\s*$")
_SPECIFIER = re.compile(r"%(?:\d+\$)?[-+0-9.]*(?:lld|llu|ld|lu|lf|[@dfsu])")
_NUMBER = re.compile(r"%(?:\d+\$)?[-+0-9.]*(?:lld|llu|ld|lu|lf|[dfu])")
_HOLE = "\x00"
_JOINED = "\x01"


def literals(source):
    """Yields (line, code before it, value) for every string literal; an interpolation reads as `_HOLE`."""
    code, index = [], 0
    while index < len(source):
        if source.startswith("//", index):
            end = source.find("\n", index)
            index = len(source) if end < 0 else end
        elif source.startswith("/*", index):
            index = source.index("*/", index) + 2
        elif source[index] == '"' or re.compile(r'#+"').match(source, index):
            line = source.count("\n", 0, index) + 1
            before = "".join(code[-160:])
            index, value = _literal(source, index)
            yield line, before, value
            code.append('"§"')
        else:
            code.append(source[index])
            index += 1


def _literal(source, index):
    """Reads the literal at `index`; returns where it ends and its value."""
    hashes = 0
    while source[index] == "#":
        hashes, index = hashes + 1, index + 1
    multiline = source.startswith('"""', index)
    quote = '"""' if multiline else '"'
    index += len(quote)
    escape, value = "\\" + "#" * hashes, []
    while not source.startswith(quote + "#" * hashes, index):
        if not source.startswith(escape, index):
            value.append(source[index])
            index += 1
            continue
        index += len(escape)
        character = source[index]
        unicode_scalar = re.compile(r"u\{([0-9A-Fa-f]+)\}").match(source, index)
        if character == "(":
            index = _after_interpolation(source, index)
            value.append(_HOLE)
        elif unicode_scalar:
            value.append(chr(int(unicode_scalar.group(1), 16)))
            index = unicode_scalar.end()
        elif multiline and re.compile(r"[ \t]*\n").match(source, index):
            value.append(_JOINED)
            index = source.index("\n", index)
        else:
            value.append({"n": "\n", "t": "\t", "0": "\0"}.get(character, character))
            index += 1
    text = "".join(value)
    if multiline:
        lines = text.split("\n")
        indent = len(lines[-1])
        text = "\n".join(line[indent:] for line in lines[1:-1]).replace(_JOINED + "\n", "")
    return index + len(quote) + hashes, text


def _after_interpolation(source, index):
    depth, index = 1, index + 1
    while depth:
        if source[index] == '"':
            index, _ = _literal(source, index)
            continue
        depth += {"(": 1, ")": -1}.get(source[index], 0)
        index += 1
    return index


def _reads_like_words(value):
    words = value.replace(_HOLE, "").strip()
    if not any(character.isalpha() for character in words) or words.startswith("/") or "://" in words:
        return False
    if " " in words:
        return True
    identifier = re.search(r"[._/:]|[a-z][A-Z]|[A-Z]{2}", words)
    return words[0].isupper() and not identifier


def _pattern(key):
    parts = _SPECIFIER.split(key.replace("%%", "\x02"))
    return re.compile(_HOLE.join(re.escape(part.replace("\x02", "%")) for part in parts))


def _english(entry):
    return entry.get("localizations", {}).get("en", {}).get("stringUnit", {}).get("value")


def _entry_problems(module, key, entry):
    if not entry.get("comment", "").strip():
        yield "no comment: %r" % key
    has_forms = '"plural"' in json.dumps(entry.get("localizations", {}))
    if _NUMBER.search(key.replace("%%", "")) and not has_forms and (module, key) not in NO_PLURAL:
        yield "a number without plural forms: %r" % key


def check_module(folder):
    """The mistakes in the module at `folder`, one line each."""
    catalog_path = folder / "Resources/Localizable.xcstrings"
    catalog = json.loads(catalog_path.read_text(encoding="utf-8"))["strings"] if catalog_path.exists() else {}
    patterns = {key: _pattern(key) for key in catalog}
    used, problems = set(), []
    for path in sorted(folder.rglob("*.swift")):
        source = path.read_text(encoding="utf-8")
        lines = source.split("\n")
        preview = path.name.endswith("Previews.swift")
        last_keys = []
        for line, before, value in literals(source):
            where = "%s:%d" % (path.relative_to(folder.parent), line)
            if _DEFAULT_VALUE.search(before):
                for key in last_keys:
                    if _HOLE not in value and _english(catalog[key]) != value:
                        problems.append("%s: the catalog's English for %r is not %r" % (where, key, value))
                continue
            shown = _SHOWN.search(before)
            if not shown and (_NOT_SHOWN.search(before) or any("not a text" in near for near in lines[max(line - 2, 0):line])):
                continue
            last_keys = [key for key, pattern in patterns.items() if pattern.fullmatch(value)]
            used.update(last_keys)
            if not last_keys and value and not preview and (shown or _reads_like_words(value)):
                problems.append("%s: not in the catalog: %r" % (where, value.replace(_HOLE, "\\(…)")))
    name = folder.name
    problems += ["%s: not used in the code: %r" % (name, key) for key in catalog if key not in used]
    problems += ["%s: %s" % (name, problem) for key, entry in catalog.items()
                 for problem in _entry_problems(name, key, entry)]
    return problems


def main(names):
    names = names or sorted(path.name for path in SOURCES.iterdir() if path.is_dir() and path.name not in NOT_READY)
    # Only modules with a view or a catalog have texts.
    checked = [SOURCES / name for name in names
               if name.endswith("Feature") or (SOURCES / name / "Resources/Localizable.xcstrings").exists()]
    problems = [problem for folder in checked for problem in check_module(folder)]
    for problem in problems:
        print(problem, file=sys.stderr)
    print("Texts: %d problems in %d modules" % (len(problems), len(checked)))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
