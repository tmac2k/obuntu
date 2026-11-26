#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034,SC2329  # check() evals its condition later
# A crash at every step: the installer is killed with SIGKILL right after
# each journaled action in turn (the worst moment: the change may be half
# made), then uninstall.sh must put the home folder back exactly. Runs the
# themes category in a throwaway HOME, so it needs no root (Ghostty, jq and
# git must already be installed). tests/vm/roundtrip.sh kill does the same
# for every category, root steps included, on a VM.
#
#   tests/kill-test.sh [STEP]   default: every action; STEP: every STEP-th
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
stride=${1:-1}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
export OBUNTU_NO_SYSTEMD=1 OBUNTU_NO_THEME_DOWNLOAD=1 OBUNTU_THEME_APPS=none NO_COLOR=1
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

for p in ghostty jq git; do
  dpkg-query -W -f='${db:Status-Abbrev}' "$p" 2>/dev/null | grep -q '^ii' || { echo "skip: $p is not installed"; exit 0; }
done

H=$TMP/home
mkhome() {
  rm -rf "$H"; mkdir -p "$H/.config/ghostty" "$H/.config/btop"
  printf 'font-size = 13\n' >"$H/.config/ghostty/config.ghostty"
  printf 'color_theme = "Default"\n' >"$H/.config/btop/btop.conf"
  printf '# mine\n' >"$H/.bashrc"
}
snapshot() { (cd "$H" && find . \( -path ./.local/state -o -path ./.cache \) -prune -o -printf '%p %y %l\n' | LC_ALL=C sort
  find . \( -path ./.local/state -o -path ./.cache \) -prune -o -type f -print0 | xargs -0 -r sha256sum | LC_ALL=C sort); }
install() { HOME=$H OBUNTU_TEST_KILL_AT=${1:-} "$repo/install.sh" --only themes --yes >"$TMP/install.log" 2>&1; }

mkhome
before=$(snapshot)
install
check "a full run succeeds" '[[ $? == 0 ]] || { tail -20 "$TMP/install.log"; false; }'
total=$(grep -c '"state":"started"' "$H"/.local/state/obuntu/restore/*/journal.jsonl)
echo "     $total journaled actions"
HOME=$H "$repo/uninstall.sh" --yes >"$TMP/uninstall.log" 2>&1
check "a full run is undone exactly" '[[ "$(snapshot)" == "$before" ]]'

killed=0 bad=()
for ((n = 1; n <= total; n += stride)); do
  mkhome
  (install "$n") 2>/dev/null
  status=$?
  [[ $status == 137 ]] && killed=$((killed + 1))
  # The doctor sees the half-done action.
  HOME=$H "$repo/bin/obuntu" doctor >"$TMP/doctor.log" 2>&1
  grep -q 'half-done' "$TMP/doctor.log" || bad+=("$n:doctor")
  HOME=$H "$repo/uninstall.sh" --yes >"$TMP/uninstall.log" 2>&1 || bad+=("$n:uninstall-failed")
  [[ "$(snapshot)" == "$before" ]] || { bad+=("$n:not-restored"); diff <(echo "$before") <(snapshot) | head -5; }
  [[ ! -e $H/.local/state/obuntu ]] || bad+=("$n:state-left")
done
check "killed at each of the $killed actions tried" '((killed > 0))'
check "the doctor reports every half-done action" '[[ " ${bad[*]} " != *":doctor"* ]] || { echo "     ${bad[*]}"; false; }'
check "every killed run is undone exactly" '[[ " ${bad[*]} " != *":not-restored"* && " ${bad[*]} " != *":uninstall-failed"* && " ${bad[*]} " != *":state-left"* ]] || { echo "     ${bad[*]}"; false; }'
exit $fail
