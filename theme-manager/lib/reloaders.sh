# shellcheck shell=bash
# One reloader per app, run in parallel after every theme change. Each reads
# the current theme, does nothing when its app is not installed or not
# running, and says nothing unless something failed. Sourced by apply.sh.
#
# Rendering always happens, in GNOME too, so Ghostty, Neovim, Vim, btop and
# VS Code match in both sessions. The reloaders for session programs (niri,
# Quickshell, mako, the wallpaper) only act inside the niri session.

# shellcheck source=vscode.sh
source "$LIB/vscode.sh"

# Ghostty reads current/ghostty.conf through config-file in its own config.
# Its GTK app reloads the config on SIGUSR2 since 1.2.0 (checked in Ghostty's
# source, src/apprt/gtk/class/application.zig); an older one would quit.
reload_ghostty() {
  local pids version
  pids=$(pgrep -u "$(id -u)" -x ghostty 2>/dev/null) || return 0
  version=$(ghostty --version 2>/dev/null | sed -n 's/^Ghostty \([0-9][0-9.]*\).*/\1/p' | head -n 1)
  if version_at_least "$version" 1.2; then
    # shellcheck disable=SC2086
    kill -USR2 $pids 2>/dev/null || warn "theme: could not signal Ghostty; press Ctrl+Shift+, in it"
  else
    warn "theme: Ghostty ${version:-?} is older than 1.2; press Ctrl+Shift+, in it to reload"
  fi
}

# btop shows ~/.config/btop/themes/current.theme, a link to current/btop.theme.
# btop 1.3 and later reload their config, theme included, on SIGUSR2.
reload_btop() {
  local version
  pgrep -u "$(id -u)" -x btop >/dev/null 2>&1 || return 0
  version=$(btop --version 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | sed -n 's/^btop version: *\([0-9][0-9.]*\).*/\1/p' | head -n 1)
  if version_at_least "$version" 1.3; then
    pkill -USR2 -u "$(id -u)" -x btop 2>/dev/null || true
  else
    warn "theme: quit btop and open it again for the new colors"
  fi
}

# Running Neovims listen in stdpath("run"): $XDG_RUNTIME_DIR/nvim.<pid>.0 on
# Linux (older versions: /tmp/nvim.<user>/<random>/nvim.<pid>.0).
nvim_sockets() {
  local run=${XDG_RUNTIME_DIR:-}
  [[ -n $run && -d $run ]] && find "$run" -maxdepth 1 -type s -name 'nvim.*' 2>/dev/null
  [[ -d ${TMPDIR:-/tmp}/nvim.$USER ]] && find "${TMPDIR:-/tmp}/nvim.$USER" -maxdepth 2 -type s -name 'nvim.*' 2>/dev/null
  return 0
}

# Neovim shows the "obuntu" colorscheme: ~/.config/nvim/colors/obuntu.lua
# links to current/neovim-colors.lua. Every running Neovim that shows it loads
# it again (an expression, not keystrokes, so insert mode is never disturbed);
# one showing another colorscheme is left alone.
reload_neovim() {
  local socket nvim
  nvim="$(command -v nvim 2>/dev/null)" || return 0
  while IFS= read -r socket; do
    [[ -n "$socket" ]] || continue
    with_timeout 3 "$nvim" --server "$socket" --remote-expr \
      'execute(get(g:, "colors_name", "") ==# "obuntu" ? "colorscheme obuntu" : "")' >/dev/null 2>&1 || true
  done < <(nvim_sockets)
}

# Vim shows the "obuntu" colorscheme (~/.vim/colors/obuntu.vim links to
# current/vim-colors.vim) from the next time it starts.
reload_vim() { :; }

# VS Code shows the "Obuntu" color theme, a local extension whose colors are
# rewritten here; VS Code watches the file, so open windows change at once.
reload_vscode() { vscode_apply; }

# niri includes current/niri-colors.kdl and reloads it when it changes.
reload_niri() { :; }

# Quickshell's Theme.qml watches current/palette.json.
reload_quickshell() { :; }

reload_mako() {
  in_niri || return 0
  pgrep -u "$(id -u)" -x mako >/dev/null 2>&1 || return 0
  makoctl reload 2>/dev/null || warn "theme: mako did not reload its colors"
}

# swaybg is restarted on the new wallpaper (or the theme's background color).
reload_wallpaper() {
  in_niri || return 0
  local bin
  bin=$(command -v obuntu 2>/dev/null || printf '%s' "$HOME/.local/bin/obuntu")
  [[ -x $bin ]] || return 0
  setsid -f "$bin" wallpaper >/dev/null 2>&1 </dev/null || warn "theme: could not restart the wallpaper"
}

# GNOME's dark/light preference, only with OBUNTU_GNOME_SYNC=1 in
# ~/.config/obuntu/config (off by default). The value from before the first
# change is kept, and uninstall.sh puts it back.
GNOME_BEFORE="${XDG_STATE_HOME:-$HOME/.local/state}/obuntu/gnome-sync.before"
# reload_gnome [dark|light]: GNOME's color scheme to match the theme (or the
# mode given, for theme-dark-mode). Only with OBUNTU_GNOME_SYNC=1.
reload_gnome() {
  [[ $(setting OBUNTU_GNOME_SYNC 0) == 1 ]] || return 0
  command -v gsettings >/dev/null || return 0
  local mode want key=color-scheme schema=org.gnome.desktop.interface
  mode=${1:-$(palette_get mode)}
  case $mode in dark) want="'prefer-dark'" ;; light) want="'default'" ;; *) return 0 ;; esac
  if [[ ! -f $GNOME_BEFORE ]]; then
    mkdir -p "$(dirname "$GNOME_BEFORE")"
    printf '%s\t%s\t%s\n' "$schema" "$key" "$(gsettings get "$schema" "$key")" >"$GNOME_BEFORE"
  fi
  [[ $(gsettings get "$schema" "$key") == "$want" ]] || gsettings set "$schema" "$key" "$want"
}
