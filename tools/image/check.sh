#!/usr/bin/env bash
set -euo pipefail

work=
root=
loop=
failures=0
detail=
runtime=docker

die() {
    echo "check.sh: $*" >&2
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
    local -A packages=([qemu-img]=qemu-utils [partprobe]=parted)
    local tool missing=()
    for tool in "${!packages[@]}"; do
        command -v "$tool" >/dev/null || missing+=("${packages[$tool]}")
    done
    if ((${#missing[@]})); then
        apt-get update -qq >&2
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${missing[@]}" >&2
    fi
}

load_markers() {
    local line number=0 count=0
    [[ -f $1 && -r $1 ]] || die "cannot read the markers file"
    while IFS= read -r line || [[ -n $line ]]; do
        number=$((number + 1))
        line=${line%$'\r'}
        [[ $line =~ [^[:space:]] ]] || continue
        printf '%s\n' "$line" >"$work/marker.$number"
        count=$((count + 1))
    done <"$1"
    ((count)) || die "the markers file has no markers"
}

print_digest() {
    local digest
    digest=$(sha512sum <"$1")
    echo "${digest%% *}  ${1##*/}"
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

mount_partition() {
    local device
    device=$(partition "$1")
    if [[ $(dumpe2fs -h "$device" 2>/dev/null) == *needs_recovery* ]]; then
        die "the journal of $1 was not closed cleanly"
    fi
    mount -o "$3" "$device" "$2"
}

mount_image() {
    loop=$(losetup -r -f --show "$work/disk.raw")
    partx -d "$loop" &>/dev/null || true
    partprobe "$loop"
    udevadm settle
    root=$work/root
    mkdir "$root"
    mount_partition cloudimg-rootfs "$root" ro,noload
    mount_partition BOOT "$root/boot" ro,noload
    mount_partition UEFI "$root/boot/efi" ro
    [[ -f $root/etc/passwd ]] || die "no /etc/passwd in the image"
}

rule() {
    local name=$1
    shift
    detail=
    if "$@"; then
        echo "ok   $name"
    else
        echo "FAIL $name$detail"
        failures=$((failures + 1))
    fi
}

absent() {
    [[ ! -e $1 && ! -L $1 ]]
}

no_files() {
    local path found
    for path; do
        absent "$path" && continue
        found=$(find "$path" ! -type d -print -quit) || return 1
        [[ -z $found ]] || return 1
    done
}

no_login_users() {
    local found
    found=$(awk -F: '($3 >= 1000 && $3 <= 65533) || $6 ~ /^\/home(\/|$)/' "$root/etc/passwd") ||
        return 1
    [[ -z $found ]]
}

empty_home() {
    local found
    found=$(find "$root/home" -mindepth 1 -print -quit) || return 1
    [[ -z $found ]]
}

no_authorized_keys() {
    local found
    found=$(find "$root" \( -name authorized_keys -o -name authorized_keys2 \) \
        ! -type d -size +0 -print -quit) || return 1
    [[ -z $found ]]
}

empty_machine_id() {
    local dbus=$root/var/lib/dbus/machine-id
    [[ ! -L $root/etc/machine-id && ! -s $root/etc/machine-id ]] || return 1
    [[ -L $dbus || ! -s $dbus ]]
}

unit_enabled() {
    [[ $(systemctl --root="$root" is-enabled "$1" 2>/dev/null) == enabled ]]
}

no_markers() {
    local file number code pids=() hits=()
    for file in "$work"/marker.*; do
        LC_ALL=C grep -z -a -q -F -f "$file" "$work/disk.raw" &
        pids[${file##*.}]=$!
    done
    for number in "${!pids[@]}"; do
        code=0
        wait "${pids[number]}" || code=$?
        case $code in
            1) ;;
            0) hits+=("$number") ;;
            *) hits+=("$number (grep exit $code)") ;;
        esac
    done
    ((${#hits[@]})) || return 0
    printf -v detail ', line %s' "${hits[@]}"
    detail=": ${detail#, }"
    return 1
}

present() {
    [[ -s $1 ]]
}

check_docker() {
    rule "no docker engine-id" absent "$root/var/lib/docker/engine-id"
    rule "docker.service is enabled" unit_enabled docker.service
    rule "docker.socket is enabled" unit_enabled docker.socket
}

check_containerd() {
    rule "nerdctl is installed" present "$root/usr/local/bin/nerdctl"
    rule "containerd is configured" present "$root/etc/containerd/config.toml"
    rule "buildkit is configured" present "$root/etc/buildkit/buildkitd.toml"
    rule "no container state" no_files "$root"/var/lib/{containerd,buildkit,nerdctl,cni}
    rule "containerd.service is enabled" unit_enabled containerd.service
    rule "buildkit.service is enabled" unit_enabled buildkit.service
    rule "stargz-snapshotter.service is enabled" unit_enabled stargz-snapshotter.service
}

check_files() {
    rule "no login users" no_login_users
    rule "/home is empty" empty_home
    rule "no authorized_keys" no_authorized_keys
    rule "no SSH host keys" no_files "$root"/etc/ssh/ssh_host_*
    rule "machine-id is empty" empty_machine_id
    rule "no cloud-init instance data" no_files "$root/var/lib/cloud/instances"
    rule "no /root/.docker" absent "$root/root/.docker"
    rule "no apt logs" no_files "$root/var/log/apt"
    rule "no cloud-init logs" no_files "$root"/var/log/cloud-init*
    rule "no journal" no_files "$root/var/log/journal"
    rule "no snapd" absent "$root/usr/lib/snapd"
    "check_$runtime"
}

main() {
    (($# == 1 || $# == 2)) || die "usage: check.sh <image> [markers]"
    ((EUID == 0)) || die "run as root"
    [[ -f $1 && -r $1 ]] || die "cannot read the image"
    trap cleanup EXIT
    install_host_packages
    work=$(mktemp -d /var/tmp/sampan-check.XXXXXX)
    if (($# == 2)); then
        load_markers "$2"
    fi
    print_digest "$1"
    if [[ ${1##*/} == sampan-containerd-* ]]; then
        runtime=containerd
    fi
    echo "runtime: $runtime"
    qemu-img convert -O raw "$1" "$work/disk.raw"
    mount_image
    check_files
    if (($# == 2)); then
        rule "no markers in the raw disk" no_markers
    else
        echo "skip marker scan: no markers file given"
    fi
    ((failures == 0))
}

main "$@"
