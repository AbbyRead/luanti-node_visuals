---@meta _

-- Minimal Luanti engine types: only what node_visuals calls.
-- Replace with the full Luanti library stubs if available (lua_ls/luanti/).

---@class vector
---@field x number
---@field y number
---@field z number

---Integer node position.
---@class ivector: vector
---@field x integer
---@field y integer
---@field z integer

---@class MetaDataRef
local MetaDataRef = {}
---@param key string
---@return integer
function MetaDataRef:get_int(key) end
---@param key string
---@param value integer
function MetaDataRef:set_int(key, value) end
---@param key string
---@return string
function MetaDataRef:get_string(key) end

---@class ItemStack
local ItemStack_ = {}
---@return string
function ItemStack_:get_name() end
---@return MetaDataRef
function ItemStack_:get_meta() end

---@param itemstring? string
---@return ItemStack
function ItemStack(itemstring) end

---@class ObjectProperties
---@field physical? boolean
---@field pointable? boolean
---@field collide_with_objects? boolean
---@field static_save? boolean
---@field visual? string
---@field textures? string[]
---@field visual_size? {x: number, y: number, z?: number}
---@field collisionbox? number[]
---@field selectionbox? number[]
---@field infotext? string
---@field [string] any

---@class ObjectRef
local ObjectRef = {}
---@return boolean
function ObjectRef:is_valid() end
function ObjectRef:remove() end
---@param pos vector
function ObjectRef:set_pos(pos) end
---@param rot vector Euler angles in radians.
function ObjectRef:set_rotation(rot) end
---@param props ObjectProperties
function ObjectRef:set_properties(props) end
---@param groups table<string, integer>
function ObjectRef:set_armor_groups(groups) end
---@return Entity?
function ObjectRef:get_luaentity() end

---@class PlayerRef: ObjectRef
local PlayerRef = {}
---@return string
function PlayerRef:get_player_name() end

---Base shape of a luaentity (registered prototype plus engine fields).
---@class Entity
---@field name string Registered entity name.
---@field object ObjectRef

---Registered entity definition; custom fields are allowed.
---@class EntityDef
---@field initial_properties? ObjectProperties
---@field on_activate? fun(self: Entity, staticdata: string, dtime_s: number)
---@field get_staticdata? fun(self: Entity): string
---@field on_punch? fun(self: Entity, puncher: PlayerRef?, ...): boolean?
---@field on_rightclick? fun(self: Entity, clicker: PlayerRef)
---@field [string] any

---@class NodeTable
---@field name string
---@field param1? integer
---@field param2? integer

---Minimal node/item definition; custom fields are allowed.
---@class ItemDef
---@field paramtype2? string
---@field drawtype? string
---@field tiles? (string|table)[]
---@field inventory_image? string|table
---@field wield_image? string|table
---@field on_construct? fun(pos: ivector)
---@field after_place_node? fun(pos: ivector, ...): any
---@field on_destruct? fun(pos: ivector)
---@field on_rotate? false|fun(pos: ivector, node: NodeTable, user: PlayerRef?, mode: integer, new_param2: integer): boolean?
---@field [string] any

---@class SettingsRef
local SettingsRef = {}
---@param key string
---@param default? boolean
---@return boolean?
function SettingsRef:get_bool(key, default) end

---@class core
core = {}

-- Declared as members, not @field, so partial test stubs of `core` stay valid.
---@type table<string, ItemDef>
core.registered_items = {}
---@type table<string, ItemDef>
core.registered_nodes = {}
---@type SettingsRef
core.settings = nil

---@param modname string
---@return string
function core.get_modpath(modname) end
---@return string
function core.get_current_modname() end

---@param name string
---@param def table
function core.register_node(name, def) end
---@param name string
---@param def EntityDef
function core.register_entity(name, def) end
---@param name string
---@param overrides table
function core.override_item(name, overrides) end
---@param def {name: string, nodenames: string[], run_at_every_load?: boolean, action: fun(pos: ivector, node: NodeTable)}
function core.register_lbm(def) end

---@param pos vector
---@return MetaDataRef
function core.get_meta(pos) end
---@param pos vector
---@return NodeTable?
function core.get_node_or_nil(pos) end
---@param pos vector
---@param node NodeTable
function core.swap_node(pos, node) end
---@param pos vector
---@param name? string
---@return boolean
function core.is_protected(pos, name) end

---@param pos vector
---@param name string
---@param staticdata? string
---@return ObjectRef?
function core.add_entity(pos, name, staticdata) end
---@param pos vector
---@param radius number
---@return ObjectRef[]
function core.get_objects_inside_radius(pos, radius) end

---@param time number
---@param func fun(...)
---@param ... any
function core.after(time, func, ...) end

---@param level "none"|"error"|"warning"|"action"|"info"|"verbose"
---@param text string
---@overload fun(text: string)
function core.log(level, text) end
---@param pos vector
---@return string
function core.pos_to_string(pos) end
---@param value any
---@return string
function core.serialize(value) end
---@param str string
---@return any
function core.deserialize(str) end
---@param colorspec string|integer|table
---@return string?
function core.colorspec_to_colorstring(colorspec) end
---@param top string
---@param left string
---@param right string
---@return string
function core.inventorycube(top, left, right) end

---Optional global from the mesecons_mvps dependency.
---@class mesecon
---@field register_mvps_kill? fun(entity_name: string)
---@type mesecon?
mesecon = nil
