-- Registry, node callback wrapping, and the refresh/diff algorithm.
local modules = ...
local basis = modules.basis
local layout = modules.layout
local content = modules.content
local entity = modules.entity

local lifecycle = {}

local FACES = { front = true, back = true, left = true, right = true, top = true, bottom = true }
local DEF_KEYS = {
    face = true, max = true, layout = true, items = true,
    depth = true, on_punch = true, on_rightclick = true, surfaces = true,
    area = true,
}
local SURFACE_KEYS = { face = true, layout = true, depth = true }
local DEFAULT_DEPTH = entity.DEFAULT_Z
local RADIUS_MARGIN = 0.25
local MIN_CELL = 1e-4

-- nodename -> normalized def
local registry = {}

-- Function-layout results: spec table -> compiled tree. Weak keys, so a
-- spec the caller drops is collected. Specs must not be mutated after return.
local compiled_cache = setmetatable({}, { __mode = "k" })

local function fail(node_name, msg)
    error("node_visuals: [" .. tostring(node_name) .. "] " .. msg, 3)
end

-- Validate one surface spec; return { face, layout, depth, radius }.
-- `at` prefixes messages ("" for the single-surface sugar).
-- `dyn_area`: {x, y} for a function layout; no layout is compiled then, and the
-- radius assumes the farthest allowed depth (1) since leaf z is unknown.
---@return node_visuals.NormSurface
local function normalize_surface(node_name, face, layout_spec, depth, at, dyn_area)
    local function bad(msg) fail(node_name, at .. msg) end

    face = face or "front"
    if not FACES[face] then bad("unknown face '" .. tostring(face) .. "'") end

    local compiled = not dyn_area and layout.compile(layout_spec, bad) or nil
    local area = dyn_area or (compiled --[[@as node_visuals.Compiled]]).area
        or (compiled --[[@as node_visuals.Compiled]]).size

    depth = depth == nil and DEFAULT_DEPTH or depth
    if type(depth) ~= "number" or depth ~= depth or depth <= 0 or depth > 1 then
        bad("depth must be a number > 0 and <= 1, got " .. tostring(depth))
    end

    -- Leaf z offsets (tree layouts) must keep every entity in (0, 1] units out.
    local z_min = compiled and compiled.z_min or 0
    local z_max = compiled and compiled.z_max or 0
    if depth + z_min <= 0 or depth + z_max > 1 then
        bad("depth + leaf z must stay > 0 and <= 1, got range "
            .. (depth + z_min) .. " to " .. (depth + z_max))
    end

    -- Farthest possible rect center: face-area corner, offset out by depth.
    local far = dyn_area and 1 or math.max(depth + z_max, math.abs(depth + z_min))
    return {
        face = face,
        layout = compiled,
        depth = depth,
        radius = math.sqrt((area.x / 2) ^ 2 + (area.y / 2) ^ 2 + far ^ 2) + RADIUS_MARGIN,
    }
end

