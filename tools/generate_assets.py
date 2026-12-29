#!/usr/bin/env python3
"""Procedural pixel-art, ANM2 XML, and WAV SFX asset generator for Apex Relics."""

from __future__ import annotations

import math
import struct
import wave
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageDraw

MOD_ROOT = Path(__file__).resolve().parent.parent
ITEMS_XML = MOD_ROOT / "content" / "items.xml"
CONTENT_GFX_DIR = MOD_ROOT / "content" / "gfx"
COLLECTIBLES_DIR = MOD_ROOT / "resources" / "gfx" / "items" / "collectibles"
EFFECTS_DIR = MOD_ROOT / "resources" / "gfx" / "effects"
UI_DIR = MOD_ROOT / "resources" / "gfx" / "ui"
GIANTBOOK_DIR = UI_DIR / "giantbook"
SFX_DIR = MOD_ROOT / "resources" / "sfx"

# Unified Q5 gold-violet visual language
C_NONE = (0, 0, 0, 0)
C_OUT = (30, 14, 48, 255)       # Deep obsidian-violet outline
C_VD = (64, 30, 110, 255)       # Dark violet
C_VM = (118, 58, 194, 255)      # Mid violet
C_VL = (182, 118, 255, 255)     # Bright violet
C_VP = (228, 194, 255, 255)     # Pale violet glint
C_GD = (158, 100, 18, 255)      # Dark gold
C_GM = (230, 174, 42, 255)      # Mid gold
C_GL = (255, 222, 106, 255)     # Bright gold
C_GP = (255, 248, 204, 255)     # Specular white-gold
C_RD = (132, 18, 42, 255)       # Dark crimson
C_RM = (206, 34, 62, 255)       # Mid crimson
C_RL = (255, 92, 116, 255)      # Bright crimson
C_CD = (28, 116, 152, 255)      # Dark spectral cyan
C_CM = (68, 198, 232, 255)      # Mid spectral cyan
C_CL = (176, 246, 255, 255)     # Bright spectral cyan
C_SD = (98, 106, 130, 255)      # Dark silver/steel
C_SM = (172, 182, 204, 255)     # Mid silver
C_SL = (234, 240, 255, 255)     # Bright silver
C_BD = (84, 54, 42, 255)        # Dark bronze/wood
C_BM = (142, 92, 62, 255)       # Mid bronze/wood
C_BL = (196, 136, 92, 255)      # Light bronze/wood
C_PK = (255, 94, 200, 255)      # Glitch magenta
C_EM = (86, 212, 118, 255)      # Alchemical green
C_ED = (40, 118, 66, 255)       # Dark green
C_BK = (46, 36, 62, 255)        # Shadow slate
C_WH = (248, 244, 255, 255)     # Holy ivory white


def new_icon() -> Image.Image:
    return Image.new("RGBA", (32, 32), C_NONE)


def add_q5_glow(img: Image.Image, accent: tuple[int, int, int, int] = C_VL) -> Image.Image:
    """Layer a subtle translucent gold-violet Q5 aura behind a finished icon."""
    base = Image.new("RGBA", img.size, C_NONE)
    px = base.load()
    cx, cy = 15.5, 15.5
    for y in range(32):
        for x in range(32):
            dx = x - cx
            dy = y - cy
            d = math.sqrt(dx * dx + dy * dy)
            if 5.0 <= d <= 14.2:
                falloff = max(0.0, 1.0 - abs(d - 10.5) / 4.2)
                alpha = int(34 * falloff)
                if alpha > 0:
                    mix = (x + y) % 2 == 0
                    c = C_GL if mix else accent
                    px[x, y] = (c[0], c[1], c[2], alpha)
    base.alpha_composite(img)
    # Add crisp corner Q5 diamond glints so every relic shares Q5 identity
    dpx = base.load()
    for sx, sy, col in ((26, 4, C_GP), (25, 4, C_GL), (27, 4, C_GL), (26, 3, C_GL), (26, 5, C_GL), (5, 26, C_VL)):
        if dpx[sx, sy][3] < 80:
            dpx[sx, sy] = col
    return base


def add_outline(img: Image.Image, color: tuple[int, int, int, int] = C_OUT) -> Image.Image:
    """Add crisp 1px 4-connected dark-violet outline around non-transparent pixels."""
    w, h = img.size
    out = img.copy()
    src = img.load()
    dst = out.load()
    for y in range(h):
        for x in range(w):
            if src[x, y][3] == 0:
                neighbors = ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1))
                for nx, ny in neighbors:
                    if 0 <= nx < w and 0 <= ny < h and src[nx, ny][3] > 200:
                        dst[x, y] = color
                        break
    return out


def finalize_icon(img: Image.Image, accent: tuple[int, int, int, int] = C_VL) -> Image.Image:
    return add_q5_glow(add_outline(img), accent=accent)


def px_rect(draw: ImageDraw.ImageDraw, x0: int, y0: int, x1: int, y1: int, fill) -> None:
    draw.rectangle([x0, y0, x1, y1], fill=fill)


def px_set(img: Image.Image, points: list[tuple[int, int]], color) -> None:
    p = img.load()
    for x, y in points:
        if 0 <= x < img.width and 0 <= y < img.height:
            p[x, y] = color


# ---------------------------------------------------------------------------
# Phase 1 bespoke pixel-art icons (#1, #2, #11, #18, #20, #28)
# ---------------------------------------------------------------------------

def draw_01_genesis_die() -> Image.Image:
    """Luminous faceted hexagonal Genesis Die with carved cosmic gold-violet pips."""
    img = new_icon()
    d = ImageDraw.Draw(img)
    # Isometric hexagon body
    top = [(16, 4), (25, 10), (16, 15), (7, 10)]
    left = [(7, 10), (16, 15), (16, 26), (7, 21)]
    right = [(25, 10), (16, 15), (16, 26), (25, 21)]
    d.polygon(top, fill=C_GL)
    d.polygon(left, fill=C_VM)
    d.polygon(right, fill=C_VD)
    # Top bright bevel highlight
    d.polygon([(16, 5), (22, 10), (16, 13), (10, 10)], fill=C_GP)
    # Gold edge trim
    d.line([(16, 4), (25, 10), (25, 21), (16, 26), (7, 21), (7, 10), (16, 4)], fill=C_GD)
    d.line([(7, 10), (16, 15), (25, 10)], fill=C_GM)
    d.line([(16, 15), (16, 26)], fill=C_GM)
    # Star-pip on top face
    px_set(img, [(16, 9), (15, 9), (17, 9), (16, 8), (16, 10)], C_VM)
    px_set(img, [(16, 9)], C_OUT)
    # Glowing pips on left face (3 diagonal)
    px_set(img, [(9, 14), (10, 14), (11, 17), (12, 17), (13, 20), (14, 20)], C_GP)
    # Glowing pips on right face (diamond 4)
    px_set(img, [(19, 15), (22, 14), (19, 20), (22, 19), (20, 17), (21, 17)], C_GL)
    # Orbiting gold genesis spark
    px_set(img, [(4, 7), (5, 6), (5, 8), (6, 7)], C_GL)
    px_set(img, [(5, 7)], C_GP)
    return finalize_icon(img, C_VL)


