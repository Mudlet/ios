#!/usr/bin/env python3
"""Tests check-strings.py on small repositories it writes: python3 App/Scripts/test_check_strings.py"""

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location("check_strings", Path(__file__).with_name("check-strings.py"))
check_strings = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check_strings)
split_strings = check_strings.split_strings


def entry(value="Profiles", comment="The title", state="manual"):
    return {
        "comment": comment,
        "extractionState": state,
        "localizations": {"en": {"stringUnit": {"state": "translated", "value": value}}},
    }


def write_repository(root, strings, tables, sources, crowdin=None):
    (root / "App/Resources/Strings").mkdir(parents=True)
    (root / "App/Sources").mkdir(parents=True)
    paths = ["App/Resources/Localizable.xcstrings"]
    (root / paths[0]).write_text(json.dumps({"sourceLanguage": "en", "strings": strings, "version": "1.0"}))
    for name, table in tables.items():
        paths.append(f"App/Resources/Strings/{name}.xcstrings")
        (root / paths[-1]).write_text(json.dumps({"sourceLanguage": "en", "strings": table, "version": "1.0"}))
    for path, text in sources.items():
        (root / path).parent.mkdir(parents=True, exist_ok=True)
        (root / path).write_text(text)
    listed = "".join(f"  - source: /{path}\n" for path in paths) if crowdin is None else crowdin
    (root / "crowdin.yml").write_text("files:\n" + listed)


class CheckStringsTest(unittest.TestCase):
    def run_check(self, strings, swift, tables=None, sources=None, crowdin=None):
        """strings in Localizable, and each of tables' in its own; swift in App/Sources/View.swift, or sources by
        path; crowdin.yml naming every catalog unless crowdin says what it holds"""
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            write_repository(root, strings, tables or {}, sources or {"App/Sources/View.swift": swift}, crowdin)
            return check_strings.check(root)

    def test_a_used_manual_string_with_comment_and_value_passes(self):
        self.assertEqual(self.run_check({"profilesTitle": entry()}, "Text(.profilesTitle)\n"), [])

    def test_an_extracted_string_has_no_symbol(self):
        problems = self.run_check({"profilesTitle": entry(state="extracted_with_value")}, "Text(.profilesTitle)\n")
        self.assertEqual(len(problems), 1)
        self.assertIn("extractionState", problems[0])

    def test_a_string_without_a_comment_or_value_is_reported(self):
        problems = self.run_check({"profilesTitle": entry(value="", comment="")}, "Text(.profilesTitle)\n")
        self.assertEqual(len(problems), 2)

    def test_a_key_that_is_not_lower_camel_case_is_reported(self):
        problems = self.run_check({"profiles.title": entry()}, "Text(.profiles.title)\n")
        self.assertEqual(len(problems), 1)
        self.assertIn("lowerCamelCase", problems[0])

    def test_an_unused_key_is_reported(self):
        problems = self.run_check({"profilesTitle": entry()}, "Text(.profilesTitleLong)\n")
        self.assertEqual(
            problems, ["App/Resources/Localizable.xcstrings: profilesTitle: not used by the code as .profilesTitle"])

    def test_literals_are_reported_but_verbatim_text_and_comments_are_not(self):
        swift = (
            'Text("Profiles")\n'
            'Button("Connect") {}\n'
            '.navigationTitle("Games")\n'
            'String(localized: "Hello")\n'
            'Text(verbatim: profile.name)\n'
            '// Text("in a comment")\n'
        )
        problems = self.run_check({}, swift)
        self.assertEqual([p.split(":")[1] for p in problems], ["1", "2", "3", "4"])

    def test_a_tables_key_is_used_under_its_name_by_its_own_part_of_the_app(self):
        sources = {"App/Sources/Map/MapView.swift": "Text(.Map.mapTitle)\n"}
        self.assertEqual(self.run_check({}, "", tables={"Map": {"mapTitle": entry()}}, sources=sources), [])
        problems = self.run_check(
            {}, "", tables={"Map": {"mapTitle": entry()}}, sources={"App/Sources/Map/MapView.swift": "Text(.mapTitle)\n"})
        self.assertEqual(problems, ["App/Resources/Strings/Map.xcstrings: mapTitle: not used by the code as .Map.mapTitle"])

    def test_a_key_two_parts_of_the_app_use_belongs_in_localizable(self):
        sources = {
            "App/Sources/Map/MapView.swift": "Text(.Map.close)\n",
            "App/Sources/Game/GameView.swift": "Text(.Map.close)\n",
        }
        problems = self.run_check({}, "", tables={"Map": {"close": entry()}}, sources=sources)
        self.assertEqual(len(problems), 1)
        self.assertIn("split-strings.py", problems[0])

    def test_a_key_in_two_tables_is_reported(self):
        sources = {"App/Sources/Map/MapView.swift": "Text(.Map.mapTitle)\n"}
        problems = self.run_check({"mapTitle": entry()}, "", tables={"Map": {"mapTitle": entry()}}, sources=sources)
        self.assertTrue(any("also in" in p for p in problems), problems)

    def test_a_table_crowdin_does_not_list_is_reported(self):
        sources = {"App/Sources/Map/MapView.swift": "Text(.Map.mapTitle)\n"}
        crowdin = "  - source: /App/Resources/Localizable.xcstrings\n"
        problems = self.run_check({}, "", tables={"Map": {"mapTitle": entry()}}, sources=sources, crowdin=crowdin)
        self.assertEqual(problems, ["App/Resources/Strings/Map.xcstrings: not in crowdin.yml, so Crowdin's translators never see it"])


class SplitStringsTest(unittest.TestCase):
    def test_moves_each_key_to_its_parts_table_rewrites_the_code_and_then_changes_nothing(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            german = entry()
            german["localizations"]["de"] = {"stringUnit": {"state": "translated", "value": "Profile"}}
            sources = {
                "App/Sources/Map/MapView.swift": "Text(.mapTitle) Text(.mapTitleHint) x.mapTitle Text(.cancel)\n",
                "App/Sources/Game/GameView.swift": "Text(.cancel) Text(.Map.gameTitle)\n",
                "App/Tests/MapTests.swift": "String(localized: .mapTitle)\n",
            }
            strings = {"mapTitle": german, "mapTitleHint": entry(), "cancel": entry()}
            write_repository(root, strings, {"Map": {"gameTitle": entry()}}, sources)
            moves = split_strings.split(root)
            self.assertEqual(
                sorted(moves),
                [("gameTitle", "Map", "Game"), ("mapTitle", None, "Map"), ("mapTitleHint", None, "Map")])
            read = lambda path: (root / path).read_text()  # noqa: E731
            self.assertEqual(
                read("App/Sources/Map/MapView.swift"),
                "Text(.Map.mapTitle) Text(.Map.mapTitleHint) x.mapTitle Text(.cancel)\n")
            self.assertEqual(read("App/Sources/Game/GameView.swift"), "Text(.cancel) Text(.Game.gameTitle)\n")
            self.assertEqual(read("App/Tests/MapTests.swift"), "String(localized: .Map.mapTitle)\n")
            table = json.loads(read("App/Resources/Strings/Map.xcstrings"))
            self.assertEqual(table["strings"]["mapTitle"], german, "its translations go with it")
            self.assertEqual(list(json.loads(read("App/Resources/Localizable.xcstrings"))["strings"]), ["cancel"])
            before = {p: p.read_text() for p in root.rglob("*") if p.is_file()}
            self.assertEqual(split_strings.split(root), [])
            self.assertEqual({p: p.read_text() for p in root.rglob("*") if p.is_file()}, before)


if __name__ == "__main__":
    unittest.main()
