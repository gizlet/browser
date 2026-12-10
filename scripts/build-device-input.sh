#!/bin/sh
# Fetches the pinned gizlet/device-input release and builds its C ABI static
# library plus header into OUT_DIR.
set -eu

if [ "$#" -ne 1 ]; then
    echo 'Usage: scripts/build-device-input.sh OUT_DIR' >&2
    exit 2
fi

if ! command -v git >/dev/null 2>&1; then
    echo 'Building gizlet-device-input needs git.' >&2
    exit 1
fi
if ! command -v cargo >/dev/null 2>&1; then
    echo 'Building gizlet-device-input needs Rust and Cargo (1.88 or newer).' >&2
    exit 1
fi

out_dir=$1
repo=https://github.com/gizlet/device-input.git
tag=v2.0.0
commit=3064680d63a1ab5577cecf3349faa5725e37b79e

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

src="$work/src"
git clone -c advice.detachedHead=false --quiet --depth 1 --branch "$tag" "$repo" "$src"
actual=$(git -C "$src" rev-parse HEAD)
if [ "$actual" != "$commit" ]; then
    echo "gizlet/device-input $tag resolved to $actual, expected $commit" >&2
    exit 1
fi

features=capi
if [ "$(uname -s)" = Linux ]; then
    features=capi,evdev
fi

cargo rustc --manifest-path "$src/Cargo.toml" --target-dir "$work/target" \
    --locked --release --features "$features" --crate-type staticlib

mkdir -p "$out_dir/include"
install -m 0644 "$src/rust/include/gizlet_device_input.h" "$out_dir/include/gizlet_device_input.h"
install -m 0644 "$work/target/release/libgizlet_device_input.a" "$out_dir/libgizlet_device_input.a"
install -m 0644 "$src/LICENSE" "$out_dir/LICENSE"
