#!/usr/bin/env python3
"""Which UI tests failed only because the simulator's own system stopped answering?

Reads the xcodebuild log given and prints them, one a line, as Target/Class/test. Prints nothing if
any failure says something else: the app may be at fault then, and running it again would hide that.
"""
import re
import sys

FAILED = re.compile(r"Test Case '-\[(\w+)\.(\w+) (\w+)\]' failed")
ERROR = re.compile(r"error: -\[(\w+)\.(\w+) (\w+)\] : (.*)")
# XCUITest asks the system, not the app, for this list (24 and 25 Dec, two runs lost to it).
SYSTEM = "Failed to get list of active applications"


def main(path):
    lines = open(path, errors="replace").read().splitlines()
    failed = {m.groups() for m in map(FAILED.search, lines) if m}
    errors = [m.groups() for m in map(ERROR.search, lines) if m]
    if not failed or failed != {e[:3] for e in errors} or any(SYSTEM not in e[3] for e in errors):
        return
    for name in sorted(failed):
        print("/".join(name))


if __name__ == "__main__":
    main(sys.argv[1])
