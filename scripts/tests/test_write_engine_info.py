#!/usr/bin/env python3
"""write-engine-info.py against a made-up Mudlet checkout and build tree. Needs git.

usage: python3 scripts/tests/test_write_engine_info.py
"""
import os
import plistlib
import subprocess
import sys
import tempfile
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, "write-engine-info.py")


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


class WriteEngineInfo(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = os.path.realpath(self.tmp.name)
        self.source = os.path.join(root, "mudlet")
        self.build = os.path.join(root, "build")
        self.plist = os.path.join(root, "out", "MudletEngineInfo.plist")
        os.makedirs(os.path.dirname(self.plist))
        # As Mudlet's CMakeLists.txt sets it, after other set()s
        write(os.path.join(self.source, "CMakeLists.txt"),
              "set(APP_TARGET mudlet)\n# Set APP_VERSION\nset(APP_VERSION 5.1.0)\n")
        for args in (["init", "-q"], ["add", "-A"],
                     ["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-q", "-m", "Mudlet"]):
            subprocess.run(["git", *args], cwd=self.source, check=True)
        self.commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=self.source, check=True, capture_output=True,
                                     text=True).stdout.strip()

    def tearDown(self):
        self.tmp.cleanup()

    def run_script(self, cache, **env):
        write(os.path.join(self.build, "CMakeCache.txt"), cache)
        environment = {name: value for name, value in os.environ.items() if name != "BUILD_COMMIT"}
        return subprocess.run([sys.executable, SCRIPT, self.source, self.build, self.plist], capture_output=True,
                              text=True, env=dict(environment, **env))

    def written(self):
        with open(self.plist, "rb") as f:
            return plistlib.load(f)

    def test_a_development_build_is_its_version_and_build_as_desktop_shows_them(self):
        result = self.run_script(f"APP_BUILDX:STRING=no\nAPP_BUILD:STRING=-dev-{self.commit[:7]}\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.written(), {"MudletVersion": f"5.1.0-dev-{self.commit[:7]}",
                                          "MudletCommit": self.commit})

    def test_a_release_build_is_its_version_alone(self):
        result = self.run_script("APP_BUILD:STRING=\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.written()["MudletVersion"], "5.1.0")

    def test_a_build_without_app_build_or_a_source_without_app_version_is_refused(self):
        result = self.run_script("CMAKE_BUILD_TYPE:STRING=Release\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("APP_BUILD", result.stderr)
        self.assertFalse(os.path.exists(self.plist))
        write(os.path.join(self.source, "CMakeLists.txt"), "project(Mudlet VERSION 5.1.0)\n")
        result = self.run_script("APP_BUILD:STRING=\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("APP_VERSION", result.stderr)

    def test_build_commit_names_the_commit_as_it_does_for_mudlets_git_sha1(self):
        # Mudlet's CMakeLists.txt takes GIT_SHA1 from $BUILD_COMMIT when set, in lower case: its CI's builds of a pull
        # request name the pull request's commit, not the merge commit checked out
        subprocess.run(["git", "-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-q",
                        "--allow-empty", "-m", "Merge"], cwd=self.source, check=True)
        result = self.run_script(f"APP_BUILD:STRING=-dev-{self.commit[:7]}\n", BUILD_COMMIT=self.commit[:7].upper())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.written()["MudletCommit"], self.commit)

    def test_a_commit_other_than_app_builds_is_refused(self):
        result = self.run_script("APP_BUILD:STRING=-dev-0123abc\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("0123abc", result.stderr)
        self.assertFalse(os.path.exists(self.plist))

    def test_a_source_that_is_no_git_checkout_is_refused(self):
        subprocess.run(["rm", "-rf", os.path.join(self.source, ".git")], check=True)
        env = dict(os.environ, GIT_CEILING_DIRECTORIES=os.path.dirname(self.source))
        write(os.path.join(self.build, "CMakeCache.txt"), "APP_BUILD:STRING=\n")
        result = subprocess.run([sys.executable, SCRIPT, self.source, self.build, self.plist], capture_output=True,
                                text=True, env=env)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("commit", result.stderr)


if __name__ == "__main__":
    unittest.main()
