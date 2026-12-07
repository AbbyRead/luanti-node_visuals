# node_visuals guide

A walkthrough for mod authors who have never used `node_visuals`. You build
up from one icon on one node to nodes that stay in sync with their data,
then on to nested layouts, several faces and cells you can click.
For exact rules and every key, see [API.md](API.md); this guide only shows
the parts you need first.

**Part 1: the basics**

1. [What the mod does](#1-what-the-mod-does)
2. [Your first visual](#2-your-first-visual)
3. [Choosing what to show](#3-choosing-what-to-show)
4. [Row, column and grid layouts](#4-row-column-and-grid-layouts)
5. [Tuning the look](#5-tuning-the-look)
6. [Orientation](#6-orientation)
7. [Keeping visuals in sync](#7-keeping-visuals-in-sync)

**Part 2: going further**

8. [Tree layouts](#8-tree-layouts)
9. [Named slots](#9-named-slots)
10. [Function layouts](#10-function-layouts)
11. [Several faces with surfaces](#11-several-faces-with-surfaces)
12. [Pointable cells](#12-pointable-cells)
13. [Recipes](#13-recipes)
14. [Pitfalls and troubleshooting](#14-pitfalls-and-troubleshooting)
15. [Where to go next](#15-where-to-go-next)

**Setup.** Add the mod to the `depends` of your mod's `mod.conf` (Luanti
5.5.0 or newer):

```
name = mymod
depends = node_visuals
```

The examples build on each other and can all live in one `init.lua`. They
need no texture files: `[fill:16x16:#c33` is a texture string that
generates a solid red square.

**Trying things out.** Set `node_visuals_dev_nodes = true` in
`minetest.conf` (or the settings menu) to get demo nodes named
`node_visuals:dev_*`. Get one with `/giveme node_visuals:dev_row3`. Each
section below names the demo node that matches it. Right-click a demo node
to cycle what it shows.

## 1. What the mod does

`node_visuals` draws pictures on the face of a node: an item icon, a
texture, or several of them side by side. You say *what* to draw with one
function, `items(pos)`, and *where* with a small layout. The mod creates,
updates and removes the entities that do the drawing.

The public API is two functions: `node_visuals.register(nodename, def)` and
`node_visuals.refresh(pos)`.

The mental model is **node -> slots -> entities**:

```
 items(pos)               layout (a row)          in the world
 ---------------------    -------------------     -----------------------
 1  "mymod:gem"          -> cell 1 (left)      -> display entity, slot 1
 2  ""                   -> cell 2 (middle)    -> nothing (slot reserved)
 3  { image = "a.png" }  -> cell 3 (right)     -> display entity, slot 3
```

- **Node.** A node you registered with `core.register_node`. It owns one
  `items(pos)` function.
- **Slot.** An entry of the list `items(pos)` returns. The slot number is the
  list index, and it stays the same when other slots are empty.
- **Cell.** The layout turns slots into rectangles on one face of the node.
- **Entity.** Each non-empty slot becomes one `node_visuals:display` entity,
  placed in its cell. You never create or move these yourself.

Your data is the single source of truth. To change what a node shows, change
your data (meta, an inventory, a flag) and call `node_visuals.refresh(pos)`.
Refresh compares the new result with what exists: unchanged cells are left
alone, changed ones are updated in place, and only a changed shape causes a
respawn. Calling it more often than needed is cheap.

## 2. Your first visual

A display case that shows one red gem on its front, and hides or shows it
when you right-click.

```lua
core.register_craftitem("mymod:gem", {
    description = "Gem",
    inventory_image = "[fill:16x16:#c33",
})

core.register_node("mymod:case", {
    description = "Display case",
    tiles = { "[fill:16x16:#555" },
    paramtype2 = "facedir", -- Set before register(); read only once.
    groups = { dig_immediate = 2 },
    on_rightclick = function(pos)
        local meta = core.get_meta(pos)
        meta:set_int("hidden", 1 - meta:get_int("hidden"))
        node_visuals.refresh(pos)
    end,
})

node_visuals.register("mymod:case", {
    items = function(pos)
        if core.get_meta(pos):get_int("hidden") == 1 then
            return {}
        end
        return { "mymod:gem" }
    end,
})
```

Three things matter here:

- Call `register` **after** `core.register_node` for that node. An unknown
  node, a mistyped key or a bad value raises an error at load time.
- `items(pos)` only reads data and returns a list. It never touches
  entities.
- `refresh(pos)` is called by you when your data changes (the right-click).
  The mod already calls it when the node is placed and when the map loads.

**What you will see:** place the case and a red square floats just in front
of its front face (like a furnace, the face that turns toward you when you
place it). Right-click and the square disappears; right-click again and it
returns. Demo node: `node_visuals:dev_single`.

## 3. Choosing what to show

`items(pos)` returns a plain list, and each element describes one slot:

| You return | You get |
| --- | --- |
| `"mymod:gem"` or `{ item = "mymod:gem" }` | The item's icon. Nodes without an inventory image get an isometric cube, or a flattened 3D model for nodeboxes and meshes |
| `{ image = "tex.png" }` | A raw texture, no item needed |
| `""`, `false`, `{ item = "" }` or `{ image = "" }` | An empty cell: no entity, but the slot and its place in the layout stay reserved |
| `{ pointable = true }` | An invisible cell you can point at (see [section 12](#12-pointable-cells)) |

```lua
core.register_node("mymod:sampler", {
    description = "Sampler",
    tiles = { "[fill:16x16:#555" },
    paramtype2 = "facedir",
    groups = { dig_immediate = 2 },
})

node_visuals.register("mymod:sampler", {
    layout = { gap = 0.05 },
    items = function()
        return {
            "mymod:gem",
            { image = "[fill:16x16:#35c" },
            "",
            "mymod:gem 12",
        }
    end,
})
```

Some details worth knowing:

- An item string may carry a count or metadata, so `stack:to_string()` is
  a valid entry. The count is **not** drawn. The only metadata used is
  `palette_index` (see [section 5](#5-tuning-the-look)).
- An empty `ItemStack` gives `""` from `to_string()`, which is an empty cell.
  That makes inventory-backed lists easy (see
  [section 7](#7-keeping-visuals-in-sync)).
- An unknown item name draws a blank texture instead of raising an error.
- Entry tables accept a fixed set of keys. A typo such as `{ itme = ... }`
  raises an error that lists the allowed keys.
- `{ text = ... }` is reserved and raises an error for now.

**What you will see:** four cells in a row. A red gem, a blue square, a
**gap** where the empty third slot is, then a red gem again (the `12` is not
drawn). Demo nodes: `node_visuals:dev_image` and `node_visuals:dev_empty`.

Entry keys are listed in [API.md](API.md#entries).

## 4. Row, column and grid layouts

A **flat layout** is a small table in `def.layout`. It places one cell per
entry. Axes are as seen from outside the face: +x is right, +y is up.

| Key | Default | Meaning |
| --- | --- | --- |
| `dir` | `"row"` | `"row"` (left to right), `"column"` (top to bottom) or `"grid"` |
| `cols` | none | Number of columns. Required for `"grid"`, an error otherwise |
| `pad` | `0` | Margin inside the area, in node units |
| `gap` | `0` | Space between cells (between rows and columns too, in grids) |
| `size` | `{ x = 0.9, y = 0.9 }` | The face area to fill, centered on the face |

A node is 1 unit wide, so the default area leaves 0.05 free on every side.

```lua
local function four_gems()
    return { "mymod:gem", "mymod:gem", "mymod:gem", "mymod:gem" }
end

local layouts = {
    row = { dir = "row", pad = 0.05, gap = 0.05 },
    column = { dir = "column", pad = 0.05, gap = 0.05 },
    grid = { dir = "grid", cols = 2, pad = 0.05, gap = 0.05 },
}

for name, layout in pairs(layouts) do
    local nodename = "mymod:" .. name
    core.register_node(nodename, {
        description = "Layout demo: " .. name,
        tiles = { "[fill:16x16:#555" },
        paramtype2 = "facedir",
        groups = { dig_immediate = 2 },
    })
    node_visuals.register(nodename, { layout = layout, items = four_gems })
end
```

How cells are sized:

- **Row and column.** Cells split the main axis equally. An entry can claim
  a bigger share with `weight`: `{ item = "mymod:gem", weight = 2 }` is twice
  as wide as a plain string, which counts as weight 1. An entry `size`
  (`{ x = 0.3, y = 0.3 }`) fixes its length on the main axis instead.
- **Grid.** All cells are equal. Entries fill row by row from the top left,
  and a partial last row is left-aligned. `weight` and `size` are ignored.
- Icons keep their aspect and fit inside their cell, so squeezing more
  entries into a row makes each icon smaller.
- A flat layout draws at most `max` entries, **8 by default**. Extra entries
  are dropped without an error, so set `max` for larger lists (a 3x3 grid
  needs `max = 9`).

**What you will see:** with `pad` and `gap` at 0.05, the row holds four
gems side by side, the column stacks them top to bottom, and the grid makes
a 2x2 block with gems 1 and 2 on top and 3 and 4 below. Slot numbers follow
that same order. Demo nodes: `node_visuals:dev_row3`,
`node_visuals:dev_column` (weights 1 and 2) and `node_visuals:dev_grid`.

Full flat-layout rules are in [API.md](API.md#flat-layouts).

## 5. Tuning the look

Some keys belong to a single entry; others to the whole `register` call.

**Per entry**

| Key | Effect |
| --- | --- |
| `scale` | `0 < scale <= 1`. Shrinks the drawing, centered in its cell. The cell itself does not change |
| `fit` | `"contain"` (default) keeps the picture's aspect inside the cell. `"stretch"` fills the whole cell and distorts the picture |
| `aspect` | Width divided by height. With `contain`, fits a box of that shape instead of a square. An error together with `fit = "stretch"` |
| `param2` | `0..255`, item entries only. Picks the palette color of a node drawn as a 3D visual (see below) |

```lua
core.register_node("mymod:tuned", {
    description = "Tuned",
    tiles = { "[fill:16x16:#555" },
    paramtype2 = "facedir",
    groups = { dig_immediate = 2 },
})

node_visuals.register("mymod:tuned", {
    layout = { gap = 0.05 },
    items = function()
        return {
            "mymod:gem",
            { item = "mymod:gem", scale = 0.5 },
            { image = "[fill:16x16:#35c", fit = "stretch" },
            { image = "[fill:16x16:#3a3", aspect = 2 },
        }
    end,
})
```

**What you will see:** four narrow cells in a row. A full-size red square,
a red square half that size, a tall thin blue bar that fills its cell, and a
flat green strip twice as wide as it is tall. Because each cell is narrow
(about 0.19 wide and 0.9 tall), the default `contain` fit gives a square as
wide as the cell.

**Palette colors.** Item icons use the item's inventory image, so `param2`
only matters when a node is drawn as a 3D visual. That happens for nodes
with a palette `paramtype2` (`color`, `colorfacedir`, `color4dir`,
`colorwallmounted`, `colordegrotate`) and no inventory image, and for
nodeboxes, meshes and animated nodes without one. The color is the first
that applies:

1. the entry's `param2`, used as is: `{ item = "mymod:lamp", param2 = 64 }`
2. the `palette_index` metadata of the item string, which `to_string()`
   keeps for you
3. the node's `place_param2`

**Per register call**

| Key | Default | Effect |
| --- | --- | --- |
| `face` | `"front"` | Which side of the node: `front`, `back`, `left`, `right`, `top` or `bottom` |
| `depth` | `0.51` | Distance from the node center along the face normal, `0 < depth <= 1` |

`depth = 0.51` floats the visual just outside a full-size face. Below 0.5 it
would sit inside the cube and be hidden, so keep the default for plain
cubes. Use a smaller value, such as `0.45`, only when the face is recessed
by the node's model.

`left` and `right` are as seen when you look at the front from outside. On
`top`, the row runs left to right when you stand in front of the node and
look down, with the back of the node at the top of the layout. For example,
`node_visuals.register(name, { face = "top", items = ... })` draws on the
upper side. Demo node: `node_visuals:dev_top`.

Drawing on several faces at once uses `surfaces`, covered in
[section 11](#11-several-faces-with-surfaces).

## 6. Orientation

The visual follows the node's rotation, so "front" means the node's own
front, not a fixed world direction. This works for `facedir`,
`colorfacedir`, `4dir`, `color4dir`, `wallmounted` and `colorwallmounted`.
Any other `paramtype2` (including none) always uses the default
orientation, where the front is the -Z side.

```lua
for _, kind in ipairs({ "facedir", "wallmounted" }) do
    local nodename = "mymod:" .. kind .. "_sign"
    core.register_node(nodename, {
        description = "Sign (" .. kind .. ")",
        tiles = { "[fill:16x16:#555" },
        paramtype2 = kind,
        groups = { dig_immediate = 2 },
    })
    node_visuals.register(nodename, {
        items = function() return { "mymod:gem" } end,
    })
end
```

The rules, briefly:

- `register` reads `paramtype2` once, so set it in the node definition and
  never change it afterwards.
- **facedir and 4dir:** param2 decides which way the front points. `facedir`
  also covers nodes laid on their side; `4dir` only turns around the
  vertical axis.
- **wallmounted:** the front faces away from the wall, so a sign on a wall
  shows on the outside, and a node on the floor shows on its upper side.
  Floor and ceiling nodes use +Z as the layout's up direction.
- An out-of-range param2 (such as 24 to 31 on a facedir node) falls back to
  the default orientation instead of erroring.

**Rotating.** `register` wraps the node's `on_rotate`, so tools that rotate
nodes (a screwdriver, for instance) keep the visual attached: it swaps in
the new param2 and refreshes. If your node already has an `on_rotate`, it
runs first. Return `false` to refuse the rotation, or `true` to say you
rotated the node yourself. A node with `on_rotate = false` is left alone and
stays unrotatable.

**What you will see:** place the facedir sign and the gem appears on the
face turned toward you. Place the wallmounted one on a wall, then on the
floor: the gem is on the outer side, then on top. Rotate the facedir sign
and the gem moves with its front. Demo node: `node_visuals:dev_wall`.

The full table of orientations is in
[API.md](API.md#faces-and-orientation).

## 7. Keeping visuals in sync

Because `items(pos)` is the single source of truth, the rule is simple:
**when the data behind it changes, refresh.** The mod already does some of
this for you.

| Moment | Who refreshes |
| --- | --- |
| Node constructed or placed | the mod (`on_construct`, `after_place_node`) |
| Node rotated through `on_rotate` | the mod |
| Node removed | the mod removes its entities (`on_destruct`) |
| Every map load | the mod, through an LBM (entities are also saved with the map). You still call `register` on every startup |
| Meta or inventory edited | **you** |
| `core.swap_node` | **you** (it runs no construct callback) |
| Moved by a piston or mover | **you**, at the new position |
| Edits with VoxelManip or world-edit tools | **you** |

`core.set_node` runs the construct callback, so it refreshes by itself.

`register` wraps your existing callbacks and calls yours first, so your
`on_construct` can set up the inventory that `items(pos)` then reads.

This shelf shows whatever sits in its three inventory slots. The inventory
callbacks pass `pos` first, so `node_visuals.refresh` works as the callback
itself; the extra arguments are ignored.

```lua
local SHELF_FORMSPEC = "size[8,6]list[context;main;2.5,0.5;3,1;]"
    .. "list[current_player;main;0,2;8,4;]listring[]"

core.register_node("mymod:shelf", {
    description = "Shelf",
    tiles = { "[fill:16x16:#753" },
    paramtype2 = "facedir",
    groups = { choppy = 2 },
    on_construct = function(pos)
        local meta = core.get_meta(pos)
        meta:get_inventory():set_size("main", 3)
        meta:set_string("formspec", SHELF_FORMSPEC)
    end,
    on_metadata_inventory_put = node_visuals.refresh,
    on_metadata_inventory_take = node_visuals.refresh,
    on_metadata_inventory_move = node_visuals.refresh,
})

node_visuals.register("mymod:shelf", {
    layout = { pad = 0.05, gap = 0.05 },
    items = function(pos)
        local inv = core.get_meta(pos):get_inventory()
        local list = {}
        for i = 1, 3 do
            list[i] = inv:get_stack("main", i):to_string()
        end
        return list
    end,
})
```

Rules for `items(pos)`:

- **Pure read.** It runs on construct, rotate, load and every refresh, so it
  must not change anything.
- **Tolerate fresh data.** It runs right after `on_construct`, when meta may
  be nearly empty. Treat a missing value as "nothing to show".
- **Return a table.** Anything else raises an error at refresh.

Outside changes need a manual call. After swapping a node's param2 yourself,
or after moving a node, refresh the position:

```lua
local function quarter_turn(pos)
    local node = core.get_node(pos)
    core.swap_node(pos, { name = node.name, param2 = (node.param2 + 1) % 4 })
    node_visuals.refresh(pos)
end

local function after_move(new_pos)
    core.after(0, node_visuals.refresh, new_pos)
end
```

`quarter_turn` is valid for param2 values 0 to 3. In `after_move`, the short
delay lets a mover finish removing entities first; the stale entity at the
old position removes itself. `refresh` is a no-op when the area is not
loaded or the node is not a visual node, so it is safe to call
speculatively.

**What you will see:** place the shelf, right-click it, and drag gems (get
them with `/giveme mymod:gem`) into its slots; each gem appears on the shelf front in the matching cell as it
lands, and vanishes when you take it out. Break the shelf and its entities
are removed with it. Leave and rejoin the world and the gems are still
there. The demo nodes work the same way: each right-click changes a meta
value and calls `refresh`.

## 8. Tree layouts

A flat layout (section 4) is one row, one column or one grid. A **tree
layout** nests them: any part of the face can be split again, horizontally or
vertically, like a tiling window manager. Use one when the face has parts of
different shapes, such as a header strip above a block of cells.

A layout table is a tree when it has `children`, `count` or `area`. Its nodes
come in three kinds:

- **Container.** Has `children`, laid out as a `"row"` (default) or
  `"column"`, with an optional `gap`.
- **Grid.** `dir = "grid"` with `cols` and `count`, and no children. It makes
  `count` equal cells, row by row from the top left.
- **Leaf.** Anything else. One leaf is one slot.

```lua
core.register_node("mymod:panel", {
    description = "Panel",
    tiles = { "[fill:16x16:#555" },
    paramtype2 = "facedir",
    groups = { dig_immediate = 2 },
})

node_visuals.register("mymod:panel", {
    layout = {
        area = { x = 0.9, y = 0.9 },
        dir = "column",
        gap = 0.04,
        children = {
            { size = { x = 0.9, y = 0.18 } }, -- slot 1
            {
                dir = "row",
                gap = 0.04,
                children = {
                    { dir = "grid", cols = 2, count = 4, gap = 0.02, weight = 2 }, -- slots 2-5
                    { weight = 1, z = 0.02 }, -- slot 6
                },
            },
        },
    },
    items = function()
        return {
            { image = "[fill:16x16:#35c", fit = "stretch" },
            "mymod:gem", "mymod:gem", "mymod:gem", "mymod:gem",
            "mymod:gem",
        }
    end,
})
```

How it works:

- **Slots are leaves, depth first.** Children are visited in order and grids
  row by row. Here the header is slot 1, the grid is slots 2 to 5 and the
  right-hand cell is slot 6. `items(pos)` stays one flat list.
- **The shape is fixed.** A tree has exactly as many slots as leaves. Missing
  entries leave cells empty; **more entries than leaves is an error**. Omit
  `max`, because it is always the leaf count.
- **Geometry belongs to the layout.** `weight` and `size` go on layout nodes,
  and an entry that carries them raises an error. Entries still carry content,
  `pointable`, `infotext`, `scale`, `fit` and `aspect`.
- **Sizes.** A container splits its main axis between its children by
  `weight` (default 1) after subtracting gaps and fixed sizes. A child with
  `size` keeps that length on the main axis instead. In the example the
  header is 0.18 tall, and the row below gets the rest.
- **The root uses `area`**, not `size`: the part of the face the tree fills
  (default `0.9` by `0.9`). The root cannot have `weight` or `size`.
- **`z` moves one leaf along the face normal.** A leaf sits at
  `def.depth + z`, so `z = 0.02` floats slot 6 a little farther out than the
  rest. Cells never overlap in a tree, so `z` is for relief, not for
  backdrops. It is allowed on leaves only, and `depth + z` must stay above 0
  and at most 1.
- A tree can be 8 levels deep and have 64 leaves. A cell squeezed to nothing
  (a side of 0.0001 or less) gets no entity.

**What you will see:** a blue bar across the top, a 2x2 block of gems below it
on the left, and one more gem on the right, a hair closer to you. Demo node:
`node_visuals:dev_craft` (a 3x3 grid, an arrow and an output cell).

Every key is in [API.md](API.md#tree-layouts).

## 9. Named slots

Slot numbers are fragile: add a column to the layout and every number after
it shifts. Give layout nodes a `name` and `register` returns a table that maps
each name to its slot:

- a named leaf maps to its slot number,
- a named container or grid maps to `{ first, last }`, inclusive.

```lua
local ARROW = { image = "[fill:16x16:#999" }

core.register_node("mymod:crafter", {
    description = "Crafter",
    tiles = { "[fill:16x16:#555" },
    paramtype2 = "facedir",
    groups = { dig_immediate = 2 },
})

local slots -- Declare first: hooks and items() read it later.
slots = node_visuals.register("mymod:crafter", {
    layout = {
        area = { x = 0.9, y = 0.9 },
        gap = 0.04,
        children = {
            { name = "input", dir = "grid", cols = 3, count = 9, gap = 0.02, weight = 3 },
            { name = "arrow" },
            { name = "output", weight = 1.2 },
        },
    },
    items = function(pos)
        local meta = core.get_meta(pos)
        local list = {}
        for slot = slots.input[1], slots.input[2] do
            list[slot] = meta:get_string("in" .. slot)
        end
        list[slots.arrow] = ARROW
        list[slots.output] = meta:get_string("out")
        return list
    end,
})
-- slots.input == { 1, 9 }, slots.arrow == 10, slots.output == 11
```

Things to know:

- **Declare the variable before the call.** In `local slots = register(...)`
  the name is not in scope inside the `def` yet, so your functions would read
  a global `slots` that is `nil`. Writing `local slots` first, then assigning,
  fixes it.
- Names must be unique across the layout; a repeat is an error at `register`.
- Hooks still receive the plain slot number. Compare it with the map, as in
  [section 12](#12-pointable-cells).
- Each call returns a fresh table, so changing it does not affect the mod.
- Flat layouts, unnamed trees and function layouts return an empty table.

**What you will see:** an empty crafter shows only the arrow. Set `in1` or
`out` in the node's meta (from your own code) and call `refresh`, and an icon
appears in the matching cell.

## 10. Function layouts

When the shape itself depends on node state, `layout` can be a function that
returns a tree. This chest shows a 2x2 grid or a 3x3 grid, depending on its
meta:

```lua
local AREA = { x = 0.9, y = 0.9 }
local SHAPES = {
    small = { area = AREA, dir = "grid", cols = 2, count = 4, gap = 0.04 },
    large = { area = AREA, dir = "grid", cols = 3, count = 9, gap = 0.04 },
}
local LEAVES = { small = 4, large = 9 }

local function shape_of(pos)
    local large = core.get_meta(pos):get_string("shape") == "large"
    return large and "large" or "small"
end

core.register_node("mymod:chest", {
    description = "Chest",
    tiles = { "[fill:16x16:#753" },
    paramtype2 = "facedir",
    groups = { choppy = 2 },
    on_rightclick = function(pos)
        local meta = core.get_meta(pos)
        meta:set_string("shape", shape_of(pos) == "small" and "large" or "small")
        node_visuals.refresh(pos)
    end,
})

node_visuals.register("mymod:chest", {
    area = AREA,
    max = 9,
    layout = function(pos)
        return SHAPES[shape_of(pos)]
    end,
    items = function(pos)
        local list = {}
        for i = 1, LEAVES[shape_of(pos)] do
            list[i] = "mymod:gem"
        end
        return list
    end,
})
```

The rules:

- **`def.area` is required** with a function layout, and the tree you return
  must have exactly that `area`. A tree without `area` means `0.9` by `0.9`,
  so set it on the tree too.
- **Return trees only.** A flat layout or a non-table is an error at refresh.
- **`max` is an upper bound** (default 8), not the leaf count. The function
  may return any tree with at most `max` leaves; here the large shape needs
  `max = 9`.
- **Entries must fit the current shape.** `items(pos)` cannot return more
  entries than the current tree has leaves, so it has to know the shape too.
  Share a helper, as `shape_of` does above.
- **Refresh when the shape changes.** A new shape respawns the visuals, and
  slots past the new leaf count are removed.
- Names are not mapped (`register` returns `{}`), and a function layout
  cannot be used with `surfaces`.

**The caching rule.** The mod compiles each returned table once and remembers
it by table identity. So **return the same table for the same shape, and
never change a table after returning it.**

```lua
-- excerpt
layout = function(pos)
    -- Works, but compiles a new table on every refresh.
    return { area = AREA, dir = "grid", cols = 2, count = 4 }
end

-- Wrong: the cache still holds the old shape, so this edit is never seen.
SHAPES.small.count = 6
```

If you need many shapes, build each one once (in a table keyed by the
parameters) and look it up, as `SHAPES` does.

**What you will see:** the chest shows four gems in a 2x2 block. Right-click
it and nine gems appear in a 3x3 block; right-click again to go back. There is
no demo node for this one.

Full rules are in [API.md](API.md#function-layouts).

## 11. Several faces with surfaces

One face is not always enough. `surfaces` takes a list of faces, each with its
own tree layout:

```lua
core.register_node("mymod:furnace", {
    description = "Furnace",
    tiles = { "[fill:16x16:#555" },
    paramtype2 = "facedir",
    groups = { dig_immediate = 2 },
})

local furnace_slots = node_visuals.register("mymod:furnace", {
    surfaces = {
        {
            face = "front",
            layout = { gap = 0.05, children = { { name = "fuel" }, { name = "ore" } } },
        },
        {
            face = "top",
            layout = { name = "queue", dir = "grid", cols = 2, count = 4, gap = 0.05 },
        },
    },
    items = function()
        return { "mymod:gem", "", "mymod:gem", "mymod:gem" }
    end,
})
-- furnace_slots.fuel == 1, .ore == 2, .queue == { 3, 6 }
```

The rules:

- **Slots continue across surfaces in list order.** The front has slots 1 and
  2 and the top has slots 3 to 6. `items(pos)` is still one flat list, and
  hooks still get one integer. Names map to these global numbers.
- Each surface takes `face`, `layout` and optionally `depth`. Together with a
  top-level `face`, `layout` or `depth` it is an error; those three keys are
  shorthand for a one-surface list.
- Each layout must be a **tree** (`children`, or a grid with `count`). Flat
  layouts and function layouts are not allowed in a surface.
- Omit `max`: it is the total leaf count.
- Names must be unique across all surfaces.
- Every surface follows the node's rotation on its own, as in
  [section 6](#6-orientation).

**What you will see:** the front face has two cells, with a gem on the left
and nothing on the right. The top face has a 2x2 block with gems in its first
two cells (slots 3 and 4) and the other two empty. There is no demo node for
this one.

Details are in [API.md](API.md#surfaces).

## 12. Pointable cells

By default a visual is not pointable: clicks pass through it to the node. That
is right for a decorative icon. To make a cell react, return it as a table
with `pointable = true` and set `on_punch` and `on_rightclick` in `register`.

```lua
local function allowed(pos, player)
    local name = player:get_player_name()
    if core.is_protected(pos, name) then
        core.record_protection_violation(pos, name)
        return false
    end
    return true
end

local function bump(pos, slot, delta)
    local meta = core.get_meta(pos)
    local key = "count" .. slot
    meta:set_int(key, math.max(0, meta:get_int(key) + delta))
    node_visuals.refresh(pos)
end

core.register_node("mymod:tally", {
    description = "Tally",
    tiles = { "[fill:16x16:#555" },
    paramtype2 = "facedir",
    groups = { dig_immediate = 2 },
})

node_visuals.register("mymod:tally", {
    layout = { gap = 0.05 },
    items = function(pos)
        local meta = core.get_meta(pos)
        local function info(slot)
            return "Slot " .. slot .. ": " .. meta:get_int("count" .. slot)
        end
        return {
            { item = "mymod:gem", pointable = true, infotext = info(1) },
            { image = "[fill:16x16:#35c", pointable = true, infotext = info(2) },
            { pointable = true, infotext = info(3) },
        }
    end,
    on_punch = function(pos, slot, puncher)
        if allowed(pos, puncher) then bump(pos, slot, 1) end
    end,
    on_rightclick = function(pos, slot, clicker)
        if allowed(pos, clicker) then bump(pos, slot, -1) end
    end,
})
```

How it works:

- **Signatures.** `on_punch(pos, slot, puncher, time_from_last_punch,
  tool_capabilities, dir)` and `on_rightclick(pos, slot, clicker)`. `pos` is a
  fresh copy and return values are ignored. A punch never damages the entity.
- **Only pointable entries fire hooks.** A plain item string is never
  pointable; use the table form. `{ pointable = true }` alone is an invisible
  cell (slot 3 above), and so is `{ item = "", pointable = true }`. A plain
  `""` or `false` has no entity at all, so there is nothing to point at.
- **`slot` is the same number as everywhere else.** In a flat layout it is
  the position in the list, and empty cells count. In a tree it is the leaf
  number, across surfaces too. With named slots, compare against the map
  from [section 9](#9-named-slots):
  `if slot == slots.output then ... end`.
- **The pointing target is the whole cell**, not the picture. `scale` shrinks
  the drawing but not the target.
- **`infotext`** is the text shown while pointing at the cell. It needs
  `pointable = true`. Changing the text updates in place; dropping the key
  clears it.
- **Hooks do not call `items(pos)`.** Keep the state in meta or an inventory
  so a hook and `items` agree on what a slot means, as the `count` keys do.
- **Protection is your job.** The mod never calls `core.is_protected`; check
  it in the hook, as `allowed` does.
- **A hook may call `refresh`**, even when that removes the entity that fired
  it. An error inside a hook is not caught.
- A click on a pointable cell goes to your hook only. A click on any other
  part of the node, or on a non-pointable cell, goes to the node's own
  `on_punch` or `on_rightclick`.

**What you will see:** three cells in a row: a gem, a blue square and an
invisible one. Point at one and its infotext shows "Slot 1: 0". Punch to add
one (the text updates), right-click to subtract one, never below zero. Demo
node: `node_visuals:dev_interactive`.

Hooks are specified in [API.md](API.md#hooks).

## 13. Recipes

Four patterns that come up often. They build on the sections above.

### Decorative icon

An icon that shows a configured item and never takes a click, so the node's
own punch and right-click keep working. A smaller flat `size` shrinks the
area it fills.

```lua
core.register_node("mymod:sorter", {
    description = "Sorter",
    tiles = { "[fill:16x16:#555" },
    paramtype2 = "facedir",
    groups = { dig_immediate = 2 },
    on_construct = function(pos)
        core.get_meta(pos):get_inventory():set_size("filter", 1)
    end,
    on_metadata_inventory_put = node_visuals.refresh,
    on_metadata_inventory_take = node_visuals.refresh,
})

node_visuals.register("mymod:sorter", {
    layout = { size = { x = 0.6, y = 0.6 } },
    items = function(pos)
        local stack = core.get_meta(pos):get_inventory():get_stack("filter", 1)
        if stack:is_empty() then return {} end
        return { stack:get_name() }
    end,
})
```

Refresh from every code path that changes the inventory, not only the
callbacks shown here (see [section 7](#7-keeping-visuals-in-sync)).

### Interactive slots

One pointable cell per slot, with the state in meta. Punch takes the item
out, right-click puts the held item in:

```lua
local function put(pos, slot, clicker)
    local name = clicker:get_wielded_item():get_name()
    if name ~= "" and allowed(pos, clicker) then
        core.get_meta(pos):set_string("item" .. slot, name)
        node_visuals.refresh(pos)
    end
end

local function take(pos, slot, puncher)
    if allowed(pos, puncher) then
        core.get_meta(pos):set_string("item" .. slot, "")
        node_visuals.refresh(pos)
    end
end

core.register_node("mymod:bin", {
    description = "Bin",
    tiles = { "[fill:16x16:#555" },
    paramtype2 = "facedir",
    groups = { dig_immediate = 2 },
})

node_visuals.register("mymod:bin", {
    max = 4,
    layout = { dir = "grid", cols = 2, gap = 0.02 },
    items = function(pos)
        local meta = core.get_meta(pos)
        local list = {}
        for slot = 1, 4 do
            local name = meta:get_string("item" .. slot)
            list[slot] = {
                item = name ~= "" and name or nil,
                pointable = true,
                scale = 0.7,
                infotext = name ~= "" and name or "Empty",
            }
        end
        return list
    end,
    on_punch = take,
    on_rightclick = put,
})
```

Empty slots stay pointable, because an entry with `pointable = true` and no
content is a blank cell. This reuses `allowed` from
[section 12](#12-pointable-cells). A node with a recessed face can use a
smaller `depth` (such as `0.45`) so the cells sit inside the recess; keep
the default on a plain cube.

### Replacing a legacy entity

If your mod used to spawn its own entity on nodes, keep that entity name
registered after the switch, and make it remove itself when it loads. Saved
entities in old worlds then disappear, and the mod's LBM draws the new
visuals.

```lua
core.register_entity("mymod:old_visual", {
    on_activate = function(self)
        self.object:remove()
    end,
})
```

Remove your old code that spawned or moved the entity, and call
`node_visuals.register` once for the node.

### Repairing many nodes

The mod refreshes every visual node when its map block loads. To refresh on
demand, for instance after a world edit or a restore, loop over a region and
call `refresh`. It also removes duplicate entities, entities of slots that no
longer exist, and entities without a slot, so it repairs as well as updates.

```lua
local VISUAL_NODES = { "mymod:case", "mymod:shelf", "mymod:panel" }

core.register_chatcommand("repair_visuals", {
    description = "Refresh node_visuals nodes around you (radius, default 16)",
    privs = { server = true },
    func = function(name, param)
        local player = core.get_player_by_name(name)
        if not player then return false, "Player not found" end
        local radius = math.min(tonumber(param) or 16, 64)
        local pos = vector.round(player:get_pos())
        local found = core.find_nodes_in_area(
            vector.subtract(pos, radius), vector.add(pos, radius), VISUAL_NODES)
        for _, p in ipairs(found) do
            node_visuals.refresh(p)
        end
        return true, "Refreshed " .. #found .. " nodes"
    end,
})
```

`refresh` does nothing for a position that is not loaded. For a very large
region, work through it in slices.

## 14. Pitfalls and troubleshooting

Find the symptom, then the cause and the fix. Messages quoted here are the
start of the real error text.

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Load error `node is not registered` | `register` ran before `core.register_node`, or your mod does not depend on the mod that owns the node | Move the call after the node, and add the owner to `depends` |
| Load error `already registered` | `register` was called twice for the node | Call it once per node |
| Load error `unknown def key` or `unknown entry key` | Typo in a key. The entry message lists the allowed keys | Check the spelling against [API.md](API.md#def-keys) |
| Nothing appears | `items(pos)` returned `{}` or only empty entries; wrong `face`; the data changed but `refresh` was not called | Log what `items` returns; check `face`; call `refresh` |
| Visual on the wrong side | The `paramtype2` is not an oriented one, or you changed it after `register` | Set `facedir`, `4dir` or `wallmounted` in the node definition, before `register` ([section 6](#6-orientation)) |
| Visual hidden inside the node | `depth` is below 0.5 on a full-size face | Use the default `0.51` |
| Visual does not update | Some code path changed the data without `refresh` | Call `refresh` after it ([section 7](#7-keeping-visuals-in-sync)) |
| Visual does not follow a moved node | Pistons and movers run no callback | Call `refresh` at the new position |
| Visual stays after the node is dug, or is not kept when rotating | `core.override_item` replaced `on_construct`, `after_place_node`, `on_destruct` or `on_rotate` after `register`, which drops the wrapper | Override before `register`, or call the earlier function yourself |
| Entities are duplicated or left over | Someone spawned or removed `node_visuals:display` by hand, or a world edit moved nodes | Never touch them; run a repair loop ([section 13](#repairing-many-nodes)) |
| Error `items(pos) returned N entries but the layout has M leaves` | A tree has a fixed leaf count; for a function layout, the current shape has fewer leaves than you return | Return at most the leaf count; derive both from the same state |
| Error `weight and size are not allowed in tree layouts` | An entry carries geometry | Move `weight` and `size` to the layout node |
| Error `max is N but the tree layout has M leaves` | A static tree or `surfaces` got an explicit `max` | Omit `max` |
| Last entries of a flat layout are missing | Flat layouts keep only `max` entries, default 8, with no error | Set `max` |
| A cell in a tree draws nothing | It was squeezed to 0.0001 or less (sizes overflow, or a `weight` of 0) | Give it room; check fixed sizes and gaps |
| Error `layout(pos): area ... differs from def.area` | The tree your function returned has a different `area` | Use the same `area` in `def.area` and on every returned tree |
| Error `layout(pos): ... leaves but max is N` | The returned tree has more leaves than `max` | Raise `max` |
| An edited layout shows the old shape | A function layout returned a table that was changed after the first call (the cache is by identity) | Return a new table, or one table per shape that you never change |
| A hook never fires | The entry is not a table with `pointable = true`; it is `""` or `false` (no entity); the hook is not set | Use the table form with `pointable = true` |
| Right-click opens the node's own formspec | The click did not hit a pointable cell, or the node's own box is in front of the cell (`depth` under 0.5 on a face that is not recessed) | Make the cell pointable; use the default depth |
| Error `'infotext' requires 'pointable = true'` | `infotext` on a cell that is not pointable | Add `pointable = true` |
| Hook or `items` fails with `attempt to index global 'slots' (a nil value)` | The map variable was declared in the same statement as `register` | Declare `local slots` first, then assign ([section 9](#9-named-slots)) |
| Error `text entries are not implemented yet` | `{ text = ... }` is accepted by the validator but not drawn yet | Use `item` or `image` |

A few habits prevent most of these: keep `items(pos)` a pure read (it runs on
construct, rotate and every refresh, often with nearly empty meta), set
`paramtype2` before `register`, and let the mod own its entities.

## 15. Where to go next

- [API.md](API.md): every key, limit and error, without narrative.
- [ARCHITECTURE.md](ARCHITECTURE.md): how the code is split, and how
  `register` and `refresh` work inside.
- [FEATURES.md](FEATURES.md): a user-facing summary of what the mod does.
- [SETTINGS.md](SETTINGS.md): the one setting and the demo nodes.
