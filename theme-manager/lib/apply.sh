# shellcheck shell=bash
# The steps of theme-set: stage a theme, render its configs, move them into
# ~/.config/obuntu/current/, pick a wallpaper, then nudge the apps and run
# your hooks. Sourced after common.sh.

# shellcheck source=reloaders.sh
source "$LIB/reloaders.sh"

# Files an untrusted theme may bring: color data and images only.
untrusted_allowed() {
  case "$1" in
    colors.toml | alacritty.toml | btop.theme | light.mode) return 0 ;;
    preview.*) is_image "$1" ;;
    *) return 1 ;;
  esac
}

# Copies one theme folder over $NEXT_DIR. Backgrounds stay where they are.
overlay_theme() {
  local src="$1" label="$2" entry base ignored=()
  if theme_untrusted "$src"; then
    for entry in "$src"/* "$src"/.[!.]*; do
      [[ -e "$entry" || -L "$entry" ]] || continue
      base="${entry##*/}"
      case "$base" in .git | backgrounds) continue ;; esac
      if [[ "$base" == btop.theme && -f "$entry" && ! -L "$entry" ]]; then
        awk -f "$LIB/btop.awk" "$entry" >"$NEXT_DIR/$base"
        [[ -s "$NEXT_DIR/$base" ]] || rm -f -- "$NEXT_DIR/$base"
      elif [[ -f "$entry" && ! -L "$entry" ]] && untrusted_allowed "$base"; then
        cp -P "$entry" "$NEXT_DIR/$base"
      else
        ignored+=("$base")
      fi
    done
    if ((${#ignored[@]})); then
      warn "theme: $label is not a trusted theme, so only its colors and images are used. Ignored:"
      printf '  %s\n' "${ignored[@]}" | printable >&2
    fi
  else
    for entry in "$src"/* "$src"/.[!.]*; do
      [[ -e "$entry" || -L "$entry" ]] || continue
      base="${entry##*/}"
      case "$base" in backgrounds | .git) continue ;; esac
      rm -rf -- "${NEXT_DIR:?}/$base"
      cp -RP "$entry" "$NEXT_DIR/$base"
    done
  fi
}

# Fills $NEXT_DIR with theme $1: the built-in copy, then yours on top.
stage_theme() {
  local name="$1" dir
  rm -rf -- "$NEXT_DIR"
  mkdir -p "$NEXT_DIR"
  if dir="$(builtin_theme_dir "$name")"; then overlay_theme "$dir" "$name"; fi
  if dir="$(user_theme_dir "$name")"; then overlay_theme "$dir" "$USER_THEMES/$name"; fi
  if [[ ! -f "$NEXT_DIR/colors.toml" && -f "$NEXT_DIR/alacritty.toml" ]]; then import_alacritty "$NEXT_DIR"; fi
  rm -f -- "$NEXT_DIR/alacritty.toml"
  # Omarchy marks a light theme with light.mode; colors.toml may not say.
  if [[ -f "$NEXT_DIR/light.mode" && -f "$NEXT_DIR/colors.toml" ]] && ! grep -qE '^[[:space:]]*mode[[:space:]]*=' "$NEXT_DIR/colors.toml"; then
    { printf 'mode = "light"\n'; cat "$NEXT_DIR/colors.toml"; } >"$NEXT_DIR/colors.toml.tmp"
    mv -f "$NEXT_DIR/colors.toml.tmp" "$NEXT_DIR/colors.toml"
  fi
  rm -f -- "$NEXT_DIR/light.mode"
}

template_for() {
  if [[ -f "$USER_TEMPLATES/$1.tpl" ]]; then printf '%s' "$USER_TEMPLATES/$1.tpl"
  elif [[ -f "$BUILTIN_TEMPLATES/$1.tpl" ]]; then printf '%s' "$BUILTIN_TEMPLATES/$1.tpl"
  fi
}

template_outputs() {
  local tpl
  for tpl in "$BUILTIN_TEMPLATES"/*.tpl "$USER_TEMPLATES"/*.tpl; do
    [[ -f "$tpl" ]] || continue
    tpl="${tpl##*/}"
    printf '%s\n' "${tpl%.tpl}"
  done | LC_ALL=C sort -u
}

# Renders every template into folder $1 (theme $2), except outputs the theme
# ships itself, then applies <file>.<section>.toml overrides.
render_templates() {
  local dir="$1" name="$2" out tpl generated=() section
  if [[ ! -f "$dir/colors.toml" ]]; then
    warn "theme: $name has no colors.toml; only the files it ships are used"
    return 0
  fi
  # The name goes into JSON strings and comments of Lua, Vim, KDL and TOML
  # files, and a folder of yours can be called anything: no quotes,
  # backslashes, control characters or other syntax get through.
  local safe_name
  safe_name=$(printf '%s' "$name" | LC_ALL=C tr -d '\000-\037\177"\\`$<>{}'"'")
  {
    resolve_palette "$dir/colors.toml"
    printf 'theme\t%s\ntheme_name\t%s\n' "$safe_name" "$(display_name "$safe_name")"
  } >"$dir/palette.tsv"
  while IFS= read -r out; do
    [[ -n "$out" && ! -e "$dir/$out" ]] || continue
    tpl="$(template_for "$out")"
    awk -f "$LIB/render.awk" "$dir/palette.tsv" "$tpl" >"$dir/$out"
    generated+=("$out")
  done < <(template_outputs)
  for out in "${generated[@]}"; do
    [[ "$out" == *.toml ]] || continue
    for section in "$dir/${out%.toml}".*.toml; do
      [[ -f "$section" ]] || continue
      section="${section##*/}"; section="${section#"${out%.toml}".}"; section="${section%.toml}"
      awk -v section="$section" -f "$LIB/section.awk" "$dir/${out%.toml}.$section.toml" "$dir/$out" >"$dir/$out.tmp"
      mv -f "$dir/$out.tmp" "$dir/$out"
    done
  done
}