def draw_02_chalice_of_overflow() -> Image.Image:
    """Ornate golden chalice overflowing with radiant crimson-violet sacred blood."""
    img = new_icon()
    d = ImageDraw.Draw(img)
    # Chalice stem and base
    px_rect(d, 14, 18, 17, 23, C_GM)
    px_rect(d, 15, 18, 16, 23, C_GL)
    px_rect(d, 10, 24, 21, 26, C_GD)
    px_rect(d, 11, 23, 20, 24, C_GM)
    px_rect(d, 12, 23, 19, 23, C_GL)
    # Outer cup bowl
    d.polygon([(8, 10), (23, 10), (21, 17), (18, 19), (13, 19), (10, 17)], fill=C_GM)
    d.polygon([(9, 11), (13, 11), (13, 18), (11, 16)], fill=C_GL)
    d.polygon([(19, 11), (22, 11), (20, 16), (18, 18)], fill=C_GD)
    # Rim & violet gemstone center
    px_rect(d, 7, 9, 24, 10, C_GL)
    px_rect(d, 15, 14, 16, 16, C_VL)
    px_set(img, [(15, 14)], C_VP)
    # Overflowing crimson blood pool & rising crest
    d.ellipse([9, 5, 22, 10], fill=C_RM)
    d.ellipse([11, 6, 19, 8], fill=C_RL)
    px_set(img, [(15, 4), (16, 4), (14, 5), (17, 5)], C_RM)
    px_set(img, [(15, 4)], C_GP)
    # Dripping overflow streams on both sides
    px_rect(d, 8, 10, 9, 16, C_RM)
    px_set(img, [(8, 17), (9, 17), (8, 18)], C_RL)
    px_set(img, [(8, 20), (8, 21)], C_RM)
    px_rect(d, 22, 10, 23, 14, C_RD)
    px_set(img, [(22, 15), (23, 16)], C_RM)
    # Heart-glint droplets floating above
    px_set(img, [(11, 3), (12, 3), (20, 4)], C_RL)
    px_set(img, [(12, 11), (13, 12), (18, 11)], C_RL)
    return finalize_icon(img, C_RL)


def draw_11_lantern_of_the_beyond() -> Image.Image:
    """Spectral arched lantern glowing with pale cyan-white soulfire."""
    img = new_icon()
    d = ImageDraw.Draw(img)
    # Top handle ring and crown cap
    d.arc([13, 3, 18, 8], 180, 360, fill=C_GL)
    px_rect(d, 11, 7, 20, 9, C_GD)
    px_rect(d, 12, 6, 19, 7, C_GM)
    px_rect(d, 13, 6, 18, 6, C_GL)
    # Lantern glass body filled with spectral cyan glow
    px_rect(d, 10, 10, 21, 21, C_CD)
    px_rect(d, 11, 11, 20, 20, C_CM)
    px_rect(d, 12, 12, 19, 19, C_CL)
    # Inner flame / soul spirit
    d.polygon([(15, 11), (18, 15), (17, 19), (14, 19), (13, 15)], fill=C_WH)
    px_set(img, [(15, 12), (16, 14), (15, 16)], C_GP)
    # Golden cage bars
    for bx in (10, 15, 21):
        px_rect(d, bx, 10, bx, 21, C_GM)
    px_rect(d, 10, 15, 21, 15, C_GD)
    # Base pedestal
    px_rect(d, 9, 22, 22, 24, C_GD)
    px_rect(d, 10, 22, 21, 23, C_GM)
    px_rect(d, 12, 25, 19, 26, C_VD)
    # Ethereal violet-cyan soul wisp drifting past veil
    px_set(img, [(6, 13), (7, 12), (7, 14), (6, 15)], C_CM)
    px_set(img, [(5, 14), (24, 10), (25, 9), (25, 11)], C_CL)
    px_set(img, [(26, 8), (24, 16), (25, 17)], C_VL)
    return finalize_icon(img, C_CM)


def draw_18_echoing_chest() -> Image.Image:
    """Opened ornate gold-violet chest projecting twin echoing relic projections."""
    img = new_icon()
    d = ImageDraw.Draw(img)
    # Echoing ghostly projections rising above lid
    px_rect(d, 9, 5, 13, 9, C_VL)
    px_rect(d, 10, 6, 12, 8, C_VP)
    px_rect(d, 18, 4, 22, 8, C_CM)
    px_rect(d, 19, 5, 21, 7, C_CL)
    px_set(img, [(15, 7), (16, 7), (15, 8), (16, 8)], C_GP)
    # Lid tilted open at back
    d.polygon([(6, 10), (25, 10), (23, 15), (8, 15)], fill=C_VD)
    px_rect(d, 7, 10, 24, 11, C_GM)
    px_rect(d, 8, 10, 23, 10, C_GL)
    # Inner radiant gold void
    px_rect(d, 8, 14, 23, 17, C_GL)
    px_rect(d, 10, 14, 21, 16, C_GP)
    # Chest base box
    px_rect(d, 6, 17, 25, 25, C_VD)
    px_rect(d, 8, 18, 23, 24, C_VM)
    # Gold corner brackets & bands
    px_rect(d, 6, 17, 25, 18, C_GM)
    px_rect(d, 6, 24, 25, 25, C_GD)
    px_rect(d, 6, 17, 7, 25, C_GD)
    px_rect(d, 24, 17, 25, 25, C_GD)
    px_rect(d, 14, 17, 17, 22, C_GL)
    px_rect(d, 15, 19, 16, 21, C_OUT)
    px_set(img, [(15, 18), (16, 18)], C_GP)
    return finalize_icon(img, C_VL)


def draw_20_philosophers_crucible() -> Image.Image:
    """Alchemical golden-violet crucible radiating molten gold transmutation glow."""
    img = new_icon()
    d = ImageDraw.Draw(img)
    # Rising alchemical vapor & golden ember diamond
    d.polygon([(16, 3), (19, 6), (16, 9), (13, 6)], fill=C_GL)
    px_set(img, [(16, 5), (16, 6), (15, 6), (17, 6)], C_GP)
    px_set(img, [(11, 7), (12, 6), (20, 7), (21, 6)], C_VL)
    # Crucible side handles
    px_rect(d, 5, 14, 7, 17, C_GM)
    px_rect(d, 24, 14, 26, 17, C_GM)
    # Wide vessel mouth glowing with molten gold
    d.ellipse([8, 10, 23, 15], fill=C_GM)
    d.ellipse([10, 11, 21, 14], fill=C_GP)
    # Round furnace belly
    d.ellipse([7, 12, 24, 26], fill=C_VD)
    d.ellipse([9, 14, 22, 24], fill=C_VM)
    # Molten alchemy emblem core
    d.polygon([(16, 16), (20, 21), (12, 21)], fill=C_GM)
    d.polygon([(16, 17), (18, 20), (14, 20)], fill=C_GP)
    # Gold collar band and sturdy iron-gold feet
    px_rect(d, 8, 13, 23, 14, C_GL)
    px_rect(d, 9, 25, 12, 27, C_GD)
    px_rect(d, 19, 25, 22, 27, C_GD)
    # Subtle crimson philosopher stone dot at base
    px_set(img, [(15, 22), (16, 22), (15, 23), (16, 23)], C_RL)
    return finalize_icon(img, C_GL)


