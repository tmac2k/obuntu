# shellcheck shell=bash
# Themes pulled from upstream repositories (versions.env: THEMES_PRIMARY,
# THEMES_OMARCHY, THEMES_OMARCHY_BACKGROUNDS). Sourced after common.sh.
#
# Each source is a shallow, sparse git clone in ~/.local/share/obuntu/
# theme-sources/<id>/ that follows the repository's default branch. From
# them, theme-update builds ~/.local/share/obuntu/themes/<name>/ holding only
# data: colors.toml (or alacritty.toml), btop.theme (filtered to colors),
# light.mode, a preview image, and the images in backgrounds/. Lua, shell
# configs, scripts and symlinks never leave the clone, so an upstream change
# can recolor things but can never run anything here.
#
# Names: a theme of the primary source keeps its name; an Omarchy theme with
# the same name is listed as omarchy-<name>. Your own themes in
# ~/.config/obuntu/themes win over both, and the themes bundled with Obuntu
# (colors only) are used for any name no source provides, such as offline.

SOURCES_DIR="${OBUNTU_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/obuntu}/theme-sources"

# The versions.env next to the theme manager (repo or installed copy).
sources_env() {
  local f
  for f in "$THEME_ROOT/../versions.env" "${OBUNTU_VERSIONS_ENV:-}"; do
    [[ -n $f && -f $f ]] && { printf '%s' "$f"; return 0; }
  done
  return 1
}

# source_spec <KEY>: "<url> <path>" from versions.env, read with sed (never sourced here).
source_spec() {
  local env
  env=$(sources_env) || return 1
  sed -n "s/^$1=\"\\(.*\\)\"$/\\1/p" "$env" | tail -n 1
}

# git, with nothing from the cloned repository able to run: no hooks, no
# symlinks, no submodules, HTTPS only, and no credential prompts.
sgit() {
  GIT_TERMINAL_PROMPT=0 git -c core.symlinks=false -c core.hooksPath=/dev/null \
    -c submodule.recurse=false -c protocol.allow=never -c protocol.https.allow=always "$@"
}

# source_sync <id> <url> <path>: clone or fast-forward one source. Keeps the
# last good copy when the network or the repository is unavailable.
source_sync() {
  local id=$1 url=$2 path=$3 dir="$SOURCES_DIR/$1" tmp
  [[ $url == https://* ]] || { warn "theme-update: $id: only https:// sources are used"; return 1; }
  mkdir -p "$SOURCES_DIR"
  if [[ -d $dir/.git ]]; then
    if ! { sgit -C "$dir" fetch --quiet --depth 1 --filter=blob:none origin HEAD &&
      sgit -C "$dir" reset --quiet --hard FETCH_HEAD && sgit -C "$dir" clean --quiet -ffdx; }; then
      warn "theme-update: could not update $id; keeping the copy from before"; return 1
    fi
    return 0
  fi
  tmp="$dir.tmp.$$"
  rm -rf -- "$tmp"
  if [[ $path == . ]]; then
    sgit clone --quiet --depth 1 --filter=blob:none -- "$url" "$tmp"
  else
    sgit clone --quiet --depth 1 --filter=blob:none --sparse -- "$url" "$tmp" &&
      sgit -C "$tmp" sparse-checkout set --no-cone "/$path/"
  fi || { rm -rf -- "$tmp"; warn "theme-update: could not download $id from $url"; return 1; }
  mv -T -- "$tmp" "$dir"
}

valid_theme_name() { [[ $1 =~ ^[a-z0-9][a-z0-9._+-]*$ && ${#1} -le 64 ]]; }

# An image from upstream: JPEG, PNG or WebP only (the formats the sources
# use; the rarer decoders are where image-parser bugs tend to be), checked by
# its first bytes rather than its name, and at most 50 MB.
FETCHED_IMAGE_MAX=$((50 * 1024 * 1024))
fetched_image_ok() {
  local f=$1 ext=${1##*.} size magic
  size=$(stat -c %s -- "$f" 2>/dev/null) || return 1
  ((size > 0 && size <= FETCHED_IMAGE_MAX)) || return 1
  magic=$(head -c 12 -- "$f" | od -An -tx1 | tr -d ' \n')
  case ${ext,,} in
    jpg | jpeg) [[ $magic == ffd8ff* ]] ;;
    png) [[ $magic == 89504e470d0a1a0a* ]] ;;
    webp) [[ $magic == 52494646????????57454250 ]] ;;
    *) return 1 ;;
  esac
}

# Hard links where possible: the wallpapers take no extra space.
_copy() { cp -l -- "$1" "$2" 2>/dev/null || cp -- "$1" "$2"; }

# add_theme <out> <name> <theme folder> [more background folders...]
add_theme() {
  local out=$1 name=$2 src=$3 dest f base bd
  shift 3
  local bgdirs=("$src/backgrounds" "$@")
  dest="$out/$name"
  [[ -e $dest ]] && return 1
  [[ -f $src/colors.toml && ! -L $src/colors.toml || -f $src/alacritty.toml && ! -L $src/alacritty.toml ]] || return 1
  mkdir -p -- "$dest"
  for base in colors.toml alacritty.toml light.mode; do
    [[ -f $src/$base && ! -L $src/$base ]] && _copy "$src/$base" "$dest/$base"
  done
  if [[ -f $src/btop.theme && ! -L $src/btop.theme ]]; then
    awk -f "$LIB/btop.awk" "$src/btop.theme" >"$dest/btop.theme" 2>/dev/null
    [[ -s $dest/btop.theme ]] || rm -f -- "$dest/btop.theme"
  fi
  for f in "$src"/preview.*; do
    [[ -f $f && ! -L $f ]] && fetched_image_ok "$f" && { _copy "$f" "$dest/${f##*/}"; break; }
  done
  # Omarchy marks a light theme with light.mode; colors.toml may not say.
  if [[ -f $dest/light.mode && -f $dest/colors.toml ]] && ! grep -qE '^[[:space:]]*mode[[:space:]]*=' "$dest/colors.toml"; then
    { printf 'mode = "light"\n'; cat -- "$dest/colors.toml"; } >"$dest/colors.toml.new"
    rm -f -- "$dest/colors.toml"; mv -- "$dest/colors.toml.new" "$dest/colors.toml"
  fi
  for bd in "${bgdirs[@]}"; do
    [[ -d $bd && ! -L $bd ]] || continue
    for f in "$bd"/*; do
      [[ -f $f && ! -L $f && $f != *$'\n'* ]] || continue
      fetched_image_ok "$f" || continue
      mkdir -p -- "$dest/backgrounds"
      [[ -e $dest/backgrounds/${f##*/} ]] || _copy "$f" "$dest/backgrounds/${f##*/}"
    done
  done
  return 0
}

