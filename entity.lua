-- The single display entity, plus placement helpers.
local modules = ...
local basis = modules.basis

local entity = {}

entity.NAME = "node_visuals:display"
entity.DEFAULT_Z = 0.51

local RETRY_DELAY = 1.0
local MAX_RETRIES = 5

-- Flat box thickness along the face normal; raise if rays miss.
local BOX_THICKNESS = 0

-- Deferred orphan check. Dispatch removes stale entities itself.
---@param self node_visuals.Entity
---@param tries integer
local function check_parent(self, tries)
    local obj = self.object
    if not obj or not obj:is_valid() then return end

    local lifecycle = modules.lifecycle
    if not (lifecycle and lifecycle.dispatch) then return end

    if lifecycle.dispatch(self, "check") == "unknown" and tries < MAX_RETRIES then
        core.after(RETRY_DELAY, check_parent, self, tries + 1)
    end
end

-- Forward a hook event. Stale entities are already removed by the seam.
---@param self node_visuals.Entity
---@param event "on_punch"|"on_rightclick"
local function dispatch(self, event, ...)
    local lifecycle = modules.lifecycle
    if lifecycle and lifecycle.dispatch then
        lifecycle.dispatch(self, event, ...)
    end
end

-- Box centered on the entity, local to it: world-axis AABB of a rect.
local function rect_box(b, w, h)
    if basis.box then
        local r = basis.box(b, w, h, BOX_THICKNESS)
        return { r.minx, r.miny, r.minz, r.maxx, r.maxy, r.maxz, rotate = false }
    end
    local half = {}
    for _, axis in ipairs({ "x", "y", "z" }) do
        half[axis] = math.abs(b.right[axis]) * w / 2
            + math.abs(b.up[axis]) * h / 2
            + math.abs(b.normal[axis]) * BOX_THICKNESS / 2
    end
    return { -half.x, -half.y, -half.z, half.x, half.y, half.z, rotate = false }
end

core.register_entity(entity.NAME, {
    initial_properties = {
        physical = false,
        pointable = false,
        collide_with_objects = false,
        static_save = true,
        visual = "upright_sprite",
        textures = { "blank.png" },
        visual_size = { x = 0.5, y = 0.5 },
        collisionbox = { 0, 0, 0, 0, 0, 0 },
    },

    parent_pos = nil,
    slot = nil,
    sig = nil,
    pointable = false,
    infotext = "",
    applied = nil,

    ---@param self node_visuals.Entity
    get_staticdata = function(self)
        return core.serialize({
            v = 1,
            parent_pos = self.parent_pos,
            slot = self.slot,
            sig = self.sig,
            pointable = self.pointable or nil,
            infotext = self.infotext ~= "" and self.infotext or nil,
        })
    end,

    ---@param self node_visuals.Entity
    on_activate = function(self, staticdata)
        self.object:set_armor_groups({ immortal = 1 })

        self.pointable = false
        self.infotext = ""
        local data = staticdata and staticdata ~= "" and core.deserialize(staticdata)
        if type(data) == "table" then
            -- `data.v` is absent in pre-v1 data; fields are identical so far.
            self.parent_pos = data.parent_pos
            self.slot = data.slot
            self.sig = data.sig
            self.pointable = data.pointable == true
            self.infotext = type(data.infotext) == "string" and data.infotext or ""
        end
        self.applied = nil
        self.object:set_properties({ infotext = self.infotext })

        -- Fresh spawns get their fields right after add_entity; check later.
        core.after(RETRY_DELAY, check_parent, self, 0)
    end,

    ---@param self node_visuals.Entity
    on_punch = function(self, puncher, time_from_last_punch, tool_capabilities, dir)
        dispatch(self, "on_punch", puncher, time_from_last_punch, tool_capabilities, dir)
        return true
    end,

    ---@param self node_visuals.Entity
    on_rightclick = function(self, clicker)
        dispatch(self, "on_rightclick", clicker)
    end,
})

local mesecon = rawget(_G, "mesecon")
if type(mesecon) == "table" and type(mesecon.register_mvps_kill) == "function" then
    mesecon.register_mvps_kill(entity.NAME)
end

--- Add pointing, boxes and infotext to a props table (mutates, returns it).
-- `norm` is a normalized entry, `rect` a solved layout rect { w, h, ... }.
function entity.finish_props(props, norm, b, rect)
    if norm and norm.pointable then
        props.pointable = true
        local box = rect_box(b, rect.w, rect.h)
        props.selectionbox = box
        props.collisionbox = { box[1], box[2], box[3], box[4], box[5], box[6] }
    else
        props.pointable = false
        props.selectionbox = { 0, 0, 0, 0, 0, 0, rotate = false }
        props.collisionbox = { 0, 0, 0, 0, 0, 0 }
    end
    props.infotext = norm and norm.infotext or ""
    return props
end

--- World position of a rect center, `z` units out from the node center.
-- `rect` is a solved layout rect { x, y, ... } in face-local coordinates.
function entity.world_pos(pos, b, rect, z)
    local off = basis.to_world(b, { x = rect.x, y = rect.y, z = z or entity.DEFAULT_Z })
    return { x = pos.x + off.x, y = pos.y + off.y, z = pos.z + off.z }
end

--- Move and orient an existing entity onto a rect. Only for fresh spawns:
-- moving a live entity makes the client interpolate.
function entity.orient(obj, pos, b, rect, z)
    obj:set_pos(entity.world_pos(pos, b, rect, z))
    obj:set_rotation(b.rotation)
end

--- Spawn a display entity on a rect, fully set up.
-- `props` comes from content.properties(); `sig` is stored for later diffing.
-- Return the ObjectRef, or nil if the engine refused to add it.
function entity.spawn(pos, slot, sig, b, rect, props, z)
    local obj = core.add_entity(entity.world_pos(pos, b, rect, z), entity.NAME)
    if not obj then return nil end
    local self = obj:get_luaentity() --[[@as node_visuals.Entity?]]
    if not self then
        obj:remove()
        return nil
    end
    self.parent_pos = { x = pos.x, y = pos.y, z = pos.z }
    self.slot = slot
    self.sig = sig
    self.pointable = props.pointable == true
    self.infotext = props.infotext or ""
    self.applied = true
    obj:set_rotation(b.rotation)
    obj:set_properties(props)
    return obj
end

return entity
