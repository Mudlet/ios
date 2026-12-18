#!/usr/bin/env python3
"""Puts the device's and the simulator's merged engine (scripts/merge-engine-lib.py's <out>) into one XCFramework,
MudletEngineCore.xcframework, which Engine/Swift/Package.swift takes as a binary target. Writes the XCFramework's
Info.plist itself, as xcodebuild -create-xcframework would, so this runs on Linux too. The two platforms must need the
same system frameworks and libraries, which go into the XCFramework's link.json.

usage: make-xcframework.py <device-out> <simulator-out> <MudletEngineCore.xcframework>
"""
import json
import os
import plistlib
import shutil
import sys


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    device, simulator, out = (os.path.abspath(a) for a in sys.argv[1:])
    links = {}
    libraries = []
    shutil.rmtree(out, ignore_errors=True)
    for folder, variant in ((device, None), (simulator, "simulator")):
        with open(os.path.join(folder, "link.json")) as f:
            link = json.load(f)
        arch = link["arch"]
        identifier = f"ios-{arch}" + (f"-{variant}" if variant else "")
        target = os.path.join(out, identifier)
        os.makedirs(target)
        shutil.copy2(os.path.join(folder, "libMudletEngine.a"), target)
        shutil.copytree(os.path.join(folder, "Headers"), os.path.join(target, "Headers"))
        entry = {
            "BinaryPath": "libMudletEngine.a",
            "HeadersPath": "Headers",
            "LibraryIdentifier": identifier,
            "LibraryPath": "libMudletEngine.a",
            "SupportedArchitectures": [arch],
            "SupportedPlatform": "ios",
        }
        if variant:
            entry["SupportedPlatformVariant"] = variant
        libraries.append(entry)
        links[identifier] = {"frameworks": link["frameworks"], "libraries": link["libraries"]}
    first, second = links.values()
    if first != second:
        sys.exit(f"make-xcframework.py: the platforms link different system libraries: {links}")
    with open(os.path.join(out, "Info.plist"), "wb") as f:
        plistlib.dump({"AvailableLibraries": libraries, "CFBundlePackageType": "XFWK", "XCFrameworkFormatVersion": "1.0"},
                      f)
    with open(os.path.join(out, "link.json"), "w") as f:
        json.dump(first, f, indent=2)
    print(f"wrote {out}: {', '.join(links)}")


if __name__ == "__main__":
    main()
