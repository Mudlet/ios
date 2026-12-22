#!/usr/bin/env python3
"""Checks the licences the app's Help and about lists (App/Resources/Licences, docs/licences.md), as Mudlet/android's
script of the name does for its app.

Always, the repository: every component has a licence text for each identifier its SPDX expression names, every text is
used, ids are unique, the versions listed are the ones the build pins (scripts/build-mudlet-deps.sh, scripts/install-qt.sh
and MudletCore's Package.resolved), and LICENSE is the text of the licence listed for this app's own code.

--mudlet-source DIR: also that every Lua C module, font, 3D model, third-party library and Lua file Mudlet's checkout
builds into libmudlet has a component, as has the code its packages say is another's, and that the source of each module and submodule is the commit Mudlet pins.

--engine DIR: also the built engine, a folder with MudletEngineCore.xcframework and FFmpeg's XCFrameworks, as
Engine/Swift: that the third-party code whose version the binaries tell is of the version listed.

usage: check-licences.py [--mudlet-source DIR] [--engine DIR]
"""
import argparse
import glob
import json
import os
import re
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LICENCES = os.path.join(ROOT, "App", "Resources", "Licences")
GROUPS = {"app", "native"}
# The component for this repository's own code, whose licence is in LICENSE
APP_COMPONENT = "mudlet-ios"
# Mudlet's third-party Lua files (src/mudlet-lua/lua/3rdparty) and the component for each
MUDLET_LUA_FILES = {"Inspect.lua": "inspect-lua"}
# And one among its own (src/mudlet-lua/lua)
MUDLET_LUA_FILE = ("utf8_filenames.lua", "utf8-filenames-lua")
# Mudlet's 3rdparty/ directories: the component for each the engine holds, and None for the desktop's alone (the editor,
# tags, Discord, Sentry), the build's (cmake-scripts, and lcf, which formats Lua by hand)
MUDLET_3RDPARTY = {"communi": "communi", "lua51": "lua51", "kdtoolbox": "kdtoolbox", "qtkeychain": "qtkeychain",
                   "cmake-scripts": None, "discord": None, "edbee-lib": None, "lcf": None, "qt-tags-widget": None,
                   "sentry-native": None}
# The 3D models of its mapper (src/3d-models), which mudlet.qrc embeds
MUDLET_3D_MODELS = {"sword": "sword-3d-model"}
# A licence template's names left to fill in: not those of a licence's appendix on how to apply it
PLACEHOLDER = re.compile(r"<copyright holders?>|<yyyy|<owner>", re.IGNORECASE)
# What a binary of the engine says of its version, for the components listed with it
ENGINE_LIBRARY = "MudletEngineCore.xcframework/*/libMudletEngine.a"
IN_THE_BINARIES = [
    (ENGINE_LIBRARY, rb"(?<![\d.])(10\.\d+) 20\d\d-\d\d-\d\d\0", ["pcre2", "qt-qtbase-pcre2", "qt-qtbase-pcre2-sljit"]),
    (ENGINE_LIBRARY, rb"libpng version (\d+\.\d+\.\d+)", ["qt-qtbase-libpng"]),
    (ENGINE_LIBRARY, rb"Qt (\d+\.\d+\.\d+) \(", ["qt"]),
    ("libavcodec.xcframework/*/libavcodec.framework/libavcodec", rb"FFmpeg version (\d+(?:\.\d+)+)",
     ["qt-qtmultimedia-ffmpeg"]),
]

CORRECT = "correct notices.json, or BINARY_VERSIONS in scripts/qt-attributions.py"
# And one that says it with no words about it: that string is in the binary
PLAIN_IN_THE_LIBRARY = ["qt-qtbase-harfbuzz-ng"]

errors = []


def error(message):
    errors.append(message)


def licence_ids(expression):
    return set(re.findall(r"[A-Za-z0-9.+-]+", expression)) - {"AND", "OR", "WITH"}


def texts_of(component):
    own = {component["id"]} if component.get("ownText") else licence_ids(component.get("licence", ""))
    return own | set(component.get("texts", []))


def release(tag):
    """The version a tag names: 1.9.0 for v1_9_0, 2.9.4 for rel-2-9-4"""
    return ".".join(re.findall(r"\d+", tag))


def read_json(*path):
    with open(os.path.join(*path), encoding="utf-8") as f:
        return json.load(f)


