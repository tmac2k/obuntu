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
# shellcheck source=lib/tui.sh
. "$OBUNTU_REPO/lib/tui.sh"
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
  --no-tui       plain prompts (the text console fallback; also used
                 without a terminal or when gum can't be fetched)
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
  tui_logo "Obuntu $OBUNTU_VERSION: an Omarchy-style niri session next to GNOME"
  tui_heading "System check"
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

declare -A CATEGORY_LABEL=(
  [session]="Session: niri (built from source) as a second login session"
  [shell]="Shell: the Quickshell launcher and top bar"
  [themes]="Themes: the theme manager and every themed app wired to it"
  [extras]="Extras: Ghostty · btop · htop · Neovim · Vim · Starship · fzf · Nerd Font"
)
# The order the checklist shows them in. (No commas in the labels: gum
# takes the preselected ones as a comma-separated list.)
SHOW_ORDER=(session shell themes extras)

CATEGORIES=()
choose_categories() {
  local c offer=() picked=()
  if [[ -n $ONLY ]]; then
    IFS=, read -r -a picked <<<"$ONLY"
    for c in "${picked[@]}"; do
      [[ " ${ALL_CATEGORIES[*]} " == *" $c "* ]] || die "unknown category '$c' (have: ${ALL_CATEGORIES[*]})"
    done
  fi
  tui_heading "What to install"
  for c in "${SHOW_ORDER[@]}"; do
    [[ -n $ONLY && " ${picked[*]} " != *" $c "* ]] && continue
    if "${c}_present"; then ok "${CATEGORY_LABEL[$c]} (already installed, left off)"
    else offer+=("$c|${CATEGORY_LABEL[$c]}")
    fi
  done
  if ((${#offer[@]} == 0)); then
    refresh_source
    refresh_session_config
    refresh_menu_examples
    ok "nothing to install"; exit 0
  fi
  if [[ -n $ONLY ]]; then
    picked=(); for c in "${offer[@]}"; do picked+=("${c%%|*}"); done
  else
    mapfile -t picked < <(tui_checklist "Space toggles, Enter goes on:" "${offer[@]}")
  fi
  # Keep the install order whatever order they were picked in.
  CATEGORIES=()
  for c in "${ALL_CATEGORIES[@]}"; do [[ " ${picked[*]} " == *" $c "* ]] && CATEGORIES+=("$c"); done
  if [[ ${#CATEGORIES[@]} -eq 0 ]]; then
    say "Nothing picked; nothing changed."; exit 0
  fi
  for c in "${CATEGORIES[@]}"; do
    local why
    why=$("${c}_conflict" || true)
    [[ -z $why ]] || die "$c: $why. Remove it first, or leave $c out with --only."
  done
}

# Everything is installed already, but this checkout may be newer than the
# copy the session runs from (the launcher, the bar, the commands): bring the
# copy up to date. The copy is Obuntu's own folder (a "generated" dir-create),
# so it is refreshed in place, like every install run does.
refresh_source() {
  [[ -d $OBUNTU_SOURCE && ! $OBUNTU_REPO -ef $OBUNTU_SOURCE ]] || return 0
  diff -rq --exclude=.git -- "$OBUNTU_REPO" "$OBUNTU_SOURCE" >/dev/null 2>&1 && return 0
  if [[ $OBUNTU_DRY_RUN == 1 ]]; then say "Would update Obuntu's files in $OBUNTU_SOURCE"; return 0; fi
  tar --exclude=.git -C "$OBUNTU_REPO" -cf - . | tar -C "$OBUNTU_SOURCE" -xf -
  ok "updated Obuntu's files in $OBUNTU_SOURCE (log out and back in to niri, or reload the launcher)"
}

# The niri config is written once, by the session step, so a newer one in the
# checkout (new keys, say) never reached ~/.config. Write it through the
# journal, like an install does: the old file is kept in a new restore point.
refresh_session_config() {
  [[ -z $ONLY || ",$ONLY," == *,session,* ]] || return 0
  session_present || return 0
  cmp -s -- "$OBUNTU_REPO/session/niri/config.kdl" "$NIRI_HOME_CONFIG" &&
    cmp -s -- "$OBUNTU_REPO/session/xdg-desktop-portal/niri-portals.conf" "$NIRI_PORTALS" && return 0
  if [[ $OBUNTU_DRY_RUN == 1 ]]; then say "Would update $NIRI_HOME_CONFIG"; return 0; fi
  journal_open_run "$NIRI_HOME_CONFIG" "$NIRI_PORTALS"
  session_step_config
  ok "updated $NIRI_HOME_CONFIG; niri reloads it by itself (old copy: ./uninstall.sh --run $(basename -- "$JOURNAL_RUN"))"
}

# The launcher's example command files: new ones, and newer versions of the
# ones you haven't edited, through the journal (old copies in a restore point).
refresh_menu_examples() {
  [[ -z $ONLY || ",$ONLY," == *,shell,* ]] || return 0
  shell_present || return 0
  local todo=() paths=() f
  mapfile -t todo < <(shell_examples_todo)
  ((${#todo[@]})) || return 0
  if [[ $OBUNTU_DRY_RUN == 1 ]]; then say "Would update the launcher's example commands: ${todo[*]}"; return 0; fi
  for f in "${todo[@]}"; do paths+=("$MENU_COMMANDS/$f"); done
  journal_open_run "${paths[@]}"
  shell_step_examples
  ok "updated the launcher's example commands: ${todo[*]} (old copies: ./uninstall.sh --run $(basename -- "$JOURNAL_RUN"))"
}

# ---- 3. Review ----

review_text() {
  local c f
  say "Categories: ${CATEGORIES[*]}"
  for c in "${CATEGORIES[@]}"; do
    say ""
    if [[ $c == themes ]]; then
      say "[$c] apps to wire to the theme:"
      themes_todo | sed 's/^\([a-z]*\)|/    \1: /'
    fi
    say "[$c] apt packages to install:"
    if [[ -n $("${c}_missing_packages") ]]; then "${c}_missing_packages" | tr '\n' ' ' | fold -s -w 76 | sed 's/^/    /'; echo
    else echo "    (none)"
    fi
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
}

details_text() {
  say "Pinned sources (a build refuses to start unless the checked-out commit matches):"
  say "    niri $NIRI_TAG ($NIRI_COMMIT)"
  say "    Quickshell $QUICKSHELL_TAG ($QUICKSHELL_COMMIT)"
  say "    JetBrainsMono Nerd Font $NERDFONT_TAG (SHA-256 $NERDFONT_SHA256)"
  ((TUI)) && say "    gum $GUM_VERSION, in $GUM_DIR/ (deleted by uninstall.sh)"
  say "Before anything changes, the restore point records: the dpkg package list,"
  say "gsettings and dconf, the login screen's default session, and checksums of"
  say "every file above. A journal line is written (and synced) before each change."
  say "Build cache: $OBUNTU_CACHE/build (uninstall.sh --purge deletes it)"
  say "Log of this run: $OBUNTU_LOG"
}

# review: 0 to go ahead, 2 to pick the categories again.
review() {
  tui_heading "Review"
  if ((TUI)); then
    review_text | gum style --border normal --border-foreground "$TUI_DIM" --padding "0 1" --
  else
    review_text
  fi
  if [[ $OBUNTU_DRY_RUN == 1 ]]; then say ""; say "Dry run: nothing was changed."; exit 0; fi
  local ans
  while :; do
    ans=$(choose "Go ahead?" "Yes, install" "Change" "Details") || { say "Cancelled; nothing changed."; exit 1; }
    case $ans in
      "Yes, install") return 0 ;;
      Change) ONLY=''; return 2 ;;
      Details) echo; details_text; echo ;;
    esac
  done
}

# Timeshift, or a btrfs or ZFS root: offer a system snapshot first. Optional,
# never required, and not journaled (it is your safety net, not Obuntu's).
offer_snapshot() {
  local fstype cmd=()
  fstype=$(findmnt -n -o FSTYPE / 2>/dev/null || true)
  if have timeshift; then cmd=(timeshift --create --comments "before Obuntu $(timestamp)")
  elif [[ $fstype == btrfs ]] && have snapper; then cmd=(snapper create --description "before Obuntu")
  elif [[ $fstype == zfs ]] && have zfs; then cmd=(zfs snapshot "$(findmnt -n -o SOURCE /)@obuntu-$(timestamp)")
  else return 0
  fi
  [[ $OBUNTU_YES == 1 ]] && return 0
  confirm "Take a system snapshot first with ${cmd[0]}? (optional)" n || return 0
  run_sudo "${cmd[@]}" || warn "the snapshot failed; going on without it"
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

# Ask for the sudo password once, before the progress screen, and keep it
# fresh while the steps run (a prompt would fight the spinner).
_sudo_keepalive=''
sudo_upfront() {
  local c need=0
  for c in "${CATEGORIES[@]}"; do [[ -n $("${c}_sudo_commands") ]] && need=1; done
  ((need)) || return 0
  say "Some steps need sudo; it asks for your password once, now."
  run_sudo -v || die "sudo is needed for the commands listed in the review"
  ( while kill -0 "$$" 2>/dev/null; do sleep 50; sudo -n -v 2>/dev/null || exit; done ) &
  _sudo_keepalive=$!
}

# The state folder holds the journals, so it can't be journaled itself.
# Which of its parents (~/.local/state, ~/.local) it had to create is noted
# in it instead, and uninstall.sh removes those too if they are empty.
state_dir_create() {
  local d=$OBUNTU_STATE made=()
  [[ -d $d ]] && return 0
  while [[ ! -e $d ]]; do made+=("$d"); d=$(dirname -- "$d"); done
  mkdir -p -- "$OBUNTU_STATE"
  printf '%s\n' "${made[@]:1}" >"$OBUNTU_STATE/created-parents"
}

CURRENT_STEP=''
DONE_STEPS=()

run_step() {
  local fn=$1 label=$2
  CURRENT_STEP=$label
  if ((TUI)); then
    tui_spin_start "$label"
    log "==> $label"
    # The step's output goes to the log; on_failure puts the terminal back.
    "$fn" >>"$OBUNTU_LOG" 2>&1
    tui_spin_stop
    ok "$label"
  else
    info "$label"
    "$fn"
    ok "$label"
  fi
  DONE_STEPS+=("$label")
}

on_failure() {
  local status=$?
  trap - ERR
  set +e
  exec 1>&3 2>&4
  tui_spin_stop
  printf '  %s✗%s %s\n' "$_c_red" "$_c_off" "${CURRENT_STEP:-setup}"
  err "step failed: ${CURRENT_STEP:-setup} (exit $status). Log: $OBUNTU_LOG"
  ((TUI)) && { say "The end of the log:"; tail -n 12 "$OBUNTU_LOG" | sed 's/^/    /'; }
  [[ -n $JOURNAL_RUN ]] || exit "$status"
  local ans
  ans=$(choose "What now?" "Roll back this run" "Keep what worked") || ans="Roll back this run"
  if [[ $ans == "Roll back this run" ]]; then
    tui_heading "Rolling back"
    journal_undo_run "$JOURNAL_RUN" 1
    if ((UNDO_FAILED == 0)); then
      rm -rf -- "$JOURNAL_RUN"
      if rmdir -- "$OBUNTU_RESTORE" 2>/dev/null; then
        # No install left: the state folder goes too, and the log with it,
        # so keep a copy of the log in /tmp.
        local saved
        saved=$(mktemp "${TMPDIR:-/tmp}/obuntu-install-$(timestamp).XXXX.log")
        cp -- "$OBUNTU_LOG" "$saved" 2>/dev/null
        state_remove
        OBUNTU_LOG=$saved
        say "Log of this run: $OBUNTU_LOG"
      fi
      ok "rolled back; the system is as it was before this run"
    else
      err "some actions could not be undone; run ./uninstall.sh to retry"
    fi
  else
    say "Kept. ./uninstall.sh --run $(basename -- "$JOURNAL_RUN") undoes this run later."
  fi
  exit "$status"
}

cleanup() {
  tui_spin_stop
  [[ -n $_sudo_keepalive ]] && kill "$_sudo_keepalive" 2>/dev/null
  return 0
}

main() {
  exec 3>&1 4>&2
  trap cleanup EXIT
  tui_init
  preflight
  if [[ $OBUNTU_DRY_RUN != 1 ]]; then
    state_dir_create
    mkdir -p -- "$OBUNTU_LOGS"
    OBUNTU_LOG=$OBUNTU_LOGS/install-$(timestamp).log
  fi
  local rc
  while :; do
    choose_categories
    rc=0; review || rc=$?
    ((rc == 2)) || break
  done
  offer_snapshot
  sudo_upfront
  local paths=() c
  for c in "${CATEGORIES[@]}"; do mapfile -t -O "${#paths[@]}" paths < <("${c}_home_files"); done
  tui_heading "Installing"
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
  local lines=() s run
  run=$(basename -- "$JOURNAL_RUN")
  lines+=("Obuntu is installed: ${CATEGORIES[*]}" "")
  for s in "${DONE_STEPS[@]}"; do lines+=("✓ $s"); done
  if ((${#OBUNTU_NOTES[@]})); then
    lines+=("" "Left for you:")
    for s in "${OBUNTU_NOTES[@]}"; do lines+=("  • $s"); done
  fi
  lines+=(""
    "Next: log out, click the gear on the login screen and pick \"Niri\"."
    "GNOME stays the default; pick \"Ubuntu\" there to go back."
    ""
    "  Super+Return   Ghostty        Super+Space    launcher"
    "  Super+H/J/K/L  focus          Super+Shift+T  themes"
    "  Super+Shift+/  every key"
    ""
    "Recovery:"
    "  ./uninstall.sh                      undo everything Obuntu did"
    "  ./uninstall.sh --run $run   undo only this run"
    "  obuntu doctor                       check for drift and half-done steps"
    "  From a text console (Ctrl+Alt+F3):  $OBUNTU_SOURCE/uninstall.sh --no-tui"
    ""
    "Log: $OBUNTU_LOG")
  tui_heading "Done"
  tui_box "${lines[@]}"
}

main
