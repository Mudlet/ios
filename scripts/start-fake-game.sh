#!/usr/bin/env bash
# Starts the fake game, Engine/tests/fake_telnet.py, on a free port of 127.0.0.1 and prints the port, for tests on the
# iOS Simulator, which share the Mac's 127.0.0.1 but cannot start it themselves:
#   port=$(scripts/start-fake-game.sh <log>)
#   TEST_RUNNER_MUDLET_FAKE_GAME_PORT=$port xcodebuild test ...
# The server goes on in the background, writing to <log>, until it is killed: its process id is in <log>.pid.
set -euo pipefail

log=$1
top=$(cd "$(dirname "$0")/.." && pwd)
# Emptied first, as the server empties it only once it has started, and a port in it from an earlier run is gone
: > "$log"
python3 -u "$top/Engine/tests/fake_telnet.py" 0 > "$log" 2>&1 &
echo $! > "$log.pid"
# A cold runner can take seconds to start Python
for _ in $(seq 300); do
    port=$(sed -n 's/^fake telnet on \([0-9][0-9]*\)$/\1/p' "$log")
    if [ -n "$port" ]; then
        echo "$port"
        exit 0
    fi
    sleep 0.1
done
echo "The fake game gave no port in 30 s:" >&2
cat "$log" >&2
exit 1
