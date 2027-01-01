# dotfiles

Managed with [chezmoi](https://www.chezmoi.io/). The actual source lives in `home/` (see `.chezmoiroot`).

- `home/`: user dotfiles (bash, zsh, git, ssh, scripts in `~/.local/bin`).
- Per-machine files: `home/.chezmoidata/layers.yaml` groups targets in layers and says which hosts get each one. What is in no layer goes everywhere.
- Script settings: `~/.config/<script>.conf`.
- Python packages: a global virtual environment in `~/.local/lib/python3`, active in every shell, so `pip install` works and the system's Python stays untouched. It sees the system's packages too. Path and interpreter are in `home/.chezmoidata/python.yaml`.
- KDE Plasma settings: only applied if `kde = true` in the chezmoi data (asked by `chezmoi init`). The paths are listed in `home/.chezmoiignore`.
- XFCE settings: only applied if `xfce = true`. Shortcuts are in `home/.chezmoidata/xfce-shortcuts.yaml`, the dock (Plank) and gedit in `home/.chezmoiscripts/`; `./setup/setup xfce` installs what they use.
- Document templates: `home/.document-templates/`, copied to the templates folder.
- File manager context menus (Dolphin, Thunar, Nemo): `home/.chezmoidata/file-actions.yaml`, one entry each. The photo, video and PDF ones run the commands of [photodoc-converters](https://github.com/manu-romero-411/photodoc-converters), which is installed from its own repository.
- `setup/`: system-level installers and tweaks, see [setup/README.md](setup/README.md).
- `system/etc/`: `/etc` files to copy by hand (samba, sudoers, udev).

## Usage

    chezmoi init --apply https://github.com/manu-romero-411/dotfiles.git
    chezmoi add ~/path/to/file         # track a new file
    chezmoi re-add                     # pick up changes made in $HOME
    chezmoi diff                       # what apply would change
    chezmoi managed                    # what this machine gets
