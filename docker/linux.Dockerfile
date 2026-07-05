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
#   docker build --build-arg CUDA_TAG=12.4.1-devel-ubuntu22.04 -f docker/linux.Dockerfile .
#
# Known-good tags per Ubuntu base (see docs/PLATFORMS.md for the full matrix):
#   ubuntu20.04 -> 12.1.1-devel-ubuntu20.04
#   ubuntu22.04 -> 12.4.1-devel-ubuntu22.04
#   ubuntu24.04 -> 12.9.2-devel-ubuntu24.04
ARG CUDA_TAG=12.1.1-devel-ubuntu20.04

FROM nvidia/cuda:${CUDA_TAG}

RUN apt-get update -y && apt-get install -y --no-install-recommends \
    git \
    cmake \
    build-essential \
    libcurl4-openssl-dev \
    patchelf \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /work

ENTRYPOINT ["/work/build.sh"]
