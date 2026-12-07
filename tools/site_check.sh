#!/bin/sh
# Build the docs site with `zensical build --clean --strict`, then drop the build output.
# Usage: tools/site_check.sh   (from anywhere)
# Exit 0 clean, 1 build problems, 2 zensical missing.

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 2

command -v zensical >/dev/null 2>&1 || {
    echo "site_check: zensical not found on PATH (pip install zensical)" >&2
    exit 2
}

# Remove only the output dirs this run created.
clean=""
[ -e site ] || clean="$clean site"
[ -e .cache ] || clean="$clean .cache"
trap 'rm -rf $clean' EXIT

zensical build --clean --strict
