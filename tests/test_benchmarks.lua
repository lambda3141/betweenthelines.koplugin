-- Section 7 performance benchmarks at Kindle resolution (1072 x 1448 BB8)
return function(H)
    local check = H.check
    local LinesConfig = require("lines_config")
    local LinesLayout = require("lines_layout")
    local LinesRenderer = require("lines_renderer")

    local W, Hh = 1072, 1448
    local cfg = LinesConfig.normalize(nil)
    local cols = LinesLayout.computeColumns({
        screen_w = W, screen_h = Hh,
        margins = { left = 55, right = 55, top = 50, bottom = 50 },
        header_h = 0, footer_h = 40, footer_visible = true,
        visible_pages = 1, cfg = cfg, scale = 1.88,
    })
    local lines = LinesLayout.computeRuledLines({
        cols = cols, cfg = cfg, scale = 1.88, font_size_px = 36, line_spacing_pct = 110,
    })
    local colors = LinesConfig.resolveColors(cfg, false, false)
    local bb = H.newMockBB(W, Hh, H.TYPE_BB8, 0, 0)

    local function bench(label, items, runs)
        local t0 = os.clock()
        for _ = 1, runs do
            LinesRenderer.drawItems(bb, items, colors, cfg, 1.88)
        end
        local ms = ((os.clock() - t0) / runs) * 1000
        io.write(string.format("Benchmark (1072x1448 BB8, %s): %.3f ms / page\n", label, ms))
        check(ms < 10, "benchmark < 10ms: " .. label)
    end

    io.write("\n")
    -- 1. Baseline uniform ruled lines
    bench(string.format("baseline %d rules", #lines), lines, 100)

    -- 2. Alternating shaded bands (F8)
    cfg.alternate_bands = true
    local band_items = LinesLayout.computeAlternateBands(cols, lines, 46, cfg, 1.88)
    for i = 1, #lines do band_items[#band_items + 1] = lines[i] end
    bench(string.format("alternating bands %d items", #band_items), band_items, 20)
    cfg.alternate_bands = false

    -- 3. Graph grid (F7)
    cfg.grid_pattern = "graph"
    local graph_items = LinesLayout.applyGridPattern(cols, lines, 46, cfg, 1.88)
    bench(string.format("graph grid %d items", #graph_items), graph_items, 20)
    cfg.grid_pattern = "rules"

    -- 4. Hybrid on a chapter-end page (F1)
    cfg.line_mode = "hybrid"
    local ch_end = {
        { x0 = 55, y0 = 90, x1 = 1010, y1 = 128 },
        { x0 = 55, y0 = 136, x1 = 1010, y1 = 174 },
        { x0 = 55, y0 = 182, x1 = 420, y1 = 220 },
    }
    local hyb_rhythm = { step_y = 46, anchor_y = 120, modal_h = 38 }
    local hyb_t0 = os.clock()
    local hyb_runs = 20
    local hyb_items = nil
    for _ = 1, hyb_runs do
        hyb_items = LinesLayout.computeRuledLines({
            cols = cols, cfg = cfg, scale = 1.88,
            clustered_by_col = { ch_end }, cached_rhythm = hyb_rhythm, img_coverage = 0,
        })
        LinesRenderer.drawItems(bb, hyb_items, colors, cfg, 1.88)
    end
    local hyb_ms = ((os.clock() - hyb_t0) / hyb_runs) * 1000
    io.write(string.format("Benchmark (1072x1448 BB8, hybrid chapter-end %d rules): %.3f ms / page\n", #hyb_items, hyb_ms))
    check(hyb_ms < 10, "benchmark < 10ms: hybrid chapter-end")
end
