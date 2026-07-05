#!/usr/bin/env bash
# build-ggml-llama.cpp.sh
# Build llama.cpp for a given branch or tag and install binaries into ./bin/
# Nothing is left behind in the repo: cloning and building happen in a temp dir.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

zp_require_linux_host
ZP_OS="linux"
# Backend drives BOTH the cmake flags and the bin/<...>/<backend>/ label.
ZP_BACKEND="${ZP_BACKEND:-cuda}"
case "$ZP_BACKEND" in
    cpu|cuda) ;;
    *) echo "❌ llama.cpp: unsupported ZP_BACKEND '${ZP_BACKEND}' (cpu|cuda)." >&2; exit 1 ;;
esac

BRANCH_OR_TAG="${1:-master}"
UPSTREAM_URL="https://github.com/ggml-org/llama.cpp"

echo "🐪 Building llama.cpp for branch/tag: ${BRANCH_OR_TAG}"

# --- Setup & dependencies ---
# libssl-dev: OpenSSL headers so cpp-httplib builds llama-server with HTTPS.
zp_apt_install git cmake build-essential libcurl4-openssl-dev libssl-dev

# llama.cpp's CUDA backend requires CMake >= 3.18.
zp_ensure_cmake_min "3.18"

WORKDIR=$(pwd)
BIN_DIR="$(zp_bin_dir "$WORKDIR")"

# --- Backend cmake flags ---
BACKEND_FLAGS=()
if [[ "$ZP_BACKEND" == "cuda" ]]; then
  # Locate the CUDA toolkit. sudo sanitizes PATH (secure_path), so nvcc on
  # /usr/local/cuda/bin is usually not visible even when CUDA is installed.
  # Find it explicitly and tell CMake.
  CUDA_ROOT="${CUDA_HOME:-/usr/local/cuda}"
  NVCC="$(command -v nvcc || true)"
  if [[ -z "${NVCC}" ]]; then
    for c in "${CUDA_ROOT}/bin/nvcc" /usr/local/cuda-*/bin/nvcc; do
      [[ -x "$c" ]] && NVCC="$c" && break
    done
  fi
  if [[ -z "${NVCC}" ]]; then
    echo "❌ nvcc not found. Install the CUDA Toolkit or set CUDA_HOME," >&2
    echo "   or build the CPU backend instead: ZP_BACKEND=cpu (zepl build llama -b cpu)." >&2
    exit 1
  fi
  CUDA_ROOT="$(dirname "$(dirname "$NVCC")")"
  export PATH="${CUDA_ROOT}/bin:${PATH}"
  echo "🔧 Using nvcc: ${NVCC} (CUDA root: ${CUDA_ROOT})"
  BACKEND_FLAGS+=(-DGGML_CUDA=ON -DCMAKE_CUDA_COMPILER="${NVCC}")
  [[ -n "$ZP_CUDA_ARCHS" ]] && BACKEND_FLAGS+=(-DCMAKE_CUDA_ARCHITECTURES="${ZP_CUDA_ARCHS}")
else
  BACKEND_FLAGS+=(-DGGML_CUDA=OFF)
fi

# Build in a throwaway temp dir so the repo stays clean
BUILD_ROOT=$(mktemp -d)
trap 'rm -rf "${BUILD_ROOT}"' EXIT
REPO_DIR="${BUILD_ROOT}/llama.cpp"

# --- Clone (shallow when the ref is a branch/tag) ---
echo "📦 Cloning llama.cpp into temp dir..."
zp_clone "$UPSTREAM_URL" "$BRANCH_OR_TAG" "$REPO_DIR"

cd "$REPO_DIR"

# --- Build ---
echo "⚙️ Configuring build (backend: ${ZP_BACKEND})..."
zp_enable_ccache
cmake -B build -DBUILD_SHARED_LIBS=OFF "${BACKEND_FLAGS[@]}"

echo "🚀 Compiling..."
cmake --build build --config Release -j "$(nproc)"

# --- Install into ./bin ---
echo "📦 Copying binaries into ${BIN_DIR}..."
mkdir -p "$BIN_DIR"

cp build/bin/llama-cli "$BIN_DIR/" || echo "⚠️ llama-cli not found!"
cp build/bin/llama-server "$BIN_DIR/" || echo "⚠️ llama-server not found!"

# --- Provenance ---
zp_write_build_info "llama.cpp" "$UPSTREAM_URL" "$BRANCH_OR_TAG" "$REPO_DIR" "$BIN_DIR"

# --- Summary ---
echo "✅ Build complete! Binaries installed to:"
echo "   → ${BIN_DIR}"
ls -l "${BIN_DIR}/llama-cli" "${BIN_DIR}/llama-server" 2>/dev/null || true

# NOTE (multi-platform roadmap): Windows CUDA binaries cannot be produced from
# this Linux host — nvcc has no Linux→Windows cross mode. Windows CPU/Vulkan
# and macOS CPU/Metal builds are planned via cross toolchains (mingw-w64,
# osxcross); Windows+CUDA requires a native Windows+MSVC+CUDA build.
