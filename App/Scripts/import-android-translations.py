#!/usr/bin/env python3
"""Fills the app's string catalog with Android's translations of the same English.

Usage: App/Scripts/import-android-translations.py <Mudlet/android checkout> [--check]

Mudlet for Android translates its strings on Crowdin (its docs/translations.md) and keeps them in
app/src/main/res/values-<code>/strings.xml and engine-service/src/main/res/values-<code>/strings.xml. Where a string of
App/Resources/Localizable.xcstrings has the same English as one of Android's, word for word once each side's escapes
and format specifiers are read, each specifier a number or a text alike on both sides, this writes Android's translation into the catalog for that language. It never guesses:
an iOS string with no Android twin stays untranslated, and so does one whose English Android has under several names
translated differently, as the same words then mean different things there. App/Scripts/android-translations.json says
which iOS strings to leave out though their English matches (`skip`), or which Android string one means where its
English differs only in form (`match`), and the commit of Mudlet/android the catalog is up to date with (`android`),
which CI's lint checks out to run this with --check; this does not read it.

A language already in the catalog for a string is left as it is, so a translation made for iOS is never overwritten,
unless it is what this wrote before: App/Scripts/android-translations-imported.json keeps that, by key and language, so
that Android's changed translation replaces it. With --check it changes nothing and exits 1 if it would change either
file. A checkout missing either res folder's English is refused (exit 2).

The catalog is written as Xcode writes it, so a run with nothing to add leaves the file byte for byte as it was.
"""

import json
import re
import sys
import xml.etree.ElementTree as ElementTree
from pathlib import Path

CATALOG = Path("App/Resources/Localizable.xcstrings")
CONFIG = Path("App/Scripts/android-translations.json")
IMPORTED_FILE = Path("App/Scripts/android-translations-imported.json")
SOURCES = [Path("app/src/main/res"), Path("engine-service/src/main/res")]

# Android's resource folders, as Crowdin exports Mudlet's languages, and the iOS localization each fills. Language
# alone where Android has one region of it, as iOS matches a language's other regions to it; Arabic's two folders hold
# the same text. Agreed with AppLanguages' list.
LANGUAGES = {
    "ar-rEG": "ar",
    "ar-rSA": "ar",
    "cs-rCZ": "cs",
    "de-rDE": "de",
    "el-rGR": "el",
    "es-rES": "es",
    "fi-rFI": "fi",
    "fr-rFR": "fr",
    "it-rIT": "it",
    "iw-rIL": "he",
    "ko-rKR": "ko",
    "nl-rNL": "nl",
    "pl-rPL": "pl",
    "pt-rBR": "pt-BR",
    "pt-rPT": "pt-PT",
    "ru-rRU": "ru",
    "sv-rSE": "sv",
    "tr-rTR": "tr",
    "zh-rCN": "zh-Hans",
    "zh-rTW": "zh-Hant",
}

ANDROID_SPECIFIER = re.compile(r"%(?:(\d+)\$)?([sd])")
IOS_SPECIFIER = re.compile(r"%(?:(\d+)\$)?(@|lld|d)")


def android_text(element):
    """A <string>'s text as Android shows it: its escapes read, \\uXXXX among them, and its markup's tags left out."""
    text = "".join(element.itertext())
    if len(text) >= 2 and text[0] == '"' and text[-1] == '"':
        text = text[1:-1]
    def unescape(match):
        escaped = match.group(1)
        if len(escaped) == 5:
            return chr(int(escaped[1:], 16))
        return {"n": "\n", "t": "\t"}.get(escaped, escaped)

    return re.sub(r"\\(u[0-9a-fA-F]{4}|.)", unescape, text)


def read_strings(path):
    """The translatable <string>s of one strings.xml, by name; plurals and arrays are left out."""
    if not path.exists():
        return {}
    strings = {}
    for element in ElementTree.parse(path).getroot():
        if element.tag == "string" and element.get("translatable") != "false":
            strings[element.get("name")] = android_text(element)
    return strings


def shape(text, specifier):
    """text with each format specifier as a numbered placeholder, and the kinds in order: the form two languages'
    strings are compared in"""
    kinds = []

    def placeholder(match):
        position = int(match.group(1)) if match.group(1) else len(kinds) + 1
        kind = "s" if match.group(2) in ("s", "@") else "d"
        kinds.append((position, kind))
        return "{%d}" % position

    return specifier.sub(placeholder, text), kinds


