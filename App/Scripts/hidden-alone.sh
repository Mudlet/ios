#!/usr/bin/env bash
# Probe: a fight behind the map, or with another app in front, played by the app itself
set -uo pipefail
mkdir -p /tmp/fight
log=/tmp/fight/hidden.log
: > "$log"
udid=$(xcrun simctl list devices available -j | python3 -c 'import json,sys
print([d["udid"] for ds in json.load(sys.stdin)["devices"].values() for d in ds if d["name"] == "iPhone 17"][0])')
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" build/DerivedData/Build/Products/Debug-iphonesimulator/Mudlet.app
wait_for() { # what, how many of them, seconds
  for _ in $(seq "$3"); do
    [ "$(grep -c "^$1" "$log")" -ge "$2" ] && return 0
    sleep 1
  done
  echo "$1 NEVER" >> "$log"
}
turn=0
for round in 1 2; do
  echo "round $round" >> "$log"
  for mode in follow map mapback away away2; do
    turn=$((turn + 1))
    xcrun simctl launch --terminate-running-process "$udid" org.mudlet.mudlet -uiTestScreen hidden -appRun ended \
      -engineStoppedAnswered YES -fightMode "$mode" -fightKept 10000 > /dev/null
    wait_for ready "$turn" 60
    if [[ $mode == away* ]]; then xcrun simctl launch "$udid" com.apple.Preferences > /dev/null; fi
    if [ "$round" = 1 ]; then
      sleep 4
      sample "$(pgrep -x Mudlet | head -1)" 3 -file "/tmp/fight/$mode.txt" > /dev/null 2>&1
    fi
    wait_for end "$turn" 60
    if [[ $mode == away* ]]; then xcrun simctl launch "$udid" org.mudlet.mudlet > /dev/null; fi
    wait_for back "$turn" 30
  done
done
xcrun simctl terminate "$udid" org.mudlet.mudlet || true
cat "$log"
