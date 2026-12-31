# shellcheck shell=bash
# ntsync (Linux 6.14 or newer) speeds up Proton and the Wine builds that use it,
# but nothing loads the module by itself.

module_check() {
    grep -qsx ntsync /etc/modules-load.d/*.conf /usr/lib/modules-load.d/*.conf
}

module_apply() {
    # modinfo is in /usr/sbin, which is not in the PATH of users on Debian
    if ! PATH=$PATH:/usr/sbin modinfo ntsync &>/dev/null; then
        log_warn "this kernel has no ntsync: boot a newer one and run setup again"
        return 0
    fi
    write_root_file /etc/modules-load.d/ntsync.conf ntsync
    as_root modprobe ntsync
}
