#!/usr/bin/env bash
# The steps CI runs on a Mac (.github/workflows/build.yml).
#   ci-mac.sh tools                 pick Xcode 26, fetch XcodeGen, make the project
#   ci-mac.sh build                 build the app and its tests for the simulator, pack them
#   ci-mac.sh test "<targets>"      run those tests from the packed build
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p build

XCODEGEN=2.49.1
XCODEGEN_SHA=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b

# Lines are cut short and stripped to printable text: a very long log line once cut a step off.
clean() { tr -cd '\11\12\40-\176' | cut -c1-400 | sed 's/::/: :/g'; }
show() { grep -E "error:|Test Case .*failed|Test Case .*UITests.*passed|Executed [0-9]+ test|\*\* " | clean | tail -n 300; }
context() {
  echo "---- failure context ----"
  grep -nE -A8 "Testing failed|Failing tests|error:|: error|failed \(|Test crashed|Restarting after|Early unexpected exit|Fatal error|Assertion failed" "$1" | clean | tail -n 200
  echo "---- last lines of $1 ----"; tail -n 80 "$1" | clean
}

iphone() {
  xcrun simctl list devices available -j | python3 -c "
import json, sys
devices = json.load(sys.stdin)['devices']
for runtime in sorted((k for k in devices if 'iOS' in k), reverse=True):
    for device in devices[runtime]:
        if device['name'].startswith('iPhone'):
            print(device['udid']); sys.exit(0)
sys.exit('no iPhone simulator found')"
}

# Turns off the simulator's background services that no test uses (Siri, Health, Photos analysis...),
# before it boots, so they leave the processor to the app. The list and the method are from
# appium/appium-workflows, slim-simulator (Apache-2.0); chronod stays on, for the widgets.
slim() {
  local dir="$HOME/Library/Developer/CoreSimulator/Devices/$1/data/var/db/com.apple.xpc.launchd"
  mkdir -p "$dir"
  python3 - scripts/simulator-off.txt "$dir/disabled.plist" <<'PY'
import plistlib, sys
labels = [line.strip() for line in open(sys.argv[1]) if line.strip()]
with open(sys.argv[2], "wb") as out:
    plistlib.dump({label: True for label in labels}, out)
print("simulator services off:", len(labels))
PY
}

tools() {
  set -e
  XC=$(ls -d /Applications/Xcode_${XCODE:-26}*.app 2>/dev/null | sort -V | tail -n 1)
  test -n "$XC" || { ls /Applications | grep -i xcode; echo "no Xcode 26 on this image"; exit 1; }
  sudo xcode-select -s "$XC"
  xcodebuild -version
  sysctl -n machdep.cpu.brand_string hw.ncpu hw.memsize
  # The released binary. Homebrew has none for the Intel Macs and spent 9 minutes compiling it.
  curl -fsSL --retry 3 -o build/xcodegen.zip "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN/xcodegen.zip"
  echo "$XCODEGEN_SHA  build/xcodegen.zip" | shasum -a 256 -c
  unzip -q -o build/xcodegen.zip -d build
  build/xcodegen/bin/xcodegen generate
}

build() {
  UDID=$(iphone) || exit 1
  # Xcode's compilation cache is keyed on file contents, so it still hits after a fresh checkout
  # (a kept DerivedData folder does not: every file has a new date and is compiled again).
  xcodebuild build-for-testing -project Invictus.xcodeproj -scheme Invictus -destination "platform=iOS Simulator,id=$UDID" \
    -derivedDataPath build/DD COMPILATION_CACHE_ENABLE_CACHING=YES COMPILATION_CACHE_ENABLE_DIAGNOSTIC_REMARKS=YES \
    CODE_SIGNING_ALLOWED=NO > build/build.log 2>&1
  st=$?
  show < build/build.log
  grep -iE "cache (hit|miss)|cacheable tasks" build/build.log | clean | sort | uniq -c | sort -rn | head -n 5
  [ "$st" = 0 ] || { context build/build.log; exit 1; }
  # With two optional closures, one after the brackets can land on the wrong one: Undo did nothing
  # for that reason. Swift only warns, so it fails here.
  if grep 'unlabeled trailing closure' build/build.log | clean | sort -u | grep .; then
    echo "::error::Name the closure in the call above."; exit 1
  fi
  tar -C build/DD/Build -czf build/products.tgz Products
  ls -lh build/products.tgz
}

