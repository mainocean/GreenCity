#!/usr/bin/env bash
# Creates or updates the develop/main rulesets on mainocean/GreenCity.
#   apply-rulesets.sh            -> show what would be sent (dry run)
#   apply-rulesets.sh --apply    -> create/update the rulesets
#   apply-rulesets.sh --apply --with-checks -> also require the CI checks
#     (only after GC-03 and GC-09 are merged, otherwise PRs can never merge)
set -euo pipefail
repo=mainocean/GreenCity
dir=.github/rulesets
apply=false; checks=false
for a in "$@"; do
  case "$a" in --apply) apply=true ;; --with-checks) checks=true ;; esac
done
for name in develop main; do
  body=$(cat "$dir/$name.json")
  if $checks; then
    body=$(jq --slurpfile c "$dir/required-checks.json" '.rules += $c' <<<"$body")
  fi
  id=$(gh api "repos/$repo/rulesets" --jq ".[] | select(.name == \"$name\") | .id")
  if ! $apply; then
    echo "== $name (existing id: ${id:-none})"; jq . <<<"$body"; continue
  fi
  if [ -n "$id" ]; then
    gh api -X PUT "repos/$repo/rulesets/$id" --input - <<<"$body" --jq '.name+" updated"'
  else
    gh api -X POST "repos/$repo/rulesets" --input - <<<"$body" --jq '.name+" created"'
  fi
done
