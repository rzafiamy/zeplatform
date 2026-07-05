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
├── zepl                          # ⭐ friendly CLI: zepl build / package / list / shell / clean
├── build.sh                      # single entry point: ./build.sh <tool> [branch]
├── build-matrix.sh               # build every tool across all Ubuntu bases
├── package.sh                    # bundle bin/ artifacts into release/ tarballs
├── docker-compose.yml            # linux-build-ubuntu{22,24}.04 services (CUDA-enabled)
├── docker/
│   └── linux.Dockerfile          # reproducible native Linux build image (CUDA_TAG arg)
├── docs/
│   └── PLATFORMS.md              # cross-platform roadmap & compatibility matrix
├── tools/
│   ├── lib.sh                    # shared helpers (bin/<os>/<distro>/<backend> layout)
│   ├── build-ggml-llama.cpp.sh   # llama.cpp    (CUDA)
│   ├── build-ggml-parakeet.cpp.sh# parakeet.cpp (CUDA, ASR)
│   └── build-ggml-kokoro.cpp.sh  # kokoro.cpp   (CPU, TTS, statically linked)
├── bin/                          # raw build output (gitignored)
│   └── linux/
│       ├── ubuntu22.04/{cuda,cpu}/
│       └── ubuntu24.04/{cuda,cpu}/
└── release/                      # versioned tarballs + SHA256SUMS (gitignored, shipped via Google Drive)
```

## Tools built

| Tool | Purpose | Backend (Linux) | Upstream |
|------|---------|------------------|----------|
| [llama.cpp](https://github.com/ggml-org/llama.cpp) | LLM inference | CUDA | ggml-org/llama.cpp |
| [parakeet.cpp](https://github.com/rzafiamy/parakeet.cpp) | Speech-to-text (ASR) | CUDA | rzafiamy/parakeet.cpp |
| [kokoro.cpp](https://github.com/rzafiamy/kokoro.cpp) | Text-to-speech (TTS) | CPU (statically linked ONNX Runtime) | rzafiamy/kokoro.cpp |

## Quick start — the `zepl` CLI

`zepl` wraps the whole pipeline (Docker images, compose services, env flags,
packaging) behind one command, with auto-`sudo` for docker when needed:

```bash
./zepl build                        # every tool × every distro
./zepl build llama                  # one tool, all distros
./zepl build llama -d ubuntu22.04   # one tool, one distro
./zepl build llama -r b9873 -a 86   # pinned upstream ref, RTX 30xx archs only
./zepl package                      # bundle bin/ into release/ tarballs
./zepl list                         # what's built (versions, commits, backends)
./zepl shell ubuntu24.04            # poke around inside a build container
./zepl clean cache                  # reset the ccache volume
```

Add `-n`/`--dry-run` to any `build` to preview the exact commands. Run
`./zepl help` for the full reference. The sections below document the
underlying scripts `zepl` drives, which remain usable directly.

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
toolchain untouched and matches the environment CI would use. Two Ubuntu
bases are available so you can target whatever driver/glibc floor your
deployment machines need — see the compatibility matrix in
[docs/PLATFORMS.md](docs/PLATFORMS.md#cudaglibc-compatibility-linux-builds):

```bash
# one distro, all tools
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
| `ZP_DISTRO` | auto-detected from `/etc/os-release` | Distro subfolder under `bin/linux/`, keeps ubuntu22/24 artifacts separate. |
| `ZP_BACKEND` | tool-specific (`cuda` for llama/parakeet, `cpu` for kokoro) | Backend that is **compiled** (cmake flags) and the subfolder under `bin/linux/<distro>/`. llama/parakeet accept `cpu` or `cuda`; kokoro is CPU-only. |
| `ZP_CUDA_ARCHS` | unset (upstream default: all common archs) | Restrict CUDA architectures, e.g. `86` or `80;86;89`. The single biggest CUDA compile-time reducer when you only target known GPUs. |

## Build speed

Several layers keep rebuilds fast:

- **Shallow clones** — upstream repos are cloned with `--depth 1` when the ref
  is a branch or tag (llama.cpp's full history is >1 GB), falling back to a
  full clone only for raw commit SHAs.
- **ccache** — installed in the Docker image and persisted in the `ccache`
  named volume, so a warm rebuild skips most compilation. Enabled
  automatically on bare metal too if `ccache` is on `PATH`.
- **No redundant setup** — apt/pip steps are skipped when the dependencies are
  already present (always the case inside the Docker image, which also bakes
  in a CMake >= 3.28).
- **`ZP_CUDA_ARCHS`** — compile CUDA kernels only for the GPU generations you
  ship to (see table above).

Inspect or reset the compiler cache with:

```bash
docker compose run --rm --entrypoint ccache linux-build-ubuntu22.04 -s   # stats
docker volume rm zeplatform_ccache                                       # reset
```

## Build traceability

Every build writes a `build-info-<tool>.json` manifest next to the binaries
(e.g. `bin/linux/ubuntu22.04/cuda/build-info-llama.cpp.json`) recording:

- **upstream** — repo URL, the ref you requested, and the exact commit +
  `git describe` that was actually built
- **zeplatform** — commit, tag/describe, branch, and whether the working tree
  was dirty at build time
- **target** — OS / distro / backend the binary was built for
- **toolchain** — CMake, GCC, and CUDA versions used, and whether ccache was on
- **built_at** — UTC timestamp

This makes any shipped binary traceable back to the exact upstream and
zeplatform revisions that produced it.

## Packaging releases

`bin/` is gitignored (raw, rebuildable, huge). To ship binaries, bundle them
into versioned tarballs under `release/` (also gitignored — upload the
tarballs to Google Drive to publish them):

```bash
./package.sh                 # package every tool found under bin/
./package.sh ubuntu22.04     # only one distro's artifacts
```

This produces `release/<tool>-<version>-<os>-<distro>-<backend>.tar.gz`
(e.g. `llama.cpp-b9873-linux-ubuntu22.04-cuda.tar.gz`), where `<version>` is
the upstream `git describe` taken from the tool's provenance manifest — which
is also included inside the tarball. A `release/SHA256SUMS` file is
regenerated on every run; verify downloads with:

```bash
cd release && sha256sum -c SHA256SUMS
```

## Roadmap

See [docs/PLATFORMS.md](docs/PLATFORMS.md) for the Windows and macOS plan,
including why Windows+CUDA specifically requires a native Windows build host
rather than cross-compilation.
