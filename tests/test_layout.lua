-- Unit tests for lines_layout.lua (B2, B4, F1, F2, F3, F4, F6, F7, F8, F9, F15)
return function(H)
    local check, checkEq, checkNear = H.check, H.checkEq, H.checkNear
    local LinesConfig = require("lines_config")
    local LinesLayout = require("lines_layout")
    local LinesRenderer = require("lines_renderer")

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
        { x0 = 304, y0 = 217, x1 = 930, y1 = 242 },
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

    -- B4: book-wide step_y histogram
    local br = LinesLayout.newBookRhythm()
    local short_page = { { { x0 = 70, y0 = 100, x1 = 500, y1 = 120 }, { x0 = 70, y0 = 150, x1 = 500, y1 = 170 } } }
    LinesLayout.updateBookRhythm(br, "p:1", short_page, 34)
    checkEq(br.samples, 0, "B4: 2-line page is ignored for calibration")
    checkEq(br.step_y, nil, "B4: step_y stays nil after 2-line page")

    local toc_page = { {
        { x0 = 70, y0 = 100, x1 = 500, y1 = 120 },
        { x0 = 70, y0 = 122, x1 = 500, y1 = 142 },
        { x0 = 70, y0 = 153, x1 = 500, y1 = 173 },
        { x0 = 70, y0 = 197, x1 = 500, y1 = 217 },
        { x0 = 70, y0 = 249, x1 = 500, y1 = 269 },
    } }
    LinesLayout.updateBookRhythm(br, "p:2", toc_page, 34)
    checkEq(br.samples, 0, "B4: irregular TOC page does not pollute step histogram")

    local normal_lines = {}
    for i = 0, 13 do
        normal_lines[#normal_lines + 1] = { x0 = 70, y0 = 100 + i * 36, x1 = 900, y1 = 126 + i * 36 }
    end
    LinesLayout.updateBookRhythm(br, "p:3", { normal_lines }, 34)
    checkNear(br.step_y, 36, 0.2, "B4: normal page sets accurate step_y=36")
    checkEq(br.frozen, true, "B4: rhythm freezes after >= 12 samples")

    -- B2: per_page vs fixed uniform anchoring
    local page_a = {
        { x0 = 70, y0 = 60, x1 = 420, y1 = 112 },
        { x0 = 70, y0 = 192, x1 = 900, y1 = 218 },
        { x0 = 70, y0 = 228, x1 = 900, y1 = 254 },
        { x0 = 70, y0 = 264, x1 = 900, y1 = 290 },
        { x0 = 70, y0 = 300, x1 = 900, y1 = 326 },
        { x0 = 70, y0 = 336, x1 = 900, y1 = 362 },
    }
    local page_b = {
        { x0 = 70, y0 = 204, x1 = 900, y1 = 230 },
        { x0 = 70, y0 = 240, x1 = 900, y1 = 266 },
        { x0 = 70, y0 = 276, x1 = 900, y1 = 302 },
        { x0 = 70, y0 = 312, x1 = 900, y1 = 338 },
    }
    cfg.line_mode = "uniform"
    cfg.line_v_offset = 0
    cfg.uniform_anchor = "per_page"
    local la = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { page_a }, cached_rhythm = br })
    local hit_213 = false
    for i = 1, #la do if math.abs(la[i].y - 213) <= 1 then hit_213 = true end end
    check(hit_213, "B2: heading ignored, grid passes through body baseline y=213 +/- 1")
    local lb = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { page_b }, cached_rhythm = br })
    local hit_225 = false
    for i = 1, #lb do if math.abs(lb[i].y - 225) <= 1 then hit_225 = true end end
    check(hit_225, "B2: per_page gives page B its own phase y=225 +/- 1")
    cfg.uniform_anchor = "fixed"
    local la_f = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { page_a }, cached_rhythm = br })
    local lb_f = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { page_b }, cached_rhythm = br })
    checkEq(la_f[1].y, lb_f[1].y, "B2: fixed mode keeps identical book-wide phase across pages")
    cfg.uniform_anchor = "per_page"

    -- F2: body_text_only
    local mixed_page = {
        { x0 = 70, y0 = 60, x1 = 420, y1 = 112 },
        { x0 = 70, y0 = 150, x1 = 900, y1 = 176 },
        { x0 = 70, y0 = 186, x1 = 900, y1 = 212 },
        { x0 = 70, y0 = 222, x1 = 900, y1 = 248 },
        { x0 = 70, y0 = 258, x1 = 900, y1 = 284 },
        { x0 = 70, y0 = 900, x1 = 600, y1 = 918 },
    }
    cfg.line_mode = "per_line"
    cfg.body_text_only = false
    checkEq(#LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { mixed_page } }), 6, "F2: off keeps heading/footnote")
    cfg.body_text_only = true
    checkEq(#LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { mixed_page } }), 4, "F2: on excludes heading/footnote")
    cfg.body_text_only = false

    -- F4: measured text column edges
    local few_lines = {
        { x0 = 92, y0 = 100, x1 = 880, y1 = 124 },
        { x0 = 92, y0 = 136, x1 = 880, y1 = 160 },
        { x0 = 92, y0 = 172, x1 = 880, y1 = 196 },
        { x0 = 92, y0 = 208, x1 = 880, y1 = 232 },
    }
    checkEq(LinesLayout.measureTextColumns(nil, { few_lines })[1], nil, "F4: <5 body lines falls back to margins")
    local indented_col1 = {
        { x0 = 128, y0 = 100, x1 = 740, y1 = 124 },
        { x0 = 94,  y0 = 136, x1 = 742, y1 = 160 },
        { x0 = 94,  y0 = 172, x1 = 738, y1 = 196 },
        { x0 = 94,  y0 = 208, x1 = 520, y1 = 232 },
        { x0 = 128, y0 = 250, x1 = 740, y1 = 274 },
        { x0 = 94,  y0 = 286, x1 = 744, y1 = 310 },
        { x0 = 94,  y0 = 322, x1 = 741, y1 = 346 },
    }
    local col2_lines = {}
    for i = 0, 5 do col2_lines[#col2_lines + 1] = { x0 = 862, y0 = 100 + i * 36, x1 = 1522, y1 = 124 + i * 36 } end
    local mc = LinesLayout.measureTextColumns(nil, { indented_col1, col2_lines })
    checkEq(mc[1].text_x0, 94, "F4: median x0 ignores minority indents")
    check(mc[1].text_x1 >= 740 and mc[1].text_x1 <= 744, "F4: 90th-pct x1 ignores short last line")
    checkEq(mc[2].text_x0, 862, "F4: col 2 x0 independent")
    checkEq(mc[2].text_x1, 1522, "F4: col 2 x1 independent")

    -- F3: line_length reach
    cfg.line_mode = "per_line"
    cfg.line_reach = "line_length"
    local short_para = { { x0 = 90, y0 = 100, x1 = 910, y1 = 124 }, { x0 = 90, y0 = 136, x1 = 340, y1 = 160 } }
    local l_len = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { short_para } })
    checkEq(l_len[1].x0, 88, "F3: full line x0-2")
    checkEq(l_len[1].x1, 912, "F3: full line x1+2")
    checkEq(l_len[2].x1, 342, "F3: short last line gets short rule")
    cfg.line_mode = "uniform"
    local l_len_u = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, font_size_px = 30, line_spacing_pct = 100 })
    checkEq(l_len_u[1].x0, cols[1].text_x0, "F3: uniform falls back to text_width")
    cfg.line_reach = "screen_inset"

    -- F1: hybrid mode
    cfg.line_mode = "hybrid"
    cfg.hybrid_max_gap_lines = 3
    local hyb_rhythm = { step_y = 36, anchor_y = 120, modal_h = 26 }
    local ch_end = {
        { x0 = 70, y0 = 100, x1 = 900, y1 = 126 },
        { x0 = 70, y0 = 136, x1 = 900, y1 = 162 },
        { x0 = 70, y0 = 172, x1 = 400, y1 = 198 },
    }
    local l_end = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { ch_end }, cached_rhythm = hyb_rhythm, img_coverage = 0 })
    check(#l_end > 25, "F1: chapter-end extends to y_max")
    local l_end_img = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { ch_end }, cached_rhythm = hyb_rhythm, img_coverage = 0.2 })
    check(#l_end_img <= 9, "F1: image coverage caps trailing space")

    cfg.line_reach = "line_length"
    local gap2_page = { { x0 = 90, y0 = 200, x1 = 400, y1 = 226 }, { x0 = 90, y0 = 308, x1 = 400, y1 = 334 } }
    local l_gap2 = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { gap2_page }, cached_rhythm = hyb_rhythm, img_coverage = 0.1 })
    local mid_rules, gap_col_span = 0, false
    for i = 1, #l_gap2 do
        if l_gap2[i].y > 225 and l_gap2[i].y < 325 then
            mid_rules = mid_rules + 1
            if l_gap2[i].x1 == cols[1].text_x1 then gap_col_span = true end
        end
    end
    checkEq(mid_rules, 2, "F1: 2-line gap gets 2 rules")
    check(gap_col_span, "F1+F3: gap rules use text column span")

    cfg.line_reach = "screen_inset"
    local gap6_page = { { x0 = 90, y0 = 200, x1 = 800, y1 = 226 }, { x0 = 90, y0 = 452, x1 = 800, y1 = 478 } }
    local l_g6c = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { gap6_page }, cached_rhythm = hyb_rhythm, img_coverage = 0.1 })
    local m6c = 0
    for i = 1, #l_g6c do if l_g6c[i].y > 225 and l_g6c[i].y < 470 then m6c = m6c + 1 end end
    checkEq(m6c, 0, "F1: 6-line gap stays empty under cap 3")
    cfg.hybrid_max_gap_lines = 0
    local l_g6u = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { gap6_page }, cached_rhythm = hyb_rhythm, img_coverage = 0.1 })
    local m6u = 0
    for i = 1, #l_g6u do if l_g6u[i].y > 225 and l_g6u[i].y < 470 then m6u = m6u + 1 end end
    checkEq(m6u, 6, "F1: 6-line gap fills 6 rules under unlimited (0)")
    cfg.hybrid_max_gap_lines = 3

    local l_empty = LinesLayout.computeRuledLines({ cols = cols, cfg = cfg, scale = 1.0, clustered_by_col = { {} }, cached_rhythm = hyb_rhythm })
    check(#l_empty > 25, "F1: empty page falls back to uniform")
    cfg.line_mode = "uniform"

    -- F6: vertical margin rules
    cfg.margin_rule = "left"
    cfg.margin_rule_gap = 10
    local m1 = LinesLayout.computeMarginRules(cols, l_empty, cfg, 1.0)
    checkEq(#m1, 1, "F6: single page left margin emits 1 item")
    checkEq(m1[1].x, cols[1].text_x0 - 10, "F6: left margin at text_x0 - gap")
    cfg.margin_rule = "both"
    local m2 = LinesLayout.computeMarginRules(cols2, {}, cfg, 1.0)
    checkEq(#m2, 4, "F6: two-page both margins emits 4 items")
    cfg.margin_rule_tint = "red"
    local mc_c = LinesConfig.resolveColors(cfg, false, true).margin
    local mc_e = LinesConfig.resolveColors(cfg, false, false).margin
    check(mc_c.r > mc_c.g and mc_c.r > mc_c.b, "F6: red margin tint on color screen")
    checkEq(mc_e.r, mc_e.g, "F6: neutral margin on e-ink")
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
    checkEq(#bands, 2, "F8: 4 rules -> 2 alternating bands")
    local b_day = LinesConfig.resolveColors(cfg, false, false)
    local b_bb = H.newMockBB(200, 200, H.TYPE_BB8, 0, 0)
    b_bb:setPixel(100, 85, H.makeColor8(0))
    LinesRenderer.drawItems(b_bb, bands, b_day, cfg, 1.0)
    checkEq(b_bb:getPixel(100, 25).a, b_day.band.g8, "F8: band 1 shaded")
    checkEq(b_bb:getPixel(100, 55).a, 255, "F8: gap unshaded")
    checkEq(b_bb:getPixel(100, 85).a, 0, "F8: ink stays 0")
    local b_night = LinesConfig.resolveColors(cfg, true, false)
    local b_hw = H.newMockBB(200, 200, H.TYPE_BB8, 0, 0)
    local b_sw = H.newMockBB(200, 200, H.TYPE_BB8, 0, 1)
    LinesRenderer.drawItems(b_hw, bands, b_night, cfg, 1.0)
    LinesRenderer.drawItems(b_sw, bands, b_night, cfg, 1.0)
    checkEq(b_hw:getDisplayedGray(100, 85, true), b_sw:getDisplayedGray(100, 85, false), "F8: HW/SW night parity")
    cfg.alternate_bands = false

    -- F7: graph & dot grid
    cfg.grid_pattern = "graph"
    local g_items = LinesLayout.applyGridPattern(small_cols, sample_rules, 30, cfg, 1.0)
    local h_cnt, v_xs = 0, {}
    for i = 1, #g_items do
        if (g_items[i].kind or "h") == "h" then h_cnt = h_cnt + 1
        elseif g_items[i].kind == "v" then v_xs[#v_xs + 1] = g_items[i].x end
    end
    checkEq(h_cnt, 4, "F7: graph keeps horizontal rules")
    checkNear(v_xs[2] - v_xs[1], 30, 1, "F7: graph cell is square")
    cfg.grid_pattern = "dot_grid"
    local d_items = LinesLayout.applyGridPattern(small_cols, sample_rules, 30, cfg, 1.0)
    local dot_cnt, dh_cnt = 0, 0
    for i = 1, #d_items do
        if d_items[i].kind == "dot" then dot_cnt = dot_cnt + 1 else dh_cnt = dh_cnt + 1 end
    end
    checkEq(dh_cnt, 0, "F7: dot_grid omits h rules")
    checkEq(dot_cnt, #sample_rules * #v_xs, "F7: dot count = rows * cols")
    cfg.line_mode = "per_line"
    checkEq(#LinesLayout.applyGridPattern(small_cols, sample_rules, 30, cfg, 1.0), #sample_rules, "F7: disabled in per_line")
    cfg.line_mode = "uniform"
    cfg.grid_pattern = "rules"

    -- F15: highlight subtraction
    local hl_items = {
        { kind = "h", x0 = 20, x1 = 180, y = 40 },
        { kind = "h", x0 = 20, x1 = 180, y = 80 },
        { kind = "dot", x = 80, y = 40, size = 2 },
        { kind = "dot", x = 150, y = 40, size = 2 },
    }
    local cut = LinesLayout.subtractHighlightRects(hl_items, { { x = 60, y = 30, w = 50, h = 20 } }, 1)
    checkEq(#cut, 4, "F15: split h + untouched h + surviving dot")
    checkEq(cut[1].x1, 59, "F15: left split ends before rect")
    checkEq(cut[2].x0, 110, "F15: right split starts after rect")
    checkEq(cut[3].y, 80, "F15: untouched line preserved")
    checkEq(cut[4].x, 150, "F15: dot outside rect kept")

    -- F16: table-of-contents heuristic
    local toc_col = { x0 = 0, x1 = 400, y0 = 20, y1 = 600 }
    local toc_lines = {}
    for i = 0, 9 do
        toc_lines[#toc_lines + 1] = { x0 = 40, x1 = 360, y0 = 60 + i * 36, y1 = 82 + i * 36 }
    end
    local toc_links = {}
    for i = 0, 6 do
        toc_links[#toc_links + 1] = {
            section = "#ch" .. i,
            segments = { { x0 = 40, x1 = 240, y0 = 60 + i * 36, y1 = 82 + i * 36 } },
        }
    end
    checkEq(LinesLayout.isTocLikeColumn(toc_links, toc_col, toc_lines, 22), true, "F16: 7/10 linked rows detected as TOC")

    -- Multiple links on the same line count as a single y-row (footnotes on 2 lines != TOC)
    local fn_links = {
        { section = "#fn1", start_x = 80, end_x = 95, start_y = 65, end_y = 78 },
        { section = "#fn2", start_x = 180, end_x = 195, start_y = 66, end_y = 79 },
        { section = "#fn3", start_x = 280, end_x = 295, start_y = 65, end_y = 78 },
        { section = "#fn4", start_x = 120, end_x = 135, start_y = 101, end_y = 114 },
        { section = "#fn5", start_x = 220, end_x = 235, start_y = 102, end_y = 115 },
        { section = "#fn6", start_x = 300, end_x = 315, start_y = 101, end_y = 114 },
    }
    checkEq(LinesLayout.isTocLikeColumn(fn_links, toc_col, toc_lines, 22), false, "F16: same-row links collapse to 2/10 rows")

    -- External links (uri without section) and bogus off-screen links are ignored
    local ext_links = {}
    for i = 0, 8 do
        ext_links[#ext_links + 1] = { uri = "https://example.com/" .. i, start_x = 40, end_x = 240, start_y = 60 + i * 36, end_y = 82 + i * 36 }
    end
    ext_links[#ext_links + 1] = { section = "#bad", start_x = 40, end_x = 240, start_y = 333511, end_y = 333530 }
    checkEq(LinesLayout.isTocLikeColumn(ext_links, toc_col, toc_lines, 22), false, "F16: external and off-screen links ignored")

    -- Two-page spread: left column TOC, right column prose
    local left_col = { x0 = 0, x1 = 400, y0 = 20, y1 = 600 }
    local right_col = { x0 = 400, x1 = 800, y0 = 20, y1 = 600 }
    local right_lines = {}
    for i = 0, 9 do
        right_lines[#right_lines + 1] = { x0 = 440, x1 = 760, y0 = 60 + i * 36, y1 = 82 + i * 36 }
    end
    checkEq(LinesLayout.isTocLikeColumn(toc_links, left_col, toc_lines, 22), true, "F16: two-page left TOC column hidden")
    checkEq(LinesLayout.isTocLikeColumn(toc_links, right_col, right_lines, 22), false, "F16: two-page right prose column kept")
end
