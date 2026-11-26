#!/usr/bin/env bash
# fzf preview for theme-pick: a theme's name and its colors as swatches.
set -uo pipefail
self=$(readlink -f -- "${BASH_SOURCE[0]}")
# shellcheck source=common.sh
source "$(dirname -- "$self")/common.sh"
name=$1
case $name in "" | .* | */*) exit 0 ;; esac
file=$USER_THEMES/$name/colors.toml
[[ -f $file ]] || file=$(builtin_theme_dir "$name" 2>/dev/null)/colors.toml
[[ -f $file ]] || exit 0
pal=$(resolve_palette "$file" 2>/dev/null)
get() { awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' <<<"$pal"; }
sw() { local c=$1; printf '\e[48;2;%d;%d;%dm    \e[0m' $((16#${c:1:2})) $((16#${c:3:2})) $((16#${c:5:2})); }
bg=$(get background) fg=$(get foreground)
printf '\e[1m%s\e[0m  (%s)\n\n' "$(display_name "$name")" "$(get mode)"
for k in background foreground accent selection muted; do printf '%s %-12s %s\n' "$(sw "$(get $k)")" "$k" "$(get $k)"; done
echo
for i in $(seq 0 7); do sw "$(get "color$i")"; done; echo
for i in $(seq 8 15); do sw "$(get "color$i")"; done; echo
printf '\n\e[38;2;%d;%d;%dm\e[48;2;%d;%d;%dm  The quick brown fox  \e[0m\n' \
  $((16#${fg:1:2})) $((16#${fg:3:2})) $((16#${fg:5:2})) $((16#${bg:1:2})) $((16#${bg:3:2})) $((16#${bg:5:2}))
n=$(theme_backgrounds "$name" | wc -l)
printf '\n%d wallpaper%s\n' "$n" "$([[ $n == 1 ]] || echo s)"
