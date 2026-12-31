# setup

System-level installers and tweaks. `$HOME` stays with chezmoi.

    ./setup/setup                 # help
    ./setup/setup list            # groups, apps and machines
    ./setup/setup list games      # one group (or one app, or one machine)
    ./setup/setup --dry-run all   # show what would change
    ./setup/setup all             # everything for this machine
    ./setup/setup vscode office   # only these apps or groups

Run it as your user; it calls `sudo` when needed. It works on Debian stable,
Ubuntu, Linux Mint and Fedora (including Asahi), on amd64 and arm64, and refuses
to run anywhere else. `LOG_LEVEL` can be `debug`, `info`, `warn` or `error`.

## Layout

- `groups/GROUP.list`: the apps of one group and how to install each one.
- `hosts/NAME.conf`: what one machine gets, and its values.
- `repos/APP.sources` / `APP.repo`: third-party apt or dnf repository of an app.
- `modules/APP.sh`: what an app needs beyond installing packages.
- `lib/`: logging, reading the groups and every operation on the system.

## Adding an app

Add a section to a group file:

    [name] Title shown by list
    pkg: same-package-everywhere
    apt: debian-and-ubuntu-package
    fedora: fedora-only-package
    flatpak[amd64]: org.example.App

Keys: `pkg`, `apt`, `dnf`, `debian`, `ubuntu`, `fedora`, `flatpak`, and `deb` or
`rpm` for a downloadable package, written as `package URL` or
`package github:OWNER/REPO` (latest release). `appimage` and `tarball` are for
apps in `/opt` (see below). `[amd64]` or `[arm64]` restricts a line to that
architecture. Names of apps and groups must be unique.

Downloadable packages are not upgraded by the package manager, and setup leaves
them alone once installed.

## Apps in /opt

For apps without package or flatpak:

    appimage: github:OWNER/REPO
    tarball: URL path/to/executable/inside
    cli: github:OWNER/REPO
    userdata: ~/.config/example

The app and its icon go to `/opt/NAME`, its command to `/usr/local/bin/NAME` and
its menu entry to `/usr/local/share/applications`. `/opt/NAME/uninstall.sh`
removes all of it. Nothing in your home is deleted; `userdata` lists what the
uninstaller should mention. `/opt/NAME` belongs to root, so setup never upgrades
it: run the uninstaller and setup again for that. Something already there that
setup did not create is left alone.

`cli` is for command line tools: a release tarball, without menu entry or icon.

The icon is `icons/NAME.svg` when the repository has one, and the one shipped by
the app otherwise.

JetBrains Toolbox is a special case: it installs and updates itself and the IDEs
in your home, so only its launcher is in `/opt`.

## Base

The `base` group is checked before installing anything:

- Debian: `main contrib non-free non-free-firmware`, updates, security and
  backports in `debian.sources`; other entries for the same repositories are
  disabled, keeping a `.bak` copy. The mirror is `ftp.cica.es` (security comes
  from `security.debian.org`); `DEBIAN_MIRROR` and `DEBIAN_SECURITY_MIRROR` in
  the host file change them.
- Ubuntu: `universe multiverse restricted` and backports.
- Fedora: RPM Fusion.
- i386 on Debian, Ubuntu and Mint when the machine is amd64.
- Microsoft core fonts, Carlito and Caladea.

## Third-party repositories

`repos/APP.sources` is a regular deb822 file with a few additions: a `# Key:`
line with the URL of the signing key, saved to the `Signed-By` path, and
`@DISTRO@` and `@CODENAME@` placeholders. An optional `repos/APP.pref` holds its
apt pinning. `repos/APP.repo` is a regular dnf file. A repository that is already
configured, under any file name, is left alone.

The package manager runs without `-y`: it asks before installing dependencies or
removing anything.

## Flatpak permissions

Every flatpak installed by setup gets access to the paths in the
`FLATPAK_FILESYSTEMS` variable of the host file (only the home directory by
default), as a user override. Running setup again adds new paths, but removing
one does not revoke it: use `flatpak override --user --reset APP` for that.

## Machine values

Set in the host file; a module with no value does nothing.

| Variable | Used by | Meaning |
| --- | --- | --- |
| `SWAPPINESS` | `sysctl` | `vm.swappiness` |
| `KERNEL_PARAMS` | `kernel-params` | extra kernel command line parameters |
| `ETHERNET_RELOAD_MODULE` | `ethernet-resume` | network driver reloaded after suspend |

## Writing a module

Name it after the app and define `module_check` (succeeds when there is nothing
to do) and `module_apply`. Modules run after the packages, can tell systems apart
with `$DISTRO` and `$ARCH`, and change the system only through the helpers in
`lib/system.sh`, so `--dry-run` keeps working. Values that differ between
machines belong in the host file, not in the module.
