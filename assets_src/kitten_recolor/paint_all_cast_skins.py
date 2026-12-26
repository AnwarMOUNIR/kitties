"""Generate all 14 Kitten Tower cast skins (`assets/skins/<id>.png`) in the exact same
100% original 3D painterly downy-fur style as our redrawn `coat_grey_white` and `coat_cream`,
mapped cleanly onto the unmodified `kitten_rigged.blend` UV layout!
"""
from __future__ import annotations
import math
import re
from pathlib import Path
import numpy as np
from PIL import Image

from paint_kitten_coats import (
    BAKE_NPZ,
    KittenCoatPainter,
    hex_lin,
    sstep,
    lin_to_srgb,
)

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "content" / "catalog.gd"
SKINS_OUT = ROOT / "assets" / "skins"
TEX_DIR = ROOT / "assets_src" / "kitten_recolor" / "textures"
SKINS_OUT.mkdir(parents=True, exist_ok=True)

ORDER = [
    "tigrou", "mochi", "flocon", "button", "citron", "ombre", "miette", "pistache",
    "msemen-kitty", "couscous-cat", "microwave-kitty", "boba-cat", "companion", "boiler-cat",
]


def parse_catalog():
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
        def col(key, fallback="#B36B3B"):
            mm = re.search(r'"%s":\s*"(#[0-9A-Fa-f]{6})"' % key, body)
            return mm.group(1) if mm else fallback
        def flag(key):
            return bool(re.search(r'"%s":\s*true' % key, body))
        def word(key):
            mm = re.search(r'"%s":\s*"([a-z_]+)"' % key, body)
            return mm.group(1) if mm else ""
        out[cid] = {
            "id": cid,
            "base": col("base"), "stripe": col("stripe", "#3F2114"), "cream": col("cream", "#F7F2E8"),
            "belly": col("belly", col("cream", "#F7F2E8")), "nose": col("nose", "#E8999D"),
            "inner_ear": col("inner_ear", "#F0B8BA"),
            "pattern": word("pattern") or "tabby",
            "bib": flag("bib"), "socks": flag("socks"), "blaze": flag("blaze"),
            "spots": word("spots"),
        }
    return out


