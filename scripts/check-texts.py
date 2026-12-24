#!/usr/bin/env python3
"""Compares the texts in each module's and the app's code with their String Catalogs, so none reaches a translator
half done.

Fails on a text that is not in the catalog, a catalog text nobody uses, a text without a comment, a number
without plural forms, and an English value that differs from the code's. It reads the sources and needs no
build, so lint can run it. A literal that reads like words and is none (a key of another program's report)
says so with a `// not a text: why` comment, on its line or on the line above.
"""
import json
import pathlib
import plistlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = ROOT / "Packages/GaugeKit/Sources"
APP = ROOT / "App/Gauge"

# Modules whose texts are not ready for translation yet. Take a module out once it passes; new ones are checked.
NOT_READY = {"SoundFeature"}

# Files other work still changes, by folder: their texts count as used and aren't checked yet.
LATER = {
    "GaugeUI": {
        "BarRow.swift", "CombinedBlock.swift", "DisclosureRow.swift", "DraggableRows.swift",
        "DropdownContainer.swift", "DropdownHeader.swift", "DropdownSummary.swift", "Feature.swift",
        "GaugeIcon.swift", "HistorySection.swift", "MenuBarItem.swift", "RowParts.swift", "SidebarIcon.swift",
        "SwitchRow.swift",
    },
    # The Combined page, its popovers and the menu bar preview.
    "Gauge": {
        "AddItemPopover.swift", "CombinedDropdownLifecycle.swift", "CombinedDropdownView.swift",
        "CombinedReadingsSection.swift", "CombinedSettingsModel.swift", "CombinedSettingsPane.swift",
        "CombinedStatusItem.swift", "DropdownHotkeys.swift", "EditHotkeySheet.swift", "ItemEditor.swift",
        "MenuBarPreview.swift", "MenuBarStripLayout.swift", "PopoverContent.swift", "SettingsPageAppearance.swift",
        "StatusBarController+Combined.swift", "StyleGrid.swift",
    },
}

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
    ("NetworkFeature", "Channel %lld"),
    ("NetworkFeature", "Channel %lld (%@)"),
    ("SensorsFeature", "Fan %lld"),
    # The number before another program's own name for a kind of core, which stays as it is.
    ("CPUFeature", "%lld %@"),
    ("SwitcherFeature", "%lld ms"),
}

_SHOWN = re.compile(
    r"(?:LocalizedStringResource|\bString\(\s*localized:|\bText|\bButton|\bLabel|\bToggle|\bPicker|\bSection|"
    r"\bresource|\.help|\.accessibility(?:Label|Hint|Value)|\.navigationTitle)\s*(?:\(\s*)?$")
_NOT_SHOWN = re.compile(
    r"(?:\b(?:verbatim|systemName|systemImage|symbolName|category|subject|debugDescription|defaultValue):|"
    r"#Preview\(|\bfunction\(|\b(?:valueMissing|serviceNotFound|fatalError|preconditionFailure|assertionFailure)\(|\bcapacityUnavailable\([^()]*\breason:|"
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


def _is_marked(lines, line):
    """Whether line `line`, or a comment alone on the line above, says its literal is not a text."""
    above = lines[line - 2].strip() if line > 1 else ""
    return "// not a text" in lines[line - 1] or above.startswith("// not a text")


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


def _catalog(folder, name):
    """The strings of the catalog `name`, in the folder's Resources or, as in the app, beside its sources."""
    for path in (folder / "Resources" / name, folder / name):
        if path.exists():
            return json.loads(path.read_text(encoding="utf-8"))["strings"]
    return None


def _json_labels(value):
    """Every text a JSON table of the module names under "label"."""
    if isinstance(value, dict):
        if value.get("label"):
            yield value["label"]
        value = list(value.values())
    if isinstance(value, list):
        for item in value:
            yield from _json_labels(item)


def check_module(folder, later=()):
    """The mistakes in the module or app at `folder`, one line each. Files in `later` are only read for uses."""
    catalog = _catalog(folder, "Localizable.xcstrings") or {}
    patterns = {key: _pattern(key) for key in catalog}
    used, checked, problems = set(), set(), []
    for path in sorted(folder.rglob("*.swift")):
        source = path.read_text(encoding="utf-8")
        lines = source.split("\n")
        preview = "Previews" in path.name
        skipped = path.name in later
        last_keys = []
        for line, before, value in literals(source):
            where = "%s:%d" % (path.relative_to(folder.parent), line)
            if _DEFAULT_VALUE.search(before):
                for key in last_keys:
                    if not skipped and _HOLE not in value and _english(catalog[key]) != value:
                        problems.append("%s: the catalog's English for %r is not %r" % (where, key, value))
                continue
            shown = _SHOWN.search(before)
            # A marked text in a view still counts, unless it has no words of its own.
            if (not shown or value == _HOLE) and (_NOT_SHOWN.search(before) or _is_marked(lines, line)):
                continue
            last_keys = [key for key, pattern in patterns.items() if pattern.fullmatch(value)]
            used.update(last_keys)
            if not skipped:
                checked.update(last_keys)
            if not last_keys and value and not preview and not skipped and (shown or _reads_like_words(value)):
                problems.append("%s: not in the catalog: %r" % (where, value.replace(_HOLE, "\\(…)")))
    name = folder.name
    for path in sorted(folder.rglob("*.json")):
        for label in _json_labels(json.loads(path.read_text(encoding="utf-8"))):
            if label in catalog:
                used.add(label)
                checked.add(label)
            else:
                problems.append("%s: not in the catalog: %r" % (path.relative_to(folder.parent), label))
    problems += ["%s: not used in the code: %r" % (name, key) for key in catalog if key not in used]
    problems += ["%s: %s" % (name, problem) for key, entry in catalog.items() if key in checked
                 for problem in _entry_problems(name, key, entry)]
    return problems


def check_info_plist(folder):
    """The reasons macOS shows when it asks for a permission: each needs its copy in InfoPlist.xcstrings."""
    with (folder / "Info.plist").open("rb") as file:
        reasons = {key: value for key, value in plistlib.load(file).items() if key.endswith("UsageDescription")}
    catalog = _catalog(folder, "InfoPlist.xcstrings") or {}
    problems = ["Info.plist: not in InfoPlist.xcstrings: %r" % key for key in reasons if key not in catalog]
    problems += ["InfoPlist.xcstrings: not used in Info.plist: %r" % key for key in catalog if key not in reasons]
    for key, entry in catalog.items():
        if key in reasons and _english(entry) != reasons[key]:
            problems.append("InfoPlist.xcstrings: the English for %r is not Info.plist's" % key)
        if not entry.get("comment", "").strip():
            problems.append("InfoPlist.xcstrings: no comment: %r" % key)
    return problems


def main(names):
    names = names or sorted(path.name for path in SOURCES.iterdir() if path.is_dir() and path.name not in NOT_READY)
    folders = [APP if name == APP.name else SOURCES / name for name in [*names, APP.name]]
    # Only modules with a view or a catalog have texts.
    checked = [folder for folder in dict.fromkeys(folders)
               if folder.name.endswith("Feature") or _catalog(folder, "Localizable.xcstrings") is not None]
    problems = [problem for folder in checked for problem in check_module(folder, LATER.get(folder.name, ()))]
    problems += check_info_plist(APP)
    for problem in problems:
        print(problem, file=sys.stderr)
    print("Texts: %d problems in %d modules and the app" % (len(problems), len(checked) - 1))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
