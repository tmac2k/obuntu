#!/usr/bin/env bats
# Template rendering for every built-in theme: every placeholder filled, and
# each output in a form its app accepts. Runs in a throwaway HOME with every
# reloader off, so nothing on this machine changes.

setup_file() {
  export REPO="$BATS_TEST_DIRNAME/.."
  export HOME="$BATS_FILE_TMPDIR/home"
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
  export OBUNTU_THEME_APPS=none
  mkdir -p "$HOME"
  export OUT="$BATS_FILE_TMPDIR/out"
  mkdir -p "$OUT"
  # Render every theme once; each test checks one kind of output.
  local t
  for t in $("$REPO/theme-manager/bin/theme-list" --names); do
    "$REPO/theme-manager/bin/theme-set" "$t" >/dev/null 2>"$OUT/$t.err"
    cp -r "$HOME/.config/obuntu/current" "$OUT/$t"
  done
}

themes() { "$REPO/theme-manager/bin/theme-list" --names; }

@test "there are built-in themes, and the default one exists" {
  [ "$(themes | wc -l)" -ge 10 ]
  themes | grep -qx tmac2k
}

@test "every theme renders with no warnings" {
  for t in $(themes); do
    [ ! -s "$OUT/$t.err" ] || { echo "$t:"; cat "$OUT/$t.err"; false; }
  done
}

@test "no placeholder is left unfilled" {
  for t in $(themes); do
    ! grep -l '{{' "$OUT/$t"/* || { echo "in $t"; false; }
  done
}

@test "every template produces its output" {
  for t in $(themes); do
    for f in ghostty.conf btop.theme neovim-colors.lua vim-colors.vim vscode-theme.json \
             niri-colors.kdl palette.json mako starship.toml palette.tsv; do
      [ -s "$OUT/$t/$f" ] || { echo "$t: no $f"; false; }
    done
  done
}

@test "palettes hold only hex colors (and mode)" {
  for t in $(themes); do
    run awk -F'\t' '$1 != "mode" && $1 != "theme_type" && $1 != "theme" && $1 != "theme_name" && $1 !~ /_border$/ && $2 !~ /^#[0-9a-f]{6}$/' "$OUT/$t/palette.tsv"
    [ -z "$output" ] || { echo "$t: $output"; false; }
  done
}

@test "Ghostty: background, foreground and 16 palette slots" {
  for t in $(themes); do
    grep -qE '^background = #[0-9a-f]{6}$' "$OUT/$t/ghostty.conf"
    [ "$(grep -cE '^palette = ([0-9]|1[0-5])=#[0-9a-f]{6}$' "$OUT/$t/ghostty.conf")" -eq 16 ]
  done
}

@test "Ghostty accepts every theme (when installed)" {
  command -v ghostty >/dev/null || skip "ghostty not installed"
  for t in $(themes); do
    timeout 10 ghostty +validate-config --config-file="$OUT/$t/ghostty.conf" </dev/null >/dev/null 2>&1 || { echo "$t"; false; }
  done
}

@test "JSON outputs parse (Quickshell palette, VS Code theme)" {
  for t in $(themes); do
    jq -e '.accent | test("^#[0-9a-f]{6}$")' "$OUT/$t/palette.json" >/dev/null || { echo "$t palette.json"; false; }
    jq -e '.colors | length > 50' "$OUT/$t/vscode-theme.json" >/dev/null || { echo "$t vscode-theme.json"; false; }
  done
}

@test "niri: focus ring in the theme's accent" {
  for t in $(themes); do
    accent=$(jq -r .accent "$OUT/$t/palette.json")
    grep -A2 'focus-ring' "$OUT/$t/niri-colors.kdl" | grep -q "active-color \"$accent\""
  done
}

@test "niri accepts the colors (when installed)" {
  command -v niri >/dev/null || skip "niri not installed"
  for t in $(themes); do
    printf 'include "%s"\n' "$OUT/$t/niri-colors.kdl" >"$BATS_TEST_TMPDIR/config.kdl"
    niri validate -c "$BATS_TEST_TMPDIR/config.kdl" >/dev/null 2>&1 || { echo "$t"; false; }
  done
}

@test "btop: every line is a theme[key]=\"color\"" {
  for t in $(themes); do
    run grep -vE '^(#.*)?$|^theme\[[a-z_]+\]="(#[0-9a-f]{6})?"$' "$OUT/$t/btop.theme"
    [ -z "$output" ] || { echo "$t: $output"; false; }
  done
}

@test "Neovim and Vim: the obuntu colorscheme" {
  for t in $(themes); do
    grep -q 'vim.g.colors_name = "obuntu"' "$OUT/$t/neovim-colors.lua"
    grep -q 'let g:colors_name = "obuntu"' "$OUT/$t/vim-colors.vim"
  done
}

@test "Neovim loads every colorscheme (when installed)" {
  command -v nvim >/dev/null || skip "nvim not installed"
  for t in $(themes); do
    nvim --headless --clean -c "luafile $OUT/$t/neovim-colors.lua" -c 'qa!' 2>&1 | grep -q . && { echo "$t"; false; }
    true
  done
}

@test "Starship: nine palette colors, and Starship accepts it (when installed)" {
  for t in $(themes); do
    [ "$(sed -n '/^\[palettes.obuntu\]/,$p' "$OUT/$t/starship.toml" | grep -cE '^[a-z]+ = "#[0-9a-f]{6}"$')" -eq 9 ]
  done
  command -v starship >/dev/null || skip "starship not installed"
  for t in $(themes); do
    STARSHIP_CONFIG="$OUT/$t/starship.toml" starship prompt 2>&1 >/dev/null | grep -qi 'warn\|error' && { echo "$t"; false; }
    true
  done
}

@test "mako: colors are hex" {
  for t in $(themes); do
    run grep -E '^(background|text|border)-color=' "$OUT/$t/mako"
    [ "${#lines[@]}" -ge 3 ]
    ! grep -E '^(background|text|border)-color=' "$OUT/$t/mako" | grep -vqE '=#[0-9a-f]{6}$'
  done
}

@test "no source-project names in any output" {
  ! grep -rli "k""adomo" "$OUT"
}
