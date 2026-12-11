"""Builds the M1 concept art: palette board, two duelists, silhouettes, arena,
versus shot and an impact-frame example. Writes PNGs to docs/art/concepts/ and
MagicaVoxel models to docs/art/vox/.

Run from the repo root:  python3 -I docs/art/tools/make_concepts.py
"""
from __future__ import annotations

import math
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageOps

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from voxkit import INK, Grid, Palette, hex_rgb, iso_point, render, write_vox  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT = os.path.join(ROOT, "docs", "art", "concepts")
VOX = os.path.join(ROOT, "docs", "art", "vox")
os.makedirs(OUT, exist_ok=True)
os.makedirs(VOX, exist_ok=True)
FONT_B = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
FONT_R = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"

# ---------------------------------------------------------------- palette ----
pal = Palette()
SKIN_A = pal.add("Skin warm", "#f2c7a5", "#d99a78", "#a86a55")
SKIN_B = pal.add("Skin deep", "#c98b64", "#a06446", "#6e3f2e")
CRIMSON = pal.add("A crimson", "#ef4f62", "#b52d3f", "#7a1c2e")
CREAM = pal.add("Shirt cream", "#fff1d6", "#e3cfa8", "#b09a78")
CHAR = pal.add("Trouser charcoal", "#5b5670", "#403c55", "#2a2740")
BOOT = pal.add("Boot leather", "#8a5638", "#5f3722", "#3a2014")
BRASS = pal.add("Brass", "#ffd36b", "#d79a2e", "#94621a")
BANDAGE = pal.add("Hand wraps", "#ffffff", "#e2ddd2", "#b3ab9c")
HAIR_A = pal.add("A hair, ink blue", "#4a4fa0", "#2c2f6a", "#181a40")
TEAL = pal.add("B teal", "#46dccb", "#1f9a98", "#126266")
IVORY = pal.add("Ivory", "#f5ecd9", "#d4c6a9", "#9f907a")
HAIR_B = pal.add("B hair, magenta", "#e46ab4", "#a8388a", "#62205a")
HAMON = pal.add("Hamon (glows)", "#fff6b8", "#ffd34a", "#ff9a1a")
EYE = pal.add("Ink", "#2a1a2a", "#1a121e", "#100a14")
BRICK = pal.add("Brick", "#c8604f", "#8f3a34", "#5e2328")
BRICK2 = pal.add("Brick alt", "#b4513f", "#7d302c", "#4f1d22")
STONE = pal.add("Cobble", "#9a8f98", "#6e6470", "#463f4c")
STONE2 = pal.add("Cobble alt", "#a99c9c", "#7a6e72", "#4c4248")
IRON = pal.add("Cast iron", "#6a7494", "#434a68", "#272c44")
WOOD = pal.add("Timber", "#d19a5e", "#9c6838", "#66401f")
CANVAS = pal.add("Ring canvas", "#efe3c4", "#c9b894", "#8e7f64")
ROPE = pal.add("Ring rope", "#ff6a6a", "#c83c46", "#842532")
LAMP = pal.add("Gaslight (glows)", "#fff7cc", "#ffdc80", "#f0a848")
GREEN = pal.add("Bottle green", "#4f9a62", "#2f6a44", "#1b432c")
VIOLET = pal.add("B violet", "#a866e6", "#6a2fa0", "#3e1a66")
SILVER = pal.add("B hair, silver", "#ffffff", "#d6d8ea", "#9a9cc0")
PALE = pal.add("Skin pale", "#fbeae6", "#e0c2c4", "#a88894")
GLOVE = pal.add("B gloves + boots", "#5a3a6e", "#3a2448", "#241630")
BLOOD = pal.add("Vampire red (glows)", "#ff8aa0", "#e8204a", "#8a1030")
AUBURN = pal.add("A hair, auburn", "#f08a44", "#b04e22", "#6a2a14")
EMISSIVE = {HAMON, LAMP, BLOOD}


# --------------------------------------------------------------- duelists ----
def limb(g: Grid, a, b, r0, r1, c, **kw):
    g.capsule(a, b, r0, r1, c, **kw)


