--[[--
Pure-Lua ruled-line layout engine for Between the Lines.

Computes:
  1. Page column bounds for single-page and two-page spread layouts, respecting
     top header height and bottom status bar (footer) placement.
  2. Clustered text-line boxes from CREngine word/segment boxes.
  3. Modal body line rhythm (line step + anchor baseline) so uniform grids
     align cleanly with the rendered font's actual metrics rather than drifting.
  4. Final ruled-line draw segments `{ x0, x1, y }` for "uniform" and "per_line"
     modes across all horizontal reach options ("screen_inset", "text_width",
     "edge_to_edge").

@module lines_layout
--]]

local floor = math.floor
local ceil = math.ceil
local min = math.min
local max = math.max
local abs = math.abs
local sort = table.sort

local LinesLayout = {}

LinesLayout.MIN_RHYTHM_SAMPLES = 12
LinesLayout.MIN_ACTIVE_SAMPLES = 3
LinesLayout.MIN_BODY_LINES_FOR_CALIBRATION = 3

--- Compute page column rectangles (1 column normally, or 2 in two-page split mode).
function LinesLayout.computeColumns(params)
    local screen_w = floor(params.screen_w or 0)
    local screen_h = floor(params.screen_h or 0)
    if screen_w < 32 or screen_h < 32 then
        return {}
    end

    local m = params.margins or {}
    local m_left = max(0, floor(m.left or 0))
    local m_right = max(0, floor(m.right or 0))
    local m_top = max(0, floor(m.top or 0))
    local m_bottom = max(0, floor(m.bottom or 0))
    local header_h = max(0, floor(params.header_h or 0))
    local footer_h = (params.footer_visible and params.footer_h and params.footer_h > 0)
        and floor(params.footer_h) or 0
    local cfg = params.cfg
    local scale = params.scale or 1.0

    local y0 = header_h
    local y1 = screen_h
    if footer_h > 0 and cfg.footer_mode == "above_footer" then
        local gap = max(2, floor(4 * scale + 0.5))
        y1 = max(y0 + 16, screen_h - footer_h - gap)
    end

    local text_y0 = max(y0, header_h + m_top)
    local text_y1 = min(y1, screen_h - m_bottom)
    if text_y1 < text_y0 + 10 then
        text_y1 = y1
    end

    local visible_pages = params.visible_pages or 1
    if visible_pages >= 2 and cfg.two_page_mode == "split" then
        local mid_x = floor(screen_w / 2)
        return {
            {
                x0 = 0, x1 = mid_x,
                y0 = y0, y1 = y1,
                text_x0 = min(mid_x - 4, m_left),
                text_x1 = max(4, mid_x - m_right),
                text_y0 = text_y0, text_y1 = text_y1,
            },
            {
                x0 = mid_x, x1 = screen_w,
                y0 = y0, y1 = y1,
                text_x0 = min(screen_w - 4, mid_x + m_left),
                text_x1 = max(mid_x + 4, screen_w - m_right),
                text_y0 = text_y0, text_y1 = text_y1,
            },
        }
    end

    return {
        {
            x0 = 0, x1 = screen_w,
            y0 = y0, y1 = y1,
            text_x0 = min(screen_w - 4, m_left),
            text_x1 = max(4, screen_w - m_right),
            text_y0 = text_y0, text_y1 = text_y1,
        },
    }
end

