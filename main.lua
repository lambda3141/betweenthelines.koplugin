--[[--
Between the Lines plugin for KOReader.

Draws dynamic horizontal ruled lines behind reflowable CREngine documents
(EPUB, FB2, MOBI, TXT, etc.), adapting automatically to font size, line
spacing, page margins, two-page spreads, status bar height, image-heavy pages,
and Night Mode.

@module betweenthelines
--]]

local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local Notification = require("ui/widget/notification")
local SpinWidget = require("ui/widget/spinwidget")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local time = require("ui/time")
local _ = require("gettext")
local T = require("ffi/util").template

local Screen = Device.screen

local LinesConfig = require("lines_config")
local LinesLayout = require("lines_layout")
local LinesRenderer = require("lines_renderer")

local LEGACY_DOC_SETTING_ENABLED = "betweenthelines_enabled"
local DOC_SETTING_CONFIG = "betweenthelines_config"
local MAX_LINE_CACHE_PAGES = 48

local PRESET_LABELS = {
    classic_ruled = _("Classic ruled"),
    notebook_page = _("Notebook page"),
    text_tracker = _("Follow text lines"),
    dotted_notebook = _("Dotted notebook"),
    dashed_guide = _("Dashed guide"),
    bold_lines = _("Bold ruled"),
    graph_paper = _("Graph paper"),
    dot_journal = _("Dot journal"),
}

local LINE_MODE_LABELS = {
    uniform = _("Uniform grid (matches font & spacing)"),
    per_line = _("Follow actual text lines"),
    hybrid = _("Hybrid (follow text + fill blank space)"),
}

local LINE_STYLE_LABELS = {
    solid = _("Solid"),
    dotted = _("Dotted"),
    dashed = _("Dashed"),
    double = _("Double"),
}

local GRID_PATTERN_LABELS = {
    rules = _("Horizontal rules"),
    graph = _("Graph paper"),
    dot_grid = _("Dot grid"),
}

local LINE_REACH_LABELS = {
    screen_inset = _("Inset from screen edges"),
    text_width = _("Match text column width"),
    line_length = _("Match each line's length (follow / hybrid modes)"),
    edge_to_edge = _("Edge to edge"),
}

local UNIFORM_ANCHOR_LABELS = {
    per_page = _("Align to each page"),
    fixed = _("Fixed book-wide grid"),
}

local FOOTER_MODE_LABELS = {
    above_footer = _("Stop above status bar"),
    behind_footer = _("Continue behind status bar"),
}

local TWO_PAGE_LABELS = {
    split = _("Separate columns per page"),
    continuous = _("Continuous across screen"),
}

local NIGHT_MODE_LABELS = {
    adapt = _("Adapt automatically"),
    disable = _("Disable in Night Mode"),
}

local COLOR_TINT_LABELS = {
    neutral = _("Neutral gray"),
    notebook_blue = _("Notebook blue"),
    warm_sepia = _("Warm sepia"),
    custom = _("Custom hex"),
}

local MARGIN_RULE_LABELS = {
    off = _("Off"),
    left = _("Left margin"),
    right = _("Right margin"),
    both = _("Both margins"),
}

local MARGIN_TINT_LABELS = {
    match_lines = _("Match ruled lines"),
    red = _("Notebook red"),
}

local function isColorScreen()
    return Screen ~= nil
        and Screen.isColorEnabled ~= nil
        and Screen:isColorEnabled() == true
end

local function isNightModeActive()
    if Screen and Screen.night_mode then
        return true
    end
    if G_reader_settings and G_reader_settings:isTrue("night_mode") then
        return true
    end
    return false
end

local function getScreenScale()
    if Screen and Screen.scaleBySize then
        local ok, v = pcall(Screen.scaleBySize, Screen, 100)
        if ok and type(v) == "number" and v > 0 then
            return v / 100
        end
    end
    return 1.0
end

local function isDragSelectionActive(ui)
    local hl = ui and ui.highlight
    if not hl then
        return false
    end
    if hl.hold_pos or hl.selected_text or hl.highlight_dialog then
        return true
    end
    return false
end

