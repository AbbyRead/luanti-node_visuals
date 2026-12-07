-- Pure layout solver. No engine calls.
local layout = {}

local DEFAULT_SIZE = 0.9

local function num(v, default)
    if type(v) == "number" then
        return v
    end
    return default
end

local function fixed_size(entry)
    if type(entry) ~= "table" or type(entry.size) ~= "table" then
        return nil
    end
    local sx, sy = entry.size.x, entry.size.y
    if type(sx) == "number" and type(sy) == "number" then
        return sx, sy
    end
    return nil
end

local function weight_of(entry)
    if type(entry) ~= "table" then
        return 1
    end
    return math.max(0, num(entry.weight, 1))
end

-- Equal rects, row-major from top-left; a partial last row stays left-aligned.
local function solve_grid(cols, n, inner_w, inner_h, gap)
    local rows = math.ceil(n / cols)
    local w = math.max(0, (inner_w - (cols - 1) * gap) / cols)
    local h = math.max(0, (inner_h - (rows - 1) * gap) / rows)
    local rects = {}
    for i = 1, n do
        local r = math.floor((i - 1) / cols)
        local c = (i - 1) % cols
        rects[i] = {
            x = -inner_w / 2 + (c + 0.5) * w + c * gap,
            y = inner_h / 2 - (r + 0.5) * h - r * gap,
            w = w,
            h = h,
        }
    end
    return rects
end

local LAYOUT_KEYS = { dir = true, cols = true, pad = true, gap = true, size = true }
local COMPILED = {} -- metatable tag

local function default_fail(msg)
    error("node_visuals layout: " .. msg, 0)
end

local function check_number(fail, what, v)
    if type(v) ~= "number" or v ~= v or v < 0 then
        fail(what .. " must be a number >= 0, got " .. tostring(v))
    end
end

local MAX_DEPTH = 8
local MAX_LEAVES = 64
local NODE_KEYS = {
    dir = true, cols = true, count = true, pad = true, gap = true,
    weight = true, size = true, name = true, children = true, z = true,
}

local function is_int(v, min)
    return type(v) == "number" and v % 1 == 0 and v >= min and v ~= math.huge
end

local function pair_of(fail, what, v, default)
    if v == nil then
        return { x = default, y = default }
    end
    if type(v) ~= "table" then
        fail(what .. " must be a table {x, y}")
    end
    local x, y = v.x, v.y
    if default ~= nil then
        x = x == nil and default or x
        y = y == nil and default or y
    end
    check_number(fail, what .. ".x", x)
    check_number(fail, what .. ".y", y)
    return { x = x, y = y }
end

