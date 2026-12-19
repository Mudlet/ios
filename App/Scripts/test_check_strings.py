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


def entry(value="Profiles", comment="The title", state="manual"):
    return {
        "comment": comment,
        "extractionState": state,
        "localizations": {"en": {"stringUnit": {"state": "translated", "value": value}}},
    }


class CheckStringsTest(unittest.TestCase):
    def run_check(self, strings, swift):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "App/Resources").mkdir(parents=True)
            (root / "App/Sources").mkdir(parents=True)
            catalog = {"sourceLanguage": "en", "strings": strings, "version": "1.0"}
            (root / "App/Resources/Localizable.xcstrings").write_text(json.dumps(catalog))
            (root / "App/Sources/View.swift").write_text(swift)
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
        self.assertEqual(problems, ["App/Resources/Localizable.xcstrings: profilesTitle: not used by the code"])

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


    def test_a_literal_on_the_next_line_and_more_views_are_reported(self):
        swift = (
            '.accessibilityValue(\n'
            '    Text(\n'
            '        "Saturation"))\n'
            'NavigationLink("Settings") {}\n'
            '.accessibilityAction(named: "Delete") {}\n'
            'Image(systemName: "bell.badge")\n'
        )
        problems = self.run_check({}, swift)
        self.assertEqual([p.split(":")[1] for p in problems], ["2", "4", "5"])


if __name__ == "__main__":
    unittest.main()
