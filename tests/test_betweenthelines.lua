--[[--
Backwards-compatible entry point delegating to tests/run.lua.
--]]

local script_path = arg and arg[0] or "tests/test_betweenthelines.lua"
local plugin_dir = script_path:gsub("\\", "/"):gsub("/tests/[^/]+$", ""):gsub("^tests/[^/]+$", ".")
dofile(plugin_dir .. "/tests/run.lua")
