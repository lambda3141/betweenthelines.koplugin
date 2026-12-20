# Between the Lines (`betweenthelines.koplugin`)

A KOReader plugin that draws dynamic ruled lines, graph grids, dot grids, margin rules, alternating shaded bands and a reading ruler behind reflowable books (EPUB, FB2, MOBI, TXT and anything else CREngine handles).

CREngine's CSS support can't do this reliably on its own: there's no `repeating-linear-gradient`, `border-bottom` on a paragraph only draws a single line under the whole block and CSS has no idea what your current font size, line spacing, margins or status bar look like. So this draws directly onto KOReader's framebuffer as a `ReaderView` view module using multiply blending, keeping black ink and anti-aliased descenders crisp on top of every rule or shaded band.

## Previews (Simulated Renders)

All previews below are simulated renders generated directly by the plugin's LuaJIT modules.

![Simulated render of solid, dotted and dashed ruled line modes](docs/preview-styles.png)

![Simulated render of hybrid mode, graph paper and dot grid](docs/preview-patterns.png)

![Simulated render of notebook red margin rule, alternating shaded bands and double rules with reading ruler](docs/preview-extras.png)

![Simulated render of Night Mode adaptation and color screen line tints](docs/preview-night-and-tints.png)

![Simulated render of a two-page spread with separate ruled columns](docs/preview-spread.png)

## How it works

There are three line modes. Uniform grid measures the book's actual body line spacing in a multi-page histogram (freezing once it collects 12 body-line gap samples, skipping short or irregular pages so a table of contents won't skew it) and tiles even rules from top to bottom. By default it anchors the grid's vertical phase to each page's longest run of body lines, though you can switch it to a fixed book-wide grid if you prefer.

Follow text lines draws a rule strictly under each rendered line on the current page. Hybrid mode combines the two: it follows every rendered text line, fills small gaps between paragraphs (up to a configurable cap, default 3 lines or unlimited at 0) and extends rules evenly into trailing blank space on chapter-ending pages.

Lines are anchored just under the typographic baseline instead of the bottom of CREngine's line box (otherwise the text looks like it's hanging from the line above it). You can still nudge the vertical position from -16 to +16 px if a particular typeface sits high or low.

In Night Mode, the plugin either adapts the line shade automatically (computed in logical space so hardware-inverted Kindles and software-inverted devices look identical, with an optional separate Night Mode darkness) or turns itself off. On color screens, you can pick neutral gray, notebook blue, warm sepia or any custom `#RRGGBB` hex color.

It ignores PDFs, DjVu and other fixed-layout files, pauses text-position reads while you're dragging a selection or actively scrolling and can hide rules automatically on covers, image-heavy pages, chapter-opening pages, table-of-contents pages or underneath saved and temporary highlights.

## Performance

In the LuaJIT test harness at 1072x1448 (8-bit grayscale), drawing time is around 0.06 ms per page for plain rules, 0.10 to 0.15 ms for graph grids or hybrid chapter-end pages and under 1 ms for alternating shaded bands.

Drawing is only half the work, though: follow-text, hybrid, per-page uniform and reading-ruler modes call CREngine's `getTextFromPositions` once per newly visited page to read line boxes (then keep them in a 48-page LRU cache so turning back is instant). Debug logs (`BetweenTheLines: extract ... draw ... lines ...`) print both timings in `crash.log` when KOReader debug logging is on.

## Compatibility

Works on grayscale e-ink (Kindle, Kobo, PocketBook, including 4-bit BB4 fallback) and color screens (Android, Kaleido e-ink, desktop SDL) across all four screen rotations.

## Installation

1. Download `betweenthelines.koplugin.zip` from the [Releases](../../releases) page (or clone this repo).
2. Extract the `betweenthelines.koplugin` folder into KOReader's `plugins` directory (`/mnt/us/koreader/plugins/` on Kindle, `.adds/koreader/plugins/` on Kobo, `/sdcard/koreader/plugins/` on Android or `~/.config/koreader/plugins/` on Linux).
3. Restart KOReader and open any reflowable book.

## Settings

Open the top menu inside a book and go to Document -> Between the lines.

