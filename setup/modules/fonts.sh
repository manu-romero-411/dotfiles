# shellcheck shell=bash
# Microsoft's core fonts on Fedora, which has no package for them (Debian and
# Ubuntu have ttf-mscorefonts-installer). fonts.sha256 comes from that package.

name=microsoft-core-fonts
fonts_dir=/usr/local/share/fonts/microsoft-core
fonts_url=https://downloads.sourceforge.net/corefonts

module_check() {
    [[ $DISTRO != fedora ]] ||
        { [[ -f $fonts_dir/arial.ttf ]] && opt_has_uninstaller "$name"; }
}

download_fonts() {
    local sum file tmp
    if (( DRY_RUN )); then
        log_info "[dry-run] download Microsoft core fonts to $fonts_dir"
        return 0
    fi
    tmp=$(mktemp -d)
    while read -r sum file; do
        # SourceForge fails now and then: not a reason to stop everything else
        if ! curl -fsSL "$fonts_url/$file" -o "$tmp/$file"; then
            log_warn "cannot download $file"
            rm -rf "$tmp"
            return 0
        fi
        echo "$sum  $tmp/$file" | sha256sum --check --quiet || die "$file: checksum mismatch"
        cabextract -q -L -F '*.ttf' -d "$tmp/ttf" "$tmp/$file"
    done <"$SETUP_DIR/modules/fonts.sha256"
    as_root install -D -m 644 -t "$fonts_dir" "$tmp"/ttf/*.ttf
    as_root fc-cache -f
    rm -rf "$tmp"
}

module_apply() {
    [[ -f $fonts_dir/arial.ttf ]] || download_fonts
    (( DRY_RUN )) || [[ -f $fonts_dir/arial.ttf ]] || return 0
    save_uninstaller "$name" <<SCRIPT
[ "\$(id -u)" -eq 0 ] || exec sudo sh "\$0" "\$@"
rm -rf "$fonts_dir" "$OPT_DIR/$name"
fc-cache -f
SCRIPT
}
