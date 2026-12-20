#!/usr/bin/env python3
"""Sets each tracked file's modification time to that of the last commit that changed it.

A checkout stamps every file with the time it was written, and Xcode's incremental build compiles what is newer than
its last build: without this, a restored build cache recompiles every file. Needs the whole history (fetch-depth: 0).
Usage: restore-mtimes.py [<repository>]
"""

import os
import subprocess
import sys

root = sys.argv[1] if len(sys.argv) > 1 else "."
tracked = set(
    subprocess.run(["git", "-C", root, "ls-files", "-z"], check=True, capture_output=True).stdout.decode().split("\0")
)
tracked.discard("")
log = subprocess.run(
    # First parents alone, a merge's changes under its own time: a pull request's merge commit, which CI builds, would
    # otherwise give its files the times of the branch's older commits, which a build of main may have recorded
    ["git", "-C", root, "log", "--first-parent", "--diff-merges=first-parent", "--format=%x01%ct", "--name-only",
     "--no-renames", "-z"],
    check=True,
    capture_output=True,
).stdout.decode()

stamped = 0
when = 0
for field in log.split("\0"):
    field = field.lstrip("\n")
    if field.startswith("\x01"):
        when = int(field[1:])
    # The log lists the newest commit first: a file's first appearance is its last change
    elif field in tracked:
        os.utime(os.path.join(root, field), (when, when), follow_symlinks=False)
        tracked.discard(field)
        stamped += 1
        if not tracked:
            break
print(f"Stamped {stamped} files with their last commit's time; {len(tracked)} had no commit in the history")
