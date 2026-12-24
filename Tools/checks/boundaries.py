"""What code may use where: the rules of AGENTS.md and docs/architecture.md that a reader could miss."""

from __future__ import annotations

import re

from . import swift
from .repository import Finding, Sources

MODULES = "Packages/RainyKit/Sources/"

# What each module may import. Another one is a decision about the architecture: docs/architecture.md changes with it.
IMPORTS = {
    "RainyModel": {"Foundation"},
    "RainyAPI": {"Foundation", "Network", "Security", "RainyModel"},
    "RainyPlayer": {"Foundation", "Observation", "Synchronization", "RainyModel"},
    "RainyAudio": {
        "AVFoundation", "AppKit", "Foundation", "MediaPlayer", "Observation", "UIKit", "RainyModel", "RainyPlayer",
    },
    "RainyStore": {"Foundation", "GRDB", "Synchronization", "RainyModel"},
    "RainyKit": {
        "Foundation", "Network", "Observation", "RainyAPI", "RainyAudio", "RainyModel", "RainyPlayer", "RainyStore",
    },
    "RainyScreens": {"Foundation", "Observation", "RainyAPI", "RainyKit", "RainyModel", "RainyPlayer"},
}

# The only packages of others, each a decision of the maintainer. GRDB is SQLite for what the device keeps.
PACKAGES = {"https://github.com/groue/GRDB.swift"}

_IMPORT = re.compile(
    r"^[ \t]*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?"
    r"import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?(\w+)",
    re.MULTILINE,
)
# Foundation brings these along, so no import gives them away.
_NETWORKING = re.compile(r"\bURL(?:Session|Request|Connection)\w*")
_TEXT = re.compile(r"\b(?:LocalizedStringKey|LocalizedStringResource|NSLocalizedString)\b|\bString\(\s*localized:")
_ESCAPE = re.compile(r"@unchecked\s+Sendable|\bnonisolated\(unsafe\)")
_ANY_LOAD = re.compile(r"\bNSAllowsArbitraryLoads\b")
_PACKAGE = re.compile(r"\.package\s*\(")
_PACKAGE_URL = re.compile(r'\s*url:\s*"([^"\\]*)"')
_REMOTE_PACKAGE = re.compile(r"\bXCRemoteSwiftPackageReference\b")
_SETTING = re.compile(r"buildSettings = \{\s*[^\s}]")


def check(sources: Sources) -> list[Finding]:
    findings: list[Finding] = []
    for file, text in sources.items():
        if text is None:
            continue
        if file.endswith(".swift"):
            findings += _check_swift(file, text)
        elif file.endswith((".plist", ".xcconfig", ".pbxproj", ".entitlements")):
            findings += _each(file, text, _ANY_LOAD, lambda _: "opens every connection to plain HTTP; name the domains")
        if file.endswith(".pbxproj"):
            findings += _each(file, text, _REMOTE_PACKAGE, lambda _: "third-party package: the maintainer decides")
            findings += _each(file, text, _SETTING, lambda _: "build setting in the project; it belongs in Config/")
    return findings


def _check_swift(file: str, text: str) -> list[Finding]:
    try:
        code = swift.read(text).code
    except swift.Unreadable as problem:
        return [Finding(file, problem.line, "cannot be read from here on: a string or comment does not end")]

    findings = []
    module = file[len(MODULES):].split("/")[0] if file.startswith(MODULES) else None
    if module and module not in IMPORTS:
        findings.append(Finding(file, None, f"{module} is new: Tools/checks/boundaries.py says what it may import"))
    for match in _IMPORT.finditer(code):
        name, line = match[1], _line(code, match.start(1))
        if name == "Combine":
            findings.append(Finding(file, line, "imports Combine; use Observation or an async sequence"))
        elif module in IMPORTS and name not in IMPORTS[module]:
            findings.append(Finding(file, line, f"{module} may not import {name}"))
    if module != "RainyAPI" and not _is_test(file):
        findings += _each(file, code, _NETWORKING, lambda found: f"{found}: only RainyAPI sends requests")
    if module:
        findings += _each(file, code, _TEXT, lambda _: "text for people; return a code and let the app word it")
    if file.endswith("Package.swift"):
        for match in _PACKAGE.finditer(code):
            # The code has blanks in place of the address.
            address = _PACKAGE_URL.match(text, match.end())
            if not address or address[1] not in PACKAGES:
                findings.append(
                    Finding(file, _line(code, match.start()), "third-party package: the maintainer decides")
                )

    lines = text.split("\n")
    for match in _ESCAPE.finditer(code):
        line = _line(code, match.start())
        if not _has_reason(lines, line - 1):
            findings.append(Finding(file, line, f"{match[0]} without a comment that says why it is safe"))
    return findings


def _each(file: str, text: str, pattern: re.Pattern[str], message) -> list[Finding]:
    return [Finding(file, _line(text, found.start()), message(found[0])) for found in pattern.finditer(text)]


def _line(text: str, at: int) -> int:
    return text.count("\n", 0, at) + 1


def _is_test(file: str) -> bool:
    return file.startswith("Packages/RainyKit/Tests/")


def _has_reason(lines: list[str], index: int) -> bool:
    """A comment on the line, or right above it and its attributes."""
    if "//" in lines[index]:
        return True
    above = index - 1
    while above >= 0 and lines[above].strip().startswith("@"):
        above -= 1
    return above >= 0 and lines[above].strip().startswith("//")
