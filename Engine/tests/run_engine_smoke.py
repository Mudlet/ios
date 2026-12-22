#!/usr/bin/env python3
"""Runs the engine smoke test against the fake game server (fake_telnet.py), which it starts on a free port of this
machine, and again over TLS with a self-signed certificate made for the run (which needs the openssl command) on
another, with Engine/tests/sounds served over HTTP on a third for the game's sound, and checks both sides: the test's
own report and its exit, that the game received the command it sent, that the engine fetched the sound the game sent,
and, when the test tried TLS, that the engine refused the secure game's certificate: OpenSSL fails the handshake, while
Apple's Secure Transport completes it and then closes without sending anything.

usage: run_engine_smoke.py program <engine_smoke>      the test as a program of this machine (Linux)
       run_engine_smoke.py simulator <EngineSmoke.app>  the test as an app on the booted iOS simulator, which shares
                                                        this machine's network; with none booted, it boots an
                                                        iPhone of the newest iOS installed
Exits 0 when everything passed. In GitHub Actions a failure is also an ::error:: annotation with the end of the report.
"""
import functools
import http.server
import json
import ssl
import os
import signal
import subprocess
import sys
import tempfile
import threading

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fake_telnet  # noqa: E402

TIMEOUT_S = 240
BUNDLE_ID = "org.mudlet.engine-smoke"
# tone.ogg there is Mudlet/android's native/tests/sounds/tone.ogg, one second of a 440 Hz tone, the same bytes as
# ffmpeg -f lavfi -i sine=frequency=440:sample_rate=22050:duration=1 -ac 1 -map_metadata -1 -fflags +bitexact
#     -flags:a +bitexact -c:a libvorbis -q:a 0 tone.ogg
# makes, so that no runner needs ffmpeg
SOUNDS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sounds")
# Every path the engine fetched from SOUNDS
FETCHED = []


def run(cmd, **kwargs):
    print("+", " ".join(cmd), flush=True)
    try:
        return subprocess.run(cmd, **kwargs)
    finally:
        # A command may leave the output it shares with this script non-blocking: a report longer than the pipe holds
        # then ends this script partway, saying neither how the test ended nor what failed
        for stream in (sys.stdout, sys.stderr):
            os.set_blocking(stream.fileno(), True)


def ending(status):
    """How a program ended, from subprocess's returncode, or None for one stopped at TIMEOUT_S."""
    if status is None:
        return f"was stopped, not having ended after {TIMEOUT_S} s"
    if status >= 0:
        return f"exited with {status}"
    try:
        return f"was ended by {signal.Signals(-status).name}"
    except ValueError:
        return f"was ended by signal {-status}"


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


def self_signed_context(folder):
    """A TLS server context with a new self-signed certificate, as many games have; its key stays in folder."""
    key, cert = os.path.join(folder, "game.key"), os.path.join(folder, "game.crt")
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=localhost",
                    "-keyout", key, "-out", cert], check=True, capture_output=True)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    return ctx


class SoundHandler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        FETCHED.append(self.path)
        super().do_GET()


def serve_sounds():
    """Serves SOUNDS on a free port of this machine, which the simulator shares, and returns the port."""
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(SoundHandler, directory=SOUNDS))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server.server_address[1]


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("program", "simulator"):
        sys.exit(__doc__)
    kind, target = sys.argv[1], os.path.abspath(sys.argv[2])
    port = fake_telnet.start_in_thread()
    print(f"fake game on 127.0.0.1:{port}", flush=True)
    with tempfile.TemporaryDirectory() as keys:
        tls_port = fake_telnet.start_in_thread(tls=self_signed_context(keys))
    print(f"fake game over TLS, its certificate self-signed, on 127.0.0.1:{tls_port}", flush=True)
    sound_port = serve_sounds()
    print(f"the game's sounds on http://127.0.0.1:{sound_port}", flush=True)
    with tempfile.TemporaryDirectory() as config:
        if kind == "program":
            cmd = [target, "127.0.0.1", str(port), config, str(tls_port), str(sound_port)]
        else:
            ensure_booted()
            run(["xcrun", "simctl", "install", "booted", target], check=True)
            # --console waits for the app to exit, giving its standard output; its own status is not the app's
            cmd = ["xcrun", "simctl", "launch", "--console", "--terminate-running-process", "booted", BUNDLE_ID,
                   "127.0.0.1", str(port), str(tls_port), str(sound_port)]
        try:
            result = run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=TIMEOUT_S)
            output, status = result.stdout, result.returncode
        except subprocess.TimeoutExpired as e:
            output = e.stdout.decode(errors="replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
            status = None
    print(output, flush=True)
    # The simulator's launch does not give the app's own status, which the app's report has
    ended = ("the test " if kind == "program" else "simctl launch ") + ending(status)
    print(f"run_engine_smoke.py: {ended}", flush=True)

    problems = []
    passed_marker = "engine smoke test passed"
    if passed_marker not in output:
        problems.append(f"the test did not report \"{passed_marker}\"")
    if status is None or (kind == "program" and status != 0):
        problems.append(ended)
    if kind == "simulator" and "EngineSmoke: passed" not in output:
        problems.append("the app did not report \"EngineSmoke: passed\"")
    if "echo smoke" not in fake_telnet.RECEIVED:
        problems.append(f"the game never received \"echo smoke\"; it received {fake_telnet.RECEIVED!r}")
    # LiveEngineSmoke plays no sound; EngineSmoke asks the game for one, which the engine then fetches
    if any("Client.Media.Play" in line for line in fake_telnet.RECEIVED) and "/tone.ogg" not in FETCHED:
        problems.append(f"the game sent its sound, but the engine never fetched it; it fetched {FETCHED!r}")
    # LiveEngineSmoke takes the TLS port but makes no TLS checks; EngineSmoke reports opening its secure profile
    tried_tls = "openProfile Secure" in output
    refused = [h for h in fake_telnet.TLS_HANDSHAKES if h[0] == "failed" or h[2] == 0]
    if tried_tls and (len(fake_telnet.TLS_HANDSHAKES) != 1 or not refused):
        problems.append(f"the secure game did not see one connection refused: {fake_telnet.TLS_HANDSHAKES!r}")
    elif tried_tls:
        print(f"the secure game saw the connection refused: {fake_telnet.TLS_HANDSHAKES[0]!r}", flush=True)
    if not problems:
        print("run_engine_smoke.py: passed", flush=True)
        return 0
    for problem in problems:
        print(f"run_engine_smoke.py: FAILED: {problem}", flush=True)
    if os.environ.get("GITHUB_ACTIONS"):
        tail = "\n".join(output.splitlines()[-40:] + problems)
        tail = tail.replace("%", "%25").replace("\r", "").replace("\n", "%0A")
        print(f"::error title=Engine smoke test ({kind})::{tail}", flush=True)
    return 1


if __name__ == "__main__":
    sys.exit(main())
