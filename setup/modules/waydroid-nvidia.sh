# shellcheck shell=bash
# Waydroid accelerated on NVIDIA (github.com/Shiro836/waydroid-nvidia), then ARM
# translation, microG and apps from F-Droid. The WAYDROID_* values of the machine
# file set it up, and the Android part needs a Wayland session.
# Waydroid does not start after a driver update until its setup runs again:
# running this again does it. To upgrade, run /opt/waydroid-nvidia/uninstall.sh
# and then setup again.

installer_url=https://raw.githubusercontent.com/Shiro836/waydroid-nvidia/main/packaging/install.sh
installer=/usr/lib/waydroid-nvidia/install.sh
arm_repo=https://github.com/casualsnek/waydroid_script
waydroid_cfg=/var/lib/waydroid/waydroid.cfg
microg_repo=microg/GmsCore
fdroid=https://f-droid.org
gh_min=2.49.0 # the first with "gh attestation"
dir=$OPT_DIR/waydroid-nvidia

driver_version() { cat /sys/module/nvidia/version 2>/dev/null; }

# What each part was last done with, to tell when to do it again
system_state() { echo "$(driver_version) ${WAYDROID_OPTIONS[*]}"; }
android_state() { echo "$WAYDROID_MICROG ${WAYDROID_APPS[*]} ${WAYDROID_PROPS[*]}"; }

# The ARM translator Android is set up with
arm_installed() {
    case $(sed -n 's/^ro[.]dalvik[.]vm[.]native[.]bridge *= *//p' "$waydroid_cfg" 2>/dev/null) in
        libndk_translation.so) echo libndk ;;
        libhoudini.so) echo libhoudini ;;
        *) echo none ;;
    esac
}

arm_ready() { [[ -z $WAYDROID_ARM || $(arm_installed) == "$WAYDROID_ARM" ]]; }

system_ready() {
    [[ -x $installer ]] && opt_has_uninstaller waydroid-nvidia &&
        [[ $(cat "$dir/system" 2>/dev/null) == "$(system_state)" ]]
}

module_check() {
    if [[ $DISTRO != debian || $ARCH != amd64 ]]; then
        log_info "waydroid-nvidia: only for Debian on amd64, nothing to do"
        return 0
    fi
    system_ready && arm_ready &&
        [[ $(cat "$dir/android" 2>/dev/null) == "$(android_state)" ]]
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
# The upstream installer, which picks the release by itself
install_release() {
    local tmp=$1 token answer
    curl -fsSL -o "$tmp/install.sh" "$installer_url"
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
        bash "$tmp/install.sh" --no-deps "${WAYDROID_INSTALLER_OPTIONS[@]}"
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

# usage: install_arm TMPDIR
# Puts the WAYDROID_ARM translator in place of the current one, with
# waydroid_script
install_arm() {
    local src=$1/waydroid_script current answer status=0
    current=$(arm_installed)

    git clone --quiet --depth 1 "$arm_repo" "$src"
    if [[ $WAYDROID_REVIEW == true ]]; then
        # ':n' goes to the next file, 'q' quits
        less "$src/main.py" "$src/stuff/general.py" "$src/stuff/ndk.py" \
            "$src/stuff/houdini.py" "$src/tools/helper.py"
        read -rp "Run this waydroid_script as root? [y/N] " answer
        if [[ $answer != [yY] ]]; then
            log_warn "waydroid-nvidia: ARM translation not changed"
            return 0
        fi
    fi

    [[ $current == none ]] || waydroid_script "$src" uninstall "$current" || status=$?
    if [[ $status == 0 && $WAYDROID_ARM != none ]]; then
        waydroid_script "$src" install "$WAYDROID_ARM" || status=$?
    fi
    # root's downloads: the cleanup of TMPDIR could not remove them
    as_root rm -rf "$1/cache"
    ((status == 0)) || die "waydroid-nvidia: waydroid_script failed"
}

# usage: waydroid_script SOURCE_DIR ARGUMENT...
waydroid_script() {
    local src=$1
    shift
    # -B: no root-owned __pycache__ in the clone. -W: its regexes warn on
    # Python 3.12 and later
    as_root env XDG_CACHE_HOME="${src%/*}/cache" \
        python3 -B -W ignore::SyntaxWarning "$src/main.py" "$@"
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

    case $WAYDROID_ARM in
        '' | none | libndk | libhoudini) ;;
        *) die "waydroid-nvidia: WAYDROID_ARM is libndk, libhoudini or none" ;;
    esac

    if (( DRY_RUN )); then
        log_info "[dry-run] run $installer_url and set it up, with uninstall.sh in $dir"
        log_info "[dry-run] ARM translation: ${WAYDROID_ARM:-left as it is}"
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
    arm_ready || install_arm "$tmp"

    if [[ -z ${WAYLAND_DISPLAY:-} ]]; then
        log_warn "waydroid-nvidia: run setup again from a Wayland session, for microG and the apps"
        return 0
    fi
    setup_android "$tmp"
}
