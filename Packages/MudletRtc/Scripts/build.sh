#!/usr/bin/env bash
# Builds libdatachannel, whose WebRTC data channels the app plays through Mudlet on a PC over (docs/architecture.md,
# "Playing through Mudlet on a PC"), with the OpenSSL it needs, from their pinned sources:
#   Packages/MudletRtc/Scripts/build.sh
# On a Mac, Built/MudletRtcCore.xcframework: static, for devices (arm64) and the simulator (IOS_SIMULATOR_ARCHS, "arm64
# x86_64" by default). On Linux, for the package's tests, against the system's OpenSSL 3 (libssl-dev): Built/linux's
# lib, include and bin/fake-remote-pc. Needs cmake, ninja and git.
# Optional: JOBS (2), WORK_DIR (default build/rtc at the repository's top, kept between runs).
#
# OpenSSL and not Mbed TLS, though it is larger: over Mbed TLS, libdatachannel 0.25.0 asks for the other end's certificate
# with MBEDTLS_SSL_VERIFY_OPTIONAL (src/impl/dtlstransport.cpp:410), with which Mbed TLS takes a client that sends none,
# and the check of the PC's fingerprint, made on its certificate, never runs. Over OpenSSL it fails the handshake
# (SSL_VERIFY_FAIL_IF_NO_PEER_CERT, line 775), which is checked for below, as the tests cannot make such a PC.
set -euo pipefail

package=$(cd "$(dirname "$0")/.." && pwd)
top=$(cd "$package/../.." && pwd)
abspath() { mkdir -p "$1" && (cd "$1" && pwd); }
work=$(abspath "${WORK_DIR:-$top/build/rtc}")
jobs=${JOBS:-2}

# v0.25.0, as Mudlet/android's scripts/build-rtc.sh and desktop's cmake/RemoteAccess.cmake pin it
libdatachannel_commit=af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc
submodules=(deps/plog deps/usrsctp deps/libjuice)
openssl_version=3.5.9 # an LTS release, supported until April 2030
openssl_sha256=603f5602e2eef00d77fbd429d34dcd5822bb301757a1bc9cdb24c670f1eb859a

# GitHub now and then drops a fetch
retry() {
    local try
    for try in 1 2 3; do
        "$@" && return
        [ "$try" = 3 ] || sleep $((try * 5))
    done
    return 1
}

src=$work/libdatachannel
if [ "$(git -C "$src" rev-parse -q --verify HEAD 2> /dev/null)" != "$libdatachannel_commit" ]; then
    rm -rf "$src"
    git init -q "$src"
    git -C "$src" remote add origin https://github.com/paullouisageneau/libdatachannel.git
    retry git -C "$src" fetch -q --depth 1 origin "$libdatachannel_commit"
    git -C "$src" -c advice.detachedHead=false checkout -q FETCH_HEAD
fi
# Each submodule's commit is pinned by libdatachannel's own
retry git -C "$src" submodule update -q --init --depth 1 "${submodules[@]}"

# Help and about names each one's source, which moves with the pins above
notices=$top/App/Resources/Licences/notices.json
for source in "libdatachannel/tree/$libdatachannel_commit" "openssl/releases/tag/openssl-$openssl_version" \
    $(for module in "${submodules[@]}"; do echo "$(basename "$module")/tree/$(git -C "$src/$module" rev-parse HEAD)"; done); do
    grep -q "$source\"" "$notices" || { echo "$notices does not name $source, which is built here" >&2; exit 1; }
done

grep -q 'SSL_VERIFY_PEER | SSL_VERIFY_FAIL_IF_NO_PEER_CERT' "$src/src/impl/dtlstransport.cpp" \
    || { echo "libdatachannel may take a PC that shows no certificate: see this script's first comment" >&2; exit 1; }

# What the Swift package imports: libdatachannel's C interface alone
headers() { # folder
    rm -rf "$1"
    mkdir -p "$1/rtc"
    cp "$src/include/rtc/version.h" "$1/rtc/"
    # Its own includes go above its extern "C": the app is built with C++ interoperability, where the system's headers
    # are modules, which clang refuses to import inside one
    { printf '#include <stdbool.h>\n#include <stdint.h>\n' && grep -v '^#include <' "$src/include/rtc/rtc.h"; } > "$1/rtc/rtc.h"
    printf 'module CDataChannel {\n    header "rtc/rtc.h"\n    export *\n}\n' > "$1/module.modulemap"
}