-- Validate a user def and return a copy with defaults filled.
local function normalize_def(node_name, def)
    if type(def) ~= "table" then
        fail(node_name, "def must be a table, got " .. type(def))
    end
    for k in pairs(def) do
        if not DEF_KEYS[k] then fail(node_name, "unknown def key '" .. tostring(k) .. "'") end
    end
    if type(def.items) ~= "function" then
        fail(node_name, "def.items must be a function(pos)")
    end

    for _, hook in ipairs({ "on_punch", "on_rightclick" }) do
        if def[hook] ~= nil and type(def[hook]) ~= "function" then
            fail(node_name, "def." .. hook .. " must be a function")
        end
    end

    local max = def.max or 8
    if type(max) ~= "number" or max < 1 or max % 1 ~= 0 then
        fail(node_name, "max must be an integer >= 1, got " .. tostring(max))
    end

    local dyn = type(def.layout) == "function"
    if def.area ~= nil and not dyn then
        fail(node_name, "def.area is only valid with a function layout")
    end
    local dyn_area
    if dyn then
        if def.surfaces ~= nil then
            fail(node_name, "surfaces cannot be combined with face, layout or depth")
        end
        local a = def.area
        if type(a) ~= "table" or type(a.x) ~= "number" or type(a.y) ~= "number"
            or a.x ~= a.x or a.y ~= a.y or a.x < 0 or a.y < 0
            or a.x == math.huge or a.y == math.huge then
            fail(node_name, "def.area must be a table {x, y} of numbers >= 0 when layout is a function")
        end
        dyn_area = { x = a.x, y = a.y }
    end

    local surfaces, names = {}, {}
    if def.surfaces == nil then
        local s = normalize_surface(node_name, def.face, def.layout, def.depth, "", dyn_area)
        surfaces[1] = s
        s.first = 1
        if dyn then
            s.count = max -- upper bound; the real count comes from the layout
        elseif s.layout.tree then
            if def.max ~= nil and def.max ~= s.layout.leaf_count then
                fail(node_name, "max is " .. tostring(def.max) .. " but the tree layout has "
                    .. s.layout.leaf_count .. " leaves; omit max")
            end
            max = s.layout.leaf_count
            s.count = max
        end
        names = s.layout and s.layout.names or {}
    else
        if def.face ~= nil or def.layout ~= nil or def.depth ~= nil then
            fail(node_name, "surfaces cannot be combined with face, layout or depth")
        end
        local list = def.surfaces
        if type(list) ~= "table" or #list == 0 then
            fail(node_name, "surfaces must be a non-empty list")
        end
        local total = 0
        for i = 1, #list do
            local spec, at = list[i], "surfaces[" .. i .. "]: "
            if type(spec) ~= "table" then
                fail(node_name, at .. "must be a table, got " .. type(spec))
            end
            for k in pairs(spec) do
                if not SURFACE_KEYS[k] then
                    fail(node_name, at .. "unknown key '" .. tostring(k) .. "'")
                end
            end
            if type(spec.layout) == "function" then
                fail(node_name, at .. "layout must be a table; function layouts are only "
                    .. "supported through def.layout")
            end
            local s = normalize_surface(node_name, spec.face, spec.layout, spec.depth, at)
            if not s.layout.tree then
                fail(node_name, at .. "layout must be a tree (give it children, or dir = 'grid' with count)")
            end
            s.first, s.count = total + 1, s.layout.leaf_count
            for name, v in pairs(s.layout.names or {}) do
                if names[name] then
                    fail(node_name, at .. "name '" .. name .. "' is already used by an earlier surface")
                end
                names[name] = type(v) == "table"
                    and { v[1] + total, v[2] + total } or v + total
            end
            total = total + s.count
            surfaces[i] = s
        end
        if def.max ~= nil and def.max ~= total then
            fail(node_name, "max is " .. tostring(def.max) .. " but the surfaces have "
                .. total .. " leaves; omit max")
        end
        max = total
    end

    local radius = 0
    for _, s in ipairs(surfaces) do radius = math.max(radius, s.radius) end

    return {
        max = max,
        items = def.items,
        surfaces = surfaces,
        names = names,
        tree = dyn or surfaces[1].layout.tree == true,
        layout_fn = dyn and def.layout or nil,
        area = dyn_area,
        on_punch = def.on_punch,
        on_rightclick = def.on_rightclick,
        radius = radius,
    }
end

local function same_pos(a, b)
    return a.x == b.x and a.y == b.y and a.z == b.z
end

local function round_pos(pos)
    return {
        x = math.floor(pos.x + 0.5),
        y = math.floor(pos.y + 0.5),
        z = math.floor(pos.z + 0.5),
    }
end

