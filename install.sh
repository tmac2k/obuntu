#!/usr/bin/env bash
# Obuntu installer. Adds a niri session (with Obuntu's launcher, bar and
# themes) next to GNOME, which it never changes. Every change is journaled
# first, so a failed run rolls back and uninstall.sh puts back exactly what
# was there before.
#
#   ./install.sh [--yes] [--only LIST] [--dry-run] [--no-tui]
set -Eeuo pipefail

OBUNTU_REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
. "$OBUNTU_REPO/lib/common.sh"
# shellcheck source=lib/journal.sh
. "$OBUNTU_REPO/lib/journal.sh"
# shellcheck source=versions.env
. "$OBUNTU_REPO/versions.env"
OBUNTU_SOURCE=$OBUNTU_DATA/source
OBUNTU_VERSION=$(cat "$OBUNTU_REPO/VERSION" 2>/dev/null || echo dev)
# shellcheck source=theme-manager/lib/vscode.sh
. "$OBUNTU_REPO/theme-manager/lib/vscode.sh"
# shellcheck source=steps/session.sh
. "$OBUNTU_REPO/steps/session.sh"
# shellcheck source=steps/shell.sh
. "$OBUNTU_REPO/steps/shell.sh"
# shellcheck source=steps/extras.sh
. "$OBUNTU_REPO/steps/extras.sh"
# shellcheck source=steps/themes.sh
. "$OBUNTU_REPO/steps/themes.sh"

# In install order: extras before themes, so the apps it installs get themed;
# shell after themes, so the launcher's palette is already rendered.
ALL_CATEGORIES=(session extras themes shell)
ONLY=''
NO_TUI=0

usage() {
  cat <<EOF
Usage: ./install.sh [options]

  --yes          accept the defaults: install, and roll back on a failure
  --only LIST    comma-separated categories: ${ALL_CATEGORIES[*]}
  --dry-run      print the plan and change nothing
  --no-tui       plain prompts (the text console fallback)
  -h, --help     this text
EOF
}

while (($#)); do
  case $1 in
    --yes | -y) OBUNTU_YES=1 ;;
    --only) ONLY=${2:?--only needs a list}; shift ;;
    --only=*) ONLY=${1#*=} ;;
    --dry-run) OBUNTU_DRY_RUN=1 ;;
    --no-tui) NO_TUI=1 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done
export NO_TUI

# ---- 1. System check ----

preflight() {
  local problems=0 free_gb
  info "Obuntu $OBUNTU_VERSION: system check"
  # shellcheck disable=SC1091
  . /etc/os-release
  if [[ ${ID:-} == ubuntu && ${VERSION_ID:-} == 26.04 ]]; then ok "Ubuntu $VERSION_ID"
  else err "Obuntu supports Ubuntu 26.04 only (this is ${PRETTY_NAME:-unknown})"; problems=1
  fi
  if [[ ${XDG_SESSION_TYPE:-} == wayland ]]; then ok "Wayland session (${XDG_CURRENT_DESKTOP:-unknown desktop})"
  else warn "not in a Wayland session (${XDG_SESSION_TYPE:-none}); fine for installing from a text console"
  fi
  if [[ -f /usr/share/wayland-sessions/ubuntu.desktop || -f /usr/share/wayland-sessions/gnome.desktop ]]; then
    ok "GNOME session present; it stays the default"
  else warn "no GNOME session file found"
  fi
  free_gb=$(df -P --block-size=1G -- "$HOME" | awk 'NR==2 {print $4}')
  if ((free_gb >= 6)); then ok "${free_gb} GB free in \$HOME"
  else err "need 6 GB free in \$HOME for the niri build (have ${free_gb} GB)"; problems=1
  fi
  if id -nG | tr ' ' '\n' | grep -qx sudo; then ok "$(id -un) is in the sudo group"
  else err "$(id -un) is not in the sudo group"; problems=1
  fi
  ((EUID != 0)) || { err "run as your own user, not root; sudo is asked for when needed"; problems=1; }
  ((problems == 0)) || die "fix the problems above and run again"
}

# ---- 2. Categories ----

