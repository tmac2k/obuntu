#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034,SC2329  # check() evals its condition later
# One scripted check per GNOME coexistence rule (see the spec's "GNOME
# coexistence rules", and README "What it changes"). Each rule is checked
# two ways where it can be: in the code (Obuntu can't do it), and on this
# machine (it hasn't happened). No root needed; nothing on the machine is
# changed (theme-set runs in a throwaway HOME).
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo" || exit 1
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
skip() { echo "skip $1"; }
code() { git ls-files -z -- install.sh uninstall.sh bin lib steps theme-manager session quickshell | xargs -0 cat; }
real_state=${XDG_STATE_HOME:-$HOME/.local/state}/obuntu
installed=0
[[ -d $real_state/restore ]] && installed=1

# 1. Session choice: niri is a second session; the default is not changed.
check "1 session: no code sets the login screen's default session" \
  '! code | grep -nE "SetSession|set-property .*Session|/var/lib/AccountsService|gdm.*custom.conf|DefaultSession"'
check "1 session: niri's entry goes in wayland-sessions, next to GNOME's" \
  'grep -q "NIRI_DESKTOP=/usr/share/wayland-sessions/niri.desktop" steps/session.sh'
if ((installed)); then
  check "1 session: GNOME's session file is still there" \
    '[[ -f /usr/share/wayland-sessions/ubuntu.desktop || -f /usr/share/wayland-sessions/gnome.desktop ]]'
  first=$(find "$real_state/restore" -mindepth 1 -maxdepth 1 -type d | LC_ALL=C sort | head -n 1)
  before=$(awk '/^## session/{on=1;next} /^## /{on=0} on' "$first/baseline.txt" | sed -n 's/^default_session=//p')
  now=$(busctl get-property org.freedesktop.Accounts "/org/freedesktop/Accounts/User$(id -u)" \
    org.freedesktop.Accounts.User Session 2>/dev/null | sed 's/^s //; s/"//g')
  check "1 session: the default is what it was before Obuntu ('${before:-unset}')" '[[ "$now" == "$before" ]]'
else
  skip "1 session: on this machine (Obuntu is not installed)"
fi

# 2. No shared autostart.
check "2 autostart: no code writes an autostart entry" \
  '! code | grep -vE "^[[:space:]]*(#|//)" | grep -nE "/autostart"'
check "2 autostart: session programs start from niri's spawn-at-startup" \
  '[[ $(grep -cE "^spawn-(sh-)?at-startup" session/niri/config.kdl) -ge 4 ]]'
check "2 autostart: nothing of Obuntu's in ~/.config/autostart or /etc/xdg/autostart" \
  '! grep -lsiE "obuntu|niri|quickshell|swaybg|mako|swayidle" "$HOME"/.config/autostart/* /etc/xdg/autostart/*'

# 3. gsettings are opt-in.
check "3 gsettings: the default config has GNOME sync off" \
  'grep -qx "OBUNTU_GNOME_SYNC=0" session/obuntu/config'
check "3 gsettings: only theme-set's GNOME reloader calls gsettings set, behind the opt-in" \
  '[[ $(code | grep -c "gsettings set") == $(grep -c "gsettings set" theme-manager/lib/reloaders.sh uninstall.sh lib/journal.sh | awk -F: "{s+=\$2} END {print s}") ]] &&
   sed -n "/^reload_gnome()/,/^}/p" theme-manager/lib/reloaders.sh | grep -q "OBUNTU_GNOME_SYNC 0) == 1 ]] || return 0"'
check "3 gsettings: theme-set with sync off leaves GNOME byte-identical" 'tests/gnome-sync-test.sh >/dev/null 2>&1'

