# shellcheck shell=bash disable=SC2034
# Category "session": niri, built from the pinned tag, added as a second
# session at the login screen. Needs lib/common.sh, lib/journal.sh and
# versions.env.

SESSION_BUILD_DEPS=(
  git gcc clang pkg-config cargo rustc
  libudev-dev libgbm-dev libxkbcommon-dev libegl1-mesa-dev libwayland-dev
  libinput-dev libdbus-1-dev libsystemd-dev libseat-dev libpipewire-0.3-dev
  libpango1.0-dev libdisplay-info-dev
)
# Runtime: wallpaper, notifications, lock and idle, portals, the terminal.
SESSION_RUNTIME=(
  swaybg mako-notifier swaylock swayidle
  xdg-desktop-portal-gnome xdg-desktop-portal-gtk webp-pixbuf-loader
  ghostty
)

NIRI_BUILD_ROOT=$OBUNTU_CACHE/build
NIRI_SRC=$NIRI_BUILD_ROOT/niri-$NIRI_TAG
NIRI_BIN=/usr/local/bin/niri
NIRI_SESSION_BIN=/usr/local/bin/niri-session
NIRI_DESKTOP=/usr/share/wayland-sessions/niri.desktop
NIRI_UNIT_DIR=/usr/local/lib/systemd/user
NIRI_HOME_CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}/niri/config.kdl
NIRI_PORTALS=${XDG_CONFIG_HOME:-$HOME/.config}/xdg-desktop-portal/niri-portals.conf

# The test for a forced failure overrides the expected commit.
NIRI_COMMIT=${OBUNTU_NIRI_COMMIT:-$NIRI_COMMIT}

session_present() {
  [[ -x $NIRI_BIN && -f $NIRI_DESKTOP ]] && "$NIRI_BIN" --version 2>/dev/null | grep -q "${NIRI_TAG#v}"
}

session_conflict() {
  # A niri from a PPA or another package would fight ours.
  if [[ -e /usr/bin/niri ]]; then
    echo "/usr/bin/niri is already installed by $(dpkg -S /usr/bin/niri 2>/dev/null | cut -d: -f1 || echo 'something else')"
  fi
}

session_missing_packages() {
  local p
  for p in "${SESSION_BUILD_DEPS[@]}" "${SESSION_RUNTIME[@]}"; do
    pkg_installed "$p" || printf '%s\n' "$p"
  done
}

# For the review screen and the baseline.
session_root_files() {
  printf '%s\n' "$NIRI_BIN" "$NIRI_SESSION_BIN" "$NIRI_DESKTOP" \
    "$NIRI_UNIT_DIR/niri.service" "$NIRI_UNIT_DIR/niri-shutdown.target"
}
session_home_files() {
  printf '%s\n' "$NIRI_HOME_CONFIG" "$NIRI_PORTALS"
}
session_sudo_commands() {
  local missing
  missing=$(session_missing_packages | tr '\n' ' ')
  [[ -n $missing ]] && echo "sudo apt-get install -y --no-install-recommends -- ${missing% }"
  echo "sudo install -m 755 -T -- $NIRI_SRC/target/release/niri $NIRI_BIN"
  echo "sudo install -m 755 -T -- $NIRI_SRC/resources/niri-session $NIRI_SESSION_BIN"
  echo "sudo install -m 644 -T -- $NIRI_SRC/resources/niri.desktop $NIRI_DESKTOP"
  [[ -d $NIRI_UNIT_DIR ]] || echo "sudo mkdir -m 755 -- <each missing folder of $NIRI_UNIT_DIR>"
  echo "sudo install -m 644 -T -- $NIRI_SRC/resources/niri.service $NIRI_UNIT_DIR/niri.service"
  echo "sudo install -m 644 -T -- $NIRI_SRC/resources/niri-shutdown.target $NIRI_UNIT_DIR/niri-shutdown.target"
}

