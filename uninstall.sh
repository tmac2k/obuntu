#!/usr/bin/env bash
# Obuntu uninstaller. Replays every restore point's journal in reverse,
# newest run first, so the machine goes back to how it was before Obuntu.
# Works from a text console (Ctrl+Alt+F3) with no graphical session.
#
#   ./uninstall.sh [--run TIMESTAMP] [--purge] [--yes] [--no-tui]
set -uo pipefail

# This script deletes the folder it lives in, so it runs from a copy.
if [[ -z ${OBUNTU_UNINSTALL_COPY:-} ]]; then
  here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/obuntu-uninstall.XXXXXX")
  mkdir -p -- "$tmp/lib"
  cp -- "$here/uninstall.sh" "$tmp/"
  cp -- "$here/lib/common.sh" "$here/lib/journal.sh" "$here/lib/tui.sh" "$tmp/lib/"
  OBUNTU_UNINSTALL_COPY=$tmp exec bash "$tmp/uninstall.sh" "$@"
fi
trap 'rm -rf -- "$OBUNTU_UNINSTALL_COPY"' EXIT
lib=$OBUNTU_UNINSTALL_COPY/lib
# shellcheck source=lib/common.sh
. "$lib/common.sh"
# shellcheck source=lib/journal.sh
. "$lib/journal.sh"
# shellcheck source=lib/tui.sh
. "$lib/tui.sh"

RUN=''
PURGE=0
NO_TUI=0
usage() {
  cat <<EOF
Usage: uninstall.sh [options]

  --run TIMESTAMP  undo only that run (see the folders in $OBUNTU_RESTORE)
  --purge          also delete the build cache in $OBUNTU_CACHE
  --yes            no questions: files you changed since are kept
  --no-tui         plain prompts (also used without a terminal, on a text
                   console, or when the installer's gum is not in the cache)
  -h, --help       this text
EOF
}
while (($#)); do
  case $1 in
    --run) RUN=${2:?--run needs a timestamp}; shift ;;
    --run=*) RUN=${1#*=} ;;
    --purge) PURGE=1 ;;
    --yes | -y) OBUNTU_YES=1 ;;
    --no-tui) NO_TUI=1 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done

OBUNTU_LOG=$(mktemp "${TMPDIR:-/tmp}/obuntu-uninstall-$(timestamp).XXXX.log")
# gum only if the installer left it in the cache: uninstall works offline.
tui_init no-fetch

runs=()
if [[ -n $RUN ]]; then
  [[ $RUN =~ ^[0-9]{8}T[0-9]{6}$ ]] || die "--run takes a restore point's name, such as 20261126T213903"
  [[ -d $OBUNTU_RESTORE/$RUN ]] || die "no restore point $RUN in $OBUNTU_RESTORE"
  runs=("$OBUNTU_RESTORE/$RUN")
elif [[ -d $OBUNTU_RESTORE ]]; then
  mapfile -t runs < <(find "$OBUNTU_RESTORE" -mindepth 1 -maxdepth 1 -type d | LC_ALL=C sort -r)
fi

if ((${#runs[@]} == 0)); then
  say "No Obuntu restore points found; nothing to undo."
else
  tui_heading "Obuntu uninstall"
  say "Runs to undo, newest first:"
  for r in "${runs[@]}"; do say "  $(basename -- "$r")"; done
  if [[ ${XDG_CURRENT_DESKTOP:-} == *niri* ]]; then
    warn "you are in the niri session; it keeps running until you log out."
  fi
  confirm "Undo them?" y || exit 1
fi

for r in "${runs[@]}"; do
  tui_heading "Undoing $(basename -- "$r")"
  before=$UNDO_FAILED
  journal_undo_run "$r" "$PURGE"
  if ((UNDO_FAILED == before)); then rm -rf -- "$r"; ok "undone"
  else err "parts of $(basename -- "$r") could not be undone; it is kept so you can retry"
  fi
done

if [[ -z $RUN && $UNDO_FAILED == 0 ]]; then
  # theme-set with OBUNTU_GNOME_SYNC=1 kept GNOME's value from before.
  if [[ -f $OBUNTU_STATE/gnome-sync.before ]] && have gsettings; then
    while IFS=$'\t' read -r schema key value; do
      [[ -n $schema && -n $key ]] || continue
      gsettings set "$schema" "$key" "$value" && ok "GNOME $key back to $value"
    done <"$OBUNTU_STATE/gnome-sync.before"
  fi
  if ((PURGE)); then rm -rf -- "$OBUNTU_CACHE"; fi
  state_remove
elif [[ -n $RUN ]]; then
  rmdir -- "$OBUNTU_RESTORE" 2>/dev/null && state_remove
fi

if ((${#UNDO_KEPT[@]})); then
  say ""
  say "Kept, because they changed after Obuntu wrote them or are not empty:"
  for k in "${UNDO_KEPT[@]}"; do say "  $k"; done
fi
say ""
if ((UNDO_FAILED)); then
  err "uninstall incomplete; run it again. Log: $OBUNTU_LOG"
  exit 1
fi
ok "Obuntu is uninstalled. Log: $OBUNTU_LOG"
[[ -z $RUN ]] && say "The login screen offers only the sessions you had before."
exit 0
