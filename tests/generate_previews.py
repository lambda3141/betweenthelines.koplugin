"""Generate simulated preview PNGs in docs/ using the actual LuaJIT plugin code."""

import argparse
import os
import subprocess
import sys
import tempfile
from PIL import Image, ImageDraw, ImageFont

PLUGIN_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOCS_DIR = os.path.join(PLUGIN_DIR, "docs")
LUA_HELPER = os.path.join(PLUGIN_DIR, "tests", "render_preview.lua")

os.makedirs(DOCS_DIR, exist_ok=True)

ALLOW_DEFAULT_FONT = False


def _resolve_font(env_var, candidates, size, label):
    env_path = os.environ.get(env_var)
    search = ([env_path] if env_path else []) + list(candidates)
    for path in search:
        if path and os.path.exists(path):
            return ImageFont.truetype(path, size)
    if ALLOW_DEFAULT_FONT:
        return ImageFont.load_default()
    sys.exit(
        f"ERROR: Could not find a TrueType font for {label}. "
        f"Set {env_var} or pass --allow-default-font."
    )


def load_font(size, bold=False, italic=False):
    if bold:
        return _resolve_font(
            "BTL_PREVIEW_FONT_BOLD",
            [
                r"C:\Windows\Fonts\georgiab.ttf",
                r"C:\Windows\Fonts\timesbd.ttf",
                r"C:\Windows\Fonts\arialbd.ttf",
                "/System/Library/Fonts/Supplemental/Georgia Bold.ttf",
                "/Library/Fonts/Georgia Bold.ttf",
                "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf",
                "/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf",
            ],
            size,
            "serif bold",
        )
    if italic:
        return _resolve_font(
            "BTL_PREVIEW_FONT_ITALIC",
            [
                r"C:\Windows\Fonts\georgiai.ttf",
                r"C:\Windows\Fonts\timesi.ttf",
                r"C:\Windows\Fonts\ariali.ttf",
                "/System/Library/Fonts/Supplemental/Georgia Italic.ttf",
                "/Library/Fonts/Georgia Italic.ttf",
                "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Italic.ttf",
                "/usr/share/fonts/truetype/liberation/LiberationSerif-Italic.ttf",
            ],
            size,
            "serif italic",
        )
    return _resolve_font(
        "BTL_PREVIEW_FONT",
        [
            r"C:\Windows\Fonts\georgia.ttf",
            r"C:\Windows\Fonts\times.ttf",
            r"C:\Windows\Fonts\arial.ttf",
            "/System/Library/Fonts/Supplemental/Georgia.ttf",
            "/Library/Fonts/Georgia.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf",
        ],
        size,
        "serif regular",
    )


def load_ui_font(size, bold=False):
    if bold:
        return _resolve_font(
            "BTL_PREVIEW_UI_FONT",
            [
                r"C:\Windows\Fonts\segoeuib.ttf",
                r"C:\Windows\Fonts\arialbd.ttf",
                "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
                "/Library/Fonts/Arial Bold.ttf",
                "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
                "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
            ],
            size,
            "UI bold",
        )
    return _resolve_font(
        "BTL_PREVIEW_UI_FONT",
        [
            r"C:\Windows\Fonts\segoeui.ttf",
            r"C:\Windows\Fonts\arial.ttf",
            "/System/Library/Fonts/Supplemental/Arial.ttf",
            "/Library/Fonts/Arial.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
        ],
        size,
        "UI regular",
    )


PARAGRAPHS = [
    "The morning train cleared the tunnel just as fog settled over the river valley, leaving pale streaks along the carriage glass.",
    "He kept a folded slip of paper inside his coat pocket, penciled with names, page numbers, and half-remembered remarks from an earlier trip.",
    "Nothing in the carriage stirred except the quiet rattle of a loose latch and the steady ticking of the brass clock above the corridor door.",
    "By noon the sky opened enough to show the slate roofs along the bend, where smoke rose in thin gray threads against the hills.",
    "He closed the notebook without marking the page, watching the telegraph poles swing past in even intervals until the platform came into view.",
]


