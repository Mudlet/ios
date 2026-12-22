#!/usr/bin/env python3
"""Throwaway: runs the engine's smoke app until it crashes or time is up, and keeps what says where."""
import glob, json, os, re, shutil, subprocess, sys, time
APP = "build-engine/tests/EngineSmoke.app"
KEPT = os.path.expanduser("~/Library/Logs/DiagnosticReports/EngineSmoke-*.ips")
os.makedirs("crash", exist_ok=True)
subprocess.run(["xcrun", "dsymutil", f"{APP}/EngineSmoke", "-o", "crash/EngineSmoke.dSYM"])
env = {**os.environ, "SIMCTL_CHILD_PROBE_LOOPS": "20"}
env.pop("GITHUB_STEP_SUMMARY", None)
end, run, said = time.time() + 40 * 60, 0, []
crashed = False
while time.time() < end and not crashed:
    run += 1
    out = subprocess.run([sys.executable, "Engine/tests/run_engine_smoke.py", "simulator", APP], env=env, text=True,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, errors="replace").stdout
    open(f"crash/run-{run}.log", "w").write(out)
    steps = re.findall(r"^probe \d+: .*", out, re.M)
    crashed = "the app crashed:" in out or "kept no crash report" in out
    failed = re.findall(r"^FAILED: .*", out, re.M)[:5]
    said.append(f"run {run}: {'DIED' if crashed else 'ended by itself'}, last step: {steps[-1] if steps else 'before the loop'} {failed}")
    print(said[-1], flush=True)
frames = []
for path in glob.glob(KEPT):
    shutil.copy(path, "crash")
    with open(path) as file:
        file.readline()
        report = json.load(file)
    images = report["usedImages"]
    frames.append(json.dumps({key: report.get(key) for key in ("exception", "termination", "asi")}))
    for number, thread in enumerate(report["threads"]):
        frames.append(f"thread {number} {thread.get('name') or thread.get('queue') or ''}{' CRASHED' if thread.get('triggered') else ''}")
        for frame in thread["frames"][:50]:
            image = images[frame["imageIndex"]]
            where = frame.get("symbol", hex(frame["imageOffset"]))
            if image.get("name") == "EngineSmoke":
                where = subprocess.run(["xcrun", "atos", "-arch", "x86_64", "-o",
                                        "crash/EngineSmoke.dSYM/Contents/Resources/DWARF/EngineSmoke", "-l", hex(image["base"]),
                                        hex(image["base"] + frame["imageOffset"])], stdout=subprocess.PIPE, text=True).stdout.strip()
            frames.append(f"  {image.get('name', '?')}  {where}")
tail = open(f"crash/run-{run}.log").read().splitlines()[-120:] if crashed else []
text = "\n".join(["### The smoke app over and over", "", "````", *said, "", *frames, "", *tail, "````", ""])
open("crash/summary.txt", "w").write(text)
with open(os.environ.get("GITHUB_STEP_SUMMARY", os.devnull), "a") as file:
    file.write(text[:900000])
print(text)