# Moves every staged file into current/ with its own rename, so a reader never
# sees a half-written file and watched paths stay the same. Files the last
# theme had and this one does not are removed.
swap_theme() {
  local name="$1" file base old=()
  [[ -f "$CURRENT/.files" ]] && mapfile -t old <"$CURRENT/.files"
  : >"$NEXT_DIR/.files.new"
  for file in "$NEXT_DIR"/* "$NEXT_DIR"/.[!.]*; do
    [[ -e "$file" ]] || continue
    base="${file##*/}"
    [[ $base == .files.new ]] && continue
    printf '%s\n' "$base" >>"$NEXT_DIR/.files.new"
    rm -rf -- "${CURRENT:?}/$base.tmp"
    if [[ -d $file ]]; then
      rm -rf -- "${CURRENT:?}/$base"; mv -- "$file" "$CURRENT/$base"
    else
      mv -f -- "$file" "$CURRENT/$base"
    fi
  done
  for base in "${old[@]}"; do
    grep -qxF -- "$base" "$NEXT_DIR/.files.new" || rm -rf -- "${CURRENT:?}/$base"
  done
  mv -f -- "$NEXT_DIR/.files.new" "$CURRENT/.files"
  rmdir -- "$NEXT_DIR" 2>/dev/null || rm -rf -- "$NEXT_DIR"
  printf '%s\n' "$name" >"$NAME_FILE.tmp"
  mv -f -- "$NAME_FILE.tmp" "$NAME_FILE"
}

# Points current/background at an image (or nowhere: the wallpaper is then
# the theme's background color).
show_background() {
  if [[ -n ${1:-} ]]; then
    ln -sfn -- "$1" "$BG_LINK.tmp.$$"
    mv -fT -- "$BG_LINK.tmp.$$" "$BG_LINK"
  else
    rm -f -- "$BG_LINK"
  fi
}

# The next wallpaper of theme $1, wrapping around; the first one when the
# current wallpaper is not one of the theme's. With $2 = previous, the one
# before instead (the last one when the current is not the theme's).
set_background() {
  local name="$1" list current next="" first="" take=0 file
  list="$(theme_backgrounds "$name")"
  if [[ -z "$list" ]]; then show_background ""; return 0; fi
  [[ ${2:-} == previous ]] && list="$(tac <<<"$list")"
  current="$(readlink "$BG_LINK" 2>/dev/null || true)"
  while IFS= read -r file; do
    [[ -n "$first" ]] || first="$file"
    if ((take)); then next="$file"; break; fi
    [[ "$file" == "$current" ]] && take=1
  done <<<"$list"
  show_background "${next:-$first}"
}

# Every enabled app's reloader at once; one that hangs is stopped after 20 s.
run_reloaders() {
  local app fn
  for app in $(enabled_apps); do
    fn="reload_${app//-/_}"
    if ! declare -F "$fn" >/dev/null; then warn "theme: no reloader for $app (in $SETTINGS)"; continue; fi
    with_timeout 20 "$fn" &
  done
  wait
}

run_hooks() {
  local hook
  for hook in "$HOOKS_DIR"/*; do
    [[ -f "$hook" && -x "$hook" && "$hook" != *.sample ]] || continue
    with_timeout 30 "$hook" "$1" || warn "theme: hook ${hook##*/} failed"
  done
}

# The whole switch, used by theme-set, theme-refresh and theme-bg-next.
# Quick repeated calls queue up, and the newest one asked for wins.
apply_theme() { # <name> [keep-background]
  local name="$1" keep="${2:-0}" ticket last=0 latest latest_pid applied=0
  mkdir -p "$STATE" "$CURRENT"
  lock_fd "$STATE/request.lock" 8
  [[ ! -s "$STATE/request" ]] || read -r last _ <"$STATE/request"
  ticket=$((${last:-0} + 1))
  printf '%s %s\n' "$ticket" "$$" >"$STATE/request"
  exec 8>&-
  lock_fd "$STATE/theme.lock" 9
  read -r latest latest_pid <"$STATE/request"
  [[ ! -s "$STATE/applied" ]] || read -r applied <"$STATE/applied"
  if ((latest > ticket)) && { kill -0 "${latest_pid:-0}" 2>/dev/null || ((applied >= latest)); }; then
    return 0
  fi
  stage_theme "$name"
  render_templates "$NEXT_DIR" "$name"
  swap_theme "$name"
  ((keep)) || set_background "$name"
  printf '%s\n' "$ticket" >"$STATE/applied"
  exec 9>&-
  run_reloaders
  run_hooks "$name"
}