def face(g: Grid, cx, cy, cz, skin: int, eye: int = EYE):
    """Eyes, heavy brows, nose and mouth on the +y face of a head centred at (cx,cy,cz)."""
    fy = int(cy + 5)
    for ex in (cx - 2, cx + 2):
        g.box(ex, ex, fy - 1, fy, cz + 1, cz + 1, eye)              # eyes
    g.box(cx - 3, cx - 2, fy - 1, fy, cz + 3, cz + 3, EYE)           # heavy brows
    g.box(cx + 2, cx + 3, fy - 1, fy, cz + 3, cz + 3, EYE)
    g.box(cx, cx, fy, fy + 1, cz - 1, cz, skin)                      # nose
    g.box(cx - 1, cx + 1, fy - 1, fy, cz - 3, cz - 3, EYE)           # mouth


def duelist_a() -> Grid:
    """The Heir: a towering noble Hamon brawler. Breathing pose: one hand on the
    chest drawing breath, the other fist thrown skyward, crackling with Hamon."""
    g = Grid(52, 50, 90)
    cx, cy = 26, 22
    # legs: planted power stance in tall riding boots
    hipL, hipR = (cx - 6, cy, 36), (cx + 6, cy, 36)
    kneeL, kneeR = (cx - 10, cy + 5, 20), (cx + 9, cy - 2, 19)
    ankL, ankR = (cx - 12, cy + 7, 4), (cx + 11, cy - 4, 4)
    for h, k, a in ((hipL, kneeL, ankL), (hipR, kneeR, ankR)):
        limb(g, h, k, 5.2, 3.8, CHAR)
        limb(g, k, a, 3.8, 3.0, CHAR)
        limb(g, (k[0], k[1], k[2] - 1), a, 3.9, 3.2, BOOT)               # boot shaft to the knee
        limb(g, a, (a[0], a[1] + 5, 2), 3.2, 3.0, BOOT)
        g.box(k[0] - 1, k[0] + 1, k[1] + 3, k[1] + 4, k[2] - 4, k[2] - 3, BRASS)  # buckle
    g.v[:, :, 0] = 0
    # torso: enormous chest over a narrow waist
    g.slab((cx, cy), 8, 6, 34, 58, CREAM, taper_top=1.8)
    g.slab((cx, cy), 8.6, 6.4, 35, 53, CRIMSON, taper_top=1.55)          # waistcoat
    g.recolor(CRIMSON, CREAM, lambda x, y, z: (np.abs(x - cx) < (z - 34) * 0.22) & (y > cy + 2))
    for bz in (38, 42, 46):
        g.box(cx, cx, cy + 6, cy + 7, bz, bz, BRASS)
    g.slab((cx, cy), 8.4, 6.4, 34, 36, BOOT)                             # belt
    g.box(cx - 1, cx + 1, cy + 6, cy + 7, 34, 36, BRASS)
    # cravat: a loose green knot with a tail lying over the shirt
    g.ellipsoid((cx, cy + 6, 56), (2.6, 1.8, 1.8), GREEN)
    limb(g, (cx, cy + 7, 55), (cx + 1, cy + 8, 49), 1.6, 1.2, GREEN)
    # shoulders, neck
    shL, shR = (cx - 13, cy, 57), (cx + 13, cy, 57)
    for sh in (shL, shR):
        g.ellipsoid(sh, (5.0, 4.8, 4.6), SKIN_A)
    limb(g, (cx, cy, 57), (cx, cy + 1, 62), 3.6, 3.2, SKIN_A)
    # arms: right fist skyward with Hamon, left palm on chest
    elR, fiR = (cx + 17, cy + 3, 67), (cx + 13, cy + 5, 79)
    elL, haL = (cx - 16, cy + 7, 46), (cx - 5, cy + 9, 51)
    for sh, el, fi, glow in ((shR, elR, fiR, True), (shL, elL, haL, False)):
        limb(g, sh, el, 4.2, 3.4, SKIN_A)
        limb(g, el, fi, 3.6, 3.4, SKIN_A)
        cuff = tuple(el[i] + (fi[i] - el[i]) * 0.62 for i in range(3))
        cuff2 = tuple(el[i] + (fi[i] - el[i]) * 0.8 for i in range(3))
        limb(g, cuff, cuff2, 3.9, 3.9, BOOT)                             # leather bracer
        limb(g, cuff2, cuff2, 4.0, 4.0, BRASS)
        g.ellipsoid(fi, (3.8, 3.8, 3.6), HAMON if glow else SKIN_A)
    # head: square jaw, auburn hair rising into a breaking wave
    hz = 67
    cyh = cy + 1
    g.ellipsoid((cx, cyh, hz), (4.8, 5.2, 6.0), SKIN_A)
    g.box(cx - 4, cx + 4, cyh - 2, cyh + 4, hz - 5, hz - 3, SKIN_A)     # jaw
    g.ellipsoid((cx, cyh - 1.5, hz + 2), (5.2, 4.8, 4.4), AUBURN, zmin=hz + 4)
    g.ellipsoid((cx, cyh - 2.5, hz), (5.1, 4.2, 5.6), AUBURN, zmin=hz - 3)
    limb(g, (cx, cyh - 5, hz + 4), (cx, cyh + 2, hz + 11), 4.2, 3.4, AUBURN)   # wave rises
    limb(g, (cx, cyh + 2, hz + 11), (cx, cyh + 7, hz + 8), 3.0, 1.6, AUBURN)   # and curls forward
    for sx in (cx - 5, cx + 5):
        g.box(sx, sx, cyh, cyh + 2, hz - 2, hz + 2, AUBURN)              # sideburns
    face(g, cx, cyh, hz, SKIN_A)
    return g


