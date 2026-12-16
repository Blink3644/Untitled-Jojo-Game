#!/usr/bin/env python3
"""Turns a tools/motion_study.gd run into one motion-study image.

Left: an onion skin of the move (faint copies every few frames, the contact frame solid)
with a dot per frame along the fist, head and hips paths. Wide gaps between dots mean
fast motion, bunched dots mean easing; the dot colours mark startup (blue), active
(red) and recovery (green), so spacing, arcs and holds read at a glance.
Right: joint curves over time, actual (solid) against the pose the code asks for
(dashed), like an animator's graph editor. Overshoot, drag and dead holds show up there.

    python3 tools/motion_study.py OUT_DIR [LOG_JSON] [OUT_PNG]
OUT_DIR holds the --write-movie frames (f00000000.png ...).
Needs Pillow only.
"""
import json
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFont

PHASE_COLORS = {"pre": (150, 150, 150), "startup": (40, 110, 230), "active": (230, 40, 40),
                "recovery": (30, 160, 70), "post": (150, 150, 150)}
PATHS = [("hips", 3, (90, 90, 90)), ("head", 3, (120, 60, 160))]


def phase_of(i, pre, ph):
    if i < pre:
        return "pre"
    i -= pre
    for name in ("startup", "active", "recovery"):
        if i < ph.get(name, 0):
            return name
        i -= ph.get(name, 0)
    return "post"


def font(size):
    for p in ("/usr/share/fonts/opentype/inter/Inter-Regular.otf",
              "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"):
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def onion(out_dir, data):
    frames = data["frames"]
    pre, ph = data["pre"], data["phases"]
    bg = tuple(data["bg"])
    first = Image.open(os.path.join(out_dir, "f%08d.png" % frames[0]["movie_frame"])).convert("RGB")
    canvas = Image.new("RGB", first.size, bg)
    bg_img = Image.new("RGB", first.size, bg)
    contact = pre + ph.get("startup", 0)
    step = 3
    picks = [f for f in frames if (f["frame"] - pre) % step == 0 and f["frame"] >= pre - 3]
    for f in picks:
        img = Image.open(os.path.join(out_dir, "f%08d.png" % f["movie_frame"])).convert("RGB")
        diff = ImageChops.difference(img, bg_img).convert("L").point(lambda v: 255 if v > 14 else 0)
        canvas.paste(Image.blend(canvas, img, 0.22), (0, 0), diff)
    key = next((f for f in frames if f["frame"] == contact), frames[-1])
    img = Image.open(os.path.join(out_dir, "f%08d.png" % key["movie_frame"])).convert("RGB")
    diff = ImageChops.difference(img, bg_img).convert("L").point(lambda v: 255 if v > 14 else 0)
    canvas.paste(Image.blend(canvas, img, 0.85), (0, 0), diff)
    d = ImageDraw.Draw(canvas)
    side = data.get("side", "r")
    paths = [("hand_" + side, 5, (200, 30, 30)), ("hand_" + ("l" if side == "r" else "r"), 3, (200, 120, 30))] + PATHS
    for key_name, r, col in paths:
        pts = [(f["frame"], f["pts"].get(key_name)) for f in frames if f["pts"].get(key_name)]
        if len(pts) < 2:
            continue
        d.line([tuple(p) for _, p in pts], fill=col, width=1)
        for i, p in pts:
            c = PHASE_COLORS[phase_of(i, pre, ph)]
            rr = r if key_name.startswith("hand_" + side) else r - 1
            d.ellipse([p[0] - rr, p[1] - rr, p[0] + rr, p[1] + rr], fill=c, outline=col)
    f = font(22)
    d.text((14, 10), "%s  (one dot per 60 fps frame)" % data["move"], fill=(20, 20, 20), font=f)
    y = 40
    for name in ("startup", "active", "recovery"):
        d.ellipse([16, y + 4, 28, y + 16], fill=PHASE_COLORS[name])
        d.text((36, y), "%s %d f" % (name, ph.get(name, 0)), fill=(40, 40, 40), font=font(16))
        y += 22
    return canvas


def graphs(data, height):
    frames = data["frames"]
    pre, ph = data["pre"], data["phases"]
    side = data.get("side", "r")
    other = "l" if side == "r" else "r"
    rows = [("hips", (0, 1)), ("torso", (0, 1, 2)), ("head", (0, 1)), ("arm_" + side, (0, 2)),
            ("forearm_" + side, (0,)), ("arm_" + other, (0,)), ("forearm_" + other, (0,)),
            ("leg_" + side, (0,)), ("shin_" + side, (0,))]
    rows = [r for r in rows if r[0] in frames[0]["rot"]]
    w, rh = 760, height // max(len(rows), 1)
    img = Image.new("RGB", (w, rh * len(rows)), (250, 250, 252))
    d = ImageDraw.Draw(img)
    n = len(frames)
    x0, x1 = 120, w - 10
    xs = lambda i: x0 + (x1 - x0) * i / max(n - 1, 1)
    axis_col = [(220, 50, 50), (40, 150, 60), (50, 90, 220)]
    for r, (part, axes) in enumerate(rows):
        top = r * rh
        # Phase bands.
        for i, fr in enumerate(frames):
            c = PHASE_COLORS[phase_of(fr["frame"], pre, ph)]
            if c != PHASE_COLORS["pre"]:
                d.rectangle([xs(i) - 1, top, xs(i) + 1, top + rh - 2], fill=tuple(240 - (240 - v) // 8 for v in c))
        vals = [fr["rot"][part][a + k] for fr in frames for a in axes for k in (0, 3)]
        lo, hi = min(vals), max(vals)
        if hi - lo < 10:
            mid = (hi + lo) / 2
            lo, hi = mid - 5, mid + 5
        ys = lambda v: top + 6 + (rh - 14) * (1 - (v - lo) / (hi - lo))
        for a in axes:
            col = axis_col[a]
            tgt = [(xs(i), ys(fr["rot"][part][a + 3])) for i, fr in enumerate(frames)]
            for j in range(0, len(tgt) - 1, 2):
                d.line([tgt[j], tgt[j + 1]], fill=tuple(min(255, v + 90) for v in col), width=1)
            cur = [(xs(i), ys(fr["rot"][part][a])) for i, fr in enumerate(frames)]
            d.line(cur, fill=col, width=2)
        d.text((8, top + 4), part, fill=(20, 20, 20), font=font(15))
        d.text((8, top + 22), "%.0f..%.0f deg" % (lo, hi), fill=(110, 110, 110), font=font(12))
        d.text((8, top + 38), " ".join("xyz"[a] for a in axes), fill=(110, 110, 110), font=font(12))
        d.line([(0, top + rh - 1), (w, top + rh - 1)], fill=(210, 210, 215))
    return img


def main():
    out_dir = sys.argv[1]
    log = sys.argv[2] if len(sys.argv) > 2 else os.path.join(out_dir, "motion.json")
    out_png = sys.argv[3] if len(sys.argv) > 3 else os.path.join(out_dir, "motion_study.png")
    with open(log) as fh:
        data = json.load(fh)
    left = onion(out_dir, data)
    right = graphs(data, left.size[1])
    sheet = Image.new("RGB", (left.size[0] + right.size[0], max(left.size[1], right.size[1])), (255, 255, 255))
    sheet.paste(left, (0, 0))
    sheet.paste(right, (left.size[0], 0))
    sheet.save(out_png)
    print(out_png)


if __name__ == "__main__":
    main()