def paint_catalog_cat(p: KittenCoatPainter, coat: dict) -> np.ndarray:
    cid = coat["id"]
    if cid == "mochi":
        return p.paint_grey_white()
    if cid == "tigrou":
        return p.paint_cream_tabby()

    pat = coat["pattern"]
    x, y, z, ax = p.x, p.y, p.z, p.ax
    wisp = p.edge_wisp

    if pat == "tabby":
        return p._paint_tabby_family(
            base_hex=coat["base"],
            hi_hex=coat["cream"],
            stripe_hex=coat["stripe"],
            stripe_dk_hex=coat["stripe"],
            cream_hex=coat["cream"],
            cream_sh_hex=coat["belly"],
            ear_pink_hex=coat["inner_ear"],
            nose_hex=coat["nose"],
            nose_dk_hex=coat["stripe"],
            mouth_hex=coat["stripe"],
            stripe_strength=0.66,
            fur_contrast=0.155,
        )

    # Non-tabby coats (tuxedo, points, calico, retro, solid/bicolor/speckle)
    c_base = hex_lin(coat["base"])
    c_stripe = hex_lin(coat["stripe"])
    c_cream = hex_lin(coat["cream"])
    c_belly = hex_lin(coat["belly"])
    c_ear_pk = hex_lin(coat["inner_ear"])

    col = c_base[None, :] * (1.0 + 0.14 * p.clump[:, None])

    # Shared anatomical masks in 3D space (100% seamless!)
    t_bl = np.clip((z - 0.685) / (0.822 - 0.685), 0.0, 1.0)
    blaze_hw = 0.068 * ((1.0 - t_bl) ** 1.45) + 0.002
    blaze = (
        (1.0 - sstep(blaze_hw - 0.016, blaze_hw + 0.016, ax + 0.009 * wisp))
        * sstep(0.65, 0.69, z)
        * (1.0 - sstep(0.805, 0.838, z + 0.010 * wisp))
        * sstep(-0.04, -0.12, y)
    )
    d_muz = np.sqrt((ax / 0.105) ** 2 + ((z - 0.652) / 0.048) ** 2)
    muzzle = (1.0 - sstep(0.45, 1.12, d_muz + 0.12 * wisp)) * sstep(-0.08, -0.16, y)
    belly_hw = 0.155 + 0.024 * np.sin(np.clip((z - 0.12) / 0.46, 0.0, 1.0) * math.pi)
    bib_belly = (
        (1.0 - sstep(belly_hw - 0.028, belly_hw + 0.022, ax + 0.010 * wisp))
        * (1.0 - sstep(0.575, 0.620, z))
        * sstep(0.05, -0.09, y)
        * (1.0 - 0.85 * p.w_arm)
    )
    mittens = p.w_arm * (1.0 - sstep(0.326, 0.356, z + 0.010 * wisp))
    feet = p.w_foot * (1.0 - sstep(0.055, 0.105, z + 0.009 * wisp))

    if pat == "tuxedo":
        wm = np.clip(np.maximum.reduce([blaze, muzzle, bib_belly, mittens, feet]), 0.0, 1.0)
        col = col * (1.0 - wm[:, None]) + c_cream[None, :] * wm[:, None]
    elif pat == "points":
        d_face = np.sqrt((ax / 0.13) ** 2 + ((z - 0.70) / 0.10) ** 2)
        face_pt = (1.0 - sstep(0.55, 1.10, d_face + 0.10 * wisp)) * sstep(-0.08, -0.16, y) * 0.72
        pm = np.clip(np.maximum.reduce([face_pt, p.w_ear * 0.88, mittens * 0.85, feet * 0.85, p.w_tail * 0.88]), 0.0, 1.0)
        col = col * (1.0 - pm[:, None]) + c_stripe[None, :] * pm[:, None]
    elif pat == "calico":
        col = c_cream[None, :] * (1.0 + 0.10 * p.clump[:, None])
        p_org = np.maximum(
            1.0 - sstep(0.11, 0.17, np.sqrt((x - 0.13) ** 2 + (z - 0.34) ** 2 + (y - 0.02) ** 2) + 0.015 * wisp),
            1.0 - sstep(0.09, 0.15, np.sqrt((x - 0.12) ** 2 + (z - 0.84) ** 2 + (y + 0.03) ** 2) + 0.015 * wisp),
        )
        p_drk = np.maximum(
            1.0 - sstep(0.11, 0.17, np.sqrt((x + 0.13) ** 2 + (z - 0.42) ** 2 + (y - 0.04) ** 2) + 0.015 * wisp),
            1.0 - sstep(0.09, 0.15, np.sqrt((x + 0.12) ** 2 + (z - 0.85) ** 2 + (y + 0.02) ** 2) + 0.015 * wisp),
        )
        col = col * (1.0 - 0.90 * p_org[:, None]) + c_stripe[None, :] * (0.90 * p_org[:, None])
        col = col * (1.0 - 0.92 * p_drk[:, None]) + hex_lin("#4B342C")[None, :] * (0.92 * p_drk[:, None])
    elif pat == "retro":
        back_p = (1.0 - sstep(0.12, 0.17, ax)) * sstep(0.02, 0.12, y) * sstep(0.14, 0.22, z) * (1.0 - sstep(0.56, 0.62, z))
        dm = np.clip(np.maximum.reduce([back_p * 0.88, p.w_ear * 0.88, mittens * 0.85, feet * 0.85, p.w_tail * 0.88]), 0.0, 1.0)
        col = col * (1.0 - dm[:, None]) + c_stripe[None, :] * dm[:, None]
    else:
        wm = muzzle * 0.86
        if coat["bib"]:
            wm = np.maximum(wm, bib_belly * 0.88)
        if coat["socks"]:
            wm = np.maximum(wm, np.maximum(mittens * 0.88, feet * 0.88))
        if coat["blaze"]:
            wm = np.maximum(wm, blaze * 0.88)
        col = col * (1.0 - wm[:, None]) + c_cream[None, :] * wm[:, None]
        if not coat["bib"]:
            col = col * (1.0 - bib_belly[:, None] * 0.68) + c_belly[None, :] * (bib_belly[:, None] * 0.68)

    if coat["spots"] in ("pearl", "grain", "sesame", "snow"):
        scol = c_stripe if coat["spots"] in ("pearl", "grain") else (hex_lin("#6E3F17") if coat["spots"] == "sesame" else hex_lin("#B7D6F2"))
        f_sp = 26.0 if coat["spots"] == "pearl" else 42.0
        sp_v = 0.5 + 0.5 * (np.sin(x * f_sp) * np.cos(y * f_sp + 0.7) * np.sin(z * f_sp + 1.3))
        sp_m = sstep(0.80, 0.90, sp_v) * (1.0 - muzzle) * sstep(0.12, 0.20, z) * 0.78
        col = col * (1.0 - sp_m[:, None]) + scol[None, :] * sp_m[:, None]

    # Inner ears + face artistry + downy fur finish
    col = col * (1.0 - 0.80 * p.inner_ear[:, None]) + c_ear_pk[None, :] * (0.80 * p.inner_ear[:, None])
    col = p.paint_face_features(
        col,
        nose_hex=coat["nose"],
        nose_dark_hex=coat["stripe"],
        mouth_hex=coat["stripe"],
        whisker_bright=0.94,
        cheek_blush_hex=coat["inner_ear"],
        blush_amt=0.05,
    )
    col = p.apply_fur_finish(col, fur_contrast=0.155, toe_shadow_hex=coat["stripe"])
    return p._unflatten(col)


def main():
    cats = parse_catalog()
    painter = KittenCoatPainter(BAKE_NPZ)
    for cid in ORDER:
        if cid not in cats:
            continue
        rgb = paint_catalog_cat(painter, cats[cid])
        im = Image.fromarray((np.clip(rgb, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8), "RGB")
        im.resize((1024, 1024), Image.LANCZOS).save(SKINS_OUT / f"{cid}.png", compress_level=4)
        print("SAVED CAST SKIN:", cid)
    print("ALL 14 KITTEN TOWER CAST SKINS GENERATED!")


if __name__ == "__main__":
    main()
