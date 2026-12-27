#!/usr/bin/env python3
"""The UI tests split into shards of about equal time, for CI's runners to run side by side (app.yml's ui job).

  ui-test-shards.py <shards> <shard> <device>
                                        the -only-testing identifiers of shard <shard>, from 1 to <shards>, one a line
  ui-test-shards.py --timings <device> <log>...
                                        ui-test-timings.json, beside it, updated from ci-test.sh's logs of the device
  ui-test-shards.py --summary <folder> <shards> <device>
                                        the shards' results, from ci-test.sh's <name>-summary.json files in <folder>;
                                        fails unless the shards of <device>, iphone or ipad, each have results and
                                        ran every test
  ui-test-shards.py --turn              the device whose turn it is, from the runs before, on standard input, the newest
                                        first, one a line: its device; "passed", "failed" or, unless it ran every
                                        test, "incomplete"; and "same" or "changed", as the app is or not as it was
                                        then. "none" when it is as each device last ran every test on

The tests are the methods named test... in App/UITests/*.swift. Each takes the time ui-test-timings.json gives it on
the device, iphone or ipad, as one of the other's layout is skipped in a moment, or, for one it does not name, the
median of those it does. The longest go first, each to the shard with the least time so
far, so one class's tests may land in several shards: ScreensUITests alone takes most of an hour.
"""

import json
import os
import re
import statistics
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TESTS = ROOT / "App" / "UITests"
TIMINGS = Path(__file__).with_name("ui-test-timings.json")
DEVICES = ("iphone", "ipad")
# What may come before a declaration or a method: attributes, with their arguments, and modifiers
PREFIX = r"(?:@\w+(?:\([^)\n]*\))?\s+|(?:final|private|fileprivate|internal|public|open|override|nonisolated)\s+)*"
TYPE = re.compile(r"^" + PREFIX + r"(class|extension|struct|enum|actor|protocol) (\w+)", re.MULTILINE)
TEST = re.compile(r"^\s*" + PREFIX + r"func (test\w*)\(\)", re.MULTILINE)
CASE = re.compile(r"Test Case '-\[MudletUITests\.(\w+) (\w+)\]' (?:passed|failed|skipped) \(([\d.]+) seconds\)")


def tests(folder=TESTS):
    """Each test as Class/method: the methods from a class's declaration, or an extension of a class, to the next
    declaration of a type at the top of a file."""
    sources = [path.read_text() for path in sorted(folder.glob("*.swift"))]
    classes = {match.group(2) for source in sources for match in TYPE.finditer(source) if match.group(1) == "class"}
    found = []
    for source in sources:
        declared = list(TYPE.finditer(source))
        for index, declaration in enumerate(declared):
            if declaration.group(1) not in ("class", "extension") or declaration.group(2) not in classes:
                continue
            end = declared[index + 1].start() if index + 1 < len(declared) else len(source)
            for method in TEST.finditer(source[declaration.end() : end]):
                found.append(f"{declaration.group(2)}/{method.group(1)}")
    return found


def shards(names, timings, count):
    """The names in count lists of about equal time, each sorted."""
    known = [timings[name] for name in names if name in timings]
    default = statistics.median(known) if known else 60.0
    bins = [(0.0, index, []) for index in range(count)]
    for name in sorted(names, key=lambda name: (-timings.get(name, default), name)):
        total, index, chosen = min(bins)
        bins[index] = (total + timings.get(name, default), index, chosen + [name])
    return [sorted(chosen) for _, _, chosen in bins]


def timings_from(logs):
    """Each test's seconds in the logs, by Class/method; a test in more than one, its last."""
    found = {}
    for log in logs:
        for line in Path(log).read_text(errors="replace").splitlines():
            match = CASE.match(line)
            if match:
                found[f"{match.group(1)}/{match.group(2)}"] = round(float(match.group(3)), 1)
    return found


def updated(timings, found, names):
    """The timings with those found, of the tests there are: a shard that did not run keeps its tests' old times."""
    merged = {**timings, **found}
    return {name: merged[name] for name in sorted(names) if name in merged}


def turn(runs):
    """The device to run the tests on: the one tried longer ago, or not at all, unless the app is as it last ran every
    test on, and then the other, or None. Tried, not run to the end, so that one that cannot finish leaves the other
    its turns. Each run is (device, result, whether the app has changed since), the newest first."""
    tried = list(dict.fromkeys(device for device, _, _ in runs))
    # Not tried, the iPad first, as the runs from before it took turns were the iPhone's
    order = [device for device in reversed(DEVICES) if device not in tried] + tried[::-1]
    for device in order:
        complete = [changed for ran, result, changed in runs if ran == device and result != "incomplete"]
        if not complete or complete[0]:
            return device
    return None


