# node_visuals: Features

> Summarized from SPEC_FEATURES.md; regenerate the summary when that file changes.

Declarative visuals on node faces: items, images and blank cells in row,
column or grid layouts, optionally pointable with per-slot infotext and
punch/rightclick hooks. For a walkthrough see [GUIDE.md](GUIDE.md); for the
exact options see [API.md](API.md).

The public API is two functions: `node_visuals.register(nodename, def)` to
describe a node's visuals once, and `node_visuals.refresh(pos)` to update
them after the node's state changes.

## What can be shown

- Items, shown as flat sprites, cubes, 3D node shapes or plant-like
  sprites, depending on how the item itself is drawn.
- Images, with an optional size.
- Blank cells that show nothing but still hold a place in the layout, so
  slot numbers stay stable.
- Palette-colored nodes: color is kept for items on color-capable nodes.
- Per-entry `scale` to shrink a visual inside its cell.
- Per-entry `fit`: `contain` (default) keeps the image's `aspect` ratio
  inside the cell, `stretch` fills the cell.

## Layouts

- Rows and columns, with per-entry `weight` and fixed `size`; fixed sizes
  win over weights, and a group of only fixed sizes is centered.
- Grids with a set number of `cols`, filled row by row from the top left.
  A partial last row stays left-aligned with equal cell sizes.
- `pad` and `gap` for spacing; cells shrink to fit instead of overlapping
  when space runs out.
- Nested layouts: rows, columns and grids inside each other (for example a
  crafting-style face with a 3x3 grid, an arrow and an output slot).
- Named slots in nested layouts, returned by `register`, so code can refer
  to a slot by name instead of by number.
- Per-leaf `z` offsets to layer visuals at different depths.
- Layouts that change at runtime: give `layout` as a function of the node
  position, and the visuals follow when the shape changes on refresh.
- Several surfaces on one node (`surfaces`), each with its own face,
  layout and depth, sharing one slot numbering.
- Missing entries count as empty cells; a layout never overlaps its own
  cells.

## Faces and rotation

- Pick a `face` of the node and a `depth` (distance from the surface).
- Visuals follow the node's orientation for facedir, 4dir, wallmounted and
  their color variants, so the same definition works however the node is
  placed.
- Rotating the node with a screwdriver updates the visuals, and it
  respects a node's own rotation rules (including denying rotation).
- Unrecognized orientation values fall back to the default instead of
  raising errors.

## Interaction

- Mark an entry `pointable` to make that slot targetable; everything else
  stays click-through.
- Per-slot `infotext`, updated in place without respawning the visual.
- `on_punch` and `on_rightclick` hooks receive the slot number that was
  hit (empty cells count), plus a copy of the node position.
- Hooks may refresh or remove the node safely.
- Missing hooks are fine; non-pointable slots never trigger hooks.

## Reliability

- **Reload:** visuals survive saving and reloading; entities restore their
  state and properties once, and older saved data still loads.
- **Refresh is cheap:** an unchanged refresh does nothing; a value change
  updates in place; a change in shape (count, weights, depth, `pointable`,
  `scale`, `fit`, `z`) respawns only what is affected, and on multi-surface
  nodes only the surface that changed.
- **Cleanup:** surplus, duplicate and stale entities are removed, including
  entities whose node was removed or replaced, while entities of other
  nodes are left alone. If a node is not loaded yet, its entity is kept and
  checked again later.
- **Placement and removal:** your existing `on_construct`, `on_destruct`,
  `after_place` and `on_rotate` callbacks are kept and chained.
- **Moved nodes:** no special setup; call `refresh` after a node moves.
- **Large layouts:** limits on `max` entries, nesting depth (8) and leaf
  count (64) keep layouts bounded, and tiny or zero-size cells get no
  entity.
- **mesecons:** movement handling is registered only when the optional
  `mesecons_mvps` mod is present.

## Error checking

Mistakes are reported when you register, with the node name in the
message, and a failed registration leaves the node untouched:

- Unknown keys in a definition, layout or entry (the message lists the
  allowed ones).
- Bad types or ranges for `weight`, `size`, `pad`, `gap`, `cols`, `scale`,
  `fit`, `aspect`, `depth`, `z` and `infotext`, and `infotext` without
  `pointable`.
- Invalid layout shapes: unknown `dir`, grids without `cols`, empty or
  mistyped children, duplicate slot names, cycles, too many levels or
  leaves.
- More entries than the layout has slots, and `weight`/`size` on entries
  in nested layouts.
- Registering the same node twice.
- Problems in a runtime `layout` function are reported on refresh, naming
  the node and the function.

`text` entries are rejected for now; they are not a feature yet.
