# shellcheck shell=bash
# Everything that changes the system goes through here, so --dry-run, sudo and
# the differences between distributions are handled in one place.

DRY_RUN=${DRY_RUN:-0}
# Answer yes to the package managers and to setup's own questions. setup --ask,
# or ASSUME_YES=0, brings the questions back.
ASSUME_YES=${ASSUME_YES:-1}
OS_RELEASE=${OS_RELEASE:-/etc/os-release}
APT_DIR=/etc/apt
DNF_REPO_DIR=/etc/yum.repos.d
FLATHUB_REPO=https://dl.flathub.org/repo/flathub.flatpakrepo

# usage: os_value KEY
os_value() {
    # shellcheck source=/dev/null
    (. "$OS_RELEASE" && echo "${!1:-}")
}

# Sets DISTRO (debian, ubuntu, fedora), PM, ARCH (amd64, arm64), CODENAME and
# RELEASE. Anything but the reference distributions is refused.
detect_system() {
    local id
    id=$(os_value ID)
    CODENAME=$(os_value VERSION_CODENAME)
    case $id in
        debian) DISTRO=debian PM=apt ;;
        ubuntu) DISTRO=ubuntu PM=apt ;;
        linuxmint)
            DISTRO=ubuntu PM=apt
            CODENAME=$(os_value UBUNTU_CODENAME)
            [[ -n $CODENAME ]] || die "unsupported distribution: LMDE"
            ;;
        fedora | fedora-asahi-remix) DISTRO=fedora PM=dnf ;;
        *) die "unsupported distribution: $id (only Debian, Ubuntu, Mint and Fedora)" ;;
    esac
    RELEASE=$(os_value VERSION_ID)
    case $(uname -m) in
        x86_64) ARCH=amd64 ;;
        aarch64) ARCH=arm64 ;;
        *) die "unsupported architecture: $(uname -m)" ;;
    esac
}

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

# usage: apt_get ARGUMENT...
# Without questions, changed configuration files are kept, and apt stops rather
# than remove a package: that one is for you to see, with --ask.
apt_get() {
    if (( ! ASSUME_YES )); then
        as_root apt-get "$@"
        return
    fi
    as_root env DEBIAN_FRONTEND=noninteractive APT_LISTCHANGES_FRONTEND=none \
        apt-get -y --no-remove \
        -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold \
        "$@" && return
    log_error "apt failed. If it had to remove packages, run setup again with --ask"
    return 1
}

# usage: dnf_run ARGUMENT...
dnf_run() {
    local yes=()
    (( ! ASSUME_YES )) || yes=(-y)
    as_root dnf "${yes[@]}" "$@"
}

# Answers debconf.conf before apt gets to ask
preseed_debconf() {
    (( ASSUME_YES )) && [[ $PM == apt ]] || return 0
    as_root debconf-set-selections "$SETUP_DIR/debconf.conf"
}

# Asks for the sudo password once and keeps it fresh until setup ends, so a long
# build does not stop to ask again
keep_sudo() {
    (( ASSUME_YES && ! DRY_RUN )) || return 0
    sudo -v
    # no output of its own: it would hold open a pipe that setup writes to
    while kill -0 $$ 2>/dev/null; do
        sudo -n -v || break
        sleep 60
    done >/dev/null 2>&1 &
    # shellcheck disable=SC2064  # expanded now: the loop of this run
    trap "kill $! 2>/dev/null || true" EXIT
}

# usage: pkg_installed PACKAGE[:ARCH]
pkg_installed() {
    local arch=$ARCH
    [[ $1 != *:* ]] || arch=${1#*:}
    case $PM in
        # one line for each architecture it is installed for
        apt) dpkg-query -W -f='${db:Status-Status} ${Architecture}\n' "$1" 2>/dev/null |
            grep -xE "installed ($arch|all)" >/dev/null ;;
        dnf) rpm -q "$1" &>/dev/null ;;
    esac
}

