--[[--
Configuration defaults, presets, validation, and line colors for Between the Lines.

Line colors are returned in logical day-space (0 = black ink, 255 = white page).
For Night Mode, logical values are computed as `255 - desired_screen_val` so
both hardware inversion (`Screen.night_mode` with `bb:getInverse() == 0`) and
software inversion (`bb:getInverse() == 1`) display the exact same subtle lines
on screen while keeping white text at 100% contrast.

@module lines_config
--]]

local floor = math.floor
local min = math.min

local LinesConfig = {}

LinesConfig.LINE_MODES = { "uniform", "per_line", "hybrid" }
LinesConfig.LINE_STYLES = { "solid", "dotted", "dashed", "double" }
LinesConfig.GRID_PATTERNS = { "rules", "graph", "dot_grid" }
LinesConfig.LINE_REACHES = { "screen_inset", "text_width", "line_length", "edge_to_edge" }
LinesConfig.UNIFORM_ANCHORS = { "per_page", "fixed" }
LinesConfig.FOOTER_MODES = { "above_footer", "behind_footer" }
LinesConfig.TWO_PAGE_MODES = { "split", "continuous" }
LinesConfig.NIGHT_MODES = { "adapt", "disable" }
LinesConfig.COLOR_TINTS = { "neutral", "notebook_blue", "warm_sepia", "custom" }
LinesConfig.MARGIN_RULES = { "off", "left", "right", "both" }
LinesConfig.MARGIN_RULE_TINTS = { "match_lines", "red" }

LinesConfig.PRESET_ORDER = {
    "classic_ruled",
    "notebook_page",
    "text_tracker",
    "dotted_notebook",
    "dashed_guide",
    "bold_lines",
    "graph_paper",
    "dot_journal",
}

LinesConfig.DEFAULTS = {
    enabled = true,
    preset = "classic_ruled",

    -- Ruled lines
    line_mode = "uniform",          -- "uniform" | "per_line" | "hybrid"
    line_style = "solid",           -- "solid" | "dotted" | "dashed" | "double"
    grid_pattern = "rules",         -- "rules" | "graph" | "dot_grid" (uniform/hybrid only)
    line_reach = "screen_inset",    -- "screen_inset" | "text_width" | "edge_to_edge"
    line_inset = 24,                -- scaled px from left/right screen edge ("screen_inset")
    line_v_inset = 18,              -- scaled px top/bottom margin for uniform grid
    line_v_offset = 0,              -- scaled px vertical nudge from baseline (-16..16)
    line_thickness = 1,             -- 1 or 2 px
    line_darkness = 25,             -- 5..85% darkness
    body_text_only = false,         -- exclude headings/drop caps/footnotes in per-line & hybrid modes
    hybrid_max_gap_lines = 3,       -- 0..10 (0 = unlimited) max blank rules filled in a gap

    -- Layout & smart behavior
    uniform_anchor = "per_page",    -- "per_page" | "fixed"
    footer_mode = "above_footer",   -- "above_footer" | "behind_footer"
    two_page_mode = "split",        -- "split" | "continuous"
    hide_on_images = true,          -- auto-hide lines on covers / image-heavy pages
    image_hide_threshold = 35,      -- 15..85% drawn image coverage
    hide_on_chapter_start = false,  -- hide on chapter-opening pages (page mode only)
    hide_on_toc_pages = false,      -- hide on link-heavy table-of-contents pages (opt-in)
    hide_under_highlights = false,  -- cut rules around saved and temporary highlights

    -- Display modes
    night_mode_behavior = "adapt",  -- "adapt" | "disable"
    night_darkness_custom = false,  -- use separate darkness in Night Mode
    night_line_darkness = 25,       -- 5..85% darkness in Night Mode
    line_tint = "neutral",          -- "neutral" | "notebook_blue" | "warm_sepia" | "custom"
    custom_tint_hex = "#4A6FA5",    -- #RRGGBB for line_tint == "custom"

    -- Margin rule (F6)
    margin_rule = "off",            -- "off" | "left" | "right" | "both"
    margin_rule_gap = 8,            -- 0..60 scaled px from text column edge
    margin_rule_darkness = 40,      -- 5..85% darkness
    margin_rule_tint = "match_lines", -- "match_lines" | "red"

    -- Alternating shaded bands (F8)
    alternate_bands = false,        -- shade every second ruled line band
    band_darkness = 8,              -- 3..40% darkness

    -- Reading ruler (F9)
    ruler_enabled = false,          -- highlight a single active reading line
    ruler_darkness = 12,            -- 5..40% darkness
    ruler_auto_turn = false,        -- turn page automatically at top/bottom line
}

