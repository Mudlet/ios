#!/usr/bin/env python3
"""Tests ui-test-shards.py on small folders it writes: python3 App/Scripts/test_ui_test_shards.py"""

import importlib.util
import json
import re
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location("ui_test_shards", Path(__file__).with_name("ui-test-shards.py"))
shards = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(shards)


class TestsTest(unittest.TestCase):
    def found_in(self, **files):
        with tempfile.TemporaryDirectory() as folder:
            for name, source in files.items():
                (Path(folder) / f"{name}.swift").write_text(source)
            return shards.tests(Path(folder))

    def test_each_classs_test_methods_and_nothing_else(self):
        found = self.found_in(
            AUITests="""
final class AUITests: UITestCase {
    func testOne() {}
    @MainActor func testMarked() throws {}
    func testWithAnArgument(_ x: Int) {}
    func helper() {}
    // func testCommentedOut() {}
}

private struct Helper {
    func testNotATest() {}
}

extension XCUIApplication {
    func testNotOneEither() {}
}

extension AUITests {
    override func testInAnExtension() {}
}
""",
            CUITests="""
@MainActor final class CUITests: XCTestCase {
    nonisolated func testNonisolated() {}
    @objc(named) func testNamed() {}
}
""",
            BUITests="""
class BUITests: XCTestCase {
    func testTwo() async throws {}
}
""",
        )
        self.assertEqual(
            found,
            ["AUITests/testOne", "AUITests/testMarked", "AUITests/testInAnExtension", "BUITests/testTwo",
             "CUITests/testNonisolated", "CUITests/testNamed"])

    def test_every_one_of_the_apps_test_methods_is_found_once(self):
        found = shards.tests()
        self.assertIn("ScreensUITests/testTheGameScreen", found)
        self.assertEqual(len(found), len(set(found)))
        # Any method named test..., however declared: one the parser missed would run in no shard
        methods = sum(
            len(re.findall(r"^\s*(?:[\w@()]+\s+)*func test\w*\(\)", path.read_text(), re.MULTILINE))
            for path in shards.TESTS.glob("*.swift"))
        self.assertEqual(len(found), methods)


class ShardsTest(unittest.TestCase):
    def test_every_test_in_one_shard_and_the_times_near_even(self):
        names = [f"A/test{index}" for index in range(10)]
        timings = {name: float(index + 1) for index, name in enumerate(names)}
        split = shards.shards(names, timings, 3)
        self.assertEqual(sorted(sum(split, [])), sorted(names))
        times = [sum(timings[name] for name in shard) for shard in split]
        self.assertLessEqual(max(times) - min(times), 1)

    def test_an_untimed_test_takes_the_median(self):
        timings = {"A/test1": 1, "A/test2": 2, "A/test3": 30}
        split = shards.shards(["A/test1", "A/test2", "A/test3", "A/testNew"], timings, 2)
        self.assertEqual(split, [["A/test3"], ["A/test1", "A/test2", "A/testNew"]])

    def test_the_same_split_each_time(self):
        names = [f"A/test{index}" for index in range(20)]
        self.assertEqual(shards.shards(names, {}, 4), shards.shards(list(reversed(names)), {}, 4))


class TimingsTest(unittest.TestCase):
    def test_times_from_a_log(self):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / "iphone.log"
            log.write_text(
                "Test Case '-[MudletUITests.AUITests testOne]' started.\n"
                "Test Case '-[MudletUITests.AUITests testOne]' passed (12.345 seconds).\n"
                "Test Case '-[MudletUITests.AUITests testTwo]' failed (3.0 seconds).\n"
                "Test Case '-[MudletUITests.BUITests testIPad]' skipped (0.5 seconds).\n"
                "Test Case '-[MudletTests.CTests testUnit]' passed (0.1 seconds).\n")
            self.assertEqual(
                shards.timings_from([log]),
                {"AUITests/testOne": 12.3, "AUITests/testTwo": 3.0, "BUITests/testIPad": 0.5})

    def test_an_update_keeps_the_tests_not_run_and_drops_those_gone(self):
        self.assertEqual(
            shards.updated(
                {"A/testKept": 5, "A/testRun": 1, "A/testGone": 2}, {"A/testRun": 9}, ["A/testRun", "A/testKept"]),
            {"A/testKept": 5, "A/testRun": 9})


