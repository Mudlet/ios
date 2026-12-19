#!/usr/bin/env bash
# Installs Qt for iOS and the macOS host Qt it cross-builds with, at the versions the engine is built against, with
# aqtinstall into <dir>: <dir>/<version>/ios and <dir>/<version>/macos. The build scripts take them as QT_IOS and
# QT_HOST_PATH. With linux, the desktop Qt the engine and its tests build against on Linux instead
# (scripts/build-libmudlet-host.sh), into <dir>/<version>/gcc_64, with what mudlet_core needs of it.
#
# Usage: scripts/install-qt.sh <dir> [ios|linux]
# Prints the paths to set, as shell assignments, on its last lines: QT_IOS and QT_HOST_PATH, or QT_HOST_PATH alone.
set -euo pipefail

# Pinned: CONTRIBUTING.md's "Pinned versions" says what moves with these
qt_version=6.12.0
aqtinstall_version=3.3.0
# Core5Compat, Multimedia, Svg and TextToSpeech for mudlet_core
ios_archives=(qtbase qtsvg)
ios_modules=(qt5compat qtmultimedia qtspeech)
# moc and rcc in qtbase; lrelease, for Mudlet's translations, in qttools, and it links QtQml from qtdeclarative
host_archives=(qtbase qtdeclarative qttools)
# The same as Qt for iOS, and ICU, which the Linux Qt is built with
linux_archives=(icu qtbase qtdeclarative qtsvg qttools)

# macOS's realpath has no -m
mkdir -p "${1:?usage: $0 <dir>}"
dir=$(cd "$1" && pwd)
target=${2:-ios}
case $target in ios | linux) ;; *) echo "usage: $0 <dir> [ios|linux]" >&2; exit 2 ;; esac

venv=$dir/.aqt-$aqtinstall_version
if [ ! -x "$venv/bin/aqt" ]; then
    python3 -m venv "$venv"
    "$venv/bin/pip" install -q "aqtinstall==$aqtinstall_version"
fi
# aqt writes aqtinstall.log into the current directory
cd "$dir"
if [ "$target" = linux ]; then
    "$venv/bin/aqt" install-qt linux desktop "$qt_version" linux_gcc_64 --outputdir "$dir" \
        --archives "${linux_archives[@]}" -m "${ios_modules[@]}"
    host=$dir/$qt_version/gcc_64
    [ -x "$host/libexec/moc" ] || { echo "no moc under $host" >&2; exit 1; }
    echo "QT_HOST_PATH=$host"
    exit 0
fi
"$venv/bin/aqt" install-qt mac desktop "$qt_version" clang_64 --outputdir "$dir" --archives "${host_archives[@]}"
"$venv/bin/aqt" install-qt mac ios "$qt_version" ios --outputdir "$dir" --archives "${ios_archives[@]}" \
    -m "${ios_modules[@]}"

ios=$dir/$qt_version/ios
host=$dir/$qt_version/macos
[ -f "$ios/lib/cmake/Qt6/qt.toolchain.cmake" ] || { echo "no Qt for iOS toolchain file under $ios" >&2; exit 1; }
[ -x "$host/libexec/moc" ] || { echo "no host moc under $host" >&2; exit 1; }

echo "QT_IOS=$ios"
echo "QT_HOST_PATH=$host"
