# shellcheck shell=bash
# Fedora ships a cut-down ffmpeg: replace it with the one from RPM Fusion.

module_check() { [[ $DISTRO != fedora ]] || pkg_installed ffmpeg; }

module_apply() {
    if pkg_installed ffmpeg-free; then
        as_root dnf swap ffmpeg-free ffmpeg --allowerasing
    else
        pkg_install ffmpeg
    fi
}
