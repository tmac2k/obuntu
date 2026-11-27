#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034,SC2329  # check() evals its condition later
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
mkdir -p "$TMP/kb"
cat >"$TMP/kb/kb.toml" <<'TOML'
[[keybind]]
heading = "Section"
order = 5

[[keybind]]
key = "Super+X"
title = "Do a thing"

[[keybind]]
heading = "Bad"
key = "Super+Y"

[[keybind]]
title = "No key"
TOML
kb=$(python3 -I "$helper" "$TMP/kb")
check "keybind: a heading" '[[ $(jq -c ".keybinds[0] | [.heading, .title, .order]" <<<"$kb") == "[true,\"Section\",5]" ]]'
check "keybind: a row, the key searchable" '[[ $(jq -c ".keybinds[1] | [.key, .title, (.keywords | startswith(\"Super+X\"))]" <<<"$kb") == "[\"Super+X\",\"Do a thing\",true]" ]]'
check "keybind: a heading with a key, and no key: errors" '[[ $(jq ".errors | length" <<<"$kb") == 2 ]]'
check "the version comes from VERSION" '[[ $(jq -r .version <<<"$out") == "$(<"$here/VERSION")" ]]'

# Every key in the Keybinds example is bound in niri's config. "Super+H / L"
# means Super+H and Super+L, "1…9" means 1, and Super is niri's Mod.
missing=$(python3 -I - "$here/quickshell/examples/commands/keybinds.toml" "$here/session/niri/config.kdl" <<'PY'
import re, sys, tomllib
keys = tomllib.load(open(sys.argv[1], "rb")).get("keybind", [])
kdl = open(sys.argv[2]).read()
bound = {m.lower() for m in re.findall(r"^\s*([A-Za-z0-9_+]+)(?=\s|\{)", kdl, re.M)}
names = {"/": "Slash", "[": "BracketLeft", "]": "BracketRight", "1…9": "1"}
for k in keys:
    if "key" not in k:
        continue
    first, *rest = [p.strip() for p in k["key"].split(" / ")]
    mods, _, last = first.rpartition("+")
    for key in [last] + rest:
        combo = (mods + "+" if mods else "") + names.get(key, key)
        if combo.replace("Super", "Mod").lower() not in bound:
            print(k["key"])
PY
)
check "every Keybinds key is bound in config.kdl${missing:+ (not: $missing)}" '[[ -z $missing ]]'
check "--check fails on problems" '! python3 -I "$helper" --check "$TMP/cmds" >/dev/null 2>&1'
check "a missing folder is fine" '[[ $(python3 -I "$helper" "$TMP/none" | jq -c .commands) == "[]" ]]'
exit $fail
