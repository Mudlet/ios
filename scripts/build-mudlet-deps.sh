#!/usr/bin/env bash
# Cross-compiles the third-party libraries mudlet_core needs and the iOS SDK does not have, as static libraries in one
# prefix: PCRE2, pugixml, libzip, yajl, hunspell, SQLite and Boost's headers. zlib is the SDK's; Lua 5.1, communi,
# QtKeychain and the Lua C modules are built by Mudlet's own CMake.
#
# Usage: [IOS_PLATFORM=device|simulator] scripts/build-mudlet-deps.sh <prefix>
# Optional: JOBS (2), WORK_DIR (default <prefix>.work: a scratch directory for this script alone, as the whole
# directory is deleted when the script succeeds unless KEEP_WORK=1).
# FETCH_ONLY=1 builds nothing and needs no Xcode: it downloads the sources and checks their sha256s.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=scripts/ios-platform.sh
. "$here/ios-platform.sh"

abspath() { mkdir -p "$1" && (cd "$1" && pwd); }
prefix=$(abspath "${1:?usage: $0 <prefix>}")
work=$(abspath "${WORK_DIR:-$prefix.work}")
jobs=${JOBS:-2}
fetch_only=${FETCH_ONLY:-0}

# The PCRE2 Qt 6.12.0 bundles (libQt6BundledPcre2.a: 10.47). Both define _pcre2_ckd_smul, the one global function the
# 8-bit library Mudlet uses and Qt's 16-bit one share, and a static link keeps only one: the same version keeps it the
# same function.
pcre2_version=10.47
pugixml_version=1.15
libzip_version=1.11.4
hunspell_version=1.7.2
sqlite_version=3.50.4
sqlite_file=2025/sqlite-amalgamation-3500400.zip
yajl_version=2.1.0
yajl_commit=a0ecdde0c042b9256170f2f8890dd9451a4240aa # tag 2.1.0 (a branch has the same name)
boost_version=1.89.0

dl=$work/dl
mkdir -p "$dl"

sha256() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