-- Compile one node; `ctx` carries the fail hook, leaf total and cycle path.
local function compile_node(ctx, node, path, depth, is_root)
    local fail = function(msg) ctx.fail(msg) end
    if type(node) ~= "table" then
        fail(path .. " must be a table")
    end
    if ctx.active[node] then
        fail(path .. " forms a cycle")
    end
    if depth > MAX_DEPTH then
        fail(path .. " exceeds the maximum depth of " .. MAX_DEPTH)
    end
    for k in pairs(node) do
        if not NODE_KEYS[k] and not (is_root and k == "area") then
            local hint = k == "area" and " (area is only valid on the root)" or ""
            fail("unknown key '" .. tostring(k) .. "' in " .. path .. hint)
        end
    end
    if is_root then
        if node.weight ~= nil or node.size ~= nil then
            fail(path .. ": weight and size are not valid on the root; use area")
        end
    end

    local kind
    if node.children ~= nil then
        kind = "container"
    elseif node.dir == "grid" or node.count ~= nil then
        kind = "grid"
    else
        kind = "leaf"
    end

    local dir = node.dir
    if kind == "leaf" then
        if dir ~= nil then
            fail(path .. ".dir is only valid on containers and grids")
        end
        if node.gap ~= nil then
            fail(path .. ".gap is only valid on containers and grids")
        end
        if node.cols ~= nil then
            fail(path .. ".cols is only valid with dir 'grid'")
        end
    elseif kind == "container" then
        dir = dir == nil and "row" or dir
        if dir ~= "row" and dir ~= "column" then
            fail(path .. ".dir must be 'row' or 'column' when children are given, got "
                .. tostring(dir))
        end
        if node.cols ~= nil or node.count ~= nil then
            fail(path .. ".cols and .count are only valid on grid nodes")
        end
    else
        if dir ~= "grid" then
            fail(path .. ".dir must be 'grid' when count is given, got " .. tostring(dir))
        end
        if not is_int(node.cols, 1) then
            fail(path .. ".cols must be an integer >= 1 for dir 'grid'")
        end
        if not is_int(node.count, 1) then
            fail(path .. ".count must be an integer >= 1 for dir 'grid'")
        end
    end

    local out = { kind = kind, dir = dir }
    local first = ctx.counter + 1
    if node.z ~= nil then
        if kind ~= "leaf" then
            fail(path .. ".z is only valid on leaf nodes")
        end
        if type(node.z) ~= "number" or node.z ~= node.z or math.abs(node.z) == math.huge then
            fail(path .. ".z must be a finite number, got " .. tostring(node.z))
        end
        out.z = node.z
        ctx.z_min = math.min(ctx.z_min, node.z)
        ctx.z_max = math.max(ctx.z_max, node.z)
    end
    out.pad = node.pad == nil and 0 or node.pad
    out.gap = node.gap == nil and 0 or node.gap
    check_number(fail, path .. ".pad", out.pad)
    check_number(fail, path .. ".gap", out.gap)
    if node.name ~= nil then
        if type(node.name) ~= "string" or node.name == "" then
            fail(path .. ".name must be a non-empty string")
        end
        if ctx.seen[node.name] then
            fail(path .. '.name "' .. node.name .. '" is already used by ' .. ctx.seen[node.name])
        end
        ctx.seen[node.name] = path
        out.name = node.name
    end
    if not is_root then
        out.weight = node.weight == nil and 1 or node.weight
        check_number(fail, path .. ".weight", out.weight)
        if node.size ~= nil then
            if type(node.size) ~= "table" or node.size.x == nil or node.size.y == nil then
                fail(path .. ".size must be a table with both x and y")
            end
            out.size = pair_of(fail, path .. ".size", node.size)
        end
    end

    if kind == "leaf" then
        out.leaf_count = 1
        ctx.counter = ctx.counter + 1
    elseif kind == "grid" then
        out.cols, out.count = node.cols, node.count
        out.rows = math.ceil(node.count / node.cols)
        out.leaf_count = node.count
        ctx.counter = ctx.counter + node.count
    else
        local kids = node.children
        if type(kids) ~= "table" then
            fail(path .. ".children must be a list of nodes")
        end
        local n = 0
        for k in pairs(kids) do
            if not is_int(k, 1) then
                fail(path .. ".children must be a list, found key " .. tostring(k))
            end
            n = n + 1
        end
        if n == 0 or #kids ~= n then
            fail(path .. ".children must be a non-empty list without holes")
        end
        out.children = {}
        out.leaf_count = 0
        ctx.active[node] = true
        for i = 1, n do
            local child = compile_node(ctx, kids[i], path .. ".children[" .. i .. "]",
                depth + 1, false)
            out.children[i] = child
            out.leaf_count = out.leaf_count + child.leaf_count
            if out.leaf_count > MAX_LEAVES then
                fail("layout has more than " .. MAX_LEAVES .. " leaves")
            end
        end
        ctx.active[node] = nil
    end
    if out.leaf_count > MAX_LEAVES then
        fail("layout has more than " .. MAX_LEAVES .. " leaves")
    end
    if out.name then
        ctx.names[out.name] = kind == "leaf" and first or { first, ctx.counter }
    end
    return out
end

local function compile_tree(spec, fail)
    local ctx = {
        fail = fail, active = {}, z_min = 0, z_max = 0,
        counter = 0, seen = {}, names = {},
    }
    local root = compile_node(ctx, spec, "layout", 1, true)
    root.area = pair_of(fail, "layout.area", spec.area, DEFAULT_SIZE)
    -- Alias so size readers (register-time radius) work on tree roots too.
    root.size = { x = root.area.x, y = root.area.y }
    root.tree = true
    root.z_min, root.z_max = ctx.z_min, ctx.z_max
    root.names = ctx.names
    return setmetatable(root, COMPILED)
end

-- A spec is a tree when it has children, a grid count or an area.
local function is_tree_spec(spec)
    return type(spec) == "table"
        and (spec.children ~= nil or spec.count ~= nil or spec.area ~= nil)
end