CATEGORIES=()
choose_categories() {
  local c
  if [[ -n $ONLY ]]; then
    IFS=, read -r -a CATEGORIES <<<"$ONLY"
    for c in "${CATEGORIES[@]}"; do
      [[ " ${ALL_CATEGORIES[*]} " == *" $c "* ]] || die "unknown category '$c' (have: ${ALL_CATEGORIES[*]})"
    done
  else
    CATEGORIES=("${ALL_CATEGORIES[@]}")
  fi
  # Keep the install order whatever order --only gave.
  local ordered=()
  for c in "${ALL_CATEGORIES[@]}"; do [[ " ${CATEGORIES[*]} " == *" $c "* ]] && ordered+=("$c"); done
  CATEGORIES=("${ordered[@]}")
  local kept=()
  for c in "${CATEGORIES[@]}"; do
    if "${c}_present"; then ok "$c: already installed, left off"
    else kept+=("$c")
    fi
  done
  CATEGORIES=("${kept[@]}")
  if [[ ${#CATEGORIES[@]} -eq 0 ]]; then
    ok "nothing to install"; exit 0
  fi
  for c in "${CATEGORIES[@]}"; do
    local why
    why=$("${c}_conflict" || true)
    [[ -z $why ]] || die "$c: $why. Remove it first, or leave $c out with --only."
  done
}

# ---- 3. Review ----

review() {
  local c f
  info "Review"
  say "Categories: ${CATEGORIES[*]}"
  for c in "${CATEGORIES[@]}"; do
    say ""
    if [[ $c == themes ]]; then
      say "[$c] apps to wire to the theme:"
      themes_todo | sed 's/^\([a-z]*\)|/    \1: /'
    fi
    say "[$c] apt packages to install:"
    "${c}_missing_packages" | tr '\n' ' ' | fold -s -w 76 | sed 's/^/    /'; echo
    say "[$c] files under /usr:"
    "${c}_root_files" | sed 's/^/    /' | grep . || echo "    (none)"
    say "[$c] files in \$HOME:"
    "${c}_home_files" | while read -r f; do
      if [[ -e $f ]]; then echo "    $f (exists: a copy is kept; uninstall takes Obuntu's change back out)"; else echo "    $f (new)"; fi
    done
    [[ $c == session ]] && say "    $OBUNTU_SOURCE/ (Obuntu's own files) and $OBUNTU_BIN/obuntu"
    say "[$c] commands run with sudo:"
    "${c}_sudo_commands" | sed 's/^/    /' | grep . || echo "    (none)"
  done
  say ""
  say "GNOME is not changed: no gsettings, no autostart entries, no /etc files,"
  say "and the login screen's default session stays as it is."
  say "Restore point: $OBUNTU_RESTORE/<timestamp>/   Undo: ./uninstall.sh"
  [[ $OBUNTU_DRY_RUN == 1 ]] && { say ""; say "Dry run: nothing was changed."; exit 0; }
  local ans
  while :; do
    ans=$(choose "Go ahead?" "Yes, install" "Change" "Details")
    case $ans in
      "Yes, install") return 0 ;;
      Change) say "Re-run with --only <categories> to pick what to install."; exit 0 ;;
      Details) say "Log for this run: $OBUNTU_LOG"; say "Pinned: niri $NIRI_TAG ($NIRI_COMMIT), Quickshell $QUICKSHELL_TAG ($QUICKSHELL_COMMIT)" ;;
    esac
  done
}

# ---- 4. Progress ----

copy_source() {
  if [[ $OBUNTU_REPO -ef $OBUNTU_SOURCE ]]; then return 0; fi
  if [[ ! -d $OBUNTU_SOURCE ]]; then
    j_mkdir "$OBUNTU_SOURCE" generated
  fi
  # Owned entirely by Obuntu (a "generated" dir-create), so refreshed in place.
  tar --exclude=.git -C "$OBUNTU_REPO" -cf - . | tar -C "$OBUNTU_SOURCE" -xf -
  j_link "$OBUNTU_SOURCE/bin/obuntu" "$OBUNTU_BIN/obuntu"
}

CURRENT_STEP=''
DONE_STEPS=()

run_step() {
  local fn=$1 label=$2
  CURRENT_STEP=$label
  info "$label"
  "$fn"
  ok "$label"
  DONE_STEPS+=("$label")
}

on_failure() {
  local status=$?
  trap - ERR
  set +e
  err "step failed: ${CURRENT_STEP:-setup} (exit $status). Log: $OBUNTU_LOG"
  [[ -n $JOURNAL_RUN ]] || exit "$status"
  local ans
  ans=$(choose "What now?" "Roll back this run" "Keep what worked")
  if [[ $ans == "Roll back this run" ]]; then
    info "Rolling back"
    journal_undo_run "$JOURNAL_RUN" 1
    if ((UNDO_FAILED == 0)); then
      rm -rf -- "$JOURNAL_RUN"
      rmdir -- "$OBUNTU_RESTORE" 2>/dev/null || true
      ok "rolled back; the system is as it was before this run"
    else
      err "some actions could not be undone; run ./uninstall.sh to retry"
    fi
  else
    say "Kept. ./uninstall.sh --run $(basename -- "$JOURNAL_RUN") undoes this run later."
  fi
  exit "$status"
}

main() {
  preflight
  choose_categories
  if [[ $OBUNTU_DRY_RUN != 1 ]]; then
    mkdir -p -- "$OBUNTU_LOGS"
    OBUNTU_LOG=$OBUNTU_LOGS/install-$(timestamp).log
  fi
  review
  local paths=() c
  for c in "${CATEGORIES[@]}"; do mapfile -t -O "${#paths[@]}" paths < <("${c}_home_files"); done
  journal_open_run "${paths[@]}"
  trap on_failure ERR
  run_step copy_source "Copy Obuntu to $OBUNTU_SOURCE"
  for c in "${CATEGORIES[@]}"; do
    local -n steps="${c^^}_STEPS"
    local s
    for s in "${steps[@]}"; do run_step "${s%%|*}" "${s#*|}"; done
  done
  trap - ERR
  summary
}

# ---- 5. Summary ----

summary() {
  say ""
  info "Done"
  local s
  for s in "${DONE_STEPS[@]}"; do ok "$s"; done
  cat <<EOF

Next: log out, click the gear on the login screen and pick "Niri".
GNOME stays the default; pick "Ubuntu" there to go back.

  Super+Return  Ghostty          Alt+Space      launcher
  Super+H/J/K/L focus            Super+Shift+T  themes
  Super+Shift+/ all keys

Recovery:
  ./uninstall.sh                      undo everything Obuntu did
  ./uninstall.sh --run $(basename -- "$JOURNAL_RUN")   undo only this run
  From a text console (Ctrl+Alt+F3):  $OBUNTU_SOURCE/uninstall.sh --no-tui

Log: $OBUNTU_LOG
EOF
}

main
