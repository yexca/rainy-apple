"""Nothing in the repository gives away an account, a server, or a person.

A finding names the place and never the value, so the output can be shared.
"""

from __future__ import annotations

import ipaddress
import re

from .repository import Finding, Sources

# Hosts that may be named, and why. Subdomains count too.
HOSTS = {
    "github.com": "the public repositories",
    "www.apple.com": "the document type of property lists",
    "nas": "made up, for the tests of addresses",
    "nas.local": "made up, for the tests of addresses",
    "192.168.1.5": "made up, for the tests of addresses",
    "fd00::1": "made up, for the tests of addresses",
    "100.64.0.0": "the range of Tailscale, where plain HTTP is allowed",
}
# Text of others that is kept as it is.
SKIPPED = {"LICENSE"}

_RESERVED = re.compile(r"(?:.*\.)?(?:example(?:\.(?:com|net|org))?|test|invalid|localhost)")
_DOCUMENTATION = [ipaddress.ip_network(net) for net in ("192.0.2.0/24", "198.51.100.0/24", "203.0.113.0/24")]

_FILE = re.compile(
    r"(?:.*/)?(?:\.env(?:\..+)?|Local\.xcconfig|AGENTS\.local\.md"
    r"|[^/]+\.(?:p8|p12|pem|key|cer|mobileprovision|log|xcresult))",
    re.IGNORECASE,
)
_CREDENTIALS = [
    # A session token of Rainy: 32 random bytes in base64url.
    re.compile(r"(?<![\w-])(?=[\w-]*[0-9])(?=[\w-]*[a-z])(?=[\w-]*[A-Z])[A-Za-z0-9_-]{43}(?![\w-])"),
    re.compile(r"-----BEGIN (?:[A-Z]+ )*PRIVATE KEY-----"),
    re.compile(r"\b(?:gh[pousr]_|github_pat_|glpat-|xox[abprs]-|sk-|AKIA|AIza)[A-Za-z0-9_-]{16,}"),
    re.compile(r"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\."),
]
_SECRET = re.compile(
    r"\w*(?:password|passwd|secret|token|api_?key)\w*[\"']?\s*(?::(?:\s*String\s*=)?|=)\s*"
    r"(?:\"(?P<quoted>[^\"\s\\]{8,})\"|(?<==)(?P<bare>[^\s\"'`<$(){}]{8,}))",
    re.IGNORECASE,
)
_MADE_UP = re.compile(r"(?:test|example|fake|wrong)[-_]", re.IGNORECASE)
_TEAM = re.compile(r"\bDEVELOPMENT_TEAM\b\s*=\s*\"?(?!ABCDE12345\b)[A-Z0-9]{10}\b")
_HOME = re.compile(r"(?:/(?:Users|home)/|[A-Za-z]:\\+Users\\+)(?!Shared\b)[\w.-]+")
_URL = re.compile(
    r"\b(?:https?|wss?)://(?:[^\s/@\"'<>]*@)?(\[[0-9A-Fa-f:.]+\]|[^\s/:?#\"'`<>()\[\]\\|,，。）]+)",
    re.IGNORECASE,
)
_ADDRESS = re.compile(r"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d]|\.\d)")
# `icon@2x.png` is the name of a picture.
_MAIL = re.compile(r"[\w.+-]+@(?!\dx\.)((?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,})\b")


def check(sources: Sources) -> list[Finding]:
    findings: list[Finding] = []
    for file, text in sources.items():
        if _FILE.fullmatch(file):
            findings.append(Finding(file, None, "this kind of file stays out of the repository"))
        if text is None or file in SKIPPED:
            continue
        for number, line in enumerate(text.split("\n"), start=1):
            findings += [Finding(file, number, message) for message in _check_line(line)]
    return findings


def _check_line(line: str) -> list[str]:
    messages = []
    secrets = [found["quoted"] or found["bare"] for found in _SECRET.finditer(line)]
    if any(pattern.search(line) for pattern in _CREDENTIALS):
        messages.append("looks like a token or a key")
    elif any(not _MADE_UP.match(secret) for secret in secrets):
        messages.append("a password or token with a value; made-up ones start with test-")
    if _TEAM.search(line):
        messages.append("names a developer's team; it belongs in Config/Local.xcconfig")
    if _HOME.search(line):
        messages.append("names somebody's home folder")
    if any(not _may_be_named(host) for host in _URL.findall(line) + _ADDRESS.findall(line)):
        messages.append("names a server; use example.com, or list it in Tools/checks/sensitive.py with the reason")
    if any(not _RESERVED.fullmatch(host.lower()) for host in _MAIL.findall(_URL.sub("", line))):
        messages.append("a mail address; use example.com")
    return messages


def _may_be_named(host: str) -> bool:
    host = host.lower().strip("[]").rstrip(".")
    if _RESERVED.fullmatch(host) or any(host == known or host.endswith(f".{known}") for known in HOSTS):
        return True
    try:
        address = ipaddress.ip_address(host)
    except ValueError:
        # Four numbers that are no address, such as a version.
        return bool(_ADDRESS.fullmatch(host))
    return address.is_loopback or address.is_unspecified or any(
        address.version == net.version and address in net for net in _DOCUMENTATION
    )
