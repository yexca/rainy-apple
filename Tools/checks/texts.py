"""Every text of the app is in the string catalog, in every language, and nothing else is.

Only Xcode itself writes a new text into the catalog. A build on the command line does not, so a text that is missing
there would show up in English without a warning.
"""

from __future__ import annotations

import json
import re

from . import swift
from .repository import Finding, Sources

CATALOG = "App/Localizable.xcstrings"
INFO_CATALOG = "App/InfoPlist.xcstrings"
INFO = "App/Info.plist"
LANGUAGES = ("zh-Hans", "ja")

# These look like a text and are none.
NOT_TEXTS = {
    "AAC", "MP3", "Opus",  # names of formats
    "Save",  # names a background task for the system
}

_PLACEHOLDER = re.compile(r"%(?:(\d+)\$)?(?:#@(\w+)@|((?:\.\d+)?(?:hh|h|ll|l|q|z|t|j)?[@a-zA-Z]))")
_ANY_PLACEHOLDER = r"%(?:\d+\$)?[-+ 0#]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|z|t|j)?[@a-zA-Z]"
_USAGE = re.compile(r"<key>(NS\w+UsageDescription)</key>")


def check(sources: Sources) -> list[Finding]:
    findings: list[Finding] = []
    catalog = _Catalog(CATALOG, sources, findings)
    info = _Catalog(INFO_CATALOG, sources, findings)
    for key in catalog.entries:
        _check_translations(catalog, key, key, LANGUAGES, findings)
    for key in info.entries:
        _check_translations(info, key, "", ("en", *LANGUAGES), findings)
    for key in _USAGE.findall(sources.get(INFO) or ""):
        if key not in info.entries:
            findings.append(Finding(INFO_CATALOG, None, f"{key} of {INFO} is missing"))
    _check_use(sources, catalog, findings)
    return findings


class _Catalog:
    def __init__(self, file: str, sources: Sources, findings: list[Finding]) -> None:
        self.file = file
        self._text = sources.get(file) or ""
        self.entries: dict[str, dict] = {}
        try:
            self.entries = json.loads(self._text)["strings"]
        except (ValueError, KeyError) as problem:
            findings.append(Finding(file, None, f"is not a string catalog: {type(problem).__name__}"))

    def finding(self, key: str, message: str) -> Finding:
        at = self._text.find(f"\n    {json.dumps(key, ensure_ascii=False)} :")
        return Finding(self.file, None if at < 0 else self._text.count("\n", 0, at) + 2, f"“{key}” {message}")


def _check_translations(
    catalog: _Catalog, key: str, source: str, languages: tuple[str, ...], findings: list[Finding]
) -> None:
    entry = catalog.entries[key]
    if entry.get("shouldTranslate") is False:
        return
    localizations = entry.get("localizations", {})
    findings += [catalog.finding(key, f"has no {name}") for name in languages if name not in localizations]
    wanted = _placeholders(source, {})
    for language, localization in localizations.items():
        substitutions = localization.get("substitutions", {})
        units = list(_units(localization, varies=False))
        if not units:
            findings.append(catalog.finding(key, f"has no text in {language}"))
        for unit, varies in units:
            value = unit.get("value", "")
            if unit.get("state") != "translated" or not value.strip():
                findings.append(catalog.finding(key, f"is not translated to {language}"))
                continue
            found = _placeholders(value, substitutions)
            # "One song" may leave out the number.
            if not (found <= wanted if varies else found == wanted):
                findings.append(catalog.finding(key, f"has other placeholders in {language}"))


def _units(node: dict, varies: bool):
    """The texts of one language, and whether each is one of several for a number or a device."""
    if "stringUnit" in node:
        yield node["stringUnit"], varies
    for forms in node.get("variations", {}).values():
        for form in forms.values():
            yield from _units(form, varies=True)
    for substitution in node.get("substitutions", {}).values():
        for unit, _ in _units(substitution, varies=True):
            # `%arg` is the substitution's own number.
            yield {**unit, "value": unit.get("value", "").replace("%arg", "#")}, True


def _placeholders(text: str, substitutions: dict) -> set[tuple[int, str]]:
    """The number of the argument and its type, for each placeholder."""
    found, position = set(), 0
    for number, substitution, kind in _PLACEHOLDER.findall(text.replace("%%", "")):
        if substitution:
            values = substitutions.get(substitution, {})
            found.add((values.get("argNum", 0), values.get("formatSpecifier", "")))
            continue
        position += 1
        found.add((int(number) if number else position, kind))
    return found


def _check_use(sources: Sources, catalog: _Catalog, findings: list[Finding]) -> None:
    used: set[str] = set()
    for file, text in sources.items():
        if text is None or not (file.startswith("App/") and file.endswith(".swift")):
            continue
        try:
            literals = swift.read(text).literals
        except swift.Unreadable as problem:
            findings.append(Finding(file, problem.line, "cannot be read from here on: a string does not end"))
            continue
        for literal in literals:
            keys = _keys(literal, catalog.entries)
            used |= keys
            if not keys and _is_text(literal):
                shown = "…".join(literal.parts)
                findings.append(Finding(file, literal.line, f"“{shown}” is not in {CATALOG}"))
    findings += [catalog.finding(key, "is not used by the app") for key in catalog.entries if key not in used]


def _keys(literal: swift.Literal, entries: dict) -> set[str]:
    if len(literal.parts) == 1:
        return {literal.parts[0]} & entries.keys()
    pattern = re.compile(_ANY_PLACEHOLDER.join(re.escape(part.replace("%", "%%")) for part in literal.parts))
    return {key for key in entries if pattern.fullmatch(key)}


def _is_text(literal: swift.Literal) -> bool:
    """Whether people read it: it starts with a capital letter or has several words, unlike names of symbols."""
    if literal.before.endswith("verbatim:") or literal.parts in {(name,) for name in NOT_TEXTS}:
        return False
    text = "".join(literal.parts)
    return any(character.isalpha() for character in text) and (literal.parts[0][:1].isupper() or " " in text)