At the top of the menu, `Settings apply to` switches whether changes save to All books or This book only. Any setting that differs from your global config gets a trailing bullet marker (`•`), and `Clear this book's overrides` resets the current book back to global settings. Legacy `betweenthelines_enabled` overrides migrate automatically into `betweenthelines_config`.

Presets (`Preset`) includes eight built-ins (Classic ruled, Notebook page, Follow text lines, Dotted notebook, Dashed guide, Bold ruled, Graph paper and Dot journal) plus your own saved user presets. Long-press any user preset to rename or delete it, or use Export presets and Import presets to move them via `<KOReader settings dir>/betweenthelines_presets_export.lua`.

The main menu also holds `Line mode` (uniform, follow text lines or hybrid), `Line style` (solid, dotted, dashed or double), `Grid pattern` (horizontal rules, graph paper or dot grid in uniform and hybrid modes), `Line thickness` (1 or 2 px) and `Line darkness` (5% to 85%).

Under `Position & inset`, you'll find `Horizontal reach` (inset from screen edges, match text column width measured automatically from body lines, match each line's length in follow/hybrid modes or edge to edge), `Screen edge inset`, `Top/bottom grid margin`, `Uniform grid alignment` (per-page or fixed), `Max lines to fill in a gap` (hybrid mode), `Body text only` (skips headings, drop caps and footnotes), `Margin rule` (off, left, right or both, with gap, darkness and optional notebook red on color screens), `Alternating shaded bands` (with band darkness) and `Baseline offset` (-16 to +16 px).

Under `Display & behavior`, you'll find `Status bar (footer)` (stop above or continue behind), `Two-page mode` (separate columns or continuous), `Hide on covers & image pages` (with coverage threshold), `Reading ruler` (enable, darkness and auto-turn page at the first or last line), `Hide on chapter-opening pages`, `Hide on table-of-contents pages` (opt-in), `Hide rules under highlights`, `Night Mode` (adapt or disable, plus separate Night Mode darkness) and `Line color tint` (neutral gray, notebook blue, warm sepia or custom `#RRGGBB` hex on color screens).

All Dispatcher actions are registered under the `rolling` (reflowable books) section for gestures, QuickMenu and profiles: toggle on/off, set preset (built-ins and user presets), cycle preset, cycle line style, cycle line mode, darker lines, lighter lines, cycle book override, toggle status bar mode, cycle grid pattern, toggle reading ruler, reading ruler next line and reading ruler previous line.

Global settings and user presets live in `<KOReader settings dir>/betweenthelines.lua`, and per-book overrides live in each book's sidecar `doc_settings` under `betweenthelines_config`.

## Known limitations

In uniform mode, `Align to each page` anchors to the longest contiguous run of body lines on that page, so pages with mixed paragraph spacing (like a half-line gap between paragraphs) will align to the longest paragraph and drift slightly on the others. Use Follow text lines or Hybrid mode if your books use non-integer paragraph gaps.

In hybrid mode, trailing blank-space filling uses KOReader's drawn-image coverage statistic to avoid running rules over embedded illustrations. Because that statistic is page-wide rather than per-image bounding boxes, any image on the page caps trailing rule extension to `Max lines to fill in a gap`.

In continuous scroll mode, active drag-scrolling skips per-frame text extraction to stay responsive and moves the uniform grid using document coordinates (`anchor_doc_y - getCurrentPos()`). Once scrolling settles, normal extraction resumes.

`Hide on table-of-contents pages` is heuristic and off by default: it checks whether internal links cover at least 60% of a column's lines via `getPageLinks(true)`, so dense endnote or index pages can trigger it too.

The plugin UI is currently English-only (`gettext` wrappers are in place, no translation files yet).

## Tests

Run the modular LuaJIT test suite (config, layout, 192-case golden render matrix, BB4/RGB16 fallbacks, plugin hooks and four 1072x1448 benchmarks):

```sh
luajit tests/run.lua
```

Regenerate the simulated preview PNGs in `docs/` (requires Python, Pillow and `luajit`; set `BTL_PREVIEW_FONT` / `BTL_PREVIEW_FONT_BOLD` / `BTL_PREVIEW_UI_FONT` if your system doesn't have Georgia, DejaVu Serif or Liberation Serif installed):

```sh
python3 tests/generate_previews.py
```

MIT licensed. See [LICENSE](LICENSE).
