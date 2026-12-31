# shellcheck shell=bash
# Waydroid accelerated on NVIDIA (github.com/Shiro836/waydroid-nvidia), then
# microG and apps from F-Droid. The WAYDROID_* values of the machine file set it
# up, and the Android part needs a Wayland session.
# Waydroid does not start after a driver update until its setup runs again:
# running this again does it. To upgrade, run /opt/waydroid-nvidia/uninstall.sh
# and then setup again.

repo=Shiro836/waydroid-nvidia
installer=/usr/lib/waydroid-nvidia/install.sh
microg_repo=microg/GmsCore
fdroid=https://f-droid.org
gh_min=2.49.0 # the first with "gh attestation"
dir=$OPT_DIR/waydroid-nvidia

driver_version() { cat /sys/module/nvidia/version 2>/dev/null; }

# What each part was last done with, to tell when to do it again
system_state() { echo "$(driver_version) ${WAYDROID_OPTIONS[*]}"; }
android_state() { echo "$WAYDROID_MICROG ${WAYDROID_APPS[*]} ${WAYDROID_PROPS[*]}"; }

system_ready() {
    [[ -x $installer ]] && opt_has_uninstaller waydroid-nvidia &&
        [[ $(cat "$dir/system" 2>/dev/null) == "$(system_state)" ]]
}

module_check() {
    if [[ $DISTRO != debian || $ARCH != amd64 ]]; then
        log_info "waydroid-nvidia: only for Debian on amd64, nothing to do"
        return 0
    fi
    system_ready && [[ $(cat "$dir/android" 2>/dev/null) == "$(android_state)" ]]
}

# Why the system part cannot be done yet, if it cannot
blocker() {
    local version
    if pkg_installed waydroid; then
        echo "remove the 'waydroid' package first"
    elif [[ -z $(driver_version) ]]; then
        echo "the NVIDIA driver is not loaded: reboot and run setup again"
    elif [[ $(sudo cat /sys/module/nvidia_drm/parameters/modeset) != Y ]]; then
        echo "it needs the kernel parameter nvidia-drm.modeset=1"
    elif [[ $WAYDROID_MICROG == true && ${WAYDROID_OPTIONS[*]} == *GAPPS* ]]; then
        echo "microG needs the VANILLA system image"
    elif [[ ! -x $installer && $WAYDROID_PROVENANCE == true ]]; then
        # the installer checks with gh that the release was built by its CI
        version=$(gh --version 2>/dev/null | awk 'NR == 1 {print $3}')
        if [[ -z $version ]] || dpkg --compare-versions "$version" lt "$gh_min"; then
            echo "it needs gh $gh_min or newer: sudo apt update && sudo apt install gh"
        elif ! gh auth status &>/dev/null; then
            echo "run 'gh auth login' and then setup again"
        fi
    fi
}

# usage: install_release TMPDIR
# Latest release, with the installer of that same release
install_release() {
    local tmp=$1 tag token answer
    tag=$(git ls-remote --tags --refs "https://github.com/$repo.git" |
        sed -n 's|.*refs/tags/\(v[0-9][0-9.]*\)$|\1|p' | sort -V | tail -n 1)
    [[ -n $tag ]] || die "waydroid-nvidia: no release found in $repo"
    curl -fsSL -o "$tmp/install.sh" \
        "https://raw.githubusercontent.com/$repo/$tag/packaging/install.sh"
    if [[ $WAYDROID_REVIEW == true ]]; then
        less "$tmp/install.sh"
        read -rp "Run this installer as root? [y/N] " answer
        if [[ $answer != [yY] ]]; then
            log_warn "waydroid-nvidia: not installed"
            exit 0 # leaves the module, the rest of setup goes on
        fi
    fi
    # the installer runs gh as you, but without access to your keyring
    token=$(gh auth token 2>/dev/null) || token=
    GH_TOKEN=$token as_root --preserve-env=GH_TOKEN \
        bash "$tmp/install.sh" --tag "$tag" --no-deps
}

# usage: install_system TMPDIR
install_system() {
    # yours, not root's: the uninstaller runs with sudo
    local data=${XDG_DATA_HOME:-$HOME/.local/share}

    # the uninstaller goes first, so a failed install can be removed or retried
    save_uninstaller waydroid-nvidia <<SCRIPT
# With --purge, Android goes too: images, apps and their data
[ "\$(id -u)" -eq 0 ] || exec sudo sh "\$0" "\$@"
set -e
case \${1:-} in
    '') purge= ;;
    --purge)
        purge=y
        printf 'Delete every Android app and all its data? [y/N] '
        read -r answer
        [ "\$answer" = y ] || exit 0
        ;;
    *) echo "usage: \$0 [--purge]" >&2; exit 2 ;;
esac
systemctl disable --now waydroid-container.service || true

if [ "\$purge" ]; then
    # deleting through a mount would reach further than Waydroid
    if grep -qE " (/var/lib/waydroid|$data/waydroid)[/ ]" /proc/self/mountinfo; then
        echo 'Waydroid is still mounted: reboot and run this again' >&2
        exit 1
    fi
    rm -rf /var/lib/waydroid "$data/waydroid"
    rm -f "$data/applications/Waydroid.desktop" "$data/applications"/waydroid.*.desktop