def summary(folder, count, expected, device="iphone"):
    """A Markdown summary of each run's <name>-summary.json in the folder, and of them all, and whether the
    device's shards 1 to count each have results and between them ran the expected number of tests."""
    lines = ["### UI tests, in shards"]
    found = {path.name[: -len("-summary.json")] for path in Path(folder).rglob("*-summary.json")}
    missing = [f"{device}-{shard}" for shard in range(1, count + 1) if f"{device}-{shard}" not in found]
    ran = 0
    totals = {"passedTests": 0, "failedTests": 0, "skippedTests": 0, "totalTestCount": 0}
    failures = []
    for path in sorted(Path(folder).rglob("*-summary.json")):
        name = path.name[: -len("-summary.json")]
        try:
            result = json.loads(path.read_text())
        except ValueError:
            lines.append(f"- {name}: no results")
            continue
        for key in totals:
            totals[key] += result.get(key, 0)
        if name.startswith(f"{device}-"):
            ran += result.get("totalTestCount", 0)
        took = ""
        if "startTime" in result and "finishTime" in result:
            took = f", {(result['finishTime'] - result['startTime']) / 60:.0f} minutes"
        lines.append(
            f"- {name}: {result.get('result', '?')}, {result.get('passedTests', 0)} passed, "
            f"{result.get('failedTests', 0)} failed of {result.get('totalTestCount', 0)}{took}")
        for failure in result.get("testFailures", []):
            text = failure.get("failureText", "").replace("\n", " ")
            test = failure.get("testIdentifierString", failure.get("testName", "?"))
            failures.append(f"- {name}: `{test}`: {text}")
            # ci-test.sh's: what the simulator did with a touch, and how the test did when run again
            if test.removesuffix("()") in result.get("lostTouches", {}):
                failures.append(f"  - {result['lostTouches'][test.removesuffix('()')]}")
    lines += [f"- {name}: no results" for name in missing]
    lines.append(
        f"\nIn all: {totals['passedTests']} passed, {totals['failedTests']} failed, {totals['skippedTests']} skipped "
        f"of {totals['totalTestCount']}")
    complete = not missing and ran == expected
    if not complete:
        lines.append(f"\nThe {device}'s shards ran {ran} of the {expected} UI tests.")
    if failures:
        lines += ["", "Failures:"] + failures
    return "\n".join(lines), complete


def main(arguments):
    timings = json.loads(TIMINGS.read_text()) if TIMINGS.exists() else {}
    if arguments == ["--turn"]:
        runs = [line.split() for line in sys.stdin.read().splitlines()]
        for run in runs:
            if len(run) != 3 or run[0] not in DEVICES or run[2] not in ("same", "changed"):
                sys.exit(f"Not a run: {run}")
        print(turn([(device, result, changed == "changed") for device, result, changed in runs]) or "none")
        return
    if arguments[:1] == ["--timings"] and len(arguments) > 2 and arguments[1] in DEVICES:
        device = arguments[1]
        found = timings_from(arguments[2:])
        if not found:
            sys.exit("No UI test's time in " + " ".join(arguments[2:]))
        timings[device] = updated(timings.get(device, {}), found, tests())
        TIMINGS.write_text(json.dumps(timings, indent=2) + "\n")
        print(f"{len(found)} tests' times into {TIMINGS.relative_to(ROOT)}")
        return
    if arguments[:1] == ["--summary"] and len(arguments) == 4 and arguments[2].isdigit() and arguments[3] in DEVICES:
        text, complete = summary(arguments[1], int(arguments[2]), len(tests()), arguments[3])
        if "GITHUB_STEP_SUMMARY" in os.environ:
            with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
                out.write(text + "\n")
        print(text)
        sys.exit(0 if complete else 1)
    if len(arguments) != 3 or not all(argument.isdigit() for argument in arguments[:2]) or arguments[2] not in DEVICES:
        sys.exit(__doc__)
    count, shard = int(arguments[0]), int(arguments[1])
    if not 1 <= shard <= count:
        sys.exit(f"No shard {shard} of {count}: they are numbered from 1")
    names = shards(tests(), timings.get(arguments[2], {}), count)[shard - 1]
    if not names:
        sys.exit(f"Shard {shard} of {count} has no tests: there are more shards than tests")
    for name in names:
        print(f"MudletUITests/{name}")


if __name__ == "__main__":
    main(sys.argv[1:])
