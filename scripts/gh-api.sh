#!/usr/bin/env bash
# gh api, tried again when GitHub or the way to it fails for a moment, so that one 503 does not end a CI job:
#   scripts/gh-api.sh [--paginate] <url> [--jq <filter>]      # gh api's own arguments, and its output
# A server's error (5xx), a lost connection or an answer gh could not read is tried again four times, a minute of
# pauses in all. What another try would not mend fails at once: an answer of 4xx (nothing there, no access), gh not
# signed in, or no gh. Exits with gh's own code, its last error on stderr.
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for pause in 4 8 16 32 none; do
    status=0
    # Held back until it is whole: a try that fails may have written some pages of --paginate, or part of a file
    gh api "$@" > "$work/out" 2> "$work/error" || status=$?
    if [ "$status" = 0 ]; then
        cat "$work/error" >&2
        cat "$work/out"
        exit 0
    fi
    # 4 is gh's code when it is not signed in, 127 the shell's when there is no gh. gh ends an answer's error with
    # (HTTP <status>), or gives HTTP <status> alone
    if [ "$pause" = none ] || [ "$status" = 4 ] || [ "$status" = 127 ] \
        || grep -Eq 'HTTP 4[0-9][0-9]' "$work/error"; then
        cat "$work/error" >&2
        exit "$status"
    fi
    echo "gh api failed, trying again in $pause seconds: $(tr '\n' ' ' < "$work/error")" >&2
    sleep "$pause"
done
