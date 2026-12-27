#!/usr/bin/env bash
# Probe: the fight played by the app itself, no test attached
set -uo pipefail
mkdir -p /tmp/fight
log=/tmp/fight/alone.log
: > "$log"
udid=$(xcrun simctl list devices booted -j | python3 -c 'import json,sys
print([d["udid"] for ds in json.load(sys.stdin)["devices"].values() for d in ds if d["name"] == "iPhone 17"][0])')
xcrun simctl install "$udid" build/DerivedData/Build/Products/Debug-iphonesimulator/Mudlet.app
for round in 1 2 3; do
  echo "round $round" >> "$log"
  for kept in 150 10000; do
    for mode in follow back scroll through idle; do
      [ "$kept" = 150 ] && [ "$mode" != follow ] && continue
      [ "$round" != 1 ] && [ "$mode" = idle ] && continue
      for way in main fix; do
        ends=$(grep -c "^end" "$log")
        xcrun simctl launch --terminate-running-process "$udid" org.mudlet.mudlet -uiTestScreen fight \
          -fightWay "$way" -fightMode "$mode" -fightKept "$kept" > /dev/null
        n=0
        while [ "$(grep -c "^end" "$log")" = "$ends" ] && [ "$n" -lt 60 ]; do
          sleep 1
          n=$((n + 1))
          if [ "$round" = 2 ] && [ $((n % 2)) = 0 ] && [ "$(grep -c "^begin" "$log")" -gt "$ends" ]; then
            xcrun simctl io "$udid" screenshot "/tmp/fight/$kept-$mode-$way-$n.png" > /dev/null 2>&1
          fi
          if [ "$round" = 3 ] && [ "$n" = 12 ]; then
            sample "$(pgrep -x Mudlet | head -1)" 3 -file "/tmp/fight/$kept-$mode-$way.txt" > /dev/null 2>&1
          fi
        done
        if [ "$n" = 60 ]; then echo "end $way $mode $kept NEVER" >> "$log"; fi
      done
    done
  done
done
xcrun simctl terminate "$udid" org.mudlet.mudlet || true
cat "$log"
