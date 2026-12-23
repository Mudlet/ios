#!/usr/bin/env python3
"""run_engine_smoke.py against made-up engine tests: that it says how the test ended, whole, whatever it ran left its
output as, and where an app on a made-up simulator crashed. Needs openssl, as run_engine_smoke.py does.

usage: python3 scripts/tests/test_run_engine_smoke.py
"""
import json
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

# simctl with one iPhone booted, whose app writes HEARD to its log, or nothing for none, and is gone, leaving REPORT, if
# any, as macOS does a while after. Its data is the folder "data", in HOME
FAKE_XCRUN = f"""#!{sys.executable}
import json, os, socket, subprocess, sys
command = sys.argv[2]
if command == "list":
    print(json.dumps(dict(devices={{"com.apple.CoreSimulator.SimRuntime.iOS-26-5": [
        dict(state="Booted", name="iPhone", udid="1")]}})))
elif command == "spawn":
    print("the simulator's own log")
elif command == "get_app_container":
    print(os.path.join(os.environ["HOME"], "data"))
elif command == "launch":
    with socket.create_connection(("127.0.0.1", int(sys.argv[8]))) as game:
        game.sendall(b"echo smoke\\r\\n")
        heard = b""
        while b"You said: smoke" not in heard:
            heard += game.recv(4096)
    if os.environ["HEARD"]:
        with open(os.path.join(os.environ["HOME"], "data", "Library", "EngineSmoke.log"), "w") as log:
            print(os.environ["HEARD"], file=log)
    if os.environ["REPORT"]:
        folder = os.path.join(os.environ["HOME"], "Library", "Logs", "DiagnosticReports")
        os.makedirs(folder)
        path = os.path.join(folder, "EngineSmoke-2026-12-22-172350.ips")
        open(path, "w").close()
        subprocess.Popen(["/bin/sh", "-c", 'sleep 2; printf %s "$REPORT" > "$0"', path],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
"""

REPORT = json.dumps({"app_name": "EngineSmoke"}) + "\n" + json.dumps({
    "exception": {"type": "EXC_BAD_ACCESS", "signal": "SIGSEGV"},
    "threads": [
        {"frames": [{"imageIndex": 0, "symbol": "elsewhere"}]},
        {"triggered": True, "name": "engine", "frames": [
            {"imageIndex": 1, "symbol": "Host::loadMap()", "symbolLocation": 12}, {"imageIndex": 0, "imageOffset": 255}]},
    ],
    "usedImages": [{"name": "libsystem"}, {"name": "EngineSmoke"}],
})


class RunEngineSmoke(unittest.TestCase):
    def run_script(self, lines=1, ends_by="", non_blocking=False):
        with tempfile.TemporaryDirectory() as folder:
            fake = os.path.join(folder, "engine_smoke")
            with open(fake, "w") as file:
                file.write(FAKE_TEST)
            os.chmod(fake, 0o755)
            env = {**os.environ, "LINES": str(lines), "ENDS_BY": ends_by}
            for name in ("GITHUB_ACTIONS", "GITHUB_STEP_SUMMARY"):
                env.pop(name, None)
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

    def run_on_simulator(self, heard, report="", earlier=None):
        with tempfile.TemporaryDirectory() as folder:
            library = os.path.join(folder, "data", "Library")
            os.makedirs(library)
            if earlier is not None:
                with open(os.path.join(library, "EngineSmoke.log"), "w") as file:
                    file.write(earlier)
            xcrun = os.path.join(folder, "xcrun")
            with open(xcrun, "w") as file:
                file.write(FAKE_XCRUN)
            os.chmod(xcrun, 0o755)
            summary = os.path.join(folder, "summary")
            env = {**os.environ, "PATH": folder + os.pathsep + os.environ["PATH"], "HOME": folder, "HEARD": heard,
                   "REPORT": report, "GITHUB_STEP_SUMMARY": summary}
            env.pop("GITHUB_ACTIONS", None)
            done = subprocess.run([sys.executable, SCRIPT, "simulator", "EngineSmoke.app"], env=env, text=True,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if os.path.exists(summary):
                with open(summary) as file:
                    self.summary = file.read()
            return done.returncode, done.stdout

    def test_an_app_that_crashed_is_said_to_have_and_where(self):
        status, output = self.run_on_simulator("ok: so far", REPORT)
        self.assertIn('exception: {"type": "EXC_BAD_ACCESS", "signal": "SIGSEGV"}\n', output)
        self.assertIn("thread 1 engine\n  EngineSmoke  Host::loadMap() + 12\n  libsystem  0xff\n", output)
        self.assertNotIn("elsewhere", output)
        self.assertIn("ok: so far\n", self.summary)
        self.assertIn("  EngineSmoke  Host::loadMap() + 12\n", self.summary)
        self.assertIn("run_engine_smoke.py: FAILED: the app crashed: EngineSmoke-", output)
        self.assertEqual(status, 1)

    def test_an_app_that_passed_or_failed_by_itself_is_not_asked_about(self):
        started = time.monotonic()
        status, _ = self.run_on_simulator("engine smoke test passed\nEngineSmoke: passed")
        self.assertEqual(status, 0)
        status, output = self.run_on_simulator("engine smoke test FAILED\nEngineSmoke: FAILED")
        self.assertEqual(status, 1)
        self.assertNotIn("crash report", output)
        self.assertLess(time.monotonic() - started, 60)

    def test_an_app_that_wrote_nothing_does_not_pass_by_an_earlier_runs_report(self):
        passed = "engine smoke test passed\nEngineSmoke: passed\n"
        status, output = self.run_on_simulator("", REPORT, earlier=passed)
        self.assertIn('run_engine_smoke.py: FAILED: the app did not report "EngineSmoke: passed"\n', output)
        self.assertEqual(status, 1)


if __name__ == "__main__":
    unittest.main()
