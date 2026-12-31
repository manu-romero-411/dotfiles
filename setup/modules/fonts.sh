# shellcheck shell=bash
# Microsoft's core fonts on Fedora, which has no package for them (Debian and
# Ubuntu have ttf-mscorefonts-installer). fonts.sha256 comes from that package.

fonts_dir=/usr/local/share/fonts/microsoft-core
fonts_url=https://downloads.sourceforge.net/corefonts

module_check() { [[ $DISTRO != fedora || -f $fonts_dir/arial.ttf ]]; }

module_apply() {
    local sum name tmp
    if (( DRY_RUN )); then
        log_info "[dry-run] download Microsoft core fonts to $fonts_dir"
        return 0
    fi
    tmp=$(mktemp -d)
    while read -r sum name; do
        # SourceForge fails now and then: not a reason to stop everything else
        if ! curl -fsSL "$fonts_url/$name" -o "$tmp/$name"; then
            log_warn "cannot download $name"
            rm -rf "$tmp"
            return 0
        fi
        echo "$sum  $tmp/$name" | sha256sum --check --quiet || die "$name: checksum mismatch"
        cabextract -q -L -F '*.ttf' -d "$tmp/ttf" "$tmp/$name"
    done <"$SETUP_DIR/modules/fonts.sha256"
    as_root install -D -m 644 -t "$fonts_dir" "$tmp"/ttf/*.ttf
    as_root fc-cache -f
    rm -rf "$tmp"
}
