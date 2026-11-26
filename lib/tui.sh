# shellcheck shell=bash disable=SC2034,SC2016
# The installer's and uninstaller's screens: gum (the toolkit Omarchy's
# installer uses) when it can be had, plain Bash prompts otherwise. Sourced
# after lib/common.sh, whose choose and confirm use gum once tui_init has
# found it.
#
# gum is not installed system-wide: a pinned release binary is downloaded to
# ~/.cache/obuntu/bin/ and its SHA-256 checked first. The plain mode is used
# with --no-tui, without a terminal, on a text console (TERM=linux, such as
# Ctrl+Alt+F3), for --dry-run (which must change nothing), and whenever gum
# can't be fetched or checked.

GUM_VERSION=0.17.0
# SHA-256 of the release tarballs, from the release's checksums.txt.
declare -A GUM_SHA256=(
  [x86_64]=69ee169bd6387331928864e94d47ed01ef649fbfe875baed1bbf27b5377a6fdb
  [arm64]=b0b9ed95cbf7c8b7073f17b9591811f5c001e33c7cfd066ca83ce8a07c576f9c
)
GUM_DIR=$OBUNTU_CACHE/bin
OBUNTU_GUM=${OBUNTU_GUM:-}
TUI=0

# Theme-neutral accents, so the screens read on any terminal palette.
TUI_ACCENT=${TUI_ACCENT:-212}
TUI_DIM=${TUI_DIM:-245}

_gum_arch() {
  case $(uname -m) in
    x86_64 | amd64) echo x86_64 ;;
    aarch64 | arm64) echo arm64 ;;
    *) return 1 ;;
  esac
}

# gum_cached: the cached gum is the pinned one. The cache records the
# tarball's checksum and the binary's, and the binary is hashed again each
# time rather than trusted because the record matches.
gum_cached() {
  local arch want
  arch=$(_gum_arch) || return 1
  want=${GUM_SHA256[$arch]}
  [[ -x $GUM_DIR/gum && -f $GUM_DIR/gum.sha256 &&
    $(<"$GUM_DIR/gum.sha256") == "$want $(sha256_of "$GUM_DIR/gum")" ]]
}

# gum_fetch: put the pinned gum in $GUM_DIR, or fail.
gum_fetch() {
  local arch url tmp want
  gum_cached && return 0
  arch=$(_gum_arch) || return 1
  want=${GUM_SHA256[$arch]}
  have curl || return 1
  url=https://github.com/charmbracelet/gum/releases/download/v$GUM_VERSION/gum_${GUM_VERSION}_Linux_$arch.tar.gz
  tmp=$(mktemp -d) || return 1
  if ! curl -fsSL --connect-timeout 5 --max-time 60 -o "$tmp/gum.tar.gz" -- "$url" 2>/dev/null; then
    rm -rf -- "$tmp"; return 1
  fi
  if [[ $(sha256_of "$tmp/gum.tar.gz") != "$want" ]]; then
    warn "gum $GUM_VERSION: checksum mismatch; using plain prompts"
    rm -rf -- "$tmp"; return 1
  fi
  mkdir -p -- "$tmp/x" "$GUM_DIR"
  if ! tar -C "$tmp/x" -xzf "$tmp/gum.tar.gz" --no-same-owner 2>/dev/null ||
    ! install -m 755 -T -- "$(find "$tmp/x" -type f -name gum | head -n 1)" "$GUM_DIR/gum" 2>/dev/null; then
    rm -rf -- "$tmp"; return 1
  fi
  # So a later run reuses the binary without a fetch.
  printf '%s %s\n' "$want" "$(sha256_of "$GUM_DIR/gum")" >"$GUM_DIR/gum.sha256"
  rm -rf -- "$tmp"
}

# tui_init [no-fetch]: pick the mode. "no-fetch" uses gum only if it is
# already in the cache (the uninstaller, which must work offline).
tui_init() {
  TUI=0
  [[ ${NO_TUI:-0} == 1 || $OBUNTU_DRY_RUN == 1 ]] && return 0
  [[ -t 0 && -t 1 ]] || return 0
  [[ ${TERM:-dumb} == linux || ${TERM:-dumb} == dumb ]] && return 0
  if [[ -n $OBUNTU_GUM && -x $OBUNTU_GUM ]]; then TUI=1; return 0; fi
  if [[ ${1:-} == no-fetch ]]; then
    gum_cached || return 0
  else
    gum_fetch || { dim "(gum unavailable; plain prompts)"; return 0; }
  fi
  OBUNTU_GUM=$GUM_DIR/gum
  "$OBUNTU_GUM" --version >/dev/null 2>&1 || { OBUNTU_GUM=''; return 0; }
  TUI=1
}

