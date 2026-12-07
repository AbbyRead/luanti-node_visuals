# API reference

Reference for the two public functions, the `def` table, entries, layouts,
hooks, and limits. For how-to material see [GUIDE.md](GUIDE.md); for the
internals see [ARCHITECTURE.md](ARCHITECTURE.md). Type annotations live in
`lua_ls/api.d.lua`.

Contents: [Functions](#functions), [def keys](#def-keys),
[Entries](#entries), [Layouts](#layouts), [Faces](#faces-and-orientation),
[Hooks](#hooks), [Limits](#limits), [Errors](#errors), [Entity](#entity).

## Functions

### `node_visuals.register(nodename, def)`

| | |
| --- | --- |
| Arguments | `nodename` string, `def` table (see [def keys](#def-keys)) |
| Returns | Name map: table `name -> slot` for named leaves, `name -> {first, last}` for named containers and grids. A fresh copy per call. Empty for flat layouts, unnamed layouts, and function layouts |
| Errors | Yes, at once, on bad input (see [Errors](#errors)) |

When to call: once per node, at load time, after `core.register_node` for
that node, from a mod that depends on the node's owner. A node can be
registered once; a second call errors.

Register wires the node up (previous callbacks run first, then node_visuals):

| Node field | Effect |
| --- | --- |
| `on_construct`, `after_place_node` | `refresh(pos)` (`after_place_node` keeps the old return value) |
| `on_destruct` | Removes the node's display entities |
| `on_rotate` | Not wrapped when the node has `on_rotate = false`. Otherwise: an old `on_rotate` runs first; returning `false` is passed through and nothing else happens, returning `true` means it rotated the node itself. In every other case node_visuals swaps the node to `new_param2`. Then `refresh(pos)` and return `true` |

It also registers an LBM `node_visuals:restore_<nodename>` that refreshes
the node on every load. The node's `paramtype2` is read at registration.
Overriding these callbacks again later with `core.override_item` drops the
wrapper.

### `node_visuals.refresh(pos)`

| | |
| --- | --- |
| Arguments | `pos` position; rounded to the nearest node position |
| Returns | nothing |
| Errors | If `items(pos)` or a function layout returns invalid data (see [Errors](#errors)) |

Rebuilds the node's visuals from `items(pos)`: keeps matching entities,
updates changed ones, spawns missing ones, removes surplus ones. Idempotent.
A no-op when the position is not loaded or the node is not a visual node.

Call it whenever the state that `items(pos)` reads changes. It is called for
you on construct, place, rotate, and load. Call it yourself after meta or
inventory changes, `core.swap_node` (no construct callback), and moves by
pistons or movers.

## def keys

Unknown keys are an error.

| Key | Type | Default | Notes |
| --- | --- | --- | --- |
| `items` | `function(pos) -> Entry[]` | required | Called on every refresh with a fresh copy of `pos`. Must return a table. Keep it a pure read |
| `face` | face name | `"front"` | One of `front back left right top bottom`. Error with `surfaces` |
| `depth` | number | `0.51` | Offset from the node center along the face normal. `0 < depth <= 1`. Error with `surfaces` |
| `layout` | table or function | flat row | A [flat spec](#flat-layouts), a [tree spec](#tree-layouts), or a [function](#function-layouts). Error with `surfaces` |
| `area` | `{x, y}` | none | Required with a function `layout`, an error otherwise. Both numbers required, `>= 0`, finite |
| `max` | integer | `8` | Integer `>= 1`. See below |
| `surfaces` | list of `{face?, layout, depth?}` | none | Several faces, slots numbered across them. See [Surfaces](#surfaces) |
| `on_punch` | function | none | See [Hooks](#hooks) |
| `on_rightclick` | function | none | See [Hooks](#hooks) |

`max` depends on the layout:

| Layout | `max` meaning |
| --- | --- |
| Flat (row, column, grid) | Cap on entries used; extra entries are ignored silently |
| Static tree, or `surfaces` | Always the total leaf count. Omit it; a different explicit value is an error |
| Function | Upper bound on the leaf count the function may return. Also bounds valid slots for hooks |

### Surfaces

`face`, `layout` and `depth` are sugar for a one-element `surfaces` list.

| Key | Default | Notes |
| --- | --- | --- |
| `face` | `"front"` | |
| `layout` | required | Must be a **tree** table (`children`, or `dir = "grid"` with `count`). Not a function |
| `depth` | `0.51` | `0 < depth <= 1` |

Other keys are an error. Slots continue across surfaces in list order, so
`items(pos)` stays one flat list and hooks get one integer. Names share one
namespace; a repeat on a later surface is an error. Each surface is compiled
on its own, so the 64-leaf limit applies per surface.

```lua
surfaces = {
    { face = "front", layout = { children = { {}, {} } } },      -- slots 1-2
    { face = "top", layout = { dir = "grid", cols = 2, count = 4 } }, -- slots 3-6
}
```

## Entries

`items(pos)` returns a list; element `i` is slot `i`. For holes, set
`list.n` to the length; without it only `#list` entries count. Using `false`
for holes is simpler.

| Form | Result |
| --- | --- |
| `"mod:item"` | Item or node visual. Never pointable. May carry a count or metadata (`stack:to_string()`) |
| `""`, `false`, `nil` (with `list.n`) | Empty slot: no entity, slot stays reserved |
| `{ item = "..." }` / `{ image = "..." }` | Item, or raw texture. An empty string is an empty slot, unless `pointable = true` |
| `{ pointable = true }` | Invisible but pointable cell (blank texture) |
| `{ text = "..." }` | **Not implemented.** Validated, then errors: `text entries are not implemented yet` |

Any other type is an error. Unknown item names are not an error; they draw
a blank texture.

### Entry table keys

Unknown keys are an error. Exactly one of `item`, `image`, `text` may be
present; a table with none needs `pointable = true`.

| Key | Type | Default | Constraint / notes |
| --- | --- | --- | --- |
| `item` | string | none | Item or node name, optionally with count and meta |
| `image` | string | none | Texture name |
| `text` | string | none | Not implemented (see above) |
| `pointable` | boolean | `false` | Cell gets a selection box and fires hooks |
| `infotext` | string | none | Needs `pointable = true`. Removing the key clears it. Add trailing newlines yourself if the text collides with the cursor |
| `weight` | number | `1` | `> 0`. Flat row/column layouts only |
| `size` | `{x, y}` | none | Both `> 0`. Fixed main-axis size; overrides `weight`. Flat row/column layouts only |
| `scale` | number | `1` | `0 < scale <= 1`. Shrinks the drawing only, not the cell or selection box |
| `fit` | `"contain"` or `"stretch"` | `"contain"` | `contain` keeps aspect inside the cell; `stretch` fills it |
| `aspect` | number | `1` | Width / height, positive and finite. Error with `fit = "stretch"` |
| `param2` | integer | see below | `0..255`. Only valid with `item` |

`weight` and `size` are validated but ignored in flat grids. In tree layouts
they are an error on entries (set them on the layout node instead).

Item rendering: a 2D sprite from the item's inventory image, or a flat 3D
node visual for palette nodes, nodeboxes, meshes, and animated tiles that
lack an inventory image. Palette color of a node visual, first match wins:
entry `param2` (as is), `palette_index` meta of the item string, the node's
`place_param2`. Only palette `paramtype2` values use it (`color`,
`colorfacedir`, `color4dir`, `colorwallmounted`, `colordegrotate`).

Tree layouts: more entries than leaves is an error; fewer leaves empty the
rest. Flat layouts: entries beyond `max` are dropped.

## Layouts

Axes are as seen from outside the face: +x right, +y up. Sizes are in node
units. A `layout` table is a **tree** spec if it has `children`, `count`, or
`area`; otherwise it is a **flat** spec.

### Flat layouts

Keys (others are an error):

| Key | Type | Default | Notes |
| --- | --- | --- | --- |
| `dir` | `"row"`, `"column"`, `"grid"` | `"row"` | |
| `cols` | integer | none | `>= 1`. Required for `"grid"`, error otherwise |
| `pad` | number | `0` | `>= 0`. Padding inside the area |
| `gap` | number | `0` | `>= 0`. Between cells (rows and columns too in grids) |
| `size` | `{x, y}` | `{0.9, 0.9}` | Each component `>= 0`, defaults per component. Face area to fill |

One cell per entry. Row/column: cells share the main axis by entry `weight`;
entries with a fixed `size` keep it; weighted cells share what is left; with
nothing weighted the group is centered. Grid: equal cells, row-major from the
top-left, `rows = ceil(n / cols)`, partial last row left-aligned. Slot = entry
index. Omitting `layout` gives the default row.

### Tree layouts

The shape is fixed, so the leaf count is known at registration. Slots are
leaves, numbered depth-first, children in order, grids row-major.

Node kinds:

| Kind | Chosen when | Own keys |
| --- | --- | --- |
| container | has `children` | `children` (non-empty list, no holes), `dir` (`"row"` default or `"column"`), `gap` |
| grid | has `count` or `dir = "grid"` | `dir = "grid"`, `cols >= 1`, `count >= 1`, `gap` |
| leaf | neither | `z` |

Keys on every node:

| Key | Type | Default | Notes |
| --- | --- | --- | --- |
| `pad` | number | `0` | `>= 0`. Padding inside the node's rect |
| `gap` | number | `0` | `>= 0`. Containers and grids only; not inherited |
| `weight` | number | `1` | `>= 0`. Share of the parent's main axis. Error on the root |
| `size` | `{x, y}` | none | Both required, `>= 0`. Fixed size; overrides `weight` on the parent's main axis. Error on the root |
| `name` | string | none | Non-empty, unique in the layout (and across surfaces) |
| `z` | number | `0` | Leaves only, finite. Added to `def.depth`; negative is closer to the node |

The root also takes `area` (`{x, y}`, components `>= 0`, default `0.9` each),
the face area to fill. A root with `area` but no children or count is a
single leaf. `dir` on a leaf, `cols` or `count` on a container, and `area`
below the root are errors.

Solving a container: children's main axis gets the length left after gaps
and fixed sizes, split by `weight`. Fixed sizes that overflow are scaled
down and weighted children get nothing. Gaps that alone overflow shrink to
fit. If space is left over, the group is centered. A fixed cross size is
clamped to the container's cross length. In tree layouts (including function
layouts), cells squeezed to `<= 0.0001` in width or height get no entity.

### Named slots

`name` maps to slots: a named leaf to its slot number, a named container or
grid to `{first, last}` (inclusive). `register` returns the map. With
`surfaces`, later surfaces are offset to global slots.

```lua
local slots = node_visuals.register("mymod:box", {
    items = items,
    layout = { children = {
        { name = "icon", weight = 1 },
        { name = "row", children = { {}, {}, {} } },
    } },
})
-- slots.icon == 1, slots.row == {2, 4}
```

### Function layouts

`layout = function(pos)` with `def.area` set. Called on every refresh with a
fresh copy of `pos`. Constraints on the returned value:

| Rule | Detail |
| --- | --- |
| Type | A table, and a **tree** layout (not flat) |
| Area | Its `area` (default `0.9 x 0.9` if omitted) must equal `def.area` (tolerance 1e-9) |
| Leaves | At most `def.max` (default 8) |
| Depth | `def.depth + z` must stay `> 0` and `<= 1` for every leaf |
| Identity | Compiled once and cached by table identity (weak keys). Return the same table for the same shape and never mutate it afterwards |
| Names | Not mapped; `register` returns `{}` |
| Surfaces | Not allowed together with `surfaces`, and not valid inside one |

`face` and `depth` still apply. The search radius assumes a depth of 1, since
leaf `z` is unknown until runtime.

## Faces and orientation

Faces: `front`, `back`, `left`, `right`, `top`, `bottom`. "Front" is the
node's front, and left/right are as seen looking at the front from outside.

Supported `paramtype2`:

| paramtype2 | param2 used | Notes |
| --- | --- | --- |
| `facedir`, `colorfacedir` | `param2 % 32`, values 0..23 | 24..31 fall back to the default orientation |
| `4dir`, `color4dir` | `param2 % 4` | |
| `wallmounted`, `colorwallmounted` | `param2 % 8`, values 0..5 | Front faces away from the wall; 6 and 7 fall back to the default |
| anything else (`none`, ...) | ignored | Default orientation |

Default orientation (also param2 0 of `facedir` and `4dir`): front is the -Z
face, up is +Y. Front normal by param2:

| param2 | facedir / 4dir | wallmounted |
| --- | --- | --- |
| 0 | -Z | -Y (ceiling) |
| 1 | -X | +Y (floor) |
| 2 | +Z | -X |
| 3 | +X | +X |
| 4 | facedir: +Y (up axis changes); 4dir: same as 0 | -Z |
| 5 | facedir: other axes; 4dir: wraps (param2 % 4) | +Z |

Other faces derive from the front and the node's up vector: `back` is
opposite the front; `right` and `left` are the node's sides; `top` and
`bottom` are the up axis. Face-local +y (up in the layout) is the node up for
side faces, the node's back direction for `top`, and its front direction
for `bottom`. Wallmounted floor and ceiling nodes use +Z as up.

## Hooks

Set `on_punch` and `on_rightclick` in `def`. They fire from the display
entity, so only for **pointable** entries. Clicks on non-pointable cells
pass through to the node's own callbacks.

| Hook | Signature |
| --- | --- |
| `on_punch` | `function(pos, slot, puncher, time_from_last_punch, tool_capabilities, dir)` |
| `on_rightclick` | `function(pos, slot, clicker)` |

- `pos` is a fresh copy of the node position; `slot` is the global slot.
- Return values are ignored; a punch never damages the entity.
- Hooks do not fire when the node's area is unloaded. An entity whose node
  is no longer a visual node or whose slot is beyond `max` removes itself.
- `items(pos)` is not called to dispatch. Keep state in meta or inventories
  so the hook and `items` agree on what a slot means.
- node_visuals does not check protection; do it in the hook.
- Errors in a hook propagate (no `pcall`). A hook may call `refresh(pos)`,
  even when that removes the entity that fired it.

The selection box is a flat plane the size of the whole layout cell (not of
the sprite or `scale`), aligned to the world axes.

## Limits

| Limit | Value |
| --- | --- |
| Visuals per node | `max`, default 8; one entity each |
| Tree depth | 8, counting the root as level 1 |
| Leaves per layout | 64, per surface |
| Cycles in a tree | Error |
| `depth` | `0 < depth <= 1`; `depth + z` in `(0, 1]` for every leaf |
| `scale` | `0 < scale <= 1` |
| `param2` | integer `0..255` |
| Search radius | `sqrt((area.x/2)^2 + (area.y/2)^2 + far^2) + 0.25`, max over surfaces. `far` is the largest `depth + z` magnitude (1 for function layouts) |
| Tree cell | `<= 0.0001` wide or tall: no entity (tree layouts only) |

The selection box is a flat plane (thickness 0, `BOX_THICKNESS` in
`entity.lua`); if rays miss it, raise that constant. Boxes on `top` and
`bottom` faces and on floor or ceiling wallmounted nodes are not verified
in game.

Content outside the search radius (fixed-size cells much larger than the
area) may not be found for update or cleanup. The face should be a
full-size flat side; with `depth < 0.5` the node's own selection box must be
recessed, or rays hit the node before the cell.

## Errors

Validation errors are Lua errors with a message in one of these shapes:

| Shape | Source |
| --- | --- |
| `node_visuals.register: <detail>` | `nodename` is not a string |
| `node_visuals: [<nodename>] <detail>` | Everything else: unregistered or already registered node, bad `def`, bad layout, bad entry, bad `items` result |

Details add context when they can:

| Prefix in `<detail>` | Meaning |
| --- | --- |
| `surfaces[i]: ` | Problem in surface `i` |
| `layout.children[2].gap ...` | Path to the offending layout node |
| `layout(pos): ` | Problem in a function layout's result, raised at refresh |
| `entry i: ` | Tree layout entry carries `weight` or `size` |

When they happen:

| Phase | Checked |
| --- | --- |
| `register` | Everything static: `def` keys, hooks, `max`, `area`, faces, `depth`, flat and tree layouts, `surfaces`, names |
| `refresh` | `items(pos)` returns a table; entry count vs leaves; each entry's keys and values; function layout result |

Errors raised during `refresh` inside engine callbacks (construct, place,
rotate, LBM) are not caught by node_visuals. If the engine cannot add an
entity, a `warning` is logged (`could not spawn visual at <pos>`) and the
refresh continues.

## Entity

| | |
| --- | --- |
| Name | `node_visuals:display` |
| Public | The name, so movers and cleanup code can recognise it. With `mesecons_mvps` present it is registered as a mover kill target |
| Internal | Everything else: saved fields (`v`, `parent_pos`, `slot`, `sig`, `pointable`, `infotext`), properties, and its callbacks. Do not add, move, or edit these entities; use `register` and `refresh` |

The entity is static-saved and immortal; `refresh` and `on_destruct`
create and remove it. Orphans (parent node gone or no longer a visual node)
remove themselves.
