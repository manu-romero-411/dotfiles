# setup

System-level installers and tweaks. `$HOME` stays with chezmoi.

    ./setup/setup                 # help, with the available names
    ./setup/setup --dry-run all   # show what would change
    ./setup/setup all             # apply this host's lists and modules
    ./setup/setup vscode sysctl   # only these lists and modules

Run it as your user; it calls `sudo` when needed. Debian only for now.
`LOG_LEVEL` can be `debug`, `info`, `warn` or `error`.

## Layout

- `hosts/NAME.conf`: lists, modules and values for one machine.
- `lists/NAME.apt`: one package per line, `#` for comments. A package that only
  exists as a downloadable `.deb` is written as `package URL`, or as
  `package github:OWNER/REPO` to take it from the latest release. These are not
  upgraded by apt, and setup leaves them alone once installed.
- `lists/NAME.flatpak`: one Flathub application ID per line.
- `repos/NAME.sources`: third-party apt repository that the list `NAME` needs.
- `modules/NAME.sh`: one thing that needs more than `apt install`.
- `lib/`: logging and every operation that changes the system.

## Third-party repositories

`repos/NAME.sources` is a regular deb822 file with two additions: a `# Key:`
line with the URL of the signing key, saved to the `Signed-By` path, and
`@CODENAME@` for the Debian release. An optional `repos/NAME.pref` holds its apt
pinning. A repository that is already configured on the machine, under any file
name, is left alone.

apt runs without `-y`: it asks before installing dependencies or removing
anything.

## Flatpak permissions

Every flatpak installed by setup gets access to the paths in the
`FLATPAK_FILESYSTEMS` variable of the host file (only the home directory by
default), as a user override. Running setup again adds new paths, but removing
one does not revoke it: use `flatpak override --user --reset APP` for that.

## Writing a module

Define `module_check` (succeeds when there is nothing to do) and
`module_apply`. Change the system only through the helpers in `lib/system.sh`,
so `--dry-run` keeps working. Values that differ between machines belong in the
host file, not in the module.
