#!/bin/sh
# Run LuaLS --check on the mod and print diagnostic counts.
# Usage: tools/lint_luals.sh [out.json]   (default /tmp/node_visuals_luals/out.json)
# Needs lua-language-server on PATH; exit 0 clean, 1 diagnostics, 2 tool error.

set -u
root=$(cd "$(dirname "$0")/.." && pwd)
work=/tmp/node_visuals_luals
out=${1:-$work/out.json}

command -v lua-language-server >/dev/null 2>&1 || {
    echo "lint_luals: lua-language-server not found on PATH" >&2
    exit 2
}
command -v python3 >/dev/null 2>&1 || {
    echo "lint_luals: python3 not found on PATH" >&2
    exit 2
}

mkdir -p "$work" "$(dirname "$out")"
rm -f "$out"

# Log and meta dirs stay outside the workspace so LuaLS does not scan them.
lua-language-server --check "$root" \
    --configpath "$root/.luarc.json" \
    --logpath "$work/log" \
    --metapath "$work/meta" \
    --checklevel=Warning \
    --check_format=json \
    --check_out_path "$out" >"$work/run.log" 2>&1

if [ ! -f "$out" ]; then
    # LuaLS writes no file when there is nothing to report.
    echo "{}" >"$out"
fi

python3 - "$out" "$root" <<'PY'
import collections, json, os, sys

path, root = sys.argv[1], sys.argv[2]
with open(path) as fh:
    data = json.load(fh)
if not isinstance(data, dict):
    data = {}  # LuaLS writes [] when clean

codes, files = collections.Counter(), collections.Counter()
for uri, items in data.items():
    name = uri[7:] if uri.startswith("file://") else uri
    name = os.path.relpath(name, root)
    for item in items:
        codes[item.get("code", "?")] += 1
        files[name] += 1

total = sum(codes.values())
print("LuaLS diagnostics: %d" % total)
for title, counter in (("by code", codes), ("by file", files)):
    print("%s:" % title)
    for key, n in sorted(counter.items(), key=lambda kv: (-kv[1], kv[0])):
        print("  %4d  %s" % (n, key))
sys.exit(1 if total else 0)
PY