def check_repository():
    notices = read_json(LICENCES, "notices.json")
    qt = read_json(LICENCES, "qt-third-party.json")
    text_names = {os.path.basename(p)[:-4] for p in glob.glob(os.path.join(LICENCES, "texts", "*.txt"))}
    components = {}
    for c in notices["components"] + qt["components"]:
        cid = c.get("id")
        if not cid or cid in components:
            error(f"component id '{cid}' is missing or not unique")
            continue
        components[cid] = c
        for key in ("name", "licence", "copyright"):
            if not c.get(key):
                error(f"{cid} has no {key}")
        version, source = c.get("version", ""), c.get("source", "")
        if re.fullmatch(r"\d+(\.\d+)+", version) and re.search(r"\d+\.\d+\.?\d*", source.split("//", 1)[-1]) \
                and version not in source:
            error(f"{cid} is {version}, whose source is given as {source}")
        missing = sorted(texts_of(c) - text_names)
        if missing:
            error(f"{cid} names licences with no texts/<id>.txt: {missing}")
    for c in notices["components"]:
        if c.get("group") not in GROUPS:
            error(f"{c.get('id')} has the group '{c.get('group')}', not one of {sorted(GROUPS)}")
    for unused in sorted(text_names - {t for c in components.values() for t in texts_of(c)}):
        error(f"texts/{unused}.txt is no component's licence: remove it")

    for name in sorted(text_names):
        with open(os.path.join(LICENCES, "texts", f"{name}.txt"), encoding="utf-8") as f:
            if PLACEHOLDER.search(f.read()):
                error(f"texts/{name}.txt is a template with no holder's name: it needs the component's own text")

    app_licence = components.get(APP_COMPONENT, {}).get("licence")
    if app_licence not in text_names:
        error(f"notices.json has no component '{APP_COMPONENT}' (this app's own code) with a licence that has a text")
    else:
        with open(os.path.join(ROOT, "LICENSE"), "rb") as f, \
                open(os.path.join(LICENCES, "texts", f"{app_licence}.txt"), "rb") as text:
            if f.read() != text.read():
                error(f"LICENSE is not texts/{app_licence}.txt, the licence notices.json gives {APP_COMPONENT}")

    def pinned(path, pattern):
        with open(os.path.join(ROOT, path), encoding="utf-8") as f:
            return re.findall(pattern, f.read(), re.MULTILINE)

    deps = pinned("scripts/build-mudlet-deps.sh", r"^([a-z0-9]+)_version=(\S+)")
    if not deps:
        error("cannot read the versions scripts/build-mudlet-deps.sh pins")
    for name, version in deps:
        check_version(components, name, version, "scripts/build-mudlet-deps.sh builds")
    qt_version = pinned("scripts/install-qt.sh", r"^qt_version=(\S+)")
    if len(qt_version) != 1:
        error("cannot read qt_version from scripts/install-qt.sh")
    else:
        check_version(components, "qt", qt_version[0], "scripts/install-qt.sh installs")
        if qt.get("qt") != qt_version[0]:
            error(f"qt-third-party.json is Qt {qt.get('qt')}'s, the build installs {qt_version[0]}: run "
                  "scripts/qt-attributions.py (docs/licences.md)")
    for pin in read_json(ROOT, "Packages", "MudletCore", "Package.resolved")["pins"]:
        check_version(components, pin["identity"], pin["state"].get("version"), "MudletCore's Package.resolved pins")
    return components


def check_version(components, cid, version, source):
    if cid not in components:
        error(f"{source} {cid}, which has no component in notices.json")
    elif components[cid].get("version") != version:
        error(f"the licences list {cid} {components[cid].get('version')}, {source} {version}")


def check_commit(component, commit):
    if commit not in component.get("source", ""):
        error(f"Mudlet builds {component['id']} from commit {commit}, whose source is given as "
              f"{component.get('source')}: correct its version, copyright and source")


