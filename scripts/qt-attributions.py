#!/usr/bin/env python3
"""Writes the third-party code inside the Qt libraries the app links, for its licences screen.

Reads every qt_attribution.json in a source checkout of each Qt module given, at the Qt version the build pins, and
writes App/Resources/Licences/qt-third-party.json: one entry for each attribution the iOS libraries carry. An entry
whose own licence file words it otherwise than the licence's text has that file as its text, texts/<its id>.txt; the
licences of the rest are copied from the module's LICENSES/ into App/Resources/Licences/texts/ unless a text of that
name is there already. Run it again when Qt is bumped; scripts/check-licences.py fails while the file names another Qt
version.
See docs/licences.md. Mudlet/android's script of the name, for what iOS's libraries hold.

usage: qt-attributions.py <qt-version> <module-checkout>...
  e.g. qt-attributions.py 6.12.0 ../qtbase ../qtsvg ../qtmultimedia
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LICENCES = os.path.join(ROOT, "App", "Resources", "Licences")
TEXTS = os.path.join(LICENCES, "texts")

# Attributions of what no iOS library of Qt holds: other platforms, the build, tests and examples
SKIPPED_PATHS = re.compile(r"(^|/)(cmake|tests?|testlib|testinternal|examples|wayland|xcb|wintab|wasm|dbus|"
                           r"D3D12MemoryAllocator|gradle|android|plugins/platforms/cocoa)(/|$)")
# And of what the engine's library has no object file of (llvm-ar t libMudletEngine.a): Vulkan, QProcess, Qt SQL and
# spatial audio; Qt for iOS takes the system's zlib
SKIPPED_IDS = {"rhi-miniengine-d3d12-mipmap", "vulkanmemoryallocator", "vulkan-xml-spec", "forkfd", "sqlite", "eigen",
               "pffft", "resonance-audio", "zlib"}
# Qt's prebuilt libraries for iOS hold older releases of these than Qt's sources of the same version say:
# scripts/check-licences.py --engine reads what they hold
BINARY_VERSIONS = {"harfbuzz-ng": "14.2.0", "pcre2": "10.47", "pcre2-sljit": "10.47", "ffmpeg": "7.1.3"}
TEMPLATE_COPYRIGHT = re.compile(r"^[ \t]*Copyright[^\n]*<(year|owner|copyright holders)>[^\n]*\n", re.MULTILINE)


def fail(message):
    sys.exit(f"qt-attributions: {message}")


def licence_ids(expression):
    return sorted(set(re.findall(r"[A-Za-z0-9.+-]+", expression)) - {"AND", "OR", "WITH"})


def read(*path):
    with open(os.path.join(*path), encoding="utf-8") as f:
        return f.read()


def words(text):
    """A licence's words: not its case, punctuation, list numbers and headings, nor who holds the copyright"""
    text = re.sub(r"^.*(copyright:? (\(c\)|©|[12]\d{3})|\(c\) [12]\d{3}|all rights reserved).*$", "", text.lower(),
                  flags=re.MULTILINE)
    text = re.sub(r"^\W*(the )?(mit|isc|bsd [23]-clause) license( \(mit\))?\W*$", "", text, flags=re.MULTILINE)
    return [w for w in re.findall(r"[a-z0-9]+", text) if len(w) > 1 or w.isalpha()]


def entries_of(checkout, module, shared_text, texts):
    found = []
    for path in sorted(glob.glob(os.path.join(checkout, "**", "qt_attribution.json"), recursive=True)):
        rel = os.path.relpath(os.path.dirname(path), checkout).replace(os.sep, "/")
        if SKIPPED_PATHS.search(rel):
            continue
        with open(path, encoding="utf-8") as f:
            # some carry raw newlines inside strings
            data = json.loads(f.read(), strict=False)
        for e in data if isinstance(data, list) else [data]:
            if e.get("Id") in SKIPPED_IDS or set(e.get("QtParts", ["libs"])) <= {"tools", "tests", "examples"}:
                continue
            for key in ("Id", "Name", "LicenseId"):
                if not e.get(key):
                    fail(f"{path}: an entry has no {key}")
            copyright_ = e.get("Copyright", "")
            if isinstance(copyright_, list):
                copyright_ = "\n".join(copyright_)
            if not copyright_ and e.get("CopyrightFile"):
                copyright_ = read(os.path.dirname(path), e["CopyrightFile"])
            if not copyright_.strip():
                fail(f"{path}: {e['Id']} has no copyright notice")
            version = BINARY_VERSIONS.get(e["Id"], e.get("Version", ""))
            source = e.get("DownloadLocation", "").replace("$<VERSION>", e.get("Version", ""))
            if version:
                source = source.replace(e["Version"], version)
            cid = f"qt-{module}-{e['Id']}"
            files = e.get("LicenseFiles") or ([e["LicenseFile"]] if e.get("LicenseFile") else [])
            own = "\n\n".join(read(os.path.dirname(path), f).strip("\n") for f in files)
            shared = "\n".join(shared_text(lid) for lid in licence_ids(e["LicenseId"]))
            has_own = bool(files) and words(own) != words(shared)
            if has_own:
                texts[cid] = own
            found.append({
                "id": cid,
                "name": e["Name"],
                "version": version,
                "licence": e["LicenseId"],
                "copyright": copyright_.strip(),
                "url": e.get("Homepage", ""),
                "source": source,
                **({"ownText": True} if has_own else {}),
            })
    return found


def main():
    if len(sys.argv) < 3:
        fail(__doc__.strip().splitlines()[-2].strip())
    qt_version, args = sys.argv[1], sys.argv[2:]
    licence_dirs = [os.path.join(checkout, "LICENSES") for checkout in args]

    def shared_text(lid):
        if os.path.exists(os.path.join(TEXTS, f"{lid}.txt")):
            return read(TEXTS, f"{lid}.txt")
        source = next((p for p in (os.path.join(d, f"{lid}.txt") for d in licence_dirs) if os.path.exists(p)), None)
        if source is None:
            fail(f"no LICENSES/{lid}.txt in any module given: add texts/{lid}.txt from https://spdx.org/licenses/")
        # A template's own "Copyright (c) <year> <owner>", at its top: each entry shows its copyright above the text.
        # Not the line in the GPL's appendix, which is part of a text no one may change.
        text = read(source)
        top = TEMPLATE_COPYRIGHT.search(text)
        return text[:top.start()] + text[top.end():] if top and top.start() < 200 else text

    entries = []
    texts = {}
    for checkout in args:
        module = os.path.basename(os.path.normpath(checkout))
        found = entries_of(checkout, module, shared_text, texts)
        if not found and module == "qtbase":
            fail(f"no qt_attribution.json in {checkout}")
        entries += found
    texts.update({i: shared_text(i) for e in entries if not e.get("ownText") for i in licence_ids(e["licence"])})
    for stale in glob.glob(os.path.join(TEXTS, "qt-*.txt")):
        os.remove(stale)
    for name, text in texts.items():
        with open(os.path.join(TEXTS, f"{name}.txt"), "w", encoding="utf-8") as f:
            f.write(text.strip("\n") + "\n")
    with open(os.path.join(LICENCES, "qt-third-party.json"), "w", encoding="utf-8") as f:
        json.dump({"qt": qt_version, "components": entries}, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"wrote {len(entries)} attributions of Qt {qt_version}")


if __name__ == "__main__":
    main()
