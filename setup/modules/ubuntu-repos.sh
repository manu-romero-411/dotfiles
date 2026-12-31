# shellcheck shell=bash
# Ubuntu and Mint: universe, multiverse, restricted and backports, plus i386.

# usage: ubuntu_has WORD
ubuntu_has() {
    grep -qsE "^(Suites:|Components:|deb )[^#]*[[:space:]]$1([[:space:]]|$)" \
        "$APT_DIR/sources.list" "$APT_DIR"/sources.list.d/*.{list,sources}
}

module_check() {
    ubuntu_has universe && ubuntu_has multiverse && ubuntu_has restricted &&
        ubuntu_has "$CODENAME-backports" && i386_ready
}

enable_components() {
    local component
    # Mint already enables all of this in its own files
    [[ $(os_value ID) == ubuntu ]] || return 0
    pkg_installed software-properties-common || pkg_install software-properties-common
    for component in universe multiverse restricted; do
        ubuntu_has "$component" || as_root add-apt-repository -y -c "$component"
    done
    ubuntu_has "$CODENAME-backports" || as_root add-apt-repository -y -p backports
}

module_apply() {
    enable_components
    add_i386
    as_root apt-get update
}
