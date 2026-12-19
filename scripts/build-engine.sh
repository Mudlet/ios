#!/usr/bin/env bash
# Builds the engine host (Engine/) for iOS against libmudlet staged by scripts/build-libmudlet.sh: the static library
# mudlet_enginehost and, unless MUDLET_ENGINE_TESTS=OFF, the smoke test app <build-dir>/tests/EngineSmoke.app, which
# Engine/tests/run_engine_smoke.py runs on the simulator. The app and the FFmpeg frameworks it carries are signed ad
# hoc, as the simulator wants.
#
# Usage: [IOS_PLATFORM=device|simulator] QT_IOS=... QT_HOST_PATH=... scripts/build-engine.sh <libmudlet-out> <build-dir>
# Optional: JOBS (2), BUILD_TYPE (Release), MUDLET_ENGINE_TESTS (ON).
set -euo pipefail

[ $# -eq 2 ] || { echo "usage: $0 <libmudlet-out> <build-dir>" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=scripts/ios-platform.sh
. "$here/ios-platform.sh"
abspath() { mkdir -p "$1" && (cd "$1" && pwd); }
libmudlet=$(cd "$1" && pwd)
build=$(abspath "$2")
qt_ios=${QT_IOS:?set QT_IOS to the ios folder scripts/install-qt.sh made}
qt_host=${QT_HOST_PATH:?set QT_HOST_PATH to the macos folder scripts/install-qt.sh made}

cmake -S "$here/../Engine" -B "$build" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$qt_ios/lib/cmake/Qt6/qt.toolchain.cmake" -DQT_HOST_PATH="$qt_host" \
    -DCMAKE_OSX_SYSROOT="$ios_sdk" -DCMAKE_OSX_ARCHITECTURES="$ios_arch" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$ios_deployment_target" \
    -DCMAKE_BUILD_TYPE="${BUILD_TYPE:-Release}" \
    -DLIBMUDLET_DIR="$libmudlet" -DMUDLET_ENGINE_TESTS="${MUDLET_ENGINE_TESTS:-ON}"
cmake --build "$build" -j "${JOBS:-2}"

app=$build/tests/EngineSmoke.app
if [ -d "$app" ]; then
    # FFmpeg's frameworks, which Qt's FFmpeg backend calls (Engine/CMakeLists.txt copies them in): each signed before
    # the app, as signing the app does not sign what it holds, and the app finds them through its rpath
    loads=$(xcrun otool -L "$app/EngineSmoke")
    for framework in libavcodec libavformat libavutil libswresample libswscale; do
        [ -f "$app/Frameworks/$framework.framework/$framework" ] \
            || { echo "EngineSmoke.app lacks Frameworks/$framework.framework" >&2; exit 1; }
        codesign --force --sign - "$app/Frameworks/$framework.framework"
        grep -q "@rpath/$framework.framework/$framework" <<< "$loads" \
            || { echo "EngineSmoke does not load $framework" >&2; exit 1; }
    done
    rpaths=$(grep -A 2 LC_RPATH <<< "$(xcrun otool -l "$app/EngineSmoke")" || true)
    grep -q '@executable_path/Frameworks' <<< "$rpaths" \
        || { echo "EngineSmoke has no rpath to its Frameworks/" >&2; exit 1; }
    codesign --force --sign - "$app"
    codesign --verify --deep --strict "$app"
    # The app links no Qt platform but the offscreen one: Qt's iOS platform would take its main() for UIKit's
    if grep -q 'QIOSIntegrationPlugin' <<< "$(xcrun nm -U -j "$app/EngineSmoke")"; then
        echo "EngineSmoke links Qt's iOS platform plugin" >&2
        exit 1
    fi
    # Each plugin EngineThread imports, linked in: a static import of one missing fails only at the link, one the
    # linker dropped only when Qt looks for it
    defined=$(xcrun nm -U -j "$app/EngineSmoke")
    for plugin in QOffscreenIntegrationPlugin QSecureTransportBackend QFFmpegMediaPlugin QTextToSpeechDarwinPlugin \
                  QJpegPlugin QGifPlugin QSvgPlugin; do
        grep -q "qt_static_plugin_$plugin" <<< "$defined" \
            || { echo "EngineSmoke lacks Qt's $plugin plugin" >&2; exit 1; }
    done
    echo "built $app"
fi
