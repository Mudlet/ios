#!/usr/bin/env python3
"""Checks that Engine/Swift/Package.swift links exactly the system frameworks and libraries the engine's own link
needs, as the XCFramework's link.json (scripts/make-xcframework.py) lists them: one missing fails the app's link, and
one more than needed is a framework the app loads for nothing.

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
    problems = []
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
