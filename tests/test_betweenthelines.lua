--[[--
Comprehensive LuaJIT unit test suite and benchmark for Between the Lines.

Run:
  luajit betweenthelines.koplugin/tests/test_betweenthelines.lua
--]]

local ffi = require("ffi")

local script_path = arg and arg[0] or "betweenthelines.koplugin/tests/test_betweenthelines.lua"
local plugin_dir = script_path:gsub("\\", "/"):gsub("/tests/[^/]+$", ""):gsub("^tests/[^/]+$", ".")
package.path = plugin_dir .. "/?.lua;" .. package.path

local TYPE_BB8 = 2
local TYPE_BB8A = 3
local TYPE_BBRGB24 = 5
local TYPE_BBRGB32 = 6

local function makeColor8(a)
    return {
        a = a,
        getColor8 = function(self) return self end,
        getR = function(self) return self.a end,
        getG = function(self) return self.a end,
        getB = function(self) return self.a end,
        getAlpha = function() return 255 end,
    }
end

local function makeColor8A(a, alpha)
    return {
        a = a,
        alpha = alpha or 255,
        getColor8 = function(self) return makeColor8(self.a) end,
        getAlpha = function(self) return self.alpha end,
    }
end

local function makeColorRGB(r, g, b, alpha)
    return {
        r = r, g = g, b = b, alpha = alpha or 255,
        getR = function(self) return self.r end,
        getG = function(self) return self.g end,
        getB = function(self) return self.b end,
        getAlpha = function(self) return self.alpha end,
        getColor8 = function(self)
            return makeColor8(math.floor((77 * self.r + 150 * self.g + 29 * self.b + 128) / 256))
        end,
    }
end

local MockBB = {}
MockBB.__index = MockBB

local function newMockBB(lw, lh, bbtype, rot, inv)
    rot = rot or 0
    inv = inv or 0
    local pw, ph = lw, lh
    if rot == 1 or rot == 3 then
        pw, ph = lh, lw
    end
    local bpp = 1
    if bbtype == TYPE_BB8A then bpp = 2
    elseif bbtype == TYPE_BBRGB24 then bpp = 3
    elseif bbtype == TYPE_BBRGB32 then bpp = 4
    end
    local stride = pw * bpp
    local data = ffi.new("uint8_t[?]", stride * ph)
    local fill_val = (inv == 1) and 0 or 255
    ffi.fill(data, stride * ph, fill_val)
    if bbtype == TYPE_BBRGB32 or bbtype == TYPE_BB8A then
        for i = 0, pw * ph - 1 do
            data[i * bpp + (bpp - 1)] = 255
        end
    end
    return setmetatable({
        w = pw, h = ph, stride = stride, bpp = bpp, data = data,
        _type = bbtype, _rot = rot, _inv = inv,
    }, MockBB)
end

function MockBB:getType() return self._type end
function MockBB:getRotation() return self._rot end
function MockBB:getInverse() return self._inv end
function MockBB:isRGB() return self._type == TYPE_BBRGB24 or self._type == TYPE_BBRGB32 end
function MockBB:getWidth() return (self._rot == 1 or self._rot == 3) and self.h or self.w end
function MockBB:getHeight() return (self._rot == 1 or self._rot == 3) and self.w or self.h end

function MockBB:_phys(x, y)
    if self._rot == 0 then return x, y
    elseif self._rot == 1 then return self.w - y - 1, x
    elseif self._rot == 2 then return self.w - x - 1, self.h - y - 1
    else return y, self.h - x - 1
    end
end

function MockBB:getPixel(x, y)
    local px, py = self:_phys(x, y)
    local idx = py * self.stride + px * self.bpp
    local function maybeInv(v) return self._inv == 1 and (255 - v) or v end
    if self._type == TYPE_BB8 then
        return makeColor8(maybeInv(self.data[idx]))
    elseif self._type == TYPE_BB8A then
        return makeColor8A(maybeInv(self.data[idx]), self.data[idx + 1])
    else
        return makeColorRGB(
            maybeInv(self.data[idx]),
            maybeInv(self.data[idx + 1]),
            maybeInv(self.data[idx + 2]),
            self._type == TYPE_BBRGB32 and self.data[idx + 3] or 255
        )
    end
end

function MockBB:setPixel(x, y, c)
    local px, py = self:_phys(x, y)
    local idx = py * self.stride + px * self.bpp
    local function maybeInv(v) return self._inv == 1 and (255 - v) or v end
    if self._type == TYPE_BB8 then
        self.data[idx] = maybeInv(c:getColor8().a)
    elseif self._type == TYPE_BB8A then
        self.data[idx] = maybeInv(c:getColor8().a)
        self.data[idx + 1] = c:getAlpha()
    else
        self.data[idx] = maybeInv(c:getR())
        self.data[idx + 1] = maybeInv(c:getG())
        self.data[idx + 2] = maybeInv(c:getB())
    end
end

function MockBB:getDisplayedGray(x, y, is_hw_night)
    local px, py = self:_phys(x, y)
    local idx = py * self.stride + px * self.bpp
    local raw = self.data[idx]
    if is_hw_night and self._inv == 0 then
        return 255 - raw
    end
    return raw
end

package.preload["ffi/blitbuffer"] = function()
    return {
        TYPE_BB8 = TYPE_BB8,
        TYPE_BB8A = TYPE_BB8A,
        TYPE_BBRGB24 = TYPE_BBRGB24,
        TYPE_BBRGB32 = TYPE_BBRGB32,
        Color8 = makeColor8,
        Color8A = makeColor8A,
        ColorRGB24 = makeColorRGB,
        ColorRGB32 = makeColorRGB,
    }
end

local passed, failed = 0, 0
local function check(cond, msg)
    if cond then passed = passed + 1
    else failed = failed + 1; io.stderr:write("FAIL: " .. tostring(msg) .. "\n") end
end
local function checkEq(a, b, msg)
    if a == b then passed = passed + 1
    else failed = failed + 1; io.stderr:write(string.format("FAIL: %s (got %s, expected %s)\n", tostring(msg), tostring(a), tostring(b))) end
end
local function checkNear(a, b, tol, msg)
    if math.abs(a - b) <= tol then passed = passed + 1
    else failed = failed + 1; io.stderr:write(string.format("FAIL: %s (got %s, expected %s +/- %s)\n", tostring(msg), tostring(a), tostring(b), tostring(tol))) end
end

-- ============================================================================
-- 1. LinesConfig tests
-- ============================================================================

local LinesConfig = require("lines_config")
local LinesLayout = require("lines_layout")
local LinesRenderer = require("lines_renderer")

do
    local cfg = LinesConfig.normalize(nil)
    checkEq(cfg.enabled, true, "default enabled")
    checkEq(cfg.line_mode, "uniform", "default line_mode")
    checkEq(cfg.line_style, "solid", "default line_style")
    checkEq(cfg.line_reach, "screen_inset", "default line_reach")
    checkEq(cfg.footer_mode, "above_footer", "default footer_mode")
    checkEq(cfg.night_mode_behavior, "adapt", "default night_mode_behavior")

    -- Unknown keys are dropped and invalid values clamped or defaulted
    local messy = LinesConfig.normalize({
        unknown_future_key = 42,
        another_unknown = true,
        line_mode = "bogus",
        line_inset = 9999,
        line_v_offset = -999,
        line_darkness = 1,
        enabled = false,
    })
    checkEq(messy.enabled, false, "boolean false preserved")
    checkEq(messy.line_mode, "uniform", "invalid enum fallback")
    checkEq(messy.line_inset, 140, "upper clamp line_inset")
    checkEq(messy.line_v_offset, -16, "lower clamp line_v_offset")
    checkEq(messy.line_darkness, 5, "lower clamp line_darkness")
    checkEq(messy.unknown_future_key, nil, "unknown keys are dropped")

    LinesConfig.applyPreset(messy, "dotted_notebook")
    checkEq(messy.line_style, "dotted", "preset sets line_style")

    local day_c = LinesConfig.resolveLineColor(cfg, false, false)
    checkNear(day_c.g8, 191, 2, "day 25% darkness -> ~191 gray")
    checkEq(day_c.is_color, false, "neutral tint is not color")

    local night_c = LinesConfig.resolveLineColor(cfg, true, false)
    local scr_line = 255 - night_c.g8
    check(scr_line >= 35 and scr_line <= 55, "night 25% darkness -> subtle gray on black screen")

    cfg.line_tint = "notebook_blue"
    local blue_c = LinesConfig.resolveLineColor(cfg, false, true)
    checkEq(blue_c.is_color, true, "notebook_blue sets is_color")
    check(blue_c.b > blue_c.r, "notebook_blue is bluer than red")

    -- F11: separate Night Mode darkness
    local f11_cfg = LinesConfig.normalize({ line_darkness = 25, night_darkness_custom = false, night_line_darkness = 70 })
    local n_default = LinesConfig.resolveColors(f11_cfg, true, false).rule.g8
    local d_before = LinesConfig.resolveColors(f11_cfg, false, false).rule.g8
    f11_cfg.night_darkness_custom = true
    local n_custom = LinesConfig.resolveColors(f11_cfg, true, false).rule.g8
    local d_after = LinesConfig.resolveColors(f11_cfg, false, false).rule.g8
    checkEq(d_before, d_after, "F11: day color unaffected by night_darkness_custom")
    check(n_custom < n_default, "F11: higher night_line_darkness produces brighter night-mode screen rule (lower logical g8)")

    -- F12: custom hex validation, day/night hue preservation & brightness within ±15% of neutral
    local bad_hex = LinesConfig.normalize({ custom_tint_hex = "not-a-hex" })
    checkEq(bad_hex.custom_tint_hex, "#4A6FA5", "F12: invalid hex falls back to default")
    local lower_hex = LinesConfig.normalize({ custom_tint_hex = " #3b82f6 " })
    checkEq(lower_hex.custom_tint_hex, "#3B82F6", "F12: valid lowercase hex normalized to uppercase")
    local cust_cfg = LinesConfig.normalize({ line_tint = "custom", custom_tint_hex = "#4A6FA5", line_darkness = 30 })
    local neut_cfg = LinesConfig.normalize({ line_tint = "neutral", line_darkness = 30 })
    local cd = LinesConfig.resolveLineColor(cust_cfg, false, true)
    local nd = LinesConfig.resolveLineColor(neut_cfg, false, true)
    check(cd.b > cd.g and cd.g > cd.r, "F12: day custom hex preserves blue hue order (b > g > r)")
    check(math.abs(cd.g8 - nd.g8) <= nd.g8 * 0.15 + 1, "F12: day custom brightness within ±15% of neutral")
    local cn = LinesConfig.resolveLineColor(cust_cfg, true, true)
    local nn = LinesConfig.resolveLineColor(neut_cfg, true, true)
    local scr_cn_r, scr_cn_g, scr_cn_b = 255 - cn.r, 255 - cn.g, 255 - cn.b
    local scr_cn_l = 255 - cn.g8
    local scr_nn_l = 255 - nn.g8
    check(scr_cn_b > scr_cn_g and scr_cn_g > scr_cn_r, "F12: night custom hex preserves blue hue on screen")
    check(math.abs(scr_cn_l - scr_nn_l) <= scr_nn_l * 0.15 + 1, "F12: night custom brightness within ±15% of neutral")
    checkEq(LinesConfig.resolveLineColor(neut_cfg, false, true).g8, nd.g8, "F12: neutral tint unchanged")
