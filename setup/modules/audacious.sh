# shellcheck shell=bash
# Makes Audacious the default audio player of your user. KDE and XFCE read the
# same file (~/.config/mimeapps.list), so once is enough for both.

app=audacious.desktop

# The audio types Audacious says it opens, taken from its own menu entry
audio_types() {
    sed -n 's/^MimeType=//p' "/usr/share/applications/$app" | tr ';' '\n' |
        grep -E '^audio/|ogg$|xspf'
}

module_check() {
    # the file itself: "xdg-mime query" also answers when nothing has been chosen
    grep -qs "^audio/mpeg=$app;\?$" "${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list"
}

module_apply() {
    local types
    pkg_install xdg-utils
    if (( DRY_RUN )); then
        log_info "[dry-run] make $app the default for audio files"
        return 0
    fi
    mapfile -t types < <(audio_types)
    xdg-mime default "$app" "${types[@]}"
}