--- Validate a layout spec and return a normalized, tagged table.
-- spec: { dir = "row"|"column"|"grid", cols (grid only), pad, gap, size = {x, y} }
-- fail: optional function(msg) that raises; defaults to a plain error.
-- Return { dir, cols, pad, gap, size = {x, y} } with defaults filled.
-- Flat specs carry `names = {}`. Duplicate node names fail.
-- Already-compiled specs are returned as is.
-- Tree specs (children, grid count or area; see api.d.lua) return the root node:
-- { tree = true, kind = "container"|"grid"|"leaf", leaf_count, area, size (= area),
--   names (name -> slot for leaves, name -> { first, last } for containers and grids),
--   z_min, z_max (extremes of leaf z offsets, including 0), leaf nodes may carry z,
--   dir, pad, gap, name?, cols/count/rows (grid), children (container) }.
-- Child nodes also carry weight and size (fixed {x, y} or nil).
---@param spec any Raw spec or an already-compiled layout.
---@param fail? fun(msg: string)
---@return node_visuals.Compiled
function layout.compile(spec, fail)
    if getmetatable(spec) == COMPILED then
        return spec
    end
    fail = fail or default_fail
    if is_tree_spec(spec) then
        return compile_tree(spec, fail)
    end
    spec = spec == nil and {} or spec
    if type(spec) ~= "table" then
        fail("layout must be a table")
    end
    for k in pairs(spec) do
        if not LAYOUT_KEYS[k] then
            fail("unknown layout key '" .. tostring(k) .. "'")
        end
    end
    local dir = spec.dir or "row"
    if dir ~= "row" and dir ~= "column" and dir ~= "grid" then
        fail("layout.dir must be 'row', 'column' or 'grid', got " .. tostring(dir))
    end
    local cols = spec.cols
    if dir == "grid" then
        if type(cols) ~= "number" or cols < 1 or cols % 1 ~= 0 or cols == math.huge then
            fail("layout.cols must be an integer >= 1 for dir 'grid'")
        end
    elseif cols ~= nil then
        fail("layout.cols is only valid with dir 'grid'")
    end
    local pad = spec.pad == nil and 0 or spec.pad
    local gap = spec.gap == nil and 0 or spec.gap
    check_number(fail, "layout.pad", pad)
    check_number(fail, "layout.gap", gap)
    local size = spec.size == nil and {} or spec.size
    if type(size) ~= "table" then
        fail("layout.size must be a table {x, y}")
    end
    local sx = size.x == nil and DEFAULT_SIZE or size.x
    local sy = size.y == nil and DEFAULT_SIZE or size.y
    check_number(fail, "layout.size.x", sx)
    check_number(fail, "layout.size.y", sy)

    return setmetatable({
        kind = "flat",
        dir = dir,
        cols = cols,
        pad = pad,
        gap = gap,
        size = { x = sx, y = sy },
        names = {},
    }, COMPILED)
end

-- Solve a container's children inside `rect`; append leaf rects depth-first.
local solve_node

local function solve_container(node, rect, out)
    local kids = node.children
    local n = #kids
    local is_row = node.dir == "row"
    local inner_w = math.max(0, rect.w - 2 * node.pad)
    local inner_h = math.max(0, rect.h - 2 * node.pad)
    local main_len = is_row and inner_w or inner_h
    local cross_len = is_row and inner_h or inner_w

    -- Shrink the gap when the gaps alone overflow (legacy trees keep it).
    local gap = node.gap
    if not node.legacy and n > 1 and gap * (n - 1) > main_len then
        gap = main_len / (n - 1)
    end
    local avail = math.max(0, main_len - gap * (n - 1))

    local main, cross = {}, {}
    local fixed_total, weight_total = 0, 0
    for i = 1, n do
        local kid = kids[i]
        if kid.size then
            main[i] = is_row and kid.size.x or kid.size.y
            cross[i] = is_row and kid.size.y or kid.size.x
            if not node.legacy then
                cross[i] = math.min(cross[i], cross_len)
            end
            fixed_total = fixed_total + main[i]
        else
            cross[i] = cross_len
            weight_total = weight_total + kid.weight
        end
    end

    -- Scale fixed sizes down on overflow; weighted children get nothing then.
    local scale = not node.legacy and fixed_total > avail and avail / fixed_total or 1
    local free = math.max(0, avail - fixed_total)
    local used = gap * (n - 1)
    for i = 1, n do
        if main[i] then
            main[i] = main[i] * scale
        else
            main[i] = weight_total > 0 and free * kids[i].weight / weight_total or 0
        end
        used = used + main[i]
    end

    -- Center the group on the main axis (no-op when weighted children fill it).
    local cursor = (main_len - used) / 2
    for i = 1, n do
        local mid = cursor + main[i] / 2 - main_len / 2
        local kid_rect
        if is_row then
            kid_rect = { x = rect.x + mid, y = rect.y, w = main[i], h = cross[i] }
        else
            kid_rect = { x = rect.x, y = rect.y - mid, w = cross[i], h = main[i] }
        end
        solve_node(kids[i], kid_rect, out)
        cursor = cursor + main[i] + gap
    end
end

