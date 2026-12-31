# dotfiles

Managed with [chezmoi](https://www.chezmoi.io/). The actual source lives in `home/` (see `.chezmoiroot`).

- `home/`: user dotfiles (bash, zsh, git, ssh, scripts in `~/.local/bin`).
- Per-machine files: `home/.chezmoidata/layers.yaml` groups targets in layers and says which hosts get each one. What is in no layer goes everywhere.
- Script settings: `~/.config/<script>.conf`.
- KDE Plasma settings: only applied if `kde = true` in the chezmoi data (asked by `chezmoi init`). The paths are listed in `home/.chezmoiignore`.
- `setup/`: system-level installers and tweaks, see [setup/README.md](setup/README.md).
- `system/etc/`: `/etc` files to copy by hand (samba, sudoers, udev).

## Usage

    chezmoi init --apply https://github.com/manu-romero-411/dotfiles.git
    chezmoi add ~/path/to/file         # track a new file
    chezmoi re-add                     # pick up changes made in $HOME
    chezmoi diff                       # what apply would change
    chezmoi managed                    # what this machine gets
