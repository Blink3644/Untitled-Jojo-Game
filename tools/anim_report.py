#!/usr/bin/env python3
"""One phone-sized report image for a linted clip (tools/anim_lint.gd):
<name>_lint.png, 1080 px wide: the verdict and each finding in plain words, the key
frames from the side and 3/4 views with the flagged parts circled, and a timeline of
where each finding happens over the move's phases.

    python3 tools/anim_report.py FRAMES_DIR OUT_DIR NAME
FRAMES_DIR holds the --write-movie frames (f########.png), the 3/4 frames
(q########.jpg), clip.json and lint.json. Needs Pillow.
"""
import json
import os
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from clip import font, phase_color, PHASE_COLORS  # noqa: E402

W = 1080
PAD = 24
BG = (24, 18, 30)
GOLD = (255, 214, 80)
RED = (255, 70, 70)
AMBER = (255, 170, 40)
GREEN = (90, 200, 120)
DIM = (190, 185, 200)
MAX_LINES = 9
GLOSSARY = {
    "hinge": "elbow/knee: bent backwards (hyperextended), folded past what a joint can, or bent sideways",
    "overshoot": "overshoot: a part's spring swings past the pose it was heading for",
    "slide": "foot slide: a foot on the ground moves along it (skids and dashes don't count)",
    "sink": "foot in floor: the sole goes below the ground",
    "cross": "feet cross: left foot passes the right (or both down, side by side)",
    "lift": "support foot: a foot holding the body up leaves the ground mid-move",
    "clip": "clipping: one fighter's voxels inside the other's (red cubes mark them in the clip)",
    "self_clip": "self clipping: a hand, forearm, shin or foot inside its own body",
    "filler": "joint filler: the hidden copy of the parent's inside that fills a joint; sticking out it shows as a bump (the ankle bug); red cubes in the clip",
    "lean": "lean: chest leaning too far, or the neck bent too far",
    "contact": "contact height: where the limb lands doesn't match the move's hit_zones tag",
}
MAX_ROWS = 4
CHECK_NAMES = {"hinge": "elbow/knee", "overshoot": "overshoot", "slide": "foot slide", "sink": "foot in floor",
               "cross": "feet cross", "lift": "support foot", "clip": "clipping", "self_clip": "self clipping",
               "filler": "joint filler", "lean": "lean", "contact": "contact height"}


def value_text(r):
    c, v, lim = r["check"], r["worst"], r["limit"]
    if c in ("hinge", "overshoot", "lean"):
        return "%.0f° (limit %.0f°)" % (v, lim)
    if c in ("slide", "sink", "lift"):
        return "%.0f cm (limit %.0f cm)" % (v * 100, lim * 100)
    if c == "cross":
        return "%.0f cm apart" % (v * 100) if lim > 0 else "crossed by %.0f cm" % (v * 100)
    if c == "contact":
        return "%.0f cm outside the band (borderline under %.0f cm)" % (v * 100, lim * 100)
    if c in ("clip", "self_clip", "filler"):
        return "%d voxels (limit %d)" % (v, lim)
    return ""


def group(findings):
    """One line per fighter for checks that hit many joints at once (filler, overshoot)."""
    out, by = [], {}
    for r in findings:
        if r["check"] not in ("filler", "overshoot"):
            out.append(r)
            continue
        k = (r["who"], r["check"], r["severity"])
        if k not in by:
            g = dict(r)
            g["joints"] = []
            g["spans"] = []
            by[k] = g
            out.append(g)
        g = by[k]
        g["joints"].append(r["note"].split(" at the ")[-1] if r["check"] == "filler" else r["note"].split(" swings")[0])
        g["spans"] = sorted(g["spans"] + r["spans"])
        if r["worst"] > g["worst"]:
            g["worst"], g["worst_frame"] = r["worst"], r["worst_frame"]
    for g in by.values():
        j = ", ".join(dict.fromkeys(g["joints"]))
        g["note"] = ("joint filler sticks out at the " + j) if g["check"] == "filler" else (j + " swing past their pose")
        merged = []
        for a, b in g["spans"]:
            if merged and a <= merged[-1][1] + 1:
                merged[-1][1] = max(merged[-1][1], b)
            else:
                merged.append([a, b])
        g["spans"] = merged
    return out


def frames_text(spans):
    parts = ["f%d" % a if a == b else "f%d-%d" % (a, b) for a, b in spans[:3]]
    return ", ".join(parts) + (" …" if len(spans) > 3 else "")


def wrap(d, text, f, width):
    words, lines, cur = text.split(), [], ""
    for w in words:
        t = (cur + " " + w).strip()
        if d.textlength(t, font=f) > width and cur:
            lines.append(cur)
            cur = w
        else:
            cur = t
    if cur:
        lines.append(cur)
    return lines


