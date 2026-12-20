#!/usr/bin/env python3
"""Puts the device's and the simulator's merged engines (scripts/merge-engine-lib.py's <out>) into one XCFramework,
MudletEngineCore.xcframework, which Engine/Swift/Package.swift takes as a binary target. Several simulator builds, one
for each architecture, become one universal simulator slice (ios-arm64_x86_64-simulator), put together with lipo.
Writes the XCFramework's Info.plist itself, as xcodebuild -create-xcframework would, so that with one simulator build
this runs on Linux too. Every build must need the same system frameworks and libraries, which go into the
XCFramework's link.json.

The dynamic XCFrameworks the engine links (FFmpeg's; link.json's "embedded_frameworks") go beside it, as Package.swift
takes them, each made of the slices the builds linked, from the XCFramework each build's <out> has: the device's, and
the simulator's, put together with lipo as the engine's are. The debug symbols a slice names but lacks are left out of
it, as are a universal slice's. MudletEngineInfo.plist goes beside it too: the Mudlet version and commit the app
bundles, which must be the same for every build, and, when the XCFramework is this checkout's Engine/Swift's, the one
the app builds against, it replaces Engine/Info's, where project.yml takes it from.

usage: make-xcframework.py <device-out> <simulator-out>... <MudletEngineCore.xcframework>
"""
import json
import os
import plistlib
import shutil
import subprocess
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
                fail(f"{xcframework} has no {entry[key]} in {entry['LibraryIdentifier']}, which its {key} names")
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


def fail(message):
    sys.exit(f"make-xcframework.py: {message}")


def lipo(inputs, output):
    """One universal binary of the single-architecture ones"""
    try:
        subprocess.run(["lipo", "-create", *inputs, "-output", output], check=True)
    except (OSError, subprocess.CalledProcessError) as error:
        fail(f"lipo could not put together {', '.join(inputs)}: {error}")


def slice_of(xcframework, identifier):
    """The Info.plist and the entry of the slice of an XCFramework"""
    path = os.path.join(xcframework, "Info.plist")
    try:
        with open(path, "rb") as f:
            info = plistlib.load(f)
    except OSError as error:
        fail(f"could not read {path} ({error.strerror}): merge the engine again with scripts/merge-engine-lib.py, "
             "which copies the XCFrameworks its link takes")
    for entry in info["AvailableLibraries"]:
        if entry["LibraryIdentifier"] == identifier:
            return info, entry
    fail(f"{xcframework} has no slice {identifier}")


