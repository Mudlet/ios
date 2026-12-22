#!/usr/bin/env python3
"""fetch-engine.sh against a made-up checkout and a gh that answers from fixtures: which Engine run's artifact it takes,
its exit codes, and how it puts the XCFrameworks in Engine/Swift and MudletEngineInfo.plist in Engine/Info. Needs git,
jq (which gh's --jq stands for here) and unzip.

usage: python3 scripts/tests/test_fetch_engine.py
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile

SCRIPTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir)
REPO_ID = 1
FFMPEG = ["libavcodec", "libavformat", "libavutil", "libswresample", "libswscale"]

# Answers `gh api [--paginate] <url> [--jq <filter>]` from $GH_FIXTURES/<the url's path>.json, or .zip, filtered by jq;
# a missing fixture fails as gh does, with the code $GH_FAILURE gives. While <the path>.failures has lines, a call takes
# the first and fails with it as its error, after writing part of an answer, as gh does when a later page fails
FAKE_GH = r'''#!/usr/bin/env python3
import os, subprocess, sys
args = sys.argv[1:]
with open(os.environ["GH_LOG"], "a") as log:
    log.write(" ".join(args) + "\n")
assert args[0] == "api", args
jq = None
url = None
rest = args[1:]
while rest:
    arg = rest.pop(0)
    if arg == "--jq":
        jq = rest.pop(0)
    elif arg == "--paginate":
        pass
    else:
        url = arg
path = os.path.join(os.environ["GH_FIXTURES"], url.split("?")[0].replace("/", "_"))
if os.path.exists(path + ".failures"):
    with open(path + ".failures") as f:
        failures = f.read().splitlines()
    if failures:
        with open(path + ".failures", "w") as f:
            f.write("".join(line + "\n" for line in failures[1:]))
        print("part of an answer")
        sys.stderr.write(failures[0] + "\n")
        sys.exit(int(os.environ.get("GH_FAILURE", "1")))
if os.path.exists(path + ".zip"):
    with open(path + ".zip", "rb") as f:
        sys.stdout.buffer.write(f.read())
    sys.exit(0)
if not os.path.exists(path + ".json"):
    sys.stderr.write("HTTP 404: Not Found (" + url + ")\n")
    sys.exit(int(os.environ.get("GH_FAILURE", "1")))
if jq is None:
    with open(path + ".json") as f:
        sys.stdout.write(f.read())
    sys.exit(0)
with open(path + ".json") as f:
    sys.exit(subprocess.run(["jq", "-r", jq], stdin=f).returncode)
'''


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


class FetchEngine(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = os.path.realpath(self.tmp.name)
        self.repo = os.path.join(root, "repo")
        self.fixtures = os.path.join(root, "fixtures")
        self.bin = os.path.join(root, "bin")
        self.log = os.path.join(root, "gh.log")
        self.pauses = os.path.join(root, "pauses")
        os.makedirs(self.fixtures)
        os.makedirs(os.path.join(self.repo, "scripts"))
        for script in ("fetch-engine.sh", "gh-api.sh"):
            shutil.copy(os.path.join(SCRIPTS, script), os.path.join(self.repo, "scripts", script))
        write(os.path.join(self.bin, "gh"), FAKE_GH)
        os.chmod(os.path.join(self.bin, "gh"), 0o755)
        self.fake("sleep", f'echo "$1" >> "{self.pauses}"\n')
        self.dest = os.path.join(self.repo, "Engine", "Swift")
        self.package(["MudletEngineCore"] + FFMPEG)
        self.git("init", "-q")
        self.git("config", "user.email", "test@example.com")
        self.git("config", "user.name", "Test")
        self.old = self.commit("int old();\n")
        self.new = self.commit("int new_one();\n")
        self.artifacts = []
        self.runs = {}

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.repo, check=True, capture_output=True, text=True).stdout.strip()

    def package(self, frameworks):
        targets = "".join(
            f'        .binaryTarget(name: "{name}", path: "{name}.xcframework"),\n' for name in frameworks)
        write(os.path.join(self.dest, "Package.swift"), "let package = Package(\n    targets: [\n" + targets + "    ]\n)\n")

    def commit(self, header=None, readme=None):
        """A commit whose Engine/bridge's MudletBridge.h is header, or whose README is readme; returns its sha"""
        if header is not None:
            write(os.path.join(self.repo, "Engine", "bridge", "MudletBridge.h"), header)
            write(os.path.join(self.repo, "Engine", "bridge", "module.modulemap"), "module MudletBridge {}\n")
        if readme is not None:
            write(os.path.join(self.repo, "README"), readme)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "a commit")
        return self.git("rev-parse", "HEAD")

    def bridge(self, sha):
        return {
            name: self.git("show", f"{sha}:Engine/bridge/{name}") + "\n"
            for name in ("MudletBridge.h", "module.modulemap")}

    def run_at(self, run, sha, created, package="success", fork=False, path=".github/workflows/engine.yml",
               branch="main", headers=None, layout=None, expired=False, job="package", info=True):
        """An Engine run at sha, its job job's conclusion, and its artifact, id run * 10"""
        self.artifacts.append({
            "id": run * 10, "expired": expired, "created_at": created,
            "workflow_run": {
                "id": run, "head_sha": sha, "head_branch": branch, "repository_id": REPO_ID,
                "head_repository_id": REPO_ID + 1 if fork else REPO_ID}})
        self.fixture(f"repos/Mudlet/ios/actions/runs/{run}", {"path": path, "created_at": created})
        self.fixture(f"repos/Mudlet/ios/actions/runs/{run}/jobs",
                     {"jobs": [{"name": "lint", "conclusion": "failure"}, {"name": job, "conclusion": package}]})
        self.zip(run * 10, self.bridge(sha) if headers is None else headers, layout, info)

    def fixture(self, url, value):
        with open(os.path.join(self.fixtures, url.replace("/", "_") + ".json"), "w") as f:
            json.dump(value, f)

    def zip(self, artifact, headers, layout=None, info=True):
        """The artifact: every framework of Package.swift by name, or as layout lists them, and unless info is False
        MudletEngineInfo.plist, whose text is the artifact's id; "single" is MudletEngineCore's folder's contents alone,
        as upload-artifact stores a single folder"""
        frameworks = layout or ["MudletEngineCore"] + FFMPEG
        path = os.path.join(self.fixtures, f"repos_Mudlet_ios_actions_artifacts_{artifact}_zip.zip")
        with zipfile.ZipFile(path, "w") as z:
            for framework in frameworks:
                single = framework == "single"
                top = "" if single else f"{framework}.xcframework/"
                z.writestr(top + "Info.plist", f"{artifact}\n")
                if single or framework == "MudletEngineCore":
                    for name, text in headers.items():
                        z.writestr(f"{top}ios-arm64/Headers/{name}", text)
                else:
                    z.writestr(f"{top}ios-arm64/{framework}.framework/{framework}", "")
            if info and "single" not in frameworks:
                z.writestr("MudletEngineInfo.plist", f"{artifact}\n")

    def fetch(self, *args, env=None):
        self.fixture("repos/Mudlet/ios/actions/artifacts", {"artifacts": self.artifacts})
        environment = dict(os.environ, PATH=self.bin + os.pathsep + os.environ["PATH"], GH_FIXTURES=self.fixtures,
                           GH_LOG=self.log, **(env or {}))
        return subprocess.run(["bash", os.path.join(self.repo, "scripts", "fetch-engine.sh"), *args],
                              capture_output=True, text=True, env=environment)

    def fake(self, tool, script):
        """tool on the script's PATH as the bash script given, which reaches the real one as $REAL"""
        real = shutil.which(tool)
        write(os.path.join(self.bin, tool), f"#!/usr/bin/env bash\nREAL={real}\n{script}")
        os.chmod(os.path.join(self.bin, tool), 0o755)

    def installed(self):
        return sorted(name for name in os.listdir(self.dest) if name.endswith(".xcframework"))

    def info(self):
        """MudletEngineInfo.plist's text in Engine/Info, or None"""
        path = os.path.join(self.repo, "Engine", "Info", "MudletEngineInfo.plist")
        if not os.path.exists(path):
            return None
        with open(path) as f:
            return f.read().strip()

    def plist(self, framework="MudletEngineCore"):
        with open(os.path.join(self.dest, f"{framework}.xcframework", "Info.plist")) as f:
            return f.read().strip()

    def test_the_newest_run_of_this_bridge_is_taken(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.run_at(2, self.new, "2026-01-02T00:00:00Z")
        result = self.fetch("--check")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), self.new)
        result = self.fetch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.plist(), "20")
        self.assertEqual(self.installed(), sorted(f"{name}.xcframework" for name in ["MudletEngineCore"] + FFMPEG))
        self.assertEqual(self.info(), "20")
        self.assertIn("Engine/Info/MudletEngineInfo.plist", result.stdout)

    def test_an_artifact_without_the_engine_info_leaves_none_from_an_older_engine(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.assertEqual(self.fetch().returncode, 0)
        self.assertEqual(self.info(), "10")
        self.run_at(2, self.new, "2026-01-02T00:00:00Z", info=False)
        result = self.fetch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.plist(), "20")
        self.assertIsNone(self.info())
        self.assertIn("MudletEngineInfo.plist", result.stderr)
        self.assertIn("xcodegen generate", result.stderr)

    def test_a_forks_run_of_a_branch_it_named_main_is_passed_over(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.run_at(2, self.new, "2026-01-02T00:00:00Z", fork=True)
        self.assertEqual(self.fetch().returncode, 0)
        self.assertEqual(self.plist(), "10")

    def test_only_a_run_whose_package_job_passed_is_taken(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.run_at(2, self.new, "2026-01-02T00:00:00Z", package="failure")
        self.run_at(3, self.new, "2026-01-03T00:00:00Z", package=None)
        self.run_at(4, self.new, "2026-01-04T00:00:00Z", path=".github/workflows/app.yml")
        self.assertEqual(self.fetch().returncode, 0)
        self.assertEqual(self.plist(), "10")

    def test_a_run_at_a_commit_of_another_bridge_or_one_the_clone_lacks_is_passed_over(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.run_at(2, self.old, "2026-01-02T00:00:00Z")
        self.run_at(3, "f" * 40, "2026-01-03T00:00:00Z", headers=self.bridge(self.new))
        result = self.fetch("--check")
        self.assertEqual(result.stdout.strip(), self.new, result.stderr)

    def test_a_commit_given_is_taken_and_one_without_an_engine_falls_back_to_the_newest_said(self):
        later = self.commit(readme="later\n")
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.run_at(2, later, "2026-01-02T00:00:00Z")
        result = self.fetch("--check", "main", self.new)
        self.assertEqual(result.stdout.strip(), self.new, result.stderr)
        self.assertNotIn("No Engine run at", result.stderr)
        unbuilt = self.commit(readme="unbuilt\n")
        result = self.fetch("--check", "main", unbuilt)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), later)
        self.assertIn(f"No Engine run at {unbuilt}", result.stderr)
        self.assertIn(f"built at {later}", result.stderr)

    def test_an_expired_artifact_is_passed_over(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.run_at(2, self.new, "2026-01-02T00:00:00Z", expired=True)
        self.assertEqual(self.fetch().returncode, 0)
        self.assertEqual(self.plist(), "10")

    def test_outside_a_git_checkout_the_headers_decide(self):
        self.run_at(1, "f" * 40, "2026-01-01T00:00:00Z", headers=self.bridge(self.new))
        shutil.rmtree(os.path.join(self.repo, ".git"))
        result = self.fetch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.plist(), "10")
        self.run_at(2, "e" * 40, "2026-01-02T00:00:00Z", headers={
            "MudletBridge.h": "int old();\n", "module.modulemap": "module MudletBridge {}\n"})
        result = self.fetch()
        self.assertEqual(result.returncode, 3, result.stderr)
        self.assertEqual(self.plist(), "10")

    def test_a_git_that_cannot_compare_the_bridge_is_exit_1(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.fake("git", '[ "$1" = diff ] && exit 128\nexec "$REAL" "$@"\n')
        result = self.fetch("--check")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("could not compare", result.stderr)

    def test_no_engine_at_all_or_none_of_this_bridge_is_exit_3(self):
        result = self.fetch()
        self.assertEqual(result.returncode, 3, result.stderr)
        self.run_at(1, self.old, "2026-01-01T00:00:00Z")
        result = self.fetch()
        self.assertEqual(result.returncode, 3, result.stderr)
        self.assertIn("No engine of this checkout's", result.stderr)

    def test_runs_without_a_package_job_are_exit_1_as_an_engine_yml_this_no_longer_reads(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z", job="build")
        self.run_at(2, self.new, "2026-01-02T00:00:00Z", job="build", package="failure")
        result = self.fetch("--check")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("none has a job named package", result.stderr)

    def test_headers_other_than_the_checkouts_are_exit_3_and_change_nothing(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z", headers=self.bridge(self.old))
        result = self.fetch()
        self.assertEqual(result.returncode, 3, result.stderr)
        self.assertEqual(self.installed(), [])

    def test_a_failure_of_gh_is_exit_1_whatever_its_own_code(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        os.remove(os.path.join(self.fixtures, "repos_Mudlet_ios_actions_runs_1_jobs.json"))
        result = self.fetch(env={"GH_FAILURE": "3"})
        self.assertEqual(result.returncode, 1, result.stderr)

    def failing(self, url, *errors):
        """gh's next calls of url fail, one with each error"""
        write(os.path.join(self.fixtures, url.replace("/", "_") + ".failures"), "".join(f"{e}\n" for e in errors))

    def paused(self):
        """The seconds the script waited, each pause"""
        if not os.path.exists(self.pauses):
            return []
        with open(self.pauses) as f:
            return [int(line) for line in f]

    def calls(self, url):
        with open(self.log) as f:
            return sum(url in line.replace("?", " ").split() for line in f)

    def test_a_call_github_fails_for_a_moment_is_tried_again(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        runs = "repos/Mudlet/ios/actions"
        unavailable = "gh: No server is currently available to service your request. (HTTP 503)"
        self.failing(f"{runs}/artifacts", unavailable, "gh: HTTP 502")
        self.failing(f"{runs}/runs/1", 'Get "https://api.github.com/": dial tcp: lookup api.github.com: i/o timeout')
        self.failing(f"{runs}/runs/1/jobs", "error connecting to api.github.com")
        self.failing(f"{runs}/artifacts/10/zip", "unexpected EOF")
        result = self.fetch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.plist(), "10")
        self.assertEqual(self.paused(), [4, 8, 4, 4, 4])
        self.assertIn(unavailable, result.stderr)

    def test_a_call_github_keeps_failing_is_exit_1_after_a_minute_of_growing_pauses(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.failing("repos/Mudlet/ios/actions/runs/1", *["gh: HTTP 503"] * 9)
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.paused(), [4, 8, 16, 32])
        self.assertEqual(self.calls("repos/Mudlet/ios/actions/runs/1"), 5)
        self.assertTrue(result.stderr.endswith(
            "gh: HTTP 503\ngh api repos/Mudlet/ios/actions/runs/1 failed\n"), result.stderr)

    def test_what_another_try_would_not_mend_fails_at_once(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        url = "repos/Mudlet/ios/actions/runs/1"
        for error, code in (("gh: Not Found (HTTP 404)", "1"),
                            ("gh: Resource not accessible by integration (HTTP 403)", "1"),
                            ("gh: HTTP 401", "1"),
                            ("To get started with GitHub CLI, please run:  gh auth login", "4")):
            with self.subTest(error):
                self.failing(url, error)
                before = self.calls(url) if os.path.exists(self.log) else 0
                result = self.fetch(env={"GH_FAILURE": code})
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn(error, result.stderr)
                self.assertEqual(self.calls(url) - before, 1)
                self.assertEqual(self.paused(), [])

    def test_an_artifact_unzip_cannot_unpack_is_exit_1_whatever_its_own_code(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        path = os.path.join(self.fixtures, "repos_Mudlet_ios_actions_artifacts_10_zip.zip")
        with open(path, "rb") as f:
            data = bytearray(f.read())
        # A central directory's size past the file's end, which unzip fails with its 3
        end = data.rfind(b"PK\x05\x06")
        data[end + 12:end + 16] = b"\x05" * 4
        with open(path, "wb") as f:
            f.write(data)
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Could not unpack", result.stderr)
        self.assertEqual(self.installed(), [])

    def test_a_cmp_that_cannot_compare_the_headers_is_exit_1(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.fake("cmp", "exit 2\n")
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Could not compare", result.stderr)
        self.assertEqual(self.installed(), [])

    def test_a_missing_package_swift_is_named(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        os.remove(os.path.join(self.dest, "Package.swift"))
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Could not read Engine/Swift/Package.swift", result.stderr)
        self.assertEqual(self.installed(), [])

    def test_a_fallback_on_ci_is_a_warning_there(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        unbuilt = self.commit(readme="unbuilt\n")
        result = self.fetch("--check", "main", unbuilt, env={"GITHUB_ACTIONS": "true"})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"::warning::No Engine run at {unbuilt}", result.stderr)
        result = self.fetch("--check", "main", unbuilt, env={"GITHUB_ACTIONS": ""})
        self.assertNotIn("::warning::", result.stderr)

    def test_an_artifact_of_a_single_folder_is_mudlet_engine_core(self):
        self.package(["MudletEngineCore"])
        self.git("commit", "-qam", "MudletEngineCore alone")
        self.run_at(1, self.new, "2026-01-01T00:00:00Z", layout=["single"])
        result = self.fetch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.installed(), ["MudletEngineCore.xcframework"])
        self.assertEqual(self.plist(), "10")

    def test_an_artifact_without_the_bridges_header_is_malformed(self):
        headers = self.bridge(self.new)
        del headers["MudletBridge.h"]
        self.run_at(1, self.new, "2026-01-01T00:00:00Z", headers=headers)
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("malformed", result.stderr)

    def test_an_artifact_without_a_framework_package_swift_takes_is_malformed_and_changes_nothing(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.assertEqual(self.fetch().returncode, 0)
        self.run_at(2, self.new, "2026-01-02T00:00:00Z", layout=["MudletEngineCore"] + FFMPEG[1:])
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("libavcodec.xcframework", result.stderr)
        self.assertEqual(self.plist(), "10")
        self.assertEqual(self.plist("libavcodec"), "10")

    def test_a_package_swift_whose_targets_are_wrapped_is_read(self):
        write(os.path.join(self.dest, "Package.swift"), "let package = Package(targets: [\n" + "".join(
            f'    .binaryTarget(\n        name: "{name}",\n        path: "{name}.xcframework"\n    ),\n'
            for name in ["MudletEngineCore"] + FFMPEG) + "])\n")
        self.run_at(1, self.new, "2026-01-01T00:00:00Z", layout=["MudletEngineCore"] + FFMPEG[1:])
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("lacks libavcodec.xcframework", result.stderr)

    def test_a_package_swift_with_no_target_read_is_refused(self):
        write(os.path.join(self.dest, "Package.swift"), "let package = Package(targets: binaryTargets)\n")
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Found no .binaryTarget", result.stderr)
        self.assertEqual(self.installed(), [])

    def test_a_framework_the_artifact_lacks_is_removed(self):
        os.makedirs(os.path.join(self.dest, "libavdevice.xcframework"))
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.assertEqual(self.fetch().returncode, 0)
        self.assertNotIn("libavdevice.xcframework", self.installed())
        self.assertEqual(self.installed(), sorted(f"{name}.xcframework" for name in ["MudletEngineCore"] + FFMPEG))

    def test_a_move_that_fails_puts_back_the_engine_there(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.assertEqual(self.fetch().returncode, 0)
        os.makedirs(os.path.join(self.dest, "libavdevice.xcframework"))
        before = self.installed()
        # A mv that fails as it moves the new engine into Engine/Swift, after moving its first framework
        write(os.path.join(self.bin, "mv"), '''#!/usr/bin/env bash
if [ "${*: -1}" = Engine/Swift/ ] && [[ "$1" == */new/* ]]; then
    /bin/mv "$1" Engine/Swift/
    exit 1
fi
exec /bin/mv "$@"
''')
        os.chmod(os.path.join(self.bin, "mv"), 0o755)
        self.run_at(2, self.new, "2026-01-02T00:00:00Z")
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.installed(), before)
        self.assertEqual(self.plist(), "10")
        self.assertEqual(self.plist("libswscale"), "10")
        self.assertEqual(self.info(), "10")
        self.assertFalse([name for name in os.listdir(self.dest) if name.startswith(".fetch-engine")])

    def test_engine_info_that_cannot_be_put_in_place_leaves_none(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.assertEqual(self.fetch().returncode, 0)
        self.fake("mv", '[ "${*: -1}" = Engine/Info/ ] && exit 1\nexec "$REAL" "$@"\n')
        self.run_at(2, self.new, "2026-01-02T00:00:00Z")
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Could not put the engine's MudletEngineInfo.plist", result.stderr)
        self.assertEqual(self.plist(), "20")
        self.assertIsNone(self.info())

    def test_a_put_back_that_fails_keeps_the_old_engine_and_says_where(self):
        self.run_at(1, self.new, "2026-01-01T00:00:00Z")
        self.assertEqual(self.fetch().returncode, 0)
        # The move of the new engine fails after its first framework, and so does every move putting back the old
        self.fake("mv", '''if [ "${*: -1}" = Engine/Swift/ ] && [[ "$1" == */new/* ]]; then
    "$REAL" "$1" Engine/Swift/
    exit 1
fi
if [ "${*: -1}" = Engine/Swift/ ] && [[ "$1" == */old/* ]]; then
    exit 1
fi
exec "$REAL" "$@"
''')
        self.run_at(2, self.new, "2026-01-02T00:00:00Z")
        result = self.fetch()
        self.assertEqual(result.returncode, 1, result.stderr)
        stages = [name for name in os.listdir(self.dest) if name.startswith(".fetch-engine")]
        self.assertEqual(len(stages), 1, result.stderr)
        kept = os.path.join(self.dest, stages[0], "old")
        self.assertIn(kept, result.stderr)
        with open(os.path.join(kept, "MudletEngineCore.xcframework", "Info.plist")) as f:
            self.assertEqual(f.read().strip(), "10")


if __name__ == "__main__":
    if not all(shutil.which(tool) for tool in ("git", "jq", "unzip")):
        sys.exit("needs git, jq and unzip")
    unittest.main()