def draw_28_shattered_sanctity() -> Image.Image:
    """Shattered radiant holy card / halo split by golden-violet fracture light."""
    img = new_icon()
    d = ImageDraw.Draw(img)
    # Outer broken golden halo ring
    d.arc([4, 4, 27, 27], 15, 145, fill=C_GL, width=2)
    d.arc([4, 4, 27, 27], 195, 325, fill=C_GM, width=2)
    # Left holy shard
    d.polygon([(8, 8), (15, 7), (13, 14), (16, 18), (13, 24), (8, 22)], fill=C_WH)
    d.polygon([(9, 9), (14, 8), (12, 14), (9, 14)], fill=C_GP)
    # Right holy shard slightly offset outward
    d.polygon([(18, 7), (24, 9), (24, 22), (17, 24), (19, 17), (16, 13)], fill=C_SL)
    d.polygon([(19, 8), (23, 10), (23, 15), (18, 13)], fill=C_WH)
    # Cross emblem split across the crack
    px_rect(d, 11, 13, 12, 20, C_GM)
    px_rect(d, 9, 15, 13, 16, C_GL)
    px_rect(d, 19, 14, 20, 20, C_GM)
    px_rect(d, 18, 15, 22, 16, C_GL)
    # Radiant violet-gold fracture lightning through the gap
    d.line([(16, 6), (14, 14), (17, 17), (14, 25)], fill=C_VL, width=1)
    px_set(img, [(15, 11), (16, 15), (15, 19), (16, 22)], C_GP)
    # Floating tiny golden shards
    px_set(img, [(5, 12), (6, 11), (26, 16), (27, 17), (16, 3), (17, 27)], C_GL)
    return finalize_icon(img, C_VL)


# ---------------------------------------------------------------------------
# Distinct thematic Q5 emblems for the remaining 28 relics
# ---------------------------------------------------------------------------

def draw_03_loaded_signet() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([7, 10, 24, 26], outline=C_GM, width=4)
    d.ellipse([8, 11, 23, 25], outline=C_GL, width=2)
    d.polygon([(16, 5), (21, 9), (16, 14), (11, 9)], fill=C_VM)
    d.polygon([(16, 6), (19, 9), (16, 12), (13, 9)], fill=C_GL)
    px_set(img, [(16, 9)], C_GP)
    return finalize_icon(img, C_GL)


def draw_04_thirty_pieces() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    for cx, cy, col in ((11, 18, C_SM), (20, 18, C_SM), (15, 11, C_SL)):
        d.ellipse([cx - 6, cy - 6, cx + 6, cy + 6], fill=C_SD)
        d.ellipse([cx - 5, cy - 5, cx + 5, cy + 5], fill=col)
        d.ellipse([cx - 3, cy - 3, cx + 3, cy + 3], fill=C_GM if cy == 11 else C_VM)
    px_rect(d, 14, 22, 17, 26, C_RD)
    px_set(img, [(15, 24), (16, 23)], C_RL)
    return finalize_icon(img, C_SL)


def draw_05_crown_asphyxia() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.polygon([(6, 22), (7, 11), (12, 15), (16, 7), (20, 15), (25, 11), (26, 22)], fill=C_CD)
    d.polygon([(8, 21), (8, 13), (12, 16), (16, 9), (20, 16), (24, 13), (24, 21)], fill=C_CM)
    px_rect(d, 7, 20, 25, 22, C_GM)
    px_rect(d, 14, 15, 17, 18, C_CL)
    px_set(img, [(16, 6), (7, 10), (25, 10)], C_GP)
    return finalize_icon(img, C_CM)


def draw_06_core_forbidden() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([8, 9, 23, 25], fill=C_RD)
    d.ellipse([10, 11, 21, 23], fill=C_RM)
    px_rect(d, 15, 5, 16, 10, C_BD)
    d.polygon([(16, 8), (22, 5), (20, 10)], fill=C_VL)
    d.ellipse([13, 14, 18, 19], fill=C_GL)
    px_set(img, [(15, 16), (16, 16)], C_GP)
    return finalize_icon(img, C_RL)


def draw_07_pillars_gaza() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    px_rect(d, 8, 7, 14, 24, C_SM)
    px_rect(d, 7, 7, 15, 9, C_GL)
    px_rect(d, 7, 23, 15, 25, C_GM)
    d.polygon([(18, 12), (24, 10), (25, 24), (17, 24)], fill=C_SD)
    px_rect(d, 17, 23, 25, 25, C_GM)
    d.line([(10, 12), (12, 16), (9, 20)], fill=C_RL)
    px_set(img, [(16, 15), (17, 14), (16, 17)], C_GP)
    return finalize_icon(img, C_RL)


def draw_08_wings_gehenna() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.polygon([(15, 14), (6, 7), (5, 15), (9, 20), (14, 24)], fill=C_VD)
    d.polygon([(17, 14), (26, 7), (27, 15), (23, 20), (18, 24)], fill=C_VD)
    d.polygon([(14, 15), (8, 10), (8, 16), (13, 21)], fill=C_RM)
    d.polygon([(18, 15), (24, 10), (24, 16), (19, 21)], fill=C_RM)
    px_rect(d, 15, 10, 16, 22, C_GL)
    px_set(img, [(15, 9), (16, 9), (15, 15), (16, 15)], C_GP)
    return finalize_icon(img, C_RL)


def draw_09_shroud_rebirth() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.polygon([(10, 6), (22, 6), (25, 18), (21, 26), (11, 26), (7, 18)], fill=C_SL)
    d.polygon([(12, 8), (20, 8), (22, 17), (19, 24), (13, 24), (10, 17)], fill=C_WH)
    d.line([(9, 13), (23, 11)], fill=C_SM)
    d.line([(9, 19), (23, 21)], fill=C_VM)
    d.ellipse([13, 12, 19, 18], fill=C_GL)
    px_set(img, [(16, 14), (16, 15), (15, 15), (17, 15)], C_GP)
    return finalize_icon(img, C_GL)


def draw_10_prime_seed() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([7, 7, 24, 24], fill=C_VD)
    for y in range(9, 23, 3):
        px_rect(d, 10, y, 21, y + 1, C_VM)
    px_rect(d, 12, 10, 13, 21, C_GL)
    px_rect(d, 18, 10, 19, 21, C_CM)
    px_rect(d, 14, 14, 17, 17, C_GP)
    return finalize_icon(img, C_CM)


def draw_12_primeval_womb() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([8, 10, 23, 25], fill=C_RD)
    d.ellipse([10, 12, 21, 23], fill=C_VM)
    d.polygon([(10, 12), (7, 6), (13, 10)], fill=C_GM)
    d.polygon([(22, 12), (25, 6), (19, 10)], fill=C_GM)
    d.ellipse([13, 15, 18, 20], fill=C_RL)
    px_set(img, [(15, 17), (16, 17)], C_GP)
    return finalize_icon(img, C_RL)


def draw_13_midas_vault() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    px_rect(d, 6, 8, 25, 24, C_GD)
    px_rect(d, 8, 10, 23, 22, C_GM)
    d.ellipse([11, 11, 20, 20], fill=C_GL)
    px_rect(d, 15, 13, 16, 18, C_GD)
    px_rect(d, 13, 15, 18, 16, C_GD)
    px_rect(d, 8, 6, 23, 7, C_GP)
    return finalize_icon(img, C_GL)


