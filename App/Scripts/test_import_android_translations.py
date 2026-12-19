#!/usr/bin/env python3
"""Tests import-android-translations.py on small checkouts it writes: python3 App/Scripts/test_import_android_translations.py"""

import contextlib
import importlib.util
import io
import json
import os
import shutil
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location(
    "import_android_translations", Path(__file__).with_name("import-android-translations.py"))
script = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(script)


def entry(value):
    return {
        "comment": "Where it shows",
        "extractionState": "manual",
        "localizations": {"en": {"stringUnit": {"state": "translated", "value": value}}},
    }


def strings_xml(strings):
    items = "".join(f'    <string name="{name}">{text}</string>\n' for name, text in strings.items())
    return f'<?xml version="1.0" encoding="utf-8"?>\n<resources>\n{items}</resources>\n'


class ImportTest(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)
        self.ios = self.root / "ios"
        self.android = self.root / "android"
        (self.ios / "App/Resources").mkdir(parents=True)
        (self.ios / "App/Scripts").mkdir(parents=True)
        self.cwd = os.getcwd()
        os.chdir(self.ios)
        # Both of Android's res folders hold English; each test adds to them what it needs
        self.android_strings("values", {})
        self.android_strings("values", {}, source="engine-service")

    def tearDown(self):
        os.chdir(self.cwd)
        self.folder.cleanup()

    def android_strings(self, folder, strings, source="app"):
        path = self.android / source / "src/main/res" / folder / "strings.xml"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(strings_xml(strings), encoding="utf-8")

    def catalog(self, strings=None):
        path = self.ios / "App/Resources/Localizable.xcstrings"
        if strings is not None:
            catalog = {"sourceLanguage": "en", "strings": strings, "version": "1.0"}
            path.write_text(script.dump(catalog), encoding="utf-8")
        return json.loads(path.read_text(encoding="utf-8"))

    def run_script(self, *flags):
        with contextlib.redirect_stdout(io.StringIO()):
            return script.main(["import", str(self.android), *flags])

    def value(self, key, language):
        unit = self.catalog()["strings"][key]["localizations"].get(language)
        return unit and unit["stringUnit"]["value"]

    def test_the_same_english_takes_androids_translation_in_ios_codes(self):
        self.catalog({"settingsTitle": entry("Settings")})
        self.android_strings("values", {"settings_title": "Settings"})
        self.android_strings("values-de-rDE", {"settings_title": "Einstellungen"})
        self.android_strings("values-iw-rIL", {"settings_title": "הגדרות"})
        self.android_strings("values-zh-rTW", {"settings_title": "設定"})
        self.assertEqual(self.run_script(), 0)
        self.assertEqual(self.value("settingsTitle", "de"), "Einstellungen")
        self.assertEqual(self.value("settingsTitle", "he"), "הגדרות")
        self.assertEqual(self.value("settingsTitle", "zh-Hant"), "設定")
        self.assertEqual(self.catalog()["strings"]["settingsTitle"]["localizations"]["de"]["stringUnit"]["state"],
                         "translated")

    def test_other_english_is_left_untranslated(self):
        self.catalog({"settingsTitle": entry("Settings of the game")})
        self.android_strings("values", {"settings_title": "Settings"})
        self.android_strings("values-de-rDE", {"settings_title": "Einstellungen"})
        self.run_script()
        self.assertIsNone(self.value("settingsTitle", "de"))

    def test_a_number_never_takes_the_place_of_a_text(self):
        # Android's %d and iOS's %@ give the same text with the specifiers taken out, but not the same kinds
        # And position by position, where there are several
        self.catalog({"items": entry("%@ items"), "of": entry("%1$@ of %2$lld")})
        self.android_strings("values", {"items": "%d items", "of": "%1$d of %2$s"})
        self.android_strings("values-de-rDE", {"items": "%d Elemente", "of": "%1$d von %2$s"})
        self.run_script()
        self.assertIsNone(self.value("items", "de"))
        self.assertIsNone(self.value("of", "de"))

    def test_a_unicode_escape_is_read_as_its_character(self):
        self.catalog({"wait": entry("Wait\u2026")})
        self.android_strings("values", {"wait": "Wait\\u2026"})
        self.android_strings("values-de-rDE", {"wait": "Warte\\u2026"})
        self.run_script()
        self.assertEqual(self.value("wait", "de"), "Warte\u2026")

    def test_escapes_and_specifiers_are_read_and_written_as_each_side_has_them(self):
        self.catalog({
            "refused": entry("Not answered: %@"),
            "progress": entry("%1$lld of %2$lld"),
            "dont": entry("Don't ask again"),
        })
        self.android_strings("values", {
            "refused": "Not answered: %1$s",
            "progress": "%1$d of %2$d",
            "dont": "Don\\'t ask again",
        })
        self.android_strings("values-de-rDE", {
            "refused": "Nicht beantwortet: %1$s",
            "progress": "%2$d insgesamt, Nr. %1$d",
            "dont": "Nicht mehr fragen",
        })
        self.run_script()
        self.assertEqual(self.value("refused", "de"), "Nicht beantwortet: %@")
        self.assertEqual(self.value("progress", "de"), "%2$lld insgesamt, Nr. %1$lld")
        self.assertEqual(self.value("dont", "de"), "Nicht mehr fragen")

    def test_one_english_translated_apart_under_two_names_is_not_guessed(self):
        self.catalog({"back": entry("Back")})
        self.android_strings("values", {"tour_back": "Back", "nav_back": "Back"})
        self.android_strings("values-de-rDE", {"tour_back": "Zurück", "nav_back": "Rückseite"})
        self.android_strings("values-fr-rFR", {"tour_back": "Retour", "nav_back": "Retour"})
        self.run_script()
        self.assertIsNone(self.value("back", "de"))
        self.assertEqual(self.value("back", "fr"), "Retour")

    def test_a_translation_made_for_ios_is_kept_and_an_imported_one_follows_android(self):
        strings = {"settingsTitle": entry("Settings"), "cancel": entry("Cancel")}
        strings["settingsTitle"]["localizations"]["de"] = {"stringUnit": {"state": "translated", "value": "Optionen"}}
        self.catalog(strings)
        self.android_strings("values", {"settings_title": "Settings", "cancel": "Cancel"})
        self.android_strings("values-de-rDE", {"settings_title": "Einstellungen", "cancel": "Abbrechen"})
        self.run_script()
        self.assertEqual(self.value("settingsTitle", "de"), "Optionen")
        self.assertEqual(self.value("cancel", "de"), "Abbrechen")
        self.android_strings("values-de-rDE", {"settings_title": "Einstellungen", "cancel": "Abbruch"})
        self.run_script()
        self.assertEqual(self.value("cancel", "de"), "Abbruch")

    def test_skip_and_match_say_what_the_english_alone_cannot(self):
        (self.ios / "App/Scripts/android-translations.json").write_text(json.dumps({
            "skip": ["settingsTitle"], "match": {"gameSettings": "settings_title"},
        }))
        self.catalog({"settingsTitle": entry("Settings"), "gameSettings": entry("This game's settings")})
        self.android_strings("values", {"settings_title": "Settings"})
        self.android_strings("values-de-rDE", {"settings_title": "Einstellungen"})
        self.run_script()
        self.assertIsNone(self.value("settingsTitle", "de"))
        self.assertEqual(self.value("gameSettings", "de"), "Einstellungen")

    def test_the_engines_strings_count_too_and_untranslatable_ones_do_not(self):
        self.catalog({"newText": entry("New game text"), "selfTest": entry("Self-test")})
        self.android_strings("values", {"new_text": "New game text"}, source="engine-service")
        self.android_strings("values-de-rDE", {"new_text": "Neuer Spieltext"}, source="engine-service")
        path = self.android / "app/src/main/res/values/strings.xml"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text('<resources><string name="self_test" translatable="false">Self-test</string></resources>')
        self.run_script()
        self.assertEqual(self.value("newText", "de"), "Neuer Spieltext")
        self.assertIsNone(self.value("selfTest", "de"))

    def test_the_count_is_of_what_a_run_adds_or_changes_not_of_what_it_already_holds(self):
        self.catalog({"settingsTitle": entry("Settings"), "undo": entry("Undo")})
        self.android_strings("values", {"settings_title": "Settings", "undo": "Undo"})
        self.android_strings("values-de-rDE", {"settings_title": "Einstellungen"})
        self.run_script()
        self.android_strings("values-de-rDE", {"settings_title": "Einstellungen", "undo": "Rückgängig"})
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            script.main(["import", str(self.android)])
        self.assertTrue(said.getvalue().startswith("1 new translations of 1 strings"), said.getvalue())

    def test_a_folder_with_none_of_androids_english_is_refused_not_taken_as_up_to_date(self):
        self.catalog({"settingsTitle": entry("Settings")})
        shutil.rmtree(self.android)
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(self.run_script("--check"), 2)

    def test_a_folder_missing_one_of_androids_two_res_folders_is_refused_too(self):
        self.catalog({"settingsTitle": entry("Settings")})
        self.android_strings("values", {"settings_title": "Settings"})
        (self.android / "engine-service/src/main/res/values/strings.xml").unlink()
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(self.run_script("--check"), 2)

    def test_check_fails_where_a_run_would_change_the_catalog_and_a_run_leaves_it_whole(self):
        self.catalog({"settingsTitle": entry("Settings"), "other": entry("Other")})
        self.android_strings("values", {"settings_title": "Settings"})
        self.android_strings("values-de-rDE", {"settings_title": "Einstellungen"})
        self.assertEqual(self.run_script("--check"), 1)
        self.run_script()
        before = (self.ios / "App/Resources/Localizable.xcstrings").read_bytes()
        self.assertEqual(self.run_script("--check"), 0)
        self.run_script()
        self.assertEqual((self.ios / "App/Resources/Localizable.xcstrings").read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
