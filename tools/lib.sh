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
# cpu | cuda | vulkan | metal (future). No default here: each build script
# applies its own tool default (cuda for llama/parakeet, cpu for kokoro)
# AFTER sourcing this file — defaulting here would clobber those, mislabeling
# CUDA artifacts as cpu/. Empty still lets ${ZP_BACKEND:-...} in scripts work.
ZP_BACKEND="${ZP_BACKEND:-}"
# Optional: restrict CUDA architectures (e.g. "86" or "80;86;89") to cut CUDA
# compile time dramatically. Unset = upstream default (all common archs).
ZP_CUDA_ARCHS="${ZP_CUDA_ARCHS:-}"
# Zeplatform repo root, used for build provenance. /work inside the containers.
ZP_SRC_DIR="${ZP_SRC_DIR:-$(pwd)}"
# Distro tag of the build environment (e.g. ubuntu22.04, ubuntu24.04).
# Determines the glibc/driver floor baked into CUDA binaries —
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

# Install apt packages only if some are missing. The Docker image ships every
# build dependency, so inside the containers this skips the apt update/install
# round-trip entirely (previously ~30-60s per build script run).
zp_apt_install() {
    local missing=()
    local pkg
    for pkg in "$@"; do
        dpkg -s "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
    done
    if [[ ${#missing[@]} -eq 0 ]]; then
        zp_log "All apt dependencies present, skipping apt."
        return 0
    fi
    zp_log "Installing missing packages: ${missing[*]}"
    apt-get update -y
    apt-get install -y --no-install-recommends "${missing[@]}"
}

# Route compilations through ccache when available (installed in the Docker
# image, persisted across builds via the ccache volume in docker-compose.yml).
# CMake >= 3.17 picks these env vars up natively for every language.
zp_enable_ccache() {
    if command -v ccache >/dev/null 2>&1; then
        export CMAKE_C_COMPILER_LAUNCHER=ccache
        export CMAKE_CXX_COMPILER_LAUNCHER=ccache
        export CMAKE_CUDA_COMPILER_LAUNCHER=ccache
        zp_log "ccache enabled ($(ccache -s 2>/dev/null | grep -m1 -iE 'cache size|hits' || echo 'stats unavailable'))"
    else
        zp_log "ccache not found — builds will not be cached."
    fi
}

# Clone <url> at <ref> into <dest>, shallow when possible. A depth-1 clone of a
# branch or tag skips the full upstream history (llama.cpp's is >1 GB); a raw
# commit SHA can't be shallow-cloned by name, so fall back to a full clone.
# Extra args (e.g. --recursive) are forwarded to git clone.
zp_clone() {
    local url="$1" ref="$2" dest="$3"
    shift 3
    if git clone --depth 1 --branch "$ref" --shallow-submodules "$@" "$url" "$dest" 2>/dev/null; then
        return 0
    fi
    zp_log "'$ref' is not a branch/tag — falling back to a full clone."
    git clone "$@" "$url" "$dest"
    git -C "$dest" checkout "$ref"
    git -C "$dest" submodule update --init --recursive
}

# Best-effort git queries that never fail the build (e.g. running outside a
# git checkout, or a container git that lacks safe.directory for /work).
zp_git() {
    git -C "$1" "${@:2}" 2>/dev/null || echo "unknown"
}

# Write a provenance manifest next to the built binaries so every artifact can
# be traced back to the exact upstream commit and zeplatform revision.
#   zp_write_build_info <tool> <upstream_url> <requested_ref> <src_dir> <bin_dir>
zp_write_build_info() {
    local tool="$1" upstream_url="$2" requested_ref="$3" src_dir="$4" bin_dir="$5"
    local manifest="${bin_dir}/build-info-${tool}.json"

    local zp_dirty="false"
    [[ -n "$(git -C "$ZP_SRC_DIR" status --porcelain 2>/dev/null)" ]] && zp_dirty="true"

    cat > "$manifest" <<EOF
{
  "tool": "${tool}",
  "upstream": {
    "repo": "${upstream_url}",
    "ref_requested": "${requested_ref}",
    "commit": "$(zp_git "$src_dir" rev-parse HEAD)",
    "describe": "$(zp_git "$src_dir" describe --tags --always)"
  },
  "zeplatform": {
    "commit": "$(zp_git "$ZP_SRC_DIR" rev-parse HEAD)",
    "describe": "$(zp_git "$ZP_SRC_DIR" describe --tags --always)",
    "branch": "$(zp_git "$ZP_SRC_DIR" rev-parse --abbrev-ref HEAD)",
    "dirty": ${zp_dirty}
  },
  "target": {
    "os": "${ZP_OS}",
    "distro": "${ZP_DISTRO}",
    "backend": "${ZP_BACKEND}"
  },
  "toolchain": {
    "cmake": "$(cmake --version 2>/dev/null | head -n1 | grep -oP '\d+\.\d+\.\d+' || echo unknown)",
    "gcc": "$("${CC:-gcc}" -dumpfullversion 2>/dev/null || echo unknown)",
    "nvcc": "$(nvcc --version 2>/dev/null | grep -oP 'release \K[\d.]+' || echo unknown)",
    "ccache": "$([[ -n "${CMAKE_CXX_COMPILER_LAUNCHER:-}" ]] && echo true || echo false)"
  },
  "built_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF
    zp_log "Build provenance written to ${manifest}"
}

# Ensures `cmake` on PATH is at least $1 (e.g. "3.28"). Distro apt packages
# lag upstream CMake (e.g. Ubuntu 22.04 ships 3.22, 24.04 ships 3.28), and
# different ggml projects pin different minimums, so apt alone can't satisfy
# every build across every supported distro. Falls back to a pip-installed
# cmake wheel, which always carries a current release.
zp_ensure_cmake_min() {
    local required="$1"
    local current
    current="$(cmake --version | head -n1 | grep -oP '\d+\.\d+\.\d+')"
    if [[ "$(printf '%s\n' "${required}" "${current}" | sort -V | head -n1)" == "${required}" ]]; then
        return 0
    fi
    echo "🔧 System CMake ${current} < ${required}; installing a newer CMake via pip..."
    zp_apt_install python3-pip
    # PIP_BREAK_SYSTEM_PACKAGES: lets pip install into the system environment on
    # PEP 668 distros (Ubuntu >= 23.04); silently ignored by older pip.
    PIP_BREAK_SYSTEM_PACKAGES=1 python3 -m pip install --upgrade "cmake>=${required}"
    hash -r
    current="$(cmake --version | head -n1 | grep -oP '\d+\.\d+\.\d+')"
    if [[ "$(printf '%s\n' "${required}" "${current}" | sort -V | head -n1)" != "${required}" ]]; then
        echo "❌ CMake ${current} found, but >= ${required} is required." >&2
        exit 1
    fi
    echo "🔧 Using CMake ${current} ($(command -v cmake))"
}
