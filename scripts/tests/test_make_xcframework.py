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

    def xcframework(self, folder, slices, symbols):
        """libavutil.xcframework as Qt for iOS ships it, of the slices given, in a build's folder, each slice naming a
        dSYMs folder that holds symbols when symbols is given and nothing otherwise"""
        xcframework = os.path.join(folder, "libavutil.xcframework")
        libraries = []
        for identifier, arch, variant in slices:
            slice_folder = os.path.join(xcframework, identifier)
            write(os.path.join(slice_folder, "libavutil.framework", "libavutil"), arch)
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
        link = os.path.join(folder, "link.json")
        with open(link) as f:
            need = json.load(f)
        need["embedded_frameworks"] = ["libavutil"]
        write(link, json.dumps(need))
        return xcframework

    def ffmpeg(self, symbols):
        """Qt for iOS's libavutil.xcframework in the device's and the simulator's builds, as merge-engine-lib.py copies
        it into each; the device's"""
        qt = (("ios-arm64", "arm64", None), ("ios-x86_64-simulator", "x86_64", "simulator"))
        xcframework = self.xcframework(self.device, qt, symbols)
        self.xcframework(self.simulator, qt, symbols)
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
        self.ffmpeg(symbols=None)
        os.remove(os.path.join(self.simulator, "libavutil.xcframework", "ios-x86_64-simulator", "libavutil.framework",
                               "libavutil"))
        result, _ = self.copied()
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("Traceback", result.stderr)
        self.assertIn("libavutil.framework/libavutil", result.stderr)

    def test_a_build_without_the_framework_slice_its_link_took_is_refused(self):
        self.ffmpeg(symbols=None)
        shutil.rmtree(os.path.join(self.simulator, "libavutil.xcframework"))
        self.xcframework(self.simulator, (("ios-arm64", "arm64", None),), symbols=None)
        result, _ = self.copied()
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("Traceback", result.stderr)
        self.assertIn("has no slice ios-x86_64-simulator", result.stderr)

    def test_builds_that_link_different_libraries_are_refused(self):
        self.infos(self.info, self.info)
        link = os.path.join(self.simulator, "link.json")
        with open(link) as f:
            need = json.load(f)
        need["libraries"].append("resolv")
        write(link, json.dumps(need))
        result, _ = self.copied()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("link different libraries", result.stderr)


