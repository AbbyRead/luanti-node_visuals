---@meta _

-- Public API types for node_visuals. Prose docs: README.md.
-- Implementation: lifecycle.lua (register/refresh), content.lua (entries).

---@alias node_visuals.Face "front"|"back"|"left"|"right"|"top"|"bottom"

---@class node_visuals.Layout
---@field dir? "row"|"column"|"grid" Default "row".
---@field cols? integer Required for "grid", rejected otherwise.
---@field pad? number Padding inside the area, node units. Default 0.
---@field gap? number Space between cells. Default 0.
---@field size? {x: number, y: number} Face area to fill. Default 0.9 x 0.9.

---@class node_visuals.LayoutNodeBase
---@field pad? number Padding inside the node's rect. Default 0.
---@field name? string Optional unique label; `register` maps it to the slot(s). See `node_visuals.SlotNames`.
---@field weight? number Share of the parent's main axis, >= 0. Default 1. Error on the root.
---@field size? {x: number, y: number} Fixed size (both required, >= 0); overrides weight on the parent's main axis. Error on the root.

---Splits its rect among `children`, in order. Leaves are numbered depth-first.
---@class node_visuals.LayoutContainer: node_visuals.LayoutNodeBase
---@field children node_visuals.LayoutNode[] Non-empty list.
---@field dir? "row"|"column" Default "row".
---@field gap? number Space between children; not inherited. Default 0.

---Yields `count` equal leaves, row-major; rows = ceil(count / cols).
---@class node_visuals.LayoutGrid: node_visuals.LayoutNodeBase
---@field dir "grid"
---@field cols integer >= 1.
---@field count integer >= 1.
---@field gap? number Space between cells. Default 0.

---One slot. Takes no dir, gap, cols or count.
---@class node_visuals.LayoutLeaf: node_visuals.LayoutNodeBase
---@field z? number Depth offset added to `def.depth`, in node units; negative sits closer to the node. Leaves only. `def.depth + z` must stay > 0 and <= 1. Default 0.

---@alias node_visuals.LayoutNode node_visuals.LayoutContainer|node_visuals.LayoutGrid|node_visuals.LayoutLeaf

---Root of a tree layout: any node plus `area`. Max depth 8, max 64 leaves, no cycles.
---Root `weight` and `size` are errors; use `area`.
---@class node_visuals.LayoutRootFields
---@field area? {x: number, y: number} Face area to fill. Default 0.9 x 0.9.

---@alias node_visuals.LayoutRoot (node_visuals.LayoutContainer|node_visuals.LayoutGrid|node_visuals.LayoutLeaf)&node_visuals.LayoutRootFields

---Called on every refresh. Return a tree layout (not a flat one) with `area` equal to `def.area`, at most `def.max` leaves and valid `depth + z`. Results are compiled once and cached by table identity (weak keys): return the same table for the same shape and never mutate it afterwards. Names are not mapped to slots.
---@alias node_visuals.LayoutFn fun(pos: ivector): node_visuals.LayoutRoot

---@class node_visuals.EntryTable
---@field item? string Item/node name; may carry a count and meta ("mod:item 5").
---@field image? string Raw texture.
---@field pointable? boolean Cell gets a selection box and fires hooks. Default false.
---@field infotext? string Shown when pointed at; needs pointable = true.
---@field weight? number Share of the main axis, > 0. Default 1. Flat row/column layouts only: ignored in flat grids, error in tree layouts.
---@field size? {x: number, y: number} Fixed size, both > 0; overrides weight. Flat row/column layouts only: ignored in flat grids, error in tree layouts.
---@field scale? number 0 < scale <= 1; shrinks the drawing, not the cell.
---@field param2? integer 0..255; palette color of an `item` node visual.
---@field fit? "contain"|"stretch" Default "contain": keep aspect inside the cell. "stretch" fills the cell.
---@field aspect? number Width / height > 0 for "contain"; default 1 (square). Error with "stretch".

---One cell. `""` and `false` reserve an empty slot.
---@alias node_visuals.Entry string|false|node_visuals.EntryTable

---Name -> slot for a named leaf, name -> `{first, last}` (inclusive) for a named container or grid.
---@alias node_visuals.SlotNames table<string, integer|{[1]: integer, [2]: integer}>

---One face of a node with its own layout and depth. Slots continue across surfaces in list order.
---@class node_visuals.Surface
---@field face? node_visuals.Face Default "front".
---@field layout node_visuals.LayoutRoot Must be a tree layout (children, or dir = "grid" with count).
---@field depth? number 0 < depth <= 1. Default 0.51.

---@class node_visuals.Def
---@field items fun(pos: ivector): node_visuals.Entry[] Required. Pure read of node state.
---@field face? node_visuals.Face Default "front". Error together with `surfaces`.
---@field max? integer Max visuals per node. Default 8. Static tree layouts and `surfaces`: always the total leaf count; an explicit different value errors. Function layouts: upper bound on the leaf count.
---@field depth? number Offset from node center along the face normal; 0 < depth <= 1. Default 0.51. Error together with `surfaces`.
---@field layout? node_visuals.Layout|node_visuals.LayoutRoot|node_visuals.LayoutFn Error together with `surfaces`. A function needs `area` and must return a tree layout whose `area` equals `def.area`.
---@field area? {x: number, y: number} Required with a function `layout` (sizes the search radius), an error otherwise.
---@field surfaces? node_visuals.Surface[] Several faces, each with its own tree layout. Slots are numbered across surfaces in list order. `face`/`layout`/`depth` are sugar for one surface.
---@field on_punch? fun(pos: ivector, slot: integer, puncher: PlayerRef, time_from_last_punch: number?, tool_capabilities: table?, dir: ivector?)
---@field on_rightclick? fun(pos: ivector, slot: integer, clicker: PlayerRef)

---@class node_visuals
node_visuals = {}

---Attach visuals to an already-registered node. Errors on bad input.
---Return the layout's name map (empty for flat or unnamed layouts); a fresh copy per call.
---@param nodename string
---@param def node_visuals.Def
---@return node_visuals.SlotNames
function node_visuals.register(nodename, def) end

---Rebuild the visuals of the node at `pos`. Idempotent; no-op if unloaded or not a visual node.
---@param pos ivector
function node_visuals.refresh(pos) end
