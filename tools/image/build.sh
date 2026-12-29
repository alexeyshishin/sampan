#!/usr/bin/env bash
set -euo pipefail

readonly BASE_URL=https://cloud-images.ubuntu.com/minimal/releases/resolute/release-20261215
readonly BASE_FILE=ubuntu-26.04-minimal-cloudimg-arm64.img
readonly BASE_SHA256=a5c9c84c6b89a67016c83631a0007570cf47c8ad19c35721ec33c0b8a699a867
readonly DOCKER_VERSION=29.10.2
readonly OUTPUT_DIR=/var/tmp/sampan-image
readonly UNITS=(docker.service docker.socket containerd.service)
readonly UNWANTED=(snapd lxd-installer)

work=
root=
loop=

die() {
    echo "build.sh: $*" >&2
    exit 1
}

cleanup() {
    trap '' INT TERM HUP
    if [[ -n $root ]] && mountpoint -q "$root"; then
        umount -R "$root" || umount -R -l "$root"
    fi
    if [[ -n $loop ]]; then
        partx -d "$loop" &>/dev/null || true
        losetup -d "$loop"
    fi
    if [[ -n $work ]]; then
        rm -rf --one-file-system "$work"
    fi
}

install_host_packages() {
    local -A packages=([curl]=curl [qemu-img]=qemu-utils [partprobe]=parted)
    local tool missing=()
    for tool in "${!packages[@]}"; do
        command -v "$tool" >/dev/null || missing+=("${packages[$tool]}")
    done
    if ((${#missing[@]})); then
        apt-get update -qq
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${missing[@]}"
    fi
}

download() {
    curl -fsSL --retry 3 -o "$2" "$1"
}

unpack_base_image() {
    download "$BASE_URL/$BASE_FILE" "$work/base.qcow2"
    echo "$BASE_SHA256  $work/base.qcow2" | sha256sum -c --quiet
    qemu-img convert -f qcow2 -O raw "$work/base.qcow2" "$work/disk.raw"
    rm "$work/base.qcow2"
}

partition() {
    local candidate
    for candidate in "$loop"p*; do
        if [[ $(blkid -p -s LABEL -o value "$candidate") == "$1" ]]; then
            echo "$candidate"
            return
        fi
    done
    die "no partition labelled $1"
}

mount_partitions() {
    mount "$(partition cloudimg-rootfs)" "$root"
    mount "$(partition BOOT)" "$root/boot"
    mount "$(partition UEFI)" "$root/boot/efi"
}

mount_image() {
    loop=$(losetup -f --show "$work/disk.raw")
    partprobe "$loop"
    udevadm settle
    root=$work/root
    mkdir "$root"
    mount_partitions
}

enter_chroot() {
    mount --bind /dev "$root/dev"
    mount --make-private "$root/dev"
    mount --bind /dev/pts "$root/dev/pts"
    mount --make-private "$root/dev/pts"
    mount -t tmpfs tmpfs "$root/run"
    mount -t tmpfs tmpfs "$root/tmp"
    mv "$root/etc/resolv.conf" "$root/etc/resolv.conf.orig"
    cp -L /etc/resolv.conf "$root/etc/resolv.conf"
    printf '#!/bin/sh\nexit 101\n' >"$root/usr/sbin/policy-rc.d"
    chmod 755 "$root/usr/sbin/policy-rc.d"
}

in_chroot() {
    unshare --pid --fork --mount-proc="$root/proc" \
        chroot "$root" /usr/bin/env -i \
        PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root LANG=C.UTF-8 \
        DEBIAN_FRONTEND=noninteractive SYSTEMD_OFFLINE=1 "$@"
}

leave_chroot() {
    in_chroot apt-get clean
    rm "$root/usr/sbin/policy-rc.d"
    mv "$root/etc/resolv.conf.orig" "$root/etc/resolv.conf"
    umount "$root/tmp" "$root/run" "$root/dev/pts" "$root/dev"
}

install_docker() {
    download https://get.docker.com "$root/tmp/get-docker.sh"
    in_chroot sh /tmp/get-docker.sh --version "$DOCKER_VERSION"
    in_chroot apt-get install -y -qq rsync iptables
    install -d "$root/etc/docker"
    printf '{"features":{"cdi":true,"containerd-snapshotter":true}}\n' \
        >"$root/etc/docker/daemon.json"
    in_chroot systemctl enable "${UNITS[@]}"
}

remove_unwanted_packages() {
    in_chroot apt-get purge -y -qq "${UNWANTED[@]}"
}

verify_docker() {
    local binary reported
    for binary in docker dockerd; do
        reported=$(in_chroot "$binary" --version)
        [[ $reported == "Docker version $DOCKER_VERSION, "* ]] || die "unexpected: $reported"
    done
    in_chroot systemctl is-enabled "${UNITS[@]}"
}

remove_build_traces() {
    find "$root/var/lib/apt/lists" "$root/var/cache/apt" "$root/var/log" -type f -delete
    find "$root/var/log/journal" "$root/var/tmp" "$root/tmp" -mindepth 1 -delete
    rm -rf "$root"/root/.*history "$root"/root/.{docker,gnupg,lesshst,wget-hsts}
    rm -f "$root"/etc/ssh/ssh_host_* "$root/var/lib/docker/engine-id"
    truncate -s 0 "$root/etc/machine-id"
}

trim_and_unmount_image() {
    umount -R "$root"
    mount_partitions
    fstrim "$root/boot/efi"
    fstrim "$root/boot"
    fstrim "$root"
    umount -R "$root"
    partx -d "$loop" &>/dev/null || true
    losetup -d "$loop"
    loop=
}

write_output() {
    local name=$1
    qemu-img convert -c -f raw -O qcow2 "$work/disk.raw" "$work/$name"
    (cd "$work" && sha512sum "$name" >"$name.sha512sum")
    mv "$work/$name" "$work/$name.sha512sum" "$OUTPUT_DIR/"
}

main() {
    [[ $# -eq 1 && -n $1 ]] || die "usage: build.sh <version>"
    ((EUID == 0)) || die "run as root"
    local name=sampan-docker-$1-arm64.qcow2
    umask 022
    trap cleanup EXIT
    install_host_packages
    mkdir -p "$OUTPUT_DIR"
    rm -f "$OUTPUT_DIR/$name" "$OUTPUT_DIR/$name.sha512sum"
    work=$(mktemp -d /var/tmp/sampan-build.XXXXXX)
    unpack_base_image
    mount_image
    enter_chroot
    install_docker
    remove_unwanted_packages
    verify_docker
    leave_chroot
    remove_build_traces
    trim_and_unmount_image
    write_output "$name"
}

main "$@"
