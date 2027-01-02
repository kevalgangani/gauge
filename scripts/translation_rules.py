"""What can be told about one translation from the text itself and its English.

Every rule takes a line of a working file (see translations.py) and a language, and returns findings:
(severity, rule, message), with severity "fail" or "warn".
"""
import re
import unicodedata

import translations

NBSP = "\u00a0"

FORBIDDEN_ADDRESS = {
    "de": r"Sie|Ihr|Ihre|Ihren|Ihrem|Ihrer|Ihres|Ihnen",
    "es": r"[Uu]sted|[Uu]stedes",
    "fr": r"[Tt]u|[Tt]oi|[Tt]on|[Tt]a|[Tt]es",
    "pt-BR": r"[Tt]u|[Tt]eu|[Tt]ua|[Tt]eus|[Tt]uas|[Oo] senhor|[Aa] senhora",
    "hi": r"तुम|तुम्हें|तुम्हारा|तुम्हारी|तुम्हारे|तू|तेरा|तेरी|तेरे|करो|कीजिए",
    "zh-Hans": r"您",
}
# The ways of writing quotation marks that are not the language's.
WRONG_QUOTES = {
    "hi": "«»„「」", "es": "«»„「」", "de": "«»「」”", "fr": "„「」", "pt-BR": "«»„「」", "ja": "«»„「」", "zh-Hans": "«»„「」",
}
# Short forms that end with a full stop where the English label has none.
ABBREVIATIONS = {
    "de": ("Std.", "Min.", "Sek.", "max.", "min.", "Temp."),
    "es": ("máx.", "mín.", "prom.", "aprox.", "Izq.", "Der.", "Págs.", "Temp."),
    "fr": ("max.", "min.", "env.", "moy.", "Récep."), "pt-BR": ("máx.", "mín.", "méd.", "aprox.", "Págs.", "Temp."),
}
UNITS = r"(?:GB|MB|KB|TB|kB|GHz|MHz|Go|Mo|ko|To|Gbit/s|Mbit/s|MBit/s|kbit/s|kBit/s|°C|°F|ms|min|h|s|W)(?![\w/])"
KANA_HAN = r"[\u3040-\u30ff\u3400-\u9fff]"
HAN = r"[\u3400-\u9fff]"
NATIVE_LETTERS = {"hi": r"[\u0900-\u097f]", "ja": KANA_HAN, "zh-Hans": HAN}
ENDINGS = {"…": "…", ".": ".", "。": ".", "।": ".", "?": "?", "？": "?", "!": "!", "！": "!", ":": ":", "：": ":"}
_LINK_TARGET = re.compile(r"\]\([^)]*\)")


def fail(rule, message):
    return ("fail", rule, message)


def warn(rule, message):
    return ("warn", rule, message)


def stripped(text, stand_in):
    """`text` without link targets, its placeholders replaced by `stand_in` and "%%" by "%"."""
    text = _LINK_TARGET.sub("]", text)
    return translations.PLACEHOLDER.sub(lambda found: "%" if found.group() == "%%" else stand_in, text)


def _forms(line):
    """Every (category, English forms, translation) of a line: itself, with no category, or each plural form, and
    each form of a substitution."""
    parts = [(line["english"], line["translation"])]
    parts += [(part["english"], part["translation"]) for part in line.get("substitutions", {}).values()]
    result = []
    for english, translation in parts:
        if isinstance(english, dict) and isinstance(translation, dict):
            result += [(category, english, value) for category, value in translation.items()]
        elif isinstance(english, str) and isinstance(translation, str):
            result.append((None, {"other": english}, translation))
    return result


def _of_number(category, english):
    """The English of a form's number. English has "one" and "other"; any other category, and the "other" of a
    language without "one", stands for what English says with "other"."""
    return english.get(category, english["other"])


def pairs(line):
    """Every (English, translation) of a line, each plural form with the English of its number."""
    return [(_of_number(category, english), translation) for category, english, translation in _forms(line)]


def shape(line, language):
    """Missing translations, and plural forms that aren't the language's."""
    expected = translations.LANGUAGES[language]
    parts = [(line["plural"], line["translation"])]
    parts += [(True, part["translation"]) for part in line.get("substitutions", {}).values()]
    findings = []
    for plural, translation in parts:
        if plural != isinstance(translation, dict):
            findings.append(fail("plural", "a plural text needs forms by category, any other text one translation"))
        elif plural and set(translation) != set(expected):
            findings.append(fail("plural", "has the forms %s, the language needs %s" % (
                ", ".join(sorted(translation)), ", ".join(expected))))
        values = translation.values() if isinstance(translation, dict) else [translation]
        if not all(value.strip() for value in values):
            findings.append(fail("missing", "not translated, or a form is empty"))
    return findings


