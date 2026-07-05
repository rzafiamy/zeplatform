#!/usr/bin/env bash
# build-matrix.sh — build every tool against every supported Ubuntu base in
# one pass, via the docker-compose services in docker-compose.yml.
#
# Usage:
#   ./build-matrix.sh              # all distros, all tools
#   ./build-matrix.sh ubuntu22.04  # one distro, all tools
#
# Artifacts land in bin/linux/<distro>/<backend>/ (see tools/lib.sh), so the
# three distro builds never overwrite each other.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

ALL_DISTROS=(ubuntu22.04 ubuntu24.04)

if [[ $# -ge 1 ]]; then
    DISTROS=("$1")
else
    DISTROS=("${ALL_DISTROS[@]}")
fi

for distro in "${DISTROS[@]}"; do
    service="linux-build-${distro}"
    echo "=============================================="
    echo "🏗️  Building all tools for ${distro}"
    echo "=============================================="
    docker compose build "$service"
    docker compose run --rm "$service" all
done

echo "✅ Matrix build complete. Artifacts under bin/linux/<distro>/<backend>/:"
find bin/linux -maxdepth 2 -mindepth 2 2>/dev/null | sort || true

echo
echo "🔎 Build provenance manifests:"
find bin/linux -name 'build-info-*.json' 2>/dev/null | sort || true
