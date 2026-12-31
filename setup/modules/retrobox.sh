# shellcheck shell=bash
# Runs the installer of Retrobox, as its README says, with RETROBOX_OPTIONS from
# the machine file (--user by default: in ~/.local/lib/retrobox). See the other
# options in docs/install.md of retrobox-core. Update with: retrobox --update

url=https://retroboxproject.github.io/install.sh

# Any installation counts, for this user or for all of them
module_check() {
    local dir
    for dir in "$HOME/.local/lib" /opt /var/opt; do
        [[ ! -f $dir/retrobox/.install-manifest ]] || return 0
    done
    return 1
}

module_apply() {
    pkg_install ca-certificates curl
    if (( DRY_RUN )); then
        log_info "[dry-run] run $url ${RETROBOX_OPTIONS[*]}"
        return 0
    fi
    curl -fsSL "$url" | bash -s -- "${RETROBOX_OPTIONS[@]}"
}
