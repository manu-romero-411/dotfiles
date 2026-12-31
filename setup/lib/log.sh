# shellcheck shell=bash
# Leveled logging to stderr. Keep it compatible with bash 3.2 (macOS).

_log_rank() {
    case $1 in
        debug) echo 0 ;;
        warn) echo 2 ;;
        error) echo 3 ;;
        *) echo 1 ;;
    esac
}

# usage: _log LEVEL ANSI_COLOR TAG MESSAGE...
_log() {
    local level=$1 color=$2 tag=$3 reset=$'\033[0m'
    shift 3
    (( $(_log_rank "$level") >= $(_log_rank "${LOG_LEVEL:-info}") )) || return 0
    if [[ ! -t 2 || -n ${NO_COLOR:-} ]]; then
        color=''
        reset=''
    fi
    printf '%s[%s]%s %s %s\n' "$color" "$tag" "$reset" "$(date +%F_%T)" "$*" >&2
}

log_debug() { _log debug $'\033[2m' 'DBG ' "$@"; }
log_info() { _log info $'\033[34m' 'INFO' "$@"; }
log_ok() { _log info $'\033[32m' ' OK ' "$@"; }
log_warn() { _log warn $'\033[33m' 'WARN' "$@"; }
log_error() { _log error $'\033[31m' 'ERR ' "$@"; }

die() {
    log_error "$@"
    exit 1
}
