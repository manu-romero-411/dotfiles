# shellcheck shell=bash
# DKMS can only build the driver for the running kernel if its headers are
# there. linux-headers-amd64 may belong to another kernel, such as when the
# running one comes from backports, and the next boot would have no display.

headers=linux-headers-$(uname -r)

module_check() {
    [[ $DISTRO == debian && $ARCH == amd64 ]] || return 0
    pkg_installed "$headers"
}

module_apply() {
    pkg_install "$headers"
    log_warn "nvidia-driver: reboot to use it"
}
