"""The files of the repository, as every check gets them."""

from __future__ import annotations

import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, Optional

ROOT = Path(__file__).resolve().parents[2]

# The text of each file by its path with `/`; None for one that is not text.
Sources = Dict[str, Optional[str]]


@dataclass(frozen=True)
class Finding:
    file: str
    line: int | None
    message: str

    def __str__(self) -> str:
        place = self.file if self.line is None else f"{self.file}:{self.line}"
        return f"{place}: {self.message}"


def load(root: Path = ROOT) -> Sources:
    """What is committed or could be: files that Git ignores are left out."""
    listed = subprocess.run(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
        cwd=root, capture_output=True, check=True,
    ).stdout.decode("utf-8")
    files = sorted({file for file in listed.split("\0") if file})
    # A file that was deleted is listed until that is staged.
    return {file: _text(root / file) for file in files if (root / file).is_file()}


def _text(path: Path) -> str | None:
    try:
        text = path.read_bytes().decode("utf-8")
    except UnicodeDecodeError:
        return None
    return None if "\0" in text else text.replace("\r\n", "\n")
