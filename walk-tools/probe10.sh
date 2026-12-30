#!/bin/bash
# probe10.sh "<ids>": origin/main on the smallest iPhone with the first half hour's walk
set -e
cd /home/user/ios-try; git fetch -q origin main; git checkout -q -f -B claude/script-walk-probe "${2:-origin/main}"
git apply --index /tmp/walkfolder.diff
sed -i '/UIView.setAnimationsEnabled(false)/s/false/true/' App/Sources/MudletApp.swift
python3 /home/user/tools/port_probe.py
cp /home/user/tools/SmallWalkUITests.swift App/UITests/
python3 - <<'P'
f='App/Scripts/ci-test.sh'; s=open(f).read()
s=s.replace('allowance 900','allowance 9000')
a='# This order: '
m='simulator=$(python3 -c '
assert s.count(m)==1
s=s.replace(m,'''xcrun simctl list devicetypes | grep iPhone
xcrun simctl create Small "iPhone SE (3rd generation)" "$(xcrun simctl list runtimes -j | python3 -c "import json,sys; print([r['identifier'] for r in json.load(sys.stdin)['runtimes'] if r['identifier'].endswith('iOS-26-5')][0])")"
destination=$(printf '%s' "$destination" | sed 's/name=[^,]*/name=Small/')
echo "on $destination"
'''+m)
q='''  xcodebuild test-without-building -project'''
assert q in s
s=s.replace(q,'''  (for n in $(seq -w 1 220); do sleep 30; date > "build/$into-sample-$n.log"; sample Mudlet 4 -mayDie >> "build/$into-sample-$n.log" 2>&1 || true; done) > /dev/null 2>&1 &
  local sampler=$!
'''+q).replace('''  stop_touches
  if [ -d''','''  kill "$sampler" 2> /dev/null || true
  stop_touches
  if [ -d''')
b='  xcrun simctl bootstatus "$simulator" -b > /dev/null\n'
assert s.count(b)==1
s=s.replace(b,b+'  xcrun simctl ui "$simulator" appearance dark; xcrun simctl spawn "$simulator" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true; xcrun simctl ui "$simulator" appearance\n')
open(f,'w').write(s)
P
bash -n App/Scripts/ci-test.sh
/home/user/tools/swift64/usr/bin/swiftc -frontend -parse App/UITests/*.swift
git add App; git diff --cached --stat; git commit -qm "Probe: small"; git push -q --force-with-lease origin claude/script-walk-probe 2>&1 | grep -v remote || true
gh api -X POST repos/Mudlet/ios/actions/workflows/app.yml/dispatches -f ref=claude/script-walk-probe -f "inputs[only-testing]=$1" -f "inputs[device]=iphone"; sleep 8
gh api 'repos/Mudlet/ios/actions/workflows/app.yml/runs?branch=claude/script-walk-probe&per_page=1' --jq '.workflow_runs[]|"\(.id) \(.status)"'
