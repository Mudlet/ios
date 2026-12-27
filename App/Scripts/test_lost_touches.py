#!/usr/bin/env python3
"""Tests lost-touches.py on lines of CI's own logs, cut short, and ci-test.sh's second run of the tests it names, with
stand-ins for Xcode's tools: python3 App/Scripts/test_lost_touches.py"""

import importlib.util
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("lost_touches", Path(__file__).with_name("lost-touches.py"))
lost_touches = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(lost_touches)

BACKBOARD = "backboardd[2486:17d13] [com.apple.BackBoard:TouchEvents]"
RECAP = "testmanagerd[6711:17522] [com.apple.recap:Playback]"


def went_well(at="07:03:05"):
    return f"""\
2026-12-25 {at}.100 Df {RECAP} new virtual service <RCPVirtualHIDService: 0x10a46d360> touchscreen digitizer
2026-12-25 {at}.101 Df {BACKBOARD} digitizer attached (sender 101F71E000038)
2026-12-25 {at}.103 Df {BACKBOARD} contact 2 presence: touching
2026-12-25 {at}.170 Df {BACKBOARD} contact 2 presence: none
2026-12-25 {at}.280 Df {RECAP} service canceled: (<RCPVirtualHIDService: 0x10a46d360>)
2026-12-25 {at}.281 Df {BACKBOARD} digitizer detached (sender 101F71E000038) builtIn:1"""


# In GameTourUITests, in a run of the schedule's
REFUSED = f"""\
2026-12-25 07:03:11.809 Df {RECAP} new virtual service <RCPVirtualHIDService: 0x10a46d360> touchscreen digitizer
2026-12-25 07:03:11.810 Df {BACKBOARD} digitizer attached (sender 101F71E000039)
2026-12-25 07:03:11.811 E  {BACKBOARD} *** unknown digitizer <BKIOHIDService: 0x10f0b5000>
2026-12-25 07:03:11.812 Df {BACKBOARD} contact 2 presence: touching
2026-12-25 07:03:11.814 E  {BACKBOARD} didn't see a previous touch down for pathIndex:2; skipping event
2026-12-25 07:03:11.985 Df {RECAP} service canceled: (<RCPVirtualHIDService: 0x10a46d360>)
2026-12-25 07:03:11.988 Df {BACKBOARD} cancel -- digitizer did disappear:<BKDirectTouchState: 0x1095ab2c0; touching>"""

# In GameUITests, in another
CAME_LATE = f"""\
2026-12-25 07:03:11.398 Df {RECAP} new virtual service <RCPVirtualHIDService: 0x1073b94a0> touchscreen digitizer
2026-12-25 07:03:11.756 Df {BACKBOARD} digitizer attached (sender 101B552000074)
2026-12-25 07:03:11.756 E  {BACKBOARD} *** unknown digitizer <BKIOHIDService: 0x10f0ca480>
2026-12-25 07:03:11.757 Df {BACKBOARD} contact 2 presence: touching
2026-12-25 07:03:11.801 Df {BACKBOARD} contact 2 presence: none"""


def ran(test, start, seconds, result="failed"):
    suite, method = test.split("/")
    return f"""\
Test Case '-[MudletUITests.{suite} {method}]' started.
    t =     0.00s Start Test at 2026-12-25 {start}
    t =     0.03s Set Up
Test Case '-[MudletUITests.{suite} {method}]' {result} ({seconds} seconds)."""


# The end of xcodebuild's log
ENDED = """
Test Suite 'MudletUITests.xctest' failed at 2026-12-25 07:52:16.419.
Failing tests:
** TEST EXECUTE FAILED **"""


def failed(*tests):
    return {"testFailures": [{"testIdentifierString": f"{test}()", "failureText": "It broke"} for test in tests]}