class UniversalSimulator(MakeXCFramework):
    """Two simulator builds, x86_64 with Qt for iOS's FFmpeg and arm64 with FFmpeg built from source, made one slice by
    a lipo that writes what it was given"""

    def setUp(self):
        super().setUp()
        self.arm64 = self.engine("simulator-arm64", "arm64")
        self.lipo_log = os.path.join(self.root, "lipo.log")
        bin_folder = os.path.join(self.root, "bin")
        write(os.path.join(bin_folder, "lipo"), f"""#!/bin/sh
echo "$@" >> {self.lipo_log}
while [ "$1" != -output ]; do shift; done
echo universal > "$2"
""")
        os.chmod(os.path.join(bin_folder, "lipo"), 0o755)
        self.env = dict(os.environ, PATH=bin_folder + os.pathsep + os.environ["PATH"])

    def infos(self, device, simulator):
        super().infos(device, simulator)
        if simulator is not None:
            write(os.path.join(self.arm64, INFO), plist(simulator))

    def make(self, out):
        return subprocess.run([sys.executable, self.script, self.device, self.simulator, self.arm64, out],
                              capture_output=True, text=True, env=self.env)

    def ffmpeg(self, symbols):
        xcframework = super().ffmpeg(symbols)
        self.xcframework(self.arm64, (("ios-arm64-simulator", "arm64", "simulator"),), symbols)
        return xcframework

    def lipo_calls(self):
        with open(self.lipo_log) as f:
            return [line.split() for line in f]

    def test_one_universal_slice_of_both_simulators(self):
        self.infos(self.info, self.info)
        out = os.path.join(self.root, "elsewhere", "MudletEngineCore.xcframework")
        result = self.make(out)
        self.assertEqual(result.returncode, 0, result.stderr)
        entries = self.read(os.path.join(out, "Info.plist"))["AvailableLibraries"]
        slices = {entry["LibraryIdentifier"]: entry for entry in entries}
        self.assertEqual(sorted(slices), ["ios-arm64", "ios-arm64_x86_64-simulator"])
        self.assertEqual(slices["ios-arm64_x86_64-simulator"]["SupportedArchitectures"], ["arm64", "x86_64"])
        self.assertEqual(slices["ios-arm64_x86_64-simulator"]["SupportedPlatformVariant"], "simulator")
        library = os.path.join(out, "ios-arm64_x86_64-simulator", "libMudletEngine.a")
        self.assertEqual(self.lipo_calls(), [["-create", os.path.join(self.arm64, "libMudletEngine.a"),
                                              os.path.join(self.simulator, "libMudletEngine.a"), "-output", library]])
        self.assertTrue(os.path.isfile(os.path.join(out, "ios-arm64_x86_64-simulator", "Headers", "MudletBridge.h")))

    def test_each_framework_is_the_devices_slice_and_the_simulators_in_one(self):
        self.ffmpeg(symbols="Contents/Info.plist")
        result, copy = self.copied()
        self.assertEqual(result.returncode, 0, result.stderr)
        entries = self.read(os.path.join(copy, "Info.plist"))["AvailableLibraries"]
        slices = {entry["LibraryIdentifier"]: entry for entry in entries}
        self.assertEqual(sorted(slices), ["ios-arm64", "ios-arm64_x86_64-simulator"])
        universal = slices["ios-arm64_x86_64-simulator"]
        self.assertEqual(universal["SupportedArchitectures"], ["arm64", "x86_64"])
        # lipo makes no symbols of the two slices': none are named
        self.assertNotIn("DebugSymbolsPath", universal)
        self.assertFalse(os.path.exists(os.path.join(copy, "ios-arm64_x86_64-simulator", "dSYMs")))
        self.assertEqual(slices["ios-arm64"]["DebugSymbolsPath"], "dSYMs")
        binary = os.path.join(copy, "ios-arm64_x86_64-simulator", "libavutil.framework", "libavutil")
        self.assertIn(["-create",
                       os.path.join(self.arm64, "libavutil.xcframework", "ios-arm64-simulator", "libavutil.framework",
                                    "libavutil"),
                       os.path.join(self.simulator, "libavutil.xcframework", "ios-x86_64-simulator",
                                    "libavutil.framework", "libavutil"),
                       "-output", binary], self.lipo_calls())
        with open(binary) as f:
            self.assertEqual(f.read(), "universal\n")
        self.assertTrue(os.access(binary, os.X_OK), binary)

    def test_two_simulator_builds_of_one_architecture_are_refused(self):
        self.infos(self.info, self.info)
        with open(os.path.join(self.arm64, "link.json")) as f:
            need = json.load(f)
        need["arch"] = "x86_64"
        write(os.path.join(self.arm64, "link.json"), json.dumps(need))
        result = self.make(os.path.join(self.root, "elsewhere", "MudletEngineCore.xcframework"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("same architecture", result.stderr)

    def test_debug_symbols_a_framework_has_are_kept(self):
        # The device's alone, as the universal slice's are left out (above)
        self.ffmpeg(symbols="Contents/Info.plist")
        result, copy = self.copied()
        self.assertEqual(result.returncode, 0, result.stderr)
        entries = self.read(os.path.join(copy, "Info.plist"))["AvailableLibraries"]
        self.assertEqual([entry.get("DebugSymbolsPath") for entry in entries], ["dSYMs", None])


if __name__ == "__main__":
    unittest.main()
