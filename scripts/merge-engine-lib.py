#!/usr/bin/env python3
"""Merges everything the engine links for one iOS platform into one static library, for the app to link with no CMake:
the bridge, the engine host, libmudlet and its dependencies, and Qt's static libraries and the offscreen platform
plugin. It reads what to merge from the link of the smoke test app in an engine build (scripts/build-engine.sh), which
links exactly what the app needs, and writes into <out>:

  libMudletEngine.a    the merged library, of the build's one architecture
  Headers/             MudletBridge.h and the module map that makes it the Swift module MudletBridge
  <name>.xcframework   each dynamic framework the link takes from an XCFramework (Qt for iOS's FFmpeg), copied whole:
                       a dynamic library cannot be merged, and the app embeds it
  link.json            the system frameworks and libraries the link also needs, for the app's link, and the names of
                       those XCFrameworks ("embedded_frameworks")
  MudletEngineInfo.plist  the Mudlet version and commit of the libmudlet the build linked (its LIBMUDLET_DIR's)

Loose object files on that link are left out and listed: Qt's resource initialisers for its GUI's shaders and PDF
writer and Qt Multimedia's video shaders, which an engine drawing with the raster paint engine and showing no video
never reads, and the smoke test's own objects.

usage: merge-engine-lib.py <engine-build-dir> <out>    (macOS: it runs ninja, lipo and libtool)
"""
import json
import os
import re
import shlex
import shutil
import subprocess
import sys

APP_BINARY = "tests/EngineSmoke.app/EngineSmoke"


def fail(message):
    sys.exit(f"merge-engine-lib.py: {message}")


def xcframework_of(path):
    """The XCFramework a framework on the link is a slice of, or None for the system's or Qt's static ones."""
    if ".xcframework/" not in path:
        return None
    return path.split(".xcframework/")[0] + ".xcframework"


def link_command(build):
    commands = subprocess.run(["ninja", "-C", build, "-t", "commands", APP_BINARY], check=True,
                              stdout=subprocess.PIPE, text=True).stdout.splitlines()
    links = [c for c in commands if f"-o {APP_BINARY}" in c]
    if not links:
        fail(f"no link of {APP_BINARY} in {build}: was it built by scripts/build-engine.sh with the tests?")
    return linker_args(shlex.split(links[-1]))


def linker_args(args):
    """The link's arguments, with the frameworks the compiler hands the linker taken out as -framework <name>:
    libmudlet's export gives its frameworks as -Wl,-framework,<name> (scripts/export-libmudlet.py), which the app's
    link must take as much as Qt's own. The linker's other options are dropped, as their values are no input: CMake's
    rpath into an FFmpeg XCFramework's slice would read as a framework of that slice's name"""
    kept, handed = [], []
    i = 0
    while i < len(args):
        if args[i].startswith("-Wl,"):
            handed.append(args[i][len("-Wl,"):].split(","))
        elif args[i] == "-Xlinker" and i + 1 < len(args):
            i += 1
            if handed and handed[-1] == ["-framework"]:
                handed[-1].append(args[i])
            else:
                handed.append([args[i]])
        else:
            kept.append(args[i])
        i += 1
    for options in handed:
        for j, option in enumerate(options[:-1]):
            if option == "-framework":
                kept += ["-framework", options[j + 1]]
    return kept


