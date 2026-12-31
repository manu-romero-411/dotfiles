# shellcheck shell=bash
# Apps that no package manager knows about. The app and its icon go to
# /opt/NAME, with an uninstall.sh; its command and menu entry to /usr/local.

OPT_DIR=/opt
LOCAL_DIR=/usr/local

opt_installed() { [[ -x $LOCAL_DIR/bin/$1 && -f $OPT_DIR/$1/uninstall.sh ]]; }

opt_has_uninstaller() { [[ -f $OPT_DIR/$1/uninstall.sh ]]; }

# usage: save_uninstaller NAME <<SCRIPT
# For modules that install something the package manager does not know about:
# saves the commands on stdin as /opt/NAME/uninstall.sh
save_uninstaller() {
    local name=$1 tmp
    tmp=$(mktemp)
    {
        printf '#!/bin/sh\n# Written by dotfiles setup: removes %s\n' "$name"
        cat
    } >"$tmp"
    as_root install -D -m 755 "$tmp" "$OPT_DIR/$name/uninstall.sh"
    rm -f "$tmp"
}

# True when something that setup did not create is in the way
opt_foreign() {
    local dir=$OPT_DIR/$1 bin=$LOCAL_DIR/bin/$1
    [[ -e $dir && ! -f $dir/uninstall.sh ]] && return 0
    [[ -e $bin && $(readlink "$bin") != "$dir"/* ]]
}

# usage: appimage_url github:OWNER/REPO|URL
# For GitHub, the newest AppImage of this architecture. Some releases ship no
# installer, so older ones are searched when the latest has none.
appimage_url() {
    local source=$1 query url filter=(-E 'arm64|aarch64')
    [[ $source == github:* ]] || {
        echo "$source"
        return
    }
    [[ $ARCH == arm64 ]] || filter=(-vE 'arm64|aarch64|armv')
    for query in /latest '?per_page=20'; do
        url=$(github_assets "${source#github:}" "$query" |
            grep '\.AppImage$' | grep "${filter[@]}" | sed -n 1p)
        [[ -z $url ]] || break
    done
    [[ -n $url ]] && echo "$url"
}

# usage: opt_icon TREE NAME_PATTERN...
# Icon shipped by the app, for the first pattern that has one: scalable, else
# the biggest bitmap
opt_icon() {
    local tree=$1 pattern file
    shift
    for pattern in "$@"; do
        file=$(find -L "$tree" -type f -name "$pattern.svg" | sed -n 1p)
        [[ -n $file ]] || file=$(find -L "$tree" -type f -name "$pattern.png" -printf '%s %p\n' |
            sort -rn | sed -n '1s/^[0-9]* //p')
        [[ -z $file ]] || break
    done
    echo "$file"
}

# usage: opt_uninstaller NAME
opt_uninstaller() {
    local name=$1 kept
    kept=$(item_entries "$name" | sed -n 's/^userdata //p')
    cat <<SCRIPT
#!/bin/sh
# Written by dotfiles setup: removes $name. Files in your home are kept.
[ "\$(id -u)" -eq 0 ] || exec sudo sh "\$0" "\$@"
rm -f "$LOCAL_DIR/bin/$name" "$LOCAL_DIR/share/applications/$name.desktop"
rm -rf "${OPT_DIR:?}/${name:?}"
SCRIPT
    [[ -z $kept ]] ||
        printf "echo 'Kept in your home, delete by hand if unwanted: %s'\n" "$kept"
}

# usage: opt_entry NAME TREE ICON
# Menu entry: the one the app ships, pointing at our command and icon
opt_entry() {
    local name=$1 tree=$2 icon=$3 file
    file=$(find "$tree" -maxdepth 2 -name '*.desktop' | sed -n 1p)
    if [[ -n $file ]]; then
        cat "$file"
    else
        printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s %%U\nIcon=%s\nTerminal=false\n' \
            "$(item_title "$name")" "$name" "$name"
    fi | sed -e "s|^Exec=[^ ]*|Exec=$LOCAL_DIR/bin/$name|" -e 's| --no-sandbox||' \
        -e "s|^Icon=.*|Icon=$icon|" -e '/^TryExec=/d' -e '/^X-AppImage-/d'
}

# usage: opt_menu NAME TREE TMPDIR
# Icon next to the app, and the menu entry
opt_menu() {
    local name=$1 tree=$2 tmp=$3 key file icon=$1
    # ours from icons/ if there is one, else what the app ships
    file=$SETUP_DIR/icons/$name.svg
    if [[ ! -f $file ]]; then
        key=$(find "$tree" -maxdepth 2 -name '*.desktop' -exec sed -n 's/^Icon=//p' {} + |
            sed -n 1p)
        file=$(opt_icon "$tree" "${key:-$name}" "$name" "*${name##*-}*")
    fi
    if [[ -n $file ]]; then
        icon=$OPT_DIR/$name/$name.${file##*.}
        as_root install -m 644 "$file" "$icon"
    fi
    [[ $file == *.svg ]] || log_warn "$name: no SVG icon, add icons/$name.svg"
    opt_entry "$name" "$tree" "$icon" >"$tmp/entry"
    as_root install -m 644 "$tmp/entry" "$LOCAL_DIR/share/applications/$name.desktop"
    ! command -v update-desktop-database >/dev/null ||
        as_root update-desktop-database "$LOCAL_DIR/share/applications"
}

# usage: opt_install NAME appimage SOURCE
#        opt_install NAME tarball URL EXECUTABLE_INSIDE
#        opt_install NAME cli URL|github:OWNER/REPO [EXECUTABLE_INSIDE]
# A cli is a tarball without menu entry or icon; from GitHub, the Linux one of
# this architecture in the latest release.
opt_install() {
    local name=$1 kind=$2 source=$3 exec=${4:-$1}
    local dir=$OPT_DIR/$name url=$3 tmp tree
    [[ $kind != appimage ]] || exec=$name.AppImage
    if opt_installed "$name"; then
        log_ok "$name: already installed"
        return 0
    fi
    if opt_foreign "$name"; then
        log_warn "$name: $dir or $LOCAL_DIR/bin/$name was not made by setup, skipped"
        return 0
    fi
    if (( DRY_RUN )); then
        log_info "[dry-run] download $source and install it in $dir"
        return 0
    fi

    pkg_install ca-certificates curl
    if [[ $kind == appimage ]]; then
        url=$(appimage_url "$source") || die "no AppImage for $ARCH in $source"
    elif [[ $source == github:* ]]; then
        url=$(github_asset_url "${source#github:}" "$(uname -m).*linux.*\.tar\.gz") || url=
        [[ -n $url ]] || die "nothing for this architecture in $source"
    fi
    # not /tmp: it lives in RAM on Debian and these are big
    tmp=$(mktemp -d -p /var/tmp)
    tree=$tmp/tree
    mkdir "$tree"
    log_info "$name: downloading $url"
    curl -fL --progress-bar "$url" -o "$tmp/download" || die "cannot download $url"
    if [[ $kind == appimage ]]; then
        # unpacked only to take the menu entry and the icon out of it
        chmod +x "$tmp/download"
        (cd "$tree" && "$tmp/download" --appimage-extract >/dev/null) ||
            die "$name: cannot unpack the AppImage"
        tree=$tree/squashfs-root
    else
        tar -xzf "$tmp/download" -C "$tree" --strip-components=1
        [[ -x $tree/$exec ]] || die "$name: no $exec in $url"
    fi

    # the uninstaller goes first, so a failed install can be removed or retried
    opt_uninstaller "$name" >"$tmp/uninstall.sh"
    as_root mkdir -p "$dir" "$LOCAL_DIR/bin" "$LOCAL_DIR/share/applications"
    as_root install -m 755 "$tmp/uninstall.sh" "$dir/uninstall.sh"
    if [[ $kind == appimage ]]; then
        as_root install -m 755 "$tmp/download" "$dir/$exec"
    else
        as_root cp -R "$tree/." "$dir"
    fi
    as_root chmod -R u+rwX,go+rX "$dir"

    [[ $kind == cli ]] || opt_menu "$name" "$tree" "$tmp"
    # last: opt_installed looks for it
    as_root ln -sfn "$dir/$exec" "$LOCAL_DIR/bin/$name"
    rm -rf "${tmp:?}"

    if [[ $kind == appimage &&
        $(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null) == 1 ]]; then
        log_warn "$name: AppArmor restricts user namespaces here, it may not start"
    fi
    log_ok "$name: installed (remove it with $dir/uninstall.sh)"
}
