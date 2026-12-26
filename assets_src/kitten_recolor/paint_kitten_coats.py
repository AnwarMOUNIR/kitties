"""100% Original 3D-Space Painterly Downy-Fur Coat Studio for `kitten_rigged.blend`.

ZERO screenshot copying / photo pasting and ZERO mesh or rig modifications!
Every single fur strand, downy hair-groom curve, soft feathered bicolor transition, feline tabby
M-stripe, cheek bar, plush eye-rim highlight, dimensional baby-kitten nose, velvety `:3` muzzle
cushion, delicate whisker, soft blush inner ear, seamless shoulder/armpit transition, and gentle
toe shading is drawn natively in continuous 3D rest-pose space `(x, y, z)` and baked directly
into `kitten_rigged.blend`'s exact unmodified `UVMap` (using read-only `user_cat_uv_bake.npz`).

Produces 3 studio-grade 2048x2048 coats + silky directional `fur_height.png`:
  1. `coat_grey_white.png`  - Smoky warm taupe-grey & marshmallow-white bicolor (ba3d26a8 / 535c1b46 vibe)
  2. `coat_cream.png`       - Pale sandy-beige / oatmeal baby tabby (8c1e7338 / fb4ddda5 / bddbcc06 vibe)
  3. `coat_brown_tabby.png` - Rich warm toasted-caramel classic tabby
  4. `fur_height.png`       - Soft velvety directional downy-fur height map (zero coarse gravel noise!)
"""
from __future__ import annotations
import math
from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
BAKE_NPZ = Path(r"C:\Users\Anwar\.gemini\antigravity\brain\6d180090-f90f-4a2f-aaab-c2fb14a00012\scratch\inspect_user_cat\user_cat_uv_bake.npz")
OUT_DIR = ROOT / "assets_src" / "kitten_recolor" / "textures"
OUT_DIR.mkdir(parents=True, exist_ok=True)


def srgb_to_lin(c):
    c = np.asarray(c, dtype=np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def lin_to_srgb(c):
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * (c ** (1.0 / 2.4)) - 0.055)


def hex_lin(h: str) -> np.ndarray:
    h = h.strip().lstrip("#")
    rgb = np.array([int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)], dtype=np.float32) / 255.0
    return srgb_to_lin(rgb)


