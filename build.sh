#!/usr/bin/env bash
# build.sh — single entry point to build zallama's native tools.
#
# Usage:
#   ./build.sh <tool> [branch_or_tag]
#
# Tools:
#   llama      llama.cpp    (CUDA backend)
#   parakeet   parakeet.cpp (CUDA backend)
#   kokoro     kokoro.cpp   (CPU backend, statically linked)
#   all        build every tool with its default backend
#
# Env:
#   ZP_OS       target OS      (default: linux — only supported value today)
#   ZP_BACKEND  override backend for a single tool (cpu|cuda|vulkan)
#
# Artifacts land in ./bin/<os>/<backend>/. Windows and macOS targets are not
# built by this host yet; see docs/PLATFORMS.md for the cross-compile roadmap.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLS_DIR="${SCRIPT_DIR}/tools"

usage() {
    grep '^#' "$0" | sed -e '1d' -e 's/^# \{0,1\}//'
    exit 1
}

TOOL="${1:-}"
[[ -z "$TOOL" ]] && usage
shift || true

case "$TOOL" in
    llama)    "${TOOLS_DIR}/build-ggml-llama.cpp.sh" "$@" ;;
    parakeet) "${TOOLS_DIR}/build-ggml-parakeet.cpp.sh" "$@" ;;
    kokoro)   "${TOOLS_DIR}/build-ggml-kokoro.cpp.sh" "$@" ;;
    all)
        "${TOOLS_DIR}/build-ggml-llama.cpp.sh"
        "${TOOLS_DIR}/build-ggml-parakeet.cpp.sh"
        "${TOOLS_DIR}/build-ggml-kokoro.cpp.sh"
        ;;
    -h|--help) usage ;;
    *)
        echo "❌ Unknown tool: ${TOOL}" >&2
        usage
        ;;
esac
