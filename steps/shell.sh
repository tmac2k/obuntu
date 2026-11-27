# shellcheck shell=bash disable=SC2034
# Category "shell": Quickshell, built from the pinned tag, and Obuntu's
# launcher and bar that run in it. Quickshell is a
# user program, so it goes in ~/.local/bin and needs no root: sudo is only
# for the apt packages. Needs lib/common.sh, lib/journal.sh and versions.env.

# Qt 6.10 has the Wayland client in qt6-base, so no qt6-wayland private headers.
SHELL_BUILD_DEPS=(
  git cmake ninja-build g++ pkg-config
  qt6-base-dev qt6-base-private-dev qt6-declarative-dev qt6-declarative-private-dev
  qt6-shadertools-dev qt6-svg-dev libcli11-dev spirv-tools
  libdrm-dev libgbm-dev libegl-dev libjemalloc-dev
  libwayland-dev wayland-protocols libpipewire-0.3-dev
)
# The QML modules the launcher and bar import, SVG icons, and python3 for the
# command-file helper (it ships with Ubuntu; listed so it is never missing),
# wl-copy for commands that copy, and notify-send to report a failed command.
SHELL_RUNTIME=(
  qml6-module-qtquick qml6-module-qtquick-window qml6-module-qtquick-layouts
  qml6-module-qtqml-workerscript qml6-module-qtquick-controls qml6-module-qtquick-templates
  qt6-svg-plugins python3 libglib2.0-bin wl-clipboard libnotify-bin
)
# Features left out: each would need a library the archive lacks (cpptrace,
# vulkan-headers) or is for another compositor or a job other programs do here
# (mako shows notifications, swaylock locks).
SHELL_CMAKE_FLAGS=(
  -DCMAKE_BUILD_TYPE=RelWithDebInfo
  "-DDISTRIBUTOR=Obuntu (source build)"
  -DCRASH_HANDLER=OFF -DX11=OFF -DHYPRLAND=OFF -DI3=OFF -DSCREENCOPY=OFF
  -DSERVICE_PAM=OFF -DSERVICE_POLKIT=OFF -DSERVICE_GREETD=OFF
  -DSERVICE_NOTIFICATIONS=OFF -DBLUETOOTH=OFF
)

QS_BUILD_ROOT=$OBUNTU_CACHE/build
QS_SRC=$QS_BUILD_ROOT/quickshell-$QUICKSHELL_TAG
QS_BIN=$OBUNTU_BIN/quickshell
QS_LINK=$OBUNTU_BIN/qs
QS_SHELL_DIR=$OBUNTU_DATA/quickshell
MENU_COMMANDS=$OBUNTU_CONFIG/menu/commands
MENU_EXAMPLES=(development.toml keybinds.toml services.toml system.toml)

QUICKSHELL_COMMIT=${OBUNTU_QUICKSHELL_COMMIT:-$QUICKSHELL_COMMIT}

shell_present() {
  [[ -x $QS_BIN ]] && "$QS_BIN" --version 2>/dev/null | grep -q "${QUICKSHELL_TAG#v}" &&
    [[ -L $QS_SHELL_DIR && -L $OBUNTU_BIN/obuntu-menu ]]
}