def duelist_b() -> Grid:
    """The Usurper: a flamboyant vampire rival. Leans back looking down his nose,
    one clawed hand splayed over his face, the other pointing at his opponent."""
    g = Grid(56, 52, 84)
    cx, cy = 28, 20
    # legs: one straight, one stepped forward on the toe, knees together
    hipL, hipR = (cx - 3, cy, 36), (cx + 3, cy, 36)
    kneeL, kneeR = (cx - 3, cy + 1, 19), (cx, cy + 7, 21)
    ankL, ankR = (cx - 3, cy + 1, 4), (cx - 1, cy + 10, 6)
    for h, k, a, toe in ((hipL, kneeL, ankL, (cx - 3, cy + 5, 1)), (hipR, kneeR, ankR, (cx - 1, cy + 14, 1))):
        limb(g, h, k, 3.8, 2.8, CHAR)
        limb(g, k, a, 2.8, 2.2, CHAR)
        limb(g, (k[0], k[1], k[2] + 1), a, 3.0, 2.4, GLOVE)              # tall boots
        limb(g, a, toe, 2.4, 1.4, GLOVE)
        limb(g, (k[0], k[1] + 1, k[2] + 1), (k[0], k[1] + 1, k[2] + 1), 2.0, 2.0, SILVER)  # knee guard
    # torso: leans back as it rises
    for z in range(34, 59):
        t = (z - 34) / 24
        g.ellipsoid((cx, cy - t * 5, z), (5.6 + 3.6 * t, 4.4, 0.8), PALE)
    # coat: violet, open to the navel, sleeves, long split tails behind
    for z in range(34, 59):
        t = (z - 34) / 24
        g.ellipsoid((cx, cy - t * 5 - 0.6, z), (6.2 + 3.8 * t, 4.6, 0.8), VIOLET)
    g.recolor(VIOLET, PALE, lambda x, y, z: (np.abs(x - cx) < 1.5 + (z - 34) * 0.2) & (y > cy - (z - 34) * 0.21 + 1.5))
    g.slab((cx, cy - 2), 9.5, 6.5, 10, 36, VIOLET, taper_top=0.62)      # tails
    g.v[:, cy - 2:, :37][g.v[:, cy - 2:, :37] == VIOLET] = 0            # open in front
    for x in range(0, 56, 4):                                            # dagged hem
        g.v[x:x + 2, :, 10:13][g.v[x:x + 2, :, 10:13] == VIOLET] = 0
    g.slab((cx, cy), 6.0, 4.8, 34, 36, SILVER)                           # silver belt
    # flared standing collar, open at the front
    for z in range(54, 70):
        t = (z - 54) / 15
        g.ellipsoid((cx, cy - 6, z), (7 + 6 * t, 5 + 3 * t, 0.8), VIOLET)
        g.ellipsoid((cx, cy - 6, z), (5.5 + 6 * t, 3.5 + 3 * t, 0.8), 0)
    g.v[:, cy - 1:, 54:71][g.v[:, cy - 1:, 54:71] == VIOLET] = 0
    g.recolor(VIOLET, SILVER, lambda x, y, z: (z >= 67))                 # silver trim on the collar
    # neck and shoulders
    limb(g, (cx, cy - 5, 57), (cx, cy - 4, 62), 2.6, 2.4, PALE)
    shL, shR = (cx - 9, cy - 5, 56), (cx + 9, cy - 5, 56)
    for sh in (shL, shR):
        g.ellipsoid(sh, (3.6, 3.6, 3.4), VIOLET)
    # arms: right claw over the face, left pointing at the opponent
    elR, hR = (cx + 14, cy, 52), (cx + 3, cy + 3, 64)
    elL, hL = (cx - 15, cy + 1, 56), (cx - 23, cy + 7, 57)
    for sh, el, hd in ((shR, elR, hR), (shL, elL, hL)):
        limb(g, sh, el, 3.0, 2.5, VIOLET)
        limb(g, el, hd, 2.5, 2.1, GLOVE)                                 # long gloves
        g.ellipsoid(hd, (2.4, 2.4, 2.6), GLOVE)
    for k in (-1.6, -0.5, 0.6, 1.7):                                    # splayed claws over the face
        limb(g, hR, (hR[0] + k * 1.2, hR[1] + 1, hR[2] + 4 - abs(k)), 0.8, 0.6, GLOVE)
        g.box(int(hR[0] + k * 1.2), int(hR[0] + k * 1.2), int(hR[1] + 1), int(hR[1] + 1),
              int(hR[2] + 4 - abs(k)), int(hR[2] + 4 - abs(k)), BLOOD)
    limb(g, hL, (hL[0] - 3, hL[1] + 4, hL[2]), 0.9, 0.7, GLOVE)        # the accusing finger
    # head: tilted back, silver hair swept back into long points
    hz = 65
    cyh = cy - 4
    g.ellipsoid((cx, cyh, hz), (4.4, 4.8, 5.6), PALE)
    g.ellipsoid((cx, cyh - 1.5, hz + 2), (4.8, 4.6, 4.4), SILVER, zmin=hz + 4)
    g.ellipsoid((cx, cyh - 2.5, hz), (4.8, 4.0, 5.4), SILVER, zmin=hz - 4)
    for dx, dz, ln in ((-3, 2, 12), (0, 4, 15), (3, 2, 12), (-4, -2, 10), (4, -2, 10)):
        limb(g, (cx + dx * 0.6, cyh - 3, hz + dz), (cx + dx * 1.4, cyh - ln, hz + dz - ln * 0.7), 2.2, 0.8, SILVER)
    face(g, cx, cyh, hz, PALE, eye=BLOOD)
    return g


