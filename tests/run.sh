#!/usr/bin/env bash
# Runs every test. None needs root or touches the real home folder.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
fail=0
scripts=(install.sh uninstall.sh bin/* lib/*.sh steps/*.sh tests/*.sh tests/vm/*.sh theme-manager/bin/* theme-manager/lib/*.sh quickshell/helper/menu-run quickshell/helper/menu-theme-copy)
for f in "${scripts[@]}"; do
  bash -n "$f" || { echo "FAIL bash -n $f"; fail=1; }
done
if command -v shellcheck >/dev/null; then
  shellcheck -x "${scripts[@]}" || fail=1
else
  echo "skip shellcheck (not installed: sudo apt install shellcheck)"
fi
for t in tests/*-test.sh; do
  echo "--- $t"; "$t" || fail=1
done
if command -v bats >/dev/null; then
  echo "--- tests/*.bats"; bats tests/*.bats || fail=1
else
  echo "skip tests/*.bats (not installed: sudo apt install bats)"
fi
exit $fail
