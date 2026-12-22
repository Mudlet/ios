#!/usr/bin/env bash
# Fetches the engine the app builds against, CI's mudlet-engine-xcframework artifact from the newest run of the Engine
# workflow on a branch whose package job passed, or from its run at a commit when one is given and kept, else the newest
# with a warning, and unpacks it into Engine/Swift, where Engine/Swift/Package.swift takes it from, and the artifact's
# MudletEngineInfo.plist, the Mudlet the engine was built from, into Engine/Info, where project.yml takes it from:
#   scripts/fetch-engine.sh [--check] [branch [commit]]      # main if no branch is given
# Only an engine of this checkout's bridge will do: one built from another would fail the app's build, or worse, link
# and misread the calls. In a git checkout, runs at commits whose Engine/bridge folder differs from the checkout's in
# any tracked file, or that the clone lacks, are passed over. Each XCFramework of the run taken then replaces the ones
# there once the artifact's MudletBridge.h and module.modulemap are found to be Engine/bridge's, those the artifact
# lacks removed, as is an older engine's MudletEngineInfo.plist when the artifact has none; a swap that fails puts back
# the old ones, or where that fails too, says where they were left. With --check it only prints the commit of the run
# it would take, before the headers are compared. Exits 3 when no engine of this bridge has been kept, as until the
# Engine run of a change to the bridge has passed, or when the one taken has other headers than the checkout's, 0 once
# done, and on any other failure with another code: gh's and unzip's own become 1. A call GitHub fails for a moment is
# tried again (scripts/gh-api.sh). Needs gh, signed in with read access to the repository's Actions (or GH_TOKEN, as on
# CI), unzip, and in a git checkout the commits the runs were at (a clone with its history, not a shallow one).
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1

check=false
if [ "${1:-}" = --check ]; then
    check=true
    shift
fi
branch=${1:-main}
commit=${2:-}
repo=Mudlet/ios
name=mudlet-engine-xcframework
workflow=.github/workflows/engine.yml
dest=Engine/Swift
bridge=Engine/bridge
engine_info=MudletEngineInfo.plist
info_dir=Engine/Info

# gh's own exit code may be anything, 3 among them, which the caller reads as no engine kept
api() {
    if ! scripts/gh-api.sh "$@"; then
        echo "gh api $1 failed" >&2
        exit 1
    fi
}

# Only the repository's own runs: a fork's pull request can name its branch main too
artifacts=$(api --paginate "repos/$repo/actions/artifacts?name=$name&per_page=100" --jq \
    ".artifacts[] | select((.expired | not) and .workflow_run.head_branch == \"$branch\"
        and .workflow_run.head_repository_id == .workflow_run.repository_id)
      | \"\(.id) \(.workflow_run.id) \(.workflow_run.head_sha) \(.created_at)\"")

# The artifacts API does not name the workflow, and another workflow may upload an artifact of this name. A run's
# created_at is its first attempt's, so a re-run of an old commit's run sorts by that commit, not by when it ran again.
# The package job uploads the XCFramework before testing it on the simulator, so only a run whose package job passed
# (its latest attempt's) is kept: not one whose test failed, nor one still testing. Not the run's own conclusion,
# which a failure of the Linux job or the lint alone would sink. Runs none of which has a job of that name are of an
# engine.yml this script no longer matches, which no wait would mend
runs=""
examined=false
named=false
while read -r run; do
    [ -n "$run" ] || continue
    info=$(api "repos/$repo/actions/runs/$run" --jq '"\(.path) \(.created_at)"')
    read -r path created <<< "$info"
    [ "$path" = "$workflow" ] || continue
    examined=true
    package=$(api "repos/$repo/actions/runs/$run/jobs?filter=latest&per_page=100" \
        --jq '.jobs[] | select(.name == "package") | .conclusion // "none"')
    [ -n "$package" ] || continue
    named=true
    [ "$package" = success ] || continue
    runs+="$run $created"$'\n'
done < <(awk '{ print $2 }' <<< "$artifacts" | sort -u)
if [ "$examined" = true ] && [ "$named" = false ]; then
    echo "Of the runs of $workflow that kept a $name, none has a job named package: this script no longer" >&2
    echo "matches $workflow, and should name the job there that builds and tests the engine." >&2
    exit 1
