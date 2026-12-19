#!/usr/bin/env python3
"""Stages libmudlet from a Mudlet build tree for iOS, or the host's for tests on Linux, into a folder an app's CMake can link, with nothing of the build
tree, the Mudlet checkout or the dependency prefix needed afterwards:

  <out>/lib/*.a              mudlet_headless, mudlet_core and every static library they need that is not Qt's
  <out>/include/             THeadlessSession.h and the Mudlet headers it includes, as in Mudlet's src/
  <out>/libmudlet.cmake      the INTERFACE IMPORTED target libmudlet::headless

  include(<out>/libmudlet.cmake)
  target_link_libraries(app PRIVATE libmudlet::headless)

Mudlet installs and exports nothing for an app to link against: mudlet_headless is a static library whose
dependencies are only spelled out at the link of the mudlet-headless runner. This reads that link line from CMake's
file API (the codemodel reply of the configure; the runner itself need not be built). Qt's libraries on it become
Qt6:: targets, found by the file with find_package(), and Qt's plugins and their initialisers are left for the app's
own Qt link to choose. The target carries none of Mudlet's compile definitions, so an app sees nothing of Mudlet but
THeadlessSession's public API.

usage: export-libmudlet.py --query <build-dir>                   before the configure: asks the file API for the
                                                                 codemodel
       export-libmudlet.py [--host] <build-dir> <qt-dir> <out>   after the build: stages libmudlet into <out>, which is
                                                                 new, empty or an earlier staging, and replaced whole;
                                                                 --host lets it link the host's shared libraries,
                                                                 which an iOS build must not
"""
import json
import os
import re
import shlex
import shutil
import sys

CLIENT = "client-mudlet-ios"
RUNNER = "mudlet_headless_executable"
# iOS's frameworks are shallow; a Mac's resolve into Versions/A
QT_FRAMEWORK = re.compile(r"/Qt([A-Za-z0-9]+)\.framework/(?:Versions/[^/]+/)?Qt\1$")
# A shared Qt's, as a Linux host build links
QT_SHARED = re.compile(r"/libQt6([A-Za-z0-9]+)\.so(?:\.[0-9.]+)?$")
LOCAL_INCLUDE = re.compile(r'^\s*#\s*include\s+"([^"]+)"', re.M)
# The first line of every libmudlet.cmake this writes, which marks <out> as a folder it may delete
HEADER = "# Written by Mudlet/ios's scripts/export-libmudlet.py"


def fail(message):
    sys.exit(f"export-libmudlet.py: {message}")


def query(build):
    path = os.path.join(build, ".cmake", "api", "v1", "query", CLIENT)
    os.makedirs(path, exist_ok=True)
    with open(os.path.join(path, "query.json"), "w") as f:
        json.dump({"requests": [{"kind": "codemodel", "version": 2}]}, f)


def load(reply, name):
    with open(os.path.join(reply, name)) as f:
        return json.load(f)


def runner_target(build):
    reply = os.path.join(build, ".cmake", "api", "v1", "reply")
    indexes = sorted(n for n in os.listdir(reply) if n.startswith("index-")) if os.path.isdir(reply) else []
    if not indexes:
        fail(f"no file API reply in {build}: run with --query before Mudlet's configure")
    answer = load(reply, indexes[-1])["reply"].get(CLIENT, {}).get("query.json", {}).get("responses", [])
    codemodels = [r for r in answer if r.get("kind") == "codemodel"]
    if not codemodels:
        fail(f"the file API reply in {build} has no codemodel for {CLIENT}: run with --query, then configure again")
    codemodel = load(reply, codemodels[0]["jsonFile"])
    for target in codemodel["configurations"][0]["targets"]:
        if target["name"] == RUNNER:
            return codemodel["paths"], load(reply, target["jsonFile"])
    fail(f"Mudlet's build has no target {RUNNER}: was it configured with USE_HEADLESS off?")


def link_items(target):
    """The runner's link line as single items: a fragment such as "-framework Foundation" or "-lz -lc++" is split
    into what a linker takes as one argument each."""
    for fragment in target.get("link", {}).get("commandFragments", []):
        if fragment.get("role") != "libraries":
            continue
        # CMake quotes a path with a space in it for the shell
        tokens = shlex.split(fragment["fragment"])
        i = 0
        while i < len(tokens):
            if tokens[i] == "-framework" and i + 1 < len(tokens):
                yield f"-framework {tokens[i + 1]}"
                i += 2
            else:
                yield tokens[i]
                i += 1


def header_closure(src, first):
    """THeadlessSession.h and every header of Mudlet's src/ it includes, as paths relative to src/."""
    seen, todo = [], [first]
    while todo:
        rel = todo.pop()
        if rel in seen:
            continue
        seen.append(rel)
        with open(os.path.join(src, rel)) as f:
            text = f.read()
        for name in LOCAL_INCLUDE.findall(text):
            for candidate in (os.path.join(os.path.dirname(rel), name), name):
                if os.path.isfile(os.path.join(src, candidate)):
                    todo.append(os.path.normpath(candidate))
                    break
            else:
                fail(f"{rel} includes \"{name}\", which is not in {src}: is it a generated header?")
    return seen


