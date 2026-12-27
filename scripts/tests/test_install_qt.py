#!/usr/bin/env python3
"""install-qt.sh against a made-up aqt: how often it tries a download that fails, from which mirror, what it leaves of a
try that failed partway, and how it ends when none works. Needs bash.

usage: python3 scripts/tests/test_install_qt.py
"""
import json
import os
import subprocess
import tempfile
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, "install-qt.sh")

# Logs its arguments as a line of JSON. While <folder>.failures has a number over 0, takes one off, leaves part of an
# install there and fails as aqt does; else makes what install-qt.sh looks for
FAKE_AQT = r'''#!/usr/bin/env python3
import json, os, signal, sys
INTERRUPTED = -1
args = sys.argv[1:]
# aqt takes it before the command alone
if args[0] == "-c":
    settings = open(args[1]).read()
    del args[:2]
else:
    settings = ""
root = args[args.index("--outputdir") + 1]
with open(os.path.join(root, "calls"), "a") as log:
    log.write(json.dumps(args + ["settings", settings]) + "\n")
folder = {"linux desktop": "gcc_64", "mac desktop": "macos", "mac ios": "ios"}[" ".join(args[1:3])]
qt = os.path.join(root, "6.12.0", folder)
failures = os.path.join(root, folder + ".failures")
left = int(open(failures).read()) if os.path.exists(failures) else 0
os.makedirs(os.path.join(qt, "libexec"), exist_ok=True)
if left == INTERRUPTED:
    # As Ctrl-C reaches the script and aqt, which ends with 1
    os.kill(os.getppid(), signal.SIGINT)
    sys.exit(1)
if left:
    open(failures, "w").write(str(left - 1))
    open(os.path.join(qt, "half"), "w").close()
    sys.exit("ERROR   : Download of qtmultimedia has error: Read timed out.")
os.makedirs(os.path.join(qt, "lib/cmake/Qt6"), exist_ok=True)
for name in ("libexec/moc", "lib/cmake/Qt6/qt.toolchain.cmake"):
    path = os.path.join(qt, name)
    open(path, "w").close()
    os.chmod(path, 0o755)
'''


class InstallQt(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        # As the script gives it, past the links a Mac's temporary folder is under
        self.root = os.path.realpath(temporary.name)
        aqt = os.path.join(self.root, ".aqt-3.3.0/bin/aqt")
        os.makedirs(os.path.dirname(aqt))
        with open(aqt, "w") as f:
            f.write(FAKE_AQT)
        os.chmod(aqt, 0o755)

    def fail(self, folder, times):
        with open(os.path.join(self.root, folder + ".failures"), "w") as f:
            f.write(str(times))

    def install(self, *target, **env):
        return subprocess.run(["bash", SCRIPT, self.root, *target], capture_output=True, text=True, timeout=60,
                              env={**os.environ, "QT_RETRY_PAUSE": "0", **env})

    def calls(self):
        with open(os.path.join(self.root, "calls")) as f:
            return [json.loads(line) for line in f]

    def bases(self):
        return [call[call.index("--base") + 1] if "--base" in call else None for call in self.calls()]

    def test_one_that_works_is_asked_for_once(self):
        run = self.install()
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual([call[1:3] for call in self.calls()], [["mac", "desktop"], ["mac", "ios"]])
        self.assertEqual(self.bases(), [None, None])
        self.assertTrue(all("response_timeout : 60" in call[-1] for call in self.calls()), self.calls())
        self.assertEqual(run.stdout.splitlines()[-2:],
                         [f"QT_IOS={self.root}/6.12.0/ios", f"QT_HOST_PATH={self.root}/6.12.0/macos"])

    def test_a_download_that_fails_is_tried_again_from_another_mirror(self):
        self.fail("ios", 1)
        run = self.install()
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual([call[2] for call in self.calls()], ["desktop", "ios", "ios"], "only what failed")
        first, second = self.bases()[1:]
        self.assertIsNone(first)
        self.assertTrue(second.startswith("https://"), second)
        self.assertFalse(os.path.exists(os.path.join(self.root, "6.12.0/ios/half")), "nothing of the first is left")
        self.assertIn("Read timed out", run.stderr, "aqt's own words")

    def test_what_was_there_before_a_failed_download_stays(self):
        self.assertEqual(self.install("linux").returncode, 0)
        kept = os.path.join(self.root, "6.12.0/gcc_64/kept")
        open(kept, "w").close()
        self.fail("gcc_64", 1)
        self.assertEqual(self.install("linux").returncode, 0)
        self.assertTrue(os.path.exists(kept))

    def test_one_that_never_works_fails_after_three_mirrors(self):
        self.fail("gcc_64", 99)
        run = self.install("linux")
        self.assertNotEqual(run.returncode, 0)
        self.assertEqual(len(set(self.bases())), 3, self.bases())
        self.assertEqual(len(self.calls()), 3)
        self.assertNotIn("QT_HOST_PATH", run.stdout)
        self.assertIn("Read timed out", run.stderr)

    def test_an_interrupt_ends_it(self):
        self.fail("gcc_64", -1)
        self.assertEqual(self.install("linux").returncode, 130)
        self.assertEqual(len(self.calls()), 1)

    def test_settings_of_ones_own_are_kept(self):
        own = os.path.join(self.root, "own.ini")
        with open(own, "w") as f:
            f.write("[aqt]\nbaseurl : https://qt.example\n")
        self.assertEqual(self.install("linux", AQT_CONFIG=own).returncode, 0)
        self.assertIn("qt.example", self.calls()[0][-1])

    def test_the_checksums_are_always_checked(self):
        self.fail("ios", 2)
        self.install()
        self.assertFalse([call for call in self.calls() if "--UNSAFE-ignore-hash" in call])


if __name__ == "__main__":
    unittest.main()
