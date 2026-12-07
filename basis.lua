-- Node orientation -> world vectors and entity rotation. Pure math, no engine calls.
-- Vectors are plain {x, y, z} tables.
--
-- Handedness: Luanti is left-handed (facing +Z, +X is on the right), so
-- cross(out, up) is the viewer's right when looking at a face from outside.
local basis = {}
local atan2 = math.atan2 or math.atan

-- Facedir 0..23 as entity rotation in quarter turns {pitch, yaw, roll}.
-- Rows of four share an up axis: +Y, +Z, -Z, +X, -X, -Y.
local facedir_turns = {
    { 0, 0, 0 }, { 0, 3, 0 }, { 0, 2, 0 }, { 0, 1, 0 },
    { 3, 1, 1 }, { 2, 1, 1 }, { 1, 1, 1 }, { 0, 1, 1 },
    { 1, 3, 1 }, { 0, 3, 1 }, { 3, 3, 1 }, { 2, 3, 1 },
    { 0, 0, 1 }, { 3, 0, 1 }, { 2, 0, 1 }, { 1, 0, 1 },
    { 2, 2, 1 }, { 1, 2, 1 }, { 0, 2, 1 }, { 3, 2, 1 },
    { 0, 0, 2 }, { 0, 1, 2 }, { 0, 2, 2 }, { 0, 3, 2 },
}

-- Wallmounted 0..5: outward vector (away from the wall) and a face-up vector.
-- Floor/ceiling nodes use +Z as up (map-like: north at the top).
local wallmounted = {
    [0] = { out = { 0, -1, 0 }, up = { 0, 0, 1 } }, -- ceiling
    [1] = { out = { 0, 1, 0 }, up = { 0, 0, 1 } },  -- floor
    [2] = { out = { -1, 0, 0 }, up = { 0, 1, 0 } },
    [3] = { out = { 1, 0, 0 }, up = { 0, 1, 0 } },
    [4] = { out = { 0, 0, -1 }, up = { 0, 1, 0 } },
    [5] = { out = { 0, 0, 1 }, up = { 0, 1, 0 } },
}

local DEFAULT_FRONT = { 0, 0, -1 }
local DEFAULT_UP = { 0, 1, 0 }

local function cross(a, b)
    return {
        a[2] * b[3] - a[3] * b[2],
        a[3] * b[1] - a[1] * b[3],
        a[1] * b[2] - a[2] * b[1],
    }
end

local function neg(a)
    return { -a[1], -a[2], -a[3] }
end

local function to_vec(a)
    return { x = a[1] + 0, y = a[2] + 0, z = a[3] + 0 } -- "+ 0" folds -0 to 0
end

-- 3x3 matrices as { {r1}, {r2}, {r3} }.
local function mat_mul(a, b)
    local r = {}
    for i = 1, 3 do
        r[i] = {}
        for j = 1, 3 do
            r[i][j] = a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j]
        end
    end
    return r
end

local function rot_x(t)
    local c, s = math.cos(t), math.sin(t)
    return { { 1, 0, 0 }, { 0, c, -s }, { 0, s, c } }
end

local function rot_y(t)
    local c, s = math.cos(t), math.sin(t)
    return { { c, 0, s }, { 0, 1, 0 }, { -s, 0, c } }
end

local function rot_z(t)
    local c, s = math.cos(t), math.sin(t)
    return { { c, -s, 0 }, { s, c, 0 }, { 0, 0, 1 } }
end

local function round_vec(v)
    return { math.floor(v[1] + 0.5), math.floor(v[2] + 0.5), math.floor(v[3] + 0.5) }
end

-- Entity rotation (radians) -> matrix. Convention: R = Ry(-yaw) * Rx(-pitch) * Rz(-roll).
-- Every facedir row yields the expected up axis.
local function rotation_to_matrix(rot)
    return mat_mul(rot_y(-rot[2]), mat_mul(rot_x(-rot[1]), rot_z(-rot[3])))
end

-- Inverse of rotation_to_matrix.
local function matrix_to_rotation(m)
    local sx = math.max(-1, math.min(1, -m[2][3]))
    local a = math.asin(sx)
    local y, z
    if math.abs(sx) > 0.999999 then
        z = 0 -- gimbal lock: fold roll into yaw
        y = atan2(-m[3][1], m[1][1])
    else
        y = atan2(m[1][3], m[3][3])
        z = atan2(m[2][1], m[2][2])
    end
    return { -a, -y, -z }