LinesConfig.PRESET_KEYS = {
    "line_mode",
    "line_style",
    "grid_pattern",
    "line_reach",
    "line_inset",
    "line_thickness",
    "line_darkness",
    "line_tint",
    "custom_tint_hex",
    "margin_rule",
    "margin_rule_gap",
    "margin_rule_darkness",
    "margin_rule_tint",
    "alternate_bands",
    "band_darkness",
    "body_text_only",
    "hybrid_max_gap_lines",
}

LinesConfig.PRESET_KEY_SET = {}
for i = 1, #LinesConfig.PRESET_KEYS do
    LinesConfig.PRESET_KEY_SET[LinesConfig.PRESET_KEYS[i]] = true
end

LinesConfig.LAYOUT_KEYS = {
    two_page_mode = true,
    footer_mode = true,
    line_mode = true,
    grid_pattern = true,
    uniform_anchor = true,
    body_text_only = true,
}

LinesConfig.PRESETS = {
    classic_ruled = {
        line_mode = "uniform",
        line_style = "solid",
        grid_pattern = "rules",
        line_reach = "screen_inset",
        line_inset = 24,
        line_thickness = 1,
        line_darkness = 25,
        line_tint = "neutral",
    },
    notebook_page = {
        line_mode = "hybrid",
        line_style = "solid",
        grid_pattern = "rules",
        line_reach = "screen_inset",
        line_inset = 24,
        line_thickness = 1,
        line_darkness = 25,
        line_tint = "neutral",
    },
    text_tracker = {
        line_mode = "per_line",
        line_style = "solid",
        grid_pattern = "rules",
        line_reach = "text_width",
        line_thickness = 1,
        line_darkness = 25,
        line_tint = "neutral",
    },
    dotted_notebook = {
        line_mode = "uniform",
        line_style = "dotted",
        grid_pattern = "rules",
        line_reach = "screen_inset",
        line_inset = 24,
        line_thickness = 1,
        line_darkness = 32,
        line_tint = "neutral",
    },
    dashed_guide = {
        line_mode = "per_line",
        line_style = "dashed",
        grid_pattern = "rules",
        line_reach = "text_width",
        line_thickness = 1,
        line_darkness = 28,
        line_tint = "neutral",
    },
    bold_lines = {
        line_mode = "uniform",
        line_style = "solid",
        grid_pattern = "rules",
        line_reach = "screen_inset",
        line_inset = 20,
        line_thickness = 2,
        line_darkness = 45,
        line_tint = "neutral",
    },
    graph_paper = {
        line_mode = "uniform",
        line_style = "solid",
        grid_pattern = "graph",
        line_reach = "screen_inset",
        line_inset = 24,
        line_thickness = 1,
        line_darkness = 20,
        line_tint = "notebook_blue",
    },
    dot_journal = {
        line_mode = "uniform",
        line_style = "solid",
        grid_pattern = "dot_grid",
        line_reach = "screen_inset",
        line_inset = 24,
        line_thickness = 1,
        line_darkness = 35,
        line_tint = "neutral",
    },
}

local function makeSet(list)
    local s = {}
    for i = 1, #list do
        s[list[i]] = true
    end
    return s
end

local VALID_SETS = {
    line_mode = makeSet(LinesConfig.LINE_MODES),
    line_style = makeSet(LinesConfig.LINE_STYLES),
    grid_pattern = makeSet(LinesConfig.GRID_PATTERNS),
    line_reach = makeSet(LinesConfig.LINE_REACHES),
    uniform_anchor = makeSet(LinesConfig.UNIFORM_ANCHORS),
    footer_mode = makeSet(LinesConfig.FOOTER_MODES),
    two_page_mode = makeSet(LinesConfig.TWO_PAGE_MODES),
    night_mode_behavior = makeSet(LinesConfig.NIGHT_MODES),
    line_tint = makeSet(LinesConfig.COLOR_TINTS),
    margin_rule = makeSet(LinesConfig.MARGIN_RULES),
    margin_rule_tint = makeSet(LinesConfig.MARGIN_RULE_TINTS),
    preset = makeSet(LinesConfig.PRESET_ORDER),
}
VALID_SETS.preset.custom = true

LinesConfig.NUMERIC_BOUNDS = {
    line_inset = { 0, 140 },
    line_v_inset = { 0, 120 },
    line_v_offset = { -16, 16 },
    line_thickness = { 1, 2 },
    line_darkness = { 5, 85 },
    night_line_darkness = { 5, 85 },
    hybrid_max_gap_lines = { 0, 10 },
    margin_rule_gap = { 0, 60 },
    margin_rule_darkness = { 5, 85 },
    band_darkness = { 3, 40 },
    ruler_darkness = { 5, 40 },
    image_hide_threshold = { 15, 85 },
}

