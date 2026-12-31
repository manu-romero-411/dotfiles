# shellcheck shell=bash
# Everything that changes the system goes through here, so --dry-run and sudo
# are handled in one place.

DRY_RUN=${DRY_RUN:-0}
APT_DIR=/etc/apt
FLATHUB_REPO=https://dl.flathub.org/repo/flathub.flatpakrepo

as_root() {
    if (( DRY_RUN )); then
        log_info "[dry-run] sudo $*"
        return 0
    fi
    log_debug "sudo $*"
    sudo "$@"
}

# usage: write_root_file PATH CONTENT
write_root_file() {
    local path=$1 content=$2
    if (( DRY_RUN )); then
        log_info "[dry-run] write $path: $content"
        return 0
    fi
    as_root mkdir -p "$(dirname "$path")"
    printf '%s\n' "$content" | as_root tee "$path" >/dev/null
}

pkg_installed() {
    [[ $(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null) == installed ]]
}

apt_install() {
    local package
    local missing=()
    for package in "$@"; do
        pkg_installed "$package" || missing+=("$package")
    done
    if (( ${#missing[@]} == 0 )); then
        log_ok "packages: already installed"
        return 0
    fi
    as_root apt-get update
    if ! (( DRY_RUN )); then
        # one unknown name would make apt refuse the whole batch
        local available=()
        for package in "${missing[@]}"; do
            if LC_ALL=C apt-cache policy "$package" | grep '^  Candidate: [^(]' >/dev/null; then
                available+=("$package")
            else
                log_warn "not available, skipped: $package"
            fi
        done
        (( ${#available[@]} )) || return 0
        missing=("${available[@]}")
    fi
    log_info "installing: ${missing[*]}"
    # no -y: apt asks before installing dependencies or removing anything
    as_root apt-get install "${missing[@]}"
}

# usage: github_deb_url OWNER/REPO
# URL of the .deb for this architecture in the latest release
github_deb_url() {
    local arch
    arch=$(dpkg --print-architecture)
    curl -fsSL "https://api.github.com/repos/$1/releases/latest" |
        sed -n "s/.*\"browser_download_url\": *\"\([^\"]*[-_]$arch\.deb\)\".*/\1/p" |
        sed -n 1p
}

# usage: deb_install PACKAGE URL|github:OWNER/REPO
# For vendors that publish a .deb and no repository
deb_install() {
    local package=$1 url=$2 dir
    if pkg_installed "$package"; then
        log_ok "$package: already installed"
        return 0
    fi
    if (( DRY_RUN )); then
        log_info "[dry-run] download $url and install $package"
        return 0
    fi
    apt_install ca-certificates curl
    if [[ $url == github:* ]]; then
        url=$(github_deb_url "${url#github:}") || die "cannot query $2"
        [[ -n $url ]] || die "no .deb for this architecture in $2"
    fi
    dir=$(mktemp -d)
    chmod 755 "$dir" # apt reads the file as its own user
    curl -fsSL "$url" -o "$dir/$package.deb" || die "cannot download $url"
    as_root apt-get install "$dir/$package.deb"
    rm -rf "$dir"
}

# usage: flatpak_install APP...
# From Flathub, system-wide
flatpak_install() {
    local app
    local missing=()
    pkg_installed flatpak || apt_install flatpak
    for app in "$@"; do
        flatpak info "$app" &>/dev/null || missing+=("$app")
    done
    if (( ${#missing[@]} == 0 )); then
        log_ok "flatpaks: already installed"
        return 0
    fi
    as_root flatpak remote-add --if-not-exists flathub "$FLATHUB_REPO"
    log_info "installing: ${missing[*]}"
    as_root flatpak install flathub "${missing[@]}"
}

# usage: flatpak_allow APP [PATH...]
# Lets the sandbox of APP reach these paths, for this user only. "home" is the
# whole home directory.
flatpak_allow() {
    local app=$1 path
    local options=()
    shift
    (( $# )) || return 0
    for path in "$@"; do
        options+=("--filesystem=$path")
    done
    if (( DRY_RUN )); then
        log_info "[dry-run] flatpak override --user ${options[*]} $app"
        return 0
    fi
    log_info "$app: access to $*"
    flatpak override --user "${options[@]}" "$app"
}

# usage: repo_configured NAME URI_WITHOUT_SCHEME
# True when this repository is already set up, under this name or any other:
# two entries for one URI with different keys break apt.
repo_configured() {
    local dir=$APT_DIR/sources.list.d
    [[ -e $dir/$1.list || -e $dir/$1.sources ]] ||
        grep -qsE "^[^#]*//$2/?([[:space:]]|$)" "$APT_DIR/sources.list" "$dir"/*.{list,sources}
}

# usage: install_key URL PATH
install_key() {
    local url=$1 path=$2 tmp
    if (( DRY_RUN )); then
        log_info "[dry-run] download $url to $path"
        return 0
    fi
    tmp=$(mktemp)
    curl -fsSL "$url" -o "$tmp" || die "cannot download $url"
    # a .gpg keyring must be binary, and vendors often publish armored keys
    if [[ $path == *.gpg ]] && grep -q 'BEGIN PGP' "$tmp"; then
        gpg --dearmor <"$tmp" >"$tmp.bin"
        mv "$tmp.bin" "$tmp"
    fi
    as_root install -D -m 644 "$tmp" "$path"
    rm -f "$tmp"
}

# usage: add_repo FILE.sources
# The file is installed as it is, with @CODENAME@ replaced by the Debian
# release. Its "# Key:" line says where the Signed-By keyring comes from. A
# FILE.pref next to it is installed as the apt pinning of the repository.
add_repo() {
    local file=$1 name content key_url keyring uri codename
    name=$(basename "$file" .sources)
    codename=$(. /etc/os-release && echo "$VERSION_CODENAME")
    content=$(sed "s/@CODENAME@/$codename/" "$file")
    key_url=$(sed -n 's/^# Key: *//p' <<<"$content")
    keyring=$(sed -n 's/^Signed-By: *//p' <<<"$content")
    uri=$(sed -n 's|^URIs: *[a-z]*://||p' <<<"$content")
    uri=${uri%/}
    [[ -n $key_url && -n $keyring && -n $uri ]] ||
        die "$file: '# Key:', 'URIs:' and 'Signed-By:' are required"

    if repo_configured "$name" "$uri"; then
        log_ok "repository $name: already configured"
        return 0
    fi
    log_info "adding repository: $name"
    apt_install ca-certificates curl gpg
    install_key "$key_url" "$keyring"
    if [[ -f ${file%.sources}.pref ]]; then
        write_root_file "$APT_DIR/preferences.d/$name" "$(<"${file%.sources}.pref")"
    fi
    write_root_file "$APT_DIR/sources.list.d/$name.sources" "$content"
}
