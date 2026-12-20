-- Unit tests for lines_config.lua (defaults, clamping, presets, F10, F11, F12)
return function(H)
    local check, checkEq, checkNear = H.check, H.checkEq, H.checkNear
    local LinesConfig = require("lines_config")

    local cfg = LinesConfig.normalize(nil)
    checkEq(cfg.enabled, true, "default enabled")
    checkEq(cfg.line_mode, "uniform", "default line_mode")
    checkEq(cfg.line_style, "solid", "default line_style")
    checkEq(cfg.grid_pattern, "rules", "default grid_pattern")
    checkEq(cfg.line_reach, "screen_inset", "default line_reach")
    checkEq(cfg.uniform_anchor, "per_page", "default uniform_anchor")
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
    check(n_custom < n_default, "F11: higher night_line_darkness produces brighter night-mode screen rule")

    -- F12: custom hex validation, day/night hue preservation & brightness within ±15% of neutral
    local bad_hex = LinesConfig.normalize({ custom_tint_hex = "not-a-hex" })
    checkEq(bad_hex.custom_tint_hex, "#4A6FA5", "F12: invalid hex falls back to default")
    local lower_hex = LinesConfig.normalize({ custom_tint_hex = " #3b82f6 " })
    checkEq(lower_hex.custom_tint_hex, "#3B82F6", "F12: valid lowercase hex normalized to uppercase")
    local cust_cfg = LinesConfig.normalize({ line_tint = "custom", custom_tint_hex = "#4A6FA5", line_darkness = 30 })
    local neut_cfg = LinesConfig.normalize({ line_tint = "neutral", line_darkness = 30 })
    local cd = LinesConfig.resolveLineColor(cust_cfg, false, true)
    local nd = LinesConfig.resolveLineColor(neut_cfg, false, true)
    check(cd.b > cd.g and cd.g > cd.r, "F12: day custom hex preserves blue hue order")
    check(math.abs(cd.g8 - nd.g8) <= nd.g8 * 0.15 + 1, "F12: day custom brightness within ±15% of neutral")
    local cn = LinesConfig.resolveLineColor(cust_cfg, true, true)
    local nn = LinesConfig.resolveLineColor(neut_cfg, true, true)
    local scr_cn_r, scr_cn_g, scr_cn_b = 255 - cn.r, 255 - cn.g, 255 - cn.b
    local scr_cn_l, scr_nn_l = 255 - cn.g8, 255 - nn.g8
    check(scr_cn_b > scr_cn_g and scr_cn_g > scr_cn_r, "F12: night custom hex preserves blue hue on screen")
    check(math.abs(scr_cn_l - scr_nn_l) <= scr_nn_l * 0.15 + 1, "F12: night custom brightness within ±15% of neutral")
    checkEq(LinesConfig.resolveLineColor(neut_cfg, false, true).g8, nd.g8, "F12: neutral tint unchanged")

    -- F10: stale preset name falls back to custom; user preset name accepted when in extra list
    local stale = LinesConfig.normalize({ preset = "Deleted Preset" }, {})
    checkEq(stale.preset, "custom", "F10: stale preset name falls back to custom")
    local kept = LinesConfig.normalize({ preset = "My Study" }, { ["My Study"] = true })
    checkEq(kept.preset, "My Study", "F10: valid user preset name preserved")

    -- F16: hide_on_toc_pages defaults false and is a behavior key (not in PRESET_KEY_SET)
    checkEq(LinesConfig.DEFAULTS.hide_on_toc_pages, false, "F16: hide_on_toc_pages default is false")
    checkEq(LinesConfig.normalize({ hide_on_toc_pages = true }).hide_on_toc_pages, true, "F16: hide_on_toc_pages true preserved")
    checkEq(LinesConfig.PRESET_KEY_SET.hide_on_toc_pages, nil, "F16: hide_on_toc_pages excluded from PRESET_KEY_SET")
end
