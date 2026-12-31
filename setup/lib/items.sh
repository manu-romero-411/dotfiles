# shellcheck shell=bash
# Components are what can be installed or configured: the sections of
# components/*.list (the item_* functions read them). Targets name several of
# them: every components file is one, and targets.list defines more.

DEFINITIONS=("$SETUP_DIR"/components/*.list "$SETUP_DIR/targets.list")

# Filled by the machine file: ONLY[component]="packages" takes just those of the
# packages of that component
declare -A ONLY=()

# The targets that are a whole file
file_targets() {
    local file
    for file in "$SETUP_DIR"/components/*.list; do
        basename "$file" .list
    done
}

# usage: sections FILE...
# The names defined in these files
sections() {
    sed -n 's/^\[\([^]]*\)\].*/\1/p' "$@"
}

target_names() {
    file_targets
    sections "$SETUP_DIR/targets.list"
}

is_target() {
    [[ -f $SETUP_DIR/components/$1.list ]] || item_lines "$1" | grep -q '^use:'
}

# usage: members_of TARGET
# What it names directly: components or other targets
members_of() {
    if [[ -f $SETUP_DIR/components/$1.list ]]; then
        sections "$SETUP_DIR/components/$1.list"
    else
        item_lines "$1" | sed -n 's/^use: *//p' | tr -s ' ' '\n'
    fi
}

is_item() {
    grep -qs "^\[$1\]" "${DEFINITIONS[@]}"
}

# usage: item_title ITEM
item_title() {
    local title
    title=$(grep -hF "[$1] " "${DEFINITIONS[@]}")
    echo "${title#*] }"
}

# usage: item_lines ITEM
# Its "key: value" lines, without comments
item_lines() {
    awk -v header="[$1]" '
        /^\[/ { inside = ($1 == header); next }
        inside && !/^[[:space:]]*(#|$)/' "${DEFINITIONS[@]}"
}

# usage: chosen ITEM KIND PACKAGES
# "KIND PACKAGES", without those that ONLY[ITEM] leaves out on this machine
chosen() {
    local package only=${ONLY[$1]:-}
    local kept=()
    only=" ${only//$'\n'/ } "
    for package in $3; do
        [[ -z ${ONLY[$1]:-} || $only == *" $package "* ]] && kept+=("$package")
    done
    (( ${#kept[@]} == 0 )) || echo "$2 ${kept[*]}"
}

# usage: check_only FILE
# A misspelled name in ONLY would silently leave the package out
check_only() {
    local item package
    for item in "${!ONLY[@]}"; do
        for package in ${ONLY[$item]}; do
            item_lines "$item" | sed 's/^[^:]*://' | tr -s ' ' '\n' | grep -qxF "$package" ||
                die "$1: $item has no package $package"
        done
    done
}

# usage: item_entries ITEM
# What applies to this distribution and architecture, one per line:
# "package NAMES", "backports NAMES", "remote PACKAGE SOURCE", "flatpak IDS", "appimage SOURCE",
# "tarball URL EXECUTABLE", "cli SOURCE" or "userdata PATHS"
item_entries() {
    local key value arch
    while read -r key value; do
        key=${key%:}
        arch=
        if [[ $key == *\[*\] ]]; then
            arch=${key#*\[}
            arch=${arch%\]}
            key=${key%%\[*}
        fi
        [[ -z $arch || $arch == "$ARCH" ]] || continue
        case $key in
            pkg | "$PM" | "$DISTRO") chosen "$1" package "$value" ;;
            backports) [[ $DISTRO != debian ]] || chosen "$1" backports "$value" ;;
            flatpak | appimage | tarball | cli | userdata) echo "$key $value" ;;
            deb) [[ $PM != apt ]] || echo "remote $value" ;;
            rpm) [[ $PM != dnf ]] || echo "remote $value" ;;
            apt | dnf | debian | ubuntu | fedora) ;; # for another system
            *) die "$1: unknown key '$key'" ;;
        esac
    done < <(item_lines "$1")
}

# True for a component in the file of another distribution
foreign() {
    local distro
    for distro in debian ubuntu fedora; do
        [[ $distro != "$DISTRO" ]] &&
            sections "$SETUP_DIR/components/$distro.list" | grep -qx "$1" && return 0
    done
    return 1
}

# True when there is something to do for ITEM on this machine
is_available() {
    ! foreign "$1" && [[ -f $SETUP_DIR/modules/$1.sh || -n $(item_entries "$1") ]]
}

# usage: expand_names NAME...
# The components behind these names, however deeply targets are nested
expand_names() {
    local name members
    for name in "$@"; do
        [[ " ${EXPANDING:-} " != *" $name "* ]] || die "target loop:$EXPANDING $name"
        if is_target "$name"; then
            members=$(members_of "$name" | paste -sd' ')
            # shellcheck disable=SC2086  # one word per name
            EXPANDING="${EXPANDING:-} $name" expand_names $members || return 1
        elif is_item "$name"; then
            echo "$name"
        else
            die "unknown component or target: $name (see: setup list)"
        fi
    done
}

# usage: check_definitions RESERVED...
# A name means one thing only, and targets.list holds nothing but targets
check_definitions() {
    local name repeated
    repeated=$({
        file_targets
        sections "${DEFINITIONS[@]}"
        printf '%s\n' "$@"
    } | sort | uniq -d | paste -sd' ')
    [[ -z $repeated ]] || die "names used twice: $repeated"
    for name in $(sections "$SETUP_DIR/targets.list"); do
        is_target "$name" && ! item_lines "$name" | grep -qv '^use:' ||
            die "targets.list: $name takes 'use:' lines only"
    done
}
