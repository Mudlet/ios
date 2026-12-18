#!/usr/bin/env bash
# Installs Qt for iOS and the macOS host Qt it cross-builds with, at the versions the engine is built against, with
# aqtinstall into <dir>: <dir>/<version>/ios and <dir>/<version>/macos. The build scripts take them as QT_IOS and
# QT_HOST_PATH.
#
# Usage: scripts/install-qt.sh <dir>
# Prints the two paths to set, as shell assignments, on its last two lines.
set -euo pipefail

# Pinned: CONTRIBUTING.md's "Pinned versions" says what moves with these
qt_version=6.12.0
aqtinstall_version=3.3.0
# Core5Compat, Multimedia, Svg and TextToSpeech for mudlet_core
ios_archives=(qtbase qtsvg)
ios_modules=(qt5compat qtmultimedia qtspeech)
# moc and rcc in qtbase; lrelease, for Mudlet's translations, in qttools, and it links QtQml from qtdeclarative
host_archives=(qtbase qtdeclarative qttools)

# macOS's realpath has no -m
mkdir -p "${1:?usage: $0 <dir>}"
dir=$(cd "$1" && pwd)

venv=$dir/.aqt-$aqtinstall_version
if [ ! -x "$venv/bin/aqt" ]; then
    python3 -m venv "$venv"
    "$venv/bin/pip" install -q "aqtinstall==$aqtinstall_version"
fi
# aqt writes aqtinstall.log into the current directory
cd "$dir"
"$venv/bin/aqt" install-qt mac desktop "$qt_version" clang_64 --outputdir "$dir" --archives "${host_archives[@]}"
"$venv/bin/aqt" install-qt mac ios "$qt_version" ios --outputdir "$dir" --archives "${ios_archives[@]}" \
    -m "${ios_modules[@]}"

ios=$dir/$qt_version/ios
host=$dir/$qt_version/macos
[ -f "$ios/lib/cmake/Qt6/qt.toolchain.cmake" ] || { echo "no Qt for iOS toolchain file under $ios" >&2; exit 1; }
[ -x "$host/libexec/moc" ] || { echo "no host moc under $host" >&2; exit 1; }

echo "QT_IOS=$ios"
echo "QT_HOST_PATH=$host"