def same(line, language):
    """Text left in English. The finding of a plural form names the form, as in "same:one", so that an exception
    for one form doesn't excuse the others. The English of the other number is never right: "number"."""
    findings = []
    for category, forms, translation in _forms(line):
        english, said = _of_number(category, forms), translation.strip()
        if not said or not re.search(r"[^\W\d_]{2,}", stripped(english, " ")):
            continue
        rule = "same:%s" % category if category else "same"
        native = NATIVE_LETTERS.get(language)
        if said == english.strip():
            findings.append(fail(rule, "left in English: %r" % translation))
        elif said in [form.strip() for form in forms.values()]:
            findings.append(fail("number", "%r, for %s, is the English of the other number" % (translation, category)))
        elif native and not re.search(native, translation):
            findings.append(warn(rule, "has no letter of the language's script: %r" % translation))
    return findings


def _arguments(text):
    """The format arguments of `text` as {position: type}, and how many of them give their position."""
    found = [token for token in translations.placeholders(text)
             if token.startswith("%") and token not in ("%%", "%arg")]
    arguments, numbered = {}, 0
    for index, token in enumerate(found, start=1):
        position, kind = re.match(r"%(?:(\d+)\$)?(.*)", token).groups()
        numbered += position is not None
        arguments[int(position or index)] = kind
    return arguments, numbered, len(found)


def _others(text):
    """The placeholders that aren't format arguments, "**" and link targets."""
    tokens = [token for token in translations.placeholders(text) if not token.startswith("%") or token == "%arg"]
    return sorted(tokens + _LINK_TARGET.findall(text) + ["**"] * text.count("**"))


def placeholders(line, language):
    for english, translation in pairs(line):
        if not translation.strip():
            continue
        wanted, _, count = _arguments(english)
        have, numbered, found = _arguments(translation)
        if have != wanted or found != count:
            return [fail("placeholders", "%r doesn't take the arguments of %r" % (translation, english))]
        if numbered not in (0, found):
            return [fail("placeholders", "%r numbers some placeholders and not others" % translation)]
        if len(wanted) > len(set(wanted.values())) and not numbered:
            return [fail("placeholders", "%r must number its placeholders (%%1$@), to fix their order" % translation)]
        if _others(translation) != _others(english):
            return [fail("placeholders", "%r lost or gained {n}, **, %%arg or a link of %r" % (translation, english))]
        if count and "%" in translations.PLACEHOLDER.sub("", translation):
            return [fail("placeholders", "%r has a single %%, which a format needs as %%%%" % translation)]
    return []


def _ending(text):
    core = re.sub(r"[\s”“’‘»«\"')）\]*]+$", "", text)
    return ENDINGS.get(core[-1:], "")


def _ending_findings(english, translation, language):
    wanted, have = _ending(english), _ending(translation)
    short = translation.rstrip().endswith(ABBREVIATIONS.get(language, ()))
    if wanted == have or (not wanted and short):
        return []
    return [fail("ending", "ends %s where the English ends %s: %r" % (
        repr(have or "without a mark"), repr(wanted or "without a mark"), translation))]


def _common(english, translation, language):
    problems = []
    if "  " in translation:
        problems.append("a double space")
    if (translation[:1].isspace(), translation[-1:].isspace()) != (english[:1].isspace(), english[-1:].isspace()):
        problems.append("space at the start or end that the English doesn't have, or the other way round")
    if translation.count("\n") != english.count("\n"):
        problems.append("not the English's line breaks")
    if "..." in translation:
        problems.append("three dots for …")
    if '"' in translation:
        problems.append("a straight quotation mark")
    if any(mark in translation for mark in WRONG_QUOTES[language]):
        problems.append("quotation marks of another language")
    return problems


def _french(text):
    problems = []
    if "'" in text:
        problems.append("a straight apostrophe for ’")
    if "“" in text and "«" not in text:
        problems.append("“ ” outside « »")
    if re.search("«(?!\u00a0)|(?<!\u00a0)»", text):
        problems.append("« » need U+00A0 inside")
    if re.search(r"(?<!\u00a0)[;?!]|(?<![\u00a0\d])[:]|(?<=\d):(?!\d)", text):
        problems.append("U+00A0 goes before : ; ? !")
    return problems


def _german(text):
    problems = []
    if text.count("„") != text.count("“"):
        problems.append("„ and “ don't pair")
    if re.search("[^\u00a0(„…]…", text):
        problems.append("U+00A0 goes before …")
    return problems


def _hindi(text):
    problems = []
    if re.search(r"[\u0900-\u0963]\.(\s|$)", text):
        problems.append("a full stop for ।")
    if re.search(r"[A-Za-z0-9]\s?।", text):
        problems.append("। after an English word or a number")
    if re.search(r"[\u0900-\u097f]:", text):
        problems.append("a space goes before the colon")
    if re.search("[\u0966-\u096f]", text):
        problems.append("Devanagari digits")
    return problems