def embed(name, device, device_identifier, simulators, simulator_identifier, archs, target):
    """<name>.xcframework at target, of the device's slice and the simulators' in one"""
    shutil.rmtree(target, ignore_errors=True)
    os.makedirs(target)
    source = os.path.join(device, f"{name}.xcframework")
    info, entry = slice_of(source, device_identifier)
    shutil.copytree(os.path.join(source, device_identifier), os.path.join(target, device_identifier), symlinks=True)
    libraries = [entry]
    parts = []
    for folder, arch in zip(simulators, archs):
        source = os.path.join(folder, f"{name}.xcframework")
        identifier = f"ios-{arch}-simulator"
        parts.append((source, identifier, slice_of(source, identifier)[1]))
    source, identifier, entry = parts[0]
    shutil.copytree(os.path.join(source, identifier), os.path.join(target, simulator_identifier), symlinks=True)
    if len(parts) > 1:
        entry = dict(entry, LibraryIdentifier=simulator_identifier, SupportedArchitectures=sorted(archs))
        entry.pop("DebugSymbolsPath", None)
        shutil.rmtree(os.path.join(target, simulator_identifier, "dSYMs"), ignore_errors=True)
        binary = entry.get("BinaryPath") or os.path.join(entry["LibraryPath"], name)
        inputs = [os.path.join(source, identifier, binary) for source, identifier, _ in parts]
        for (source, identifier, _), path in zip(parts, inputs):
            if not os.path.isfile(path):
                fail(f"{source} has no {binary} in {identifier}")
        lipo(inputs, os.path.join(target, simulator_identifier, binary))
    libraries.append(entry)
    with open(os.path.join(target, "Info.plist"), "wb") as f:
        plistlib.dump(dict(info, AvailableLibraries=libraries), f)
    checked(target)


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    device, *simulators = (os.path.abspath(a) for a in sys.argv[1:-1])
    out = os.path.abspath(sys.argv[-1])
    builds = [device, *simulators]
    infos = []
    for folder in builds:
        path = os.path.join(folder, INFO)
        try:
            with open(path, "rb") as f:
                infos.append(plistlib.load(f))
        except OSError as error:
            fail(f"could not read {path} ({error.strerror}): merge the engine again with scripts/merge-engine-lib.py, "
                 "which copies it from libmudlet's")
    if any(info != infos[0] for info in infos):
        fail(f"the builds are of different Mudlets: {infos}; build them all again from one Mudlet commit")
    links = []
    for folder in builds:
        with open(os.path.join(folder, "link.json")) as f:
            links.append(json.load(f))
    needs = [{key: link.get(key, []) for key in ("frameworks", "libraries", "embedded_frameworks")} for link in links]
    if any(need != needs[0] for need in needs):
        fail(f"the builds link different libraries: {dict(zip(builds, needs))}")
    archs = [link["arch"] for link in links[1:]]
    if len(set(archs)) != len(archs):
        fail(f"more than one simulator build is for the same architecture: {', '.join(archs)}")
    # Sorted by architecture, as Xcode names a universal slice
    simulators, archs = (list(t) for t in zip(*sorted(zip(simulators, archs), key=lambda pair: pair[1])))
    repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    info_paths = [os.path.join(os.path.dirname(out), INFO)]
    if os.path.realpath(os.path.dirname(out)) == os.path.realpath(os.path.join(repo, "Engine", "Swift")):
        info_paths.append(os.path.join(repo, "Engine", "Info", INFO))
    # Gone with the engine they were of, so that a failure below leaves none naming a Mudlet the engine is not built from
    for path in info_paths:
        if os.path.lexists(path):
            os.remove(path)
    shutil.rmtree(out, ignore_errors=True)
    device_identifier = f"ios-{links[0]['arch']}"
    simulator_identifier = f"ios-{'_'.join(archs)}-simulator"
    libraries = []
    for identifier, folders, slice_archs, variant in ((device_identifier, [device], [links[0]["arch"]], None),
                                                      (simulator_identifier, simulators, archs, "simulator")):
        target = os.path.join(out, identifier)
        os.makedirs(target)
        library = os.path.join(target, "libMudletEngine.a")
        if len(folders) == 1:
            shutil.copy2(os.path.join(folders[0], "libMudletEngine.a"), library)
        else:
            lipo([os.path.join(folder, "libMudletEngine.a") for folder in folders], library)
        shutil.copytree(os.path.join(folders[0], "Headers"), os.path.join(target, "Headers"))
        entry = {
            "BinaryPath": "libMudletEngine.a",
            "HeadersPath": "Headers",
            "LibraryIdentifier": identifier,
            "LibraryPath": "libMudletEngine.a",
            "SupportedArchitectures": slice_archs,
            "SupportedPlatform": "ios",
        }
        if variant:
            entry["SupportedPlatformVariant"] = variant
        libraries.append(entry)
    need = needs[0]
    for name in need["embedded_frameworks"]:
        embed(name, device, device_identifier, simulators, simulator_identifier, archs,
              os.path.join(os.path.dirname(out), f"{name}.xcframework"))
    for path in info_paths:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            plistlib.dump(infos[0], f)
    with open(os.path.join(out, "Info.plist"), "wb") as f:
        plistlib.dump({"AvailableLibraries": libraries, "CFBundlePackageType": "XFWK", "XCFrameworkFormatVersion": "1.0"},
                      f)
    with open(os.path.join(out, "link.json"), "w") as f:
        json.dump(need, f, indent=2)
    print(f"wrote {out}: {device_identifier}, {simulator_identifier}")
    for name in need["embedded_frameworks"]:
        print(f"wrote {os.path.join(os.path.dirname(out), name)}.xcframework")
    for path in info_paths:
        print(f"wrote {path}")


if __name__ == "__main__":
    main()
