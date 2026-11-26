# shellcheck shell=bash disable=SC2034
# Category "extras": the terminal apps the themes color, and the Nerd Font.
# Each is installed only if missing, and uninstall removes only what Obuntu
# installed. VS Code is not in Ubuntu's archive (it needs Microsoft's apt
# source under /etc, or a snap), so Obuntu themes it when you have it but
# never installs it.

EXTRAS_PACKAGES=(ghostty btop htop neovim vim starship fzf fontconfig xz-utils)
NERDFONT_DIR=${XDG_DATA_HOME:-$HOME/.local/share}/fonts/obuntu-jetbrainsmono-nerd

extras_font_present() { [[ -d $NERDFONT_DIR ]] || fc-list 2>/dev/null | grep -q 'JetBrainsMono Nerd Font'; }

extras_missing_packages() {
  local p
  for p in "${EXTRAS_PACKAGES[@]}"; do pkg_installed "$p" || printf '%s\n' "$p"; done
}
extras_present() { [[ -z $(extras_missing_packages) ]] && extras_font_present; }
extras_conflict() { :; }
extras_root_files() { :; }
extras_home_files() {
  extras_font_present || printf '%s/ (JetBrainsMono Nerd Font %s)\n' "$NERDFONT_DIR" "$NERDFONT_TAG"
}
extras_sudo_commands() {
  local missing
  missing=$(extras_missing_packages | tr '\n' ' ')
  [[ -z $missing ]] || echo "sudo apt-get install -y --no-install-recommends -- ${missing% }"
}

extras_step_packages() {
  local missing
  mapfile -t missing < <(extras_missing_packages)
  ((${#missing[@]} == 0)) || j_apt_install "${missing[@]}"
}

extras_step_font() {
  extras_font_present && { ok "JetBrainsMono Nerd Font already installed"; return 0; }
  local tmp
  tmp=$(mktemp -d)
  curl -fsSL --retry 2 -o "$tmp/font.tar.xz" -- "$NERDFONT_URL" || { rm -rf -- "$tmp"; err "could not download $NERDFONT_URL"; return 1; }
  if [[ $(sha256_of "$tmp/font.tar.xz") != "$NERDFONT_SHA256" ]]; then
    rm -rf -- "$tmp"; err "JetBrainsMono Nerd Font: checksum mismatch"; return 1
  fi
  j_mkdir "$NERDFONT_DIR" generated
  tar -C "$NERDFONT_DIR" -xJf "$tmp/font.tar.xz" --wildcards '*.ttf' '*.txt' '*.md' 2>/dev/null ||
    tar -C "$NERDFONT_DIR" -xJf "$tmp/font.tar.xz"
  rm -rf -- "$tmp"
  fc-cache -f "$NERDFONT_DIR" >>"$OBUNTU_LOG" 2>&1 || true
}

EXTRAS_STEPS=(
  "extras_step_packages|Install Ghostty, btop, htop, Neovim, Vim, Starship and fzf"
  "extras_step_font|Install JetBrainsMono Nerd Font $NERDFONT_TAG"
)
