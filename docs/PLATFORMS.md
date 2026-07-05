# Platform roadmap

zeplatform currently builds **Linux** binaries only, produced from a Linux
host (bare metal or the `linux-build-*` Docker services), across two Ubuntu
bases (22.04 / 24.04) to cover a range of driver/glibc floors. Ubuntu 20.04 is
not supported: its apt cmake (3.16) can't be bridged to the CMake >= 3.28
that kokoro.cpp requires without diverging further from the other distros,
so it was dropped from the matrix. The layout is designed so Windows and
macOS targets can be added without restructuring:

```
bin/<os>/<distro>/<backend>/
  linux/ubuntu22.04/cuda/   llama-cli, llama-server, parakeet-cli, parakeet-server
  linux/ubuntu24.04/cuda/   ...
  linux/ubuntu22.04/cpu/    kokoro-cli, kokoro-server
  ...
```

`ZP_OS`, `ZP_DISTRO`, and `ZP_BACKEND` (see [tools/lib.sh](../tools/lib.sh))
are the knobs every build script reads to decide where artifacts land —
adding a platform means adding a branch there and a new `build-*` script
variant, not rewriting existing ones. `ZP_DISTRO` is auto-detected from
`/etc/os-release` inside each container, so the distro builds never collide
when run back-to-back.

## What's next, and why it isn't done from this Linux host

| Target                | Feasible from Linux? | Notes |
|------------------------|----------------------|-------|
| Linux (CPU/CUDA/Vulkan) | ✅ yes | current default |
| Windows (CPU/Vulkan)   | ✅ yes, via `mingw-w64` cross toolchain | not yet scaffolded |
| Windows (CUDA)         | ❌ no | `nvcc` has no Linux→Windows cross mode; requires a native Windows host with MSVC + CUDA Toolkit installed, or a `windows-latest` CI runner |
| macOS (CPU/Metal)      | ✅ yes, via `osxcross` | requires the Apple SDK, which must be obtained legally from Xcode by whoever runs the build — cannot be redistributed in this repo |

## When you're back on Windows/Mac hardware

- **Windows**: build natively with MSVC + CUDA Toolkit installed, or add a
  `tools/build-*-windows.ps1` / mingw cross Dockerfile for the CPU/Vulkan case.
- **macOS**: build natively (Metal works out of the box on Apple Silicon), or
  set up `osxcross` in a container using your own Xcode SDK to cross-compile
  from Linux for CPU/Metal.

Until then, `ZP_OS=linux` is the only supported value and is enforced by
`zp_require_linux_host` in [tools/lib.sh](../tools/lib.sh).

## CUDA/glibc compatibility (Linux builds)

CUDA binaries are not portable across arbitrary Linux machines the way the
statically-linked kokoro binary is. Two floors get baked in at build time by
the Docker base image tag:

- **NVIDIA driver**: the CUDA *runtime* version the binary links against must
  be supported by the driver installed on whatever machine runs it. Newer
  toolkit → newer minimum driver.
- **glibc**: tied to the Ubuntu release inside the image. A binary built on
  Ubuntu 22.04 (glibc 2.35) will refuse to run on an older distro with
  `... GLIBC_2.35 not found`, independent of CUDA entirely.

`docker/linux.Dockerfile` takes this as a build arg so it can be tuned per
deployment target instead of hardcoded. Two pinned combinations are wired
up as separate compose services so you can build (or ship) either of them:

| Service | Ubuntu | CUDA_TAG | glibc | Min. driver (approx.) |
|---|---|---|---|---|
| `linux-build-ubuntu22.04` | 22.04 | `12.4.1-devel-ubuntu22.04` | 2.35 | ≥ 550.x |
| `linux-build-ubuntu24.04` | 24.04 | `12.9.2-devel-ubuntu24.04` | 2.39 | ≥ 575.x |

```bash
# build + run all tools for one distro
docker compose run --rm linux-build-ubuntu22.04 all

# build + run all tools for every distro in one pass
./build-matrix.sh

# just one distro via the matrix script
./build-matrix.sh ubuntu22.04

# ad-hoc override of the legacy single "linux-build" alias
CUDA_TAG=12.4.1-devel-ubuntu22.04 docker compose build linux-build
```

Rule of thumb: ship the **oldest** distro's binary that still supports the
GPU features you need, to whatever target machine you don't control the
driver on. Build both when you don't know the target ahead of time —
`build-matrix.sh` keeps their outputs separated under `bin/linux/<distro>/`
so nothing overwrites anything else.