def draw_14_singularity_core() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([5, 11, 26, 20], outline=C_GL, width=2)
    d.ellipse([7, 7, 24, 24], outline=C_VL, width=2)
    d.ellipse([10, 10, 21, 21], fill=C_OUT)
    d.arc([9, 9, 22, 22], 200, 350, fill=C_GP, width=1)
    return finalize_icon(img, C_VL)


def draw_15_marrow_resonance() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.line([(8, 23), (23, 8)], fill=C_SL, width=3)
    d.ellipse([6, 20, 11, 25], fill=C_WH)
    d.ellipse([20, 6, 25, 11], fill=C_WH)
    d.ellipse([11, 11, 20, 20], outline=C_CM, width=2)
    px_set(img, [(15, 15), (16, 15), (15, 16), (16, 16)], C_GL)
    return finalize_icon(img, C_CM)


def draw_16_codex_seraphim() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.polygon([(5, 11), (15, 13), (15, 24), (5, 22)], fill=C_WH)
    d.polygon([(27, 11), (17, 13), (17, 24), (27, 22)], fill=C_SL)
    px_rect(d, 15, 12, 16, 25, C_GM)
    d.polygon([(16, 4), (19, 9), (16, 12), (13, 9)], fill=C_GL)
    px_set(img, [(16, 7), (16, 8)], C_GP)
    return finalize_icon(img, C_GL)


def draw_17_twinbound_knot() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([5, 10, 16, 21], outline=C_GL, width=3)
    d.ellipse([15, 10, 26, 21], outline=C_VL, width=3)
    px_rect(d, 14, 13, 17, 18, C_GP)
    return finalize_icon(img, C_GL)


def draw_19_ardours_embrace() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([7, 9, 16, 18], fill=C_RM)
    d.ellipse([15, 9, 24, 18], fill=C_RM)
    d.polygon([(8, 15), (23, 15), (16, 25)], fill=C_RM)
    d.ellipse([10, 11, 14, 14], fill=C_RL)
    d.arc([5, 7, 26, 26], 200, 340, fill=C_GL, width=2)
    return finalize_icon(img, C_RL)


def draw_21_nightfall_verdict() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.polygon([(9, 24), (23, 6), (25, 9), (14, 24)], fill=C_VD)
    d.polygon([(12, 23), (22, 9), (24, 10), (14, 23)], fill=C_VL)
    d.line([(8, 16), (24, 16)], fill=C_GL, width=2)
    px_rect(d, 7, 20, 12, 22, C_GM)
    return finalize_icon(img, C_VL)


def draw_22_elemental_cesspool() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.polygon([(12, 7), (19, 7), (20, 12), (25, 22), (22, 25), (9, 25), (6, 22), (11, 12)], fill=C_ED)
    d.ellipse([9, 16, 22, 23], fill=C_EM)
    px_rect(d, 11, 6, 20, 8, C_GM)
    px_set(img, [(12, 18), (18, 19), (15, 11), (16, 4)], C_GL)
    px_set(img, [(19, 5), (13, 3)], C_VL)
    return finalize_icon(img, C_EM)


def draw_23_crimson_brood() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([8, 10, 23, 25], fill=C_RD)
    d.ellipse([10, 12, 21, 23], fill=C_RM)
    d.polygon([(9, 11), (11, 6), (14, 10), (16, 5), (18, 10), (21, 6), (23, 11)], fill=C_GL)
    d.ellipse([12, 15, 15, 18], fill=C_SL)
    return finalize_icon(img, C_RL)


def draw_24_berserkers_jawbone() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.arc([7, 9, 24, 24], 20, 165, fill=C_WH, width=5)
    for tx in (10, 13, 16, 19, 22):
        px_rect(d, tx - 1, 12, tx, 15, C_SL)
    d.line([(6, 24), (25, 7)], fill=C_RL, width=2)
    return finalize_icon(img, C_RL)


def draw_25_covenant_hemoptysis() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.line([(7, 22), (16, 14), (24, 6)], fill=C_RM, width=3)
    d.line([(16, 14), (25, 16)], fill=C_RL, width=2)
    d.line([(16, 14), (17, 25)], fill=C_VL, width=2)
    d.ellipse([5, 20, 10, 25], fill=C_GL)
    return finalize_icon(img, C_RL)


def draw_26_hourglass_duality() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    px_rect(d, 9, 6, 22, 8, C_GM)
    px_rect(d, 9, 23, 22, 25, C_GM)
    d.polygon([(10, 8), (21, 8), (16, 15)], fill=C_CL)
    d.polygon([(16, 16), (21, 23), (10, 23)], fill=C_VL)
    px_set(img, [(15, 15), (16, 15), (15, 16), (16, 16), (16, 19)], C_GP)
    return finalize_icon(img, C_VL)


def draw_27_glitch_kernel() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    px_rect(d, 8, 8, 22, 22, C_VD)
    px_rect(d, 6, 10, 16, 14, C_PK)
    px_rect(d, 14, 15, 25, 19, C_CM)
    px_rect(d, 10, 19, 20, 23, C_GL)
    px_rect(d, 12, 12, 18, 17, C_GP)
    return finalize_icon(img, C_PK)


def draw_29_umbilical_scourge() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.arc([6, 6, 22, 19], 180, 350, fill=C_RM, width=3)
    d.arc([10, 11, 25, 25], 0, 175, fill=C_VM, width=3)
    px_rect(d, 6, 17, 10, 24, C_GM)
    px_set(img, [(25, 12), (26, 11), (26, 13)], C_GL)
    return finalize_icon(img, C_RL)


def draw_30_sovereign_black_card() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.polygon([(5, 11), (24, 7), (27, 20), (8, 24)], fill=C_BK)
    d.line([(5, 11), (24, 7), (27, 20), (8, 24), (5, 11)], fill=C_GL, width=1)
    d.line([(6, 15), (25, 11)], fill=C_VM, width=2)
    px_rect(d, 11, 16, 14, 19, C_GL)
    return finalize_icon(img, C_GL)


def draw_31_plague_abyss() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([11, 11, 21, 21], fill=C_BK)
    d.polygon([(12, 12), (5, 8), (7, 16)], fill=C_RL)
    d.polygon([(20, 12), (27, 8), (25, 16)], fill=C_RL)
    px_set(img, [(14, 13), (18, 13)], C_GL)
    d.arc([5, 5, 26, 26], 40, 140, fill=C_VL, width=1)
    return finalize_icon(img, C_VL)


def draw_32_meteoric_ossuary() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.polygon([(24, 6), (17, 11), (11, 20), (15, 22)], fill=C_GL)
    d.ellipse([8, 14, 20, 25], fill=C_WH)
    px_rect(d, 11, 18, 13, 20, C_OUT)
    px_rect(d, 15, 18, 17, 20, C_OUT)
    px_set(img, [(25, 5), (26, 6), (20, 7)], C_RL)
    return finalize_icon(img, C_GL)


