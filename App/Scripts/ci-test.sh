#!/usr/bin/env bash
# Runs the tests that `xcodebuild build-for-testing` built into build/DerivedData on one simulator, as CI does:
#   App/Scripts/ci-test.sh <name> <xcodebuild destination> [<test identifier>...]
# With identifiers (MudletUITests/AboutUITests), runs only those tests, as xcodebuild's -only-testing.
# A test still running after 15 minutes fails, and the others go on.
# Writes build/<name>.xcresult and build/<name>.log, the fake game's log to build/<name>-fake-game.log, the screenshots
# the tests attach to build/screenshots/<name> under the names the tests give them, and, on CI, the counts and failures
# to the job summary, which names the artifacts CI uploads them in, app-screenshots and app-test-results, or with
# ARTIFACTS set, as app-ui-<device>-<shard>-, $ARTIFACTS before screenshots and test-results. Where the tests fail,
# leaves the simulator's own log of the touches it was sent in build/<name>-touches.log: "A tap that did nothing" in
# CONTRIBUTING.md. Where that log shows the simulator losing a touch in every test that failed (lost-touches.py), runs
# those tests once more, into build/again-<name>.*, and passes if they pass, with a warning for each. Needs xcbeautify.
set -euo pipefail

name=$1
destination=$2
shift 2
# macOS's bash 3.2 takes an empty array for unset under set -u, hence the ${only[@]+...} below
only=()
for test in "$@"; do
  only+=("-only-testing:$test")
done
touches=build/$name-touches.log
lost=build/$name-lost-touches.txt
# Not <name>-again: ui-test-shards.py reads every <device>-<shard>*.log and *-summary.json as a shard's own
again=again-$name
rm -rf "$touches" "$lost" "build/$again".* "build/$again-touches.log" "build/$again-results.json" \
  "build/screenshots/$again"
mkdir -p build

# The fake game for tests of the real engine, on the Mac, as the simulator cannot start it (MudletCoreTesting's
# FakeGameServer)
TEST_RUNNER_MUDLET_FAKE_GAME_PORT=$(scripts/start-fake-game.sh "build/$name-fake-game.log")
export TEST_RUNNER_MUDLET_FAKE_GAME_PORT
touches_pid=
stop_touches() {
  if [ -n "$touches_pid" ]; then
    kill "$touches_pid" 2> /dev/null || true
    # Until it has written out the last of its log
    wait "$touches_pid" 2> /dev/null || true
    touches_pid=
  fi
}
trap 'stop_touches; kill "$(cat "build/$name-fake-game.log.pid")" 2> /dev/null || true' EXIT

# The simulator booted before the tests: a run of UI tests alone would otherwise boot it in its first launch, which
# XCTest gives up on after about a minute ("Timed out while launching application")
xcrun simctl list devicetypes | grep iPhone
xcrun simctl create Small "iPhone SE (3rd generation)" "$(xcrun simctl list runtimes -j | python3 -c "import json,sys; print([r['identifier'] for r in json.load(sys.stdin)['runtimes'] if r['identifier'].endswith('iOS-26-5')][0])")"
destination=$(printf '%s' "$destination" | sed 's/name=[^,]*/name=Small/')
echo "on $destination"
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
  xcrun simctl bootstatus "$simulator" -b > /dev/null
  xcrun simctl ui "$simulator" appearance dark; xcrun simctl spawn "$simulator" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true; xcrun simctl ui "$simulator" appearance
fi

# Runs the tests of the -only-testing options given, or all, with the touches' log, the results' summary, and the rest
# into the files of the name given; its status is xcodebuild's
run_tests() {
  local into=$1 log=$2 summary=$3 passed=0
  shift 3
  rm -rf "build/$into.xcresult" "build/screenshots/$into" "$summary"
  mkdir -p "build/screenshots/$into"
  if [ -n "$simulator" ]; then
    # Streamed during the tests, as `log show` after them reads the simulator's whole log: two minutes for ten of tests
    xcrun simctl spawn "$simulator" log stream --style compact --predicate \
      '(subsystem == "com.apple.BackBoard" AND category == "TouchEvents")
        OR (subsystem == "com.apple.recap" AND category == "Playback")' > "$log" 2>&1 &
    touches_pid=$!
  fi
  # Each test at most 15 minutes, half again the slowest that has passed (607 s, on Intel; 186 s on Apple silicon): a
  # stuck one fails, and the runner is restarted for the rest, where without a limit it waits out the step's own time
  (for n in $(seq -w 1 220); do sleep 30; date > "build/$into-sample-$n.log"; sample Mudlet 4 -mayDie >> "build/$into-sample-$n.log" 2>&1 || true; done) > /dev/null 2>&1 &
  local sampler=$!
  xcodebuild test-without-building -project Mudlet.xcodeproj -scheme Mudlet -destination "$destination" \
    -derivedDataPath build/DerivedData -resultBundlePath "build/$into.xcresult" "$@" -test-timeouts-enabled YES \
    -default-test-execution-time-allowance 9000 -maximum-test-execution-time-allowance 9000 2>&1 \
    | tee "build/$into.log" | xcbeautify --renderer github-actions || passed=$?
  kill "$sampler" 2> /dev/null || true
  stop_touches
  if [ -d "build/$into.xcresult" ]; then
    xcrun xcresulttool export attachments --path "build/$into.xcresult" --output-path "build/screenshots/$into" \
      > /dev/null || true
    xcrun xcresulttool get test-results summary --path "build/$into.xcresult" --compact > "$summary" || true
  fi
  return "$passed"
}

