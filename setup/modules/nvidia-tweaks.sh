# shellcheck shell=bash
# Runs the installer of nvidia-tweaks, as its README says: it works as your user
# and calls sudo itself. To update an installed copy, run it again by hand.
# A copy of the installer stays in /opt, to uninstall with it.

url=https://raw.githubusercontent.com/manu-romero-411/nvidia-tweaks/main/install.sh
dir=$OPT_DIR/nvidia-tweaks

installed() {
    [[ -f /etc/modprobe.d/nvidia-tweaks.conf && -x /usr/local/bin/nvidia-powerd-watch ]]
}

module_check() { installed && opt_has_uninstaller nvidia-tweaks; }

module_apply() {
    local tmp
    pkg_install ca-certificates curl
    if (( DRY_RUN )); then
        installed || log_info "[dry-run] run $url"
        log_info "[dry-run] save the installer and uninstall.sh in $dir"
        return 0
    fi
    # piped, so it downloads the rest of the repository by itself
    installed || curl -fsSL "$url" | bash
    tmp=$(mktemp)
    curl -fsSL "$url" -o "$tmp"
    as_root install -D -m 755 "$tmp" "$dir/install.sh"
    rm -f "$tmp"
    save_uninstaller nvidia-tweaks <<SCRIPT
[ "\$(id -u)" -ne 0 ] || { echo "run it as your user, it calls sudo itself" >&2; exit 1; }
bash "$dir/install.sh" uninstall && sudo rm -rf "$dir"
SCRIPT
}
