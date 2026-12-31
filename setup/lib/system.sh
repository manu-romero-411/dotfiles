# shellcheck shell=bash
# Everything that changes the system goes through here, so --dry-run and sudo
# are handled in one place.

DRY_RUN=${DRY_RUN:-0}

as_root() {
    if (( DRY_RUN )); then
        log_info "[dry-run] sudo $*"
        return 0
    fi
    log_debug "sudo $*"
    sudo "$@"
}

# usage: write_root_file PATH CONTENT
write_root_file() {
    local path=$1 content=$2
    if (( DRY_RUN )); then
        log_info "[dry-run] write $path: $content"
        return 0
    fi
    as_root mkdir -p "$(dirname "$path")"
    printf '%s\n' "$content" | as_root tee "$path" >/dev/null
}

pkg_installed() {
    [[ $(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null) == installed ]]
}

apt_install() {
    local package
    local missing=()
    for package in "$@"; do
        pkg_installed "$package" || missing+=("$package")
    done
    if (( ${#missing[@]} == 0 )); then
        log_ok "packages: already installed"
        return 0
    fi
    log_info "installing: ${missing[*]}"
    as_root apt-get update
    as_root apt-get install -y "${missing[@]}"
}
