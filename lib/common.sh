# shellcheck shell=bash disable=SC2034
# Shared paths, logging and prompts for the installer, uninstaller and the
# obuntu command. Sourced, never run.

OBUNTU_DATA=${XDG_DATA_HOME:-$HOME/.local/share}/obuntu
OBUNTU_CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}/obuntu
OBUNTU_STATE=${XDG_STATE_HOME:-$HOME/.local/state}/obuntu
OBUNTU_CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/obuntu
OBUNTU_BIN=$HOME/.local/bin
OBUNTU_RESTORE=$OBUNTU_STATE/restore
OBUNTU_LOGS=$OBUNTU_STATE/logs

# Set by the callers' flag parsing.
OBUNTU_YES=${OBUNTU_YES:-0}
OBUNTU_DRY_RUN=${OBUNTU_DRY_RUN:-0}
OBUNTU_LOG=${OBUNTU_LOG:-/dev/null}

if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
  _c_dim=$'\e[2m' _c_red=$'\e[31m' _c_grn=$'\e[32m' _c_yel=$'\e[33m' _c_bold=$'\e[1m' _c_off=$'\e[0m'
else
  _c_dim='' _c_red='' _c_grn='' _c_yel='' _c_bold='' _c_off=''
fi

# Warnings are also collected, so the summary can list what is left to do.
OBUNTU_NOTES=()
log()  { printf '%s %s\n' "$(date +%H:%M:%S)" "$*" >>"$OBUNTU_LOG"; }
say()  { printf '%s\n' "$*"; log "$*"; }
info() { printf '%s==>%s %s\n' "$_c_bold" "$_c_off" "$*"; log "==> $*"; }
ok()   { printf '  %s✓%s %s\n' "$_c_grn" "$_c_off" "$*"; log "ok: $*"; }
warn() { printf '  %s!%s %s\n' "$_c_yel" "$_c_off" "$*" >&2; log "warn: $*"; OBUNTU_NOTES+=("$*"); }
err()  { printf '%serror:%s %s\n' "$_c_red" "$_c_off" "$*" >&2; log "error: $*"; }
die()  { err "$*"; exit 1; }
dim()  { printf '%s%s%s\n' "$_c_dim" "$*" "$_c_off"; }

# A command line, quoted so it can be pasted back into a shell.
quote_cmd() {
  local out='' a
  for a in "$@"; do out+="${out:+ }$(printf '%q' "$a")"; done
  printf '%s' "$out"
}

# gum, once lib/tui.sh has found it (TUI=1); plain prompts otherwise.
_use_gum() { [[ ${TUI:-0} == 1 && -n ${OBUNTU_GUM:-} && -t 0 ]]; }

# confirm "Question?" [default y|n]. --yes answers the default "y".
confirm() {
  local q=$1 def=${2:-y} ans hint='[Y/n]'
  [[ $def == n ]] && hint='[y/N]'
  if [[ $OBUNTU_YES == 1 ]]; then
    [[ $def == y ]]; return
  fi
  if [[ ! -t 0 ]]; then
    [[ $def == y ]]; return
  fi
  if _use_gum; then
    log "confirm: $q"
    "$OBUNTU_GUM" confirm --default="$([[ $def == y ]] && echo true || echo false)" -- "$q"; return
  fi
  read -r -p "$q $hint " ans || ans=''
  ans=${ans:-$def}
  [[ $ans == [Yy]* ]]
}

# choose "Question" opt1 opt2 ...  Prints the chosen option; the first is the
# default (and the answer under --yes or without a terminal). Fails, printing
# nothing, when cancelled (Esc in gum): callers pick the safe answer.
choose() {
  local q=$1; shift
  local i ans
  if [[ $OBUNTU_YES == 1 || ! -t 0 ]]; then printf '%s\n' "$1"; return; fi
  if _use_gum; then
    ans=$("$OBUNTU_GUM" choose --header "$q" -- "$@") || return 1
    log "choose: $q -> $ans"
    printf '%s\n' "$ans"; return
  fi
  printf '%s\n' "$q" >&2
  i=1
  for ans in "$@"; do printf '  %d) %s\n' "$i" "$ans" >&2; i=$((i + 1)); done
  while :; do
    read -r -p "Choice [1]: " ans || ans=1
    ans=${ans:-1}
    if [[ $ans =~ ^[0-9]+$ ]] && ((ans >= 1 && ans <= $#)); then
      printf '%s\n' "${!ans}"; return
    fi
  done
}

# run_sudo CMD ARGS...  Shows the full command, then runs it with sudo.
# Every root command in Obuntu goes through here.
run_sudo() {
  local line
  line="sudo $(quote_cmd "$@")"
  # Shown on the terminal even while a step's output goes to the log.
  if declare -F tui_tty >/dev/null; then tui_tty "  $_c_yel\$ $line$_c_off"
  else printf '  %s$ %s%s\n' "$_c_yel" "$line" "$_c_off"
  fi
  log "sudo: $line"
  if [[ $OBUNTU_DRY_RUN == 1 ]]; then return 0; fi
  sudo -- "$@"
}

sha256_of() { [[ -e $1 ]] && sha256sum -- "$1" | awk '{print $1}'; }
sha256_root() { sudo sha256sum -- "$1" 2>/dev/null | awk '{print $1}'; }

timestamp() { date +%Y%m%dT%H%M%S; }

have() { command -v "$1" >/dev/null 2>&1; }

pkg_installed() {
  [[ $(dpkg-query -W -f='${db:Status-Abbrev}' "$1" 2>/dev/null) == ii* ]]
}

# state_remove: delete ~/.local/state/obuntu, the parents the installer had
# to create for it (listed in it), and the installer's gum. For the end of an
# uninstall, or a rollback that leaves no install behind.
state_remove() {
  local parents=() p
  [[ -f $OBUNTU_STATE/created-parents ]] && mapfile -t parents <"$OBUNTU_STATE/created-parents"
  rm -rf -- "$OBUNTU_STATE"
  for p in "${parents[@]}"; do [[ -n $p ]] && rmdir -- "$p" 2>/dev/null; done
  rm -rf -- "${OBUNTU_CACHE:?}/bin"
  rmdir -- "$OBUNTU_CACHE" 2>/dev/null
  return 0
}
