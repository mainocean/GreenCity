#!/usr/bin/env bash
# Security-related repository settings for mainocean/GreenCity (GC-02).
# Dry run by default; --apply changes the settings.
set -euo pipefail
repo=mainocean/GreenCity
if [ "${1:-}" != "--apply" ]; then
  echo "Would: set default branch to develop, delete head branches on merge,"
  echo "enable secret scanning + push protection, Dependabot alerts + security"
  echo "updates, private vulnerability reporting."
  gh api "repos/$repo" --jq '{default_branch, delete_branch_on_merge, security_and_analysis}'
  exit 0
fi
gh api -X PATCH "repos/$repo" -f default_branch=develop -F delete_branch_on_merge=true \
  -F allow_merge_commit=true -F allow_squash_merge=true -F allow_rebase_merge=false --jq .default_branch
gh api -X PATCH "repos/$repo" \
  -f 'security_and_analysis[secret_scanning][status]=enabled' \
  -f 'security_and_analysis[secret_scanning_push_protection][status]=enabled' --jq .security_and_analysis
gh api -X PUT "repos/$repo/vulnerability-alerts" --silent
gh api -X PUT "repos/$repo/automated-security-fixes" --silent
gh api -X PUT "repos/$repo/private-vulnerability-reporting" --silent
echo "done"
