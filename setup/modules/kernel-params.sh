# shellcheck shell=bash
# Extra kernel command line parameters: KERNEL_PARAMS in the host file.
# apt: a drop-in that appends to /etc/default/grub. dnf: grubby, which only
# adds: a parameter removed from the host file has to be removed by hand.

file=/etc/default/grub.d/90-dotfiles.cfg
content="GRUB_CMDLINE_LINUX_DEFAULT=\"\$GRUB_CMDLINE_LINUX_DEFAULT ${KERNEL_PARAMS[*]}\""
# where module_check looks on Fedora: what grubby wrote, or what already booted
fedora_cmdlines=(/etc/default/grub /proc/cmdline)

module_check() {
    local param
    if (( ${#KERNEL_PARAMS[@]} == 0 )); then
        log_debug "kernel-params: no KERNEL_PARAMS in the host file, nothing to do"
        return 0
    fi
    if [[ $PM == apt ]]; then
        [[ $(cat "$file" 2>/dev/null) == "$content" ]]
        return
    fi
    for param in "${KERNEL_PARAMS[@]}"; do
        grep -qswF -- "$param" "${fedora_cmdlines[@]}" || return 1
    done
}

module_apply() {
    if [[ $PM == dnf ]]; then
        as_root grubby --update-kernel=ALL --args="${KERNEL_PARAMS[*]}"
    else
        write_root_file "$file" "$content"
        # without this, a failed update would look applied on the next run
        as_root update-grub || {
            as_root rm -f "$file"
            die "kernel-params: update-grub failed"
        }
    fi
    log_warn "kernel-params: reboot to use them"
}
