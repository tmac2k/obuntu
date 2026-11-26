# shellcheck shell=bash disable=SC2034
# Shared by every theme-* command: where things live, theme names, the lock
# and small helpers. Sourced, never run. Bash 5 and the tools Ubuntu ships.

# The theme manager's own files, one level above this lib/: bin/, lib/,
# themed/ (built-in templates) and themes/ (built-in themes).
THEME_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="$THEME_ROOT/lib"
BUILTIN_THEMES="$THEME_ROOT/themes"
BUILTIN_TEMPLATES="$THEME_ROOT/themed"
# Themes pulled from upstream by theme-update (see sources.sh); they win over
# the bundled ones, which are a colors-only fallback for offline installs.
FETCHED_THEMES="${OBUNTU_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/obuntu}/themes"

OBUNTU_CONFIG="${OBUNTU_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/obuntu}"
USER_THEMES="$OBUNTU_CONFIG/themes"
USER_TEMPLATES="$OBUNTU_CONFIG/themed"
USER_BACKGROUNDS="$OBUNTU_CONFIG/backgrounds"
HOOKS_DIR="$OBUNTU_CONFIG/hooks/theme-set.d"
SETTINGS="$OBUNTU_CONFIG/config"
# Every rendered file, in one folder whose path never changes, so the apps
# that watch a file (niri, Quickshell) keep watching the same path.
CURRENT="$OBUNTU_CONFIG/current"
NEXT_DIR="$CURRENT/.next"
NAME_FILE="$OBUNTU_CONFIG/current-theme"
BG_LINK="$CURRENT/background"

STATE="${OBUNTU_THEME_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/obuntu/theme}"
CACHE="${OBUNTU_THEME_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/obuntu}"

# Every app the theme can reach. OBUNTU_THEME_APPS in the config (or the
# environment; the tests set it to "none") picks the ones that follow it.
ALL_APPS="ghostty btop neovim vim vscode niri quickshell mako wallpaper gnome"

IMAGE_EXTENSIONS="jpg jpeg png webp gif tif tiff bmp"

# Messages can quote theme file names and values, so control characters
# (terminal escape sequences start with one) become ?. Newlines stay.
printable() { LC_ALL=C tr '\000-\011\013-\037\177' '?'; }
warn() { printf '%s\n' "$*" | printable >&2; }
die() { printf '%s\n' "$*" | printable >&2; exit 1; }

# A KEY=value line of ~/.config/obuntu/config (shell syntax, but never run:
# only read with sed, so a config file can't execute anything).
setting() { # <key> [default]
  local v=''
  [[ -f $SETTINGS ]] && v=$(sed -n "s/^[[:space:]]*$1=//p" "$SETTINGS" | tail -n 1)
  v=${v#\"}; v=${v%\"}; v=${v#\'}; v=${v%\'}
  printf '%s' "${v:-${2:-}}"
}

enabled_apps() {
  local apps
  if [[ -n ${OBUNTU_THEME_APPS+set} ]]; then apps=$OBUNTU_THEME_APPS
  else apps=$(setting OBUNTU_THEME_APPS "$ALL_APPS")
  fi
  [[ $apps == none ]] && apps=''
  printf '%s' "$apps"
}
app_enabled() { [[ " $(enabled_apps) " == *" $1 "* ]]; }

# Session programs (wallpaper, notifications, the bar, niri) are only touched
# from inside the niri session; GNOME's are never touched.
in_niri() { [[ ${XDG_CURRENT_DESKTOP:-} == *niri* ]]; }

# "rose-pine" -> "Rose Pine". A word with a digit in it (tmac2k) is kept as is.
display_name() {
  local word out=""
  for word in ${1//-/ }; do
    case "$word" in
      *[0-9]*) ;;
      *) word="${word^}" ;;
    esac
    out="$out $word"
  done
  printf '%s' "${out# }"
}

# "Rose Pine" -> "rose-pine". Prints nothing for a name that cannot be a
# theme: empty, starting with a dot, or with a slash.
normalize_name() {
  local name
  name="$(printf '%s' "$1" | sed -e 's/<[^>]*>//g' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
    | tr '[:upper:]' '[:lower:]' | tr -s '[:space:]' '-')"
  case "$name" in "" | .* | */*) return 1 ;; esac
  printf '%s' "$name"
}

builtin_theme_dir() {
  if [[ -d "$FETCHED_THEMES/$1" ]]; then printf '%s' "$FETCHED_THEMES/$1"
  elif [[ -d "$BUILTIN_THEMES/$1" ]]; then printf '%s' "$BUILTIN_THEMES/$1"
  else return 1
  fi
}
user_theme_dir() { [[ -d "$USER_THEMES/$1" ]] && printf '%s' "$USER_THEMES/$1"; }
theme_exists() {
  case "$1" in "" | .* | */*) return 1 ;; esac
  [[ -d "$FETCHED_THEMES/$1" || -d "$BUILTIN_THEMES/$1" || -d "$USER_THEMES/$1" ]]
}

