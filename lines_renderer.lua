--[[--
High-performance LuaJIT FFI ruled-line renderer for Between the Lines.

Draws solid, dotted, or dashed horizontal ruled lines (1px or 2px) directly
onto a KOReader BlitBuffer using multiply blending (`out = (P * B + 127) / 255`),
which preserves anti-aliased text glyphs and descenders so ink always sits
cleanly on top of the lines.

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

local function getTraversal(rot, pw, ph, stride, bpp, x0, y0)
    if rot == 0 then
        return y0 * stride + x0 * bpp, bpp
    elseif rot == 1 then
        return x0 * stride + (pw - y0 - 1) * bpp, stride
    elseif rot == 2 then
        return (ph - y0 - 1) * stride + (pw - x0 - 1) * bpp, -bpp
    else -- rot == 3
        return (ph - x0 - 1) * stride + y0 * bpp, -stride
    end
end

--- Multiply-composite dynamic ruled lines onto `bb`.
-- @tparam BlitBuffer bb target buffer
-- @tparam table lines array of `{ x0, x1, y }`
-- @tparam table cfg normalized LinesConfig
-- @tparam table color result of LinesConfig.resolveLineColor()
-- @tparam number scale DPI scale factor
function LinesRenderer.drawRuledLines(bb, lines, cfg, color, scale)
    if not bb or not lines or #lines == 0 or not color then
        return
    end
    local bb_w = bb:getWidth()
    local bb_h = bb:getHeight()
    local style = cfg.line_style or "solid"
    local thickness = cfg.line_thickness == 2 and 2 or 1
    scale = scale or 1.0

    local lr, lg, lb, l8 = color.r, color.g, color.b, color.g8
    if lr == 255 and lg == 255 and lb == 255 and l8 == 255 then
        return
    end

    local on_len, period
    if style == "dotted" then
        on_len = max(1, floor(1.5 * scale + 0.5))
        local gap = max(3, floor(4.5 * scale + 0.5))
        period = on_len + gap
    elseif style == "dashed" then
        on_len = max(4, floor(7 * scale + 0.5))
        local gap = max(3, floor(5 * scale + 0.5))
        period = on_len + gap
    end

    local bb_type = bb:getType()
    local is_inv = (bb:getInverse() == 1)

    if bb_type == TYPE_BB8 then
        local data = ffi.cast(uint8pt, bb.data)
        local rot = bb:getRotation()
        local pw = tonumber(bb.w)
        local ph = tonumber(bb.h)
        local stride = tonumber(bb.stride)

        for i = 1, #lines do
            local seg = lines[i]
            local x0 = max(0, floor(seg.x0))
            local x1 = min(bb_w - 1, floor(seg.x1))
            local y_base = floor(seg.y)
            if x1 >= x0 then
                for t = 0, thickness - 1 do
                    local y = y_base + t
                    if y >= 0 and y < bb_h then
                        local p_idx, step_x = getTraversal(rot, pw, ph, stride, 1, x0, y)
                        if not period then
                            if not is_inv then
                                for _ = x0, x1 do
                                    local p = data[p_idx]
                                    if p ~= 0 then
                                        data[p_idx] = floor((p * l8 + 127) / 255)
                                    end
                                    p_idx = p_idx + step_x
                                end
                            else
                                for _ = x0, x1 do
                                    local lp = 255 - data[p_idx]
                                    if lp ~= 0 then
                                        data[p_idx] = 255 - floor((lp * l8 + 127) / 255)
                                    end
                                    p_idx = p_idx + step_x
                                end
                            end
                        else
                            local phase = 0
                            if not is_inv then
                                for _ = x0, x1 do
                                    if phase < on_len then
                                        local p = data[p_idx]
                                        if p ~= 0 then
                                            data[p_idx] = floor((p * l8 + 127) / 255)
                                        end
                                    end
                                    phase = phase + 1
                                    if phase == period then phase = 0 end
                                    p_idx = p_idx + step_x
                                end
                            else
                                for _ = x0, x1 do
                                    if phase < on_len then
                                        local lp = 255 - data[p_idx]
                                        if lp ~= 0 then
                                            data[p_idx] = 255 - floor((lp * l8 + 127) / 255)
                                        end
                                    end
                                    phase = phase + 1
                                    if phase == period then phase = 0 end
                                    p_idx = p_idx + step_x
                                end
                            end
                        end
                    end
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

        for i = 1, #lines do
            local seg = lines[i]
            local x0 = max(0, floor(seg.x0))
            local x1 = min(bb_w - 1, floor(seg.x1))
            local y_base = floor(seg.y)
            if x1 >= x0 then
                for t = 0, thickness - 1 do
                    local y = y_base + t
                    if y >= 0 and y < bb_h then
                        local p_idx, step_x = getTraversal(rot, pw, ph, stride, bpp, x0, y)
                        local phase = 0
                        for _ = x0, x1 do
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
                            p_idx = p_idx + step_x
                        end
                    end
                end
            end
        end
        return
    end

    -- Generic fallback (BB4, BB8A, BBRGB16)
    local is_bb_rgb = bb:isRGB()
    local has_alpha = (bb_type == TYPE_BB8A)
    for i = 1, #lines do
        local seg = lines[i]
        local x0 = max(0, floor(seg.x0))
        local x1 = min(bb_w - 1, floor(seg.x1))
        local y_base = floor(seg.y)
        if x1 >= x0 then
            for t = 0, thickness - 1 do
                local y = y_base + t
                if y >= 0 and y < bb_h then
                    local phase = 0
                    for x = x0, x1 do
                        if not period or phase < on_len then
                            local cur = bb:getPixel(x, y)
                            if is_bb_rgb then
                                local nr = floor((cur:getR() * lr + 127) / 255)
                                local ng = floor((cur:getG() * lg + 127) / 255)
                                local nb = floor((cur:getB() * lb + 127) / 255)
                                bb:setPixel(x, y, ColorRGB24(nr, ng, nb))
                            else
                                local nv = floor((cur:getColor8().a * l8 + 127) / 255)
                                if has_alpha then
                                    bb:setPixel(x, y, Color8A(nv, cur:getAlpha()))
                                else
                                    bb:setPixel(x, y, Color8(nv))
                                end
                            end
                        end
                        if period then
                            phase = phase + 1
                            if phase == period then phase = 0 end
                        end
                    end
                end
            end
        end
    end
end

return LinesRenderer
