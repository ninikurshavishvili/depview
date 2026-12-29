#!/usr/bin/env bash
# Runs `depview migrate --json` on every app in repos.txt, at its pinned commit, and writes
# docs/survey/results.json and docs/survey/<year>-<month>-cocoapods.md, with its chart next to it.
#
# It gets only the files depview needs from each repository (Podfile.lock and Package.swift), in a
# temporary folder. GitHub answers 60 requests an hour without a token. If that isn't enough, the
# script writes nothing and says so: set GITHUB_TOKEN, or run it again an hour later. depview keeps
# its answers for 24 hours, so the next run goes on from there.
#
# Usage: Scripts/survey/run.sh [list of apps] [folder for the results]
# DEPVIEW=<path> uses that depview instead of building this one.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
repo="$(cd "$here/../.." && pwd -P)"
list="${1:-$here/repos.txt}"
output="${2:-$repo/docs/survey}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if [[ -z "${DEPVIEW:-}" ]]; then
    swift build --package-path "$repo" -c release >&2
    DEPVIEW="$repo/.build/release/depview"
fi

mkdir "$work/reports"
number=0
while read -r name commit lock; do
    [[ -z "$name" || "$name" == \#* ]] && continue
    number=$((number + 1))
    echo "$number. $name" >&2
    app="$work/apps/$name"
    git init -q "$app"
    git -C "$app" remote add origin "https://github.com/$name.git"
    # Without a slash, the names match in every folder.
    git -C "$app" sparse-checkout set --no-cone Podfile.lock Package.swift
    GIT_TERMINAL_PROMPT=0 git -C "$app" fetch -q --depth 1 --filter=blob:none origin "$commit"
    git -C "$app" -c advice.detachedHead=false checkout -q FETCH_HEAD
    "$DEPVIEW" migrate --json "$app/$lock" > "$work/reports/$(printf %03d "$number").json" 2> "$work/errors" </dev/null \
        || { cat "$work/errors" >&2; exit 1; }
    printf '%s\t%s\t%s\n' "$name" "$commit" "$lock" >> "$work/apps.tsv"
done < "$list"

python3 "$here/write_up.py" "$work" "$output" "$("$DEPVIEW" --version)"