fi

[ ! -x $installer ] || bash $installer --uninstall
rm -rf /var/lib/waydroid-nvidia /var/lib/waydroid/nvidia-source-native-* \\
    /var/lib/waydroid/nvidia-prolapse $dir
[ "\$purge" ] || echo 'Kept, delete by hand if unwanted: /var/lib/waydroid $data/waydroid'
SCRIPT
    [[ -x $installer ]] || install_release "$1"
    as_root waydroid-nvidia-setup "${WAYDROID_OPTIONS[@]}"
    write_root_file "$dir/system" "$(system_state)"
}

android_booted() {
    [[ $(sudo waydroid shell getprop sys.boot_completed 2>/dev/null </dev/null |
        tr -d '\r') == 1 ]]
}

# usage: wait_for WHAT COMMAND...
wait_for() {
    local what=$1 deadline=$((SECONDS + WAYDROID_TIMEOUT))
    shift
    until "$@"; do
        ((SECONDS < deadline)) || die "waydroid-nvidia: timed out waiting for $what"
        sleep 2
    done
}

app_installed() {
    waydroid app list | grep -Fx "packageName: $1" >/dev/null
}

# usage: install_apk FILE PACKAGE
install_apk() {
    log_info "waydroid-nvidia: installing $2"
    waydroid app install "$1"
    wait_for "$2 to be installed" app_installed "$2"
}

# usage: install_microg TMPDIR
install_microg() {
    local assets asset name url digest
    local pattern='^com[.](google[.]android[.]gms|android[.]vending)-[0-9]+[.]apk$'

    if app_installed com.google.android.gms && app_installed com.android.vending; then
        log_ok "microG: already installed"
        return 0
    fi
    assets=$(curl -fsSL "https://api.github.com/repos/$microg_repo/releases/latest" |
        jq -r --arg pattern "$pattern" '.assets[] | select(.name | test($pattern))
            | "\(.name) \(.browser_download_url) \(.digest)"')
    mapfile -t assets <<<"$assets"
    ((${#assets[@]} == 2)) || die "microG: unexpected files in the latest release"

    for asset in "${assets[@]}"; do
        read -r name url digest <<<"$asset"
        curl -fsSL -o "$1/$name" "$url"
        echo "${digest#sha256:}  $1/$name" | sha256sum --check --quiet
        install_apk "$1/$name" "${name%-*}"
    done
}

# usage: install_fdroid PACKAGE TMPDIR
install_fdroid() {
    local package=$1 apk=$2/$1.apk code
    if app_installed "$package"; then
        log_ok "$package: already installed"
        return 0
    fi
    code=$(curl -fsSL "$fdroid/api/v1/packages/$package" | jq -er .suggestedVersionCode)
    curl -fsSL -o "$apk" "$fdroid/repo/${package}_$code.apk"
    install_apk "$apk" "$package"
}

# usage: setup_android TMPDIR
# Boots Android to set its properties and install the apps
setup_android() {
    local prop package

    log_info "waydroid-nvidia: booting Android"
    waydroid session stop &>/dev/null || true
    as_root systemctl restart waydroid-container.service
    waydroid session start >"$1/session.log" 2>&1 &
    # shellcheck disable=SC2064  # expanded now
    trap "waydroid session stop &>/dev/null || true; rm -rf '$1'" EXIT
    # subshell: keeps control on timeout, to show the log before it is removed
    if ! (wait_for "Android to boot" android_booted); then
        cat "$1/session.log" >&2
        die "waydroid-nvidia: Android did not boot"
    fi

    for prop in "${WAYDROID_PROPS[@]}"; do
        waydroid prop set "${prop%%=*}" "${prop#*=}"
    done
    [[ $WAYDROID_MICROG != true ]] || install_microg "$1"
    for package in "${WAYDROID_APPS[@]}"; do
        install_fdroid "$package" "$1"
    done
    write_root_file "$dir/android" "$(android_state)"

    log_info "waydroid-nvidia: open it with 'waydroid show-full-ui'"
    [[ $WAYDROID_MICROG != true ]] ||
        log_info "waydroid-nvidia: then run the microG self-check and grant what is unticked"
}

module_apply() {
    local tmp reason

    if (( DRY_RUN )); then
        log_info "[dry-run] install the latest release of $repo in $dir and set it up"
        log_info "[dry-run] boot Android, then microG=$WAYDROID_MICROG and ${WAYDROID_APPS[*]}"
        return 0
    fi

    tmp=$(mktemp -d)
    # shellcheck disable=SC2064  # expanded now: tmp is local
    trap "rm -rf '$tmp'" EXIT

    if ! system_ready; then
        reason=$(blocker)
        if [[ -n $reason ]]; then
            log_warn "waydroid-nvidia: $reason"
            return 0
        fi
        install_system "$tmp"
    fi

    if [[ -z ${WAYLAND_DISPLAY:-} ]]; then
        log_warn "waydroid-nvidia: run setup again from a Wayland session, for microG and the apps"
        return 0
    fi
    setup_android "$tmp"
}
