#!/usr/bin/env bash
# lib.sh — shared helpers for zeplatform build-*.sh scripts.
#
# Every build script sources this file. It centralizes the target layout
# (bin/<os>/<backend>/...) so that adding Windows or macOS later is a matter
# of adding a backend branch, not restructuring the scripts.
#
# Supported ZP_OS values today: linux
# Reserved for later:            windows, macos

set -euo pipefail

ZP_OS="${ZP_OS:-linux}"
ZP_BACKEND="${ZP_BACKEND:-cpu}"   # cpu | cuda | vulkan | metal (future)
# Distro tag of the build environment (e.g. ubuntu20.04, ubuntu22.04,
# ubuntu24.04). Determines the glibc/driver floor baked into CUDA binaries —
# see docs/PLATFORMS.md. Detected automatically inside the Linux containers;
# override with ZP_DISTRO if building on a bare-metal host directly.
ZP_DISTRO="${ZP_DISTRO:-$(. /etc/os-release 2>/dev/null && echo "ubuntu${VERSION_ID:-unknown}" || echo unknown)}"

zp_require_linux_host() {
    if [[ "$(uname -s)" != "Linux" ]]; then
        echo "❌ This build must run on a Linux host (got $(uname -s))." >&2
        exit 1
    fi
}

# Output directory for a given tool, namespaced by target OS + distro +
# backend so artifacts for different Ubuntu bases (and, later, Windows/macOS)
# never collide when built side by side.
zp_bin_dir() {
    local workdir="$1"
    echo "${workdir}/bin/${ZP_OS}/${ZP_DISTRO}/${ZP_BACKEND}"
}

zp_log() {
    echo "🔧 [$ZP_OS/$ZP_DISTRO/$ZP_BACKEND] $*"
}