LinesConfig.VALIDATORS = {
    custom_tint_hex = function(v, fallback)
        if type(v) == "string" then
            local trimmed = v:match("^%s*(.-)%s*$")
            if trimmed:match("^#%x%x%x%x%x%x$") then
                return trimmed:upper()
            end
        end
        return fallback
    end,
}

local function clampInt(val, lo, hi, fallback)
    local n = tonumber(val)
    if not n or n ~= n then
        return fallback
    end
    n = floor(n + 0.5)
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function clampByte(v)
    v = floor(v + 0.5)
    if v < 0 then return 0 end
    if v > 255 then return 255 end
    return v
end

function LinesConfig.merge(base, overrides)
    local out = {}
    if type(base) == "table" then
        for k, v in pairs(base) do
            out[k] = v
        end
    end
    if type(overrides) == "table" then
        for k, v in pairs(overrides) do
            if v ~= nil then
                out[k] = v
            end
        end
    end
    return out
end

function LinesConfig.diff(global_cfg, overrides)
    local out = {}
    if type(overrides) ~= "table" then
        return out
    end
    for k, v in pairs(overrides) do
        if LinesConfig.DEFAULTS[k] ~= nil and v ~= nil then
            if type(global_cfg) ~= "table" or global_cfg[k] ~= v then
                out[k] = v
            end
        end
    end
    return out
end

function LinesConfig.sanitizePresetName(raw)
    if type(raw) ~= "string" then
        return nil
    end
    local name = raw:match("^%s*(.-)%s*$")
    if name == "" then
        return nil
    end
    if #name > 40 then
        name = name:sub(1, 40):match("^(.-)%s*$")
    end
    return name ~= "" and name or nil
end

