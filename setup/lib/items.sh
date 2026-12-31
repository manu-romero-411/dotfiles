# shellcheck shell=bash
# Reading groups/*.list: what can be installed, and how on this machine.

# usage: group_names
group_names() {
    local file
    for file in "$SETUP_DIR"/groups/*.list; do
        basename "$file" .list
    done
}

# usage: group_items GROUP
group_items() {
    sed -n 's/^\[\([^]]*\)\].*/\1/p' "$SETUP_DIR/groups/$1.list"
}

is_group() { [[ -f $SETUP_DIR/groups/$1.list ]]; }

is_item() {
    grep -qs "^\[$1\]" "$SETUP_DIR"/groups/*.list
}

# usage: item_title ITEM
item_title() {
    local title
    title=$(grep -hF "[$1] " "$SETUP_DIR"/groups/*.list)
    echo "${title#*] }"
}

# usage: item_lines ITEM
# Its "key: value" lines, without comments
item_lines() {
    awk -v header="[$1]" '
        /^\[/ { inside = ($1 == header); next }
        inside && !/^[[:space:]]*(#|$)/' "$SETUP_DIR"/groups/*.list
}

# usage: item_entries ITEM
# What applies to this distribution and architecture, one per line:
# "package NAMES", "remote PACKAGE SOURCE", "flatpak IDS", "appimage SOURCE",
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
            pkg | "$PM" | "$DISTRO") echo "package $value" ;;
            flatpak | appimage | tarball | cli | userdata) echo "$key $value" ;;
            deb) [[ $PM != apt ]] || echo "remote $value" ;;
            rpm) [[ $PM != dnf ]] || echo "remote $value" ;;
            apt | dnf | debian | ubuntu | fedora) ;; # for another system
            *) die "$1: unknown key '$key'" ;;
        esac
    done < <(item_lines "$1")
}

# True when there is something to do for ITEM on this machine
is_available() {
    [[ -f $SETUP_DIR/modules/$1.sh || -n $(item_entries "$1") ]]
}

# usage: expand_names NAME...
# Groups become their items; items stay as they are
expand_names() {
    local name
    for name in "$@"; do
        if is_group "$name"; then
            group_items "$name"
        elif is_item "$name"; then
            echo "$name"
        else
            die "unknown group or app: $name (see: setup list)"
        fi
    done
}