def check_mudlet_source(src, components):
    def read(*path):
        with open(os.path.join(src, *path), encoding="utf-8") as f:
            return f.read()

    bundled = read("cmake", "BundledLuaModules.cmake")
    modules = {name: (commit, tag) for name, commit, tag in re.findall(
        r"^mudlet_bundled_lua_module\((\w+)[^)]*?GIT_TAG ([0-9a-f]{40}) # (\S+)", bundled, re.MULTILINE)}
    named = re.findall(r"^mudlet_bundled_lua_module\((\w+)", bundled, re.MULTILINE)
    for name in sorted(set(named) - set(modules)):
        error(f"cannot read the commit and release of {name} in {src}/cmake/BundledLuaModules.cmake")
    if not modules:
        error(f"no mudlet_bundled_lua_module() in {src}/cmake/BundledLuaModules.cmake: has Mudlet moved them?")
    fonts = sorted(set(re.findall(r"<file>fonts/([^/<]+)/", read("src", "mudlet_fonts_common.qrc"))))
    if not fonts:
        error(f"no fonts in {src}/src/mudlet_fonts_common.qrc: has Mudlet moved them?")
    wanted = {m: f"the Lua C module {m} (cmake/BundledLuaModules.cmake)" for m in modules}
    wanted.update({d: f"the fonts {d} (src/mudlet_fonts_common.qrc)" for d in fonts})
    for lua in sorted(os.listdir(os.path.join(src, "src", "mudlet-lua", "lua", "3rdparty"))):
        if lua not in MUDLET_LUA_FILES:
            error(f"Mudlet's src/mudlet-lua/lua/3rdparty/{lua} has no component: add one, and to MUDLET_LUA_FILES")
        else:
            wanted[MUDLET_LUA_FILES[lua]] = f"src/mudlet-lua/lua/3rdparty/{lua}"
    lua, cid = MUDLET_LUA_FILE
    if os.path.exists(os.path.join(src, "src", "mudlet-lua", "lua", lua)):
        wanted[cid] = f"src/mudlet-lua/lua/{lua}"
    # From the commit's own tree, which has the commit of each submodule without fetching it; git takes a CI container's
    # checkout, which another user owns, only when told to
    tree = subprocess.run(["git", "-c", "safe.directory=*", "-C", src, "ls-tree", "HEAD", "3rdparty/"],
                          check=True, capture_output=True, text=True).stdout
    third_party = re.findall(r"^\d+ (tree|commit) ([0-9a-f]{40})\t3rdparty/(.+)$", tree, re.MULTILINE)
    directories = {directory for _, _, directory in third_party}
    for directory in sorted(directories - set(MUDLET_3RDPARTY)):
        error(f"Mudlet's 3rdparty/{directory} is new: add it to MUDLET_3RDPARTY, with a component if the engine "
              "holds it")
    for directory in sorted(set(MUDLET_3RDPARTY) - directories):
        error(f"Mudlet has no 3rdparty/{directory} any more: drop it from MUDLET_3RDPARTY, and its component if it "
              "has one")
    wanted.update({cid: f"3rdparty/{directory}" for directory, cid in MUDLET_3RDPARTY.items() if cid})
    for model in sorted(os.listdir(os.path.join(src, "src", "3d-models"))):
        if model not in MUDLET_3D_MODELS:
            error(f"Mudlet's src/3d-models/{model} has no component: add one, and to MUDLET_3D_MODELS")
        else:
            wanted[MUDLET_3D_MODELS[model]] = f"src/3d-models/{model}"
    # Others' Lua inside Mudlet's own files and inside the packages it embeds
    listed = "\n".join(c.get("copyright", "") for c in components.values())
    for path in sorted(glob.glob(os.path.join(src, "src", "mudlet-lua", "lua", "**", "*.lua"), recursive=True)
                       + glob.glob(os.path.join(src, "src", "packages", "**", "*.mpackage"), recursive=True)):
        if path.endswith(".lua"):
            with open(path, encoding="utf-8", errors="replace") as f:
                scripts = f.read()
        else:
            with zipfile.ZipFile(path) as z:
                scripts = "\n".join(z.read(n).decode("utf-8", "replace") for n in z.namelist()
                                    if n.endswith((".xml", ".lua")))
        for notice in sorted(set(re.findall(r"Copyright \(c\) \d{4}[^\n]*", scripts, re.IGNORECASE))):
            if notice.strip() not in listed:
                error(f"{os.path.basename(path)} holds code that says '{notice.strip()}', which no component does")
    for cid, (commit, tag) in modules.items():
        if cid in components:
            check_version(components, cid, release(tag), "Mudlet's cmake/BundledLuaModules.cmake pins")
            check_commit(components[cid], commit)
    for kind, commit, directory in third_party:
        if kind == "commit" and MUDLET_3RDPARTY.get(directory) in components:
            check_commit(components[MUDLET_3RDPARTY[directory]], commit)
    for cid, what in sorted(wanted.items()):
        if cid not in components:
            error(f"Mudlet builds {what} into libmudlet, but notices.json has no component '{cid}'")


def check_engine(engine, components):
    # The device's slice alone, which players run: the simulator's Qt is built from the sources, whose releases differ
    for pattern, version_pattern, ids in IN_THE_BINARIES:
        found = [p for p in glob.glob(os.path.join(engine, pattern)) if "simulator" not in p]
        if len(found) != 1:
            error(f"{engine} has {len(found)} of {pattern} for devices, not one")
            continue
        with open(found[0], "rb") as f:
            versions = {v.decode() for v in re.findall(version_pattern, f.read())}
        for cid in ids:
            listed = components.get(cid, {}).get("version")
            if versions != {listed}:
                error(f"the licences list {cid} {listed}, {os.path.basename(found[0])} says {sorted(versions)}: {CORRECT}")
    for path in glob.glob(os.path.join(engine, ENGINE_LIBRARY)):
        if "simulator" in path:
            continue
        with open(path, "rb") as f:
            library = f.read()
        for cid in PLAIN_IN_THE_LIBRARY:
            listed = components.get(cid, {}).get("version", "")
            if f"\0{listed}\0".encode() not in library:
                error(f"the licences list {cid} {listed}, which {os.path.basename(path)} does not say: {CORRECT}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--mudlet-source")
    parser.add_argument("--engine")
    args = parser.parse_args()
    components = check_repository()
    if args.mudlet_source:
        check_mudlet_source(args.mudlet_source, components)
    if args.engine:
        check_engine(args.engine, components)
    for e in errors:
        print(f"::error::{e}" if os.environ.get("GITHUB_ACTIONS") else f"error: {e}", file=sys.stderr)
    if errors:
        sys.exit(1)
    print(f"licences: {len(components)} components, each with its text")


if __name__ == "__main__":
    main()
