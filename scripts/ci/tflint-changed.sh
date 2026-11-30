#!/usr/bin/env bash
# Runs tflint once per directory that contains a staged *.tf file.
set -euo pipefail
command -v tflint >/dev/null || { echo "tflint not found, see docs/security/secret-leak-prevention.md"; exit 1; }
for dir in $(printf '%s\n' "$@" | xargs -n1 dirname | sort -u); do
  tflint --chdir="$dir" --init >/dev/null
  tflint --chdir="$dir"
done
