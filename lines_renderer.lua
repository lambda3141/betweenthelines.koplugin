--[[--
High-performance LuaJIT FFI drawing primitives for Between the Lines.

Provides multiply-blended primitives (`out = (P * B + 127) / 255`) so black
ink and anti-aliased descenders always sit cleanly on top of rules, margins,
dots, and shaded bands:
  - blendHSpan(bb, x0, x1, y, color, pattern)
  - blendVSpan(bb, x, y0, y1, color, pattern)
  - blendRect(bb, x0, y0, x1, y1, color)
  - blendDot(bb, x, y, size, color)
  - drawItems(bb, items, colors_by_role, cfg, scale)
  - clipItems(items, y0, y1, extra_bottom)
  - drawRuledLines(bb, lines, cfg, color, scale) (wrapper around drawItems)

Supports fast FFI paths for TYPE_BB8, TYPE_BBRGB24, and TYPE_BBRGB32 across
all 4 rotations plus a generic fallback for BB4, BB8A, and BBRGB16, and both
HW-invert (`bb:getInverse() == 0`) and SW-invert (`bb:getInverse() == 1`)
Night Mode.

@module lines_renderer
--]]

local ffi = require("ffi")
local Blitbuffer = require("ffi/blitbuffer")

local floor = math.floor
local min = math.min
local max = math.max

local uint8pt = ffi.typeof("uint8_t*")

local TYPE_BB8 = Blitbuffer.TYPE_BB8
local TYPE_BB8A = Blitbuffer.TYPE_BB8A
local TYPE_BBRGB24 = Blitbuffer.TYPE_BBRGB24
local TYPE_BBRGB32 = Blitbuffer.TYPE_BBRGB32
local Color8 = Blitbuffer.Color8
local Color8A = Blitbuffer.Color8A
local ColorRGB24 = Blitbuffer.ColorRGB24

local LinesRenderer = {}

--- Compute starting physical byte offset and logical (step_x, step_y) deltas.
local function getTraversal(rot, pw, ph, stride, bpp, x0, y0)
    if rot == 0 then
        return y0 * stride + x0 * bpp, bpp, stride
    elseif rot == 1 then
        return x0 * stride + (pw - y0 - 1) * bpp, stride, -bpp
    elseif rot == 2 then
        return (ph - y0 - 1) * stride + (pw - x0 - 1) * bpp, -bpp, -stride
    else -- rot == 3
        return (ph - x0 - 1) * stride + y0 * bpp, -stride, bpp
    end
end

local function isIdentityColor(color)
    return not color or (color.r == 255 and color.g == 255 and color.b == 255 and color.g8 == 255)
end

--- Resolve dot/dash pattern `{ on_len, period }` (or nil for solid).
function LinesRenderer.resolvePattern(style, scale)
    scale = scale or 1.0
    if style == "dotted" then
        local on_len = max(1, floor(1.5 * scale + 0.5))
        local gap = max(3, floor(4.5 * scale + 0.5))
        return { on_len = on_len, period = on_len + gap }
    elseif style == "dashed" then
        local on_len = max(4, floor(7 * scale + 0.5))
        local gap = max(3, floor(5 * scale + 0.5))
        return { on_len = on_len, period = on_len + gap }
    end
    return nil
end

