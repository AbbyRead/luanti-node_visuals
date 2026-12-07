# node_visuals

Put items, nodes and images on the face of a node, and optionally make each
one pointable. You describe *what* to show with an `items(pos)` callback and
*where* with a small layout; the mod spawns, moves, updates and cleans up the
entities that draw it.

Used by `drawers` (fronts with per-slot punch/rightclick) and
`sbz_power:manual_crafter` (one non-interactive icon).

```
 front face of a node, as seen from outside        items(pos) returns
 +-----------------------------------------+
 |  +-----------+  +-----------+           |       { "mymod:apple",
 |  |  apple    |  |  image    |  (empty)  |         { image = "foo.png" },
 |  |  slot 1   |  |  slot 2   |  slot 3   |         "" }
 |  +-----------+  +-----------+           |
 +-----------------------------------------+       slot = index in that list
```

## Quick start

Add `node_visuals` to `depends` in your `mod.conf`, then:

```lua
core.register_node("mymod:shelf", {
    description = "Shelf",
    tiles = { "mymod_shelf.png" },
    paramtype2 = "facedir", -- set BEFORE register(); it is read once
    groups = { choppy = 2 },
})

node_visuals.register("mymod:shelf", {
    max    = 3,
    layout = { dir = "row", pad = 0.05, gap = 0.05 },
    items  = function(pos)
        local inv = core.get_meta(pos):get_inventory()
        local list = {}
        for i = 1, 3 do
            list[i] = inv:get_stack("main", i):get_name() -- "" = empty cell
        end
        return list
    end,
})

node_visuals.refresh(pos) -- call after the inventory changes
```

The public API is two functions: `register` and `refresh`. Everything else
is private.

## Features

- Items (sprites, cubes, nodeboxes, palette colors), raw images, blank cells.
- Row, column and grid layouts, nested trees, named slots, layouts that
  change at runtime, several faces per node.
- Follows node rotation (facedir, 4dir, wallmounted, color variants).
- Optional pointable cells with infotext and punch/rightclick hooks.
- Restores itself on map load and removes orphaned entities.

See [docs/FEATURES.md](docs/FEATURES.md) for the full list.

## Requirements

- Luanti 5.5.0 or newer.
- Optional: `mesecons_mvps` (movers do not drag the visuals along).

## Documentation

| Doc | What it is |
| --- | --- |
| [GUIDE](docs/GUIDE.md) | Tutorial from one icon to nested layouts and hooks, with recipes |
| [API](docs/API.md) | Concise reference: `def`, entries, layouts, hooks, limits, errors |
| [ARCHITECTURE](docs/ARCHITECTURE.md) | Files, load order, data flow, tools, how to extend and maintain the mod |
| [FEATURES](docs/FEATURES.md) | User-facing feature summary |
| [SETTINGS](docs/SETTINGS.md) | The one setting, and the demo nodes it enables |
| [SPEC_FEATURES](docs/SPEC_FEATURES.md) | Behavior outline generated from the tests; do not edit |

Read online: <https://abbyread.github.io/luanti-node_visuals/>

### Documentation site

The docs also build into a static site with [Zensical](https://zensical.org/)
(`pip install zensical`). Preview with `zensical serve`; build with
`zensical build --clean --strict`. See
[Docs site](docs/ARCHITECTURE.md#docs-site) for details.

## Tests and checks

Tests are plain Lua scripts with a stubbed engine; run one with
`luajit tests/layout_test.lua` from the mod root.
Run everything (tests, luacheck, LuaLS, doc checks, site build) with `sh tools/check_all.sh`;
see [Maintenance](docs/ARCHITECTURE.md#maintenance) for what to run before a commit.

## License

See [LICENSE.txt](LICENSE.txt).
