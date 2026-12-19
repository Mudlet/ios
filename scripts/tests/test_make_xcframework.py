#!/usr/bin/env python3
"""make-xcframework.py against made-up merged engines (scripts/merge-engine-lib.py's <out>), run from a copy of the
script in a made-up checkout, so that its Engine/Swift and Engine/Info are the test's own.

usage: python3 scripts/tests/test_make_xcframework.py
"""
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, "make-xcframework.py")
INFO = "MudletEngineInfo.plist"


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb" if isinstance(data, bytes) else "w") as f:
        f.write(data)


def plist(info):
    return plistlib.dumps(info)


class MakeXCFramework(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = os.path.realpath(self.tmp.name)
        self.repo = os.path.join(self.root, "repo")
        self.script = os.path.join(self.repo, "scripts", "make-xcframework.py")
        os.makedirs(os.path.dirname(self.script))
        shutil.copy2(SCRIPT, self.script)
        self.device = self.engine("device", "arm64")
        self.simulator = self.engine("simulator", "x86_64")
        self.info = {"MudletVersion": "5.1.0-dev-6c9a182", "MudletCommit": "6c9a182" + "0" * 33}
        self.repo_info = os.path.join(self.repo, "Engine", "Info", INFO)

    def tearDown(self):
        self.tmp.cleanup()

    def engine(self, name, arch):
        folder = os.path.join(self.root, "out", f"engine-{name}")
        write(os.path.join(folder, "libMudletEngine.a"), "")
        write(os.path.join(folder, "Headers", "MudletBridge.h"), "#pragma once\n")
        write(os.path.join(folder, "link.json"),
              json.dumps({"arch": arch, "frameworks": ["Foundation"], "libraries": ["z"], "embedded_frameworks": []}))
        return folder

    def infos(self, device, simulator):
        for folder, info in ((self.device, device), (self.simulator, simulator)):
            if info is not None:
                write(os.path.join(folder, INFO), plist(info))

    def make(self, out):
        return subprocess.run([sys.executable, self.script, self.device, self.simulator, out], capture_output=True,
                              text=True)

    def read(self, path):
        with open(path, "rb") as f:
            return plistlib.load(f)

    def test_the_info_goes_beside_the_xcframework_and_replaces_engine_infos_for_the_checkouts_engine(self):
        write(self.repo_info, plist({"MudletVersion": "5.0.0", "MudletCommit": "an older engine's"}))
        self.infos(self.info, self.info)
        out = os.path.join(self.repo, "Engine", "Swift", "MudletEngineCore.xcframework")
        result = self.make(out)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.read(os.path.join(self.repo, "Engine", "Swift", INFO)), self.info)
        self.assertEqual(self.read(self.repo_info), self.info)

    def test_an_xcframework_made_elsewhere_leaves_engine_info_alone(self):
        older = {"MudletVersion": "5.0.0", "MudletCommit": "the checkout's engine's"}
        write(self.repo_info, plist(older))
        self.infos(self.info, self.info)
        out = os.path.join(self.root, "elsewhere", "MudletEngineCore.xcframework")
        result = self.make(out)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.read(os.path.join(self.root, "elsewhere", INFO)), self.info)
        self.assertEqual(self.read(self.repo_info), older)

    def test_platforms_built_from_different_mudlets_are_refused_and_nothing_is_written(self):
        self.infos(self.info, dict(self.info, MudletCommit="another"))
        swift = os.path.join(self.repo, "Engine", "Swift")
        result = self.make(os.path.join(swift, "MudletEngineCore.xcframework"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("different Mudlets", result.stderr)
        self.assertFalse(os.path.exists(os.path.join(swift, INFO)))
        self.assertFalse(os.path.exists(self.repo_info))

    def test_a_platform_without_the_info_is_refused_with_what_to_do(self):
        self.infos(self.info, None)
        result = self.make(os.path.join(self.repo, "Engine", "Swift", "MudletEngineCore.xcframework"))
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("Traceback", result.stderr)
        self.assertIn(os.path.join(self.simulator, INFO), result.stderr)
        self.assertIn("merge-engine-lib.py", result.stderr)
        self.assertFalse(os.path.exists(self.repo_info))

    def ffmpeg(self, symbols):
        """libavutil.xcframework as Qt for iOS ships it, beside the device's engine, each slice naming a dSYMs folder
        that holds symbols when symbols is given and nothing otherwise"""
        xcframework = os.path.join(self.device, "libavutil.xcframework")
        libraries = []
        for identifier, arch, variant in (("ios-arm64", "arm64", None), ("ios-x86_64-simulator", "x86_64", "simulator")):
            slice_folder = os.path.join(xcframework, identifier)
            write(os.path.join(slice_folder, "libavutil.framework", "libavutil"), "")
            os.makedirs(os.path.join(slice_folder, "dSYMs"))
            if symbols:
                write(os.path.join(slice_folder, "dSYMs", "libavutil.framework.dSYM", symbols), "")
            entry = {"BinaryPath": "libavutil.framework/libavutil", "DebugSymbolsPath": "dSYMs",
                     "LibraryIdentifier": identifier, "LibraryPath": "libavutil.framework",
                     "SupportedArchitectures": [arch], "SupportedPlatform": "ios"}
            if variant:
                entry["SupportedPlatformVariant"] = variant
            libraries.append(entry)
        write(os.path.join(xcframework, "Info.plist"),
              plist({"AvailableLibraries": libraries, "CFBundlePackageType": "XFWK", "XCFrameworkFormatVersion": "1.0"}))
        for folder in (self.device, self.simulator):
            link = os.path.join(folder, "link.json")
            with open(link) as f:
                need = json.load(f)
            need["embedded_frameworks"] = ["libavutil"]
            write(link, json.dumps(need))
        self.infos(self.info, self.info)
        return xcframework

    def copied(self):
        out = os.path.join(self.root, "elsewhere", "MudletEngineCore.xcframework")
        result = self.make(out)
        return result, os.path.join(self.root, "elsewhere", "libavutil.xcframework")

    def test_debug_symbols_a_framework_names_but_has_none_of_are_left_out(self):
        self.ffmpeg(symbols=None)
        result, copy = self.copied()
        self.assertEqual(result.returncode, 0, result.stderr)
        for entry in self.read(os.path.join(copy, "Info.plist"))["AvailableLibraries"]:
            self.assertNotIn("DebugSymbolsPath", entry)
            self.assertFalse(os.path.exists(os.path.join(copy, entry["LibraryIdentifier"], "dSYMs")))
            binary = os.path.join(copy, entry["LibraryIdentifier"], entry["BinaryPath"])
            self.assertTrue(os.access(binary, os.X_OK), binary)

    def test_debug_symbols_a_framework_has_are_kept(self):
        self.ffmpeg(symbols="Contents/Info.plist")
        result, copy = self.copied()
        self.assertEqual(result.returncode, 0, result.stderr)
        for entry in self.read(os.path.join(copy, "Info.plist"))["AvailableLibraries"]:
            self.assertEqual(entry["DebugSymbolsPath"], "dSYMs")

    def test_a_framework_without_its_library_is_refused(self):
        xcframework = self.ffmpeg(symbols=None)
        os.remove(os.path.join(xcframework, "ios-x86_64-simulator", "libavutil.framework", "libavutil"))
        result, _ = self.copied()
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("Traceback", result.stderr)
        self.assertIn("libavutil.framework/libavutil", result.stderr)


if __name__ == "__main__":
    unittest.main()
