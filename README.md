# Config

Dungeons, dragons, dotfiles and dives

A bunch of simple scripts and dotfiles I use to recreate my Fedora and macOS environments.

## Setup

### Bootstrap

`bin/tool` is a Fish script, so Fish must be installed before it can install
anything else. These are the only package-manager commands needed outside it.

**Fedora Workstation:**

```sh
sudo dnf install -y fish git
```

**macOS:**

1. Install Apple's Command Line Tools with `xcode-select --install` and wait for
   installation to finish.
2. Install [Homebrew](https://brew.sh/) and run the `brew shellenv` command printed
   by its installer so `brew` is on PATH.
3. Run `brew install fish git`.

Clone this repository if needed, then run the following from its root as your
normal user, **not with sudo**:

```sh
./link.sh
# Avoid loading the linked Fish config until its tools are installed.
fish --no-config ./bin/tool all
```

Check existing dotfiles before linking: `link.sh` creates/replaces symlinks. If
`~/bin` is an existing real directory, reconcile its contents before linking;
the linker deliberately refuses to replace it.

### Installing and updating tools

- `tool os_packages` installs OS packages through DNF on Fedora or Homebrew on
  macOS. The Fedora list includes the Sway desktop utilities; macOS gets the
  shared CLI tools and the Kitty cask, not Linux-only
  desktop packages.
- `tool all` starts with `os_packages`, then installs/updates the language
  toolchains, applications, language servers, and formatters. This takes a while.
- Individual targets still work, for example `tool javascript`, `tool lsp`, or
  `tool pandoc`. Before linking, use `fish --no-config ./bin/tool <target>`.
- Only DNF/system installation steps request sudo; Homebrew and user toolchains
  run as your normal user. Rust and UV paths are added during installation, and
  Node/Python setup loads mise's environment without requiring a new shell.

This is not yet a completely unattended machine bootstrap. Homebrew/Apple's
Command Line Tools, SSH credentials, and machine-specific settings still require
manual setup. Roslyn's server installation also remains manual.

### Finishing setup

1. Check Git identity with `git config user.email`.
2. Handle SSH keys (see [instructions](#setting-up-ssh-key-magic)).
3. Set up tmux:
   1. Install [TPM](https://github.com/tmux-plugins/tpm).
   2. Open tmux and run `tmux source-file ~/.config/tmux/tmux.conf`.
   3. Install plugins with prefix + I (capital i).
4. Symlink a file from `machine-confs` to `bin/git-ignored/machine-conf` as needed.

**macOS-specific:**

- Alacritty and Chromium are not installed automatically because their Homebrew
  casks are disabled. If wanted, follow the upstream installation instructions
  for [Alacritty](https://alacritty.org/) and
  [Chromium](https://www.chromium.org/getting-involved/download-chromium/).

**Fedora-specific:**

- Compile [swaylock-effects](https://github.com/jirutka/swaylock-effects) by hand
  to avoid a bug on the lock screen. Build dependencies:
  `sudo dnf install meson ninja wayland-devel wayland-protocols-devel libxkbcommon-devel cairo-devel gdk-pixbuf2-devel pam-devel scdoc libomp bash-completion-devel`.
- For laptops, edit crontab to run `bin/cron_battery.sh`.
- Enable dark mode with
  `gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'`.

## What goes where

- `dotfiles/*` is linked to `$HOME/*`
- `home_config/*` -> `$HOME/.config/*`
- `bin` -> `$HOME/bin`
- `desktop/*`-> `$HOME/.local/share/applications/*` (desktop icons for wofi)

## Markdown conversion

Convert one or more Markdown files to styled PDF and standalone HTML files:

```sh
md-convert document.md
md-convert first.md "second document.md"
md-convert --html document.md
md-convert --pdf document.md
```

The default generates both formats; `--html` or `--pdf` generates only the
selected format. Outputs are written next to each source file. The command
uses the language name on fenced code blocks for syntax highlighting, such as
`rust` or `typescript`. It requires `pandoc`, plus `xelatex` for PDF output. Run
`./link.sh` first to make scripts under `bin` available from `~/bin`.

## Setting up SSH key magic

Requirements:

- Python3
- pip-package pexpect
- gpg

1. Generate an ssh key with a passphrase
2. Generate a gpg key with `gpg --generate-key`
3. Put `<path to ssh key> <ssh key passphrase>` in a file
4. Encrypt previous file with `gpg --output ~/.ssh/key_password_vault.asc --encrypt --recipient <email> <path of file from previous step>`
5. Remove `~/.sshagentenv` if it exists
6. `reload`
7. **Remove the file you temporarily had your password in written in plain text**
