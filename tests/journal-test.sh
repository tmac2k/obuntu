#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034,SC2329  # check() evals its condition later
# Round-trip tests for lib/journal.sh in a throwaway HOME: every $HOME action
# is undone exactly, a crash mid-action is undone, and a file the user edited
# is never silently lost. Needs no root and touches nothing outside $TMP.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME=$TMP/home XDG_CONFIG_HOME='' XDG_DATA_HOME='' XDG_STATE_HOME='' XDG_CACHE_HOME=''
mkdir -p "$HOME/.config/app" "$HOME/.local/state"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
# shellcheck source=../lib/common.sh
. "$here/lib/common.sh"
# shellcheck source=../lib/journal.sh
. "$here/lib/journal.sh"
# Stand-ins so the test does not read the real system.
dpkg_installed_list() { :; }
gsettings() { :; }
dconf() { :; }
OBUNTU_YES=1

fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
snapshot() { (cd "$HOME" && find . -path ./.local/state -prune -o -printf '%p %m %y %l\n' | LC_ALL=C sort && find . -path ./.local/state -prune -o -type f -exec sha256sum {} + | LC_ALL=C sort); }

# JSON round trip with awkward characters.
weird=$'a "quoted" \\ back\tslash\nnewline'
json_parse "$(json_obj k "$weird" n 2)"
check "json round trip" '[[ ${J[k]} == "$weird" && ${J[n]} == 2 ]]'
check "json rejects a torn line" '! json_parse "{\"id\":\"3\",\"sta"'

echo original >"$HOME/.config/app/conf"
before=$(snapshot)

# A run that does one of everything.
journal_open_run "$HOME/.config/app/conf"
printf 'new\n' >"$TMP/src1"
j_write "$TMP/src1" "$HOME/.config/obuntu/menu/a.toml"
j_write "$TMP/src1" "$HOME/.config/app/conf"
j_mkdir "$HOME/.config/obuntu/current" generated
echo rendered >"$HOME/.config/obuntu/current/palette.json"
j_link "$HOME/.config/obuntu/menu/a.toml" "$HOME/.local/bin/a-link"
run1=$JOURNAL_RUN
check "file-modify backed up" '[[ $(cat "$run1/files$HOME/.config/app/conf") == original ]]'
check "baseline lists the file" 'grep -q "^file	$HOME/.config/app/conf" "$run1/baseline.txt"'

journal_undo_run "$run1"
check "undo restores \$HOME exactly" '[[ "$(snapshot)" == "$(echo "$before")" ]]'

# A crash between "started" and the action finishing.
journal_open_run
journal_start file-create path "$HOME/.config/half" sha256 x tmp "$HOME/.config/half.obuntu-tmp.1"
echo partial >"$HOME/.config/half.obuntu-tmp.1"
run2=$JOURNAL_RUN
journal_undo_run "$run2"
check "half-done action undone" '[[ ! -e $HOME/.config/half.obuntu-tmp.1 ]]'

# A torn last line (power cut while writing the journal).
journal_open_run
j_write "$TMP/src1" "$HOME/.config/torn"
printf '{"id":"9","state":"sta' >>"$JOURNAL"
run3=$JOURNAL_RUN
journal_undo_run "$run3" 2>/dev/null
check "torn journal still undone" '[[ ! -e $HOME/.config/torn ]]'

# A file the user edited after Obuntu wrote it: kept under --yes.
journal_open_run
j_write "$TMP/src1" "$HOME/.config/app/conf"
echo "my edit" >>"$HOME/.config/app/conf"
run4=$JOURNAL_RUN
journal_undo_run "$run4" >/dev/null 2>&1
check "user edit kept" 'grep -q "my edit" "$HOME/.config/app/conf"'
check "user edit reported" '[[ " ${UNDO_KEPT[*]} " == *"/.config/app/conf"* ]]'

# Asked (not --yes): the diff is shown and "Restore original" honoured.
journal_open_run
j_write "$TMP/src1" "$HOME/.config/app/conf"
echo "another edit" >>"$HOME/.config/app/conf"
run5=$JOURNAL_RUN
choose() { echo "$1" >>"$TMP/asked"; echo "Restore original"; }
journal_undo_run "$run5" >"$TMP/undo5.out" 2>&1
unset -f choose
check "edited file: the user is asked" 'grep -q "What should happen to $HOME/.config/app/conf" "$TMP/asked"'
check "edited file: the diff is shown" 'grep -q "^    +another edit" "$TMP/undo5.out"'
check "edited file: original restored on request" '! grep -q "another edit" "$HOME/.config/app/conf"'

# Undo is idempotent.
journal_undo_run "$run1"
check "second undo is a no-op" 'grep -q "my edit" "$HOME/.config/app/conf"'

# A journal is data in $HOME: undo must not let it steer sudo anywhere.
mkdir -p "$TMP/forged"
printf '## dpkg\nbash:amd64\t5.2\n## end\n' >"$TMP/forged/baseline.txt"
{
  json_obj id 1 state started type file-create path /etc/passwd sha256 x root 1; echo
  json_obj id 2 state started type source-build paths "/usr/local/bin/niri /etc/shadow /usr/local/../../etc/passwd" root 1; echo
  json_obj id 3 state started type dir-create path /etc generated 0 root 1; echo
  json_obj id 4 state started type apt-install packages bash; echo
  json_obj id 4 state "done" installed "bash:amd64"; echo
} >"$TMP/forged/journal.jsonl"
JR=(); JIDS=()
run_sudo() { printf '%s\n' "$*" >>"$TMP/sudo.log"; }
pkg_installed() { true; }
journal_undo_run "$TMP/forged" >"$TMP/forged.out" 2>&1
unset -f run_sudo pkg_installed
check "forged journal: no sudo outside /usr/local" '! grep -qE "/etc|\.\." "$TMP/sudo.log" 2>/dev/null'
check "forged journal: a /usr/local path is still undone" 'grep -qx "rm -f -- /usr/local/bin/niri" "$TMP/sudo.log" || [[ ! -e /usr/local/bin/niri ]]'
check "forged journal: a package from the baseline is never purged" '! grep -q purge "$TMP/sudo.log" 2>/dev/null && grep -q "bash:amd64 was installed before Obuntu" "$TMP/forged.out"'

exit $fail
