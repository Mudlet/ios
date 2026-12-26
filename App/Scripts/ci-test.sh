#!/usr/bin/env bash
# Runs the tests that `xcodebuild build-for-testing` built into build/DerivedData on one simulator, as CI does:
#   App/Scripts/ci-test.sh <name> <xcodebuild destination> [<test identifier>...]
# With identifiers (MudletUITests/AboutUITests), runs only those tests, as xcodebuild's -only-testing.
# A test still running after 15 minutes fails, and the others go on.
# Writes build/<name>.xcresult and build/<name>.log, the fake game's log to build/<name>-fake-game.log, the screenshots
# the tests attach to build/screenshots/<name> under the names the tests give them, and, on CI, the counts and failures
# to the job summary, which names the artifacts CI uploads them in, app-screenshots and app-test-results, or with
# ARTIFACTS set, as app-ui-<shard>-, $ARTIFACTS before screenshots and test-results. Where the tests fail, leaves the
# simulator's own log of the touches it was sent in build/<name>-touches.log: "A tap that did nothing" in
# CONTRIBUTING.md. Needs xcbeautify.
set -euo pipefail

name=$1
destination=$2
shift 2
# macOS's bash 3.2 takes an empty array for unset under set -u, hence the ${only[@]+...} below
only=()
for test in "$@"; do
  only+=("-only-testing:$test")
done
result=build/$name.xcresult
touches=build/$name-touches.log
rm -rf "$result" "build/screenshots/$name" "$touches"
mkdir -p "build/screenshots/$name"

# The fake game for tests of the real engine, on the Mac, as the simulator cannot start it (MudletCoreTesting's
# FakeGameServer)
TEST_RUNNER_MUDLET_FAKE_GAME_PORT=$(scripts/start-fake-game.sh "build/$name-fake-game.log")
export TEST_RUNNER_MUDLET_FAKE_GAME_PORT
touches_pid=
stop_touches() {
  if [ -n "$touches_pid" ]; then
    kill "$touches_pid" 2> /dev/null || true
    touches_pid=
  fi
}
trap 'stop_touches; kill "$(cat "build/$name-fake-game.log.pid")" 2> /dev/null || true' EXIT

# The simulator booted before the tests: a run of UI tests alone would otherwise boot it in its first launch, which
# XCTest gives up on after about a minute ("Timed out while launching application")
simulator=$(python3 -c '
import json, subprocess, sys
fields = dict(f.split("=", 1) for f in sys.argv[1].split(",") if "=" in f)
listed = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
for runtime, devices in listed["devices"].items():
    if "OS" in fields and not runtime.endswith("iOS-" + fields["OS"].replace(".", "-")):
        continue
    for device in devices:
        if device["name"] == fields.get("name"):
            print(device["udid"]); sys.exit()
' "$destination")
# A probe, never to be merged: the named test on a simulator erased each time, by turns with and without iOS's tip on
# sliding a finger over the letters marked as shown
key=DidShowContinuousPathIntroduction
tip() { xcrun simctl spawn "$simulator" defaults read "$1" "$key" 2>&1 | tail -1 || true; }
end=$((SECONDS + 80 * 60))
round=0
: > "build/$name.log"
while [ "$SECONDS" -lt "$end" ]; do
  round=$((round + 1))
  way=$([ $((round % 2)) = 0 ] && echo marked || echo plain)
  xcrun simctl shutdown "$simulator" > /dev/null 2>&1 || true
  xcrun simctl erase "$simulator"
  xcrun simctl bootstatus "$simulator" -b > /dev/null
  if [ "$way" = marked ]; then
    xcrun simctl spawn "$simulator" defaults write com.apple.keyboard.preferences "$key" -bool true
  fi
  before=$(tip com.apple.keyboard.preferences)
  shots=
  if [ "$round" -le 6 ]; then
    mkdir -p "build/screenshots/$name/shots-$round-$way"
    (n=100; while :; do n=$((n + 1)); xcrun simctl io "$simulator" screenshot --type=jpeg \
      "build/screenshots/$name/shots-$round-$way/$n.jpg" > /dev/null 2>&1; sleep 0.5; done) &
    shots=$!
  fi
  rm -rf "$result"
  status=0
  xcodebuild test-without-building -project Mudlet.xcodeproj -scheme Mudlet -destination "$destination" \
    -derivedDataPath build/DerivedData -resultBundlePath "$result" ${only[@]+"${only[@]}"} \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 900 \
    > "build/$name-round.log" 2>&1 || status=$?
  if [ -n "$shots" ]; then kill "$shots" || true; fi
  {
    echo "ROUND $round $way: status $status, tip before [$before], after [$(tip com.apple.keyboard.preferences)]"
    grep -E "error:|Test Case .*(passed|failed)|Typing|Type '|Synthesize|Waiting for|Checking exist" \
      "build/$name-round.log" || true
  } | tee -a "build/$name.log" | grep -E "ROUND|error:|passed|failed" || true
  if [ "$status" != 0 ]; then
    xcrun xcresulttool export attachments --path "$result" --output-path "build/screenshots/$name/failed-$round-$way" \
      > /dev/null || true
  fi
done
echo "::error::a probe, failed to keep its log"
exit 1