def face_plus_x(g: Grid) -> np.ndarray:
    """Models are built facing +y; turn them to face +x so the face reads as a lit side."""
    return np.ascontiguousarray(np.rot90(g.v, k=-1, axes=(0, 1)))


# ------------------------------------------------------------------ arena ----
def arena(a_vox: np.ndarray, b_vox: np.ndarray) -> np.ndarray:
    """The Foundry Yard: a gaslit boxing ring in a disused brick foundry yard.
    Built at half the character scale so the whole yard fits one render."""
    rnd = random.Random(7)
    S = 168
    g = Grid(S, S, 80)
    v = g.v
    # cobbles
    for x in range(0, S, 4):
        for y in range(0, S, 4):
            off = 2 if (y // 4) % 2 else 0
            v[x:x + 4, y + off:y + off + 4, 0:2] = rnd.choice([STONE, STONE, STONE2])
    v[:, :, 1][::4, :] = STONE  # grout hints
    # back walls (low x and low y so they never block the view)
    v[0:6, :, 0:52] = BRICK
    v[:, 0:6, 0:52] = BRICK
    for z in range(0, 47, 3):
        for i in range(0, S, 6):
            o = 3 if (z // 3) % 2 else 0
            if rnd.random() < 0.18:
                v[0:6, i + o:i + o + 5, z:z + 3] = BRICK2
            if rnd.random() < 0.18:
                v[i + o:i + o + 5, 0:6, z:z + 3] = BRICK2
    # arched glowing windows
    for i in (30, 70, 110, 150):
        v[4:6, i:i + 14, 20:40] = LAMP
        g.capsule((5, i + 7, 40), (5, i + 7, 40), 7, 7, LAMP, zmin=40)
        v[4:6, i + 6:i + 8, 20:46] = IRON
        v[i:i + 14, 4:6, 20:40] = LAMP
        g.capsule((i + 7, 5, 40), (i + 7, 5, 40), 7, 7, LAMP, zmin=40)
        v[i + 6:i + 8, 4:6, 20:46] = IRON
    v[0:3, :, :] = np.where(v[0:3, :, :] == LAMP, BRICK, v[0:3, :, :])
    v[:, 0:3, :] = np.where(v[:, 0:3, :] == LAMP, BRICK, v[:, 0:3, :])
    v[0:8, :, 50:53] = IRON  # coping
    v[:, 0:8, 50:53] = IRON
    # chimney stack
    v[6:22, 6:22, 0:80] = BRICK
    v[4:24, 4:24, 72:76] = IRON
    # iron girder gantry over the back of the yard
    v[30:34, 6:10, 0:60] = IRON
    v[30:34, 150:154, 0:60] = IRON
    v[30:34, 6:154, 56:60] = IRON
    for y in range(10, 150, 10):
        g.capsule((32, y, 56), (32, y + 10, 50), 1.2, 1.2, IRON, zmin=50, zmax=56)
    # the ring
    r0, r1 = 52, 136
    v[r0:r1, r0:r1, 2:8] = WOOD
    v[r0:r1, r0:r1, 8:10] = CANVAS
    v[r0 + 2:r1 - 2, r0 + 2:r1 - 2, 9] = CANVAS
    for px in (r0, r1 - 4):
        for py in (r0, r1 - 4):
            v[px:px + 4, py:py + 4, 2:34] = IRON
            v[px:px + 4, py:py + 4, 34:36] = BRASS
    for z in (17, 24, 31):
        v[r0 + 1:r1 - 1, r0 + 1:r0 + 3, z:z + 2] = ROPE
        v[r0 + 1:r1 - 1, r1 - 3:r1 - 1, z:z + 2] = ROPE
        v[r0 + 1:r0 + 3, r0 + 1:r1 - 1, z:z + 2] = ROPE
        v[r1 - 3:r1 - 1, r0 + 1:r1 - 1, z:z + 2] = ROPE
    # steps
    for k in range(3):
        v[r1:r1 + 4 + 4 * (2 - k), 88:100, 2:4 + 2 * k] = WOOD
    # gas lamps
    for lx, ly in ((44, 44), (146, 44), (44, 146)):
        v[lx:lx + 2, ly:ly + 2, 2:48] = IRON
        v[lx - 2:lx + 4, ly - 2:ly + 4, 46:48] = IRON
        v[lx - 1:lx + 3, ly - 1:ly + 3, 48:55] = LAMP
        v[lx - 2:lx + 4, ly - 2:ly + 4, 55:57] = IRON
        v[lx:lx + 2, ly:ly + 2, 57:59] = BRASS
    # crates and barrels (future destructible props)
    for (bx, by, n) in ((140, 120, 2), (150, 140, 1), (20, 150, 1), (120, 20, 2), (100, 14, 1)):
        for k in range(n):
            v[bx:bx + 12, by:by + 12, 2 + 12 * k:14 + 12 * k] = WOOD
            v[bx:bx + 12, by + 5:by + 7, 2 + 12 * k:14 + 12 * k] = BOOT
    for (bx, by) in ((150, 100), (156, 108), (24, 120), (140, 18), (60, 150)):
        g.capsule((bx, by, 2), (bx, by, 14), 4.5, 4.5, WOOD)
        for bz in (4, 12):
            g.capsule((bx, by, bz), (bx, by, bz), 4.8, 4.8, IRON, zmin=bz, zmax=bz)
    # bottle-green pennants hung off the gantry
    for y in range(20, 150, 16):
        g.capsule((32, y, 50), (32, y + 3, 44), 1.6, 0.6, GREEN)
    # duelists, downscaled 2x, facing each other across the ring
    def half(m: np.ndarray) -> np.ndarray:
        return m[::2, ::2, ::2]
    ah = half(a_vox)
    bh = np.ascontiguousarray(np.rot90(half(b_vox), k=2, axes=(0, 1)))
    def paste(m, x, y, z):
        sx, sy, sz = m.shape
        sl = v[x:x + sx, y:y + sy, z:z + sz]
        sl[m > 0] = m[m > 0]
    paste(ah, 66, 80, 10)
    paste(bh, 100, 82, 10)
    return v


# --------------------------------------------------------------- 2D flair ----
def draw_go(d: ImageDraw.ImageDraw, x: float, y: float, s: float, fill, ink=INK):
    """Hand-built 'ゴ' glyph as slanted strokes (no CJK font needed)."""
    def stroke(pts):
        sk = [(px * s + x - py * s * 0.18, py * s + y) for px, py in pts]
        d.polygon(sk, fill=fill, outline=ink, width=max(2, int(s * 0.07)))
    stroke([(0.05, 0.12), (0.82, 0.12), (0.82, 0.30), (0.05, 0.30)])          # top bar
    stroke([(0.66, 0.12), (0.86, 0.12), (0.86, 0.98), (0.66, 0.98)])          # right post
    stroke([(0.0, 0.80), (0.86, 0.80), (0.86, 0.98), (0.0, 0.98)])            # bottom bar
    stroke([(0.88, -0.10), (0.98, -0.12), (1.04, 0.10), (0.95, 0.12)])        # dakuten
    stroke([(1.04, -0.08), (1.14, -0.10), (1.20, 0.12), (1.11, 0.14)])


def speed_lines(img: Image.Image, cx: float, cy: float, color, n: int = 90, seed: int = 3):
    d = ImageDraw.Draw(img)
    rnd = random.Random(seed)
    R = max(img.size) * 1.2
    for i in range(n):
        a = (i + rnd.random() * 0.6) / n * 2 * math.pi
        w = rnd.uniform(0.004, 0.016)
        r_in = rnd.uniform(0.35, 0.6) * min(img.size) / 2
        p = [(cx + math.cos(a - w) * R, cy + math.sin(a - w) * R),
             (cx + math.cos(a + w) * R, cy + math.sin(a + w) * R),
             (cx + math.cos(a) * r_in, cy + math.sin(a) * r_in)]
        d.polygon(p, fill=color)


def gradient(size, top, bottom) -> Image.Image:
    w, h = size
    t = np.linspace(0, 1, h)[:, None, None]
    a = np.array(hex_rgb(top), np.float32)
    b = np.array(hex_rgb(bottom), np.float32)
    arr = (a * (1 - t) + b * t).repeat(w, axis=1)
    return Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")


def label(d: ImageDraw.ImageDraw, xy, text, size=22, fill=INK, bold=True):
    d.text(xy, text, font=ImageFont.truetype(FONT_B if bold else FONT_R, size), fill=fill)


def hamon_ripples(img: Image.Image, cx, cy, scale=1.0):
    d = ImageDraw.Draw(img)
    for i, r in enumerate((14, 26, 40, 56)):
        r *= scale
        d.ellipse((cx - r, cy - r * 0.55, cx + r, cy + r * 0.55),
                  outline=hex_rgb("#ffd34a") if i % 2 == 0 else hex_rgb("#ff9a1a"), width=max(2, int(4 * scale)))
    rnd = random.Random(11)
    for _ in range(14):
        a = rnd.uniform(0, 2 * math.pi)
        rr = rnd.uniform(20, 70) * scale
        x, y = cx + math.cos(a) * rr, cy + math.sin(a) * rr * 0.6
        s = rnd.uniform(2, 5) * scale
        d.polygon([(x, y - s * 2), (x + s, y), (x, y + s * 2), (x - s, y)], fill=hex_rgb("#fff6b8"))


def vampire_aura(img: Image.Image, cx, cy, scale=1.0):
    """Jagged crimson menace spikes radiating from a point (vampire counterpart to Hamon ripples)."""
    d = ImageDraw.Draw(img)
    rnd = random.Random(23)
    for i in range(22):
        a = i / 22 * 2 * math.pi + rnd.uniform(-0.1, 0.1)
        r0, r1 = 16 * scale, rnd.uniform(40, 80) * scale
        w = 0.09
        pts = [(cx + math.cos(a - w) * r0, cy + math.sin(a - w) * r0 * 0.8),
               (cx + math.cos(a) * r1, cy + math.sin(a) * r1 * 0.8),
               (cx + math.cos(a + w) * r0, cy + math.sin(a + w) * r0 * 0.8)]
        d.polygon(pts, fill=hex_rgb("#e8204a") if i % 2 else hex_rgb("#8a1030"))


def character_card(vox: np.ndarray, title: str, sub: str, bg_top: str, bg_bot: str, line_col: str,
                   fname: str, hamon_at=None, aura=None, go_cols=("#7a1c6e", "#3a1450")) -> Image.Image:
    fig = render(vox, pal, s=9, emissive=EMISSIVE, pad=30)
    W, H = 900, 1100
    card = gradient((W, H), bg_top, bg_bot)
    speed_lines(card, W * 0.5, H * 0.48, hex_rgb(line_col) + (255,))
    fx = (W - fig.width) // 2
    fy = H - fig.height - 150
    if aura is None:
        card.alpha_composite(fig, (fx, fy))
    if hamon_at is not None:
        hx, hy = hamon_at(fig)
        hamon_ripples(card, fx + hx, fy + hy, 1.3)
    if aura is not None:
        hx, hy = aura(fig)
        aura_layer = Image.new("RGBA", card.size, (0, 0, 0, 0))
        vampire_aura(aura_layer, fx + hx, fy + hy, 4.2)
        under = card.copy()
        under.alpha_composite(aura_layer)
        under.alpha_composite(fig, (fx, fy))
        card = under
    d = ImageDraw.Draw(card)
    for i, (gx, gy) in enumerate(((60, 120), (120, 210), (690, 150), (760, 250))):
        draw_go(d, gx, gy, 70 - i * 4, hex_rgb(go_cols[i % 2]))
    d.rectangle((0, H - 120, W, H), fill=INK)
    label(d, (36, H - 104), title, 42, fill=(255, 241, 214))
    label(d, (38, H - 50), sub, 22, fill=(220, 200, 170), bold=False)
    card.convert("RGB").save(os.path.join(OUT, fname))
    return fig


def main():
    a = duelist_a()
    b = duelist_b()
    av, bv = face_plus_x(a), face_plus_x(b)
    chars = os.path.join(ROOT, "assets", "characters")
    os.makedirs(chars, exist_ok=True)
    write_vox(os.path.join(chars, "duelist_a.vox"), av, pal)
    write_vox(os.path.join(chars, "duelist_b.vox"), bv, pal)

    # Hamon fist position: find the brightest gold pixels in the render.
    def hamon_spot(fig: Image.Image):
        arr = np.asarray(fig).astype(int)
        m = (arr[..., 0] > 250) & (arr[..., 1] > 235) & (arr[..., 2] > 150) & (arr[..., 2] < 200)
        ys, xs = np.nonzero(m)
        return (float(xs.mean()), float(ys.mean())) if len(xs) else (fig.width * 0.8, fig.height * 0.2)

    def head_spot(fig: Image.Image):
        a = np.asarray(fig.getchannel("A")) > 0
        ys, xs = np.nonzero(a)
        top = ys.min()
        return (float(xs.mean()), float(top + (ys.max() - top) * 0.3))

    character_card(av, "DUELIST A  ·  THE HEIR",
                   "Towering noble Hamon brawler. Breath in, fist to the sky.",
                   "#ffb347", "#e8456b", "#ffd27a", "concept_duelist_a.png", hamon_at=hamon_spot)
    character_card(bv, "DUELIST B  ·  THE USURPER",
                   "Flamboyant vampire rival. Leans back, looks down on you.",
                   "#0b1e2a", "#1e6a78", "#2a4a66", "concept_duelist_b.png", aura=head_spot,
                   go_cols=("#ff5ab4", "#e8204a"))

    # silhouettes test
    fa = render(av, pal, s=6, emissive=EMISSIVE, inner_lines=False, halftone=False)
    fb = render(bv, pal, s=6, emissive=EMISSIVE, inner_lines=False, halftone=False)
    W = fa.width + fb.width + 120
    H = max(fa.height, fb.height) + 120
    sil = Image.new("RGBA", (W, H), (240, 228, 205, 255))
    for i, f in enumerate((fa, fb)):
        black = Image.new("RGBA", f.size, INK + (255,))
        black.putalpha(f.getchannel("A"))
        sil.alpha_composite(black, (40 + i * (fa.width + 40), H - f.height - 70))
    d = ImageDraw.Draw(sil)
    label(d, (40, H - 56), "Silhouette test: both must read at a glance in solid black", 20)
    sil.convert("RGB").save(os.path.join(OUT, "concept_silhouettes.png"))

    # arena
    av_ = arena(av, bv)
    write_vox(os.path.join(VOX, "arena_foundry_yard.vox"), av_[:, :, :], pal)
    ar = render(av_, pal, s=4, emissive=EMISSIVE, outline=3, pad=30)
    W, H = ar.width + 80, ar.height + 160
    sky = gradient((W, H), "#ff7a45", "#7a2a8a")
    sky = ImageOps.flip(sky)  # warm at the horizon, violet up top
    sky.alpha_composite(ar, (40, 40))
    d = ImageDraw.Draw(sky)
    d.rectangle((0, H - 100, W, H), fill=INK)
    label(d, (34, H - 88), "M1 ARENA  ·  THE FOUNDRY YARD", 40, fill=(255, 241, 214))
    label(d, (36, H - 38), "Gaslit boxing ring in a disused brick foundry, 1880s England. Dusk. Back walls low-x/low-y so the camera never fights them.",
          19, fill=(220, 200, 170), bold=False)
    sky.convert("RGB").save(os.path.join(OUT, "concept_arena.png"))

    # versus shot + impact frame
    fa = render(av, pal, s=8, emissive=EMISSIVE)
    fb = ImageOps.mirror(render(bv, pal, s=8, emissive=EMISSIVE))
    W, H = 1400, max(fa.height, fb.height) + 80
    vs = gradient((W, H), "#2a1450", "#e8456b")
    speed_lines(vs, W / 2, H * 0.45, (255, 210, 122, 255), n=120, seed=5)
    vs.alpha_composite(fa, (W // 2 - fa.width - 40, H - fa.height - 40))
    vs.alpha_composite(fb, (W // 2 + 40, H - fb.height - 40))
    d = ImageDraw.Draw(vs)
    for i, (gx, gy) in enumerate(((560, 60), (640, 150), (720, 60))):
        draw_go(d, gx, gy, 80, hex_rgb("#ff5ab4") if i % 2 else hex_rgb("#ffd27a"))
    vs.convert("RGB").save(os.path.join(OUT, "concept_versus.png"))
    # impact frame: invert + 2-colour posterize, the classic colour-shift hit frame
    g = ImageOps.grayscale(vs.convert("RGB"))
    g = ImageOps.posterize(ImageOps.invert(g), 2)
    imp = ImageOps.colorize(g, black="#1a1220", white="#ffe14a", mid="#e8456b")
    imp.save(os.path.join(OUT, "concept_impact_frame.png"))

    # palette board
    groups = [
        ("Duelist A", [CRIMSON, CREAM, CHAR, BOOT, GREEN, AUBURN, SKIN_A]),
        ("Duelist B", [VIOLET, SILVER, PALE, GLOVE, CHAR]),
        ("Powers + light", [HAMON, BLOOD, LAMP, BRASS]),
        ("Foundry Yard", [BRICK, STONE, IRON, WOOD, CANVAS, ROPE, GREEN]),
    ]
    W, row = 1200, 150
    H = 90 + row * len(groups) + 120
    bd = Image.new("RGB", (W, H), (245, 236, 217))
    d = ImageDraw.Draw(bd)
    label(d, (30, 24), "PART 1 PALETTE  ·  'GASLIGHT'   (each material = light / mid / dark band)", 26)
    for gi, (gname, idxs) in enumerate(groups):
        y = 90 + gi * row
        label(d, (30, y + 40), gname, 22)
        for k, idx in enumerate(idxs):
            x = 230 + k * 136
            for t in range(3):
                d.rectangle((x, y + t * 30, x + 120, y + t * 30 + 30), fill=pal.tone(idx, t))
            d.rectangle((x, y, x + 120, y + 90), outline=INK, width=3)
            label(d, (x, y + 96), pal.entries[idx - 1][0][:18], 13, bold=False)
    y = 90 + row * len(groups) + 10
    label(d, (30, y), "Impact frames swap the whole screen to a 3-tone ramp:", 20, bold=False)
    for k, c in enumerate(("#1a1220", "#e8456b", "#ffe14a")):
        d.rectangle((620 + k * 90, y - 4, 700 + k * 90, y + 50), fill=hex_rgb(c), outline=INK, width=3)
    bd.save(os.path.join(OUT, "palette_part1.png"))
    print("done", os.listdir(OUT), os.listdir(VOX))


if __name__ == "__main__":
    main()
