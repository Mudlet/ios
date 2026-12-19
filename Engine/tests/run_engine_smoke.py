#!/usr/bin/env python3
"""Runs the engine smoke test against the fake game server (fake_telnet.py), which it starts on a free port of this
machine, and checks both sides: the test's own report and its exit, and that the game received the command it sent.

usage: run_engine_smoke.py program <engine_smoke>      the test as a program of this machine (Linux)
       run_engine_smoke.py simulator <EngineSmoke.app>  the test as an app on the booted iOS simulator, which shares
                                                        this machine's network; with none booted, it boots an
                                                        iPhone of the newest iOS installed
Exits 0 when everything passed. In GitHub Actions a failure is also an ::error:: annotation with the end of the report.
"""
import json
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fake_telnet  # noqa: E402

TIMEOUT_S = 240
BUNDLE_ID = "org.mudlet.engine-smoke"


def run(cmd, **kwargs):
    print("+", " ".join(cmd), flush=True)
    return subprocess.run(cmd, **kwargs)


def ensure_booted():
    """A booted simulator, booting an iPhone of the newest iOS runtime installed if none is."""
    devices = json.loads(subprocess.run(["xcrun", "simctl", "list", "-j", "devices", "available"], check=True,
                                        stdout=subprocess.PIPE, text=True).stdout)["devices"]
    phones = []
    for runtime, listed in devices.items():
        version = runtime.rsplit(".iOS-", 1)[-1] if ".iOS-" in runtime else None
        for device in listed:
            if device["state"] == "Booted":
                print(f"simulator {device['name']} ({runtime}) is booted", flush=True)
                return
            if version and device["name"].startswith("iPhone"):
                phones.append((tuple(int(n) for n in version.split("-")), device["name"], device["udid"]))
    if not phones:
        sys.exit("run_engine_smoke.py: no iOS simulator with an iPhone is installed")
    version, name, udid = max(phones)
    print(f"booting {name}, iOS {'.'.join(map(str, version))}", flush=True)
    run(["xcrun", "simctl", "boot", udid], check=True)
    run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True, stdout=subprocess.DEVNULL)


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("program", "simulator"):
        sys.exit(__doc__)
    kind, target = sys.argv[1], os.path.abspath(sys.argv[2])
    port = fake_telnet.start_in_thread()
    print(f"fake game on 127.0.0.1:{port}", flush=True)
    with tempfile.TemporaryDirectory() as config:
        if kind == "program":
            cmd = [target, "127.0.0.1", str(port), config]
        else:
            ensure_booted()
            run(["xcrun", "simctl", "install", "booted", target], check=True)
            # --console waits for the app to exit, giving its standard output; its own status is not the app's
            cmd = ["xcrun", "simctl", "launch", "--console", "--terminate-running-process", "booted", BUNDLE_ID,
                   "127.0.0.1", str(port)]
        try:
            result = run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=TIMEOUT_S)
            output, status = result.stdout, result.returncode
        except subprocess.TimeoutExpired as e:
            output = e.stdout.decode(errors="replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
            output += f"\nno end after {TIMEOUT_S} s"
            status = None
    print(output, flush=True)

    problems = []
    passed_marker = "engine smoke test passed"
    if passed_marker not in output:
        problems.append(f"the test did not report \"{passed_marker}\"")
    if kind == "program" and status != 0:
        problems.append(f"the test exited with {status}")
    if kind == "simulator" and "EngineSmoke: passed" not in output:
        problems.append("the app did not report \"EngineSmoke: passed\"")
    if "echo smoke" not in fake_telnet.RECEIVED:
        problems.append(f"the game never received \"echo smoke\"; it received {fake_telnet.RECEIVED!r}")
    if not problems:
        print("run_engine_smoke.py: passed")
        return 0
    for problem in problems:
        print(f"run_engine_smoke.py: FAILED: {problem}")
    if os.environ.get("GITHUB_ACTIONS"):
        tail = "\n".join(output.splitlines()[-40:] + problems)
        tail = tail.replace("%", "%25").replace("\r", "").replace("\n", "%0A")
        print(f"::error title=Engine smoke test ({kind})::{tail}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
