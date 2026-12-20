# Changelog

## [0.2.0] - 2026-12-21

- Add GitHub Actions test workflow (`luajit` syntax check, `luacheck`, unit tests), `.luacheckrc`, release version/changelog validation, and cross-platform preview font lookup.
- Centralize option updates through `BetweenTheLines:setOption` with explicit `PRESET_KEYS` and `LAYOUT_KEYS`.
- Move page drawing into a `ReaderView` view module with a thin `paintTo` wrapper for Kaleido dithering, switch text-box extraction to the public `doc:getTextFromPositions` API, drop stale `view.img_coverage` fallback, and add `ui/time` debug timing logs.
- Key line cache on column layout (`_computeLayoutKey`) and unify layout resets in `_resetForLayout` (fixes two-page split/continuous cache collisions).
- Collect book-wide line spacing in a histogram across body-height lines, ignoring short/irregular pages and freezing after 12 samples (B4).
- Add per-page uniform grid phase anchoring (`uniform_anchor = "per_page" | "fixed"`) using the longest contiguous run of body lines (B2).
- Store uniform grid anchor in document coordinates (`anchor_doc_y`) so ruled lines track scrolling in continuous scroll mode (B1).
- Scope Dispatcher actions to `rolling`, remove redundant event handlers, make the page line cache real LRU, and avoid duplicate per-column rhythm scans.
- Add full per-book setting overrides (`betweenthelines_config`) with automatic legacy `betweenthelines_enabled` migration, scope selector, override markers, clear-overrides confirmation, and scope-aware toggle/PDF notifications.
- Refactor `lines_renderer.lua` into multiply-blended drawing primitives (`blendHSpan`, `blendVSpan`, `blendRect`, `blendDot`, `drawItems`, `clipItems`) verified against a 192-case golden render matrix.
- Add `body_text_only` option to skip headings, drop caps, and footnotes in follow-text and hybrid modes (F2).
- Measure actual text column edges (median left, 90th-percentile right) per column for `text_width` reach and margin rules (F4).
- Add `line_length` horizontal reach to match each rendered line's own width in follow-text and hybrid modes (F3).
- Add `hybrid` line mode (follow actual text lines while filling blank gaps and trailing page space), `hybrid_max_gap_lines`, and the `Notebook page` preset (F1).
- Add `double` ruled line style with footer strip clipping for the second row (F5).
- Add separate Night Mode line darkness controls (`night_darkness_custom`, `night_line_darkness`) (F11).
- Add custom hex line color (`line_tint = "custom"`, `custom_tint_hex`) with hue-preserving day/night scaling (F12).
- Add vertical margin rules (`off`, `left`, `right`, `both`) with configurable gap, darkness, and optional notebook-red tint on color screens (F6).
- Add alternating shaded bands (`alternate_bands`, `band_darkness`) with fast LUT-based rect blending (F8).
- Add graph paper and dot grid patterns (`grid_pattern = "rules" | "graph" | "dot_grid"`) plus `Graph paper` and `Dot journal` presets (F7).
- Add `hide_on_chapter_start` option to suppress rules on chapter-opening pages, including per-column suppression in two-page mode (F14).
- Add opt-in `hide_on_toc_pages` option using internal-link row density (`getPageLinks(true)`) with per-column two-page support (F16).
- Add `hide_under_highlights` option to cut horizontal rules, shaded bands, and dots around saved and temporary highlights (F15).
- Add user presets with save, rename, delete, import/export, and clash deduplication (F10).
- Add Dispatcher actions for setting presets, adjusting darkness, cycling book override, toggling footer mode, and cycling grid pattern (F13).
- Add reading ruler (`ruler_enabled`, `ruler_darkness`, `ruler_auto_turn`) with partial-rect dirty repaints and toggle/next/prev Dispatcher actions (F9).
- Reorganize test suite into `tests/harness.lua`, modular test files, and `tests/run.lua` with BB4/RGB16 coverage and 4 benchmarks; update README and simulated preview renders.

## [0.1.0] - 2026-12-20

- Initial release of Between the Lines (`betweenthelines.koplugin`).
- Uniform grid mode (calibrated automatically to the book's actual body line rhythm) and per-line tracking mode.
- Solid, dotted and dashed ruled lines with 1 or 2 px thickness, 5-85% darkness and baseline vertical offset (`-16` to `+16` px).
- Configurable horizontal reach (screen edge inset, text column width or edge to edge) and top/bottom grid margins.
- Status bar handling (stop above or continue behind), two-page spread column splitting and cover/image-heavy page auto-hide.
- Night Mode auto-adaptation (hardware and software inversion parity) or auto-disable, plus neutral, notebook blue and warm sepia line tints on color screens.
- Five presets, per-book overrides and KOReader Dispatcher actions for gestures and profiles.