def draw_33_seal_solomon() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([5, 5, 26, 26], outline=C_GM, width=2)
    d.polygon([(16, 7), (23, 20), (9, 20)], outline=C_GL)
    d.polygon([(16, 24), (23, 11), (9, 11)], outline=C_VL)
    d.ellipse([13, 13, 18, 18], fill=C_GP)
    return finalize_icon(img, C_GL)


def draw_34_chains_reckoning() -> Image.Image:
    img = new_icon()
    d = ImageDraw.Draw(img)
    d.ellipse([6, 17, 15, 25], outline=C_SM, width=2)
    d.ellipse([11, 12, 20, 20], outline=C_GL, width=2)
    d.ellipse([16, 7, 25, 15], outline=C_SM, width=2)
    d.line([(6, 24), (24, 6)], fill=C_RL, width=1)
    px_set(img, [(24, 6), (25, 6), (24, 7)], C_GP)
    return finalize_icon(img, C_RL)


DRAWERS = {
    1: draw_01_genesis_die,
    2: draw_02_chalice_of_overflow,
    3: draw_03_loaded_signet,
    4: draw_04_thirty_pieces,
    5: draw_05_crown_asphyxia,
    6: draw_06_core_forbidden,
    7: draw_07_pillars_gaza,
    8: draw_08_wings_gehenna,
    9: draw_09_shroud_rebirth,
    10: draw_10_prime_seed,
    11: draw_11_lantern_of_the_beyond,
    12: draw_12_primeval_womb,
    13: draw_13_midas_vault,
    14: draw_14_singularity_core,
    15: draw_15_marrow_resonance,
    16: draw_16_codex_seraphim,
    17: draw_17_twinbound_knot,
    18: draw_18_echoing_chest,
    19: draw_19_ardours_embrace,
    20: draw_20_philosophers_crucible,
    21: draw_21_nightfall_verdict,
    22: draw_22_elemental_cesspool,
    23: draw_23_crimson_brood,
    24: draw_24_berserkers_jawbone,
    25: draw_25_covenant_hemoptysis,
    26: draw_26_hourglass_duality,
    27: draw_27_glitch_kernel,
    28: draw_28_shattered_sanctity,
    29: draw_29_umbilical_scourge,
    30: draw_30_sovereign_black_card,
    31: draw_31_plague_abyss,
    32: draw_32_meteoric_ossuary,
    33: draw_33_seal_solomon,
    34: draw_34_chains_reckoning,
}


# ---------------------------------------------------------------------------
# Effects, UI Badge, and Giantbook spritesheets + ANM2 definitions
# ---------------------------------------------------------------------------

def generate_aura_assets() -> None:
    """256x80 sheet: row 0 = 4x 64x64 dual gold-violet halo frames; row 1 = 4x 16x16 starlight frames."""
    sheet = Image.new("RGBA", (256, 80), C_NONE)
    for frame in range(4):
        tile = Image.new("RGBA", (64, 64), C_NONE)
        d = ImageDraw.Draw(tile)
        phase = frame * math.pi / 2.0
        # Outer violet halo arcs
        for seg in range(4):
            start = (frame * 22 + seg * 90) % 360
            d.arc([4, 4, 59, 59], start, start + 56, fill=(176, 108, 255, 200), width=2)
        # Inner rotating golden ring
        for seg in range(4):
            start = (-frame * 28 + seg * 90 + 25) % 360
            d.arc([11, 11, 52, 52], start, start + 62, fill=(255, 222, 102, 220), width=2)
        # Soft radial haze between rings
        px = tile.load()
        for y in range(64):
            for x in range(64):
                dist = math.sqrt((x - 31.5) ** 2 + (y - 31.5) ** 2)
                if 19.0 <= dist <= 29.0 and px[x, y][3] == 0:
                    a = int(32 * (1.0 - abs(dist - 24.0) / 5.5))
                    if a > 0:
                        px[x, y] = (236, 198, 255, a)
        # 4 orbiting starlight nodes
        for k in range(4):
            ang = phase + k * math.pi / 2.0
            rx = int(round(31.5 + 24 * math.cos(ang)))
            ry = int(round(31.5 + 24 * math.sin(ang)))
            col = C_GP if k % 2 == 0 else C_VP
            d.ellipse([rx - 2, ry - 2, rx + 2, ry + 2], fill=col)
        sheet.paste(tile, (frame * 64, 0))

    # Row 1: 4 frames of 16x16 rising starlight sparkles
    for frame in range(4):
        sp = Image.new("RGBA", (16, 16), C_NONE)
        d = ImageDraw.Draw(sp)
        rad = 2 + (frame % 3)
        outer = (255, 224, 110, 235) if frame % 2 == 0 else (206, 146, 255, 235)
        d.polygon([(8, 8 - rad - 1), (8 + rad + 1, 8), (8, 8 + rad + 1), (8 - rad - 1, 8)], fill=outer)
        d.polygon([(8, 8 - max(1, rad - 1)), (8 + max(1, rad - 1), 8), (8, 8 + max(1, rad - 1)), (8 - max(1, rad - 1), 8)], fill=C_GP)
        sheet.paste(sp, (frame * 16, 64))

    sheet.save(EFFECTS_DIR / "apex_q5_aura.png")

    idle_frames = "\n".join(
        f'          <Frame XPosition="0" YPosition="0" XPivot="32" YPivot="32" XCrop="{i * 64}" YCrop="0" '
        f'Width="64" Height="64" XScale="100" YScale="100" Delay="3" Visible="true" '
        f'RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="220" '
        f'RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="true"/>'
        for i in range(4)
    )
    star_frames = "\n".join(
        f'          <Frame XPosition="0" YPosition="0" XPivot="8" YPivot="8" XCrop="{i * 16}" YCrop="64" '
        f'Width="16" Height="16" XScale="100" YScale="100" Delay="3" Visible="true" '
        f'RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" '
        f'RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>'
        for i in range(4)
    )
    anm2 = f"""<?xml version="1.0" encoding="UTF-8"?>
<AnimatedActor>
  <Info CreatedBy="ApexRelics" CreatedOn="2026-12-27" Version="1" Fps="30"/>
  <Content>
    <Spritesheets>
      <Spritesheet Path="apex_q5_aura.png" Id="0"/>
    </Spritesheets>
    <Layers>
      <Layer Name="Main" Id="0" SpritesheetId="0"/>
    </Layers>
    <Nulls/>
    <Events/>
  </Content>
  <Animations DefaultAnimation="Idle">
    <Animation Name="Idle" FrameNum="12" Loop="true">
      <RootAnimation>
        <Frame XPosition="0" YPosition="0" XScale="100" YScale="100" Delay="12" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>
      </RootAnimation>
      <LayerAnimations>
        <LayerAnimation LayerId="0" Visible="true">
{idle_frames}
        </LayerAnimation>
      </LayerAnimations>
      <NullAnimations/>
      <Triggers/>
    </Animation>
    <Animation Name="Particle" FrameNum="12" Loop="true">
      <RootAnimation>
        <Frame XPosition="0" YPosition="0" XScale="100" YScale="100" Delay="12" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>
      </RootAnimation>
      <LayerAnimations>
        <LayerAnimation LayerId="0" Visible="true">
{star_frames}
        </LayerAnimation>
      </LayerAnimations>
      <NullAnimations/>
      <Triggers/>
    </Animation>
  </Animations>
</AnimatedActor>
"""
    (EFFECTS_DIR / "apex_q5_aura.anm2").write_text(anm2, encoding="utf-8")