-- Solve a grid node: solve_grid on the padded rect, shifted to the rect center.
local function solve_grid_node(node, rect, out)
    local inner_w = math.max(0, rect.w - 2 * node.pad)
    local inner_h = math.max(0, rect.h - 2 * node.pad)
    local gap = node.gap
    if not node.legacy then
        -- Keep cells inside the rect when the gaps alone overflow.
        if node.cols > 1 then
            gap = math.min(gap, inner_w / (node.cols - 1))
        end
        if node.rows > 1 then
            gap = math.min(gap, inner_h / (node.rows - 1))
        end
    end
    for _, cell in ipairs(solve_grid(node.cols, node.count, inner_w, inner_h, gap)) do
        cell.x = cell.x + rect.x
        cell.y = cell.y + rect.y
        out[#out + 1] = cell
    end
end

function solve_node(node, rect, out)
    if node.kind == "leaf" then
        rect.z = node.z
        out[#out + 1] = rect
    elseif node.kind == "container" then
        solve_container(node, rect, out)
    else
        solve_grid_node(node, rect, out)
    end
end

--- Turn a flat layout plus its entries into a one-level tree.
-- Flat row/column: a container with one leaf per entry (entry weight/size).
-- Flat grid: a grid node with one cell per entry.
-- The tree carries `legacy = true`, so solving it reproduces the flat
-- solver exactly, including its overflow behavior.
-- spec: output of layout.compile (a raw spec is compiled; trees are returned as is).
-- entries: list; `entries.n` overrides `#entries`.
---@param spec any
---@param entries? table
---@return table
function layout.desugar(spec, entries)
    spec = layout.compile(spec)
    if spec.tree then
        return spec
    end
    entries = entries or {}
    local n = math.max(0, entries.n or #entries)
    local root = {
        pad = spec.pad,
        gap = spec.gap,
        area = { x = spec.size.x, y = spec.size.y },
        size = { x = spec.size.x, y = spec.size.y },
        leaf_count = n,
        tree = true,
        legacy = true,
    }
    if spec.dir == "grid" and n > 0 then
        root.kind, root.dir = "grid", "grid"
        root.cols, root.count = spec.cols, n
        root.rows = math.ceil(n / spec.cols)
    else
        root.kind = "container"
        root.dir = spec.dir == "column" and "column" or "row"
        root.children = {}
        for i = 1, spec.dir == "grid" and 0 or n do
            local fx, fy = fixed_size(entries[i])
            root.children[i] = {
                kind = "leaf", pad = 0, gap = 0, leaf_count = 1,
                weight = weight_of(entries[i]),
                size = fx and { x = fx, y = fy } or nil,
            }
        end
    end
    return setmetatable(root, COMPILED)
end

--- Solve rects for a list of entries.
-- Tree layouts ignore `entries`: the shape is fixed and one rect per leaf is
-- returned in depth-first order (children in order, grids row-major).
-- spec: output of layout.compile; a raw spec is compiled on entry.
-- entries: list (false/"" allowed); `entries.n` overrides `#entries`.
-- Return list of { x, y, w, h, z? } (rect centers, face-local, +x right, +y up).
-- `z` is the leaf node's depth offset (tree layouts only; nil when unset).
-- Fixed-size entries keep their size on the main axis; weighted entries share
-- the rest. If no weighted entry absorbs the space, the group is centered.
---@param spec any
---@param entries table
function layout.solve(spec, entries)
    spec = layout.compile(spec)
    if spec.tree then
        local out = {}
        solve_node(spec, { x = 0, y = 0, w = spec.area.x, h = spec.area.y }, out)
        return out
    end
    local dir, cols = spec.dir, spec.cols
    local is_row = dir == "row"
    local pad, gap = spec.pad, spec.gap
    local inner_w = math.max(0, spec.size.x - 2 * pad)
    local inner_h = math.max(0, spec.size.y - 2 * pad)

    local n = entries.n or #entries
    if dir == "grid" then
        if n <= 0 then
            return {}
        end
        return solve_grid(cols, n, inner_w, inner_h, gap)
    end

    local main_len = is_row and inner_w or inner_h
    local cross_len = is_row and inner_h or inner_w

    local rects = {}
    if n <= 0 then
        return rects
    end

    -- Main-axis and cross-axis length per entry.
    local main, cross = {}, {}
    local fixed_total, weight_total = 0, 0
    for i = 1, n do
        local entry = entries[i]
        local fx, fy = fixed_size(entry)
        if fx then
            main[i] = is_row and fx or fy
            cross[i] = is_row and fy or fx
            fixed_total = fixed_total + main[i]
        else
            cross[i] = cross_len
            weight_total = weight_total + weight_of(entry)
        end
    end

    local free = math.max(0, main_len - (n - 1) * gap - fixed_total)
    local used = (n - 1) * gap + fixed_total
    for i = 1, n do
        if not main[i] then
            local share = weight_total > 0 and free * weight_of(entries[i]) / weight_total or 0
            main[i] = share
            used = used + share
        end
    end

    -- Center the whole group on the main axis.
    local cursor = (main_len - used) / 2
    for i = 1, n do
        local center = cursor + main[i] / 2 - main_len / 2
        if is_row then
            rects[i] = { x = center, y = 0, w = main[i], h = cross[i] }
        else
            rects[i] = { x = 0, y = -center, w = cross[i], h = main[i] }
        end
        cursor = cursor + main[i] + gap
    end
    return rects
end

return layout