shell_conflict() {
  local p
  for p in "$QS_BIN" "$QS_LINK" "$OBUNTU_BIN/obuntu-menu"; do
    if [[ -e $p || -L $p ]] && ! _shell_ours "$p"; then
      echo "$p already exists and is not Obuntu's"; return
    fi
  done
}
# Ours: a link into Obuntu's source, or a Quickshell this installer built.
_shell_ours() {
  case $1 in
    "$QS_BIN") "$1" --version 2>/dev/null | grep -q 'Obuntu' ;;
    "$QS_LINK") [[ -L $1 && $(readlink -- "$1") == "$QS_BIN" ]] ;;
    *) [[ -L $1 && $(readlink -- "$1") == "$OBUNTU_SOURCE"/* ]] ;;
  esac
}

shell_missing_packages() {
  local p
  for p in "${SHELL_BUILD_DEPS[@]}" "${SHELL_RUNTIME[@]}"; do
    pkg_installed "$p" || printf '%s\n' "$p"
  done
}

shell_root_files() { :; }
shell_home_files() {
  local f
  printf '%s\n' "$QS_BIN" "$QS_LINK" "$QS_SHELL_DIR" "$OBUNTU_BIN/obuntu-menu"
  for f in "${MENU_EXAMPLES[@]}"; do printf '%s\n' "$MENU_COMMANDS/$f"; done
}
shell_sudo_commands() {
  local missing
  missing=$(shell_missing_packages | tr '\n' ' ')
  [[ -z $missing ]] || echo "sudo apt-get install -y --no-install-recommends -- ${missing% }"
}

shell_step_packages() {
  local missing
  mapfile -t missing < <(shell_missing_packages)
  ((${#missing[@]})) || return 0
  j_apt_install "${missing[@]}"
}

shell_step_build() {
  j_mkdir "$OBUNTU_BIN"
  journal_start source-build name quickshell tag "$QUICKSHELL_TAG" commit "$QUICKSHELL_COMMIT" \
    paths "$QS_LINK $QS_BIN" root 0 cache "$QS_SRC"
  mkdir -p -- "$QS_BUILD_ROOT"
  if [[ ! -d $QS_SRC/.git ]]; then
    rm -rf -- "$QS_SRC"
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$QUICKSHELL_TAG" -- "$QUICKSHELL_REPO" "$QS_SRC"
  fi
  local head
  head=$(git -C "$QS_SRC" rev-parse HEAD)
  if [[ $head != "$QUICKSHELL_COMMIT" ]]; then
    err "Quickshell $QUICKSHELL_TAG checksum mismatch: expected commit $QUICKSHELL_COMMIT, got $head"
    return 1
  fi
  # A cached clone is reused: its files must be the commit's too, since the
  # build that comes next runs what is there, and its binary is installed.
  if [[ -n $(git -C "$QS_SRC" status --porcelain 2>/dev/null) ]]; then
    err "the Quickshell source in $QS_SRC has local changes; delete that folder and run again"
    return 1
  fi
  ok "Quickshell $QUICKSHELL_TAG source verified ($head)"
  info "Building Quickshell $QUICKSHELL_TAG (several minutes; log: $OBUNTU_LOG)"
  {
    cmake -S "$QS_SRC" -B "$QS_SRC/build" -G Ninja "${SHELL_CMAKE_FLAGS[@]}" &&
      cmake --build "$QS_SRC/build"
  } >>"$OBUNTU_LOG" 2>&1 || {
    err "the Quickshell build failed; the end of the log:"; tail -n 20 "$OBUNTU_LOG" >&2; return 1; }
  # Stripped: 5 MB instead of 160, which halves the start-up of every
  # `qs ipc` call (and so the time from Super+Space to the launcher).
  install -s -m 755 -T -- "$QS_SRC/build/src/quickshell" "$QS_BIN"
  ln -sfn -- "$QS_BIN" "$QS_LINK"
  journal_done
  "$QS_BIN" --version 2>/dev/null | head -n 1 | sed 's/^/  /'
}

# The example command files that need writing: missing ones, and older
# copies you haven't edited (still what Obuntu last wrote there). A file you
# changed is never replaced.
shell_examples_todo() {
  local f dest have
  for f in "${MENU_EXAMPLES[@]}"; do
    dest=$MENU_COMMANDS/$f
    if [[ ! -e $dest ]]; then printf '%s\n' "$f"; continue; fi
    have=$(sha256_of "$dest")
    [[ $have == "$(sha256_of "$OBUNTU_SOURCE/quickshell/examples/commands/$f")" ]] && continue
    [[ $have == "$(journal_last_sha "$dest")" ]] && printf '%s\n' "$f"
  done
}
shell_step_examples() {
  local f
  j_mkdir "$MENU_COMMANDS"
  while IFS= read -r f; do
    [[ -n $f ]] && j_write "$OBUNTU_SOURCE/quickshell/examples/commands/$f" "$MENU_COMMANDS/$f"
  done < <(shell_examples_todo)
}

shell_step_files() {
  local f
  j_link "$OBUNTU_SOURCE/quickshell" "$QS_SHELL_DIR"
  j_link "$OBUNTU_SOURCE/bin/obuntu-menu" "$OBUNTU_BIN/obuntu-menu"
  shell_step_examples
  # The launcher's palette: a session already themed has it; otherwise render it.
  if [[ ! -f $OBUNTU_CONFIG/current/palette.json && -x $OBUNTU_BIN/theme-refresh ]]; then
    "$OBUNTU_BIN/theme-refresh" >>"$OBUNTU_LOG" 2>&1 || warn "could not render the launcher's colors yet; theme-set does it"
  fi
}

SHELL_STEPS=(
  "shell_step_packages|Install packages for Quickshell"
  "shell_step_build|Build and install Quickshell $QUICKSHELL_TAG"
  "shell_step_files|Install the launcher"
)
