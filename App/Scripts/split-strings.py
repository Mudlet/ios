#!/usr/bin/env python3
"""Puts each of the app's strings in the String Catalog table of the one part of the app that uses it.

Usage: App/Scripts/split-strings.py [repository root]

A key used by the Swift of one folder of App/Sources, as App/Sources/Scripts, belongs in the table of that folder's
name, App/Resources/Strings/Scripts.xcstrings; one used by several, or by the files at App/Sources' top, belongs in
App/Resources/Localizable.xcstrings, and crowdin.yml lists each table. Each pull request then mostly adds to the table of its own part of the app, so
two of them rarely touch the same lines of one file.

This moves each entry, its translations with it, to the table it belongs in, and rewrites the code that names it:
Xcode generates the symbols of Localizable's keys on LocalizedStringResource itself (`.profilesTitle`) and those of
another table's under the table's name (`.Scripts.scriptsTitle`). It rewrites App/Sources and App/Tests, and only a
key as a whole symbol, so `.mapTitle` is not touched inside `.mapTitleHint`. A key is unique across the tables, as
check-strings.py requires. Running it again changes nothing, so a branch made before the split takes its new keys
the same way: rebase it, then run this.

The catalogs are written as Xcode writes them, keys sorted, so the file a run leaves is the one Xcode would.
"""

import json
import re
import sys
from pathlib import Path

DEFAULT = Path("App/Resources/Localizable.xcstrings")
TABLES = Path("App/Resources/Strings")
SOURCES = Path("App/Sources")
CODE = [Path("App/Sources"), Path("App/Tests")]
CROWDIN = Path("crowdin.yml")
TABLE_NAME = re.compile(r"^[A-Z][A-Za-z0-9]*$")


def dump(catalog):
    return json.dumps(catalog, indent=2, sort_keys=True, ensure_ascii=False, separators=(",", " : ")) + "\n"


def catalogs(root):
    """Each catalog by its table's name, None for Localizable"""
    found = {None: root / DEFAULT}
    for path in sorted((root / TABLES).glob("*.xcstrings")):
        found[path.stem] = path
    return found


def symbol(key, table):
    return f".{key}" if table is None else f".{table}.{key}"


def reference(key):
    """Where code names key as a whole symbol, in Localizable's form or under any table's name"""
    return re.compile(r"(?<![\w.])\.(?:([A-Z][A-Za-z0-9]*)\.)?" + re.escape(key) + r"\b")


def home(key, sources):
    """The table key belongs in: the one folder of App/Sources whose Swift names it, else Localizable"""
    pattern = reference(key)
    folders = set()
    for path, text in sources.items():
        if pattern.search(text):
            parts = path.parts
            folders.add(parts[2] if len(parts) > 3 else None)
    if len(folders) == 1:
        (folder,) = folders
        if folder is not None and TABLE_NAME.match(folder):
            return folder
    return None


def split(root):
    """Moves the entries and rewrites the code; returns the keys moved, as (key, from table, to table)"""
    tables = {name: json.loads(path.read_text(encoding="utf-8")) for name, path in catalogs(root).items()}
    sources = {p.relative_to(root): p.read_text(encoding="utf-8") for p in sorted((root / SOURCES).rglob("*.swift"))}
    template = tables[None]
    moves = []
    for table, catalog in list(tables.items()):
        for key in sorted(catalog.get("strings", {})):
            to = home(key, sources)
            if to != table:
                moves.append((key, table, to))
    for key, source, to in moves:
        entry = tables[source]["strings"].pop(key)
        if to not in tables:
            tables[to] = {"sourceLanguage": template["sourceLanguage"], "strings": {}, "version": template["version"]}
        tables[to]["strings"][key] = entry
    for table, catalog in tables.items():
        path = root / DEFAULT if table is None else root / TABLES / f"{table}.xcstrings"
        if table is not None and not catalog["strings"]:
            if path.exists():
                path.unlink()
            continue
        path.parent.mkdir(parents=True, exist_ok=True)
        text = dump(catalog)
        if not path.exists() or path.read_text(encoding="utf-8") != text:
            path.write_text(text, encoding="utf-8")
    add_to_crowdin(root, [t for t, c in tables.items() if t is not None and c["strings"]])
    homes = {key: table for table, catalog in tables.items() for key in catalog.get("strings", {})}
    for folder in CODE:
        for path in sorted((root / folder).rglob("*.swift")):
            text = path.read_text(encoding="utf-8")
            new = text
            for key, table in homes.items():
                new = reference(key).sub(symbol(key, table), new)
            if new != text:
                path.write_text(new, encoding="utf-8")
    return moves


def add_to_crowdin(root, tables):
    """Lists each table in crowdin.yml as Localizable is, so its strings reach the translators"""
    path = root / CROWDIN
    if not path.exists():
        return
    text = path.read_text(encoding="utf-8")
    for table in sorted(tables):
        catalog = f"/{TABLES}/{table}.xcstrings"
        if catalog not in text:
            text = text.rstrip("\n") + (
                f"\n  - source: {catalog}\n    translation: {catalog}\n    skip_untranslated_strings: true\n")
    if text != path.read_text(encoding="utf-8"):
        path.write_text(text, encoding="utf-8")


def main():
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[2]
    for key, source, to in split(root):
        print(f"{key}: {source or 'Localizable'} -> {to or 'Localizable'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
