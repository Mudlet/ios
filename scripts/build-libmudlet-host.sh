#!/usr/bin/env bash
# Builds libmudlet for the Linux or macOS host with the options scripts/build-libmudlet.sh gives iOS, and stages it as
# that does, so that the engine (Engine/) and its smoke test build and run on the host: the quick way to try a change
# to the engine host without a simulator. Applies scripts/mudlet-patches/ to the checkout first.
#
# Usage: QT_HOST_PATH=<a desktop Qt with qt5compat, qtmultimedia, qtspeech and qtsvg> \
#        scripts/build-libmudlet-host.sh <mudlet-source> <build-dir> <out>
# Optional: JOBS (2). Mudlet's other dependencies come from the system, as in Mudlet's core-mobile-build workflow: on
# Ubuntu, libboost-dev libhunspell-dev libpcre2-dev libpugixml-dev libsqlite3-dev libyajl-dev libzip-dev
# qtkeychain-qt6-dev zlib1g-dev lua5.1 ninja-build, and libpulse0, which Qt Multimedia links.
set -euo pipefail

[ $# -eq 3 ] || { echo "usage: $0 <mudlet-source> <build-dir> <out>" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
abspath() { mkdir -p "$1" && (cd "$1" && pwd); }
src=$(cd "$1" && pwd)
build=$(abspath "$2")
out=$(abspath "$3")
qt_host=${QT_HOST_PATH:?set QT_HOST_PATH to a desktop Qt}

"$here/apply-mudlet-patches.sh" "$src"
"$here/export-libmudlet.py" --query "$build"
cmake -S "$src" -B "$build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH="$qt_host" \
    -DUSE_SANITIZER= -DBUILD_TESTING=OFF -DUSE_GUI=OFF -DUSE_VARIABLE_SPLASH_SCREEN=OFF \
    -DUSE_SPAWN=OFF -DUSE_DISCORD_RPC=OFF -DUSE_SPEECH_ENGINES=OFF -DUSE_MCPSERVER=OFF -DUSE_UPDATER=OFF \
    -DUSE_3DMAPPER=OFF -DWITH_SENTRY=OFF \
    -DUSE_BUILTIN_MUDLET_LUA=ON -DUSE_BUNDLED_LUA_MODULES=ON
cmake --build "$build" -j "${JOBS:-2}" --target mudlet_core mudlet_headless
"$here/export-libmudlet.py" --host "$build" "$qt_host" "$out"
