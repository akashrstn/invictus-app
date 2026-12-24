#!/usr/bin/env python3
"""Splits the UI test classes over several Macs for CI, as a GitHub Actions matrix (JSON).

    ui-shards.py 3            # three Macs with the UI tests (the first also runs the unit tests)
    ui-shards.py --only InvictusUITests/GoalsUITests

Classes are read from UITests/*.swift, so a new test file is picked up by itself. The longest
class goes first, each to the Mac with the least work so far.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
# These skip themselves without PERF=1 and have a Mac of their own (the screenshots job).
PERF = ["EvidenceUITests", "PerfUITests"]
# Runs first (classes go by name): on a fresh simulator the first touch can last 12 s, and a tap that
# long is not a tap to the app.
WARM_UP = "AWarmUpUITests"
# Seconds measured on CI, only to balance the Macs. A class that is not here counts 45 s a test.
SECONDS = {
    "AutonomyActivityUITests": 116, "BlockActionsUITests": 107, "DayTimesUITests": 65, "FocusTimerUITests": 28,
    "GoalsUITests": 36, "GymUITests": 173, "LaunchUITests": 11, "LockUITests": 161, "MealsUITests": 91,
    "MoneyUITests": 51, "NightUITests": 448, "PairingUITests": 36, "QuickAddUITests": 144, "ReplanUITests": 42,
    "RoutinesUITests": 104, "SearchUITests": 118, "SmallTasksUITests": 131, "StuckUITests": 51,
    "TabShellUITests": 111, "TodayUITests": 60, "WeekUITests": 180,
}
UNIT_SECONDS = 115


def classes():
    """Every XCTestCase class in UITests, with its number of tests."""
    found = {}
    for path in sorted((ROOT / "UITests").glob("*.swift")):
        name = None
        for line in path.read_text(encoding="utf-8").splitlines():
            start = re.match(r"(?:final )?class (\w+): XCTestCase", line)
            if start:
                name = start.group(1)
                found[name] = 0
            elif name and re.match(r"\s+func test\w*\(", line):
                found[name] += 1
    return found


def shards(count):
    found = classes()
    weights = {name: SECONDS.get(name, 45 * tests) for name, tests in found.items() if name not in PERF + [WARM_UP]}
    macs = [{"tests": (["InvictusTests"] if i == 0 else []) + ["InvictusUITests/" + WARM_UP], "load": UNIT_SECONDS if i == 0 else 0} for i in range(count)]
    for name in sorted(weights, key=lambda n: (-weights[n], n)):
        mac = min(macs, key=lambda m: m["load"])
        mac["tests"].append("InvictusUITests/" + name)
        mac["load"] += weights[name]
    return [{"name": f"tests {i + 1}", "tests": " ".join(m["tests"])} for i, m in enumerate(macs)]


if __name__ == "__main__":
    if sys.argv[1] == "--only":
        if not re.fullmatch(r"\w+(/\w+){0,2}", sys.argv[2]):
            sys.exit("not a test name: Target, Target/Class or Target/Class/test")
        warm_up = f"InvictusUITests/{WARM_UP} " if sys.argv[2].startswith("InvictusUITests/") else ""
        print(json.dumps([{"name": "one test", "tests": warm_up + sys.argv[2]}]))
    else:
        print(json.dumps(shards(int(sys.argv[1]))))