build() { # build-folder target... -- cmake-args...: its three static libraries in $libraries
    local folder=$1 targets=()
    shift
    while [ "$1" != -- ]; do targets+=("$1"); shift; done
    shift
    cmake -S "$package/Native" -B "$folder" -G Ninja -DLIBDATACHANNEL_SOURCE_DIR="$src" "$@"
    cmake --build "$folder" -j "$jobs" --target "${targets[@]}"
    libraries=("$folder/libdatachannel/libdatachannel-static.a" "$folder/libdatachannel/deps/libjuice/libjuice-static.a"
        "$folder/libdatachannel/deps/usrsctp/usrsctplib/libusrsctp.a")
}

if [ "$(uname)" = Linux ]; then
    build "$work/linux" datachannel-static fake-remote-pc -- -DCMAKE_BUILD_TYPE=RelWithDebInfo -DMUDLETRTC_FAKE_PC=ON
    out=$package/Built/linux
    mkdir -p "$out/lib" "$out/bin"
    cp "${libraries[@]}" "$out/lib/"
    cp "$work/linux/fake-remote-pc" "$out/bin/"
    headers "$out/include"
    echo "built $out"
    exit 0
fi

openssl_tar=$work/openssl-$openssl_version.tar.gz
if [ ! -f "$openssl_tar" ]; then
    curl -fsSL --retry 3 --connect-timeout 30 -o "$openssl_tar.part" \
        "https://github.com/openssl/openssl/releases/download/openssl-$openssl_version/openssl-$openssl_version.tar.gz"
    mv "$openssl_tar.part" "$openssl_tar"
fi
echo "$openssl_sha256  $openssl_tar" | shasum -a 256 -c -

slice() { # IOS_PLATFORM architecture: one library of everything, at $work/<name>/libMudletRtcCore.a
    local name=$1-$2 target=iossimulator-$2-xcrun minimum=-mios-simulator-version-min options log
    # shellcheck disable=SC2034 # read by ios-platform.sh
    IOS_PLATFORM=$1 IOS_SIMULATOR_ARCH=$2
    # shellcheck source=scripts/ios-platform.sh
    . "$top/scripts/ios-platform.sh"
    if [ "$1" = device ]; then target=ios64-xcrun minimum=-mios-version-min; fi
    # Libraries alone, without what DTLS has no use for
    options=("$target" "$minimum=$ios_deployment_target" no-shared no-apps no-tests no-docs no-engine no-legacy no-module
        no-dso)
    local openssl=$work/$name/openssl built="$openssl_version ${options[*]}"
    if [ "$(cat "$openssl/built" 2> /dev/null)" != "$built" ]; then
        rm -rf "$openssl"
        mkdir -p "$openssl"
        tar -xf "$openssl_tar" -C "$openssl" --strip-components=1
        log=$work/$name/openssl.log
        if ! (cd "$openssl" && ./Configure "${options[@]}" && make -j "$jobs" build_libs) > "$log" 2>&1; then
            tail -n 40 "$log" >&2
            echo "building OpenSSL for $name failed; full log: $log" >&2
            exit 1
        fi
        echo "$built" > "$openssl/built"
    fi
    build "$work/$name/build" datachannel-static -- "${ios_cmake_args[@]}" -DCMAKE_BUILD_TYPE=MinSizeRel \
        -DOPENSSL_INCLUDE_DIR="$openssl/include" -DOPENSSL_SSL_LIBRARY="$openssl/libssl.a" \
        -DOPENSSL_CRYPTO_LIBRARY="$openssl/libcrypto.a"
    xcrun libtool -static -no_warning_for_no_symbols -o "$work/$name/libMudletRtcCore.a" "${libraries[@]}" \
        "$openssl/libssl.a" "$openssl/libcrypto.a"
}

slice device arm64
simulators=()
for arch in ${IOS_SIMULATOR_ARCHS:-arm64 x86_64}; do
    slice simulator "$arch"
    simulators+=("$work/simulator-$arch/libMudletRtcCore.a")
done
mkdir -p "$work/simulator"
xcrun lipo -create "${simulators[@]}" -output "$work/simulator/libMudletRtcCore.a"
# In a folder of the module's name: Xcode puts every library's headers in one, where two module maps would be one file
headers "$work/include/CDataChannel"
xcframework=$package/Built/MudletRtcCore.xcframework
rm -rf "$xcframework"
xcodebuild -create-xcframework -library "$work/device-arm64/libMudletRtcCore.a" -headers "$work/include" \
    -library "$work/simulator/libMudletRtcCore.a" -headers "$work/include" -output "$xcframework"
