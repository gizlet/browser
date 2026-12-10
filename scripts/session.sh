#!/bin/sh
# Usage: session IMAGE ROOT [--smoke | URL]
#        session --rootfs ROOTFS [--smoke | URL]
#
# IMAGE: root of the initial user namespace; loop-mounts IMAGE at the empty
#   directory ROOT and starts the browser as UID 65534.
# --rootfs: root of an unprivileged user namespace; ROOTFS is the image Gizlet
#   OS mounted (GIZLET_ROOTFS). Mounts copied from the host keep their
#   ro/nosuid/nodev/noexec flags locked, and a mount with submounts can only be
#   bound recursively. The browser keeps the app's user and groups and runs
#   as UID 65534 of a nested user namespace.
#
# Both build the same tree, pivot into it and start the browser.
set -eu

if [ "$1" = --rootfs ]; then
    rootfs=$2
    root=$2
    shift 2
    # A mount of its own: pivot_root refuses the copied host mount.
    mount --rbind "$rootfs" "$root"
    # A fresh proc is refused while the host's proc has hidden submounts.
    if ! mount -t proc -o nosuid,nodev,noexec proc "$root/proc" 2>/dev/null; then
        echo 'Gizlet Browser: a new proc was refused; binding the host /proc' >&2
        mount --rbind /proc "$root/proc"
    fi
else
    rootfs=
    image=$1
    root=$2
    shift 2
    mount -t squashfs -o loop,ro,nodev,nosuid "$image" "$root"
    mount -t proc -o nosuid,nodev,noexec proc "$root/proc"
fi

bind_dir() {
    if [ -n "$rootfs" ]; then
        mount --rbind "$1" "$2"
    else
        mount --bind "$1" "$2"
    fi
}

# Makes the bind mount at $1 read-only with the flags in $2. In the user
# namespace the bind is recursive, so this applies them to every submount it
# brought along, with mount_setattr(2) (util-linux 2.39 or newer). That only
# adds flags, so the ones the host mounts have, locked here, stay set.
remount_ro() {
    if [ -n "$rootfs" ]; then
        options=remount,bind,ro=recursive
        for flag in $(printf '%s\n' "$2" | tr , ' '); do
            options=$options,$flag=recursive
        done
        mount -o "$options" "$1"
    else
        mount -o "remount,bind,ro,$2" "$1"
    fi
}

mount -t tmpfs -o nosuid,mode=0755 tmpfs "$root/dev"
mount -t tmpfs -o nosuid,nodev,mode=1777 tmpfs "$root/tmp"
mount -t tmpfs -o nosuid,nodev,mode=0755 tmpfs "$root/run"
bind_dir /sys "$root/sys"
remount_ro "$root/sys" nosuid,nodev,noexec

for device in null zero random urandom full tty; do
    touch "$root/dev/$device"
    mount --bind "/dev/$device" "$root/dev/$device"
done
mkdir -m 1777 "$root/dev/shm"
ln -s /proc/self/fd "$root/dev/fd"

input_config=
volume_keys_device=
groups=65534
if [ "${1:-}" != "--smoke" ]; then
    for source in /dev/dri /dev/input /run/udev; do
        [ -d "$source" ] || continue
        mkdir -p "$root$source"
        bind_dir "$source" "$root$source"
        remount_ro "$root$source" nosuid,noexec
    done
    if [ -z "$rootfs" ]; then
        for device in /dev/dri/card* /dev/dri/renderD* /dev/input/event*; do
            [ -c "$device" ] || continue
            group=$(stat -c '%g' "$device")
            [ "$group" -eq 0 ] || groups="$groups,$group"
        done
    fi
    if [ -n "${GIZLET_INPUT_CONFIG:-}" ]; then
        input_config=/run/input.json
        if [ -f "$GIZLET_INPUT_CONFIG" ] && [ -r "$GIZLET_INPUT_CONFIG" ]; then
            cp -L "$GIZLET_INPUT_CONFIG" "$root$input_config"
            chmod 644 "$root$input_config"
        fi
    fi
    case "${GIZLET_VOLUME_KEYS_DEVICE:-}" in
        /dev/input/*) volume_keys_device=$GIZLET_VOLUME_KEYS_DEVICE ;;
    esac
fi

if [ -r /etc/resolv.conf ]; then
    cp -L /etc/resolv.conf "$root/run/resolv.conf"
    chmod 644 "$root/run/resolv.conf"
    mount --bind "$root/run/resolv.conf" "$root/etc/resolv.conf"
fi
mkdir -m 700 "$root/run/browser"
[ -n "$rootfs" ] || chown 65534:65534 "$root/run/browser"

cd "$root"
pivot_root . .
umount --internal-only --no-canonicalize --lazy .
if [ -n "$rootfs" ]; then
    # Already the app's own user and groups outside. A nested user namespace
    # makes the browser UID 65534 without capabilities, as on Gizlet OS that
    # runs apps as root, so WebKit's bubblewrap sandbox nests its own user
    # namespace instead of inheriting this one's capabilities.
    set -- unshare --user --map-user=65534 --map-group=65534 -- /usr/bin/gizlet-browser "$@"
else
    set -- setpriv --reuid=65534 --regid=65534 --groups="$groups" --no-new-privs \
        /usr/bin/gizlet-browser "$@"
fi
exec env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin \
    HOME=/run/browser XDG_RUNTIME_DIR=/run/browser LANG=C.UTF-8 \
    GIZLET_INPUT_CONFIG="$input_config" \
    GIZLET_SWAP_AB="${GIZLET_SWAP_AB:-0}" \
    GIZLET_VOLUME_KEYS_DEVICE="$volume_keys_device" \
    GIZLET_LANG="${GIZLET_LANG:-en}" \
    "$@"
