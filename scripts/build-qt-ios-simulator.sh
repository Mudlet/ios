#!/usr/bin/env bash
# Builds Qt for the arm64 iOS simulator from Qt's source archives, with FFmpeg for Qt Multimedia built from FFmpeg's:
# Qt for iOS 6.12.0's prebuilt simulator libraries, and the FFmpeg XCFrameworks it ships, are x86_64 alone. The modules
# are those scripts/install-qt.sh installs for iOS, configured as Qt for iOS's own build is. FFmpeg is the version, and
# has the options, of the one Qt ships (its libavcodec's own configuration line), as dynamic frameworks in XCFrameworks
# under <prefix>/lib/ffmpeg, where Qt for iOS keeps its own and Engine/CMakeLists.txt links them from.
#
# Usage: QT_HOST_PATH=<macOS Qt 6.12.0, with qtshadertools> scripts/build-qt-ios-simulator.sh <prefix>
# Then QT_IOS=<prefix> IOS_PLATFORM=simulator IOS_SIMULATOR_ARCH=arm64 for the engine's scripts.
# Optional: JOBS (2), WORK_DIR (default <prefix>.work), whose folder qt-ios-simulator-arm64 the build is in, deleted
# on success unless KEEP_WORK=1.
# FETCH_ONLY=1 builds nothing and needs no Xcode: it downloads the sources and checks their sha256s.
set -euo pipefail

abspath() { mkdir -p "$1" && (cd "$1" && pwd); }
prefix=$(abspath "${1:?usage: $0 <prefix>}")
# A folder of the script's own in WORK_DIR, which it deletes once done: WORK_DIR may hold more
work=$(abspath "${WORK_DIR:-$prefix.work}")/qt-ios-simulator-arm64
mkdir -p "$work"
jobs=${JOBS:-2}
arch=arm64
fetch_only=${FETCH_ONLY:-0}
# Qt 6.12.0's own objects are built for iOS 18.0 (CLAUDE.md, "Traps"); FFmpeg's for 16.0, as Qt's are
min_ios=18.0
ffmpeg_min_ios=16.0

qt_version=6.12.0
qt_url=https://download.qt.io/official_releases/qt/6.12/$qt_version/submodules
ffmpeg_version=7.1.3
# Modules in build order, with their archives' sha256s (Qt's md5sums.txt agrees with each)
qt_modules=(
    "qtbase a951bd163c7b80fc6b8c88d7668fb56abf91c152373e13c10666763238131307"
    "qtshadertools c7d84f436e1aaef39fdcadebf2bd71bdf24dc69497e13f2e0198873cbbfea2ab"
    "qtsvg e4ab39534ec97987b1b9b60ef7f4d3253d5912a69f8c713a01753174a4029331"
    "qt5compat 78cf1c283795312a7fa31c73eb7f7f556b48374adc484f10ad5a3c0bcb59264e"
    "qtmultimedia 3143f53b64257ba2a0685c940f5dce476c75871ff86b516de45cfd54ea93a62d"
    "qtspeech 9a60ce5bee54a9343740feab2582bffb996812f43d6c5585aade26dbd04933db"
)
# Its signature was checked against FFmpeg's release key when pinned (FCF9 86EA 15E6 E293 A564 4F10 B432 2F04 D676 58D8)
ffmpeg_sha256=f0bf043299db9e3caacb435a712fc541fbb07df613c4b893e8b77e67baf3adbe

dl=$work/dl
mkdir -p "$dl"
sha256() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
fetch() { # name url sha256 -> $work/<name>
    local name=$1 url=$2 sha=$3 file
    file="$dl/$(basename "$url")"
    if [ ! -f "$file" ]; then
        curl -fsSL --retry 3 --connect-timeout 30 -o "$file.part" "$url"
        mv "$file.part" "$file"
    fi
    [ "$(sha256 "$file")" = "$sha" ] || { echo "checksum mismatch: $url" >&2; exit 1; }
    [ "$fetch_only" = 1 ] && return
    rm -rf "${work:?}/$name"
    mkdir -p "$work/$name"
    tar -xf "$file" -C "$work/$name" --strip-components=1
}

fetch ffmpeg "https://ffmpeg.org/releases/ffmpeg-$ffmpeg_version.tar.xz" "$ffmpeg_sha256"
for entry in "${qt_modules[@]}"; do
    read -r module sha <<< "$entry"
    fetch "$module" "$qt_url/$module-everywhere-src-$qt_version.tar.xz" "$sha"
done
[ "$fetch_only" = 1 ] && { echo "sources fetched and checked"; exit 0; }

host=${QT_HOST_PATH:?set QT_HOST_PATH to the macOS Qt $qt_version}
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
cc=$(xcrun --sdk iphonesimulator -f clang)
started=$SECONDS
lap() { echo "== $1 after $(( (SECONDS - started) / 60 )) min"; }

