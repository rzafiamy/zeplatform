#!/usr/bin/env bash
# build-ggml-kokoro.cpp.sh
# Build kokoro.cpp (TTS) for a given branch or tag and install binaries into ./bin/.
# Nothing is left behind in the repo: cloning and building happen in a temp dir.
#
# Unlike llama/parakeet, kokoro.cpp statically links ONNX Runtime, zlib, simdutf
# and cpp-httplib, so the resulting kokoro-cli / kokoro-server are standalone —
# no libggml*.so to copy and no patchelf/RPATH fix-ups are needed.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

zp_require_linux_host
ZP_OS="linux"
ZP_BACKEND="${ZP_BACKEND:-cpu}"
if [[ "$ZP_BACKEND" != "cpu" ]]; then
    echo "❌ kokoro.cpp is CPU-only (statically linked ONNX Runtime); ZP_BACKEND='${ZP_BACKEND}' is not supported." >&2
    exit 1
fi

BRANCH_OR_TAG="${1:-v0.1.0}"
UPSTREAM_URL="https://github.com/rzafiamy/kokoro.cpp"

echo "🗣️  Building kokoro.cpp for branch/tag: ${BRANCH_OR_TAG}"

# --- Setup & dependencies ---
# kokoro.cpp needs a C++20 toolchain + CMake; FetchContent pulls the rest.
# libssl-dev: OpenSSL headers so cpp-httplib builds kokoro-server with HTTPS.
zp_apt_install git cmake build-essential libssl-dev

# kokoro.cpp's CMakeLists.txt requires CMake >= 3.28.
zp_ensure_cmake_min "3.28"

# kokoro.cpp's headers declare std::string variables inside constexpr
# functions — allowed since C++23 (P2242), which GCC accepts from GCC 12 on
# even in -std=c++20 mode. Ubuntu 22.04's default GCC 11 hard-errors on it
# ("variable of non-literal type in constexpr function"), so build with
# gcc-12 there.
if [[ "$(gcc -dumpversion | cut -d. -f1)" -lt 12 ]]; then
    zp_apt_install gcc-12 g++-12
    export CC=gcc-12 CXX=g++-12
    zp_log "Default GCC $(gcc -dumpversion) is too old for kokoro.cpp; using g++-12."
fi

WORKDIR=$(pwd)
BIN_DIR="$(zp_bin_dir "$WORKDIR")"

# Build in a throwaway temp dir so the repo stays clean.
BUILD_ROOT=$(mktemp -d)
trap 'rm -rf "${BUILD_ROOT}"' EXIT
REPO_DIR="${BUILD_ROOT}/kokoro.cpp"

# --- Clone (shallow when the ref is a branch/tag) ---
echo "📦 Cloning kokoro.cpp into temp dir..."
zp_clone "$UPSTREAM_URL" "$BRANCH_OR_TAG" "$REPO_DIR"

cd "$REPO_DIR"

# --- Build ---
echo "⚙️  Configuring build..."
zp_enable_ccache
cmake -B build \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_CLI=ON \
    -DBUILD_SERVER=ON

echo "🚀 Compiling (this fetches + statically links ONNX Runtime, may take a while)..."
cmake --build build --config Release -j "$(nproc)"

# --- Install into ./bin ---
echo "📦 Copying binaries into ${BIN_DIR}..."
mkdir -p "$BIN_DIR"
# kokoro.cpp writes its executables into <repo>/bin via RUNTIME_OUTPUT_DIRECTORY.
cp "${REPO_DIR}/bin/kokoro-server" "$BIN_DIR/" || echo "⚠️ kokoro-server not found!"
cp "${REPO_DIR}/bin/kokoro-cli"    "$BIN_DIR/" || echo "⚠️ kokoro-cli not found!"

# --- Provenance ---
zp_write_build_info "kokoro.cpp" "$UPSTREAM_URL" "$BRANCH_OR_TAG" "$REPO_DIR" "$BIN_DIR"

# --- Summary ---
echo "✅ Build complete! Binaries installed to:"
echo "   → ${BIN_DIR}"
ls -l "${BIN_DIR}/kokoro-"* 2>/dev/null || true
echo
echo "ℹ️  Pull a TTS model with:  zallama pull kokoro:82m"
