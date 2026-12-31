# shellcheck shell=bash
# Docker Desktop runs its containers in a VM of the user, so it needs the kvm
# group. The docker group is left out on purpose: it is as good as root.

user=$(id -un)

module_check() { id -nG "$user" | grep -w kvm >/dev/null; }

module_apply() {
    as_root usermod -aG kvm "$user"
    log_warn "log out and back in to get the kvm group"
}
