--[[--
Unified LuaJIT test runner for Between the Lines.

Run:
  luajit tests/run.lua
--]]

local script_path = arg and arg[0] or "tests/run.lua"
local plugin_dir = script_path:gsub("\\", "/"):gsub("/tests/[^/]+$", ""):gsub("^tests/[^/]+$", ".")
package.path = plugin_dir .. "/?.lua;" .. plugin_dir .. "/tests/?.lua;" .. package.path

local H = require("harness")
H.resetCounts()
H.installBlitbufferMock()

local suites = {
    "test_config",
    "test_layout",
    "test_renderer",
    "test_plugin",
    "test_benchmarks",
}

for i = 1, #suites do
    local fn = require(suites[i])
    fn(H, plugin_dir)
end

io.write(string.format("Results: %d passed, %d failed\n", H.passed, H.failed))
if H.failed > 0 then
    os.exit(1)
end
