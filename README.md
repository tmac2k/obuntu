# Obuntu

An Omarchy-style desktop for Ubuntu 26.04 LTS: a [niri](https://github.com/YaLTeR/niri)
Wayland session with a keyboard launcher, a top bar and one-command themes.
It is added as a **second** session at the login screen. GNOME stays
installed, stays the default, and is never changed.

> Status: milestones 1 (the niri session) and 2 (the theme manager). The
> launcher, bar and the full installer UI follow in milestones 3 to 5.

## Install

```sh
git clone <this repo> obuntu && cd obuntu
./install.sh --dry-run    # see every package, file and sudo command; changes nothing
./install.sh
```

The installer checks the system, shows a review of every apt package, every
file under `/usr`, every file in your home folder and the full text of every
`sudo` command, and only then asks to go ahead. niri is built from the tag
pinned in [`versions.env`](versions.env); the build refuses to start if the
checked-out commit does not match.

Then log out, click the gear on the login screen, and pick **Niri**.

| Keys | Does |
| --- | --- |
| Super+Return | Ghostty |
| Alt+Space | the launcher (milestone 3) |
| Super+H/J/K/L, Super+Shift+H/J/K/L | focus, move |
| Ctrl+Alt+Left/Right | previous, next workspace |
| Super+Shift+T | theme picker (milestone 3) |
| Super+Shift+/ | every key |
| Super+Shift+E | log out |

Options: `--yes` (accept defaults, roll back on failure),
`--only session,extras,themes`, `--dry-run`, `--no-tui`.

The installer has three categories, all on by default:

| Category | Installs |
| --- | --- |
| `session` | niri, built from source, as a second login-screen session |
| `extras` | Ghostty, btop, htop, Neovim, Vim, Starship, fzf (apt) and JetBrainsMono Nerd Font |
| `themes` | the theme manager, and every themed app wired to it. Always makes sure Ghostty is installed |

## Themes

```sh
theme-list            # every theme
theme-set gruvbox     # switch everything, live
theme-current
theme-bg-next         # the theme's next wallpaper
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
| GNOME | only with `OBUNTU_GNOME_SYNC=1` in `~/.config/obuntu/config` (off by default): dark or light | `gsettings` |

Rendering happens in both sessions, so Ghostty and the editors match in GNOME
too; programs of the niri session are only touched inside it. VS Code isn't in
Ubuntu's archive, so Obuntu themes it if you have it but doesn't install it;
re-run `./install.sh --only themes` after installing an app to wire it.

The 15 built-in themes keep Omarchy's `colors.toml` format, so Omarchy themes
copy across unchanged: put one in `~/.config/obuntu/themes/<name>/`. Your
own templates go in `~/.config/obuntu/themed/<file>.tpl`, extra wallpapers in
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
`~/.local/share/obuntu/`, the commands in `~/.local/bin/`, the Nerd Font in
`~/.local/share/fonts/obuntu-jetbrainsmono-nerd/`, and the build cache in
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
./uninstall.sh --purge            # also delete the niri build cache
```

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

Scripts must pass `bash -n` and `shellcheck`. Pinned upstream versions live
in `versions.env`.

## Licence notes

niri is GPL-3.0 and is built from its own source on your machine; Obuntu
does not redistribute it. The VS Code theme template is ported from
[Omarchy](https://github.com/basecamp/omarchy) (MIT). The bundled
wallpapers are drawn by the scripts in `theme-manager/tools/` from each
theme's palette; no third-party images are shipped.
