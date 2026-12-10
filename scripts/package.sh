#!/bin/sh
set -eu

project=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
device_input_dir=
while [ "$#" -gt 0 ]; do
    case "$1" in
        --device-input)
            [ "$#" -ge 2 ] || { echo 'Usage: scripts/package.sh [--device-input DIR]' >&2; exit 2; }
            device_input_dir=$2
            shift 2
            ;;
        *)
            echo 'Usage: scripts/package.sh [--device-input DIR]' >&2
            exit 2
            ;;
    esac
done
if [ "$(id -u)" -ne 0 ] || [ "$(uname -m)" != aarch64 ]; then
    echo 'Build on ARM64 Linux with sudo.' >&2
    exit 1
fi
build_dir=$(mktemp -d)
trap 'rm -rf "$build_dir"' EXIT
if [ -z "$device_input_dir" ]; then
    device_input_dir="$build_dir/device-input"
    "$project/scripts/build-device-input.sh" "$device_input_dir"
fi
mirror=https://snapshot.debian.org/archive/debian/20261124T000000Z/
engine=2.54.3-1
runtime_packages="libwpewebkit-2.0-1=$engine,libegl1,libegl-mesa0,libgles2,libgl1-mesa-dri,libgbm1,mesa-libgallium,ca-certificates,glib-networking,fonts-dejavu-core,fonts-noto-cjk,bubblewrap,xdg-dbus-proxy,mount,util-linux"
build_packages="libwpewebkit-2.0-dev=$engine,libgbm-dev,libc6-dev,gcc,pkgconf"

bootstrap() {
    mmdebstrap --mode=root --variant=minbase --architectures=arm64 \
        --aptopt='Acquire::Check-Valid-Until "false"' \
        --aptopt='APT::Install-Recommends "false"' \
        --include="$1" --format=directory forky "$2" "$mirror"
}

bootstrap "$build_packages" "$build_dir/build"
mkdir -p "$build_dir/build/project/device-input"
cp -R "$project/src" "$build_dir/build/project/"
cp -R "$device_input_dir/include" "$device_input_dir/libgizlet_device_input.a" \
    "$build_dir/build/project/device-input/"
python3 "$project/scripts/embed.py" "$project/ui/start.html" "$project/ui/overlay.js" \
    "$build_dir/build/project/ui_assets.h"
chroot "$build_dir/build" /bin/sh -ec '
    cd /project
    flags=$(pkg-config --cflags wpe-webkit-2.0 wpe-platform-2.0 glib-2.0)
    libs=$(pkg-config --libs wpe-webkit-2.0 wpe-platform-2.0 glib-2.0)
    cc -Wall -Wextra -Werror -std=gnu17 -O2 -Idevice-input/include $flags -c src/platform.c -o platform.o
    cc -Wall -Wextra -Werror -std=c17 -O2 -I. -c src/main.c -o main.o
    cc -O2 -s main.o platform.o device-input/libgizlet_device_input.a $libs -lpthread -ldl -lm -o gizlet-browser
    cc -Wall -Wextra -Werror -std=c17 -O2 -static -s src/launch.c -o launch
'

runtime="$build_dir/runtime"
bootstrap "$runtime_packages" "$runtime"
install -m 0755 "$build_dir/build/project/gizlet-browser" "$runtime/usr/bin/gizlet-browser"
if [ -f "$device_input_dir/LICENSE" ]; then
    mkdir -p "$runtime/usr/share/doc/gizlet-device-input"
    install -m 0644 "$device_input_dir/LICENSE" "$runtime/usr/share/doc/gizlet-device-input/LICENSE"
fi
mkdir -p "$runtime/proc" "$runtime/sys" "$runtime/run" "$runtime/dev" "$runtime/tmp"
rm -f "$runtime/etc/resolv.conf"
touch "$runtime/etc/resolv.conf"
rm -rf "$runtime/var/lib/apt/lists/"* "$runtime/var/cache/apt/"*
find "$runtime/dev" -mindepth 1 -delete
find "$runtime/usr/share/fonts/opentype/noto" -name '*.ttc' ! -name NotoSansCJK-Regular.ttc -delete
test -x "$runtime/usr/bin/bwrap"
test -x "$runtime/usr/lib/aarch64-linux-gnu/wpe-webkit-2.0/WPEWebProcess" ||
    find "$runtime/usr" -type f -name WPEWebProcess -perm -111 | grep -q .

app="$build_dir/app"
mkdir -p "$app/bin" "$project/dist"
install -m 0755 "$build_dir/build/project/launch" "$app/bin/launch"
install -m 0755 "$project/scripts/start.sh" "$app/bin/start"
install -m 0755 "$project/scripts/session.sh" "$app/bin/session"
python3 "$project/scripts/manifest.py" "$project/gizlet.toml" "$app/manifest.json"
mksquashfs "$runtime" "$app/runtime.sqfs" -comp zstd -noappend -no-progress
"$app/bin/launch" --smoke

# Gizlet OS that runs apps without root mounts the image itself and starts the
# entry as the app's user with GIZLET_ROOTFS. Do the same with UID 65534, then
# check that the entry refuses a user without GIZLET_ROOTFS.
rootfs=/run/gizlet-rootfs/io.gizlet.browser
mkdir -p "$rootfs"
mount -t squashfs -o loop,ro,nodev,nosuid "$app/runtime.sqfs" "$rootfs"
trap 'umount "$rootfs"; rm -rf "$build_dir"' EXIT
chmod 755 "$build_dir"
setpriv --reuid=65534 --regid=65534 --clear-groups \
    env GIZLET_ROOTFS="$rootfs" "$app/bin/launch" --smoke
if setpriv --reuid=65534 --regid=65534 --clear-groups \
    env -u GIZLET_ROOTFS "$app/bin/launch" --smoke 2>"$build_dir/refused.err"; then
    echo 'Browser started without root or GIZLET_ROOTFS.' >&2
    exit 1
fi
grep -q GIZLET_ROOTFS "$build_dir/refused.err"
umount "$rootfs"
trap 'rm -rf "$build_dir"' EXIT

python3 "$project/scripts/pack.py" "$app" "$project/dist"
