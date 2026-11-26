# Obuntu

An Omarchy-style desktop for Ubuntu 26.04 LTS: a [niri](https://github.com/YaLTeR/niri)
Wayland session with a keyboard launcher, a top bar and one-command themes.
It is added as a **second** session at the login screen. GNOME stays
installed, stays the default, and is never changed.

> Status: milestone 1 (the niri session). The theme manager, launcher, bar
> and the full installer UI follow in milestones 2 to 5.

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

Options: `--yes` (accept defaults, roll back on failure), `--only session`,
`--dry-run`, `--no-tui`.

## What it changes

Root, only for niri itself:

- `/usr/local/bin/niri`, `/usr/local/bin/niri-session`
- `/usr/share/wayland-sessions/niri.desktop` (the login screen entry)
- `/usr/local/lib/systemd/user/niri.service`, `niri-shutdown.target`
- the apt packages listed in the review (build tools, swaybg, mako, swaylock, swayidle)

In your home folder: `~/.config/niri/config.kdl`,
`~/.config/xdg-desktop-portal/niri-portals.conf`, `~/.local/share/obuntu/`,
`~/.local/bin/obuntu`, and the build cache in `~/.cache/obuntu/`.

Never touched: anything under `/etc`, GNOME's gsettings and dconf keys,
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
does not redistribute it.
