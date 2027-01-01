# setup

System-level installers and tweaks. `$HOME` stays with chezmoi.

    ./setup/setup                 # help
    ./setup/setup list            # targets and machines
    ./setup/setup list games      # one target (or one component, or one machine)
    ./setup/setup --dry-run all   # show what would change
    ./setup/setup all             # everything for this machine and distribution
    ./setup/setup vscode office   # only these targets or components

Run it as your user; it calls `sudo` when needed. It works on Debian stable,
Ubuntu, Linux Mint and Fedora (including Asahi), on amd64 and arm64, and refuses
to run anywhere else. `LOG_LEVEL` can be `debug`, `info`, `warn` or `error`.

## Layout

- `components/FILE.list`: components and how to install each one.
- `targets.list`: targets that combine components and other targets.
- `hosts/NAME.conf`: what one machine gets, and its values.
- `repos/APP.sources` / `APP.repo`: third-party apt or dnf repository of an app.
- `modules/APP.sh`: what an app needs beyond installing packages.
- `lib/`: logging, reading the definitions and every operation on the system.

## Components and targets

A component is one app or one piece of configuration, and can always be run on
its own. A target is a name for several of them. Both are run the same way:

    ./setup/setup kernel-params     # one component
    ./setup/setup hardware-fixes    # one target

Every file in `components/` is a target with everything in it. To pick from
several files, or to reuse other targets, add a section to `targets.list`:

    [laptop] What both laptops share
    use: pc-tools hardware-fixes vlc

then name it in the `TARGETS` of each host file, or in another target. A
component reached twice runs once. Names are unique across components, targets
and machines; a repeated name or a target that includes itself stops setup.

## Adding a component

Add a section to a file in `components/`:

    [name] Title shown by list
    pkg: same-package-everywhere
    apt: debian-and-ubuntu-package
    fedora: fedora-only-package
    flatpak[amd64]: org.example.App

Keys: `pkg`, `apt`, `dnf`, `debian`, `ubuntu`, `fedora`, `backports` (Debian
packages taken from the backports suite), `flatpak`, and `deb` or
`rpm` for a downloadable package, written as `package URL` or
`package github:OWNER/REPO` (latest release). `appimage` and `tarball` are for
apps in `/opt` (see below). `[amd64]` or `[arm64]` restricts a line to that
architecture.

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

Whatever else is installed without the package manager leaves an `uninstall.sh`
in `/opt/NAME` too: `asusctl`, `waydroid-nvidia` (Android apps and data are
kept, unless run with `--purge`), `microsoft-core-fonts` (Fedora), `nvidia-tweaks` (run it as
your user) and `retrobox-setup` (as your user too: Retrobox replaces its own
folder on every update). If they were installed already, running setup again only
adds the script.

JetBrains Toolbox is a special case: it installs and updates itself and the IDEs
in your home, so only its launcher is in `/opt`.

## Distributions

`components/debian.list`, `ubuntu.list` and `fedora.list` hold what only one
distribution needs. Each file is a target, its components are skipped on the
other distributions, and `setup all` includes the matching one.

Before anything else, on every run, setup checks the repositories of the
distribution and then the `base` target (Microsoft core fonts, Carlito and
Caladea):

- `debian-repos`: `main contrib non-free non-free-firmware`, updates, security
  and backports in `debian.sources`; other entries for the same repositories are
  disabled, keeping a `.bak` copy. The mirror is `ftp.cica.es` (security comes
  from `security.debian.org`); `DEBIAN_MIRROR` and `DEBIAN_SECURITY_MIRROR` in
  the host file change them.
- `ubuntu-repos`: `universe multiverse restricted` and backports.
- `fedora-repos`: RPM Fusion.
- i386 on Debian, Ubuntu and Mint when the machine is amd64.

On Debian, `setup all` also takes the kernel, its headers, the firmware and
LibreOffice from backports.

## Fewer packages on a machine