class LostTest(unittest.TestCase):
    TOUR = ran("TourUITests/testSteps", "07:03:00.000", "60.500")

    def lost(self, touches, log=TOUR, summary=None, end=ENDED):
        return lost_touches.lost(
            touches.splitlines(), (log + end).splitlines(), summary or failed("TourUITests/testSteps"))

    def test_a_touch_refused_after_the_finger_went_down(self):
        self.assertEqual(
            self.lost(went_well() + "\n" + REFUSED),
            ({"TourUITests/testSteps":
              "at 07:03:11.809 the simulator set up the touchscreen twice and refused the rest of the touch"}, True))

    def test_a_finger_that_went_down_late(self):
        self.assertEqual(
            self.lost(CAME_LATE + "\n" + went_well("07:03:20")),
            ({"TourUITests/testSteps":
              "at 07:03:11.398 the simulator set up the touchscreen twice and put the finger down 0.36 s late"}, True))

    def test_a_touch_that_went_well_is_not_lost(self):
        self.assertEqual(self.lost(went_well()), ({}, False))

    def test_a_touchscreen_set_up_twice_alone_loses_nothing(self):
        twice = f"2026-12-25 07:03:05.102 E  {BACKBOARD} *** unknown digitizer <BKIOHIDService: 0x10f0b5000>"
        self.assertEqual(self.lost(went_well().replace("\n", f"\n{twice}\n", 2)), ({}, False))

    def test_a_refusal_or_a_late_finger_alone_loses_nothing(self):
        for touches in (REFUSED, CAME_LATE):
            once = "\n".join(line for line in touches.splitlines() if "unknown digitizer" not in line)
            self.assertEqual(self.lost(once), ({}, False))

    def test_a_touchscreen_set_up_twice_before_says_nothing_of_the_next(self):
        once = "\n".join(line for line in REFUSED.splitlines() if "unknown digitizer" not in line)
        twice = f"2026-12-25 07:03:05.102 E  {BACKBOARD} *** unknown digitizer <BKIOHIDService: 0x10f0b5000>"
        self.assertEqual(self.lost("\n".join([went_well(), twice, once])), ({}, False))

    def test_lines_out_of_order_and_without_a_time(self):
        lines = REFUSED.splitlines()
        shuffled = [lines[1], "getpwuid_r did not find a match for uid 501", lines[2], lines[0], *lines[3:]]
        self.assertTrue(self.lost("\n".join(shuffled))[1])

    def test_a_touch_lost_in_another_test_excuses_nothing(self):
        log = "\n".join([
            ran("TourUITests/testBefore", "07:02:00.000", "71.000", "passed"),
            ran("TourUITests/testSteps", "07:03:12.000", "60.500")])
        self.assertEqual(self.lost(REFUSED, log), ({}, False))

    def test_another_test_that_failed_without_one(self):
        log = self.TOUR + "\n" + ran("GameUITests/testKeys", "07:05:00.000", "9.000")
        found, every = self.lost(REFUSED, log, failed("TourUITests/testSteps", "GameUITests/testKeys"))
        self.assertEqual((list(found), every), (["TourUITests/testSteps"], False))

    def test_a_crash_or_a_run_that_broke_off_is_a_failure_of_its_own(self):
        self.assertFalse(self.lost(REFUSED, summary=failed("TourUITests/testSteps", "GameUITests/testCrashed"))[1])
        self.assertFalse(self.lost(REFUSED, end="")[1])
        self.assertFalse(self.lost(REFUSED, end="\n** TEST EXECUTE FAILED **")[1])


XCRUN = """#!/bin/sh
case "$*" in
  "simctl list"*) echo '{"devices": {"iOS-26-5": [{"name": "iPhone 17", "udid": "U"}]}}' ;;
  *"log stream"*) cat "$FAKE/touches"; exec sleep 60 ;;
  *"get test-results summary"*) cat "$(echo "$*" | sed 's/.*--path \\([^ ]*\\) .*/\\1/')/summary" ;;
esac
"""
# Its first run and its second, each once the touches are in their log
XCODEBUILD = """#!/bin/sh
echo "$*" >> "$FAKE/runs"
run=$(grep -c '' "$FAKE/runs")
into=$(echo "$*" | sed 's/.*-resultBundlePath \\([^ ]*\\) .*/\\1/')
until [ -s "${into%.xcresult}-touches.log" ]; do sleep 0.05; done
mkdir -p "$into"
cp "$FAKE/$run-summary" "$into/summary"
cat "$FAKE/$run-log"
! grep -q testIdentifierString "$FAKE/$run-summary" || exit "$FAILS"
"""