def sstep(a, b, x):
    t = np.clip((x - a) / (b - a + 1e-8), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def make_noise_vol(seed: int = 42, n: int = 64) -> np.ndarray:
    rng = np.random.default_rng(seed)
    return rng.random((n, n, n), dtype=np.float32)


def sample_vol3d(vol: np.ndarray, px: np.ndarray, py: np.ndarray, pz: np.ndarray) -> np.ndarray:
    """Fast vectorized periodic 3D cubic-Hermite value noise lookup (100% seamless in 3D!)."""
    n = vol.shape[0]
    fx = np.mod(px, float(n))
    fy = np.mod(py, float(n))
    fz = np.mod(pz, float(n))
    x0 = np.floor(fx).astype(np.int32) % n
    y0 = np.floor(fy).astype(np.int32) % n
    z0 = np.floor(fz).astype(np.int32) % n
    x1 = (x0 + 1) % n
    y1 = (y0 + 1) % n
    z1 = (z0 + 1) % n
    tx = fx - np.floor(fx)
    ty = fy - np.floor(fy)
    tz = fz - np.floor(fz)
    tx = tx * tx * (3.0 - 2.0 * tx)
    ty = ty * ty * (3.0 - 2.0 * ty)
    tz = tz * tz * (3.0 - 2.0 * tz)

    c000 = vol[x0, y0, z0]
    c100 = vol[x1, y0, z0]
    c010 = vol[x0, y1, z0]
    c110 = vol[x1, y1, z0]
    c001 = vol[x0, y0, z1]
    c101 = vol[x1, y0, z1]
    c011 = vol[x0, y1, z1]
    c111 = vol[x1, y1, z1]

    c00 = c000 + (c100 - c000) * tx
    c10 = c010 + (c110 - c010) * tx
    c01 = c001 + (c101 - c001) * tx
    c11 = c011 + (c111 - c011) * tx
    c0 = c00 + (c10 - c00) * ty
    c1 = c01 + (c11 - c01) * ty
    return c0 + (c1 - c0) * tz


def compute_groom_tangent(x, y, z, nx, ny, nz, vg_dict):
    """Compute anatomically natural 3D hair-groom tangent flow `T(P)` across the entire kitten."""
    # Default body groom: smoothly downward (-Z) with a slight gentle sweep backward (+Y)
    gx = np.zeros_like(x)
    gy = np.full_like(x, 0.16, dtype=np.float32)
    gz = np.full_like(x, -1.0, dtype=np.float32)

    # Face (front of head): radiates smoothly outward from nose bridge (0, -0.21, 0.676)!
    face_w = sstep(0.57, 0.63, z) * sstep(0.05, -0.06, y)
    rx = x
    ry = (y + 0.215) * 0.35
    rz = (z - 0.674) * 0.92 - 0.015  # slightly downward sweep on lower cheeks, up over forehead!
    rl = np.sqrt(rx * rx + ry * ry + rz * rz) + 1e-5
    # On very front center muzzle, soften radial pole into gentle outward/downward brush
    pole_soft = sstep(0.010, 0.055, np.sqrt(x * x + (z - 0.674) ** 2))
    fgx = (rx / rl) * pole_soft
    fgy = (ry / rl) * pole_soft + 0.15 * (1.0 - pole_soft)
    fgz = (rz / rl) * pole_soft - 0.85 * (1.0 - pole_soft)
    gx = gx * (1.0 - face_w) + fgx * face_w
    gy = gy * (1.0 - face_w) + fgy * face_w
    gz = gz * (1.0 - face_w) + fgz * face_w

    # Crown top (z > 0.88): sweeps softly backward toward nape
    crown_w = sstep(0.86, 0.95, z)
    gx = gx * (1.0 - crown_w) + (x * 1.4) * crown_w
    gy = gy * (1.0 - crown_w) + 0.95 * crown_w
    gz = gz * (1.0 - crown_w) + (-0.25) * crown_w

    # Ears: flows cleanly from ear base toward ear tip!
    ear_l = vg_dict["ear.L"]
    ear_r = vg_dict["ear.R"]
    ear_w = np.clip(ear_l + ear_r, 0.0, 1.0)
    if np.any(ear_w > 0.01):
        es = np.where(x >= 0.0, 1.0, -1.0)
        gx = gx * (1.0 - ear_w) + (0.60 * es) * ear_w
        gy = gy * (1.0 - ear_w) + (-0.18) * ear_w
        gz = gz * (1.0 - ear_w) + 0.78 * ear_w

    # Arms + paws: flows down along the arm axis toward the mitten tips!
    arm_w = np.clip(vg_dict["arm.L"] + vg_dict["paw.L"] + vg_dict["arm.R"] + vg_dict["paw.R"], 0.0, 1.0)
    if np.any(arm_w > 0.01):
        asgn = np.where(x >= 0.0, 1.0, -1.0)
        gx = gx * (1.0 - arm_w) + (0.48 * asgn) * arm_w
        gy = gy * (1.0 - arm_w) + (-0.26) * arm_w
        gz = gz * (1.0 - arm_w) + (-0.84) * arm_w

    # Feet: flows down ankle and forward across cute toes (-Y)!
    foot_w = np.clip(vg_dict["foot.L"] + vg_dict["foot.R"], 0.0, 1.0)
    if np.any(foot_w > 0.01):
        toe_fwd = 1.0 - sstep(0.04, 0.09, z)
        gx = gx * (1.0 - foot_w) + (np.sign(x) * 0.12) * foot_w
        gy = gy * (1.0 - foot_w) + (-0.88 * toe_fwd + 0.05) * foot_w
        gz = gz * (1.0 - foot_w) + (-0.45 - 0.50 * (1.0 - toe_fwd)) * foot_w

    # Tail: flows cleanly out from rump toward puff tip (+Y, slight +Z)
    tail_w = np.clip(vg_dict["tail"], 0.0, 1.0)
    if np.any(tail_w > 0.01):
        gx = gx * (1.0 - tail_w) + 0.0 * tail_w
        gy = gy * (1.0 - tail_w) + 0.94 * tail_w
        gz = gz * (1.0 - tail_w) + 0.34 * tail_w

    # Project onto surface tangent plane: T = normalize(G - (G·N)N)
    dot = gx * nx + gy * ny + gz * nz
    tx = gx - dot * nx
    ty = gy - dot * ny
    tz = gz - dot * nz
    tl = np.sqrt(tx * tx + ty * ty + tz * tz) + 1e-6
    return tx / tl, ty / tl, tz / tl


class KittenCoatPainter:
    def __init__(self, npz_path: Path):
        d = np.load(npz_path)
        self.pos = d["pos"].astype(np.float32)
        self.nrm = d["nrm"].astype(np.float32)
        self.vg = d["vg"].astype(np.float32)
        self.cov = d["cov"].astype(bool)
        self.vg_names = [str(s) for s in d["vg_names"]]
        self.H, self.W, _ = self.pos.shape

        # Work strictly on dilated covered pixels (flattened 1D for ~5x speedup & zero black border bleed!)
        # Wait: bake_uv_maps already dilated pos/nrm/vg 20px outside cov, so paint everywhere pos != 0!
        self.valid = np.any(self.pos != 0.0, axis=-1) | self.cov
        self.idx = np.where(self.valid)
        p = self.pos[self.idx]
        n = self.nrm[self.idx]
        vg_flat = self.vg[self.idx]

        self.x = p[:, 0]
        self.y = p[:, 1]
        self.z = p[:, 2]
        self.ax = np.abs(self.x)
        self.nx = n[:, 0]
        self.ny = n[:, 1]
        self.nz = n[:, 2]
        self.vg_d = {nm: vg_flat[:, i] for i, nm in enumerate(self.vg_names)}

        print(f"Loaded UV bake {self.H}x{self.W}, painting {len(self.x):,} pixels in continuous 3D space...")
        self.tx, self.ty, self.tz = compute_groom_tangent(
            self.x, self.y, self.z, self.nx, self.ny, self.nz, self.vg_d
        )
        self._build_3d_fur_fields()
        self._build_anatomy_fields()

    def _build_3d_fur_fields(self):
        """Synthesize silky, directional 3D baby-kitten downy fur via 7-tap tangent-flow LIC!"""
        v1 = make_noise_vol(seed=101, n=64)
        v2 = make_noise_vol(seed=202, n=64)
        x, y, z = self.x, self.y, self.z
        tx, ty, tz = self.tx, self.ty, self.tz

        # 1) Soft large plush clump wave (subtle velvety depth across fur coat)
        self.clump = (
            0.60 * sample_vol3d(v1, x * 28.0 + 7.3, y * 28.0 + 3.1, z * 28.0 + 11.7)
            + 0.40 * sample_vol3d(v2, x * 58.0 + 1.9, y * 58.0 + 19.4, z * 58.0 + 5.2)
        ) - 0.5  # [-0.5, +0.5]

        # 2) Directional LIC silky baby-kitten hair strands (100% seamless across every UV seam!)
        # Medium plush tufts (freq ~ 98) + fine silky down (freq ~ 220) + crisp micro hair fibers (freq ~ 380)!
        taps = [(-3, 0.08), (-2, 0.14), (-1, 0.18), (0, 0.20), (1, 0.18), (2, 0.14), (3, 0.08)]
        acc_med = np.zeros_like(x)
        acc_fine = np.zeros_like(x)
        acc_micro = np.zeros_like(x)
        step_med = 0.0040
        step_fine = 0.0022
        step_micro = 0.0013
        for k, w in taps:
            dm = k * step_med
            acc_med += w * sample_vol3d(
                v1, (x + dm * tx) * 98.0 + 3.7, (y + dm * ty) * 98.0 + 9.2, (z + dm * tz) * 98.0 + 14.1
            )
            df = k * step_fine
            acc_fine += w * sample_vol3d(
                v2, (x + df * tx) * 225.0 + 12.4, (y + df * ty) * 225.0 + 4.8, (z + df * tz) * 225.0 + 21.3
            )
            if abs(k) <= 2:
                du = k * step_micro
                w_u = 0.25 if k == 0 else (0.22 if abs(k) == 1 else 0.155)
                acc_micro += w_u * sample_vol3d(
                    v1, (x + du * tx) * 385.0 + 27.1, (y + du * ty) * 385.0 + 15.6, (z + du * tz) * 385.0 + 8.9
                )
        self.tuft_med = (acc_med - 0.5) * 2.5
        self.tuft_fine = (acc_fine - 0.5) * 3.1
        self.tuft_micro = (acc_micro - 0.5) * 3.4

        # Combined silky tactile downy-fur strand luminance & wispy hair-flow boundary feathering!
        self.fur_val = 0.24 * self.clump + 0.34 * self.tuft_med + 0.26 * self.tuft_fine + 0.16 * self.tuft_micro
        self.edge_wisp = 0.45 * self.tuft_med + 0.38 * self.tuft_fine + 0.17 * self.tuft_micro

        # Clean crisp velvety directional fur height map (tactile baby-kitten down, zero gravel!)
        self.height = np.clip(
            0.50 + 0.24 * self.tuft_med + 0.26 * self.tuft_fine + 0.22 * self.tuft_micro + 0.08 * self.clump,
            0.0, 1.0,
        )
        print("Built seamless 3D directional downy-fur LIC fields (with micro-hair fibers)!")

    def _build_anatomy_fields(self):
        """Precompute exact 3D anatomical coordinates & soft shading cushions."""
        x, y, z, ax = self.x, self.y, self.z, self.ax
        nx, ny, nz = self.nx, self.ny, self.nz

        self.w_ear = np.clip(self.vg_d["ear.L"] + self.vg_d["ear.R"], 0.0, 1.0)
        self.w_arm = np.clip(self.vg_d["arm.L"] + self.vg_d["paw.L"] + self.vg_d["arm.R"] + self.vg_d["paw.R"], 0.0, 1.0)
        self.w_paw = np.clip(self.vg_d["paw.L"] + self.vg_d["paw.R"], 0.0, 1.0)
        self.w_foot = np.clip(self.vg_d["foot.L"] + self.vg_d["foot.R"], 0.0, 1.0)
        self.w_tail = np.clip(self.vg_d["tail"], 0.0, 1.0)
        self.is_front = sstep(0.02, -0.06, y)

        # Exact 3D distance to nearest eyeball center (±0.0819, -0.1804, 0.7124)
        self.d_eye = np.sqrt((ax - 0.0819) ** 2 + (y + 0.1804) ** 2 + (z - 0.7124) ** 2)
        # Keep socket dark ring strictly tucked behind the eyeball (never rising onto Eyelids brow UV z > 0.750!)
        self.eye_socket = (1.0 - sstep(0.036, 0.046, self.d_eye)) * (1.0 - sstep(0.744, 0.756, z)) * sstep(-0.11, -0.16, y)

        # Soft velvety inner-eye & lower-eye cushion glow (iconic cute baby-kitten bright under-eye!)
        d_under_eye = np.sqrt(((ax - 0.072) / 0.056) ** 2 + ((z - 0.684) / 0.030) ** 2)
        self.under_eye_glow = (1.0 - sstep(0.35, 1.05, d_under_eye)) * sstep(-0.12, -0.18, y) * (1.0 - self.eye_socket)

        # Inner ear mask: front-facing concave inner surface of ear.L / ear.R (ZERO crusty edges!)
        # Ear centers around (±0.204, -0.040, 0.923); tip around (±0.242, -0.054, 0.956)
        ear_in_x = (ax - 0.194) / 0.038
        ear_in_z = (z - 0.916) / 0.036
        d_ear_in = np.sqrt(ear_in_x ** 2 + ear_in_z ** 2)
        self.inner_ear = (
            self.w_ear
            * sstep(-0.20, -0.68, ny)
            * (1.0 - sstep(0.45, 1.08, d_ear_in + 0.14 * self.edge_wisp))
        )
        # Ear outer tip mask (for subtle darker velvety kitten ear tips like fb4ddda5.png!)
        d_ear_tip = np.sqrt((ax - 0.238) ** 2 + (y + 0.050) ** 2 + (z - 0.954) ** 2)
        self.ear_tip = self.w_ear * (1.0 - sstep(0.012, 0.052, d_ear_tip + 0.008 * self.edge_wisp))

        # Subtle plush anatomical ambient occlusion (ultra-gentle! keeps downy depth without dark dirt!)
        ao = np.ones_like(x)
        # Soft chin-neck plush fold
        ao *= 1.0 - 0.075 * np.exp(-((z - 0.592) / 0.028) ** 2) * (1.0 - 0.35 * sstep(0.0, 0.15, y))
        # Subtle armpit hollow shadow (between chest and inner arm)
        d_pit = np.sqrt(((ax - 0.192) / 0.045) ** 2 + ((y + 0.015) / 0.065) ** 2 + ((z - 0.435) / 0.058) ** 2)
        ao *= 1.0 - 0.07 * np.exp(-d_pit * d_pit)
        # Soft under-belly / groin warmth
        groin_d = np.sqrt((ax / 0.068) ** 2 + (y / 0.085) ** 2 + ((z - 0.088) / 0.045) ** 2)
        ao *= 1.0 - 0.06 * np.exp(-groin_d * groin_d)
        # Soft sole shadow underneath feet (z < 0.016, nz < -0.5)
        ao *= 1.0 - 0.08 * sstep(-0.35, -0.82, nz) * (1.0 - sstep(0.008, 0.024, z))
        # Subtle inner-ear hollow depth
        ao *= 1.0 - 0.10 * self.inner_ear
        self.ao = np.clip(ao, 0.84, 1.0)

        # Gentle plush toe crease dimples (soft velvety shadows, NEVER harsh black semicircles!)
        # Hand paws (around (±0.285, -0.075, 0.275), front-bottom facing):
        # Two tiny soft vertical creases on the front tip of each hand paw
        paw_tip = self.w_paw * sstep(0.320, 0.278, z) * sstep(-0.02, -0.075, y)
        # Local horizontal offset across paw width (paw center x ~ 0.268, y ~ -0.068)
        px_loc = ax - 0.268
        # Two soft tiny finger dimples separated by ~0.022
        paw_c1 = np.exp(-((px_loc - 0.010) / 0.0045) ** 2 - ((z - 0.280) / 0.018) ** 2)
        paw_c2 = np.exp(-((px_loc + 0.012) / 0.0045) ** 2 - ((z - 0.282) / 0.018) ** 2)
        self.paw_toes = np.clip((paw_c1 + paw_c2) * paw_tip, 0.0, 1.0)

        # Feet toes (front of feet: x around ±0.115, y < -0.065, z in [0.012, 0.056]):
        foot_tip = self.w_foot * sstep(-0.045, -0.082, y) * sstep(0.006, 0.022, z) * (1.0 - sstep(0.050, 0.072, z))
        fx_loc = ax - 0.112
        ft_c1 = np.exp(-((fx_loc - 0.020) / 0.0055) ** 2 - ((z - 0.032) / 0.018) ** 2)
        ft_c2 = np.exp(-((fx_loc + 0.018) / 0.0055) ** 2 - ((z - 0.032) / 0.018) ** 2)
        self.foot_toes = np.clip((ft_c1 + ft_c2) * foot_tip, 0.0, 1.0)

    def paint_face_features(self, col_lin: np.ndarray, nose_hex: str, nose_dark_hex: str,
                            mouth_hex: str, whisker_bright: float = 0.92, cheek_blush_hex: str = "#E6B4AE",
                            blush_amt: float = 0.07) -> np.ndarray:
        """Hand-draw dimensional baby-kitten nose, puffy `:3` muzzle cushions, velvety soft pout,
        gentle cheek warmth, recessed eye-socket liner, and delicate silky whiskers!"""
        x, y, z, ax = self.x, self.y, self.z, self.ax
        front_f = sstep(-0.145, -0.185, y)

        # 1) Puffy `:3` muzzle cushion shading (gives plush baby-kitten pillow volume under the nose!)
        # Luminous soft puffs centered at (±0.026, z=0.659)
        pad_l = np.exp(-((x + 0.025) / 0.026) ** 2 - ((z - 0.660) / 0.016) ** 2)
        pad_r = np.exp(-((x - 0.025) / 0.026) ** 2 - ((z - 0.660) / 0.016) ** 2)
        pads = np.clip(pad_l + pad_r, 0.0, 1.0) * front_f
        col_lin = col_lin * (1.0 + 0.045 * pads[:, None])

        # Soft warm shadow tuck directly beneath the puffy whisker pads & under the chin lip
        pad_sh = (
            np.exp(-((x + 0.024) / 0.024) ** 2 - ((z - 0.644) / 0.010) ** 2)
            + np.exp(-((x - 0.024) / 0.024) ** 2 - ((z - 0.644) / 0.010) ** 2)
        ) * front_f
        chin_cup = np.exp(-(ax / 0.026) ** 2 - ((z - 0.635) / 0.010) ** 2) * front_f
        warm_sh = hex_lin("#B89A8E")
        sh_w = np.clip(0.11 * pad_sh + 0.09 * chin_cup, 0.0, 0.22)
        col_lin = col_lin * (1.0 - sh_w[:, None]) + (col_lin * warm_sh[None, :]) * sh_w[:, None]

        # Subtle warm baby-kitten cheek warmth below outer eyes (barely perceptible healthy softness!)
        if blush_amt > 0.0:
            blush_c = hex_lin(cheek_blush_hex)
            d_bl = np.sqrt(((ax - 0.112) / 0.048) ** 2 + ((z - 0.662) / 0.028) ** 2)
            bl_w = (1.0 - sstep(0.2, 1.0, d_bl)) * front_f * blush_amt
            col_lin = col_lin * (1.0 - bl_w[:, None]) + blush_c[None, :] * bl_w[:, None]

        # 2) Soft velvety philtrum + cute downturned baby-kitten pout (NEVER a harsh MS-Paint black pen line!)
        c_mouth = hex_lin(mouth_hex)
        # Vertical velvety cleft from nose tip (0.667) to mouth apex (0.654)
        philtrum = (
            np.exp(-(ax / 0.0028) ** 2)
            * sstep(0.652, 0.656, z)
            * (1.0 - sstep(0.664, 0.669, z))
            * front_f
        )
        # Soft curved baby-kitten pout arch: z_arch(ax) = 0.6552 - 0.010 * (ax / 0.024)^1.6
        u_m = np.clip(ax / 0.024, 0.0, 1.35)
        z_arch = 0.6552 - 0.0100 * (u_m ** 1.60)
        # Soft fuzzy core + gentle outer plush shadow halo (feathers cleanly at mouth corners!)
        mouth_core = np.exp(-((z - z_arch) / 0.0028) ** 2) * (1.0 - sstep(0.62, 1.08, u_m)) * front_f
        mouth_halo = np.exp(-((z - z_arch) / 0.0072) ** 2) * (1.0 - sstep(0.55, 1.18, u_m)) * front_f
        # Tiny rosy lower lip pillow just under the center of the pout
        lip_pink = np.exp(-(ax / 0.011) ** 2 - ((z - 0.6485) / 0.0055) ** 2) * front_f
        c_lip = hex_lin(nose_hex) * 0.65 + col_lin * 0.35
        col_lin = col_lin * (1.0 - 0.22 * lip_pink[:, None]) + c_lip * (0.22 * lip_pink[:, None])
        m_alpha = np.clip(0.50 * mouth_core + 0.16 * mouth_halo + 0.40 * philtrum, 0.0, 0.66)
        col_lin = col_lin * (1.0 - m_alpha[:, None]) + c_mouth[None, :] * m_alpha[:, None]

        # 3) Dimensional velvety baby-kitten nose shield at (0, -0.210, 0.674)
        nz_c = 0.6745
        nx_n = ax / 0.0145
        ny_n = (z - nz_c) / 0.0095
        # Soft rounded kitten-nose shield: wider rounded top, gently tapered cute bottom point
        width_taper = 1.0 - 0.34 * sstep(0.35, -0.95, ny_n)
        d_nose = np.sqrt((nx_n / np.maximum(0.45, width_taper)) ** 2 + (ny_n + 0.10 * (nx_n ** 2)) ** 2)
        nose_mask = (1.0 - sstep(0.78, 1.10, d_nose + 0.05 * self.edge_wisp)) * front_f

        c_nose = hex_lin(nose_hex)
        c_nose_dk = hex_lin(nose_dark_hex)
        # Top-bridge velvety highlight + soft lower nose shadow
        bridge_hi = sstep(-0.2, 0.75, ny_n) * (1.0 - sstep(0.2, 0.9, nx_n))
        under_sh = sstep(0.1, -0.85, ny_n)
        nose_col = c_nose[None, :] * (1.0 + 0.22 * bridge_hi[:, None]) * (1.0 - 0.24 * under_sh[:, None])
        # Tiny delicate curved nostril commas on lower sides of nose!
        nost_d = np.sqrt(((ax - 0.0068) / 0.0036) ** 2 + ((z - (nz_c - 0.0022)) / 0.0022) ** 2)
        nost_m = (1.0 - sstep(0.45, 1.05, nost_d)) * nose_mask
        nose_col = nose_col * (1.0 - 0.62 * nost_m[:, None]) + c_nose_dk[None, :] * (0.62 * nost_m[:, None])
        # Tiny soft shadow tucked directly beneath the nose leather
        nose_drop = (1.0 - sstep(0.85, 1.35, np.sqrt((nx_n / 0.95) ** 2 + ((ny_n + 0.55) / 0.85) ** 2))) * (1.0 - nose_mask) * front_f
        col_lin = col_lin * (1.0 - 0.14 * nose_drop[:, None]) + c_nose_dk[None, :] * (0.14 * nose_drop[:, None])
        col_lin = col_lin * (1.0 - nose_mask[:, None]) + nose_col * nose_mask[:, None]

        # 4) Ultra-subtle plush whisker dimples (soft warm fur dots, NOT harsh black spots!)
        dimp = np.zeros_like(x)
        for wx, wz in ((0.032, 0.660), (0.044, 0.658), (0.036, 0.651)):
            dimp += np.exp(-((ax - wx) / 0.0032) ** 2 - ((z - wz) / 0.0028) ** 2)
        dimp = np.clip(dimp, 0.0, 1.0) * front_f
        col_lin = col_lin * (1.0 - 0.10 * dimp[:, None]) + c_mouth[None, :] * (0.10 * dimp[:, None])

        # 5) Delicate silky creamy-white kitten whiskers arching softly across cheeks!
        wh_col = np.array([whisker_bright, whisker_bright * 0.985, whisker_bright * 0.96], dtype=np.float32)
        wh_mask = np.zeros_like(x)
        for wz0, slope, droop in ((0.663, 0.09, 0.35), (0.657, -0.02, 0.42), (0.650, -0.13, 0.48)):
            t_w = np.clip((ax - 0.032) / 0.135, 0.0, 1.0)
            valid_w = (ax > 0.032) & (ax < 0.168)
            z_curve = wz0 + slope * (ax - 0.032) - droop * ((ax - 0.032) ** 2)
            line = np.exp(-((z - z_curve) / 0.00115) ** 2) * (np.maximum(0.0, np.sin(t_w * math.pi)) ** 0.55) * valid_w
            wh_mask = np.maximum(wh_mask, line)
        wh_mask *= sstep(-0.07, -0.14, y)
        col_lin = col_lin * (1.0 - 0.42 * wh_mask[:, None]) + wh_col[None, :] * (0.42 * wh_mask[:, None])

        # 6) Clean dark recessed socket strictly tucked BEHIND the 3D eyeball mesh (zero blinking gaps!)
        c_sock = hex_lin("#191210")
        col_lin = col_lin * (1.0 - self.eye_socket[:, None]) + c_sock[None, :] * self.eye_socket[:, None]
        return col_lin

    def apply_fur_finish(self, col_lin: np.ndarray, fur_contrast: float = 0.11,
                         toe_shadow_hex: str = "#8C7D76") -> np.ndarray:
        """Apply silky downy-fur strand luminance, warm/cool tip depth, soft toe dimples, and plush AO."""
        # Silky fine hair-strand shading (subtle warm highlights on fur tips, gentle cool depth in roots)
        strand_mul = 1.0 + fur_contrast * self.fur_val
        # Slightly softer strand texture right on the delicate nose/muzzle center
        nose_calm = np.exp(-(self.ax / 0.042) ** 2 - ((self.z - 0.666) / 0.032) ** 2) * sstep(-0.15, -0.20, self.y)
        strand_mul = strand_mul * (1.0 - 0.45 * nose_calm) + (1.0 + 0.55 * fur_contrast * self.fur_val) * (0.45 * nose_calm)
        col_lin = col_lin * strand_mul[:, None]

        # Whisper-soft plush toe dimples on paws & feet (organic 3-toe marshmallow paw charm!)
        c_toe = hex_lin(toe_shadow_hex)
        toe_w = np.clip(0.32 * self.paw_toes + 0.30 * self.foot_toes, 0.0, 0.36)
        col_lin = col_lin * (1.0 - toe_w[:, None]) + (col_lin * c_toe[None, :] * 1.05) * toe_w[:, None]

        # Gentle anatomical AO
        col_lin = col_lin * self.ao[:, None]
        return np.clip(col_lin, 0.0, 1.0)

    def paint_grey_white(self) -> np.ndarray:
        """Coat 0: Velvety Warm Smoky-Grey & Marshmallow-White Bicolor Kitten (ba3d26a8 & 535c1b46 style!)."""
        x, y, z, ax = self.x, self.y, self.z, self.ax
        wisp = self.edge_wisp

        # Rich, lovable, warm velvety smoky dove-grey + marshmallow cream-white (exact ba3d26a8 contrast!)
        c_grey = hex_lin("#776E6A")
        c_grey_hi = hex_lin("#8F8580")
        c_grey_dk = hex_lin("#584F4C")
        c_white = hex_lin("#F3EFEA")
        c_white_warm = hex_lin("#E4DDD5")
        c_ear_pink = hex_lin("#E0AEAA")

        # 1) Base smoky-grey plush coat with whisper-soft kitten forehead tabby depth & smooth velvety back!
        head_m = sstep(0.60, 0.68, z)
        arch_u = ax - 0.022 * np.sin(np.clip((z - 0.73) / 0.20, 0.0, 1.0) * math.pi)
        f_stripe = (
            np.exp(-((arch_u - 0.042) / 0.011) ** 2)
            + 0.80 * np.exp(-((arch_u - 0.080) / 0.012) ** 2)
            + 0.65 * np.exp(-((arch_u - 0.120) / 0.013) ** 2)
        ) * sstep(0.74, 0.79, z) * (1.0 - sstep(0.91, 0.97, z)) * sstep(0.06, -0.08, y)
        ck_z1 = 0.706 - 0.14 * np.maximum(0.0, ax - 0.115)
        ck_z2 = 0.678 - 0.10 * np.maximum(0.0, ax - 0.115)
        ck_bar = (
            0.70 * np.exp(-((z - ck_z1) / 0.010) ** 2)
            + 0.60 * np.exp(-((z - ck_z2) / 0.010) ** 2)
        ) * sstep(0.105, 0.145, ax) * (1.0 - sstep(0.22, 0.26, ax)) * sstep(0.04, -0.10, y)
        # Barely-there velvety tonal shading on back (smooth authentic bicolor grey coat, NOT zebra bars!)
        back_wave = 0.5 + 0.5 * np.sin((z * 40.0 + 1.5 * np.sin(ax * 12.0)) + 2.2 * self.clump)
        back_st = sstep(0.55, 0.90, back_wave) * (1.0 - head_m) * 0.07

        tabby_w = np.clip(0.30 * f_stripe + 0.24 * ck_bar + back_st, 0.0, 0.40)
        coat = c_grey[None, :] * (1.0 - 0.22 * self.clump[:, None]) + c_grey_hi[None, :] * (0.22 * np.maximum(0.0, self.clump)[:, None])
        coat = coat * (1.0 - tabby_w[:, None]) + c_grey_dk[None, :] * tabby_w[:, None]

        # Subtle darker velvety smoky ear tips
        coat = coat * (1.0 - 0.45 * self.ear_tip[:, None]) + c_grey_dk[None, :] * (0.45 * self.ear_tip[:, None])

        # 2) Silky Soft-Feathered Snowy-White Bicolor Mask (100% continuous in 3D, ZERO jagged paper tears!)
        # A) Inverted-V forehead blaze rising smoothly between eyes (z=0.68..0.825) + chubby white cheeks & chin!
        t_bl = np.clip((z - 0.685) / (0.822 - 0.685), 0.0, 1.0)
        blaze_hw = 0.068 * ((1.0 - t_bl) ** 1.45) + 0.002
        blaze = (
            (1.0 - sstep(blaze_hw - 0.016, blaze_hw + 0.016, ax + 0.009 * wisp))
            * sstep(0.65, 0.69, z)
            * (1.0 - sstep(0.805, 0.838, z + 0.010 * wisp))
            * sstep(-0.04, -0.12, y)
        )
        # Soft curved cheek-to-chin bicolor boundary (dips gracefully below the eyes & hugs the puffy cheeks!)
        # At center x=0, white rises to eyes; under eyes (ax=0.08..0.14), white kisses bottom of eye (z ~ 0.678),
        # then tapers gracefully down to chin crease at outer cheek sides (ax=0.22 -> z ~ 0.625)
        cheek_curve = 0.684 - 0.056 * sstep(0.065, 0.210, ax) - 0.040 * sstep(-0.10, 0.04, y)
        chin_cheeks = (
            (1.0 - sstep(cheek_curve - 0.020, cheek_curve + 0.018, z + 0.008 * wisp))
            * sstep(0.565, 0.605, z)
            * sstep(0.05, -0.08, y)
        )

        # B) Plush wide marshmallow-white chest & oval belly curving seamlessly down into thighs/groin!
        # Slightly wider across the round belly (z=0.25..0.52), curving smoothly back around outer flanks
        belly_hw = 0.168 + 0.024 * np.sin(np.clip((z - 0.12) / 0.46, 0.0, 1.0) * math.pi)
        chest_belly = (
            (1.0 - sstep(belly_hw - 0.026, belly_hw + 0.022, ax + 0.010 * wisp))
            * (1.0 - sstep(0.585, 0.625, z))
            * sstep(0.05, -0.09, y)
            * (1.0 - 0.85 * self.w_arm)  # keeps outer grey arm sleeves clean while armpit stays bright!
        )
        # Continuous soft white inner-armpit & inner-groin transition (eliminates harsh weak-point seams!)
        armpit_white = sstep(0.04, -0.06, y) * (1.0 - sstep(0.165, 0.215, ax + 0.008 * wisp)) * sstep(0.28, 0.36, z) * (1.0 - sstep(0.55, 0.60, z))

        # C) Cute snowy-white mitten paws (softly feathered cuff around wrist z ~ 0.342)
        mitten_cuff = self.w_arm * (1.0 - sstep(0.326, 0.356, z + 0.010 * wisp))

        # D) Cute snowy-white munchkin feet & lower ankles (softly curved plush cuff, higher in front than back!)
        foot_cuff_z = 0.145 - 0.032 * sstep(-0.04, 0.08, y)
        feet_white = (1.0 - sstep(foot_cuff_z - 0.024, foot_cuff_z + 0.020, z + 0.009 * wisp)) * (1.0 - self.w_tail)

        # E) Cute marshmallow-white puff tip on tail (y > 0.242)
        tail_tip = self.w_tail * sstep(0.232, 0.256, y + 0.007 * wisp)

        white_mask = np.maximum.reduce([blaze, chin_cheeks, chest_belly, armpit_white, mitten_cuff, feet_white, tail_tip])
        white_mask = np.clip(white_mask, 0.0, 1.0)
        white_fur = c_white[None, :] * (1.0 - 0.14 * np.maximum(0.0, -self.clump)[:, None]) + c_white_warm[None, :] * (0.14 * np.maximum(0.0, -self.clump)[:, None])
        col = coat * (1.0 - white_mask[:, None]) + white_fur * white_mask[:, None]

        # Subtle soft cream brighten right under the eyes so the big dark eyes pop adorably!
        col = col * (1.0 - 0.22 * self.under_eye_glow[:, None]) + c_white[None, :] * (0.22 * self.under_eye_glow[:, None])

        # 3) Velvety soft blush-pink inner ear tucked cleanly inside the ear hollow (outer ear rim stays rich smoky grey!)
        ear_in_rim = self.w_ear * sstep(-0.35, -0.78, self.ny) * (1.0 - sstep(0.905, 0.935, z)) * (1.0 - sstep(0.205, 0.232, ax)) * (1.0 - self.inner_ear * 0.6)
        col = col * (1.0 - 0.42 * ear_in_rim[:, None]) + c_white[None, :] * (0.42 * ear_in_rim[:, None])
        col = col * (1.0 - 0.82 * self.inner_ear[:, None]) + c_ear_pink[None, :] * (0.82 * self.inner_ear[:, None])

        # 4) Face artistry (dimensional rose-pink nose, plush `:3` pads, soft pout, silky whiskers)
        col = self.paint_face_features(
            col,
            nose_hex="#E598A0",
            nose_dark_hex="#9E5760",
            mouth_hex="#7A5A5A",
            whisker_bright=0.95,
            cheek_blush_hex="#E8B8B4",
            blush_amt=0.06,
        )
        col = self.apply_fur_finish(col, fur_contrast=0.155, toe_shadow_hex="#998E8A")
        return self._unflatten(col)

    def _paint_tabby_family(
        self,
        base_hex: str,
        hi_hex: str,
        stripe_hex: str,
        stripe_dk_hex: str,
        cream_hex: str,
        cream_sh_hex: str,
        ear_pink_hex: str,
        nose_hex: str,
        nose_dk_hex: str,
        mouth_hex: str,
        stripe_strength: float = 0.62,
        fur_contrast: float = 0.11,
    ) -> np.ndarray:
        """Shared anatomical 3D tabby artist powering BOTH `coat_cream` (8c1e7338/fb4ddda5 oatmeal tabby!)
        and `coat_brown_tabby` (warm caramel-brown tabby) — 100% seamless across every UV seam!"""
        x, y, z, ax = self.x, self.y, self.z, self.ax
        wisp = self.edge_wisp

        c_base = hex_lin(base_hex)
        c_hi = hex_lin(hi_hex)
        c_st = hex_lin(stripe_hex)
        c_st_dk = hex_lin(stripe_dk_hex)
        c_cream = hex_lin(cream_hex)
        c_cream_sh = hex_lin(cream_sh_hex)
        c_ear_pk = hex_lin(ear_pink_hex)

        # 1) Plush warm base coat with gentle sun-kissed downy value flow
        coat = c_base[None, :] * (1.0 - 0.25 * np.maximum(0.0, self.clump)[:, None]) + c_hi[None, :] * (0.25 * np.maximum(0.0, self.clump)[:, None])
        # Slightly warmer deeper tone along dorsal spine & back of head
        dorsal_w = sstep(0.02, 0.18, y) * (1.0 - sstep(0.05, 0.16, ax))
        coat = coat * (1.0 - 0.24 * dorsal_w[:, None]) + c_st[None, :] * (0.24 * dorsal_w[:, None])

        # 2) ANATOMICAL FELINE TABBY MARKINGS (authentic baby-kitten M-chevron & broken mackerel fur!)
        # A) Iconic baby-kitten forehead "M" chevron (fb4ddda5.png & 8c1e7338.png!)
        fh_front = sstep(0.05, -0.09, y) * sstep(0.742, 0.774, z) * (1.0 - sstep(0.915, 0.975, z))
        z_norm = np.clip((z - 0.765) / 0.155, 0.0, 1.0)
        # Crisp V-chevron forming the iconic kitten forehead "M": flares gracefully outward from center brow!
        v_x = 0.004 + 0.044 * (z_norm ** 0.85)
        m_v = np.exp(-((ax - v_x + 0.005 * wisp) / 0.0095) ** 2) * sstep(0.766, 0.790, z) * (1.0 - sstep(0.875, 0.925, z))
        # Outer legs of the "M": sweeping gently out & back from above inner/mid eyes toward the ears
        m_leg_x = 0.056 + 0.045 * (z_norm ** 1.15)
        m_leg = np.exp(-((ax - m_leg_x + 0.005 * wisp) / 0.0110) ** 2) * sstep(0.752, 0.778, z)
        # Soft temple brow arc flanking outer eyes
        m_out_x = 0.108 + 0.036 * z_norm
        m_out = np.exp(-((ax - m_out_x + 0.006 * wisp) / 0.0115) ** 2) * sstep(0.748, 0.775, z) * (1.0 - sstep(0.87, 0.93, z))
        # Cute little center brow diamond/pip above the nose bridge (fb4ddda5.png!)
        m_ctr = np.exp(-(ax / 0.0085) ** 2 - ((z - 0.835) / 0.022) ** 2)
        forehead_m = np.clip(0.95 * m_v + 0.85 * m_leg + 0.65 * m_out + 0.72 * m_ctr, 0.0, 1.0) * fh_front

        # B) Cute swept tabby cheek "mascara" bars curving outward from outer eye corners!
        t_ck = np.clip((ax - 0.112) / 0.125, 0.0, 1.0)
        ck1_z = 0.712 - 0.024 * t_ck - 0.012 * (t_ck ** 2)
        ck2_z = 0.678 - 0.018 * t_ck
        cheek_bars = (
            0.90 * np.exp(-((z - ck1_z + 0.005 * wisp) / 0.0095) ** 2)
            + 0.75 * np.exp(-((z - ck2_z + 0.005 * wisp) / 0.0105) ** 2)
        ) * sstep(0.105, 0.132, ax) * (1.0 - sstep(0.225, 0.255, ax)) * sstep(0.06, -0.08, y)

        # C) Crown & back-of-head longitudinal tabby ribbons flowing cleanly down the nape!
        crown_back = sstep(-0.06, 0.08, y) * sstep(0.58, 0.66, z)
        crown_s = (
            0.85 * np.exp(-((ax + 0.007 * wisp) / 0.019) ** 2)
            + 0.72 * np.exp(-((ax - 0.066 + 0.007 * wisp) / 0.016) ** 2)
            + 0.58 * np.exp(-((ax - 0.128 + 0.007 * wisp) / 0.016) ** 2)
        ) * crown_back

        # D) Organic broken feline mackerel body stripes (curved ribs + soft dorsal spine — NO straight zebra bars!)
        body_m = (1.0 - sstep(0.56, 0.62, z)) * (1.0 - self.w_tail) * (1.0 - self.w_foot * (1.0 - sstep(0.045, 0.095, z)))
        # Soft continuous dorsal spine stripe running down the center of the back!
        spine_st = np.exp(-((ax + 0.010 * wisp) / 0.036) ** 2) * sstep(0.06, 0.16, y) * body_m * 0.75
        # Gently arched rib stripes curving DOWNWARD along the flanks with natural organic tabby breakup!
        rib_arch = z + 0.105 * (ax ** 1.35) * np.where(y > 0.0, 1.0, -0.6)
        rib_phase = rib_arch * 52.0 + 3.0 * self.clump + 0.65 * wisp
        rib_break = sstep(-0.25, 0.22, self.clump + 0.35 * np.cos(ax * 22.0 + z * 12.0))
        mackerel = sstep(0.28, 0.86, np.sin(rib_phase)) * (0.48 + 0.52 * rib_break) * body_m
        belly_clear = (1.0 - sstep(0.085, 0.155, ax)) * sstep(0.02, -0.10, y) * (1.0 - sstep(0.45, 0.53, z))
        mackerel *= (1.0 - 0.85 * belly_clear)
        # Two delicate soft curved chest tabby "necklace" arcs (signature detail of 8c1e7338.png!)
        neck_arc1 = np.exp(-((z - (0.525 + 0.028 * (ax / 0.16) ** 2) + 0.005 * wisp) / 0.011) ** 2)
        neck_arc2 = np.exp(-((z - (0.468 + 0.024 * (ax / 0.16) ** 2) + 0.005 * wisp) / 0.011) ** 2)
        chest_neck = np.clip(0.75 * neck_arc1 + 0.52 * neck_arc2, 0.0, 1.0) * sstep(0.02, -0.10, y) * (1.0 - sstep(0.14, 0.21, ax))

        # E) Seamless arm & ankle tabby rings (continuous in 3D right across shoulder seam!)
        arm_ring = sstep(0.35, 0.86, np.sin(z * 78.0 + 1.4 * self.clump + 0.5 * wisp)) * self.w_arm * sstep(0.325, 0.365, z)
        # F) Soft tail tabby rings + warm dark tail tip!
        tail_ring = sstep(0.25, 0.82, np.sin(y * 135.0 + 0.6 * wisp)) * self.w_tail
        tail_tip_dk = self.w_tail * sstep(0.248, 0.270, y + 0.005 * wisp)

        all_stripes = np.maximum.reduce([
            forehead_m, cheek_bars, crown_s * 0.70, spine_st, mackerel * 0.64, chest_neck * 0.56, arm_ring * 0.72, tail_ring * 0.85
        ])
        st_col = c_st[None, :] * (1.0 - 0.35 * forehead_m[:, None]) + c_st_dk[None, :] * (0.35 * forehead_m[:, None])
        w_st = np.clip(all_stripes * stripe_strength, 0.0, 0.82)
        col = coat * (1.0 - w_st[:, None]) + st_col * w_st[:, None]

        # Darker cute velvety ear tips (fb4ddda5.png!) & tail tip
        col = col * (1.0 - 0.55 * self.ear_tip[:, None]) + c_st_dk[None, :] * (0.55 * self.ear_tip[:, None])
        col = col * (1.0 - 0.50 * tail_tip_dk[:, None]) + c_st_dk[None, :] * (0.50 * tail_tip_dk[:, None])

        # 3) Luminous Soft Vanilla-Cream Muzzle, Inner Eye Rings, Plush Belly & Pale Paws!
        cream_fur = c_cream[None, :] * (1.0 - 0.14 * np.maximum(0.0, -self.clump)[:, None]) + c_cream_sh[None, :] * (0.14 * np.maximum(0.0, -self.clump)[:, None])
        # Soft creamy muzzle & chin cushion (below eyes, hugging the puffy cheeks softly!)
        d_muz = np.sqrt((ax / 0.105) ** 2 + ((z - 0.652) / 0.048) ** 2)
        muz_cream = (1.0 - sstep(0.45, 1.12, d_muz + 0.12 * wisp)) * sstep(-0.08, -0.16, y)
        # Delicate bright cream inner-eye & lower-eye halo (classic adorable kitten tabby highlight!)
        eye_halo = self.under_eye_glow * 0.72
        # Soft creamy lower belly & chest center glow
        belly_hw = 0.135 + 0.025 * np.sin(np.clip((z - 0.10) / 0.42, 0.0, 1.0) * math.pi)
        belly_cr = (
            (1.0 - sstep(belly_hw - 0.045, belly_hw + 0.035, ax + 0.012 * wisp))
            * sstep(0.05, 0.14, z)
            * (1.0 - sstep(0.46, 0.56, z))
            * sstep(0.02, -0.10, y)
            * 0.72
        )
        # Soft pale-cream mittens & pale-cream little feet (8c1e7338.png!)
        paw_cr = self.w_arm * (1.0 - sstep(0.315, 0.355, z + 0.012 * wisp)) * 0.78
        foot_cr = self.w_foot * (1.0 - sstep(0.045, 0.095, z + 0.010 * wisp)) * 0.78

        cream_m = np.clip(np.maximum.reduce([muz_cream * 0.88, eye_halo, belly_cr, paw_cr, foot_cr]), 0.0, 0.90)
        col = col * (1.0 - cream_m[:, None]) + cream_fur * cream_m[:, None]

        # 4) Soft velvety blush-cream inner ears tucked cleanly inside ear hollow
        ear_in_rim = self.w_ear * sstep(-0.35, -0.78, self.ny) * (1.0 - sstep(0.905, 0.935, z)) * (1.0 - sstep(0.205, 0.232, ax)) * (1.0 - self.inner_ear * 0.55)
        col = col * (1.0 - 0.42 * ear_in_rim[:, None]) + c_cream[None, :] * (0.42 * ear_in_rim[:, None])
        col = col * (1.0 - 0.80 * self.inner_ear[:, None]) + c_ear_pk[None, :] * (0.80 * self.inner_ear[:, None])

        # 5) Face artistry
        col = self.paint_face_features(
            col,
            nose_hex=nose_hex,
            nose_dark_hex=nose_dk_hex,
            mouth_hex=mouth_hex,
            whisker_bright=0.94,
            cheek_blush_hex="#E5B6AA",
            blush_amt=0.05,
        )
        col = self.apply_fur_finish(col, fur_contrast=fur_contrast, toe_shadow_hex=stripe_hex)
        return self._unflatten(col)

    def paint_cream_tabby(self) -> np.ndarray:
        """Coat 1: Warm Sandy-Beige / Oatmeal Baby Tabby (exact sunlit golden-oatmeal warmth of 8c1e7338 & fb4ddda5!)."""
        return self._paint_tabby_family(
            base_hex="#D2B99E",
            hi_hex="#E5D3BE",
            stripe_hex="#8A6E56",
            stripe_dk_hex="#684F3C",
            cream_hex="#F6EFE5",
            cream_sh_hex="#E5D8C7",
            ear_pink_hex="#E2B8AA",
            nose_hex="#C4837B",
            nose_dk_hex="#764540",
            mouth_hex="#6B4F46",
            stripe_strength=0.64,
            fur_contrast=0.155,
        )

    def paint_brown_tabby(self) -> np.ndarray:
        """Coat 2: Rich Warm Toasted-Caramel Classic Tabby."""
        return self._paint_tabby_family(
            base_hex="#BC8A61",
            hi_hex="#D5A880",
            stripe_hex="#6A442C",
            stripe_dk_hex="#442818",
            cream_hex="#F5EADB",
            cream_sh_hex="#DFCBB7",
            ear_pink_hex="#E2B0A0",
            nose_hex="#C87870",
            nose_dk_hex="#763B35",
            mouth_hex="#5A392E",
            stripe_strength=0.74,
            fur_contrast=0.160,
        )

    def _unflatten(self, col_lin: np.ndarray) -> np.ndarray:
        out = np.zeros((self.H, self.W, 3), dtype=np.float32)
        out[self.idx] = lin_to_srgb(col_lin)
        return np.clip(out, 0.0, 1.0)

    def get_height_map(self) -> np.ndarray:
        out = np.full((self.H, self.W), 0.5, dtype=np.float32)
        out[self.idx] = self.height
        return out


def save_rgb(arr: np.ndarray, path: Path):
    Image.fromarray((np.clip(arr, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8), "RGB").save(path, compress_level=4)
    print("SAVED:", path)


def save_gray(arr: np.ndarray, path: Path):
    Image.fromarray((np.clip(arr, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8), "L").save(path, compress_level=4)
    print("SAVED:", path)


def main():
    painter = KittenCoatPainter(BAKE_NPZ)
    save_gray(painter.get_height_map(), OUT_DIR / "fur_height.png")
    save_rgb(painter.paint_grey_white(), OUT_DIR / "coat_grey_white.png")
    save_rgb(painter.paint_cream_tabby(), OUT_DIR / "coat_cream.png")
    save_rgb(painter.paint_brown_tabby(), OUT_DIR / "coat_brown_tabby.png")
    print("ALL 3 REDRAWN 3D PAINTERLY COATS + SILKY FUR HEIGHT DONE!")


if __name__ == "__main__":
    main()
