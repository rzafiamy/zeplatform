# linux.Dockerfile — reproducible native Linux build environment for zallama's
# tools (llama.cpp, parakeet.cpp, kokoro.cpp).
#
# CUDA-enabled base so llama/parakeet CUDA backends build out of the box.
# Run with the repo mounted at /work and GPU access (--gpus all) if you want
# CUDA builds to actually link against a real driver at build/link time.
#
# CUDA_TAG picks the CUDA toolkit + Ubuntu base, which determines two runtime
# floors on whatever machine ends up running the built binary:
#   - minimum NVIDIA driver version (must support this CUDA version)
#   - minimum glibc version (tied to the Ubuntu release)
# Older CUDA_TAG = binaries run on more machines, at the cost of newer GPU
# features/optimizations. Override at build time, e.g.:
#   docker build --build-arg CUDA_TAG=12.9.2-devel-ubuntu24.04 -f docker/linux.Dockerfile .
#
# Ubuntu 20.04 is not supported: its apt cmake (3.16) is too old for
# llama.cpp's CUDA backend, which requires CMake >= 3.18.
#
# Known-good tags per Ubuntu base (see docs/PLATFORMS.md for the full matrix):
#   ubuntu22.04 -> 12.4.1-devel-ubuntu22.04
#   ubuntu24.04 -> 12.9.2-devel-ubuntu24.04
ARG CUDA_TAG=12.4.1-devel-ubuntu22.04

FROM nvidia/cuda:${CUDA_TAG}

# Avoids the tzdata package (a transitive dependency pulled in by the base
# image) blocking the build on an interactive "Geographic area" TTY prompt.
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Etc/UTC

RUN apt-get update -y && apt-get install -y --no-install-recommends \
    git \
    cmake \
    build-essential \
    libcurl4-openssl-dev \
    libssl-dev \
    patchelf \
    ccache \
    python3-pip \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Bake a current CMake into the image (kokoro.cpp needs >= 3.28; Ubuntu 22.04's
# apt cmake is 3.22), so zp_ensure_cmake_min never has to pip-install at build
# time. PIP_BREAK_SYSTEM_PACKAGES covers PEP 668 distros (Ubuntu >= 23.04) and
# is ignored by older pip.
ENV PIP_BREAK_SYSTEM_PACKAGES=1
RUN python3 -m pip install --no-cache-dir "cmake>=3.28"

# kokoro.cpp needs GCC >= 12 (its headers use C++23-relaxed constexpr rules,
# P2242). Ubuntu 22.04 bases default to GCC 11, so ship gcc-12 alongside —
# build-ggml-kokoro.cpp.sh selects it via CC/CXX. No-op on newer bases.
RUN if [ "$(gcc -dumpversion | cut -d. -f1)" -lt 12 ]; then \
        apt-get update -y \
        && apt-get install -y --no-install-recommends gcc-12 g++-12 \
        && rm -rf /var/lib/apt/lists/*; \
    fi

# The repo is bind-mounted at /work but owned by the host user; without this,
# git refuses to read it ("dubious ownership") and build provenance
# (build-info-*.json) would record "unknown" for the zeplatform revision.
RUN git config --global --add safe.directory /work

# Persist the compiler cache across containers (see the ccache volume in
# docker-compose.yml). Warm-cache rebuilds skip most compilation entirely.
ENV CCACHE_DIR=/ccache

WORKDIR /work

ENTRYPOINT ["/work/build.sh"]
