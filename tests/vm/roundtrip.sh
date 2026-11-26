#!/usr/bin/env bash
# The milestone 5 acceptance checks that need a real machine and sudo. Run
# it on a FRESH, throwaway Ubuntu 26.04 VM, never on a machine you use: it
# installs Obuntu for real and uninstalls it several times.
#
#   tests/vm/roundtrip.sh full      install everything, uninstall, compare
#   tests/vm/roundtrip.sh kill      for each install step: kill -9 the
#                                   installer during it, uninstall, compare
#   tests/vm/roundtrip.sh badsum    a wrong niri commit forces a failure;
#                                   the automatic rollback must restore all
#   tests/vm/roundtrip.sh all       the three above
#
# "Compare" means against a baseline taken first: the dpkg package list,
# dconf dump /, /usr/share/wayland-sessions, everything under /usr/local, and
# $HOME (without ~/.cache), each with checksums. Any difference fails.
#
# sudo must work without a password for the run (the installer asks only
# once, but each repetition is a new run): sudo -v first, or a NOPASSWD rule
# on the VM.
# shellcheck disable=SC2016,SC2034,SC2329  # check() evals its condition later
set -uo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
mode=${1:-all}
OUT=${OUT:-$HOME/obuntu-vm-test}
mkdir -p "$OUT"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

[[ $(. /etc/os-release; echo "$ID $VERSION_ID") == "ubuntu 26.04" ]] || { echo "Ubuntu 26.04 only" >&2; exit 2; }
if [[ -d $HOME/.local/state/obuntu ]]; then
  echo "Obuntu is already installed here; this test needs a fresh VM" >&2; exit 2
fi
sudo -n true 2>/dev/null || { echo "run sudo -v first (or allow NOPASSWD on this VM)" >&2; exit 2; }

baseline() {
  {
    echo "## dpkg"
    dpkg-query -W -f='${db:Status-Abbrev} ${Package}:${Architecture} ${Version}\n' | awk '$1 ~ /^ii/' | LC_ALL=C sort
    echo "## dconf"
    dconf dump /
    echo "## wayland-sessions"
    find /usr/share/wayland-sessions -printf '%p %m %y\n' | LC_ALL=C sort
    sudo find /usr/share/wayland-sessions -type f -exec sha256sum {} + | LC_ALL=C sort
    echo "## /usr/local"
    sudo find /usr/local -printf '%p %m %u %y %l\n' | LC_ALL=C sort
    sudo find /usr/local -type f -exec sha256sum {} + | LC_ALL=C sort
    echo "## home"
    (cd "$HOME" && find . \( -path ./.cache -o -path "./${OUT#"$HOME"/}" \) -prune -o -printf '%p %m %y %l\n' | LC_ALL=C sort
     find . \( -path ./.cache -o -path "./${OUT#"$HOME"/}" \) -prune -o -type f -print0 | xargs -0 -r sha256sum | LC_ALL=C sort)
  } 2>/dev/null
}

same_as_base() { # <label>
  baseline >"$OUT/after-$1.txt"
  if cmp -s "$OUT/base.txt" "$OUT/after-$1.txt"; then return 0; fi
  diff "$OUT/base.txt" "$OUT/after-$1.txt" | head -n 40 >&2
  return 1
}

uninstall() { "$repo/uninstall.sh" --yes --no-tui >>"$OUT/uninstall.log" 2>&1; }

baseline >"$OUT/base.txt"
echo "baseline: $(wc -l <"$OUT/base.txt") lines in $OUT/base.txt"

if [[ $mode == full || $mode == all ]]; then
  "$repo/install.sh" --yes --no-tui >"$OUT/install-full.log" 2>&1
  rc=$?
  check "full install succeeds" '[[ $rc == 0 ]]'
  check "niri is offered at login" '[[ -f /usr/share/wayland-sessions/niri.desktop ]]'
  uninstall
  check "full install, then uninstall: identical to the baseline" 'same_as_base full'
fi

if [[ $mode == kill || $mode == all ]]; then
  # Kill once per step: watch the log for each step's heading, then SIGKILL
  # the installer's whole process group a moment later (mid-step).
  steps=$(grep -ho '"[a-z_]*_step_[a-z_]*|[^"]*"' "$repo"/steps/*.sh | sed 's/^"[^|]*|//; s/"$//' | sed 's/\$.*//')
  while IFS= read -r label; do
    [[ -n $label ]] || continue
    log=$OUT/install-kill.log
    : >"$log"
    setsid "$repo/install.sh" --yes --no-tui >"$log" 2>&1 &
    pid=$!
    for _ in $(seq 3600); do
      grep -qF "==> $label" "$log" && break
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.5
    done
    sleep 2
    kill -9 -- "-$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    sudo -n true
    "$repo/bin/obuntu" doctor >"$OUT/doctor.log" 2>&1
    uninstall
    check "killed during \"$label\": identical to the baseline after uninstall" "same_as_base kill-${label// /-}"
  done <<<"$steps"
fi

if [[ $mode == badsum || $mode == all ]]; then
  OBUNTU_NIRI_COMMIT=0000000000000000000000000000000000000000 "$repo/install.sh" --yes --no-tui >"$OUT/install-badsum.log" 2>&1
  rc=$?
  check "a wrong niri checksum fails the install" '[[ $rc != 0 ]] && grep -q "checksum mismatch" "$OUT/install-badsum.log"'
  check "and it rolls back by itself" 'grep -q "rolled back" "$OUT/install-badsum.log"'
  check "after the rollback: identical to the baseline" 'same_as_base badsum'
fi

echo "logs and baselines: $OUT"
exit $fail
