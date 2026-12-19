#!/usr/bin/env python3
"""Runs the engine's restore test (engine_restore_main.cpp) against the fake game server (fake_telnet.py), which it
starts on a free port of this machine: three runs over one config dir, each of which must pass. The first opens a
profile and ends the process with no orderly stop; the second must restore and reconnect it, then stops in order; the
third must restore nothing. The game must have answered the restored profile.

usage: run_engine_restore.py <engine_restore>
Exits 0 when everything passed.
"""
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fake_telnet  # noqa: E402

TIMEOUT_S = 240
MODES = ("open", "restore", "none")


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    target = os.path.abspath(sys.argv[1])
    port = fake_telnet.start_in_thread()
    print(f"fake game on 127.0.0.1:{port}", flush=True)
    problems = []
    with tempfile.TemporaryDirectory() as config:
        for mode in MODES:
            cmd = [target, mode, "127.0.0.1", str(port), config]
            print("+", " ".join(cmd), flush=True)
            try:
                result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                        timeout=TIMEOUT_S)
                output, status = result.stdout, result.returncode
            except subprocess.TimeoutExpired as e:
                output = e.stdout.decode(errors="replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
                output += f"\nno end after {TIMEOUT_S} s"
                status = None
            print(output, flush=True)
            if f"engine restore test ({mode}) passed" not in output or status != 0:
                problems.append(f"the {mode} run failed (exit {status})")
                break
    if not problems and "echo restored" not in fake_telnet.RECEIVED:
        problems.append(f"the game never received \"echo restored\"; it received {fake_telnet.RECEIVED!r}")
    if not problems:
        print("run_engine_restore.py: passed")
        return 0
    for problem in problems:
        print(f"run_engine_restore.py: FAILED: {problem}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