gum() { "$OBUNTU_GUM" "$@"; }

# ---- Pieces of screens ----

tui_logo() {
  local art
  art=$(cat <<'EOF'
  ___  _                 _
 / _ \| |__  _   _ _ __ | |_ _   _
| | | | '_ \| | | | '_ \| __| | | |
| |_| | |_) | |_| | | | | |_| |_| |
 \___/|_.__/ \__,_|_| |_|\__|\__,_|
EOF
)
  if ((TUI)); then
    gum style --foreground "$TUI_ACCENT" --bold -- "$art" "" "  $*"
  else
    printf '%s\n\n  %s\n\n' "$art" "$*"
  fi
}

# tui_heading TEXT: the title of a screen.
tui_heading() {
  if ((TUI)); then
    echo
    gum style --foreground "$TUI_ACCENT" --bold -- "$*"
  else
    info "$*"
  fi
  log "==> $*"
}

# tui_box LINE...: a framed block (the summary).
tui_box() {
  if ((TUI)); then
    gum style --border rounded --border-foreground "$TUI_ACCENT" --padding "1 2" --margin "1 0" -- "$@"
  else
    printf '\n'
    printf '  %s\n' "$@"
    printf '\n'
  fi
  local l
  for l in "$@"; do log "$l"; done
}

# tui_checklist HEADER "key|label" ...: prints the chosen keys, one a line.
# Every item starts selected. Plain mode asks once for all, then per item.
tui_checklist() {
  local header=$1; shift
  local item key label keys=() labels=() picked sel
  for item in "$@"; do keys+=("${item%%|*}"); labels+=("${item#*|}"); done
  if [[ $OBUNTU_YES == 1 || $OBUNTU_DRY_RUN == 1 || ! -t 0 ]]; then printf '%s\n' "${keys[@]}"; return; fi
  if ((TUI)); then
    sel=$(IFS=,; echo "${labels[*]}")
    picked=$(gum choose --no-limit --header "$header" --selected "$sel" -- "${labels[@]}") || return 1
    local i
    while IFS= read -r label; do
      for i in "${!labels[@]}"; do [[ ${labels[i]} == "$label" ]] && printf '%s\n' "${keys[i]}"; done
    done <<<"$picked"
    return 0
  fi
  printf '%s\n' "$header" >&2
  for label in "${labels[@]}"; do printf '  [x] %s\n' "$label" >&2; done
  if confirm "Install all of them?" y; then printf '%s\n' "${keys[@]}"; return; fi
  local i
  for i in "${!keys[@]}"; do
    confirm "  ${labels[i]}?" y && printf '%s\n' "${keys[i]}"
  done
  return 0
}

# ---- The progress screen: one line per step, with a spinner ----

_spin_pid='' _spin_flag=''
# The spinner runs until its flag file is removed, so gum exits by itself
# and puts the terminal back (killing it could leave the cursor hidden).
tui_spin_start() {
  ((TUI)) || return 0
  _spin_flag=$(mktemp "${TMPDIR:-/tmp}/obuntu-spin.XXXXXX") || return 0
  # The spinner draws on the terminal; the step's own output goes to the log.
  gum spin --spinner dot --title "$1" -- sh -c 'while [ -e "$1" ]; do sleep 0.1; done' sh "$_spin_flag" \
    </dev/null >/dev/tty 2>&1 &
  _spin_pid=$!
}
tui_spin_stop() {
  [[ -n $_spin_pid ]] || return 0
  rm -f -- "$_spin_flag"
  wait "$_spin_pid" 2>/dev/null
  _spin_pid='' _spin_flag=''
  printf '\r\033[K\033[?25h' >/dev/tty 2>/dev/null || true
}

# tui_tty LINE: a line the user must see even while a step's output goes
# to the log (each sudo command, before it runs).
tui_tty() {
  if ((TUI)) && [[ -w /dev/tty ]]; then printf '\r\033[K%s\n' "$*" >/dev/tty
  else printf '%s\n' "$*"
  fi
}
