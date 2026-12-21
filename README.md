# dotfiles

Gestionados con [chezmoi](https://www.chezmoi.io/). El origen real está en `home/` (ver `.chezmoiroot`).

- `home/`: dotfiles de usuario (bash, zsh, git, ssh, scripts en `~/.local/bin`).
- Config de KDE Plasma: solo se aplica si `kde = true` en los datos de chezmoi (se pregunta en `chezmoi init`). Las rutas están en `home/.chezmoiignore`.
- `system/etc/`: ficheros de `/etc` que se copian a mano (samba, sudoers, udev).

## Uso

    chezmoi init --apply https://github.com/manu-romero-411/dotfiles.git
    chezmoi add ~/ruta/al/fichero      # nuevo
    chezmoi re-add                     # recoger cambios hechos en $HOME
    chezmoi diff                       # qué cambiaría apply
