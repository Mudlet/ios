#!/usr/bin/env bash
# Probe: samples the app whenever it asks, and says when this Mac itself stood still
mkdir -p /tmp/fight
: > /tmp/fight/app.log
last=$(date +%s)
while :; do
  sleep 0.5
  now=$(date +%s)
  if [ $((now - last)) -gt 2 ]; then echo "$now the Mac stood still for $((now - last)) s" >> /tmp/fight/mac.log; fi
  last=$now
  for ask in /tmp/fight/ask-*; do
    [ -e "$ask" ] || continue
    rm "$ask"
    [ "$(find /tmp/fight -name 'sample-*' | wc -l)" -lt 12 ] || continue
    uptime >> /tmp/fight/mac.log
    top -l 1 -o cpu -n 8 | tail -9 >> /tmp/fight/mac.log
    sample "$(pgrep -x Mudlet | head -1)" 3 -file "/tmp/fight/sample-${ask##*/ask-}.txt" > /dev/null 2>&1
    last=$(date +%s)
  done
done
