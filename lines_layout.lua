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

--- Measure modal vertical line step and anchor baseline Y from clustered lines.
function LinesLayout.measureLineRhythm(clustered_lines, fallback_step)
    if type(clustered_lines) ~= "table" or #clustered_lines < 2 then
        return nil, nil
    end

    local min_step = max(8, floor((fallback_step or 20) * 0.55))
    local max_step = max(min_step + 8, ceil((fallback_step or 20) * 1.65))
    local hist = {}
    local samples = {}

    for i = 2, #clustered_lines do
        local prev = clustered_lines[i - 1]
        local cur = clustered_lines[i]
        local prev_b = estimateBaselineY(prev)
        local cur_b = estimateBaselineY(cur)
        local dy = floor(cur_b - prev_b + 0.5)
        if dy >= min_step and dy <= max_step then
            hist[dy] = (hist[dy] or 0) + 1
            samples[#samples + 1] = { dy = dy, y1 = cur_b, prev_y1 = prev_b }
        end
    end

    if #samples == 0 then
        return nil, nil
    end

    local best_dy, best_score = nil, -1
    for dy, count in pairs(hist) do
        local score = count + (hist[dy - 1] or 0) + (hist[dy + 1] or 0)
        if score > best_score or (score == best_score and dy < (best_dy or 1e9)) then
            best_score = score
            best_dy = dy
        end
    end

    if not best_dy then
        return nil, nil
    end

    local sum_dy, n_dy = 0, 0
    local anchor_y = nil
    for i = 1, #samples do
        local s = samples[i]
        if abs(s.dy - best_dy) <= 1 then
            sum_dy = sum_dy + s.dy
            n_dy = n_dy + 1
            if not anchor_y then
                anchor_y = s.prev_y1
            end
        end
    end

    if n_dy == 0 then
        return nil, nil
    end
    return sum_dy / n_dy, anchor_y
end

--- Compute horizontal `[lx0, lx1]` span for ruled lines inside a column.
local function computeLineSpan(col, cfg, scale)
    local safe_x0 = col.x0
    local safe_x1 = col.x1 - 1

    if cfg.line_reach == "edge_to_edge" then
        return safe_x0, safe_x1
    elseif cfg.line_reach == "text_width" then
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
        for c = 1, #cols do
            local col = cols[c]
            local lx0, lx1 = computeLineSpan(col, cfg, scale)
            local y_min = col.y0 + 1
            local y_max = col.y1 - 1
            local col_lines = clustered_by_col and clustered_by_col[c]
            if col_lines and #col_lines > 0 then
                local last_y = nil
                for i = 1, #col_lines do
                    local ly = floor(estimateBaselineY(col_lines[i]) + v_offset + 0.5)
                    if ly >= y_min and ly <= y_max and (not last_y or ly - last_y >= 4) then
                        lines[#lines + 1] = { x0 = lx0, x1 = lx1, y = ly }
                        last_y = ly
                    end
                end
            end
        end
        return lines, updated_rhythm
    end

    -- "uniform" grid mode: calibrate to actual body line rhythm when available,
    -- then tile evenly from top to bottom inside each column.
    local step_y = updated_rhythm and updated_rhythm.step_y or nil
    local anchor_y = updated_rhythm and updated_rhythm.anchor_y or nil

    if clustered_by_col then
        for c = 1, #cols do
            local m_step, m_anchor = LinesLayout.measureLineRhythm(clustered_by_col[c], fallback_step)
            if m_step and m_anchor then
                step_y = m_step
                anchor_y = m_anchor
                updated_rhythm = { step_y = step_y, anchor_y = anchor_y }
                break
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
            local col_anchor = anchor_y
            if clustered_by_col and clustered_by_col[c] then
                local _, c_anchor = LinesLayout.measureLineRhythm(clustered_by_col[c], fallback_step)
                if c_anchor then
                    col_anchor = c_anchor
                end
            end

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

return LinesLayout
