# shellcheck shell=bash
# Runs the installer of Retrobox, as its README says, with RETROBOX_OPTIONS from
# the machine file (--user by default: in ~/.local/lib/retrobox). See the other
# options in docs/install.md of retrobox-core. Update with: retrobox --update

url=https://retroboxproject.github.io/install.sh
# Not /opt/retrobox: each update of Retrobox replaces that folder
name=retrobox-setup

# Any installation counts, for this user or for all of them
installed() {
    local dir
    for dir in "$HOME/.local/lib" /opt /var/opt; do
        [[ ! -f $dir/retrobox/.install-manifest ]] || return 0
    done
    return 1
}

module_check() { installed && opt_has_uninstaller "$name"; }

module_apply() {
    local options=("${RETROBOX_OPTIONS[@]}")
    # its only question with --user: udev rules, input group and MangoHud
    if (( ASSUME_YES )) && [[ " ${options[*]} " == *" --user "* ]]; then
        options+=(--system-setup)
    fi
    if ! installed; then
        pkg_install ca-certificates curl
        if (( DRY_RUN )); then
            log_info "[dry-run] run $url ${options[*]}"
        else
            curl -fsSL "$url" | bash -s -- "${options[@]}"
        fi
    fi
    save_uninstaller "$name" <<SCRIPT
[ "\$(id -u)" -ne 0 ] || { echo "run it as your user, it asks for the password itself" >&2; exit 1; }
# the installer of each installation knows how to remove it, and what to ask
for dir in "\$HOME/.local/lib" /opt /var/opt; do
    [ ! -f "\$dir/retrobox/.install-manifest" ] ||
        bash "\$dir/retrobox/install.sh" --uninstall || exit
done
sudo rm -rf "$OPT_DIR/$name"
SCRIPT
}
