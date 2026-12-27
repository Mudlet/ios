#!/usr/bin/env bash
# Probe: the fight played by the app itself, no test attached, over the ways to make each line cheaper
set -uo pipefail
mkdir -p /tmp/fight
log=/tmp/fight/alone.log
: > "$log"
udid=$(xcrun simctl list devices booted -j | python3 -c 'import json,sys
print([d["udid"] for ds in json.load(sys.stdin)["devices"].values() for d in ds if d["name"] == "iPhone 17"][0])')
xcrun simctl install "$udid" build/DerivedData/Build/Products/Debug-iphonesimulator/Mudlet.app
play() { # round way mode kept
  ends=$(grep -c "^end" "$log")
  xcrun simctl launch --terminate-running-process "$udid" org.mudlet.mudlet -uiTestScreen fight \
    -fightWay "$2" -fightMode "$3" -fightKept "$4" > /dev/null
  n=0
  while [ "$(grep -c "^end" "$log")" = "$ends" ] && [ "$n" -lt 40 ]; do
    sleep 1
    n=$((n + 1))
    if [ "$1" = 2 ] && [ $((n % 3)) = 0 ] && [ "$(grep -c "^begin" "$log")" -gt "$ends" ]; then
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
  for way in main fix e s v es ev esv esvb esvw esvwb c; do
    if [ "$round" = 1 ]; then play 1 "$way" follow 150; fi
    case "$round$way" in
      1main | 1fix | 1esv | 1c) play 1 "$way" follow 1000 ;;
    esac
    case "$round$way" in
      1* | ?main | ?fix | ?esv | ?esvwb | ?c) play "$round" "$way" follow 10000 ;;
    esac
    case "$way" in
      main | fix | esv | c)
        play "$round" "$way" back 10000
        play "$round" "$way" scroll 10000
        if [ "$round" = 1 ]; then play 1 "$way" through 10000; fi ;;
    esac
  done
done
xcrun simctl terminate "$udid" org.mudlet.mudlet || true
cat "$log"
