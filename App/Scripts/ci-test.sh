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
# A probe, never to be merged: the first tap of a first launch, on a simulator erased each time
end=$((SECONDS + 100 * 60))
round=0
: > "build/$name.log"
: > "$touches"
while [ "$SECONDS" -lt "$end" ]; do
  round=$((round + 1))
  way=$([ $((round % 2)) = 0 ] && echo busy || echo plain)
  xcrun simctl shutdown "$simulator" > /dev/null 2>&1 || true
  xcrun simctl erase "$simulator"
  xcrun simctl bootstatus "$simulator" -b > /dev/null
  xcrun simctl spawn "$simulator" log stream --style compact --predicate \
    '(subsystem == "com.apple.BackBoard" AND category == "TouchEvents")
      OR (subsystem == "com.apple.recap" AND category == "Playback")
      OR (subsystem == "org.mudlet.mudlet" AND category == "TapProbe")' > "build/$name-round-touches.log" 2>&1 &
  touches_pid=$!
  hogs=()
  if [ "$way" = busy ]; then
    for _ in 1 2 3; do yes > /dev/null & hogs+=($!); done
  fi
  rm -rf "$result"
  status=0
  xcodebuild test-without-building -project Mudlet.xcodeproj -scheme Mudlet -destination "$destination" \
    -derivedDataPath build/DerivedData -resultBundlePath "$result" ${only[@]+"${only[@]}"} \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 900 \
    > "build/$name-round.log" 2>&1 || status=$?
  for hog in ${hogs[@]+"${hogs[@]}"}; do kill "$hog" || true; done
  stop_touches
  { echo "ROUND $round $way: status $status"; cat "build/$name-round-touches.log"; } >> "$touches"
  {
    echo "ROUND $round $way: status $status, at $((SECONDS / 60)) min"
    grep -E "error:|Test Case .*(passed|failed)|Synthesize|Checking exist|Start Test|Open org|Launch" \
      "build/$name-round.log" || true
  } | tee -a "build/$name.log" | grep -E "ROUND|error:|passed|failed" || true
  if [ "$status" != 0 ]; then
    mkdir -p "build/screenshots/$name/failed-$round-$way"
    xcrun xcresulttool export attachments --path "$result" --output-path "build/screenshots/$name/failed-$round-$way" \
      > /dev/null || true
  fi
done
echo "::error::a probe, failed to keep its log"
exit 1
