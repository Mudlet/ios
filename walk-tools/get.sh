#!/bin/bash
# get.sh <run>: its screenshots and results into walk/
cd /home/user/tools; gh api repos/Mudlet/ios/actions/runs/$1/artifacts --jq '.artifacts[]|"\(.id) \(.name)"' > arts; rm -rf walk; mkdir walk
for n in app-screenshots app-test-results app-build-log; do id=$(grep " $n$" arts | cut -d' ' -f1); [ -n "$id" ] || continue; mkdir walk/$n; (gh api repos/Mudlet/ios/actions/artifacts/$id/zip > walk/$n.zip && unzip -qo walk/$n.zip -d walk/$n) & done; wait
L=$(ls walk/app-test-results/build/*.log | grep -E "/(iphone|ipad).log" | head -1); [ -f $L ] && grep -nE "recorded an issue|: error: -\[|Test Case.*(failed|passed)|Test run with|✘ Suite" $L | cut -c1-420 && grep -h "WALK " $L | sort -u | cut -c1-500
[ -d walk/app-build-log ] && grep -rhE "error:" walk/app-build-log | sort -u | head
ls walk/app-screenshots/*/*.png 2>/dev/null | xargs -d '\n' -n1 basename | cut -c1-44