-- Group the node's display entities by slot. One radius scan.
-- Return slot -> list of ObjectRefs; slotless entities go under key `false`.
local function collect(pos, radius)
    ---@type table<integer|false, ObjectRef[]>
    local by_slot = {}
    for _, obj in ipairs(core.get_objects_inside_radius(pos, radius)) do
        local ent = obj:get_luaentity() --[[@as node_visuals.Entity?]]
        if ent and ent.name == entity.NAME and ent.parent_pos and same_pos(ent.parent_pos, pos) then
            local slot = ent.slot
            local list = by_slot[type(slot) == "number" and slot or false]
            if not list then
                list = {}
                -- LuaLS flags writes through a variable key that may be false.
                if type(slot) == "number" then
                    by_slot[slot] = list
                else
                    by_slot[false] = list
                end
            end
            list[#list + 1] = obj
        end
    end
    return by_slot
end

local function q(v)
    return string.format("%d", math.floor(v * 10000 + 0.5))
end

-- Signature = shape .. "#" .. value. Shape changes need a respawn;
-- a value-only change can be applied with set_properties.
-- Infotext is deliberately absent: it is updated in place.
local function make_sig(norm, props, rect, b, z)
    local r = b.rotation
    return table.concat({
        norm.kind, props.visual,
        q(rect.x), q(rect.y), q(rect.w), q(rect.h),
        q(r.x), q(r.y), q(r.z), q(norm.scale or 1),
        norm.fit or "contain", norm.aspect and q(norm.aspect) or "-",
        norm.pointable and "1" or "0", q(z),
    }, "|") .. "#" .. tostring(norm.value)
        .. "@" .. tostring(props.node and props.node.param2 or 0)
end

local function shape_of(sig)
    if type(sig) ~= "string" then return nil end
    local i = sig:find("#", 1, true)
    return i and sig:sub(1, i - 1) or nil
end

local function remove_all(list)
    for _, obj in ipairs(list) do obj:remove() end
end

-- Call a function layout, compile it (cached by table identity) and check it
-- against the registered area, max and depth. Return the compiled tree.
local function resolve_layout(reg, node_name, pos, depth)
    local function bad(msg) fail(node_name, "layout(pos): " .. msg) end
    local spec = reg.layout_fn({ x = pos.x, y = pos.y, z = pos.z })
    if type(spec) ~= "table" then
        bad("must return a layout table, got " .. type(spec))
    end
    local compiled = compiled_cache[spec]
    if not compiled then
        compiled = layout.compile(spec, bad)
        if not compiled.tree then
            bad("must return a tree layout (children, or dir = 'grid' with count)")
        end
        compiled_cache[spec] = compiled
    end

    local a = compiled.area
    if math.abs(a.x - reg.area.x) > 1e-9 or math.abs(a.y - reg.area.y) > 1e-9 then
        bad("area {" .. a.x .. ", " .. a.y .. "} differs from def.area {"
            .. reg.area.x .. ", " .. reg.area.y .. "}")
    end
    if compiled.leaf_count > reg.max then
        bad("has " .. compiled.leaf_count .. " leaves but max is " .. reg.max)
    end
    if depth + compiled.z_min <= 0 or depth + compiled.z_max > 1 then
        bad("depth + leaf z must stay > 0 and <= 1, got range "
            .. (depth + compiled.z_min) .. " to " .. (depth + compiled.z_max))
    end
    return compiled
end

--- Rebuild the visuals of the node at `pos` to match `items(pos)`.
-- Idempotent. No-op if the node is unloaded or not a visual node.
function lifecycle.refresh(pos)
    pos = round_pos(pos)
    local node = core.get_node_or_nil(pos)
    if not node then return end
    local reg = registry[node.name]
    if not reg then return end

    local list = reg.items({ x = pos.x, y = pos.y, z = pos.z })
    if type(list) ~= "table" then
        fail(node.name, "items(pos) must return a table, got " .. type(list))
    end
    local tree = reg.tree
    local surfaces = reg.surfaces
    local n
    if tree then
        n = reg.max
        if reg.layout_fn then
            local s = surfaces[1]
            local compiled = resolve_layout(reg, node.name, pos, s.depth)
            n = compiled.leaf_count
            surfaces = { {
                face = s.face, layout = compiled, depth = s.depth, first = 1, count = n,
            } }
        end
        local given = list.n or #list
        if given > n then
            fail(node.name, "items(pos) returned " .. given .. " entries but the layout has "
                .. n .. " leaves")
        end
        for i = 1, given do
            local e = list[i]
            if type(e) == "table" and (e.weight ~= nil or e.size ~= nil) then
                fail(node.name, "entry " .. i .. ": weight and size are not allowed in tree "
                    .. "layouts; set them on the layout node")
            end
        end
    else
        n = math.min(list.n or #list, reg.max)
    end

    local norms = { n = n }
    for i = 1, n do
        norms[i] = content.normalize(list[i], node.name) or false
    end

    local found = collect(pos, reg.radius)

    for _, surf in ipairs(surfaces) do
        local b = basis.get(reg.paramtype2, node.param2, surf.face)
        local rects = layout.solve(surf.layout, norms)
        local first = surf.first
        local last = tree and first + surf.count - 1 or n

        for i = first, last do
            local objs = found[i] or {}
            found[i] = nil
            local norm, rect = norms[i], rects[i - first + 1]
            -- Tree cells squeezed to nothing get no entity.
            if tree and rect and (rect.w <= MIN_CELL or rect.h <= MIN_CELL) then
                rect = nil
            end

            if not norm or not rect then
                remove_all(objs)
            else
                local props = entity.finish_props(content.properties(norm, rect.w, rect.h), norm, b, rect)
                local z = surf.depth + (rect.z or 0)
                local sig = make_sig(norm, props, rect, b, z)

                -- Keep one entity: prefer an exact match; the rest are duplicates.
                local keep, keep_idx = objs[1], 1
                for j, obj in ipairs(objs) do
                    local ent = obj:get_luaentity() --[[@as node_visuals.Entity?]]
                    if ent and ent.sig == sig then
                        keep, keep_idx = obj, j
                        break
                    end
                end
                for j, obj in ipairs(objs) do
                    if j ~= keep_idx then obj:remove() end
                end

                local ent = keep and keep:get_luaentity() --[[@as node_visuals.Entity?]]
                if ent and ent.sig == sig then
                    if not ent.applied then
                        -- Reloaded entity: the engine may not persist properties.
                        keep:set_properties(props)
                        ent.pointable = props.pointable == true
                        ent.infotext = props.infotext
                        ent.applied = true
                    elseif (ent.infotext or "") ~= props.infotext then
                        keep:set_properties({ infotext = props.infotext })
                        ent.infotext = props.infotext
                    end
                elseif ent and shape_of(ent.sig) == shape_of(sig) then
                    keep:set_properties(props)
                    ent.sig = sig
                    ent.pointable = props.pointable == true
                    ent.infotext = props.infotext
                    ent.applied = true
                else
                    if keep then keep:remove() end
                    if not entity.spawn(pos, i, sig, b, rect, props, z) then
                        core.log("warning", "node_visuals: [" .. node.name .. "] could not spawn visual at "
                            .. core.pos_to_string(pos))
                    end
                end
            end
        end
    end

    -- Surplus slots and slotless entities.
    for _, objs in pairs(found) do
        remove_all(objs)
    end
end

-- Remove every display entity of the node at `pos`.
local function clear(pos, radius)
    pos = round_pos(pos)
    for _, objs in pairs(collect(pos, radius)) do
        remove_all(objs)
    end
end

function lifecycle.is_registered(name)
    return registry[name] ~= nil
end

--- Entity seam: classify an entity and forward hook events.
-- `event` is "check", "on_punch" or "on_rightclick"; `...` are the engine
-- callback args. Return "ok", "stale" (object already removed; do not touch
-- it) or "unknown" (node not loaded). Never calls items(pos).
---@param ent node_visuals.Entity
---@param event "check"|"on_punch"|"on_rightclick"
---@return "ok"|"stale"|"unknown"
function lifecycle.dispatch(ent, event, ...)
    local pp, slot = ent.parent_pos, ent.slot
    if type(pp) ~= "table" or type(slot) ~= "number" or slot % 1 ~= 0 then
        ent.object:remove()
        return "stale"
    end

    local node = core.get_node_or_nil(pp)
    if not node or node.name == "ignore" then return "unknown" end

    local reg = registry[node.name]
    if not reg or slot > reg.max then
        ent.object:remove()
        return "stale"
    end

    if event == "check" then return "ok" end

    local hook = reg[event]
    if ent.pointable ~= true or not hook then return "ok" end
    hook({ x = pp.x, y = pp.y, z = pp.z }, slot, ...)
    return "ok"
end

--- Register a visual node. The node must already be registered.
-- Return a fresh name map: leaf name -> slot, container/grid name -> { first, last }.
-- Empty for flat layouts or unnamed trees.
---@return table<string, integer|integer[]>
function lifecycle.register(node_name, def)
    if type(node_name) ~= "string" then
        error("node_visuals.register: nodename must be a string, got " .. type(node_name), 2)
    end
    local old = core.registered_nodes[node_name]
    if not old then
        error("node_visuals: [" .. node_name .. "] node is not registered; call "
            .. "node_visuals.register after core.register_node (and depend on the owning mod)", 2)
    end
    if registry[node_name] then
        error("node_visuals: [" .. node_name .. "] already registered", 2)
    end

    local reg = normalize_def(node_name, def)
    reg.paramtype2 = old.paramtype2
    registry[node_name] = reg

    local old_construct = old.on_construct
    local old_after_place = old.after_place_node
    local old_destruct = old.on_destruct
    local old_rotate = old.on_rotate

    local overrides = {
        on_construct = function(pos)
            if old_construct then old_construct(pos) end
            lifecycle.refresh(pos)
        end,

        after_place_node = function(pos, ...)
            local result
            if old_after_place then result = old_after_place(pos, ...) end
            lifecycle.refresh(pos)
            return result
        end,

        on_destruct = function(pos)
            if old_destruct then old_destruct(pos) end
            clear(pos, reg.radius)
        end,
    }

    -- `on_rotate = false` forbids rotation; leave it alone.
    if old_rotate ~= false then
        overrides.on_rotate = function(pos, node, user, mode, new_param2)
            local handled = false
            if type(old_rotate) == "function" then
                local result = old_rotate(pos, node, user, mode, new_param2)
                if result == false then return false end
                handled = result == true
            end
            if not handled then
                core.swap_node(pos, {
                    name = node.name,
                    param1 = node.param1,
                    param2 = new_param2 or node.param2,
                })
            end
            lifecycle.refresh(pos)
            return true
        end
    end

    core.override_item(node_name, overrides)

    -- Leading colon skips the modname prefix check (caller is not node_visuals).
    core.register_lbm({
        name = ":node_visuals:restore_" .. node_name,
        nodenames = { node_name },
        run_at_every_load = true,
        action = function(pos)
            lifecycle.refresh(pos)
        end,
    })

    local names = {}
    for name, v in pairs(reg.names) do
        names[name] = type(v) == "table" and { v[1], v[2] } or v
    end
    return names
end

return lifecycle
