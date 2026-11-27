#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034,SC2329  # check() evals its condition later
# The themes category end to end, in a throwaway HOME: the installer wires
# every app (stand-ins for the ones that are not installed), theme-set
# switches, and uninstall.sh puts every file back exactly, keeping the edits
# made after install. No root needed: Ghostty and jq must already be
# installed (they are the only packages this category asks for).
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
H=$TMP/home
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
export HOME=$H OBUNTU_THEME_APPS="vim vscode" OBUNTU_NO_SYSTEMD=1 OBUNTU_NO_THEME_DOWNLOAD=1

fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

for p in ghostty jq; do
  dpkg-query -W -f='${db:Status-Abbrev}' "$p" 2>/dev/null | grep -q '^ii' || { echo "skip: $p is not installed"; exit 0; }
done

# Stand-ins for apps that may be missing, so every wiring runs.
mkdir -p "$TMP/stub"
for c in nvim vim.basic starship code btop; do command -v "$c" >/dev/null || printf '#!/bin/sh\nexit 0\n' >"$TMP/stub/$c"; done
chmod +x "$TMP/stub"/* 2>/dev/null
export PATH=$TMP/stub:$PATH

# A home folder with configs of its own.
mkdir -p "$H/.config/ghostty" "$H/.config/btop" "$H/.config/Code/User" "$H/.vscode/extensions" "$H/.local/state"
printf 'font-size = 13\n' >"$H/.config/ghostty/config.ghostty"
printf 'color_theme = "Default"\ntheme_background = True\n' >"$H/.config/btop/btop.conf"
printf '# mine\nalias ll="ls -l"\n' >"$H/.bashrc"
printf '{\n    "workbench.colorTheme": "Default Dark Modern"\n}\n' >"$H/.config/Code/User/settings.json"
printf '[{"identifier":{"id":"some.ext"},"version":"1.0"}]\n' >"$H/.vscode/extensions/extensions.json"
snapshot() { (cd "$H" && find . -path ./.local/state -prune -o \( -type f -o -type l -o -type d \) -print | LC_ALL=C sort; \
  find . -path ./.local/state -prune -o -type f -print0 | xargs -0 sha256sum | LC_ALL=C sort); }
before=$(snapshot)

"$repo/install.sh" --only themes --yes >"$TMP/install.log" 2>&1
check "install succeeds" '[[ $? == 0 ]] || { tail -20 "$TMP/install.log"; false; }'
check "Ghostty reads the theme" 'grep -q "obuntu/current/ghostty.conf" "$H/.config/ghostty/config.ghostty"'
check "Ghostty keeps its own settings" 'grep -q "font-size = 13" "$H/.config/ghostty/config.ghostty" && ! grep -q "font-size = 11" "$H/.config/ghostty/config.ghostty"'
check "Ghostty is translucent" 'grep -qx "background-opacity = 0.75" "$H/.config/ghostty/config.ghostty"'
check "Neovim colorscheme linked" '[[ -L $H/.config/nvim/colors/obuntu.lua ]]'
check "Neovim selects it" 'grep -q "colorscheme, \"obuntu\"" "$H/.config/nvim/init.lua"'
check "Vim colorscheme linked" '[[ -L $H/.vim/colors/obuntu.vim ]]'
check "Vim selects it" 'grep -q "colorscheme obuntu" "$H/.vimrc"'
check "btop shows current" 'grep -qx "color_theme = \"current\"" "$H/.config/btop/btop.conf"'
check "btop theme linked" '[[ -L $H/.config/btop/themes/current.theme && -s $H/.config/btop/themes/current.theme ]]'
check "VS Code theme selected" '[[ $(jq -r ".\"workbench.colorTheme\"" "$H/.config/Code/User/settings.json") == Obuntu ]]'
check "VS Code extension registered" 'jq -e "any(.[]; .identifier.id == \"obuntu.obuntu-theme\")" "$H/.vscode/extensions/extensions.json" >/dev/null'
check "Starship prompt in .bashrc" 'grep -q "starship init bash" "$H/.bashrc"'

ext=$H/.vscode/extensions/obuntu.obuntu-theme/themes/obuntu-color-theme.json
"$H/.local/bin/theme-set" gruvbox >/dev/null
check "theme-set gruvbox" '[[ $("$H/.local/bin/theme-current") == Gruvbox ]]'
check "Ghostty colors follow" 'grep -qx "background = #282828" "$H/.config/obuntu/current/ghostty.conf"'
check "VS Code colors follow" 'grep -qi "#282828" "$ext"'
check "btop colors follow" 'grep -q "#ebdbb2" "$H/.config/btop/themes/current.theme"'
check "Starship colors follow" 'grep -q "^directory = \"#" "$H/.config/obuntu/current/starship.toml"'

# Cycling wallpapers (the launcher's Appearance > Background).
bgs=$H/.config/obuntu/backgrounds/gruvbox
mkdir -p "$bgs" && touch "$bgs/a.png" "$bgs/b.png" "$bgs/c.png"
bg() { readlink "$H/.config/obuntu/current/background"; }
"$H/.local/bin/theme-bg-next" >/dev/null
check "theme-bg-next starts at the first" '[[ $(bg) == "$bgs/a.png" ]]'
"$H/.local/bin/theme-bg-next" >/dev/null
check "theme-bg-next moves on" '[[ $(bg) == "$bgs/b.png" ]]'
check "theme-bg-next --list marks the one shown" '[[ $("$H/.local/bin/theme-bg-next" --list) == "$(printf " \t%s\n*\t%s\n \t%s" "$bgs/a.png" "$bgs/b.png" "$bgs/c.png")" ]]'
"$H/.local/bin/theme-bg-next" --previous >/dev/null
"$H/.local/bin/theme-bg-next" --previous >/dev/null
check "theme-bg-next --previous wraps around" '[[ $(bg) == "$bgs/c.png" ]]'
rm -rf "$H/.config/obuntu/backgrounds"
check "niri focus ring follows" 'grep -q "active-color \"#d79921\"" "$H/.config/obuntu/current/niri-colors.kdl"'

# What happens after install: apps and you change these files.
printf 'update_ms = 1500\n' >>"$H/.config/btop/btop.conf"
echo 'export EDITOR=nvim' >>"$H/.bashrc"
jq --indent 2 '.["editor.fontSize"] = 16' "$H/.config/Code/User/settings.json" >"$TMP/s" && cat "$TMP/s" >"$H/.config/Code/User/settings.json"

"$H/.local/share/obuntu/source/uninstall.sh" --yes >"$TMP/uninstall.log" 2>&1
check "uninstall succeeds" '[[ $? == 0 ]] || { tail -20 "$TMP/uninstall.log"; false; }'
check "later edits survive: btop" 'grep -qx "update_ms = 1500" "$H/.config/btop/btop.conf"'
check "later edits survive: .bashrc" 'grep -qx "export EDITOR=nvim" "$H/.bashrc"'
check "later edits survive: VS Code" '[[ $(jq -r ".\"editor.fontSize\"" "$H/.config/Code/User/settings.json") == 16 ]]'
check "btop theme back" 'grep -qx "color_theme = \"Default\"" "$H/.config/btop/btop.conf" && grep -qx "theme_background = True" "$H/.config/btop/btop.conf"'
check "VS Code theme back" '[[ $(jq -r ".\"workbench.colorTheme\"" "$H/.config/Code/User/settings.json") == "Default Dark Modern" ]]'
# Undo the three later edits by hand: everything else must be exactly as before.
sed -i '/^update_ms = 1500$/d' "$H/.config/btop/btop.conf"
sed -i '/^export EDITOR=nvim$/d' "$H/.bashrc"
printf '{\n    "workbench.colorTheme": "Default Dark Modern"\n}\n' >"$H/.config/Code/User/settings.json"
after=$(snapshot)
check "home folder exactly as before" '[[ "$after" == "$before" ]] || { diff <(echo "$before") <(echo "$after"); false; }'

exit $fail
