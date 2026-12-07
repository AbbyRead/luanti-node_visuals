-- Run from the mod root: luajit tests/content_test.lua
local content = dofile("content.lua")

local failures, total = 0, 0

local function check(name, cond)
    total = total + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. name)
    end
end

-- Untyped wrappers: results are indexed directly, nil would fail the test.
---@return any
local function norm(...)
    return content.normalize(...)
end

---@return any
local function props(...)
    return content.properties(...)
end

local function errors_with(fn, needle)
    local ok, err = pcall(fn)
    return not ok and tostring(err):find(needle, 1, true) ~= nil
end

local n = norm("default:stone")
check("string -> item", n and n.kind == "item" and n.value == "default:stone" and n.weight == 1)

n = norm({ item = "a:b", weight = 2 })
check("item long form + weight", n.kind == "item" and n.weight == 2)

n = norm({ image = "foo.png", size = { x = 0.2, y = 0.3 } })
check("image + size", n.kind == "image" and n.value == "foo.png"
    and n.size.x == 0.2 and n.size.y == 0.3)

check("empty string", norm("") == nil)
check("false", norm(false) == nil)
check("nil", norm(nil) == nil)
check("empty item value", norm({ item = "" }) == nil)

check("text rejected", errors_with(function() norm({ text = "12" }, "m:n") end, "not implemented"))
check("node name in error", errors_with(function() norm({}, "m:n") end, "[m:n]"))
check("no node name ok", errors_with(function() norm(5) end, "node_visuals:"))
check("true rejected", errors_with(function() norm(true) end, "boolean"))
check("both kinds", errors_with(function() norm({ item = "a:b", image = "x.png" }) end, "both"))
check("bad weight", errors_with(function() norm({ item = "a:b", weight = 0 }) end, "weight"))
check("bad size", errors_with(function() norm({ item = "a:b", size = { x = 1 } }) end, "size"))
check("bad value type", errors_with(function() norm({ image = 3 }) end, "string"))

-- New fields.
n = norm("a:b")
check("string not pointable", n.pointable == false and n.infotext == nil)
n = norm({ item = "a:b" })
check("table default pointable false", n.pointable == false)
n = norm({ item = "a:b", pointable = true, infotext = "Hi" })
check("pointable + infotext", n.kind == "item" and n.pointable == true and n.infotext == "Hi")
n = norm({ image = "x.png", pointable = false })
check("pointable false explicit", n.pointable == false)

-- Blank (content-less pointable) entries.
n = norm({ pointable = true, infotext = "Empty" })
check("blank bare", n.kind == "blank" and n.value == "" and n.pointable == true
    and n.infotext == "Empty" and n.weight == 1)
n = norm({ item = "", pointable = true })
check("blank empty item", n.kind == "blank" and n.value == "")
n = norm({ image = "", pointable = true, weight = 2, size = { x = 0.1, y = 0.2 } })
check("blank empty image + weight/size", n.kind == "blank" and n.weight == 2 and n.size.y == 0.2)
n = norm({ pointable = true })
check("blank no infotext", n.kind == "blank" and n.infotext == nil)
check("empty image not pointable", norm({ image = "" }) == nil)
check("empty item pointable=false", norm({ item = "", pointable = false }) == nil)
check("blank text still rejected", errors_with(function()
    norm({ text = "", pointable = true }) end, "not implemented"))

-- New error cases.
check("unknown key", errors_with(function() norm({ item = "a:b", foo = 1 }, "m:n") end,
    "unknown entry key 'foo'"))
check("unknown key lists allowed", errors_with(function() norm({ item = "a:b", foo = 1 }) end,
    "allowed: item, image, text, weight, size, scale, pointable, infotext, param2, fit, aspect"))
check("pointable not boolean", errors_with(function()
    norm({ item = "a:b", pointable = 1 }) end, "'pointable' must be a boolean"))
check("infotext not string", errors_with(function()
    norm({ item = "a:b", pointable = true, infotext = 5 }) end, "'infotext' must be a string"))
check("infotext needs pointable", errors_with(function()
    norm({ item = "a:b", infotext = "x" }) end, "'infotext' requires 'pointable = true'"))
check("infotext with pointable false", errors_with(function()
    norm({ item = "a:b", pointable = false, infotext = "x" }) end, "requires"))
