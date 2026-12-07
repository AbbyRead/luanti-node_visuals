-- node_visuals: declarative item/image visuals on node faces.
-- Public API (two functions): node_visuals.register(nodename, def) and
-- node_visuals.refresh(pos). Docs: README.md. Types: lua_ls/api.d.lua.
-- Modules load in dependency order and share a private table via `...`.

node_visuals = {}

local modpath = core.get_modpath(core.get_current_modname())

-- Shared private module table; modules receive it as `...`.
local modules = {}

for _, name in ipairs({ "basis", "layout", "content", "entity", "lifecycle" }) do
    modules[name] = assert(loadfile(modpath .. "/" .. name .. ".lua"))(modules)
end

node_visuals.register = modules.lifecycle.register
node_visuals.refresh = modules.lifecycle.refresh

if core.settings:get_bool("node_visuals_dev_nodes", false) then
    dofile(modpath .. "/dev_nodes.lua")
end
