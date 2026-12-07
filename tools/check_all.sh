#!/bin/sh
# Run every check: all tests, luacheck, LuaLS, spec doc freshness, settings docs, doc links/ASCII/mod.conf/nav, strict site build.
# Exit nonzero on any failure.
# Usage: tools/check_all.sh   (from anywhere)

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 2

env=/home/claude/luatools/env.sh
[ -f "$env" ] && . "$env"

failed=0
tmp=$(mktemp) || exit 2
trap 'rm -f "$tmp"' EXIT

for f in tests/*_test.lua; do
    t=$(basename "$f" _test.lua)
    luajit "$f" >"$tmp" 2>&1
    rc=$?
    if [ "$rc" -ne 0 ] || grep -q "FAIL" "$tmp"; then
        printf 'FAIL  %-14s (exit %d)\n' "$t" "$rc"
        grep "FAIL" "$tmp" | head -5
        failed=1
    else
        printf 'ok    %-14s %s\n' "$t" "$(tail -n 1 "$tmp")"
    fi
done

luacheck --no-color . >"$tmp" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
    printf 'FAIL  %-14s (exit %d)\n' luacheck "$rc"
    tail -n 15 "$tmp"
    failed=1
else
    printf 'ok    %-14s %s\n' luacheck "$(tail -n 1 "$tmp" | sed 's/^Total: //')"
fi

sh tools/lint_luals.sh >"$tmp" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
    printf 'FAIL  %-14s (exit %d)\n' luals "$rc"
    cat "$tmp"
    failed=1
else
    printf 'ok    %-14s %s\n' luals "$(head -n 1 "$tmp")"
fi

python3 tools/spec_features.py --check >"$tmp" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
    printf 'FAIL  %-14s (exit %d)\n' spec_features "$rc"
    cat "$tmp"
    failed=1
else
    printf 'ok    %-14s up to date\n' spec_features
fi

python3 tools/settings_doc_check.py >"$tmp" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
    printf 'FAIL  %-14s (exit %d)\n' settings_doc "$rc"
    cat "$tmp"
    failed=1
else
    printf 'ok    %-14s %s\n' settings_doc "$(tail -n 1 "$tmp")"
fi

python3 tools/docs_check.py >"$tmp" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
    printf 'FAIL  %-14s (exit %d)\n' docs_check "$rc"
    cat "$tmp"
    failed=1
else
    printf 'ok    %-14s %s\n' docs_check "$(tail -n 1 "$tmp")"
fi

sh tools/site_check.sh >"$tmp" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
    printf 'FAIL  %-14s (exit %d)\n' site "$rc"
    tail -n 20 "$tmp"
    failed=1
else
    printf 'ok    %-14s strict build clean\n' site
fi

exit "$failed"
