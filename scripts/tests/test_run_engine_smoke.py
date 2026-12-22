#!/usr/bin/env python3
"""run_engine_smoke.py against made-up engine tests: that it says how the test ended, whole, whatever it ran left its
output as. Needs openssl, as run_engine_smoke.py does.

usage: python3 scripts/tests/test_run_engine_smoke.py
"""
import os
import subprocess
import sys
import tempfile
import time
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, os.pardir, "Engine", "tests",
                      "run_engine_smoke.py")

# Sends the game what the script looks for, then reports and ends as the test asks
FAKE_TEST = f"""#!{sys.executable}
import os, signal, socket, sys
with socket.create_connection((sys.argv[1], int(sys.argv[2]))) as game:
    game.sendall(b"echo smoke\\r\\n")
    heard = b""
    while b"You said: smoke" not in heard:
        heard += game.recv(4096)
for n in range(int(os.environ["LINES"])):
    print("line", n, "." * 80)
print("engine smoke test passed", flush=True)
if os.environ["ENDS_BY"]:
    os.kill(os.getpid(), int(os.environ["ENDS_BY"]))
"""


class RunEngineSmoke(unittest.TestCase):
    def run_script(self, lines=1, ends_by="", non_blocking=False):
        with tempfile.TemporaryDirectory() as folder:
            fake = os.path.join(folder, "engine_smoke")
            with open(fake, "w") as file:
                file.write(FAKE_TEST)
            os.chmod(fake, 0o755)
            env = {**os.environ, "LINES": str(lines), "ENDS_BY": ends_by}
            env.pop("GITHUB_ACTIONS", None)
            read, write = os.pipe()
            os.set_blocking(write, not non_blocking)
            script = subprocess.Popen([sys.executable, SCRIPT, "program", fake], stdout=write, stderr=write, env=env)
            os.close(write)
            # Read slowly, so that a report longer than the pipe holds fills it
            output = b""
            while part := os.read(read, 16384):
                output += part
                time.sleep(0.01)
            os.close(read)
            return script.wait(), output.decode()

    def test_a_long_report_is_whole_where_the_output_was_left_non_blocking(self):
        status, output = self.run_script(lines=20000, non_blocking=True)
        self.assertTrue(output.endswith("run_engine_smoke.py: passed\n"), output[-300:])
        self.assertIn("line 19999 ", output)
        self.assertIn("run_engine_smoke.py: the test exited with 0\n", output)
        self.assertEqual(status, 0)

    def test_a_test_ended_by_a_signal_is_said_to_be(self):
        status, output = self.run_script(ends_by="11")
        self.assertIn("run_engine_smoke.py: the test was ended by SIGSEGV\n", output)
        self.assertIn("run_engine_smoke.py: FAILED: the test was ended by SIGSEGV\n", output)
        self.assertEqual(status, 1)


if __name__ == "__main__":
    unittest.main()
