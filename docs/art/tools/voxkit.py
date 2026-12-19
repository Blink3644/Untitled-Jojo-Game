"""Tiny voxel modeling + "inked voxel" renderer for concept art.

Concept-art tooling only: nothing in the game imports this. It builds voxel
models from capsules and boxes, renders them isometrically with posterized
3-tone shading, manga ink outlines and halftone on shadow faces, and can export
MagicaVoxel .vox files so the models can be opened, edited and later imported.

(make_concepts.py was removed 2026-12-19; this kit has no runner now.)
"""
from __future__ import annotations

import struct
from dataclasses import dataclass, field

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

INK = (26, 18, 32)


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


@dataclass
class Palette:
    """Index 0 is empty. Each entry: (name, light, mid, dark) hex colors."""
    entries: list[tuple[str, str, str, str]] = field(default_factory=list)

    def add(self, name: str, light: str, mid: str, dark: str) -> int:
        self.entries.append((name, light, mid, dark))
        return len(self.entries)

    def tone(self, idx: int, t: int) -> tuple[int, int, int]:
        return hex_rgb(self.entries[idx - 1][1 + t])


class Grid:
    def __init__(self, sx: int, sy: int, sz: int):
        self.v = np.zeros((sx, sy, sz), dtype=np.uint8)
        # Precomputed coordinate grids for shape fills.
        self._x, self._y, self._z = np.indices(self.v.shape, dtype=np.float32)

    # -- shapes -------------------------------------------------------------
    def _apply(self, mask: np.ndarray, c: int, zmin: float | None, zmax: float | None,
               only_filled: bool = False) -> None:
        if zmin is not None:
            mask &= self._z >= zmin
        if zmax is not None:
            mask &= self._z <= zmax
        if only_filled:
            mask &= self.v > 0
        self.v[mask] = c

    def box(self, x0, x1, y0, y1, z0, z1, c: int) -> None:
        self.v[int(x0):int(x1) + 1, int(y0):int(y1) + 1, int(z0):int(z1) + 1] = c

    def capsule(self, p0, p1, r0: float, r1: float | None = None, c: int = 1,
                zmin=None, zmax=None, only_filled=False) -> None:
        r1 = r0 if r1 is None else r1
        p0 = np.asarray(p0, np.float32)
        p1 = np.asarray(p1, np.float32)
        d = p1 - p0
        L2 = float(d @ d) or 1e-6
        t = ((self._x - p0[0]) * d[0] + (self._y - p0[1]) * d[1] + (self._z - p0[2]) * d[2]) / L2
        t = np.clip(t, 0.0, 1.0)
        cx = p0[0] + t * d[0]
        cy = p0[1] + t * d[1]
        cz = p0[2] + t * d[2]
        r = r0 + (r1 - r0) * t
        mask = (self._x - cx) ** 2 + (self._y - cy) ** 2 + (self._z - cz) ** 2 <= r * r
        self._apply(mask, c, zmin, zmax, only_filled)

    def ellipsoid(self, ctr, radii, c: int, zmin=None, zmax=None, only_filled=False) -> None:
        mask = (((self._x - ctr[0]) / radii[0]) ** 2 + ((self._y - ctr[1]) / radii[1]) ** 2
                + ((self._z - ctr[2]) / radii[2]) ** 2) <= 1.0
        self._apply(mask, c, zmin, zmax, only_filled)

    def slab(self, ctr, half_w: float, half_d: float, z0: float, z1: float, c: int,
             taper_top: float = 1.0) -> None:
        """Rounded-ish torso block: an ellipse cross-section that tapers with height."""
        t = np.clip((self._z - z0) / max(z1 - z0, 1e-6), 0, 1)
        k = 1.0 + (taper_top - 1.0) * t
        mask = ((((self._x - ctr[0]) / (half_w * k)) ** 2 + ((self._y - ctr[1]) / half_d) ** 2) <= 1.0)
        mask &= (self._z >= z0) & (self._z <= z1)
        self.v[mask] = c

    def recolor(self, c_from: int, c_to: int, mask_fn) -> None:
        m = (self.v == c_from) & mask_fn(self._x, self._y, self._z)
        self.v[m] = c_to


# -- rendering ----------------------------------------------------------------