def generate_altar_base_assets() -> None:
    """256x48 sheet: 4 frames of 64x48 elliptical gold-violet ritual altar sigil."""
    sheet = Image.new("RGBA", (256, 48), C_NONE)
    for frame in range(4):
        tile = Image.new("RGBA", (64, 48), C_NONE)
        d = ImageDraw.Draw(tile)
        pulse = 180 + (frame % 2) * 45
        d.ellipse([4, 8, 59, 41], fill=(54, 24, 92, 165), outline=(235, 184, 54, 240), width=2)
        d.ellipse([10, 12, 53, 37], fill=(32, 14, 56, 120), outline=(184, 118, 255, pulse), width=2)
        d.ellipse([18, 17, 45, 32], fill=(0, 0, 0, 0), outline=(255, 232, 134, 200), width=1)
        # 8 ritual sigil ticks around outer rim
        for k in range(8):
            ang = k * (math.pi / 4.0) + frame * 0.12
            x0 = int(round(31.5 + 20 * math.cos(ang)))
            y0 = int(round(24.5 + 11 * math.sin(ang)))
            x1 = int(round(31.5 + 26 * math.cos(ang)))
            y1 = int(round(24.5 + 15 * math.sin(ang)))
            d.line([(x0, y0), (x1, y1)], fill=C_GP if k % 2 == 0 else C_VL, width=1)
        sheet.paste(tile, (frame * 64, 0))
    sheet.save(EFFECTS_DIR / "apex_altar_base.png")

    frames_xml = "\n".join(
        f'          <Frame XPosition="0" YPosition="0" XPivot="32" YPivot="24" XCrop="{i * 64}" YCrop="0" '
        f'Width="64" Height="48" XScale="100" YScale="100" Delay="4" Visible="true" '
        f'RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" '
        f'RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>'
        for i in range(4)
    )
    anm2 = f"""<?xml version="1.0" encoding="UTF-8"?>
<AnimatedActor>
  <Info CreatedBy="ApexRelics" CreatedOn="2026-12-27" Version="1" Fps="30"/>
  <Content>
    <Spritesheets>
      <Spritesheet Path="apex_altar_base.png" Id="0"/>
    </Spritesheets>
    <Layers>
      <Layer Name="Main" Id="0" SpritesheetId="0"/>
    </Layers>
    <Nulls/>
    <Events/>
  </Content>
  <Animations DefaultAnimation="Idle">
    <Animation Name="Idle" FrameNum="16" Loop="true">
      <RootAnimation>
        <Frame XPosition="0" YPosition="0" XScale="100" YScale="100" Delay="16" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>
      </RootAnimation>
      <LayerAnimations>
        <LayerAnimation LayerId="0" Visible="true">
{frames_xml}
        </LayerAnimation>
      </LayerAnimations>
      <NullAnimations/>
      <Triggers/>
    </Animation>
  </Animations>
</AnimatedActor>
"""
    (EFFECTS_DIR / "apex_altar_base.anm2").write_text(anm2, encoding="utf-8")


def generate_q5_badge_assets() -> None:
    """Crisp 10x10 Quality 5 shield matching EID Quality0-4 geometry and top-left pivot."""
    img = Image.new("RGBA", (10, 10), C_NONE)
    palette = {
        ".": (0, 0, 0, 0),
        ":": (9, 0, 1, 255),        # Exact EID Quality0-4 dark outline & digit ink
        "#": (255, 224, 130, 255),  # Radiant golden top bevel highlight
        "@": (255, 86, 94, 255),    # Luminous mythic crimson shield body
        "*": (194, 24, 58, 255),    # Deep ruby bottom bevel & digit drop-shadow
    }
    rows = [
        "..........",
        ".:::::::..",
        ":#######:.",
        ":#@:::@#:.",
        ":@@:*@@@:.",
        ":@@:::@@:.",
        ":*@@*:@*:.",
        ".:*:::*:..",
        "..:***:...",
        "...:::....",
    ]
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            img.putpixel((x, y), palette[ch])
    img.save(UI_DIR / "apex_q5_badge.png")

    anm2 = """<?xml version="1.0" encoding="UTF-8"?>
<AnimatedActor>
  <Info CreatedBy="ApexRelics" CreatedOn="2026-12-29" Version="1" Fps="30"/>
  <Content>
    <Spritesheets>
      <Spritesheet Path="apex_q5_badge.png" Id="0"/>
    </Spritesheets>
    <Layers>
      <Layer Name="Main" Id="0" SpritesheetId="0"/>
    </Layers>
    <Nulls/>
    <Events/>
  </Content>
  <Animations DefaultAnimation="Idle">
    <Animation Name="Idle" FrameNum="1" Loop="true">
      <RootAnimation>
        <Frame XPosition="0" YPosition="0" XScale="100" YScale="100" Delay="1" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>
      </RootAnimation>
      <LayerAnimations>
        <LayerAnimation LayerId="0" Visible="true">
          <Frame XPosition="0" YPosition="0" XPivot="0" YPivot="0" XCrop="0" YCrop="0" Width="10" Height="10" XScale="100" YScale="100" Delay="1" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>
        </LayerAnimation>
      </LayerAnimations>
      <NullAnimations/>
      <Triggers/>
    </Animation>
  </Animations>
</AnimatedActor>
"""
    (UI_DIR / "apex_q5_badge.anm2").write_text(anm2, encoding="utf-8")


