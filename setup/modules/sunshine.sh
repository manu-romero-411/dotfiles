# shellcheck shell=bash
# Starts Sunshine with the desktop session. The package sets up its own udev
# rules, which give the logged-in user the virtual input devices, so nobody is
# added to the input group.

unit=app-dev.lizardbyte.app.Sunshine.service

module_check() {
    if [[ $PM != apt ]]; then
        log_warn "sunshine: no package for $DISTRO, nothing to do"
        return 0
    fi
    systemctl --user is-enabled --quiet "$unit" 2>/dev/null
}

module_apply() {
    if (( DRY_RUN )); then
        log_info "[dry-run] systemctl --user enable $unit"
        return 0
    fi
    systemctl --user enable "$unit"
    log_warn "log in again to start it, then set a password at https://localhost:47990"
}