--- Cluster raw CREngine word/segment boxes `{x0, y0, x1, y1}` into unique
-- visual text lines per page column.
function LinesLayout.clusterLinesByColumn(raw_boxes, cols)
    local per_col = {}
    for c = 1, #cols do
        per_col[c] = {}
    end
    if type(raw_boxes) ~= "table" or #raw_boxes == 0 or #cols == 0 then
        return per_col
    end

    local buckets = {}
    for c = 1, #cols do
        buckets[c] = {}
    end

    for i = 1, #raw_boxes do
        local b = raw_boxes[i]
        local bx0 = b.x0 or b.x
        local by0 = b.y0 or b.y
        local bx1 = b.x1 or (bx0 and b.w and (bx0 + b.w))
        local by1 = b.y1 or (by0 and b.h and (by0 + b.h))
        if bx0 and by0 and bx1 and by1 and bx1 > bx0 and by1 > by0 then
            local cx = (bx0 + bx1) * 0.5
            local target_c = 1
            for c = 1, #cols do
                local col = cols[c]
                if cx >= col.x0 and cx < col.x1 then
                    target_c = c
                    break
                end
            end
            local list = buckets[target_c]
            list[#list + 1] = { x0 = bx0, y0 = by0, x1 = bx1, y1 = by1 }
        end
    end

    for c = 1, #cols do
        local list = buckets[c]
        if #list > 0 then
            sort(list, function(a, b)
                if a.y0 == b.y0 then
                    return a.x0 < b.x0
                end
                return a.y0 < b.y0
            end)

            local merged = {}
            for i = 1, #list do
                local b = list[i]
                local bh = b.y1 - b.y0
                local cur = merged[#merged]
                if cur then
                    local ch = cur.y1 - cur.y0
                    local overlap = min(cur.y1, b.y1) - max(cur.y0, b.y0)
                    local min_h = min(ch, bh)
                    if (min_h > 0 and overlap >= min_h * 0.35)
                        or abs(cur.y1 - b.y1) <= max(3, min_h * 0.25)
                    then
                        if b.x0 < cur.x0 then cur.x0 = b.x0 end
                        if b.x1 > cur.x1 then cur.x1 = b.x1 end
                        if b.y0 < cur.y0 then cur.y0 = b.y0 end
                        if b.y1 > cur.y1 then cur.y1 = b.y1 end
                    else
                        merged[#merged + 1] = { x0 = b.x0, y0 = b.y0, x1 = b.x1, y1 = b.y1 }
                    end
                else
                    merged[1] = { x0 = b.x0, y0 = b.y0, x1 = b.x1, y1 = b.y1 }
                end
            end
            per_col[c] = merged
        end
    end

    return per_col
end

-- Fraction of CREngine's line box height from y1 upward to the typographic
-- baseline (CREngine word boxes include descender + interline leading down to
-- the next line's ascenders, so y1 itself sits right against the next line's
-- caps; subtracting ~20% of line box height puts the rule right under the
-- text baseline with clean space above the following line).
local BASELINE_UP_RATIO = 0.20

local function estimateBaselineY(box)
    local h = max(0, box.y1 - box.y0)
    return box.y1 - h * BASELINE_UP_RATIO
end

--- Find the peak 3-px bin `(v-1, v, v+1)` in an integer histogram.
local function findHistogramPeak(hist)
    local best_v, best_score = nil, -1
    for v, count in pairs(hist) do
        local score = count + (hist[v - 1] or 0) + (hist[v + 1] or 0)
        if score > best_score or (score == best_score and v < (best_v or 1e9)) then
            best_score = score
            best_v = v
        end
    end
    if not best_v then
        return nil, 0, 0
    end
    local sum_v, n_v = 0, 0
    for dv = -1, 1 do
        local c = hist[best_v + dv]
        if c and c > 0 then
            sum_v = sum_v + (best_v + dv) * c
            n_v = n_v + c
        end
    end
    if n_v == 0 then
        return nil, 0, 0
    end
    return sum_v / n_v, best_v, n_v
end

--- Estimate modal line box height from a list of clustered lines.
function LinesLayout.estimateModalHeight(clustered_lines)
    if type(clustered_lines) ~= "table" or #clustered_lines == 0 then
        return nil
    end
    local h_hist = {}
    for i = 1, #clustered_lines do
        local h = floor((clustered_lines[i].y1 - clustered_lines[i].y0) + 0.5)
        if h >= 4 then
            h_hist[h] = (h_hist[h] or 0) + 1
        end
    end
    local avg_h = findHistogramPeak(h_hist)
    return avg_h
end

--- Filter clustered lines to those matching body line height `modal_h`.
function LinesLayout.filterBodyLines(clustered_lines, modal_h)
    if type(clustered_lines) ~= "table" or #clustered_lines == 0 then
        return {}, modal_h
    end
    local mh = modal_h or LinesLayout.estimateModalHeight(clustered_lines)
    if not mh then
        return clustered_lines, nil
    end
    local tol = max(2, 0.15 * mh)
    local out = {}
    for i = 1, #clustered_lines do
        local b = clustered_lines[i]
        local h = b.y1 - b.y0
        if abs(h - mh) <= tol then
            out[#out + 1] = b
        end
    end
    return out, mh
end

--- Measure modal vertical line step and anchor baseline Y from clustered lines.
-- Uses body-height lines only and picks the anchor from the longest contiguous
-- run spaced at the modal step (within ±1 px).
-- Returns: step_y, anchor_y, run_length, modal_h
function LinesLayout.measureLineRhythm(clustered_lines, fallback_step, known_modal_h)
    if type(clustered_lines) ~= "table" or #clustered_lines < 2 then
        return nil, nil, 0, known_modal_h
    end

    local body_lines, modal_h = LinesLayout.filterBodyLines(clustered_lines, known_modal_h)
    if #body_lines < 2 then
        return nil, nil, 0, modal_h
    end

    local min_step = max(8, floor((fallback_step or 20) * 0.55))
    local max_step = max(min_step + 8, ceil((fallback_step or 20) * 1.65))
    local hist = {}
    local baselines = {}
    for i = 1, #body_lines do
        baselines[i] = estimateBaselineY(body_lines[i])
    end

    local total_gaps = 0
    for i = 2, #body_lines do
        local dy = floor(baselines[i] - baselines[i - 1] + 0.5)
        if dy >= min_step and dy <= max_step then
            hist[dy] = (hist[dy] or 0) + 1
            total_gaps = total_gaps + 1
        end
    end

    if total_gaps == 0 then
        return nil, nil, 0, modal_h
    end

    local step_y, best_dy = findHistogramPeak(hist)
    if not step_y or not best_dy then
        return nil, nil, 0, modal_h
    end

    -- Find the longest contiguous run of body lines matching best_dy ± 1 px
    local best_run_len = 0
    local best_run_anchor = nil
    local cur_run_len = 1
    local cur_run_anchor = baselines[1]
    for i = 2, #body_lines do
        local dy = floor(baselines[i] - baselines[i - 1] + 0.5)
        if abs(dy - best_dy) <= 1 then
            cur_run_len = cur_run_len + 1
        else
            if cur_run_len > best_run_len then
                best_run_len = cur_run_len
                best_run_anchor = cur_run_anchor
            end
            cur_run_len = 1
            cur_run_anchor = baselines[i]
        end
    end
    if cur_run_len > best_run_len then
        best_run_len = cur_run_len
        best_run_anchor = cur_run_anchor
    end

    if best_run_len < 2 then
        return nil, nil, 0, modal_h
    end
    return step_y, best_run_anchor, best_run_len, modal_h
end

--- Create a fresh book-wide rhythm accumulator.
function LinesLayout.newBookRhythm()
    return {
        step_y = nil,
        anchor_y = nil,
        anchor_doc_y = nil,
        modal_h = nil,
        samples = 0,
        frozen = false,
        step_hist = {},
        height_hist = {},
        page_seen = {},
    }
end

--- Feed a page's clustered columns into the book-wide rhythm histogram (B4).
-- Ignores pages with fewer than 3 body lines or irregular TOC-like spacing so
-- short/TOC pages cannot skew the book-wide line step. Freezes once
-- MIN_RHYTHM_SAMPLES (12) samples are collected.
function LinesLayout.updateBookRhythm(book, page_key, clustered_by_col, fallback_step, current_pos)
    book = book or LinesLayout.newBookRhythm()
    current_pos = current_pos or 0
    if book.frozen or type(clustered_by_col) ~= "table" then
        return book
    end
    if page_key and book.page_seen[page_key] then
        return book
    end

    local min_step = max(8, floor((fallback_step or 20) * 0.55))
    local max_step = max(min_step + 8, ceil((fallback_step or 20) * 1.65))
    local added_any = false

    for c = 1, #clustered_by_col do
        local col_lines = clustered_by_col[c]
        if type(col_lines) == "table" and #col_lines >= LinesLayout.MIN_BODY_LINES_FOR_CALIBRATION then
            local body_lines = LinesLayout.filterBodyLines(col_lines, book.modal_h)
            if #body_lines >= LinesLayout.MIN_BODY_LINES_FOR_CALIBRATION then
                local page_hist = {}
                local page_gaps = {}
                for i = 2, #body_lines do
                    local dy = floor(estimateBaselineY(body_lines[i]) - estimateBaselineY(body_lines[i - 1]) + 0.5)
                    if dy >= min_step and dy <= max_step then
                        page_hist[dy] = (page_hist[dy] or 0) + 1
                        page_gaps[#page_gaps + 1] = dy
                    end
                end
                local p_step, p_best_dy, p_peak_n = findHistogramPeak(page_hist)
                -- Require a consistent dominant spacing on the page (>=2 matching gaps
                -- and at least half of consecutive gaps agreeing) to reject irregular TOCs.
                if p_step and p_peak_n >= 2 and p_peak_n * 2 >= #page_gaps then
                    for i = 1, #page_gaps do
                        local dy = page_gaps[i]
                        if abs(dy - p_best_dy) <= 1 then
                            book.step_hist[dy] = (book.step_hist[dy] or 0) + 1
                            book.samples = book.samples + 1
                            added_any = true
                        end
                    end
                    for i = 1, #body_lines do
                        local h = floor((body_lines[i].y1 - body_lines[i].y0) + 0.5)
                        if h >= 4 then
                            book.height_hist[h] = (book.height_hist[h] or 0) + 1
                        end
                    end
                    if not book.anchor_doc_y then
                        local _, anch = LinesLayout.measureLineRhythm(body_lines, fallback_step, book.modal_h)
                        if anch then
                            book.anchor_y = anch
                            book.anchor_doc_y = anch + current_pos
                        end
                    end
                end
            end
        end
    end

    if page_key and added_any then
        book.page_seen[page_key] = true
    end

    if added_any then
        local mh = findHistogramPeak(book.height_hist)
        if mh then
            book.modal_h = mh
        end
        if book.samples >= LinesLayout.MIN_ACTIVE_SAMPLES then
            local sy = findHistogramPeak(book.step_hist)
            if sy then
                book.step_y = sy
            end
        end
        if book.samples >= LinesLayout.MIN_RHYTHM_SAMPLES then
            book.frozen = true
        end
    end

    return book
end

--- Measure text column edges (median x0, 90th-percentile x1) from body lines (F4).
-- Requires at least 5 body lines so indented first lines stay a minority.
-- Updates `measured_cols[c]` in place and returns `measured_cols`.
function LinesLayout.measureTextColumns(measured_cols, clustered_by_col, known_modal_h)
    measured_cols = measured_cols or {}
    if type(clustered_by_col) ~= "table" then
        return measured_cols
    end
    for c = 1, #clustered_by_col do
        local col_lines = clustered_by_col[c]
        if type(col_lines) == "table" and #col_lines >= 5 then
            local body = LinesLayout.filterBodyLines(col_lines, known_modal_h)
            if #body >= 5 then
                local xs0, xs1 = {}, {}
                for i = 1, #body do
                    xs0[#xs0 + 1] = body[i].x0
                    xs1[#xs1 + 1] = body[i].x1
                end
                sort(xs0)
                sort(xs1)
                local n = #xs0
                local med_x0 = xs0[floor((n + 1) / 2)]
                local p90_idx = max(1, min(n, ceil(n * 0.90)))
                local p90_x1 = xs1[p90_idx]
                if p90_x1 > med_x0 + 8 then
                    local prev = measured_cols[c]
                    if not prev or n >= prev.count then
                        measured_cols[c] = {
                            text_x0 = floor(med_x0 + 0.5),
                            text_x1 = floor(p90_x1 + 0.5),
                            count = n,
                        }
                    end
                end
            end
        end
    end
    return measured_cols
end

--- Apply measured column text edges onto computed column rects when available.
function LinesLayout.applyMeasuredColumns(cols, measured_cols)
    if not cols or not measured_cols then
        return cols
    end
    for c = 1, #cols do
        local m = measured_cols[c]
        if m and m.text_x0 and m.text_x1 then
            local col = cols[c]
            local lx0 = max(col.x0, min(col.x1 - 5, m.text_x0))
            local lx1 = min(col.x1 - 1, max(lx0 + 4, m.text_x1))
            col.text_x0 = lx0
            col.text_x1 = lx1
        end
    end
    return cols
end

--- Compute horizontal `[lx0, lx1]` span for ruled lines inside a column.
local function computeLineSpan(col, cfg, scale)
    local safe_x0 = col.x0
    local safe_x1 = col.x1 - 1

    if cfg.line_reach == "edge_to_edge" then
        return safe_x0, safe_x1
    elseif cfg.line_reach == "text_width" or cfg.line_reach == "line_length" then
        local lx0 = max(safe_x0, col.text_x0)
        local lx1 = min(safe_x1, col.text_x1)
        if lx1 <= lx0 + 8 then
            return safe_x0, safe_x1
        end
        return lx0, lx1
    else
        -- "screen_inset"
        local inset = max(0, floor(cfg.line_inset * (scale or 1.0) + 0.5))
        local lx0 = col.x0 + inset
        local lx1 = col.x1 - 1 - inset
        if lx1 <= lx0 + 8 then
            return safe_x0, safe_x1
        end
        return lx0, lx1
    end
end

--- Build the final list of ruled-line segments `{ x0, x1, y }` to draw.
function LinesLayout.computeRuledLines(params)
    local cfg = params.cfg
    local cols = params.cols or {}
    if #cols == 0 then
        return {}, params.cached_rhythm
    end

    local scale = params.scale or 1.0
    local v_offset = floor(cfg.line_v_offset * scale + 0.5)
    local v_inset = max(0, floor(cfg.line_v_inset * scale + 0.5))

    local font_px = params.font_size_px or (24 * scale)
    local ls_pct = params.line_spacing_pct or 100
    local fallback_step = max(12, font_px * (ls_pct / 100) * 1.18)

    local lines = {}
    local updated_rhythm = params.cached_rhythm
    local clustered_by_col = params.clustered_by_col

    if cfg.line_mode == "per_line" then
        local known_mh = updated_rhythm and updated_rhythm.modal_h or nil
        for c = 1, #cols do
            local col = cols[c]
            local lx0, lx1 = computeLineSpan(col, cfg, scale)
            local y_min = col.y0 + 1
            local y_max = col.y1 - 1
            local col_lines = clustered_by_col and clustered_by_col[c]
            if col_lines and #col_lines > 0 then
                if cfg.body_text_only then
                    col_lines = LinesLayout.filterBodyLines(col_lines, known_mh)
                end
                local pad = floor(2 * scale + 0.5)
                local use_line_len = (cfg.line_reach == "line_length")
                local last_y = nil
                for i = 1, #col_lines do
                    local b = col_lines[i]
                    local ly = floor(estimateBaselineY(b) + v_offset + 0.5)
                    if ly >= y_min and ly <= y_max and (not last_y or ly - last_y >= 4) then
                        local seg_x0, seg_x1 = lx0, lx1
                        if use_line_len then
                            seg_x0 = max(col.x0, floor(b.x0 - pad + 0.5))
                            seg_x1 = min(col.x1 - 1, floor(b.x1 + pad + 0.5))
                        end
                        if seg_x1 >= seg_x0 then
                            lines[#lines + 1] = { x0 = seg_x0, x1 = seg_x1, y = ly }
                            last_y = ly
                        end
                    end
                end
            end
        end
        return lines, updated_rhythm
    end

    if cfg.line_mode == "hybrid" then
        local known_mh = updated_rhythm and updated_rhythm.modal_h or nil
        local step_y = (updated_rhythm and updated_rhythm.step_y) or fallback_step
        if step_y < 10 then step_y = 10 end
        local anchor_y = params.anchor_y
        if anchor_y == nil then
            anchor_y = updated_rhythm and updated_rhythm.anchor_y or nil
        end
        local max_gap = cfg.hybrid_max_gap_lines or 3
        local has_images = (params.img_coverage or 0) > 0
        local pad = floor(2 * scale + 0.5)
        local use_line_len = (cfg.line_reach == "line_length")

        for c = 1, #cols do
            local col = cols[c]
            local lx0, lx1 = computeLineSpan(col, cfg, scale)
            local y_min = col.y0 + v_inset
            local y_max = col.y1 - 1 - v_inset
            local col_lines = clustered_by_col and clustered_by_col[c]
            if col_lines and #col_lines > 0 and cfg.body_text_only then
                col_lines = LinesLayout.filterBodyLines(col_lines, known_mh)
            end

            if not col_lines or #col_lines == 0 then
                -- Empty page: fall back to uniform grid using book step & anchor
                if y_max > y_min then
                    local base_y = anchor_y and (anchor_y + v_offset)
                        or (max(y_min, col.text_y0 + step_y * 0.82) + v_offset)
                    local k_start = ceil((y_min - base_y) / step_y)
                    local y = base_y + k_start * step_y
                    while y <= y_max + 0.001 do
                        local iy = floor(y + 0.5)
                        if iy >= y_min and iy <= y_max then
                            lines[#lines + 1] = { x0 = lx0, x1 = lx1, y = iy }
                        end
                        y = y + step_y
                    end
                end
            else
                -- Build column rules: leading extension + text lines + gap fills + trailing extension
                local col_out = {}
                local bases = {}
                local text_y_min = col.y0 + 1
                local text_y_max = col.y1 - 1
                for i = 1, #col_lines do
                    local b = col_lines[i]
                    local by = estimateBaselineY(b) + v_offset
                    bases[i] = by
                    local iy = floor(by + 0.5)
                    if iy >= text_y_min and iy <= text_y_max then
                        local sx0, sx1 = lx0, lx1
                        if use_line_len then
                            sx0 = max(col.x0, floor(b.x0 - pad + 0.5))
                            sx1 = min(col.x1 - 1, floor(b.x1 + pad + 0.5))
                        end
                        if sx1 >= sx0 then
                            col_out[#col_out + 1] = { x0 = sx0, x1 = sx1, y = iy }
                        end
                    end
                end

                -- Internal gaps between consecutive text baselines
                for i = 1, #bases - 1 do
                    local delta = bases[i + 1] - bases[i]
                    local n = floor(delta / step_y + 0.5) - 1
                    if n >= 1 and (max_gap == 0 or n <= max_gap) then
                        local gap_step = delta / (n + 1)
                        for k = 1, n do
                            local iy = floor(bases[i] + k * gap_step + 0.5)
                            if iy >= text_y_min and iy <= text_y_max then
                                col_out[#col_out + 1] = { x0 = lx0, x1 = lx1, y = iy }
                            end
                        end
                    end
                end

                -- Leading extension above first line
                local added_top = 0
                local y_up = bases[1] - step_y
                while y_up >= y_min - 0.001 do
                    if has_images and max_gap > 0 and added_top >= max_gap then
                        break
                    end
                    local iy = floor(y_up + 0.5)
                    if iy >= y_min and iy <= y_max then
                        col_out[#col_out + 1] = { x0 = lx0, x1 = lx1, y = iy }
                        added_top = added_top + 1
                    end
                    y_up = y_up - step_y
                end

                -- Trailing extension below last line
                local added_bot = 0
                local y_dn = bases[#bases] + step_y
                while y_dn <= y_max + 0.001 do
                    if has_images and max_gap > 0 and added_bot >= max_gap then
                        break
                    end
                    local iy = floor(y_dn + 0.5)
                    if iy >= y_min and iy <= y_max then
                        col_out[#col_out + 1] = { x0 = lx0, x1 = lx1, y = iy }
                        added_bot = added_bot + 1
                    end
                    y_dn = y_dn + step_y
                end

                sort(col_out, function(a, b) return a.y < b.y end)
                local last_y = nil
                for i = 1, #col_out do
                    local seg = col_out[i]
                    if not last_y or seg.y - last_y >= 4 then
                        lines[#lines + 1] = seg
                        last_y = seg.y
                    end
                end
            end
        end
        return lines, updated_rhythm
    end

    -- "uniform" grid mode: use book-wide rhythm step (frozen after 12 samples),
    -- falling back to single-page measurement or font-size estimate.
    -- Measure each column at most once and reuse the result.
    local step_y = updated_rhythm and updated_rhythm.step_y or nil
    local modal_h = updated_rhythm and updated_rhythm.modal_h or nil
    local anchor_y = params.anchor_y
    if anchor_y == nil then
        anchor_y = updated_rhythm and updated_rhythm.anchor_y or nil
    end

    local use_per_page_anchor = (cfg.uniform_anchor ~= "fixed")
    local col_anchors = {}

    if clustered_by_col then
        local need_fallback_step = (not step_y) and not (updated_rhythm and updated_rhythm.step_hist)
        for c = 1, #cols do
            if clustered_by_col[c] and (need_fallback_step or use_per_page_anchor) then
                local m_step, m_anchor, _, m_h = LinesLayout.measureLineRhythm(
                    clustered_by_col[c], step_y or fallback_step, modal_h
                )
                if m_anchor then
                    col_anchors[c] = m_anchor
                end
                if need_fallback_step and m_step and m_anchor then
                    step_y = m_step
                    modal_h = modal_h or m_h
                    if anchor_y == nil then
                        anchor_y = m_anchor
                    end
                    updated_rhythm = { step_y = step_y, anchor_y = anchor_y, modal_h = modal_h }
                    need_fallback_step = false
                end
            end
        end
    end

    step_y = step_y or fallback_step
    if step_y < 10 then
        step_y = 10
    end

    for c = 1, #cols do
        local col = cols[c]
        local lx0, lx1 = computeLineSpan(col, cfg, scale)
        local y_min = col.y0 + v_inset
        local y_max = col.y1 - 1 - v_inset

        if y_max > y_min then
            local col_anchor = (use_per_page_anchor and col_anchors[c]) or anchor_y

            local base_y
            if col_anchor then
                base_y = col_anchor + v_offset
            else
                base_y = max(y_min, col.text_y0 + step_y * 0.82) + v_offset
            end

            local k_start = ceil((y_min - base_y) / step_y)
            local y = base_y + k_start * step_y
            while y <= y_max + 0.001 do
                local iy = floor(y + 0.5)
                if iy >= y_min and iy <= y_max then
                    lines[#lines + 1] = { x0 = lx0, x1 = lx1, y = iy }
                end
                y = y + step_y
            end
        end
    end

    return lines, updated_rhythm
end

--- Compute vertical margin rule items (F6) for each column.
-- Each vertical rule spans from the first to last horizontal rule in its column,
-- or from `col.y0 + v_inset` to `col.y1 - 1 - v_inset` if the column has no rules.
function LinesLayout.computeMarginRules(cols, horiz_lines, cfg, scale)
    if not cfg or cfg.margin_rule == "off" or not cols or #cols == 0 then
        return {}
    end
    scale = scale or 1.0
    local gap = max(0, floor((cfg.margin_rule_gap or 8) * scale + 0.5))
    local v_inset = max(0, floor((cfg.line_v_inset or 18) * scale + 0.5))
    local thick = (cfg.line_thickness == 2) and 2 or 1

    -- Track min/max horizontal rule Y per column
    local col_min_y, col_max_y = {}, {}
    if horiz_lines then
        for i = 1, #horiz_lines do
            local seg = horiz_lines[i]
            local cx = (seg.x0 + seg.x1) * 0.5
            for c = 1, #cols do
                local col = cols[c]
                if cx >= col.x0 and cx < col.x1 then
                    if not col_min_y[c] or seg.y < col_min_y[c] then col_min_y[c] = seg.y end
                    if not col_max_y[c] or seg.y > col_max_y[c] then col_max_y[c] = seg.y end
                    break
                end
            end
        end
    end

    local items = {}
    local draw_left = (cfg.margin_rule == "left" or cfg.margin_rule == "both")
    local draw_right = (cfg.margin_rule == "right" or cfg.margin_rule == "both")

    for c = 1, #cols do
        local col = cols[c]
        local y0 = col_min_y[c] or (col.y0 + v_inset)
        local y1 = col_max_y[c] or (col.y1 - 1 - v_inset)
        if y1 >= y0 then
            if draw_left then
                local x = max(col.x0, min(col.x1 - thick, col.text_x0 - gap))
                items[#items + 1] = { kind = "v", x = x, y0 = y0, y1 = y1, role = "margin", col = c }
            end
            if draw_right then
                local x = max(col.x0, min(col.x1 - thick, col.text_x1 + gap))
                items[#items + 1] = { kind = "v", x = x, y0 = y0, y1 = y1, role = "margin", col = c }
            end
        end
    end
    return items
end

--- Compute alternating shaded band items (F8) between sorted rule Ys per column.
function LinesLayout.computeAlternateBands(cols, horiz_lines, step_y, cfg, scale)
    if not cfg or not cfg.alternate_bands or not cols or #cols == 0 or not horiz_lines or #horiz_lines == 0 then
        return {}
    end
    local thick = (cfg.line_thickness == 2) and 2 or 1
    local est_step = max(10, floor((step_y or 24) + 0.5))

    local by_col = {}
    for c = 1, #cols do by_col[c] = {} end
    for i = 1, #horiz_lines do
        local seg = horiz_lines[i]
        local cx = (seg.x0 + seg.x1) * 0.5
        for c = 1, #cols do
            local col = cols[c]
            if cx >= col.x0 and cx < col.x1 then
                local list = by_col[c]
                list[#list + 1] = seg
                break
            end
        end
    end

    local items = {}
    for c = 1, #cols do
        local col = cols[c]
        local list = by_col[c]
        if #list > 0 then
            sort(list, function(a, b) return a.y < b.y end)
            local col_x0, col_x1 = computeLineSpan(col, cfg, scale)
            for i = 1, #list, 2 do
                local cur = list[i]
                local by0
                if i == 1 then
                    by0 = max(col.y0, cur.y - est_step)
                else
                    by0 = list[i - 1].y + thick
                end
                local by1 = cur.y - 1
                if by1 >= by0 then
                    items[#items + 1] = {
                        kind = "band",
                        x0 = col_x0,
                        y0 = by0,
                        x1 = col_x1,
                        y1 = by1,
                        role = "band",
                        col = c,
                    }
                end
            end
        end
    end
    return items
end

--- Apply grid pattern (F7: "rules" | "graph" | "dot_grid") to horizontal rules.
-- Disabled in "per_line" mode (returns horiz_lines untouched).
function LinesLayout.applyGridPattern(cols, horiz_lines, step_y, cfg, scale)
    if not cfg or not horiz_lines or #horiz_lines == 0 then
        return horiz_lines or {}
    end
    local pat = cfg.grid_pattern or "rules"
    if pat == "rules" or cfg.line_mode == "per_line" then
        return horiz_lines
    end
    scale = scale or 1.0
    local step = max(10, step_y or 24)
    local thick = (cfg.line_thickness == 2) and 2 or 1
    local dot_size = max(2, floor(thick * 1.5 * max(1.0, scale) + 0.5))

    local by_col = {}
    for c = 1, #cols do by_col[c] = {} end
    for i = 1, #horiz_lines do
        local seg = horiz_lines[i]
        local cx = (seg.x0 + seg.x1) * 0.5
        for c = 1, #cols do
            local col = cols[c]
            if cx >= col.x0 and cx < col.x1 then
                local list = by_col[c]
                list[#list + 1] = seg
                break
            end
        end
    end

    local items = {}
    if pat == "graph" then
        for i = 1, #horiz_lines do
            items[#items + 1] = horiz_lines[i]
        end
        for c = 1, #cols do
            local col = cols[c]
            local list = by_col[c]
            if #list > 0 then
                local lx0, lx1 = computeLineSpan(col, cfg, scale)
                local min_y, max_y = list[1].y, list[1].y
                for i = 2, #list do
                    if list[i].y < min_y then min_y = list[i].y end
                    if list[i].y > max_y then max_y = list[i].y end
                end
                local k_start = ceil((lx0 - col.text_x0) / step)
                local x = col.text_x0 + k_start * step
                while x <= lx1 + 0.001 do
                    local ix = floor(x + 0.5)
                    if ix >= lx0 and ix <= lx1 then
                        items[#items + 1] = {
                            kind = "v",
                            x = ix,
                            y0 = min_y,
                            y1 = max_y,
                            role = "rule",
                            style = cfg.line_style,
                            col = c,
                        }
                    end
                    x = x + step
                end
            end
        end
        return items
    end

    -- "dot_grid": dots at every intersection of rule Ys and vertical grid Xs
    for c = 1, #cols do
        local col = cols[c]
        local list = by_col[c]
        if #list > 0 then
            local lx0, lx1 = computeLineSpan(col, cfg, scale)
            local xs = {}
            local k_start = ceil((lx0 - col.text_x0) / step)
            local x = col.text_x0 + k_start * step
            while x <= lx1 + 0.001 do
                local ix = floor(x + 0.5)
                if ix >= lx0 and ix <= lx1 then
                    xs[#xs + 1] = ix
                end
                x = x + step
            end
            for i = 1, #list do
                local iy = list[i].y
                for j = 1, #xs do
                    items[#items + 1] = {
                        kind = "dot",
                        x = xs[j],
                        y = iy,
                        size = dot_size,
                        role = "rule",
                        col = c,
                    }
                end
            end
        end
    end
    return items
end

--- Subtract a list of 1D intervals `cuts = {{a, b}, ...}` from `[s0, s1]`.
local function subtract1D(s0, s1, cuts)
    if #cuts == 0 then
        return { { s0, s1 } }
    end
    sort(cuts, function(a, b) return a[1] < b[1] end)
    local out = {}
    local cur = s0
    for i = 1, #cuts do
        local c0, c1 = cuts[i][1], cuts[i][2]
        if c1 >= cur and c0 <= s1 then
            if c0 > cur then
                out[#out + 1] = { cur, c0 - 1 }
            end
            if c1 + 1 > cur then
                cur = c1 + 1
            end
            if cur > s1 then
                break
            end
        end
    end
    if cur <= s1 then
        out[#out + 1] = { cur, s1 }
    end
    return out
end

--- Cut out highlight rectangles from draw items (F15).
-- Splits intersecting horizontal rules and vertical spans around each highlight
-- rectangle, skips intersecting dots, and splits shaded bands horizontally.
function LinesLayout.subtractHighlightRects(items, rects, rule_h)
    if not items or #items == 0 or not rects or #rects == 0 then
        return items or {}
    end
    local rh = max(1, floor(rule_h or 1))
    local norm = {}
    for i = 1, #rects do
        local r = rects[i]
        local rx0 = r.x or r.x0
        local ry0 = r.y or r.y0
        local rw = r.w or (r.x1 and rx0 and (r.x1 - rx0 + 1)) or 0
        local rh_r = r.h or (r.y1 and ry0 and (r.y1 - ry0 + 1)) or 0
        if rx0 and ry0 and rw > 0 and rh_r > 0 then
            norm[#norm + 1] = {
                x0 = floor(rx0),
                y0 = floor(ry0),
                x1 = floor(rx0 + rw - 1),
                y1 = floor(ry0 + rh_r - 1),
            }
        end
    end
    if #norm == 0 then
        return items
    end

    local out = {}
    for i = 1, #items do
        local it = items[i]
        local kind = it.kind or "h"
        if kind == "h" then
            local iy0 = it.y
            local iy1 = it.y + rh - 1
            local cuts = {}
            for j = 1, #norm do
                local r = norm[j]
                if iy1 >= r.y0 and iy0 <= r.y1 and it.x1 >= r.x0 and it.x0 <= r.x1 then
                    cuts[#cuts + 1] = { r.x0, r.x1 }
                end
            end
            if #cuts == 0 then
                out[#out + 1] = it
            else
                local segs = subtract1D(it.x0, it.x1, cuts)
                for s = 1, #segs do
                    out[#out + 1] = {
                        kind = "h",
                        x0 = segs[s][1],
                        x1 = segs[s][2],
                        y = it.y,
                        role = it.role,
                        style = it.style,
                        thickness = it.thickness,
                        col = it.col,
                    }
                end
            end
        elseif kind == "v" then
            local cuts = {}
            for j = 1, #norm do
                local r = norm[j]
                if it.x >= r.x0 and it.x <= r.x1 and it.y1 >= r.y0 and it.y0 <= r.y1 then
                    cuts[#cuts + 1] = { r.y0, r.y1 }
                end
            end
            if #cuts == 0 then
                out[#out + 1] = it
            else
                local segs = subtract1D(it.y0, it.y1, cuts)
                for s = 1, #segs do
                    out[#out + 1] = {
                        kind = "v",
                        x = it.x,
                        y0 = segs[s][1],
                        y1 = segs[s][2],
                        role = it.role,
                        style = it.style,
                        thickness = it.thickness,
                        col = it.col,
                    }
                end
            end
        elseif kind == "band" then
            if it.role == "ruler" then
                out[#out + 1] = it
            else
                local cuts = {}
                for j = 1, #norm do
                    local r = norm[j]
                    if it.y1 >= r.y0 and it.y0 <= r.y1 and it.x1 >= r.x0 and it.x0 <= r.x1 then
                        cuts[#cuts + 1] = { r.x0, r.x1 }
                    end
                end
                if #cuts == 0 then
                    out[#out + 1] = it
                else
                    local segs = subtract1D(it.x0, it.x1, cuts)
                    for s = 1, #segs do
                        out[#out + 1] = {
                            kind = "band",
                            x0 = segs[s][1],
                            y0 = it.y0,
                            x1 = segs[s][2],
                            y1 = it.y1,
                            role = it.role,
                            col = it.col,
                        }
                    end
                end
            end
        elseif kind == "dot" then
            local half = floor(max(1, it.size or 2) / 2)
            local hit = false
            for j = 1, #norm do
                local r = norm[j]
                if it.x + half >= r.x0 and it.x - half <= r.x1
                    and it.y + half >= r.y0 and it.y - half <= r.y1
                then
                    hit = true
                    break
                end
            end
            if not hit then
                out[#out + 1] = it
            end
        else
            out[#out + 1] = it
        end
    end
    return out
end

--- Compute reading ruler highlight band item for line `ruler_index` (1-based; -1 = last line) (F9).
-- Returns: band_item (or nil), clamped_index, total_lines
function LinesLayout.computeRulerBand(cols, clustered_by_col, ruler_index, cfg, scale, known_modal_h)
    if not cfg or not cfg.ruler_enabled or not cols or #cols == 0 or not clustered_by_col then
        return nil, 1, 0
    end
    scale = scale or 1.0
    local v_offset = floor((cfg.line_v_offset or 0) * scale + 0.5)

    local ordered = {}
    for c = 1, #cols do
        local col_lines = clustered_by_col[c]
        if col_lines and #col_lines > 0 then
            if cfg.body_text_only then
                col_lines = LinesLayout.filterBodyLines(col_lines, known_modal_h)
            end
            for i = 1, #col_lines do
                ordered[#ordered + 1] = { box = col_lines[i], col = c }
            end
        end
    end

    local total = #ordered
    if total == 0 then
        return nil, 1, 0
    end

    local idx = ruler_index or 1
    if idx == -1 or idx > total then
        idx = total
    elseif idx < 1 then
        idx = 1
    end

    local entry = ordered[idx]
    local col = cols[entry.col]
    local lx0, lx1 = computeLineSpan(col, cfg, scale)
    local by0 = max(col.y0, floor(entry.box.y0))
    local by1 = min(col.y1 - 1, max(by0, floor(estimateBaselineY(entry.box) + v_offset + 0.5)))

    return {
        kind = "band",
        x0 = lx0,
        y0 = by0,
        x1 = lx1,
        y1 = by1,
        role = "ruler",
        col = entry.col,
    }, idx, total
end

--- Detect whether a page column looks like a Table of Contents (F16).
-- Counts distinct screen y-rows covered by internal links (`link.section`)
-- within `col` and returns true when they cover at least `threshold` (default
-- 60%) of the column's body lines.
function LinesLayout.isTocLikeColumn(links, col, clustered_lines, modal_h, threshold)
    threshold = threshold or 0.6
    if type(links) ~= "table" or #links == 0
        or type(clustered_lines) ~= "table" or #clustered_lines < 2
    then
        return false
    end

    local body_lines, page_mh = LinesLayout.filterBodyLines(clustered_lines, modal_h)
    if #body_lines < 2 then
        body_lines, page_mh = LinesLayout.filterBodyLines(clustered_lines, nil)
    end
    if #body_lines < 2 then
        body_lines = clustered_lines
    end
    local total_lines = #body_lines
    if total_lines < 2 then
        return false
    end

    local row_tol = max(4, floor((page_mh or modal_h or 16) * 0.45))
    local ys = {}

    local function pushSpan(x0, x1, y0, y1)
        if type(y0) ~= "number" then
            return
        end
        y1 = (type(y1) == "number") and y1 or y0
        local cy = (y0 + y1) * 0.5
        if col then
            if cy < col.y0 - 4 or cy > col.y1 + 4 then
                return
            end
            if type(x0) == "number" and type(x1) == "number" then
                local cx = (x0 + x1) * 0.5
                if cx < col.x0 or cx > col.x1 then
                    return
                end
            end
        end
        ys[#ys + 1] = cy
    end

    for i = 1, #links do
        local link = links[i]
        if type(link) == "table" and type(link.section) == "string" and link.section ~= "" then
            if type(link.segments) == "table" and #link.segments > 0 then
                for j = 1, #link.segments do
                    local seg = link.segments[j]
                    if type(seg) == "table" then
                        pushSpan(seg.x0, seg.x1, seg.y0, seg.y1)
                    end
                end
            else
                pushSpan(link.start_x, link.end_x, link.start_y, link.end_y)
            end
        end
    end

    if #ys == 0 then
        return false
    end

    sort(ys)
    local distinct_rows = 1
    local prev_y = ys[1]
    for i = 2, #ys do
        if ys[i] - prev_y > row_tol then
            distinct_rows = distinct_rows + 1
            prev_y = ys[i]
        end
    end

    return distinct_rows >= 2 and (distinct_rows / total_lines) >= threshold
end

return LinesLayout