end

-- Facedir 0..23 -> { front, up } as integer arrays; derived once at load.
local facedir_frames = {}
for i, t in ipairs(facedir_turns) do
    local half = math.pi / 2
    local m = rotation_to_matrix({ t[1] * half, t[2] * half, t[3] * half })
    -- Sprite local frame: front = -Z, up = +Y.
    facedir_frames[i - 1] = {
        front = round_vec({ -m[1][3], -m[2][3], -m[3][3] }),
        up = round_vec({ m[1][2], m[2][2], m[3][2] }),
    }
end

-- Return node-level { front, up } for a param2, falling back to the default.
local function node_frame(paramtype2, param2)
    param2 = math.floor(tonumber(param2) or 0)
    local f, u
    if paramtype2 == "facedir" or paramtype2 == "colorfacedir" then
        local fr = facedir_frames[param2 % 32]
        if fr then
            f, u = fr.front, fr.up
        end
    elseif paramtype2 == "4dir" or paramtype2 == "color4dir" then
        local fr = facedir_frames[param2 % 4]
        f, u = fr.front, fr.up
    elseif paramtype2 == "wallmounted" or paramtype2 == "colorwallmounted" then
        local w = wallmounted[param2 % 8]
        if w then
            f, u = w.out, w.up
        end
    end
    return f or DEFAULT_FRONT, u or DEFAULT_UP
end

-- Pick { out, up } of a face given the node frame.
local function face_frame(face, front, up)
    local right = cross(front, up)
    if face == "back" then
        return neg(front), up
    elseif face == "left" then
        return neg(right), up
    elseif face == "right" then
        return right, up
    elseif face == "top" then
        return up, neg(front)
    elseif face == "bottom" then
        return neg(up), front
    end
    return front, up -- "front" and unknown names
end

--- Compute the orientation of one node face.
-- `def_or_ptype2` is a node def (reads `paramtype2`) or a paramtype2 string.
-- Return { right, up, normal, rotation }: unit vectors (+x right, +y up, `normal`
-- is the outward face normal as seen by a viewer) and the entity rotation in
-- radians that makes a sprite face outward. Invalid input never errors.
function basis.get(def_or_ptype2, param2, face)
    local ptype2 = def_or_ptype2
    if type(ptype2) == "table" then
        ptype2 = ptype2.paramtype2
    end
    local nf, nu = node_frame(ptype2, param2)
    local out, up = face_frame(face or "front", nf, nu)
    local right = cross(out, up)

    -- Sprite frame (+X, +Y, -Z) maps to (right, up, out).
    local m = {
        { right[1], up[1], -out[1] },
        { right[2], up[2], -out[2] },
        { right[3], up[3], -out[3] },
    }
    local rot = matrix_to_rotation(m)
    return {
        right = to_vec(right),
        up = to_vec(up),
        normal = to_vec(out),
        rotation = { x = rot[1], y = rot[2], z = rot[3] },
    }
end

--- Map a face-local offset { x = right, y = up, z = out } to a world offset.
function basis.to_world(b, l)
    return {
        x = b.right.x * l.x + b.up.x * l.y + b.normal.x * l.z,
        y = b.right.y * l.x + b.up.y * l.y + b.normal.y * l.z,
        z = b.right.z * l.x + b.up.z * l.y + b.normal.z * l.z,
    }
end

--- World-axis AABB of a w x h rect on the face, relative to the rect center.
-- The normal axis gets `thickness` (default 0). Exact: basis vectors are
-- axis-aligned units. Return { minx, miny, minz, maxx, maxy, maxz }.
function basis.box(b, w, h, thickness)
    local t = thickness or 0
    local half = {}
    for _, a in ipairs({ "x", "y", "z" }) do
        half[a] = math.abs(b.right[a]) * w / 2
            + math.abs(b.up[a]) * h / 2
            + math.abs(b.normal[a]) * t / 2
    end
    return {
        minx = -half.x, miny = -half.y, minz = -half.z,
        maxx = half.x, maxy = half.y, maxz = half.z,
    }
end

-- Exposed for tests only (via the module table, not the public API).
basis._rotation_to_matrix = rotation_to_matrix
basis._facedir_turns = facedir_turns

return basis
