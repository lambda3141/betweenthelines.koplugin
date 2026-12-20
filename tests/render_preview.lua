--[[--
Helper invoked by tests/generate_previews.py to run the real Between the Lines
LuaJIT modules (`lines_config`, `lines_layout`, `lines_renderer`) on a raw
RGB24 page image and output the rendered RGB24 bytes.
--]]

local ffi = require("ffi")

local script_path = arg[0]:gsub("\\", "/")
local plugin_dir = script_path:gsub("/tests/[^/]+$", ""):gsub("^tests/[^/]+$", ".")
package.path = plugin_dir .. "/?.lua;" .. package.path

local TYPE_BBRGB24 = 5
package.preload["ffi/blitbuffer"] = function()
    return {
        TYPE_BB4 = 0,
        TYPE_BB8 = 2,
        TYPE_BB8A = 3,
        TYPE_BBRGB16 = 4,
        TYPE_BBRGB24 = TYPE_BBRGB24,
        TYPE_BBRGB32 = 6,
        Color8 = function(a) return { a = a } end,
        Color8A = function(a, al) return { a = a, alpha = al } end,
        ColorRGB24 = function(r, g, b) return { r = r, g = g, b = b } end,
        ColorRGB32 = function(r, g, b, al) return { r = r, g = g, b = b, alpha = al } end,
    }
end

local LinesConfig = require("lines_config")
local LinesLayout = require("lines_layout")
local LinesRenderer = require("lines_renderer")

local in_path = assert(arg[1])
local out_path = assert(arg[2])
local W = assert(tonumber(arg[3]))
local H = assert(tonumber(arg[4]))
local case_name = assert(arg[5])
local boxes_path = arg[6]

local f = assert(io.open(in_path, "rb"))
local raw_str = f:read("*a")
f:close()

local data = ffi.new("uint8_t[?]", W * H * 3)
ffi.copy(data, raw_str, W * H * 3)

local bb = {
    w = W, h = H, stride = W * 3, data = data,
    getType = function() return TYPE_BBRGB24 end,
    getRotation = function() return 0 end,
    getInverse = function() return 0 end,
    isRGB = function() return true end,
    getWidth = function() return W end,
    getHeight = function() return H end,
}

local raw_boxes = {}
if boxes_path and boxes_path ~= "" then
    local bf = io.open(boxes_path, "r")
    if bf then
        for line in bf:lines() do
            local x0, y0, x1, y1 = line:match("(%-?%d+)%s+(%-?%d+)%s+(%-?%d+)%s+(%-?%d+)")
            if x0 then
                raw_boxes[#raw_boxes + 1] = {
                    x0 = tonumber(x0), y0 = tonumber(y0),
                    x1 = tonumber(x1), y1 = tonumber(y1),
                }
            end
        end
        bf:close()
    end
end

local cfg = LinesConfig.normalize(nil)
local is_night = false
local use_color = false
local visible_pages = 1
local margins = { left = 48, right = 48, top = 46, bottom = 52 }
local footer_h = 32
local scale = 1.0
local ruler_idx = 4

if case_name == "solid_per_line" then
    cfg.line_mode = "per_line"
    cfg.line_style = "solid"
    cfg.line_reach = "screen_inset"
    cfg.line_inset = 26
    cfg.line_darkness = 26
elseif case_name == "dotted_uniform" then
    cfg.line_mode = "uniform"
    cfg.line_style = "dotted"
    cfg.line_reach = "screen_inset"
    cfg.line_inset = 26
    cfg.line_darkness = 34
elseif case_name == "dashed_text_width" then
    cfg.line_mode = "per_line"
    cfg.line_style = "dashed"
    cfg.line_reach = "text_width"
    cfg.line_darkness = 30
elseif case_name == "hybrid_chapter_end" then
    cfg.line_mode = "hybrid"
    cfg.line_style = "solid"
    cfg.line_reach = "screen_inset"
    cfg.line_inset = 24
    cfg.line_darkness = 25
    cfg.body_text_only = false
elseif case_name == "graph_paper" then
    LinesConfig.applyPreset(cfg, "graph_paper")
    cfg.line_darkness = 22
    use_color = true
elseif case_name == "dot_grid" then
    LinesConfig.applyPreset(cfg, "dot_journal")
    cfg.line_darkness = 36
