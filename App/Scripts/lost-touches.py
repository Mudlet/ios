#!/usr/bin/env python3
"""The failed UI tests in which the simulator lost a touch, by its own log, so that ci-test.sh can run those again:

  lost-touches.py <touches log> <xcodebuild log> <summary>

<touches log> is ci-test.sh's build/<name>-touches.log, <summary> its build/<name>-summary.json. Prints a line for each
such test, Class/method, a tab and what became of the touch. Exits 0 where that is every test that failed, and 1 where
one failed without it, or none did, or the run broke off: running those again could not pass the run then.

XCTest makes a touchscreen for each touch. Once in about a thousand, the simulator sets it up twice, "unknown
digitizer", and most of those touches still go well. Only two ends count as a loss: "skipping event", where one of the
two had the finger go down and the other was sent the rest, so that the app sees the touch cancelled; and a finger that
goes down long after the touchscreen was made, 0.36 s in the one seen, where the slowest of 5,700 others took 0.02 s.
"""

import json
import re
import sys
from datetime import datetime, timedelta
from pathlib import Path

LATE = timedelta(seconds=0.1)
TIME = r"(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3})"
LOGGED = re.compile(TIME + " ")
STARTED = re.compile(r"\s*t =\s+[\d.]+s Start Test at " + TIME)
FAILED = re.compile(r"Test Case '-\[MudletUITests\.(\w+) (\w+)\]' failed \(([\d.]+) seconds\)")

# What xcodebuild prints once the last UI test has run and one had failed
ENDED = ("Test Suite 'MudletUITests.xctest' failed at ", "** TEST EXECUTE FAILED **")


def time(text):
    return datetime.strptime(text, "%Y-%m-%d %H:%M:%S.%f")


def losses(touches):
    """When each touch that the simulator lost began, and what became of it, from its log's lines."""
    # Several of its threads write the log, a line now and then after one of a later time
    lines = sorted(((time(m[1]), line) for line in touches if (m := LOGGED.match(line))), key=lambda line: line[0])
    found = []
    began, twice, down = None, False, False
    for at, line in lines:
        if "new virtual service" in line:
            began, twice, down = at, False, False
        elif began is None:
            continue
        elif "*** unknown digitizer" in line:
            twice = True
        elif twice and "skipping event" in line:
            found.append((began, "refused the rest of the touch"))
            began = None
        elif "presence: touching" in line and not down:
            down = True
            if twice and at - began > LATE:
                found.append((began, f"put the finger down {(at - began).total_seconds():.2f} s late"))
                began = None
    return found


def failures(log):
    """Each failed UI test of xcodebuild's log, Class/method, with when it started and ended."""
    found = {}
    started = None
    for line in log:
        if match := STARTED.match(line):
            started = time(match[1])
        elif (match := FAILED.match(line)) and started:
            found[f"{match[1]}/{match[2]}"] = (started, started + timedelta(seconds=float(match[3])))
    return found


def lost(touches, log, summary):
    """What became of the first touch lost in each failed test that lost one, and whether that is each that failed."""
    # A test that crashed is in the summary alone, and those that a run which broke off never reached in neither
    failed = {failure["testIdentifierString"].removesuffix("()") for failure in summary.get("testFailures", [])}
    gone = losses(touches)
    found = {}
    for test, (start, end) in failures(log).items():
        for began, what in gone:
            if test in failed and start <= began <= end:
                at = began.strftime("%H:%M:%S.%f")[:-3]
                found[test] = f"at {at} the simulator set up the touchscreen twice and {what}"
                break
    ended = all(any(line.startswith(end) for line in log) for end in ENDED)
    return found, bool(failed) and failed == set(found) and ended


def main(arguments):
    if len(arguments) != 3:
        sys.exit(__doc__)
    touches, log = (Path(path).read_text(errors="replace").splitlines() for path in arguments[:2])
    found, every = lost(touches, log, json.loads(Path(arguments[2]).read_text()))
    for test, what in found.items():
        print(f"{test}\t{what}")
    sys.exit(0 if every else 1)


if __name__ == "__main__":
    main(sys.argv[1:])