--- Core 1D multiply-blend along either logical X (`vertical=false`) or logical Y (`vertical=true`).
local function blendLinear(bb, x0, y0, count, vertical, color, pattern)
    if count <= 0 or isIdentityColor(color) then
        return
    end
    local lr, lg, lb, l8 = color.r, color.g, color.b, color.g8
    local on_len = pattern and pattern.on_len or nil
    local period = pattern and pattern.period or nil

    local bb_type = bb:getType()
    local is_inv = (bb:getInverse() == 1)

    if bb_type == TYPE_BB8 then
        local data = ffi.cast(uint8pt, bb.data)
        local rot = bb:getRotation()
        local pw = tonumber(bb.w)
        local ph = tonumber(bb.h)
        local stride = tonumber(bb.stride)
        local p_idx, step_x, step_y = getTraversal(rot, pw, ph, stride, 1, x0, y0)
        local step = vertical and step_y or step_x

        if not period then
            if not is_inv then
                for _ = 1, count do
                    local p = data[p_idx]
                    if p ~= 0 then
                        data[p_idx] = floor((p * l8 + 127) / 255)
                    end
                    p_idx = p_idx + step
                end
            else
                for _ = 1, count do
                    local lp = 255 - data[p_idx]
                    if lp ~= 0 then
                        data[p_idx] = 255 - floor((lp * l8 + 127) / 255)
                    end
                    p_idx = p_idx + step
                end
            end
        else
            local phase = 0
            if not is_inv then
                for _ = 1, count do
                    if phase < on_len then
                        local p = data[p_idx]
                        if p ~= 0 then
                            data[p_idx] = floor((p * l8 + 127) / 255)
                        end
                    end
                    phase = phase + 1
                    if phase == period then phase = 0 end
                    p_idx = p_idx + step
                end
            else
                for _ = 1, count do
                    if phase < on_len then
                        local lp = 255 - data[p_idx]
                        if lp ~= 0 then
                            data[p_idx] = 255 - floor((lp * l8 + 127) / 255)
                        end
                    end
                    phase = phase + 1
                    if phase == period then phase = 0 end
                    p_idx = p_idx + step
                end
            end
        end
        return
    end

    if bb_type == TYPE_BBRGB24 or bb_type == TYPE_BBRGB32 then
        local bpp = (bb_type == TYPE_BBRGB32) and 4 or 3
        local data = ffi.cast(uint8pt, bb.data)
        local rot = bb:getRotation()
        local pw = tonumber(bb.w)
        local ph = tonumber(bb.h)
        local stride = tonumber(bb.stride)
        local p_idx, step_x, step_y = getTraversal(rot, pw, ph, stride, bpp, x0, y0)
        local step = vertical and step_y or step_x
        local phase = 0

        for _ = 1, count do
            if not period or phase < on_len then
                if not is_inv then
                    local pr = data[p_idx]
                    local pg = data[p_idx + 1]
                    local pb = data[p_idx + 2]
                    if pr ~= 0 then data[p_idx] = floor((pr * lr + 127) / 255) end
                    if pg ~= 0 then data[p_idx + 1] = floor((pg * lg + 127) / 255) end
                    if pb ~= 0 then data[p_idx + 2] = floor((pb * lb + 127) / 255) end
                else
                    local pr = 255 - data[p_idx]
                    local pg = 255 - data[p_idx + 1]
                    local pb = 255 - data[p_idx + 2]
                    if pr ~= 0 then data[p_idx] = 255 - floor((pr * lr + 127) / 255) end
                    if pg ~= 0 then data[p_idx + 1] = 255 - floor((pg * lg + 127) / 255) end
                    if pb ~= 0 then data[p_idx + 2] = 255 - floor((pb * lb + 127) / 255) end
                end
            end
            if period then
                phase = phase + 1
                if phase == period then phase = 0 end
            end
            p_idx = p_idx + step
        end
        return
    end

    -- Generic fallback (BB4, BB8A, BBRGB16)
    local is_bb_rgb = bb:isRGB()
    local has_alpha = (bb_type == TYPE_BB8A)
    local phase = 0
    for i = 0, count - 1 do
        if not period or phase < on_len then
            local px = vertical and x0 or (x0 + i)
            local py = vertical and (y0 + i) or y0
            local cur = bb:getPixel(px, py)
            if is_bb_rgb then
                local nr = floor((cur:getR() * lr + 127) / 255)
                local ng = floor((cur:getG() * lg + 127) / 255)
                local nb = floor((cur:getB() * lb + 127) / 255)
                bb:setPixel(px, py, ColorRGB24(nr, ng, nb))
            else
                local nv = floor((cur:getColor8().a * l8 + 127) / 255)
                if has_alpha then
                    bb:setPixel(px, py, Color8A(nv, cur:getAlpha()))
                else
                    bb:setPixel(px, py, Color8(nv))
                end
            end
        end
        if period then
            phase = phase + 1
            if phase == period then phase = 0 end
        end
    end
end

--- Multiply-blend a horizontal span `[x0..x1]` at row `y`.
function LinesRenderer.blendHSpan(bb, x0, x1, y, color, pattern)
    if not bb or isIdentityColor(color) then
        return
    end
    local bb_w = bb:getWidth()
    local bb_h = bb:getHeight()
    local iy = floor(y)
    if iy < 0 or iy >= bb_h then
        return
    end
    local sx0 = max(0, floor(x0))
    local sx1 = min(bb_w - 1, floor(x1))
    if sx1 < sx0 then
        return
    end
    blendLinear(bb, sx0, iy, sx1 - sx0 + 1, false, color, pattern)
end

