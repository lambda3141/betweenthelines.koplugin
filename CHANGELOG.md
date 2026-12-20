# Changelog

## [0.2.0] - 2026-12-21

### What's new

- Hybrid line mode (and `Notebook page` preset): follows actual text lines while filling small paragraph gaps (configurable cap) and trailing blank space on chapter-ending pages.
- Graph paper and dot grid patterns (with `Graph paper` and `Dot journal` presets), double ruled lines, and vertical margin rules (left, right, or both, with optional notebook-red tint on color screens).
- Alternating shaded bands across ruled lines with configurable band darkness.
- Reading ruler: highlights the active reading line with configurable darkness, partial-rect repaints, gesture/Dispatcher controls (toggle, next line, previous line), and optional auto-page-turn at the first or last line.
- Underline-style horizontal reach (matches each line's own width in follow-text and hybrid modes), automatic measured text-column edges, and a `Body text only` toggle to skip headings, drop caps, and footnotes.
- Full per-book settings: switch between `All books` and `This book only` at the top of the menu, see per-book override markers (`•`), clear overrides in one step, and automatically migrate v0.1.0 per-book enable settings.
- User presets: save, rename, delete, export, and import custom presets.
- Separate Night Mode line darkness controls and custom `#RRGGBB` hex line colors on color screens.
- Smart hiding: hide on chapter-opening pages (per-column in two-page spreads), cut rules/bands/dots around saved and temporary highlights, and opt-in hiding on table-of-contents pages.
- More Dispatcher actions (scoped to reflowable books): set preset, darker/lighter lines, cycle book override, toggle status bar mode, cycle grid pattern, and reading ruler actions.

### Bug fixes

- Uniform grid now tracks scrolling smoothly in continuous scroll mode instead of staying pinned to the screen.
- Per-page uniform grid alignment anchors to each page's longest body-line run by default (with a `Fixed across book` option) and learns book line spacing from a multi-page histogram so short or irregular pages don't skew it.
- Fixed two-page split/continuous line cache collisions and changed the page line cache to real LRU eviction.
- Toggle notifications now state whether global or per-book settings changed, and Dispatcher actions notify cleanly on PDFs and other fixed-layout files.

### Under the hood, tooling, tests & docs

- Moved drawing into a `ReaderView` view module with a thin `paintTo` wrapper for Kaleido dithering, switched text extraction to the public `getTextFromPositions` API, refactored the renderer into multiply-blended primitives, centralized setting updates, and added `ui/time` debug timing logs.
- Added GitHub Actions CI (`luajit` syntax check, `luacheck`, unit tests), `.luacheckrc`, release tag/changelog validation, modular test suites (578 assertions, 192-case golden render matrix, BB4/RGB16 fallbacks, and 4 benchmarks), cross-platform preview font lookup, updated README, and regenerated simulated previews.

## [0.1.0] - 2026-12-20

- Initial release of Between the Lines (`betweenthelines.koplugin`).
- Uniform grid mode (calibrated automatically to the book's actual body line rhythm) and per-line tracking mode.
- Solid, dotted and dashed ruled lines with 1 or 2 px thickness, 5-85% darkness and baseline vertical offset (`-16` to `+16` px).
- Configurable horizontal reach (screen edge inset, text column width or edge to edge) and top/bottom grid margins.
- Status bar handling (stop above or continue behind), two-page spread column splitting and cover/image-heavy page auto-hide.
- Night Mode auto-adaptation (hardware and software inversion parity) or auto-disable, plus neutral, notebook blue and warm sepia line tints on color screens.
- Five presets, per-book overrides and KOReader Dispatcher actions for gestures and profiles.