status=0
run_tests "$name" "$touches" "build/$name-summary.json" ${only[@]+"${only[@]}"} || status=$?

if [ "$status" = 0 ]; then
  rm -f "$touches"
# 65 is xcodebuild's for tests that failed; with another, the run broke off, and tests may be left that never ran
elif [ "$status" = 65 ] && [ -s "$touches" ] && [ -s "build/$name-summary.json" ] \
  && python3 App/Scripts/lost-touches.py "$touches" "build/$name.log" "build/$name-summary.json" > "$lost"; then
  only=()
  while IFS=$'\t' read -r test _; do
    only+=("-only-testing:MudletUITests/$test")
  done < "$lost"
  echo "The simulator lost a touch in each test that failed, so those run once more:"
  cat "$lost"
  status=0
  run_tests "$again" "build/$again-touches.log" "build/$again-results.json" "${only[@]}" || status=$?
fi

python3 - "$name" "$destination" "$lost" "$again" "$@" <<'PY'
import json, os, re, sys
from pathlib import Path

name, destination, lost_path, again = sys.argv[1], sys.argv[2], Path(sys.argv[3]), sys.argv[4]
named = sorted(set(sys.argv[5:]))
shots, summary_path = Path("build/screenshots") / name, Path(f"build/{name}-summary.json")
again_path = Path(f"build/{again}-results.json")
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
for manifest in (shots / "manifest.json", shots.with_name(again) / "manifest.json"):
    if not manifest.exists():
        continue
    for test in json.loads(manifest.read_text()):
        for attachment in test.get("attachments", []):
            exported = manifest.with_name(attachment["exportedFileName"])
            wanted = attachment.get("suggestedHumanReadableName") or attachment["exportedFileName"]
            if exported.exists():
                # upload-artifact refuses these in a file name, and XCTest's own attachments have them
                exported.rename(manifest.with_name(short(re.sub(r'[\\/"<>|*?:\r\n]', "-", wanted))))
    manifest.unlink()

# Each failed test in which the simulator lost a touch, and what became of it, then and when run again
lost = dict(line.split("\t", 1) for line in lost_path.read_text().splitlines()) if lost_path.exists() else {}
passed_again = set()
ran_again = Path(f"build/{again}.log").exists()
if ran_again:
    second = json.loads(again_path.read_text()) if again_path.exists() and again_path.stat().st_size else {}
    failed_again = {f.get("testIdentifierString", "").removesuffix("()") for f in second.get("testFailures", [])}
    # Skipped or never run is not passed
    if second.get("passedTests", 0) + len(failed_again) == len(lost):
        passed_again = set(lost) - failed_again
for test in lost:
    if not ran_again:
        lost[test] += "; not run again, as another test failed without that"
    else:
        lost[test] += "; run again, it passed" if test in passed_again else "; run again, it did not pass"

lines = [f"### Tests on {name} ({destination})"]
if summary_path.exists() and summary_path.stat().st_size:
    summary = json.loads(summary_path.read_text())
    lines.append(
        f"{summary.get('result', '?')}: {summary.get('passedTests', 0)} passed, {summary.get('failedTests', 0)} failed, "
        f"{summary.get('skippedTests', 0)} skipped of {summary.get('totalTestCount', 0)}")
    for failure in summary.get("testFailures", []):
        text = failure.get("failureText", "").replace("\n", " ")
        lines.append(f"- `{failure.get('testIdentifierString', failure.get('testName', '?'))}`: {text}")
        test = failure.get("testIdentifierString", "").removesuffix("()")
        level = "warning" if test in passed_again else "error"
        print(f"::{level} title={name}: {failure.get('testName', '?')}::{text}")
        if test in lost:
            lines.append(f"  - {lost[test]}")
            print(f"::warning title={name}: {failure.get('testName', '?')}::{lost[test]}")
    if lost:
        # For ui-test-shards.py's summary of the shards
        summary_path.write_text(json.dumps({**summary, "lostTouches": lost}))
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
sys.exit(1 if unmatched or (ran_again and len(passed_again) < len(lost)) else 0)
PY

exit "$status"
