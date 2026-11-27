# Obuntu

An Omarchy-style desktop for Ubuntu 26.04 LTS: a [niri](https://github.com/YaLTeR/niri)
Wayland session with a keyboard launcher, a top bar and one-command themes.
It is added as a **second** session at the login screen. GNOME stays
installed, stays the default, and is never changed.

## Install

```sh
git clone <this repo> obuntu && cd obuntu
./install.sh --dry-run    # see every package, file and sudo command; changes nothing
./install.sh
```

The installer goes through five screens: a system check (Ubuntu version,
Wayland and GNOME, free space, sudo), a checklist of categories (what is
already installed is left off), a review of every apt package, every file
under `/usr`, every file in your home folder and the full text of every
`sudo` command ("Yes, install", "Change" or "Details"), the progress of each
step, and a summary with what is left for you and how to undo it. With
Timeshift, or a btrfs or ZFS root, the review also offers a system snapshot
first (optional). niri and Quickshell are built from the tags pinned in
[`versions.env`](versions.env); a build refuses to start if the checked-out
commit does not match.

The screens use [gum](https://github.com/charmbracelet/gum): a pinned release
is downloaded to `~/.cache/obuntu/bin/` and its SHA-256 checked (it is not
installed system-wide, and uninstall deletes it). Without a network, without
a terminal, on a text console, or with `--no-tui`, plain prompts do the same
job. The full log of each run is in `~/.local/state/obuntu/logs/`.

Then log out, click the gear on the login screen, and pick **Niri**.

| Keys | Does |
| --- | --- |
| Super+Return | Ghostty |
| Super+Space | the launcher: apps, commands, themes ([how it works](quickshell/README.md)) |
| Super+H/J/K/L, Super+Shift+H/J/K/L | focus, move |
| Ctrl+Alt+Left/Right, Super+Ctrl+Left/Right | previous, next workspace |
| Super+Shift+T | the launcher's theme list |
| Super+Shift+/ | every key |
| Super+Shift+E | log out |

Options: `--yes` (accept defaults, roll back on failure),
`--only session,extras,themes,shell`, `--dry-run`, `--no-tui`.

The installer has four categories, all on by default:

| Category | Installs |
| --- | --- |
| `session` | niri, built from source, as a second login-screen session |
| `extras` | Ghostty, btop, htop, Neovim, Vim, Starship, fzf, Liberation fonts (apt) and JetBrainsMono Nerd Font, made the default monospace font (sans-serif and serif become Liberation Sans and Serif, as in Omarchy) |
| `themes` | the theme manager, and every themed app wired to it. Always makes sure Ghostty is installed |
| `shell` | Quickshell, built from source into `~/.local/bin`, running the launcher and the top bar (workspaces, clock, volume, network, battery) |

## Themes

```sh
theme-list            # every theme
theme-update          # download new and updated themes and wallpapers
theme-set gruvbox     # switch everything, live
theme-current
theme-bg-next         # the theme's next wallpaper (--previous, --list)
theme-pick            # pick in the terminal (fzf)
theme-refresh         # re-render after editing a template
theme-color accent    # one color of the current theme
```

One `theme-set` recolors, without restarting anything:

| App | How it follows the theme | After a switch |
| --- | --- | --- |
| Ghostty | `config-file = ?"~/.config/obuntu/current/ghostty.conf"` in its config | SIGUSR2 reloads it (Ghostty 1.2 and later) |
| Neovim | the `obuntu` colorscheme (`~/.config/nvim/colors/obuntu.lua`); LazyVim through `lua/plugins/theme.lua` | every running Neovim reloads it |
| Vim | the `obuntu` colorscheme (`~/.vim/colors/obuntu.vim`), selected in `~/.vimrc` | the next time it starts |
| btop | `color_theme = "current"`, a link to the theme's `btop.theme` | SIGUSR2 reloads it (btop 1.3 and later) |
| htop | draws with the terminal's 16 colors | follows Ghostty |
| VS Code | the **Obuntu** color theme, a local extension, in `workbench.colorTheme` | VS Code watches the theme file |
| Starship | `STARSHIP_CONFIG` in `~/.bashrc` points at the theme's `starship.toml` | the next prompt |
| niri | `config.kdl` includes the theme's `niri-colors.kdl` (focus ring in the accent) | niri reloads it |
| mako, wallpaper | `mako -c`, `swaybg` | reloaded, in the niri session only |
| GNOME | only with `OBUNTU_GNOME_SYNC=1` in `~/.config/obuntu/config` (off by default): dark or light, and JetBrainsMono Nerd Font as GNOME's UI, document, monospace and title bar fonts | `gsettings` |

Rendering happens in both sessions, so Ghostty and the editors match in GNOME
too; programs of the niri session are only touched inside it. VS Code isn't in
Ubuntu's archive, so Obuntu themes it if you have it but doesn't install it;
re-run `./install.sh --only themes` after installing an app to wire it.

### Where the themes come from

The themes and their wallpapers are downloaded, not shipped: `theme-update`
pulls them from the sources in [`versions.env`](versions.env), at install and
then once a day (`obuntu-theme-update.timer`, a systemd user timer). New
themes added upstream show up without an Obuntu release.

| Source | What it gives |
| --- | --- |
| `THEMES_PRIMARY` | the original themes (tmac2k, the default, and the rest), with all their wallpapers |
| `THEMES_OMARCHY`, `THEMES_OMARCHY_BACKGROUNDS` | every built-in [Omarchy](https://github.com/basecamp/omarchy) theme, and its wallpapers |

That's 37 themes today: about 450 MB to download, 750 MB on disk (in
`~/.local/share/obuntu/`). When both sources have a theme of the same name,
the primary one keeps the name and Omarchy's is `omarchy-<name>`.

Each source is a shallow git copy that follows the repository's default
branch. Only colors and images are taken from it (`colors.toml`,
`btop.theme`, `light.mode`, a preview, the images in `backgrounds/`): Lua,
scripts, configs and symlinks are never used, so an upstream change can
recolor things but can't run anything on your machine. Git runs with hooks,
submodules and symlinks off, over HTTPS only.

Offline, or before the first download, a colors-only copy of the original
themes that comes with Obuntu is used.

Your own themes go in `~/.config/obuntu/themes/<name>/` (Omarchy's
`colors.toml` format; they win over downloaded ones), your own templates in
`~/.config/obuntu/themed/<file>.tpl`, extra wallpapers in
`~/.config/obuntu/backgrounds/<theme>/`. A theme with no wallpapers shows its
background color.

## What it changes

Root, only for niri itself:

- `/usr/local/bin/niri`, `/usr/local/bin/niri-session`
- `/usr/share/wayland-sessions/niri.desktop` (the login screen entry)
- `/usr/local/lib/systemd/user/niri.service`, `niri-shutdown.target`
- the apt packages listed in the review (build tools, swaybg, mako, swaylock, swayidle)

In your home folder: `~/.config/niri/config.kdl`,
`~/.config/xdg-desktop-portal/niri-portals.conf`, `~/.config/obuntu/`,
`~/.local/share/obuntu/` (with the downloaded themes), the daily update timer in
`~/.config/systemd/user/`, the commands in `~/.local/bin/`, the Nerd Font in
`~/.local/share/fonts/obuntu-jetbrainsmono-nerd/`, the fontconfig file that
makes it the default monospace font and Liberation Sans and Serif the default
sans-serif and serif
(`~/.config/fontconfig/conf.d/50-obuntu-nerd-font.conf`; apps that name their
own font, like GNOME's UI, keep it), Quickshell in
`~/.local/bin/`, and the build cache and the installer's gum in
`~/.cache/obuntu/`. In the themed apps' own configs, only a marked block of
lines, a link, or a single setting, which uninstall takes back out even if you
edited the rest of the file since.

Never touched: anything under `/etc`, GNOME's gsettings and dconf keys (unless you turn on `OBUNTU_GNOME_SYNC`),
`~/.config/autostart`, `portals.conf` and `gnome-portals.conf`, and the login
screen's default session.

## Undo and recovery

Every run makes a restore point in `~/.local/state/obuntu/restore/<timestamp>/`:
a baseline of the system, a copy of every file it replaces, and a journal
written *before* each change. If a step fails, the installer offers to roll
the run back (the default).

```sh
./uninstall.sh                    # undo every run, newest first
./uninstall.sh --run <timestamp>  # undo one run
./uninstall.sh --purge            # also delete the niri and Quickshell build cache
obuntu doctor                     # report drift: missing files, half-done steps,
                                  # packages removed by hand
obuntu doctor --fix               # undo the half-done steps (after a crash)
```

Even a crash or a power cut in the middle of a step can be undone: each
change is journaled before it is made, so `uninstall.sh` (or
`obuntu doctor --fix`) knows what may be half done.

A file you edited after Obuntu wrote it is never overwritten silently: the
uninstaller shows a diff and asks whether to keep yours, restore the
original, or save both.

**If the niri session does not work:**

1. At the login screen, click the gear and pick **Ubuntu** (GNOME). It was
   never changed.
2. Or switch to a text console with **Ctrl+Alt+F3**, log in, and run
   `~/.local/share/obuntu/source/uninstall.sh --no-tui`. Ctrl+Alt+F1 (or F2)
   goes back to the login screen.

## Development

```sh
tests/run.sh      # all tests; none needs root or touches your real home folder
```

| Test | Checks |
| --- | --- |
| `journal-test.sh` | every journal action is undone exactly; a crash mid-action; edited files are never lost |
| `themes-test.sh` | the themes category end to end in a throwaway home, and uninstall restores it exactly |
| `kill-test.sh` | the installer killed (SIGKILL) after each journaled action in turn; uninstall restores the home folder exactly every time |
| `coexistence-test.sh` | one check per GNOME coexistence rule |
| `gnome-sync-test.sh` | GNOME's settings are byte-identical after `theme-set` with sync off |
| `menu-test.sh` | the launcher's command-file reader |
| `templates.bats` | template rendering for every theme |
| `names-test.sh` | naming rules |

`tests/vm/roundtrip.sh` runs the checks that need root, on a fresh,
throwaway Ubuntu 26.04 VM only: a full install and uninstall, a kill during
each step, and a forced niri checksum failure, each compared with a baseline
of the package list, `dconf dump /`, `/usr/share/wayland-sessions`,
`/usr/local` and the home folder.

To work on the launcher and bar, run them against the repository from the
niri session: `qs -p quickshell` (they reload on save), and
`OBUNTU_SHELL_DIR=$PWD/quickshell obuntu-menu bench` to time the launcher.

Scripts must pass `bash -n` and `shellcheck`. Pinned upstream versions live
in `versions.env`.

## Licence notes

niri is GPL-3.0 and is built from its own source on your machine; Obuntu
does not redistribute it. The VS Code theme template is ported from
[Omarchy](https://github.com/basecamp/omarchy) (MIT). Obuntu ships no
wallpapers: `theme-update` downloads them on your machine from their own
repositories.
