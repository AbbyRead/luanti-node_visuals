# Architecture

How node_visuals is built, for someone about to change the code. For using
the mod see [GUIDE.md](GUIDE.md) and [API.md](API.md); for what the tests pin
down see [SPEC_FEATURES.md](SPEC_FEATURES.md).

The mod draws visuals on node faces using one display entity,
`node_visuals:display`. Callers describe *what* to show with `items(pos)` and
a layout; the mod decides which entities to keep, update, spawn or remove.

## File tree

```
node_visuals/
  init.lua            loads modules in order, exports the two API functions
  mod.conf            name, optional_depends = mesecons_mvps
  settingtypes.txt    the one setting (node_visuals_dev_nodes)
  basis.lua           param2 + face -> world vectors, entity rotation, boxes
  layout.lua          compile and solve row/column/grid/tree layouts
  content.lua         entry normalization, entity properties
  entity.lua          display entity, spawn, selection boxes, orphan check
  lifecycle.lua       registry, def validation, callback wrapping, refresh diff
  dev_nodes.lua       demo nodes (only with node_visuals_dev_nodes = true)
  README.md           start page and doc index
  zensical.toml       docs site config (nav, theme, strict build)
  .gitignore          ignores site/, .cache/, __pycache__/
  COPYRIGHT.md        license notice
  .luacheckrc         luacheck config (engine globals, .d.lua exceptions)
  .luarc.json         LuaLS config (runtime LuaJIT, docs/ and tools/ ignored)
  lua_ls/
    api.d.lua         public types: def, layout specs, entries, SlotNames
    layout.d.lua      internal types: Compiled, NormSurface
    entity.d.lua      node_visuals.Entity (custom entity fields)
    engine.d.lua      minimal Luanti stubs (only what the mod calls)
  tests/              plain Lua scripts, one per module (+ layout golden)
  tools/
    check_all.sh      run everything below, nonzero exit on any failure
    lint_luals.sh     LuaLS --check, prints diagnostic counts
    spec_features.py  tests/*_test.lua -> docs/SPEC_FEATURES.md (--check)
    settings_doc_check.py  settings in code vs settingtypes.txt vs SETTINGS.md
    docs_check.py     doc links and anchors, ASCII-only, mod.conf vs README, nav
    site_check.sh     strict docs site build, build output removed after
  docs/
    index.md          site landing page (own copy of intro and quick start)
    stylesheets/
      extra.css       site-only CSS (table scrolling, empty table headers)
    ARCHITECTURE.md   this file
    SETTINGS.md       settings and demo nodes
    SPEC_FEATURES.md  GENERATED from tests; never hand-edit
    GUIDE.md  API.md  FEATURES.md   user-facing docs (see doc index in README)
```

## Load order and the shared table

`init.lua` creates the global `node_visuals = {}`, then loads the five
modules with `loadfile(path)(modules)`, in this order:

```
basis -> layout -> content -> entity -> lifecycle
```

Each module file starts with `local modules = ...`, reads the modules it
needs as locals (`local basis = modules.basis`), builds a local table, and
returns it. `init.lua` stores the return value as `modules[name]`. The
`modules` table is private: it is never exposed on a global.

Rules of the pattern:

- A module can only capture modules loaded before it as locals. `basis` and
  `layout` capture nothing; `content` captures nothing either (it uses the
  engine, not other modules); `entity` captures `basis`; `lifecycle` captures
  all four.
- `entity` needs `lifecycle`, which loads after it. It resolves it lazily
  through `modules.lifecycle` at call time (inside `check_parent` and
  `dispatch`), never at load time.