class SecondRunTest(unittest.TestCase):
    STEPS = "TourUITests/testSteps"

    def ci_test(self, touches, first, second=None, log=LostTest.TOUR, fails=65):
        """ci-test.sh's exit status, its output, xcodebuild's runs and the summary it leaves, for runs with these."""
        with tempfile.TemporaryDirectory() as folder:
            folder = Path(folder)
            tools, fake = folder / "bin", folder / "fake"
            tools.mkdir()
            fake.mkdir()
            for tool, text in {"xcrun": XCRUN, "xcodebuild": XCODEBUILD, "xcbeautify": "#!/bin/sh\ncat"}.items():
                (tools / tool).write_text(text)
                (tools / tool).chmod(0o755)
            for name in ("App", "scripts", "Engine"):
                (folder / name).symlink_to(ROOT / name)
            (fake / "touches").write_text(touches + "\n")
            (fake / "1-log").write_text(log + ENDED + "\n")
            (fake / "2-log").write_text("")
            (fake / "1-summary").write_text(json.dumps(first))
            (fake / "2-summary").write_text(json.dumps(second))
            done = subprocess.run(
                ["App/Scripts/ci-test.sh", "iphone-2", "platform=iOS Simulator,name=iPhone 17,OS=26.5"],
                cwd=folder, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False,
                env={**{key: value for key, value in os.environ.items() if key != "GITHUB_STEP_SUMMARY"},
                     "PATH": f"{tools}:{os.environ['PATH']}", "FAKE": str(fake),
                     "FAILS": str(fails)})
            return (
                done.returncode, done.stdout, (fake / "runs").read_text().splitlines(),
                json.loads((folder / "build/iphone-2-summary.json").read_text()))

    def test_a_test_with_a_lost_touch_that_passes_when_run_again(self):
        status, output, runs, summary = self.ci_test(REFUSED, failed(self.STEPS), {"passedTests": 1})
        self.assertEqual(status, 0, output)
        self.assertEqual(len(runs), 2)
        self.assertIn("-only-testing:MudletUITests/TourUITests/testSteps ", runs[1])
        told = summary["lostTouches"][self.STEPS]
        self.assertTrue(told.startswith("at 07:03:11.809 ") and told.endswith("; run again, it passed"), told)
        self.assertRegex(output, "::warning title=iphone-2: [^\n]*::at 07:03:11.809 [^\n]* it passed\n")

    def test_one_that_fails_again(self):
        status, output, runs, summary = self.ci_test(REFUSED, failed(self.STEPS), failed(self.STEPS))
        self.assertNotEqual(status, 0, output)
        self.assertEqual(len(runs), 2)
        self.assertTrue(summary["lostTouches"][self.STEPS].endswith("; run again, it did not pass"))

    def test_one_that_does_not_run_again(self):
        status, output, _, _ = self.ci_test(REFUSED, failed(self.STEPS), {"passedTests": 0, "skippedTests": 1})
        self.assertNotEqual(status, 0, output)

    def test_no_second_run_where_the_first_broke_off(self):
        status, output, runs, _ = self.ci_test(REFUSED, failed(self.STEPS), fails=70)
        self.assertEqual((status, len(runs)), (70, 1), output)

    def test_no_second_run_without_a_lost_touch(self):
        status, output, runs, summary = self.ci_test(went_well(), failed(self.STEPS))
        self.assertNotEqual(status, 0, output)
        self.assertEqual(len(runs), 1)
        self.assertNotIn("lostTouches", summary)

    def test_no_second_run_where_another_test_failed_without_one(self):
        log = LostTest.TOUR + "\n" + ran("GameUITests/testKeys", "07:05:00.000", "9.000")
        status, output, runs, summary = self.ci_test(REFUSED, failed(self.STEPS, "GameUITests/testKeys"), log=log)
        self.assertNotEqual(status, 0, output)
        self.assertEqual(len(runs), 1)
        self.assertIn("not run again", summary["lostTouches"][self.STEPS])


if __name__ == "__main__":
    unittest.main()
