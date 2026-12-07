-- Run from the mod root: luajit tests/basis_test.lua
local basis = dofile("basis.lua")

local failures, total = 0, 0

local function check(name, cond)
    total = total + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. name)
    end
end

local function vec_is(v, x, y, z)
    return v.x == x and v.y == y and v.z == z
end

local function dot(a, b)
    return a.x * b.x + a.y * b.y + a.z * b.z
end

local function cross(a, b)
    return { x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x }
end

-- Orthonormal and right = cross(normal, up) for every valid input.
local function well_formed(b)
    return dot(b.right, b.up) == 0 and dot(b.right, b.normal) == 0 and dot(b.up, b.normal) == 0
        and dot(b.right, b.right) == 1 and dot(b.up, b.up) == 1 and dot(b.normal, b.normal) == 1
        and vec_is(cross(b.normal, b.up), b.right.x, b.right.y, b.right.z)
end

-- Rotation maps the sprite frame (+X, +Y, -Z) to (right, up, normal).
local function rotation_matches(b)
    local m = basis._rotation_to_matrix({ b.rotation.x, b.rotation.y, b.rotation.z })
    local function col_is(col, v, sign)
        return math.abs(m[1][col] - sign * v.x) < 1e-6
            and math.abs(m[2][col] - sign * v.y) < 1e-6
            and math.abs(m[3][col] - sign * v.z) < 1e-6
    end
    return col_is(1, b.right, 1) and col_is(2, b.up, 1) and col_is(3, b.normal, -1)
end

local ups = { { 0, 1, 0 }, { 0, 0, 1 }, { 0, 0, -1 }, { 1, 0, 0 }, { -1, 0, 0 }, { 0, -1, 0 } }
local faces = { "front", "back", "left", "right", "top", "bottom" }

-- Default orientation: normal = -Z, up = +Y, right = +X.
local b = basis.get("facedir", 0, "front")
check("default normal", vec_is(b.normal, 0, 0, -1))
check("default up", vec_is(b.up, 0, 1, 0))
check("default right", vec_is(b.right, 1, 0, 0))
check("default rotation", b.rotation.x == 0 and b.rotation.y == 0 and b.rotation.z == 0)

-- Facedir up axis follows the row table; all faces well formed.
for f = 0, 23 do
    local u = ups[math.floor(f / 4) + 1]
    local fb = basis.get("facedir", f, "front")
    check("facedir up " .. f, vec_is(fb.up, u[1], u[2], u[3]))
    for _, face in ipairs(faces) do
        for _, pt in ipairs({ "facedir", "colorfacedir" }) do
            local p2 = pt == "colorfacedir" and f + 32 * 3 or f
            local r = basis.get(pt, p2, face)
            check(pt .. " " .. f .. " " .. face, well_formed(r) and rotation_matches(r))
        end
    end
end

-- Facedir 1 faces -X (yaw of 3 quarter turns).
check("facedir 1 normal", vec_is(basis.get("facedir", 1).normal, -1, 0, 0))

-- Face selection at facedir 0.
local function face_is(face, fx, fy, fz, ux, uy, uz)
    local r = basis.get("facedir", 0, face)
    return vec_is(r.normal, fx, fy, fz) and vec_is(r.up, ux, uy, uz)
end
check("face back", face_is("back", 0, 0, 1, 0, 1, 0))
check("face left", face_is("left", -1, 0, 0, 0, 1, 0))
check("face right", face_is("right", 1, 0, 0, 0, 1, 0))
check("face top", face_is("top", 0, 1, 0, 0, 0, 1))
check("face bottom", face_is("bottom", 0, -1, 0, 0, 0, -1))
check("face default", vec_is(basis.get("facedir", 0).normal, 0, 0, -1))
check("face unknown", vec_is(basis.get("facedir", 0, "nope").normal, 0, 0, -1))

-- Viewer-right sanity: from the back, +x points to world -X.
check("back right", vec_is(basis.get("facedir", 0, "back").right, -1, 0, 0))
-- Looking down at the top face, right stays world +X.
check("top right", vec_is(basis.get("facedir", 0, "top").right, 1, 0, 0))

