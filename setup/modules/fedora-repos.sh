# shellcheck shell=bash
# RPM Fusion, free and nonfree.

module_check() {
    pkg_installed rpmfusion-free-release && pkg_installed rpmfusion-nonfree-release
}

module_apply() {
    local fusion=https://mirrors.rpmfusion.org
    as_root dnf install \
        "$fusion/free/fedora/rpmfusion-free-release-$RELEASE.noarch.rpm" \
        "$fusion/nonfree/fedora/rpmfusion-nonfree-release-$RELEASE.noarch.rpm"
}
