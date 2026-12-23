"""Generates the ORIGINAL procedural fur detail + normal textures used by the
CatFur shader (game/cats/cat_fur.gd). Pure numpy/Pillow, deterministic, tileable.
No reference imagery or external assets are read: every pixel is synthesised here.

Usage:
  python tools/gen_fur_textures.py
Outputs:
  assets/textures/fur_detail.png   (RGB: R=fine strand relief, G=soft mottling, B=sheen breakup)
  assets/textures/fur_normal.png   (tangent-space normal map derived from the strand height field)
"""
from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "textures"
N = 512


def fft_noise(rng, sx, sy, aniso_angle=0.0):
    """Tileable gaussian-filtered noise with std-dev sx (x) / sy (y) in pixels."""
    w = rng.standard_normal((N, N)).astype(np.float64)
    f = np.fft.fft2(w)
    fy = np.fft.fftfreq(N)[:, None]
    fx = np.fft.fftfreq(N)[None, :]
    ca, sa = np.cos(aniso_angle), np.sin(aniso_angle)
    u = fx * ca + fy * sa
    v = -fx * sa + fy * ca
    g = np.exp(-2.0 * (np.pi ** 2) * ((u * sx) ** 2 + (v * sy) ** 2))
    out = np.real(np.fft.ifft2(f * g))
    out -= out.mean()
    s = out.std()
    return out / (s if s > 1e-9 else 1.0)


def warp_sample(img, dx, dy):
    """Bilinear tileable sample of img at (x+dx, y+dy)."""
    h, w = img.shape
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float64)
    xs = (xx + dx) % w
    ys = (yy + dy) % h
    x0 = np.floor(xs).astype(int) % w
    y0 = np.floor(ys).astype(int) % h
    x1 = (x0 + 1) % w
    y1 = (y0 + 1) % h
    tx = xs - np.floor(xs)
    ty = ys - np.floor(ys)
    return (img[y0, x0] * (1 - tx) * (1 - ty) + img[y0, x1] * tx * (1 - ty)
            + img[y1, x0] * (1 - tx) * ty + img[y1, x1] * tx * ty)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(20261216)

    # --- directional strand height field (mostly downward flow with gentle wave) ---
    # Silky fine strands: many narrow, long, mostly parallel guard hairs + soft underfur.
    warp_x = fft_noise(rng, 36, 28) * 8.0
    warp_y = fft_noise(rng, 44, 36) * 5.0
    long_s = fft_noise(rng, 0.85, 32.0)      # long silky guard-hair streaks
    mid_s = fft_noise(rng, 0.62, 14.0)       # mid strands
    fine_s = fft_noise(rng, 0.45, 6.0)       # fine underfur
    long_s = warp_sample(long_s, warp_x, warp_y)
    mid_s = warp_sample(mid_s, warp_x * 0.7, warp_y * 0.7)

    # sharpened strand ridges -> height (0..1)
    def ridge(x):
        return np.abs(x) ** 0.95

    height = 0.50 * ridge(long_s) + 0.32 * ridge(mid_s) + 0.18 * ridge(fine_s)
    height = (height - height.min()) / (height.max() - height.min())
    # break strands into soft tufts with a low-frequency clump mask
    clump = fft_noise(rng, 16.0, 20.0)
    height = height * (0.90 + 0.10 * smoothstep(-1.0, 1.0, clump))
    height = (height - height.min()) / (height.max() - height.min())

    # --- albedo detail ---
    # R: strand relief (soft contrast), G: warm/cool mottling, B: subtle sheen breakup
    r = 0.5 + (height - 0.5) * 0.52
    mott = fft_noise(rng, 30.0, 24.0) * 0.6 + fft_noise(rng, 11.0, 9.0) * 0.4
    g = 0.5 + mott * 0.13
    sheen = fft_noise(rng, 2.2, 9.0) * 0.60 + fft_noise(rng, 15.0, 12.0) * 0.40
    b = 0.5 + sheen * 0.24
    # tiny warm/cool hue drift in the mottling channel for a living coat
    albedo = np.stack([np.clip(r, 0, 1), np.clip(g, 0, 1), np.clip(b, 0, 1)], axis=-1)
    Image.fromarray((albedo * 255.0 + 0.5).astype(np.uint8), "RGB").save(OUT / "fur_detail.png")

    # --- normal map from the strand height (wrap-around gradients) ---
    gx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5
    gy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5
    strength = 17.0
    nx = -gx * strength
    ny = -gy * strength
    nz = np.ones_like(height)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    nrm = np.stack([nx * inv, ny * inv, nz * inv], axis=-1)
    Image.fromarray(((nrm * 0.5 + 0.5) * 255.0 + 0.5).astype(np.uint8), "RGB").save(OUT / "fur_normal.png")
    print("WROTE", OUT / "fur_detail.png", OUT / "fur_normal.png")


if __name__ == "__main__":
    main()
