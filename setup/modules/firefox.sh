# shellcheck shell=bash
# Ubuntu installs Firefox as a snap behind a transitional package: replace it
# with Mozilla's. The snap is left alone, since removing it deletes its profile.

firefox_is_snap() {
    dpkg-query -W -f='${Version}' firefox 2>/dev/null | grep -q snap
}

module_check() { [[ $DISTRO != ubuntu ]] || ! firefox_is_snap; }

module_apply() {
    as_root apt-get install --allow-downgrades firefox
    log_warn "move your profile out of the snap, then: sudo snap remove firefox"
}
