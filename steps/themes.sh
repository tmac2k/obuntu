# shellcheck shell=bash disable=SC2034,SC2016,SC2153
# (SC2016: the lines below go into config files as written. SC2153: OBUNTU_LOG is set by install.sh.)
# Category "themes": the theme manager (theme-set and friends), then every
# themed app wired to read the current theme. Ghostty is always made sure of
# (installed if missing); the other apps are wired when they are installed
# (the extras category installs them). htop needs no wiring: it draws with
# the terminal's 16 colors, so it follows Ghostty's theme by itself.
#
# Each wiring is one small, journaled change that uninstall takes back out:
# a marked block of lines, a link, or a single setting.

THEMES_PACKAGES=(ghostty jq git)
THEME_COMMANDS=(theme-set theme-update theme-refresh theme-list theme-current theme-bg-next theme-bg-set theme-pick theme-color theme-dark-mode)
XDG_CFG=${XDG_CONFIG_HOME:-$HOME/.config}
OBUNTU_CFG=$XDG_CFG/obuntu
OBUNTU_CURRENT=$OBUNTU_CFG/current
SYSTEMD_USER=$XDG_CFG/systemd/user
THEME_TIMER=obuntu-theme-update.timer

GHOSTTY_LINE='config-file = ?"~/.config/obuntu/current/ghostty.conf"'
# Ghostty's look, set only where your config doesn't set the key already: a
# translucent, blurred background like Kadomo's, and a slightly smaller font.
GHOSTTY_SETTINGS=("background-opacity|0.75" "background-blur|20" "font-size|11")
NVIM_LUA_LINES='vim.o.termguicolors = true
pcall(vim.cmd.colorscheme, "obuntu")'
NVIM_VIM_LINES='set termguicolors
silent! colorscheme obuntu'
# Vim leaves out its defaults when a vimrc exists, so a vimrc made here loads them.
VIM_DEFAULTS='unlet! skip_defaults_vim
source $VIMRUNTIME/defaults.vim'
VIM_LINES="syntax on
if has('termguicolors')
  set termguicolors
endif
silent! colorscheme obuntu"
STARSHIP_LINES='if command -v starship >/dev/null 2>&1 && [ -f "$HOME/.config/obuntu/current/starship.toml" ]; then
  export STARSHIP_CONFIG="$HOME/.config/obuntu/current/starship.toml"
  eval "$(starship init bash)"
fi'