# Only bundled themes and folders listed in ~/.config/obuntu/trusted-themes
# may bring executable configuration (Lua, terminal configs).
theme_untrusted() {
  case "$1" in */../* | */..) return 0 ;; esac
  # Bundled themes, and fetched ones (theme-update keeps only data in them).
  case "$1" in "$BUILTIN_THEMES"/* | "$FETCHED_THEMES"/*) return 1 ;; esac
  [[ -f "$OBUNTU_CONFIG/trusted-themes" ]] && grep -Fxq -- "$1" "$OBUNTU_CONFIG/trusted-themes" && return 1
  return 0
}

theme_names() {
  local dir
  for dir in "$FETCHED_THEMES"/*/ "$BUILTIN_THEMES"/*/ "$USER_THEMES"/*/; do
    [[ -f "$dir/colors.toml" || -f "$dir/alacritty.toml" ]] || continue
    dir="${dir%/}"
    printf '%s\n' "${dir##*/}"
  done | LC_ALL=C sort -u
}

current_name() { [[ -s "$NAME_FILE" ]] && head -n 1 "$NAME_FILE"; }
DEFAULT_THEME=tmac2k

is_image() {
  local ext="${1##*.}"
  [[ " $IMAGE_EXTENSIONS " == *" ${ext,,} "* ]]
}

# Images directly in each folder given, sorted by file name so numeric
# prefixes (0-road.jpg, 1-sea.jpg) set the order. Symlinks are left out.
images_in() {
  local dir file
  for dir in "$@"; do
    [[ -d "$dir" ]] || continue
    for file in "$dir"/*; do
      [[ -f "$file" && ! -L "$file" && "$file" != *$'\n'* ]] || continue
      is_image "$file" && printf '%s\t%s\n' "${file##*/}" "$file"
    done
  done | LC_ALL=C sort -t $'\t' -k1,1 -k2,2 | cut -f2
}

# A theme's wallpapers: the built-in ones, yours in the theme's folder (same
# file name replaces a built-in one), and ~/.config/obuntu/backgrounds/<name>/.
theme_backgrounds() {
  local name="$1" file base
  {
    images_in "$USER_THEMES/$name/backgrounds" "$USER_BACKGROUNDS/$name"
    while IFS= read -r file; do
      [[ -n $file ]] || continue
      base="${file##*/}"
      [[ -f "$USER_THEMES/$name/backgrounds/$base" ]] && continue
      printf '%s\n' "$file"
    done < <(images_in "$(builtin_theme_dir "$name" || echo /nonexistent)/backgrounds")
  } | while IFS= read -r file; do printf '%s\t%s\n' "${file##*/}" "$file"; done \
    | LC_ALL=C sort -t $'\t' -k1,1 -k2,2 | cut -f2
}

# --- locking ----------------------------------------------------------------
# One theme change at a time, with flock; a crashed holder releases its lock.
lock_fd() { # <file> <fd>
  mkdir -p "$(dirname "$1")"
  eval "exec $2>\"\$1\""
  flock -w 60 "$2" || die "theme: gave up waiting for $1"
}

# --- palette ----------------------------------------------------------------
resolve_palette() { awk -f "$LIB/palette.awk" "$1"; }
import_alacritty() { awk -f "$LIB/alacritty.awk" "$1/alacritty.toml" >"$1/colors.toml"; }
palette_get() { awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' "${2:-$CURRENT/palette.tsv}" 2>/dev/null; }

# Runs a command (or shell function) with a time limit, so one stuck app
# never holds up the rest.
with_timeout() {
  local seconds="$1" pid watcher status
  shift
  "$@" &
  pid=$!
  (sleep "$seconds"; kill -TERM "$pid" 2>/dev/null) </dev/null >/dev/null 2>&1 &
  watcher=$!
  wait "$pid"; status=$?
  kill "$watcher" 2>/dev/null; wait "$watcher" 2>/dev/null
  return "$status"
}

# version_at_least <version> <minimum>
version_at_least() {
  [[ -n $1 ]] && [[ $(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n 1) == "$2" ]]
}
