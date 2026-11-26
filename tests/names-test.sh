#!/usr/bin/env bash
# The repo must not mention the project Obuntu was ported from: not in file
# names, contents or commit messages, except for the one theme source line
# in versions.env. The name is assembled here so this file does not match
# itself.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
name="k""adomo"
fail=0
# One allowed use: the theme source URL in versions.env (theme-update pulls
# the themes from there).
allowed='^versions\.env:[0-9]+:THEMES_PRIMARY="https://github\.com/'"$name"'-tech/'"$name"' '"$name"'-theme-manager/themes"$'
hits=$(git grep -I -n -i -- "$name" -- . | grep -Ev -- "$allowed")
if [[ -n $hits ]]; then printf '%s\n' "$hits"; echo "FAIL: source-project name in tracked files"; fail=1; fi
if git ls-files | grep -i -- "$name"; then echo "FAIL: source-project name in file names"; fail=1; fi
if git log --format=%B | grep -i -- "$name"; then echo "FAIL: source-project name in commit messages"; fail=1; fi
# Untracked files about to be added count too.
hits=$(git ls-files --others --exclude-standard -z | xargs -0 -r grep -I -n -i -H -- "$name" | grep -Ev -- "$allowed")
if [[ -n $hits ]]; then
  printf '%s\n' "$hits"
  echo "FAIL: source-project name in untracked files"; fail=1
fi
((fail)) || echo "ok   no source-project names"
exit $fail
