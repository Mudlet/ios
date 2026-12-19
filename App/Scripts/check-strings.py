#!/usr/bin/env python3
"""Checks the app's string catalog against the Swift code that uses it.

Usage: App/Scripts/check-strings.py [repository root]

Every string the app shows comes from App/Resources/Localizable.xcstrings, through the symbols Xcode generates for its
keys (`Text(.profilesTitle)`), so a missing key fails the build. This checks what the build does not:

- each string in the catalog is added by hand (extractionState "manual", the only ones Xcode makes symbols for), has
  a comment for translators and an English value;
- each key is used by the code, so none is left behind for translators once its screen is gone;
- no view is given a literal where a string from the catalog belongs: `Text("...")` and its kin take a key that
  Xcode would extract into the catalog on its own, bypassing the generated symbols. Text that is not the app's own
  (what a game sends, a profile's name) goes in `Text(verbatim:)`.

Exits 1, listing each problem as `file:line: message`, if anything is wrong.
"""

import json
import re
import sys
from pathlib import Path

CATALOG = Path("App/Resources/Localizable.xcstrings")
SOURCES = [Path("App/Sources")]
KEY = re.compile(r"^[a-z][A-Za-z0-9]*$")
# Views and modifiers whose first argument, given as a string literal, is a key Xcode extracts and looks up. Matched
# over a whole file, as swift-format puts a long call's literal on a line of its own
LITERAL = re.compile(
    r"(?:\b(Text|Label|Button|Toggle|TextField|SecureField|Section|Link|NavigationLink|ShareLink|Menu|Picker"
    r"|Stepper|LabeledContent|ContentUnavailableView|ProgressView|DisclosureGroup|GroupBox|Tab|DatePicker|ColorPicker"
    r"|navigationTitle|navigationSubtitle|badge|accessibilityLabel|accessibilityHint|accessibilityValue"
    r"|accessibilityAction|alert|confirmationDialog|help|searchable|LocalizedStringKey|LocalizedStringResource)\s*\("
    r"|\b(String)\(localized:)\s*(?:named:\s*)?\"")


def check(root):
    problems = []
    catalog_path = root / CATALOG
    catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
    if catalog.get("sourceLanguage") != "en":
        problems.append(f"{CATALOG}: the source language is not en")
    strings = catalog.get("strings", {})
    for key, entry in sorted(strings.items()):
        where = f"{CATALOG}: {key}"
        if not KEY.match(key):
            problems.append(f"{where}: a key is lowerCamelCase letters and digits, so its symbol is the key itself")
        if entry.get("extractionState") != "manual":
            problems.append(f"{where}: not added by hand (extractionState is not manual), so it has no symbol")
        if not entry.get("comment", "").strip():
            problems.append(f"{where}: no comment for translators")
        unit = entry.get("localizations", {}).get("en", {}).get("stringUnit", {})
        if not unit.get("value", "").strip():
            # A string with plural or device variations has no single value; it is checked by its variations' build
            if "variations" not in entry.get("localizations", {}).get("en", {}):
                problems.append(f"{where}: no English value")

    code = {}
    for folder in SOURCES:
        for path in sorted((root / folder).rglob("*.swift")):
            code[path.relative_to(root)] = path.read_text(encoding="utf-8")
    everything = "\n".join(code.values())
    for key in sorted(strings):
        if not re.search(r"\." + re.escape(key) + r"\b", everything):
            problems.append(f"{CATALOG}: {key}: not used by the code")
    for path, text in code.items():
        lines = text.splitlines()
        for match in LITERAL.finditer(text):
            number = text.count("\n", 0, match.start()) + 1
            if lines[number - 1].lstrip().startswith("//"):
                continue
            name = match.group(1) or match.group(2)
            problems.append(
                f"{path}:{number}: {name} is given a literal; use a key from the catalog, or "
                "Text(verbatim:) for text that is not the app's own")
    return problems


def main():
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[2]
    problems = check(root)
    for problem in problems:
        print(problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
