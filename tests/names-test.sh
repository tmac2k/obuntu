#!/usr/bin/env bash
# The repo must not mention the project Obuntu was ported from: not in file
# names, contents or commit messages. The name is assembled here so this
# file does not match itself.
set -uo pipefail
cd "$(dirname "$0")/.."
name="k""adomo"
fail=0
if git grep -I -n -i -- "$name" -- . ; then echo "FAIL: source-project name in tracked files"; fail=1; fi
if git ls-files | grep -i -- "$name"; then echo "FAIL: source-project name in file names"; fail=1; fi
if git log --format=%B | grep -i -- "$name"; then echo "FAIL: source-project name in commit messages"; fail=1; fi
# Untracked files about to be added count too.
hits=$(git ls-files --others --exclude-standard -z | xargs -0 -r grep -I -l -i -- "$name")
if [[ -n $hits ]]; then
  printf '%s\n' "$hits"
  echo "FAIL: source-project name in untracked files"; fail=1
fi
((fail)) || echo "ok   no source-project names"
exit $fail