def libmudlet_dir(build):
    with open(os.path.join(build, "CMakeCache.txt")) as f:
        found = re.search(r"^LIBMUDLET_DIR:[A-Z]+=(.*)$", f.read(), re.M)
    if not found or not found.group(1):
        fail(f"no LIBMUDLET_DIR in {build}/CMakeCache.txt: was it configured by scripts/build-engine.sh?")
    return found.group(1)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    build, out = (os.path.abspath(a) for a in sys.argv[1:])
    args = link_command(build)
    archives, frameworks, libraries, left_out, framework_dirs = [], [], [], [], []
    embedded = {}
    arch = None
    i = 0
    while i < len(args):
        arg = args[i]
        if arg == "-arch" and i + 1 < len(args):
            arch = args[i + 1]
            i += 2
            continue
        if arg == "-framework" and i + 1 < len(args):
            name = args[i + 1]
            i += 2
            found = [os.path.join(d, f"{name}.framework", name) for d in framework_dirs]
            found = [f for f in found if os.path.exists(f)]
            if found and xcframework_of(found[0]):
                embedded[name] = xcframework_of(found[0])
            elif name.startswith("Qt") and found:
                if found[0] not in archives:
                    archives.append(found[0])
            else:
                frameworks.append(name)
            continue
        i += 1
        if arg.startswith("-F"):
            framework_dirs.append(arg[2:])
            continue
        if arg.startswith("-l"):
            libraries.append(arg[2:])
            continue
        if arg.startswith("-"):
            continue
        path = arg if os.path.isabs(arg) else os.path.join(build, arg)
        if xcframework_of(path):
            framework = path.split(".framework")[0].rsplit("/", 1)[-1]
            embedded[framework] = xcframework_of(path)
        elif path.endswith(".tbd"):
            # Named as -l would name it: Qt's link gives the SDK's libz.1.tbd, which -lz finds
            name = re.sub(r"(\.\d+)+$", "", os.path.basename(path)[: -len(".tbd")])
            libraries.append(name[3:] if name.startswith("lib") else name)
        elif path.endswith(".a") or ".framework/" in path:
            if ".framework/" in path and not path.endswith(".a"):
                framework = path.split(".framework/")[0].rsplit("/", 1)[-1]
                # A system framework given by its path is a system framework still; Qt's are static archives
                if not framework.startswith("Qt"):
                    frameworks.append(framework)
                    continue
            if path not in archives:
                archives.append(path)
        elif path.endswith(".o"):
            left_out.append(os.path.relpath(path, build) if path.startswith(build) else path)
    if not arch:
        fail("the link names no -arch")
    if not any(os.path.basename(a) == "libmudlet_bridge.a" for a in archives):
        fail("the link has no libmudlet_bridge.a: has Engine/CMakeLists.txt changed how the app links?")

    # clang++ links the C++ standard library without naming it; an app's link, driven by Swift or clang, must
    libraries.append("c++")
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(os.path.join(out, "Headers"))
    # Qt's archives are fat (arm64 for devices, x86_64 for the simulator): libtool takes this build's slice alone
    subprocess.run(["libtool", "-static", "-no_warning_for_no_symbols", "-arch_only", arch, "-o",
                    os.path.join(out, "libMudletEngine.a"), *archives], check=True)
    bridge = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Engine", "bridge")
    for name in ("MudletBridge.h", "module.modulemap"):
        shutil.copy2(os.path.join(bridge, name), os.path.join(out, "Headers", name))
    info = os.path.join(libmudlet_dir(build), "MudletEngineInfo.plist")
    if not os.path.isfile(info):
        fail(f"{info} is missing: stage libmudlet again with scripts/build-libmudlet.sh, which writes it")
    shutil.copy2(info, os.path.join(out, "MudletEngineInfo.plist"))
    for name, xcframework in sorted(embedded.items()):
        if os.path.basename(xcframework) != f"{name}.xcframework":
            fail(f"the link takes the framework {name} from {xcframework}, which names it otherwise")
        shutil.copytree(xcframework, os.path.join(out, f"{name}.xcframework"), symlinks=True)
    with open(os.path.join(out, "link.json"), "w") as f:
        json.dump({"arch": arch, "frameworks": sorted(set(frameworks)), "libraries": sorted(set(libraries)),
                   "embedded_frameworks": sorted(embedded)}, f, indent=2)
    print(f"merged {len(archives)} archives for {arch} into {out}/libMudletEngine.a")
    print("frameworks:", " ".join(sorted(set(frameworks))))
    print("libraries:", " ".join(sorted(set(libraries))))
    print("embedded frameworks:", " ".join(sorted(embedded)))
    for obj in left_out:
        print(f"left out: {obj}")


if __name__ == "__main__":
    main()