function LinesConfig.dedupePresetName(name, existing)
    if not existing or not existing[name] then
        return name
    end
    local idx = 2
    while true do
        local suffix = " (" .. idx .. ")"
        local base = name
        if #base + #suffix > 40 then
            base = base:sub(1, 40 - #suffix):match("^(.-)%s*$")
        end
        local cand = base .. suffix
        if not existing[cand] then
            return cand
        end
        idx = idx + 1
    end
end

function LinesConfig.extractPreset(cfg)
    local norm = LinesConfig.normalize(cfg)
    local out = {}
    for i = 1, #LinesConfig.PRESET_KEYS do
        local k = LinesConfig.PRESET_KEYS[i]
        out[k] = norm[k]
    end
    return out
end

function LinesConfig.normalizePresetData(raw)
    if type(raw) ~= "table" then
        return nil
    end
    local norm = LinesConfig.normalize(raw)
    local out = {}
    for i = 1, #LinesConfig.PRESET_KEYS do
        local k = LinesConfig.PRESET_KEYS[i]
        if raw[k] ~= nil then
            out[k] = norm[k]
        end
    end
    if next(out) == nil then
        return nil
    end
    return out
end

function LinesConfig.normalize(saved, extra_preset_names)
    local cfg = {}
    local src = type(saved) == "table" and saved or {}
    local extra_set = nil
    if type(extra_preset_names) == "table" then
        extra_set = {}
        for k, v in pairs(extra_preset_names) do
            if type(k) == "number" and type(v) == "string" then
                extra_set[v] = true
            elseif type(k) == "string" and v then
                extra_set[k] = true
            end
        end
    end
    for k, default_val in pairs(LinesConfig.DEFAULTS) do
        local v = src[k]
        if type(default_val) == "boolean" then
            if v == nil then
                cfg[k] = default_val
            else
                cfg[k] = v and true or false
            end
        elseif k == "preset" then
            if VALID_SETS.preset[v] or (extra_set and extra_set[v]) then
                cfg[k] = v
            elseif v ~= nil then
                cfg[k] = "custom"
            else
                cfg[k] = default_val
            end
        elseif VALID_SETS[k] then
            cfg[k] = VALID_SETS[k][v] and v or default_val
        elseif LinesConfig.NUMERIC_BOUNDS[k] then
            local b = LinesConfig.NUMERIC_BOUNDS[k]
            cfg[k] = clampInt(v, b[1], b[2], default_val)
        elseif LinesConfig.VALIDATORS[k] then
            cfg[k] = LinesConfig.VALIDATORS[k](v, default_val)
        else
            cfg[k] = v ~= nil and v or default_val
        end
    end
    return cfg
end

function LinesConfig.applyPreset(cfg, preset_name)
    local p = LinesConfig.PRESETS[preset_name]
    if not p then
        return cfg
    end
    for k, v in pairs(p) do
        cfg[k] = v
    end
    cfg.preset = preset_name
    return cfg
end

local function parseHexRGB(hex)
    if type(hex) ~= "string" then
        return 74, 111, 165
    end
    local r, g, b = hex:match("^#(%x%x)(%x%x)(%x%x)$")
    if not r then
        return 74, 111, 165
    end
    return tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
end

--- Resolve a single role color `{ r, g, b, g8, is_color }` for a given darkness
-- percentage (0..100) and tint name.
function LinesConfig.resolveRoleColor(darkness_pct, tint_name, is_night, use_color, custom_hex)
    local tint = use_color and tint_name or "neutral"
    local is_color = (tint ~= "neutral")
    local pct = (darkness_pct or 25) / 100

    local function makeColor(r, g, b)
        r, g, b = clampByte(r), clampByte(g), clampByte(b)
        local g8 = clampByte(0.299 * r + 0.587 * g + 0.114 * b)
        return { r = r, g = g, b = b, g8 = g8, is_color = is_color }
    end

    if not is_night then
        local base = 255 * (1.0 - pct)
        if tint == "custom" then
            local hr, hg, hb = parseHexRGB(custom_hex)
            local dr, dg, db = 255 - hr, 255 - hg, 255 - hb
            local luma_drop = 0.299 * dr + 0.587 * dg + 0.114 * db
            local target_drop = 255 * pct
            local scale
            if luma_drop < 1 then
                return makeColor(base, base, base)
            else
                -- Start from the 50%-darkness reference scaling, then gently
                -- keep luminance within ±10% of the neutral rule while preserving hue.
                scale = (darkness_pct or 25) / 50
                local raw_drop = luma_drop * scale
                if raw_drop > target_drop * 1.10 or raw_drop < target_drop * 0.90 then
                    scale = target_drop / luma_drop
                end
            end
            return makeColor(255 - dr * scale, 255 - dg * scale, 255 - db * scale)
        elseif tint == "notebook_blue" then
            return makeColor(base * 0.84, base * 0.92, min(255, base * 1.06 + 14))
        elseif tint == "warm_sepia" then
            return makeColor(min(255, base * 1.04 + 6), base * 0.95, base * 0.82)
        elseif tint == "red" then
            return makeColor(min(255, base * 1.15 + 32), base * 0.72, base * 0.72)
        end
        return makeColor(base, base, base)
    end

    -- Night mode: screen displays `255 - logical`.
    -- Map darkness 5..85% onto subtle muted gray lines (~20..120 on screen).
    local scr = 14 + pct * 125
    if tint == "custom" then
        local hr, hg, hb = parseHexRGB(custom_hex)
        local m = math.max(hr, hg, hb)
        local luma = 0.299 * hr + 0.587 * hg + 0.114 * hb
        if m < 1 or luma < 1 then
            return makeColor(255 - scr, 255 - scr, 255 - scr)
        end
        local scale = min(255 / m, scr / luma)
        return makeColor(255 - hr * scale, 255 - hg * scale, 255 - hb * scale)
    elseif tint == "notebook_blue" then
        return makeColor(255 - scr * 0.78, 255 - scr * 0.94, 255 - scr * 1.18)
    elseif tint == "warm_sepia" then
        return makeColor(255 - scr * 1.12, 255 - scr * 0.96, 255 - scr * 0.76)
    elseif tint == "red" then
        return makeColor(255 - scr * 1.30, 255 - scr * 0.72, 255 - scr * 0.72)
    end
    return makeColor(255 - scr, 255 - scr, 255 - scr)
end

--- Resolve logical ruled-line color `{ r, g, b, g8, is_color }`.
function LinesConfig.resolveLineColor(cfg, is_night, use_color)
    local dark = (is_night and cfg.night_darkness_custom)
        and cfg.night_line_darkness or cfg.line_darkness
    return LinesConfig.resolveRoleColor(dark, cfg.line_tint, is_night, use_color, cfg.custom_tint_hex)
end

--- Resolve role color table `{ rule, margin, band, ruler }` for drawItems().
function LinesConfig.resolveColors(cfg, is_night, use_color)
    local rule_dark = (is_night and cfg.night_darkness_custom)
        and cfg.night_line_darkness or cfg.line_darkness
    local rule = LinesConfig.resolveRoleColor(rule_dark, cfg.line_tint, is_night, use_color, cfg.custom_tint_hex)
    local margin_tint = (cfg.margin_rule_tint == "red") and "red" or cfg.line_tint
    local margin = LinesConfig.resolveRoleColor(
        cfg.margin_rule_darkness or cfg.line_darkness, margin_tint, is_night, use_color, cfg.custom_tint_hex
    )
    local band = LinesConfig.resolveRoleColor(
        cfg.band_darkness or 8, cfg.line_tint, is_night, use_color, cfg.custom_tint_hex
    )
    local ruler = LinesConfig.resolveRoleColor(
        cfg.ruler_darkness or 12, cfg.line_tint, is_night, use_color, cfg.custom_tint_hex
    )
    return {
        rule = rule,
        margin = margin,
        band = band,
        ruler = ruler,
    }
end

return LinesConfig