fetch() { # name url sha256 [member of the archive to extract] -> $work/<name>
    local name=$1 url=$2 sha=$3 member=${4:-} file
    file="$dl/$(basename "$url")"
    if [ ! -f "$file" ]; then
        curl -fsSL --retry 3 --connect-timeout 30 -o "$file.part" "$url"
        mv "$file.part" "$file"
    fi
    [ "$(sha256 "$file")" = "$sha" ] || { echo "checksum mismatch: $url" >&2; exit 1; }
    [ "$fetch_only" = 1 ] && return
    rm -rf "${work:?}/$name"
    mkdir -p "$work/$name"
    if [[ $file == *.zip ]]; then
        unzip -q "$file" -d "$work/$name.zip"
        mv "$work/$name.zip"/*/* "$work/$name/"
        rm -rf "$work/$name.zip"
    else
        tar -xf "$file" -C "$work/$name" --strip-components=1 ${member:+"$member"}
    fi
}

git_fetch() { # name url commit -> $work/<name>
    local name=$1 url=$2 commit=$3
    rm -rf "${work:?}/$name"
    git init -q "$work/$name"
    git -C "$work/$name" fetch -q --depth 1 "$url" "$commit"
    git -C "$work/$name" -c advice.detachedHead=false checkout -q FETCH_HEAD
}

cmake_build() { # name source-dir [cmake args...]
    local name=$1 dir=$2
    shift 2
    if ! { cmake -S "$dir" -B "$work/$name-build" -G Ninja "${ios_cmake_args[@]}" \
            -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" \
            -DCMAKE_PREFIX_PATH="$prefix" -DCMAKE_FIND_ROOT_PATH="$prefix" \
            -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF "$@" \
        && cmake --build "$work/$name-build" -j "$jobs" \
        && cmake --install "$work/$name-build"; } > "$work/$name.log" 2>&1; then
        if [ -n "${GITHUB_ACTIONS:-}" ]; then
            # the work dir is gone when the job ends, so the whole log goes into the job's output
            echo "::group::$name.log"; cat "$work/$name.log"; echo "::endgroup::"
            echo "::error::building $name for iOS ($ios_platform) failed:%0A$(tail -n 15 "$work/$name.log" | sed 's/%/%25/g' | awk '{printf "%s%%0A", $0}')"
        else
            tail -n 40 "$work/$name.log" >&2
            echo "building $name failed; full log: $work/$name.log" >&2
        fi
        exit 1
    fi
    echo "built $name"
}

# Every source first, so that FETCH_ONLY=1 stops before the build needs Xcode
fetch pcre2 "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-$pcre2_version/pcre2-$pcre2_version.tar.gz" \
    c08ae2388ef333e8403e670ad70c0a11f1eed021fd88308d7e02f596fcd9dc16
fetch pugixml "https://github.com/zeux/pugixml/releases/download/v$pugixml_version/pugixml-$pugixml_version.tar.gz" \
    655ade57fa703fb421c2eb9a0113b5064bddb145d415dd1f88c79353d90d511a
fetch libzip "https://github.com/nih-at/libzip/releases/download/v$libzip_version/libzip-$libzip_version.tar.gz" \
    82e9f2f2421f9d7c2466bbc3173cd09595a88ea37db0d559a9d0a2dc60dc722e
fetch hunspell "https://github.com/hunspell/hunspell/releases/download/v$hunspell_version/hunspell-$hunspell_version.tar.gz" \
    11ddfa39afe28c28539fe65fc4f1592d410c1e9b6dd7d8a91ca25d85e9ec65b8
fetch sqlite "https://www.sqlite.org/$sqlite_file" \
    1d3049dd0f830a025a53105fc79fd2ab9431aea99e137809d064d8ee8356b032
boost_dir=boost_${boost_version//./_}
fetch boost "https://archives.boost.io/release/$boost_version/source/$boost_dir.tar.gz" \
    9de758db755e8330a01d995b0a24d09798048400ac25c03fc5ea9be364b13c93 "$boost_dir/boost"
git_fetch yajl https://github.com/lloyd/yajl.git "$yajl_commit"

if [ "$fetch_only" = 1 ]; then
    echo "the sources are in $dl"
    exit 0
fi

# iOS gives an app no writable executable memory, so PCRE2's JIT could never compile; Mudlet then matches without it
cmake_build pcre2 "$work/pcre2" -DPCRE2_BUILD_PCRE2_8=ON -DPCRE2_BUILD_PCRE2_16=OFF -DPCRE2_BUILD_PCRE2_32=OFF \
    -DPCRE2_SUPPORT_UNICODE=ON -DPCRE2_SUPPORT_JIT=OFF -DPCRE2_BUILD_TESTS=OFF -DPCRE2_BUILD_PCRE2GREP=OFF

cmake_build pugixml "$work/pugixml" -DPUGIXML_BUILD_TESTS=OFF

cmake_build libzip "$work/libzip" -DBUILD_TOOLS=OFF -DBUILD_REGRESS=OFF -DBUILD_OSSFUZZ=OFF -DBUILD_EXAMPLES=OFF \
    -DBUILD_DOC=OFF -DENABLE_BZIP2=OFF -DENABLE_LZMA=OFF -DENABLE_ZSTD=OFF -DENABLE_OPENSSL=OFF -DENABLE_GNUTLS=OFF \
    -DENABLE_MBEDTLS=OFF -DENABLE_COMMONCRYPTO=OFF -DENABLE_WINDOWS_CRYPTO=OFF

# yajl's own CMake also builds its tools and tests; only the library is wanted
cat > "$work/yajl/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.16)
project(yajl C)
set(YAJL_MAJOR 2)
set(YAJL_MINOR 1)
set(YAJL_MICRO 0)
file(GLOB api_headers src/api/*.h)
file(COPY \${api_headers} DESTINATION \${CMAKE_BINARY_DIR}/include/yajl)
configure_file(src/api/yajl_version.h.cmake \${CMAKE_BINARY_DIR}/include/yajl/yajl_version.h)
file(GLOB sources src/*.c)
add_library(yajl STATIC \${sources})
target_include_directories(yajl PRIVATE \${CMAKE_BINARY_DIR}/include)
install(TARGETS yajl ARCHIVE DESTINATION lib)
install(DIRECTORY \${CMAKE_BINARY_DIR}/include/yajl DESTINATION include)
EOF
cmake_build yajl "$work/yajl"

# hunspell ships autotools only; its library is plain C++ with one generated header
cat > "$work/hunspell/src/hunspell/hunvisapi.h" <<'EOF'
#ifndef HUNVISAPI_H_
#define HUNVISAPI_H_
#define LIBHUNSPELL_DLL_EXPORTED
#endif
EOF
cat > "$work/hunspell/CMakeLists.txt" <<'EOF'
cmake_minimum_required(VERSION 3.16)
project(hunspell CXX)
file(GLOB sources src/hunspell/*.cxx)
add_library(hunspell STATIC ${sources})
target_compile_features(hunspell PRIVATE cxx_std_11)
target_compile_definitions(hunspell PRIVATE BUILDING_LIBHUNSPELL)
install(TARGETS hunspell ARCHIVE DESTINATION lib)
install(FILES src/hunspell/atypes.hxx src/hunspell/hunspell.h src/hunspell/hunspell.hxx src/hunspell/hunvisapi.h
              src/hunspell/w_char.hxx
        DESTINATION include/hunspell)
EOF
cmake_build hunspell "$work/hunspell"

# Only Mudlet's bundled luasql.sqlite3 module uses it. The SDK's libsqlite3 is not used: Mudlet's FindSQLite3 would
# take it, but its headers are the SDK's version, not the one LuaSQL was tested with.
cat > "$work/sqlite/CMakeLists.txt" <<'EOF'
cmake_minimum_required(VERSION 3.16)
project(sqlite3 C)
add_library(sqlite3 STATIC sqlite3.c)
target_compile_definitions(sqlite3 PRIVATE SQLITE_THREADSAFE=1 SQLITE_ENABLE_FTS5)
install(TARGETS sqlite3 ARCHIVE DESTINATION lib)
install(FILES sqlite3.h sqlite3ext.h DESTINATION include)
EOF
cmake_build sqlite "$work/sqlite"

# Mudlet uses only header-only Boost (graph, range); find_package(Boost CONFIG) gets a small config for them
rm -rf "$prefix/include/boost"
mv "$work/boost/boost" "$prefix/include/boost"
mkdir -p "$prefix/lib/cmake/Boost-$boost_version"
cat > "$prefix/lib/cmake/Boost-$boost_version/BoostConfig.cmake" <<EOF
set(Boost_VERSION $boost_version)
set(Boost_FOUND TRUE)
if(NOT TARGET Boost::boost)
  add_library(Boost::boost INTERFACE IMPORTED)
  set_target_properties(Boost::boost PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "\${CMAKE_CURRENT_LIST_DIR}/../../../include")
endif()
EOF
cat > "$prefix/lib/cmake/Boost-$boost_version/BoostConfigVersion.cmake" <<EOF
set(PACKAGE_VERSION $boost_version)
if(PACKAGE_FIND_VERSION VERSION_GREATER PACKAGE_VERSION)
  set(PACKAGE_VERSION_COMPATIBLE FALSE)
else()
  set(PACKAGE_VERSION_COMPATIBLE TRUE)
endif()
EOF
echo "installed boost $boost_version headers"

cat > "$prefix/versions.txt" <<EOF
$ios_platform: $ios_sdk $(xcrun --sdk "$ios_sdk" --show-sdk-version) $ios_arch, iOS $ios_deployment_target, $(xcodebuild -version | head -n 1)
pcre2 $pcre2_version (no JIT)
pugixml $pugixml_version
libzip $libzip_version
yajl $yajl_version
hunspell $hunspell_version
sqlite $sqlite_version
boost $boost_version (headers)
EOF

[ "${KEEP_WORK:-0}" = 1 ] || rm -rf "${work:?}"
echo "deps for iOS ($ios_platform) in $prefix"
