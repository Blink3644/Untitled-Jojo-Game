#!/usr/bin/env python3
"""Turns a tools/clip.gd run into the review set: <name>_full_speed.mp4 (60 fps),
<name>_half_speed.mp4 (the same frames at 30 fps) and <name>_storyboard.png (the key
frames clip.gd marked, labelled, on one sheet about 1600 px wide, with a phase timeline).

    python3 tools/clip.py FRAMES_DIR OUT_DIR NAME
FRAMES_DIR holds the --write-movie frames (f00000000.png ...) and clip.json.
Needs ffmpeg and Pillow.
"""
import json
import os
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

SHEET_W = 1600
COLS = 3
MAX_PANELS = 9
BG = (24, 18, 30)
GOLD = (255, 214, 80)
PHASE_COLORS = {"stance": (90, 86, 100), "dash": (70, 150, 210), "startup": (230, 180, 60),
                "active": (240, 80, 70), "hitstop": (255, 255, 255), "recovery": (90, 170, 110),
                "clash": (200, 120, 200), "hold": (200, 120, 200), "recovered": (90, 86, 100)}


def font(size, bold=False):
    names = ["DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf"]
    for d in ("/usr/share/fonts/truetype/dejavu", "/usr/share/fonts/TTF", "C:/Windows/Fonts"):
        for n in names + (["arialbd.ttf"] if bold else ["arial.ttf"]):
            p = os.path.join(d, n)
            if os.path.exists(p):
                return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def encode(frames_dir, out, fps):
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", str(fps),
                    "-i", os.path.join(frames_dir, "f%08d.png"), "-c:v", "libx264",
                    "-pix_fmt", "yuv420p", "-crf", "20", "-movflags", "+faststart", out], check=True)


def phase_color(name):
    for k, c in PHASE_COLORS.items():
        if name.startswith(k):
            return c
    return PHASE_COLORS["recovery"] if name else PHASE_COLORS["stance"]


def pick_keys(keys, last_frame):
    """Drops repeats and trims to MAX_PANELS, keeping the first, last and contact frames."""
    seen, out = set(), []
    for k in keys:
        f = min(max(k["frame"], 0), last_frame)
        if f in seen:
            continue
        seen.add(f)
        out.append({"frame": f, "label": k["label"]})
    out.sort(key=lambda k: k["frame"])
    while len(out) > MAX_PANELS:
        # Drop the least important middle panel: wind-ups and repeated barrage hits first.
        mid = out[1:-1]
        drop = next((k for k in mid if k["label"].startswith("hit ")), None) \
            or next((k for k in mid if k["label"] in ("wind-up", "stance")), None) or mid[len(mid) // 2]
        out.remove(drop)
    return out


def storyboard(frames_dir, data, out_png):
    keys = pick_keys(data["keys"], data["frames"] - 1)
    first = Image.open(os.path.join(frames_dir, "f%08d.png" % 0))
    fw, fh = first.size
    pad = 16
    pw = (SHEET_W - pad * (COLS + 1)) // COLS
    ph = int(pw * fh / fw)
    rows = (len(keys) + COLS - 1) // COLS
    head, foot, cap = 64, 96, 34
    sheet = Image.new("RGB", (SHEET_W, head + rows * (ph + cap + pad) + foot), BG)
    d = ImageDraw.Draw(sheet)
    d.text((pad, 14), data["title"], font=font(32, True), fill=GOLD)
    for i, k in enumerate(keys):
        img = Image.open(os.path.join(frames_dir, "f%08d.png" % k["frame"])).convert("RGB")
        img = img.resize((pw, ph), Image.LANCZOS)
        x = pad + (i % COLS) * (pw + pad)
        y = head + (i // COLS) * (ph + cap + pad)
        sheet.paste(img, (x, y))
        hot = k["label"].startswith(("contact", "catch", "knee", "headbutt", "hit "))
        d.rectangle((x - 2, y - 2, x + pw + 1, y + ph + 1), outline=GOLD if hot else (90, 80, 100), width=3)
        ms = k["frame"] * 1000 // 60
        d.text((x + 2, y + ph + 6), "%d  %s" % (i + 1, k["label"]), font=font(20, True), fill=(255, 255, 255))
        t = "f%d · %d ms" % (k["frame"], ms)
        d.text((x + pw - d.textlength(t, font=font(16)) - 2, y + ph + 9), t, font=font(16), fill=(190, 185, 200))
    # Timeline: one coloured cell per render frame, key frames ticked and numbered.
    phases = data["phases"]
    n = max(len(phases), 1)
    tx0, tx1 = pad, SHEET_W - pad
    ty = sheet.size[1] - foot + 16
    for i, p in enumerate(phases):
        x = tx0 + (tx1 - tx0) * i / n
        d.rectangle((x, ty, tx0 + (tx1 - tx0) * (i + 1) / n, ty + 26), fill=phase_color(p))
    for i, k in enumerate(keys):
        x = tx0 + (tx1 - tx0) * (k["frame"] + 0.5) / n
        d.line((x, ty - 6, x, ty + 32), fill=(255, 255, 255), width=2)
        d.text((x + 3, ty - 10), str(i + 1), font=font(14, True), fill=(255, 255, 255))
    lx = tx0
    for name in ("stance", "dash", "startup", "active", "hitstop", "recovery", "clash", "hold"):
        if not any(p.startswith(name) for p in phases):
            continue
        d.rectangle((lx, ty + 40, lx + 16, ty + 56), fill=PHASE_COLORS[name])
        d.text((lx + 22, ty + 39), name, font=font(16), fill=(220, 220, 230))
        lx += 34 + d.textlength(name, font=font(16))
    note = "%d frames at 60 fps = %.2f s" % (n, n / 60)
    d.text((tx1 - d.textlength(note, font=font(16)), ty + 39), note, font=font(16), fill=(190, 185, 200))
    sheet.save(out_png)


def main():
    frames_dir, out_dir, name = sys.argv[1], sys.argv[2], sys.argv[3]
    with open(os.path.join(frames_dir, "clip.json")) as fh:
        data = json.load(fh)
    os.makedirs(out_dir, exist_ok=True)
    outs = [os.path.join(out_dir, name + s) for s in ("_full_speed.mp4", "_half_speed.mp4", "_storyboard.png")]
    encode(frames_dir, outs[0], 60)
    encode(frames_dir, outs[1], 30)
    storyboard(frames_dir, data, outs[2])
    print("\n".join(outs))


if __name__ == "__main__":
    main()
