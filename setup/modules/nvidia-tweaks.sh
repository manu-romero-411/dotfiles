# shellcheck shell=bash
# Runs the installer of nvidia-tweaks, as its README says: it works as your user
# and calls sudo itself. To update an installed copy, run it again by hand.

url=https://raw.githubusercontent.com/manu-romero-411/nvidia-tweaks/main/install.sh

module_check() {
    [[ -f /etc/modprobe.d/nvidia-tweaks.conf && -x /usr/local/bin/nvidia-powerd-watch ]]
}

module_apply() {
    pkg_install ca-certificates curl
    if (( DRY_RUN )); then
        log_info "[dry-run] run $url"
        return 0
    fi
    curl -fsSL "$url" | bash
}
