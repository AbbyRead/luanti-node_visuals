-- Run from the mod root: luajit tests/entity_test.lua
-- Covers entity placement, boxes, staticdata, seam dispatch and mvps guard.
local registered, killed = {}, {}
local stored, next_id = {}, 0
local scheduled = {}
local core_stub = {
    register_entity = function(name, def) registered[name] = def end,
    serialize = function(t) next_id = next_id + 1; stored[next_id] = t; return "S" .. next_id end,
    deserialize = function(s) return stored[tonumber(s:sub(2))] end,
    after = function(_, fn, ...) scheduled[#scheduled + 1] = { fn, ... } end,
}
_G.core = core_stub
local nv = {}
_G.node_visuals = nv
local modules = { basis = dofile("basis.lua") }
local entity = loadfile("entity.lua")(modules)
local def = registered[entity.NAME]

local failures, total = 0, 0
local function check(name, cond)
    total = total + 1
    if not cond then failures = failures + 1; print("FAIL: " .. name) end
end
local function near(a, b) return math.abs(a - b) < 1e-9 end

local function mock_obj()
    local o = { removed = false, props = {} }
    function o:is_valid() return not self.removed end
    function o:remove() self.removed = true end
    function o.set_armor_groups() end
    function o.set_rotation() end
    function o.set_pos() end
    function o:set_properties(p) for k, v in pairs(p) do self.props[k] = v end end
    return o
end

local b = modules.basis.get("facedir", 0, "front")
local p = entity.world_pos({ x = 10, y = 20, z = 30 }, b, { x = 0.25, y = -0.1 })
check("normal facedir 0", near(p.x, 10 + 0.25 * b.right.x + 0.51 * b.normal.x)
    and near(p.y, 20 - 0.1 + 0.51 * b.normal.y)
    and near(p.z, 30 + 0.25 * b.right.z + 0.51 * b.normal.z))
check("no _is_registered stub", rawget(nv, "_is_registered") == nil)

-- Boxes: flat plane, extent along cell axes, for every paramtype2/face.
local function span(box, i) return box[i + 3] - box[i] end
local cases = {
    { "facedir", 24 }, { "colorfacedir", 255 }, { "4dir", 4 }, { "color4dir", 255 },
    { "wallmounted", 6 }, { "colorwallmounted", 255 }, { "none", 1 },
}
local faces = { "front", "back", "left", "right", "top", "bottom" }
local W, H = 0.4, 0.2
local box_ok, flat_ok, sel_ok = true, true, true
for _, c in ipairs(cases) do
    for pm = 0, c[2] - 1 do
        for _, face in ipairs(faces) do
            local bb = modules.basis.get(c[1], pm, face)
            local props = entity.finish_props({}, { pointable = true }, bb, { w = W, h = H })
            local s = props.selectionbox
            for i, axis in ipairs({ "x", "y", "z" }) do
                local want = math.abs(bb.right[axis]) * W + math.abs(bb.up[axis]) * H
                if not near(span(s, i), want) then box_ok = false end
                if math.abs(bb.normal[axis]) == 1 and not near(span(s, i), 0) then flat_ok = false end
                if not near(s[i], -s[i + 3]) then box_ok = false end
                if not near(props.collisionbox[i], s[i]) or not near(props.collisionbox[i + 3], s[i + 3]) then
                    box_ok = false
                end
            end
            if s.rotate ~= false or props.collisionbox.rotate ~= nil then sel_ok = false end
        end
    end
end
check("box extents match cell for all orientations", box_ok)
check("box flat on normal axis", flat_ok)
check("selectionbox rotate=false", sel_ok)

local off = entity.finish_props({}, { pointable = false }, b, { w = W, h = H })
check("non-pointable click-through", off.pointable == false
    and off.selectionbox[4] == 0 and off.collisionbox[6] == 0 and off.infotext == "")
local on = entity.finish_props({}, { pointable = true, infotext = "Hi" }, b, { w = W, h = H })
check("infotext in props", on.pointable == true and on.infotext == "Hi")
check("nil norm is click-through", entity.finish_props({}, nil, b, { w = 1, h = 1 }).pointable == false)

-- Spawn records transient and persisted fields.
local spawned = mock_obj()
spawned.ent = {}
function spawned:get_luaentity() return self.ent end
core_stub.add_entity = function() return spawned end
entity.spawn({ x = 1, y = 2, z = 3 }, 2, "sig", b, { x = 0, y = 0 }, on)
check("spawn fields", spawned.ent.pointable == true and spawned.ent.infotext == "Hi"
    and spawned.ent.applied == true and spawned.ent.slot == 2)

-- Staticdata round trip; infotext applied in place on activate.
local src = { pointable = true, infotext = "Hi", parent_pos = { x = 1, y = 2, z = 3 },
    slot = 2, sig = "sig", object = mock_obj() }
local data = def.get_staticdata(src)
local dst = { object = mock_obj(), applied = true }
def.on_activate(dst, data)
check("round trip", dst.pointable == true and dst.infotext == "Hi" and dst.slot == 2
    and dst.sig == "sig" and dst.parent_pos.z == 3)
check("staticdata carries v = 1", stored[tonumber(data:sub(2))].v == 1)
check("applied reset on activate", dst.applied == nil)
check("infotext applied on activate", dst.object.props.infotext == "Hi")
local empty = { object = mock_obj() }
def.on_activate(empty, "")
check("empty staticdata defaults", empty.pointable == false and empty.infotext == ""
    and empty.object.props.infotext == "")
-- Pre-v1 data (no v) still loads.
local legacy = { object = mock_obj() }
def.on_activate(legacy, core_stub.serialize({ parent_pos = { x = 1, y = 2, z = 3 }, slot = 4, sig = "s" }))
check("missing v tolerated", legacy.slot == 4 and legacy.sig == "s")
local plain = { pointable = false, infotext = "", parent_pos = { x = 0, y = 0, z = 0 }, slot = 1 }
local pd = stored[tonumber(def.get_staticdata(plain):sub(2))]
check("absent fields when default", pd.pointable == nil and pd.infotext == nil)

-- Hooks through the stub seam; no seam must not error.
local calls = {}
modules.lifecycle = { dispatch = function(ent, ev, ...)
    calls[#calls + 1] = { ent, ev, ... }
    return "ok"
end }
local ent = { object = mock_obj() }
check("punch returns true", def.on_punch(ent, "pl", 0.5, "caps", "dir") == true)
check("punch dispatched", calls[1][1] == ent and calls[1][2] == "on_punch"
    and calls[1][3] == "pl" and calls[1][4] == 0.5 and calls[1][5] == "caps" and calls[1][6] == "dir")
def.on_rightclick(ent, "clk")
check("rightclick dispatched", calls[2][2] == "on_rightclick" and calls[2][3] == "clk")
modules.lifecycle = nil
check("punch without seam", def.on_punch(ent, "pl") == true)
def.on_rightclick(ent, "clk")

-- Orphan check via seam: stale removal belongs to dispatch, unknown retries.
local seen = { result = "unknown" }
modules.lifecycle = { dispatch = function(e, ev)
    seen[#seen + 1] = ev
    if seen.stale then e.object:remove(); return "stale" end
    return seen.result
end }
local function run_scheduled()
    local job = table.remove(scheduled)
    job[1](unpack(job, 2))
end
scheduled = {}
def.on_activate({ object = mock_obj() }, "")
run_scheduled()
check("check uses seam", seen[1] == "check")
check("unknown retries", #scheduled == 1)
seen.stale = true
local o2 = { object = mock_obj() }
scheduled = {}
def.on_activate(o2, "")
run_scheduled()
check("stale removes self", o2.object.removed == true)
check("stale makes no hook calls", seen[#seen] == "check")

-- mvps guard: present, absent, and present without the function.
local function reload()
    loadfile("entity.lua")(modules)
end
_G.mesecon = { register_mvps_kill = function(n) killed[#killed + 1] = n end }
reload()
check("mvps registered when present", killed[1] == entity.NAME and #killed == 1)
_G.mesecon = {}
reload()
check("mvps skipped without function", #killed == 1)
_G.mesecon = nil
reload()
check("mvps skipped without mesecon", #killed == 1)

print(string.format("%d/%d passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