def _japanese(text):
    problems = []
    if re.search("%s[,()]|[,()]%s" % (KANA_HAN, KANA_HAN), text):
        problems.append("half width , ( ) by Japanese text")
    if re.search("[：？！]", text):
        problems.append("full width ： ？ ！")
    return problems


def _chinese(text):
    if re.search(r"%s\s*[,:;?!()]|[,;?!()]\s*%s" % (HAN, HAN), text):
        return ["half width punctuation by Chinese text"]
    return []


def _east_asian(text, letters):
    problems = []
    if re.search(r"%s\.(\s|$)" % letters, text):
        problems.append("a full stop for 。")
    if re.search(r"%s (?=[A-Za-z0-9])|[A-Za-z0-9] (?=%s)" % (letters, letters), text):
        problems.append("a space between %s and Latin text" % ("Japanese" if letters == KANA_HAN else "Chinese"))
    if re.search(r" [，。：；？！（）、]|[，。：；？！（）、] ", text):
        problems.append("a space by full width punctuation")
    return problems


def _numbers(text, language):
    """Spaces before %, units and marks; `text` has a digit for each placeholder."""
    problems = []
    if language in ("de", "es", "fr"):
        if re.search("\\d[ \u202f]?%", text):
            problems.append("U+00A0 goes before %")
        if re.search("\\d[ \u202f]?" + UNITS, text):
            problems.append("U+00A0 goes between a number and its unit")
    else:
        if re.search(r"\d\s%", text):
            problems.append("no space before %")
        if language == "pt-BR" and re.search(r"(?<![A-Za-z])\d+" + UNITS, text):
            problems.append("a space goes between a number and its unit")
    if language != "fr" and re.search(r"\s:(?!\w)", text) and language != "hi":
        problems.append("a space before the colon")
    if language in ("es", "pt-BR", "hi", "ja", "zh-Hans") and re.search(r"\s…", text):
        problems.append("a space before …")
    return problems


def typography(line, language):
    findings = []
    for english, translation in pairs(line):
        if not translation.strip():
            continue
        text = stripped(translation, "0")
        problems = _common(english, translation, language) + _numbers(text, language)
        bare = stripped(translation, "\ufffc")
        if language == "fr":
            problems += _french(text)
        elif language == "de":
            problems += _german(bare)
        elif language == "hi":
            problems += _hindi(translation)
        elif language == "ja":
            problems += _japanese(bare) + _east_asian(bare, KANA_HAN)
        elif language == "zh-Hans":
            problems += _chinese(bare) + _east_asian(bare, HAN)
        findings += [fail("typography", "%s: %r" % (problem, translation)) for problem in problems]
        findings += _ending_findings(english, translation, language)
    return list(dict.fromkeys(findings))


def address(line, language):
    """du and Sie, tú and usted, tu and vous: the form the style page doesn't use."""
    words = FORBIDDEN_ADDRESS.get(language)
    if not words:
        return []
    pattern = words if language == "zh-Hans" else r"(?<![\w\u0900-\u097f])(?:%s)(?![\w\u0900-\u097f])" % words
    for _, translation in pairs(line):
        for found in re.finditer(pattern, translation):
            # A sentence may start with "Sie" for "they" or "it".
            starts = language == "de" and re.search(r"(^|[.!?…]\s+)$", translation[:found.start()])
            finding = warn if starts and found.group() == "Sie" else fail
            return [finding("address", "%r in %r" % (found.group(), translation))]
    return []


def width(text):
    """How many Latin characters' room `text` takes."""
    text = stripped(text, "00").replace("**", "").replace("[", "").replace("]", "")
    total = 0
    for character in text:
        if unicodedata.category(character) not in ("Mn", "Me", "Cf"):
            total += 2 if unicodedata.east_asian_width(character) in "WF" else 1
    return total


def longest(line):
    """The widths of the widest translation of a line and of the widest English."""
    have = pairs(line)
    return (max((width(value) for _, value in have), default=0),
            max((width(english) for english, _ in have), default=0))


def room(line, language):
    """Longer than the room the comment names: a warning, and a failure past a fifth over."""
    if not line["room"]:
        return []
    taken, _ = longest(line)
    if taken <= line["room"]:
        return []
    finding = fail if taken > line["room"] * 1.2 else warn
    return [finding("room", "%d characters where there is room for about %d" % (taken, line["room"]))]


def check_line(line, language):
    findings = shape(line, language)
    for rule in (same, placeholders, typography, address, room):
        findings += rule(line, language)
    return findings
