#!/bin/sh
# Starts the browser in its own mount and PID namespaces.
#
# As root (Gizlet OS that runs apps as root), the session loop-mounts the
# package's runtime.sqfs itself and drops to UID 65534. Without root, Gizlet OS
# has already mounted that image at GIZLET_ROOTFS and runs this as the app's
# own user, so the session builds the same tree as root of an unprivileged
# user namespace and the browser keeps that user and its groups.
set -eu

app_dir=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
if [ "$(id -u)" -eq 0 ]; then
    session_dir=$(mktemp -d /run/gizlet-browser.XXXXXX)
    trap 'rmdir "$session_dir/root" "$session_dir"' EXIT
    mkdir "$session_dir/root"
    unshare --mount --propagation private --pid --fork --kill-child \
        /bin/sh "$app_dir/bin/session" "$app_dir/runtime.sqfs" "$session_dir/root" "$@" &
elif [ -n "${GIZLET_ROOTFS:-}" ]; then
    if [ ! -d "$GIZLET_ROOTFS" ]; then
        printf 'Gizlet Browser: GIZLET_ROOTFS is not a directory: %s\n' "$GIZLET_ROOTFS" >&2
        exit 1
    fi
    unshare --user --map-root-user --mount --propagation private --pid --fork --kill-child \
        /bin/sh "$app_dir/bin/session" --rootfs "$GIZLET_ROOTFS" "$@" &
else
    echo 'Gizlet Browser needs root or a Gizlet OS that mounts its runtime (GIZLET_ROOTFS). Start it from the Gizlet Launcher.' >&2
    exit 1
fi
session_pid=$!
trap 'kill "$session_pid" 2>/dev/null || true; wait "$session_pid" || true; exit 143' TERM INT
wait "$session_pid"
