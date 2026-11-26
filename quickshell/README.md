# Obuntu's launcher and bar

One Quickshell process runs both. The niri session starts it (`obuntu shell`),
and it stays resident: Alt+Space only shows the launcher's window.

| File | What it is |
| --- | --- |
| `shell.qml` | the root: the launcher, and one bar per output |
| `Launcher.qml` | the launcher window, its keys and its IPC (`obuntu-menu`) |
| `Catalog.qml` | everything the launcher can find, the ranking and the usage counts |
| `Fuzzy.js` | fuzzy matching |
| `Bar.qml` | the top bar: logo, workspaces, clock, volume, network, battery |
| `Niri.qml` | niri's workspaces, from `niri msg --json event-stream` |
| `Theme.qml` | the current theme's colors, from `~/.config/obuntu/current/palette.json` |
| `helper/menu-commands` | reads the command files and prints them as JSON |
| `helper/menu-run` | runs a picked item, and shows a notification if it fails |

To try a change, run a second copy against this folder from a terminal in
the niri session (`qs -p .`). Quickshell reloads the QML on save.

## The launcher

| Keys | Does |
| --- | --- |
| type | fuzzy search over apps, commands, themes and built-ins |
| ↑ ↓, Ctrl+J/K, Ctrl+N/P, PgUp/PgDn | move |
| Enter | run (an item marked `confirm` asks for a second Enter) |
| Tab | open its sub-list: a category, the theme list, a command's actions |
| Backspace (empty query), Shift+Tab | back up a level |
| Esc, a click outside | close |

Results are ranked by how well they match (whole title, prefix, word prefix,
substring, initials, scattered letters), then by how often you have used
them. The counts are kept in `~/.local/state/obuntu/usage.json`.

```sh
obuntu-menu                  # toggle (Alt+Space)
obuntu-menu themes           # the theme list (Super+Shift+T)
obuntu-menu open development # any category
obuntu-menu run theme:nord   # run an item by key: theme:, sys:, cmd:, app:
obuntu-menu bench 20         # measure hotkey-to-first-frame
```

## Command files

Every `*.toml` in `~/.config/obuntu/menu/commands/` is read when the launcher
opens (at most every 20 seconds). Check them with
`~/.local/share/obuntu/quickshell/helper/menu-commands --check`. A problem
in one command skips that command only, and the launcher's footer counts
them.

```toml
[[category]]
id = "work"                # a path: "work/deploy" is a sub-list of "work"
title = "Work"
subtitle = "..."           # optional
glyph = ""                # a Nerd Font glyph, optional
order = 1                  # optional; lower comes first in an empty search

[[command]]
id = "deploy-staging"      # unique; also the key for the usage count
title = "Deploy Staging"
subtitle = "..."           # optional (description is accepted too)
category = "work/deploy"   # optional; missing levels are made up
also_in = ["favorites"]    # optional, more categories
keywords = ["ship"]        # optional, searched too (aliases is accepted too)
glyph = ""
hint = "⌘"                 # optional text at the right edge
confirm = true             # optional: Enter twice
keep_open = true           # optional: the launcher stays open

# Exactly one of:
exec = "make"              # a program (looked up in PATH and ~/.local/bin)
args = ["-C", "~/src/app", "deploy"]   # its arguments; a leading ~/ expands
# shell = "make -C ~/src/app deploy | tee /tmp/log"   # bash -c (command = is the same)
# url = "https://example.com"          # xdg-open
# open = "~/Documents"                 # xdg-open a file or folder

  # Optional: more actions, under Tab.
  [[command.action]]
  title = "Tail the Log"
  exec = "ghostty"
  args = ["-e", "tail", "-f", "/tmp/log"]
```

Commands run in your home folder with no terminal; their output is
discarded. If one exits with an error, a notification shows the last line it
printed to stderr. For a command you want to watch, run it in Ghostty
(`exec = "ghostty"`, `args = ["-e", ...]`).

A later file's command with the same `id` replaces an earlier one's, so a file
of yours can override an example.

## The bar

One bar per output, on the top edge, in the theme's colors and
JetBrainsMono Nerd Font:

- left: the Obuntu button (opens the launcher), then that output's niri
  workspaces, the focused one highlighted. Click one to go there.
- centre: the clock. Hover it for the date.
- right: volume (PipeWire; scroll to change it, click to mute), network
  (NetworkManager), battery (UPower; hidden on a machine without one).
