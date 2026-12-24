#!/usr/bin/env bash
# Runs the tests that `xcodebuild build-for-testing` built into build/DerivedData on one simulator, as CI does:
#   App/Scripts/ci-test.sh <name> <xcodebuild destination> [<test identifier>...]
# With identifiers (MudletUITests/AboutUITests), runs only those tests, as xcodebuild's -only-testing.
# A test still running after 15 minutes fails, and the others go on.
# Writes build/<name>.xcresult and build/<name>.log, the fake game's log to build/<name>-fake-game.log, the screenshots
# the tests attach to build/screenshots/<name> under the names the tests give them, and, on CI, the counts and failures
# to the job summary, which names the artifacts CI uploads them in, app-screenshots and app-test-results, or with
# ARTIFACTS set, as app-ui-<shard>-, $ARTIFACTS before screenshots and test-results. Needs xcbeautify.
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
rm -rf "$result" "build/screenshots/$name"
mkdir -p "build/screenshots/$name"

# The fake game for tests of the real engine, on the Mac, as the simulator cannot start it (MudletCoreTesting's
# FakeGameServer)
TEST_RUNNER_MUDLET_FAKE_GAME_PORT=$(scripts/start-fake-game.sh "build/$name-fake-game.log")
export TEST_RUNNER_MUDLET_FAKE_GAME_PORT
trap 'kill "$(cat "build/$name-fake-game.log.pid")" 2> /dev/null || true' EXIT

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
if [ -n "$simulator" ]; then
  # Simulator.app attaches a keyboard for as long as it shows the device, which a device booted with no app never has
  defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool true
  defaults write com.apple.iphonesimulator DevicePreferences -dict-add "$simulator" \
    '<dict><key>ConnectHardwareKeyboard</key><true/></dict>'
  xcrun simctl bootstatus "$simulator" -b > /dev/null
  open -a "$(xcode-select -p)/Applications/Simulator.app" --args -CurrentDeviceUDID "$simulator" || true
  sleep 30
  defaults read com.apple.iphonesimulator || true
  pgrep -lf Simulator.app || true
  screencapture -x "build/screenshots/$name/mac.png" || true
  # What iOS itself says of touches meanwhile, and how busy the Mac is
  xcrun simctl spawn "$simulator" log stream --level info --style compact --predicate '
    (process == "backboardd" AND category == "TouchEvents")
    OR (process == "SpringBoard" AND category BEGINSWITH "SystemGesture")
    OR (process == "testmanagerd" AND category == "Playback")
    OR (process == "Mudlet" AND eventMessage CONTAINS "TAPPROBE")' > "build/$name-system.log" 2>&1 &
  watchers=$!
  while :; do
    date -u +%FT%TZ
    sysctl -n vm.loadavg
    ps -Arcwwwxo %cpu,command | head -8 || true
    sleep 5
  done > "build/$name-load.log" 2>&1 &
  watchers="$watchers $!"
  # shellcheck disable=SC2064,SC2086
  trap "kill $watchers 2> /dev/null || true; kill \$(cat 'build/$name-fake-game.log.pid') 2> /dev/null || true" EXIT
fi

status=0
# Each test at most 15 minutes, half again the slowest that has passed (607 s, on Intel; 186 s on Apple silicon): a
# stuck one fails, and the runner is restarted for the rest, where without a limit it waits out the step's own time
xcodebuild test-without-building -project Mudlet.xcodeproj -scheme Mudlet -destination "$destination" \
  -derivedDataPath build/DerivedData -resultBundlePath "$result" ${only[@]+"${only[@]}"} \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 900 -maximum-test-execution-time-allowance 900 2>&1 \
  | tee "build/$name.log" | xcbeautify --renderer github-actions || status=$?

if [ -d "$result" ]; then
  xcrun xcresulttool export attachments --path "$result" --output-path "build/screenshots/$name" > /dev/null || true
  xcrun xcresulttool get test-results summary --path "$result" --compact > "build/$name-summary.json" || true
fi

python3 - "$name" "$destination" "build/screenshots/$name" "build/$name-summary.json" "$@" <<'PY'
import json, os, re, sys
from pathlib import Path

name, destination, shots, summary_path = sys.argv[1], sys.argv[2], Path(sys.argv[3]), Path(sys.argv[4])
named = sorted(set(sys.argv[5:]))
artifacts = os.environ.get("ARTIFACTS", "app-")
unmatched = False


def short(file_name, limit=200):
    """At most limit bytes, as a file name may have 255: a debug description's name holds the element's whole label.
    Cut from the middle, as the end holds the attachment's index and UUID, which keep the names apart."""
    if len(file_name.encode()) <= limit:
        return file_name
    head, tail = file_name[:-48], file_name[-48:]
    while head and len(f"{head}…{tail}".encode()) > limit:
        head = head[:-1]
    return f"{head}…{tail}"


# xcresulttool names each file by a UUID and lists the names the tests gave them in manifest.json
manifest = shots / "manifest.json"
if manifest.exists():
    for test in json.loads(manifest.read_text()):
        for attachment in test.get("attachments", []):
            exported = shots / attachment["exportedFileName"]
            wanted = attachment.get("suggestedHumanReadableName") or attachment["exportedFileName"]
            if exported.exists():
                # upload-artifact refuses these in a file name, and XCTest's own attachments have them
                exported.rename(shots / short(re.sub(r'[\\/"<>|*?:\r\n]', "-", wanted)))
    manifest.unlink()

lines = [f"### Tests on {name} ({destination})"]
if summary_path.exists() and summary_path.stat().st_size:
    summary = json.loads(summary_path.read_text())
    lines.append(
        f"{summary.get('result', '?')}: {summary.get('passedTests', 0)} passed, {summary.get('failedTests', 0)} failed, "
        f"{summary.get('skippedTests', 0)} skipped of {summary.get('totalTestCount', 0)}")
    for failure in summary.get("testFailures", []):
        text = failure.get("failureText", "").replace("\n", " ")
        lines.append(f"- `{failure.get('testIdentifierString', failure.get('testName', '?'))}`: {text}")
        print(f"::error title={name}: {failure.get('testName', '?')}::{text}")
    # xcodebuild passes over an identifier that matches no test, as one misspelled. Where each names a test method,
    # each runs one test, so one short is one unmatched; a class or a bundle runs an unknown number, so then only a run
    # of none shows it
    ran = summary.get("totalTestCount", 0)
    methods = all(identifier.count("/") == 2 for identifier in named)
    unmatched = bool(named) and (ran < len(named) if methods else ran == 0)
    if unmatched:
        lines.append(f"{ran} tests ran for the {len(named)} identifiers given: one or more matched no test.")
        print(f"::error title={name}::{lines[-1]}")
else:
    lines.append(f"No test results: see the log above, or the {artifacts}test-results artifact.")
lines.append(f"Screenshots: {len(list(shots.glob('*.png')))}, in the {artifacts}screenshots artifact")

if "GITHUB_STEP_SUMMARY" in os.environ:
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
        out.write("\n".join(lines) + "\n\n")
print("\n".join(lines))
sys.exit(1 if unmatched else 0)
PY

exit "$status"
