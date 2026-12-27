#!/usr/bin/env bash
# The app's lint, as CI runs it: swift-format over App/, the strings check and its tests, the translation import's
# tests, the UI test shards', the crash reader's and the lost touches', ShellCheck over App/Scripts and
# .github/scripts, actionlint over every workflow and pyflakes over .github/scripts and those scripts, and, with
# ANDROID_TRANSLATIONS set to a Mudlet/android checkout, that the import of its translations is up to date. Exits 1 if
# any finds a problem.
#
# Needs Python 3 with App/Scripts/lint-requirements.txt installed, and swift-format: with SWIFT_IMAGE set (CI sets
# swift:<version>), the one in that Docker image; else `swift format` from Xcode or a Swift 6 toolchain.
# On GitHub Actions, each finding is also an annotation.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1

status=0

# Turns `path:line[:col]: [severity:] message` lines into annotations on GitHub Actions; passes them through elsewhere
annotate() {
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    sed -E 's#^/?(src/)?([^: ]+):([0-9]+):([0-9]+:)? *((warning|error|note): )?(.*)$#::error file=\2,line=\3::\7#'
  else
    cat
  fi
}

run() {
  local name=$1
  shift
  echo "== $name"
  if ! "$@" 2>&1 | annotate; then
    echo "$name: failed"
    status=1
  fi
}

# shellcheck disable=SC2329 # called through run
swift_format() {
  if [ -n "${SWIFT_IMAGE:-}" ]; then
    docker run --rm -v "$PWD:/src" -w /src "$SWIFT_IMAGE" swift format lint --strict --recursive --parallel App
  else
    swift format lint --strict --recursive --parallel App
  fi
}

run swift-format swift_format
run "strings check tests" python3 App/Scripts/test_check_strings.py
run "translation import tests" python3 App/Scripts/test_import_android_translations.py
run "UI test shards tests" python3 App/Scripts/test_ui_test_shards.py
run "crash reader tests" python3 App/Scripts/test_read_crash.py
run "lost touches tests" python3 App/Scripts/test_lost_touches.py
run "strings check" python3 App/Scripts/check-strings.py
run licences python3 scripts/check-licences.py
run shellcheck shellcheck -f gcc App/Scripts/*.sh .github/scripts/*.sh
run actionlint actionlint .github/workflows/*.yml
# Android's translations of the same English, from a checkout at the commit android-translations.json names: so a
# string added since the last import, whose English Android has translated, fails here and not months later
if [ -n "${ANDROID_TRANSLATIONS:-}" ]; then
  run "Android's translations imported" \
    python3 App/Scripts/import-android-translations.py "$ANDROID_TRANSLATIONS" --check
fi
# The workflows' Python helpers, which a pull request changing one alone reaches through this lint
run pyflakes python3 -m pyflakes .github/scripts/*.py App/Scripts/ui-test-shards.py App/Scripts/test_ui_test_shards.py \
  App/Scripts/read-crash.py App/Scripts/test_read_crash.py App/Scripts/lost-touches.py App/Scripts/test_lost_touches.py

exit "$status"
