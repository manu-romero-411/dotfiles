# shellcheck shell=bash
# Docker Desktop (amd64) runs its containers in a VM of the user, so it needs the
# kvm group. The docker group is left out on purpose: it is as good as root.
# Fedora also leaves the Engine disabled after installing it.

user=$(id -un)

in_kvm() { [[ $ARCH != amd64 ]] || id -nG "$user" | grep -w kvm >/dev/null; }

service_ready() { [[ $PM != dnf ]] || systemctl is-enabled --quiet docker; }

module_check() { in_kvm && service_ready; }

module_apply() {
    if ! service_ready; then
        as_root systemctl enable --now docker
    fi
    if ! in_kvm; then
        as_root usermod -aG kvm "$user"
        log_warn "log out and back in to get the kvm group"
    fi
}
