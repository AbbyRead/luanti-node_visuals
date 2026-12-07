-- Item entries -> normalized form -> entity properties.
-- normalize() is pure; properties() needs the engine (item definitions).
local content = {}

local FLAT_Z = 0.0001

-- Drawtypes with no meaningful cube faces: use a single flat tile.
local flat_sprite_drawtypes = {
    torchlike = true,
    signlike = true,
    plantlike = true,
    plantlike_rooted = true,
    firelike = true,
    raillike = true,
}

-- Cubic drawtypes that show the same texture on every face.
local all_same_face_drawtypes = {
    allfaces = true,
    allfaces_optional = true,
    glasslike = true,
    liquid = true,
    flowingliquid = true,
}

local function fail(node_name, msg)
    local prefix = "node_visuals: "
    if node_name then
        prefix = prefix .. "[" .. node_name .. "] "
    end
    error(prefix .. msg, 0)
end

-- Entry keys that select the content kind (exactly one allowed).
local kind_keys = { "item", "image", "text" }

local allowed_keys = {
    item = true, image = true, text = true,
    weight = true, size = true, scale = true, pointable = true, infotext = true,
    param2 = true, fit = true, aspect = true,
}

local fits = { contain = true, stretch = true }

local function check_size(node_name, size)
    if type(size) ~= "table" or type(size.x) ~= "number" or type(size.y) ~= "number"
        or size.x <= 0 or size.y <= 0 then
        fail(node_name, "'size' must be a table {x=, y=} of positive numbers")
    end
    return { x = size.x, y = size.y }
end

--- Normalize one entry from `items(pos)`.
-- Return { kind = "item"|"image"|"blank", value, weight, size, scale,
-- fit, aspect, pointable, infotext } or nil for an empty cell. `pointable` is
-- always a boolean, `scale` a number (default 1), `fit` "contain" or "stretch"
-- (default "contain") and `aspect` a number or nil.
-- `node_name` is only used to make error messages useful.
function content.normalize(entry, node_name)
    if entry == nil or entry == false or entry == "" then
        return nil
    end

    local t = type(entry)
    if t == "string" then
        return { kind = "item", value = entry, weight = 1, scale = 1, fit = "contain", pointable = false }
    end
    if t ~= "table" then
        fail(node_name, "invalid entry of type " .. t .. " (expected string, table, \"\" or false)")
    end

    for key in pairs(entry) do
        if not allowed_keys[key] then
            fail(node_name, "unknown entry key '" .. tostring(key)
                .. "' (allowed: item, image, text, weight, size, scale, pointable, infotext, param2, fit, aspect)")
        end
    end

    if entry.pointable ~= nil and type(entry.pointable) ~= "boolean" then
        fail(node_name, "'pointable' must be a boolean")
    end
    if entry.infotext ~= nil and type(entry.infotext) ~= "string" then
        fail(node_name, "'infotext' must be a string")
    end
    local pointable = entry.pointable == true
    local param2 = entry.param2
    if param2 ~= nil then
        if type(param2) ~= "number" or param2 % 1 ~= 0 or param2 < 0 or param2 > 255 then
            fail(node_name, "'param2' must be an integer 0..255")
        end
        if entry.item == nil then
            fail(node_name, "'param2' is only valid on 'item' entries")
        end
    end
    if entry.infotext ~= nil and not pointable then
        fail(node_name, "'infotext' requires 'pointable = true'")
    end

    local kind
    for _, key in ipairs(kind_keys) do
        if entry[key] ~= nil then
            if kind then
                fail(node_name, "entry has both '" .. kind .. "' and '" .. key .. "'")
            end
            kind = key
        end
    end
    if not kind and not pointable then
        fail(node_name, "entry table needs one of 'item', 'image' or 'text' (or pointable = true)")
    end
    if kind == "text" then
        fail(node_name, "text entries are not implemented yet")
    end

    local value = ""
    if kind then
        value = entry[kind]
        if type(value) ~= "string" then
            fail(node_name, "'" .. kind .. "' must be a string, got " .. type(value))
        end
    end
    if value == "" then
        if not pointable then
            return nil
        end
        kind = "blank"
    end

    local weight = entry.weight
    if weight == nil then
        weight = 1
    elseif type(weight) ~= "number" or weight <= 0 then
        fail(node_name, "'weight' must be a positive number")
    end

    local size
    if entry.size ~= nil then
        size = check_size(node_name, entry.size)
    end

    local scale = entry.scale
    if scale == nil then
        scale = 1
    elseif type(scale) ~= "number" or scale ~= scale or scale <= 0 or scale > 1 then
        fail(node_name, "'scale' must be a number with 0 < scale <= 1")
    end

    local fit = entry.fit
    if fit == nil then
        fit = "contain"
    elseif not fits[fit] then
        fail(node_name, "'fit' must be \"contain\" or \"stretch\"")
    end

    local aspect = entry.aspect
    if aspect ~= nil then
        if type(aspect) ~= "number" or aspect ~= aspect or aspect <= 0 or aspect == math.huge then
            fail(node_name, "'aspect' must be a positive finite number")
        end
        if fit == "stretch" then
            fail(node_name, "'aspect' has no effect with fit = \"stretch\"")
        end
    end

    return {
        kind = kind, value = value, weight = weight, size = size, scale = scale,
        fit = fit, aspect = aspect, pointable = pointable, infotext = entry.infotext, param2 = param2,
    }
