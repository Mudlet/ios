#!/usr/bin/env python3
"""Checks that Engine/tests/fake_telnet.py is Mudlet/android's native/tests/fake_telnet.py at the Android commit
docs/parity.md pins: the fake game is Android's, changed there first and never here. On a difference, it prints the
command that refreshes the copy, and fails.
"""
import difflib
import re
import sys
import urllib.request
from pathlib import Path

top = Path(__file__).resolve().parent.parent
copy = top / "Engine/tests/fake_telnet.py"
# Any white space between the words, as a rewrapped paragraph can put a line break among them
pin = re.search(r"checked\s+against\s+Android's\s+`main`\s+at\s+([0-9a-f]{7,40})", (top / "docs/parity.md").read_text())
if not pin:
    sys.exit("docs/parity.md names no Android commit (\"checked against Android's `main` at <commit>\")")
url = f"https://raw.githubusercontent.com/Mudlet/android/{pin[1]}/native/tests/fake_telnet.py"
try:
    with urllib.request.urlopen(url, timeout=60) as answer:
        android = answer.read().decode()
except OSError as e:
    sys.exit(f"::error::Android's fake_telnet.py could not be fetched from {url}, so it is not compared: {e}")
ours = copy.read_text()
if ours == android:
    print(f"Engine/tests/fake_telnet.py is Android's at {pin[1]}")
    sys.exit(0)
sys.stdout.writelines(difflib.unified_diff(
    android.splitlines(keepends=True), ours.splitlines(keepends=True),
    f"android/native/tests/fake_telnet.py ({pin[1]})", "ios/Engine/tests/fake_telnet.py"))
# One line: an annotation ends at the first line break
print(f"\n::error file=Engine/tests/fake_telnet.py::Engine/tests/fake_telnet.py is not Android's at {pin[1]}. The fake "
      "game is changed in Mudlet/android first (docs/architecture.md, \"The fake engine\"). Refresh the copy with: "
      f"curl -fsSL {url} -o Engine/tests/fake_telnet.py")
sys.exit(1)