elseif case_name == "margin_red" then
    cfg.line_mode = "hybrid"
    cfg.line_style = "solid"
    cfg.line_reach = "screen_inset"
    cfg.line_inset = 20
    cfg.line_darkness = 22
    cfg.line_tint = "notebook_blue"
    cfg.margin_rule = "left"
    cfg.margin_rule_gap = 10
    cfg.margin_rule_darkness = 42
    cfg.margin_rule_tint = "red"
    use_color = true
elseif case_name == "alternate_bands" then
    cfg.line_mode = "uniform"
    cfg.line_style = "solid"
    cfg.line_reach = "screen_inset"
    cfg.line_inset = 24
    cfg.line_darkness = 20
    cfg.alternate_bands = true
    cfg.band_darkness = 9
elseif case_name == "double_and_ruler" then
    cfg.line_mode = "per_line"
    cfg.line_style = "double"
    cfg.line_reach = "text_width"
    cfg.line_darkness = 24
    cfg.ruler_enabled = true
    cfg.ruler_darkness = 13
    ruler_idx = 5
elseif case_name == "night_mode" then
    cfg.line_mode = "per_line"
    cfg.line_style = "solid"
    cfg.line_reach = "screen_inset"
    cfg.line_inset = 26
    cfg.line_darkness = 30
    is_night = true
elseif case_name == "notebook_blue" then
    cfg.line_mode = "uniform"
    cfg.line_style = "solid"
    cfg.line_reach = "screen_inset"
    cfg.line_inset = 24
    cfg.line_darkness = 24
    cfg.line_tint = "notebook_blue"
    use_color = true
elseif case_name == "warm_sepia" then
    cfg.line_mode = "per_line"
    cfg.line_style = "solid"
    cfg.line_reach = "text_width"
    cfg.line_darkness = 28
    cfg.line_tint = "warm_sepia"
    use_color = true
elseif case_name == "two_page_spread" then
    cfg.line_mode = "uniform"
    cfg.line_style = "solid"
    cfg.line_reach = "screen_inset"
    cfg.line_inset = 24
    cfg.line_darkness = 24
    cfg.two_page_mode = "split"
    visible_pages = 2
    margins = { left = 40, right = 40, top = 42, bottom = 46 }
end

local cols = LinesLayout.computeColumns({
    screen_w = W, screen_h = H,
    margins = margins,
    header_h = 0, footer_h = footer_h, footer_visible = true,
    visible_pages = visible_pages, cfg = cfg, scale = scale,
})
local clustered = LinesLayout.clusterLinesByColumn(raw_boxes, cols)
local book_rhythm = LinesLayout.updateBookRhythm(nil, "p:1", clustered, 26, 0)
local measured = LinesLayout.measureTextColumns(nil, clustered, book_rhythm.modal_h)
LinesLayout.applyMeasuredColumns(cols, measured)

local step_y = book_rhythm.step_y or 26
local lines = LinesLayout.computeRuledLines({
    cols = cols, cfg = cfg, scale = scale,
    font_size_px = 18, line_spacing_pct = 115,
    clustered_by_col = clustered,
    cached_rhythm = book_rhythm,
    img_coverage = 0,
})

local items = {}
local band_items = LinesLayout.computeAlternateBands(cols, lines, step_y, cfg, scale)
for i = 1, #band_items do items[#items + 1] = band_items[i] end
local rule_items = LinesLayout.applyGridPattern(cols, lines, step_y, cfg, scale)
for i = 1, #rule_items do items[#items + 1] = rule_items[i] end
local margin_items = LinesLayout.computeMarginRules(cols, lines, cfg, scale)
for i = 1, #margin_items do items[#items + 1] = margin_items[i] end
if cfg.ruler_enabled then
    local rb = LinesLayout.computeRulerBand(cols, clustered, ruler_idx, cfg, scale, book_rhythm.modal_h)
    if rb then items[#items + 1] = rb end
end

local colors = LinesConfig.resolveColors(cfg, is_night, use_color)
LinesRenderer.drawItems(bb, items, colors, cfg, scale)

if is_night then
    for i = 0, W * H * 3 - 1 do
        data[i] = 255 - data[i]
    end
end

local of = assert(io.open(out_path, "wb"))
of:write(ffi.string(data, W * H * 3))
of:close()
