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
ZP_BACKEND="${ZP_BACKEND:-cuda}"

BRANCH_OR_TAG="${1:-main}"

echo "🐪 Building llama.cpp for branch/tag: ${BRANCH_OR_TAG}"

# --- Setup & dependencies ---
apt update -y
apt install -y git cmake build-essential libcurl4-openssl-dev

WORKDIR=$(pwd)
BIN_DIR="$(zp_bin_dir "$WORKDIR")"

# --- Locate CUDA toolkit ---
# sudo sanitizes PATH (secure_path), so nvcc on /usr/local/cuda/bin is usually
# not visible even when CUDA is installed. Find it explicitly and tell CMake.
CUDA_ROOT="${CUDA_HOME:-/usr/local/cuda}"
NVCC="$(command -v nvcc || true)"
if [[ -z "${NVCC}" ]]; then
  for c in "${CUDA_ROOT}/bin/nvcc" /usr/local/cuda-*/bin/nvcc; do
    [[ -x "$c" ]] && NVCC="$c" && break
  done
fi
if [[ -z "${NVCC}" ]]; then
  echo "❌ nvcc not found. Install the CUDA Toolkit or set CUDA_HOME." >&2
  exit 1
fi
CUDA_ROOT="$(dirname "$(dirname "$NVCC")")"
export PATH="${CUDA_ROOT}/bin:${PATH}"
echo "🔧 Using nvcc: ${NVCC} (CUDA root: ${CUDA_ROOT})"

# Build in a throwaway temp dir so the repo stays clean
BUILD_ROOT=$(mktemp -d)
trap 'rm -rf "${BUILD_ROOT}"' EXIT
REPO_DIR="${BUILD_ROOT}/llama.cpp"

# --- Clone ---
echo "📦 Cloning llama.cpp into temp dir..."
git clone https://github.com/ggml-org/llama.cpp "$REPO_DIR"

cd "$REPO_DIR"
git checkout "${BRANCH_OR_TAG}"

# --- Build ---
echo "⚙️ Configuring build..."
cmake -B build -DGGML_CUDA=ON -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_CUDA_COMPILER="${NVCC}"

echo "🚀 Compiling..."
cmake --build build --config Release -j 16

# --- Install into ./bin ---
echo "📦 Copying binaries into ${BIN_DIR}..."
mkdir -p "$BIN_DIR"

cp build/bin/llama-cli "$BIN_DIR/" || echo "⚠️ llama-cli not found!"
cp build/bin/llama-server "$BIN_DIR/" || echo "⚠️ llama-server not found!"

# --- Summary ---
echo "✅ Build complete! Binaries installed to:"
echo "   → ${BIN_DIR}"
ls -l "${BIN_DIR}/llama-cli" "${BIN_DIR}/llama-server" 2>/dev/null || true

# NOTE (multi-platform roadmap): Windows CUDA binaries cannot be produced from
# this Linux host — nvcc has no Linux→Windows cross mode. Windows CPU/Vulkan
# and macOS CPU/Metal builds are planned via cross toolchains (mingw-w64,
# osxcross); Windows+CUDA requires a native Windows+MSVC+CUDA build.
