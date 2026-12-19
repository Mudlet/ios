#!/usr/bin/env python3
"""Writes MudletEngineInfo.plist, which the app bundles to say which Mudlet its engine is (MudletCore's EngineInfo):
MudletVersion, the version as desktop Mudlet shows it, its APP_VERSION and then the build's APP_BUILD ("-dev-<sha>"
unless MUDLET_VERSION_BUILD set it otherwise), and MudletCommit, the commit built in full: the checkout's, or
$BUILD_COMMIT's when set, as for Mudlet's own GIT_SHA1, which must be the one APP_BUILD names. Run after the
configure of <mudlet-build>, which sets APP_BUILD in its cache.

usage: write-engine-info.py <mudlet-source> <mudlet-build> <plist>
"""
import os
import plistlib
import re
import subprocess
import sys


def fail(message):
    sys.exit(f"write-engine-info.py: {message}")


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    source, build, plist = sys.argv[1:]
    with open(os.path.join(source, "CMakeLists.txt")) as f:
        version = re.search(r"^\s*set\(\s*APP_VERSION\s+([^\s)]+)\s*\)", f.read(), re.M)
    if not version:
        fail(f"no set(APP_VERSION ...) in {source}/CMakeLists.txt: has Mudlet moved its version?")
    # The cache keeps an empty APP_BUILD, a release's, as "APP_BUILD:STRING="
    with open(os.path.join(build, "CMakeCache.txt")) as f:
        build_suffix = re.search(r"^APP_BUILD:[A-Z]+=(.*)$", f.read(), re.M)
    if not build_suffix:
        fail(f"no APP_BUILD in {build}/CMakeCache.txt: was it configured from {source}?")
    # Mudlet's own rule for its GIT_SHA1, which APP_BUILD ends with: $BUILD_COMMIT when set, as Mudlet's CI sets it to
    # a pull request's commit where the checkout is the merge commit, else the checkout's
    named = os.environ.get("BUILD_COMMIT", "").lower() or "HEAD"
    try:
        commit = subprocess.run(["git", "-C", source, "rev-parse", "--verify", "--quiet", f"{named}^{{commit}}"],
                                check=True, capture_output=True, text=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError) as error:
        fail(f"could not read the commit {named} of {source}: {error}")
    built = re.search(r"-([0-9a-f]{7,40})$", build_suffix.group(1).strip())
    if built and not commit.startswith(built.group(1)):
        fail(f"{build} was configured at Mudlet's {built.group(1)} (APP_BUILD), not {commit}: configure it again")
    info = {"MudletVersion": version.group(1) + build_suffix.group(1).strip(), "MudletCommit": commit}
    with open(plist, "wb") as f:
        plistlib.dump(info, f)
    print(f"wrote {plist}: Mudlet {info['MudletVersion']} at {commit}")


if __name__ == "__main__":
    main()
