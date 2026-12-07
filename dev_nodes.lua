-- Demo nodes for in-game checks. Loaded only with node_visuals_dev_nodes = true.
-- Right-click a node to cycle its content and exercise refresh().
local POOL = {
    "node_visuals:dev_red",
    "node_visuals:dev_green",
    "node_visuals:dev_blue",
    "node_visuals:dev_box", -- nodebox without inventory image: 3D node visual
}
local IMAGES = {
    "logo.png",
    "logo.png^[colorize:#f00:160",
    "logo.png^[colorize:#f00:160^[invert:rgb",
}

local function fill(color)
    return "[fill:16x16:" .. color
end

-- Item sources (plain cubes and one nodebox).
for _, d in ipairs({
    { "red", "#c33" }, { "green", "#3a3" }, { "blue", "#35c" },
}) do
    core.register_node("node_visuals:dev_" .. d[1], {
        description = "node_visuals demo item (" .. d[1] .. ")",
        tiles = { fill(d[2]) },
        groups = { dig_immediate = 3 },
    })
end

core.register_node("node_visuals:dev_box", {
    description = "node_visuals demo item (nodebox)",
    drawtype = "nodebox",
    paramtype = "light",
    node_box = { type = "fixed", fixed = { -0.3, -0.5, -0.3, 0.3, 0.1, 0.3 } },
    tiles = { fill("#ec2") },
    groups = { dig_immediate = 3 },
})

local function idx(pos)
    return core.get_meta(pos):get_int("dev_idx")
end

-- Pool entry `offset` steps after the node's current index.
local function pick(pos, offset)
    return POOL[(idx(pos) + offset) % #POOL + 1]
end

-- Register a demo node showing `items(pos)`; `extra` overrides the node def.
local function demo(name, desc, vis, items, extra)
    local def = {
        description = "node_visuals demo: " .. desc,
        tiles = { fill("#555") },
        paramtype2 = "facedir",
        groups = { dig_immediate = 2 },
        on_rightclick = function(pos)
            core.get_meta(pos):set_int("dev_idx", idx(pos) + 1)
            node_visuals.refresh(pos)
        end,
    }
    for k, v in pairs(extra or {}) do def[k] = v end
    core.register_node("node_visuals:" .. name, def)
    vis.items = items
    node_visuals.register("node_visuals:" .. name, vis)
end

demo("dev_single", "single item", {}, function(pos)
    return { pick(pos, 0) }
end)

demo("dev_row3", "row of 3", { layout = { pad = 0.05, gap = 0.05 } }, function(pos)
    return { pick(pos, 0), pick(pos, 1), pick(pos, 2) }
end)

demo("dev_column", "column, weights 1/2",
    { layout = { dir = "column", gap = 0.05 } },
    function(pos)
        return {
            { item = pick(pos, 0), weight = 1 },
            { item = pick(pos, 1), weight = 2 },
        }
    end)

demo("dev_image", "raw image", {}, function(pos)
    return { { image = IMAGES[idx(pos) % #IMAGES + 1] } }
end)

demo("dev_empty", "row with empty middle cell", { layout = { gap = 0.05 } }, function(pos)
    return { pick(pos, 0), "", pick(pos, 1) }
end)

demo("dev_top", "top face", { face = "top", layout = { gap = 0.05 } }, function(pos)
    return { pick(pos, 0), pick(pos, 1) }
end)

demo("dev_wall", "wallmounted", {}, function(pos)
    return { pick(pos, 0) }
end, { paramtype2 = "wallmounted" })

-- Grid: 2x2, row-major from the top-left.
demo("dev_grid", "2x2 grid", { layout = { dir = "grid", cols = 2, gap = 0.05 } },
    function(pos)
        return { pick(pos, 0), pick(pos, 1), pick(pos, 2), pick(pos, 3) }
    end)

-- Tree layout: 3x3 grid (slots 1-9), arrow (slot 10), output (slot 11).
-- Fixed shape: entries beyond 11 would error; missing ones are empty cells.
local ARROW = "[combine:16x16:1,7=[fill\\:10x2\\:#ccc:11,4=[fill\\:1x8\\:#ccc"
    .. ":12,5=[fill\\:1x6\\:#ccc:13,6=[fill\\:1x4\\:#ccc:14,7=[fill\\:1x2\\:#ccc"

-- Keep the 3x3 grid square with fixed size { x = 0.54, y = 0.54 }.
demo("dev_craft", "crafting table face (tree layout)", {
    layout = {
        area = { x = 0.9, y = 0.9 }, dir = "row", gap = 0.04,
        children = {
            { size = { x = 0.54, y = 0.54 }, dir = "grid", cols = 3, count = 9, gap = 0.02 },
            { weight = 1 },
            { weight = 1.2 },
        },
    },
}, function(pos)
    local list = {}
    for i = 1, 9 do list[i] = pick(pos, i) end
    list[10] = { image = ARROW }
    list[11] = pick(pos, 9)
    return list
end)

-- Interactive: punch adds, rightclick removes, infotext shows the count.
local function count_key(slot) return "dev_count_" .. slot end

local function count(pos, slot)
    return core.get_meta(pos):get_int(count_key(slot))
end

local function bump(pos, slot, delta)
    local meta = core.get_meta(pos)
    local n = math.max(0, meta:get_int(count_key(slot)) + delta)
    meta:set_int(count_key(slot), n)
    node_visuals.refresh(pos)
end

demo("dev_interactive", "pointable cells (punch +1, rightclick -1)", {
    layout = { gap = 0.05 },
    on_punch = function(pos, slot, puncher)
        if not core.is_protected(pos, puncher:get_player_name()) then
            bump(pos, slot, 1)
        end
    end,
    on_rightclick = function(pos, slot, clicker)
        if not core.is_protected(pos, clicker:get_player_name()) then
            bump(pos, slot, -1)
        end
    end,
}, function(pos)
    return {
        { item = "node_visuals:dev_red", pointable = true,
            infotext = "Slot 1: " .. count(pos, 1) },
        { item = "node_visuals:dev_blue", pointable = true,
            infotext = "Slot 2: " .. count(pos, 2) },
        { pointable = true, infotext = "Slot 3 (blank): " .. count(pos, 3) },
    }
end, { on_rightclick = false })