check("needs kind or pointable", errors_with(function()
    norm({ weight = 2 }) end, "(or pointable = true)"))
check("pointable=false without kind", errors_with(function()
    norm({ pointable = false }) end, "needs one of"))

-- properties() with a stubbed engine.
_G.core = {
    registered_items = {
        ["t:stone"] = { tiles = { "s.png" } },
        ["t:box"] = { drawtype = "nodebox", tiles = { "b.png" } },
        ["t:boxinv"] = { drawtype = "nodebox", tiles = { "b.png" }, inventory_image = "i.png" },
        ["t:plant"] = { drawtype = "plantlike", tiles = { "p.png" } },
    },
    inventorycube = function(a, b, c) return "cube(" .. a .. "," .. b .. "," .. c .. ")" end,
    colorspec_to_colorstring = function() return "#fff" end,
}

local p = props({ kind = "image", value = "foo.png" }, 0.4, 0.2)
check("image sprite", p.visual == "upright_sprite" and p.textures[1] == "foo.png"
    and p.visual_size.x == 0.2 and p.visual_size.y == 0.2)
p = props({ kind = "item", value = "t:stone" }, 0.3, 0.5)
check("cube item sprite", p.textures[1] == "cube(s.png,s.png,s.png)" and p.visual_size.x == 0.3)
p = props({ kind = "item", value = "t:box" }, 0.5, 0.5)
check("nodebox 3d", p.visual == "node" and p.node.name == "t:box" and p.visual_size.z < 0.001)
p = props({ kind = "item", value = "t:boxinv" }, 0.5, 0.5)
check("nodebox with inv image", p.visual == "upright_sprite" and p.textures[1] == "i.png")
p = props({ kind = "item", value = "t:plant" }, 0.5, 0.5)
check("plantlike flat", p.textures[1] == "p.png")
p = props({ kind = "item", value = "x:missing" }, 0.5, 0.5)
check("unknown item blank", p.textures[1] == "blank.png")

p = props({ kind = "blank", value = "" }, 0.4, 0.2)
check("blank props", p.visual == "upright_sprite" and p.textures[1] == "blank.png"
    and p.visual_size.x == 0.2 and p.visual_size.y == 0.2)

-- Scale: default 1, validated, shrinks visual_size only.
n = norm({ item = "a:b" })
check("scale default 1", n.scale == 1 and norm("a:b").scale == 1)
n = norm({ item = "a:b", scale = 0.5 })
check("scale kept", n.scale == 0.5)
for _, bad in ipairs({ 0, -1, 1.5, "x", true, 0/0 }) do
    check("bad scale " .. tostring(bad), errors_with(function()
        norm({ item = "a:b", scale = bad }) end, "'scale' must be"))
end
p = props({ kind = "item", value = "x:missing", scale = 0.5 }, 0.8, 0.4)
check("scale visual_size", math.abs(p.visual_size.x - 0.2) < 1e-9 and math.abs(p.visual_size.y - 0.2) < 1e-9)
p = props({ kind = "item", value = "t:box", scale = 0.5 }, 0.5, 0.5)
check("scale 3d node", p.visual == "node" and math.abs(p.visual_size.x - 0.25) < 1e-9)
p = props({ kind = "blank", value = "", scale = 0.5 }, 0.4, 0.2)
check("scale blank", math.abs(p.visual_size.x - 0.1) < 1e-9)

-- Palette handling
n = norm({ item = "a:b", param2 = 240 })
check("param2 kept", n.param2 == 240)
check("param2 default nil", norm("a:b").param2 == nil)
check("param2 not integer", errors_with(function() norm({ item = "a:b", param2 = 1.5 }) end, "param2"))
check("param2 out of range", errors_with(function() norm({ item = "a:b", param2 = 256 }) end, "param2"))
check("param2 on image", errors_with(function() norm({ image = "x.png", param2 = 1 }) end, "param2"))

check("color bits: color", content.color_bits("color", 240) == 240)
check("color bits: colorfacedir", content.color_bits("colorfacedir", 0x65) == 0x60)
check("color bits: color4dir", content.color_bits("color4dir", 0xFF) == 0xFC)
check("color bits: colorwallmounted", content.color_bits("colorwallmounted", 0xFF) == 0xF8)
check("color bits: plain type", content.color_bits("facedir", 200) == 0)
check("color bits: out of range", content.color_bits("color", 300) == 0)