def wrap_text(draw, text, font, max_w, first_indent=18):
    words = text.split()
    out, cur = [], ""
    for w in words:
        limit = max_w - (first_indent if not out else 0)
        cand = (cur + " " + w).strip()
        if draw.textlength(cand, font=font) <= limit:
            cur = cand
        else:
            if cur:
                out.append(cur)
            cur = w
    if cur:
        out.append(cur)
    return out


def render_page(W, H, margins, two_page=False, uniform_spacing=False, short_page=False, footer_h=32):
    im = Image.new("RGB", (W, H), (255, 255, 255))
    draw = ImageDraw.Draw(im)
    f_head = load_font(20, bold=True)
    f_body = load_font(15, bold=False)
    f_foot = load_ui_font(11, bold=False)

    boxes = []
    cols = [(0, W // 2), (W // 2, W)] if two_page else [(0, W)]
    line_step = 26
    para_gap = 0 if uniform_spacing else 10

    for ci, (cx0, cx1) in enumerate(cols):
        tx0 = cx0 + margins["left"]
        tx1 = cx1 - margins["right"]
        y = margins["top"]
        max_y = H - footer_h - 16

        if ci == 0:
            head = "Chapter III"
            draw.text((tx0, y), head, fill=(0, 0, 0), font=f_head)
            hb = draw.textbbox((tx0, y), head, font=f_head)
            # CREngine line box spans from top of line to next line start
            boxes.append((hb[0], y, hb[2], y + 31))
            y += line_step * 2 if uniform_spacing else 40

        if short_page:
            paras = PARAGRAPHS[:2]
        else:
            paras = PARAGRAPHS if ci == 0 else PARAGRAPHS[2:4]
        for para in paras:
            wrapped = wrap_text(draw, para, f_body, tx1 - tx0, first_indent=18)
            for li, line in enumerate(wrapped):
                if y + 22 > max_y:
                    break
                x_draw = tx0 + (18 if li == 0 else 0)
                draw.text((x_draw, y), line, fill=(0, 0, 0), font=f_body)
                lb = draw.textbbox((x_draw, y), line, font=f_body)
                # CREngine line box: y0..y0+line_step (baseline sits ~20% above y1)
                boxes.append((lb[0], y, lb[2], y + line_step - 3))
                y += line_step
            y += para_gap
            if y + 22 > max_y:
                break

    # Thin KOReader-style status bar at bottom
    fy = H - footer_h + 10
    draw.text((18, fy), "Chapter III  •  >18", fill=(60, 60, 60), font=f_foot)
    mid_txt = "42 / 310"
    mw = draw.textlength(mid_txt, font=f_foot)
    draw.text(((W - mw) / 2, fy), mid_txt, fill=(60, 60, 60), font=f_foot)
    rt = "84%  •  23:12"
    rw = draw.textlength(rt, font=f_foot)
    draw.text((W - 18 - rw, fy), rt, fill=(60, 60, 60), font=f_foot)
    return im, boxes


def render_case(case_name, W, H, margins, two_page=False, uniform_spacing=False, short_page=False):
    im, boxes = render_page(W, H, margins, two_page=two_page, uniform_spacing=uniform_spacing, short_page=short_page)
    with tempfile.TemporaryDirectory() as td:
        in_raw = os.path.join(td, "in.raw")
        out_raw = os.path.join(td, "out.raw")
        boxes_txt = os.path.join(td, "boxes.txt")
        with open(in_raw, "wb") as f:
            f.write(im.tobytes())
        with open(boxes_txt, "w", encoding="utf-8") as f:
            for b in boxes:
                f.write(f"{b[0]} {b[1]} {b[2]} {b[3]}\n")
        subprocess.run(
            ["luajit", LUA_HELPER, in_raw, out_raw, str(W), str(H), case_name, boxes_txt],
            check=True,
        )
        with open(out_raw, "rb") as f:
            raw = f.read()
    return Image.frombytes("RGB", (W, H), raw)


def make_strip(panels, out_name):
    pad = 20
    label_h = 30
    total_w = sum(im.width for _, im in panels) + pad * (len(panels) + 1)
    max_h = max(im.height for _, im in panels)
    total_h = max_h + label_h + pad * 2
    canvas = Image.new("RGB", (total_w, total_h), (34, 36, 40))
    draw = ImageDraw.Draw(canvas)
    lf = load_ui_font(14, bold=True)

    x = pad
    for label, im in panels:
        draw.text((x, pad), label, fill=(235, 237, 240), font=lf)
        # Subtle 1px frame around each simulated device screen on the dark showcase canvas
        draw.rectangle([x - 1, pad + label_h - 1, x + im.width, pad + label_h + im.height], outline=(78, 82, 90))
        canvas.paste(im, (x, pad + label_h))
        x += im.width + pad

    out_path = os.path.join(DOCS_DIR, out_name)
    canvas.save(out_path, optimize=True)
    print("Saved:", out_path)


def main():
    global ALLOW_DEFAULT_FONT
    parser = argparse.ArgumentParser(description="Generate simulated Between the Lines preview PNGs.")
    parser.add_argument(
        "--allow-default-font",
        action="store_true",
        help="Allow fallback to Pillow's built-in bitmap font if no TrueType font is found.",
    )
    args = parser.parse_args()
    ALLOW_DEFAULT_FONT = args.allow_default_font

    PW, PH = 420, 560
    M = dict(left=48, right=48, top=46, bottom=52)

    # 1. Line styles & modes comparison
    make_strip(
        [
            ("Solid  (Follow text lines)", render_case("solid_per_line", PW, PH, M, uniform_spacing=False)),
            ("Dotted  (Uniform grid)", render_case("dotted_uniform", PW, PH, M, uniform_spacing=True)),
            ("Dashed  (Match text width)", render_case("dashed_text_width", PW, PH, M, uniform_spacing=False)),
        ],
        "preview-styles.png",
    )

    # 2. Hybrid mode, Graph paper, Dot grid
    make_strip(
        [
            ("Hybrid  (Follow text + fill blank space)", render_case("hybrid_chapter_end", PW, PH, M, uniform_spacing=False, short_page=True)),
            ("Graph Paper  (Square cells)", render_case("graph_paper", PW, PH, M, uniform_spacing=True)),
            ("Dot Grid  (Dot journal)", render_case("dot_grid", PW, PH, M, uniform_spacing=True)),
        ],
        "preview-patterns.png",
    )

    # 3. Margin rule, Alternating bands, Double rules + Reading ruler
    make_strip(
        [
            ("Margin Rule  (Notebook red + blue)", render_case("margin_red", PW, PH, M, uniform_spacing=False, short_page=True)),
            ("Alternating Shaded Bands", render_case("alternate_bands", PW, PH, M, uniform_spacing=True)),
            ("Double Rules + Reading Ruler", render_case("double_and_ruler", PW, PH, M, uniform_spacing=False)),
        ],
        "preview-extras.png",
    )

    # 4. Night mode & color screen tints
    make_strip(
        [
            ("Night Mode  (Auto-adapted)", render_case("night_mode", PW, PH, M, uniform_spacing=False)),
            ("Notebook Blue  (Color screen)", render_case("notebook_blue", PW, PH, M, uniform_spacing=True)),
            ("Warm Sepia  (Color screen)", render_case("warm_sepia", PW, PH, M, uniform_spacing=False)),
        ],
        "preview-night-and-tints.png",
    )

    # 5. Two-page spread
    make_strip(
        [
            ("Two-Page Spread  (Separate columns, uniform grid)", render_case("two_page_spread", 860, 520, dict(left=40, right=40, top=42, bottom=46), two_page=True, uniform_spacing=True)),
        ],
        "preview-spread.png",
    )


if __name__ == "__main__":
    main()
