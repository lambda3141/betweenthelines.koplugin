# Between the Lines (`betweenthelines.koplugin`)

A KOReader plugin that draws dynamic ruled lines behind reflowable books (EPUB, FB2, MOBI, TXT and anything else CREngine handles).

CREngine's CSS support can't do this reliably on its own: there's no `repeating-linear-gradient`, `border-bottom` on a paragraph only draws a single line under the whole block and CSS has no idea what your current font size, line spacing, margins or status bar look like. So this draws the lines directly onto KOReader's framebuffer after each page paints, using multiply blending so black ink and anti-aliased descenders always sit cleanly on top of the rules.

## Previews

All previews below are simulated renders generated directly by the plugin's LuaJIT modules.

![Solid, dotted and dashed ruled line modes](docs/preview-styles.png)

![Night mode adaptation and color screen line tints](docs/preview-night-and-tints.png)

![Two-page spread with separate ruled columns](docs/preview-spread.png)

## How it works

There are two line modes. Uniform grid measures the actual body line rhythm from CREngine on the page (rather than guessing from font size alone, since typefaces vary quite a bit in line height) and tiles even rules from top to bottom. Follow text lines draws a rule strictly under each rendered line on the current page, which works better when a book has chapter headings, poetry or half-line paragraph gaps that would otherwise drift off a fixed grid.

Lines are anchored just under the text baseline instead of the bottom of CREngine's line box (otherwise the text looks like it's hanging from the line above it). You can still nudge the vertical position from -16 to +16 px if a particular typeface sits high or low.

In Night Mode, the plugin either adapts the line shade automatically (computed in logical space so hardware-inverted Kindles and software-inverted devices look identical) or turns itself off. On color screens, you can switch the lines from neutral gray to notebook blue or warm sepia.

It ignores PDFs, DjVu and other fixed-layout files, pauses line extraction while you're dragging a text selection and hides lines automatically on covers or image-heavy pages once drawn image coverage crosses your chosen threshold (35% by default). Per-page draw time is well under a millisecond on LuaJIT.

## Installation

1. Download `betweenthelines.koplugin.zip` from the [Releases](../../releases) page (or clone this repo).
2. Extract the `betweenthelines.koplugin` folder into KOReader's `plugins` directory (`/mnt/us/koreader/plugins/` on Kindle, `.adds/koreader/plugins/` on Kobo, `/sdcard/koreader/plugins/` on Android or `~/.config/koreader/plugins/` on Linux).
3. Restart KOReader and open any reflowable book.

## Settings

Open the top menu inside a book and go to Document -> Between the lines.

From there you can toggle the plugin globally or set a per-book override (useful if one book is heavily illustrated), pick one of five presets (Classic ruled, Follow text lines, Dotted notebook, Dashed guide and Bold ruled) or dial in the details yourself: line mode, style (solid, dotted or dashed), thickness (1 or 2 px) and darkness (5% to 85%).

Under Position & inset, you can set how far the lines stop from the screen edges (inset by a custom pixel margin, matched to your book's text column width or full edge to edge), adjust the top and bottom grid clearance and fine-tune the baseline offset.

Under Display & behavior, you can tell lines to stop above the status bar or continue behind it, choose separate columns or continuous lines in two-page mode, configure image-page auto-hide, pick your Night Mode behavior and choose a line tint on color screens.

Four Dispatcher actions are registered for gestures, QuickMenu and profiles: toggle on/off, cycle preset, cycle line style and cycle line mode. Global settings live in `<KOReader settings dir>/betweenthelines.lua`, and per-book overrides are saved in each book's sidecar `doc_settings`.

## Tests

The LuaJIT test suite covers config clamping, line clustering, rhythm calibration, all four buffer rotations, hardware vs software Night Mode parity and the `main.lua` paint hooks:

```sh
luajit tests/test_betweenthelines.lua
```

To regenerate the preview PNGs in `docs/` (requires Python, Pillow and `luajit`):

```sh
python3 tests/generate_previews.py
```

MIT licensed. See [LICENSE](LICENSE).
