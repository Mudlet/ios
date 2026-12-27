#!/usr/bin/env bash
# Installs Qt for iOS and the macOS host Qt it cross-builds with, at the versions the engine is built against, with
# aqtinstall into <dir>: <dir>/<version>/ios and <dir>/<version>/macos. The build scripts take them as QT_IOS and
# QT_HOST_PATH. With linux, the desktop Qt the engine and its tests build against on Linux instead
# (scripts/build-libmudlet-host.sh), into <dir>/<version>/gcc_64, with what mudlet_core needs of it.
#
# Usage: scripts/install-qt.sh <dir> [ios|linux]
# Prints the paths to set, as shell assignments, on its last lines: QT_IOS and QT_HOST_PATH, or QT_HOST_PATH alone.
# A download that fails is tried again, QT_RETRY_PAUSE seconds later (10), up to three times in all.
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

# Where each try downloads from. The first, download.qt.io, sends each file on to a mirror it picks, the same slow one
# again; aqt itself goes to another only for a connection that fails, not for one that times out partway. Both of these
# have qt_version, and are in aqt's own list. aqt takes the checksums from download.qt.io whichever mirror it asks
mirrors=("" https://master.qt.io https://ftp.fau.de/qtproject)

# The seconds a download may stand still, 30 in aqt's own settings, which it reads this over, and half as many requests
# for each file, 6 there, so that a server that never answers holds it no longer. Not its --timeout, which its downloads
# of the archives leave aside, and which is for a connection too. A file AQT_CONFIG names stays the one it reads
settings=${AQT_CONFIG:-$dir/.aqt-settings.ini}
if [ -z "${AQT_CONFIG:-}" ]; then
    printf '[requests]\nresponse_timeout : 60\nmax_retries_on_connection_error : 2\n' > "$settings"
fi
# aqt ends an interrupt as it does a failed download, which would be tried again
trap 'exit 130' INT
trap 'exit 143' TERM

# Installs Qt into $dir/<version>/<folder>: install_qt <folder> <aqt install-qt's arguments>
install_qt() {
    local folder=$dir/$qt_version/$1 there=false try=0 status=0 mirror
    shift
    [ ! -e "$folder" ] || there=true
    for mirror in "${mirrors[@]}"; do
        try=$((try + 1))
        if [ "$try" -gt 1 ]; then
            echo "aqt failed: trying again, $try of ${#mirrors[@]}, from $mirror" >&2
            # What a try left partway, but never a Qt from before this run
            [ "$there" = true ] || rm -rf "$folder"
            sleep "${QT_RETRY_PAUSE:-10}"
        fi
        status=0
        "$venv/bin/aqt" -c "$settings" install-qt "$@" --outputdir "$dir" ${mirror:+--base "$mirror"} || status=$?
        [ "$status" != 0 ] || return 0
    done
    return "$status"
}

if [ "$target" = linux ]; then
    install_qt gcc_64 linux desktop "$qt_version" linux_gcc_64 \
        --archives "${linux_archives[@]}" -m "${ios_modules[@]}"
    host=$dir/$qt_version/gcc_64
    [ -x "$host/libexec/moc" ] || { echo "no moc under $host" >&2; exit 1; }
    echo "QT_HOST_PATH=$host"
    exit 0
fi
install_qt macos mac desktop "$qt_version" clang_64 --archives "${host_archives[@]}"
install_qt ios mac ios "$qt_version" ios --archives "${ios_archives[@]}" \
    -m "${ios_modules[@]}"

ios=$dir/$qt_version/ios
host=$dir/$qt_version/macos
[ -f "$ios/lib/cmake/Qt6/qt.toolchain.cmake" ] || { echo "no Qt for iOS toolchain file under $ios" >&2; exit 1; }
[ -x "$host/libexec/moc" ] || { echo "no host moc under $host" >&2; exit 1; }

echo "QT_IOS=$ios"
echo "QT_HOST_PATH=$host"
