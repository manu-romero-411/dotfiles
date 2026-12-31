# shellcheck shell=bash
# The repositories every app list counts on.
# Debian: stable with every component and backports, plus i386 on amd64.
# Ubuntu and Mint: universe, multiverse, restricted and backports, plus i386.
# Fedora: RPM Fusion.

debian_mirror=${DEBIAN_MIRROR:-http://ftp.cica.es/debian}
debian_security=${DEBIAN_SECURITY_MIRROR:-http://security.debian.org/debian-security}
debian_file=$APT_DIR/sources.list.d/debian.sources
# an entry of the distribution itself (debian.org, install media or the mirror
# in use), as opposed to a third-party one
mirror_path=${debian_mirror#*://}
mirror_path=${mirror_path%/}
debian_entry="^[[:space:]]*(deb(-src)?|URIs:)[[:space:]].*(//([a-z0-9-]+\.)*debian\.org|cdrom:|//${mirror_path//./\\.}(-security)?/?([[:space:]]|\$))"

debian_sources() {
    local signed=/usr/share/keyrings/debian-archive-keyring.gpg
    cat <<SOURCES
# Written by dotfiles setup
Types: deb deb-src
URIs: $debian_mirror
Suites: $CODENAME $CODENAME-updates $CODENAME-backports
Components: main contrib non-free non-free-firmware
Signed-By: $signed

Types: deb deb-src
URIs: $debian_security
Suites: $CODENAME-security
Components: main contrib non-free non-free-firmware
Signed-By: $signed
SOURCES
}

# Other files that also declare the Debian repositories
debian_duplicates() {
    grep -lsE "$debian_entry" "$APT_DIR/sources.list" "$APT_DIR"/sources.list.d/*.{list,sources} |
        grep -vxF "$debian_file"
}

i386_ready() {
    [[ $ARCH != amd64 ]] || dpkg --print-foreign-architectures | grep -qx i386
}

# usage: ubuntu_has WORD
ubuntu_has() {
    grep -qsE "^(Suites:|Components:|deb )[^#]*[[:space:]]$1([[:space:]]|$)" \
        "$APT_DIR/sources.list" "$APT_DIR"/sources.list.d/*.{list,sources}
}

fusion_installed() {
    pkg_installed rpmfusion-free-release && pkg_installed rpmfusion-nonfree-release
}

module_check() {
    case $DISTRO in
        debian)
            [[ $(cat "$debian_file" 2>/dev/null) == "$(debian_sources)" ]] &&
                [[ -z $(debian_duplicates) ]] && i386_ready
            ;;
        ubuntu)
            ubuntu_has universe && ubuntu_has multiverse && ubuntu_has restricted &&
                ubuntu_has "$CODENAME-backports" && i386_ready
            ;;
        fedora) fusion_installed ;;
    esac
}

apply_debian() {
    local file
    # keep a copy of what is replaced; apt ignores *.bak
    if [[ -f $debian_file && ! -f $debian_file.bak ]]; then
        as_root cp "$debian_file" "$debian_file.bak"
    fi
    while read -r file; do
        [[ -n $file ]] || continue
        log_warn "disabling Debian entries in $file (copy in $file.bak)"
        if [[ $file == *.sources ]]; then
            as_root mv "$file" "$file.bak"
        else
            as_root sed -E -i.bak "s@$debian_entry.*@# &@" "$file"
        fi
    done < <(debian_duplicates)
    write_root_file "$debian_file" "$(debian_sources)"
}

apply_ubuntu() {
    local component
    # Mint already enables all of this in its own files
    [[ $(os_value ID) == ubuntu ]] || return 0
    pkg_installed software-properties-common || pkg_install software-properties-common
    for component in universe multiverse restricted; do
        ubuntu_has "$component" || as_root add-apt-repository -y -c "$component"
    done
    ubuntu_has "$CODENAME-backports" || as_root add-apt-repository -y -p backports
}

module_apply() {
    case $DISTRO in
        debian) apply_debian ;;
        ubuntu) apply_ubuntu ;;
        fedora)
            local fusion=https://mirrors.rpmfusion.org
            as_root dnf install \
                "$fusion/free/fedora/rpmfusion-free-release-$RELEASE.noarch.rpm" \
                "$fusion/nonfree/fedora/rpmfusion-nonfree-release-$RELEASE.noarch.rpm"
            return
            ;;
    esac
    i386_ready || as_root dpkg --add-architecture i386
    as_root apt-get update
}
