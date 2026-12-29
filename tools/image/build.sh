#!/usr/bin/env bash
set -euo pipefail

readonly BASE_URL=https://cloud-images.ubuntu.com/minimal/releases/noble/release-20261211
readonly BASE_FILE=ubuntu-24.04-minimal-cloudimg-arm64.img
readonly BASE_SHA256=7796da5675bf13d2a9b7308b51b655433c4d405b5740994c75bab60ecb72b200
readonly DOCKER_VERSION=29.10.2
readonly NERDCTL_VERSION=2.4.5
readonly NERDCTL_SHA256=e2636e401c24b35f5bd918bc233c5a018717c2531f72e4b323f8fe79ffae715e
readonly NERDCTL_RELEASES=https://github.com/containerd/nerdctl/releases/download
readonly OUTPUT_DIR=/var/tmp/sampan-image
readonly DOCKER_UNITS=(docker.service docker.socket containerd.service)
readonly CONTAINERD_UNITS=(containerd.service buildkit.service stargz-snapshotter.service)
readonly UNWANTED=(snapd lxd-installer)
readonly UNUSED_MODULES=(sound drivers/media drivers/gpu drivers/iio drivers/infiniband
    drivers/hwmon drivers/staging drivers/net/ethernet drivers/net/wireless)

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
    in_chroot systemctl enable "${DOCKER_UNITS[@]}"
}

write_containerd_config() {
    install -d "$root/etc/containerd" "$root/etc/buildkit"
    cat >"$root/etc/containerd/config.toml" <<'EOF'
version = 2
imports = ["/etc/containerd/conf.d/*.toml"]

[plugins."io.containerd.grpc.v1.cri"]
  enable_cdi = true

[proxy_plugins.stargz]
  type = "snapshot"
  address = "/run/containerd-stargz-grpc/containerd-stargz-grpc.sock"
EOF
    cat >"$root/etc/buildkit/buildkitd.toml" <<'EOF'
[worker.oci]
  enabled = false

[worker.containerd]
  enabled = true
  namespace = "default"
  snapshotter = "overlayfs"
EOF
}

install_containerd() {
    local archive=nerdctl-full-$NERDCTL_VERSION-linux-arm64.tar.gz
    download "$NERDCTL_RELEASES/v$NERDCTL_VERSION/$archive" "$work/$archive"
    echo "$NERDCTL_SHA256  $work/$archive" | sha256sum -c --quiet
    tar -C "${root:?}/usr/local" --no-same-owner -xzf "$work/$archive"
    in_chroot apt-get update -qq
    in_chroot apt-get install -y -qq rsync iptables fuse3
    write_containerd_config
    in_chroot systemctl enable "${CONTAINERD_UNITS[@]}"
}

remove_unwanted_packages() {
    in_chroot apt-get purge -y -qq "${UNWANTED[@]}"
}

trim_kernel() {
    local modules version path
    for modules in "${root:?}"/usr/lib/modules/*; do
        version=${modules##*/}
        rm -rf "${root:?}/usr/lib/firmware/${version:?}"
        for path in "${UNUSED_MODULES[@]}"; do
            rm -rf "${modules:?}/kernel/${path:?}"
        done
        in_chroot depmod "$version"
    done
}

verify_docker() {
    local binary reported
    for binary in docker dockerd; do
        reported=$(in_chroot "$binary" --version)
        [[ $reported == "Docker version $DOCKER_VERSION, "* ]] || die "unexpected: $reported"
    done
    in_chroot systemctl is-enabled "${DOCKER_UNITS[@]}"
}

verify_containerd() {
    local reported
    reported=$(in_chroot /usr/local/bin/nerdctl --version)
    [[ $reported == "nerdctl version $NERDCTL_VERSION" ]] || die "unexpected: $reported"
    in_chroot /usr/local/bin/containerd --version
    in_chroot systemctl is-enabled "${CONTAINERD_UNITS[@]}"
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
    local usage="usage: build.sh <version> [docker|containerd]"
    (($# == 1 || $# == 2)) || die "$usage"
    local runtime=${2:-docker}
    [[ -n $1 && ($runtime == docker || $runtime == containerd) ]] || die "$usage"
    ((EUID == 0)) || die "run as root"
    local name=sampan-$runtime-$1-arm64.qcow2
    umask 022
    trap cleanup EXIT
    install_host_packages
    mkdir -p "$OUTPUT_DIR"
    rm -f "$OUTPUT_DIR/$name" "$OUTPUT_DIR/$name.sha512sum"
    work=$(mktemp -d /var/tmp/sampan-build.XXXXXX)
    unpack_base_image
    mount_image
    enter_chroot
    "install_$runtime"
    remove_unwanted_packages
    trim_kernel
    "verify_$runtime"
    leave_chroot
    remove_build_traces
    trim_and_unmount_image
    write_output "$name"
}

main "$@"
