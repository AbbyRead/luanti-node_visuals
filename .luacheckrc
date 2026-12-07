std = "luajit"
max_line_length = 120

-- Defined by init.lua.
globals = { "node_visuals" }

read_globals = {
    "core",
    "ItemStack",
    "mesecon",
}

-- Type definition files: long annotation lines, stub bodies that declare
-- (and so "set") engine globals and never use their own locals.
files["lua_ls/*.d.lua"] = {
    max_line_length = false,
    ignore = { "111", "112", "121", "122", "212", "241" },
}
