#!/usr/bin/env python3
"""check-licences.py on the repository's own lists, whole and each broken in one way.

usage: python3 scripts/tests/test_check_licences.py
"""
import contextlib
import importlib.util
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, "check-licences.py")
spec = importlib.util.spec_from_file_location("check_licences", SCRIPT)
check = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check)
REPOSITORYS = check.LICENCES


class CheckLicences(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        check.LICENCES = os.path.join(self.tmp.name, "Licences")
        shutil.copytree(REPOSITORYS, check.LICENCES)

    def tearDown(self):
        check.LICENCES = REPOSITORYS
        self.tmp.cleanup()

    def edit(self, name, change):
        path = os.path.join(check.LICENCES, name)
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        change({c["id"]: c for c in data["components"]}, data)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f)

    def errors(self, *args):
        check.errors.clear()
        argv, sys.argv = sys.argv, ["check-licences.py", *args]
        said = io.StringIO()
        try:
            with contextlib.redirect_stderr(said), contextlib.redirect_stdout(io.StringIO()):
                check.main()
        except SystemExit as end:
            self.assertEqual(end.code, 1)
        finally:
            sys.argv = argv
        return said.getvalue()

    def test_the_repositorys_lists_pass(self):
        self.assertEqual(self.errors(), "")

    def test_a_library_without_a_component_fails(self):
        self.edit("notices.json", lambda by_id, data: data["components"].remove(by_id["hunspell"]))
        self.assertIn("hunspell, which has no component", self.errors())

    def test_a_version_the_build_does_not_pin_fails(self):
        self.edit("notices.json", lambda by_id, _: by_id["sqlite"].update(version="3.0.0"))
        self.assertIn("the licences list sqlite 3.0.0", self.errors())

    def test_a_licence_without_its_text_and_a_text_without_its_licence_fail(self):
        texts = os.path.join(check.LICENCES, "texts")
        os.rename(os.path.join(texts, "BSL-1.0.txt"), os.path.join(texts, "Beerware.txt"))
        said = self.errors()
        self.assertIn("boost names licences with no texts/<id>.txt: ['BSL-1.0']", said)
        self.assertIn("texts/Beerware.txt is no component's licence", said)

    def test_a_component_without_its_copyright_or_with_another_versions_source_fails(self):
        def change(by_id, _):
            by_id["qt-qtbase-libjpeg"].update(copyright="")
            by_id["qt-qtmultimedia-ffmpeg"].update(source="https://ffmpeg.org/releases/ffmpeg-8.0.tar.gz")

        self.edit("qt-third-party.json", change)
        said = self.errors()
        self.assertIn("qt-qtbase-libjpeg has no copyright", said)
        self.assertIn("qt-qtmultimedia-ffmpeg is 7.1.3, whose source is given as", said)

    def test_a_template_with_no_holders_name_fails(self):
        with open(os.path.join(check.LICENCES, "texts", "HPND.txt"), "a", encoding="utf-8") as f:
            f.write("the name of <copyright holder> not be used in advertising\n")
        self.assertIn("texts/HPND.txt is a template", self.errors())

    def test_a_library_new_to_mudlets_source_and_a_pin_that_moved_fail(self):
        source = os.path.join(self.tmp.name, "mudlet")
        for directory in [*check.MUDLET_3RDPARTY.keys() - {"qtkeychain"}, "newcomer"]:
            os.makedirs(os.path.join(source, "3rdparty", directory))
            open(os.path.join(source, "3rdparty", directory, "README"), "w").close()
        self.edit("notices.json", lambda by_id, data: data["components"].remove(by_id["kdtoolbox"]))
        for path in ("cmake/BundledLuaModules.cmake", "src/mudlet_fonts_common.qrc"):
            os.makedirs(os.path.dirname(os.path.join(source, path)), exist_ok=True)
            open(os.path.join(source, path), "w").close()
        os.makedirs(os.path.join(source, "src", "mudlet-lua", "lua", "3rdparty"))
        with open(os.path.join(source, "src", "mudlet-lua", "lua", "Tables.lua"), "w") as f:
            f.write("-- Copyright (c) 2017 Another\n")
        os.makedirs(os.path.join(source, "src", "3d-models", "shield"))
        os.makedirs(os.path.join(source, "src", "packages", "box"))
        with zipfile.ZipFile(os.path.join(source, "src", "packages", "box", "box.mpackage"), "w") as z:
            z.writestr("box.xml", "Copyright (c) 2015 Enrique García Cota\nCopyright (c) 2016 Somebody\n")
        with open(os.path.join(source, "cmake", "BundledLuaModules.cmake"), "w") as f:
            f.write("mudlet_bundled_lua_module(lpeg\n  GIT_REPOSITORY https://github.com/roberto-ieru/LPeg.git\n"
                    f"  GIT_TAG {'0' * 40} # v1.2.0\n  SOURCES lpcap.c)\n")
        qtkeychain = ["update-index", "--add", "--cacheinfo", f"160000,{'1' * 40},3rdparty/qtkeychain"]
        for args in (["init", "-q"], ["add", "3rdparty"], qtkeychain, ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "t"]):
            subprocess.run(["git", "-C", source, *args], check=True)
        said = self.errors("--mudlet-source", source)
        self.assertIn("the licences list lpeg 1.1.0", said)
        self.assertIn(f"Mudlet builds lpeg from commit {'0' * 40}", said)
        self.assertIn(f"Mudlet builds qtkeychain from commit {'1' * 40}", said)
        self.assertIn("3rdparty/newcomer is new", said)
        self.assertNotIn("any more", said)
        self.assertIn("src/3d-models/shield has no component", said)
        self.assertIn("says 'Copyright (c) 2016 Somebody'", said)
        self.assertIn("Tables.lua holds code that says 'Copyright (c) 2017 Another'", said)
        self.assertNotIn("2015 Enrique", said)
        self.assertIn("Mudlet builds 3rdparty/kdtoolbox into libmudlet", said)

    def test_an_engine_of_another_version_fails(self):
        engine = os.path.join(self.tmp.name, "engine")
        library = os.path.join(engine, "MudletEngineCore.xcframework", "ios-arm64")
        codec = os.path.join(engine, "libavcodec.xcframework", "ios-arm64", "libavcodec.framework")
        os.makedirs(library)
        os.makedirs(codec)

        def write(harfbuzz, ffmpeg):
            with open(os.path.join(library, "libMudletEngine.a"), "wb") as f:
                f.write(b"\0Qt 6.12.0 (arm64)\0\0libpng version 1.6.58\0\0" b"10.47 2025-10-21\0\0" + harfbuzz + b"\0")
            with open(os.path.join(codec, "libavcodec"), "wb") as f:
                f.write(b"\0FFmpeg version " + ffmpeg + b"\0")

        write(b"14.2.0", b"7.1.3")
        self.assertEqual(self.errors("--engine", engine), "")
        write(b"14.5.0", b"9.0.1")
        said = self.errors("--engine", engine)
        self.assertIn("qt-qtbase-harfbuzz-ng 14.2.0", said)
        self.assertIn("libavcodec says ['9.0.1']", said)


if __name__ == "__main__":
    unittest.main()