A host file can take just some of the packages of a component, for instance the
firmware its hardware needs:

    ONLY["debian-firmware"]="firmware-iwlwifi intel-microcode"

The names must be among those of the component. Nothing already installed is
removed.

## Third-party repositories

`repos/APP.sources` is a regular deb822 file with a few additions: a `# Key:`
line with the URL of the signing key, saved to the `Signed-By` path, and
`@DISTRO@`, `@CODENAME@` and `@RELEASE@` placeholders. When the vendor ships a
keyring package that writes the sources itself, a `# Package: NAME URL` line
replaces the key and `Signed-By`. An optional `repos/APP.pref` holds its
apt pinning. `repos/APP.DISTRO.sources` is for a repository that only exists for
that distribution. `repos/APP.repo` is a regular dnf file. A repository that is already
configured, under any file name, is left alone.

## Flatpak permissions

Every flatpak installed by setup gets access to the paths in the
`FLATPAK_FILESYSTEMS` variable of the host file (only the home directory by
default), as a user override. Running setup again adds new paths, but removing
one does not revoke it: use `flatpak override --user --reset APP` for that.

## Questions

setup does not stop to ask. It answers yes to apt, dnf and flatpak, answers the
packages that ask with `debconf.conf` (which accepts the license of the
Microsoft fonts), skips the review of third-party installers, lets Retrobox set
up the system (udev rules, `input` group, MangoHud) and asks for the `sudo`
password only once.

`--ask` (or `ASSUME_YES=0`) brings every question back. Without it, apt keeps the
configuration files that you changed, and stops rather than remove a package: run
that again with `--ask` to see what it wants to remove.

The `uninstall.sh` scripts still ask before deleting your data.

## Machine values

Set in the host file; a module with no value does nothing.

| Variable | Used by | Meaning |
| --- | --- | --- |
| `SWAPPINESS` | `sysctl` | `vm.swappiness` |
| `KERNEL_PARAMS` | `kernel-params` | extra kernel command line parameters |
| `ETHERNET_RELOAD_MODULE` | `ethernet-resume` | network driver reloaded after suspend |
| `RETROBOX_OPTIONS` | `retrobox` | options of the Retrobox installer (`--user` by default) |
| `WAYDROID_INSTALLER_OPTIONS` | `waydroid-nvidia` | options of the upstream installer, such as `--tag v0.4.0` (none) |
| `WAYDROID_OPTIONS` | `waydroid-nvidia` | options of `waydroid-nvidia-setup` (`-s VANILLA --mode nvidia-prolapse`) |
| `WAYDROID_PROPS` | `waydroid-nvidia` | Waydroid properties, as `name=value` |
| `WAYDROID_ARM` | `waydroid-nvidia` | ARM translation, with [waydroid_script](https://github.com/casualsnek/waydroid_script): `libndk`, `libhoudini`, or `none` to remove it (empty: left as it is) |
| `WAYDROID_MICROG` | `waydroid-nvidia` | install microG (`true`) |
| `WAYDROID_APPS` | `waydroid-nvidia` | F-Droid packages to install (Aurora Store) |
| `WAYDROID_REVIEW` | `waydroid-nvidia` | read the upstream installer and waydroid_script before they run as root (`false`, `true` with `--ask`) |
| `WAYDROID_PROVENANCE` | `waydroid-nvidia` | ask for `gh auth login`, to check who built the release (`true`) |
| `WAYDROID_TIMEOUT` | `waydroid-nvidia` | seconds to wait for Android (`180`) |

## Writing a module

Name it after the component and define `module_check` (succeeds when there is nothing
to do) and `module_apply`. A module still needs its section in `components/`. Modules run after the packages, can tell systems apart
with `$DISTRO` and `$ARCH`, and change the system only through the helpers in
`lib/system.sh`, so `--dry-run` keeps working. Values that differ between
machines belong in the host file, not in the module.

A module that installs something the package manager does not know about saves
how to remove it with `save_uninstaller`, and its `module_check` asks for that
script with `opt_has_uninstaller`.
