#!/usr/bin/env bash
# Checks that Native/FakeRemotePc.cpp is Mudlet/android's native/rtc/tests/FakeRemotePc.cpp at the Android commit below,
# the one docs/architecture.md, "Playing through Mudlet on a PC", links: the fake PC is changed there first and never
# here. On a difference, it prints it, and fails.
set -euo pipefail

package=$(cd "$(dirname "$0")/.." && pwd)
# Here and not read from the docs, so that moving it runs the workflow that checks it
commit=dcd207f87060c256818c240bae356ee03427bfcb
url=https://raw.githubusercontent.com/Mudlet/android/$commit/native/rtc/tests/FakeRemotePc.cpp
android=$(mktemp)
trap 'rm -f "$android"' EXIT
curl -fsSL --retry 3 -o "$android" "$url"
if ! diff -u "$android" "$package/Native/FakeRemotePc.cpp"; then
    echo "::error file=Packages/MudletRtc/Native/FakeRemotePc.cpp::not Android's at $commit. Refresh it from $url"
    exit 1
fi
echo "Native/FakeRemotePc.cpp is Android's at $commit"
