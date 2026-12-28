#!/usr/bin/env bash
# Probe: the fight played by the app itself, no test attached
set -uo pipefail
mkdir -p /tmp/fight; mv /tmp/fight/trace.log /tmp/fight/old-trace.log 2>/dev/null || true
log=/tmp/fight/alone.log
: > "$log"
udid=$(xcrun simctl list devices booted -j | python3 -c 'import json,sys
print([d["udid"] for ds in json.load(sys.stdin)["devices"].values() for d in ds if d["name"] == "iPhone 17"][0])')
xcrun simctl install "$udid" build/DerivedData/Build/Products/Debug-iphonesimulator/Mudlet.app
play() { # round way mode kept
  ends=$(grep -c "^end" "$log")
  xcrun simctl launch --terminate-running-process "$udid" org.mudlet.mudlet -uiTestScreen fight -appRun ended \
    -engineStoppedAnswered YES -fightWay "$2" -fightMode "$3" -fightKept "$4" > /dev/null
  n=0
  while [ "$(grep -c "^end" "$log")" = "$ends" ] && [ "$n" -lt 40 ]; do
    sleep 1
    n=$((n + 1))
    if [ "$1" = 1 ] && [ $((n % 3)) = 0 ] && [ "$(grep -c "^begin" "$log")" -gt "$ends" ]; then
      xcrun simctl io "$udid" screenshot "/tmp/fight/$4-$3-$2-$n.png" > /dev/null 2>&1
    fi
    if [ "$1" = 3 ] && [ "$n" = 10 ]; then
      sample "$(pgrep -x Mudlet | head -1)" 3 -file "/tmp/fight/$4-$3-$2.txt" > /dev/null 2>&1
    fi
  done
  if [ "$n" = 40 ]; then echo "end $2 $3 $4 NEVER" >> "$log"; fi
}
for round in 1 2 3; do
  echo "round $round" >> "$log"
  for way in w; do
    for mode in leave back scroll follow bar jumps; do play "$round" "$way" "$mode" 10000; done
  done
  if [ "$round" = 1 ]; then
    play 1 w follow 1000
    play 1 w back 1000
    play 1 w through 10000
  fi
done
xcrun simctl terminate "$udid" org.mudlet.mudlet || true
cat "$log"
