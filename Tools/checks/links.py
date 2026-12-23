"""Every link between the pages leads to a file and a heading that are there."""

from __future__ import annotations

import posixpath
import re
from urllib.parse import unquote

from .repository import Finding, Sources

_LINK = re.compile(r"\]\(\s*<?([^)\s>]+)")
_CODE = re.compile(r"`+[^`]*`+")
_HEADING = re.compile(r"#{1,6}\s+(.+?)\s*#*$")
_FENCE = re.compile(r"\s*(```|~~~)")
_SCHEME = re.compile(r"[a-z][a-z0-9+.-]*:", re.IGNORECASE)


def check(sources: Sources) -> list[Finding]:
    pages = {file: text for file, text in sources.items() if text is not None and file.endswith(".md")}
    headings = {file: _anchors(text) for file, text in pages.items()}
    # Compares names itself: Windows and the Mac find `docs/App.md`, and GitHub does not.
    folders = {posixpath.dirname(file) for file in sources}
    folders |= {parent for folder in set(folders) for parent in _parents(folder)}

    findings = []
    for file, text in pages.items():
        for number, line in _prose(text):
            for target in _LINK.findall(_CODE.sub("", line)):
                if _SCHEME.match(target) or target.startswith("//"):
                    continue
                path, _, anchor = unquote(target).partition("#")
                found = posixpath.normpath(posixpath.join(posixpath.dirname(file), path)) if path else file
                if found not in sources and found not in folders:
                    findings.append(Finding(file, number, f"links to {target}, which is not in the repository"))
                elif anchor and found in headings and anchor not in headings[found]:
                    findings.append(Finding(file, number, f"links to {target}, and {found} has no such heading"))
    return findings


def _prose(text: str):
    """The lines outside of code blocks, with their numbers."""
    fence = None
    for number, line in enumerate(text.split("\n"), start=1):
        mark = _FENCE.match(line)
        if mark and fence in (None, mark[1]):
            fence = None if fence else mark[1]
        elif not fence:
            yield number, line


def _anchors(text: str) -> set[str]:
    """The anchors GitHub gives to the headings."""
    anchors: set[str] = set()
    for _, line in _prose(text):
        heading = _HEADING.match(line)
        if not heading:
            continue
        title = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading[1]).lower()
        slug = re.sub(r"[^\w\- ]", "", title).replace(" ", "-")
        anchor, count = slug, 0
        while anchor in anchors:
            count += 1
            anchor = f"{slug}-{count}"
        anchors.add(anchor)
    return anchors


def _parents(folder: str):
    while folder:
        folder = posixpath.dirname(folder)
        yield folder or "."