# usage: pkg_install PACKAGE...
pkg_install() {
    local package
    local missing=()
    for package in "$@"; do
        pkg_installed "$package" || missing+=("$package")
    done
    if (( ${#missing[@]} == 0 )); then
        log_ok "packages: already installed"
        return 0
    fi

    if [[ $PM == dnf ]]; then
        log_info "installing: ${missing[*]}"
        dnf_run install --skip-unavailable "${missing[@]}"
        return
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
    apt_get install "${missing[@]}"
}

# usage: backports_install PACKAGE...
# The version in CODENAME-backports, also over one already installed from stable
backports_install() {
    local package policy installed candidate
    local suite=$CODENAME-backports
    local wanted=() available=()
    for package in "$@"; do
        # fails while the backports are not configured yet: then it is wanted
        policy=$(LC_ALL=C apt-cache policy -t "$suite" "$package" 2>/dev/null) || policy=
        installed=$(sed -n 's/^  Installed: //p' <<<"$policy")
        candidate=$(sed -n 's/^  Candidate: //p' <<<"$policy")
        [[ -n $installed && $installed == "$candidate" ]] || wanted+=("$package")
    done
    if (( ${#wanted[@]} == 0 )); then
        log_ok "backports: already installed"
        return 0
    fi

    as_root apt-get update
    if ! (( DRY_RUN )); then
        for package in "${wanted[@]}"; do
            if LC_ALL=C apt-cache policy -t "$suite" "$package" | grep '^  Candidate: [^(]' >/dev/null; then
                available+=("$package")
            else
                log_warn "not available, skipped: $package"
            fi
        done
        (( ${#available[@]} )) || return 0
        wanted=("${available[@]}")
    fi
    log_info "installing from $suite: ${wanted[*]}"
    apt_get install -t "$suite" "${wanted[@]}"
}

i386_ready() {
    [[ $ARCH != amd64 ]] || dpkg --print-foreign-architectures | grep -qx i386
}

add_i386() {
    i386_ready || as_root dpkg --add-architecture i386
}

# usage: github_assets OWNER/REPO [QUERY]
# Download URLs of the latest release, or of the releases QUERY asks for
github_assets() {
    curl -fsSL "https://api.github.com/repos/$1/releases${2:-/latest}" |
        sed -n 's/.*"browser_download_url": *"\([^"]*\)".*/\1/p'
}

# usage: github_asset_url OWNER/REPO SUFFIX_REGEX
# URL of the matching file in the latest release
github_asset_url() {
    github_assets "$1" | grep -- "$2\$" | sed -n 1p
}

# usage: remote_install PACKAGE URL|github:OWNER/REPO
# For vendors that publish a .deb or .rpm and no repository
remote_install() {
    local package=$1 source=$2 url=$2 format suffix dir status=0
    if pkg_installed "$package"; then
        log_ok "$package: already installed"
        return 0
    fi
    if (( DRY_RUN )); then
        log_info "[dry-run] download $source and install $package"
        return 0
    fi
    pkg_install ca-certificates curl
    case $PM in
        apt) format=deb suffix="[-_]$ARCH\.deb" ;;
        dnf) format=rpm suffix="[-_]$(uname -m)\.rpm" ;;
    esac
    if [[ $source == github:* ]]; then
        url=$(github_asset_url "${source#github:}" "$suffix") || die "cannot query $source"
        [[ -n $url ]] || die "nothing for this architecture in $source"
    fi
    # not /tmp: it lives in RAM on Debian and these are big
    dir=$(mktemp -d -p /var/tmp)
    chmod 755 "$dir" # apt reads the file as its own user
    if ! curl -fsSL "$url" -o "$dir/$package.$format"; then
        rm -rf "$dir"
        die "cannot download $url"
    fi
    case $PM in
        apt) apt_get install "$dir/$package.$format" || status=$? ;;
        dnf) dnf_run install "$dir/$package.$format" || status=$? ;;
    esac
    # also when the install failed, so the download does not stay behind
    rm -rf "$dir"
    return "$status"
}

# usage: flatpak_install APP...
# From Flathub, system-wide
flatpak_install() {
    local app
    local missing=() yes=()
    (( ! ASSUME_YES )) || yes=(-y)
    pkg_installed flatpak || pkg_install flatpak
    for app in "$@"; do
        flatpak info "$app" &>/dev/null || missing+=("$app")
    done
    if (( ${#missing[@]} == 0 )); then
        log_ok "flatpaks: already installed"
        return 0
    fi
    as_root flatpak remote-add --if-not-exists flathub "$FLATHUB_REPO"
    log_info "installing: ${missing[*]}"
    as_root flatpak install "${yes[@]}" flathub "${missing[@]}"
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
    if [[ $PM == dnf ]]; then
        [[ -e $DNF_REPO_DIR/$1.repo ]] ||
            grep -qsF "//$2" "$DNF_REPO_DIR"/*.repo
        return
    fi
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

# usage: add_repo NAME
# Third-party repository of an app, if repos/ has one for this package manager.
# apt: repos/NAME.sources, with @DISTRO@, @CODENAME@ and @RELEASE@ replaced; its
# "# Key:" line says where the Signed-By keyring comes from, and NAME.pref is its
# pinning. With a "# Package: NAME URL" line, that package sets up everything.
# NAME.DISTRO.sources is used instead on that distribution, for vendors that only
# publish for some.
# dnf: repos/NAME.repo, installed as it is.
add_repo() {
    local name=$1 file content uri key_url keyring package url
    case $PM in
        apt)
            file=$SETUP_DIR/repos/$name.$DISTRO.sources
            [[ -f $file ]] || file=$SETUP_DIR/repos/$name.sources
            ;;
        dnf) file=$SETUP_DIR/repos/$name.repo ;;
    esac
    [[ -f $file ]] || return 0
    content=$(sed -e "s/@DISTRO@/$DISTRO/g" -e "s/@CODENAME@/$CODENAME/g" \
        -e "s/@RELEASE@/$RELEASE/g" "$file")
    uri=$(sed -n -e 's|^URIs: *[a-z]*://||p' -e 's|^baseurl=[a-z]*://||p' <<<"$content")
    uri=${uri%/}
    [[ -n $uri ]] || die "$file: no repository URL"

    if repo_configured "$name" "$uri"; then
        log_ok "repository $name: already configured"
        return 0
    fi
    log_info "adding repository: $name"
    if [[ $PM == dnf ]]; then
        write_root_file "$DNF_REPO_DIR/$name.repo" "$content"
        return 0
    fi

    read -r package url <<<"$(sed -n 's/^# Package: *//p' <<<"$content")"
    if [[ -n $package ]]; then
        remote_install "$package" "$url"
        return
    fi

    key_url=$(sed -n 's/^# Key: *//p' <<<"$content")
    keyring=$(sed -n 's/^Signed-By: *//p' <<<"$content")
    [[ -n $key_url && -n $keyring ]] || die "$file: '# Key:' and 'Signed-By:' are required"
    pkg_install ca-certificates curl gpg
    install_key "$key_url" "$keyring"
    if [[ -f ${file%.sources}.pref ]]; then
        write_root_file "$APT_DIR/preferences.d/$name" "$(<"${file%.sources}.pref")"
    fi
    write_root_file "$APT_DIR/sources.list.d/$name.sources" "$content"
}
