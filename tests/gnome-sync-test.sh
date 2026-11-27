#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034,SC2329  # check() evals its condition later
# GNOME coexistence for the theme manager:
# - with OBUNTU_GNOME_SYNC off (the default), theme-set leaves every
#   org.gnome.desktop key and all of dconf byte-identical (read from the real
#   session; nothing is written there);
# - with it on, theme-set only sets color-scheme and the four font keys, and
#   keeps each old value (checked against a stand-in gsettings, so the real
#   GNOME is not changed).
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
export HOME=$TMP/home OBUNTU_THEME_APPS="gnome mako wallpaper niri quickshell"
mkdir -p "$HOME"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

if command -v gsettings >/dev/null && gsettings list-schemas | grep -qx org.gnome.desktop.interface; then
  g1=$(gsettings list-recursively | grep "^org.gnome.desktop"); d1=$(dconf dump / 2>/dev/null)
  for t in gruvbox catppuccin-latte tmac2k; do "$repo/theme-manager/bin/theme-set" "$t" >/dev/null; done
  g2=$(gsettings list-recursively | grep "^org.gnome.desktop"); d2=$(dconf dump / 2>/dev/null)
  check "sync off: all org.gnome.desktop.* keys identical ($(wc -l <<<"$g1") keys)" '[[ -n "$g1" && "$g1" == "$g2" ]]'
  check "sync off: dconf identical" '[[ "$d1" == "$d2" ]]'
else
  echo "skip: no GNOME settings here"
fi

# Sync on, against a stand-in.
mkdir -p "$TMP/stub" "$HOME/.config/obuntu"
cat >"$TMP/stub/gsettings" <<'STUB'
#!/bin/sh
f="$HOME/gsettings.log" v="$HOME/gs.$2.$3"
case "$3" in color-scheme) d="'default'" ;; monospace-font-name) d="'Ubuntu Mono 13'" ;; *) d="'Ubuntu Sans 11'" ;; esac
case "$1" in
  get) cat "$v" 2>/dev/null || echo "$d" ;;
  set) echo "set $2 $3 $4" >>"$f"; echo "$4" >"$v" ;;
esac
STUB
chmod +x "$TMP/stub/gsettings"
echo 'OBUNTU_GNOME_SYNC=1' >"$HOME/.config/obuntu/config"
PATH=$TMP/stub:$PATH "$repo/theme-manager/bin/theme-set" gruvbox >/dev/null
check "sync on: dark theme sets prefer-dark" 'grep -qx "set org.gnome.desktop.interface color-scheme '"'"'prefer-dark'"'"'" "$HOME/gsettings.log"'
before=$HOME/.local/state/obuntu/gnome-sync.before
check "sync on: old color-scheme kept for uninstall" 'grep -qxF "org.gnome.desktop.interface	color-scheme	'"'"'default'"'"'" "$before"'
check "sync on: the UI font becomes the Nerd Font, same size" '[[ $(cat "$HOME/gs.org.gnome.desktop.interface.font-name") == "'"'"'JetBrainsMono Nerd Font 11'"'"'" ]]'
check "sync on: the monospace font becomes the Nerd Font, same size" '[[ $(cat "$HOME/gs.org.gnome.desktop.interface.monospace-font-name") == "'"'"'JetBrainsMono Nerd Font 13'"'"'" ]]'
check "sync on: old fonts kept for uninstall" 'grep -qxF "org.gnome.desktop.interface	monospace-font-name	'"'"'Ubuntu Mono 13'"'"'" "$before" && [[ $(wc -l <"$before") == 5 ]]'
PATH=$TMP/stub:$PATH "$repo/theme-manager/bin/theme-set" catppuccin-latte >/dev/null
check "sync on: light theme sets default" '[[ $(cat "$HOME/gs.org.gnome.desktop.interface.color-scheme") == "'"'"'default'"'"'" ]]'
check "sync on: each old value is kept once, from before the first change" '[[ $(wc -l <"$before") == 5 ]]'
check "sync on: only color-scheme and the font keys are touched" \
  '! grep -vE " (color-scheme|font-name|document-font-name|monospace-font-name|titlebar-font) " "$HOME/gsettings.log"'
exit $fail
