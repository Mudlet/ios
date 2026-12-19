#!/usr/bin/env python3
"""Tests scripts/export-libmudlet.py against a small CMake project shaped like Mudlet's: a mudlet_headless library,
the mudlet_headless_executable runner that links it, and THeadlessSession.h. Needs cmake and ninja.

usage: scripts/tests/test_export_libmudlet_staging.py
"""
import os
import subprocess
import sys
import tempfile
import unittest

EXPORT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "export-libmudlet.py")

CMAKELISTS = """cmake_minimum_required(VERSION 3.20)
project(fake_mudlet CXX)
add_library(mudlet_headless STATIC src/headless/THeadlessSession.cpp)
# As Qt's own CMake imports it
add_library(Qt6::Core SHARED IMPORTED)
set_target_properties(Qt6::Core PROPERTIES IMPORTED_LOCATION "${FAKE_QT}" IMPORTED_SONAME libQt6Core.so.6)
add_executable(mudlet_headless_executable src/main.cpp)
target_link_libraries(mudlet_headless_executable PRIVATE mudlet_headless "${EXTRA_LIB}" Qt6::Core -lz)
"""


def write(path, text=""):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


class ExportLibmudlet(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        # A space in every path, as in a checkout under "~/My Projects"
        self.root = os.path.join(self._tmp.name, "My Projects")
        src = os.path.join(self.root, "mudlet")
        write(os.path.join(src, "CMakeLists.txt"), CMAKELISTS)
        write(os.path.join(src, "src", "headless", "THeadlessSession.h"), '#include "TTypes.h"\n')
        write(os.path.join(src, "src", "TTypes.h"))
        write(os.path.join(src, "src", "headless", "THeadlessSession.cpp"), "int session() { return 0; }\n")
        write(os.path.join(src, "src", "main.cpp"), "int main() { return 0; }\n")
        self.extra = os.path.join(self.root, "deps prefix", "lib", "libyajl.a")
        write(self.extra)
        self.qt = os.path.join(self.root, "Qt 6", "gcc_64")
        write(os.path.join(self.qt, "lib", "libQt6Core.so.6"))
        self.build = os.path.join(self.root, "build dir")
        self.out = os.path.join(self.root, "out dir")
        self.run_export("--query", self.build)
        subprocess.run(["cmake", "-S", src, "-B", self.build, "-G", "Ninja", f"-DEXTRA_LIB={self.extra}",
                        f"-DFAKE_QT={os.path.join(self.qt, 'lib', 'libQt6Core.so.6')}"],
                       check=True, stdout=subprocess.DEVNULL)
        subprocess.run(["cmake", "--build", self.build, "--target", "mudlet_headless"],
                       check=True, stdout=subprocess.DEVNULL)

    def tearDown(self):
        self._tmp.cleanup()

    def run_export(self, *args):
        return subprocess.run([sys.executable, EXPORT, *args], capture_output=True, text=True)

    def test_stages_libraries_whose_paths_have_spaces(self):
        result = self.run_export(self.build, self.qt, self.out)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(sorted(os.listdir(os.path.join(self.out, "lib"))), ["libmudlet_headless.a", "libyajl.a"])
        with open(os.path.join(self.out, "libmudlet.cmake")) as f:
            cmake = f.read()
        self.assertIn("${_libmudlet_dir}/lib/libyajl.a;-lz;Qt6::Core", cmake)
        self.assertTrue(os.path.isfile(os.path.join(self.out, "include", "TTypes.h")))

    def test_stages_again_over_its_own_staging(self):
        for _ in range(2):
            result = self.run_export(self.build, self.qt, self.out)
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_stages_again_over_a_staging_that_failed(self):
        os.remove(os.path.join(self.build, "libmudlet_headless.a"))
        self.assertNotEqual(self.run_export(self.build, self.qt, self.out).returncode, 0)
        subprocess.run(["cmake", "--build", self.build, "--target", "mudlet_headless"],
                       check=True, stdout=subprocess.DEVNULL)
        result = self.run_export(self.build, self.qt, self.out)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_leaves_a_folder_it_did_not_stage(self):
        for out in (self.out, self.root):
            write(os.path.join(out, "keep.txt"))
            result = self.run_export(self.build, self.qt, out)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("not a libmudlet staging", result.stderr)
            self.assertTrue(os.path.isfile(os.path.join(out, "keep.txt")))


if __name__ == "__main__":
    unittest.main()
