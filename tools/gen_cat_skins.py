"""Pattern-aware per-cat 2D skins for the owner-directed shared legacy Kitten body.

Playtest-2 pass (owner feedback item 6): the first pass recoloured the tabby atlas per coat,
so every cat was a tabby recolour. This generator now paints *real coat patterns* in UV space
using 3D knowledge of the legacy mesh:

  - `redo-state/cats2/uv_pos.png`  = model-space rest position of every atlas texel (baked from
    the GLB by tests/cat_uvbake.gd from the mesh's own UV/vertex data);
  - `redo-state/cats2/uv_bone.png` = dominant skeleton region of every texel;
  - `assets/cats/kitten_body_Image_0.jpg` = the legacy body's own fur atlas.

From those + the Catalog coat data we derive per-cat masks in 3D (so they are continuous across
UV seams): white chest bib / muzzle / socks and black cap (tuxedo), grey-blue cap + eye patch
(bicolor), pale body with dark face/ears/paws/tail mask + snow spots (points), calico patches
(cream/orange/charcoal), speckle / sesame / pearl / snow dots, retro silver + charcoal saddle
and tech trim. Tabby stripes are kept *only* for `pattern == "tabby"` cats: all other patterns
use high-pass fur-strand detail, which removes the source atlas's tabby bands while preserving
fur texture. No external art is added; every output pixel derives from the legacy atlas plus
this project's Catalog palette and mesh geometry.

Usage: python tools/gen_cat_skins.py
Outputs: assets/skins/<cat-id>.png (1024x1024) + redo-state/cats2/skins_manifest.json
"""
from __future__ import annotations
import json
import re
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ATLAS = ROOT / "assets" / "cats" / "kitten_body_Image_0.jpg"
OUT_DIR = ROOT / "assets" / "skins"
CATALOG = ROOT / "content" / "catalog.gd"
UV_POS = ROOT / "redo-state" / "cats2" / "uv_pos.png"
UV_BONE = ROOT / "redo-state" / "cats2" / "uv_bone.png"
MANIFEST = ROOT / "redo-state" / "cats2" / "skins_manifest.json"
LEGACY_MANIFEST = ROOT / "redo-state" / "cats" / "skins_manifest.json"
SIZE = 1024

ORDER = ["tigrou", "mochi", "flocon", "button", "citron", "ombre", "miette", "pistache",
         "msemen-kitty", "couscous-cat", "microwave-kitty", "boba-cat", "companion", "boiler-cat"]


# ---------------------------------------------------------------------------
# small math helpers
# ---------------------------------------------------------------------------
def srgb_to_lin(c):
    c = np.asarray(c, dtype=np.float64)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def lin_to_srgb(c):
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * (c ** (1.0 / 2.4)) - 0.055)


def hex_rgb(h):
    h = h.strip().lstrip("#")
    return np.array([int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)], dtype=np.float64) / 255.0


def tlin(h):
    """Palette hex → linear colour with a soft highlight roll-off: near-white creams are pulled
    down (~25-30% linear at white) so pale cats (Flocon, Miette, Companion) keep readable eyes,
    nose and coat markings under the studio / game lights instead of blowing out."""
    lin = srgb_to_lin(hex_rgb(h))
    lum = float(np.dot(lin, [0.2126, 0.7152, 0.0722]))
    if lum > 0.40:
        lin = lin * (1.0 - 0.32 * min(1.0, (lum - 0.40) / 0.60))
    return lin


