-- Full main.lua plugin lifecycle, hooks, caching, per-book settings, F9-F15 tests
return function(H)
    local check, checkEq = H.check, H.checkEq
    local LinesConfig = require("lines_config")

    local mock_night = false
    local registered_actions = {}
    local saved_files = {}
    local get_text_calls = 0
    local last_notification
    local last_dirty_rect
    local last_event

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
    package.preload["ui/event"] = function() return { new = function(_, name, arg1) return { name = name, arg = arg1 } end } end
    package.preload["ui/geometry"] = function() return { new = function(_, o) return o end } end
    package.preload["ui/widget/buttondialog"] = function() return { new = function(_, o) return o end } end
    package.preload["ui/widget/confirmbox"] = function() return { new = function(_, o) return o end } end
    package.preload["ui/widget/inputdialog"] = function() return { new = function(_, o) o.onShowKeyboard = function() end; return o end } end
    package.preload["ui/widget/notification"] = function() return { notify = function(_, msg) last_notification = msg end } end
    package.preload["ui/widget/spinwidget"] = function() return { new = function(_, o) return o end } end
    package.preload["ui/uimanager"] = function()
        return {
            setDirty = function(_, _widget, refresh)
                if type(refresh) == "function" then
                    local _, rect = refresh()
                    last_dirty_rect = rect
                end
            end,
            show = function() end,
            close = function() end,
        }
    end
    package.preload["ui/time"] = function()
        local t = 0
        return { now = function() t = t + 1000; return t end, to_ms = function(dt) return math.floor(dt / 1000) end }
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
    local mock_page_links = {}
    local mock_footer = {
        getHeight = function() return 30 end,
        paintTo = function(_, bb)
            for y = bb:getHeight() - 30, bb:getHeight() - 1 do
                for x = 0, bb:getWidth() - 1 do
                    bb:setPixel(x, y, H.makeColor8(255))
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
        highlight_visible = true,
        highlight = { visible_boxes = {}, temp = {} },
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
        getPageLinks = function(_, internal_only)
            checkEq(internal_only, true, "F16: getPageLinks called with internal_links_only=true")
            return mock_page_links
        end,
        getTextFromPositions = function(_, _pos0, _pos1, do_not_draw)
            get_text_calls = get_text_calls + 1
            checkEq(do_not_draw, true, "getTextFromPositions passes do_not_draw_selection=true")
            return {
                pos0 = "p0", pos1 = "p1", text = "hello",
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
    local menu_items = {}
    plugin:addToMainMenu(menu_items)
    check(menu_items.between_the_lines ~= nil, "menu_items.between_the_lines populated")

    -- Real LRU eviction
    local cur_page = 1
    local orig_gcp = mock_doc.getCurrentPage
    mock_doc.getCurrentPage = function() return cur_page end
    plugin._max_line_cache_pages = 3
    plugin:invalidateCaches()
    plugin:setOption("line_mode", "per_line")
    for _, p in ipairs({ 1, 2, 3, 1, 4 }) do
        cur_page = p
        mock_view:paintTo(H.newMockBB(200, 260, H.TYPE_BB8, 0, 0), 0, 0)
    end
    check(plugin._line_cache["p:1"] ~= nil, "LRU: hit p:1 survives")
    checkEq(plugin._line_cache["p:2"], nil, "LRU: p:2 evicted")
    check(plugin._line_cache["p:3"] ~= nil and plugin._line_cache["p:4"] ~= nil, "LRU: p:3 and p:4 stay")
    plugin._max_line_cache_pages = 48
    mock_doc.getCurrentPage = orig_gcp
    plugin:setOption("line_mode", "uniform")
    plugin:invalidateCaches()

    -- Nested paintTo recursion + pure white edges
    local bb = H.newMockBB(200, 260, H.TYPE_BB8, 0, 0)
    mock_nested = true
    mock_view:paintTo(bb, 0, 0)
    checkEq(bb:getPixel(2, 2).a, 255, "screen edge remains pure white")
    local expected_line = LinesConfig.resolveLineColor(plugin.cfg, false, false).g8
    local expected_y0 = math.floor(76 - 16 * 0.20 + 0.5)
    checkEq(bb:getPixel(100, expected_y0).a, expected_line, "nested paintTo draws line once")

    -- Auto-hide on cover/image pages
    mock_img_cov = 0.65
    local img_bb = H.newMockBB(200, 260, H.TYPE_BB8, 0, 0)
    mock_view:paintTo(img_bb, 0, 0)
    checkEq(img_bb:getPixel(100, expected_y0).a, 255, "hide_on_images suppresses lines")
    mock_img_cov = 0.0

    -- Drag selection safety
    local prev_calls = get_text_calls
    mock_ui.highlight.hold_pos = { x = 50, y = 50 }
    plugin:invalidateCaches()
    plugin.cfg.line_mode = "per_line"
    mock_view:paintTo(H.newMockBB(200, 260, H.TYPE_BB8, 0, 0), 0, 0)
    checkEq(get_text_calls, prev_calls, "never calls getTextFromPositions during drag")
    mock_ui.highlight.hold_pos = nil

    -- Kaleido dithered flag survives ReaderView resetting dialog.dithered
    plugin:setOption("line_tint", "notebook_blue")
    mock_view.dialog.dithered = false
    mock_view:paintTo(H.newMockBB(200, 260, H.TYPE_BBRGB24, 0, 0), 0, 0)
    checkEq(mock_view.dialog.dithered, true, "Kaleido dithered set after paintTo")
    plugin:setOption("line_tint", "neutral")

    -- Footer strip: full paint vs standalone repaint
    plugin:setOption("line_mode", "uniform")
    plugin:setOption("footer_mode", "behind_footer")
    plugin:setOption("line_v_inset", 0)
    local fbb = H.newMockBB(200, 260, H.TYPE_BB8, 0, 0)
    mock_view:paintTo(fbb, 0, 0)
    local footer_line_y = nil
    for i = 1, #(plugin._last_lines or {}) do
        if plugin._last_lines[i].y >= 230 then footer_line_y = plugin._last_lines[i].y; break end
    end
    check(footer_line_y ~= nil, "behind_footer places line inside footer strip")
    if footer_line_y then
        local exp_c = LinesConfig.resolveLineColor(plugin.cfg, false, false).g8
        checkEq(fbb:getPixel(100, footer_line_y).a, exp_c, "full paint draws footer line once")
        mock_footer:paintTo(fbb, 0, 0)
        checkEq(fbb:getPixel(100, footer_line_y).a, exp_c, "standalone footer repaint restores line")
    end
    plugin:setOption("footer_mode", "above_footer")
    plugin:setOption("line_v_inset", 18)

    -- Night mode disable
    mock_night = true
    plugin.cfg.night_mode_behavior = "disable"
    local nm_bb = H.newMockBB(200, 260, H.TYPE_BB8, 0, 0)
    mock_view:paintTo(nm_bb, 0, 0)
    checkEq(nm_bb:getPixel(100, expected_y0).a, 255, "night_mode_behavior=disable turns off lines")
    mock_night = false
    plugin.cfg.night_mode_behavior = "adapt"

    -- B3: two-page per-line cache keyed on column layout
    local orig_vpc, orig_gtp = mock_doc.getVisiblePageCount, mock_doc.getTextFromPositions
    mock_doc.getVisiblePageCount = function() return 2 end
    mock_doc.getTextFromPositions = function(_, pos0, pos1)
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
    mock_view:paintTo(H.newMockBB(400, 260, H.TYPE_BB8, 0, 0), 0, 0)
    checkEq(#(plugin._last_lines or {}), 4, "B3 split two-page draws 4 lines")
    plugin:setOption("two_page_mode", "continuous")
    mock_view:paintTo(H.newMockBB(400, 260, H.TYPE_BB8, 0, 0), 0, 0)
    checkEq(#(plugin._last_lines or {}), 2, "B3 continuous merges to 2 lines")
    plugin:setOption("two_page_mode", "split")
    mock_view:paintTo(H.newMockBB(400, 260, H.TYPE_BB8, 0, 0), 0, 0)
    checkEq(#(plugin._last_lines or {}), 4, "B3 back to split restores 4 lines")
    mock_doc.getVisiblePageCount, mock_doc.getTextFromPositions = orig_vpc, orig_gtp

    -- B1: scroll mode
    local orig_vm, orig_gpos, orig_gtp_b1 = mock_view.view_mode, mock_doc.getCurrentPos, mock_doc.getTextFromPositions
    local scroll_pos = 100
    mock_view.view_mode = "scroll"
    mock_doc.getCurrentPos = function() return scroll_pos end
    mock_doc.getTextFromPositions = function()
        local sboxes = {}
        for i = 0, 14 do sboxes[#sboxes + 1] = { x = 40, y = 40 + i * 24 - (scroll_pos - 100), w = 120, h = 16 } end
        return { pos0 = "s0", pos1 = "s1", text = "scroll", sboxes = sboxes }
    end
    plugin:setOption("line_mode", "uniform")
    plugin:setOption("uniform_anchor", "fixed")
    plugin:invalidateCaches()
    mock_view:paintTo(H.newMockBB(200, 260, H.TYPE_BB8, 0, 0), 0, 0)
    local y_at_100 = plugin._last_lines[2].y
    for _, delta in ipairs({ 7, 15, 43 }) do
        scroll_pos = 100 + delta
        mock_view.currently_scrolling = true
        mock_view:paintTo(H.newMockBB(200, 260, H.TYPE_BB8, 0, 0), 0, 0)
        checkEq(plugin._last_lines[2].y % 24, (y_at_100 - delta) % 24, "B1 scroll delta " .. delta)
    end
    mock_view.currently_scrolling = false
    mock_view.view_mode, mock_doc.getCurrentPos, mock_doc.getTextFromPositions = orig_vm, orig_gpos, orig_gtp_b1
    plugin:setOption("uniform_anchor", "per_page")

    -- setOption cache & preset rules
    plugin:applyPreset("dotted_notebook")
    checkEq(plugin.cfg.preset, "dotted_notebook", "applyPreset keeps name")
    plugin._line_cache["p:1"] = { {} }
    plugin:setOption("line_darkness", 40)
    checkEq(plugin.cfg.preset, "custom", "preset key change sets custom")
    check(plugin._line_cache["p:1"] ~= nil, "line_darkness keeps cache")
    plugin:setOption("footer_mode", "behind_footer")
    checkEq(plugin._line_cache["p:1"], nil, "LAYOUT_KEYS clears cache")
    plugin:setOption("footer_mode", "above_footer")
    plugin:applyPreset("classic_ruled")

    -- Section 4: per-book settings, legacy migration, notifications
    plugin.edit_scope = "global"
    plugin:clearBookOverrides()
    plugin:onBetweenTheLinesToggle()
    checkEq(plugin:isEffectivelyEnabled(), false, "toggle off globally")
    check(last_notification:find("all books") ~= nil, "global notification scope")
    plugin:onBetweenTheLinesToggle()

    mock_ui.doc_settings._t = { betweenthelines_enabled = false }
    plugin:onReadSettings(mock_ui.doc_settings)
    checkEq(plugin:isEffectivelyEnabled(), false, "legacy betweenthelines_enabled migrated")
    plugin:onSaveSettings()
    checkEq(mock_ui.doc_settings._t["betweenthelines_enabled"], nil, "legacy key deleted on save")
    checkEq(mock_ui.doc_settings._t["betweenthelines_config"].enabled, false, "new key written")
    plugin:onBetweenTheLinesToggle()
    check(last_notification:find("this book") ~= nil, "book notification scope")

    plugin.edit_scope = "book"
    plugin:applyPreset("dotted_notebook")
    checkEq(plugin.cfg.line_style, "dotted", "book preset applies")
    checkEq(plugin.global_cfg.line_style, "solid", "global untouched")
    plugin:onSaveSettings()
    checkEq(mock_ui.doc_settings._t["betweenthelines_config"].line_thickness, nil, "diff omits matching keys")
    plugin:clearBookOverrides()
    checkEq(plugin.cfg.line_style, "solid", "clearBookOverrides reverts")
    plugin.edit_scope = "global"

    -- New per-book key loaded directly by onReadSettings
    mock_ui.doc_settings._t = { betweenthelines_config = { line_style = "dashed", line_darkness = 55 } }
    plugin:onReadSettings(mock_ui.doc_settings)
    checkEq(plugin.cfg.line_style, "dashed", "onReadSettings loads betweenthelines_config style")
    checkEq(plugin.cfg.line_darkness, 55, "onReadSettings loads betweenthelines_config darkness")
    plugin:clearBookOverrides()

    -- Non-CRE notifications
    local orig_prov = mock_doc.provider
    mock_doc.provider = "mupdf"
    plugin:onBetweenTheLinesToggle()
    check(last_notification:find("reflowable") ~= nil, "non-CRE toggle notification")
    mock_doc.provider = orig_prov

    -- F14: chapter-opening pages
    local ch_pages = { [1] = true, [6] = true }
    local f14_page = 1
    mock_doc.getCurrentPage = function() return f14_page end
    mock_ui.toc = { isChapterStart = function(_, p) return ch_pages[p] == true end }
    plugin:setOption("hide_on_chapter_start", true)
    mock_view:paintTo(H.newMockBB(200, 260, H.TYPE_BB8, 0, 0), 0, 0)
    checkEq(plugin._last_lines, nil, "F14: single-page chapter start empty")
    f14_page = 2
    mock_view:paintTo(H.newMockBB(200, 260, H.TYPE_BB8, 0, 0), 0, 0)
    check(plugin._last_lines ~= nil and #plugin._last_lines > 0, "F14: normal page draws")
    mock_doc.getVisiblePageCount = function() return 2 end
    f14_page = 5
    mock_view:paintTo(H.newMockBB(400, 260, H.TYPE_BB8, 0, 0), 0, 0)
    local has_l, has_r = false, false
    for i = 1, #(plugin._last_lines or {}) do
        if (plugin._last_lines[i].x0 + plugin._last_lines[i].x1) * 0.5 < 200 then has_l = true else has_r = true end
    end
    check(has_l and not has_r, "F14: two-page hides only chapter-start column")
    mock_doc.getVisiblePageCount, mock_doc.getCurrentPage = orig_vpc, orig_gcp
    mock_ui.toc = nil
    plugin:setOption("hide_on_chapter_start", false)

    -- F15 live highlight subtraction (visible_boxes + temp)
    plugin:setOption("line_mode", "per_line")
    plugin:setOption("hide_under_highlights", true)
    mock_view.highlight.visible_boxes = { { rect = { x = 70, y = 60, w = 40, h = 20 } } }
    mock_view.highlight.temp = { [1] = { { x = 70, y = 84, w = 40, h = 20 } } }
    local hl_bb = H.newMockBB(200, 260, H.TYPE_BB8, 0, 0)
    mock_view:paintTo(hl_bb, 0, 0)
    checkEq(hl_bb:getPixel(85, expected_y0).a, 255, "F15 live: saved highlight keeps rule clear inside box")
    checkEq(hl_bb:getPixel(45, expected_y0).a, expected_line, "F15 live: rule still draws outside saved highlight")
    mock_view.highlight.visible_boxes = {}
    mock_view.highlight.temp = {}
    plugin:setOption("hide_under_highlights", false)
    plugin:setOption("line_mode", "uniform")

    -- F10: user presets & import/export
    plugin:setOption("line_style", "double")
    plugin:setOption("line_darkness", 42)
    local ok_s, s_name = plugin:saveUserPreset("  My Study  ")
    checkEq(ok_s, true, "F10: saveUserPreset")
    checkEq(s_name, "My Study", "F10: trimmed name")
    plugin:applyPreset("classic_ruled")
    plugin:applyPreset("My Study")
    checkEq(plugin.cfg.line_style, "double", "F10: apply user preset")
    checkEq(plugin:renameUserPreset("My Study", "Evening Notes"), true, "F10: rename")
    local exp_path = plugin:exportUserPresets()
    saved_files[exp_path]["user_presets"]["Evening Notes"].footer_mode = "behind_footer"
    checkEq(plugin:importUserPresets(exp_path), 1, "F10: import count")
    check(plugin.user_presets["Evening Notes (2)"] ~= nil, "F10: clash renamed")
    checkEq(plugin.user_presets["Evening Notes (2)"].footer_mode, nil, "F10: behavior key stripped")
    plugin:deleteUserPreset("Evening Notes")
    checkEq(plugin.cfg.preset, "custom", "F10: delete falls back to custom")
    plugin:deleteUserPreset("Evening Notes (2)")

    -- F13: all Dispatcher actions
    local all_actions = {
        "betweenthelines_toggle", "betweenthelines_set_preset", "betweenthelines_cycle_preset",
        "betweenthelines_cycle_line_style", "betweenthelines_cycle_line_mode",
        "betweenthelines_darker", "betweenthelines_lighter", "betweenthelines_cycle_book_override",
        "betweenthelines_toggle_footer_mode", "betweenthelines_cycle_grid_pattern",
        "betweenthelines_ruler_toggle", "betweenthelines_ruler_next", "betweenthelines_ruler_prev",
    }
    for _, act in ipairs(all_actions) do
        check(registered_actions[act] ~= nil and registered_actions[act].rolling == true, "Dispatcher rolling: " .. act)
    end
    plugin:onBetweenTheLinesSetPreset("graph_paper")
    checkEq(plugin.cfg.grid_pattern, "graph", "F13: SetPreset")
    plugin:setOption("line_darkness", 25)
    plugin:onBetweenTheLinesDarker()
    checkEq(plugin.cfg.line_darkness, 30, "F13: Darker")
    plugin:onBetweenTheLinesLighter()
    checkEq(plugin.cfg.line_darkness, 25, "F13: Lighter")
    plugin:clearBookOverrides()
    plugin:onBetweenTheLinesCycleBookOverride()
    checkEq(plugin.book_overrides.enabled, true, "F13: book override -> on")
    plugin:onBetweenTheLinesCycleBookOverride()
    checkEq(plugin.book_overrides.enabled, false, "F13: book override -> off")
    plugin:onBetweenTheLinesCycleBookOverride()
    checkEq(plugin.book_overrides.enabled, nil, "F13: book override -> global")
    plugin:setOption("footer_mode", "above_footer")
    plugin:onBetweenTheLinesToggleFooterMode()
    checkEq(plugin.cfg.footer_mode, "behind_footer", "F13: toggle footer")
    plugin:onBetweenTheLinesToggleFooterMode()
    plugin:setOption("grid_pattern", "rules")
    plugin:onBetweenTheLinesCycleGridPattern()
    checkEq(plugin.cfg.grid_pattern, "graph", "F13: cycle grid -> graph")
    plugin:onBetweenTheLinesCycleGridPattern()
    checkEq(plugin.cfg.grid_pattern, "dot_grid", "F13: cycle grid -> dot_grid")
    plugin:onBetweenTheLinesCycleGridPattern()
    checkEq(plugin.cfg.grid_pattern, "rules", "F13: cycle grid -> rules")

    -- F9: reading ruler
    plugin:onBetweenTheLinesRulerToggle()
    mock_view:paintTo(H.newMockBB(200, 260, H.TYPE_BB8, 0, 0), 0, 0)
    checkEq(plugin._ruler_index, 1, "F9: starts at line 1")
    checkEq(plugin._ruler_count, 3, "F9: 3 lines detected")
    last_dirty_rect = nil
    plugin:onBetweenTheLinesRulerNext()
    checkEq(plugin._ruler_index, 2, "F9: next -> 2")
    check(last_dirty_rect ~= nil and last_dirty_rect.y == 60, "F9: partial dirty rect")
    plugin:onBetweenTheLinesRulerNext()
    plugin:setOption("ruler_auto_turn", true)
    last_event = nil
    plugin:onBetweenTheLinesRulerNext()
    check(last_event ~= nil and last_event.name == "GotoViewRel" and last_event.arg == 1, "F9: forward auto-turn")
    last_event = nil
    plugin:onBetweenTheLinesRulerPrev()
    check(last_event ~= nil and last_event.name == "GotoViewRel" and last_event.arg == -1, "F9: backward auto-turn")
    plugin:onPageUpdate()
    mock_view:paintTo(H.newMockBB(200, 260, H.TYPE_BB8, 0, 0), 0, 0)
    checkEq(plugin._ruler_index, 3, "F9: backward turn lands on last line")
    plugin:onPageUpdate()
    checkEq(plugin._ruler_index, 1, "F9: normal page turn resets to 1")
    plugin:onBetweenTheLinesRulerToggle()

    -- F16: hide_on_toc_pages live integration
    mock_page_links = {
        { section = "#ch1", segments = { { x0 = 40, x1 = 160, y0 = 60, y1 = 76 } } },
        { section = "#ch2", segments = { { x0 = 40, x1 = 160, y0 = 84, y1 = 100 } } },
        { section = "#ch3", segments = { { x0 = 40, x1 = 160, y0 = 108, y1 = 124 } } },
    }
    plugin:setOption("hide_on_toc_pages", false)
    local toc_bb_off = H.newMockBB(200, 260, H.TYPE_BB8, 0, 0)
    mock_view:paintTo(toc_bb_off, 0, 0)
    check(plugin._last_lines ~= nil and #plugin._last_lines > 0, "F16 live: TOC page still draws when opt-in is off")
    plugin:setOption("hide_on_toc_pages", true)
    local toc_bb_on = H.newMockBB(200, 260, H.TYPE_BB8, 0, 0)
    mock_view:paintTo(toc_bb_on, 0, 0)
    checkEq(plugin._last_lines, nil, "F16 live: TOC page hidden when opt-in is on")
    mock_page_links = {
        { section = "#fn1", segments = { { x0 = 40, x1 = 60, y0 = 60, y1 = 76 } } },
    }
    local prose_bb = H.newMockBB(200, 260, H.TYPE_BB8, 0, 0)
    mock_view:paintTo(prose_bb, 0, 0)
    check(plugin._last_lines ~= nil and #plugin._last_lines > 0, "F16 live: normal page with 1 link still draws")
    mock_page_links = {}
    plugin:setOption("hide_on_toc_pages", false)

    -- Close teardown
    plugin:onCloseDocument()
    checkEq(mock_view.view_modules["betweenthelines"], nil, "onCloseDocument removes view module")
    checkEq(plugin._orig_view_paintTo, nil, "onCloseDocument unhooks view.paintTo")
    checkEq(plugin._orig_footer_paintTo, nil, "onCloseDocument unhooks footer.paintTo")
end