local ext = { paramtype2 = "color", place_param2 = 240 }
check("param2: place_param2 default", content.visual_param2(ext, nil, nil) == 240)
check("param2: palette_index wins", content.visual_param2(ext, nil, 17) == 17)
check("param2: explicit wins", content.visual_param2(ext, 5, 17) == 5)
check("param2: no place_param2", content.visual_param2({ paramtype2 = "color" }) == 0)
check("param2: colorfacedir masks", content.visual_param2({ paramtype2 = "colorfacedir" }, nil, 0x47) == 0x40)
check("param2: non-color node", content.visual_param2({ paramtype2 = "facedir", place_param2 = 7 }) == 0)
check("param2: unknown def", content.visual_param2(nil) == 0)

-- fit / aspect
n = norm({ item = "a:b" })
check("fit default contain", n.fit == "contain" and n.aspect == nil and norm("a:b").fit == "contain")
n = norm({ image = "x.png", fit = "stretch" })
check("fit stretch kept", n.fit == "stretch")
n = norm({ image = "x.png", aspect = 2 })
check("aspect kept", n.aspect == 2 and n.fit == "contain")
n = norm({ image = "x.png", fit = "contain", aspect = 0.5 })
check("aspect with explicit contain", n.aspect == 0.5)
for _, bad in ipairs({ "cover", 1, true, "" }) do
    check("bad fit " .. tostring(bad), errors_with(function()
        norm({ image = "x.png", fit = bad }, "m:n") end, "'fit' must be"))
end
for _, bad in ipairs({ 0, -1, "x", true, 0/0, math.huge }) do
    check("bad aspect " .. tostring(bad), errors_with(function()
        norm({ image = "x.png", aspect = bad }) end, "'aspect' must be"))
end
check("aspect with stretch", errors_with(function()
    norm({ image = "x.png", fit = "stretch", aspect = 2 }) end, "stretch"))

local function near(a, b) return math.abs(a - b) < 1e-9 end
p = props({ kind = "image", value = "f.png", fit = "contain", aspect = 2 }, 0.4, 0.4)
check("contain wide in square", near(p.visual_size.x, 0.4) and near(p.visual_size.y, 0.2))
p = props({ kind = "image", value = "f.png", fit = "contain", aspect = 2 }, 0.4, 0.1)
check("contain wide, height-limited", near(p.visual_size.x, 0.2) and near(p.visual_size.y, 0.1))
p = props({ kind = "image", value = "f.png", fit = "contain", aspect = 0.5 }, 0.4, 0.4)
check("contain tall in square", near(p.visual_size.x, 0.2) and near(p.visual_size.y, 0.4))
p = props({ kind = "image", value = "f.png", fit = "contain" }, 0.4, 0.2)
check("contain no aspect is square", near(p.visual_size.x, 0.2) and near(p.visual_size.y, 0.2))
p = props({ kind = "image", value = "f.png", fit = "stretch" }, 0.4, 0.2)
check("stretch fills cell", near(p.visual_size.x, 0.4) and near(p.visual_size.y, 0.2))
p = props({ kind = "image", value = "f.png", fit = "stretch", scale = 0.5 }, 0.4, 0.2)
check("stretch + scale", near(p.visual_size.x, 0.2) and near(p.visual_size.y, 0.1))
p = props({ kind = "image", value = "f.png", fit = "contain", aspect = 2, scale = 0.5 }, 0.4, 0.4)
check("aspect + scale", near(p.visual_size.x, 0.2) and near(p.visual_size.y, 0.1))
p = props({ kind = "item", value = "t:box", fit = "stretch" }, 0.4, 0.2)
check("stretch 3d node", p.visual == "node" and near(p.visual_size.x, 0.4) and near(p.visual_size.y, 0.2))
p = props({ kind = "blank", value = "", fit = "stretch" }, 0.4, 0.2)
check("stretch blank", near(p.visual_size.x, 0.4) and near(p.visual_size.y, 0.2))
p = props({ kind = "image", value = "f.png" }, 0.4, 0.2)
check("legacy norm without fit", near(p.visual_size.x, 0.2) and near(p.visual_size.y, 0.2))

print(string.format("%d/%d passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
