"""Compose fourth-pass Scuba review boards from the final renders (Pillow)."""
import os, sys
from PIL import Image, ImageDraw, ImageFont

ROOT = r"C:\Users\Anwar\Documents\kitties"
EVI = os.path.join(ROOT, "redo-state", "cat3")
TMP = os.path.join(EVI, "v4_panels")
BG = (18, 17, 26)
FG = (240, 237, 232)
MUTED = (165, 160, 178)
ACCENT = (255, 178, 102)


def font(size, bold=True):
    for p in (r"C:\Windows\Fonts\segoeuib.ttf" if bold else r"C:\Windows\Fonts\segoeui.ttf",
              r"C:\Windows\Fonts\arialbd.ttf" if bold else r"C:\Windows\Fonts\arial.ttf"):
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def fit(path, w, h):
    im = Image.open(path).convert("RGB")
    s = max(w / im.width, h / im.height)
    im2 = im.resize((int(im.width * s + 0.5), int(im.height * s + 0.5)), Image.LANCZOS)
    x0 = (im2.width - w) // 2; y0 = (im2.height - h) // 2
    return im2.crop((x0, y0, x0 + w, y0 + h))


def strip(title, sub, items, cell, out, cols=6):
    """items: list of (path, caption). Horizontal strip with title bar + per-panel captions."""
    pad = 18; title_h = 86; cap_h = 54
    rows = (len(items) + cols - 1) // cols
    W = cols * cell + 2 * pad
    H = title_h + rows * (cell + cap_h) + pad
    im = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(im)
    d.text((pad, 14), title, font=font(36), fill=FG)
    d.text((pad, 56), sub, font=font(20, False), fill=MUTED)
    for i, (p, cap) in enumerate(items):
        x = pad + (i % cols) * cell
        y = title_h + (i // cols) * (cell + cap_h)
        im.paste(fit(p, cell, cell), (x, y))
        d.text((x + 8, y + cell + 12), cap, font=font(21), fill=ACCENT if "hand" in cap else FG)
    im.save(out)
    print("WROTE", out, im.size)


# ---------------- 6-frame scuba strips -------------------------------------------------------
T = {6: "t=0.20s", 18: "t=0.60s", 30: "t=1.00s", 42: "t=1.40s", 54: "t=1.80s", 66: "t=2.20s"}
WAVE = {6: "hand IN · centre chest · nose paw on nose", 18: "hand OUT · right chest (in front) · nose paw on nose",
        30: "hand IN · centre chest · nose paw on nose", 42: "hand OUT · right chest (in front) · nose paw on nose",
        54: "hand IN · centre chest · nose paw on nose", 66: "hand OUT · right chest (in front) · nose paw on nose"}
for view, title in (("front", "Scuba v4 — FRONT — 2.4 s seamless loop @ 30 fps"),
                    ("34", "Scuba v4 — 3/4 FRONT (az 24°) — 2.4 s seamless loop @ 30 fps")):
    items = [(os.path.join(TMP, f"v4_scuba_f{f:02d}_{view}.png"), f"{T[f]} · {WAVE[f]}") for f in sorted(T)]
    strip(title, "+X paw cupped on the pink nose (carried with the head; both eyes clear) · −X arm bent, hand IN FRONT of the chest, waving side-to-side · 2 bounces + splay · tail 3-bone wag",
          items, 700, os.path.join(EVI, "v4_scuba_strip_front.png" if view == "front" else "v4_scuba_strip_34.png"))

def fit_img(p, w, h):
    return fit(p, w, h) if isinstance(p, str) else p.resize((w, h), Image.LANCZOS)


# ---------------- before / after board -------------------------------------------------------
old = Image.open(os.path.join(EVI, "scuba_inengine_strip.png")).convert("RGB")
old_panels = [old.crop((i * 480, 0, (i + 1) * 480, 480)) for i in range(4)]
new_frames = [18, 30, 42, 54]
new_panels = [fit(os.path.join(TMP, f"v4_scuba_f{f:02d}_front.png"), 480, 480) for f in new_frames]
W = 1920; pad = 18; title_h = 92; rowlab = 46; H = title_h + rowlab + 480 + 14 + rowlab + 480 + pad
im = Image.new("RGB", (W, H), BG); d = ImageDraw.Draw(im)
d.text((pad, 14), "Scuba — BEFORE (shipped clean rig, owner playtest #3)  vs  AFTER (v4)", font=font(36), fill=FG)
d.text((pad, 58), "Before: paw at the cheek, free paw in the air beside the head / at the shoulder. After: +X paw physically on the nose (both eyes clear), −X hand bent in FRONT of the chest waving side-to-side.",
       font=font(19, False), fill=MUTED)
y = title_h
d.text((pad, y + 8), "BEFORE — old in-engine strip (4 phases): paw cups the cheek, gesture hand floats beside the head / at the shoulder edge", font=font(24), fill=(255, 140, 140))
y += rowlab
for i, p in enumerate(old_panels):
    im.paste(fit_img(p, 480, 480), (i * 480, y))
y += 480 + 14
d.text((pad, y + 8), "AFTER — Scuba v4 front (t=0.60 / 1.00 / 1.40 / 1.80 s): nose paw on the nose in every frame; the free hand stays in front of the chest, sweeping centre ↔ right chest", font=font(24), fill=(150, 235, 170))
y += rowlab
for i, p in enumerate(new_panels):
    im.paste(p, (i * 480, y))
im.save(os.path.join(EVI, "v4_scuba_before_after.png"))
print("WROTE", os.path.join(EVI, "v4_scuba_before_after.png"), im.size)


# ---------------- legacy clips spot-check sheet (unchanged actions) --------------------------
legacy = [("wave", "wave"), ("clap", "clap"), ("cheer", "cheer"), ("sit", "sit"),
          ("jump", "jump"), ("run", "run"), ("bow", "bow"), ("sleepy", "sleepy")]
items = []
for an, lb in legacy:
    pth = os.path.join(EVI, f"clip_{an}.png")
    if os.path.exists(pth):
        items.append((pth, f"{an} (legacy 1.0 s)"))
if len(items) == 8:
    strip("Other clips on the same rig — unchanged legacy Actions (carried from shipped clean pass, spot-check)",
          "18 legacy actions (1.0 s each) untouched by the Scuba fix: same rig, weights, mesh, bones, look; 19 actions total in the GLB (18 + scuba).",
          items, 440, os.path.join(EVI, "v4_legacy_clips_sheet.png"), cols=4)
