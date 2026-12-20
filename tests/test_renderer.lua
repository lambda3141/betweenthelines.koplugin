-- Unit tests for lines_renderer.lua (all buffer types incl. BB4 & RGB16, rotations, golden matrix, primitives, F5)
return function(H, plugin_dir)
    local check, checkEq = H.check, H.checkEq
    local LinesConfig = require("lines_config")
    local LinesLayout = require("lines_layout")
    local LinesRenderer = require("lines_renderer")

    local W, Hh = 200, 260
    local cfg = LinesConfig.normalize(nil)
    local cols = LinesLayout.computeColumns({
        screen_w = W, screen_h = Hh,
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

    -- Fast FFI paths (BB8, RGB24, RGB32) + generic fallback (BB8A, RGB16) across all 4 rotations
    for _, btype in ipairs({ H.TYPE_BB8, H.TYPE_BBRGB24, H.TYPE_BBRGB32, H.TYPE_BB8A, H.TYPE_BBRGB16 }) do
        for rot = 0, 3 do
            local bb = H.newMockBB(W, Hh, btype, rot, 0)
            bb:setPixel(test_lx, test_ly, H.makeColor8(0))
            bb:setPixel(test_lx + 1, test_ly, H.makeColor8(128))
            LinesRenderer.drawRuledLines(bb, lines, cfg, day_c, 1.0)
            checkEq(bb:getPixel(2, 2):getColor8().a, 255, string.format("btype=%d rot=%d edge white", btype, rot))
            checkEq(bb:getPixel(test_lx, test_ly):getColor8().a, 0, string.format("btype=%d rot=%d ink untouched", btype, rot))
            checkEq(bb:getPixel(test_lx + 1, test_ly):getColor8().a, expected_aa, string.format("btype=%d rot=%d AA blend", btype, rot))
            checkEq(bb:getPixel(test_lx + 2, test_ly):getColor8().a, day_c.g8, string.format("btype=%d rot=%d line exact", btype, rot))
        end
    end

    -- Section 7: BB4 4-bit grayscale generic fallback across all 4 rotations
    for rot = 0, 3 do
        local bb4 = H.newMockBB(W, Hh, H.TYPE_BB4, rot, 0)
        bb4:setPixel(test_lx, test_ly, H.makeColor8(0))
        LinesRenderer.drawRuledLines(bb4, lines, cfg, day_c, 1.0)
        checkEq(bb4:getPixel(2, 2):getColor8().a, 255, "BB4 rot=" .. rot .. " edge white")
        checkEq(bb4:getPixel(test_lx, test_ly):getColor8().a, 0, "BB4 rot=" .. rot .. " black ink preserved")
        local q_expected = math.floor(day_c.g8 / 17 + 0.5) * 17
        checkEq(bb4:getPixel(test_lx + 2, test_ly):getColor8().a, q_expected, "BB4 rot=" .. rot .. " rule quantized cleanly")
    end

    -- HW-invert vs SW-invert Night Mode match bit-for-bit
    local night_c = LinesConfig.resolveLineColor(cfg, true, false)
    local hw_bb = H.newMockBB(W, Hh, H.TYPE_BB8, 0, 0)
    local sw_bb = H.newMockBB(W, Hh, H.TYPE_BB8, 0, 1)
    hw_bb:setPixel(test_lx, test_ly, H.makeColor8(0))
    sw_bb:setPixel(test_lx, test_ly, H.makeColor8(0))
    hw_bb:setPixel(test_lx + 1, test_ly, H.makeColor8(128))
    sw_bb:setPixel(test_lx + 1, test_ly, H.makeColor8(128))
    LinesRenderer.drawRuledLines(hw_bb, lines, cfg, night_c, 1.0)
    LinesRenderer.drawRuledLines(sw_bb, lines, cfg, night_c, 1.0)
    for _, pt in ipairs({ { 2, 2 }, { test_lx, test_ly }, { test_lx + 1, test_ly }, { test_lx + 2, test_ly } }) do
        checkEq(hw_bb:getDisplayedGray(pt[1], pt[2], true), sw_bb:getDisplayedGray(pt[1], pt[2], false),
            string.format("HW vs SW night match at (%d,%d)", pt[1], pt[2]))
    end

    -- Dotted & dashed styles
    for _, style in ipairs({ "dotted", "dashed" }) do
        cfg.line_style = style
        local bb = H.newMockBB(W, Hh, H.TYPE_BB8, 0, 0)
        LinesRenderer.drawRuledLines(bb, { lines[3] }, cfg, day_c, 1.0)
        local painted, blank = 0, 0
        for x = lines[3].x0, lines[3].x1 do
            if bb:getPixel(x, test_ly).a < 255 then painted = painted + 1 else blank = blank + 1 end
        end
        check(painted > 5 and blank > 5, style .. " alternates painted/blank")
    end

    -- 192-case golden render matrix
    local golden = dofile(plugin_dir .. "/tests/golden_render.lua")
    local g_lines = { { x0 = 6, x1 = 57, y = 10 }, { x0 = 10, x1 = 53, y = 24 }, { x0 = 6, x1 = 57, y = 38 } }
    local g_btypes = { { "BB8", H.TYPE_BB8 }, { "RGB24", H.TYPE_BBRGB24 }, { "RGB32", H.TYPE_BBRGB32 }, { "BB8A", H.TYPE_BB8A } }
    for _, bt in ipairs(g_btypes) do
        for rot = 0, 3 do
            for _, style in ipairs({ "solid", "dotted", "dashed" }) do
                for _, mode in ipairs({ { "day", false, 0 }, { "night", true, 1 } }) do
                    for _, thick in ipairs({ 1, 2 }) do
                        local gbb = H.newMockBB(64, 48, bt[2], rot, mode[3])
                        gbb:setPixel(20, 10, H.makeColor8(0))
                        gbb:setPixel(21, 10, H.makeColor8(128))
                        gbb:setPixel(22, 24, H.makeColor8(64))
                        local gcfg = LinesConfig.normalize({ line_style = style, line_thickness = thick, line_darkness = 28, line_tint = "notebook_blue" })
                        local gc = LinesConfig.resolveLineColor(gcfg, mode[2], gbb:isRGB())
                        LinesRenderer.drawRuledLines(gbb, g_lines, gcfg, gc, 1.0)
                        local gkey = string.format("%s_r%d_%s_%s_t%d", bt[1], rot, style, mode[1], thick)
                        checkEq(H.fnv1a(gbb.data, gbb.stride * gbb.h), golden[gkey], "golden " .. gkey)
                    end
                end
            end
        end
    end

    -- Primitives: blendVSpan across all 4 rotations, blendRect, blendDot, clipItems, F5 double
    for _, btype in ipairs({ H.TYPE_BB8, H.TYPE_BBRGB24, H.TYPE_BBRGB32, H.TYPE_BB8A }) do
        for rot = 0, 3 do
            local vbb = H.newMockBB(64, 48, btype, rot, 0)
            vbb:setPixel(12, 15, H.makeColor8(0))
            LinesRenderer.blendVSpan(vbb, 12, 8, 40, day_c, nil)
            checkEq(vbb:getPixel(12, 8):getColor8().a, day_c.g8, string.format("blendVSpan start b=%d r=%d", btype, rot))
            checkEq(vbb:getPixel(12, 15):getColor8().a, 0, string.format("blendVSpan ink b=%d r=%d", btype, rot))
            checkEq(vbb:getPixel(12, 40):getColor8().a, day_c.g8, string.format("blendVSpan end b=%d r=%d", btype, rot))
            checkEq(vbb:getPixel(11, 20):getColor8().a, 255, string.format("blendVSpan neighbor white b=%d r=%d", btype, rot))
        end
    end

    local rbb = H.newMockBB(64, 48, H.TYPE_BB8, 0, 0)
    rbb:setPixel(20, 20, H.makeColor8(0))
    LinesRenderer.blendRect(rbb, 10, 10, 30, 30, day_c)
    checkEq(rbb:getPixel(15, 15).a, day_c.g8, "blendRect interior")
    checkEq(rbb:getPixel(20, 20).a, 0, "blendRect preserves ink")
    checkEq(rbb:getPixel(5, 5).a, 255, "blendRect exterior")

    local dbb = H.newMockBB(64, 48, H.TYPE_BB8, 0, 0)
    LinesRenderer.blendDot(dbb, 20, 20, 3, day_c)
    checkEq(dbb:getPixel(20, 20).a, day_c.g8, "blendDot center")
    checkEq(dbb:getPixel(19, 19).a, day_c.g8, "blendDot corner")
    checkEq(dbb:getPixel(18, 20).a, 255, "blendDot outside")

    local clipped = LinesRenderer.clipItems({
        { kind = "h", x0 = 0, x1 = 50, y = 10 },
        { kind = "h", x0 = 0, x1 = 50, y = 40 },
        { kind = "v", x = 5, y0 = 10, y1 = 45 },
        { kind = "band", x0 = 0, y0 = 20, x1 = 50, y1 = 45 },
        { kind = "dot", x = 10, y = 42, size = 2 },
    }, 35, 48, 2)
    checkEq(#clipped, 4, "clipItems keeps 4 intersecting items")
    checkEq(clipped[2].y0, 35, "clipItems clamps v.y0")
    checkEq(clipped[3].y0, 35, "clipItems clamps band.y0")

    local dbl_bb = H.newMockBB(64, 48, H.TYPE_BB8, 0, 0)
    local dbl_cfg = LinesConfig.normalize({ line_style = "double", line_thickness = 1, line_darkness = 25 })
    local dbl_c = LinesConfig.resolveLineColor(dbl_cfg, false, false)
    LinesRenderer.drawRuledLines(dbl_bb, { { x0 = 5, x1 = 55, y = 20 } }, dbl_cfg, dbl_c, 1.0)
    checkEq(dbl_bb:getPixel(25, 20).a, dbl_c.g8, "F5: double row 1")
    checkEq(dbl_bb:getPixel(25, 21).a, 255, "F5: double gap 1")
    checkEq(dbl_bb:getPixel(25, 22).a, 255, "F5: double gap 2")
    checkEq(dbl_bb:getPixel(25, 23).a, dbl_c.g8, "F5: double row 2")
    local dbl_extra = LinesRenderer.getRuleHeight(dbl_cfg, 1.0)
    checkEq(#LinesRenderer.clipItems({ { kind = "h", x0 = 5, x1 = 55, y = 32 } }, 35, 48, dbl_extra), 1, "F5: strip catches 2nd row")
end