end

-- Color bits of param2, as the multiple of `step` that starts them.
local color_step = {
    color = 1, colorfacedir = 32, color4dir = 4,
    colorwallmounted = 8, colordegrotate = 32,
}

--- Keep only the palette bits of `value` for a paramtype2 (0 if not a color type).
-- Pure; `value` is an itemstack `palette_index` or a `place_param2`.
function content.color_bits(paramtype2, value)
    local step = color_step[paramtype2]
    if not step then return 0 end
    value = math.floor(tonumber(value) or 0)
    if value < 0 or value > 255 then return 0 end
    return value - value % step
end

--- param2 for a node visual. An explicit entry param2 wins; otherwise use the
-- itemstack palette index, then the node's `place_param2` (e.g. 240 = white in
-- the unifieddyes extended palette). Pure.
function content.visual_param2(def, explicit, palette_index)
    if explicit then return explicit end
    local pt2 = def and def.paramtype2
    if not color_step[pt2] then return 0 end
    if palette_index ~= nil then return content.color_bits(pt2, palette_index) end
    return content.color_bits(pt2, def.place_param2)
end

---@param tile string|table|nil
---@param fallback string?
---@return string?
local function resolve_tile(tile, fallback)
    if not tile then return fallback end
    if type(tile) == "string" then return tile end
    if type(tile) == "table" then
        local img = tile.name or tile.image or fallback
        if img and tile.color then
            local colorstr = core.colorspec_to_colorstring(tile.color)
            if colorstr then return img .. "^[multiply:" .. colorstr end
        end
        return img
    end
    return fallback
end

local function tile_image(tile, fallback)
    return resolve_tile(tile, fallback) or fallback
end

local function cube(face)
    return core.inventorycube(face, face, face)
end

