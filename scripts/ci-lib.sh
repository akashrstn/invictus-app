# Shared helpers for the build workflow's test steps. Sourced, not run: `. scripts/ci-lib.sh`.
# Lines are cut short and stripped to printable text: a very long log line once cut a step off.
clean() { tr -cd '\11\12\40-\176' | cut -c1-400 | sed 's/::/: :/g'; }
show() { grep -E "error:|Test Case .*failed|Test Case .*UITests.*passed|Executed [0-9]+ test|TEST (SUCCEEDED|FAILED|BUILD SUCCEEDED|BUILD FAILED)|\*\* BUILD" | clean | tail -n 300; }
context() {
  echo "---- failure context ----"
  grep -nE -A8 "Testing failed|Failing tests|error:|: error|failed \(|Test crashed|Restarting after|Early unexpected exit|Fatal error|Assertion failed" "$1" | clean | tail -n 200
  echo "---- last lines of $1 ----"; tail -n 80 "$1" | clean
}
summary() { xcrun xcresulttool get test-results summary --path "$1" 2>&1 | clean | head -n 120; }
# Failing test names from a result bundle, one per line, for the run's summary page.
failing() {
  xcrun xcresulttool get test-results tests --path "$1" 2>/dev/null | python3 -c '
import json, sys
try: d = json.load(sys.stdin)
except Exception: sys.exit(0)
def walk(n, path):
    name = n.get("name", "")
    kids = n.get("children") or []
    if n.get("nodeType") == "Test Case" and n.get("result") == "Failed":
        msgs = [c.get("name", "") for c in kids if c.get("nodeType") == "Failure Message"]
        print("- `" + "/".join(path + [name]) + "`" + (": " + msgs[0][:200] if msgs else ""))
    for c in kids: walk(c, path + ([name] if n.get("nodeType") in ("Unit test bundle", "UI test bundle", "Test Suite") else []))
for t in d.get("testNodes", []): walk(t, [])
' || true
}
note() { echo "$1" >> "$GITHUB_STEP_SUMMARY"; }
# Seconds since the job started, for the timing lines on the summary page.
since() { echo $(( $(date +%s) - JOB_START )); }