def sstep(a, b, x):
    den = np.asarray(b, dtype=np.float64) - np.asarray(a, dtype=np.float64)
    den = np.where(np.abs(den) < 1e-9, 1e-9, den)
    t = np.clip((np.asarray(x, dtype=np.float64) - a) / den, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def ell3(x, y, z, c, r, soft=(0.72, 1.02)):
    q = np.sqrt(((x - c[0]) / r[0]) ** 2 + ((y - c[1]) / r[1]) ** 2 + ((z - c[2]) / r[2]) ** 2)
    return 1.0 - sstep(soft[0], soft[1], q)


def box_blur(a, r):
    """Separable box blur via cumulative sums (edge-clamped), radius r pixels."""
    k = 2 * r + 1
    p = np.pad(a, ((r, r), (0, 0)), mode="edge")
    cs = np.cumsum(p, axis=0)
    out = (cs[k - 1:, :] - np.concatenate([np.zeros((1, a.shape[1])), cs[:-k, :]], axis=0)) / k
    p = np.pad(out, ((0, 0), (r, r)), mode="edge")
    cs = np.cumsum(p, axis=1)
    out = (cs[:, k - 1:] - np.concatenate([np.zeros((a.shape[0], 1)), cs[:, :-k]], axis=1)) / k
    return out


# ---------------------------------------------------------------------------
# Catalog parsing (coat + pattern traits)
# ---------------------------------------------------------------------------
def parse_cats():
    text = CATALOG.read_text(encoding="utf-8")
    out = {}
    starts = [(m.start(), m.group(1)) for m in re.finditer(r'"id":\s*"([a-z0-9\-]+)"', text)]
    for i, (pos, cid) in enumerate(starts):
        nxt = starts[i + 1][0] if i + 1 < len(starts) else min(len(text), pos + 3200)
        chunk = text[pos:nxt]
        cm = re.search(r'"coat":\s*\{(.*?)\n\s*\}', chunk, re.S)
        if not cm:
            continue
        body = cm.group(1)

        def col(key, fallback=None):
            mm = re.search(r'"%s":\s*"(#[0-9A-Fa-f]{6})"' % key, body)
            if mm:
                return mm.group(1)
            return fallback

        def flag(key):
            return bool(re.search(r'"%s":\s*true' % key, body))

        def word(key):
            mm = re.search(r'"%s":\s*"([a-z_]+)"' % key, body)
            return mm.group(1) if mm else ""

        patches = re.findall(r'\{\s*"part":\s*"([a-z_]+)",\s*"color":\s*"(#[0-9A-Fa-f]{6})"\s*\}', body)
        base, stripe, cream = col("base"), col("stripe"), col("cream")
        if not (base and stripe and cream):
            continue
        out[cid] = {
            "base": base, "stripe": stripe, "cream": cream,
            "belly": col("belly", cream), "nose": col("nose", "#EA8D8C"),
            "inner_ear": col("inner_ear", "#F3B5A6"), "eye": col("eye", "#6C8DB8"),
            "eye2": col("eye2", col("eye", "#6C8DB8")),
            "pattern": word("pattern") or "tabby",
            "bib": flag("bib"), "socks": flag("socks"), "blaze": flag("blaze"),
            "mask": flag("mask"), "freckles": flag("freckles"), "dorsal": flag("dorsal"),
            "visor": flag("visor"), "forehead_square": flag("forehead_square"),
            "eye_patch": word("eye_patch"), "eye_patch_color": col("eye_patch_color", stripe),
            "spots": word("spots"), "patches": patches,
        }
    return out


# ---------------------------------------------------------------------------
# Fur shading detail from the source atlas
# ---------------------------------------------------------------------------
def fur_detail(src_rgb, lum):
    """High-pass luminance detail (removes the source atlas's tabby bands, keeps fur strands).
    Radius 30 px flattens the ~20-40 px tabby stripes; the clamped 0.66–1.45 range keeps only
    fine fur-strand contrast so non-tabby patterns never inherit tabby banding or UV-island
    seam lines from the source's broad luminance."""
    lm = box_blur(lum, 30)
    hp = np.clip(lum / np.maximum(lm, 1e-4), 0.66, 1.45) ** 0.95
    return hp


def source_weights(src_rgb, lum):
    r, g, b = src_rgb[..., 0], src_rgb[..., 1], src_rgb[..., 2]
    mx = src_rgb.max(-1)
    mn = src_rgb.min(-1)
    d = mx - mn
    s = np.where(mx > 1e-6, d / np.maximum(mx, 1e-6), 0.0)
    dd = np.maximum(d, 1e-6)
    h = np.where(mx == r, ((g - b) / dd) % 6.0, np.where(mx == g, (b - r) / dd + 2.0, (r - g) / dd + 4.0)) / 6.0
    h = np.where(d > 1e-6, h, 0.0)
    v = mx
    warm = sstep(0.10, 0.22, s)
    w_stripe = sstep(0.385, 0.285, v) * warm
    w_cream = sstep(0.55, 0.72, v) * (1.0 - sstep(0.42, 0.62, s) * 0.55)
    w_base = np.clip(1.0 - w_stripe - w_cream, 0.0, 1.0)
    tot = np.maximum(w_stripe + w_cream + w_base, 1e-6)
    w_stripe, w_cream, w_base = w_stripe / tot, w_cream / tot, w_base / tot
    neutral = 1.0 - sstep(0.07, 0.19, s)
    pink = sstep(0.12, 0.20, s) * (1.0 - sstep(0.32, 0.46, s)) * sstep(0.62, 0.74, v) * sstep(0.075, 0.035, h)
    pink = np.maximum(pink, sstep(0.12, 0.20, s) * (1.0 - sstep(0.34, 0.48, s)) * sstep(0.62, 0.74, v) * sstep(0.925, 0.965, h))
    pink = pink * (1.0 - neutral)
    return {"w_stripe": w_stripe, "w_cream": w_cream, "w_base": w_base, "neutral": neutral,
            "pink": pink, "sat": s, "v": v, "hue": h}


class Painter:
    def __init__(self, src_rgb, coat, x, y, z, bone, cov):
        self.src = src_rgb
        self.coat = coat
        self.x, self.y, self.z = x, y, z
        self.bone = bone
        self.cov = cov
        lin = srgb_to_lin(src_rgb)
        self.lum = 0.2126 * lin[..., 0] + 0.7152 * lin[..., 1] + 0.0722 * lin[..., 2]
        self.detail = fur_detail(src_rgb, self.lum)
        self.sw = source_weights(src_rgb, self.lum)
        self.out = np.zeros_like(lin)

    # --- layer builders -----------------------------------------------------
    def layer_tabby(self):
        c = self.coat
        tb, ts, tc = tlin(c["base"]), tlin(c["stripe"]), tlin(c["cream"])
        ref_base = float(srgb_to_lin(0.46))
        ref_stripe = float(srgb_to_lin(0.30))
        ref_cream = float(srgb_to_lin(0.74))
        rb = np.clip(self.lum / ref_base, 0.42, 1.90) ** 0.82
        rs = np.clip(self.lum / ref_stripe, 0.46, 1.72) ** 0.70
        rc = np.clip(self.lum / ref_cream, 0.32, 2.00) ** 0.86
        ts_eff = ts * 0.70 + tb * 0.30
        self.out = (tb[None, None, :] * rb[..., None] * 1.06 * self.sw["w_base"][..., None]
                    + ts_eff[None, None, :] * rs[..., None] * self.sw["w_stripe"][..., None]
                    + tc[None, None, :] * rc[..., None] * self.sw["w_cream"][..., None])

    def layer_base(self, base_hex=None, mul=1.0):
        """Flat pattern base: one coat colour × high-pass fur detail (no tabby bands at all).
        Pattern markings are then painted explicitly through the 3D region masks, so solid /
        tuxedo / points / calico / retro cats never inherit the source tabby stripes."""
        c = self.coat
        tb = tlin(base_hex or c["base"])
        self.out = (tb[None, None, :] * mul) * self.detail[..., None]

    # --- blending -----------------------------------------------------------
    def blend(self, mask, color_hex_or_lin, strength=1.0, detail=True):
        m = np.clip(mask * strength, 0.0, 1.0)[..., None]
        col = tlin(color_hex_or_lin) if isinstance(color_hex_or_lin, str) else np.asarray(color_hex_or_lin, dtype=np.float64)
        d = self.detail[..., None] if detail else 1.0
        self.out = self.out * (1.0 - m) + (col[None, None, :] * d) * m

    def blend_lin(self, mask, col_lin, strength=1.0, detail=True):
        self.blend(mask, col_lin, strength, detail)

    # --- region masks -------------------------------------------------------
    def regions(self):
        x, y, z, b = self.x, self.y, self.z, self.bone
        head = sstep(0.448, 0.478, y)
        eye_l = np.sqrt((x + 0.043) ** 2 + (y - 0.573) ** 2 + (z + 0.20) ** 2)
        eye_r = np.sqrt((x - 0.043) ** 2 + (y - 0.573) ** 2 + (z + 0.20) ** 2)
        eye_protect = np.clip(1.0 - sstep(0.024, 0.040, np.minimum(eye_l, eye_r)), 0.0, 1.0)
        muzzle = np.maximum(ell3(x, y, z, (0, 0.497, -0.205), (0.084, 0.050, 0.078)),
                            ell3(x, y, z, (0, 0.468, -0.165), (0.058, 0.034, 0.058)))
        muzzle *= sstep(-0.10, -0.16, z)
        ears = sstep(0.628, 0.660, y)
        ears_l = ears * sstep(-0.03, -0.07, x)
        ears_r = ears * sstep(0.03, 0.07, x)
        paw_l = (b == 7).astype(float)
        paw_r = (b == 5).astype(float)
        paws = np.maximum(paw_l, paw_r)
        lower_legs = sstep(0.125, 0.080, y) * (1.0 - head)
        tail = (b == 9).astype(float)
        front = sstep(-0.05, -0.12, z)
        hw_bib = 0.072 + 0.062 * sstep(0.11, 0.43, y)
        bib = (1.0 - sstep(hw_bib - 0.028, hw_bib + 0.028, np.abs(x))) * sstep(0.065, 0.13, y) * (1.0 - sstep(0.462, 0.486, y)) * front
        belly = ell3(x, y, z, (0, 0.155, -0.115), (0.105, 0.115, 0.085)) * sstep(-0.015, -0.075, z)
        back = sstep(-0.01, 0.05, z) * (1.0 - head)
        return {"head": head, "eye_protect": eye_protect, "muzzle": muzzle, "ears": ears,
                "ears_l": ears_l, "ears_r": ears_r, "paws": paws, "paw_l": paw_l, "paw_r": paw_r,
                "lower_legs": lower_legs, "tail": tail, "front": front, "bib": bib, "belly": belly, "back": back}

    def dots(self, centres, radius, color, strength=0.9, allowed=None, soft=0.45, jitter=0.35, seed=7):
        """Paint round 3D dots at given model-space centres (fur-coherent across UV seams)."""
        rng = np.random.default_rng(seed)
        cov_idx = np.flatnonzero((self.cov & (allowed if allowed is not None else np.ones_like(self.cov, dtype=bool))).ravel())
        if len(cov_idx) == 0:
            return
        px = self.x.ravel()[cov_idx]
        py = self.y.ravel()[cov_idx]
        pz = self.z.ravel()[cov_idx]
        gain = np.zeros(len(cov_idx), dtype=np.float64)
        for _ in range(centres):
            ci = cov_idx[int(rng.integers(0, len(cov_idx)))]
            cx, cy, cz = self.x.ravel()[ci], self.y.ravel()[ci], self.z.ravel()[ci]
            r = radius * (1.0 - jitter + 2.0 * jitter * rng.random())
            d = np.sqrt((px - cx) ** 2 + (py - cy) ** 2 + (pz - cz) ** 2)
            a = 1.0 - sstep(r * soft, r, d)
            gain = np.maximum(gain, a)
        m = np.zeros(self.x.size, dtype=np.float64)
        m[cov_idx] = gain
        m = m.reshape(self.x.shape)
        self.blend(m, color, strength)

    # --- pattern painters ---------------------------------------------------
    def paint(self):
        pat = self.coat["pattern"]
        R = self.regions()
        if pat == "tabby":
            self.paint_tabby(R)
        elif pat == "tuxedo":
            self.paint_tuxedo(R)
        elif pat == "bicolor":
            self.paint_bicolor(R)
        elif pat == "points":
            self.paint_points(R)
        elif pat == "calico":
            self.paint_calico(R)
        elif pat == "speckle":
            self.paint_speckle(R)
        elif pat == "retro":
            self.paint_retro(R)
        else:
            self.paint_solid(R)
        self.finish(R)

    def paint_solid(self, R):
        c = self.coat
        cid = str(c.get("id", ""))
        self.layer_base()
        # soft darker dorsal saddle keeps solid coats readable in the 3/4 & rear chase view
        saddle = R["back"] * ell3(self.x, self.y, self.z, (0, 0.30, 0.05), (0.12, 0.15, 0.17)) * (1.0 - 0.8 * R["eye_protect"])
        self.blend(saddle, c["stripe"], 0.18 if cid != "ombre" else 0.30)
        # cream / light markings carried by solid cats (muzzle always; bib/socks by trait)
        self.blend(R["muzzle"] * (1.0 - 0.6 * R["eye_protect"]), c["cream"], 0.93)
        self.blend(ell3(self.x, self.y, self.z, (0, 0.468, -0.165), (0.06, 0.034, 0.06)), c["cream"], 0.85)
        if c["bib"]:
            self.blend(R["bib"], c["cream"], 0.86)
            self.blend(R["belly"], c["belly"], 0.85)
        else:
            # ombre: lighter violet belly patch, no cream bib
            self.blend(R["belly"], c["belly"], 0.78)
        if c["socks"]:
            self.blend(np.maximum(R["paws"], R["lower_legs"] * 0.95), c["cream"], 0.86 if cid != "ombre" else 0.72)
        self.blend(R["ears"] * 0.5, c["stripe"], 0.38)
        if cid == "companion":
            # pocket pal: warm peach saddle + cream belly
            self.blend(R["belly"], c["cream"], 0.7)
            self.blend(R["ears"] * 0.6, c["base"], 0.45)
        if c["spots"] == "pearl":
            allowed = (R["back"] * 0.9 + R["head"] * 0.7 + R["belly"] * 0.5) * (1.0 - R["eye_protect"]) * (1.0 - R["muzzle"])
            self.dots(18, 0.024, c["stripe"], 0.92, allowed > 0.25, seed=41)
            self.dots(7, 0.040, c["stripe"], 0.5, allowed > 0.5, seed=42)
        if cid == "miette":
            # cream longhair: soft warm undercoat on back + slightly deeper ear tips
            self.blend(ell3(self.x, self.y, self.z, (0, 0.32, 0.07), (0.13, 0.16, 0.16)) * R["back"], c["stripe"], 0.30)
            self.blend(R["ears"], c["stripe"], 0.36)

    def paint_tabby(self, R):
        c = self.coat
        self.layer_tabby()
        # tidy the rear: dark back-fur shadows were muddy from the chase camera (v1 fix kept)
        if c["freckles"]:
            # cheek freckles: three little dots per side on the muzzle sides
            for s in (-1.0, 1.0):
                for k in range(3):
                    cx = s * (0.058 + 0.012 * k)
                    cy = 0.532 - 0.008 * (k % 2)
                    cz = -0.212 + 0.006 * k
                    m = ell3(self.x, self.y, self.z, (cx, cy, cz), (0.0075, 0.006, 0.008), (0.6, 1.0))
                    self.blend(m, c["stripe"], 0.82, detail=False)
        if c["spots"] == "sesame":
            allowed = (R["back"] + R["head"] * 0.8 + R["front"] * 0.7) * (1.0 - R["eye_protect"]) * (1.0 - 0.9 * R["muzzle"])
            self.dots(52, 0.008, "#6E3F17", 0.85, allowed > 0.35, seed=23)
            self.dots(18, 0.013, c["cream"], 0.65, allowed > 0.45, seed=24)
        if c["forehead_square"]:
            x, y, z = self.x, self.y, self.z
            outer = (1.0 - sstep(0.040, 0.050, np.abs(x))) * sstep(0.585, 0.602, y) * (1.0 - sstep(0.652, 0.668, y)) * sstep(-0.115, -0.155, z)
            inner = (1.0 - sstep(0.025, 0.034, np.abs(x))) * sstep(0.603, 0.615, y) * (1.0 - sstep(0.638, 0.652, y)) * sstep(-0.125, -0.160, z)
            core = (1.0 - sstep(0.010, 0.017, np.abs(x))) * sstep(0.614, 0.624, y) * (1.0 - sstep(0.630, 0.640, y)) * sstep(-0.13, -0.165, z)
            self.blend(outer, "#8B4E1F", 0.86)
            self.blend(inner, "#C5843C", 0.80)
            self.blend(core, c["base"], 0.7)

    def paint_tuxedo(self, R):
        c = self.coat
        x, y, z = self.x, self.y, self.z
        self.layer_base()
        # charcoal/black cap: keep ears + top of head + back deep; white markings painted on top
        self.blend(R["ears"], c["base"], 0.70, detail=False)
        white = np.maximum.reduce([R["muzzle"], R["bib"], R["belly"], R["paws"] * 0.96, R["lower_legs"] * 0.96])
        if c["blaze"]:
            blaze = (1.0 - sstep(0.014, 0.030, np.abs(x))) * sstep(0.532, 0.566, y) * (1.0 - sstep(0.642, 0.668, y)) * sstep(-0.118, -0.160, z) * R["head"]
            white = np.maximum(white, blaze)
        if c["eye_patch"]:
            s = -1.0 if c["eye_patch"] == "left" else 1.0
            ep = ell3(x, y, z, (s * 0.052, 0.575, -0.21), (0.058, 0.058, 0.086)) * R["head"] * (1.0 - 0.8 * R["muzzle"])
            self.blend(ep, c["eye_patch_color"], 0.92)
        self.blend(white * (1.0 - R["eye_protect"]), c["cream"], 0.96)
        # tiny white chin / chest fluff highlights stay crisp
        self.blend(R["muzzle"] * (1.0 - R["eye_protect"]), c["cream"], 0.66)

    def paint_bicolor(self, R):
        c = self.coat
        x, y, z = self.x, self.y, self.z
        self.layer_base()
        # grey-blue cap over crown, ears and upper back; white lower face, chest, belly, socks
        self.blend(ell3(x, y, z, (0, 0.66, -0.06), (0.135, 0.06, 0.14)) * R["head"], c["stripe"], 0.55)
        self.blend(R["ears"], c["stripe"], 0.72)
        self.blend(ell3(x, y, z, (0, 0.32, 0.06), (0.13, 0.15, 0.16)) * R["back"], c["stripe"], 0.42)
        if c["eye_patch"]:
            s = -1.0 if c["eye_patch"] == "left" else 1.0
            ep = ell3(x, y, z, (s * 0.052, 0.575, -0.21), (0.060, 0.060, 0.088)) * R["head"] * (1.0 - 0.85 * R["muzzle"])
            self.blend(ep, c["eye_patch_color"], 0.95)
        white = np.maximum.reduce([R["muzzle"], R["bib"], R["belly"], R["paws"] * 0.96, R["lower_legs"] * 0.94])
        if c["blaze"]:
            blaze = (1.0 - sstep(0.016, 0.034, np.abs(x))) * sstep(0.530, 0.562, y) * (1.0 - sstep(0.640, 0.664, y)) * sstep(-0.118, -0.160, z) * R["head"]
            white = np.maximum(white, blaze)
        self.blend(white * (1.0 - 0.65 * R["eye_protect"]), c["cream"], 0.94)

    def paint_points(self, R):
        c = self.coat
        x, y, z = self.x, self.y, self.z
        self.layer_base()
        point = c["stripe"]
        core = srgb_to_lin(hex_rgb(point)) * 0.82
        face = ell3(x, y, z, (0.0, 0.590, -0.180), (0.106, 0.078, 0.105)) * sstep(-0.055, -0.135, z) * (1.0 - 0.92 * R["muzzle"])
        face = np.maximum(face, ell3(x, y, z, (0, 0.545, -0.185), (0.040, 0.035, 0.06)) * 0.55)  # nose bridge
        ears = R["ears"] * 0.95
        paws = np.maximum(R["paws"], R["lower_legs"] * 0.92)
        tail = R["tail"] * 0.95
        m = np.maximum.reduce([face * 0.86, ears, paws, tail])
        # deeper core on the ears / mask centre
        self.blend_lin(m, srgb_to_lin(hex_rgb(point)), 0.92)
        self.blend(ears * 0.55, srgb_to_lin(hex_rgb(point)) * 0.82, 0.5)
        self.blend(R["muzzle"] * (1.0 - 0.5 * face), c["cream"], 0.6)
        if c["spots"] == "snow":
            allowed = (R["back"] * 1.0 + R["head"] * 0.55 + R["front"] * 0.45) * (1.0 - R["eye_protect"]) * (1.0 - R["muzzle"])
            self.dots(18, 0.030, "#CDE6FB", 0.78, allowed > 0.35, seed=31, soft=0.25)
            self.dots(10, 0.048, "#E4F2FF", 0.45, allowed > 0.5, seed=32, soft=0.25)

    def paint_calico(self, R):
        c = self.coat
        x, y, z = self.x, self.y, self.z
        self.layer_base(base_hex=c["cream"])
        orange = c["stripe"]
        dark = "#4B342C"
        for part, colr in c["patches"]:
            if part == "back_left":
                dark = colr
        # --- orange patches: right haunch, left ear, left forehead/eye patch
        o = np.maximum.reduce([
            ell3(x, y, z, (0.105, 0.235, 0.01), (0.095, 0.12, 0.115)),
            R["ears_l"],
            ell3(x, y, z, (-0.070, 0.615, -0.075), (0.062, 0.070, 0.105)) * R["head"],
            ell3(x, y, z, (-0.052, 0.573, -0.205), (0.060, 0.058, 0.085)) * R["head"],
        ])
        # --- dark patches: left upper back, right ear, right crown, shoulder spot
        d = np.maximum.reduce([
            ell3(x, y, z, (-0.085, 0.305, 0.035), (0.10, 0.14, 0.13)),
            R["ears_r"],
            ell3(x, y, z, (0.088, 0.625, -0.060), (0.058, 0.066, 0.095)) * R["head"],
            ell3(x, y, z, (0.02, 0.40, 0.07), (0.075, 0.065, 0.06)),
        ])
        o *= (1.0 - 0.92 * R["muzzle"])
        d *= (1.0 - 0.92 * R["muzzle"])
        self.blend(o, orange, 0.94)
        self.blend(d, dark, 0.95)
        white = np.maximum.reduce([R["muzzle"], R["bib"] * 0.95, R["belly"] * 0.9, R["paws"] * 0.95, R["lower_legs"] * 0.9])
        white *= (1.0 - 0.72 * R["eye_protect"])
        self.blend(white, c["cream"], 0.94)

    def paint_speckle(self, R):
        c = self.coat
        self.layer_base()
        # cream muzzle, belly, bib and socks on the sandy speckled coat
        self.blend(np.maximum.reduce([R["muzzle"], R["bib"], R["belly"], R["paws"] * 0.9, R["lower_legs"] * 0.8]) * (1.0 - 0.7 * R["eye_protect"]), c["cream"], 0.88)
        allowed = (R["back"] + R["head"] * 0.85 + R["front"] * 0.8 + R["lower_legs"] * 0.6 + R["tail"] * 0.7)
        allowed *= (1.0 - R["eye_protect"]) * (1.0 - 0.95 * R["muzzle"])
        grain_hex = c["stripe"]
        self.dots(170, 0.010, grain_hex, 0.85, allowed > 0.30, seed=51)
        self.dots(52, 0.016, "#FFF6E2", 0.72, allowed > 0.45, seed=52)
        self.dots(26, 0.023, grain_hex, 0.42, allowed > 0.55, seed=53)

    def paint_retro(self, R):
        c = self.coat
        x, y, z = self.x, self.y, self.z
        self.layer_base()
        char = c["stripe"]
        # light silver muzzle + belly panel so the retro face stays readable
        self.blend(R["muzzle"] * (1.0 - 0.5 * R["eye_protect"]), c["cream"], 0.72)
        self.blend(R["belly"], c["cream"], 0.42)
        dark = "#343946"
        dorsal = (1.0 - sstep(0.082, 0.118, np.abs(x))) * sstep(-0.025, 0.035, z) * sstep(0.135, 0.19, y) * (1.0 - sstep(0.425, 0.468, y))
        # shoulder band + two side rails (appliance panel seams)
        band = (1.0 - sstep(0.016, 0.032, np.abs(y - 0.355))) * (1.0 - sstep(0.105, 0.135, np.abs(x))) * sstep(0.02, 0.07, z)
        ears = R["ears"] * 0.96
        paws = np.maximum(R["paws"], R["lower_legs"]) * 0.95
        tail = R["tail"] * 0.92
        m = np.maximum.reduce([dorsal * 0.92, band * 0.65, ears, paws, tail])
        self.blend(m, char, 0.94)
        # darker plumbing lines on the saddle
        seam = (1.0 - sstep(0.008, 0.018, np.abs(np.abs(x) - 0.048))) * sstep(0.16, 0.2, y) * (1.0 - sstep(0.39, 0.43, y)) * sstep(0.04, 0.09, z)
        self.blend(seam, dark, 0.7)
        # mint status trim: thin chest line + small back indicator
        trim = (1.0 - sstep(0.005, 0.012, np.abs(x))) * sstep(0.245, 0.30, y) * (1.0 - sstep(0.40, 0.445, y)) * sstep(-0.12, -0.17, z)
        self.blend(trim, "#79E8CE", 0.92, detail=False)
        trim2 = ell3(x, y, z, (0.0, 0.30, 0.115), (0.022, 0.030, 0.05), (0.6, 1.0))
        self.blend(trim2, "#8BF0D0", 0.9, detail=False)
        self.blend(R["belly"], c["base"], 0.5)

    # --- shared finishing: protect eyes/whites + pink nose/inner ear + iris tint ----
    def finish(self, R):
        sw = self.sw
        neutral = sw["neutral"]
        v = sw["v"]
        sat = sw["sat"]
        src_lin = srgb_to_lin(self.src)
        # 1) neutral pixels (eye whites / catchlights / black pupil rims): keep the atlas detail
        keep = src_lin * (0.62 + 0.38 * np.clip(self.lum / 0.25, 0.5, 1.6))[..., None]
        out = self.out
        # protect the painted eyeballs from pattern masks (3D eye window)
        ep2 = R["eye_protect"]
        ep = ep2[..., None]
        out = out * (1.0 - ep * 0.85) + keep * (ep * 0.85)
        npix = (neutral * (1.0 - ep2 * 0.5))[..., None]
        out = out * (1.0 - npix * 0.72) + keep * (npix * 0.72)
        # 2) pink nose / inner ear pixels (re-tinted to this cat's nose + inner ear colours)
        c = self.coat
        t_pink = srgb_to_lin((hex_rgb(c["nose"]) + hex_rgb(c["inner_ear"])) * 0.5)
        rp = np.clip(self.lum / float(srgb_to_lin(0.80)), 0.25, 2.0) ** 0.9
        pink = sw["pink"][..., None] * 0.85
        out = out * (1.0 - pink) + (t_pink[None, None, :] * rp[..., None]) * pink
        # 3) subtle iris tint on mid-grey eye pixels
        t_eye = srgb_to_lin(hex_rgb(c["eye"]))
        cool = (self.src[..., 2] >= self.src[..., 0] - 0.01) & (self.src[..., 2] >= self.src[..., 1] - 0.02)
        eye_px = (neutral * cool * sstep(0.28, 0.40, v) * (1.0 - sstep(0.78, 0.92, v)) * ep2 * 0.65)[..., None]
        col_e = t_eye[None, None, :] * np.clip(self.lum / float(srgb_to_lin(0.50)), 0.25, 2.0)[..., None]
        out = out * (1.0 - eye_px) + col_e * eye_px
        self.result = np.clip(lin_to_srgb(out), 0.0, 1.0)


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if not ATLAS.exists():
        raise SystemExit("missing legacy atlas: " + str(ATLAS))
    if not UV_POS.exists():
        raise SystemExit("missing UV region bake: run tests/cat_uvbake.tscn first (" + str(UV_POS) + ")")
    cats = parse_cats()
    src = Image.open(ATLAS).convert("RGB")
    if src.size != (SIZE, SIZE):
        src = src.resize((SIZE, SIZE), Image.LANCZOS)
    src_rgb = np.asarray(src).astype(np.float64) / 255.0
    pos = np.asarray(Image.open(UV_POS).convert("RGBA")).astype(np.float64) / 255.0
    bone = np.asarray(Image.open(UV_BONE).convert("RGB")).astype(np.float64)
    cov = pos[..., 3] > 0.5
    x = pos[..., 0] * 0.50 - 0.25
    y = pos[..., 1] * 0.70
    z = pos[..., 2] * 0.60 - 0.30
    bid = np.rint(bone[..., 0] / 25.0).astype(int)
    manifest = {"source_atlas": str(ATLAS.relative_to(ROOT)).replace("\\", "/"), "size": [SIZE, SIZE],
                "uv_region_bake": "redo-state/cats2/uv_pos.png", "pattern_aware": True, "skins": {}}
    for cid in ORDER:
        if cid not in cats:
            print("WARN no coat parsed for", cid)
            continue
        coat = cats[cid]
        p = Painter(src_rgb, coat, x, y, z, bid, cov)
        p.paint()
        img = Image.fromarray((p.result * 255.0 + 0.5).astype(np.uint8), "RGB")
        path = OUT_DIR / (cid + ".png")
        img.save(path, optimize=True)
        manifest["skins"][cid] = {"file": "assets/skins/" + cid + ".png", "pattern": coat["pattern"],
                                  "palette": {k: coat[k] for k in ["base", "stripe", "cream", "nose", "inner_ear", "eye", "eye2"]}}
        print("SKIN", cid, coat["pattern"], path.stat().st_size)
    for mp in (MANIFEST, LEGACY_MANIFEST):
        mp.parent.mkdir(parents=True, exist_ok=True)
        mp.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print("WROTE", len(manifest["skins"]), "pattern-aware skins ->", OUT_DIR)


if __name__ == "__main__":
    main()
