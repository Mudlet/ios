#!/usr/bin/env python3
"""Checks that Engine/Swift/Package.swift links exactly the system frameworks and libraries the engine's own link
needs, as the XCFramework's link.json (scripts/make-xcframework.py) lists them: one missing fails the app's link, and
one more than needed is a framework the app loads for nothing. The same for the dynamic XCFrameworks the engine links
(FFmpeg's), which MudletEngine must depend on as binary targets, each <name>.xcframework beside MudletEngineCore's.

usage: check-package-links.py <link.json> <Package.swift>
"""
import json
import re
import sys


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    with open(sys.argv[1]) as f:
        need = json.load(f)
    with open(sys.argv[2]) as f:
        package = f.read()
    have = {
        "frameworks": set(re.findall(r'\.linkedFramework\("([^"]+)"\)', package)),
        "libraries": set(re.findall(r'\.linkedLibrary\("([^"]+)"\)', package)),
    }
    binaries = dict(re.findall(r'\.binaryTarget\(\s*name:\s*"([^"]+)",\s*path:\s*"([^"]+)"\s*\)', package))
    engine = re.search(r'\.target\(\s*name:\s*"MudletEngine",\s*dependencies:\s*\[(.*?)\]\s*,', package, re.DOTALL)
    # Its dependencies on targets of this package, by their names alone: not those on other packages' products
    depends = set(re.findall(r'"([^"]+)"', re.sub(r"\.product\([^)]*\)", "", engine.group(1)))) if engine else set()
    problems = []
    if not engine:
        problems.append("Package.swift has no target MudletEngine with its dependencies first")
    embedded = set(need.get("embedded_frameworks", []))
    for name in sorted(embedded):
        if binaries.get(name) != f"{name}.xcframework":
            problems.append(f'Package.swift lacks .binaryTarget(name: "{name}", path: "{name}.xcframework")')
        if name not in depends:
            problems.append(f"MudletEngine does not depend on {name}")
    for name in sorted(set(binaries) - embedded - {"MudletEngineCore"}):
        problems.append(f"Package.swift has the binary target {name}, which the engine's link does not take")
    for kind, one in (("frameworks", "framework"), ("libraries", "library")):
        wanted = set(need[kind])
        for name in sorted(wanted - have[kind]):
            problems.append(f"Package.swift lacks the {one} {name}")
        for name in sorted(have[kind] - wanted):
            problems.append(f"Package.swift links the {one} {name}, which the engine's link does not")
    for problem in problems:
        print(f"::error file={sys.argv[2]}::{problem}")
    if problems:
        sys.exit(1)
    print("Package.swift links what the engine needs")


if __name__ == "__main__":
    main()
