#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2329  # check() evals its condition later
# The launcher's command-file reader (quickshell/helper/menu-commands): the
# examples load cleanly, every action key becomes the right argv, and a bad
# command is reported without hiding the good ones. Needs python3 and jq.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
helper=$here/quickshell/helper/menu-commands
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME=$TMP/home
mkdir -p "$HOME" "$TMP/cmds"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

check "the examples have no problems" 'python3 -I "$helper" --check "$here/quickshell/examples/commands" 2>/dev/null'

cat >"$TMP/cmds/a.toml" <<'TOML'
[[category]]
id = "work/deploy"

[[command]]
id = "Exec Me"
title = "Exec"
category = "work/deploy"
exec = "/bin/echo"
args = ["~/x", "y"]

[[command]]
title = "Shell"
shell = "echo hi | cat"

[[command]]
title = "Url"
url = "https://example.com"

[[command]]
title = "Open"
open = "~/Documents"
  [[command.action]]
  title = "Second"
  exec = "/bin/true"

[[command]]
title = "Two actions"
exec = "a"
shell = "b"

[[command]]
title = "Bad url"
url = "example.com"
TOML
printf '[[command]\ntitle = \n' >"$TMP/cmds/broken.toml"
out=$(python3 -I "$helper" "$TMP/cmds")
q() { jq -c "$1" <<<"$out"; }
check "exec: argv with ~/ expanded" '[[ $(q ".commands[] | select(.title == \"Exec\") | .argv") == "[\"/bin/echo\",\"$HOME/x\",\"y\"]" ]]'
check "ids are slugs" '[[ $(q "[.commands[].id] | index(\"exec-me\")") != null ]]'
check "shell: bash -c" '[[ $(q ".commands[] | select(.title == \"Shell\") | .argv") == "[\"/bin/bash\",\"-c\",\"echo hi | cat\"]" ]]'
check "url: xdg-open" '[[ $(q ".commands[] | select(.title == \"Url\") | .argv[0]") == "\"xdg-open\"" ]]'
check "open: ~/ expanded" '[[ $(q ".commands[] | select(.title == \"Open\") | .argv[1]") == "\"$HOME/Documents\"" ]]'
check "actions read" '[[ $(q ".commands[] | select(.title == \"Open\") | .actions[0].argv") == "[\"/bin/true\"]" ]]'
check "a missing parent category is made up" '[[ $(q "[.categories[].id] | index(\"work\")") != null ]]'
check "two action keys: an error" 'grep -q "Two actions: needs exactly one" <<<"$out"'
check "url without scheme: an error" 'grep -q "Bad url: url needs a scheme" <<<"$out"'
check "broken TOML: an error, others still load" '[[ $(q ".errors | map(select(startswith(\"broken.toml\"))) | length") == 1 && $(q ".commands | length") == 4 ]]'
check "--check fails on problems" '! python3 -I "$helper" --check "$TMP/cmds" >/dev/null 2>&1'
check "a missing folder is fine" '[[ $(python3 -I "$helper" "$TMP/none" | jq -c .commands) == "[]" ]]'
exit $fail