# 4. Desktop check: session programs are reloaded only inside niri;
# rendering always runs.
H=$TMP/home
mkdir -p "$H" "$TMP/stub"
for c in obuntu makoctl; do printf '#!/bin/sh\necho "%s $*" >>"%s"\n' "$c" "$TMP/calls" >"$TMP/stub/$c"; done
# A stand-in that pgrep -x mako finds (a script's process name is its file name).
printf '#!/bin/sh\nwhile :; do sleep 1; done\n' >"$TMP/stub/mako"
chmod +x "$TMP/stub"/*
"$TMP/stub/mako" &
mako_pid=$!
ts() { HOME=$H PATH=$TMP/stub:$PATH OBUNTU_THEME_APPS="niri quickshell mako wallpaper" XDG_CURRENT_DESKTOP=$1 \
  "$repo/theme-manager/bin/theme-set" "$2" >/dev/null 2>&1; sleep 0.5; }
ts ubuntu:GNOME gruvbox
check "4 desktop: in GNOME, theme-set still renders (niri and Quickshell colors)" \
  'grep -q "\"gruvbox\"" "$H/.config/obuntu/current/palette.json" && [[ -s $H/.config/obuntu/current/niri-colors.kdl ]]'
check "4 desktop: in GNOME, mako and the wallpaper are left alone" '[[ ! -s $TMP/calls ]]'
ts niri rose-pine
check "4 desktop: in niri, mako and the wallpaper are reloaded" \
  'grep -q "^makoctl reload" "$TMP/calls" && grep -q "^obuntu wallpaper" "$TMP/calls"'
kill "$mako_pid" 2>/dev/null; wait "$mako_pid" 2>/dev/null

# 5. Portals: only niri-portals.conf.
check "5 portals: the installer writes niri-portals.conf and no other portal config" \
  '[[ $(grep -ohE "xdg-desktop-portal/[a-z-]+\.conf" steps/*.sh install.sh | sort -u) == "xdg-desktop-portal/niri-portals.conf" ]]'
check "5 portals: no code mentions portals.conf or gnome-portals.conf as a target" \
  '! code | grep -vE "^[[:space:]]*(#|//)" | grep -nE "(^|[^-])portals\.conf|gnome-portals\.conf"'
if ((installed)); then
  check "5 portals: no journal touched portals.conf or gnome-portals.conf" \
    '! grep -hE "\"path\":\"[^\"]*/(gnome-)?portals\.conf\"" "$real_state"/restore/*/journal.jsonl'
fi

# 6. Keyring: reuse gnome-keyring; no other secrets service.
secrets='keepassxc|kwalletmanager|kwalletd|kwallet6|pass-secret-service|oo7|gnome-keyring-daemon --start'
check "6 keyring: no package list or startup line brings another secrets service" \
  '! grep -nE "$secrets" steps/*.sh session/niri/config.kdl'
check "6 keyring: niri's portal config uses gnome-keyring for secrets" \
  'grep -qE "^org.freedesktop.impl.portal.Secret=gnome-keyring" session/xdg-desktop-portal/niri-portals.conf'

# 7. Notifications: mako only in niri.
check "7 notifications: mako is started only by niri's config" \
  '[[ $(code | grep -vE "^[[:space:]]*(#|//)" | grep -cE "(exec|spawn[^ ]*) .*mako( |\"|$)") == 1 ]] && grep -qE "^spawn-sh-at-startup .*exec mako" session/niri/config.kdl'
check "7 notifications: no D-Bus activation file for mako in your home" \
  '! ls "${XDG_DATA_HOME:-$HOME/.local/share}"/dbus-1/services/*mako* 2>/dev/null'
if [[ ${XDG_CURRENT_DESKTOP:-} == *GNOME* ]]; then
  owner=$(busctl --user status org.freedesktop.Notifications 2>/dev/null | sed -n 's/^CommandLine=//p' | cut -c1-60)
  check "7 notifications: in GNOME, GNOME owns the notification service, not mako ($owner)" '[[ -n $owner && $owner != *mako* ]]'
  check "7 notifications: in GNOME, mako is not running" '! pgrep -u "$(id -u)" -x mako >/dev/null'
else
  skip "7 notifications: on this machine (not in a GNOME session)"
fi

# 8. Recovery: the README explains it.
check "8 recovery: the README says to pick GNOME from the gear menu" 'grep -q "click the gear and pick \*\*Ubuntu\*\*" README.md'
check "8 recovery: and to use Ctrl+Alt+F3 and uninstall.sh --no-tui" \
  'grep -q "Ctrl+Alt+F3" README.md && grep -q "uninstall.sh --no-tui" README.md'
check "8 recovery: uninstall.sh runs without a graphical session or a terminal UI" \
  'env -u DISPLAY -u WAYLAND_DISPLAY -u XDG_CURRENT_DESKTOP HOME=$TMP/empty TERM=linux "$repo/uninstall.sh" --no-tui --yes </dev/null >/dev/null 2>&1'

exit $fail