local function collectHighlightRects(view)
    local hl = view and view.highlight
    if not hl then
        return nil
    end
    local rects = {}
    if view.highlight_visible ~= false and type(hl.visible_boxes) == "table" then
        for i = 1, #hl.visible_boxes do
            local entry = hl.visible_boxes[i]
            local r = type(entry) == "table" and entry.rect or nil
            if r then
                rects[#rects + 1] = r
            end
        end
    end
    if type(hl.temp) == "table" then
        for _, boxes in pairs(hl.temp) do
            if type(boxes) == "table" then
                for i = 1, #boxes do
                    rects[#rects + 1] = boxes[i]
                end
            end
        end
    end
    return #rects > 0 and rects or nil
end

local BetweenTheLines = WidgetContainer:extend{
    name = "betweenthelines",
    is_doc_only = true,
    settings_file = DataStorage:getSettingsDir() .. "/betweenthelines.lua",
}

local active_plugin_instance = nil

function BetweenTheLines:isCreDocument()
    return self.ui ~= nil
        and self.ui.rolling ~= nil
        and self.ui.document ~= nil
        and self.ui.document.provider == "crengine"
end

function BetweenTheLines:isEffectivelyEnabled()
    return self.cfg ~= nil and self.cfg.enabled == true
end

function BetweenTheLines:init()
    active_plugin_instance = self
    self.book_overrides = {}
    self.edit_scope = "global"
    self._line_cache = {}
    self._line_cache_order = {}
    self._max_line_cache_pages = MAX_LINE_CACHE_PAGES
    self._rhythm_cache = nil
    self._rhythm_layout_key = nil
    self._measured_cols = nil
    self._last_lines = nil
    self._last_colors = nil
    self._last_scale = 1.0
    self._needs_dither = false
    self._in_view_paint = false
    self._paint_module = nil
    self._ruler_index = 1
    self._ruler_count = 0
    self._ruler_band = nil
    self._ruler_pending_last = false
    self._last_cols = nil
    self._last_clustered = nil

    self:loadSettings()
    self:onDispatcherRegisterActions()

    if self.ui and self.ui.menu then
        self.ui.menu:registerToMainMenu(self)
    end

    if self:isCreDocument() and self.view then
        self:_installPaintHooks()
    end
end

function BetweenTheLines:loadSettings()
    self.settings = LuaSettings:open(self.settings_file)
    local raw_user = self.settings:readSetting("user_presets")
    self.user_presets = {}
    if type(raw_user) == "table" then
        for name, data in pairs(raw_user) do
            local clean_name = LinesConfig.sanitizePresetName(name)
            local clean_data = clean_name and not LinesConfig.PRESETS[clean_name]
                and LinesConfig.normalizePresetData(data) or nil
            if clean_data then
                self.user_presets[clean_name] = clean_data
            end
        end
    end
    local saved = self.settings:readSetting("config")
    self.global_cfg = LinesConfig.normalize(saved, self.user_presets)
    self:_rebuildEffectiveConfig()
end

function BetweenTheLines:_rebuildEffectiveConfig()
    self.cfg = LinesConfig.normalize(
        LinesConfig.merge(self.global_cfg, self.book_overrides),
        self.user_presets
    )
end

function BetweenTheLines:saveSettings()
    if not self.settings or not self.global_cfg then
        return
    end
    self.settings:saveSetting("config", self.global_cfg)
    self.settings:saveSetting("user_presets", self.user_presets or {})
    self.settings:flush()
end

function BetweenTheLines:getAllPresetKeysAndLabels()
    local keys = {}
    local labels = {}
    for i = 1, #LinesConfig.PRESET_ORDER do
        local k = LinesConfig.PRESET_ORDER[i]
        keys[#keys + 1] = k
        labels[#labels + 1] = PRESET_LABELS[k] or k
    end
    local user_names = {}
    for name in pairs(self.user_presets or {}) do
        user_names[#user_names + 1] = name
    end
    table.sort(user_names)
    for i = 1, #user_names do
        keys[#keys + 1] = user_names[i]
        labels[#labels + 1] = user_names[i]
    end
    return keys, labels
end

function BetweenTheLines:saveUserPreset(raw_name, opts)
    opts = opts or {}
    local name = LinesConfig.sanitizePresetName(raw_name)
    if not name or LinesConfig.PRESETS[name] then
        return false, nil
    end
    local data = opts.data and LinesConfig.normalizePresetData(opts.data)
        or LinesConfig.extractPreset(self.cfg)
    if not data then
        return false, nil
    end
    self.user_presets[name] = data
    local scope = opts.scope or self.edit_scope or "global"
    if scope == "book" then
        self.book_overrides.preset = name
        self:saveBookSettings()
    else
        self.global_cfg.preset = name
    end
    self:_rebuildEffectiveConfig()
    self:saveSettings()
    if opts.touchmenu_instance then
        opts.touchmenu_instance:updateItems()
    end
    return true, name
end

function BetweenTheLines:renameUserPreset(old_name, raw_new_name, opts)
    opts = opts or {}
    if not self.user_presets[old_name] then
        return false, nil
    end
    local new_name = LinesConfig.sanitizePresetName(raw_new_name)
    if not new_name or LinesConfig.PRESETS[new_name] or (new_name ~= old_name and self.user_presets[new_name]) then
        return false, nil
    end
    if new_name ~= old_name then
        self.user_presets[new_name] = self.user_presets[old_name]
        self.user_presets[old_name] = nil
        if self.global_cfg.preset == old_name then
            self.global_cfg.preset = new_name
        end
        if self.book_overrides.preset == old_name then
            self.book_overrides.preset = new_name
            self:saveBookSettings()
        end
        self:_rebuildEffectiveConfig()
        self:saveSettings()
    end
    if opts.touchmenu_instance then
        opts.touchmenu_instance:updateItems()
    end
    return true, new_name
end

function BetweenTheLines:deleteUserPreset(name, opts)
    opts = opts or {}
    if not self.user_presets[name] then
        return false
    end
    self.user_presets[name] = nil
    if self.global_cfg.preset == name then
        self.global_cfg.preset = "custom"
    end
    if self.book_overrides.preset == name then
        self.book_overrides.preset = "custom"
        self:saveBookSettings()
    end
    self:_rebuildEffectiveConfig()
    self:saveSettings()
    if opts.touchmenu_instance then
        opts.touchmenu_instance:updateItems()
    end
    return true
end

function BetweenTheLines:getPresetsExportPath()
    return DataStorage:getSettingsDir() .. "/betweenthelines_presets_export.lua"
end

function BetweenTheLines:exportUserPresets(path)
    local out_path = path or self:getPresetsExportPath()
    local export_settings = LuaSettings:open(out_path)
    export_settings:saveSetting("user_presets", self.user_presets or {})
    export_settings:flush()
    Notification:notify(T(_("Presets exported to:\n%1"), out_path))
    return out_path
end

function BetweenTheLines:importUserPresets(path, opts)
    opts = opts or {}
    local in_path = path or self:getPresetsExportPath()
    local import_settings = LuaSettings:open(in_path)
    local raw = import_settings:readSetting("user_presets")
    if type(raw) ~= "table" then
        Notification:notify(_("No presets found to import"))
        return 0
    end
    local existing = {}
    for k in pairs(LinesConfig.PRESETS) do existing[k] = true end
    for k in pairs(self.user_presets) do existing[k] = true end

    local imported_names = {}
    for name in pairs(raw) do
        imported_names[#imported_names + 1] = name
    end
    table.sort(imported_names)

    local count = 0
    for i = 1, #imported_names do
        local raw_name = imported_names[i]
        local clean_name = LinesConfig.sanitizePresetName(raw_name)
        local clean_data = clean_name and LinesConfig.normalizePresetData(raw[raw_name]) or nil
        if clean_data then
            local final_name = LinesConfig.dedupePresetName(clean_name, existing)
            self.user_presets[final_name] = clean_data
            existing[final_name] = true
            count = count + 1
        end
    end

    if count > 0 then
        self:_rebuildEffectiveConfig()
        self:saveSettings()
        if opts.touchmenu_instance then
            opts.touchmenu_instance:updateItems()
        end
    end
    Notification:notify(T(_("Imported %1 preset(s)"), count))
    return count
end

function BetweenTheLines:saveBookSettings()
    if not self.ui or not self.ui.doc_settings then
        return
    end
    self.ui.doc_settings:delSetting(LEGACY_DOC_SETTING_ENABLED)
    local diff = LinesConfig.diff(self.global_cfg, self.book_overrides)
    if next(diff) ~= nil then
        self.ui.doc_settings:saveSetting(DOC_SETTING_CONFIG, diff)
    else
        self.ui.doc_settings:delSetting(DOC_SETTING_CONFIG)
    end
end

function BetweenTheLines:_hasBookOverride(key)
    return self.book_overrides ~= nil
        and self.book_overrides[key] ~= nil
        and (not self.global_cfg or self.book_overrides[key] ~= self.global_cfg[key])
end

function BetweenTheLines:_markOverride(text, key)
    if self:_hasBookOverride(key) then
        return text .. " \u{2022}"
    end
    return text
end

function BetweenTheLines:clearBookOverrides(opts)
    opts = opts or {}
    self.book_overrides = {}
    self:_rebuildEffectiveConfig()
    self:saveBookSettings()
    self:invalidateCaches()
    if not opts.no_repaint then
        self:requestRepaint(opts.refresh_type or "ui")
    end
    if opts.touchmenu_instance then
        opts.touchmenu_instance:updateItems()
    end
end

function BetweenTheLines:setOption(key, value, opts)
    opts = opts or {}
    local scope = opts.scope or self.edit_scope or "global"
    if scope == "book" then
        self.book_overrides[key] = value
        if LinesConfig.PRESET_KEY_SET[key] and not opts.from_preset then
            self.book_overrides.preset = "custom"
        end
        self:_rebuildEffectiveConfig()
        self:saveBookSettings()
    else
        self.global_cfg[key] = value
        if LinesConfig.PRESET_KEY_SET[key] and not opts.from_preset then
            self.global_cfg.preset = "custom"
        end
        self:_rebuildEffectiveConfig()
        self:saveSettings()
    end
    if LinesConfig.LAYOUT_KEYS[key] then
        self:invalidateCaches()
    end
    if not opts.no_repaint then
        self:requestRepaint(opts.refresh_type or "ui")
    end
    if opts.touchmenu_instance then
        opts.touchmenu_instance:updateItems()
    end
end

function BetweenTheLines:applyPreset(preset_name, opts)
    opts = opts or {}
    local p = LinesConfig.PRESETS[preset_name] or (self.user_presets and self.user_presets[preset_name])
    if not p then
        return false
    end
    local scope = opts.scope or self.edit_scope or "global"
    local target = (scope == "book") and self.book_overrides or self.global_cfg
    local layout_changed = false
    for k, v in pairs(p) do
        target[k] = v
        if LinesConfig.LAYOUT_KEYS[k] then
            layout_changed = true
        end
    end
    target.preset = preset_name
    self:_rebuildEffectiveConfig()
    if scope == "book" then
        self:saveBookSettings()
    else
        self:saveSettings()
    end
    if layout_changed then
        self:invalidateCaches()
    end
    if not opts.no_repaint then
        self:requestRepaint(opts.refresh_type or "ui")
    end
    if opts.touchmenu_instance then
        opts.touchmenu_instance:updateItems()
    end
    return true
end

function BetweenTheLines:onReadSettings(config)
    self.book_overrides = {}
    if config then
        local saved_cfg = config:readSetting(DOC_SETTING_CONFIG)
        if type(saved_cfg) == "table" then
            for k, v in pairs(saved_cfg) do
                if LinesConfig.DEFAULTS[k] ~= nil then
                    self.book_overrides[k] = v
                end
            end
        end
        local legacy = config:readSetting(LEGACY_DOC_SETTING_ENABLED)
        if (legacy == true or legacy == false) and self.book_overrides.enabled == nil then
            self.book_overrides.enabled = legacy
        end
    end
    self:_rebuildEffectiveConfig()
    self:invalidateCaches()
end

function BetweenTheLines:onSaveSettings()
    self:saveBookSettings()
end

function BetweenTheLines:invalidateCaches()
    self._line_cache = {}
    self._line_cache_order = {}
    self._rhythm_cache = nil
    self._rhythm_layout_key = nil
    self._measured_cols = nil
    self._last_lines = nil
    self._last_colors = nil
end

function BetweenTheLines:requestRepaint(refresh_type)
    if self.view and self.view.dialog then
        UIManager:setDirty(self.view.dialog, refresh_type or "ui")
    end
end

function BetweenTheLines:_installPaintHooks()
    if not self.view then
        return
    end
    local plugin = self

    -- Register as a ReaderView view module (paints after highlights, dogear,
    -- footer and flip indicator; skipped on outer partial-rerender pass).
    if type(self.view.registerViewModule) == "function" and not self._paint_module then
        self._paint_module = {
            paintTo = function(_, bb, _x, _y)
                local ok, err = pcall(plugin._compositeFullPage, plugin, plugin.view, bb)
                if not ok then
                    logger.warn("BetweenTheLines: composite error:", err)
                end
            end,
        }
        self.view:registerViewModule("betweenthelines", self._paint_module)
    end

    -- Thin paintTo wrapper: tracks whether we are inside a full view paint (so
    -- the footer hook doesn't double-paint) and restores the Kaleido dithered
    -- flag after ReaderView finishes overwriting self.dialog.dithered.
    if type(self.view.paintTo) == "function" and not self._orig_view_paintTo then
        local orig_paintTo = self.view.paintTo
        self._orig_view_paintTo = orig_paintTo
        self.view.paintTo = function(view_self, bb, x, y)
            local prev = plugin._in_view_paint
            plugin._in_view_paint = true
            orig_paintTo(view_self, bb, x, y)
            plugin._in_view_paint = prev
            if not prev and plugin._needs_dither and view_self.dialog then
                view_self.dialog.dithered = true
            end
        end
    end

    -- If lines continue behind the status bar, keep any intersecting lines
    -- visible on standalone footer clock/battery repaints.
    local footer = self.view.footer
    if footer and type(footer.paintTo) == "function" and not self._orig_footer_paintTo then
        local orig_footer_paintTo = footer.paintTo
        self._orig_footer_paintTo = orig_footer_paintTo
        footer.paintTo = function(footer_self, bb, x, y)
            orig_footer_paintTo(footer_self, bb, x, y)
            if not plugin._in_view_paint then
                local cok, cerr = pcall(plugin._compositeFooterStrip, plugin, footer_self, bb)
                if not cok then
                    logger.warn("BetweenTheLines: footer composite error:", cerr)
                end
            end
        end
    end
end

function BetweenTheLines:_removePaintHooks()
    if self.view and self.view.view_modules and self._paint_module then
        self.view.view_modules["betweenthelines"] = nil
        self._paint_module = nil
    end
    if self.view and self._orig_view_paintTo then
        self.view.paintTo = self._orig_view_paintTo
        self._orig_view_paintTo = nil
    end
    if self.view and self.view.footer and self._orig_footer_paintTo then
        self.view.footer.paintTo = self._orig_footer_paintTo
        self._orig_footer_paintTo = nil
    end
end

function BetweenTheLines:onCloseDocument()
    self:_removePaintHooks()
    self:invalidateCaches()
    if active_plugin_instance == self then
        active_plugin_instance = nil
    end
end

function BetweenTheLines:onPageUpdate()
    if self._ruler_pending_last then
        self._ruler_index = -1
        self._ruler_pending_last = false
    else
        self._ruler_index = 1
    end
    self._ruler_band = nil
end

function BetweenTheLines:onPosUpdate()
    if self._ruler_pending_last then
        self._ruler_index = -1
        self._ruler_pending_last = false
    else
        self._ruler_index = 1
    end
    self._ruler_band = nil
end

function BetweenTheLines:_readPageMetrics(view, bb)
    local doc = self.ui and self.ui.document
    if not doc then
        return nil
    end

    local w = bb:getWidth()
    local h = bb:getHeight()
    local scale = getScreenScale()

    local margins = { left = 0, top = 0, right = 0, bottom = 0 }
    if doc.getPageMargins then
        local ok, m = pcall(doc.getPageMargins, doc)
        if ok and type(m) == "table" then
            margins.left = m.left or 0
            margins.top = m.top or 0
            margins.right = m.right or 0
            margins.bottom = m.bottom or 0
        end
    end

    local header_h = 0
    if doc.getHeaderHeight then
        local ok, hh = pcall(doc.getHeaderHeight, doc)
        if ok and type(hh) == "number" and hh > 0 then
            header_h = hh
        end
    end

    local footer_visible = view.footer_visible == true
    local footer_h = 0
    if footer_visible and view.footer and view.footer.getHeight then
        local ok, fh = pcall(view.footer.getHeight, view.footer)
        if ok and type(fh) == "number" and fh > 0 then
            footer_h = fh
        end
    end

    local visible_pages = 1
    if doc.getVisiblePageCount then
        local ok, vpc = pcall(doc.getVisiblePageCount, doc)
        if ok and type(vpc) == "number" and vpc >= 2 then
            visible_pages = 2
        end
    end

    local font_size_px = nil
    if doc.getFontSize then
        local ok, fs = pcall(doc.getFontSize, doc)
        if ok and type(fs) == "number" and fs > 0 then
            font_size_px = fs
        end
    end

    local line_spacing_pct = 100
    if doc.configurable and type(doc.configurable.line_spacing) == "number" then
        line_spacing_pct = doc.configurable.line_spacing
    end

    local img_coverage = 0
    if doc.getDrawnImagesStatistics then
        local ok, _, cov = pcall(doc.getDrawnImagesStatistics, doc)
        if ok and type(cov) == "number" then
            img_coverage = cov
        end
    end

    return {
        w = w,
        h = h,
        scale = scale,
        margins = margins,
        header_h = header_h,
        footer_visible = footer_visible,
        footer_h = footer_h,
        visible_pages = visible_pages,
        font_size_px = font_size_px,
        line_spacing_pct = line_spacing_pct,
        img_coverage = img_coverage,
    }
end

function BetweenTheLines:_computeLayoutKey(metrics, cols)
    local doc = self.ui and self.ui.document
    local render_hash = ""
    if doc and doc.getDocumentRenderingHash then
        local ok, h = pcall(doc.getDocumentRenderingHash, doc)
        if ok and h then render_hash = tostring(h) end
    end
    local partial_cnt = 0
    if doc and doc.getPartialRerenderingsCount then
        local ok, c = pcall(doc.getPartialRerenderingsCount, doc)
        if ok and type(c) == "number" then partial_cnt = c end
    end
    local m = metrics.margins
    local parts = {
        render_hash, partial_cnt,
        metrics.w, metrics.h, metrics.visible_pages,
        m.left, m.top, m.right, m.bottom,
        metrics.font_size_px or 0, metrics.line_spacing_pct,
        cols and #cols or 0,
    }
    if cols then
        for i = 1, #cols do
            parts[#parts + 1] = cols[i].x0 .. ".." .. cols[i].x1
        end
    end
    return table.concat(parts, "|")
end

function BetweenTheLines:_resetForLayout(layout_key)
    if self._rhythm_layout_key == layout_key then
        return
    end
    self._rhythm_layout_key = layout_key
    self._rhythm_cache = nil
    self._measured_cols = nil
    self._line_cache = {}
    self._line_cache_order = {}
end

function BetweenTheLines:_getPageKey(view)
    local doc = self.ui and self.ui.document
    if not doc then
        return "p:0"
    end
    if view.view_mode == "scroll" then
        local pos = doc.getCurrentPos and doc:getCurrentPos() or 0
        return "pos:" .. tostring(pos)
    end
    local page = doc.getCurrentPage and doc:getCurrentPage() or 0
    return "p:" .. tostring(page)
end

function BetweenTheLines:_getClusteredLines(view, metrics, cols)
    local doc = self.ui and self.ui.document
    if not doc or type(doc.getTextFromPositions) ~= "function" then
        return nil
    end

    local page_key = self:_getPageKey(view)

    local cached = self._line_cache[page_key]
    if cached ~= nil then
        -- Real LRU: move hit key to the most-recently-used end
        local order = self._line_cache_order
        for i = 1, #order do
            if order[i] == page_key then
                table.remove(order, i)
                order[#order + 1] = page_key
                break
            end
        end
        return cached
    end

    if isDragSelectionActive(self.ui) or view.currently_scrolling then
        return nil
    end

    local all_boxes = {}
    for c = 1, #cols do
        local col = cols[c]
        local pos0 = { x = col.x0, y = metrics.header_h }
        local pos1 = { x = col.x1 - 1, y = metrics.h - 1 }
        local ok, text_range = pcall(doc.getTextFromPositions, doc, pos0, pos1, true)
        if ok and type(text_range) == "table" and type(text_range.sboxes) == "table" then
            local sboxes = text_range.sboxes
            for i = 1, #sboxes do
                all_boxes[#all_boxes + 1] = sboxes[i]
            end
        end
    end

    local clustered = LinesLayout.clusterLinesByColumn(all_boxes, cols)

    local limit = self._max_line_cache_pages or MAX_LINE_CACHE_PAGES
    while #self._line_cache_order >= limit do
        local evict = table.remove(self._line_cache_order, 1)
        if evict then
            self._line_cache[evict] = nil
        end
    end
    self._line_cache[page_key] = clustered
    self._line_cache_order[#self._line_cache_order + 1] = page_key

    return clustered
end

function BetweenTheLines:_compositeFullPage(view, bb)
    self._last_lines = nil
    self._last_colors = nil
    self._needs_dither = false

    if not self:isEffectivelyEnabled() or not self:isCreDocument() or not bb then
        return
    end

    local is_night = isNightModeActive()
    if is_night and self.cfg.night_mode_behavior == "disable" then
        return
    end

    local metrics = self:_readPageMetrics(view, bb)
    if not metrics or metrics.w < 32 or metrics.h < 32 then
        return
    end

    if self.cfg.hide_on_images then
        local thresh = (self.cfg.image_hide_threshold or 35) / 100
        if metrics.img_coverage >= thresh then
            return
        end
    end

    local cols = LinesLayout.computeColumns({
        screen_w = metrics.w,
        screen_h = metrics.h,
        margins = metrics.margins,
        header_h = metrics.header_h,
        footer_h = metrics.footer_h,
        footer_visible = metrics.footer_visible,
        visible_pages = metrics.visible_pages,
        cfg = self.cfg,
        scale = metrics.scale,
    })
    if #cols == 0 then
        return
    end

    -- F14: hide on chapter-opening pages (page mode only; per-column in 2-page view)
    local skip_cols = nil
    if self.cfg.hide_on_chapter_start
        and view.view_mode ~= "scroll"
        and self.ui and self.ui.toc
        and type(self.ui.toc.isChapterStart) == "function"
        and self.ui.document and self.ui.document.getCurrentPage
    then
        local ok_p, cur_page = pcall(self.ui.document.getCurrentPage, self.ui.document)
        if ok_p and type(cur_page) == "number" then
            if metrics.visible_pages < 2 then
                local ok_cs, is_cs = pcall(self.ui.toc.isChapterStart, self.ui.toc, cur_page)
                if ok_cs and is_cs then
                    return
                end
            else
                local ok1, cs1 = pcall(self.ui.toc.isChapterStart, self.ui.toc, cur_page)
                local ok2, cs2 = pcall(self.ui.toc.isChapterStart, self.ui.toc, cur_page + 1)
                local s1 = ok1 and cs1 == true
                local s2 = ok2 and cs2 == true
                if s1 and s2 then
                    return
                elseif s1 or s2 then
                    skip_cols = { [1] = s1, [2] = s2 }
                end
            end
        end
    end

    local layout_key = self:_computeLayoutKey(metrics, cols)
    self:_resetForLayout(layout_key)

    local t_ext0 = time.now()
    local clustered = nil
    local need_rhythm = not (self._rhythm_cache and self._rhythm_cache.frozen)
    local need_page_anchor = (self.cfg.line_mode == "uniform" and self.cfg.uniform_anchor == "per_page")
    local need_measured_cols = (self.cfg.line_reach == "text_width" or self.cfg.margin_rule ~= "off")
        and (not self._measured_cols or #self._measured_cols < #cols)
    if self.cfg.line_mode == "per_line" or self.cfg.line_mode == "hybrid"
        or self.cfg.ruler_enabled or self.cfg.hide_on_toc_pages
        or need_rhythm or need_page_anchor or need_measured_cols
    then
        clustered = self:_getClusteredLines(view, metrics, cols)
    end
    local extract_ms = time.to_ms(time.now() - t_ext0)

    -- F16: hide on link-heavy table-of-contents pages (opt-in; per-column in 2-page view)
    if self.cfg.hide_on_toc_pages and clustered
        and self.ui and self.ui.document and self.ui.document.getPageLinks
    then
        local ok_l, links = pcall(self.ui.document.getPageLinks, self.ui.document, true)
        if ok_l and type(links) == "table" and #links > 0 then
            local mh = self._rhythm_cache and self._rhythm_cache.modal_h or nil
            local skipped_count = 0
            for c = 1, #cols do
                if not (skip_cols and skip_cols[c])
                    and LinesLayout.isTocLikeColumn(links, cols[c], clustered[c], mh)
                then
                    skip_cols = skip_cols or {}
                    skip_cols[c] = true
                end
                if skip_cols and skip_cols[c] then
                    skipped_count = skipped_count + 1
                end
            end
            if skipped_count == #cols then
                return
            end
        end
    end

    local current_pos = 0
    if self.ui and self.ui.document and self.ui.document.getCurrentPos then
        local ok_p, p = pcall(self.ui.document.getCurrentPos, self.ui.document)
        if ok_p and type(p) == "number" then
            current_pos = p
        end
    end

    local fallback_step = math.max(12, (metrics.font_size_px or (24 * metrics.scale)) * (metrics.line_spacing_pct / 100) * 1.18)
    if clustered and need_rhythm then
        self._rhythm_cache = LinesLayout.updateBookRhythm(
            self._rhythm_cache, self:_getPageKey(view), clustered, fallback_step, current_pos
        )
    end
    if clustered then
        local mh = self._rhythm_cache and self._rhythm_cache.modal_h or nil
        self._measured_cols = LinesLayout.measureTextColumns(self._measured_cols, clustered, mh)
    end
    LinesLayout.applyMeasuredColumns(cols, self._measured_cols)

    local anchor_screen_y = nil
    if self._rhythm_cache and self._rhythm_cache.anchor_doc_y then
        anchor_screen_y = self._rhythm_cache.anchor_doc_y - current_pos
    elseif self._rhythm_cache then
        anchor_screen_y = self._rhythm_cache.anchor_y
    end

    local lines = LinesLayout.computeRuledLines({
        cols = cols,
        cfg = self.cfg,
        scale = metrics.scale,
        font_size_px = metrics.font_size_px,
        line_spacing_pct = metrics.line_spacing_pct,
        clustered_by_col = clustered,
        cached_rhythm = self._rhythm_cache,
        anchor_y = anchor_screen_y,
        img_coverage = metrics.img_coverage,
    })

    local items = {}
    local step_est = (self._rhythm_cache and self._rhythm_cache.step_y) or fallback_step
    local band_items = LinesLayout.computeAlternateBands(cols, lines, step_est, self.cfg, metrics.scale)
    for i = 1, #band_items do
        items[#items + 1] = band_items[i]
    end
    local rule_items = LinesLayout.applyGridPattern(cols, lines, step_est, self.cfg, metrics.scale)
    for i = 1, #rule_items do
        items[#items + 1] = rule_items[i]
    end
    local margin_items = LinesLayout.computeMarginRules(cols, lines, self.cfg, metrics.scale)
    for i = 1, #margin_items do
        items[#items + 1] = margin_items[i]
    end

    self._last_cols = cols
    self._last_clustered = clustered
    if self.cfg.ruler_enabled then
        local mh = self._rhythm_cache and self._rhythm_cache.modal_h or nil
        local ruler_band, clamped_idx, total_lines = LinesLayout.computeRulerBand(
            cols, clustered, self._ruler_index, self.cfg, metrics.scale, mh
        )
        self._ruler_index = clamped_idx
        self._ruler_count = total_lines
        self._ruler_band = ruler_band
        if ruler_band then
            items[#items + 1] = ruler_band
        end
    else
        self._ruler_band = nil
        self._ruler_count = 0
    end

    if skip_cols then
        local filtered = {}
        local mid_x = math.floor(metrics.w / 2)
        for i = 1, #items do
            local it = items[i]
            local c_idx = it.col
            if not c_idx then
                local cx = it.x or ((it.x0 + it.x1) * 0.5)
                c_idx = (cx < mid_x) and 1 or 2
            end
            if not skip_cols[c_idx] then
                filtered[#filtered + 1] = it
            end
        end
        items = filtered
    end

    if self.cfg.hide_under_highlights then
        local hl_rects = collectHighlightRects(view)
        if hl_rects then
            local rule_h = LinesRenderer.getRuleHeight(self.cfg, metrics.scale)
            items = LinesLayout.subtractHighlightRects(items, hl_rects, rule_h)
        end
    end

    if #items == 0 then
        return
    end

    local use_color = isColorScreen() and bb:isRGB()
    local colors = LinesConfig.resolveColors(self.cfg, is_night, use_color)

    self._last_lines = items
    self._last_colors = colors
    self._last_scale = metrics.scale
    self._needs_dither = (colors.rule.is_color == true or colors.margin.is_color == true)
        and (Device ~= nil and Device.hasKaleidoWfm ~= nil and Device:hasKaleidoWfm() == true)

    local t_draw0 = time.now()
    LinesRenderer.drawItems(bb, items, colors, self.cfg, metrics.scale)
    local draw_ms = time.to_ms(time.now() - t_draw0)

    logger.dbg("BetweenTheLines: extract", extract_ms, "draw", draw_ms, "lines", #items)
end

function BetweenTheLines:_compositeFooterStrip(footer, bb)
    if not self:isEffectivelyEnabled() or not self:isCreDocument() or not bb then
        return
    end
    if self.cfg.footer_mode ~= "behind_footer" then
        return
    end
    if not self._last_lines or not self._last_colors then
        return
    end
    local fh = footer.getHeight and footer:getHeight() or 0
    if fh <= 0 then
        return
    end
    local bb_h = bb:getHeight()
    local y0 = math.max(0, bb_h - fh - 2)
    local extra = LinesRenderer.getRuleHeight(self.cfg, self._last_scale)
    local strip_items = LinesRenderer.clipItems(self._last_lines, y0, bb_h - 1, extra)
    if #strip_items > 0 then
        LinesRenderer.drawItems(bb, strip_items, self._last_colors, self.cfg, self._last_scale)
    end
end

-- ============================================================================
-- Dispatcher actions (Gestures / QuickMenu / Profiles)
-- ============================================================================

function BetweenTheLines:onDispatcherRegisterActions()
    Dispatcher:registerAction("betweenthelines_toggle", {
        category = "none",
        event = "BetweenTheLinesToggle",
        title = _("Between the Lines: toggle on/off"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_set_preset", {
        category = "string",
        event = "BetweenTheLinesSetPreset",
        title = _("Between the Lines: set preset"),
        args_func = function()
            if active_plugin_instance then
                return active_plugin_instance:getAllPresetKeysAndLabels()
            end
            local keys, labels = {}, {}
            for i = 1, #LinesConfig.PRESET_ORDER do
                local k = LinesConfig.PRESET_ORDER[i]
                keys[#keys + 1] = k
                labels[#labels + 1] = PRESET_LABELS[k] or k
            end
            return keys, labels
        end,
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_cycle_preset", {
        category = "none",
        event = "BetweenTheLinesCyclePreset",
        title = _("Between the Lines: cycle preset"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_cycle_line_style", {
        category = "none",
        event = "BetweenTheLinesCycleLineStyle",
        title = _("Between the Lines: cycle line style"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_cycle_line_mode", {
        category = "none",
        event = "BetweenTheLinesCycleLineMode",
        title = _("Between the Lines: cycle line mode"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_darker", {
        category = "none",
        event = "BetweenTheLinesDarker",
        title = _("Between the Lines: darker lines"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_lighter", {
        category = "none",
        event = "BetweenTheLinesLighter",
        title = _("Between the Lines: lighter lines"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_cycle_book_override", {
        category = "none",
        event = "BetweenTheLinesCycleBookOverride",
        title = _("Between the Lines: cycle book override"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_toggle_footer_mode", {
        category = "none",
        event = "BetweenTheLinesToggleFooterMode",
        title = _("Between the Lines: toggle status bar mode"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_cycle_grid_pattern", {
        category = "none",
        event = "BetweenTheLinesCycleGridPattern",
        title = _("Between the Lines: cycle grid pattern"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_ruler_toggle", {
        category = "none",
        event = "BetweenTheLinesRulerToggle",
        title = _("Between the Lines: toggle reading ruler"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_ruler_next", {
        category = "none",
        event = "BetweenTheLinesRulerNext",
        title = _("Between the Lines: reading ruler next line"),
        rolling = true,
    })
    Dispatcher:registerAction("betweenthelines_ruler_prev", {
        category = "none",
        event = "BetweenTheLinesRulerPrev",
        title = _("Between the Lines: reading ruler previous line"),
        rolling = true,
    })
end

function BetweenTheLines:_requireCreForAction()
    if self:isCreDocument() then
        return true
    end
    Notification:notify(_("Between the Lines only works with reflowable books"))
    return false
end

function BetweenTheLines:_notifyToggleScope(scope)
    local on = self:isEffectivelyEnabled()
    if scope == "book" then
        Notification:notify(on
            and _("Between the Lines: enabled for this book")
            or _("Between the Lines: disabled for this book"))
    else
        Notification:notify(on
            and _("Between the Lines: enabled for all books")
            or _("Between the Lines: disabled for all books"))
    end
end

function BetweenTheLines:onBetweenTheLinesToggle()
    if not self:_requireCreForAction() then
        return true
    end
    local scope = (self.edit_scope == "book" or self:_hasBookOverride("enabled")) and "book" or "global"
    self:setOption("enabled", not self.cfg.enabled, { scope = scope, refresh_type = "partial" })
    self:_notifyToggleScope(scope)
    return true
end

local function nextInList(list, cur)
    for i = 1, #list do
        if list[i] == cur then
            return list[(i % #list) + 1]
        end
    end
    return list[1]
end

function BetweenTheLines:onBetweenTheLinesSetPreset(preset_name)
    if not self:_requireCreForAction() then
        return true
    end
    if self:applyPreset(preset_name, { refresh_type = "partial" }) then
        Notification:notify(T(_("Between the Lines preset: %1"), PRESET_LABELS[preset_name] or preset_name))
    else
        Notification:notify(_("Between the Lines: preset not found"))
    end
    return true
end

function BetweenTheLines:onBetweenTheLinesCyclePreset()
    if not self:_requireCreForAction() then
        return true
    end
    local all_keys = self:getAllPresetKeysAndLabels()
    local nxt = nextInList(all_keys, self.cfg.preset)
    self:applyPreset(nxt, { refresh_type = "partial" })
    Notification:notify(T(_("Between the Lines preset: %1"), PRESET_LABELS[nxt] or nxt))
    return true
end

function BetweenTheLines:onBetweenTheLinesCycleLineStyle()
    if not self:_requireCreForAction() then
        return true
    end
    local nxt = nextInList(LinesConfig.LINE_STYLES, self.cfg.line_style)
    self:setOption("line_style", nxt, { refresh_type = "partial" })
    Notification:notify(T(_("Between the Lines style: %1"), LINE_STYLE_LABELS[nxt] or nxt))
    return true
end

function BetweenTheLines:onBetweenTheLinesCycleLineMode()
    if not self:_requireCreForAction() then
        return true
    end
    local nxt = nextInList(LinesConfig.LINE_MODES, self.cfg.line_mode)
    self:setOption("line_mode", nxt, { refresh_type = "partial" })
    Notification:notify(T(_("Between the Lines mode: %1"), LINE_MODE_LABELS[nxt] or nxt))
    return true
end

function BetweenTheLines:_stepDarkness(delta)
    if not self:_requireCreForAction() then
        return true
    end
    local use_night = isNightModeActive() and self.cfg.night_darkness_custom
    local key = use_night and "night_line_darkness" or "line_darkness"
    local bounds = LinesConfig.NUMERIC_BOUNDS[key]
    local cur = self.cfg[key]
    local nxt = math.max(bounds[1], math.min(bounds[2], cur + delta))
    self:setOption(key, nxt, { refresh_type = "partial" })
    Notification:notify(T(_("Between the Lines darkness: %1%"), self.cfg[key]))
    return true
end

function BetweenTheLines:onBetweenTheLinesDarker()
    return self:_stepDarkness(5)
end

function BetweenTheLines:onBetweenTheLinesLighter()
    return self:_stepDarkness(-5)
end

function BetweenTheLines:onBetweenTheLinesCycleBookOverride()
    if not self:_requireCreForAction() then
        return true
    end
    local cur = self.book_overrides.enabled
    if cur == nil then
        self:setOption("enabled", true, { scope = "book", refresh_type = "partial" })
        Notification:notify(_("Between the Lines: forced on for this book"))
    elseif cur == true then
        self:setOption("enabled", false, { scope = "book", refresh_type = "partial" })
        Notification:notify(_("Between the Lines: forced off for this book"))
    else
        self.book_overrides.enabled = nil
        self:_rebuildEffectiveConfig()
        self:saveBookSettings()
        self:requestRepaint("partial")
        Notification:notify(_("Between the Lines: following global setting"))
    end
    return true
end

function BetweenTheLines:onBetweenTheLinesToggleFooterMode()
    if not self:_requireCreForAction() then
        return true
    end
    local nxt = (self.cfg.footer_mode == "above_footer") and "behind_footer" or "above_footer"
    self:setOption("footer_mode", nxt, { refresh_type = "partial" })
    Notification:notify(T(_("Between the Lines status bar: %1"), FOOTER_MODE_LABELS[nxt] or nxt))
    return true
end

function BetweenTheLines:onBetweenTheLinesCycleGridPattern()
    if not self:_requireCreForAction() then
        return true
    end
    local nxt = nextInList(LinesConfig.GRID_PATTERNS, self.cfg.grid_pattern)
    self:setOption("grid_pattern", nxt, { refresh_type = "partial" })
    Notification:notify(T(_("Between the Lines pattern: %1"), GRID_PATTERN_LABELS[nxt] or nxt))
    return true
end

function BetweenTheLines:_requestRulerRepaint(old_band, new_band)
    if not self.view or not self.view.dialog then
        return
    end
    local b1, b2 = old_band, new_band
    if b1 and b2 then
        local x0 = math.min(b1.x0, b2.x0)
        local y0 = math.min(b1.y0, b2.y0)
        local x1 = math.max(b1.x1, b2.x1)
        local y1 = math.max(b1.y1, b2.y1)
        local rect = Geom:new{ x = x0, y = y0, w = x1 - x0 + 1, h = y1 - y0 + 1 }
        UIManager:setDirty(self.view.dialog, function()
            return "ui", rect
        end)
    else
        UIManager:setDirty(self.view.dialog, "ui")
    end
end

function BetweenTheLines:onBetweenTheLinesRulerToggle()
    if not self:_requireCreForAction() then
        return true
    end
    self._ruler_index = 1
    self:setOption("ruler_enabled", not self.cfg.ruler_enabled, { refresh_type = "ui" })
    Notification:notify(self.cfg.ruler_enabled
        and _("Between the Lines reading ruler: enabled")
        or _("Between the Lines reading ruler: disabled"))
    return true
end

function BetweenTheLines:_stepRuler(delta)
    if not self:_requireCreForAction() then
        return true
    end
    if not self.cfg.ruler_enabled then
        self._ruler_index = 1
        self:setOption("ruler_enabled", true, { refresh_type = "ui" })
        return true
    end
    local total = self._ruler_count or 0
    local cur = self._ruler_index or 1
    local old_band = self._ruler_band

    if delta > 0 and total > 0 and cur >= total then
        if self.cfg.ruler_auto_turn and self.ui and self.ui.handleEvent then
            self._ruler_index = 1
            self._ruler_band = nil
            self.ui:handleEvent(Event:new("GotoViewRel", 1))
        end
        return true
    elseif delta < 0 and cur <= 1 then
        if self.cfg.ruler_auto_turn and self.ui and self.ui.handleEvent then
            self._ruler_pending_last = true
            self._ruler_band = nil
            self.ui:handleEvent(Event:new("GotoViewRel", -1))
        end
        return true
    end

    local nxt = cur + delta
    if total > 0 then
        nxt = math.max(1, math.min(total, nxt))
    else
        nxt = math.max(1, nxt)
    end
    self._ruler_index = nxt

    local new_band = nil
    if self._last_cols and self._last_clustered then
        local mh = self._rhythm_cache and self._rhythm_cache.modal_h or nil
        new_band = LinesLayout.computeRulerBand(
            self._last_cols, self._last_clustered, self._ruler_index, self.cfg, self._last_scale, mh
        )
    end
    self:_requestRulerRepaint(old_band, new_band)
    return true
end

function BetweenTheLines:onBetweenTheLinesRulerNext()
    return self:_stepRuler(1)
end

function BetweenTheLines:onBetweenTheLinesRulerPrev()
    return self:_stepRuler(-1)
end

-- ============================================================================
-- Menu UI
-- ============================================================================

function BetweenTheLines:_openSpinSetting(opts)
    local plugin = self
    local bounds = LinesConfig.NUMERIC_BOUNDS[opts.key]
    local widget = SpinWidget:new{
        title_text = opts.title,
        info_text = opts.info,
        value = self.cfg[opts.key],
        value_min = bounds[1],
        value_max = bounds[2],
        value_step = opts.step or 1,
        value_hold_step = opts.hold_step or 5,
        unit = opts.unit or "",
        default_value = LinesConfig.DEFAULTS[opts.key],
        callback = function(spin)
            plugin:setOption(opts.key, spin.value, {
                touchmenu_instance = opts.touchmenu_instance,
            })
        end,
    }
    UIManager:show(widget)
end

function BetweenTheLines:_makeRadioItems(key, order, labels, item_enabled_funcs)
    local items = {}
    for _, val in ipairs(order) do
        local item = {
            text = labels[val] or val,
            radio = true,
            checked_func = function()
                return self.cfg[key] == val
            end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:setOption(key, val, { touchmenu_instance = touchmenu_instance })
            end,
        }
        if item_enabled_funcs and item_enabled_funcs[val] then
            item.enabled_func = item_enabled_funcs[val]
        end
        items[#items + 1] = item
    end
    return items
end

function BetweenTheLines:addToMainMenu(menu_items)
    local is_cre = function()
        return self:isCreDocument()
    end

    local function buildPresetMenu()
        local items = {}
        for _, pkey in ipairs(LinesConfig.PRESET_ORDER) do
            items[#items + 1] = {
                text = PRESET_LABELS[pkey] or pkey,
                radio = true,
                checked_func = function()
                    return self.cfg.preset == pkey
                end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    self:applyPreset(pkey, { touchmenu_instance = touchmenu_instance })
                end,
            }
        end
        if #items > 0 then
            items[#items].separator = true
        end

        local user_names = {}
        for name in pairs(self.user_presets or {}) do
            user_names[#user_names + 1] = name
        end
        table.sort(user_names)
        for _, uname in ipairs(user_names) do
            items[#items + 1] = {
                text = uname,
                radio = true,
                checked_func = function()
                    return self.cfg.preset == uname
                end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    self:applyPreset(uname, { touchmenu_instance = touchmenu_instance })
                end,
                hold_callback = function(touchmenu_instance)
                    local action_dlg
                    action_dlg = ButtonDialog:new{
                        title = uname,
                        buttons = {
                            {
                                {
                                    text = _("Rename"),
                                    callback = function()
                                        UIManager:close(action_dlg)
                                        local rename_dlg
                                        rename_dlg = InputDialog:new{
                                            title = _("Rename preset"),
                                            input = uname,
                                            buttons = {
                                                {
                                                    { text = _("Cancel"), id = "close", callback = function() UIManager:close(rename_dlg) end },
                                                    {
                                                        text = _("Rename"),
                                                        is_enter_default = true,
                                                        callback = function()
                                                            local ok = self:renameUserPreset(uname, rename_dlg:getInputText(), {
                                                                touchmenu_instance = touchmenu_instance,
                                                            })
                                                            if not ok then
                                                                Notification:notify(_("Invalid or duplicate preset name"))
                                                                return
                                                            end
                                                            UIManager:close(rename_dlg)
                                                        end,
                                                    },
                                                },
                                            },
                                        }
                                        UIManager:show(rename_dlg)
                                        rename_dlg:onShowKeyboard()
                                    end,
                                },
                                {
                                    text = _("Delete"),
                                    callback = function()
                                        UIManager:close(action_dlg)
                                        UIManager:show(ConfirmBox:new{
                                            text = T(_("Delete preset '%1'?"), uname),
                                            ok_text = _("Delete"),
                                            ok_callback = function()
                                                self:deleteUserPreset(uname, { touchmenu_instance = touchmenu_instance })
                                            end,
                                        })
                                    end,
                                },
                            },
                        },
                    }
                    UIManager:show(action_dlg)
                end,
            }
        end
        if #user_names > 0 then
            items[#items].separator = true
        end

        items[#items + 1] = {
            text = _("Save current settings as preset\u{2026}"),
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                local dlg
                dlg = InputDialog:new{
                    title = _("Save preset (max 40 chars)"),
                    input = "",
                    buttons = {
                        {
                            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dlg) end },
                            {
                                text = _("Save"),
                                is_enter_default = true,
                                callback = function()
                                    local name = LinesConfig.sanitizePresetName(dlg:getInputText())
                                    if not name then
                                        Notification:notify(_("Preset name cannot be empty"))
                                        return
                                    end
                                    if LinesConfig.PRESETS[name] then
                                        Notification:notify(_("Cannot overwrite a built-in preset"))
                                        return
                                    end
                                    UIManager:close(dlg)
                                    if self.user_presets[name] then
                                        UIManager:show(ConfirmBox:new{
                                            text = T(_("Overwrite existing preset '%1'?"), name),
                                            ok_text = _("Overwrite"),
                                            ok_callback = function()
                                                self:saveUserPreset(name, { touchmenu_instance = touchmenu_instance })
                                            end,
                                        })
                                    else
                                        self:saveUserPreset(name, { touchmenu_instance = touchmenu_instance })
                                    end
                                end,
                            },
                        },
                    },
                }
                UIManager:show(dlg)
                dlg:onShowKeyboard()
            end,
        }
        items[#items + 1] = {
            text = _("Export presets"),
            enabled_func = function() return next(self.user_presets or {}) ~= nil end,
            keep_menu_open = true,
            callback = function()
                self:exportUserPresets()
            end,
        }
        items[#items + 1] = {
            text = _("Import presets"),
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:importUserPresets(nil, { touchmenu_instance = touchmenu_instance })
            end,
        }
        return items
    end

    local scope_menu = {
        {
            text = _("All books"),
            radio = true,
            checked_func = function() return self.edit_scope == "global" end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self.edit_scope = "global"
                if touchmenu_instance then touchmenu_instance:updateItems() end
            end,
        },
        {
            text = _("This book only"),
            radio = true,
            checked_func = function() return self.edit_scope == "book" end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self.edit_scope = "book"
                if touchmenu_instance then touchmenu_instance:updateItems() end
            end,
        },
    }

    local position_menu = {
        {
            text_func = function()
                return self:_markOverride(
                    T(_("Horizontal reach: %1"), LINE_REACH_LABELS[self.cfg.line_reach] or self.cfg.line_reach),
                    "line_reach"
                )
            end,
            sub_item_table = self:_makeRadioItems(
                "line_reach", LinesConfig.LINE_REACHES, LINE_REACH_LABELS,
                { line_length = function() return self.cfg.line_mode ~= "uniform" end }
            ),
        },
        {
            text_func = function()
                return self:_markOverride(T(_("Screen edge inset: %1 px"), self.cfg.line_inset), "line_inset")
            end,
            enabled_func = function() return self.cfg.line_reach == "screen_inset" end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:_openSpinSetting({
                    key = "line_inset",
                    title = _("Horizontal edge inset"),
                    info = _("How far the lines stop from the left and right edges of the screen."),
                    step = 2,
                    hold_step = 10,
                    unit = "px",
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                return self:_markOverride(T(_("Top/bottom grid margin: %1 px"), self.cfg.line_v_inset), "line_v_inset")
            end,
            enabled_func = function() return self.cfg.line_mode == "uniform" end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:_openSpinSetting({
                    key = "line_v_inset",
                    title = _("Top/bottom grid margin"),
                    info = _("Vertical clearance at the top and bottom of the page in uniform grid mode."),
                    step = 2,
                    hold_step = 10,
                    unit = "px",
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                return self:_markOverride(
                    T(_("Uniform grid alignment: %1"), UNIFORM_ANCHOR_LABELS[self.cfg.uniform_anchor] or self.cfg.uniform_anchor),
                    "uniform_anchor"
                )
            end,
            enabled_func = function() return self.cfg.line_mode == "uniform" end,
            sub_item_table = self:_makeRadioItems(
                "uniform_anchor", LinesConfig.UNIFORM_ANCHORS, UNIFORM_ANCHOR_LABELS
            ),
        },
        {
            text_func = function()
                local v = self.cfg.hybrid_max_gap_lines
                local label = v == 0 and _("unlimited") or tostring(v)
                return self:_markOverride(T(_("Max lines to fill in a gap: %1"), label), "hybrid_max_gap_lines")
            end,
            enabled_func = function() return self.cfg.line_mode == "hybrid" end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:_openSpinSetting({
                    key = "hybrid_max_gap_lines",
                    title = _("Max lines to fill in a gap"),
                    info = _("Maximum blank lines ruled inside a gap in hybrid mode (0 = unlimited)."),
                    step = 1,
                    hold_step = 3,
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                return self:_markOverride(_("Body text only (skip headings/footnotes)"), "body_text_only")
            end,
            enabled_func = function() return self.cfg.line_mode ~= "uniform" end,
            checked_func = function() return self.cfg.body_text_only end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:setOption("body_text_only", not self.cfg.body_text_only, {
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                return self:_markOverride(
                    T(_("Margin rule: %1"), MARGIN_RULE_LABELS[self.cfg.margin_rule] or self.cfg.margin_rule),
                    "margin_rule"
                )
            end,
            sub_item_table = (function()
                local items = self:_makeRadioItems(
                    "margin_rule", LinesConfig.MARGIN_RULES, MARGIN_RULE_LABELS
                )
                items[#items].separator = true
                items[#items + 1] = {
                    text_func = function()
                        return self:_markOverride(T(_("Margin gap: %1 px"), self.cfg.margin_rule_gap), "margin_rule_gap")
                    end,
                    enabled_func = function() return self.cfg.margin_rule ~= "off" end,
                    keep_menu_open = true,
                    callback = function(touchmenu_instance)
                        self:_openSpinSetting({
                            key = "margin_rule_gap",
                            title = _("Margin rule gap"),
                            info = _("Distance between the vertical margin rule and the text column edge."),
                            step = 2,
                            hold_step = 8,
                            unit = "px",
                            touchmenu_instance = touchmenu_instance,
                        })
                    end,
                }
                items[#items + 1] = {
                    text_func = function()
                        return self:_markOverride(T(_("Margin darkness: %1%"), self.cfg.margin_rule_darkness), "margin_rule_darkness")
                    end,
                    enabled_func = function() return self.cfg.margin_rule ~= "off" end,
                    keep_menu_open = true,
                    callback = function(touchmenu_instance)
                        self:_openSpinSetting({
                            key = "margin_rule_darkness",
                            title = _("Margin rule darkness"),
                            step = 5,
                            hold_step = 15,
                            unit = "%",
                            touchmenu_instance = touchmenu_instance,
                        })
                    end,
                }
                items[#items + 1] = {
                    text_func = function()
                        return self:_markOverride(
                            T(_("Margin tint: %1"), MARGIN_TINT_LABELS[self.cfg.margin_rule_tint] or self.cfg.margin_rule_tint),
                            "margin_rule_tint"
                        )
                    end,
                    enabled_func = function() return self.cfg.margin_rule ~= "off" and isColorScreen() end,
                    sub_item_table = self:_makeRadioItems(
                        "margin_rule_tint", LinesConfig.MARGIN_RULE_TINTS, MARGIN_TINT_LABELS
                    ),
                }
                return items
            end)(),
        },
        {
            text_func = function()
                return self:_markOverride(_("Alternating shaded bands"), "alternate_bands")
            end,
            checked_func = function() return self.cfg.alternate_bands end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:setOption("alternate_bands", not self.cfg.alternate_bands, {
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                return self:_markOverride(T(_("Band darkness: %1%"), self.cfg.band_darkness), "band_darkness")
            end,
            enabled_func = function() return self.cfg.alternate_bands end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:_openSpinSetting({
                    key = "band_darkness",
                    title = _("Shaded band darkness"),
                    step = 2,
                    hold_step = 5,
                    unit = "%",
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                local v = self.cfg.line_v_offset
                return self:_markOverride(
                    T(_("Baseline offset: %1 px"), v > 0 and ("+" .. v) or tostring(v)),
                    "line_v_offset"
                )
            end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:_openSpinSetting({
                    key = "line_v_offset",
                    title = _("Line baseline offset"),
                    info = _("Vertical nudge in pixels so lines sit cleanly under descenders."),
                    step = 1,
                    hold_step = 3,
                    unit = "px",
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
    }

    local behavior_menu = {
        {
            text_func = function()
                return self:_markOverride(
                    T(_("Status bar (footer): %1"), FOOTER_MODE_LABELS[self.cfg.footer_mode] or self.cfg.footer_mode),
                    "footer_mode"
                )
            end,
            sub_item_table = self:_makeRadioItems(
                "footer_mode", LinesConfig.FOOTER_MODES, FOOTER_MODE_LABELS
            ),
        },
        {
            text_func = function()
                return self:_markOverride(
                    T(_("Two-page mode: %1"), TWO_PAGE_LABELS[self.cfg.two_page_mode] or self.cfg.two_page_mode),
                    "two_page_mode"
                )
            end,
            sub_item_table = self:_makeRadioItems(
                "two_page_mode", LinesConfig.TWO_PAGE_MODES, TWO_PAGE_LABELS
            ),
        },
        {
            text_func = function()
                return self:_markOverride(_("Hide on covers & image pages"), "hide_on_images")
            end,
            checked_func = function() return self.cfg.hide_on_images end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:setOption("hide_on_images", not self.cfg.hide_on_images, {
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                return self:_markOverride(
                    T(_("Image coverage threshold: %1%"), self.cfg.image_hide_threshold),
                    "image_hide_threshold"
                )
            end,
            enabled_func = function() return self.cfg.hide_on_images end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:_openSpinSetting({
                    key = "image_hide_threshold",
                    title = _("Image page hide threshold"),
                    info = _("Hide lines when images cover at least this percentage of the page."),
                    step = 5,
                    hold_step = 15,
                    unit = "%",
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                return self:_markOverride(
                    T(_("Reading ruler: %1"), self.cfg.ruler_enabled and _("On") or _("Off")),
                    "ruler_enabled"
                )
            end,
            sub_item_table = {
                {
                    text_func = function()
                        return self:_markOverride(_("Enable reading ruler"), "ruler_enabled")
                    end,
                    checked_func = function() return self.cfg.ruler_enabled end,
                    keep_menu_open = true,
                    callback = function(touchmenu_instance)
                        self._ruler_index = 1
                        self:setOption("ruler_enabled", not self.cfg.ruler_enabled, {
                            touchmenu_instance = touchmenu_instance,
                        })
                    end,
                },
                {
                    text_func = function()
                        return self:_markOverride(T(_("Ruler darkness: %1%"), self.cfg.ruler_darkness), "ruler_darkness")
                    end,
                    enabled_func = function() return self.cfg.ruler_enabled end,
                    keep_menu_open = true,
                    callback = function(touchmenu_instance)
                        self:_openSpinSetting({
                            key = "ruler_darkness",
                            title = _("Reading ruler darkness"),
                            step = 2,
                            hold_step = 5,
                            unit = "%",
                            touchmenu_instance = touchmenu_instance,
                        })
                    end,
                },
                {
                    text_func = function()
                        return self:_markOverride(_("Auto-turn page at first/last line"), "ruler_auto_turn")
                    end,
                    enabled_func = function() return self.cfg.ruler_enabled end,
                    checked_func = function() return self.cfg.ruler_auto_turn end,
                    keep_menu_open = true,
                    callback = function(touchmenu_instance)
                        self:setOption("ruler_auto_turn", not self.cfg.ruler_auto_turn, {
                            touchmenu_instance = touchmenu_instance,
                        })
                    end,
                },
            },
        },
        {
            text_func = function()
                return self:_markOverride(_("Hide on chapter-opening pages"), "hide_on_chapter_start")
            end,
            enabled_func = function() return not (self.view and self.view.view_mode == "scroll") end,
            checked_func = function() return self.cfg.hide_on_chapter_start end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:setOption("hide_on_chapter_start", not self.cfg.hide_on_chapter_start, {
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                return self:_markOverride(_("Hide on table-of-contents pages"), "hide_on_toc_pages")
            end,
            checked_func = function() return self.cfg.hide_on_toc_pages end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:setOption("hide_on_toc_pages", not self.cfg.hide_on_toc_pages, {
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                return self:_markOverride(_("Hide rules under highlights"), "hide_under_highlights")
            end,
            checked_func = function() return self.cfg.hide_under_highlights end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                self:setOption("hide_under_highlights", not self.cfg.hide_under_highlights, {
                    touchmenu_instance = touchmenu_instance,
                })
            end,
        },
        {
            text_func = function()
                return self:_markOverride(
                    T(_("Night Mode: %1"), NIGHT_MODE_LABELS[self.cfg.night_mode_behavior] or self.cfg.night_mode_behavior),
                    "night_mode_behavior"
                )
            end,
            sub_item_table = (function()
                local items = self:_makeRadioItems(
                    "night_mode_behavior", LinesConfig.NIGHT_MODES, NIGHT_MODE_LABELS
                )
                items[#items].separator = true
                items[#items + 1] = {
                    text_func = function()
                        return self:_markOverride(_("Use separate Night Mode darkness"), "night_darkness_custom")
                    end,
                    enabled_func = function() return self.cfg.night_mode_behavior == "adapt" end,
                    checked_func = function() return self.cfg.night_darkness_custom end,
                    keep_menu_open = true,
                    callback = function(touchmenu_instance)
                        self:setOption("night_darkness_custom", not self.cfg.night_darkness_custom, {
                            touchmenu_instance = touchmenu_instance,
                        })
                    end,
                }
                items[#items + 1] = {
                    text_func = function()
                        return self:_markOverride(
                            T(_("Night Mode line darkness: %1%"), self.cfg.night_line_darkness),
                            "night_line_darkness"
                        )
                    end,
                    enabled_func = function()
                        return self.cfg.night_mode_behavior == "adapt" and self.cfg.night_darkness_custom
                    end,
                    keep_menu_open = true,
                    callback = function(touchmenu_instance)
                        self:_openSpinSetting({
                            key = "night_line_darkness",
                            title = _("Night Mode line darkness"),
                            step = 5,
                            hold_step = 15,
                            unit = "%",
                            touchmenu_instance = touchmenu_instance,
                        })
                    end,
                }
                return items
            end)(),
        },
        {
            text_func = function()
                local label = COLOR_TINT_LABELS[self.cfg.line_tint] or self.cfg.line_tint
                if self.cfg.line_tint == "custom" then
                    label = self.cfg.custom_tint_hex
                end
                return self:_markOverride(T(_("Line color tint: %1"), label), "line_tint")
            end,
            enabled_func = isColorScreen,
            sub_item_table = (function()
                local items = self:_makeRadioItems(
                    "line_tint", LinesConfig.COLOR_TINTS, COLOR_TINT_LABELS
                )
                items[#items].separator = true
                items[#items + 1] = {
                    text_func = function()
                        return self:_markOverride(
                            T(_("Custom hex color: %1"), self.cfg.custom_tint_hex),
                            "custom_tint_hex"
                        )
                    end,
                    keep_menu_open = true,
                    callback = function(touchmenu_instance)
                        local dlg
                        dlg = InputDialog:new{
                            title = _("Custom line color (#RRGGBB)"),
                            input = self.cfg.custom_tint_hex,
                            input_hint = "#4A6FA5",
                            buttons = {
                                {
                                    {
                                        text = _("Cancel"),
                                        id = "close",
                                        callback = function()
                                            UIManager:close(dlg)
                                        end,
                                    },
                                    {
                                        text = _("Save"),
                                        is_enter_default = true,
                                        callback = function()
                                            local raw = dlg:getInputText() or ""
                                            local valid = raw:match("^%s*(#%x%x%x%x%x%x)%s*$")
                                            if not valid then
                                                Notification:notify(_("Enter a 6-digit hex color like #4A6FA5"))
                                                return
                                            end
                                            UIManager:close(dlg)
                                            self:setOption("custom_tint_hex", valid:upper(), { no_repaint = true })
                                            self:setOption("line_tint", "custom", {
                                                touchmenu_instance = touchmenu_instance,
                                            })
                                        end,
                                    },
                                },
                            },
                        }
                        UIManager:show(dlg)
                        dlg:onShowKeyboard()
                    end,
                }
                return items
            end)(),
        },
    }

    menu_items.between_the_lines = {
        text = _("Between the lines"),
        sorting_hint = "typeset",
        enabled_func = is_cre,
        sub_item_table = {
            {
                text_func = function()
                    return T(_("Settings apply to: %1"),
                        self.edit_scope == "book" and _("This book only") or _("All books"))
                end,
                sub_item_table = scope_menu,
            },
            {
                text_func = function()
                    return self:_markOverride(_("Enable"), "enabled")
                end,
                checked_func = function()
                    return self:isEffectivelyEnabled()
                end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local scope = self.edit_scope or "global"
                    self:setOption("enabled", not self.cfg.enabled, {
                        scope = scope,
                        touchmenu_instance = touchmenu_instance,
                    })
                    self:_notifyToggleScope(scope)
                end,
            },
            {
                text = _("Clear this book's overrides"),
                enabled_func = function()
                    return next(LinesConfig.diff(self.global_cfg, self.book_overrides)) ~= nil
                end,
                separator = true,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    UIManager:show(ConfirmBox:new{
                        text = _("Clear all Between the Lines overrides for this book and revert to global settings?"),
                        ok_text = _("Clear"),
                        ok_callback = function()
                            self:clearBookOverrides({ touchmenu_instance = touchmenu_instance })
                        end,
                    })
                end,
            },
            {
                text_func = function()
                    local p = self.cfg.preset
                    local label = PRESET_LABELS[p] or (self.user_presets and self.user_presets[p] and p) or _("Custom")
                    return self:_markOverride(T(_("Preset: %1"), label), "preset")
                end,
                separator = true,
                sub_item_table_func = buildPresetMenu,
            },
            {
                text_func = function()
                    return self:_markOverride(
                        T(_("Line mode: %1"), LINE_MODE_LABELS[self.cfg.line_mode] or self.cfg.line_mode),
                        "line_mode"
                    )
                end,
                sub_item_table = self:_makeRadioItems(
                    "line_mode", LinesConfig.LINE_MODES, LINE_MODE_LABELS
                ),
            },
            {
                text_func = function()
                    return self:_markOverride(
                        T(_("Line style: %1"), LINE_STYLE_LABELS[self.cfg.line_style] or self.cfg.line_style),
                        "line_style"
                    )
                end,
                sub_item_table = self:_makeRadioItems(
                    "line_style", LinesConfig.LINE_STYLES, LINE_STYLE_LABELS
                ),
            },
            {
                text_func = function()
                    return self:_markOverride(
                        T(_("Grid pattern: %1"), GRID_PATTERN_LABELS[self.cfg.grid_pattern] or self.cfg.grid_pattern),
                        "grid_pattern"
                    )
                end,
                enabled_func = function() return self.cfg.line_mode ~= "per_line" end,
                sub_item_table = self:_makeRadioItems(
                    "grid_pattern", LinesConfig.GRID_PATTERNS, GRID_PATTERN_LABELS
                ),
            },
            {
                text_func = function()
                    return self:_markOverride(T(_("Line thickness: %1 px"), self.cfg.line_thickness), "line_thickness")
                end,
                sub_item_table = self:_makeRadioItems(
                    "line_thickness", { 1, 2 }, { [1] = _("1 px (hairline)"), [2] = _("2 px") }
                ),
            },
            {
                text_func = function()
                    return self:_markOverride(T(_("Line darkness: %1%"), self.cfg.line_darkness), "line_darkness")
                end,
                separator = true,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    self:_openSpinSetting({
                        key = "line_darkness",
                        title = _("Ruled line darkness"),
                        step = 5,
                        hold_step = 15,
                        unit = "%",
                        touchmenu_instance = touchmenu_instance,
                    })
                end,
            },
            {
                text = _("Position & inset"),
                sub_item_table = position_menu,
            },
            {
                text = _("Display & behavior"),
                separator = true,
                sub_item_table = behavior_menu,
            },
            {
                text = _("Reset to defaults"),
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    if self.edit_scope == "book" then
                        self:clearBookOverrides({ touchmenu_instance = touchmenu_instance })
                    else
                        self.global_cfg = LinesConfig.normalize(nil)
                        self:_rebuildEffectiveConfig()
                        self:saveSettings()
                        self:invalidateCaches()
                        self:requestRepaint("ui")
                        if touchmenu_instance then
                            touchmenu_instance:updateItems()
                        end
                    end
                end,
            },
        },
    }
end

return BetweenTheLines