class TurnTest(unittest.TestCase):
    """Runs from the newest: a device, how it went, and whether the app has changed since"""

    def turn(self, *runs):
        return shards.turn([(device, result, changed == "changed") for device, result, changed in runs])

    def test_neither_run(self):
        self.assertEqual(self.turn(), "ipad")

    def test_one_not_run_goes_first_though_the_app_is_unchanged(self):
        self.assertEqual(self.turn(("iphone", "failed", "same"), ("iphone", "passed", "changed")), "ipad")
        self.assertEqual(self.turn(("ipad", "passed", "changed")), "iphone")

    def test_the_one_that_ran_longer_ago(self):
        self.assertEqual(self.turn(("iphone", "passed", "changed"), ("ipad", "failed", "changed")), "ipad")
        self.assertEqual(self.turn(("ipad", "failed", "changed"), ("iphone", "passed", "changed")), "iphone")

    def test_the_other_where_the_app_is_as_it_last_ran_on(self):
        # Unchanged since the older run and changed since the newer: a change made and taken back
        self.assertEqual(self.turn(("iphone", "passed", "changed"), ("ipad", "passed", "same")), "iphone")
        self.assertEqual(self.turn(("ipad", "passed", "same"), ("iphone", "passed", "changed")), "iphone")

    def test_neither_where_the_app_is_as_both_ran_on(self):
        self.assertIsNone(self.turn(("ipad", "failed", "same"), ("iphone", "passed", "same")))
        self.assertIsNone(self.turn(("iphone", "passed", "same"), ("ipad", "passed", "same")))

    def test_a_run_not_complete_does_not_count_as_run(self):
        self.assertEqual(self.turn(("ipad", "incomplete", "same"), ("iphone", "passed", "same")), "ipad")
        self.assertEqual(
            self.turn(("iphone", "passed", "same"), ("ipad", "incomplete", "same"), ("ipad", "passed", "changed")),
            "ipad")

    def test_one_that_cannot_finish_leaves_the_other_its_turn(self):
        self.assertEqual(self.turn(("ipad", "incomplete", "changed"), ("iphone", "passed", "changed")), "iphone")


class SummaryTest(unittest.TestCase):
    def test_each_shard_and_the_total(self):
        with tempfile.TemporaryDirectory() as folder:
            (Path(folder) / "one").mkdir()
            (Path(folder) / "one/iphone-1-summary.json").write_text(json.dumps({
                "result": "Failed", "passedTests": 3, "failedTests": 1, "skippedTests": 0, "totalTestCount": 4,
                "startTime": 0, "finishTime": 1800,
                "testFailures": [{"testIdentifierString": "AUITests/testTwo()", "failureText": "It\nbroke"}]}))
            (Path(folder) / "iphone-2-summary.json").write_text(json.dumps({
                "result": "Passed", "passedTests": 5, "failedTests": 0, "skippedTests": 1, "totalTestCount": 6}))
            (Path(folder) / "iphone-3-summary.json").write_text("")
            text, complete = shards.summary(folder, 4, 10)
        self.assertIn("- iphone-1: Failed, 3 passed, 1 failed of 4, 30 minutes", text)
        self.assertIn("- iphone-2: Passed, 5 passed, 0 failed of 6\n", text)
        self.assertIn("- iphone-3: no results", text)
        self.assertIn("- iphone-4: no results", text)
        self.assertFalse(complete)
        self.assertIn("In all: 8 passed, 1 failed, 1 skipped of 10", text)
        self.assertIn("- iphone-1: `AUITests/testTwo()`: It broke", text)

    def test_a_lost_touch_is_told_under_its_test(self):
        with tempfile.TemporaryDirectory() as folder:
            (Path(folder) / "iphone-1-summary.json").write_text(json.dumps({
                "result": "Failed", "failedTests": 2, "totalTestCount": 2,
                "testFailures": [
                    {"testIdentifierString": "AUITests/testOne()", "failureText": "It broke"},
                    {"testIdentifierString": "AUITests/testTwo()", "failureText": "It broke"}],
                "lostTouches": {"AUITests/testOne": "a touch was lost; run again, it passed"}}))
            text, _ = shards.summary(folder, 1, 2)
        self.assertIn(
            "- iphone-1: `AUITests/testOne()`: It broke\n  - a touch was lost; run again, it passed\n"
            "- iphone-1: `AUITests/testTwo()`: It broke", text)

    def write(self, folder, name, total):
        (Path(folder) / f"{name}-summary.json").write_text(json.dumps({"result": "Passed", "totalTestCount": total}))

    def test_complete_when_every_shard_ran_and_every_test(self):
        with tempfile.TemporaryDirectory() as folder:
            self.write(folder, "iphone-1", 3)
            self.write(folder, "iphone-2", 4)
            self.write(folder, "ipad-1", 3)
            self.assertTrue(shards.summary(folder, 2, 7)[1])

    def test_not_complete_when_the_shards_ran_fewer_tests_than_there_are(self):
        with tempfile.TemporaryDirectory() as folder:
            self.write(folder, "iphone-1", 3)
            self.write(folder, "iphone-2", 3)
            text, complete = shards.summary(folder, 2, 7)
        self.assertFalse(complete)
        self.assertIn("The iphone's shards ran 6 of the 7 UI tests.", text)

    def test_the_ipads_shards_alone_count_for_the_ipad(self):
        with tempfile.TemporaryDirectory() as folder:
            self.write(folder, "ipad-1", 3)
            self.write(folder, "ipad-2", 4)
            self.assertTrue(shards.summary(folder, 2, 7, "ipad")[1])
            text, complete = shards.summary(folder, 2, 7, "iphone")
        self.assertFalse(complete)
        self.assertIn("- iphone-1: no results", text)

    def test_no_results(self):
        with tempfile.TemporaryDirectory() as folder:
            text, complete = shards.summary(folder, 2, 7)
        self.assertIn("- iphone-1: no results\n- iphone-2: no results", text)
        self.assertFalse(complete)


if __name__ == "__main__":
    unittest.main()
