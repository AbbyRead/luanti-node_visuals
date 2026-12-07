# node_visuals

Put items, nodes and images on the face of a node, and optionally make each
one pointable. You describe *what* to show with an `items(pos)` callback and
*where* with a small layout; the mod spawns, moves, updates and cleans up the
entities that draw it.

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

## Where to go next

- [Guide](GUIDE.md): tutorial from one icon to nested layouts and hooks.
- [API](API.md): concise reference for `def`, entries, layouts and hooks.
- [Architecture](ARCHITECTURE.md): files, load order and data flow.