# vscode.sh reads the rendered palette with this (the theme manager has its own).
palette_get() { awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' "${2:-$OBUNTU_CURRENT/palette.tsv}" 2>/dev/null; }

ghostty_config_file() {
  local f
  for f in "$XDG_CFG/ghostty/config.ghostty" "$XDG_CFG/ghostty/config"; do
    [[ -f $f ]] && { printf '%s' "$f"; return; }
  done
  printf '%s' "$XDG_CFG/ghostty/config.ghostty"
}
# The GHOSTTY_SETTINGS entries whose key FILE doesn't set yet.
ghostty_unset_settings() {
  local s
  for s in "${GHOSTTY_SETTINGS[@]}"; do conf_get "$1" "${s%%|*}" >/dev/null || printf '%s\n' "$s"; done
}
nvim_init() {
  if [[ -f $XDG_CFG/nvim/init.vim && ! -f $XDG_CFG/nvim/init.lua ]]; then printf '%s' "$XDG_CFG/nvim/init.vim"
  else printf '%s' "$XDG_CFG/nvim/init.lua"
  fi
}
vimrc_file() {
  if [[ -f $HOME/.vim/vimrc && ! -f $HOME/.vimrc ]]; then printf '%s' "$HOME/.vim/vimrc"; else printf '%s' "$HOME/.vimrc"; fi
}
has_block() { [[ -f $1 ]] && grep -qF -- "$OBUNTU_BLOCK_BEGIN" "$1"; }
has_vim() { command -v vim.basic >/dev/null || command -v vim.gtk3 >/dev/null || command -v vim.nox >/dev/null; }

# The wirings still to do, one "app|what" line each: the plan, the review
# screen, and whether the category counts as already installed.
themes_todo() {
  local f
  [[ -L $OBUNTU_BIN/theme-set ]] || echo "commands|link theme-* into $OBUNTU_BIN"
  [[ -d $OBUNTU_DATA/themes ]] || echo "download|$OBUNTU_DATA/themes/: every theme and wallpaper from the theme sources (about 450 MB, git)"
  [[ -f $SYSTEMD_USER/$THEME_TIMER ]] || echo "timer|$SYSTEMD_USER/$THEME_TIMER: look for new themes once a day"
  [[ -s $OBUNTU_CFG/current-theme ]] || echo "theme|apply the first theme to $OBUNTU_CURRENT/"
  f=$(ghostty_config_file); has_block "$f" || echo "ghostty|$f: add config-file for the theme's colors"
  [[ -n $(ghostty_unset_settings "$f") ]] && echo "ghostty|$f: translucent background, font size 11"
  if command -v nvim >/dev/null; then
    [[ -L $XDG_CFG/nvim/colors/obuntu.lua ]] || echo "neovim|$XDG_CFG/nvim/colors/obuntu.lua: link to the theme's colorscheme"
    if [[ -d $XDG_CFG/nvim/lua/plugins ]]; then
      [[ -e $XDG_CFG/nvim/lua/plugins/theme.lua || -L $XDG_CFG/nvim/lua/plugins/theme.lua ]] || echo "neovim|$XDG_CFG/nvim/lua/plugins/theme.lua: LazyVim colorscheme"
    else
      has_block "$(nvim_init)" || echo "neovim|$(nvim_init): select the obuntu colorscheme"
    fi
  fi
  if has_vim; then
    [[ -L $HOME/.vim/colors/obuntu.vim ]] || echo "vim|$HOME/.vim/colors/obuntu.vim: link to the theme's colorscheme"
    has_block "$(vimrc_file)" || echo "vim|$(vimrc_file): select the obuntu colorscheme"
  fi
  if command -v btop >/dev/null; then
    [[ -L $XDG_CFG/btop/themes/current.theme ]] || echo "btop|$XDG_CFG/btop/themes/current.theme: link to the theme's colors"
    [[ $(conf_get "$XDG_CFG/btop/btop.conf" color_theme 2>/dev/null) == '"current"' ]] || echo "btop|$XDG_CFG/btop/btop.conf: color_theme = \"current\", theme_background = False"
  fi
  if vscode_installed; then
    [[ -d $VSCODE_EXT_DIR ]] || echo "vscode|$VSCODE_EXT_DIR: the Obuntu color theme extension"
    [[ $(jq -r '.["workbench.colorTheme"] // empty' "$VSCODE_SETTINGS" 2>/dev/null) == Obuntu ]] || echo "vscode|$VSCODE_SETTINGS: workbench.colorTheme = Obuntu, Nerd Font"
  fi
  if command -v starship >/dev/null && ! has_block "$HOME/.bashrc"; then
    echo "starship|$HOME/.bashrc: the Obuntu prompt (unless you already start Starship or another prompt)"
  fi
}

themes_missing_packages() {
  local p
  for p in "${THEMES_PACKAGES[@]}"; do pkg_installed "$p" || printf '%s\n' "$p"; done
}
themes_present() { [[ -z $(themes_missing_packages) && -z $(themes_todo) ]]; }
themes_conflict() { :; }
themes_root_files() { :; }
themes_home_files() {
  printf '%s\n' "$OBUNTU_CFG/ (config, current-theme, current/ with every rendered file)"
  themes_todo | cut -d'|' -f2 | grep '^/' | sed 's/: .*//' | sort -u
}
themes_sudo_commands() {
  local missing
  missing=$(themes_missing_packages | tr '\n' ' ')
  [[ -z $missing ]] || echo "sudo apt-get install -y --no-install-recommends -- ${missing% }"
}

themes_step_packages() {
  local missing
  mapfile -t missing < <(themes_missing_packages)
  ((${#missing[@]} == 0)) || j_apt_install "${missing[@]}"
  command -v ghostty >/dev/null || { err "Ghostty is still not installed"; return 1; }
}

themes_step_commands() {
  local c
  j_link "$OBUNTU_SOURCE/theme-manager" "$OBUNTU_DATA/theme-manager"
  for c in "${THEME_COMMANDS[@]}"; do
    j_link "$OBUNTU_SOURCE/theme-manager/bin/$c" "$OBUNTU_BIN/$c"
  done
}

themes_step_download() {
  j_mkdir "$OBUNTU_DATA/theme-sources" generated
  j_mkdir "$OBUNTU_DATA/themes" generated
  # The tests set OBUNTU_NO_THEME_DOWNLOAD=1 so they never fetch 450 MB.
  [[ ${OBUNTU_NO_THEME_DOWNLOAD:-0} == 1 ]] && return 0
  info "Downloading themes and wallpapers (a few minutes the first time)"
  OBUNTU_THEME_APPS=none "$OBUNTU_SOURCE/theme-manager/bin/theme-update" 2>&1 | tee -a "$OBUNTU_LOG" | sed 's/^/  /' || true
  # Offline is fine: the bundled themes are used until the next update.
  [[ -n $(ls -A "$OBUNTU_DATA/themes" 2>/dev/null) ]] || warn "no themes downloaded (offline?); the bundled ones are used, and the daily update tries again"
}

themes_step_timer() {
  j_write "$OBUNTU_SOURCE/session/systemd/obuntu-theme-update.service" "$SYSTEMD_USER/obuntu-theme-update.service"
  j_write "$OBUNTU_SOURCE/session/systemd/$THEME_TIMER" "$SYSTEMD_USER/$THEME_TIMER"
  j_mkdir "$SYSTEMD_USER/timers.target.wants"
  j_systemd_user_enable "$THEME_TIMER"
}

themes_step_apply() {
  local name
  j_mkdir "$OBUNTU_CFG"
  [[ -e $OBUNTU_CFG/config ]] || j_write "$OBUNTU_SOURCE/session/obuntu/config" "$OBUNTU_CFG/config"
  j_mkdir "$OBUNTU_CURRENT" generated
  j_generated "$OBUNTU_CFG/current-theme"
  name=$(head -n 1 "$OBUNTU_CFG/current-theme" 2>/dev/null || true)
  "$OBUNTU_SOURCE/theme-manager/bin/theme-set" "${name:-tmac2k}" >>"$OBUNTU_LOG" 2>&1 ||
    { err "theme-set failed; see $OBUNTU_LOG"; return 1; }
  ok "theme: $("$OBUNTU_SOURCE/theme-manager/bin/theme-current")"
}

themes_step_ghostty() {
  local f
  f=$(ghostty_config_file)
  j_block "$f" "#" "# Colors from the current Obuntu theme (theme-set changes them live).
$GHOSTTY_LINE"
  ok "Ghostty reads the theme ($f)"
  local s
  while IFS= read -r s; do
    [[ -n $s ]] && j_conf_set "$f" "${s%%|*}" "${s#*|}"
  done < <(ghostty_unset_settings "$f")
  ok "Ghostty: translucent background and font size (keys you set yourself are kept)"
}

themes_step_editors() {
  if command -v nvim >/dev/null; then
    j_link "$OBUNTU_CURRENT/neovim-colors.lua" "$XDG_CFG/nvim/colors/obuntu.lua"
    if [[ -d $XDG_CFG/nvim/lua/plugins ]]; then
      # LazyVim loads every spec in lua/plugins; a theme.lua of yours stays.
      if [[ ! -e $XDG_CFG/nvim/lua/plugins/theme.lua && ! -L $XDG_CFG/nvim/lua/plugins/theme.lua ]]; then
        j_link "$OBUNTU_CURRENT/neovim.lua" "$XDG_CFG/nvim/lua/plugins/theme.lua"
      fi
    elif [[ $(nvim_init) == *.lua ]]; then
      j_block "$(nvim_init)" "--" "$NVIM_LUA_LINES"
    else
      j_block "$(nvim_init)" '"' "$NVIM_VIM_LINES"
    fi
    ok "Neovim shows the obuntu colorscheme"
  else
    say "  Neovim is not installed; skipped (the extras category installs it)"
  fi
  if has_vim; then
    j_link "$OBUNTU_CURRENT/vim-colors.vim" "$HOME/.vim/colors/obuntu.vim"
    if [[ -e $(vimrc_file) ]]; then j_block "$(vimrc_file)" '"' "$VIM_LINES"
    else j_block "$(vimrc_file)" '"' "$VIM_DEFAULTS"$'\n'"$VIM_LINES"
    fi
    ok "Vim shows the obuntu colorscheme"
  else
    say "  Vim (with syntax colors; not vim-tiny) is not installed; skipped"
  fi
  if command -v htop >/dev/null; then ok "htop follows Ghostty's colors (nothing to change)"; fi
}

themes_step_btop() {
  command -v btop >/dev/null || { say "  btop is not installed; skipped"; return 0; }
  local link=$XDG_CFG/btop/themes/current.theme conf=$XDG_CFG/btop/btop.conf
  if [[ -e $link && ! -L $link ]]; then
    warn "$link is a file of yours; btop keeps it"; return 0
  fi
  j_link "$OBUNTU_CURRENT/btop.theme" "$link"
  j_conf_set "$conf" color_theme '"current"'
  # An empty main_bg keeps the terminal's background (and Ghostty's opacity).
  j_conf_set "$conf" theme_background False
  ok "btop shows the theme"
}

themes_step_vscode() {
  vscode_installed || { say "  VS Code is not installed; skipped (re-run the installer after installing it)"; return 0; }
  local entry row key value rc
  j_mkdir "$VSCODE_EXTENSIONS"
  if [[ ! -d $VSCODE_EXT_DIR ]]; then
    j_mkdir "$VSCODE_EXT_DIR" generated
    CURRENT=$OBUNTU_CURRENT vscode_write_extension "$VSCODE_EXT_DIR"
  fi
  if [[ -f $VSCODE_EXTENSIONS/extensions.json ]]; then
    entry=$(jq -c -n --arg id "$VSCODE_THEME_ID" --arg p "$VSCODE_EXT_DIR" \
      '{identifier: {id: $id}, version: "1.0.0", location: {"$mid": 1, path: $p, scheme: "file"}, relativeLocation: $id, metadata: {source: "resource"}}')
    j_json_array_add "$VSCODE_EXTENSIONS/extensions.json" "$VSCODE_THEME_ID" "$entry" ||
      warn "could not add the Obuntu theme to $VSCODE_EXTENSIONS/extensions.json"
  fi
  rc=0
  j_json_set "$VSCODE_SETTINGS" workbench.colorTheme '"Obuntu"' || rc=$?
  if ((rc == 2)); then
    warn "$VSCODE_SETTINGS has comments or trailing commas, so Obuntu leaves it alone."
    warn "Pick the theme yourself: Ctrl+K Ctrl+T, then \"Obuntu\"."
    return 0
  fi
  for row in "${VSCODE_FONTS[@]}"; do
    key=${row%%|*} value=${row#*|}
    # A font you already chose stays yours.
    [[ -n $(jq -r --arg k "$key" '.[$k] // empty' "$VSCODE_SETTINGS") ]] && continue
    j_json_set "$VSCODE_SETTINGS" "$key" "$(jq -n --arg v "$value" '$v')" || true
  done
  ok "VS Code shows the Obuntu color theme"
}

themes_step_starship() {
  command -v starship >/dev/null || { say "  Starship is not installed; skipped"; return 0; }
  local rc=$HOME/.bashrc f
  for f in "$rc" "$HOME/.bash_profile" "$HOME/.profile"; do
    [[ -f $f ]] || continue
    if grep -v "$OBUNTU_BLOCK_BEGIN" "$f" | grep -qE 'starship init|oh-my-bash|bash-it|STARSHIP_CONFIG'; then
      warn "$f already sets up a prompt; Obuntu's Starship prompt is left off"
      return 0
    fi
  done
  j_block "$rc" "#" "# The Starship prompt in the current Obuntu theme's colors.
$STARSHIP_LINES"
  ok "Starship prompt on (new terminals)"
}

THEMES_STEPS=(
  "themes_step_packages|Make sure Ghostty is installed"
  "themes_step_commands|Install the theme commands"
  "themes_step_download|Download themes and wallpapers"
  "themes_step_timer|Look for new themes daily"
  "themes_step_apply|Apply the first theme"
  "themes_step_ghostty|Theme Ghostty"
  "themes_step_editors|Theme Neovim and Vim"
  "themes_step_btop|Theme btop"
  "themes_step_vscode|Theme VS Code"
  "themes_step_starship|Theme the Starship prompt"
)