-- 2D inventory preview texture for an item/node name.
local function inventory_image(item_name)
    local fallback = "blank.png"
    local def = core.registered_items[item_name]
    if not def then return fallback end

    -- Item images may be animated definitions (`{name = ..., animation = ...}`).
    local img = resolve_tile(def.inventory_image)
    if img and #img > 0 then return img end
    img = resolve_tile(def.wield_image)
    if img and #img > 0 then return img end

    local tiles = def.tiles
    if not tiles or #tiles == 0 then return fallback end

    local drawtype = def.drawtype
    if flat_sprite_drawtypes[drawtype] then return tile_image(tiles[1], fallback) end
    if all_same_face_drawtypes[drawtype] then return cube(tile_image(tiles[1], fallback)) end

    -- Overlay (tiles[2]) composited over the base (tiles[1]).
    if drawtype == "connected" then
        local base = tile_image(tiles[1], fallback)
        local overlay = resolve_tile(tiles[2])
        return cube(overlay and (base .. "^" .. overlay) or base)
    end

    -- tiles[2] is the inner fill, tiles[1] the frame drawn on top.
    if drawtype == "glasslike_framed" or drawtype == "glasslike_framed_optional" then
        local frame = tile_image(tiles[1], fallback)
        local fill = resolve_tile(tiles[2])
        return cube(fill and (fill .. "^" .. frame) or frame)
    end

    -- Full cubes and nodeboxes: isometric preview from top/left/right tiles.
    local top = tile_image(tiles[1], fallback)
    local right = tile_image(tiles[3], tile_image(tiles[2], top))
    local left = tile_image(tiles[6], right)
    return core.inventorycube(top, left, right)
end

-- Split an itemstring that may carry a count/metadata into name and palette index.
local function split_item(value)
    if not value:find(" ", 1, true) then return value, nil end
    local stack = ItemStack(value)
    local idx = stack:get_meta():get_string("palette_index")
    return stack:get_name(), idx ~= "" and tonumber(idx) or nil
end

-- True if the item needs a 3D node visual instead of a 2D sprite.
local function is_3d_node(item_name)
    local def = core.registered_items[item_name]
    if not def then return false end

    local img = resolve_tile(def.inventory_image)
    local wield = resolve_tile(def.wield_image)
    local has_2d = (img and #img > 0) or (wield and #wield > 0)

    -- Palette nodes: only a node visual can show the palette color.
    if color_step[def.paramtype2] then return not has_2d end

    if def.drawtype == "nodebox" or def.drawtype == "mesh" then return not has_2d end

    -- Animated tiles: let the engine animate the node.
    if def.tiles then
        for _, tile in ipairs(def.tiles) do
            if type(tile) == "table" and tile.animation then return not has_2d end
        end
    end

    return false
end

--- Visual size {x, y} of a normalized entry in a w x h cell, before `scale`.
-- "stretch" fills the cell. "contain" fits a square, or an `aspect` (w / h)
-- box, inside the cell.
local function fit_size(norm, w, h)
    if norm.fit == "stretch" then return w, h end
    local aspect = norm.aspect or 1
    if w / h > aspect then return h * aspect, h end
    return w, w / aspect
end

--- Build an `ObjectRef:set_properties` table for a normalized entry in a w x h cell.
-- See `fit_size`; `norm.scale` shrinks the visual only (the cell and
-- selection box are unchanged).
function content.properties(norm, w, h)
    local sx, sy = fit_size(norm, w, h)
    local scale = norm.scale or 1
    sx, sy = sx * scale, sy * scale
    if norm.kind == "blank" then
        return {
            visual = "upright_sprite",
            textures = { "blank.png" },
            visual_size = { x = sx, y = sy },
        }
    end
    local name, palette_index = norm.value, nil
    if norm.kind == "item" then
        name, palette_index = split_item(norm.value)
    end
    if norm.kind == "item" and is_3d_node(name) then
        local node = { name = name }
        local param2 = content.visual_param2(core.registered_items[name], norm.param2, palette_index)
        if param2 ~= 0 then node.param2 = param2 end
        return {
            visual = "node",
            node = node,
            visual_size = { x = sx, y = sy, z = FLAT_Z },
        }
    end

    local texture
    if norm.kind == "image" then
        texture = norm.value
    else
        texture = inventory_image(name)
    end
    return {
        visual = "upright_sprite",
        textures = { texture },
        visual_size = { x = sx, y = sy },
    }
end

return content
