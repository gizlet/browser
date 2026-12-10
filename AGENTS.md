# Browser

Browser is a single-page web browser for Gizlet handhelds, built on WPE WebKit with a C shell linked against `gizlet-device-input`. Setup, controls, and key files are in [README.md](README.md).

## Commands

Run these from the repository root. `./scripts/dev.sh test` must pass before each commit. After changing `src/`, `ui/`, `scripts/`, or `gizlet.toml`, also run `./scripts/dev.sh package` on ARM64 Linux, or let CI run it on the pull request.

| Command | Does |
| --- | --- |
| `./scripts/dev.sh run` | Exits with a reminder: Browser runs only on Gizlet OS, so install the package on a handheld |
| `./scripts/dev.sh build` | Same as `package`, since the app builds only inside its ARM64 Debian chroot |
| `./scripts/dev.sh test` | Checks the shell and Python scripts, generates `manifest.json` and embedded UI assets, checks the C entrypoints when a compiler is installed, and checks `ui/overlay.js` with Node.js when it is installed. Needs Python 3.11 or newer, which `PYTHON` can select |
| `./scripts/dev.sh package` | On ARM64 Linux with sudo, builds `gizlet-device-input` (`v1.4.2`) and Browser in a Debian snapshot chroot, runs the headless smoke test, and writes the `.gzl` to `dist/` |

## Gizlet rules

- `gizlet.toml` describes the app for the Store and devices, as the [format specification](https://github.com/gizlet/gizlet/blob/main/docs/gizlet-toml.md) defines. Keep `id` and the package target compatible with released versions. Keep `[[controls]]` in step with the README's control table.
- Every push to `main` publishes `<version>-dev.<run number>` to the Store's dev channel. To publish stable, push the tag `v<version>` on a matching commit in `main`, then raise `version` in a pull request. Keep `version` plain, without a `-` or `+` suffix.
- Design for the R36S: a 640×480 screen, every action reachable with the handheld's buttons and sticks, and a physical keyboard as an alternative. Handheld and controller input comes from `gizlet-device-input` (linked as a C ABI static library from `gizlet/device-input` `v1.4.2`), while `scripts/session.sh` forwards `GIZLET_INPUT_CONFIG`, `GIZLET_SWAP_AB`, `GIZLET_VOLUME_KEYS_DEVICE`, and `GIZLET_LANG` into the sandboxed session. Keep confirm and back following the Launcher's input mapping and A/B setting.
- Browser keeps no state and uses an ephemeral network session. Store anything added later that must persist, such as bookmarks, under `GIZLET_SAVE_DIR`.
- Ship only code and assets the project may redistribute. The runtime comes from the dated Debian snapshot in `scripts/package.sh`. Keep its copyright notices in the package and follow the README's Redistribution section.
- Keep `README.md` and this file current when commands, controls, structure, or rules change.

## Stack rules

- Pin WPE and every runtime package through the snapshot date and engine version in `scripts/package.sh`, and pin `gizlet/device-input` by tag and commit in `scripts/build-device-input.sh`. Update the README when any pinned version changes.
- Keep the sandbox. The entry runs the browser with an unprivileged UID in a private mount namespace, WebKit uses bubblewrap, and the shell denies permission requests. Keep both start paths in `scripts/start.sh` and `scripts/session.sh` working: as root (loop-mount `runtime.sqfs`, `setpriv` to 65534) and without root with `GIZLET_ROOTFS` (unprivileged user namespace, browser as UID 65534 of a nested one). `./scripts/dev.sh package` smoke-tests both. Media and WebRTC stay disabled until they are validated on a handheld.
- `ui/overlay.js` runs in an isolated script world. Keep it there so pages cannot reach the keyboard or pointer.
- Changes to the display, input, Launcher handoff, or memory limits need a check on an R36S in addition to the headless smoke test.

Checked against [gizlet/skill](https://github.com/gizlet/skill) at `4ff351e26369abe9cb6c4acd7c79793f66d84317`. Use its check and fix guide to adopt newer conventions.
