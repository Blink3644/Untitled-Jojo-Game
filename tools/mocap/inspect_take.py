#!/usr/bin/env python3
"""Find the frames worth cutting from a mocap take, before adding it to library.json.

    python3 tools/mocap/inspect_take.py 135_04                 # CMU take (downloaded once)
    python3 tools/mocap/inspect_take.py 135_04 --from 700 --to 900 --every 6
    python3 tools/mocap/inspect_take.py path/to/file.bvh

Writes build/mocap/inspect_<take>.png: stick figures (side view above, front view below)
every --every frames with their frame numbers, and prints the strike peaks: frames where
a hand or foot reaches furthest from the hips (contact candidates), and where the hips
are lowest and highest (knockdowns and get-ups).
"""
from __future__ import annotations

import argparse
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bvh  # noqa: E402
import retarget  # noqa: E402

LIMBS = {"hand_l": "LeftHand", "hand_r": "RightHand", "foot_l": "LeftFoot", "foot_r": "RightFoot"}
COLORS = {"Left": (40, 110, 230), "Right": (230, 70, 40), "": (60, 60, 70)}


def peaks(x: np.ndarray, min_gap: int, n: int) -> list[int]:
    order = np.argsort(-x)
    out: list[int] = []
    for i in order:
        if all(abs(int(i) - o) >= min_gap for o in out):
            out.append(int(i))
        if len(out) >= n:
            break
    return sorted(out)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("take")
    ap.add_argument("--from", dest="start", type=int, default=0)
    ap.add_argument("--to", dest="end", type=int, default=-1)
    ap.add_argument("--every", type=int, default=0, help="frames between figures (default: about 48 figures)")
    args = ap.parse_args()
    lib = retarget.library()
    path = args.take if args.take.endswith(".bvh") else retarget.fetch(args.take, lib)
    sk = bvh.load(path)
    end = len(sk.motion) - 1 if args.end < 0 else min(args.end, len(sk.motion) - 1)
    idx = np.arange(args.start, end + 1)
    pos, _ = bvh.fk(sk, idx)
    j = sk.index
    hips = pos[:, j("Hips")]
    leg = np.linalg.norm(sk.offsets[j("RightLeg")]) + np.linalg.norm(sk.offsets[j("RightFoot")])
    print(f"{os.path.basename(path)}: {len(sk.motion)} frames at {sk.fps:.0f} fps "
          f"({len(sk.motion) / sk.fps:.1f} s); showing {idx[0]}-{idx[-1]}")
    gap = int(sk.fps * 0.5)
    for name, joint in LIMBS.items():
        reach = np.linalg.norm((pos[:, j(joint)] - hips)[:, [0, 2]], axis=1) / leg
        top = peaks(reach, gap, 6)
        print(f"  {name} reach peaks (frame: reach in leg lengths): "
              + ", ".join(f"{idx[i]}: {reach[i]:.2f}" for i in top))
    h = hips[:, 1] / leg
    print("  hips lowest: " + ", ".join(f"{idx[i]}: {h[i]:.2f}" for i in peaks(-h, gap, 4)))
    print("  hips highest: " + ", ".join(f"{idx[i]}: {h[i]:.2f}" for i in peaks(h, gap, 4)))

    every = args.every or max(1, len(idx) // 48)
    shown = list(range(0, len(idx), every))
    cols = 8
    cw, ch = 200, 230
    rows = (len(shown) + cols - 1) // cols
    img = Image.new("RGB", (cols * cw, rows * ch * 2), (245, 245, 248))
    d = ImageDraw.Draw(img)
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 16)
    except OSError:
        font = ImageFont.load_default()
    # Side view along the first frame's facing; front view square to it.
    lr = pos[0, j("RightUpLeg")] - pos[0, j("LeftUpLeg")]
    fwd = retarget.unit(np.cross([0, 1.0, 0], lr) * [1, 0, 1])
    right = np.cross(fwd, [0, 1.0, 0])
    s = ch * 0.85 / (leg * 2.3)
    for n, i in enumerate(shown):
        cx, cy = (n % cols) * cw, (n // cols) * ch * 2
        for view, axis in ((0, fwd), (1, right)):
            oy = cy + view * ch
            base = hips[i] @ axis
            for a, b in retarget.VIEW_BONES:
                pa, pb = pos[i, j(a)], pos[i, j(b)]
                side = "Left" if "Left" in a + b else ("Right" if "Right" in a + b else "")
                xa = cx + cw / 2 + (pa @ axis - base) * s
                xb = cx + cw / 2 + (pb @ axis - base) * s
                ya = oy + ch - 12 - pa[1] * s
                yb = oy + ch - 12 - pb[1] * s
                d.line((xa, ya, xb, yb), fill=COLORS[side], width=3)
        d.text((cx + 6, cy + 4), str(idx[i]), fill=(20, 20, 30), font=font)
        d.text((cx + 6, cy + ch + 4), "front", fill=(140, 140, 150), font=font)
    out = os.path.join(retarget.OUT_VIEW, f"inspect_{os.path.splitext(os.path.basename(path))[0]}.png")
    os.makedirs(retarget.OUT_VIEW, exist_ok=True)
    img.save(out)
    print(out)


if __name__ == "__main__":
    main()
