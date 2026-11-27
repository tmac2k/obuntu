# Obuntu's launcher and bar

One Quickshell process runs both. The niri session starts it (`obuntu shell`),
and it stays resident: Super+Space only shows the launcher's window.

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
| `helper/menu-theme-copy` | Appearance › Customize Current Theme…: copies the theme into `~/.config/obuntu/themes` |

To try a change, run a second copy against this folder from a terminal in
the niri session (`qs -p .`). Quickshell reloads the QML on save.

## The launcher

The home menu lists categories; typing searches everything.

```text
 Apps          ›   Launch and manage applications
 Appearance    ›   Obuntu Themes ›, Omarchy Themes ›, Toggle Dark Mode,
                   Customize Current Theme…, Open Themes Folder
 Keybinds      ›   niri's keys and the launcher's (read only)
 Services      ›   Notifications (mako), Wallpaper (swaybg), Theme Updates
 About         ›   version, Reload Configuration, Edit Command Files,
                   Open Config Folder, Copy Diagnostics, Quit
 System        ›   Lock, Sleep, Turn Off Display, Mute, Volume Up/Down,
                   Restart…, Shut Down…, Log Out…, Reload niri Config,
                   Settings › (GNOME Settings panels)
```

Then the categories from your command files (Development, from the
example). A category with nothing in it is hidden. Toggle Dark Mode changes
GNOME's color scheme, so it only works with `OBUNTU_GNOME_SYNC=1` in
`~/.config/obuntu/config`. The Settings panels are GNOME's own settings,
shared with the GNOME session. The panels that only set up GNOME Shell
(displays, background, dock) are left out.

| Keys | Does |
| --- | --- |
| type | fuzzy search: everything from the home menu; inside a category, that category first, then everything |
| `@`, `!` first | search Apps only, System only |
| ↑ ↓, Ctrl+J/K, Ctrl+N/P, PgUp/PgDn | move |
| Enter | run, or open the category (an item marked `confirm` asks for a second Enter) |
| Tab, → (caret at the end) | open its sub-list: a category, the list it is in, a command's actions |
| Backspace or ← (empty query), Shift+Tab | back up a level |
| Esc, a click outside | close |

Search results are ranked by how well they match (whole title, prefix, word
prefix, substring, initials, scattered letters), then by how often you have
used them. The counts are kept in `~/.local/state/obuntu/usage.json`.

```sh
obuntu-menu                  # toggle (Super+Space)
obuntu-menu themes           # Appearance › Obuntu Themes (Super+Shift+T)
obuntu-menu open services    # any category (development, system/settings, ...)
obuntu-menu run theme:nord   # run an item by key: theme:, sys:, set:, look:, about:, cmd:, app:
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

A command or category can go in a built-in category by its id: `apps`,
`appearance`, `themes` (Obuntu Themes), `appearance/omarchy`, `keybinds`,
`services`, `about`, `system`, `system/settings`. Your own categories sort
after the built-in ones unless you give them an `order`.

Keybinds rows are read only: the key shows at the right.

```toml
[[keybind]]
heading = "Workspaces"     # a section label: only heading (and order)
order = 20

[[keybind]]
key = "Super+1…9"
title = "Go to workspace"
subtitle = "..."           # optional
order = 21                 # optional; the launcher's own keys come at 998+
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
- centre: the clock. Double-click it to switch between 12-hour (AM/PM)
  and 24-hour time; the choice is kept in `~/.local/state/obuntu/bar.json`.
- right: volume (PipeWire; scroll to change it, click to mute), network
  (NetworkManager), battery (UPower; hidden on a machine without one).