def to_ios(translation, english_ios):
    """Android's translation with iOS's specifiers: %N$@ and %N$lld where the iOS English has several, so that a
    translation may put them in its own order, and %@ or %lld where it has one"""
    _, kinds = shape(english_ios, IOS_SPECIFIER)
    numbered = len(kinds) > 1
    count = 0

    def replace(match):
        nonlocal count
        count += 1
        position = int(match.group(1)) if match.group(1) else count
        kind = "@" if match.group(2) == "s" else "lld"
        return f"%{position}${kind}" if numbered else f"%{kind}"

    return ANDROID_SPECIFIER.sub(replace, translation)


def load_android(root):
    english = {}
    translations = {}
    for source in SOURCES:
        english.update(read_strings(root / source / "values" / "strings.xml"))
        for folder, language in LANGUAGES.items():
            for name, text in read_strings(root / source / f"values-{folder}" / "strings.xml").items():
                translations.setdefault(language, {}).setdefault(name, set()).add(text)
    return english, translations


def plan(catalog, english, translations, config, imported):
    """{(key, language): value} for each translation to write"""
    # The kinds as well as the text: Android's %d and iOS's %@ leave the same text, and a number is no text
    def key_of(text, specifier):
        placeholders, kinds = shape(text, specifier)
        return placeholders, tuple(sorted(kinds))

    by_shape = {}
    for name, text in english.items():
        by_shape.setdefault(key_of(text, ANDROID_SPECIFIER), []).append(name)
    writes = {}
    for key, entry in catalog["strings"].items():
        if key in config.get("skip", []):
            continue
        unit = entry.get("localizations", {}).get("en", {}).get("stringUnit")
        if not unit:
            continue
        ios_english = unit["value"]
        names = [config["match"][key]] if key in config.get("match", {}) else by_shape.get(
            key_of(ios_english, IOS_SPECIFIER), [])
        if not names:
            continue
        for language, strings in translations.items():
            texts = set().union(*(strings.get(name, set()) for name in names))
            # One English under several names translated apart means several meanings; and Arabic's two folders
            # must agree
            if len(texts) != 1:
                continue
            existing = entry.get("localizations", {}).get(language, {}).get("stringUnit", {}).get("value")
            if existing is not None and existing != imported.get(key, {}).get(language):
                continue
            writes[(key, language)] = to_ios(texts.pop(), ios_english)
    return writes


def apply(catalog, writes, imported):
    """Writes each translation into catalog, and keeps in imported what was written, of the strings still in it"""
    for (key, language), value in sorted(writes.items()):
        localizations = catalog["strings"][key].setdefault("localizations", {})
        localizations[language] = {"stringUnit": {"state": "translated", "value": value}}
        imported.setdefault(key, {})[language] = value
    for key in list(imported):
        if key not in catalog["strings"]:
            del imported[key]


def dump(catalog):
    return json.dumps(catalog, indent=2, sort_keys=True, ensure_ascii=False, separators=(",", " : ")) + "\n"


def main(argv):
    args = [a for a in argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        print(__doc__.strip().splitlines()[2], file=sys.stderr)
        return 2
    android = Path(args[0])
    # A wrong path, or a res folder Android moved, would otherwise pass --check with its strings unread
    missing = [str(source / "values" / "strings.xml") for source in SOURCES
               if not (android / source / "values" / "strings.xml").is_file()]
    if missing:
        print(f"{android}: no {' or '.join(missing)}", file=sys.stderr)
        return 2
    catalog_text = CATALOG.read_text(encoding="utf-8")
    catalog = json.loads(catalog_text)
    config = json.loads(CONFIG.read_text(encoding="utf-8")) if CONFIG.exists() else {}
    imported_text = IMPORTED_FILE.read_text(encoding="utf-8") if IMPORTED_FILE.exists() else "{}\n"
    imported = json.loads(imported_text)
    english, translations = load_android(android)
    writes = plan(catalog, english, translations, config, imported)
    # plan() also returns what an earlier run wrote, unchanged; count only what this run adds or changes
    new = {(key, language) for (key, language), value in writes.items()
           if catalog["strings"][key].get("localizations", {}).get(language, {}).get("stringUnit", {}).get("value")
           != value}
    apply(catalog, writes, imported)
    new_text = dump(catalog)
    new_imported = json.dumps(imported, indent=2, sort_keys=True, ensure_ascii=False) + "\n"
    if "--check" in argv:
        if new_text != catalog_text or new_imported != imported_text:
            print(f"{CATALOG}: out of date with Android's translations; run {argv[0]} {android}")
            return 1
        return 0
    if new_text != catalog_text:
        CATALOG.write_text(new_text, encoding="utf-8")
    if new_imported != imported_text:
        IMPORTED_FILE.write_text(new_imported, encoding="utf-8")
    keys = len({key for key, _ in new})
    print(f"{len(new)} new translations of {keys} strings from {android} ({len(writes)} in all)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