- Tests build their own `modules` table and load files the same way (see
  [Tests](#tests)).

Exports on the global, after load:

| Global | Source |
| --- | --- |
| `node_visuals.register(nodename, def)` | `lifecycle.register` |
| `node_visuals.refresh(pos)` | `lifecycle.refresh` |

Nothing else is exported. Keep it that way: new behavior is a `def` key or an
entry key, not a new global function. `dev_nodes.lua` is loaded with `dofile`
after the exports exist and uses only the public API.

## Layering

```
              init.lua
                 |
           lifecycle.lua   registry, callbacks, refresh diff, dispatch seam
            /    |     \
     content   entity   (layout, basis)
        |        |  \
   (engine)  (engine) basis          entity -> lifecycle.dispatch (lazy, upward)
```

| Module | Engine calls | May call |
| --- | --- | --- |
| `basis` | none (pure math) | nothing |
| `layout` | none (pure math, `error` only) | nothing |
| `content` | `normalize`: none. `properties`/`color_bits`: item defs, `inventorycube`, `colorspec_to_colorstring` | nothing |
| `entity` | `register_entity`, `add_entity`, `serialize`, `after`, ObjectRef methods | `basis`; `lifecycle.dispatch` lazily |
| `lifecycle` | `register_lbm`, `override_item`, `get_node_or_nil`, `swap_node`, `get_objects_inside_radius`, `log` | all of the above |

Rules:

- `basis` and `layout` stay engine-free so the tests run them with no stubs
  (`dofile`). Do not add `core.*` calls to them.
- `content.normalize` stays pure; engine access in `content` is confined to
  the property-building half.
- Dependencies point down the table. The single upward edge is
  `entity -> lifecycle.dispatch`, and it goes through the `modules` table at
  call time (the "dispatch seam", below). Do not add others.
- Only `lifecycle` knows about nodes, the registry and node callbacks. Only
  `entity` knows the entity's fields and saved format.

## Data flow: register(nodename, def)

`lifecycle.register` runs once per node, at load time.

```
register(name, def)
  |- checks: name is a string, node registered, not registered twice
  |- normalize_def(def)              -> reg   (errors out on bad input)
  |    |- unknown keys, items/hooks/max/area checks
  |    |- layout_fn case: area required, one surface, max caps the leaves
  |    |- surfaces case: each surface is a tree; names offset per surface
  |    `- single-surface sugar: face/layout/depth -> surfaces[1]
  |         `- normalize_surface -> layout.compile, depth + leaf z checks, radius
  |- registry[name] = reg
  |- core.override_item(name, wrapped callbacks)     (see Callbacks)
  |- core.register_lbm(restore_<name>)
  `- return copy of reg.names
```

What `normalize_def` produces (`reg`):

| Field | Meaning |
| --- | --- |
| `max` | slot count; for trees it is the leaf count (function layouts: a cap) |
| `items` | the user's `items(pos)` |
| `surfaces` | list of `{ face, layout, depth, radius, first, count }` |
| `names` | name -> slot, or name -> `{ first, last }` (offset across surfaces) |
| `tree` | true for tree layouts, function layouts and surfaces |
| `layout_fn`, `area` | function-layout hook and its declared face area |
| `on_punch`, `on_rightclick` | optional hooks, called by dispatch |
| `radius` | scan radius around the node: max over surfaces |
| `paramtype2` | set by `register` from the node's definition |

Notes:

- Flat layouts (row/column/grid without children) are validated once. They
  are turned into a tree per refresh by `layout.desugar` inside
  `layout.solve`, because their cell sizes depend on the entries' weights.
- `radius` is the distance from node center to the farthest possible cell
  corner plus `RADIUS_MARGIN` (0.25). For function layouts the farthest depth
  (1) is assumed since leaf z is unknown at registration.
- Validation errors use `error(..., level)` with a `node_visuals: [name]`
  prefix. Registration errors are meant to stop the game at load.

## Data flow: refresh(pos)

`lifecycle.refresh` is idempotent: it rebuilds the node's visuals to match
`items(pos)` and touches only what changed.

```
refresh(pos)
  1. pos = round_pos(pos); node = get_node_or_nil; return if nil/unregistered
  2. list = reg.items(pos)                 (must be a table)
  3. tree cases:
       function layout -> resolve_layout(): call layout_fn(pos), compile once
                          per returned table (weak-key cache), check area,
                          max and depth; n = leaf_count
       static tree     -> n = reg.max
       both            -> error if #list > n, or an entry has weight/size
     flat case: n = min(#list, max)           (list.n overrides #list)
  4. norms[i] = content.normalize(list[i]) or false      (false = empty cell)
  5. found = collect(pos, radius)          one scan: slot -> { ObjectRef }
  6. for each surface:
       b     = basis.get(paramtype2, param2, face)
       rects = layout.solve(surface.layout, norms)
       for each slot i of the surface:
         empty cell or squeezed rect (tree, w or h <= MIN_CELL) -> remove
         else  props = entity.finish_props(content.properties(norm, w, h), ...)
               z = surface.depth + rect.z;  sig = make_sig(...)
               pick one entity to keep, remove duplicates
               compare signatures (next section) -> keep / update / respawn
  7. remove leftovers in found: surplus slots and slotless entities
```

### Signature and diff

Each entity stores `sig`, a string of the form `shape # value @ param2`.

| Part | Contents | Changes cause |
| --- | --- | --- |
| shape | kind, visual type, rect x/y/w/h, rotation x/y/z, scale, fit, aspect, pointable flag, z (all fixed-point, 4 decimals) | respawn |
| value | the item name or image string | in-place `set_properties` |
| `@param2` | param2 of a node visual (palette color) | in-place `set_properties` |

Infotext is deliberately not part of the signature.

Decision for the entity chosen for a slot (`keep` prefers an exact `sig`
match; the rest are duplicates and are removed):

| Situation | Action |
| --- | --- |
| `sig` equal, `applied` unset (entity just reloaded) | `set_properties(props)`, restore `pointable`/`infotext`, set `applied` |
| `sig` equal, infotext differs | `set_properties({ infotext })` only |
| `sig` equal, nothing differs | nothing |
| shapes equal, values differ | `set_properties(props)`, store new `sig` |
| shapes differ, or no entity | remove the old one, `entity.spawn(...)` |

Why shape vs value: a live entity must not be moved or re-rotated, because
clients interpolate. So anything that moves, resizes or rotates the visual,
or changes pointing, is a shape change and respawns. Swapping the item shown
in the same cell is only a texture change and updates in place.

If you add a property that changes geometry or pointing, put it in the
shape part. If it only changes the look inside the same box, put it in the
value part or leave it to `props`.

### Spawn

`entity.spawn(pos, slot, sig, b, rect, props, z)` adds the entity at
`entity.world_pos` (node center + basis offset), fills the custom fields
(`parent_pos`, `slot`, `sig`, `pointable`, `infotext`, `applied = true`),
then sets rotation and properties. It returns nil if the engine refuses; the
refresh logs a warning and moves on.

### Orphan cleanup on refresh

`collect` matches entities by name, `parent_pos` and `slot`. Anything left
over after the surface loop (slots above the current count, entities without
a numeric slot) is removed. `on_destruct` calls the same collect with the
registered radius and removes everything.

## The display entity

Defined in `entity.lua` as `node_visuals:display`. Static properties: not
physical, not pointable, `upright_sprite`, blank texture, zero collision box,
`static_save = true`, armor group `immortal = 1`.

| Field | Type | Saved | Meaning |
| --- | --- | --- | --- |
| `parent_pos` | `{x,y,z}` | yes | owning node position |
| `slot` | integer | yes | index into the list `items(pos)` returns |
| `sig` | string | yes | signature of what is shown |
| `pointable` | boolean | yes (omitted when false) | pointing enabled for this cell |
| `infotext` | string | yes (omitted when empty) | text shown when pointed at |
| `applied` | boolean/nil | no | properties were applied since activation |

Types: `lua_ls/entity.d.lua`.

Saved staticdata (`get_staticdata`) is `core.serialize` of:

```lua
{ v = 1, parent_pos = {...}, slot = n, sig = "...", pointable = true?, infotext = "..."? }
```

`on_activate` reads it back. A missing `v` means pre-v1 data and is read
with the same fields. To change the format: bump `v`, keep reading the old
shape in `on_activate`, and update this section and the entity tests.

Reload behavior: the engine may not persist properties such as the selection
box, so after activation `applied` is nil. The next `refresh` of the node
(from the LBM) sees an equal `sig` and re-applies the properties instead of
respawning. Activation also sets the saved infotext right away.

### Dispatch seam and orphan check

`lifecycle.dispatch(ent, event, ...)` is the one way the entity talks to the
registry. `event` is `"check"`, `"on_punch"` or `"on_rightclick"`. It
returns:

| Result | Meaning | Caller does |
| --- | --- | --- |
| `"stale"` | bad fields, or node no longer registered, or `slot > max`; the object was removed | nothing, do not touch the object |
| `"unknown"` | node not loaded (nil or `ignore`) | retry later |
| `"ok"` | node is a visual node; for hook events the hook ran if the entity is pointable | nothing |

It never calls `items(pos)`. Hooks get `(pos, slot, ...engine args)`.

The orphan check: `on_activate` schedules `check_parent` after
`RETRY_DELAY` (1 s). While dispatch returns `"unknown"` it retries, at most
`MAX_RETRIES` (5) times, then gives up and leaves the entity alone. Entities
of nodes replaced without callbacks (for example by VoxelManip) are fixed by
the LBM or the next refresh.

If `mesecon.register_mvps_kill` exists (optional dependency
`mesecons_mvps`), the entity is registered as one that movers kill, so it
does not get dragged along.

## Node callbacks and the LBM

`register` calls `core.override_item` with wrappers that run the node's
original callback first, then act:

| Callback | Wrapper behavior |
| --- | --- |
| `on_construct` | original, then `refresh(pos)` |
| `after_place_node` | original (result returned), then `refresh(pos)` |
| `on_destruct` | original, then remove all display entities in `reg.radius` |
| `on_rotate` | original (`false` return aborts; `true` means it already rotated), else `swap_node` with `new_param2`; then `refresh(pos)`; returns `true`. Left untouched when the node has `on_rotate = false` |

LBM: name `:node_visuals:restore_<nodename>` (leading colon skips the modname
prefix check), `run_at_every_load = true`, action `refresh(pos)`. This is
what rebuilds visuals after a restart or when map blocks load.

Moves by pistons and movers are not covered by any callback; the game calls
`node_visuals.refresh(new_pos)` itself (see [GUIDE.md](GUIDE.md)).

## Tests

Tests are plain Lua scripts, run from the mod root with LuaJIT. They are not
busted specs; do not convert them.

| File | Covers | Engine |
| --- | --- | --- |
| `basis_test.lua` | orientation tables, rotation, boxes | none (`dofile`) |
| `layout_test.lua` | compile errors, flat and tree solving, names | none |
| `layout_golden_test.lua` | exact `layout.solve` output for flat specs | none |
| `content_test.lua` | entry normalization, properties | `core` stub |
| `entity_test.lua` | boxes, staticdata, dispatch seam, mvps guard | `core` stub |
| `lifecycle_test.lua` | register and refresh end to end | fake nodes and objects |

Conventions:

- Each file defines a local `check(name, cond)`, counts failures, prints
  `FAIL: name` lines and a final summary, and exits nonzero on failure.
- Modules are loaded the way `init.lua` does: `loadfile(name .. ".lua")(modules)`
  with a fresh `modules` table. The entity test fakes `modules.lifecycle` to
  exercise the seam.
- The golden test pins exact numbers. Change them only when the intended
  layout behavior changes, never to make a failure go away.
- Test names are the feature list: `tools/spec_features.py` reads them, so
  write them as short statements of behavior. A `-- comment` at column 0
  above a group of checks becomes the group heading.

Run:

```
luajit tests/lifecycle_test.lua       # one file, from the mod root
sh tools/check_all.sh                 # everything
```

## Tools

All tools live in `tools/`, are mod-local, and need only Python 3 (stdlib),
LuaJIT, luacheck and lua-language-server on `PATH`.

| Tool | Does | Fails when |
| --- | --- | --- |
| `check_all.sh` | Runs everything below in order and prints one line per check | Any check fails (exit 1) |
| `lint_luals.sh` | LuaLS `--check` with `.luarc.json`; prints counts by code and file; logs go to `/tmp/node_visuals_luals`, outside the workspace | Any diagnostic (exit 1), or a missing tool (exit 2) |
| `spec_features.py` | Rewrites `docs/SPEC_FEATURES.md` from `tests/*_test.lua`; `--check` only compares | `--check` and the file is stale |
| `settings_doc_check.py` | Compares settings read in code, `settingtypes.txt` and the table in `SETTINGS.md` (keys only) | The three key sets differ |
| `docs_check.py` | Relative links and heading anchors in `README.md` and `docs/*.md`; ASCII-only text in all mod files; `mod.conf` name, minimum version and dependencies against the README Requirements section (and Luanti versions named in other docs); `zensical.toml` nav against the files in `docs/` | Any broken link or anchor, non-ASCII character, mismatch, invalid TOML, nav entry without a file, or a `docs/*.md` page missing from the nav |
| `site_check.sh` | Runs `zensical build --clean --strict`, then removes the `site/` and `.cache/` it created | Any build problem (exit 1), or `zensical` not on `PATH` (exit 2) |

`check_all.sh` runs every `tests/*_test.lua` (a new test file is picked up
with no edit), then luacheck, LuaLS, `spec_features.py --check`,
`settings_doc_check.py`, `docs_check.py` and `site_check.sh`. It sources
`/home/claude/luatools/env.sh` when present (the sandbox toolchain).

Generated and checked docs:

| Doc | Source | How it stays true |
| --- | --- | --- |
| `SPEC_FEATURES.md` | test names | Generated: `python3 tools/spec_features.py`. Never hand-edit |
| `FEATURES.md` | `SPEC_FEATURES.md` | Hand-summarized (by a person or an LLM); not checked, see [Maintenance](#maintenance) |
| `SETTINGS.md` | `settingtypes.txt` vs setting reads in code | Edit by hand; `settings_doc_check.py` verifies keys |
| `README.md`, `docs/*.md` | links, `mod.conf` | Edit by hand; `docs_check.py` verifies links, anchors, ASCII and requirements |
| `GUIDE.md`, `API.md`, `ARCHITECTURE.md` | the code | Edit by hand; the code is the source of truth and nothing checks the prose |

## Docs site

The docs are also built into a static site with
[Zensical](https://zensical.org/), configured in `zensical.toml` (nav, theme,
`strict = true`). `docs/index.md` is the landing page; `docs/stylesheets/extra.css`
holds the few CSS fixes the site needs. `site/` and `.cache/` are build
output, ignored by git.

Install in a virtual environment, from the mod root:

```
python3 -m venv .venv
. .venv/bin/activate
pip install zensical
```

Preview with live reload at http://localhost:8000:

```
zensical serve
```

Build the way CI and `check_all.sh` do; any broken link or anchor fails it:

```
zensical build --clean --strict
```

To add a doc:

1. Create `docs/NAME.md`.
2. Add a row to the doc index in `README.md`, and an entry to the file tree
   above.
3. Add `{ "Title" = "NAME.md" }` to `nav` in `zensical.toml`;
   `docs_check.py` fails on a page that is not in the nav.
4. Run `python3 tools/docs_check.py` (GitHub link and anchor rules), then
   the strict build (Zensical's own link check).

The docs stay portable GitHub markdown: no admonitions, tabs or other
Material-only syntax in `docs/*.md`, so they read the same on GitHub and in
an editor. Fix a rendering problem with config, CSS or a small edit that is
still valid plain markdown. Zensical uses Python-Markdown, so nested lists
need 4-space indents and a list needs a blank line after a paragraph.
`SPEC_FEATURES.md` is generated; never edit it for the site either.

## How to add X

Always finish with `sh tools/check_all.sh`. Update `SPEC_FEATURES.md` by
regenerating it, never by hand.

### A new def key (for `register`)

1. `lifecycle.lua`: add the key to `DEF_KEYS`, validate it in
   `normalize_def`, and carry it into the returned `reg` table.
2. Use it where it acts: `refresh` (diff behavior), the callback wrappers, or
   `dispatch` (hooks).
3. If it needs a new surface-level key, also update `SURFACE_KEYS` and
   `normalize_surface`.
4. `lua_ls/api.d.lua`: add the field to the def class. Add it to the
   normalized types in `lua_ls/layout.d.lua` if the registry shape changed.
5. Tests: error cases and behavior in `tests/lifecycle_test.lua`.
6. Docs: [API.md](API.md) (reference row), [GUIDE.md](GUIDE.md) if it
   deserves an example, `FEATURES.md` if players or evaluators would care,
   then regenerate `SPEC_FEATURES.md`.

### A new entry key (inside the table `items(pos)` returns)

1. `content.lua`: add it to `allowed_keys`, validate and normalize it in
   `content.normalize`, and return it in the normalized table.
2. Use it in `content.properties` (look) or `entity.finish_props` (pointing,
   boxes, infotext).
3. Decide shape or value: if it changes geometry or pointing, add it to
   `make_sig`'s shape part in `lifecycle.lua`; otherwise make sure a change
   still reaches the entity through `props` (value part or in-place update).
4. If tree layouts must reject or treat it specially (like `weight` and
   `size`), handle it in the entry check inside `refresh`.
5. `lua_ls/api.d.lua`: add it to the entry class.
6. Tests: `tests/content_test.lua` (normalization, errors) and
   `tests/lifecycle_test.lua` (diff: does it respawn or update in place).
7. Docs: [API.md](API.md), [GUIDE.md](GUIDE.md), `FEATURES.md`, regenerate
   `SPEC_FEATURES.md`.

### A new face or orientation behavior

1. `basis.lua` only: faces and node frames live in `face_frame`,
   `node_frame` and the `facedir_turns` / `wallmounted` tables. Keep it pure.
2. If a new face name is accepted, add it to `FACES` in `lifecycle.lua` and
   to the `node_visuals.Face` alias in `lua_ls/api.d.lua`.
3. A new `paramtype2` family also needs a check in `content.color_bits` /
   `visual_param2` if it carries palette bits.
4. Selection boxes follow from `basis.box`; the local `rect_box` in `entity.lua` falls back to
   its own math only when `basis.box` is missing.
5. Tests: `tests/basis_test.lua` (tables, rotation, boxes) and a placement
   case in `tests/entity_test.lua` or `tests/lifecycle_test.lua`.
6. Docs: faces and orientation sections of [API.md](API.md) and
   [GUIDE.md](GUIDE.md); known limits go to `FEATURES.md` if user visible.

### A new layout feature

1. `layout.lua`: accept it in `compile_tree` / `compile_node` (validate,
   record on the compiled node) and handle it in `solve_node` and friends.
   Keep limits (`MAX_DEPTH`, `MAX_LEAVES`) in one place.
2. `lua_ls/api.d.lua` (user spec) and `lua_ls/layout.d.lua` (`Compiled`).
3. Tests: `tests/layout_test.lua`; add `layout_golden_test.lua` cases only
   for flat specs.
4. Docs as above.

### Other changes

- A new setting: `settingtypes.txt`, the `core.settings` read, a row in
  `docs/SETTINGS.md`; `settings_doc_check.py` fails until all three agree.
- A new module: add the name to the load list in `init.lua` (order matters),
  a section in this file, `lua_ls` types, and a test file named
  `tests/<name>_test.lua` (picked up by `spec_features.py` and
  `tools/check_all.sh` on its own).

## Maintenance

Before every commit, from the mod root:

```
sh tools/check_all.sh
```

It must exit 0: all tests pass, luacheck and LuaLS report 0, the doc checks
are quiet, and the strict site build is clean. The build needs `zensical` on
`PATH`; without it `check_all.sh` reports a failed `site` check.
To run one check alone: `luajit tests/<name>_test.lua`, `luacheck .`,
`sh tools/lint_luals.sh`, `python3 tools/docs_check.py`,
`sh tools/site_check.sh`.

Do not silence a warning with `ignore`, `disable` or `---@diagnostic
disable`. Fix the code or the types; declare engine globals in
`read_globals` in `.luacheckrc` and in `lua_ls/engine.d.lua`.

When tests change (a check added, renamed or removed):

1. Regenerate the spec: `python3 tools/spec_features.py`. It is generated;
   never edit `docs/SPEC_FEATURES.md` by hand. `check_all.sh` fails while
   it is stale.
2. Re-summarize `docs/FEATURES.md` from the new spec. Nothing generates or
   checks it: read the diff of `SPEC_FEATURES.md`, and update FEATURES.md
   only where the change is visible to users or evaluators (new behavior,
   changed limits, new errors). Keep it free of test internals.
3. Update the reference docs ([API.md](API.md), [GUIDE.md](GUIDE.md)) if
   behavior or limits changed, and verify each claim against the code.

When a setting, a dependency or the minimum Luanti version changes, update
`settingtypes.txt` and `mod.conf` together with `docs/SETTINGS.md` and the
README Requirements section; `settings_doc_check.py` and `docs_check.py`
fail until they agree.

When adding or renaming a doc, add it to the README doc index, to the file
tree above and to `nav` in `zensical.toml` (see [Docs site](#docs-site)).
Docs and tools are ASCII only.