end

-- ============================================================================
-- 2. LinesLayout tests
-- ============================================================================

do
    local cfg = LinesConfig.normalize(nil)
    local cols = LinesLayout.computeColumns({
        screen_w = 1000, screen_h = 1400,
        margins = { left = 70, right = 70, top = 60, bottom = 60 },
        header_h = 0, footer_h = 44, footer_visible = true,
        visible_pages = 1, cfg = cfg, scale = 1.0,
    })
    checkEq(#cols, 1, "single page returns 1 column")
    checkEq(cols[1].x0, 0, "column spans full width")
    checkEq(cols[1].x1, 1000, "column ends at screen_w")
    check(cols[1].y1 < 1400 - 44, "above_footer stops cleanly above footer")

    cfg.footer_mode = "behind_footer"
    local cols_beh = LinesLayout.computeColumns({
        screen_w = 1000, screen_h = 1400,
        margins = { left = 70, right = 70, top = 60, bottom = 60 },
        header_h = 0, footer_h = 44, footer_visible = true,
        visible_pages = 1, cfg = cfg, scale = 1.0,
    })
    checkEq(cols_beh[1].y1, 1400, "behind_footer spans full screen height")
    cfg.footer_mode = "above_footer"

    -- Two-page split
    local cols2 = LinesLayout.computeColumns({
        screen_w = 1600, screen_h = 1000,
        margins = { left = 50, right = 50, top = 40, bottom = 40 },
        header_h = 0, footer_h = 0, footer_visible = false,
        visible_pages = 2, cfg = cfg, scale = 1.0,
    })
    checkEq(#cols2, 2, "two-page split returns 2 columns")
    checkEq(cols2[1].x1, 800, "left column ends at mid_x")
    checkEq(cols2[2].x0, 800, "right column starts at mid_x")

    -- Line clustering & rhythm calibration
    local raw_boxes = {
        { x0 = 70, y0 = 90, x1 = 420, y1 = 128 },
        { x0 = 70, y0 = 180, x1 = 930, y1 = 206 },
        { x0 = 70, y0 = 216, x1 = 300, y1 = 242 },
        { x0 = 304, y0 = 217, x1 = 930, y1 = 242 }, -- inline span on same line
        { x0 = 70, y0 = 252, x1 = 930, y1 = 278 },
        { x0 = 70, y0 = 288, x1 = 600, y1 = 315 },
    }
    local clustered = LinesLayout.clusterLinesByColumn(raw_boxes, cols)
    checkEq(#clustered[1], 5, "inline spans merged into 5 unique lines")

    local step_y, anchor_y = LinesLayout.measureLineRhythm(clustered[1], 34)
    checkNear(step_y, 36.3, 0.5, "modal line step accurate")
    checkNear(anchor_y, 206 - 26 * 0.20, 0.2, "anchor_y at estimated baseline above box bottom")

    -- Reach options
    cfg.line_mode = "per_line"
    cfg.line_reach = "screen_inset"
    cfg.line_inset = 30
    local l_inset = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = clustered })
    checkEq(#l_inset, 5, "per_line emits 5 lines")
    checkEq(l_inset[1].x0, 30, "screen_inset x0")
    checkEq(l_inset[1].x1, 969, "screen_inset x1")

    cfg.line_reach = "text_width"
    local l_text = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = clustered })
    checkEq(l_text[1].x0, 70, "text_width matches left margin")
    checkEq(l_text[1].x1, 930, "text_width matches right margin")

    cfg.line_reach = "edge_to_edge"
    local l_edge = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = clustered })
    checkEq(l_edge[1].x0, 0, "edge_to_edge x0=0")
    checkEq(l_edge[1].x1, 999, "edge_to_edge x1=screen_w-1")

    -- Uniform grid fills page and aligns to measured body rhythm
    cfg.line_mode = "uniform"
    cfg.line_v_offset = 2
    local l_uni, rhythm = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        font_size_px = 30, line_spacing_pct = 100,
        clustered_by_col = clustered,
    })
    check(#l_uni > 30, "uniform grid fills page")
    check(rhythm ~= nil, "uniform returns rhythm")
    local expected_y = math.floor(anchor_y + 2 + 0.5)
    local aligned = false
    for i = 1, #l_uni do
        if l_uni[i].y == expected_y then aligned = true end
    end
    check(aligned, "uniform grid aligns dead-on to anchor_y + v_offset")

    -- B4: book-wide step_y requires >= 3 body lines per page, ignores irregular TOCs,
    -- and freezes at MIN_RHYTHM_SAMPLES (12).
    local br = LinesLayout.newBookRhythm()
    local short_page = { { { x0 = 70, y0 = 100, x1 = 500, y1 = 120 }, { x0 = 70, y0 = 150, x1 = 500, y1 = 170 } } }
    LinesLayout.updateBookRhythm(br, "p:1", short_page, 34)
    checkEq(br.samples, 0, "B4: 2-line page is ignored for calibration")
    checkEq(br.step_y, nil, "B4: step_y stays nil after 2-line page")

    -- Irregular TOC-like page (gaps 22, 31, 44, 52: no consistent peak >= 2)
    local toc_page = { {
        { x0 = 70, y0 = 100, x1 = 500, y1 = 120 },
        { x0 = 70, y0 = 122, x1 = 500, y1 = 142 },
        { x0 = 70, y0 = 153, x1 = 500, y1 = 173 },
        { x0 = 70, y0 = 197, x1 = 500, y1 = 217 },
        { x0 = 70, y0 = 249, x1 = 500, y1 = 269 },
    } }
    LinesLayout.updateBookRhythm(br, "p:2", toc_page, 34)
    checkEq(br.samples, 0, "B4: irregular TOC page does not pollute step histogram")

    -- Normal page with 14 body lines at step 36
    local normal_lines = {}
    for i = 0, 13 do
        normal_lines[#normal_lines + 1] = { x0 = 70, y0 = 100 + i * 36, x1 = 900, y1 = 126 + i * 36 }
    end
    LinesLayout.updateBookRhythm(br, "p:3", { normal_lines }, 34)
    checkNear(br.step_y, 36, 0.2, "B4: normal page sets accurate step_y=36")
    checkEq(br.frozen, true, "B4: rhythm freezes after >= 12 samples")

    -- B2: longest-run body anchor ignores heading; per_page vs fixed uniform anchoring
    local page_a = {
        { x0 = 70, y0 = 60, x1 = 420, y1 = 112 }, -- 52px tall heading (not body height)
        { x0 = 70, y0 = 192, x1 = 900, y1 = 218 }, -- body h=26 -> baseline = 218 - 5.2 = 212.8 (~213)
        { x0 = 70, y0 = 228, x1 = 900, y1 = 254 },
        { x0 = 70, y0 = 264, x1 = 900, y1 = 290 },
        { x0 = 70, y0 = 300, x1 = 900, y1 = 326 },
        { x0 = 70, y0 = 336, x1 = 900, y1 = 362 },
    }
    local page_b = {
        { x0 = 70, y0 = 204, x1 = 900, y1 = 230 }, -- shifted +12px -> baseline ~225
        { x0 = 70, y0 = 240, x1 = 900, y1 = 266 },
        { x0 = 70, y0 = 276, x1 = 900, y1 = 302 },
        { x0 = 70, y0 = 312, x1 = 900, y1 = 338 },
    }
    cfg.line_mode = "uniform"
    cfg.line_v_offset = 0
    cfg.uniform_anchor = "per_page"
    local la = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        clustered_by_col = { page_a }, cached_rhythm = br,
    })
    local hit_213 = false
    for i = 1, #la do
        if math.abs(la[i].y - 213) <= 1 then hit_213 = true end
    end
    check(hit_213, "B2: heading ignored, grid passes through body baseline y=213 +/- 1")

    local lb = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        clustered_by_col = { page_b }, cached_rhythm = br,
    })
    local hit_225 = false
    for i = 1, #lb do
        if math.abs(lb[i].y - 225) <= 1 then hit_225 = true end
    end
    check(hit_225, "B2: per_page gives page B its own phase y=225 +/- 1")

    cfg.uniform_anchor = "fixed"
    local lb_fixed = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        clustered_by_col = { page_b }, cached_rhythm = br,
    })
    local la_fixed = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        clustered_by_col = { page_a }, cached_rhythm = br,
    })
    checkEq(la_fixed[1].y, lb_fixed[1].y, "B2: fixed mode keeps identical book-wide phase across pages")
    cfg.uniform_anchor = "per_page"

    -- F2: body_text_only excludes headings (2x) and footnotes (0.7x)
    local mixed_page = {
        { x0 = 70, y0 = 60, x1 = 420, y1 = 112 },  -- heading h=52 (2x)
        { x0 = 70, y0 = 150, x1 = 900, y1 = 176 }, -- body h=26
        { x0 = 70, y0 = 186, x1 = 900, y1 = 212 }, -- body h=26
        { x0 = 70, y0 = 222, x1 = 900, y1 = 248 }, -- body h=26
        { x0 = 70, y0 = 258, x1 = 900, y1 = 284 }, -- body h=26
        { x0 = 70, y0 = 900, x1 = 600, y1 = 918 }, -- footnote h=18 (~0.69x)
    }
    cfg.line_mode = "per_line"
    cfg.body_text_only = false
    local l_all = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { mixed_page } })
    checkEq(#l_all, 6, "F2: body_text_only=false keeps heading and footnote")
    cfg.body_text_only = true
    local l_body = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { mixed_page } })
    checkEq(#l_body, 4, "F2: body_text_only=true excludes 2x heading and 0.7x footnote")
    cfg.body_text_only = false

    -- F4: text column width measured from page (median x0 ignores indents, 90th-pct x1, >=5 lines)
    local few_lines = {
        { x0 = 92, y0 = 100, x1 = 880, y1 = 124 },
        { x0 = 92, y0 = 136, x1 = 880, y1 = 160 },
        { x0 = 92, y0 = 172, x1 = 880, y1 = 196 },
        { x0 = 92, y0 = 208, x1 = 880, y1 = 232 },
    }
    local mc_few = LinesLayout.measureTextColumns(nil, { few_lines })
    checkEq(mc_few[1], nil, "F4: fewer than 5 body lines falls back to margins")

    local indented_col1 = {
        { x0 = 128, y0 = 100, x1 = 740, y1 = 124 }, -- indented first line
        { x0 = 94,  y0 = 136, x1 = 742, y1 = 160 },
        { x0 = 94,  y0 = 172, x1 = 738, y1 = 196 },
        { x0 = 94,  y0 = 208, x1 = 520, y1 = 232 }, -- short last line
        { x0 = 128, y0 = 250, x1 = 740, y1 = 274 }, -- indented first line
        { x0 = 94,  y0 = 286, x1 = 744, y1 = 310 },
        { x0 = 94,  y0 = 322, x1 = 741, y1 = 346 },
    }
    local col2_lines = {}
    for i = 0, 5 do
        col2_lines[#col2_lines + 1] = { x0 = 862, y0 = 100 + i * 36, x1 = 1522, y1 = 124 + i * 36 }
    end
    local mc = LinesLayout.measureTextColumns(nil, { indented_col1, col2_lines })
    checkEq(mc[1].text_x0, 94, "F4: median x0 ignores minority first-line indents")
    check(mc[1].text_x1 >= 740 and mc[1].text_x1 <= 744, "F4: 90th-percentile x1 ignores short last line")
    checkEq(mc[2].text_x0, 862, "F4: two-page column 2 measured independently")
    checkEq(mc[2].text_x1, 1522, "F4: two-page column 2 right edge measured independently")

    -- F3: line_reach = "line_length" matches each line's own span (+2px pad) and falls back in uniform
    cfg.line_mode = "per_line"
    cfg.line_reach = "line_length"
    local short_para = {
        { x0 = 90, y0 = 100, x1 = 910, y1 = 124 },
        { x0 = 90, y0 = 136, x1 = 340, y1 = 160 }, -- short last line
    }
    local l_len = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { short_para } })
    checkEq(l_len[1].x0, 88, "F3: full line starts at x0 - 2")
    checkEq(l_len[1].x1, 912, "F3: full line ends at x1 + 2")
    checkEq(l_len[2].x0, 88, "F3: short last line starts at x0 - 2")
    checkEq(l_len[2].x1, 342, "F3: short last line gets short rule x1 + 2")
    cfg.line_mode = "uniform"
    local l_len_uni = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, font_size_px = 30, line_spacing_pct = 100 })
    checkEq(l_len_uni[1].x0, cols[1].text_x0, "F3: uniform mode falls back to text_width")
    cfg.line_reach = "screen_inset"

    -- F1: hybrid mode (chapter-end extension, 2-line gap fill, 6-line gap cap, image trailing cap, empty page)
    cfg.line_mode = "hybrid"
    cfg.line_v_offset = 0
    cfg.hybrid_max_gap_lines = 3
    local hyb_rhythm = { step_y = 36, anchor_y = 120, modal_h = 26 }
    -- Chapter-end page: 3 lines near top -> rules extend down to y_max
    local ch_end = {
        { x0 = 70, y0 = 100, x1 = 900, y1 = 126 },
        { x0 = 70, y0 = 136, x1 = 900, y1 = 162 },
        { x0 = 70, y0 = 172, x1 = 400, y1 = 198 },
    }
    local l_end = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        clustered_by_col = { ch_end }, cached_rhythm = hyb_rhythm, img_coverage = 0,
    })
    check(#l_end > 25, "F1: chapter-end page fills trailing blank space to y_max")
    -- With img_coverage > 0, trailing extension capped at hybrid_max_gap_lines (3)
    local l_end_img = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        clustered_by_col = { ch_end }, cached_rhythm = hyb_rhythm, img_coverage = 0.2,
    })
    check(#l_end_img <= 9, "F1: image coverage caps trailing extension lines to max_gap")

    -- 2-line gap (delta = 3*36 = 108) -> 2 evenly spaced gap rules using column span even under line_length
    cfg.line_reach = "line_length"
    local gap2_page = {
        { x0 = 90, y0 = 200, x1 = 400, y1 = 226 },
        { x0 = 90, y0 = 308, x1 = 400, y1 = 334 },
    }
    local l_gap2 = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        clustered_by_col = { gap2_page }, cached_rhythm = hyb_rhythm, img_coverage = 0.1,
    })
    local mid_rules = 0
    local gap_uses_col_span = false
    for i = 1, #l_gap2 do
        if l_gap2[i].y > 225 and l_gap2[i].y < 325 then
            mid_rules = mid_rules + 1
            if l_gap2[i].x1 == cols[1].text_x1 then gap_uses_col_span = true end
        end
    end
    checkEq(mid_rules, 2, "F1: 2-line gap gets 2 evenly spaced rules")
    check(gap_uses_col_span, "F1+F3: hybrid gap rules use text column width under line_length")

    -- 6-line gap (delta = 7*36 = 252) stays empty under max_gap=3, fills all 6 under max_gap=0
    cfg.line_reach = "screen_inset"
    local gap6_page = {
        { x0 = 90, y0 = 200, x1 = 800, y1 = 226 },
        { x0 = 90, y0 = 452, x1 = 800, y1 = 478 },
    }
    local l_gap6_capped = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        clustered_by_col = { gap6_page }, cached_rhythm = hyb_rhythm, img_coverage = 0.1,
    })
    local mid6_capped = 0
    for i = 1, #l_gap6_capped do
        if l_gap6_capped[i].y > 225 and l_gap6_capped[i].y < 470 then mid6_capped = mid6_capped + 1 end
    end
    checkEq(mid6_capped, 0, "F1: 6-line gap stays empty when max_gap=3")

    cfg.hybrid_max_gap_lines = 0
    local l_gap6_unlim = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        clustered_by_col = { gap6_page }, cached_rhythm = hyb_rhythm, img_coverage = 0.1,
    })
    local mid6_unlim = 0
    for i = 1, #l_gap6_unlim do
        if l_gap6_unlim[i].y > 225 and l_gap6_unlim[i].y < 470 then mid6_unlim = mid6_unlim + 1 end
    end
    checkEq(mid6_unlim, 6, "F1: 6-line gap fills all 6 lines when max_gap=0 (unlimited)")
    cfg.hybrid_max_gap_lines = 3

    -- Empty page falls back to uniform grid
    local l_empty = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0,
        clustered_by_col = { {} }, cached_rhythm = hyb_rhythm,
    })
    check(#l_empty > 25, "F1: empty page falls back to uniform grid")
    cfg.line_mode = "uniform"

    -- F6: vertical margin rule in single & two-page views + red tint only on color screens
    cfg.margin_rule = "left"
    cfg.margin_rule_gap = 10
    local m1 = LinesLayout.computeMarginRules(cols, l_empty, cfg, 1.0)
    checkEq(#m1, 1, "F6: single page left margin rule emits 1 vertical item")
    checkEq(m1[1].kind, "v", "F6: item kind is v")
    checkEq(m1[1].role, "margin", "F6: item role is margin")
    checkEq(m1[1].x, cols[1].text_x0 - 10, "F6: left margin positioned at text_x0 - gap")
    checkEq(m1[1].y0, l_empty[1].y, "F6: vertical span starts at first rule y")
    checkEq(m1[1].y1, l_empty[#l_empty].y, "F6: vertical span ends at last rule y")

    cfg.margin_rule = "both"
    local m2 = LinesLayout.computeMarginRules(cols2, {}, cfg, 1.0)
    checkEq(#m2, 4, "F6: two-page both margins emits 4 vertical items")
    checkEq(m2[1].x, cols2[1].text_x0 - 10, "F6: col 1 left margin")
    checkEq(m2[2].x, cols2[1].text_x1 + 10, "F6: col 1 right margin")
    checkEq(m2[3].x, cols2[2].text_x0 - 10, "F6: col 2 left margin")
    checkEq(m2[4].x, cols2[2].text_x1 + 10, "F6: col 2 right margin")

    cfg.margin_rule_tint = "red"
    local mc_color = LinesConfig.resolveColors(cfg, false, true).margin
    local mc_eink = LinesConfig.resolveColors(cfg, false, false).margin
    check(mc_color.r > mc_color.g and mc_color.r > mc_color.b, "F6: red margin tint is red on color screen")
    checkEq(mc_eink.r, mc_eink.g, "F6: red margin tint falls back to neutral gray on e-ink")
    cfg.margin_rule = "off"

    -- F8: alternating shaded bands
    cfg.alternate_bands = true
    cfg.band_darkness = 10
    local sample_rules = {
        { x0 = 20, x1 = 180, y = 40 },
        { x0 = 20, x1 = 180, y = 70 },
        { x0 = 20, x1 = 180, y = 100 },
        { x0 = 20, x1 = 180, y = 130 },
    }
    local small_cols = LinesLayout.computeColumns({
        screen_w = 200, screen_h = 200,
        margins = { left = 20, right = 20, top = 10, bottom = 10 },
        header_h = 0, footer_h = 0, footer_visible = false,
        visible_pages = 1, cfg = cfg, scale = 1.0,
    })
    local bands = LinesLayout.computeAlternateBands(small_cols, sample_rules, 30, cfg, 1.0)
    checkEq(#bands, 2, "F8: 4 rules produce 2 alternating bands (rows 1 and 3)")
    checkEq(bands[1].y1, 39, "F8: band 1 ends at y1 - 1")
    checkEq(bands[2].y0, 71, "F8: band 2 starts at y2 + thickness")
    checkEq(bands[2].y1, 99, "F8: band 2 ends at y3 - 1")

    -- Verify rendering: alternating shading, black text preserved, HW vs SW night parity
    local b_day = LinesConfig.resolveColors(cfg, false, false)
    local b_bb = newMockBB(200, 200, TYPE_BB8, 0, 0)
    b_bb:setPixel(100, 85, makeColor8(0))
    LinesRenderer.drawItems(b_bb, bands, b_day, cfg, 1.0)
    checkEq(b_bb:getPixel(100, 25).a, b_day.band.g8, "F8: band 1 shaded")
    checkEq(b_bb:getPixel(100, 55).a, 255, "F8: gap between bands unshaded")
    checkEq(b_bb:getPixel(100, 85).a, 0, "F8: black ink inside shaded band stays 0")
    checkEq(b_bb:getPixel(100, 86).a, b_day.band.g8, "F8: band 2 shaded")

    local b_night = LinesConfig.resolveColors(cfg, true, false)
    local b_hw = newMockBB(200, 200, TYPE_BB8, 0, 0)
    local b_sw = newMockBB(200, 200, TYPE_BB8, 0, 1)
    LinesRenderer.drawItems(b_hw, bands, b_night, cfg, 1.0)
    LinesRenderer.drawItems(b_sw, bands, b_night, cfg, 1.0)
    checkEq(b_hw:getDisplayedGray(100, 85, true), b_sw:getDisplayedGray(100, 85, false), "F8: night HW/SW parity on shaded band")
    cfg.alternate_bands = false

    -- F7: graph paper square cells, dot_grid count = rows * cols, disabled in per_line
    cfg.line_mode = "uniform"
    cfg.grid_pattern = "graph"
    local g_items = LinesLayout.applyGridPattern(small_cols, sample_rules, 30, cfg, 1.0)
    local h_cnt, v_xs = 0, {}
    for i = 1, #g_items do
        if (g_items[i].kind or "h") == "h" then h_cnt = h_cnt + 1
        elseif g_items[i].kind == "v" then v_xs[#v_xs + 1] = g_items[i].x end
    end
    checkEq(h_cnt, 4, "F7: graph keeps all 4 horizontal rules")
    check(#v_xs >= 4, "F7: graph adds vertical rules")
    checkNear(v_xs[2] - v_xs[1], 30, 1, "F7: graph cell width equals line step (square cells)")

    cfg.grid_pattern = "dot_grid"
    local d_items = LinesLayout.applyGridPattern(small_cols, sample_rules, 30, cfg, 1.0)
    local dot_cnt, dh_cnt = 0, 0
    for i = 1, #d_items do
        if d_items[i].kind == "dot" then dot_cnt = dot_cnt + 1 else dh_cnt = dh_cnt + 1 end
    end
    checkEq(dh_cnt, 0, "F7: dot_grid omits horizontal rules")
    checkEq(dot_cnt, #sample_rules * #v_xs, "F7: dot_grid dot count equals rows * columns")

    cfg.line_mode = "per_line"
    local pl_grid = LinesLayout.applyGridPattern(small_cols, sample_rules, 30, cfg, 1.0)
    checkEq(#pl_grid, #sample_rules, "F7: grid_pattern ignored in per_line mode")
    cfg.line_mode = "uniform"
    cfg.grid_pattern = "rules"

    -- F15: hide rules, dots and bands under highlights
    local hl_items = {
        { kind = "h", x0 = 20, x1 = 180, y = 40 },
        { kind = "h", x0 = 20, x1 = 180, y = 80 },
        { kind = "dot", x = 80, y = 40, size = 2 },
        { kind = "dot", x = 150, y = 40, size = 2 },
    }
    local hl_rects = { { x = 60, y = 30, w = 50, h = 20 } } -- covers x=60..109, y=30..49
    local cut = LinesLayout.subtractHighlightRects(hl_items, hl_rects, 1)
    checkEq(#cut, 4, "F15: y=40 split into 2 segs + untouched y=80 + 1 surviving dot")
    checkEq(cut[1].x0, 20, "F15: left split starts at 20")
    checkEq(cut[1].x1, 59, "F15: left split ends at rect.x0 - 1")
    checkEq(cut[2].x0, 110, "F15: right split starts at rect.x1 + 1")
    checkEq(cut[2].x1, 180, "F15: right split ends at 180")
    checkEq(cut[3].y, 80, "F15: unhighlighted y=80 rule unchanged")
    checkEq(cut[3].x0, 20, "F15: unhighlighted rule keeps full span")
    checkEq(cut[4].kind, "dot", "F15: dot outside highlight survives")
    checkEq(cut[4].x, 150, "F15: dot at x=80 inside highlight removed, x=150 kept")
end

-- ============================================================================
-- 3. LinesRenderer tests (all buffer types, rotations, HW vs SW Night Mode)
-- ============================================================================

do
    local W, H = 200, 260
    local cfg = LinesConfig.normalize(nil)
    local cols = LinesLayout.computeColumns({
        screen_w = W, screen_h = H,
        margins = { left = 30, right = 30, top = 30, bottom = 30 },
        header_h = 0, footer_h = 0, footer_visible = false,
        visible_pages = 1, cfg = cfg, scale = 1.0,
    })
    local lines = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.0, font_size_px = 18, line_spacing_pct = 100,
    })
    local day_c = LinesConfig.resolveLineColor(cfg, false, false)
    local test_ly = lines[3].y
    local test_lx = math.floor((lines[3].x0 + lines[3].x1) / 2)
    local expected_aa = math.floor((128 * day_c.g8 + 127) / 255)

    for _, btype in ipairs({ TYPE_BB8, TYPE_BBRGB24, TYPE_BBRGB32, TYPE_BB8A }) do
        for rot = 0, 3 do
            local bb = newMockBB(W, H, btype, rot, 0)
            bb:setPixel(test_lx, test_ly, makeColor8(0))
            bb:setPixel(test_lx + 1, test_ly, makeColor8(128))
            LinesRenderer.drawRuledLines(bb, lines, cfg, day_c, 1.0)
            checkEq(bb:getPixel(2, 2):getColor8().a, 255, string.format("btype=%d rot=%d screen edge stays pure white", btype, rot))
            checkEq(bb:getPixel(test_lx, test_ly):getColor8().a, 0, string.format("btype=%d rot=%d black ink untouched", btype, rot))
            checkEq(bb:getPixel(test_lx + 1, test_ly):getColor8().a, expected_aa, string.format("btype=%d rot=%d AA blend exact", btype, rot))
            checkEq(bb:getPixel(test_lx + 2, test_ly):getColor8().a, day_c.g8, string.format("btype=%d rot=%d line pixel exact", btype, rot))
        end
    end

    -- HW-invert vs SW-invert Night Mode match bit-for-bit
    local night_c = LinesConfig.resolveLineColor(cfg, true, false)
    local hw_bb = newMockBB(W, H, TYPE_BB8, 0, 0)
    local sw_bb = newMockBB(W, H, TYPE_BB8, 0, 1)
    hw_bb:setPixel(test_lx, test_ly, makeColor8(0))
    sw_bb:setPixel(test_lx, test_ly, makeColor8(0))
    hw_bb:setPixel(test_lx + 1, test_ly, makeColor8(128))
    sw_bb:setPixel(test_lx + 1, test_ly, makeColor8(128))

    LinesRenderer.drawRuledLines(hw_bb, lines, cfg, night_c, 1.0)
    LinesRenderer.drawRuledLines(sw_bb, lines, cfg, night_c, 1.0)

    for _, pt in ipairs({ { 2, 2 }, { test_lx, test_ly }, { test_lx + 1, test_ly }, { test_lx + 2, test_ly } }) do
        checkEq(
            hw_bb:getDisplayedGray(pt[1], pt[2], true),
            sw_bb:getDisplayedGray(pt[1], pt[2], false),
            string.format("HW vs SW night match at (%d,%d)", pt[1], pt[2])
        )
    end
    checkEq(sw_bb:getDisplayedGray(2, 2, false), 0, "night mode outer edge stays pure black")
    checkEq(sw_bb:getDisplayedGray(test_lx, test_ly, false), 255, "night mode text stays pure white")

    -- Dotted & dashed styles
    for _, style in ipairs({ "dotted", "dashed" }) do
        cfg.line_style = style
        local bb = newMockBB(W, H, TYPE_BB8, 0, 0)
        LinesRenderer.drawRuledLines(bb, { lines[3] }, cfg, day_c, 1.0)
        local painted, blank = 0, 0
        for x = lines[3].x0, lines[3].x1 do
            if bb:getPixel(x, test_ly).a < 255 then painted = painted + 1 else blank = blank + 1 end
        end
        check(painted > 5 and blank > 5, style .. " line alternates painted and blank pixels")
    end

    -- Section 6.0: 192-case golden render checksum matrix
    local bit = require("bit")
    local function fnv1a(data, len)
        local h = 0x811c9dc5
        for i = 0, len - 1 do
            h = bit.bxor(h, data[i])
            local lo = bit.band(h, 0xffff)
            local hi = bit.band(bit.rshift(h, 16), 0xffff)
            h = bit.tobit(lo * 0x0193 + bit.lshift(bit.band(hi * 0x0193 + lo * 0x0100, 0xffff), 16))
        end
        return string.format("%08x", h < 0 and (h + 4294967296) or h)
    end
    local golden = dofile(plugin_dir .. "/tests/golden_render.lua")
    local g_lines = {
        { x0 = 6, x1 = 57, y = 10 },
        { x0 = 10, x1 = 53, y = 24 },
        { x0 = 6, x1 = 57, y = 38 },
    }
    local g_btypes = { { "BB8", TYPE_BB8 }, { "RGB24", TYPE_BBRGB24 }, { "RGB32", TYPE_BBRGB32 }, { "BB8A", TYPE_BB8A } }
    for _, bt in ipairs(g_btypes) do
        for rot = 0, 3 do
            for _, style in ipairs({ "solid", "dotted", "dashed" }) do
                for _, mode in ipairs({ { "day", false, 0 }, { "night", true, 1 } }) do
                    for _, thick in ipairs({ 1, 2 }) do
                        local gbb = newMockBB(64, 48, bt[2], rot, mode[3])
                        gbb:setPixel(20, 10, makeColor8(0))
                        gbb:setPixel(21, 10, makeColor8(128))
                        gbb:setPixel(22, 24, makeColor8(64))
                        local gcfg = LinesConfig.normalize({
                            line_style = style,
                            line_thickness = thick,
                            line_darkness = 28,
                            line_tint = "notebook_blue",
                        })
                        local gc = LinesConfig.resolveLineColor(gcfg, mode[2], gbb:isRGB())
                        LinesRenderer.drawRuledLines(gbb, g_lines, gcfg, gc, 1.0)
                        local gkey = string.format("%s_r%d_%s_%s_t%d", bt[1], rot, style, mode[1], thick)
                        checkEq(fnv1a(gbb.data, gbb.stride * gbb.h), golden[gkey], "golden " .. gkey)
                    end
                end
            end
        end
    end

    -- Section 6.0: primitives tests (blendVSpan across all 4 rotations, blendRect, blendDot, clipItems)
    for _, btype in ipairs({ TYPE_BB8, TYPE_BBRGB24, TYPE_BBRGB32, TYPE_BB8A }) do
        for rot = 0, 3 do
            local vbb = newMockBB(64, 48, btype, rot, 0)
            vbb:setPixel(12, 15, makeColor8(0))
            LinesRenderer.blendVSpan(vbb, 12, 8, 40, day_c, nil)
            checkEq(vbb:getPixel(12, 8):getColor8().a, day_c.g8, string.format("blendVSpan start b=%d r=%d", btype, rot))
            checkEq(vbb:getPixel(12, 15):getColor8().a, 0, string.format("blendVSpan preserves ink b=%d r=%d", btype, rot))
            checkEq(vbb:getPixel(12, 40):getColor8().a, day_c.g8, string.format("blendVSpan end b=%d r=%d", btype, rot))
            checkEq(vbb:getPixel(11, 20):getColor8().a, 255, string.format("blendVSpan adjacent white b=%d r=%d", btype, rot))
        end
    end

    local rbb = newMockBB(64, 48, TYPE_BB8, 0, 0)
    rbb:setPixel(20, 20, makeColor8(0))
    LinesRenderer.blendRect(rbb, 10, 10, 30, 30, day_c)
    checkEq(rbb:getPixel(15, 15).a, day_c.g8, "blendRect paints interior")
    checkEq(rbb:getPixel(20, 20).a, 0, "blendRect preserves black ink")
    checkEq(rbb:getPixel(5, 5).a, 255, "blendRect leaves exterior untouched")

    local dbb = newMockBB(64, 48, TYPE_BB8, 0, 0)
    LinesRenderer.blendDot(dbb, 20, 20, 3, day_c)
    checkEq(dbb:getPixel(20, 20).a, day_c.g8, "blendDot paints center")
    checkEq(dbb:getPixel(19, 19).a, day_c.g8, "blendDot paints 3x3 top-left")
    checkEq(dbb:getPixel(21, 21).a, day_c.g8, "blendDot paints 3x3 bottom-right")
    checkEq(dbb:getPixel(18, 20).a, 255, "blendDot leaves outside white")

    local clipped = LinesRenderer.clipItems({
        { kind = "h", x0 = 0, x1 = 50, y = 10 },
        { kind = "h", x0 = 0, x1 = 50, y = 40 },
        { kind = "v", x = 5, y0 = 10, y1 = 45 },
        { kind = "band", x0 = 0, y0 = 20, x1 = 50, y1 = 45 },
        { kind = "dot", x = 10, y = 42, size = 2 },
    }, 35, 48, 2)
    checkEq(#clipped, 4, "clipItems keeps matching h, v, band, dot and drops out-of-strip h")
    checkEq(clipped[2].y0, 35, "clipItems clamps v.y0 to strip top")
    checkEq(clipped[3].y0, 35, "clipItems clamps band.y0 to strip top")

    -- F5: double rules paint both rows, leave gap row white, and clipItems catches second row
    local dbl_bb = newMockBB(64, 48, TYPE_BB8, 0, 0)
    local dbl_cfg = LinesConfig.normalize({ line_style = "double", line_thickness = 1, line_darkness = 25 })
    local dbl_c = LinesConfig.resolveLineColor(dbl_cfg, false, false)
    LinesRenderer.drawRuledLines(dbl_bb, { { x0 = 5, x1 = 55, y = 20 } }, dbl_cfg, dbl_c, 1.0)
    checkEq(dbl_bb:getPixel(25, 20).a, dbl_c.g8, "F5: double rule first row painted at y=20")
    checkEq(dbl_bb:getPixel(25, 21).a, 255, "F5: double rule gap row y=21 stays white")
    checkEq(dbl_bb:getPixel(25, 22).a, 255, "F5: double rule gap row y=22 stays white")
    checkEq(dbl_bb:getPixel(25, 23).a, dbl_c.g8, "F5: double rule second row painted at y=23")
    local dbl_extra = LinesRenderer.getRuleHeight(dbl_cfg, 1.0)
    local dbl_clip = LinesRenderer.clipItems({ { kind = "h", x0 = 5, x1 = 55, y = 32 } }, 35, 48, dbl_extra)
    checkEq(#dbl_clip, 1, "F5: footer strip clipping includes double rule whose second row reaches strip")
end

-- ============================================================================
-- 4. main.lua lifecycle & hooks tests
-- ============================================================================

do
    local mock_night = false
    local registered_actions = {}
    local get_text_calls = 0

    package.preload["datastorage"] = function() return { getSettingsDir = function() return "/tmp" end } end
    package.preload["device"] = function()
        return {
            screen = {
                night_mode = false,
                isColorEnabled = function() return true end,
                scaleBySize = function(_, v) return v end,
            },
            hasKaleidoWfm = function() return true end,
        }
    end
    package.preload["dispatcher"] = function()
        return { registerAction = function(_, name, def) registered_actions[name] = def end }
    end
    local saved_files = {}
    package.preload["luasettings"] = function()
        return {
            open = function(_, path)
                local key = path or "default"
                saved_files[key] = saved_files[key] or {}
                local store = saved_files[key]
                return {
                    readSetting = function(_, k) return store[k] end,
                    saveSetting = function(_, k, v) store[k] = v end,
                    flush = function() end,
                }
            end,
        }
    end
    local last_notification = nil
    local last_dirty_rect = nil
    local last_event = nil
    package.preload["ui/event"] = function()
        return { new = function(_, name, arg1) return { name = name, arg = arg1 } end }
    end
    package.preload["ui/geometry"] = function()
        return { new = function(_, o) return o end }
    end
    package.preload["ui/widget/buttondialog"] = function() return { new = function(_, o) return o end } end
    package.preload["ui/widget/confirmbox"] = function() return { new = function(_, o) return o end } end
    package.preload["ui/widget/inputdialog"] = function() return { new = function(_, o) o.onShowKeyboard = function() end; return o end } end
    package.preload["ui/widget/notification"] = function()
        return { notify = function(_, msg) last_notification = msg end }
    end
    package.preload["ui/widget/spinwidget"] = function() return { new = function(_, o) return o end } end
    package.preload["ui/uimanager"] = function()
        return {
            setDirty = function(_, _widget, refresh)
                if type(refresh) == "function" then
                    local _mode, rect = refresh()
                    last_dirty_rect = rect
                end
            end,
            show = function() end,
            close = function() end,
        }
    end
    package.preload["ui/time"] = function()
        local t = 0
        return {
            now = function() t = t + 1000; return t end,
            to_ms = function(dt) return math.floor(dt / 1000) end,
        }
    end
    package.preload["ui/widget/container/widgetcontainer"] = function()
        local WC = {}
        function WC:extend(o) o = o or {}; setmetatable(o, { __index = self }); return o end
        function WC:new(o) o = o or {}; setmetatable(o, { __index = self }); if o.init then o:init() end; return o end
        return WC
    end
    package.preload["logger"] = function() return { dbg = function() end, warn = function() end, err = function() end } end
    package.preload["gettext"] = function() return function(s) return s end end
    package.preload["ffi/util"] = function() return { template = function(s, a) return tostring(s):gsub("%%1", tostring(a)) end } end
    G_reader_settings = { isTrue = function(_, k) return k == "night_mode" and mock_night or false end }

    local BetweenTheLines = require("main")
    local mock_img_cov = 0.0
    local mock_nested = false
    local mock_footer = {
        getHeight = function() return 30 end,
        paintTo = function(_, bb)
            for y = bb:getHeight() - 30, bb:getHeight() - 1 do
                for x = 0, bb:getWidth() - 1 do
                    bb:setPixel(x, y, makeColor8(255))
                end
            end
        end,
    }
    local mock_view = {
        footer_visible = true,
        footer = mock_footer,
        dialog = { dithered = false },
        view_mode = "page",
        currently_scrolling = false,
        view_modules = {},
    }
    function mock_view:registerViewModule(name, widget)
        widget.view = self
        widget.ui = self.ui
        self.view_modules[name] = widget
    end
    mock_view.paintTo = function(self, bb, x, y)
        if mock_nested then
            mock_nested = false
            self:paintTo(bb, x, y)
            return
        end
        self.footer:paintTo(bb, x, y)
        for _, m in pairs(self.view_modules) do
            m:paintTo(bb, x, y)
        end
        -- Mimic ReaderView overwriting dialog.dithered after view modules
        self.dialog.dithered = nil
    end
    local mock_doc = {
        provider = "crengine",
        configurable = { line_spacing = 100 },
        getPageMargins = function() return { left = 40, right = 40, top = 40, bottom = 40 } end,
        getHeaderHeight = function() return 0 end,
        getVisiblePageCount = function() return 1 end,
        getFontSize = function() return 20 end,
        getCurrentPage = function() return 1 end,
        getCurrentPos = function() return 0 end,
        getDocumentRenderingHash = function() return "h1" end,
        getPartialRerenderingsCount = function() return 0 end,
        getDrawnImagesStatistics = function() return mock_img_cov > 0 and 1 or 0, mock_img_cov end,
        getTextFromPositions = function(_, _pos0, _pos1, do_not_draw)
            get_text_calls = get_text_calls + 1
            checkEq(do_not_draw, true, "getTextFromPositions passes do_not_draw_selection=true")
            return {
                pos0 = "p0",
                pos1 = "p1",
                text = "hello",
                sboxes = {
                    { x = 40, y = 60, w = 120, h = 16 },
                    { x = 40, y = 84, w = 120, h = 16 },
                    { x = 40, y = 108, w = 120, h = 16 },
                },
            }
        end,
    }
    local mock_ui = {
        rolling = {},
        document = mock_doc,
        highlight = {},
        handleEvent = function(_, ev) last_event = ev end,
        menu = { registerToMainMenu = function() end },
        doc_settings = {
            _t = {},
            readSetting = function(self, k) return self._t[k] end,
            saveSetting = function(self, k, v) self._t[k] = v end,
            delSetting = function(self, k) self._t[k] = nil end,
        },
    }

    local plugin = BetweenTheLines:new{ ui = mock_ui, view = mock_view }
    check(registered_actions["betweenthelines_toggle"] ~= nil, "registers toggle action")
    checkEq(registered_actions["betweenthelines_toggle"].rolling, true, "actions registered under rolling section")

    -- Section 5: Real LRU eviction test (limit = 3: p1, p2, p3, re-hit p1, insert p4 -> p2 evicted, p1 survives)
    local cur_page = 1
    local orig_gcp = mock_doc.getCurrentPage
    mock_doc.getCurrentPage = function() return cur_page end
    plugin._max_line_cache_pages = 3
    plugin:invalidateCaches()
    plugin:setOption("line_mode", "per_line")
    for _, p in ipairs({ 1, 2, 3, 1, 4 }) do
        cur_page = p
        mock_view:paintTo(newMockBB(200, 260, TYPE_BB8, 0, 0), 0, 0)
    end
    check(plugin._line_cache["p:1"] ~= nil, "LRU: recently hit p:1 survives eviction")
    checkEq(plugin._line_cache["p:2"], nil, "LRU: least-recently-used p:2 is evicted")
    check(plugin._line_cache["p:3"] ~= nil, "LRU: p:3 stays cached")
    check(plugin._line_cache["p:4"] ~= nil, "LRU: newest p:4 is cached")
    plugin._max_line_cache_pages = 48
    mock_doc.getCurrentPage = orig_gcp
    plugin:setOption("line_mode", "uniform")
    plugin:invalidateCaches()

    local menu_items = {}
    plugin:addToMainMenu(menu_items)
    check(menu_items.between_the_lines ~= nil, "menu_items.between_the_lines populated")

    -- Paint page: screen edges remain 255 pure white, ruled lines drawn once
    local bb = newMockBB(200, 260, TYPE_BB8, 0, 0)
    mock_nested = true
    mock_view:paintTo(bb, 0, 0)
    checkEq(bb:getPixel(2, 2).a, 255, "outer screen edge remains pure white (no gray border)")
    local expected_line = LinesConfig.resolveLineColor(plugin.cfg, false, false).g8
    local expected_y0 = math.floor(76 - 16 * 0.20 + 0.5)
    checkEq(bb:getPixel(100, expected_y0).a, expected_line, "nested paintTo draws ruled line exactly once")

    -- Auto-hide on cover/image pages
    mock_img_cov = 0.65
    local img_bb = newMockBB(200, 260, TYPE_BB8, 0, 0)
    mock_view:paintTo(img_bb, 0, 0)
    checkEq(img_bb:getPixel(100, expected_y0).a, 255, "hide_on_images suppresses lines on image-heavy page")
    mock_img_cov = 0.0

    -- Drag selection safety
    local prev_calls = get_text_calls
    mock_ui.highlight.hold_pos = { x = 50, y = 50 }
    plugin:invalidateCaches()
    plugin.cfg.line_mode = "per_line"
    mock_view:paintTo(newMockBB(200, 260, TYPE_BB8, 0, 0), 0, 0)
    checkEq(get_text_calls, prev_calls, "never calls getTextFromPositions during active drag")
    mock_ui.highlight.hold_pos = nil

    -- Kaleido dithered flag survives ReaderView resetting dialog.dithered after view_modules
    plugin:setOption("line_tint", "notebook_blue")
    local rgb_bb = newMockBB(200, 260, TYPE_BBRGB24, 0, 0)
    mock_view.dialog.dithered = false
    mock_view:paintTo(rgb_bb, 0, 0)
    checkEq(mock_view.dialog.dithered, true, "Kaleido dithered set to true after paintTo for colored tint")
    plugin:setOption("line_tint", "neutral")

    -- Footer strip: full paint doesn't double-darken; standalone footer repaint restores line
    plugin:setOption("line_mode", "uniform")
    plugin:setOption("footer_mode", "behind_footer")
    plugin:setOption("line_v_inset", 0)
    local fbb = newMockBB(200, 260, TYPE_BB8, 0, 0)
    mock_view:paintTo(fbb, 0, 0)
    local footer_line_y = nil
    for i = 1, #(plugin._last_lines or {}) do
        if plugin._last_lines[i].y >= 230 then
            footer_line_y = plugin._last_lines[i].y
            break
        end
    end
    check(footer_line_y ~= nil, "behind_footer places a line inside the footer strip")
    if footer_line_y then
        local exp_c = LinesConfig.resolveLineColor(plugin.cfg, false, false).g8
        checkEq(fbb:getPixel(100, footer_line_y).a, exp_c, "full paint draws footer-strip line once (not darkened twice)")
        mock_footer:paintTo(fbb, 0, 0)
        checkEq(fbb:getPixel(100, footer_line_y).a, exp_c, "standalone footer repaint restores line in footer strip")
    end
    plugin:setOption("footer_mode", "above_footer")
    plugin:setOption("line_v_inset", 18)

    -- Night mode disable option
    mock_night = true
    plugin.cfg.night_mode_behavior = "disable"
    local nm_bb = newMockBB(200, 260, TYPE_BB8, 0, 0)
    mock_view:paintTo(nm_bb, 0, 0)
    checkEq(nm_bb:getPixel(100, expected_y0).a, 255, "night_mode_behavior=disable turns off lines in Night Mode")
    mock_night = false

    -- B3: two-page per-line cache keyed on column layout (split <-> continuous)
    local orig_vpc = mock_doc.getVisiblePageCount
    local orig_gtp = mock_doc.getTextFromPositions
    mock_doc.getVisiblePageCount = function() return 2 end
    mock_doc.getTextFromPositions = function(_, pos0, pos1, _dnd)
        local boxes = {}
        if pos0.x < 200 then
            boxes[#boxes + 1] = { x = 30, y = 60, w = 140, h = 16 }
            boxes[#boxes + 1] = { x = 30, y = 84, w = 140, h = 16 }
        end
        if pos1.x >= 200 then
            boxes[#boxes + 1] = { x = 230, y = 60, w = 140, h = 16 }
            boxes[#boxes + 1] = { x = 230, y = 84, w = 140, h = 16 }
        end
        return { pos0 = "a", pos1 = "b", text = "two", sboxes = boxes }
    end
    plugin:setOption("line_mode", "per_line")
    plugin:setOption("two_page_mode", "split")
    local tp_bb1 = newMockBB(400, 260, TYPE_BB8, 0, 0)
    mock_view:paintTo(tp_bb1, 0, 0)
    checkEq(#(plugin._last_lines or {}), 4, "B3 split two-page draws 2 lines per column (4 total)")
    plugin:setOption("two_page_mode", "continuous")
    local tp_bb2 = newMockBB(400, 260, TYPE_BB8, 0, 0)
    mock_view:paintTo(tp_bb2, 0, 0)
    checkEq(#(plugin._last_lines or {}), 2, "B3 continuous two-page merges columns into 2 full-width lines")
    check(plugin._last_lines[1].x1 > 200, "B3 continuous line spans across both pages")
    plugin:setOption("two_page_mode", "split")
    local tp_bb3 = newMockBB(400, 260, TYPE_BB8, 0, 0)
    mock_view:paintTo(tp_bb3, 0, 0)
    checkEq(#(plugin._last_lines or {}), 4, "B3 switching back to split restores 4 per-column lines")
    mock_doc.getVisiblePageCount = orig_vpc
    mock_doc.getTextFromPositions = orig_gtp
    plugin:setOption("line_mode", "uniform")

    -- B1: scroll mode shifts uniform grid by -delta_pos (mod step) using document-space anchor
    local orig_vm = mock_view.view_mode
    local orig_gpos = mock_doc.getCurrentPos
    local orig_gtp_b1 = mock_doc.getTextFromPositions
    local scroll_pos = 100
    mock_view.view_mode = "scroll"
    mock_doc.getCurrentPos = function() return scroll_pos end
    mock_doc.getTextFromPositions = function()
        local sboxes = {}
        for i = 0, 14 do
            sboxes[#sboxes + 1] = { x = 40, y = 40 + i * 24 - (scroll_pos - 100), w = 120, h = 16 }
        end
        return { pos0 = "s0", pos1 = "s1", text = "scroll", sboxes = sboxes }
    end
    plugin:setOption("line_mode", "uniform")
    plugin:setOption("uniform_anchor", "fixed")
    plugin:invalidateCaches()
    mock_view:paintTo(newMockBB(200, 260, TYPE_BB8, 0, 0), 0, 0)
    local y_at_100 = plugin._last_lines[2].y
    for _, delta in ipairs({ 7, 15, 43 }) do
        scroll_pos = 100 + delta
        mock_view.currently_scrolling = true
        mock_view:paintTo(newMockBB(200, 260, TYPE_BB8, 0, 0), 0, 0)
        local expected_mod = (y_at_100 - delta) % 24
        local got_mod = plugin._last_lines[2].y % 24
        checkEq(got_mod, expected_mod, "B1: scroll by " .. delta .. "px shifts rules by -" .. delta .. "px (mod 24)")
    end
    mock_view.currently_scrolling = false
    mock_view.view_mode = orig_vm
    mock_doc.getCurrentPos = orig_gpos
    mock_doc.getTextFromPositions = orig_gtp_b1
    plugin:setOption("uniform_anchor", "per_page")

    -- setOption cache invalidation & preset tracking (Section 2.1)
    plugin:applyPreset("dotted_notebook")
    checkEq(plugin.cfg.preset, "dotted_notebook", "applyPreset keeps preset name")
    checkEq(plugin.cfg.line_style, "dotted", "applyPreset updates line_style")
    plugin._line_cache["p:1"] = { {} }
    plugin:setOption("line_darkness", 40)
    checkEq(plugin.cfg.preset, "custom", "changing preset key switches preset to custom")
    check(plugin._line_cache["p:1"] ~= nil, "changing line_darkness does not clear line cache")
    plugin:setOption("footer_mode", "behind_footer")
    checkEq(plugin._line_cache["p:1"], nil, "changing LAYOUT_KEYS key clears line cache")
    plugin:applyPreset("classic_ruled")
    checkEq(plugin.cfg.preset, "classic_ruled", "applying preset does not switch preset to custom")

    -- Toggle + Section 4 per-book settings, legacy migration, notifications & teardown
    plugin.edit_scope = "global"
    plugin:clearBookOverrides()
    plugin:onBetweenTheLinesToggle()
    checkEq(plugin:isEffectivelyEnabled(), false, "toggle disables plugin globally")
    check(last_notification:find("all books") ~= nil, "global toggle notification mentions all books")
    plugin:onBetweenTheLinesToggle()
    checkEq(plugin:isEffectivelyEnabled(), true, "toggle re-enables plugin globally")

    -- Legacy betweenthelines_enabled migration + cleanup on save
    mock_ui.doc_settings._t = { betweenthelines_enabled = false }
    plugin:onReadSettings(mock_ui.doc_settings)
    checkEq(plugin:isEffectivelyEnabled(), false, "legacy betweenthelines_enabled migrated into book_overrides")
    plugin:onSaveSettings()
    checkEq(mock_ui.doc_settings._t["betweenthelines_enabled"], nil, "legacy key deleted on save")
    checkEq(mock_ui.doc_settings._t["betweenthelines_config"].enabled, false, "migrated override written to betweenthelines_config")

    -- Toggle in book scope mentions "this book"
    plugin:onBetweenTheLinesToggle()
    checkEq(plugin:isEffectivelyEnabled(), true, "toggle in book override re-enables for this book")
    check(last_notification:find("this book") ~= nil, "book toggle notification mentions this book")

    -- Preset applied in "book" scope only affects the book; global stays untouched
    plugin.edit_scope = "book"
    plugin:applyPreset("dotted_notebook")
    checkEq(plugin.cfg.line_style, "dotted", "book preset applies to effective config")
    checkEq(plugin.global_cfg.line_style, "solid", "book preset does not change global config")
    -- onSaveSettings writes only keys that differ from global
    plugin:onSaveSettings()
    local saved_book = mock_ui.doc_settings._t["betweenthelines_config"]
    checkEq(saved_book.line_style, "dotted", "diff saves differing key line_style")
    checkEq(saved_book.line_thickness, nil, "diff omits key identical to global (line_thickness)")

    -- Clear book overrides reverts to global
    plugin:clearBookOverrides()
    checkEq(plugin.cfg.line_style, "solid", "clearBookOverrides reverts effective config to global")
    checkEq(mock_ui.doc_settings._t["betweenthelines_config"], nil, "clearBookOverrides deletes doc_settings key")
    plugin.edit_scope = "global"

    -- Non-CRE document feedback on Dispatcher actions
    local orig_provider = mock_doc.provider
    mock_doc.provider = "mupdf"
    plugin:onBetweenTheLinesToggle()
    check(last_notification:find("reflowable") ~= nil, "non-CRE toggle notifies reflowable-only message")
    last_notification = nil
    plugin:onBetweenTheLinesCyclePreset()
    check(last_notification:find("reflowable") ~= nil, "non-CRE cycle preset notifies reflowable-only message")
    mock_doc.provider = orig_provider

    -- F14: hide on chapter-opening pages (single page & per-column two-page)
    local ch_pages = { [1] = true, [6] = true }
    local f14_cur_page = 1
    local orig_gcp_f14 = mock_doc.getCurrentPage
    local orig_vpc_f14 = mock_doc.getVisiblePageCount
    mock_doc.getCurrentPage = function() return f14_cur_page end
    mock_ui.toc = { isChapterStart = function(_, p) return ch_pages[p] == true end }
    plugin:setOption("hide_on_chapter_start", true)
    plugin:setOption("line_mode", "uniform")
    local cs_bb = newMockBB(200, 260, TYPE_BB8, 0, 0)
    mock_view:paintTo(cs_bb, 0, 0)
    checkEq(plugin._last_lines, nil, "F14: single-page chapter start draws no lines")

    f14_cur_page = 2
    mock_view:paintTo(newMockBB(200, 260, TYPE_BB8, 0, 0), 0, 0)
    check(plugin._last_lines ~= nil and #plugin._last_lines > 0, "F14: non-chapter page draws lines normally")

    -- Two-page view: p=5 (normal) + p=6 (chapter start) -> only col 1 gets lines, col 2 empty
    mock_doc.getVisiblePageCount = function() return 2 end
    f14_cur_page = 5
    mock_view:paintTo(newMockBB(400, 260, TYPE_BB8, 0, 0), 0, 0)
    local has_left, has_right = false, false
    for i = 1, #(plugin._last_lines or {}) do
        local cx = (plugin._last_lines[i].x0 + plugin._last_lines[i].x1) * 0.5
        if cx < 200 then has_left = true else has_right = true end
    end
    check(has_left, "F14 two-page: non-chapter left column draws lines")
    checkEq(has_right, false, "F14 two-page: chapter-start right column is empty")
    mock_doc.getVisiblePageCount = orig_vpc_f14
    mock_doc.getCurrentPage = orig_gcp_f14
    mock_ui.toc = nil
    plugin:setOption("hide_on_chapter_start", false)

    -- F10: user presets save, apply, rename, delete, stale fallback, import/export, clash dedup
    plugin:setOption("line_style", "double")
    plugin:setOption("line_darkness", 42)
    local ok_save, saved_name = plugin:saveUserPreset("  My Study  ")
    checkEq(ok_save, true, "F10: saveUserPreset succeeds")
    checkEq(saved_name, "My Study", "F10: preset name trimmed")
    checkEq(plugin.cfg.preset, "My Study", "F10: active preset becomes user preset")
    checkEq(plugin.user_presets["My Study"].footer_mode, nil, "F10: behavior keys excluded from preset")

    plugin:applyPreset("classic_ruled")
    checkEq(plugin.cfg.line_style, "solid", "F10: switched to built-in preset")
    plugin:applyPreset("My Study")
    checkEq(plugin.cfg.line_style, "double", "F10: applying user preset restores style")
    checkEq(plugin.cfg.line_darkness, 42, "F10: applying user preset restores darkness")

    -- Rename
    local ok_ren = plugin:renameUserPreset("My Study", "Evening Notes")
    checkEq(ok_ren, true, "F10: renameUserPreset succeeds")
    checkEq(plugin.cfg.preset, "Evening Notes", "F10: active preset follows rename")
    checkEq(plugin.user_presets["My Study"], nil, "F10: old preset name removed")

    -- Export & import with clash renaming and invalid-key stripping
    local exp_path = plugin:exportUserPresets()
    saved_files[exp_path]["user_presets"]["Evening Notes"].footer_mode = "behind_footer"
    saved_files[exp_path]["user_presets"]["Evening Notes"].bogus_key = 999
    local imported_cnt = plugin:importUserPresets(exp_path)
    checkEq(imported_cnt, 1, "F10: import counts imported preset")
    check(plugin.user_presets["Evening Notes (2)"] ~= nil, "F10: clash renamed to 'Evening Notes (2)'")
    checkEq(plugin.user_presets["Evening Notes (2)"].footer_mode, nil, "F10: import strips non-preset behavior keys")
    checkEq(plugin.user_presets["Evening Notes (2)"].bogus_key, nil, "F10: import drops unknown keys")

    -- Delete falls back active preset to custom
    plugin:deleteUserPreset("Evening Notes")
    checkEq(plugin.cfg.preset, "custom", "F10: deleting active user preset falls back to custom")
    plugin:deleteUserPreset("Evening Notes (2)")

    -- Stale preset name in saved config falls back to custom
    local stale = LinesConfig.normalize({ preset = "Deleted Preset" }, {})
    checkEq(stale.preset, "custom", "F10: stale preset name falls back to custom")

    -- F13: new Dispatcher actions (all rolling=true, set_preset args_func, handlers & notifications)
    local f13_actions = {
        "betweenthelines_toggle",
        "betweenthelines_set_preset",
        "betweenthelines_cycle_preset",
        "betweenthelines_cycle_line_style",
        "betweenthelines_cycle_line_mode",
        "betweenthelines_darker",
        "betweenthelines_lighter",
        "betweenthelines_cycle_book_override",
        "betweenthelines_toggle_footer_mode",
        "betweenthelines_cycle_grid_pattern",
    }
    for _, act in ipairs(f13_actions) do
        check(registered_actions[act] ~= nil, "F13: registers " .. act)
        checkEq(registered_actions[act].rolling, true, "F13: " .. act .. " has rolling=true")
    end
    plugin:saveUserPreset("QuickPick")
    local p_keys, p_labels = registered_actions["betweenthelines_set_preset"].args_func()
    checkEq(#p_keys, #p_labels, "F13: set_preset args_func returns matching keys and labels")
    local found_qp = false
    for i = 1, #p_keys do if p_keys[i] == "QuickPick" then found_qp = true end end
    check(found_qp, "F13: set_preset args_func includes user presets")
    plugin:onBetweenTheLinesSetPreset("graph_paper")
    checkEq(plugin.cfg.grid_pattern, "graph", "F13: SetPreset applies graph_paper")
    plugin:deleteUserPreset("QuickPick")

    plugin:setOption("line_darkness", 25)
    plugin:onBetweenTheLinesDarker()
    checkEq(plugin.cfg.line_darkness, 30, "F13: Darker increases darkness by 5")
    check(last_notification:find("30%%") ~= nil, "F13: Darker notifies new value")
    plugin:onBetweenTheLinesLighter()
    checkEq(plugin.cfg.line_darkness, 25, "F13: Lighter decreases darkness by 5")

    plugin:clearBookOverrides()
    plugin:onBetweenTheLinesCycleBookOverride()
    checkEq(plugin.book_overrides.enabled, true, "F13: cycle book override global -> on")
    plugin:onBetweenTheLinesCycleBookOverride()
    checkEq(plugin.book_overrides.enabled, false, "F13: cycle book override on -> off")
    plugin:onBetweenTheLinesCycleBookOverride()
    checkEq(plugin.book_overrides.enabled, nil, "F13: cycle book override off -> global")

    plugin:setOption("footer_mode", "above_footer")
    plugin:onBetweenTheLinesToggleFooterMode()
    checkEq(plugin.cfg.footer_mode, "behind_footer", "F13: ToggleFooterMode flips to behind_footer")
    plugin:onBetweenTheLinesToggleFooterMode()
    checkEq(plugin.cfg.footer_mode, "above_footer", "F13: ToggleFooterMode flips back to above_footer")

    plugin:setOption("grid_pattern", "rules")
    plugin:onBetweenTheLinesCycleGridPattern()
    checkEq(plugin.cfg.grid_pattern, "graph", "F13: CycleGridPattern rules -> graph")
    plugin:onBetweenTheLinesCycleGridPattern()
    checkEq(plugin.cfg.grid_pattern, "dot_grid", "F13: CycleGridPattern graph -> dot_grid")
    plugin:onBetweenTheLinesCycleGridPattern()
    checkEq(plugin.cfg.grid_pattern, "rules", "F13: CycleGridPattern dot_grid -> rules")

    -- F9: reading ruler clamping, page reset, band position, partial-rect dirty, auto-turn
    for _, act in ipairs({ "betweenthelines_ruler_toggle", "betweenthelines_ruler_next", "betweenthelines_ruler_prev" }) do
        check(registered_actions[act] ~= nil, "F9: registers " .. act)
        checkEq(registered_actions[act].rolling, true, "F9: " .. act .. " has rolling=true")
    end
    plugin:setOption("line_mode", "uniform")
    plugin:onBetweenTheLinesRulerToggle()
    checkEq(plugin.cfg.ruler_enabled, true, "F9: RulerToggle enables ruler")
    mock_view:paintTo(newMockBB(200, 260, TYPE_BB8, 0, 0), 0, 0)
    checkEq(plugin._ruler_index, 1, "F9: starts at line 1")
    checkEq(plugin._ruler_count, 3, "F9: detects 3 lines on page even in uniform mode")
    checkEq(plugin._ruler_band.y0, 60, "F9: ruler band top matches line 1 y0")
    last_dirty_rect = nil
    plugin:onBetweenTheLinesRulerNext()
    checkEq(plugin._ruler_index, 2, "F9: RulerNext advances to line 2")
    check(last_dirty_rect ~= nil and last_dirty_rect.y == 60 and last_dirty_rect.h > 20, "F9: partial-rect dirty covers old+new band")
    mock_view:paintTo(newMockBB(200, 260, TYPE_BB8, 0, 0), 0, 0)
    checkEq(plugin._ruler_band.y0, 84, "F9: ruler band moves to line 2 y0")
    plugin:onBetweenTheLinesRulerNext()
    checkEq(plugin._ruler_index, 3, "F9: RulerNext advances to line 3")
    -- Without auto_turn, next at last line stays at 3 and sends no event
    last_event = nil
    plugin:onBetweenTheLinesRulerNext()
    checkEq(plugin._ruler_index, 3, "F9: clamped at last line without auto_turn")
    checkEq(last_event, nil, "F9: no GotoViewRel without auto_turn")
    -- With auto_turn, next at last line sends GotoViewRel(+1) and resets to 1
    plugin:setOption("ruler_auto_turn", true)
    plugin:onBetweenTheLinesRulerNext()
    check(last_event ~= nil and last_event.name == "GotoViewRel" and last_event.arg == 1, "F9: auto_turn next sends GotoViewRel(+1)")
    checkEq(plugin._ruler_index, 1, "F9: index resets to 1 after forward turn")
    -- Prev at line 1 with auto_turn sends GotoViewRel(-1) and lands on last line after onPageUpdate
    last_event = nil
    plugin:onBetweenTheLinesRulerPrev()
    check(last_event ~= nil and last_event.name == "GotoViewRel" and last_event.arg == -1, "F9: auto_turn prev sends GotoViewRel(-1)")
    plugin:onPageUpdate()
    mock_view:paintTo(newMockBB(200, 260, TYPE_BB8, 0, 0), 0, 0)
    checkEq(plugin._ruler_index, 3, "F9: lands on last line after backward auto-turn")
    -- Normal page update resets index to 1
    plugin:onPageUpdate()
    checkEq(plugin._ruler_index, 1, "F9: normal onPageUpdate resets ruler index to 1")
    plugin:onBetweenTheLinesRulerToggle()
    checkEq(plugin.cfg.ruler_enabled, false, "F9: RulerToggle disables ruler")

    plugin:onCloseDocument()
    checkEq(mock_view.view_modules["betweenthelines"], nil, "onCloseDocument removes view module")
    checkEq(plugin._orig_view_paintTo, nil, "onCloseDocument unhooks view.paintTo")
    checkEq(plugin._orig_footer_paintTo, nil, "onCloseDocument unhooks footer.paintTo")
end

-- ============================================================================
-- 5. Benchmark at Kindle resolution (1072 x 1448)
-- ============================================================================

do
    local W, H = 1072, 1448
    local cfg = LinesConfig.normalize(nil)
    local cols = LinesLayout.computeColumns({
        screen_w = W, screen_h = H,
        margins = { left = 55, right = 55, top = 50, bottom = 50 },
        header_h = 0, footer_h = 40, footer_visible = true,
        visible_pages = 1, cfg = cfg, scale = 1.88,
    })
    local lines = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.88, font_size_px = 36, line_spacing_pct = 110,
    })
    local c = LinesConfig.resolveLineColor(cfg, false, false)
    local bb = newMockBB(W, H, TYPE_BB8, 0, 0)
    local N = 100
    local t0 = os.clock()
    for _ = 1, N do
        LinesRenderer.drawRuledLines(bb, lines, cfg, c, 1.88)
    end
    local t1 = os.clock()
    local ms = ((t1 - t0) / N) * 1000
    io.write(string.format("\nBenchmark (1072x1448 BB8, %d ruled lines): %.3f ms / page\n", #lines, ms))
    check(ms < 10, "per-page draw under 10ms")

    -- F8 benchmark: alternating shaded bands (half the page shaded)
    cfg.alternate_bands = true
    local b_items = LinesLayout.computeAlternateBands(cols, lines, 46, cfg, 1.88)
    for i = 1, #lines do b_items[#b_items + 1] = lines[i] end
    local bc = LinesConfig.resolveColors(cfg, false, false)
    local b_runs = 20
    local tb0 = os.clock()
    for _ = 1, b_runs do
        LinesRenderer.drawItems(bb, b_items, bc, cfg, 1.88)
    end
    local tb1 = os.clock()
    local b_ms = ((tb1 - tb0) / b_runs) * 1000
    io.write(string.format("Benchmark (1072x1448 BB8, alternating bands): %.3f ms / page\n", b_ms))
    check(b_ms < 10, "F8: alternating shaded bands draw under 10ms")
    cfg.alternate_bands = false

    -- F7 benchmark: graph grid
    cfg.grid_pattern = "graph"
    local g_bench = LinesLayout.applyGridPattern(cols, lines, 46, cfg, 1.88)
    local tg0 = os.clock()
    for _ = 1, b_runs do
        LinesRenderer.drawItems(bb, g_bench, bc, cfg, 1.88)
    end
    local tg1 = os.clock()
    local g_ms = ((tg1 - tg0) / b_runs) * 1000
    io.write(string.format("Benchmark (1072x1448 BB8, graph grid %d items): %.3f ms / page\n", #g_bench, g_ms))
    check(g_ms < 10, "F7: graph grid draw under 10ms")
    cfg.grid_pattern = "rules"
end

io.write(string.format("Results: %d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
