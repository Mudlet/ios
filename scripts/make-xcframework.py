#!/usr/bin/env python3
"""Puts the device's and the simulator's merged engine (scripts/merge-engine-lib.py's <out>) into one XCFramework,
MudletEngineCore.xcframework, which Engine/Swift/Package.swift takes as a binary target. Writes the XCFramework's
Info.plist itself, as xcodebuild -create-xcframework would, so this runs on Linux too. The two platforms must need the
same system frameworks and libraries, which go into the XCFramework's link.json.

The dynamic XCFrameworks the engine links (Qt for iOS's FFmpeg; link.json's "embedded_frameworks") go beside it, as
Package.swift takes them: each must have a slice for both platforms, with its library, and the debug symbols its
Info.plist names but it lacks are left out of it. MudletEngineInfo.plist goes beside it too: the Mudlet version and
commit the app bundles, which must be the same for both, and, when the XCFramework is this checkout's Engine/Swift's,
the one the app builds against, it replaces Engine/Info's, where project.yml takes it from.

usage: make-xcframework.py <device-out> <simulator-out> <MudletEngineCore.xcframework>
"""
import json
import os
import plistlib
import shutil
import sys

INFO = "MudletEngineInfo.plist"


def has_files(folder):
    return any(files for _, _, files in os.walk(folder))


def checked(xcframework):
    """Fails unless each slice's library is there, makes its binary executable again, and leaves out the debug symbols
    a slice names but does not have: an Actions artifact keeps neither file modes nor empty folders, Qt for iOS's FFmpeg
    names an empty dSYMs folder in each slice, and Xcode refuses an XCFramework whose DebugSymbolsPath is missing"""
    path = os.path.join(xcframework, "Info.plist")
    with open(path, "rb") as f:
        info = plistlib.load(f)
    for entry in info["AvailableLibraries"]:
        slice_folder = os.path.join(xcframework, entry["LibraryIdentifier"])
        for key in ("LibraryPath", "BinaryPath"):
            if key in entry and not os.path.exists(os.path.join(slice_folder, entry[key])):
                sys.exit(f"make-xcframework.py: {xcframework} has no {entry[key]} in {entry['LibraryIdentifier']}, "
                         f"which its {key} names")
        if "BinaryPath" in entry:
            binary = os.path.join(slice_folder, entry["BinaryPath"])
            os.chmod(binary, os.stat(binary).st_mode | 0o111)
        if "DebugSymbolsPath" in entry:
            symbols = os.path.join(slice_folder, entry["DebugSymbolsPath"])
            if not has_files(symbols):
                del entry["DebugSymbolsPath"]
                shutil.rmtree(symbols, ignore_errors=True)
    with open(path, "wb") as f:
        plistlib.dump(info, f)


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    device, simulator, out = (os.path.abspath(a) for a in sys.argv[1:])
    infos = []
    for folder in (device, simulator):
        path = os.path.join(folder, INFO)
        try:
            with open(path, "rb") as f:
                infos.append(plistlib.load(f))
        except OSError as error:
            sys.exit(f"make-xcframework.py: could not read {path} ({error.strerror}): merge the engine again with "
                     "scripts/merge-engine-lib.py, which copies it from libmudlet's")
    if infos[0] != infos[1]:
        sys.exit(f"make-xcframework.py: the platforms were built from different Mudlets: {infos}; build both "
                 "again from one Mudlet commit")
    repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    info_paths = [os.path.join(os.path.dirname(out), INFO)]
    if os.path.realpath(os.path.dirname(out)) == os.path.realpath(os.path.join(repo, "Engine", "Swift")):
        info_paths.append(os.path.join(repo, "Engine", "Info", INFO))
    # Gone with the engine they were of, so that a failure below leaves none naming a Mudlet the engine is not built from
    for path in info_paths:
        if os.path.lexists(path):
            os.remove(path)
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
        links[identifier] = {"frameworks": link["frameworks"], "libraries": link["libraries"],
                             "embedded_frameworks": link.get("embedded_frameworks", [])}
    first, second = links.values()
    if first != second:
        sys.exit(f"make-xcframework.py: the platforms link different libraries: {links}")
    for name in first["embedded_frameworks"]:
        source = os.path.join(device, f"{name}.xcframework")
        with open(os.path.join(source, "Info.plist"), "rb") as f:
            slices = {entry["LibraryIdentifier"] for entry in plistlib.load(f)["AvailableLibraries"]}
        missing = sorted(set(links) - slices)
        if missing:
            sys.exit(f"make-xcframework.py: {source} has no slice {', '.join(missing)}")
        target = os.path.join(os.path.dirname(out), f"{name}.xcframework")
        shutil.rmtree(target, ignore_errors=True)
        shutil.copytree(source, target, symlinks=True)
        checked(target)
    for path in info_paths:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            plistlib.dump(infos[0], f)
    with open(os.path.join(out, "Info.plist"), "wb") as f:
        plistlib.dump({"AvailableLibraries": libraries, "CFBundlePackageType": "XFWK", "XCFrameworkFormatVersion": "1.0"},
                      f)
    with open(os.path.join(out, "link.json"), "w") as f:
        json.dump(first, f, indent=2)
    print(f"wrote {out}: {', '.join(links)}")
    for name in first["embedded_frameworks"]:
        print(f"wrote {os.path.join(os.path.dirname(out), name)}.xcframework")
    for path in info_paths:
        print(f"wrote {path}")


if __name__ == "__main__":
    main()
