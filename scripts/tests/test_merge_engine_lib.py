#!/usr/bin/env python3
"""merge-engine-lib.py against a made-up engine build: a build.ninja whose smoke test link is the line given, read by
the real ninja, and a libtool on the PATH that only writes its output, so this runs on Linux too.

usage: python3 scripts/tests/test_merge_engine_lib.py    (needs ninja)
"""
import json
import os
import plistlib
import stat
import subprocess
import sys
import tempfile
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, "merge-engine-lib.py")
APP_BINARY = "tests/EngineSmoke.app/EngineSmoke"


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb" if isinstance(data, bytes) else "w") as f:
        f.write(data)


class MergeEngineLib(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = os.path.realpath(self.tmp.name)
        self.build = os.path.join(self.root, "build")
        self.out = os.path.join(self.root, "out")
        libmudlet = os.path.join(self.root, "libmudlet")
        write(os.path.join(libmudlet, "MudletEngineInfo.plist"),
              plistlib.dumps({"MudletVersion": "5.1.0-dev", "MudletCommit": "0" * 40}))
        write(os.path.join(self.build, "CMakeCache.txt"), f"LIBMUDLET_DIR:PATH={libmudlet}\n")
        tools = os.path.join(self.root, "tools")
        libtool = os.path.join(tools, "libtool")
        write(libtool, '#!/bin/sh\nwhile [ "$1" != -o ]; do shift; done\n: > "$2"\n')
        os.chmod(libtool, os.stat(libtool).st_mode | stat.S_IXUSR)
        self.env = dict(os.environ, PATH=tools + os.pathsep + os.environ["PATH"])

    def tearDown(self):
        self.tmp.cleanup()

    def merge(self, link):
        """The link.json the script writes for a smoke test linked by link, the arguments after the compiler"""
        line = f"clang++ -arch x86_64 {link} Engine/libmudlet_bridge.a -o {APP_BINARY}"
        write(os.path.join(self.build, "build.ninja"),
              f"rule link\n  command = {line}\nbuild {APP_BINARY}: link\n")
        result = subprocess.run([sys.executable, SCRIPT, self.build, self.out], capture_output=True, text=True,
                                env=self.env)
        self.assertEqual(result.returncode, 0, result.stderr)
        with open(os.path.join(self.out, "link.json")) as f:
            return json.load(f)

    def test_frameworks_handed_to_the_linker_are_needed_as_much_as_those_named_to_the_compiler(self):
        link = self.merge("-framework Foundation -Wl,-framework,Speech -Xlinker -framework -Xlinker Photos")
        self.assertEqual(link["frameworks"], ["Foundation", "Photos", "Speech"])

    def test_other_linker_options_name_no_framework_or_library(self):
        slice_folder = os.path.join(self.root, "Qt", "lib", "ffmpeg", "libswscale.xcframework", "ios-x86_64-simulator")
        link = self.merge(f"-Wl,-rpath,@executable_path/Frameworks -Wl,-headerpad_max_install_names -lz "
                          f"-Wl,-rpath,{slice_folder} -Xlinker -rpath -Xlinker {slice_folder} -Wl,-u,_main.o")
        self.assertEqual(link["frameworks"], [])
        self.assertEqual(link["libraries"], ["c++", "z"])
        self.assertEqual(link["embedded_frameworks"], [])


if __name__ == "__main__":
    unittest.main()
