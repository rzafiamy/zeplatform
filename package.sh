#!/usr/bin/env bash
# package.sh — bundle built binaries from bin/ into versioned tarballs under
# release/ (gitignored, like bin/ — tarballs are published to Google Drive).
#
# Usage:
#   ./package.sh                 # package every tool found under bin/
#   ./package.sh ubuntu22.04     # only artifacts for one distro
#
# Output:
#   release/<tool>-<version>-<os>-<distro>-<backend>.tar.gz
#   release/SHA256SUMS
#
# <version> is the upstream `git describe` recorded in the tool's
# build-info-<tool>.json provenance manifest (written by the build scripts);
# artifacts built before provenance existed are packaged as "unversioned".
# Each tarball contains a top-level directory named like the tarball, holding
# the binaries, any runtime libs (parakeet's libggml*.so*), and the manifest.

set -euo pipefail
shopt -s nullglob

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

DISTRO_FILTER="${1:-}"
RELEASE_DIR="release"
mkdir -p "$RELEASE_DIR"

# Files each tool owns inside a bin/<os>/<distro>/<backend>/ directory.
# llama is statically linked; parakeet ships its ggml shared libs alongside.
declare -A TOOL_FILES=(
    ["llama.cpp"]="llama-cli llama-server"
    ["parakeet.cpp"]="parakeet-cli parakeet-server libggml*.so*"
    ["kokoro.cpp"]="kokoro-cli kokoro-server"
)

# json_field <file> <dotted.path> — tiny jq substitute (python3 is a build dep).
json_field() {
    python3 - "$1" "$2" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
for k in sys.argv[2].split('.'):
    d = d[k]
print(d)
PY
}

packaged=0

for bin_dir in bin/*/*/*/; do
    bin_dir="${bin_dir%/}"
    IFS=/ read -r _ os distro backend <<< "$bin_dir"

    [[ -n "$DISTRO_FILTER" && "$distro" != "$DISTRO_FILTER" ]] && continue

    for tool in "${!TOOL_FILES[@]}"; do
        # Collect this tool's files present in the bin dir (globs expanded).
        files=()
        # read -ra: split the pattern list WITHOUT glob-expanding it against
        # the cwd (an unquoted expansion would, and nullglob would then drop
        # libggml*.so* entirely). Globs must only expand inside $bin_dir below.
        read -ra patterns <<< "${TOOL_FILES[$tool]}"
        for pattern in "${patterns[@]}"; do
            for f in "$bin_dir"/$pattern; do
                # nullglob drops unmatched globs, but plain names (no glob
                # chars) pass through verbatim — check they really exist.
                [[ -e "$f" || -L "$f" ]] && files+=("$f")
            done
        done
        [[ ${#files[@]} -eq 0 ]] && continue

        # Version from the provenance manifest, if this build wrote one.
        manifest="${bin_dir}/build-info-${tool}.json"
        version="unversioned"
        if [[ -f "$manifest" ]]; then
            version="$(json_field "$manifest" upstream.describe | tr '/' '-')"
        else
            echo "⚠️  ${tool} in ${bin_dir}: no ${manifest##*/} (built before provenance existed) — packaging as 'unversioned'."
        fi

        pkg_name="${tool}-${version}-${os}-${distro}-${backend}"
        tarball="${RELEASE_DIR}/${pkg_name}.tar.gz"

        # Stage under a top-level dir matching the tarball name; -a keeps the
        # libggml symlink chain intact.
        staging="$(mktemp -d)"
        mkdir -p "${staging}/${pkg_name}"
        cp -a "${files[@]}" "${staging}/${pkg_name}/"
        [[ -f "$manifest" ]] && cp "$manifest" "${staging}/${pkg_name}/"

        tar -C "$staging" -czf "$tarball" "$pkg_name"
        rm -rf "$staging"

        echo "📦 ${tarball}  ($(du -h "$tarball" | cut -f1))"
        packaged=$((packaged + 1))
    done
done

if [[ $packaged -eq 0 ]]; then
    echo "❌ Nothing to package under bin/${DISTRO_FILTER:+ for ${DISTRO_FILTER}}. Run ./build.sh or ./build-matrix.sh first." >&2
    exit 1
fi

# Checksums cover every tarball currently in release/, not just this run's.
(cd "$RELEASE_DIR" && sha256sum ./*.tar.gz > SHA256SUMS)

echo
echo "✅ ${packaged} package(s) in ${RELEASE_DIR}/ (checksums in ${RELEASE_DIR}/SHA256SUMS):"
ls -lh "$RELEASE_DIR"
