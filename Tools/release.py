#!/usr/bin/env python3
"""Prints the version of the app. With a tag, it first checks that the tag can be released.

    python3 Tools/release.py [v1.2.3]
"""

from __future__ import annotations

import re
import sys

from checks import repository

SETTINGS = "Config/Base.xcconfig"
_VERSION = re.compile(r"^MARKETING_VERSION = (\d+\.\d+\.\d+)$", re.MULTILINE)


def version(sources: repository.Sources, tag: str | None = None) -> str:
    """Raises `ValueError` when there is no version, or when the tag is not ready."""
    found = _VERSION.findall(sources.get(SETTINGS) or "")
    if len(found) != 1:
        raise ValueError(f"{SETTINGS} has no MARKETING_VERSION such as 1.2.3")
    if tag is not None:
        if tag != f"v{found[0]}":
            raise ValueError(f"the tag {tag} is not the version {found[0]} of {SETTINGS}")
        note = f"docs/history/{tag}.md"
        if not (sources.get(note) or "").strip():
            raise ValueError(f"{note} has no release note")
    return found[0]


if __name__ == "__main__":
    try:
        print(version(repository.load(), *sys.argv[1:2]))
    except ValueError as problem:
        sys.exit(f"error: {problem}")
