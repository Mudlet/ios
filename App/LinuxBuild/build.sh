#!/usr/bin/env bash
# Compiles the app for the iOS Simulator on Linux, without Xcode: its packages, MudletEngine and every Swift file in
# App/Sources, against an iPhoneSimulator.sdk, to objects that are not linked. It catches what a compile catches (type
# errors, a missing string key, isolation and Sendable errors), in minutes, where the macOS runners take far longer.
#
# Usage: App/LinuxBuild/build.sh <iPhoneSimulator.sdk> <engine folder> [build folder]
#
# The engine folder holds MudletEngineCore.xcframework, as scripts/fetch-engine.sh leaves it in Engine/Swift: only its
# header is read. Needs a Swift toolchain from swift.org for Linux, at least as new as the SDK's Xcode's, on PATH, and
# git and github.com to fetch ZIPFoundation and swift-syntax. JOBS (2) caps the compiler's threads.
#
# Xcode's own plugins for SwiftUI's macros (@Entry, #Preview) are macOS binaries: App/LinuxBuild/MacroStandIns builds
# Linux ones in their place. Xcode's generated symbols for the string catalog are written by
# generate-string-symbols.py. What neither does as Xcode does is CONTRIBUTING.md's "Building on Linux".
set -euo pipefail

if [ $# -lt 2 ]; then
    sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//' >&2
    exit 2
fi
sdk=$(cd "$1" && pwd)
engine=$(cd "$2" && pwd)
root=$(cd "$(dirname "$0")/../.." && pwd)
out=${3:-$root/build/linux-app}
mkdir -p "$out"
out=$(cd "$out" && pwd)
jobs=${JOBS:-2}
target=${TARGET:-x86_64-apple-ios18.0-simulator}
modules=$out/modules
objects=$out/objects
mkdir -p "$modules" "$objects"

bridge_headers=$engine/MudletEngineCore.xcframework/ios-x86_64-simulator/Headers
if [ ! -f "$bridge_headers/module.modulemap" ]; then
    echo "No MudletEngineCore.xcframework in $engine: scripts/fetch-engine.sh fetches CI's" >&2
    exit 1
fi

step() { printf '\n== %s (%ss)\n' "$1" "$SECONDS"; }

step "Stand-ins for SwiftUI's macro plugins"
swift build -c release --jobs "$jobs" --package-path "$root/App/LinuxBuild/MacroStandIns" \
    --scratch-path "$out/macros" >/dev/null
plugins=$out/macros/release
plugin_flags=(
    -load-plugin-executable "$plugins/SwiftUIMacros#SwiftUIMacros"
    -load-plugin-executable "$plugins/PreviewsMacros#PreviewsMacros"
)

step "ZIPFoundation at the version Package.resolved pins"
zip_version=$(python3 -c 'import json, sys
pins = json.load(open(sys.argv[1]))["pins"]
print(next(p["state"]["version"] for p in pins if p["identity"] == "zipfoundation"))' \
    "$root/Packages/MudletCore/Package.resolved")
zip_source=$out/ZIPFoundation-$zip_version
if [ ! -d "$zip_source" ]; then
    git -c advice.detachedHead=false clone -q --depth 1 --branch "$zip_version" \
        https://github.com/weichsel/ZIPFoundation "$zip_source"
fi

# Each module as Xcode's debug build compiles it: whole-module, unoptimised, to objects and a module the next imports
compile() {
    local name=$1 swift_version=$2
    shift 2
    local extra=() sources=()
    while [ $# -gt 0 ] && [ "$1" != -- ]; do
        extra+=("$1")
        shift
    done
    [ "${1:-}" = -- ] && shift
    sources=("$@")
    step "$name (${#sources[@]} files)"
    mkdir -p "$objects/$name"
    (cd "$objects/$name" && swiftc -target "$target" -sdk "$sdk" -swift-version "$swift_version" \
        -module-name "$name" -parse-as-library -Onone -g -wmo -num-threads "$jobs" -enable-testing -D DEBUG \
        -I "$modules" -emit-module -emit-module-path "$modules/$name.swiftmodule" -c \
        "${extra[@]}" "${sources[@]}")
}

swift_files() { find "$@" -name '*.swift' | LC_ALL=C sort; }

mapfile -t files < <(swift_files "$zip_source/Sources/ZIPFoundation")
compile ZIPFoundation 5 -D SWIFT_PACKAGE -- "${files[@]}"

core=$root/Packages/MudletCore/Sources
mapfile -t files < <(swift_files "$core/MudletCore")
compile MudletCore 6 -D SWIFT_PACKAGE -- "${files[@]}"
mapfile -t files < <(swift_files "$core/MudletSuggest")
compile MudletSuggest 6 -D SWIFT_PACKAGE -- "${files[@]}"
mapfile -t files < <(swift_files "$core/MudletCoreTesting")
compile MudletCoreTesting 6 -D SWIFT_PACKAGE -- "${files[@]}"

mapfile -t files < <(swift_files "$root/Engine/Swift/Sources/MudletEngine")
compile MudletEngine 6 -D SWIFT_PACKAGE -cxx-interoperability-mode=default -I "$bridge_headers" -- "${files[@]}"

step "The string catalog's symbols"
python3 "$root/App/LinuxBuild/generate-string-symbols.py" "$root/App/Resources/Localizable.xcstrings" \
    "$out/GeneratedStringSymbols_Localizable.swift"

# The app's settings in project.yml: Swift 6, and C++ interoperability (SWIFT_OBJC_INTEROP_MODE objcxx), as importing
# MudletEngine needs
mapfile -t files < <(swift_files "$root/App/Sources")
files+=("$out/GeneratedStringSymbols_Localizable.swift")
compile Mudlet 6 -cxx-interoperability-mode=default -I "$bridge_headers" "${plugin_flags[@]}" -- "${files[@]}"

step "Compiled"