def generate_giantbook_assets() -> None:
    """256x256 dramatic Q5 awakening emblem + Appear ANM2 matching content/giantbook.xml."""
    img = Image.new("RGBA", (256, 256), C_NONE)
    d = ImageDraw.Draw(img)
    cx, cy = 128, 128

    # Soft radiant backdrop aura
    for r in range(118, 28, -4):
        frac = (118 - r) / 90.0
        col = (98, 42, 168, int(20 + 68 * frac)) if (r // 8) % 2 == 0 else (238, 184, 52, int(14 + 42 * frac))
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)

    # 12 alternating gold & violet sunburst rays
    for i in range(12):
        ang = i * (math.pi / 6.0)
        spread = 0.08 if i % 2 == 0 else 0.05
        length = 122 if i % 2 == 0 else 102
        p1 = (cx + math.cos(ang - spread) * 28, cy + math.sin(ang - spread) * 28)
        p2 = (cx + math.cos(ang) * length, cy + math.sin(ang) * length)
        p3 = (cx + math.cos(ang + spread) * 28, cy + math.sin(ang + spread) * 28)
        ray_col = (255, 224, 108, 230) if i % 2 == 0 else (188, 122, 255, 210)
        d.polygon([p1, p2, p3], fill=ray_col)

    # Double ornate halo rings
    d.ellipse([36, 36, 220, 220], outline=C_OUT, width=10)
    d.ellipse([38, 38, 218, 218], outline=C_GM, width=6)
    d.ellipse([40, 40, 216, 216], outline=C_GL, width=2)
    d.ellipse([54, 54, 202, 202], outline=C_VD, width=8)
    d.ellipse([56, 56, 200, 200], outline=C_VL, width=4)

    # Inner dark-violet medallion disc
    d.ellipse([66, 66, 190, 190], fill=C_OUT)
    d.ellipse([70, 70, 186, 186], fill=C_VD)
    d.ellipse([80, 80, 176, 176], fill=C_VM)

    # Central 8-point celestial star crest
    star_pts = []
    for i in range(16):
        ang = i * (math.pi / 8.0) - math.pi / 2.0
        r = 66 if i % 2 == 0 else 28
        star_pts.append((cx + math.cos(ang) * r, cy + math.sin(ang) * r))
    d.polygon(star_pts, fill=C_GM, outline=C_OUT)

    inner_pts = []
    for i in range(16):
        ang = i * (math.pi / 8.0) - math.pi / 2.0
        r = 52 if i % 2 == 0 else 20
        inner_pts.append((cx + math.cos(ang) * r, cy + math.sin(ang) * r))
    d.polygon(inner_pts, fill=C_GL)

    # Floating crown silhouette inside star
    crown = [(98, 144), (96, 108), (112, 124), (128, 98), (144, 124), (160, 108), (158, 144)]
    d.polygon(crown, fill=C_GP, outline=C_OUT)
    d.ellipse([120, 126, 136, 142], fill=C_VL, outline=C_OUT)
    d.ellipse([124, 129, 130, 135], fill=C_VP)

    # Cardinal halo gems
    for gx, gy in ((128, 38), (218, 128), (128, 218), (38, 128)):
        d.polygon([(gx, gy - 10), (gx + 10, gy), (gx, gy + 10), (gx - 10, gy)], fill=C_GP, outline=C_OUT)
        d.polygon([(gx, gy - 5), (gx + 5, gy), (gx, gy + 5), (gx - 5, gy)], fill=C_VL)

    img.save(GIANTBOOK_DIR / "apex_awaken.png")

    anm2 = """<?xml version="1.0" encoding="UTF-8"?>
<AnimatedActor>
  <Info CreatedBy="ApexRelics" CreatedOn="2026-12-27" Version="1" Fps="30"/>
  <Content>
    <Spritesheets>
      <Spritesheet Path="apex_awaken.png" Id="0"/>
    </Spritesheets>
    <Layers>
      <Layer Name="Main" Id="0" SpritesheetId="0"/>
    </Layers>
    <Nulls/>
    <Events/>
  </Content>
  <Animations DefaultAnimation="Appear">
    <Animation Name="Appear" FrameNum="45" Loop="false">
      <RootAnimation>
        <Frame XPosition="0" YPosition="0" XScale="100" YScale="100" Delay="45" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>
      </RootAnimation>
      <LayerAnimations>
        <LayerAnimation LayerId="0" Visible="true">
          <Frame XPosition="0" YPosition="0" XPivot="128" YPivot="128" XCrop="0" YCrop="0" Width="256" Height="256" XScale="35" YScale="35" Delay="6" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="40" RedOffset="40" GreenOffset="20" BlueOffset="60" Rotation="-18" Interpolated="true"/>
          <Frame XPosition="0" YPosition="0" XPivot="128" YPivot="128" XCrop="0" YCrop="0" Width="256" Height="256" XScale="112" YScale="112" Delay="6" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="20" GreenOffset="15" BlueOffset="20" Rotation="4" Interpolated="true"/>
          <Frame XPosition="0" YPosition="0" XPivot="128" YPivot="128" XCrop="0" YCrop="0" Width="256" Height="256" XScale="100" YScale="100" Delay="21" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="true"/>
          <Frame XPosition="0" YPosition="0" XPivot="128" YPivot="128" XCrop="0" YCrop="0" Width="256" Height="256" XScale="118" YScale="118" Delay="12" Visible="true" RedTint="255" GreenTint="235" BlueTint="255" AlphaTint="0" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="10" Interpolated="true"/>
        </LayerAnimation>
      </LayerAnimations>
      <NullAnimations/>
      <Triggers/>
    </Animation>
  </Animations>
</AnimatedActor>
"""
    (GIANTBOOK_DIR / "apex_awaken.anm2").write_text(anm2, encoding="utf-8")


# ---------------------------------------------------------------------------
# Synthesized 16-bit PCM WAV chimes
# ---------------------------------------------------------------------------

def write_wav(path: Path, samples: list[float], sample_rate: int = 44100) -> None:
    peak = max((abs(s) for s in samples), default=1.0) or 1.0
    scale = 0.82 / peak
    pcm = bytearray()
    for s in samples:
        val = max(-32767, min(32767, int(round(s * scale * 32767))))
        pcm.extend(struct.pack("<h", val))
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(bytes(pcm))


def generate_sfx_assets() -> None:
    sr = 44100

    # Awakening celestial arpeggio chord (D major shimmer with warm bass octave)
    dur_awaken = 1.35
    n_awaken = int(sr * dur_awaken)
    notes = [
        (0.00, 293.66, 0.32, 2.2),   # D4 warmth
        (0.00, 587.33, 0.45, 2.5),   # D5
        (0.09, 739.99, 0.42, 2.7),   # F#5
        (0.18, 880.00, 0.44, 2.8),   # A5
        (0.28, 1174.66, 0.50, 3.0),  # D6 shimmer
    ]
    buf = [0.0] * n_awaken
    for i in range(n_awaken):
        t = i / sr
        sample = 0.0
        for start, freq, amp, decay in notes:
            dt = t - start
            if dt >= 0.0:
                attack = min(1.0, dt / 0.012)
                env = attack * math.exp(-decay * dt)
                sample += amp * env * (
                    0.70 * math.sin(2.0 * math.pi * freq * dt)
                    + 0.22 * math.sin(2.0 * math.pi * freq * 2.0 * dt)
                    + 0.08 * math.sin(2.0 * math.pi * freq * 3.0 * dt)
                )
        # Gentle tail fade-out to prevent click
        if t > dur_awaken - 0.08:
            sample *= max(0.0, (dur_awaken - t) / 0.08)
        buf[i] = sample
    write_wav(SFX_DIR / "apex_awaken.wav", buf, sr)

    # Altar payment ritual bell chime (deep gold-bronze interval A3 -> E4 -> A4)
    dur_pay = 0.72
    n_pay = int(sr * dur_pay)
    bell_notes = [
        (0.00, 220.00, 0.50, 4.2),
        (0.05, 329.63, 0.40, 4.8),
        (0.10, 440.00, 0.36, 5.2),
    ]
    pay_buf = [0.0] * n_pay
    for i in range(n_pay):
        t = i / sr
        sample = 0.0
        for start, freq, amp, decay in bell_notes:
            dt = t - start
            if dt >= 0.0:
                attack = min(1.0, dt / 0.006)
                env = attack * math.exp(-decay * dt)
                sample += amp * env * (
                    0.68 * math.sin(2.0 * math.pi * freq * dt)
                    + 0.22 * math.sin(2.0 * math.pi * freq * 2.0 * dt)
                    + 0.10 * math.sin(2.0 * math.pi * freq * 2.756 * dt)
                )
        if t > dur_pay - 0.05:
            sample *= max(0.0, (dur_pay - t) / 0.05)
        pay_buf[i] = sample
    write_wav(SFX_DIR / "apex_altar_pay.wav", pay_buf, sr)