session_step_packages() {
  local missing
  mapfile -t missing < <(session_missing_packages)
  ((${#missing[@]})) || return 0
  j_apt_install "${missing[@]}"
}

_rust_ok() {
  local v
  v=$(rustc --version 2>/dev/null | awk '{print $2}')
  [[ -n $v ]] && [[ $(printf '%s\n%s\n' "$NIRI_RUST_MIN" "$v" | sort -V | head -1) == "$NIRI_RUST_MIN" ]]
}

session_step_build() {
  _rust_ok || die "rustc $NIRI_RUST_MIN or newer is needed (found: $(rustc --version 2>/dev/null || echo none))"
  j_root_mkdir "$(dirname -- "$NIRI_BIN")"
  journal_start source-build name niri tag "$NIRI_TAG" commit "$NIRI_COMMIT" \
    paths "$NIRI_BIN $NIRI_SESSION_BIN" cache "$NIRI_BUILD_ROOT"
  mkdir -p -- "$NIRI_BUILD_ROOT"
  if [[ ! -d $NIRI_SRC/.git ]]; then
    rm -rf -- "$NIRI_SRC"
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$NIRI_TAG" -- "$NIRI_REPO" "$NIRI_SRC"
  fi
  local head
  head=$(git -C "$NIRI_SRC" rev-parse HEAD)
  if [[ $head != "$NIRI_COMMIT" ]]; then
    err "niri $NIRI_TAG checksum mismatch: expected commit $NIRI_COMMIT, got $head"
    return 1
  fi
  # A cached clone is reused: its files must be the commit's too, since the
  # build that comes next runs what is there, and installs it as root.
  if [[ -n $(git -C "$NIRI_SRC" status --porcelain 2>/dev/null) ]]; then
    err "the niri source in $NIRI_SRC has local changes; delete that folder and run again"
    return 1
  fi
  ok "niri $NIRI_TAG source verified ($head)"
  info "Building niri $NIRI_TAG (several minutes; log: $OBUNTU_LOG)"
  (cd "$NIRI_SRC" && CARGO_HOME=$NIRI_BUILD_ROOT/cargo cargo build --release --locked) >>"$OBUNTU_LOG" 2>&1 || {
    err "the niri build failed; the end of the log:"; tail -n 20 "$OBUNTU_LOG" >&2; return 1; }
  run_sudo install -m 755 -T -- "$NIRI_SRC/target/release/niri" "$NIRI_BIN"
  run_sudo install -m 755 -T -- "$NIRI_SRC/resources/niri-session" "$NIRI_SESSION_BIN"
  journal_done
}

session_step_entries() {
  j_root_install "$NIRI_SRC/resources/niri.desktop" "$NIRI_DESKTOP" 644
  j_root_install "$NIRI_SRC/resources/niri.service" "$NIRI_UNIT_DIR/niri.service" 644
  j_root_install "$NIRI_SRC/resources/niri-shutdown.target" "$NIRI_UNIT_DIR/niri-shutdown.target" 644
}

session_step_config() {
  local src=$OBUNTU_SOURCE
  j_write "$src/session/niri/config.kdl" "$NIRI_HOME_CONFIG"
  # Portals for niri only: portals.conf and gnome-portals.conf stay as they are.
  j_write "$src/session/xdg-desktop-portal/niri-portals.conf" "$NIRI_PORTALS"
  if have niri || [[ -x $NIRI_BIN ]]; then
    "$NIRI_BIN" validate -c "$NIRI_HOME_CONFIG" >>"$OBUNTU_LOG" 2>&1 ||
      { err "niri rejected the config; see $OBUNTU_LOG"; return 1; }
    ok "niri accepts the config"
  fi
}

# Steps in order: "function|label".
SESSION_STEPS=(
  "session_step_packages|Install packages for niri"
  "session_step_build|Build and install niri $NIRI_TAG"
  "session_step_entries|Add niri to the login screen"
  "session_step_config|Write the niri config"
)
