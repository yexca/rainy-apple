#!/usr/bin/env python3
"""Checks what can be checked without Xcode. See "The Repository" in docs/testing.md.

    python3 Tools/check.py                 all checks
    python3 Tools/check.py texts links     only these
"""

from __future__ import annotations

import sys

from checks import boundaries, links, repository, sensitive, texts

CHECKS = {
    "boundaries": boundaries.check,
    "texts": texts.check,
    "links": links.check,
    "sensitive": sensitive.check,
}


def main(names: list[str]) -> int:
    unknown = [name for name in names if name not in CHECKS]
    if unknown:
        print(f"No such check: {', '.join(unknown)}. There are {', '.join(CHECKS)}.")
        return 2
    sources = repository.load()
    failed = False
    for name in names or CHECKS:
        findings = CHECKS[name](sources)
        print(f"{name}: {len(findings) or 'no'} finding{'' if len(findings) == 1 else 's'}")
        for finding in findings:
            print(f"  {finding}")
        failed = failed or bool(findings)
    return 1 if failed else 0


if __name__ == "__main__":
    # A Windows console may not know the characters of a Chinese or Japanese text.
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main(sys.argv[1:]))
