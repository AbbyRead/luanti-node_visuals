# Settings

node_visuals has one setting. Change it in the Luanti main menu
(Settings > All Settings > Mods > node_visuals, generated from
`settingtypes.txt`) or add a line to `minetest.conf`:

```
node_visuals_dev_nodes = true
```

The mod reads the value once while loading (`init.lua`), so a change takes
effect only after the world or server is restarted.

| Key | Type | Default | Effect |
| --- | --- | --- | --- |
| `node_visuals_dev_nodes` | bool | `false` | Register the `node_visuals:dev_*` demo nodes (see below). Leave off in normal play. |

## Demo nodes

With `node_visuals_dev_nodes = true`, `dev_nodes.lua` registers demo nodes for
checking the mod in game. Find them in creative mode or with `/giveme`.

Item sources (plain nodes, no behavior of their own):

| Node | Look |
| --- | --- |
| `node_visuals:dev_red` | red cube |
| `node_visuals:dev_green` | green cube |
| `node_visuals:dev_blue` | blue cube |
| `node_visuals:dev_box` | small yellow nodebox |

Display nodes (grey cubes; place them and look at the visual on the face).
Right-click cycles the shown content through the item sources above and
refreshes the visual, except where noted:

| Node | Shows |
| --- | --- |
| `node_visuals:dev_single` | one item |
| `node_visuals:dev_row3` | row of 3 items |
| `node_visuals:dev_column` | column of 2 items, weights 1 and 2 |
| `node_visuals:dev_image` | raw image; right-click cycles 3 images |
| `node_visuals:dev_empty` | row of 3 with an empty middle cell |
| `node_visuals:dev_top` | 2 items on the top face |
| `node_visuals:dev_wall` | one item on a wallmounted node |
| `node_visuals:dev_grid` | 2x2 grid of items |
| `node_visuals:dev_craft` | crafting-table face: 3x3 grid, arrow, output (tree layout) |
| `node_visuals:dev_interactive` | 3 pointable cells; see below |

On `dev_interactive`, punch a cell to add 1 to its counter and right-click it
to subtract 1 (not below 0). The counter shows as that cell's infotext
("Slot N: count"). Protected areas block the change. Right-clicking the node
body does nothing.
