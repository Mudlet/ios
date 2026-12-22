#!/usr/bin/env python3
"""read-crash.py on a report, with the tools that read a binary stood in for."""
import contextlib
import importlib.util
import io
import os
import sys
import unittest
from unittest import mock

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "read-crash.py")
spec = importlib.util.spec_from_file_location("read_crash", SCRIPT)
crash = importlib.util.module_from_spec(spec)
spec.loader.exec_module(crash)

OURS = "BBBBBBBB-0000-0000-0000-000000000000"
REPORT = f"""Last run: ended in front

The last crash, as iOS reported it:
Mudlet 0.1 (7), iPhone OS 26.5, iPhone16,2
Stack:
  0 libsystem_kernel.dylib + 0x1000
  1 Mudlet + 0x1a2c
Binaries:
  libsystem_kernel.dylib AAAAAAAA-0000-0000-0000-000000000000
  Mudlet {OURS}

Log (newest last):
  9 Mudlet + 0x1
"""


class ReadCrash(unittest.TestCase):
    def read(self, report, uuid=OURS):
        said = io.StringIO()
        with mock.patch.object(crash, "binary_uuid", lambda _: uuid), \
                mock.patch.object(crash, "names", lambda _, offsets: [f"f{o:x}" for o in offsets]), \
                mock.patch.object(sys, "argv", ["read-crash.py", "Mudlet"]), \
                mock.patch.object(sys, "stdin", io.StringIO(report)), contextlib.redirect_stdout(said):
            crash.main()
        return said.getvalue()

    def test_mudlets_frames_are_named_and_the_rest_left(self):
        said = self.read(REPORT)
        self.assertIn("  1 Mudlet + 0x1a2c  f1a2b\n", said, "the call, not where it returns to")
        self.assertIn("  0 libsystem_kernel.dylib + 0x1000\n", said)
        self.assertNotIn("Log", said)

    def test_the_frame_that_crashed_is_named_where_it_was(self):
        self.assertIn("  0 Mudlet + 0x1000  f1000\n",
                      self.read(REPORT.replace("0 libsystem_kernel.dylib + ", "0 Mudlet + ")))

    def test_another_builds_binary_and_a_report_without_a_crash_fail(self):
        with self.assertRaisesRegex(SystemExit, "is build CCCC"):
            self.read(REPORT, uuid="CCCCCCCC-0000-0000-0000-000000000000")
        with self.assertRaisesRegex(SystemExit, "holds no crash"):
            self.read("Last run: ended normally\n")


if __name__ == "__main__":
    unittest.main()
