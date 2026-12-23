"""Tells code, comments, and strings of a Swift file apart."""

from __future__ import annotations

import re
from dataclasses import dataclass

_OPENING = re.compile(r'(#*)("""|")')
_ESCAPES = {"n": "\n", "r": "\r", "t": "\t", "0": "\0", '"': '"', "'": "'", "\\": "\\"}
# Stands for a line break that a backslash takes out of a string.
_JOINED = "\ue000"


@dataclass(frozen=True)
class Literal:
    line: int
    # The text before, between, and after the interpolations.
    parts: tuple[str, ...]
    # The code in front of it.
    before: str


@dataclass(frozen=True)
class Swift:
    # The source with blanks in place of comments and the text of strings.
    code: str
    literals: list[Literal]


class Unreadable(Exception):
    def __init__(self, line: int) -> None:
        super().__init__(f"line {line}")
        self.line = line


def read(source: str) -> Swift:
    """Raises `Unreadable` for a string that does not end, rather than guess what the rest of the file is."""
    reader = _Reader(source)
    reader.read_code(0, in_interpolation=False)
    literals = [literal for _, literal in sorted(reader.literals, key=lambda found: found[0])]
    return Swift("".join(reader.code), literals)


class _Reader:
    def __init__(self, source: str) -> None:
        self.source = source
        self.code = list(source)
        self.literals: list[tuple[int, Literal]] = []

    def read_code(self, at: int, in_interpolation: bool) -> int:
        start, depth = at, 0
        while at < len(self.source):
            opening = _OPENING.match(self.source, at)
            if self.source.startswith("//", at):
                at = self._blank(at, self._end_of_line(at))
            elif self.source.startswith("/*", at):
                at = self._blank(at, self._end_of_comment(at))
            elif opening:
                at = self._read_literal(opening)
            else:
                character = self.source[at]
                at += 1
                if character == "(":
                    depth += 1
                elif character == ")":
                    if in_interpolation and depth == 0:
                        return at
                    depth -= 1
        if in_interpolation:
            raise Unreadable(self._line(start))
        return at

    def _read_literal(self, opening: re.Match[str]) -> int:
        hashes, quotes = opening.groups()
        closing, escape = quotes + hashes, "\\" + hashes
        before = "".join(self.code[max(0, opening.start() - 80):opening.start()]).rstrip()
        parts, text, at = [], "", self._blank(*opening.span())
        while not self.source.startswith(closing, at):
            if at >= len(self.source) or (quotes == '"' and self.source[at] == "\n"):
                raise Unreadable(self._line(opening.start()))
            if self.source.startswith(escape + "(", at):
                parts.append(text)
                text = ""
                at = self.read_code(self._blank(at, at + len(escape) + 1), in_interpolation=True)
            elif self.source.startswith(escape, at):
                character, end = self._read_escape(at + len(escape))
                text += character
                at = self._blank(at, end)
            else:
                text += self.source[at]
                at = self._blank(at, at + 1)
        parts.append(text)
        if quotes == '"""':
            parts = self._without_indentation(parts, at)
        literal = Literal(self._line(opening.start()), tuple(parts), before)
        self.literals.append((opening.start(), literal))
        return self._blank(at, at + len(closing))

    def _read_escape(self, at: int) -> tuple[str, int]:
        scalar = re.compile(r"u\{([0-9A-Fa-f]+)\}").match(self.source, at)
        if scalar:
            return chr(int(scalar[1], 16)), scalar.end()
        line_break = re.compile(r"[ \t]*\n").match(self.source, at)
        if line_break:
            return _JOINED, line_break.end()
        character = self.source[at:at + 1]
        return _ESCAPES.get(character, character), at + 1

    def _without_indentation(self, parts: list[str], closing: int) -> list[str]:
        indentation = self.source[self.source.rfind("\n", 0, closing) + 1:closing]
        parts = [part.replace("\n" + indentation, "\n").replace(_JOINED + indentation, "") for part in parts]
        # The line breaks next to the quotes are not part of the text.
        parts[0] = parts[0][1:]
        parts[-1] = parts[-1][:-1]
        return parts

    def _blank(self, start: int, end: int) -> int:
        for at in range(start, end):
            if self.source[at] != "\n":
                self.code[at] = " "
        return end

    def _line(self, at: int) -> int:
        return self.source.count("\n", 0, at) + 1

    def _end_of_line(self, at: int) -> int:
        end = self.source.find("\n", at)
        return len(self.source) if end < 0 else end

    def _end_of_comment(self, at: int) -> int:
        depth = 0
        for mark in re.compile(r"/\*|\*/").finditer(self.source, at):
            depth += 1 if mark[0] == "/*" else -1
            if depth == 0:
                return mark.end()
        raise Unreadable(self._line(at))