run_tests() {
  read -ra names <<< "$1"
  only=(); for name in "${names[@]}"; do only+=("-only-testing:$name"); done
  UDID=$(iphone) || exit 1
  mkdir -p build/snapshots
  tar -C build -xzf build/products.tgz
  RUN=$(ls build/Products/*.xctestrun | head -n 1)
  slim "$UDID"
  # Boot first and wait: a cold simulator made the UI test runner time out
  # ("Timed out waiting for AX loaded notification").
  xcrun simctl boot "$UDID" || true
  xcrun simctl bootstatus "$UDID" -b | tail -n 2
  # Tests see SNAPSHOT_DIR and PERF (xcodebuild passes TEST_RUNNER_* through without the prefix).
  export TEST_RUNNER_SNAPSHOT_DIR="$PWD/build/snapshots"
  [ -z "${PERF:-}" ] || export TEST_RUNNER_PERF=1
  BEGAN=$(date "+%Y-%m-%d %H:%M:%S")
  # Once more only when the runner failed to start or the simulator's system stopped answering, never
  # when a check of the app failed.
  for try in 1 2; do
    xcodebuild test-without-building -xctestrun "$RUN" -destination "platform=iOS Simulator,id=$UDID" \
      "${only[@]}" -resultBundlePath "build/Tests-$try.xcresult" > build/test.log 2>&1
    st=$?
    show < build/test.log
    grep -E "measured \[|^warm-up:" build/test.log | clean
    echo "::group::Steps of the UI tests, with times"
    grep -E "^ +t = |Test Case .*started" build/test.log | clean | cut -c1-160
    echo "::endgroup::"
    if [ "$try" = 1 ] && [ "$st" != 0 ] && grep -q "failed to initialize for UI testing" build/test.log; then
      echo "UI test runner failed to start; trying once more"; continue
    fi
    if [ "$try" = 1 ] && [ "$st" != 0 ]; then
      again=$(python3 scripts/system-faults.py build/test.log)
      if [ -n "$again" ]; then
        echo "::warning::The simulator stopped answering, so these run once more: $(echo $again)"
        cp build/test.log build/test-1.log
        only=(); for name in $again; do only+=("-only-testing:$name"); done
        xcrun simctl shutdown "$UDID"; xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b | tail -n 2
        continue
      fi
    fi
    break
  done
  # The Live Activity is drawn by other processes, so why it stayed empty is only in the system's log.
  if [[ "$1" == *EvidenceUITests* ]]; then
    echo "::group::Live Activity in the system log"
    xcrun simctl spawn "$UDID" log show --start "$BEGAN" --info --style compact --predicate \
      'subsystem == "invictus.card" OR process == "InvictusWidget" OR (process == "chronod" AND (eventMessage CONTAINS[c] "activity" OR eventMessage CONTAINS "invictus" OR messageType == error OR messageType == fault)) OR (process == "SpringBoard" AND messageType == error AND eventMessage CONTAINS "invictus")' > build/live.log 2>&1
    # From the first card on, without the chatter of processes being watched.
    sed -n '/invictus.card/,$p' build/live.log | grep -E "^[0-9-]+ [0-9:.]+ +(Df|E |F |I |A )" | grep -vE "ExtensionManager|Sending activity changes|Adding descriptor for changed [a-z]+ extension|runningboard|RunningBoard|apple.xpc|BoardServices|keep-alive|libxpc|pushToken|placeholder|replicat|cfprefsd|CFPrefsD" | clean | cut -c12-420 | head -n 420
    ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i invictus
    echo "::endgroup::"
  fi
  [ "$st" = 0 ] && exit 0
  grep -n -B45 -A100 "screen missing" build/test.log | clean | head -n 190
  xcrun xcresulttool get test-results summary --path "build/Tests-$try.xcresult" 2>&1 | clean | head -n 120
  context build/test.log
  exit 1
}

case "$1" in
  tools) tools ;;
  build) build ;;
  test) run_tests "$2" ;;
  *) echo "usage: ci-mac.sh tools|build|test" >&2; exit 2 ;;
esac