def export(build, qt, out, host):
    paths, target = runner_target(build)
    # As the libraries' paths are: a build reached through a link (/tmp on a Mac) would pass its own for the system's
    build = os.path.realpath(build)
    source = os.path.join(build, paths["source"])
    qt = os.path.realpath(qt)
    libs = os.path.join(out, "lib")
    if os.path.isdir(out) and os.listdir(out):
        try:
            with open(os.path.join(out, "libmudlet.cmake")) as f:
                staged = f.readline().startswith(HEADER)
        except OSError:
            staged = False
        if not staged:
            fail(f"{out} is not a libmudlet staging and is not empty, so it is left as it is: give a new or empty <out>, "
                 "or delete it yourself if it is what is left of a staging that failed")
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(libs)
    # Until the real one replaces it, so that a staging that fails can be staged over again, and is not linked
    with open(os.path.join(out, "libmudlet.cmake"), "w") as f:
        f.write(f"{HEADER}; staging did not finish\n")
        f.write('message(FATAL_ERROR "libmudlet in ${CMAKE_CURRENT_LIST_DIR} was not staged to the end")\n')

    items, qt_modules, copied = [], [], {}
    for item in link_items(target):
        if item.startswith("-Wl,-rpath"):
            continue
        if item.startswith("-framework "):
            name = item.split(" ", 1)[1]
            if name.startswith("Qt"):
                if name[2:] not in qt_modules:
                    qt_modules.append(name[2:])
                continue
            # A plain linker flag: as two list items CMake would take the framework's name for a library
            items.append("-Wl,-framework," + name)
            continue
        if item.startswith("-F") and os.path.realpath(item[2:]).startswith(qt + os.sep):
            continue
        if item.startswith("-"):
            items.append(item)
            continue
        given = os.path.abspath(item if os.path.isabs(item) else os.path.join(build, item))
        path = os.path.realpath(given)
        if path.startswith(qt + os.sep):
            module = QT_FRAMEWORK.search(path) or QT_SHARED.search(path)
            if module and module.group(1) not in qt_modules:
                qt_modules.append(module.group(1))
            # Qt's bundled libraries, plugins and plugin initialisers come with the Qt6:: targets of the app's link
            continue
        if path.endswith(".tbd"):
            # A library of the SDK, which the app's link finds in its own SDK, by the name the link line gives, as -l
            # takes it: libz.tbd links to libz.1.tbd and libm.tbd to libSystem.B.tbd, and the app's Package.swift names
            # them "z" and "m", as scripts/check-package-links.py checks
            name = re.sub(r"(\.\d+)+$", "", os.path.basename(given)[: -len(".tbd")])
            items.append("-l" + (name[3:] if name.startswith("lib") else name))
            continue
        in_build = any(p.startswith(build + os.sep) for p in (path, os.path.realpath(os.path.dirname(given))))
        if host and re.search(r"\.(so(\.[0-9.]+)?|dylib)$", path) and not in_build:
            # A library of the host's system, as a Linux build takes QtKeychain from its distribution. As the link line
            # names it: the file a link resolves to carries the full version, which the system's next update replaces.
            items.append(given)
            continue
        if not path.endswith(".a"):
            fail(f"{RUNNER}'s link line has {item}, which is neither a static library, a Qt one nor a linker flag")
        name = os.path.basename(path)
        if name in copied and copied[name] != path:
            fail(f"two libraries named {name} on the link line: {copied[name]} and {path}")
        if name not in copied:
            shutil.copy2(path, os.path.join(libs, name))
            copied[name] = path
        items.append("${_libmudlet_dir}/lib/" + name)
    if "libmudlet_headless.a" not in copied:
        fail(f"{RUNNER}'s link line has no libmudlet_headless.a; has Mudlet changed how the runner links?")
    if not qt_modules:
        fail(f"{RUNNER}'s link line has no Qt framework under {qt}: is that the Qt the build used?")

    src = os.path.join(source, "src")
    for rel in header_closure(src, os.path.join("headless", "THeadlessSession.h")):
        os.makedirs(os.path.join(out, "include", os.path.dirname(rel)), exist_ok=True)
        shutil.copy2(os.path.join(src, rel), os.path.join(out, "include", rel))

    with open(os.path.join(out, "libmudlet.cmake"), "w") as f:
        f.write(f"{HEADER} from the link line of Mudlet's mudlet-headless runner; do not edit\n")
        f.write("set(_libmudlet_dir \"${CMAKE_CURRENT_LIST_DIR}\")\n")
        f.write(f"find_package(Qt6 REQUIRED COMPONENTS {' '.join(qt_modules)})\n")
        f.write("if(NOT TARGET libmudlet::headless)\n")
        f.write("  add_library(libmudlet::headless INTERFACE IMPORTED)\n")
        f.write("  set_target_properties(libmudlet::headless PROPERTIES\n")
        f.write('    INTERFACE_INCLUDE_DIRECTORIES "${_libmudlet_dir}/include;${_libmudlet_dir}/include/headless"\n')
        f.write("    INTERFACE_LINK_LIBRARIES \"")
        f.write(";".join(i.replace("\\", "\\\\").replace('"', '\\"') for i in items))
        f.write(";" + ";".join(f"Qt6::{m}" for m in qt_modules) + "\")\n")
        f.write("endif()\n")
    print(f"staged libmudlet in {out}: {len(copied)} libraries, {len(items) - len(copied)} other link items, "
          f"Qt modules {' '.join(qt_modules)}")


def main():
    args = sys.argv[1:]
    if len(args) == 2 and args[0] == "--query":
        query(os.path.abspath(args[1]))
    elif len(args) in (3, 4) and args[:-3] in ([], ["--host"]):
        export(os.path.abspath(args[-3]), args[-2], os.path.abspath(args[-1]), host=len(args) == 4)
    else:
        fail("usage: export-libmudlet.py --query <build-dir> | [--host] <build-dir> <qt-dir> <out>")


if __name__ == "__main__":
    main()