def downscale_collectible_to_death_icon(src: Image.Image) -> Image.Image:
    """Convert a 32x32 collectible sprite into a crisp 16x16 Pause/Death/Collection icon."""
    im = src.convert("RGBA")
    px = im.load()
    # Keep connected components >= 12px to drop floating 1-3px corner glints at 16x16 scale.
    visited: set[tuple[int, int]] = set()
    keep: set[tuple[int, int]] = set()
    for y in range(32):
        for x in range(32):
            if px[x, y][3] >= 128 and (x, y) not in visited:
                comp: list[tuple[int, int]] = []
                stack = [(x, y)]
                visited.add((x, y))
                while stack:
                    cx, cy = stack.pop()
                    comp.append((cx, cy))
                    for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)):
                        nx, ny = cx + dx, cy + dy
                        if 0 <= nx < 32 and 0 <= ny < 32 and (nx, ny) not in visited and px[nx, ny][3] >= 128:
                            visited.add((nx, ny))
                            stack.append((nx, ny))
                if len(comp) >= 12:
                    keep.update(comp)

    out = Image.new("RGBA", (16, 16), C_NONE)
    ink = (44, 32, 32, 255)
    for gy in range(16):
        for gx in range(16):
            blk = [
                px[gx * 2 + dx, gy * 2 + dy]
                for dy in range(2)
                for dx in range(2)
                if (gx * 2 + dx, gy * 2 + dy) in keep
            ]
            if len(blk) < 2:
                continue
            fills = [c for c in blk if (0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]) >= 42]
            if fills and len(fills) >= len(blk) / 2:
                best = max(fills, key=lambda c: (max(c[:3]) - min(c[:3])) * 1.2 + (c[0] + c[1] + c[2]) / 3.0)
                out.putpixel((gx, gy), (best[0], best[1], best[2], 255))
            else:
                out.putpixel((gx, gy), ink)

    # Remove tiny 1-2px detached islands in 16x16 output
    op = out.load()
    visited16: set[tuple[int, int]] = set()
    for y in range(16):
        for x in range(16):
            if op[x, y][3] > 0 and (x, y) not in visited16:
                comp16: list[tuple[int, int]] = []
                stack16 = [(x, y)]
                visited16.add((x, y))
                while stack16:
                    cx, cy = stack16.pop()
                    comp16.append((cx, cy))
                    for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)):
                        nx, ny = cx + dx, cy + dy
                        if 0 <= nx < 16 and 0 <= ny < 16 and (nx, ny) not in visited16 and op[nx, ny][3] > 0:
                            visited16.add((nx, ny))
                            stack16.append((nx, ny))
                if len(comp16) <= 2:
                    for cx, cy in comp16:
                        op[cx, cy] = C_NONE

    # Ensure crisp 1px dark parchment-ink contour around colored edges
    to_outline: list[tuple[int, int]] = []
    for y in range(16):
        for x in range(16):
            if op[x, y][3] == 0:
                for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < 16 and 0 <= ny < 16 and op[nx, ny][3] > 0:
                        r, g, b, _ = op[nx, ny]
                        if (r + g + b) / 3.0 >= 50:
                            to_outline.append((x, y))
                            break
    for x, y in to_outline:
        op[x, y] = ink
    return out


def generate_death_items_assets(passives: list[ET.Element] | None = None) -> None:
    """Generate 16x16 spritesheet + ANM2 for Pause Menu ('My Stuff!'), Death Screen, and Collection Page."""
    CONTENT_GFX_DIR.mkdir(parents=True, exist_ok=True)
    if passives is None:
        passives = ET.parse(ITEMS_XML).getroot().findall("passive")
    if len(passives) != 34:
        raise RuntimeError(f"Expected 34 passive entries in {ITEMS_XML}, found {len(passives)}")

    cols = 8
    rows = 5  # 40 slots covers frames 0..34 (128x80 PNG)
    sheet = Image.new("RGBA", (cols * 16, rows * 16), C_NONE)
    frame_lines = [
        '          <Frame XPosition="0" YPosition="0" XPivot="8" YPivot="8" XCrop="0" YCrop="0" Width="16" Height="16" XScale="100" YScale="100" Delay="1" Visible="false" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>'
    ]
    for idx, elem in enumerate(passives, start=1):
        gfx_path = COLLECTIBLES_DIR / elem.attrib["gfx"]
        icon16 = downscale_collectible_to_death_icon(Image.open(gfx_path))
        xc = (idx % cols) * 16
        yc = (idx // cols) * 16
        sheet.paste(icon16, (xc, yc))
        frame_lines.append(
            f'          <Frame XPosition="0" YPosition="0" XPivot="8" YPivot="8" XCrop="{xc}" YCrop="{yc}" Width="16" Height="16" XScale="100" YScale="100" Delay="1" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>'
        )

    sheet.save(CONTENT_GFX_DIR / "apex_death_items.png")

    anm2 = f"""<?xml version="1.0" encoding="UTF-8"?>
<AnimatedActor>
  <Info CreatedBy="ApexRelics" CreatedOn="2026-12-29" Version="1" Fps="30"/>
  <Content>
    <Spritesheets>
      <Spritesheet Path="apex_death_items.png" Id="0"/>
    </Spritesheets>
    <Layers>
      <Layer Name="Items" Id="0" SpritesheetId="0"/>
    </Layers>
    <Nulls/>
    <Events/>
  </Content>
  <Animations DefaultAnimation="icons">
    <Animation Name="icons" FrameNum="35" Loop="false">
      <RootAnimation>
        <Frame XPosition="0" YPosition="0" XScale="100" YScale="100" Delay="35" Visible="true" RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" Rotation="0" Interpolated="false"/>
      </RootAnimation>
      <LayerAnimations>
        <LayerAnimation LayerId="0" Visible="true">
{chr(10).join(frame_lines)}
        </LayerAnimation>
      </LayerAnimations>
      <NullAnimations/>
      <Triggers/>
    </Animation>
  </Animations>
</AnimatedActor>
"""
    (CONTENT_GFX_DIR / "death_items.anm2").write_text(anm2, encoding="utf-8")


def main() -> None:
    for directory in (CONTENT_GFX_DIR, COLLECTIBLES_DIR, EFFECTS_DIR, UI_DIR, GIANTBOOK_DIR, SFX_DIR):
        directory.mkdir(parents=True, exist_ok=True)

    root = ET.parse(ITEMS_XML).getroot()
    passives = root.findall("passive")
    if len(passives) != 34:
        raise RuntimeError(f"Expected 34 passive entries in {ITEMS_XML}, found {len(passives)}")

    for idx, elem in enumerate(passives, start=1):
        gfx = elem.attrib["gfx"]
        drawer = DRAWERS[idx]
        icon = drawer()
        assert icon.size == (32, 32), f"Icon #{idx} produced size {icon.size}"
        icon.save(COLLECTIBLES_DIR / gfx)

    generate_aura_assets()
    generate_altar_base_assets()
    generate_q5_badge_assets()
    generate_death_items_assets(passives)
    generate_giantbook_assets()
    generate_sfx_assets()

    print(
        f"Generated {len(passives)} collectible icons (32x32), "
        "aura/altar/badge/giantbook PNG+ANM2 assets, and 2 WAV SFX files."
    )


if __name__ == "__main__":
    main()
