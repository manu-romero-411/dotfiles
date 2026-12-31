# shellcheck shell=bash
# Kernel parameters. Debian 13 ignores /etc/sysctl.conf, so use a drop-in file.

file=/etc/sysctl.d/90-dotfiles.conf
content="vm.swappiness=${SWAPPINESS:-}"

module_check() {
    if [[ -z ${SWAPPINESS:-} ]]; then
        log_debug "sysctl: no SWAPPINESS in the host file, nothing to do"
        return 0
    fi
    [[ $(cat "$file" 2>/dev/null) == "$content" ]]
}

module_apply() {
    write_root_file "$file" "$content"
    as_root sysctl --system >/dev/null
}
