#!/usr/bin/env python3
"""Generate GitHub README banner (1280x640) and Steam Workshop cover (640x640) from real in-game pixel art."""

from __future__ import annotations

import math
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

MOD_ROOT = Path(__file__).resolve().parent.parent
ITEMS_XML = MOD_ROOT / "content" / "items.xml"
COLLECTIBLES_DIR = MOD_ROOT / "resources" / "gfx" / "items" / "collectibles"
BADGE_PNG = MOD_ROOT / "resources" / "gfx" / "ui" / "apex_q5_badge.png"
GIANTBOOK_PNG = MOD_ROOT / "resources" / "gfx" / "ui" / "giantbook" / "apex_awaken.png"
OUT_DIR = MOD_ROOT / "docs" / "assets"

FONTS_DIR = Path(r"C:\Windows\Fonts")


def load_font(candidates: list[str], size: int) -> ImageFont.FreeTypeFont:
    for name in candidates:
        p = FONTS_DIR / name
        if p.is_file():
            return ImageFont.truetype(str(p), size)
    return ImageFont.load_default()


def make_radial_bg(w: int, h: int, inner: tuple[int, int, int], outer: tuple[int, int, int]) -> Image.Image:
    # Fast low-res gradient upscaled smoothly
    gw, gh = max(64, w // 4), max(64, h // 4)
    grad = Image.new("RGBA", (gw, gh))
    px = grad.load()
    cx, cy = gw * 0.5, gh * 0.5
    max_d = math.hypot(cx, cy)
    for y in range(gh):
        for x in range(gw):
            d = min(1.0, math.hypot((x - cx) * 0.9, (y - cy) * 1.05) / max_d)
            t = d ** 1.35
            r = int(inner[0] * (1 - t) + outer[0] * t)
            g = int(inner[1] * (1 - t) + outer[1] * t)
            b = int(inner[2] * (1 - t) + outer[2] * t)
            px[x, y] = (r, g, b, 255)
    return grad.resize((w, h), Image.Resampling.BICUBIC)


def paste_glow(canvas: Image.Image, cx: int, cy: int, radius: int, color: tuple[int, int, int, int]) -> None:
    pad = int(radius * 1.6)
    size = (radius + pad) * 2
    glow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(glow)
    d.ellipse([pad, pad, pad + radius * 2, pad + radius * 2], fill=color)
    glow = glow.filter(ImageFilter.GaussianBlur(radius * 0.45))
    canvas.alpha_composite(glow, (cx - radius - pad, cy - radius - pad))


def draw_star(d: ImageDraw.ImageDraw, x: int, y: int, r: int, color: tuple[int, int, int, int]) -> None:
    d.line([(x - r, y), (x + r, y)], fill=color, width=1)
    d.line([(x, y - r), (x, y + r)], fill=color, width=1)
    d.point((x, y), fill=(255, 250, 230, min(255, color[3] + 40)))


def draw_outlined_text(
    canvas: Image.Image,
    pos: tuple[float, float],
    text: str,
    font: ImageFont.FreeTypeFont,
    fill: tuple[int, int, int, int],
    outline: tuple[int, int, int, int] = (14, 6, 24, 255),
    stroke: int = 3,
    anchor: str = "mm",
    shadow_offset: tuple[int, int] = (0, 4),
) -> None:
    d = ImageDraw.Draw(canvas)
    x, y = pos
    if shadow_offset != (0, 0):
        d.text(
            (x + shadow_offset[0], y + shadow_offset[1]),
            text,
            font=font,
            fill=(8, 2, 16, 190),
            anchor=anchor,
            stroke_width=stroke + 1,
            stroke_fill=(8, 2, 16, 190),
        )
    d.text((x, y), text, font=font, fill=fill, anchor=anchor, stroke_width=stroke, stroke_fill=outline)


def draw_pill(
    canvas: Image.Image,
    cx: int,
    cy: int,
    text: str,
    font: ImageFont.FreeTypeFont,
    bg: tuple[int, int, int, int],
    border: tuple[int, int, int, int],
    fg: tuple[int, int, int, int],
    pad_x: int = 16,
    pad_y: int = 8,
) -> int:
    d = ImageDraw.Draw(canvas)
    bbox = d.textbbox((0, 0), text, font=font)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    w = tw + pad_x * 2
    h = th + pad_y * 2
    x0, y0 = cx - w // 2, cy - h // 2
    d.rounded_rectangle([x0, y0, x0 + w, y0 + h], radius=h // 2, fill=bg, outline=border, width=2)
    d.text((cx, cy - 1), text, font=font, fill=fg, anchor="mm")
    return w


def load_all_icons() -> list[Image.Image]:
    root = ET.parse(ITEMS_XML).getroot()
    icons: list[Image.Image] = []
    for elem in root.findall("passive"):
        icons.append(Image.open(COLLECTIBLES_DIR / elem.attrib["gfx"]).convert("RGBA"))
    assert len(icons) == 34, f"Expected 34 icons, got {len(icons)}"
    return icons


def build_banner(icons: list[Image.Image]) -> None:
    W, H = 1280, 640
    canvas = make_radial_bg(W, H, (48, 20, 84), (14, 6, 26))

    # Subtle radiant giantbook emblem backdrop behind center title
    if GIANTBOOK_PNG.is_file():
        gb = Image.open(GIANTBOOK_PNG).convert("RGBA").resize((460, 460), Image.Resampling.BICUBIC)
        r, g, b, a = gb.split()
        a = a.point(lambda v: int(v * 0.24))
        gb = Image.merge("RGBA", (r, g, b, a))
        canvas.alpha_composite(gb, (W // 2 - 230, H // 2 - 230))

    paste_glow(canvas, W // 2, H // 2 - 10, 260, (168, 72, 232, 65))
    paste_glow(canvas, W // 2, H // 2 - 20, 170, (255, 196, 68, 55))

    d = ImageDraw.Draw(canvas)
    # Subtle outer double frame
    d.rounded_rectangle([14, 14, W - 15, H - 15], radius=16, outline=(196, 144, 52, 130), width=2)
    d.rounded_rectangle([20, 20, W - 21, H - 21], radius=13, outline=(124, 68, 196, 90), width=1)

    # Decorative corner stars (clear of center text & pills)
    stars = [
        (78, 168, 5), (1202, 168, 5), (112, 468, 4), (1168, 468, 4),
        (210, 224, 3), (1070, 224, 3), (156, 356, 3), (1124, 356, 3),
        (320, 178, 4), (960, 178, 4), (195, 442, 3), (1085, 442, 3),
    ]
    for sx, sy, sr in stars:
        draw_star(d, sx, sy, sr, (255, 228, 146, 200))

    # Top strip: 17 Normal Relics (#01-#17)
    strip_label_font = load_font(["bahnschrift.ttf", "segoeuib.ttf", "arialbd.ttf"], 14)
    d.text((W // 2, 38), "NORMAL CHARACTER RELICS  ·  #01 – #17", font=strip_label_font, fill=(235, 202, 130, 220), anchor="mm")
    d.line([(60, 49), (W - 60, 49)], fill=(230, 174, 42, 70), width=1)

    step = 70
    start_x = (W - (17 * step - 6)) // 2
    for i in range(17):
        ic = icons[i].resize((64, 64), Image.Resampling.NEAREST)
        x = start_x + i * step
        y = 58
        paste_glow(canvas, x + 32, y + 32, 30, (240, 184, 64, 42))
        canvas.alpha_composite(ic, (x, y))

    # Bottom strip: 17 Tainted Relics (#18-#34)
    d.line([(60, H - 122), (W - 60, H - 122)], fill=(230, 74, 96, 80), width=1)
    d.text((W // 2, H - 109), "TAINTED CHARACTER RELICS  ·  #18 – #34", font=strip_label_font, fill=(255, 142, 154, 225), anchor="mm")
    for i in range(17):
        ic = icons[17 + i].resize((64, 64), Image.Resampling.NEAREST)
        x = start_x + i * step
        y = H - 96
        paste_glow(canvas, x + 32, y + 32, 30, (218, 56, 98, 48))
        canvas.alpha_composite(ic, (x, y))

    # Center Title Block
    title_font = load_font(["georgiab.ttf", "timesbd.ttf", "arialbd.ttf"], 84)
    cn_font = load_font(["msyhbd.ttc", "simhei.ttf", "segoeuib.ttf"], 28)
    en_sub_font = load_font(["segoeuib.ttf", "bahnschrift.ttf", "arialbd.ttf"], 22)
    pill_font = load_font(["bahnschrift.ttf", "segoeuib.ttf", "arialbd.ttf"], 16)

    # Crimson-gold Q5 shield next to title (crop exact 9x9 shield out of 10x10 EID icon for symmetry)
    badge = Image.open(BADGE_PNG).convert("RGBA").crop((0, 1, 9, 10)).resize((63, 63), Image.Resampling.NEAREST)
    tb = d.textbbox((0, 0), "APEX RELICS", font=title_font)
    title_w = tb[2] - tb[0]
    title_cx = W // 2 - 40
    title_cy = 258
    draw_outlined_text(canvas, (title_cx, title_cy), "APEX RELICS", title_font, (255, 220, 102, 255), stroke=4, shadow_offset=(0, 6))
    badge_x = int(title_cx + title_w / 2 + 20)
    badge_y = title_cy - 30
    paste_glow(canvas, badge_x + 31, badge_y + 31, 40, (255, 80, 92, 105))
    canvas.alpha_composite(badge, (badge_x, badge_y))

    draw_outlined_text(
        canvas,
        (W // 2, 336),
        "《以撒的结合》全 34 角色专属 Q5 灵魂绑定遗物",
        cn_font,
        (246, 236, 255, 255),
        stroke=2,
        shadow_offset=(0, 3),
    )
    draw_outlined_text(
        canvas,
        (W // 2, 378),
        "34 Character-Exclusive Quality 5 Soulbound Relics  ·  Normal & Tainted Complete",
        en_sub_font,
        (214, 188, 245, 240),
        stroke=2,
        shadow_offset=(0, 2),
    )

    # Feature pills row
    pills = [
        ("v1.0.0 RELEASE", (132, 26, 48, 235), (255, 206, 104, 240), (255, 238, 190, 255)),
        ("34 / 34 CHARACTERS", (58, 26, 104, 235), (222, 166, 62, 230), (255, 232, 162, 255)),
        ("REPENTOGON 1.0.12e & REP+", (42, 22, 82, 235), (168, 116, 242, 230), (235, 220, 255, 255)),
        ("EID Q5 BADGE · CN / EN", (42, 22, 82, 235), (168, 116, 242, 230), (235, 220, 255, 255)),
    ]
    pill_widths = []
    for text, *_ in pills:
        bb = d.textbbox((0, 0), text, font=pill_font)
        pill_widths.append((bb[2] - bb[0]) + 32)
    gap = 16
    total_pw = sum(pill_widths) + gap * (len(pills) - 1)
    cur_x = (W - total_pw) // 2
    for (text, bg, bd, fg), pw in zip(pills, pill_widths):
        draw_pill(canvas, cur_x + pw // 2, 438, text, pill_font, bg, bd, fg, pad_x=16, pad_y=8)
        cur_x += pw + gap

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_path = OUT_DIR / "banner.png"
    canvas.convert("RGB").save(out_path, optimize=True)
    print(f"Saved {out_path} ({out_path.stat().st_size} bytes)")


def build_workshop_cover(icons: list[Image.Image]) -> None:
    S = 640
    canvas = make_radial_bg(S, S, (56, 22, 96), (14, 5, 24))

    if GIANTBOOK_PNG.is_file():
        gb = Image.open(GIANTBOOK_PNG).convert("RGBA").resize((520, 520), Image.Resampling.BICUBIC)
        r, g, b, a = gb.split()
        a = a.point(lambda v: int(v * 0.34))
        gb = Image.merge("RGBA", (r, g, b, a))
        canvas.alpha_composite(gb, (S // 2 - 260, S // 2 - 260))

    paste_glow(canvas, S // 2, S // 2, 210, (176, 78, 242, 75))
    paste_glow(canvas, S // 2, S // 2 - 25, 140, (255, 198, 72, 65))

    d = ImageDraw.Draw(canvas)
    # Ornate square border + subtle altar ring
    d.rounded_rectangle([12, 12, S - 13, S - 13], radius=22, outline=(218, 164, 58, 170), width=3)
    d.rounded_rectangle([20, 20, S - 21, S - 21], radius=16, outline=(144, 82, 220, 110), width=1)
    ring_r = 242
    d.ellipse([S // 2 - ring_r, S // 2 - ring_r, S // 2 + ring_r, S // 2 + ring_r], outline=(232, 180, 68, 95), width=2)
    ring_r2 = 204
    d.ellipse([S // 2 - ring_r2, S // 2 - ring_r2, S // 2 + ring_r2, S // 2 + ring_r2], outline=(168, 98, 240, 70), width=1)

    # Ring of 12 iconic relics around the outer circle (6 Normal + 6 Tainted interleaved)
    featured_indices = [0, 17, 7, 26, 10, 27, 12, 30, 15, 32, 3, 33]
    for k, idx in enumerate(featured_indices):
        angle = math.radians(-90 + k * 30)
        cx = int(S / 2 + ring_r * math.cos(angle))
        cy = int(S / 2 + ring_r * math.sin(angle))
        ic = icons[idx].resize((64, 64), Image.Resampling.NEAREST)
        glow_col = (242, 186, 68, 65) if idx < 17 else (238, 62, 104, 72)
        paste_glow(canvas, cx, cy, 34, glow_col)
        canvas.alpha_composite(ic, (cx - 32, cy - 32))

    # Big crimson-gold Quality 5 shield centerpiece above title (exact 9x9 crop -> 81x81 centered)
    badge = Image.open(BADGE_PNG).convert("RGBA").crop((0, 1, 9, 10)).resize((81, 81), Image.Resampling.NEAREST)
    paste_glow(canvas, S // 2, 196, 54, (255, 82, 96, 125))
    canvas.alpha_composite(badge, (S // 2 - 40, 155))

    # Bold stacked title for instant readability even at small Workshop grid size
    title_font = load_font(["georgiab.ttf", "timesbd.ttf", "arialbd.ttf"], 82)
    cn_font = load_font(["msyhbd.ttc", "simhei.ttf", "segoeuib.ttf"], 28)
    pill_font = load_font(["bahnschrift.ttf", "segoeuib.ttf", "arialbd.ttf"], 20)

    draw_outlined_text(canvas, (S // 2, 286), "APEX", title_font, (255, 224, 108, 255), stroke=5, shadow_offset=(0, 6))
    draw_outlined_text(canvas, (S // 2, 366), "RELICS", title_font, (255, 198, 68, 255), stroke=5, shadow_offset=(0, 6))
    draw_outlined_text(canvas, (S // 2, 428), "全 34 角色专属 Q5 遗物", cn_font, (248, 238, 255, 255), stroke=3, shadow_offset=(0, 3))

    draw_pill(
        canvas,
        S // 2,
        482,
        "34 / 34  ·  REPENTOGON",
        pill_font,
        (146, 26, 52, 240),
        (255, 212, 112, 245),
        (255, 244, 206, 255),
        pad_x=20,
        pad_y=9,
    )

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_path = OUT_DIR / "workshop_cover.png"
    canvas.convert("RGB").save(out_path, optimize=True)
    print(f"Saved {out_path} ({out_path.stat().st_size} bytes)")


def main() -> None:
    icons = load_all_icons()
    build_banner(icons)
    build_workshop_cover(icons)


if __name__ == "__main__":
    main()
