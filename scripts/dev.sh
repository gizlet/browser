#!/bin/sh
set -eu

cd -- "$(dirname -- "$0")/.."
command=${1:-}

case "$command" in
    run)
        echo 'Browser runs only on Gizlet OS. Run ./scripts/dev.sh package on ARM64 Linux and install the .gzl on a handheld.' >&2
        exit 2
        ;;
    build | package)
        if [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != aarch64 ]; then
            echo 'Packaging needs ARM64 Linux with sudo. CI packages every pull request.' >&2
            exit 1
        fi
        if [ "$(id -u)" -eq 0 ]; then
            exec ./scripts/package.sh
        fi
        work=$(mktemp -d)
        trap 'rm -rf "$work"' EXIT
        ./scripts/build-device-input.sh "$work/device-input"
        sudo ./scripts/package.sh --device-input "$work/device-input"
        ;;
    test)
        python=${PYTHON:-python3}
        "$python" -c 'import sys; sys.exit(sys.version_info < (3, 11))' ||
            { echo 'Testing needs Python 3.11 or newer: set PYTHON to one.' >&2; exit 1; }
        for script in scripts/*.sh; do
            sh -n "$script"
        done
        "$python" -c 'import ast, sys; [ast.parse(open(path, encoding="utf-8").read(), path) for path in sys.argv[1:]]' scripts/*.py
        work=$(mktemp -d)
        trap 'rm -rf "$work"' EXIT
        "$python" scripts/manifest.py gizlet.toml "$work/manifest.json"
        "$python" scripts/embed.py ui/start.html ui/overlay.js "$work/ui_assets.h"
        if command -v cc >/dev/null 2>&1; then
            cc -Wall -Wextra -Werror -std=c17 -I"$work" -fsyntax-only src/main.c
            cc -Wall -Wextra -Werror -std=c17 -fsyntax-only src/launch.c
        fi
        if command -v node >/dev/null 2>&1; then
            node --check ui/overlay.js
        else
            echo 'Skipping the ui/overlay.js syntax check: Node.js is not installed.' >&2
        fi
        echo 'Static checks passed. ./scripts/dev.sh package runs the headless browser test.'
        ;;
    *)
        echo 'Usage: scripts/dev.sh {run|build|test|package}' >&2
        exit 2
        ;;
esac
