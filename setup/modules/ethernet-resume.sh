# shellcheck shell=bash
# Some network cards come back dead from suspend: a systemd sleep hook reloads
# the driver named by ETHERNET_RELOAD_MODULE in the host file.

file=/usr/lib/systemd/system-sleep/90-dotfiles-ethernet
content="#!/bin/sh
# Installed by dotfiles setup
[ \"\$1\" = post ] || exit 0
modprobe -r ${ETHERNET_RELOAD_MODULE:-} && modprobe ${ETHERNET_RELOAD_MODULE:-}"

module_check() {
    if [[ -z ${ETHERNET_RELOAD_MODULE:-} ]]; then
        log_debug "ethernet-resume: no ETHERNET_RELOAD_MODULE in the host file, nothing to do"
        return 0
    fi
    [[ -x $file && $(cat "$file" 2>/dev/null) == "$content" ]]
}

module_apply() {
    write_root_file "$file" "$content"
    as_root chmod 755 "$file"
}
