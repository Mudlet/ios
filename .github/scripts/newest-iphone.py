"""The UDID of an iPhone simulator of the newest iOS runtime `xcrun simctl list devices available --json` lists."""
import json
import sys

devices = json.load(sys.stdin)["devices"]
runtimes = [r for r in devices if ".iOS-" in r and any(d["name"].startswith("iPhone") for d in devices[r])]
if not runtimes:
    sys.exit("no iPhone simulator")
newest = max(runtimes, key=lambda r: [int(p) for p in r.split(".iOS-")[1].split("-")])
print(next(d["udid"] for d in devices[newest] if d["name"].startswith("iPhone")))
