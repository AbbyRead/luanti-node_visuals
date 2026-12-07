-- Run from the mod root: luajit tests/layout_golden_test.lua
-- Golden values pin the exact output of layout.solve (flat specs). Do not
-- "fix" them unless the intended behavior changes.
local layout = dofile("layout.lua")

local failures, total = 0, 0
local AREA = { x = 1.2, y = 0.8 }
local EPS = 1e-9

local function compare(name, got, expected)
    local ok = #got == #expected
    if not ok then
        print(string.format("FAIL: %s: expected %d rects, got %d", name, #expected, #got))
    else
        for i, e in ipairs(expected) do
            local g = got[i]
            if math.abs(g.x - e[1]) > EPS or math.abs(g.y - e[2]) > EPS
                or math.abs(g.w - e[3]) > EPS or math.abs(g.h - e[4]) > EPS then
                ok = false
                print(string.format("FAIL: %s: rect %d expected {%g, %g, %g, %g}, got {%g, %g, %g, %g}",
                    name, i, e[1], e[2], e[3], e[4], g.x, g.y, g.w, g.h))
            end
        end
    end
    if not ok then
        failures = failures + 1
    end
end

-- Flat goldens are checked twice: the flat solver and the desugared tree.
-- expected: list of { x, y, w, h }
local function golden(name, spec, entries, expected)
    total = total + 2
    compare(name, layout.solve(spec, entries), expected)
    compare(name .. " (desugared)", layout.solve(layout.desugar(spec, entries), {}), expected)
end

-- Tree goldens: entries are ignored.
local function tree_golden(name, spec, expected)
    total = total + 1
    compare(name, layout.solve(spec, {}), expected)
end

golden("row, 3 entries, pad + gap, non-square area",
    { dir = "row", pad = 0.05, gap = 0.1, size = AREA },
    { "a", "b", "c" },
    {
        { -0.4, 0, 0.3, 0.7 },
        { 0, 0, 0.3, 0.7 },
        { 0.4, 0, 0.3, 0.7 },
    })

golden("column, 3 entries, pad + gap, non-square area",
    { dir = "column", pad = 0.05, gap = 0.1, size = AREA },
    { "a", "b", "c" },
    {
        { 0, 0.2666666667, 1.1, 0.1666666667 },
        { 0, 0, 1.1, 0.1666666667 },
        { 0, -0.2666666667, 1.1, 0.1666666667 },
    })

golden("grid, partial last row (7 in 3 cols)",
    { dir = "grid", cols = 3, pad = 0.05, gap = 0.1, size = AREA },
    { "a", "b", "c", "d", "e", "f", "g" },
    {
        { -0.4, 0.2666666667, 0.3, 0.1666666667 },
        { 0, 0.2666666667, 0.3, 0.1666666667 },
        { 0.4, 0.2666666667, 0.3, 0.1666666667 },
        { -0.4, 0, 0.3, 0.1666666667 },
        { 0, 0, 0.3, 0.1666666667 },
        { 0.4, 0, 0.3, 0.1666666667 },
        { -0.4, -0.2666666667, 0.3, 0.1666666667 },
    })

golden("grid, partial last row (5 in 2 cols), no gap",
    { dir = "grid", cols = 2, size = AREA },
    { "a", "b", "c", "d", "e" },
    {
        { -0.3, 0.2666666667, 0.6, 0.2666666667 },
        { 0.3, 0.2666666667, 0.6, 0.2666666667 },
        { -0.3, 0, 0.6, 0.2666666667 },
        { 0.3, 0, 0.6, 0.2666666667 },
        { -0.3, -0.2666666667, 0.6, 0.2666666667 },
    })

golden("row, fixed entries mixed with weighted",
    { dir = "row", gap = 0.1, size = AREA },
    { { size = { x = 0.2, y = 0.3 } }, "b", { size = { x = 0.1, y = 0.5 } }, "d" },
    {
        { -0.5, 0, 0.2, 0.3 },
        { -0.15, 0, 0.3, 0.8 },
        { 0.15, 0, 0.1, 0.5 },
        { 0.45, 0, 0.3, 0.8 },
    })

golden("column, fixed entries mixed with weighted",
    { dir = "column", gap = 0.1, size = AREA },
    { { size = { x = 0.2, y = 0.3 } }, "b", { size = { x = 0.1, y = 0.5 } } },
    {
        { 0, 0.35, 0.2, 0.3 },
        { 0, 0.1, 1.2, 0 },
        { 0, -0.25, 0.1, 0.5 },
    })

golden("row, fixed only: group centered",
    { dir = "row", gap = 0.1, size = AREA },
    { { size = { x = 0.2, y = 0.3 } }, { size = { x = 0.4, y = 0.1 } } },
    {
        { -0.25, 0, 0.2, 0.3 },
        { 0.15, 0, 0.4, 0.1 },
    })

golden("column, fixed only: group centered",
    { dir = "column", size = AREA },
    { { size = { x = 0.2, y = 0.3 } }, { size = { x = 0.4, y = 0.1 } } },
    {
        { 0, 0.05, 0.2, 0.3 },
        { 0, -0.15, 0.4, 0.1 },
    })

golden("row, mixed weights",
    { dir = "row", gap = 0.05, size = AREA },
    { { weight = 3 }, { weight = 1 }, { weight = 0.5 }, "x" },
    {
        { -0.3136363636, 0, 0.5727272727, 0.8 },
        { 0.1181818182, 0, 0.1909090909, 0.8 },
        { 0.3113636364, 0, 0.0954545455, 0.8 },
        { 0.5045454545, 0, 0.1909090909, 0.8 },
    })

golden("column, mixed weights",
    { dir = "column", gap = 0.05, size = AREA },
    { { weight = 2 }, { weight = 1 }, { weight = 1 } },
    {
        { 0, 0.225, 1.2, 0.35 },
        { 0, -0.0875, 1.2, 0.175 },
        { 0, -0.3125, 1.2, 0.175 },
    })

golden("row, zero/negative/non-numeric weights",
    { dir = "row", size = AREA },
    { { weight = 0 }, { weight = 2 }, { weight = -1 }, { weight = "x" } },
    {
        { -0.6, 0, 0, 0.8 },
        { -0.2, 0, 0.8, 0.8 },
        { 0.2, 0, 0, 0.8 },
        { 0.4, 0, 0.4, 0.8 },
    })

golden("row, all weights zero",
    { dir = "row", size = AREA },
    { { weight = 0 }, { weight = 0 } },
    {
        { 0, 0, 0, 0.8 },
        { 0, 0, 0, 0.8 },
    })

golden("entries.n larger than #entries",
    { dir = "row", size = AREA },
    { "a", n = 3 },
    {
        { -0.4, 0, 0.4, 0.8 },
        { 0, 0, 0.4, 0.8 },
        { 0.4, 0, 0.4, 0.8 },
    })

golden("entries.n smaller than #entries",
    { dir = "row", size = AREA },
    { "a", "b", "c", "d", n = 2 },
    {
        { -0.3, 0, 0.6, 0.8 },
        { 0.3, 0, 0.6, 0.8 },
    })

golden("entries.n with holes, column",
    { dir = "column", size = AREA },
    { "a", nil, "c", n = 3 },
    {
        { 0, 0.2666666667, 1.2, 0.2666666667 },
        { 0, 0, 1.2, 0.2666666667 },
        { 0, -0.2666666667, 1.2, 0.2666666667 },
    })

golden("entries.n = 0",
    { dir = "row", size = AREA },
    { "a", n = 0 },
    {
    })

golden("entries.n larger than #entries, grid",
    { dir = "grid", cols = 2, size = AREA },
    { "a", n = 3 },
    {
        { -0.3, 0.2, 0.6, 0.4 },
        { 0.3, 0.2, 0.6, 0.4 },
        { -0.3, -0.2, 0.6, 0.4 },
    })

golden("overflow: fixed > main axis, weighted gets 0, group centered",
    { dir = "row", gap = 0.1, size = AREA },
    { { size = { x = 0.9, y = 0.3 } }, "b", { size = { x = 0.9, y = 0.3 } } },
    {
        { -0.55, 0, 0.9, 0.3 },
        { 0, 0, 0, 0.8 },
        { 0.55, 0, 0.9, 0.3 },
    })

golden("overflow: fixed only, row",
    { dir = "row", size = AREA },
    { { size = { x = 0.9, y = 0.3 } }, { size = { x = 0.9, y = 0.3 } } },
    {
        { -0.45, 0, 0.9, 0.3 },
        { 0.45, 0, 0.9, 0.3 },
    })

golden("overflow: fixed > main axis, column",
    { dir = "column", size = AREA },
    { { size = { x = 0.3, y = 0.6 } }, "b", { size = { x = 0.3, y = 0.6 } } },
    {
        { 0, 0.3, 0.3, 0.6 },
        { 0, 0, 1.2, 0 },
        { 0, -0.3, 0.3, 0.6 },
    })

golden("overflow: gaps exceed main axis",
    { dir = "row", gap = 0.5, size = AREA },
    { "a", "b", "c" },
    {
        { -0.5666666667, 0, 0.0666666667, 0.8 },
        { 0, 0, 0.0666666667, 0.8 },
        { 0.5666666667, 0, 0.0666666667, 0.8 },
    })

golden("overflow: pad exceeds area",
    { dir = "row", pad = 0.5, size = AREA },
    { "a", "b" },
    {
        { -0.05, 0, 0.1, 0 },
        { 0.05, 0, 0.1, 0 },
    })

golden("overflow: grid gap exceeds area",
    { dir = "grid", cols = 2, gap = 1, size = AREA },
    { "a", "b", "c", "d" },
    {
        { -0.55, 0.4, 0.1, 0 },
        { 0.55, 0.4, 0.1, 0 },
        { -0.55, -0.6, 0.1, 0 },
        { 0.55, -0.6, 0.1, 0 },
    })
-- Target example from PROJECT.md: 3x3 grid, arrow, output.
-- free = 0.9 - 2 * 0.04 = 0.82; shares 3 : 1 : 1.2 of 5.2.
tree_golden("target: 3x3 + arrow + output",
    {
        area = { x = 0.9, y = 0.9 }, dir = "row", gap = 0.04,
        children = {
            { weight = 3, dir = "grid", cols = 3, count = 9, gap = 0.02 },
            { weight = 1 },
            { weight = 1.2 },
        },
    },
    {
        { -0.3778205128, 0.3066666667, 0.1443589744, 0.2866666667 },
        { -0.2134615385, 0.3066666667, 0.1443589744, 0.2866666667 },
        { -0.0491025641, 0.3066666667, 0.1443589744, 0.2866666667 },
        { -0.3778205128, 0, 0.1443589744, 0.2866666667 },
        { -0.2134615385, 0, 0.1443589744, 0.2866666667 },
        { -0.0491025641, 0, 0.1443589744, 0.2866666667 },
        { -0.3778205128, -0.3066666667, 0.1443589744, 0.2866666667 },
        { -0.2134615385, -0.3066666667, 0.1443589744, 0.2866666667 },
        { -0.0491025641, -0.3066666667, 0.1443589744, 0.2866666667 },
        { 0.1419230769, 0, 0.1576923077, 0.9 },
        { 0.3553846154, 0, 0.1892307692, 0.9 },
    })

-- Grid node with pad, gap, partial last row, between two leaves.
tree_golden("grid node: pad + gap + partial row, column parent",
    {
        area = { x = 1, y = 1 }, dir = "column",
        children = {
            { weight = 1 },
            { weight = 2, dir = "grid", cols = 2, count = 3, pad = 0.1, gap = 0.1 },
            { weight = 1 },
        },
    },
    {
        { 0, 0.375, 1, 0.25 },
        { -0.225, 0.1, 0.35, 0.1 },
        { 0.225, 0.1, 0.35, 0.1 },
        { -0.225, -0.1, 0.35, 0.1 },
        { 0, -0.375, 1, 0.25 },
    })

print(string.format("layout_golden_test: %d/%d passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