fi
# Each line: the run's start, the artifact's upload, the artifact and the commit
candidates=$(awk 'NR == FNR { started[$1] = $2; next }
    ($2 in started) { print started[$2], $4, $1, $3 }' <(printf '%s' "$runs") <(printf '%s' "$artifacts"))
candidates=$(sort -r <<< "$candidates")
if [ -z "$candidates" ]; then
    echo "No $name artifact of $repo's Engine workflow on $branch that has passed its tests and not expired (CI keeps" >&2
    echo "one 14 days)." >&2
    echo "Run the Engine workflow on $branch (Actions, Engine, Run workflow), or build the XCFramework as" >&2
    echo "CONTRIBUTING.md says in \"Building the engine\"." >&2
    exit 3
fi
# In a git checkout, a run at a commit it lacks is passed over too, as of a bridge unknown: a clone behind main would
# otherwise take main's newest, of a newer bridge, and refuse it, though an older engine of its own was kept. Outside
# one, the newest is taken, and refused if its headers differ
in_git=false
if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
    in_git=true
fi
same=""
while read -r line; do
    [ -n "$line" ] || continue
    read -r _ _ _ at <<< "$line"
    if [ "$in_git" = true ]; then
        git cat-file -e "$at^{commit}" 2> /dev/null || continue
        differs=0
        git diff --quiet "$at" -- "$bridge" || differs=$?
        if [ "$differs" = 1 ]; then
            continue
        elif [ "$differs" != 0 ]; then
            echo "git diff could not compare $bridge with $at's" >&2
            exit 1
        fi
    fi
    same+="$line"$'\n'
done <<< "$candidates"

if [ -z "$same" ]; then
    echo "No engine of this checkout's $bridge has been kept: the Engine run of a change to it has not passed yet, or" >&2
    echo "this clone lacks the commit it ran at (git fetch). Wait for it, or build the engine (CONTRIBUTING.md," >&2
    echo "\"Building the engine\")." >&2
    exit 3
fi
candidates=${same%$'\n'}
chosen=""
if [ -n "$commit" ]; then
    chosen=$(awk -v sha="$commit" '$4 == sha { print; exit }' <<< "$candidates")
fi
fallback=false
if [ -z "$chosen" ]; then
    [ -z "$commit" ] || fallback=true
    chosen=${candidates%%$'\n'*}
fi
read -r started _ id sha <<< "$chosen"
if [ "$fallback" = true ]; then
    if [ -n "${GITHUB_ACTIONS:-}" ]; then
        echo "::warning::No Engine run at $commit has kept a $name of this bridge: taking $branch's newest of" \
            "this bridge, built at $sha" >&2
    else
        echo "No Engine run at $commit has kept a $name of this bridge that passed its tests: taking $branch's newest" \
            "of this bridge instead, built at $sha." >&2
    fi
fi
if [ "$check" = true ]; then
    echo "$sha"
    exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api "repos/$repo/actions/artifacts/$id/zip" > "$work/engine.zip"
mkdir "$work/unpacked"
# unzip's own exit code may be 3, as gh's may
if ! unzip -q "$work/engine.zip" -d "$work/unpacked"; then
    echo "Could not unpack the $name artifact $id" >&2
    exit 1
fi

# upload-artifact stores a single folder's contents rather than the folder, so an artifact of MudletEngineCore alone
# holds its Info.plist at the top; one of several XCFrameworks holds them by name
if [ -f "$work/unpacked/Info.plist" ]; then
    mkdir "$work/frameworks"
    mv "$work/unpacked" "$work/frameworks/MudletEngineCore.xcframework"
else
    mv "$work/unpacked" "$work/frameworks"
fi
shopt -s nullglob
frameworks=("$work"/frameworks/*.xcframework)
if [ ${#frameworks[@]} -eq 0 ]; then
    echo "The $name artifact $id holds no XCFramework" >&2
    exit 1
fi

core="$work/frameworks/MudletEngineCore.xcframework"
headers=("$core"/*/Headers)
if [ ${#headers[@]} -eq 0 ]; then
    echo "The $name artifact $id holds no MudletEngineCore.xcframework with its headers" >&2
    exit 1
fi
for folder in "${headers[@]}"; do
    for file in MudletBridge.h module.modulemap; do
        if [ ! -f "$folder/$file" ]; then
            echo "The $name artifact $id is malformed: $(basename "$(dirname "$folder")")'s headers lack $file" >&2
            exit 1
        fi
        same_file=0
        cmp -s "$folder/$file" "$bridge/$file" || same_file=$?
        if [ "$same_file" -gt 1 ]; then
            echo "Could not compare the $name artifact's $file with $bridge/$file" >&2
            exit 1
        elif [ "$same_file" = 1 ]; then
            echo "The engine built at $sha on $branch has a $file other than this checkout's $bridge/$file" >&2
            echo "($(basename "$(dirname "$folder")")): $branch's engine is older than this tree's bridge, or newer." >&2
            echo "Wait for $branch's Engine run of this bridge, or build the engine (CONTRIBUTING.md, \"Building the" >&2
            echo "engine\"). $dest is left as it was." >&2
            exit 3
        fi
    done
done

# Each one Package.swift takes, or the app's build fails on a path, or links a stale one left from another engine. Read
# across lines, as a target may be wrapped; none found is a Package.swift this no longer reads, not one that takes none
if [ ! -r "$dest/Package.swift" ]; then
    echo "Could not read $dest/Package.swift, which names the XCFrameworks the artifact must hold" >&2
    exit 1
fi
# grep finding none (its 1) is said just below, not a failure here
needed=$(tr '\n' ' ' < "$dest/Package.swift" | { grep -o '\.binaryTarget([^)]*)' || [ $? = 1 ]; } \
    | sed -n 's/.*path: *"\([^"]*\.xcframework\)".*/\1/p')
if [ -z "$needed" ]; then
    echo "Found no .binaryTarget(..., path: \"<name>.xcframework\") in $dest/Package.swift to check the artifact against" >&2
    exit 1
fi
while read -r framework; do
    if [ ! -d "$work/frameworks/$framework" ]; then
        echo "The $name artifact $id is malformed: it lacks $framework, which $dest/Package.swift takes" >&2
        exit 1
    fi
done <<< "$needed"
if [ ! -f "$work/frameworks/$engine_info" ]; then
    echo "The $name artifact $id has no $engine_info, as an engine packaged before it was written: the app bundles" >&2
    echo "none until a newer engine is fetched, and an older engine's in $info_dir goes. Run xcodegen generate again:" >&2
    echo "a project generated while one was there fails to build without it." >&2
fi

# Moved beside dest first, which may be another file system than the download's: then each step of the swap is a
# rename there, and one that fails puts back what was moved, so dest holds the old engine or the new, never a mix
stage=$(mktemp -d "$dest/.fetch-engine.XXXXXX")
trap 'rm -rf "$work" "$stage"' EXIT
mkdir "$stage/old" "$stage/new"
mv "${frameworks[@]}" "$stage/new/"
old=("$dest"/*.xcframework)
names=()
for framework in "${frameworks[@]}"; do
    names+=("$(basename "$framework")")
done
# Takes out of dest the new ones named, and puts back the old
put_back() {
    echo "Could not move the engine into $dest: putting back the one it held" >&2
    for framework in "$@"; do
        rm -rf "${dest:?}/$framework"
    done
    local lost=false
    for framework in "$stage"/old/*.xcframework; do
        mv "$framework" "$dest/" || lost=true
    done
    if [ "$lost" = true ]; then
        # Kept, or the EXIT trap would delete the only copy of the old engine
        trap 'rm -rf "$work"' EXIT
        echo "Could not put back all of the old engine either: what is left of it is in $PWD/$stage/old, to move into" >&2
        echo "$dest by hand." >&2
    fi
    exit 1
}
if [ ${#old[@]} -gt 0 ]; then
    mv "${old[@]}" "$stage/old/" || put_back
fi
mv "$stage"/new/*.xcframework "$dest/" || put_back "${names[@]}"
for framework in "${names[@]}"; do
    echo "$dest/$framework"
done
# Another engine's left would name a Mudlet this one is not built from: one that cannot be replaced goes
if [ -f "$work/frameworks/$engine_info" ]; then
    if ! { mkdir -p "$info_dir" && mv "$work/frameworks/$engine_info" "$stage/" \
        && mv -f "$stage/$engine_info" "$info_dir/"; }; then
        rm -f "$info_dir/$engine_info"
        echo "Could not put the engine's $engine_info in $info_dir, so the app bundles none" >&2
        exit 1
    fi
    echo "$info_dir/$engine_info"
else
    rm -f "$info_dir/$engine_info"
fi
echo "From $repo's Engine run at $sha on $branch, started $started"
