#!/usr/bin/env python3
"""Prints the destination of an iPhone simulator on the newest iOS.

    xcodebuild test -scheme RainyKit -destination "$(python3 Tools/simulator.py)"

Which simulators there are changes with every Xcode, so naming one does not last.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys

_IOS = re.compile(r"\.iOS-(\d+(?:-\d+)*)$")


def destination(devices: dict[str, list[dict]]) -> str | None:
    """Takes the `devices` of `simctl list devices available --json`."""
    versions = {runtime: _IOS.search(runtime) for runtime in devices}
    systems = [runtime for runtime, version in versions.items() if version]
    for runtime in sorted(systems, key=lambda name: [int(n) for n in versions[name][1].split("-")], reverse=True):
        for device in devices[runtime]:
            if device["name"].startswith("iPhone"):
                return f"platform=iOS Simulator,id={device['udid']}"
    return None


if __name__ == "__main__":
    listing = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "available", "--json"], check=True, stdout=subprocess.PIPE
    ).stdout
    found = destination(json.loads(listing)["devices"])
    if found is None:
        sys.exit("error: there is no iPhone simulator")
    print(found)
