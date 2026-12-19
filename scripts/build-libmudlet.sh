#!/usr/bin/env bash
# Cross-compiles libmudlet (mudlet_core and mudlet_headless, static) for iOS from a Mudlet checkout, against the prefix
# scripts/build-mudlet-deps.sh made, checks it, and stages it with scripts/export-libmudlet.py into <out>: the static
# libraries, THeadlessSession.h with the headers it includes, and libmudlet.cmake (the target libmudlet::headless), and
# beside them MudletEngineInfo.plist, the Mudlet version and commit the app bundles (scripts/write-engine-info.py).
#
# Usage: [IOS_PLATFORM=device|simulator] QT_IOS=... QT_HOST_PATH=... \
#        scripts/build-libmudlet.sh <mudlet-source> <build-dir> <deps-prefix> <out>
# QT_IOS and QT_HOST_PATH are the two folders scripts/install-qt.sh prints. Optional: JOBS (2), BUILD_TYPE (Release),
# SIZE_REPORT (<out>/size-report.md).
# Until Mudlet has them, it applies scripts/mudlet-patches/ to the checkout (scripts/apply-mudlet-patches.sh).
set -euo pipefail

[ $# -eq 4 ] || { echo "usage: $0 <mudlet-source> <build-dir> <deps-prefix> <out>" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=scripts/ios-platform.sh
. "$here/ios-platform.sh"
abspath() { mkdir -p "$1" && (cd "$1" && pwd); }
src=$(cd "$1" && pwd)
build=$(abspath "$2")
prefix=$(cd "$3" && pwd)
out=$(abspath "$4")
qt_ios=${QT_IOS:?set QT_IOS to the ios folder scripts/install-qt.sh made}
qt_host=${QT_HOST_PATH:?set QT_HOST_PATH to the macos folder scripts/install-qt.sh made}
jobs=${JOBS:-2}
report=${SIZE_REPORT:-$out/size-report.md}

"$here/apply-mudlet-patches.sh" "$src"
"$here/export-libmudlet.py" --query "$build"

# Mudlet's own defaults are the desktop's on iOS (only Android's are mobile ones), so every option a mobile build of
# mudlet_core turns off or on is named here ("Leaving out what a mobile build cannot use" in Mudlet's
# docs/platform-builds.md). The updater is for Linux, Windows and macOS only.
# Ninja and one architecture: Qt's toolchain file sets arm64 unless told, and the simulator's Qt is x86_64 only.
cmake -S "$src" -B "$build" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$qt_ios/lib/cmake/Qt6/qt.toolchain.cmake" -DQT_HOST_PATH="$qt_host" \
    -DCMAKE_OSX_SYSROOT="$ios_sdk" -DCMAKE_OSX_ARCHITECTURES="$ios_arch" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$ios_deployment_target" \
    -DCMAKE_BUILD_TYPE="${BUILD_TYPE:-Release}" \
    -DCMAKE_PREFIX_PATH="$prefix;$qt_ios" -DCMAKE_FIND_ROOT_PATH="$prefix;$qt_ios" \
    -DPCRE2_USE_STATIC_LIBS=ON \
    -DUSE_SANITIZER= -DBUILD_TESTING=OFF -DUSE_GUI=OFF -DUSE_VARIABLE_SPLASH_SCREEN=OFF \
    -DUSE_SPAWN=OFF -DUSE_DISCORD_RPC=OFF -DUSE_SPEECH_ENGINES=OFF -DUSE_MCPSERVER=OFF -DUSE_UPDATER=OFF \
    -DUSE_3DMAPPER=OFF -DWITH_SENTRY=OFF \
    -DUSE_BUNDLED_LUA=ON -DUSE_BUILTIN_MUDLET_LUA=ON -DUSE_BUNDLED_LUA_MODULES=ON

# The runner is not built: an iOS program needs an app bundle, and Qt's iOS platform plugin takes over its main()
cmake --build "$build" -j "$jobs" --target mudlet_core mudlet_headless
core=$build/src/libmudlet_core.a
headless=$build/src/headless/libmudlet_headless.a

"$here/export-libmudlet.py" "$build" "$qt_ios" "$out"
"$here/write-engine-info.py" "$src" "$build" "$out/MudletEngineInfo.plist"

nm() { xcrun nm "$@"; }
mib() { awk -v b="$(wc -c < "$1")" 'BEGIN { printf "%.1f MiB", b / 1048576 }'; }
{
    echo "| iOS $ios_deployment_target, $ios_platform ($ios_sdk $ios_arch) | size |"
    echo "|---|---|"
    for lib in "$out"/lib/*.a; do echo "| \`$(basename "$lib")\` | $(mib "$lib") |"; done
} | tee "$report"

# Symbols of Mudlet's desktop-only features (GUI, instance coordinator, spawn and updater, Discord, speech
# recognisers, MCP server, Sentry), which the options above leave out: a hit means one leaked in
desktop_only='QWidget|QApplication::|QProcess::|QLibrary::|QLocalServer::|QLocalSocket::|QHttpServer|sentry_'
undefined=$(nm -C -u "$core" "$headless")
found=$({ grep -E "$desktop_only" <<< "$undefined" || true; } | sort -u)
[ -z "$found" ] || { printf 'libmudlet uses desktop-only APIs:\n%s\n' "$found" >&2; exit 1; }
# Everything staged, as the app's link will see it
defined=$(nm -C -g -U -j "$out"/lib/*.a 2> /dev/null)
# mudlet.qrc is always built in, so its initialiser shows the scans below can see rcc's output at all
for sym in 'qInitResources_mudlet()' 'qInitResources_mudlet_lua()' _luaopen_lfs _luaopen_lpeg _luaopen_rex_pcre2 \
           _luaopen_luasql_sqlite3 _luaopen_utf8 _luaopen_brimworks_zip _luaopen_yajl _luaL_openlibs \
           'THeadlessSession::THeadlessSession(QObject*)'; do
    grep -qxF "$sym" <<< "$defined" \
        || { echo "the staged libmudlet lacks $sym: is USE_BUILTIN_MUDLET_LUA, USE_BUNDLED_LUA_MODULES or USE_BUNDLED_LUA off?" >&2; exit 1; }
done
# Only the desktop GUI shows the build-type splash screens (2.4 MB of images); any qrc with "splash" in its name
# counts, so a rename cannot hide them
if grep -qxE 'qInitResources_[[:alnum:]_]*splash[[:alnum:]_]*\(\)' <<< "$defined"; then
    echo "libmudlet carries the build-type splash screen images: is USE_VARIABLE_SPLASH_SCREEN on?" >&2
    exit 1
fi
# QtKeychain's Apple backend keeps passwords in the iOS keychain
grep -q '^QKeychain::' <<< "$defined" || { echo "the staged libmudlet has no QtKeychain" >&2; exit 1; }
# Every object is built for this platform: one for another (a macOS object from a host prefix, say) links with only a
# warning and fails at run time
want=$([ "$ios_platform" = device ] && echo ios || echo iossimulator)
for lib in "$out"/lib/*.a; do
    platforms=$(xcrun objdump --macho --private-headers "$lib" \
        | awk '/cmd LC_BUILD_VERSION/ { getline; getline; print $2 }' | sort -u)
    [ "$platforms" = "$want" ] \
        || { echo "$(basename "$lib") is built for $(echo "$platforms" | tr '\n' ' ')not $want alone" >&2; exit 1; }
done

{
    echo "mudlet $(git -C "$src" rev-parse HEAD)"
    echo "qt $(basename "$(dirname "$qt_ios")") ($qt_ios)"
    cat "$prefix/versions.txt"
} > "$out/versions.txt"
echo "libmudlet for iOS ($ios_platform) passed its checks; staged in $out"
