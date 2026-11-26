#!/usr/bin/env bash
# Runs every test. None needs root or touches the real home folder.
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0
for f in install.sh uninstall.sh bin/* lib/*.sh steps/*.sh tests/*.sh; do
  bash -n "$f" || { echo "FAIL bash -n $f"; fail=1; }
done
if command -v shellcheck >/dev/null; then
  shellcheck -x install.sh uninstall.sh bin/* lib/*.sh steps/*.sh tests/*.sh || fail=1
else
  echo "skip shellcheck (not installed: sudo apt install shellcheck)"
fi
for t in tests/*-test.sh; do
  echo "--- $t"; "$t" || fail=1
done
exit $fail