--- Multiply-blend a vertical span `[y0..y1]` at column `x`.
function LinesRenderer.blendVSpan(bb, x, y0, y1, color, pattern)
    if not bb or isIdentityColor(color) then
        return
    end
    local bb_w = bb:getWidth()
    local bb_h = bb:getHeight()
    local ix = floor(x)
    if ix < 0 or ix >= bb_w then
        return
    end
    local sy0 = max(0, floor(y0))
    local sy1 = min(bb_h - 1, floor(y1))
    if sy1 < sy0 then
        return
    end
    blendLinear(bb, ix, sy0, sy1 - sy0 + 1, true, color, pattern)
end

-- Build a 256-entry uint8 LUT for fast solid multiply blending on BB8 / RGB rects
local lut_cache_bb8 = {}
local function getMulLUT(factor, is_inv)
    local key = factor * 2 + (is_inv and 1 or 0)
    local lut = lut_cache_bb8[key]
    if not lut then
        lut = ffi.new("uint8_t[256]")
        if not is_inv then
            lut[0] = 0
            for p = 1, 255 do
                lut[p] = floor((p * factor + 127) / 255)
            end
        else
            for raw = 0, 255 do
                local lp = 255 - raw
                if lp == 0 then
                    lut[raw] = 255
                else
                    lut[raw] = 255 - floor((lp * factor + 127) / 255)
                end
            end
        end
        lut_cache_bb8[key] = lut
    end
    return lut
end

--- Multiply-blend a solid rectangle `[x0..x1] x [y0..y1]`.
function LinesRenderer.blendRect(bb, x0, y0, x1, y1, color)
    if not bb or isIdentityColor(color) then
        return
    end
    local bb_w = bb:getWidth()
    local bb_h = bb:getHeight()
    local rx0 = max(0, floor(x0))
    local ry0 = max(0, floor(y0))
    local rx1 = min(bb_w - 1, floor(x1))
    local ry1 = min(bb_h - 1, floor(y1))
    if rx1 < rx0 or ry1 < ry0 then
        return
    end

    local bb_type = bb:getType()
    local is_inv = (bb:getInverse() == 1)

    if bb_type == TYPE_BB8 then
        local data = ffi.cast(uint8pt, bb.data)
        local rot = bb:getRotation()
        local pw = tonumber(bb.w)
        local ph = tonumber(bb.h)
        local stride = tonumber(bb.stride)
        local row_base, step_x, step_y = getTraversal(rot, pw, ph, stride, 1, rx0, ry0)
        local lut = getMulLUT(color.g8, is_inv)
        local cols = rx1 - rx0 + 1
        for _ = ry0, ry1 do
            local p = row_base
            for _c = 1, cols do
                data[p] = lut[data[p]]
                p = p + step_x
            end
            row_base = row_base + step_y
        end
        return
    end

    if bb_type == TYPE_BBRGB24 or bb_type == TYPE_BBRGB32 then
        local bpp = (bb_type == TYPE_BBRGB32) and 4 or 3
        local data = ffi.cast(uint8pt, bb.data)
        local rot = bb:getRotation()
        local pw = tonumber(bb.w)
        local ph = tonumber(bb.h)
        local stride = tonumber(bb.stride)
        local row_base, step_x, step_y = getTraversal(rot, pw, ph, stride, bpp, rx0, ry0)
        local lut_r = getMulLUT(color.r, is_inv)
        local lut_g = getMulLUT(color.g, is_inv)
        local lut_b = getMulLUT(color.b, is_inv)
        local cols = rx1 - rx0 + 1
        for _ = ry0, ry1 do
            local p = row_base
            for _c = 1, cols do
                data[p] = lut_r[data[p]]
                data[p + 1] = lut_g[data[p + 1]]
                data[p + 2] = lut_b[data[p + 2]]
                p = p + step_x
            end
            row_base = row_base + step_y
        end
        return
    end

    for y = ry0, ry1 do
        blendLinear(bb, rx0, y, rx1 - rx0 + 1, false, color, nil)
    end
end

--- Multiply-blend a small square dot of `size x size` pixels centered near `(x, y)`.
function LinesRenderer.blendDot(bb, x, y, size, color)
    local s = max(1, floor((size or 2) + 0.5))
    local half = floor(s / 2)
    local x0 = floor(x) - half
    local y0 = floor(y) - half
    LinesRenderer.blendRect(bb, x0, y0, x0 + s - 1, y0 + s - 1, color)
end

