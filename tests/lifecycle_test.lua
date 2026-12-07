-- Run from the mod root: luajit tests/lifecycle_test.lua
-- Covers register/refresh with a stubbed engine.
local failures, total = 0, 0
local function check(name, cond)
    total = total + 1
    if not cond then failures = failures + 1; print("FAIL: " .. name) end
end

-- Engine stubs.
local nodes, objects, lbms = {}, {}, {}
---@class test.EntityDef
---@field on_punch fun(ent: table, ...): boolean
---@field on_rightclick fun(ent: table, ...)
---@type test.EntityDef
local entity_def
local node_at = {}
local stats = { spawn = 0, remove = 0, props = 0, scans = 0 }

local function make_obj(pos)
    local obj = { pos = pos, removed = false }
    local ent = { name = "node_visuals:display", object = obj }
    function obj:get_luaentity() return not self.removed and ent or nil end
    function obj:remove() self.removed = true; stats.remove = stats.remove + 1 end
    function obj.set_rotation() end
    function obj:set_properties(p) self.props = p; stats.props = stats.props + 1 end
    obj.ent = ent
    return obj
end

_G.core = {
    registered_nodes = nodes,
    register_entity = function(_, d) entity_def = d end,
    register_lbm = function(d) lbms[#lbms + 1] = d end,
    override_item = function(name, o)
        for k, v in pairs(o) do nodes[name][k] = v end
    end,
    get_node_or_nil = function(p) return node_at[p.x .. "," .. p.y .. "," .. p.z] end,
    swap_node = function(p, n) node_at[p.x .. "," .. p.y .. "," .. p.z] = n end,
    pos_to_string = function(p) return p.x .. "," .. p.y .. "," .. p.z end,
    log = function() end,
    registered_items = {},
    get_objects_inside_radius = function(_, r)
        stats.scans = stats.scans + 1
        stats.radius = r
        local found = {}
        for _, o in ipairs(objects) do
            if not o.removed then found[#found + 1] = o end
        end
        return found
    end,
    add_entity = function(pos)
        local o = make_obj(pos)
        o.ent.name = "node_visuals:display"
        objects[#objects + 1] = o
        stats.spawn = stats.spawn + 1
        return o
    end,
}
local modules = {}
local nv = {}
_G.node_visuals = nv
for _, n in ipairs({ "basis", "layout", "content", "entity", "lifecycle" }) do
    modules[n] = assert(loadfile(n .. ".lua"))(modules)
end
local lc = modules.lifecycle

local function live()
    local n = 0
    for _, o in ipairs(objects) do if not o.removed then n = n + 1 end end
    return n
end

-- Validation.
nodes["t:shelf"] = { name = "t:shelf", paramtype2 = "facedir" }
local content_list = { { image = "a.png" }, { image = "b.png" }, "" }
local function ok_def() return { items = function() return content_list end } end
check("unregistered node errors", not pcall(lc.register, "t:nope", ok_def()))
check("missing items errors", not pcall(lc.register, "t:shelf", {}))
check("bad dir errors", not pcall(lc.register, "t:shelf", { items = ok_def().items, layout = { dir = "x" } }))
check("bad face errors", not pcall(lc.register, "t:shelf", { items = ok_def().items, face = "up" }))
check("unknown key errors", not pcall(lc.register, "t:shelf", { items = ok_def().items, foo = 1 }))
check("not registered yet", not lc.is_registered("t:shelf"))

-- Chained callbacks.
local calls = {}
local seen = {}
nodes["t:shelf"].on_construct = function(p) calls[#calls + 1] = "construct"; seen.construct = p end
nodes["t:shelf"].on_destruct = function(p) calls[#calls + 1] = "destruct"; seen.destruct = p end
nodes["t:shelf"].after_place_node = function() calls[#calls + 1] = "place"; return false end
lc.register("t:shelf", ok_def())
check("registered", lc.is_registered("t:shelf"))
check("double register errors", not pcall(lc.register, "t:shelf", ok_def()))
check("lbm registered", #lbms == 1 and lbms[1].run_at_every_load and lbms[1].nodenames[1] == "t:shelf")

-- refresh: no-op cases.
local P = { x = 1, y = 2, z = 3 }
lc.refresh(P)
check("unloaded node no-op", stats.spawn == 0)
node_at["1,2,3"] = { name = "other:node", param2 = 0 }
lc.refresh(P)
check("unregistered node no-op", stats.spawn == 0)

-- refresh: spawn.
node_at["1,2,3"] = { name = "t:shelf", param1 = 0, param2 = 0 }
lc.refresh(P)
check("spawn 2 (empty skipped)", stats.spawn == 2 and live() == 2)
check("one scan per refresh", stats.scans == 1)
objects[1].ent.parent_pos = objects[1].ent.parent_pos
check("fields set via spawn", objects[1].ent.slot == 1 and objects[2].ent.slot == 2)

-- idempotent.
lc.refresh(P)
check("idempotent", stats.spawn == 2 and stats.remove == 0 and stats.props == 2)

-- value change: in place.
content_list = { { image = "c.png" }, { image = "b.png" }, "" }
lc.refresh(P)
check("value change in place", stats.spawn == 2 and stats.props == 3 and stats.remove == 0)

-- cell change (count/weights) -> respawn.
content_list = { { image = "c.png" }, { image = "b.png" } }
lc.refresh(P)
check("cell change respawns", live() == 2 and stats.remove == 2 and stats.spawn == 4)

-- shrink -> surplus removed.
content_list = { { image = "c.png" } }
lc.refresh(P)
check("surplus removed", live() == 1)

-- empty entry removes slot entity.
content_list = { "" }
lc.refresh(P)
check("empty removes", live() == 0)

-- duplicates removed.
content_list = { { image = "c.png" } }
lc.refresh(P)
local first = objects[#objects]
local dup = make_obj({ x = 1, y = 2, z = 3 })
dup.ent.parent_pos, dup.ent.slot, dup.ent.sig = { x = 1, y = 2, z = 3 }, 1, "junk"
objects[#objects + 1] = dup
lc.refresh(P)
check("duplicate removed", live() == 1 and dup.removed and not first.removed)

-- other node's entity untouched.
local other = make_obj({ x = 9, y = 9, z = 9 })
other.ent.parent_pos, other.ent.slot = { x = 9, y = 9, z = 9 }, 1
objects[#objects + 1] = other
lc.refresh(P)
check("foreign entity untouched", not other.removed)

-- max truncation.
nodes["t:small"] = { name = "t:small", paramtype2 = "none" }
lc.register("t:small", { max = 2, items = function() return { "", "", "", "" } end })
node_at["5,5,5"] = { name = "t:small", param2 = 0 }
lc.refresh({ x = 5, y = 5, z = 5 })
check("max truncation no error", true)

-- callbacks.
local n = nodes["t:shelf"]
n.on_construct(P)
check("on_construct chained", calls[1] == "construct")
check("after_place passthrough", n.after_place_node(P) == false and calls[2] == "place")
n.on_destruct(P)
check("on_destruct chained + cleared", calls[3] == "destruct" and live() == 1 --[[other]])
check("old on_construct/on_destruct receive pos", seen.construct == P and seen.destruct == P)

-- on_rotate: nothing old -> swap + refresh.
content_list = { { image = "c.png" } }
n.on_construct(P)
local before = objects[#objects]
local r = n.on_rotate(P, node_at["1,2,3"], nil, 1, 5)
check("rotate returns true", r == true)
check("rotate swapped param2", node_at["1,2,3"].param2 == 5)
check("rotate respawned", before.removed and live() == 2)

-- on_rotate: old returns false -> denied, no swap.
nodes["t:locked"] = {
    name = "t:locked",
    paramtype2 = "facedir",
    on_rotate = function(_, _, _, _, _) return false end,
}
lc.register("t:locked", ok_def())
node_at["7,7,7"] = { name = "t:locked", param2 = 0 }
check("old on_rotate false denies",
    nodes["t:locked"].on_rotate({ x = 7, y = 7, z = 7 }, node_at["7,7,7"], nil, 1, 3) == false
    and node_at["7,7,7"].param2 == 0)

-- on_rotate = false stays false.
nodes["t:norot"] = { name = "t:norot", paramtype2 = "facedir", on_rotate = false }
lc.register("t:norot", ok_def())
check("on_rotate=false kept", nodes["t:norot"].on_rotate == false)

-- radius grows with layout size.
nodes["t:big"] = { name = "t:big", paramtype2 = "none" }
lc.register("t:big", { items = ok_def().items, layout = { size = { x = 3, y = 3 } } })
check("is_registered", lc.is_registered("t:big") and not lc.is_registered("x"))
check("no _is_registered global", rawget(nv, "_is_registered") == nil)

-- Helpers for the dispatch tests.
local function reg_node(name, p2, def)
    nodes[name] = { name = name, paramtype2 = p2 or "none" }
    lc.register(name, def)
end
local function put(name, x, y, z)
    node_at[x .. "," .. y .. "," .. z] = { name = name, param1 = 0, param2 = 0 }
    return { x = x, y = y, z = z }
end
local function err_has(def, text)
    nodes["t:v"] = nodes["t:v"] or { name = "t:v", paramtype2 = "none" }
    local ok, e = pcall(lc.register, "t:v", def)
    return not ok and tostring(e):find(text, 1, true) ~= nil
end
local function items_def(extra)
    local d = { items = function() return {} end }
    for k, v in pairs(extra or {}) do d[k] = v end
    return d
end

-- Validation of the new keys.
check("depth 0 errors", err_has(items_def({ depth = 0 }), "depth must be a number > 0 and <= 1, got 0"))
check("depth >1 errors", err_has(items_def({ depth = 1.5 }), "depth must be a number > 0 and <= 1, got 1.5"))
check("depth string errors", err_has(items_def({ depth = "x" }), "depth must be a number"))
check("depth nan errors", err_has(items_def({ depth = 0 / 0 }), "depth must be a number"))
check("depth inf errors", err_has(items_def({ depth = math.huge }), "depth must be a number"))
check("on_punch type", err_has(items_def({ on_punch = "f" }), "def.on_punch must be a function"))
check("on_rightclick type", err_has(items_def({ on_rightclick = 1 }), "def.on_rightclick must be a function"))
check("error names node", err_has(items_def({ depth = 0 }), "[t:v] "))
check("grid needs cols", err_has(items_def({ layout = { dir = "grid" } }),
    "layout.cols must be an integer >= 1 for dir 'grid'"))
check("grid cols fractional", err_has(items_def({ layout = { dir = "grid", cols = 1.5 } }),
    "layout.cols must be an integer >= 1"))
check("grid cols zero", err_has(items_def({ layout = { dir = "grid", cols = 0 } }), "layout.cols must be"))
check("cols with row", err_has(items_def({ layout = { dir = "row", cols = 2 } }),
    "layout.cols is only valid with dir 'grid'"))
check("cols default dir", err_has(items_def({ layout = { cols = 2 } }), "layout.cols is only valid"))
check("bad dir lists three", err_has(items_def({ layout = { dir = "x" } }), "'row', 'column' or 'grid'"))
check("unknown def key still errors", err_has(items_def({ bogus = 1 }), "unknown def key 'bogus'"))
check("unknown layout key still errors", err_has(items_def({ layout = { bogus = 1 } }), "unknown layout key 'bogus'"))
check("failed validation leaves node unregistered", not lc.is_registered("t:v"))

-- Radius from layout and depth (default and custom).
reg_node("t:r1", "none", { items = ok_def().items, layout = { size = { x = 0.6, y = 0.8 } } })
put("t:r1", 20, 0, 0)
lc.refresh({ x = 20, y = 0, z = 0 })
local want = math.sqrt(0.3 ^ 2 + 0.4 ^ 2 + 0.51 ^ 2) + 0.25
check("radius default depth", math.abs(stats.radius - want) < 1e-9)
reg_node("t:r2", "none", { items = ok_def().items, depth = 0.3, layout = { size = { x = 0.6, y = 0.8 } } })
put("t:r2", 21, 0, 0)
lc.refresh({ x = 21, y = 0, z = 0 })
want = math.sqrt(0.3 ^ 2 + 0.4 ^ 2 + 0.3 ^ 2) + 0.25
check("radius custom depth", math.abs(stats.radius - want) < 1e-9)

-- Depth: entity position and respawn-on-change (sig carries depth).
local dlist = { { image = "a.png" } }
reg_node("t:d1", "none", { items = function() return dlist end, depth = 0.3, layout = { size = { x = 1, y = 1 } } })
local DP = put("t:d1", 30, 0, 0)
local s0 = stats.spawn
lc.refresh(DP)
local dobj = objects[#objects]
check("depth used for position", stats.spawn == s0 + 1
    and math.abs(math.abs(dobj.pos.z - DP.z) + math.abs(dobj.pos.x - DP.x) + math.abs(dobj.pos.y - DP.y) - 0.3) < 1e-9)
check("depth in sig", dobj.ent.sig:find("|3000#", 1, true) ~= nil)
local stale_sig = dobj.ent.sig:gsub("|3000#", "|5100#")
dobj.ent.sig = stale_sig
lc.refresh(DP)
check("depth change respawns", dobj.removed and stats.spawn == s0 + 2)

-- Pointable: props, sig flag, toggle respawns.
local plist = { { image = "a.png", pointable = true, infotext = "A" } }
local hits = {}
reg_node("t:p", "none", {
    items = function() return plist end,
    on_punch = function(pos, slot, ...) hits[#hits + 1] = { "punch", pos, slot, ... } end,
    on_rightclick = function(pos, slot, ...) hits[#hits + 1] = { "click", pos, slot, ... } end,
})
local PP = put("t:p", 40, 0, 0)
s0 = stats.spawn
lc.refresh(PP)
local pobj = objects[#objects]
check("pointable entity spawned", stats.spawn == s0 + 1 and pobj.ent.pointable == true
    and pobj.props.pointable == true and pobj.props.infotext == "A" and pobj.ent.infotext == "A")
check("pointable in sig", pobj.ent.sig:find("|1|5100#", 1, true) ~= nil)

-- Infotext: in place, not in sig.
local sig0, r0, p0, sp0 = pobj.ent.sig, stats.remove, stats.props, stats.spawn
plist = { { image = "a.png", pointable = true, infotext = "B" } }
lc.refresh(PP)
local keys = 0
for _ in pairs(pobj.props) do keys = keys + 1 end
check("infotext updated in place", stats.spawn == sp0 and stats.remove == r0 and stats.props == p0 + 1
    and pobj.props.infotext == "B" and keys == 1 and pobj.ent.infotext == "B")
check("infotext not in sig", pobj.ent.sig == sig0)
lc.refresh(PP)
check("same infotext: no calls", stats.props == p0 + 1 and stats.spawn == sp0)
plist = { { image = "a.png", pointable = true } }
lc.refresh(PP)
check("infotext removal clears in place", pobj.props.infotext == "" and pobj.ent.infotext == ""
    and stats.spawn == sp0 and stats.props == p0 + 2)

-- Value change plus infotext: full props in place.
plist = { { image = "z.png", pointable = true, infotext = "C" } }
lc.refresh(PP)
check("value change in place applies full props", stats.spawn == sp0 and not pobj.removed
    and pobj.props.infotext == "C" and pobj.props.textures ~= nil)

-- Reloaded entity (applied nil, sig matches): props re-applied once.
pobj.ent.applied = nil
p0 = stats.props
lc.refresh(PP)
check("reload re-applies props", stats.props == p0 + 1 and pobj.ent.applied == true
    and pobj.props.selectionbox ~= nil and stats.spawn == sp0)
lc.refresh(PP)
check("reload re-apply only once", stats.props == p0 + 1)

-- Toggling pointable respawns.
plist = { { image = "z.png", infotext = nil } }
lc.refresh(PP)
check("pointable toggle respawns", pobj.removed and stats.spawn == sp0 + 1)
local nobj = objects[#objects]
check("non-pointable flag in sig", nobj.ent.sig:find("|0|5100#", 1, true) ~= nil)
check("non-pointable props", nobj.props.pointable == false and nobj.ent.pointable == false)

-- Content-less pointable entry.
plist = { { pointable = true, infotext = "Empty" }, "" }
lc.refresh(PP)
check("blank pointable spawns entity", live() >= 1 and objects[#objects].ent.slot == 1
    and objects[#objects].props.pointable == true)

-- Hook dispatch: slot index counts empty cells; pos is a copy.
plist = { "", { image = "a.png", pointable = true, infotext = "x" } }
lc.refresh(PP)
local hobj
for _, o in ipairs(objects) do
    if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == 40 and o.ent.slot == 2 then hobj = o end
end
check("pointable on slot 2", hobj ~= nil and hobj.ent.pointable == true)
local ret = entity_def.on_punch(hobj.ent, "pl", 0.5, { c = 1 }, { x = 1, y = 0, z = 0 })
check("punch returns true", ret == true)
check("punch dispatched", #hits == 1 and hits[1][1] == "punch" and hits[1][3] == 2
    and hits[1][4] == "pl" and hits[1][5] == 0.5 and hits[1][6].c == 1 and hits[1][7].x == 1)
check("hook pos is a copy", hits[1][2] ~= hobj.ent.parent_pos and hits[1][2].x == 40)
entity_def.on_rightclick(hobj.ent, "clk")
check("rightclick dispatched", #hits == 2 and hits[2][1] == "click" and hits[2][3] == 2 and hits[2][4] == "clk")
check("dispatch ok result", lc.dispatch(hobj.ent, "on_rightclick", "clk") == "ok" and #hits == 3)

-- No dispatch for non-pointable entries or missing hooks.
plist = { "", { image = "a.png" } }
lc.refresh(PP)
local npobj
for _, o in ipairs(objects) do
    if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == 40 and o.ent.slot == 2 then npobj = o end
end
local nh = #hits
check("non-pointable no dispatch", lc.dispatch(npobj.ent, "on_punch", "p") == "ok"
    and lc.dispatch(npobj.ent, "on_rightclick", "c") == "ok" and #hits == nh)
reg_node("t:nohook", "none", { items = function() return { { image = "a.png", pointable = true } } end })
local NH = put("t:nohook", 41, 0, 0)
lc.refresh(NH)
local nhobj = objects[#objects]
check("missing hook: ok, no error", lc.dispatch(nhobj.ent, "on_punch", "p") == "ok")
check("check event never calls hooks", lc.dispatch(hobj.ent, "check") == "ok" and #hits == nh)

-- Stale / unknown classification.
local function bare(pos, slot)
    local o = make_obj(pos)
    o.ent.parent_pos, o.ent.slot = pos, slot
    return o
end
local so = bare({ x = 40, y = 0, z = 0 }, 1)
check("live check ok", lc.dispatch(so.ent, "check") == "ok" and not so.removed)
so = bare({ x = 40, y = 0, z = 0 }, 99)
check("slot beyond max stale", lc.dispatch(so.ent, "check") == "stale" and so.removed)
so = bare({ x = 40, y = 0, z = 0 }, 8)
check("slot == max stays ok", lc.dispatch(so.ent, "check") == "ok" and not so.removed)
so = bare({ x = 77, y = 0, z = 0 }, 1)
check("unloaded node unknown, kept", lc.dispatch(so.ent, "check") == "unknown" and not so.removed)
node_at["77,0,0"] = { name = "ignore" }
check("ignore node unknown, kept", lc.dispatch(so.ent, "check") == "unknown" and not so.removed)
node_at["77,0,0"] = { name = "air" }
check("unregistered node stale", lc.dispatch(so.ent, "check") == "stale" and so.removed)
so = bare(nil, 1)
check("no parent_pos stale", lc.dispatch(so.ent, "check") == "stale" and so.removed)
so = bare({ x = 40, y = 0, z = 0 }, nil)
check("no slot stale", lc.dispatch(so.ent, "check") == "stale" and so.removed)
so = bare({ x = 40, y = 0, z = 0 }, 1.5)
check("fractional slot stale", lc.dispatch(so.ent, "on_punch", "p") == "stale" and so.removed)
local nh2 = #hits
so = bare({ x = 77, y = 0, z = 0 }, 1)
so.ent.pointable = true
check("stale never calls hook", lc.dispatch(so.ent, "on_punch", "p") == "stale" and #hits == nh2)

-- Hook may refresh and remove the firing entity (seam does not touch it after).
local self_removed = false
reg_node("t:selfref", "none", {
    items = function() return { { image = "a.png", pointable = true } } end,
    on_punch = function() node_at["60,0,0"] = { name = "air" }; self_removed = true end,
})
local SR = put("t:selfref", 60, 0, 0)
lc.refresh(SR)
local srobj = objects[#objects]
check("hook can invalidate node", entity_def.on_punch(srobj.ent, "p") == true and self_removed)

-- Grid layout end to end.
reg_node("t:grid", "none", {
    items = function()
        return { { image = "a.png" }, { image = "b.png" }, { image = "c.png" }, { image = "d.png" } }
    end,
    layout = { dir = "grid", cols = 2, size = { x = 0.8874, y = 0.8874 }, gap = 0.0126 },
})
local GP = put("t:grid", 50, 0, 0)
s0 = stats.spawn
lc.refresh(GP)
check("grid spawns 4", stats.spawn == s0 + 4)

-- Moved nodes: no register-level support (spec feature 8); refresh covers it.
check("no on_movenode override", nodes["t:shelf"].on_movenode == nil)

-- Scale: in sig, change respawns, visual_size shrinks.
local sclist = { { image = "a.png", scale = 0.5 } }
reg_node("t:sc1", "none", { items = function() return sclist end, layout = { size = { x = 1, y = 1 } } })
local SP = put("t:sc1", 40, 0, 0)
lc.refresh(SP)
local scobj = objects[#objects]
check("scale shrinks visual", math.abs(scobj.props.visual_size.x - 0.5) < 1e-9)
check("scale in sig", scobj.ent.sig:find("|5000|contain|-|0|", 1, true) ~= nil)

-- fit / aspect: props and sig (both are part of the shape, so a change respawns).
local fitlist = { { image = "a.png", fit = "stretch" } }
reg_node("t:fit1", "none", { items = function() return fitlist end, layout = { size = { x = 1, y = 0.5 } } })
local FP = put("t:fit1", 41, 0, 0)
lc.refresh(FP)
local fobj = objects[#objects]
check("stretch visual_size", math.abs(fobj.props.visual_size.x - 1) < 1e-9
    and math.abs(fobj.props.visual_size.y - 0.5) < 1e-9)
check("fit in sig", fobj.ent.sig:find("|stretch|-|", 1, true) ~= nil)
fitlist = { { image = "a.png", aspect = 2 } }
lc.refresh(FP)
fobj = objects[#objects]
check("aspect in sig", fobj.ent.sig:find("|contain|20000|", 1, true) ~= nil)
check("aspect visual_size", math.abs(fobj.props.visual_size.x - 1) < 1e-9
    and math.abs(fobj.props.visual_size.y - 0.5) < 1e-9)
local sc_spawn = stats.spawn
lc.refresh(SP)
check("same scale: no spawn", stats.spawn == sc_spawn)
sclist = { { image = "a.png", scale = 0.25 } }
lc.refresh(SP)
check("scale change respawns", stats.spawn == sc_spawn + 1)


-- Tree layouts: max, radius, padding, errors, degenerate cells.
local tree3 = {
    area = { x = 0.6, y = 0.8 },
    children = { { weight = 3, dir = "grid", cols = 2, count = 2 }, { weight = 1 } },
}
local tlist = { { image = "a.png" }, { image = "b.png" }, { image = "c.png" } }
local function tdef(extra)
    local d = { items = function() return tlist end, layout = tree3 }
    for k, v in pairs(extra or {}) do d[k] = v end
    return d
end
check("tree: max differing errors", err_has(tdef({ max = 2 }), "max is 2 but the tree layout has 3 leaves"))
check("tree: max equal ok", pcall(function()
    nodes["t:tm"] = { name = "t:tm", paramtype2 = "none" }
    lc.register("t:tm", tdef({ max = 3 }))
end))
check("tree: max = leaf_count", (function()
    nodes["t:tmax"] = { name = "t:tmax", paramtype2 = "none" }
    lc.register("t:tmax", tdef())
    local TM = put("t:tmax", 70, 0, 0)
    local s = stats.spawn
    lc.refresh(TM)
    return stats.spawn == s + 3
end)())
check("tree: legacy default max stays 8", (function()
    nodes["t:lmax"] = { name = "t:lmax", paramtype2 = "none" }
    lc.register("t:lmax", ok_def())
    local so2 = bare({ x = 1, y = 0, z = 0 }, 9)
    node_at["1,0,0"] = { name = "t:lmax", param2 = 0 }
    return lc.dispatch(so2.ent, "check") == "stale" and so2.removed
end)())
check("tree: bad tree errors with node name", err_has(tdef({ layout = { children = {} } }), "[t:v] "))

-- Radius comes from the area.
reg_node("t:tr", "none", { items = function() return {} end, layout = tree3 })
put("t:tr", 71, 0, 0)
lc.refresh({ x = 71, y = 0, z = 0 })
want = math.sqrt(0.3 ^ 2 + 0.4 ^ 2 + 0.51 ^ 2) + 0.25
check("tree: radius from area", math.abs(stats.radius - want) < 1e-9)
reg_node("t:trd", "none", { items = function() return {} end, layout = { children = { {} } } })
put("t:trd", 72, 0, 0)
lc.refresh({ x = 72, y = 0, z = 0 })
want = math.sqrt(0.45 ^ 2 + 0.45 ^ 2 + 0.51 ^ 2) + 0.25
check("tree: default area radius", math.abs(stats.radius - want) < 1e-9)

-- Missing entries are empty cells.
tlist = { { image = "a.png" } }
local TP = put("t:tmax", 73, 0, 0)
lc.refresh(TP)
local at73 = 0
for _, o in ipairs(objects) do
    if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == 73 then at73 = at73 + 1 end
end
check("tree: short list pads with empty cells", at73 == 1)
tlist = { "", "", { image = "a.png" } }
lc.refresh(TP)
local only
at73 = 0
for _, o in ipairs(objects) do
    if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == 73 then
        at73 = at73 + 1
        only = o
    end
end
check("tree: slot index is the leaf index", at73 == 1 and only.ent.slot == 3)
tlist = {}
lc.refresh(TP)
at73 = 0
for _, o in ipairs(objects) do
    if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == 73 then at73 = at73 + 1 end
end
check("tree: empty list removes all", at73 == 0)

-- Extra entries error (even empty ones); exact count is fine.
tlist = { "a", "b", "c", "d" }
local okx, ex = pcall(lc.refresh, TP)
check("tree: extra entries error",
    not okx and tostring(ex):find("returned 4 entries but the layout has 3 leaves", 1, true) ~= nil
    and tostring(ex):find("[t:tmax]", 1, true) ~= nil)
tlist = { "", "", "", "" }
check("tree: extra empty entries error", not pcall(lc.refresh, TP))
tlist = { "", "", "" }
check("tree: exact count ok", pcall(lc.refresh, TP))

-- Entry weight/size error in tree mode only.
tlist = { { image = "a.png", weight = 2 } }
local okw, ew = pcall(lc.refresh, TP)
check("tree: entry weight errors",
    not okw and tostring(ew):find("entry 1: weight and size are not allowed", 1, true) ~= nil)
tlist = { "", { image = "a.png", size = { x = 0.1, y = 0.1 } } }
local oks, es = pcall(lc.refresh, TP)
check("tree: entry size errors", not oks and tostring(es):find("entry 2: weight and size", 1, true) ~= nil)
tlist = { { image = "a.png", weight = 2 }, { image = "b.png", size = { x = 0.2, y = 0.2 } } }
reg_node("t:flatw", "none", { items = function() return tlist end })
local FW = put("t:flatw", 74, 0, 0)
check("legacy: entry weight/size still fine", pcall(lc.refresh, FW))

-- Degenerate cells get no entity.
local zlist = { { image = "a.png" }, { image = "b.png" }, { image = "c.png" } }
reg_node("t:z", "none", {
    items = function() return zlist end,
    layout = { children = { { weight = 1 }, { weight = 0 }, { weight = 1 } } },
})
local ZP = put("t:z", 75, 0, 0)
s0 = stats.spawn
lc.refresh(ZP)
local zslots = {}
for _, o in ipairs(objects) do
    if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == 75 then zslots[o.ent.slot] = true end
end
check("tree: zero-size cell gets no entity", stats.spawn == s0 + 2 and zslots[1] and zslots[3] and not zslots[2])
reg_node("t:z2", "none", {
    items = function() return zlist end,
    layout = { children = { { weight = 1 }, { size = { x = 5e-5, y = 0.5 } } } },
})
zlist = { { image = "a.png" }, { image = "b.png" } }
local Z2 = put("t:z2", 76, 0, 0)
s0 = stats.spawn
lc.refresh(Z2)
check("tree: w <= 1e-4 gets no entity", stats.spawn == s0 + 1)
-- Legacy zero-weight entry keeps its entity (unchanged behavior).
reg_node("t:lz", "none", {
    items = function() return { { image = "a.png" }, { image = "b.png", weight = 1e-9 } } end,
})
local LZ = put("t:lz", 78, 0, 0)
s0 = stats.spawn
lc.refresh(LZ)
check("legacy: tiny cells still spawn", stats.spawn == s0 + 2)

-- Stale entity beyond the leaf count is removed on refresh.
local stale = make_obj({ x = 73, y = 0, z = 0 })
stale.ent.parent_pos, stale.ent.slot, stale.ent.sig = { x = 73, y = 0, z = 0 }, 9, "x"
objects[#objects + 1] = stale
tlist = { "", "", "" }
lc.refresh(TP)
check("tree: entity beyond leaf count removed", stale.removed)

-- Leaf z offsets: position, signature, validation, radius.
local zlist2 = { { image = "a.png" }, { image = "b.png" } }
local zlayout = { area = { x = 1, y = 1 }, children = { { z = -0.2 }, {} } }
reg_node("t:z1", "none", { items = function() return zlist2 end, depth = 0.3, layout = zlayout })
local ZP1 = put("t:z1", 80, 0, 0)
local zs0 = stats.spawn
lc.refresh(ZP1)
local zo = {}
for _, o in ipairs(objects) do
    if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == 80 then zo[o.ent.slot] = o end
end
check("z: two entities spawned", stats.spawn == zs0 + 2 and zo[1] and zo[2])
local function l1(o) return math.abs(o.pos.x - 80) + math.abs(o.pos.y) + math.abs(o.pos.z) end
check("z: leaf offset applied to position", zo[1] and zo[2]
    and math.abs(l1(zo[1]) - 0.35) < 1e-9 and math.abs(l1(zo[2]) - 0.55) < 1e-9)
check("z: sig carries depth + z", zo[1].ent.sig:find("|1000#", 1, true) ~= nil
    and zo[2].ent.sig:find("|3000#", 1, true) ~= nil)
local zr0 = stats.remove
lc.refresh(ZP1)
check("z: idempotent", stats.spawn == zs0 + 2 and stats.remove == zr0)
zo[1].ent.sig = zo[1].ent.sig:gsub("|1000#", "|3000#")
lc.refresh(ZP1)
check("z: change respawns", zo[1].removed and stats.spawn == zs0 + 3)

check("z: depth + z <= 0 errors", err_has(items_def({ depth = 0.3,
    layout = { children = { { z = -0.3 } } } }), "depth + leaf z must stay > 0 and <= 1"))
check("z: depth + z > 1 errors", err_has(items_def({ depth = 0.9,
    layout = { children = { { z = 0.2 } } } }), "depth + leaf z must stay > 0 and <= 1"))
check("z: bad z errors with node name", err_has(items_def({
    layout = { children = { { z = "x" } } } }), "[t:v] "))
reg_node("t:zr", "none", { items = function() return {} end,
    layout = { area = { x = 0.6, y = 0.8 }, children = { { z = 0.4 }, {} } } })
put("t:zr", 81, 0, 0)
lc.refresh({ x = 81, y = 0, z = 0 })
check("z: radius uses farthest z", math.abs(stats.radius
    - (math.sqrt(0.3 ^ 2 + 0.4 ^ 2 + 0.91 ^ 2) + 0.25)) < 1e-9)

-- register returns the name map.
nodes["t:nm"] = { name = "t:nm", paramtype2 = "none" }
local nmap = lc.register("t:nm", { items = function() return {} end, layout = {
    children = { { name = "in", dir = "grid", cols = 2, count = 4 }, { name = "out" }, {} },
} })
check("names: register returns map", nmap.out == 5 and nmap["in"][1] == 1 and nmap["in"][2] == 4)
nmap["in"][1] = 99
nmap.out = 0
nodes["t:nm2"] = { name = "t:nm2", paramtype2 = "none" }
check("names: returned map is a copy", lc.register("t:nm2", { items = function() return {} end,
    layout = { children = { { name = "x" } } } }).x == 1)
nodes["t:nm3"] = { name = "t:nm3", paramtype2 = "none" }
check("names: flat returns empty table", next(lc.register("t:nm3", ok_def())) == nil)
nodes["t:nm4"] = { name = "t:nm4", paramtype2 = "none" }
check("names: unnamed tree returns empty table", next(lc.register("t:nm4", { items = function() return {} end,
    layout = { children = { {}, {} } } })) == nil)
check("names: duplicate errors with node name", err_has(items_def({
    layout = { children = { { name = "a" }, { name = "a" } } } }), "[t:v] layout.children[2].name"))
-- Surfaces: validation.
local function surf_def(list, extra)
    local d = { items = function() return {} end, surfaces = list }
    for k, v in pairs(extra or {}) do d[k] = v end
    return d
end
local two_leaf = { children = { {}, {} } }
local one_leaf = { children = { {} } }
check("surfaces: with face errors", err_has(surf_def({ { layout = one_leaf } }, { face = "front" }),
    "surfaces cannot be combined with face, layout or depth"))
check("surfaces: with layout errors", err_has(surf_def({ { layout = one_leaf } }, { layout = one_leaf }),
    "surfaces cannot be combined"))
check("surfaces: with depth errors", err_has(surf_def({ { layout = one_leaf } }, { depth = 0.4 }),
    "surfaces cannot be combined"))
check("surfaces: empty list errors", err_has(surf_def({}), "surfaces must be a non-empty list"))
check("surfaces: non-table errors", err_has(surf_def("x"), "surfaces must be a non-empty list"))
check("surfaces: entry not a table", err_has(surf_def({ 1 }), "surfaces[1]: must be a table"))
check("surfaces: unknown key", err_has(surf_def({ { layout = one_leaf, max = 2 } }),
    "surfaces[1]: unknown key 'max'"))
check("surfaces: flat layout errors", err_has(surf_def({ { layout = one_leaf }, { layout = { dir = "row" } } }),
    "surfaces[2]: layout must be a tree"))
check("surfaces: missing layout errors", err_has(surf_def({ { face = "top" } }), "surfaces[1]: layout must be a tree"))
check("surfaces: bad face names index", err_has(surf_def({ { layout = one_leaf }, { face = "up", layout = one_leaf } }),
    "surfaces[2]: unknown face 'up'"))
check("surfaces: bad depth names index", err_has(surf_def({ { layout = one_leaf, depth = 2 } }),
    "surfaces[1]: depth must be a number > 0 and <= 1, got 2"))
check("surfaces: bad layout names index", err_has(surf_def({ { layout = one_leaf }, { layout = { children = {} } } }),
    "surfaces[2]: "))
check("surfaces: z range checked per surface", err_has(surf_def({ { layout = one_leaf },
    { depth = 0.2, layout = { children = { { z = -0.3 } } } } }), "surfaces[2]: depth + leaf z"))
check("surfaces: max differing errors", err_has(surf_def({ { layout = two_leaf }, { layout = one_leaf } }, { max = 2 }),
    "max is 2 but the surfaces have 3 leaves; omit max"))
check("surfaces: max equal ok", pcall(function()
    nodes["t:sm"] = { name = "t:sm", paramtype2 = "none" }
    lc.register("t:sm", surf_def({ { layout = two_leaf }, { layout = one_leaf } }, { max = 3 }))
end))
check("surfaces: failed validation leaves node unregistered", not lc.is_registered("t:v"))

-- Surfaces: global slots, per-surface face and depth.
local slist = { { image = "a.png" }, { image = "b.png" }, { image = "c.png" } }
reg_node("t:s2", "none", {
    items = function() return slist end,
    surfaces = {
        { face = "front", depth = 0.4, layout = { area = { x = 0.6, y = 0.8 }, children = { {}, {} } } },
        { face = "top", layout = one_leaf },
    },
    on_rightclick = function(pos, slot) hits[#hits + 1] = { "s2", pos, slot } end,
})
local S2 = put("t:s2", 90, 0, 0)
s0 = stats.spawn
lc.refresh(S2)
local so2 = {}
for _, o in ipairs(objects) do
    if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == 90 then so2[o.ent.slot] = o end
end
check("surfaces: 3 entities, global slots", stats.spawn == s0 + 3 and so2[1] and so2[2] and so2[3])
check("surfaces: front surface uses its depth", so2[1] and math.abs(math.abs(so2[1].pos.z) - 0.4) < 1e-9
    and math.abs(so2[2].pos.z + 0.4) < 1e-9)
check("surfaces: top surface on +y at default depth", so2[3] and math.abs(so2[3].pos.y - 0.51) < 1e-9
    and math.abs(so2[3].pos.z) < 1e-9)
local sr0 = stats.remove
lc.refresh(S2)
check("surfaces: idempotent", stats.spawn == s0 + 3 and stats.remove == sr0)

-- A change on one surface only touches that surface.
slist = { { image = "a.png" }, { image = "b.png" }, { image = "d.png" } }
lc.refresh(S2)
check("surfaces: value change in place", stats.spawn == s0 + 3 and stats.remove == sr0
    and not so2[1].removed and not so2[3].removed)

-- Short list: missing entries are empty cells on later surfaces too.
slist = { { image = "a.png" } }
lc.refresh(S2)
local left = 0
for _, o in ipairs(objects) do
    if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == 90 then left = left + 1 end
end
check("surfaces: short list pads with empty cells", left == 1 and so2[3].removed and so2[2].removed)

-- Too many entries: the total leaf count is the limit.
slist = { "", "", "", "" }
local oks2, es2 = pcall(lc.refresh, S2)
check("surfaces: extra entries error", not oks2
    and tostring(es2):find("returned 4 entries but the layout has 3 leaves", 1, true) ~= nil)
slist = { { image = "a.png", weight = 1 } }
check("surfaces: entry weight errors", not pcall(lc.refresh, S2))

-- Hooks and staleness use the total slot count.
slist = { "", "", { image = "a.png", pointable = true } }
lc.refresh(S2)
local s3obj
for _, o in ipairs(objects) do
    if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == 90 and o.ent.slot == 3 then s3obj = o end
end
local nh3 = #hits
entity_def.on_rightclick(s3obj.ent, "clk")
check("surfaces: hook gets global slot", #hits == nh3 + 1 and hits[#hits][1] == "s2" and hits[#hits][3] == 3)
local sx = bare({ x = 90, y = 0, z = 0 }, 3)
check("surfaces: slot == total ok", lc.dispatch(sx.ent, "check") == "ok" and not sx.removed)
sx = bare({ x = 90, y = 0, z = 0 }, 4)
check("surfaces: slot > total stale", lc.dispatch(sx.ent, "check") == "stale" and sx.removed)

-- Radius is the max over surfaces.
reg_node("t:sr", "none", { items = function() return {} end, surfaces = {
    { layout = { area = { x = 0.6, y = 0.8 }, children = { {} } } },
    { depth = 0.9, layout = { area = { x = 0.2, y = 0.2 }, children = { {} } } },
} })
put("t:sr", 91, 0, 0)
lc.refresh({ x = 91, y = 0, z = 0 })
local r_a = math.sqrt(0.3 ^ 2 + 0.4 ^ 2 + 0.51 ^ 2) + 0.25
local r_b = math.sqrt(0.1 ^ 2 + 0.1 ^ 2 + 0.9 ^ 2) + 0.25
check("surfaces: radius is the max", math.abs(stats.radius - math.max(r_a, r_b)) < 1e-9 and r_b > r_a)

-- Names are offset into the global numbering and must be unique.
nodes["t:sn"] = { name = "t:sn", paramtype2 = "none" }
local snames = lc.register("t:sn", surf_def({
    { layout = { children = { { name = "in", dir = "grid", cols = 2, count = 4 }, { name = "arrow" } } } },
    {
        face = "back",
        layout = { children = { { name = "out" }, { name = "extra", dir = "grid", cols = 1, count = 2 } } },
    },
}))
check("surfaces: names offset", snames.arrow == 5 and snames.out == 6
    and snames["in"][1] == 1 and snames["in"][2] == 4
    and snames.extra[1] == 7 and snames.extra[2] == 8)
check("surfaces: duplicate name across surfaces errors", err_has(surf_def({
    { layout = { children = { { name = "a" } } } },
    { layout = { children = { { name = "a" } } } },
}), "surfaces[2]: name 'a' is already used by an earlier surface"))

-- One surface behaves like the face/layout/depth sugar.
local eq_list = { { image = "a.png" }, { image = "b.png" } }
local function sigs_of(name, x, def)
    reg_node(name, "none", def)
    local p = put(name, x, 0, 0)
    lc.refresh(p)
    local out = {}
    for _, o in ipairs(objects) do
        if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == x then out[o.ent.slot] = o.ent.sig end
    end
    return out
end
local sugar = sigs_of("t:eq1", 92, {
    items = function() return eq_list end, face = "top", depth = 0.3, layout = two_leaf,
})
local viasf = sigs_of("t:eq2", 93, { items = function() return eq_list end,
    surfaces = { { face = "top", depth = 0.3, layout = two_leaf } } })
check("surfaces: one surface equals sugar", sugar[1] ~= nil and sugar[1] == viasf[1] and sugar[2] == viasf[2])

-- Function layouts: def.layout = function(pos) returning a tree spec.
local dyn_spec = { area = { x = 0.6, y = 0.8 }, children = { {}, {} } }
local dyn_calls = 0
---@type {x: number, y: number, z: number}
local dyn_pos
local function dyn_layout(pos)
    dyn_calls = dyn_calls + 1
    dyn_pos = pos
    return dyn_spec
end
local dyn_items = { { image = "a.png" }, { image = "b.png" } }
local function dyn_def(extra)
    local d = {
        items = function() return dyn_items end,
        layout = dyn_layout, area = { x = 0.6, y = 0.8 }, max = 4,
    }
    for k, v in pairs(extra or {}) do d[k] = v end
    return d
end
check("fn layout: missing area errors", err_has(dyn_def({ area = false }), "def.area must be a table {x, y}"))
check("fn layout: bad area errors", err_has(dyn_def({ area = { x = 1 } }), "def.area must be a table {x, y}"))
check("fn layout: negative area errors", err_has(dyn_def({ area = { x = -1, y = 1 } }), "def.area must be a table"))
check("fn layout: area with static layout errors",
    err_has(items_def({ layout = two_leaf, area = { x = 1, y = 1 } }), "def.area is only valid with a function layout"))
check("fn layout: with surfaces errors", err_has(dyn_def({ surfaces = { { layout = one_leaf } } }),
    "surfaces cannot be combined"))
check("fn layout: in a surface errors", err_has(surf_def({ { layout = dyn_layout } }),
    "surfaces[1]: layout must be a table"))
check("fn layout: bad depth errors", err_has(dyn_def({ depth = 2 }), "depth must be a number"))
check("fn layout: not called at register", dyn_calls == 0)

local names_fn = (function()
    nodes["t:dyn"] = { name = "t:dyn", paramtype2 = "none" }
    return lc.register("t:dyn", dyn_def())
end)()
check("fn layout: names empty", next(names_fn) == nil)
check("fn layout: not called by register", dyn_calls == 0)

local XP = put("t:dyn", 120, 0, 0)
local ds0 = stats.spawn
lc.refresh(XP)
check("fn layout: spawns leaves", stats.spawn == ds0 + 2 and dyn_calls == 1)
check("fn layout: gets a pos copy", dyn_pos ~= XP and dyn_pos.x == 120 and dyn_pos.y == 0 and dyn_pos.z == 0)
local dr = math.sqrt(0.3 ^ 2 + 0.4 ^ 2 + 1) + 0.25
check("fn layout: radius uses area and depth 1", math.abs(stats.radius - dr) < 1e-9)
lc.refresh(XP)
check("fn layout: idempotent", stats.spawn == ds0 + 2 and dyn_calls == 2)

-- Compile cache: same table is compiled once; a new table compiles again.
local real_compile, compiles = modules.layout.compile, 0
modules.layout.compile = function(spec, ...)
    if getmetatable(spec) == nil then compiles = compiles + 1 end -- raw specs only
    return real_compile(spec, ...)
end
lc.refresh(XP)
lc.refresh(XP)
check("fn layout: cached by identity", compiles == 0)
dyn_spec = { area = { x = 0.6, y = 0.8 }, children = { {}, {} } }
lc.refresh(XP)
lc.refresh(XP)
check("fn layout: new table compiles once", compiles == 1)
modules.layout.compile = real_compile

-- Weak keys: dropping the spec frees it (cache must not retain it).
local holder = { spec = { area = { x = 0.6, y = 0.8 }, children = { {} } } }
local weak = setmetatable({ holder.spec }, { __mode = "v" })
nodes["t:dynw"] = { name = "t:dynw", paramtype2 = "none" }
lc.register("t:dynw", dyn_def({ layout = function() return holder.spec end,
    items = function() return { { image = "a.png" } } end }))
local WP = put("t:dynw", 121, 0, 0)
lc.refresh(WP)
holder.spec = { area = { x = 0.6, y = 0.8 }, children = { {} } }
collectgarbage(); collectgarbage()
check("fn layout: cache holds specs weakly", weak[1] == nil)
lc.refresh(WP)

-- The layout can change shape per refresh; leftovers are removed.
dyn_spec = { area = { x = 0.6, y = 0.8 }, children = { {}, {}, {}, {} } }
dyn_items = { { image = "a.png" }, "", "", { image = "d.png" } }
local live0 = live()
lc.refresh(XP)
local function slots_at(x)
    local out = {}
    for _, o in ipairs(objects) do
        if not o.removed and o.ent.parent_pos and o.ent.parent_pos.x == x then out[#out + 1] = o.ent.slot end
    end
    table.sort(out)
    return out
end
local sl = slots_at(120)
check("fn layout: grows to 4 leaves", #sl == 2 and sl[1] == 1 and sl[2] == 4 and live() >= live0)
dyn_spec = { area = { x = 0.6, y = 0.8 }, children = { {} } }
dyn_items = { { image = "a.png" } }
lc.refresh(XP)
sl = slots_at(120)
check("fn layout: shrinks, surplus removed", #sl == 1 and sl[1] == 1)

-- Grids and names inside a function layout work like static trees.
dyn_spec = { area = { x = 0.6, y = 0.8 }, dir = "grid", cols = 2, count = 4, gap = 0.02 }
dyn_items = { { image = "a.png" }, { image = "b.png" }, { image = "c.png" }, { image = "d.png" } }
lc.refresh(XP)
check("fn layout: grid root", #slots_at(120) == 4)

-- Hook dispatch uses max as the slot bound.
local xobj = bare({ x = 120, y = 0, z = 0 }, 4)
check("fn layout: slot == max ok", lc.dispatch(xobj.ent, "check") == "ok" and not xobj.removed)
xobj = bare({ x = 120, y = 0, z = 0 }, 5)
check("fn layout: slot > max stale", lc.dispatch(xobj.ent, "check") == "stale" and xobj.removed)

-- Refresh-time errors name the node and layout(pos).
local function refresh_err(spec, items)
    dyn_spec, dyn_items = spec, items or {}
    local ok, e = pcall(lc.refresh, XP)
    return not ok and tostring(e) or nil
end
local function has(e, text) return e ~= nil and e:find(text, 1, true) ~= nil end
check("fn layout: different area errors", has(refresh_err({ area = { x = 0.5, y = 0.8 }, children = { {} } }),
    "[t:dyn] layout(pos): area {0.5, 0.8} differs from def.area {0.6, 0.8}"))
check("fn layout: default area differs", has(refresh_err({ children = { {} } }), "differs from def.area"))
check("fn layout: too many leaves errors", has(refresh_err({ area = { x = 0.6, y = 0.8 },
    dir = "grid", cols = 3, count = 5 }), "has 5 leaves but max is 4"))
check("fn layout: invalid spec errors", has(refresh_err({ area = { x = 0.6, y = 0.8 }, children = { { bogus = 1 } } }),
    "[t:dyn] layout(pos): unknown key 'bogus'"))
check("fn layout: flat spec errors", has(refresh_err({ dir = "row" }), "must return a tree layout"))
check("fn layout: non-table errors", has((function()
    dyn_spec = nil
    local ok, e = pcall(lc.refresh, XP)
    return not ok and tostring(e) or nil
end)(), "must return a layout table, got nil"))
check("fn layout: leaf z out of range errors", has(refresh_err({ area = { x = 0.6, y = 0.8 },
    children = { { z = 0.6 } } }), "depth + leaf z must stay"))
check("fn layout: more entries than leaves errors", has(refresh_err({ area = { x = 0.6, y = 0.8 },
    children = { {} } }, { { image = "a.png" }, { image = "b.png" } }),
    "returned 2 entries but the layout has 1 leaves"))
check("fn layout: entry weight errors", has(refresh_err({ area = { x = 0.6, y = 0.8 },
    children = { {} } }, { { image = "a.png", weight = 2 } }), "weight and size are not allowed"))
check("fn layout: leaf z within range ok", refresh_err({ area = { x = 0.6, y = 0.8 },
    children = { { z = -0.01 } } }, { { image = "a.png" } }) == nil)


print(string.format("%d/%d passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
