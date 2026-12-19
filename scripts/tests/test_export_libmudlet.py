#!/usr/bin/env python3
"""export-libmudlet.py against a made-up build tree: a file API reply whose runner links the libraries each test names.

usage: python3 scripts/tests/test_export_libmudlet.py
"""
import json
import os
import subprocess
import sys
import tempfile
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, "export-libmudlet.py")


def touch(path, text=""):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


class ExportLibmudlet(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = os.path.realpath(self.tmp.name)
        self.build = os.path.join(self.root, "build")
        self.qt = os.path.join(self.root, "qt")
        self.system = os.path.join(self.root, "system")
        touch(os.path.join(self.root, "mudlet", "src", "headless", "THeadlessSession.h"), "#pragma once\n")
        touch(os.path.join(self.qt, "lib", "libQt6Core.so.6"))
        touch(os.path.join(self.build, "src", "libmudlet_headless.a"))

    def tearDown(self):
        self.tmp.cleanup()

    def reply(self, libraries):
        reply = os.path.join(self.build, ".cmake", "api", "v1", "reply")
        touch(os.path.join(reply, "index-1.json"), json.dumps({"reply": {"client-mudlet-ios": {"query.json": {
            "responses": [{"kind": "codemodel", "jsonFile": "codemodel.json"}]}}}}))
        touch(os.path.join(reply, "codemodel.json"), json.dumps({
            "paths": {"source": os.path.join(self.root, "mudlet"), "build": self.build},
            "configurations": [{"targets": [{"name": "mudlet_headless_executable", "jsonFile": "runner.json"}]}]}))
        fragments = [{"role": "libraries", "fragment": item} for item in libraries]
        touch(os.path.join(reply, "runner.json"), json.dumps({"link": {"commandFragments": fragments}}))

    def export(self, build, host=True):
        out = os.path.join(self.root, "out")
        command = [sys.executable, SCRIPT] + (["--host"] if host else []) + [build, self.qt, out]
        result = subprocess.run(command, capture_output=True, text=True)
        cmake = os.path.join(out, "libmudlet.cmake")
        return result, open(cmake).read() if os.path.exists(cmake) else ""

    def test_a_system_dylib_is_linked_where_it_is(self):
        # A macOS host build links its shared libraries as .dylib, where a Linux one has .so
        dylib = os.path.join(self.system, "libqt6keychain.1.dylib")
        touch(dylib)
        self.reply(["src/libmudlet_headless.a", dylib, os.path.join(self.qt, "lib", "libQt6Core.so.6")])
        result, cmake = self.export(self.build)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(dylib, cmake)

    def test_a_system_library_is_linked_by_the_name_the_link_line_gives(self):
        # Not the file its link resolves to, whose version the system's next update replaces
        versioned = os.path.join(self.system, "libqt6keychain.0.15.0.dylib")
        touch(versioned)
        dylib = os.path.join(self.system, "libqt6keychain.1.dylib")
        os.symlink(versioned, dylib)
        self.reply(["src/libmudlet_headless.a", dylib, os.path.join(self.qt, "lib", "libQt6Core.so.6")])
        result, cmake = self.export(self.build)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(dylib, cmake)
        self.assertNotIn(versioned, cmake)

    def test_an_ios_build_refuses_a_shared_library(self):
        # A Mac's library found by an iOS configure: refused at the export, not at the engine's link much later
        dylib = os.path.join(self.system, "libzip.dylib")
        touch(dylib)
        self.reply(["src/libmudlet_headless.a", dylib, os.path.join(self.qt, "lib", "libQt6Core.so.6")])
        result, cmake = self.export(self.build, host=False)
        self.assertNotEqual(result.returncode, 0, cmake)
        self.assertIn("libzip.dylib", result.stderr)

    def test_a_mac_qt_framework_is_a_qt_module(self):
        # A Mac's Qt frameworks are deep bundles: QtCore.framework/QtCore links to Versions/A/QtCore
        framework = os.path.join(self.qt, "lib", "QtNetwork.framework")
        touch(os.path.join(framework, "Versions", "A", "QtNetwork"))
        os.symlink(os.path.join("Versions", "A", "QtNetwork"), os.path.join(framework, "QtNetwork"))
        self.reply(["src/libmudlet_headless.a", os.path.join(framework, "QtNetwork")])
        result, cmake = self.export(self.build)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Qt6::Network", cmake)

    def test_an_sdk_library_is_linked_by_its_name_without_a_version(self):
        # The SDK's libz.tbd links to libz.1.tbd: the app's Package.swift and link.json name it "z", as -lz finds it
        sdk = os.path.join(self.system, "usr", "lib")
        touch(os.path.join(sdk, "libz.1.tbd"))
        os.symlink("libz.1.tbd", os.path.join(sdk, "libz.tbd"))
        touch(os.path.join(sdk, "libiconv.2.tbd"))
        self.reply(["src/libmudlet_headless.a", os.path.join(sdk, "libz.tbd"), os.path.join(sdk, "libiconv.2.tbd"),
                    os.path.join(self.qt, "lib", "libQt6Core.so.6")])
        result, cmake = self.export(self.build, host=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertRegex(cmake, r"(?<![\w.])-lz(?![\w.])")
        self.assertRegex(cmake, r"(?<![\w.])-liconv(?![\w.])")
        self.assertNotIn("-lz.1", cmake)
        self.assertNotIn("-liconv.2", cmake)

    def test_an_sdk_library_is_linked_by_the_name_the_link_line_gives(self):
        # The SDK's libm.tbd links to libSystem.tbd, then libSystem.B.tbd: -lSystem.B is a library Package.swift lacks
        sdk = os.path.join(self.system, "usr", "lib")
        touch(os.path.join(sdk, "libSystem.B.tbd"))
        os.symlink("libSystem.B.tbd", os.path.join(sdk, "libSystem.tbd"))
        os.symlink("libSystem.tbd", os.path.join(sdk, "libm.tbd"))
        self.reply(["src/libmudlet_headless.a", os.path.join(sdk, "libm.tbd"),
                    os.path.join(self.qt, "lib", "libQt6Core.so.6")])
        result, cmake = self.export(self.build, host=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertRegex(cmake, r"(?<![\w.])-lm(?![\w.])")
        self.assertNotIn("System", cmake)

    def test_a_link_in_the_build_to_a_system_library_is_refused(self):
        # It would pass for the system's by where it leads, then be recorded where it is, in the build tree
        system = os.path.join(self.system, "libfoo.so.1")
        touch(system)
        os.symlink(system, os.path.join(self.build, "src", "libfoo.so"))
        self.reply(["src/libmudlet_headless.a", "src/libfoo.so", os.path.join(self.qt, "lib", "libQt6Core.so.6")])
        result, cmake = self.export(self.build)
        self.assertNotEqual(result.returncode, 0, cmake)
        self.assertIn("libfoo.so", result.stderr)

    def test_a_shared_library_of_the_build_through_a_link_is_refused(self):
        # As /tmp is /private/tmp on a Mac: the build tree's own shared library must not pass for the system's
        shared = os.path.join(self.build, "src", "libbundled.so")
        touch(shared)
        linked = os.path.join(self.root, "linked-build")
        os.symlink(self.build, linked)
        self.reply(["src/libmudlet_headless.a", "src/libbundled.so", os.path.join(self.qt, "lib", "libQt6Core.so.6")])
        result, cmake = self.export(linked)
        self.assertNotEqual(result.returncode, 0, cmake)
        self.assertIn("libbundled.so", result.stderr)


if __name__ == "__main__":
    unittest.main()
