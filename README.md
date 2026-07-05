# Zeplatform

![status](https://img.shields.io/badge/status-active-brightgreen)
![platform](https://img.shields.io/badge/platform-linux-blue)
![license](https://img.shields.io/badge/license-MIT-lightgrey)

Cross-platform build pipeline for the native inference tools embedded in
**[zallama](https://github.com/rzafiamy)** — a self-hosted, multimodal LLM
runtime. Zeplatform builds and packages the ggml-based binaries (LLM, ASR,
TTS) that ship inside the zallama app on Windows, Linux, and macOS.

> **Current status:** Linux builds only. The directory layout, env knobs, and
> scripts are structured for multi-OS from day one — see
> [docs/PLATFORMS.md](docs/PLATFORMS.md) for the Windows/macOS roadmap and why
> they aren't built yet from this host.

## Project tree

```
zeplatform/
├── build.sh                      # single entry point: ./build.sh <tool> [branch]
├── build-matrix.sh               # build every tool across all Ubuntu bases
├── docker-compose.yml            # linux-build-ubuntu{20,22,24}.04 services (CUDA-enabled)
├── docker/
│   └── linux.Dockerfile          # reproducible native Linux build image (CUDA_TAG arg)
├── docs/
│   └── PLATFORMS.md              # cross-platform roadmap & compatibility matrix
├── tools/
│   ├── lib.sh                    # shared helpers (bin/<os>/<distro>/<backend> layout)
│   ├── build-ggml-llama.cpp.sh   # llama.cpp    (CUDA)
│   ├── build-ggml-parakeet.cpp.sh# parakeet.cpp (CUDA, ASR)
│   └── build-ggml-kokoro.cpp.sh  # kokoro.cpp   (CPU, TTS, statically linked)
└── bin/
    └── linux/
        ├── ubuntu20.04/{cuda,cpu}/
        ├── ubuntu22.04/{cuda,cpu}/
        └── ubuntu24.04/{cuda,cpu}/
```

## Tools built

| Tool | Purpose | Backend (Linux) | Upstream |
|------|---------|------------------|----------|
| [llama.cpp](https://github.com/ggml-org/llama.cpp) | LLM inference | CUDA | ggml-org/llama.cpp |
| [parakeet.cpp](https://github.com/rzafiamy/parakeet.cpp) | Speech-to-text (ASR) | CUDA | rzafiamy/parakeet.cpp |
| [kokoro.cpp](https://github.com/rzafiamy/kokoro.cpp) | Text-to-speech (TTS) | CPU (statically linked ONNX Runtime) | rzafiamy/kokoro.cpp |

## Quick start (bare metal)

```bash
# Build one tool
./build.sh llama              # optional: ./build.sh llama <branch-or-tag>
./build.sh parakeet
./build.sh kokoro

# Build everything
./build.sh all
```

Binaries land in `bin/linux/<distro>/<backend>/` (distro auto-detected from
`/etc/os-release`). Each `build-*.sh` clones and builds in a temp directory —
nothing but the final binaries (and, for parakeet, its `libggml*.so` runtime
libs) is left behind in the repo.

## Quick start (Docker)

Building inside the provided CUDA-enabled containers keeps your host
toolchain untouched and matches the environment CI would use. Three Ubuntu
bases are available so you can target whatever driver/glibc floor your
deployment machines need — see the compatibility matrix in
[docs/PLATFORMS.md](docs/PLATFORMS.md#cudaglibc-compatibility-linux-builds):

```bash
# one distro, all tools
docker compose run --rm linux-build-ubuntu20.04 all
docker compose run --rm linux-build-ubuntu22.04 all
docker compose run --rm linux-build-ubuntu24.04 all

# or a single tool on a specific distro
docker compose run --rm linux-build-ubuntu22.04 llama main

# every distro, every tool, in one pass
./build-matrix.sh
# or just one distro via the matrix script
./build-matrix.sh ubuntu24.04
```

Requires the [NVIDIA Container Toolkit](https://github.com/NVIDIA/nvidia-container-toolkit)
for GPU access during CUDA builds.

## Environment knobs

| Variable | Default | Purpose |
|----------|---------|---------|
| `ZP_OS` | `linux` | Target OS. Only `linux` is supported today; enforced by `zp_require_linux_host` in [tools/lib.sh](tools/lib.sh). |
| `ZP_DISTRO` | auto-detected from `/etc/os-release` | Distro subfolder under `bin/linux/`, keeps ubuntu20/22/24 artifacts separate. |
| `ZP_BACKEND` | tool-specific (`cuda` for llama/parakeet, `cpu` for kokoro) | Backend subfolder under `bin/linux/<distro>/`. |

## Roadmap

See [docs/PLATFORMS.md](docs/PLATFORMS.md) for the Windows and macOS plan,
including why Windows+CUDA specifically requires a native Windows build host
rather than cross-compilation.