-- 4dir ignores high bits and matches facedir 0..3.
for p = 0, 3 do
    local a, c = basis.get("4dir", p), basis.get("facedir", p)
    check("4dir " .. p, vec_is(a.normal, c.normal.x, c.normal.y, c.normal.z))
    local d = basis.get("color4dir", p + 4 * 17)
    check("color4dir " .. p, vec_is(d.normal, c.normal.x, c.normal.y, c.normal.z))
end

-- Wallmounted: normal points away from the wall.
local wm = { [0] = { 0, -1, 0 }, { 0, 1, 0 }, { -1, 0, 0 }, { 1, 0, 0 }, { 0, 0, -1 }, { 0, 0, 1 } }
for p = 0, 5 do
    for _, pt in ipairs({ "wallmounted", "colorwallmounted" }) do
        local r = basis.get(pt, pt == "wallmounted" and p or p + 8 * 5)
        check(pt .. " normal " .. p, vec_is(r.normal, wm[p][1], wm[p][2], wm[p][3]))
        check(pt .. " formed " .. p, well_formed(r) and rotation_matches(r))
    end
    for _, face in ipairs(faces) do
        local r = basis.get("wallmounted", p, face)
        check("wallmounted " .. p .. " " .. face, well_formed(r) and rotation_matches(r))
    end
end

-- Invalid input falls back to the default orientation, never errors.
local cases = {
    { "facedir", 24 }, { "facedir", 31 }, { "facedir", -1 }, { "facedir", 1.5 },
    { "wallmounted", 6 }, { "wallmounted", 7 }, { "none", 5 }, { nil, 3 },
    { "bogus", 3 }, { "facedir", nil }, { "facedir", "x" }, { {}, 2 },
}
for i, cse in ipairs(cases) do
    local ok, r = pcall(basis.get, cse[1], cse[2], "front")
    check("invalid " .. i .. " no error", ok)
    if ok then
        check("invalid " .. i .. " formed", well_formed(r) and rotation_matches(r))
    end
end
local inv = basis.get("facedir", 24)
check("invalid default", vec_is(inv.normal, 0, 0, -1) and vec_is(inv.up, 0, 1, 0))
check("none", vec_is(basis.get("none", 9).normal, 0, 0, -1))

-- Accepts a node def table.
check("def table", vec_is(basis.get({ paramtype2 = "facedir" }, 1).normal, -1, 0, 0))

-- to_world maps { x = right, y = up, z = out }.
local tb = basis.get("facedir", 1, "front")
local w = basis.to_world(tb, { x = 0.5, y = 0.25, z = 0.51 })
check("to_world", math.abs(w.x - (-0.51)) < 1e-9 and math.abs(w.y - 0.25) < 1e-9
    and math.abs(w.z - (-0.5)) < 1e-9)

-- box: flat plane spanning the cell on the face axes.
do
    local ok = true
    local box_cases = {
        { "facedir", 24 }, { "colorfacedir", 255 }, { "4dir", 4 }, { "color4dir", 255 },
        { "wallmounted", 6 }, { "colorwallmounted", 255 }, { "none", 1 },
    }
    for _, c in ipairs(box_cases) do
        for pm = 0, c[2] - 1 do
            for _, face in ipairs({ "front", "back", "left", "right", "top", "bottom" }) do
                local bb = basis.get(c[1], pm, face)
                local x = basis.box(bb, 0.4, 0.2)
                local t = basis.box(bb, 0.4, 0.2, 0.1)
                for _, a in ipairs({ "x", "y", "z" }) do
                    local lo, hi = x["min" .. a], x["max" .. a]
                    local want = math.abs(bb.right[a]) * 0.4 + math.abs(bb.up[a]) * 0.2
                    local wantt = want + math.abs(bb.normal[a]) * 0.1
                    if math.abs(hi - lo - want) > 1e-9 or math.abs(lo + hi) > 1e-9 then ok = false end
                    if math.abs(t["max" .. a] - t["min" .. a] - wantt) > 1e-9 then ok = false end
                end
            end
        end
    end
    check("box spans cell, centered, thickness on normal", ok)
    local f = basis.box(basis.get("facedir", 0, "front"), 0.8, 0.4)
    check("box normal facedir0", math.abs(f.maxx - 0.4) < 1e-9 and math.abs(f.maxy - 0.2) < 1e-9
        and f.minz == 0 and f.maxz == 0)
end

print(string.format("basis_test: %d/%d passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