def render(grid: np.ndarray, pal: Palette, s: int = 8, halftone: bool = True,
           outline: int = 3, inner_lines: bool = True, bg=None, pad: int = 24,
           emissive: set[int] | None = None) -> Image.Image:
    """Isometric render. Viewer looks from +x,+y,+z. Returns RGBA image."""
    emissive = emissive or set()
    X, Y, Z = grid.shape
    filled = grid > 0
    pad3 = np.pad(filled, 1)
    faces = []  # (depth, poly_kind, x, y, z, color)
    # top (+z), right (+x), left (+y)
    for kind, (dx, dy, dz) in enumerate([(0, 0, 1), (1, 0, 0), (0, 1, 0)]):
        nb = pad3[1 + dx:1 + dx + X, 1 + dy:1 + dy + Y, 1 + dz:1 + dz + Z]
        xs, ys, zs = np.nonzero(filled & ~nb)
        for x, y, z in zip(xs.tolist(), ys.tolist(), zs.tolist()):
            faces.append((x + y + z, kind, x, y, z))
    faces.sort(key=lambda f: (f[0], f[1]))

    h = s // 2
    ox = Y * s + pad
    oy = Z * s + pad
    W = (X + Y) * s + 2 * pad
    H = (X + Y) * h + Z * s + 2 * pad

    def P(x, y, z):
        return (ox + (x - y) * s, oy + (x + y) * h - z * s)

    col = Image.new("RGB", (W, H), (0, 0, 0))
    ids = Image.new("I", (W, H), 0)      # material index * 4 + face kind + 1
    dep = Image.new("I", (W, H), -100000)
    alpha = Image.new("L", (W, H), 0)
    dc, di, dd, da = (ImageDraw.Draw(im) for im in (col, ids, dep, alpha))

    for depth, kind, x, y, z in faces:
        c = int(grid[x, y, z])
        if kind == 0:
            poly = [P(x, y, z + 1), P(x + 1, y, z + 1), P(x + 1, y + 1, z + 1), P(x, y + 1, z + 1)]
            tone = 0
        elif kind == 1:
            poly = [P(x + 1, y, z + 1), P(x + 1, y + 1, z + 1), P(x + 1, y + 1, z), P(x + 1, y, z)]
            tone = 1
        else:
            poly = [P(x, y + 1, z + 1), P(x + 1, y + 1, z + 1), P(x + 1, y + 1, z), P(x, y + 1, z)]
            tone = 2
        if c in emissive:
            tone = 0 if tone != 2 else 1
        dc.polygon(poly, fill=pal.tone(c, tone))
        di.polygon(poly, fill=c * 4 + kind + 1)
        dd.polygon(poly, fill=depth)
        da.polygon(poly, fill=255)

    rgb = np.asarray(col).astype(np.float32)
    idm = np.asarray(ids).astype(np.int64)
    dpm = np.asarray(dep).astype(np.int64)
    am = np.asarray(alpha) > 0

    if halftone:
        # Screentone dots on dark (left, kind 2) faces of non-emissive materials.
        yy, xx = np.indices(am.shape)
        cell = 5
        cxp = (xx % cell) - cell / 2 + 0.5
        cyp = (yy % cell) - cell / 2 + 0.5
        dots = (cxp ** 2 + cyp ** 2) <= 1.6
        kind = (idm - 1) % 4
        mat = (idm - 1) // 4
        dark = am & (kind == 2) & ~np.isin(mat, list(emissive))
        rgb[dark & dots] *= 0.55

    ink = np.zeros(am.shape, bool)
    if inner_lines:
        mat = np.where(am, (idm - 1) // 4, -1)
        for sh in [(0, 1), (1, 0)]:
            a = np.roll(mat, sh, axis=(0, 1))
            b = np.roll(dpm, sh, axis=(0, 1))
            diff = am & (a >= 0) & ((a != mat) | (np.abs(b - dpm) > 4))
            ink |= diff
    if outline:
        sil = Image.fromarray((am * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(outline * 2 + 1))
        ink |= (np.asarray(sil) > 0) & ~am
        am = am | (np.asarray(sil) > 0)
    rgb[ink] = INK

    out = np.dstack([rgb.clip(0, 255).astype(np.uint8), (am * 255).astype(np.uint8)])
    img = Image.fromarray(out, "RGBA")
    bbox = img.getbbox()
    if bbox:
        img = img.crop((max(bbox[0] - pad, 0), max(bbox[1] - pad, 0),
                        min(bbox[2] + pad, W), min(bbox[3] + pad, H)))
    if bg is not None:
        base = Image.new("RGBA", img.size, bg)
        base.alpha_composite(img)
        img = base
    return img


def iso_point(grid_shape, s: int, pad: int, x, y, z):
    """Screen position of a voxel-space point in an uncropped render."""
    X, Y, Z = grid_shape
    return (Y * s + pad + (x - y) * s, Z * s + pad + (x + y) * (s // 2) - z * s)


# -- MagicaVoxel export -----------------------------------------------------------

def write_vox(path: str, grid: np.ndarray, pal: Palette) -> None:
    xs, ys, zs = np.nonzero(grid)
    n = len(xs)
    size = struct.pack("<iii", *grid.shape)
    xyzi = struct.pack("<i", n) + b"".join(
        struct.pack("<BBBB", x, y, z, int(grid[x, y, z])) for x, y, z in zip(xs, ys, zs))
    rgba = b""
    for i in range(256):
        if i < len(pal.entries):
            r, g, b = hex_rgb(pal.entries[i][2])
            rgba += struct.pack("<BBBB", r, g, b, 255)
        else:
            rgba += struct.pack("<BBBB", 0, 0, 0, 255)

    def chunk(tag: bytes, content: bytes, children: bytes = b"") -> bytes:
        return tag + struct.pack("<ii", len(content), len(children)) + content + children

    body = chunk(b"SIZE", size) + chunk(b"XYZI", xyzi) + chunk(b"RGBA", rgba)
    with open(path, "wb") as f:
        f.write(b"VOX " + struct.pack("<i", 150) + chunk(b"MAIN", b"", body))