--- Clip heterogeneous draw items to the vertical strip `[y0, y1]`.
function LinesRenderer.clipItems(items, y0, y1, extra_bottom)
    if not items or #items == 0 then
        return {}
    end
    local extra = extra_bottom or 2
    local out = {}
    for i = 1, #items do
        local it = items[i]
        local kind = it.kind or "h"
        if kind == "h" then
            if it.y + extra >= y0 and it.y <= y1 then
                out[#out + 1] = it
            end
        elseif kind == "v" then
            local cy0 = max(y0, it.y0)
            local cy1 = min(y1, it.y1)
            if cy1 >= cy0 then
                out[#out + 1] = {
                    kind = "v",
                    x = it.x,
                    y0 = cy0,
                    y1 = cy1,
                    role = it.role,
                    style = it.style,
                    thickness = it.thickness,
                }
            end
        elseif kind == "band" then
            local cy0 = max(y0, it.y0)
            local cy1 = min(y1, it.y1)
            if cy1 >= cy0 then
                out[#out + 1] = {
                    kind = "band",
                    x0 = it.x0,
                    y0 = cy0,
                    x1 = it.x1,
                    y1 = cy1,
                    role = it.role,
                }
            end
        elseif kind == "dot" then
            local half = floor(max(1, it.size or 2) / 2) + 1
            if it.y + half >= y0 and it.y - half <= y1 then
                out[#out + 1] = it
            end
        end
    end
    return out
end

function LinesRenderer.getDoubleGap(scale)
    return max(2, floor(2 * (scale or 1.0) + 0.5))
end

function LinesRenderer.getRuleHeight(cfg, scale)
    local thick = (cfg and cfg.line_thickness == 2) and 2 or 1
    if cfg and cfg.line_style == "double" then
        return thick * 2 + LinesRenderer.getDoubleGap(scale)
    end
    return thick
end

--- Draw heterogeneous items `{ kind = "h"|"v"|"band"|"dot", role = ... }` onto `bb`.
function LinesRenderer.drawItems(bb, items, colors_by_role, cfg, scale)
    if not bb or not items or #items == 0 or not colors_by_role then
        return
    end
    scale = scale or 1.0
    local default_style = (cfg and cfg.line_style) or "solid"
    local default_thickness = (cfg and cfg.line_thickness == 2) and 2 or 1
    local default_pattern = LinesRenderer.resolvePattern(default_style, scale)

    local pattern_cache = { [default_style] = default_pattern or false }
    local function getPattern(style)
        local p = pattern_cache[style]
        if p == nil then
            p = LinesRenderer.resolvePattern(style, scale) or false
            pattern_cache[style] = p
        end
        return p ~= false and p or nil
    end

    for i = 1, #items do
        local it = items[i]
        local kind = it.kind or "h"
        local role = it.role or "rule"
        local color = colors_by_role[role] or colors_by_role.rule
        if color and not isIdentityColor(color) then
            if kind == "h" then
                local thick = it.thickness or default_thickness
                local style = it.style or default_style
                if style == "double" then
                    local gap = LinesRenderer.getDoubleGap(scale)
                    for t = 0, thick - 1 do
                        LinesRenderer.blendHSpan(bb, it.x0, it.x1, it.y + t, color, nil)
                        LinesRenderer.blendHSpan(bb, it.x0, it.x1, it.y + gap + thick + t, color, nil)
                    end
                else
                    local pat = getPattern(style)
                    for t = 0, thick - 1 do
                        LinesRenderer.blendHSpan(bb, it.x0, it.x1, it.y + t, color, pat)
                    end
                end
            elseif kind == "v" then
                local thick = it.thickness or default_thickness
                local style = it.style
                if style == "double" then
                    local gap = LinesRenderer.getDoubleGap(scale)
                    for t = 0, thick - 1 do
                        LinesRenderer.blendVSpan(bb, it.x + t, it.y0, it.y1, color, nil)
                        LinesRenderer.blendVSpan(bb, it.x + gap + thick + t, it.y0, it.y1, color, nil)
                    end
                else
                    local pat = style and getPattern(style) or nil
                    for t = 0, thick - 1 do
                        LinesRenderer.blendVSpan(bb, it.x + t, it.y0, it.y1, color, pat)
                    end
                end
            elseif kind == "band" then
                LinesRenderer.blendRect(bb, it.x0, it.y0, it.x1, it.y1, color)
            elseif kind == "dot" then
                LinesRenderer.blendDot(bb, it.x, it.y, it.size or max(2, floor(default_thickness * 1.5 + 0.5)), color)
            end
        end
    end
end

--- Thin wrapper kept for backwards compatibility with existing callers/tests.
function LinesRenderer.drawRuledLines(bb, lines, cfg, color, scale)
    LinesRenderer.drawItems(bb, lines, { rule = color }, cfg, scale)
end

return LinesRenderer
