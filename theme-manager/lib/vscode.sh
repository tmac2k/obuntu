# shellcheck shell=bash disable=SC2034
# VS Code in the theme's colors. Every theme renders themed/vscode-theme.json
# (ported from Omarchy's, MIT), which is installed as a local extension,
# "Obuntu", in ~/.vscode/extensions/obuntu.obuntu-theme. Nothing comes from
# the Marketplace.
#
# The installer wires it once (journaled, so uninstall undoes exactly that):
# the extension folder, its entry in extensions.json, and in settings.json
# workbench.colorTheme = "Obuntu" plus the Nerd Font for the editor and the
# terminal. After that, a theme switch only rewrites the extension's files.

VSCODE_USER="${OBUNTU_VSCODE_USER:-${XDG_CONFIG_HOME:-$HOME/.config}/Code/User}"
VSCODE_SETTINGS="$VSCODE_USER/settings.json"
VSCODE_EXTENSIONS="${OBUNTU_VSCODE_EXTENSIONS:-$HOME/.vscode/extensions}"
VSCODE_THEME_ID="obuntu.obuntu-theme"
VSCODE_THEME_LABEL="Obuntu"
VSCODE_EXT_DIR="$VSCODE_EXTENSIONS/$VSCODE_THEME_ID"
# A color theme cannot carry a font, so these are set in settings.json.
VSCODE_FONTS=(
  "editor.fontFamily|'JetBrainsMono Nerd Font', 'JetBrains Mono', monospace"
  "terminal.integrated.fontFamily|'JetBrainsMono Nerd Font Mono', 'JetBrains Mono', monospace"
)

vscode_installed() {
  command -v code >/dev/null 2>&1 || [[ -d $VSCODE_USER || -d /usr/share/code || -d /snap/code ]]
}

# Writes the extension from current/vscode-theme.json. Its version stays
# 1.0.0, so extensions.json never changes after install; VS Code watches the
# theme file itself (_watch) and recolors open windows.
vscode_write_extension() {
  local dir=${1:-$VSCODE_EXT_DIR} src="$CURRENT/vscode-theme.json" ui=vs-dark
  [[ -f $src ]] || return 1
  [[ $(palette_get mode) != light ]] || ui=vs
  mkdir -p "$dir/themes"
  cat "$src" >"$dir/themes/obuntu-color-theme.json.tmp"
  mv -f "$dir/themes/obuntu-color-theme.json.tmp" "$dir/themes/obuntu-color-theme.json"
  cat >"$dir/package.json.tmp" <<EOF
{
  "name": "obuntu-theme",
  "displayName": "Obuntu",
  "description": "The current Obuntu theme's colors, written by theme-set. Uninstalling Obuntu removes it.",
  "publisher": "obuntu",
  "version": "1.0.0",
  "engines": { "vscode": "^1.70.0" },
  "categories": ["Themes"],
  "contributes": {
    "themes": [{
      "label": "$VSCODE_THEME_LABEL",
      "uiTheme": "$ui",
      "path": "./themes/obuntu-color-theme.json",
      "_watch": true
    }]
  }
}
EOF
  mv -f "$dir/package.json.tmp" "$dir/package.json"
}

# After a theme switch: only when the installer wired VS Code.
vscode_apply() {
  [[ -d $VSCODE_EXT_DIR ]] || return 0
  vscode_write_extension || warn "theme: VS Code: the current theme has no vscode-theme.json (try theme-refresh)"
}
