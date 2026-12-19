#!/usr/bin/env python3
"""Checks the app's string catalog against the Swift code that uses it.

Usage: App/Scripts/check-strings.py [repository root]

Every string the app shows comes from a String Catalog: App/Resources/Strings/<Area>.xcstrings for the strings one
folder of App/Sources uses, App/Resources/Localizable.xcstrings for those several use (split-strings.py puts each in
its place). The code names each through the symbols Xcode generates for its key, `Text(.Scripts.scriptsTitle)`, or
`Text(.cancel)` for Localizable's, so a missing key fails the build. This checks what the build does not:

- each string is added by hand (extractionState "manual", the only ones Xcode makes symbols for), has a comment for
  translators and an English value;
- each key is in one table, the one split-strings.py would put it in, and is used by the code, so none is left
  behind for translators once its screen is gone;
- each table is a Swift type name, and crowdin.yml sends it to Crowdin;
- no view is given a literal where a string from the catalog belongs: `Text("...")` and its kin take a key that
  Xcode would extract into the catalog on its own, bypassing the generated symbols. Text that is not the app's own
  (what a game sends, a profile's name) goes in `Text(verbatim:)`.

Exits 1, listing each problem as `file:line: message`, if anything is wrong.
"""

import json
import re
import sys
from pathlib import Path

import importlib.util

SPLIT_SPEC = importlib.util.spec_from_file_location("split_strings", Path(__file__).with_name("split-strings.py"))
split_strings = importlib.util.module_from_spec(SPLIT_SPEC)
SPLIT_SPEC.loader.exec_module(split_strings)

SOURCES = [Path("App/Sources")]
CROWDIN = Path("crowdin.yml")
KEY = re.compile(r"^[a-z][A-Za-z0-9]*$")
# Views and modifiers whose first argument, given as a string literal, is a key Xcode extracts and looks up
LITERAL = re.compile(
    r"\b(Text|Label|Button|Toggle|TextField|SecureField|Section|Link|Menu|Picker|Stepper|LabeledContent"
    r"|ContentUnavailableView|navigationTitle|accessibilityLabel|accessibilityHint|accessibilityValue"
    r"|accessibilityAction|alert|confirmationDialog|help|searchable|LocalizedStringKey|LocalizedStringResource"
    r"|String\(localized:)\s*\(?\s*\"")


def check(root):
    problems = []
    code = {}
    for folder in SOURCES:
        for path in sorted((root / folder).rglob("*.swift")):
            code[path.relative_to(root)] = path.read_text(encoding="utf-8")
    everything = "\n".join(code.values())
    crowdin = (root / CROWDIN).read_text(encoding="utf-8") if (root / CROWDIN).exists() else ""
    tables = {}
    for table, catalog_path in split_strings.catalogs(root).items():
        name = catalog_path.relative_to(root)
        if table is not None and not split_strings.TABLE_NAME.match(table):
            problems.append(f"{name}: a table's name is UpperCamelCase letters and digits, as its symbols' type")
        if f"/{name}" not in crowdin:
            problems.append(f"{name}: not in {CROWDIN}, so Crowdin's translators never see it")
        catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
        if catalog.get("sourceLanguage") != "en":
            problems.append(f"{name}: the source language is not en")
        for key, entry in sorted(catalog.get("strings", {}).items()):
            where = f"{name}: {key}"
            if key in tables:
                problems.append(f"{where}: also in {tables[key][1]}; a key is in one table")
                continue
            tables[key] = (table, name)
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
    for key, (table, name) in sorted(tables.items()):
        symbol = split_strings.symbol(key, table)
        if not re.search(r"(?<![\w.])" + re.escape(symbol) + r"\b", everything):
            problems.append(f"{name}: {key}: not used by the code as {symbol}")
        elif split_strings.home(key, code) != table:
            problems.append(
                f"{name}: {key}: belongs in another table, as the code of one part of the app or of several uses it; "
                "run App/Scripts/split-strings.py")
    for path, text in code.items():
        for number, line in enumerate(text.splitlines(), 1):
            if line.lstrip().startswith("//"):
                continue
            match = LITERAL.search(line)
            if match:
                problems.append(
                    f"{path}:{number}: {match.group(1)} is given a literal; use a key from the catalog, or "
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
