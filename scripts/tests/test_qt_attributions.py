#!/usr/bin/env python3
"""qt-attributions.py on a small module of Qt made here: what each attribution becomes, and which text it is given.

usage: python3 scripts/tests/test_qt_attributions.py
"""
import contextlib
import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, "qt-attributions.py")
spec = importlib.util.spec_from_file_location("qt_attributions", SCRIPT)
qt = importlib.util.module_from_spec(spec)
spec.loader.exec_module(qt)

BSD = "Copyright (c) <year> <owner>\n\nRedistribution is permitted.\n1. Keep this notice.\n"
GPL = "GNU GENERAL PUBLIC LICENSE\n" + "Everyone may copy it.\n" * 20 + "Copyright (C) <year> <name of author>\n"


class QtAttributions(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.module = os.path.join(self.tmp.name, "qtbase")
        qt.LICENCES = os.path.join(self.tmp.name, "Licences")
        qt.TEXTS = os.path.join(qt.LICENCES, "texts")
        os.makedirs(qt.TEXTS)
        self.write("LICENSES/BSD-2-Clause.txt", BSD)
        self.write("LICENSES/GPL-2.0-only.txt", GPL)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, path, text):
        path = os.path.join(self.module, path)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)

    def attribute(self, **fields):
        entry = {"Id": "thing", "Name": "Thing", "LicenseId": "BSD-2-Clause", "Copyright": "Copyright 2020 A", **fields}
        self.write("src/thing/qt_attribution.json", json.dumps(entry))

    def generated(self):
        argv, sys.argv = sys.argv, ["qt-attributions.py", "6.12.0", self.module]
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                qt.main()
        finally:
            sys.argv = argv
        with open(os.path.join(qt.LICENCES, "qt-third-party.json"), encoding="utf-8") as f:
            component, = json.load(f)["components"]
        return component, {name: qt.read(qt.TEXTS, name) for name in os.listdir(qt.TEXTS)}

    def test_a_licence_file_of_the_shared_wording_takes_the_shared_text_without_its_template_line(self):
        self.write("src/thing/LICENSE", "Copyright 2020 A\n\nRedistribution is\npermitted.\n\n* Keep this notice.\n")
        self.attribute(LicenseFile="LICENSE")
        component, texts = self.generated()
        self.assertNotIn("ownText", component)
        self.assertEqual(texts, {"BSD-2-Clause.txt": "Redistribution is permitted.\n1. Keep this notice.\n"})

    def test_a_licence_file_of_its_own_wording_is_the_text(self):
        self.write("src/thing/LICENSE", "Redistribution is permitted on Sundays.\n")
        self.attribute(LicenseFile="LICENSE")
        component, texts = self.generated()
        self.assertTrue(component["ownText"])
        self.assertEqual(texts, {"qt-qtbase-thing.txt": "Redistribution is permitted on Sundays.\n"})

    def test_the_gpl_keeps_its_appendix(self):
        self.attribute(LicenseId="GPL-2.0-only")
        self.assertEqual(self.generated()[1], {"GPL-2.0-only.txt": GPL})

    def test_the_source_is_of_the_version_the_binary_holds(self):
        self.attribute(Id="ffmpeg", Version="9.0.1", DownloadLocation="https://ffmpeg.org/ffmpeg-$<VERSION>.tar.gz")
        component, _ = self.generated()
        self.assertEqual(component["version"], "7.1.3")
        self.assertEqual(component["source"], "https://ffmpeg.org/ffmpeg-7.1.3.tar.gz")

    def test_the_notice_is_read_from_its_file_and_none_fails(self):
        self.write("src/thing/COPYRIGHT.txt", "Copyright 1991 B\n")
        self.attribute(Copyright="", CopyrightFile="COPYRIGHT.txt")
        self.assertEqual(self.generated()[0]["copyright"], "Copyright 1991 B")
        self.attribute(Copyright="")
        with self.assertRaisesRegex(SystemExit, "thing has no copyright notice"):
            self.generated()


if __name__ == "__main__":
    unittest.main()