def pick_rows(clip, lint):
    """Key frames: the contact, then the worst frame of each bad finding, then warns."""
    rows = []

    def add(frame, label):
        for r in rows:
            if abs(r["frame"] - frame) <= 3:
                r["labels"].append(label)
                return
        rows.append({"frame": frame, "labels": [label]})

    for k in clip["keys"]:
        if k["label"].startswith(("contact", "hit 1", "catch")):
            add(k["frame"], k["label"].split(":")[0])
            break
    for sev in ("bad", "warn"):
        for r in lint["findings"]:
            if r["severity"] == sev:
                add(r["worst_frame"], CHECK_NAMES.get(r["check"], r["check"]))
    if not rows:
        add(clip["keys"][len(clip["keys"]) // 2]["frame"], "middle")
    rows = rows[:MAX_ROWS]
    rows.sort(key=lambda r: r["frame"])
    return rows


def crop_box(points, size, pad=70):
    """A square around the fighters; it may run past the frame (filled with the backdrop)."""
    xs = [p[0] for p in points]
    ys = [p[1] for p in points]
    if not xs:
        return (0, 0, size[0], size[1])
    x0, x1, y0, y1 = min(xs) - pad, max(xs) + pad, min(ys) - pad * 1.6, max(ys) + pad * 1.4
    side = max(x1 - x0, y1 - y0)
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    return (int(cx - side / 2), int(cy - side / 2), int(cx + side / 2), int(cy + side / 2))


def panel(frames_dir, frame, view, scr, marks, cell):
    """One view of one frame, cropped to the fighters, flagged parts circled."""
    path = os.path.join(frames_dir, ("f%08d.png" if view == 0 else "q%08d.jpg") % frame)
    if not os.path.exists(path):
        return Image.new("RGB", (cell, cell), (40, 34, 46))
    img = Image.open(path).convert("RGB")
    i0 = 0 if view == 0 else 2
    pts = [(v[i0], v[i0 + 1]) for who in scr.values() for v in who.values()]
    box = crop_box(pts, img.size)
    k = cell / (box[2] - box[0])
    img = img.crop(box)  # Pillow fills outside the frame with black
    img = img.resize((cell, cell), Image.LANCZOS)
    d = ImageDraw.Draw(img)
    for who, part, col, label in marks:
        v = scr.get(who, {}).get(part)
        if v is None:
            continue
        x, y = (v[i0] - box[0]) * k, (v[i0 + 1] - box[1]) * k
        r = 30 if label else 22
        d.ellipse((x - r, y - r, x + r, y + r), outline=(0, 0, 0), width=7)
        d.ellipse((x - r, y - r, x + r, y + r), outline=col, width=4)
        if not label:
            continue
        tw = d.textlength(label, font=font(20, True))
        tx = min(max(x - tw / 2, 4), cell - tw - 4)
        ty = y + r + 2 if y < cell - 60 else y - r - 26
        d.text((tx, ty), label, font=font(20, True), fill=col, stroke_width=3, stroke_fill=(0, 0, 0))
    d.text((10, 8), "side" if view == 0 else "3/4", font=font(22, True), fill=(255, 255, 255),
           stroke_width=3, stroke_fill=(0, 0, 0))
    return img


def report(frames_dir, out_png):
    with open(os.path.join(frames_dir, "clip.json")) as fh:
        clip = json.load(fh)
    with open(os.path.join(frames_dir, "lint.json")) as fh:
        lint = json.load(fh)
    findings = lint["findings"]
    bad = [r for r in findings if r["severity"] == "bad"]
    warn = [r for r in findings if r["severity"] == "warn"]
    rows = pick_rows(clip, lint)
    cell = (W - PAD * 3) // 2
    probe = ImageDraw.Draw(Image.new("RGB", (1, 1)))
    f_title, f_line, f_small = font(34, True), font(26), font(20)

    # Header and findings first, to size the sheet.
    lines = []
    for r in group(findings)[:MAX_LINES]:
        col = RED if r["severity"] == "bad" else AMBER
        who = r["id"]
        text = "%s: %s" % (who, r["note"])
        meta = "%s · %s" % (value_text(r), frames_text(r["spans"]))
        lines.append((col, wrap(probe, text, f_line, W - PAD * 2 - 34), meta))
    more = len(group(findings)) - MAX_LINES
    contacts = lint.get("contacts", [])
    head_h = 150 + sum(36 * len(t) + 30 for _, t, _ in lines) + (36 if more > 0 else 0) + 34 * min(len(contacts), 3) + 20
    row_h = 46 + cell + PAD
    checks = []
    for r in findings:
        if r["check"] not in checks:
            checks.append(r["check"])
    tl_h = 90 + 30 * len(checks) + 12 + sum(26 * len(wrap(probe, GLOSSARY.get(c, c), font(18), W - PAD * 2)) for c in checks)
    H = head_h + row_h * len(rows) + tl_h
    sheet = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(sheet)

    title = clip["title"].split("    ")[0]
    d.text((PAD, 18), title, font=f_title, fill=GOLD)
    fighters = clip["title"].split("    ")[1] if "    " in clip["title"] else ""
    d.text((PAD, 62), fighters, font=f_small, fill=DIM)
    if not findings:
        chip, col = "PASS: nothing flagged", GREEN
    else:
        chip = "%d bad, %d to check" % (len(bad), len(warn))
        col = RED if bad else AMBER
    tw = d.textlength(chip, font=font(28, True))
    d.rounded_rectangle((PAD, 96, PAD + tw + 28, 138), 10, fill=col)
    d.text((PAD + 14, 101), chip, font=font(28, True), fill=(20, 12, 20))
    y = 156
    for col, text, meta in lines:
        d.ellipse((PAD, y + 8, PAD + 18, y + 26), fill=col)
        for t in text:
            d.text((PAD + 34, y), t, font=f_line, fill=(255, 255, 255))
            y += 36
        d.text((PAD + 34, y - 4), meta, font=f_small, fill=DIM)
        y += 30
    if more > 0:
        d.text((PAD + 34, y), "+ %d more in the lint log" % more, font=f_small, fill=DIM)
        y += 36
    for c in contacts[:3]:
        ok = c["ok"] or c.get("off", 1) <= 0.05
        t = "Contact hit %d: tagged %s, lands %s (%s at %.2f m; neck %.2f, waist %.2f)" % (
            c["hit"], c["tag"], c["landed"], c["limb"].replace("_", " "), c["height"], c["neck"], c["waist"])
        d.text((PAD, y), ("✓ " if ok else "✗ ") + t, font=f_small, fill=GREEN if ok else RED)
        y += 34

    # Key frames: side | 3/4, flagged parts circled.
    y = head_h
    screen = lint["screen"]
    for row in rows:
        f = row["frame"]
        ms = f * 1000 // 60
        ph = clip["phases"][f] if f < len(clip["phases"]) else ""
        d.text((PAD, y + 8), "f%d · %d ms · %s" % (f, ms, ph), font=font(24, True), fill=(255, 255, 255))
        lab = ", ".join(dict.fromkeys(row["labels"]))
        d.text((W - PAD - d.textlength(lab, font=f_small), y + 12), lab, font=f_small, fill=GOLD)
        marks, named = [], set()
        for r in findings:
            if any(a - 2 <= f <= b + 2 for a, b in r["spans"]):
                col = RED if r["severity"] == "bad" else AMBER
                name = CHECK_NAMES.get(r["check"], r["check"])
                marks.append((r["who"], r["part"], col, "" if name in named else name))
                named.add(name)
                if r.get("other_part"):
                    marks.append(("b" if r["who"] == "a" else "a", r["other_part"], col, ""))
        seen, uniq = set(), []
        for m in marks:
            if (m[0], m[1]) not in seen:
                seen.add((m[0], m[1]))
                uniq.append(m)
        scr = screen[f] if f < len(screen) else {}
        for view in (0, 1):
            img = panel(frames_dir, f, view, scr, uniq, cell)
            sheet.paste(img, (PAD + view * (cell + PAD), y + 44))
        y += row_h

    # Timeline: phases, then one row per check with its spans.
    n = max(len(clip["phases"]), 1)
    x0, x1 = PAD + 150, W - PAD
    ty = y + 10
    for i, p in enumerate(clip["phases"]):
        d.rectangle((x0 + (x1 - x0) * i / n, ty, x0 + (x1 - x0) * (i + 1) / n, ty + 22), fill=phase_color(p))
    d.text((PAD, ty), "phase", font=f_small, fill=DIM)
    for row in rows:
        x = x0 + (x1 - x0) * (row["frame"] + 0.5) / n
        d.line((x, ty - 6, x, ty + 28), fill=(255, 255, 255), width=2)
    ty += 34
    for c in checks:
        d.text((PAD, ty), CHECK_NAMES.get(c, c), font=f_small, fill=(230, 230, 235))
        d.rectangle((x0, ty + 4, x1, ty + 20), fill=(40, 34, 46))
        for r in findings:
            if r["check"] != c:
                continue
            col = RED if r["severity"] == "bad" else AMBER
            for a, b in r["spans"]:
                d.rectangle((x0 + (x1 - x0) * a / n, ty + 4, x0 + (x1 - x0) * (b + 1) / n, ty + 20), fill=col)
        ty += 30
    lx = x0
    for name in ("stance", "dash", "startup", "active", "hitstop", "recovery"):
        if not any(p.startswith(name) for p in clip["phases"]):
            continue
        d.rectangle((lx, ty + 8, lx + 14, ty + 22), fill=PHASE_COLORS[name])
        d.text((lx + 18, ty + 4), name, font=font(17), fill=DIM)
        lx += 30 + d.textlength(name, font=font(17))
    ty += 40
    for c in checks:
        for t in wrap(d, GLOSSARY.get(c, c), font(18), W - PAD * 2):
            d.text((PAD, ty), t, font=font(18), fill=DIM)
            ty += 26
    sheet.save(out_png)


def main():
    frames_dir, out_dir, name = sys.argv[1], sys.argv[2], sys.argv[3]
    os.makedirs(out_dir, exist_ok=True)
    out = os.path.join(out_dir, name + "_lint.png")
    report(frames_dir, out)
    with open(os.path.join(frames_dir, "lint.json")) as fh:
        lint = json.load(fh)
    lint.pop("screen", None)
    with open(os.path.join(out_dir, name + "_lint.json"), "w") as fh:
        json.dump(lint, fh, indent=1)
    print(out)


if __name__ == "__main__":
    main()