# FFmpeg, as frameworks in XCFrameworks under $ffmpeg/lib, where Qt Multimedia's FindFFmpeg looks for them
ffmpeg=$prefix/ffmpeg
ffmpeg_libs=(avutil swresample swscale avcodec avformat)
build=$work/ffmpeg-build
mkdir -p "$build"
flags="-mios-simulator-version-min=$ffmpeg_min_ios -arch $arch"
if ! (cd "$build" && "$work/ffmpeg/configure" --prefix="$work/ffmpeg-install" \
    --disable-programs --disable-doc --disable-debug --enable-network --disable-lzma --enable-pic \
    --disable-vulkan --disable-v4l2-m2m --disable-decoder=truemotion1 --disable-avdevice --disable-avfilter \
    --enable-shared --disable-static --sysroot="$sdk" --enable-cross-compile --enable-optimizations \
    --arch="$arch" --cc="$cc" --extra-cflags="$flags" --extra-ldflags="$flags" --target-os=darwin \
    --install-name-dir='@rpath' --disable-audiotoolbox --disable-stripping > configure.log); then
    tail -n 40 "$build/configure.log" "$build/ffbuild/config.log" 2> /dev/null || true
    exit 1
fi
(cd "$build" && make -s -j "$jobs" && make -s install)
lap "FFmpeg $ffmpeg_version"
mkdir -p "$ffmpeg/lib"
rm -rf "$ffmpeg/include"
cp -R "$work/ffmpeg-install/include" "$ffmpeg/include"
for lib in "${ffmpeg_libs[@]}"; do
    name=lib$lib
    fw=$work/frameworks/$name.framework
    rm -rf "$fw" && mkdir -p "$fw"
    dylib=$(find "$work/ffmpeg-install/lib" -name "$name.*.dylib" -type f | head -n 1)
    [ -n "$dylib" ] || { echo "FFmpeg installed no $name dylib" >&2; exit 1; }
    cp "$dylib" "$fw/$name"
    install_name_tool -id "@rpath/$name.framework/$name" "$fw/$name"
    # Each library names the others it links by their dylib names, @rpath/libavutil.59.dylib
    for dep in "${ffmpeg_libs[@]}"; do
        old=$(otool -L "$fw/$name" | awk -v d="@rpath/lib$dep." 'index($1, d) == 1 { print $1 }')
        if [ -n "$old" ]; then install_name_tool -change "$old" "@rpath/lib$dep.framework/lib$dep" "$fw/$name"; fi
    done
    cat > "$fw/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>$name</string>
    <key>CFBundleIdentifier</key><string>io.qt.ffmpegkit.$name</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>$name</string>
    <key>CFBundlePackageType</key><string>FMWK</string>
    <key>CFBundleShortVersionString</key><string>$ffmpeg_version</string>
    <key>CFBundleVersion</key><string>$ffmpeg_version</string>
    <key>MinimumOSVersion</key><string>$ffmpeg_min_ios</string>
    <key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
</dict>
</plist>
EOF
    codesign --force --sign - "$fw/$name"
    rm -rf "$ffmpeg/lib/$name.xcframework"
    xcodebuild -create-xcframework -framework "$fw" -output "$ffmpeg/lib/$name.xcframework" > /dev/null
done

# Qt: qtbase configured for the simulator, then each module against it. Without libresolv, as Qt for iOS's own
# build (its QtNetwork's features): with it, QtNetwork links -lresolv, which Engine/Swift/Package.swift does not
mkdir -p "$work/build-qtbase"
if ! (cd "$work/build-qtbase" && "$work/qtbase/configure" -prefix "$prefix" -platform macx-ios-clang \
    -sdk iphonesimulator -release -qt-host-path "$host" -nomake examples -nomake tests -no-feature-libresolv -- \
    -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET="$min_ios" > configure.log); then
    tail -n 60 "$work/build-qtbase/configure.log"
    exit 1
fi
(cd "$work/build-qtbase" && cmake --build . --parallel "$jobs" && cmake --install . > /dev/null)
lap qtbase
for entry in "${qt_modules[@]:1}"; do
    read -r module _ <<< "$entry"
    extra=()
    [ "$module" = qtmultimedia ] && extra=(-- -DFFMPEG_DIR="$ffmpeg")
    mkdir -p "$work/build-$module"
    if ! (cd "$work/build-$module" && "$prefix/bin/qt-configure-module" "$work/$module" ${extra[@]+"${extra[@]}"} \
        > configure.log); then
        tail -n 60 "$work/build-$module/configure.log"
        exit 1
    fi
    (cd "$work/build-$module" && cmake --build . --parallel "$jobs" && cmake --install . > /dev/null)
    lap "$module"
done
if ! grep -q ffmpeg "$prefix/lib/cmake/Qt6Multimedia/Qt6MultimediaPlugins.cmake" 2> /dev/null \
    && ! compgen -G "$prefix/plugins/multimedia/*ffmpeg*" > /dev/null; then
    echo "Qt Multimedia was built without its FFmpeg backend" >&2
    exit 1
fi

# Where Qt for iOS keeps them, and Engine/CMakeLists.txt links them from
rm -rf "$prefix/lib/ffmpeg" && mkdir -p "$prefix/lib/ffmpeg"
cp -R "$ffmpeg/lib/"*.xcframework "$prefix/lib/ffmpeg/"

[ "${KEEP_WORK:-0}" = 1 ] || rm -rf "$work"
echo "Qt $qt_version for the iOS simulator ($arch) in $prefix, with FFmpeg $ffmpeg_version"
