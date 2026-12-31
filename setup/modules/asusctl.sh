# shellcheck shell=bash
# asusctl, its daemon and ROG Control Center, built from the latest release:
# Debian does not package them. asus.list has what the build needs.
# Programs, units and udev rules go to /usr/local; the data stays in /usr/share,
# where upstream has its path written into the programs.
# To upgrade, run /opt/asusctl/uninstall.sh and then setup again.

repo=https://github.com/OpenGamingCollective/asusctl.git
dir=$OPT_DIR/asusctl

module_check() {
    if [[ $DISTRO != debian ]] || ! grep -qs '^ASUS' /sys/class/dmi/id/sys_vendor; then
        log_info "asusctl: only for ASUS laptops with Debian, nothing to do"
        return 0
    fi
    [[ -x $LOCAL_DIR/bin/asusd ]] && opt_has_uninstaller asusctl
}

# usage: build TAG TMPDIR
# Leaves in TMPDIR/stage what "make install" would put in /
build() {
    local tag=$1 tmp=$2
    local target=$2/src/target
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$tag" "$repo" "$tmp/src"
    # Debian's cargo, also where rustup comes first in the PATH
    PATH=/usr/bin:$PATH CARGO_TARGET_DIR=$target make -C "$tmp/src" all
    PATH=/usr/bin:$PATH CARGO_TARGET_DIR=$target make -C "$tmp/src" install DESTDIR="$tmp/stage" \
        bindir="$LOCAL_DIR/bin" libdir="$LOCAL_DIR/lib"
    # the units name /usr/bin, and D-Bus reads no policies from /usr/local
    sed -i "s|=/usr/bin/|=$LOCAL_DIR/bin/|" "$tmp/stage$LOCAL_DIR"/lib/systemd/system/*.service
    mkdir -p "$tmp/stage/etc/dbus-1/system.d"
    mv "$tmp/stage/usr/share/dbus-1/system.d/asusd.conf" "$tmp/stage/etc/dbus-1/system.d/"
}

module_apply() {
    local tag tmp
    # it would share /usr/share with this one: removing it later would break this
    if [[ -e /usr/bin/asusd ]]; then
        log_warn "asusctl: there is another one in /usr/bin, remove it first"
        return 0
    fi
    if (( DRY_RUN )); then
        log_info "[dry-run] build the latest release of $repo and install it"
        return 0
    fi

    tag=$(git ls-remote --tags --refs "$repo" |
        sed -n 's|.*refs/tags/\([0-9][0-9.]*\)$|\1|p' | sort -V | tail -n 1)
    [[ -n $tag ]] || die "asusctl: no release found in $repo"
    # not /tmp: it lives in RAM on Debian and the build takes over 2 GB
    tmp=$(mktemp -d -p /var/tmp)
    # also when the build fails: this runs in the subshell of the module
    # shellcheck disable=SC2064  # expanded now: tmp is local
    trap "rm -rf '$tmp'" EXIT
    log_info "asusctl: building $tag, it takes several minutes"
    build "$tag" "$tmp"

    # the uninstaller goes first, so a failed install can be removed or retried
    save_uninstaller asusctl <<SCRIPT
[ "\$(id -u)" -eq 0 ] || exec sudo sh "\$0" "\$@"
systemctl stop asus-shutdown.service asusd.service
cd / && while IFS= read -r file; do rm -f -- "\$file"; done <"$dir/files"
rm -rf /usr/share/asusd /usr/share/asusctl /usr/share/rog-gui "$dir"
systemctl daemon-reload
udevadm control --reload
echo 'Kept, delete by hand if unwanted: /etc/asusd'
SCRIPT
    # the list of what is installed, for the uninstaller
    (cd "$tmp/stage" && find . ! -type d -printf '%P\n') >"$tmp/files"
    as_root install -m 644 "$tmp/files" "$dir/files"
    # only the files, so existing folders keep their owner and permissions
    tar -C "$tmp/stage" --verbatim-files-from -T "$tmp/files" -cf - |
        as_root tar -C / --no-same-owner --keep-directory-symlink -xf -

    as_root systemctl daemon-reload
    as_root systemctl reload dbus.service
    as_root udevadm control --reload
    as_root systemctl restart asusd.service asus-shutdown.service ||
        log_warn "asusctl: the services did not start, reboot and check them"
}