# Rebuilds ~/.local/share/obuntu/themes from the clones, then swaps it in.
build_fetched_themes() {
  local out="$FETCHED_THEMES.new.$$" spec url path d name count=0
  rm -rf -- "$out"; mkdir -p -- "$out"
  if spec=$(source_spec THEMES_PRIMARY) && [[ -n $spec ]]; then
    read -r url path <<<"$spec"
    for d in "$SOURCES_DIR/primary/$path"/*/; do
      [[ -d $d && ! -L ${d%/} ]] || continue
      name=$(basename -- "$d"); valid_theme_name "$name" || continue
      add_theme "$out" "$name" "${d%/}" && count=$((count + 1))
    done
  fi
  if spec=$(source_spec THEMES_OMARCHY) && [[ -n $spec ]]; then
    read -r url path <<<"$spec"
    for d in "$SOURCES_DIR/omarchy/$path"/*/; do
      [[ -d $d && ! -L ${d%/} ]] || continue
      name=$(basename -- "$d"); valid_theme_name "$name" || continue
      [[ -e $out/$name ]] && name="omarchy-$name"
      add_theme "$out" "$name" "${d%/}" "$SOURCES_DIR/omarchy-backgrounds/$(basename -- "$d")" && count=$((count + 1))
    done
  fi
  if ((count == 0)); then
    rm -rf -- "$out"; warn "theme-update: no themes downloaded; the bundled ones stay in use"; return 1
  fi
  rm -rf -- "$FETCHED_THEMES.old"
  [[ -d $FETCHED_THEMES ]] && mv -T -- "$FETCHED_THEMES" "$FETCHED_THEMES.old"
  mv -T -- "$out" "$FETCHED_THEMES"
  rm -rf -- "$FETCHED_THEMES.old"
  printf '%s' "$count"
}

# Every source: sync what can be synced, then rebuild from what is there.
update_sources() {
  local id key spec url path
  for id in primary omarchy omarchy-backgrounds; do
    key=THEMES_${id^^}; key=${key//-/_}
    spec=$(source_spec "$key") || continue
    [[ -n $spec ]] || continue
    read -r url path <<<"$spec"
    source_sync "$id" "$url" "$path" || true
  done
  build_fetched_themes
}
