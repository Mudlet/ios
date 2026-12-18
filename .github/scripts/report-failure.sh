#!/usr/bin/env bash
# Puts a failed job's errors and log tail where the check run's annotations and summary carry them, as the Actions
# log API may be out of reach of whoever reads the result. Usage: report-failure.sh <where> <log>
set -u
where=$1
log=$2
[ -f "$log" ] || exit 0
grep -E 'error:|✘|\*\* TEST FAILED|failed \(' "$log" | head -n 40 | while IFS= read -r line; do
  echo "::error title=$where::${line//%/%25}"
done
tail=$(tail -n 60 "$log")
tail=${tail//'%'/'%25'}
tail=${tail//$'\n'/'%0A'}
echo "::error title=$where log tail::$tail"
{
  echo "### Failed on $where"
  echo '```'
  tail -n 100 "$log"
  echo '```'
} >> "$GITHUB_STEP_SUMMARY"
