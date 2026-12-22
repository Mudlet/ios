#!/usr/bin/env bash
# Runs the introducing server (Mudlet/remote-play-introducer) on this machine, for the package's tests, and prints its
# WebSocket's address once it answers:
#   export MUDLET_INTRODUCER=$(Packages/MudletRtc/Scripts/start-introducer.sh /tmp/introducer.log)
# `kill $(cat /tmp/introducer.log.pid)` ends it. Needs git, curl and Node 22. Optional: PORT (8787), WORK_DIR (default
# build/introducer at the repository's top, kept between runs). Nothing is sent to a deployed server.
set -euo pipefail

log=${1:?usage: $0 <log>}
top=$(cd "$(dirname "$0")/../../.." && pwd)
work=${WORK_DIR:-$top/build/introducer}
port=${PORT:-8787}
commit=8a485292c28a7cb4356b339f87f6884e28108f24

if [ "$(git -C "$work" rev-parse -q --verify HEAD 2> /dev/null)" != "$commit" ]; then
    rm -rf "$work"
    git init -q "$work"
    git -C "$work" fetch -q --depth 1 https://github.com/Mudlet/remote-play-introducer.git "$commit"
    git -C "$work" -c advice.detachedHead=false checkout -q FETCH_HEAD
fi
answer() { curl -s -o /dev/null -w '%{http_code}' --noproxy '*' "http://127.0.0.1:$port/ws" || true; }
# Another's would be taken for this one, at whatever commit it is
[ "$(answer)" = 000 ] || { echo "something answers on port $port already: end it, or set PORT" >&2; exit 1; }
cd "$work"
[ -d node_modules ] || npm ci --no-audit --no-fund > "$log" 2>&1 || { cat "$log" >&2; exit 1; }
# Not through npx or npm, whose process would be the one to end
WRANGLER_SEND_METRICS=false nohup node node_modules/wrangler/bin/wrangler.js dev --ip 127.0.0.1 --port "$port" \
    > "$log" 2>&1 < /dev/null &
echo $! > "$log.pid"
for _ in $(seq 60); do
    # What it answers a request that is no WebSocket
    if [ "$(answer)" = 426 ]; then
        echo "ws://127.0.0.1:$port/ws"
        exit 0
    fi
    kill -0 "$(cat "$log.pid")" 2> /dev/null || break
    sleep 1
done
cat "$log" >&2
echo "the introducing server did not start; full log: $log" >&2
exit 1
