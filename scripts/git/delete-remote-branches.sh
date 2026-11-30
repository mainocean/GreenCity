#!/usr/bin/env bash
# Deletes the remote branches marked "delete" in docs/branch-cleanup.md, 20 per push.
# Dry run by default; pass --apply to really delete. Never touches upstream.
set -euo pipefail
remote=origin
[ "$(git remote get-url "$remote")" = "https://github.com/mainocean/GreenCity.git" ] \
  || { echo "origin is not mainocean/GreenCity, aborting"; exit 1; }
mapfile -t branches < <(grep -E '\| delete' docs/branch-cleanup.md | cut -d'`' -f2)
echo "${#branches[@]} branches marked for deletion"
for ((i = 0; i < ${#branches[@]}; i += 20)); do
  batch=("${branches[@]:i:20}")
  if [ "${1:-}" = "--apply" ]; then
    git push "$remote" --delete "${batch[@]}"
  else
    printf 'would delete: %s\n' "${batch[@]}"
  fi
done
