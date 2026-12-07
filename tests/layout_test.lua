-- Run from the mod root: luajit tests/layout_test.lua
local layout = dofile("layout.lua")

local failures, total = 0, 0

local function near(a, b)
    return math.abs(a - b) < 1e-9
end

local function check(name, cond)
    total = total + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. name)
    end
end

local function rect_is(name, c, x, y, w, h)
    check(name, near(c.x, x) and near(c.y, y) and near(c.w, w) and near(c.h, h))
end

local spec = { dir = "row", size = { x = 1, y = 1 } }

-- Zero entries.
check("zero entries", #layout.solve(spec, {}) == 0)

-- Single entry fills the area.
local c = layout.solve(spec, { "a" })
rect_is("single fills", c[1], 0, 0, 1, 1)

-- Default size is 0.9 x 0.9.
c = layout.solve({}, { "a" })
rect_is("default size", c[1], 0, 0, 0.9, 0.9)

-- Equal weights, row: left to right.
c = layout.solve(spec, { "a", "b" })
rect_is("row equal 1", c[1], -0.25, 0, 0.5, 1)
rect_is("row equal 2", c[2], 0.25, 0, 0.5, 1)

-- Unequal weights.
c = layout.solve(spec, { { item = "a", weight = 3 }, { item = "b", weight = 1 } })
rect_is("weights 1", c[1], -0.125, 0, 0.75, 1)
rect_is("weights 2", c[2], 0.375, 0, 0.25, 1)

-- Fixed size mixed with weights.
c = layout.solve(spec, { { size = { x = 0.2, y = 0.4 } }, "b", { weight = 1 } })
rect_is("fixed 1", c[1], -0.4, 0, 0.2, 0.4)
rect_is("fixed 2", c[2], -0.1, 0, 0.4, 1)
rect_is("fixed 3", c[3], 0.3, 0, 0.4, 1)

-- Fixed sizes only: group is centered.
c = layout.solve(spec, { { size = { x = 0.2, y = 0.2 } }, { size = { x = 0.2, y = 0.2 } } })
rect_is("fixed only 1", c[1], -0.1, 0, 0.2, 0.2)
rect_is("fixed only 2", c[2], 0.1, 0, 0.2, 0.2)

-- Empty entries still occupy a cell.
c = layout.solve(spec, { "a", "", false, "d" })
check("empty count", #c == 4)
rect_is("empty cell 2", c[2], -0.125, 0, 0.25, 1)
rect_is("empty cell 3", c[3], 0.125, 0, 0.25, 1)

-- Holes via explicit n.
c = layout.solve(spec, { "a", nil, "c", n = 3 })
check("explicit n", #c == 3)

-- Padding and gap: inner = 1 - 2*0.1 = 0.8; free = 0.8 - 0.1 = 0.7.
c = layout.solve({ dir = "row", pad = 0.1, gap = 0.1, size = { x = 1, y = 1 } }, { "a", "b" })
rect_is("pad/gap 1", c[1], -0.225, 0, 0.35, 0.8)
rect_is("pad/gap 2", c[2], 0.225, 0, 0.35, 0.8)

-- Column: top to bottom, +y up.
c = layout.solve({ dir = "column", size = { x = 1, y = 1 } }, { "a", "b" })
rect_is("column 1", c[1], 0, 0.25, 1, 0.5)
rect_is("column 2", c[2], 0, -0.25, 1, 0.5)

-- Column fixed size uses size.y on the main axis, size.x across.
c = layout.solve({ dir = "column", size = { x = 1, y = 1 } },
    { { size = { x = 0.3, y = 0.2 } }, "b" })
rect_is("column fixed 1", c[1], 0, 0.4, 0.3, 0.2)
rect_is("column fixed 2", c[2], 0, -0.1, 1, 0.8)

-- Overfull fixed sizes leave weighted cells at zero without errors.
c = layout.solve(spec, { { size = { x = 2, y = 1 } }, "b" })
rect_is("overfull weighted", c[2], 1.0, 0, 0, 1)

-- Invalid dir errors.
check("bad dir", not pcall(layout.solve, { dir = "diag" }, { "a" }))

-- Grid 2x2: row-major from top-left.
local g = { dir = "grid", cols = 2, size = { x = 1, y = 1 } }
c = layout.solve(g, { "a", "b", "c", "d" })
rect_is("grid 2x2 1", c[1], -0.25, 0.25, 0.5, 0.5)
rect_is("grid 2x2 2", c[2], 0.25, 0.25, 0.5, 0.5)
rect_is("grid 2x2 3", c[3], -0.25, -0.25, 0.5, 0.5)
rect_is("grid 2x2 4", c[4], 0.25, -0.25, 0.5, 0.5)

-- Odd count: partial last row is left-aligned, cells stay equal.
c = layout.solve(g, { "a", "b", "c" })
check("grid odd count", #c == 3)
rect_is("grid odd 3", c[3], -0.25, -0.25, 0.5, 0.5)
c = layout.solve({ dir = "grid", cols = 3, size = { x = 1, y = 1 } }, { "a", "b", "c", "d", "e" })
rect_is("grid 3 cols r1c3", c[3], 1 / 3, 0.25, 1 / 3, 0.5)
rect_is("grid 3 cols r2c2", c[5], 0, -0.25, 1 / 3, 0.5)

-- cols fixed even when n < cols.
c = layout.solve({ dir = "grid", cols = 4, size = { x = 1, y = 1 } }, { "a" })
rect_is("grid n < cols", c[1], -0.375, 0, 0.25, 1)

-- cols = 1 stacks vertically.
c = layout.solve({ dir = "grid", cols = 1, size = { x = 1, y = 1 } }, { "a", "b" })
rect_is("grid cols=1", c[2], 0, -0.25, 1, 0.5)

-- Pad and gap: inner 0.8, w = (0.8 - 0.1) / 2 = 0.35.
c = layout.solve({ dir = "grid", cols = 2, pad = 0.1, gap = 0.1, size = { x = 1, y = 1 } },
    { "a", "b", "c", "d" })
rect_is("grid pad/gap 1", c[1], -0.225, 0.225, 0.35, 0.35)
rect_is("grid pad/gap 4", c[4], 0.225, -0.225, 0.35, 0.35)

-- Spec reference: 4 slots, size 0.8874, gap 0.0126 -> 0.4374 cells at +-0.225.
c = layout.solve({ dir = "grid", cols = 2, gap = 0.0126, size = { x = 0.8874, y = 0.8874 } },
    { "a", "b", "c", "d" })
rect_is("grid spec ref", c[2], 0.225, 0.225, 0.4374, 0.4374)

-- Empty entries keep indices; weight and size are ignored.
c = layout.solve(g, { "a", "", false, { item = "d", weight = 5, size = { x = 0.1, y = 0.1 } } })
check("grid empty count", #c == 4)
rect_is("grid empty idx 3", c[3], -0.25, -0.25, 0.5, 0.5)
rect_is("grid ignores weight/size", c[4], 0.25, -0.25, 0.5, 0.5)

-- Explicit n and zero entries.
check("grid explicit n", #layout.solve(g, { "a", nil, "c", n = 3 }) == 3)
check("grid zero entries", #layout.solve(g, {}) == 0)

-- Overfull gap clamps cells at zero.
c = layout.solve({ dir = "grid", cols = 2, gap = 2, size = { x = 1, y = 1 } }, { "a", "b" })
check("grid clamp", c[1].w == 0)

-- Grid validation.
check("grid needs cols", not pcall(layout.solve, { dir = "grid" }, { "a" }))
check("grid cols 0", not pcall(layout.solve, { dir = "grid", cols = 0 }, { "a" }))
check("grid cols fractional", not pcall(layout.solve, { dir = "grid", cols = 1.5 }, { "a" }))
check("grid cols string", not pcall(layout.solve, { dir = "grid", cols = "2" }, { "a" }))
check("cols on row", not pcall(layout.solve, { dir = "row", cols = 2 }, { "a" }))
check("cols on default dir", not pcall(layout.solve, { cols = 2 }, { "a" }))
local _, err = pcall(layout.solve, { dir = "diag" }, { "a" })
check("bad dir lists three", tostring(err):find("'row', 'column' or 'grid'", 1, true) ~= nil)

-- compile: defaults, tagging, idempotence.
local cp = layout.compile({})
check("compile defaults", cp.dir == "row" and cp.pad == 0 and cp.gap == 0
    and cp.size.x == 0.9 and cp.size.y == 0.9 and cp.cols == nil)
check("compile nil spec", layout.compile(nil).dir == "row")
check("compile is idempotent", layout.compile(cp) == cp)
check("compile copies size", layout.compile({ size = { x = 2 } }).size.y == 0.9)
local gsrc = { dir = "grid", cols = 2, size = { x = 1, y = 1 } }
check("compile does not alias input", layout.compile(gsrc).size ~= gsrc.size)
rect_is("solve accepts compiled", layout.solve(layout.compile(spec), { "a" })[1], 0, 0, 1, 1)

-- compile: validation and custom fail hook.
local function cfails(sp, text)
    local ok, e = pcall(layout.compile, sp)
    return not ok and tostring(e):find(text, 1, true) ~= nil
end
check("compile unknown key", cfails({ bogus = 1 }, "unknown layout key 'bogus'"))
check("compile non-table", cfails("x", "layout must be a table"))
check("compile bad pad", cfails({ pad = -1 }, "layout.pad must be a number >= 0, got -1"))
check("compile nan gap", cfails({ gap = 0 / 0 }, "layout.gap must be a number"))
check("compile bad size type", cfails({ size = 1 }, "layout.size must be a table"))
check("compile bad size.x", cfails({ size = { x = "a" } }, "layout.size.x must be"))
check("compile inf cols", cfails({ dir = "grid", cols = math.huge }, "layout.cols must be"))
local seen
pcall(layout.compile, { dir = "x" }, function(msg) seen = msg; error("stop", 0) end)
check("compile custom fail", seen and seen:find("layout.dir must be", 1, true) ~= nil)

-- compile: tree layouts.
local target = {
    area = { x = 0.9, y = 0.9 }, dir = "row", gap = 0.04,
    children = {
        { weight = 3, dir = "grid", cols = 3, count = 9, gap = 0.02 },
        { weight = 1, name = "arrow" },
        { weight = 1.2, size = { x = 0.2, y = 0.3 } },
    },
}
local t = layout.compile(target)
check("tree target", t.tree and t.kind == "container" and t.leaf_count == 11
    and #t.children == 3 and t.dir == "row" and near(t.gap, 0.04))
check("tree grid child", t.children[1].kind == "grid" and t.children[1].rows == 3
    and t.children[1].leaf_count == 9 and t.children[1].weight == 3)
check("tree leaf child", t.children[2].kind == "leaf" and t.children[2].leaf_count == 1
    and t.children[2].name == "arrow" and t.children[2].size == nil)
check("tree fixed size", t.children[3].size.x == 0.2 and t.children[3].size.y == 0.3
    and t.children[3].weight == 1.2)
check("tree area", t.area.x == 0.9 and t.area.y == 0.9 and t.size.x == 0.9)
check("tree idempotent", layout.compile(t) == t)
check("tree no input alias", t.children[3].size ~= target.children[3].size)

local d = layout.compile({ children = { {}, {} } })
check("tree defaults", d.dir == "row" and d.pad == 0 and d.gap == 0
    and d.area.x == 0.9 and d.children[1].weight == 1 and d.children[1].size == nil)
check("tree partial area", layout.compile({ area = { x = 1 }, children = { {} } }).area.y == 0.9)
check("tree root grid", layout.compile({ dir = "grid", cols = 4, count = 10 }).rows == 3)
check("tree root grid leaves", layout.compile({ dir = "grid", cols = 4, count = 10 }).leaf_count == 10)
check("tree root leaf", layout.compile({ area = { x = 1, y = 1 } }).kind == "leaf")
check("tree nested leaf_count", layout.compile({ children = {
    { dir = "column", children = { {}, { dir = "grid", cols = 2, count = 4 } } }, {} } }).leaf_count == 6)
check("tree shared subtable ok", (function()
    local shared = { weight = 2 }
    return layout.compile({ children = { shared, shared } }).leaf_count == 2
end)())
check("flat stays flat", layout.compile({ dir = "grid", cols = 2 }).kind == "flat")
check("flat not tree", not layout.compile({ dir = "column" }).tree)

-- Depth: 8 levels pass, 9 fail.
local function nest(levels)
    local node = {}
    for _ = 2, levels do
        node = { children = { node } }
    end
    return node
end
check("depth 8 ok", layout.compile(nest(8)).leaf_count == 1)
check("depth 9 fails", cfails(nest(9), "maximum depth of 8"))

-- Leaves: 64 pass, 65 fail.
check("64 leaves ok", layout.compile({ dir = "grid", cols = 8, count = 64 }).leaf_count == 64)
check("65 leaves fail (grid)", cfails({ dir = "grid", cols = 8, count = 65 }, "more than 64 leaves"))
local many = { children = {} }
for i = 1, 65 do many.children[i] = {} end
check("65 leaves fail (list)", cfails(many, "more than 64 leaves"))
check("leaves summed across siblings", cfails({ children = {
    { dir = "grid", cols = 8, count = 40 }, { dir = "grid", cols = 8, count = 25 } } },
    "more than 64 leaves"))

-- Cycles.
local cyc = { children = {} }
cyc.children[1] = cyc
check("cycle direct", cfails(cyc, "forms a cycle"))
local inner = { children = {} }
local outer = { children = { { children = { inner } } } }
inner.children[1] = outer.children[1]
check("cycle indirect", cfails(outer, "forms a cycle"))

-- Rejections.
check("tree unknown key", cfails({ children = { { bogus = 1 } } }, "unknown key 'bogus' in layout.children[1]"))
check("tree area on child", cfails({ children = { { area = { x = 1, y = 1 } } } }, "only valid on the root"))
check("tree root size", cfails({ children = { {} }, size = { x = 1, y = 1 } }, "use area"))
check("tree root weight", cfails({ children = { {} }, weight = 2 }, "use area"))
check("tree bad area", cfails({ area = { x = -1 }, children = { {} } }, "layout.area.x must be"))
check("tree area type", cfails({ area = 1, children = { {} } }, "layout.area must be a table"))
check("tree empty children", cfails({ children = {} }, "non-empty list"))
check("tree children type", cfails({ children = 1 }, "must be a list of nodes"))
check("tree children holes", cfails({ children = { {}, nil, {} } }, "non-empty list"))
check("tree children map key", cfails({ children = { {}, x = {} } }, "found key x"))
check("tree child not table", cfails({ children = { "a" } }, "layout.children[1] must be a table"))
check("tree container dir grid", cfails({ dir = "grid", children = { {} } }, "'row' or 'column'"))
check("tree container bad dir", cfails({ dir = "diag", children = { {} } }, "'row' or 'column'"))
check("tree container cols", cfails({ cols = 2, children = { {} } }, "only valid on grid nodes"))
check("tree container count", cfails({ count = 2, children = { {} } }, "only valid on grid nodes"))
check("tree grid no cols", cfails({ dir = "grid", count = 4 }, "cols must be an integer"))
check("tree grid bad cols", cfails({ dir = "grid", cols = 1.5, count = 4 }, "cols must be an integer"))
check("tree grid no count", cfails({ children = { { dir = "grid", cols = 2 } } }, "count must be an integer"))
check("tree grid zero count", cfails({ dir = "grid", cols = 2, count = 0 }, "count must be an integer"))
check("tree count w/o grid dir", cfails({ count = 4, cols = 2 }, "dir must be 'grid' when count"))
check("tree count row dir", cfails({ dir = "row", count = 4 }, "dir must be 'grid' when count"))
check("tree leaf dir", cfails({ children = { { dir = "row" } } }, "only valid on containers"))
check("tree leaf gap", cfails({ children = { { gap = 0.1 } } }, "gap is only valid"))
check("tree leaf cols", cfails({ children = { { cols = 2 } } }, "cols is only valid with dir 'grid'"))
check("tree bad weight", cfails({ children = { { weight = -1 } } }, "weight must be a number >= 0"))
check("tree bad pad", cfails({ pad = "x", children = { {} } }, "layout.pad must be a number"))
check("tree bad gap", cfails({ children = { { dir = "grid", cols = 1, count = 1, gap = -1 } } },
    "children[1].gap must be a number"))
check("tree size needs xy", cfails({ children = { { size = { x = 1 } } } }, "both x and y"))
check("tree size type", cfails({ children = { { size = 1 } } }, "both x and y"))
check("tree size neg", cfails({ children = { { size = { x = -1, y = 1 } } } }, "size.x must be"))
check("tree bad name", cfails({ children = { { name = "" } } }, "name must be a non-empty string"))
check("tree name type", cfails({ name = 3, children = { {} } }, "name must be a non-empty string"))
check("tree error path", cfails({ children = { {}, { children = { { weight = "x" } } } } },
    "layout.children[2].children[1].weight"))
local tseen
pcall(layout.compile, { children = { { weight = -1 } } }, function(m) tseen = m; error("stop", 0) end)
check("tree custom fail", tseen and tseen:find("weight must be", 1, true) ~= nil)

-- solve: tree layouts.
local A = { x = 1, y = 1 }
local function tsolve(sp) return layout.solve(sp, {}) end

c = tsolve({ area = A })
check("tree leaf root", #c == 1)
rect_is("tree leaf root rect", c[1], 0, 0, 1, 1)

c = tsolve({ area = A, children = { {}, {} } })
rect_is("tree row equal 1", c[1], -0.25, 0, 0.5, 1)
rect_is("tree row equal 2", c[2], 0.25, 0, 0.5, 1)

c = tsolve({ area = A, children = { { weight = 3 }, { weight = 1 } } })
rect_is("tree weights 1", c[1], -0.125, 0, 0.75, 1)
rect_is("tree weights 2", c[2], 0.375, 0, 0.25, 1)

c = tsolve({ area = A, dir = "column", children = { {}, {} } })
rect_is("tree column 1", c[1], 0, 0.25, 1, 0.5)
rect_is("tree column 2", c[2], 0, -0.25, 1, 0.5)

-- Fixed size beside weighted siblings; cross size is the fixed one, centered.
c = tsolve({ area = A, children = { { size = { x = 0.2, y = 0.4 } }, {}, { weight = 1 } } })
rect_is("tree fixed 1", c[1], -0.4, 0, 0.2, 0.4)
rect_is("tree fixed 2", c[2], -0.1, 0, 0.4, 1)
rect_is("tree fixed 3", c[3], 0.3, 0, 0.4, 1)

-- Fixed size wins over weight.
c = tsolve({ area = A, children = { { weight = 9, size = { x = 0.2, y = 0.2 } }, {} } })
rect_is("tree size beats weight", c[1], -0.4, 0, 0.2, 0.2)
rect_is("tree size beats weight 2", c[2], 0.1, 0, 0.8, 1)

-- Column fixed: size.y on the main axis, size.x across.
c = tsolve({ area = A, dir = "column", children = { { size = { x = 0.3, y = 0.2 } }, {} } })
rect_is("tree column fixed 1", c[1], 0, 0.4, 0.3, 0.2)
rect_is("tree column fixed 2", c[2], 0, -0.1, 1, 0.8)

-- Nothing weighted: group centered (zero weights count as unweighted).
c = tsolve({ area = A, children = { { size = { x = 0.2, y = 0.2 } }, { size = { x = 0.2, y = 0.2 } } } })
rect_is("tree centered 1", c[1], -0.1, 0, 0.2, 0.2)
rect_is("tree centered 2", c[2], 0.1, 0, 0.2, 0.2)
c = tsolve({ area = A, gap = 0.1, children = { { weight = 0 }, { weight = 0 } } })
rect_is("tree zero weights", c[1], -0.05, 0, 0, 1)
rect_is("tree zero weights 2", c[2], 0.05, 0, 0, 1)

-- Pad and gap (same numbers as the flat case).
c = tsolve({ area = A, pad = 0.1, gap = 0.1, children = { {}, {} } })
rect_is("tree pad/gap 1", c[1], -0.225, 0, 0.35, 0.8)
rect_is("tree pad/gap 2", c[2], 0.225, 0, 0.35, 0.8)

-- Proportional shrink: fixed 0.6 + 0.6 in 1.0 -> 0.5 each; weighted gets 0.
c = tsolve({ area = A, children = { { size = { x = 0.6, y = 1 } }, { size = { x = 0.6, y = 1 } }, {} } })
rect_is("tree shrink 1", c[1], -0.25, 0, 0.5, 1)
rect_is("tree shrink 2", c[2], 0.25, 0, 0.5, 1)
rect_is("tree shrink weighted", c[3], 0.5, 0, 0, 1)
-- Shrink accounts for gaps: avail = 1 - 0.2 = 0.8, fixed 1.6 -> halves.
c = tsolve({ area = A, gap = 0.1, children = { { size = { x = 0.8, y = 1 } }, { size = { x = 0.8, y = 1 } }, {} } })
rect_is("tree shrink gap 1", c[1], -0.3, 0, 0.4, 1)
rect_is("tree shrink gap 2", c[2], 0.2, 0, 0.4, 1)
-- Gaps alone overflow: they shrink too.
c = tsolve({ area = A, gap = 2, children = { {}, {} } })
rect_is("tree gap overflow 1", c[1], -0.5, 0, 0, 1)
rect_is("tree gap overflow 2", c[2], 0.5, 0, 0, 1)
-- Cross size is clamped to the parent.
c = tsolve({ area = A, children = { { size = { x = 0.5, y = 3 } }, {} } })
rect_is("tree cross clamp", c[1], -0.25, 0, 0.5, 1)

-- Nested: children solved inside the parent rect (crafting-style face).
c = tsolve({ area = { x = 2, y = 1 }, children = {
    { weight = 3, children = { {}, { dir = "column", children = { {}, {} } } } },
    { weight = 1 },
} })
check("tree nested count", #c == 4)
rect_is("tree nested 1", c[1], -0.625, 0, 0.75, 1)
rect_is("tree nested 2", c[2], 0.125, 0.25, 0.75, 0.5)
rect_is("tree nested 3", c[3], 0.125, -0.25, 0.75, 0.5)
rect_is("tree nested 4", c[4], 0.75, 0, 0.5, 1)

-- Fixed-size container: its children live inside the fixed rect; pad is per node.
c = tsolve({ area = A, children = {
    { size = { x = 0.4, y = 0.4 }, pad = 0.1, children = { {}, {} } }, {} } })
rect_is("tree fixed container 1", c[1], -0.35, 0, 0.1, 0.2)
rect_is("tree fixed container 2", c[2], -0.25, 0, 0.1, 0.2)
rect_is("tree fixed container 3", c[3], 0.2, 0, 0.6, 1)

-- Non-square area, offset-free root.
c = tsolve({ area = { x = 2, y = 0.5 }, children = { {}, {} } })
rect_is("tree area rect", c[2], 0.5, 0, 1, 0.5)

-- Entries are ignored; weight/size on entries do not leak in.
c = layout.solve({ area = A, children = { {}, {} } }, { { weight = 9 }, "x", "extra" })
rect_is("tree ignores entries", c[1], -0.25, 0, 0.5, 1)

-- Grid nodes: slot order is depth-first, row-major inside the grid.
c = layout.solve({ area = A, dir = "column", children = {
    {}, { dir = "grid", cols = 2, count = 5 }, {} } }, {})
check("grid slot count", #c == 7)
local order_ok = c[1].y > c[2].y and c[7].y < c[6].y
for i = 2, 5 do
    local nxt = c[i + 1]
    -- Next cell is to the right in the same row, or the first of a lower row.
    local same_row = near(nxt.y, c[i].y) and nxt.x > c[i].x
    local next_row = nxt.y < c[i].y and nxt.x < c[i].x
    if not (same_row or next_row) then order_ok = false end
end
check("grid slots row-major between siblings", order_ok)
check("grid partial row left-aligned", c[6].x < 0 and near(c[6].w, c[2].w))

-- Grid node uses its own pad and gap; parent pad/gap do not leak in.
c = layout.solve({ area = { x = 1, y = 1 }, pad = 0.2, gap = 0.3, children = {
    { dir = "grid", cols = 2, count = 4, pad = 0.05, gap = 0.1 } } }, {})
-- rect 0.6 x 0.6 -> inner 0.5 -> cells (0.5 - 0.1) / 2 = 0.2.
rect_is("grid own pad/gap 1", c[1], -0.15, 0.15, 0.2, 0.2)
rect_is("grid own pad/gap 4", c[4], 0.15, -0.15, 0.2, 0.2)

-- Root grid node honors area and is offset-free.
c = layout.solve({ area = { x = 1, y = 0.5 }, dir = "grid", cols = 2, count = 2 }, {})
rect_is("root grid 1", c[1], -0.25, 0, 0.5, 0.5)
rect_is("root grid 2", c[2], 0.25, 0, 0.5, 0.5)

-- Grid cells stay inside the grid rect even when gaps overflow.
c = layout.solve({ area = { x = 1, y = 1 }, dir = "grid", cols = 3, count = 9, gap = 5 }, {})
local grid_inside = true
for _, r in ipairs(c) do
    if r.x - r.w / 2 < -0.5 - 1e-9 or r.x + r.w / 2 > 0.5 + 1e-9
        or r.y - r.h / 2 < -0.5 - 1e-9 or r.y + r.h / 2 > 0.5 + 1e-9 then
        grid_inside = false
    end
end
check("grid overflow gap stays inside", grid_inside and #c == 9)

-- desugar: shape.
local flat_row = layout.compile({ dir = "row", gap = 0.1, size = { x = 1, y = 1 } })
local dt = layout.desugar(flat_row, { "a", { weight = 3 }, { size = { x = 0.2, y = 0.3 } }, "d" })
check("desugar is a tree", dt.tree and dt.kind == "container" and dt.dir == "row")
check("desugar one level", #dt.children == 4 and dt.leaf_count == 4)
check("desugar leaf kinds", dt.children[1].kind == "leaf" and dt.children[1].children == nil)
check("desugar weight", dt.children[1].weight == 1 and dt.children[2].weight == 3)
check("desugar size", dt.children[3].size.x == 0.2 and dt.children[3].size.y == 0.3
    and dt.children[1].size == nil)
check("desugar area from size", dt.area.x == 1 and dt.area.y == 1 and dt.gap == 0.1)
check("desugar column dir", layout.desugar({ dir = "column" }, { "a" }).dir == "column")
local dg = layout.desugar({ dir = "grid", cols = 3 }, { 1, 2, 3, 4, 5, 6, 7 })
check("desugar grid node", dg.kind == "grid" and dg.count == 7 and dg.rows == 3
    and dg.cols == 3 and dg.leaf_count == 7)
check("desugar entries.n", layout.desugar({}, { "a", n = 3 }).leaf_count == 3)
check("desugar zero entries", #layout.solve(layout.desugar({}, {}), {}) == 0)
check("desugar zero entries grid", #layout.solve(layout.desugar({ dir = "grid", cols = 2 }, {}), {}) == 0)
check("desugar nil entries", layout.desugar({}).leaf_count == 0)
check("desugar raw spec", layout.desugar({ dir = "column" }, { "a" }).dir == "column")
check("desugar tree passthrough", layout.desugar(t, {}) == t)
check("desugar result is compiled", layout.compile(dt) == dt)
check("desugar does not touch input", flat_row.kind == "flat" and flat_row.children == nil)

-- Solving a compiled tree matches solving the raw spec; the tree is not mutated.
local ct = layout.compile({ area = A, gap = 0.1, children = { { weight = 2 }, {} } })
local r1, r2 = layout.solve(ct, {}), layout.solve(ct, {})
check("tree repeatable", near(r1[1].w, r2[1].w) and r1 ~= r2 and r1[1] ~= r2[1])
check("tree compiled unchanged", ct.children[1].weight == 2 and ct.gap == 0.1)

-- Golden: the target layout minus its grid (arrow + output beside a 2-wide block).
c = tsolve({ area = { x = 0.9, y = 0.9 }, gap = 0.04, children = {
    { weight = 3 }, { weight = 1 }, { weight = 1.2 } } })
-- free = 0.9 - 0.08 = 0.82; shares 3/5.2, 1/5.2, 1.2/5.2.
local f = 0.82 / 5.2
rect_is("golden w1", c[1], -0.45 + 1.5 * f, 0, 3 * f, 0.9)
rect_is("golden w2", c[2], -0.45 + 3 * f + 0.04 + 0.5 * f, 0, f, 0.9)
rect_is("golden w3", c[3], 0.45 - 0.6 * f, 0, 1.2 * f, 0.9)

-- Property tests: random trees (rows, columns, grids, leaves), fixed seed.
math.randomseed(12345)
local EPS = 1e-9
local function rnd(a, b) return a + (b - a) * math.random() end

local function rand_node(depth, in_root)
    local node = {}
    if not in_root then
        local k = math.random()
        if k < 0.25 then
            node.size = { x = rnd(0, 0.8), y = rnd(0, 0.8) }
        elseif k < 0.35 then
            node.weight = 0
        elseif k < 0.8 then
            node.weight = rnd(0.1, 4)
        end
    end
    if math.random() < 0.15 then
        node.dir = "grid"
        node.cols = math.random(1, 4)
        node.count = math.random(1, 6)
        node.pad = math.random() < 0.5 and rnd(0, 0.08) or nil
        node.gap = math.random() < 0.5 and rnd(0, 0.3) or nil
    elseif depth > 1 and math.random() < 0.6 then
        node.dir = math.random() < 0.5 and "row" or "column"
        node.pad = math.random() < 0.5 and rnd(0, 0.08) or nil
        node.gap = math.random() < 0.5 and rnd(0, 0.15) or nil
        node.children = {}
        for i = 1, math.random(1, 4) do
            node.children[i] = rand_node(depth - 1, false)
        end
    end
    return node
end

local function bbox(rects, from, to)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for i = from, to do
        local r = rects[i]
        x0 = math.min(x0, r.x - r.w / 2); x1 = math.max(x1, r.x + r.w / 2)
        y0 = math.min(y0, r.y - r.h / 2); y1 = math.max(y1, r.y + r.h / 2)
    end
    return x0, y0, x1, y1
end

local function overlap(a, b)
    return math.min(a.x + a.w / 2, b.x + b.w / 2) - math.max(a.x - a.w / 2, b.x - b.w / 2) > EPS
        and math.min(a.y + a.h / 2, b.y + b.h / 2) - math.max(a.y - a.h / 2, b.y - b.h / 2) > EPS
end

local skipped = 0
local prop_ok = { count = true, inside = true, overlap = true, sizes = true, siblings = true }
for _ = 1, 500 do
    local rspec = rand_node(4, true)
    rspec.area = { x = rnd(0.2, 2), y = rnd(0.2, 2) }
    local cok, ct2 = pcall(layout.compile, rspec)
    if not cok then
        -- Too many leaves for this random draw; skip it.
        skipped = skipped + 1
        ct2 = layout.compile({ area = rspec.area, children = { {} } })
    end
    local rects = layout.solve(ct2, {})
    if #rects ~= ct2.leaf_count then prop_ok.count = false end
    local hx, hy = rspec.area.x / 2, rspec.area.y / 2
    for i, r in ipairs(rects) do
        if r.w < 0 or r.h < 0 then prop_ok.sizes = false end
        if r.x - r.w / 2 < -hx - EPS or r.x + r.w / 2 > hx + EPS
            or r.y - r.h / 2 < -hy - EPS or r.y + r.h / 2 > hy + EPS then
            prop_ok.inside = false
        end
        for j = i + 1, #rects do
            if overlap(r, rects[j]) then prop_ok.overlap = false end
        end
    end
    -- Sibling subtrees (by leaf range) occupy disjoint boxes.
    if ct2.kind == "container" then
        local from, boxes = 1, {}
        for _, kid in ipairs(ct2.children) do
            local to = from + kid.leaf_count - 1
            local x0, y0, x1, y1 = bbox(rects, from, to)
            boxes[#boxes + 1] = { x = (x0 + x1) / 2, y = (y0 + y1) / 2, w = x1 - x0, h = y1 - y0 }
            from = to + 1
        end
        for i = 1, #boxes do
            for j = i + 1, #boxes do
                if overlap(boxes[i], boxes[j]) then prop_ok.siblings = false end
            end
        end
    end
end
check("prop few skipped draws", skipped < 50)
check("prop leaf count", prop_ok.count)
check("prop sizes >= 0", prop_ok.sizes)
check("prop leaves inside area", prop_ok.inside)
check("prop no overlaps", prop_ok.overlap)
check("prop sibling subtrees disjoint", prop_ok.siblings)

-- Property: one-level extents (+ gaps) sum to the inner length unless the
-- group is centered with room to spare; never exceed it.
local sums_ok, centered_ok = true, true
for _ = 1, 500 do
    local is_row = math.random() < 0.5
    local pad, gap = rnd(0, 0.1), rnd(0, 0.2)
    local sspec = { area = { x = rnd(0.3, 2), y = rnd(0.3, 2) }, pad = pad, gap = gap,
        dir = is_row and "row" or "column", children = {} }
    local n, weighted = math.random(1, 6), false
    for i = 1, n do
        local k = {}
        if math.random() < 0.4 then
            k.size = { x = rnd(0, 0.9), y = rnd(0, 0.9) }
        else
            k.weight = rnd(0.1, 3)
            weighted = true
        end
        sspec.children[i] = k
    end
    local rects = layout.solve(sspec, {})
    local room = math.max(0, (is_row and sspec.area.x or sspec.area.y) - 2 * pad)
    local x0, y0, x1, y1 = bbox(rects, 1, #rects)
    local span = is_row and (x1 - x0) or (y1 - y0)
    local sum = 0
    for i = 1, n do sum = sum + (is_row and rects[i].w or rects[i].h) end
    local eff_gap = n > 1 and math.min(gap, room / (n - 1)) or 0
    local used = sum + eff_gap * (n - 1)
    if weighted then
        if math.abs(used - room) > 1e-9 or math.abs(span - room) > 1e-9 then sums_ok = false end
    else
        if used > room + 1e-9 then sums_ok = false end
        -- Centered: equal margins on both sides.
        local mid = is_row and (x0 + x1) / 2 or (y0 + y1) / 2
        if math.abs(mid) > 1e-9 then centered_ok = false end
    end
end
check("prop extents sum to parent", sums_ok)
check("prop unweighted group centered", centered_ok)

-- Property: desugar(flat, entries) solves exactly like the flat solver.
local eq_ok = true
local DIRS = { "row", "column", "grid" }
for _ = 1, 500 do
    local dir = DIRS[math.random(1, 3)]
    local fspec = { dir = dir, size = { x = rnd(0.2, 2), y = rnd(0.2, 2) } }
    if dir == "grid" then fspec.cols = math.random(1, 4) end
    if math.random() < 0.6 then fspec.pad = rnd(0, 0.6) end
    if math.random() < 0.6 then fspec.gap = rnd(0, 0.8) end
    local entries = {}
    for i = 1, math.random(0, 8) do
        local k = math.random()
        if k < 0.3 then
            entries[i] = { size = { x = rnd(0, 1.5), y = rnd(0, 1.5) } }
        elseif k < 0.5 then
            entries[i] = { weight = ({ 0, -1, "x", 2.5, 4 })[math.random(1, 5)] }
        elseif k < 0.6 then
            entries[i] = false
        else
            entries[i] = "item"
        end
    end
    if math.random() < 0.3 then entries.n = math.random(0, 10) end
    local want = layout.solve(fspec, entries)
    local got = layout.solve(layout.desugar(layout.compile(fspec), entries), {})
    if #got ~= #want then
        eq_ok = false
    else
        for i, w in ipairs(want) do
            local gr = got[i]
            if not (near(gr.x, w.x) and near(gr.y, w.y) and near(gr.w, w.w) and near(gr.h, w.h)) then
                eq_ok = false
            end
        end
    end
end
check("prop desugar equals flat solve", eq_ok)

-- Leaf z offsets (tree layouts).
local zc = layout.solve({
    children = { { z = -0.1 }, { weight = 2 }, { dir = "grid", cols = 2, count = 2 } },
}, {})
check("z: carried on leaf rect", zc[1].z == -0.1)
check("z: unset leaf has no z", zc[2].z == nil and zc[3].z == nil and zc[4].z == nil)
check("z: root leaf", layout.solve({ area = { x = 1, y = 1 }, z = 0.2 }, {})[1].z == 0.2)
check("z: range recorded", (function()
    local zt = layout.compile({ children = { { z = -0.2 }, { z = 0.3 }, {} } })
    return zt.z_min == -0.2 and zt.z_max == 0.3
end)())
check("z: flat layouts have no z", layout.solve({ dir = "row" }, { "a" })[1].z == nil)
local function zbad(node) return not pcall(layout.compile, { children = { node } }) end
check("z: string rejected", zbad({ z = "1" }))
check("z: nan rejected", zbad({ z = 0 / 0 }))
check("z: inf rejected", zbad({ z = math.huge }))
check("z: container rejected", zbad({ z = 0.1, children = { {} } }))
check("z: grid rejected", zbad({ z = 0.1, dir = "grid", cols = 1, count = 1 }))
check("z: error names path", (function()
    local _, e = pcall(layout.compile, { children = { {}, { z = "x" } } })
    return tostring(e):find("layout.children[2].z must be a finite number", 1, true) ~= nil
end)())

-- compile: name map.
local nm = layout.compile({
    name = "root", gap = 0.1,
    children = {
        { name = "input", dir = "grid", cols = 3, count = 9 },
        { name = "arrow" },
        { name = "right", dir = "column", children = { { name = "top" }, {}, { name = "bottom" } } },
        {},
        { name = "last" },
    },
}).names
check("names leaf", nm.arrow == 10 and nm.top == 11 and nm.bottom == 13 and nm.last == 15)
check("names grid range", type(nm.input) == "table" and nm.input[1] == 1 and nm.input[2] == 9)
check("names container range", nm.right[1] == 11 and nm.right[2] == 13)
check("names root range", nm.root[1] == 1 and nm.root[2] == 15)
check("names unnamed skipped", next(layout.compile({ children = { {}, {} } }).names) == nil)
check("names leaf root", layout.compile({ name = "solo", area = { x = 1, y = 1 } }).names.solo == 1)
check("names flat empty", next(layout.compile({ dir = "row" }).names) == nil)
check("names dup leaf", cfails({ children = { { name = "a" }, { name = "a" } } },
    'layout.children[2].name "a" is already used by layout.children[1]'))
check("names dup nested", cfails({ children = { { name = "a" },
    { children = { { name = "a" } } } } }, "is already used by"))
check("names dup container vs leaf", cfails({ children = { { name = "a", children = { {} } },
    { name = "a" } } }, "is already used by"))
check("names empty string", cfails({ children = { { name = "" } } }, "name must be a non-empty string"))
check("names non-string", cfails({ children = { { name = 5 } } }, "name must be a non-empty string"))

print(string.format("layout_test: %d/%d passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
