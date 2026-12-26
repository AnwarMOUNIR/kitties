import heapq
import math
import os
import bpy
import bmesh
import numpy as np

STL_PATH = r"C:\Users\Anwar\.gemini\antigravity\brain\6d180090-f90f-4a2f-aaab-c2fb14a00012\.user_uploaded\media_1798320817670_a6b1bb05.stl"
OUT_GLB = r"C:\Users\Anwar\.gemini\antigravity\worktrees\kitties\create_inspiration_cat_model\assets\cats\banana_cat.glb"
OUT_DIR = r"C:\Users\Anwar\.gemini\antigravity\brain\6d180090-f90f-4a2f-aaab-c2fb14a00012\scratch\banana_inspect"
os.makedirs(OUT_DIR, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.stl_import(filepath=STL_PATH)
obj = bpy.context.selected_objects[0]
bpy.context.view_layer.objects.active = obj
obj.name = "BananaCat"

# Stand upright (STL Y-up -> Blender Z-up)
obj.rotation_euler = (math.radians(90.0), 0.0, 0.0)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

# Merge duplicate STL triangle vertices so topology & normals are watertight!
bm = bmesh.new()
bm.from_mesh(obj.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
bm.to_mesh(obj.data)
obj.data.update()

mesh = obj.data
for p in mesh.polygons:
    p.use_smooth = True
mesh.update()

n_v = len(mesh.vertices)
co = np.empty(n_v * 3, dtype=np.float32)
mesh.vertices.foreach_get("co", co)
co = co.reshape((-1, 3))

# Unit-height coordinates u_co (z in [0, 1]) for clean segmentation & shading;
# we will scale final mesh to 0.82 m right before glTF export.
cx = 0.5 * (co[:, 0].min() + co[:, 0].max())
cy = 0.5 * (co[:, 1].min() + co[:, 1].max())
min_z = co[:, 2].min()
dz = co[:, 2].max() - min_z
co[:, 0] = (co[:, 0] - cx) / dz
co[:, 1] = (co[:, 1] - cy) / dz
co[:, 2] = (co[:, 2] - min_z) / dz

mesh.vertices.foreach_set("co", co.ravel())
mesh.update()
no_flat = np.empty(n_v * 3, dtype=np.float32)
mesh.vertices.foreach_get("normal", no_flat)
no = no_flat.reshape((-1, 3))

# Build adjacency + concave dihedral & mean-curvature crease strength
bm.clear()
bm.from_mesh(mesh)
bm.verts.ensure_lookup_table()
bm.edges.ensure_lookup_table()

adj = [[] for _ in range(n_v)]
concavity = np.zeros(n_v, dtype=np.float32)
edge_dihedral = np.zeros(n_v, dtype=np.float32)

for v in bm.verts:
    nbs = [e.other_vert(v).index for e in v.link_edges]
    if nbs:
        diff = co[nbs] - co[v.index]
        concavity[v.index] = float(np.mean(diff @ no[v.index]))

for e in bm.edges:
    u, v = e.verts[0].index, e.verts[1].index
    length = float(np.linalg.norm(co[u] - co[v]))
    dih_val = 0.0
    if len(e.link_faces) == 2:
        f0, f1 = e.link_faces[0], e.link_faces[1]
        n0 = np.array(f0.normal, dtype=np.float32)
        c0 = np.array(f0.calc_center_median(), dtype=np.float32)
        c1 = np.array(f1.calc_center_median(), dtype=np.float32)
        ang = float(e.calc_face_angle(0.0))
        if float(np.dot(c1 - c0, n0)) > 0.0:
            dih_val = ang
            if dih_val > edge_dihedral[u]:
                edge_dihedral[u] = dih_val
            if dih_val > edge_dihedral[v]:
                edge_dihedral[v] = dih_val
    adj[u].append((v, length, dih_val))
    adj[v].append((u, length, dih_val))

c_pos = np.clip(concavity / (np.percentile(np.abs(concavity), 96) + 1e-8), 0.0, 3.0)
d_pos = np.clip(edge_dihedral / (np.percentile(edge_dihedral, 96) + 1e-8), 0.0, 3.0)
crease = np.maximum(c_pos, d_pos)

# ==============================================================================
# 1. CREASE-BARRIER MULTI-SOURCE DIJKSTRA WATERSHED SEGMENTATION
# Regions:
#   0 = BANANA_PEEL
#   1 = STEM
#   2 = CAT_HEAD
#   3 = EYE_L (x < 0)
#   4 = EYE_R (x > 0)
#   5 = ARM_L (x < 0)
#   6 = ARM_R (x > 0)
#   7 = LEG_L (x < 0)
#   8 = LEG_R (x > 0)
# ==============================================================================
x, y, z = co[:, 0], co[:, 1], co[:, 2]

seeds = {}

def add_seeds(mask, label):
    idxs = np.where(mask)[0]
    for i in idxs:
        seeds[int(i)] = label
    print(f"Seeds for label {label}: {len(idxs)}")

# 0: BANANA_PEEL seeds (strictly inside the peel, including bottom centerline & rear bottom!)
m_banana = (
    (y > 0.085)                                                        # entire back spine & rear bottom behind legs
    | ((np.abs(x) < 0.055) & (z < 0.36))                               # entire bottom & lower belly centerline between legs
    | ((np.abs(x) < 0.11) & (y < -0.05) & (z > 0.70) & (z < 0.83))     # upper front peel above face
    | ((np.abs(x) < 0.11) & (y < -0.06) & (z > 0.12) & (z < 0.35))     # lower front belly peel below chin
    | ((np.abs(x) > 0.14) & (z > 0.33) & (z < 0.72) & (y > -0.015))    # left/right side peel strictly behind face rim (y > -0.015)
)
add_seeds(m_banana, 0)

# 1: STEM seeds (well above the stem collar crease at z ~ 0.865)
add_seeds(z > 0.90, 1)

# 2: CAT_HEAD seeds (forehead, full temples up to face rim, cheeks, nose, whisker pads, chin — excluding eyeballs!)
eye_l_seed_d = np.sqrt(((x + 0.082) / 0.028) ** 2 + ((z - 0.502) / 0.016) ** 2)
eye_r_seed_d = np.sqrt(((x - 0.082) / 0.028) ** 2 + ((z - 0.502) / 0.016) ** 2)
eye_excl = (np.sqrt(((x + 0.082) / 0.058) ** 2 + ((z - 0.502) / 0.038) ** 2) < 1.0) | (
    np.sqrt(((x - 0.082) / 0.058) ** 2 + ((z - 0.502) / 0.038) ** 2) < 1.0
)
# In crease_grid_side.png, the face cutout rim runs along a plane: y_rim(z) ~ -0.048 - 0.42*(z - 0.53)^2 / 0.02
# Stay ~0.025 in front of that rim so all temple fur tufts are seeded as HEAD and stop cleanly at the outer rim crease!
y_rim_est = -0.050 - 2.6 * ((z - 0.525) ** 2)
m_head = (
    (~eye_excl)
    & (z > 0.398)
    & (z < 0.650)
    & (y < (y_rim_est - 0.022))
)
add_seeds(m_head, 2)

# 3 & 4: EYE_L & EYE_R seeds (center of sculpted almond eyeball domes!)
add_seeds((eye_l_seed_d < 1.0) & (y < -0.17), 3)
add_seeds((eye_r_seed_d < 1.0) & (y < -0.17), 4)

# 5 & 6: ARM_L & ARM_R seeds (well outside arm socket crease at |x| ~ 0.15)
add_seeds((x < -0.185) & (z > 0.18) & (z < 0.31), 5)
add_seeds((x > 0.185) & (z > 0.18) & (z < 0.31), 6)

# 7 & 8: LEG_L & LEG_R seeds (feet & lower shins strictly outside |x| > 0.095)
add_seeds((x < -0.095) & (z < 0.085), 7)
add_seeds((x > 0.095) & (z < 0.085), 8)

dist = np.full(n_v, 1e18, dtype=np.float64)
label = np.full(n_v, -1, dtype=np.int32)
pq = []
for idx, lbl in seeds.items():
    dist[idx] = 0.0
    label[idx] = lbl
    heapq.heappush(pq, (0.0, idx))

while pq:
    d_u, u = heapq.heappop(pq)
    if d_u > dist[u]:
        continue
    lu = label[u]
    cu = float(crease[u])
    for v, length, dih_val in adj[u]:
        # Strong penalty on concave dihedral edges + concave vertices -> stops dead on every socket/eyelid/face crease!
        barrier = max(cu, float(crease[v]), dih_val * 8.0)
        w = length * (1.0 + 320.0 * (barrier ** 2.4))
        nd = d_u + w
        if nd < dist[v]:
            dist[v] = nd
            label[v] = lu
            heapq.heappush(pq, (nd, v))

for k in range(9):
    print(f"Segmented region {k}: {(label == k).sum()} verts")

# Compute smooth 1-2 ring boundary feather weights (for anti-aliased transitions & socket AO)
def smooth_field(vals, iters=3):
    out = vals.astype(np.float32).copy()
    for _ in range(iters):
        nxt = out.copy()
        for u in range(n_v):
            nbs = [nb[0] for nb in adj[u]]
            if nbs:
                nxt[u] = 0.5 * out[u] + 0.5 * float(np.mean(out[nbs]))
        out = nxt
    return out

# ==============================================================================
# 2. SAVE SEGMENTATION DEBUG IMAGE TO VERIFY ZERO BLEED
# ==============================================================================
def save_bpy_png(rgb_uint8, path):
    H, W, _ = rgb_uint8.shape
    flipped = rgb_uint8[::-1, :, :].astype(np.float32) / 255.0
    rgba = np.concatenate([flipped, np.ones((H, W, 1), dtype=np.float32)], axis=2)
    im = bpy.data.images.new("diag", width=W, height=H, alpha=True)
    im.pixels.foreach_set(rgba.ravel())
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)

seg_palette = np.array([
    [235, 210, 75],   # 0 banana
    [110, 85, 45],    # 1 stem
    [215, 190, 155],  # 2 head
    [20, 220, 255],   # 3 eye L
    [20, 220, 255],   # 4 eye R
    [255, 130, 90],   # 5 arm L
    [255, 130, 90],   # 6 arm R
    [160, 110, 240],  # 7 leg L
    [160, 110, 240],  # 8 leg R
], dtype=np.uint8)

W, H = 800, 800
zbuf = np.full((H, W), 1e9, dtype=np.float32)
cbuf = np.full((H, W, 3), 30, dtype=np.uint8)
for i in range(n_v):
    if no[i, 1] > 0.18:
        continue
    u = int(round(W * 0.5 + co[i, 0] * 720.0))
    v = int(round(760 - co[i, 2] * 720.0))
    if 1 <= u < W - 1 and 1 <= v < H - 1 and co[i, 1] < zbuf[v, u]:
        zbuf[v, u] = co[i, 1]
        sh = 0.45 + 0.55 * max(0.0, float(-no[i, 1]))
        c = (seg_palette[label[i]].astype(np.float32) * sh).astype(np.uint8)
        cbuf[v-1:v+2, u-1:u+2] = c
save_bpy_png(cbuf, os.path.join(OUT_DIR, "seg_front_debug.png"))

# ==============================================================================
# 3. HIGH-CRAFT PAINTERLY COLORING MATCHING REFERENCE IMAGES
# ==============================================================================
def srgb_to_lin(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)

def hex_lin(h):
    c = np.array([int(h[1:3], 16), int(h[3:5], 16), int(h[5:7], 16)], dtype=np.float32) / 255.0
    return srgb_to_lin(c)

# Smooth AO field from concavity
ao_raw = smooth_field(np.clip(concavity / (np.percentile(np.abs(concavity), 95) + 1e-8), -0.6, 1.4), iters=2)
valley_ao = np.clip(ao_raw, 0.0, 1.0)
ridge_hi = np.clip(-ao_raw, 0.0, 0.6) / 0.6

# Smooth region masks (1-ring anti-aliased transitions where appropriate)
m_peel = smooth_field((label == 0).astype(np.float32), iters=1)
m_stem = smooth_field((label == 1).astype(np.float32), iters=1)
m_head_f = smooth_field((label == 2).astype(np.float32), iters=1)
m_limbs = smooth_field(((label >= 5) & (label <= 8)).astype(np.float32), iters=1)
m_eyes_hard = (label == 3) | (label == 4)
m_eye_rim = smooth_field(m_eyes_hard.astype(np.float32), iters=2)

# --- A. BANANA PEEL (deeper, richer ripe mustard-ochre matching reference) ---
c_peel_mid = hex_lin("#BD9F2C")
c_peel_hi = hex_lin("#D1B43B")
c_peel_olive = hex_lin("#7A6922")
c_peel_crown = hex_lin("#5E501B")
c_peel_bruise = hex_lin("#232017")
c_peel_bruise_mid = hex_lin("#594F26")

# Base peel + sculpted ridge highlights & groove olive shading
theta = np.arctan2(y, x)
facet = 0.5 + 0.5 * np.cos(theta * 5.0 + 0.4)
peel_rgb = (
    c_peel_mid[None, :] * (1.0 - 0.34 * ridge_hi[:, None])
    + c_peel_hi[None, :] * (0.34 * ridge_hi[:, None])
)
# Darken concave vertical banana grooves
groove_w = np.clip(valley_ao * (0.42 + 0.58 * np.clip((z - 0.40) / 0.38, 0.0, 1.0)), 0.0, 0.82)
peel_rgb = peel_rgb * (1.0 - groove_w[:, None]) + c_peel_olive[None, :] * groove_w[:, None]
# Directional underside/side wrap shading (slightly deeper on sides & lower back like reference)
wrap_sh = 0.86 + 0.14 * np.clip(-no[:, 1] * 0.6 + no[:, 2] * 0.4 + 0.3, 0.0, 1.0)
peel_rgb = peel_rgb * wrap_sh[:, None] * (0.93 + 0.09 * facet[:, None])

# Characteristic center-belly vertical olive-ochre seam/shadow below chin (x ~ 0, z in 0.18..0.39, y < -0.08)
belly_seam = (
    np.exp(-((x / 0.032) ** 2))
    * np.clip((-y - 0.08) / 0.08, 0.0, 1.0)
    * np.exp(-(((z - 0.29) / 0.10) ** 2))
)
peel_rgb = peel_rgb * (1.0 - 0.36 * belly_seam[:, None]) + c_peel_olive[None, :] * (0.36 * belly_seam[:, None])

# Top olive-gold crown gradient + radiating vertical peel streaks under stem (z in 0.62..0.88)
w_top = np.clip((z - 0.66) / 0.21, 0.0, 1.0) ** 1.22
crown_streaks = (0.5 + 0.5 * np.cos(theta * 7.0 - 0.3)) * np.clip((z - 0.58) / 0.26, 0.0, 1.0) * (1.0 - w_top * 0.35)
peel_rgb = peel_rgb * (1.0 - 0.42 * crown_streaks[:, None]) + c_peel_olive[None, :] * (0.42 * crown_streaks[:, None])
peel_rgb = peel_rgb * (1.0 - 0.72 * w_top[:, None]) + c_peel_crown[None, :] * (0.72 * w_top[:, None])

# Iconic bottom ripened/bruised banana tip matching reference (deep charcoal-olive tip bulge between legs!)
tip_bulge = np.exp(-((x / 0.095) ** 2 + ((y + 0.115) / 0.125) ** 2 + ((z - 0.120) / 0.110) ** 2))
bottom_cap = np.clip((0.19 - z) / 0.13, 0.0, 1.0) ** 1.25
w_bruise_mid = np.clip(0.92 * tip_bulge + 0.72 * np.clip((0.29 - z) / 0.18, 0.0, 1.0), 0.0, 1.0)
w_bruise_dark = np.clip(0.98 * (tip_bulge ** 1.2) + 0.82 * bottom_cap, 0.0, 1.0)
peel_rgb = peel_rgb * (1.0 - 0.75 * w_bruise_mid[:, None]) + c_peel_bruise_mid[None, :] * (0.75 * w_bruise_mid[:, None])
peel_rgb = peel_rgb * (1.0 - 0.90 * w_bruise_dark[:, None]) + c_peel_bruise[None, :] * (0.90 * w_bruise_dark[:, None])

# Deeper contact shadow along face rim & limb sockets
socket_edge = np.clip(m_peel * (m_head_f + m_limbs + m_stem) * 3.8, 0.0, 0.68)
peel_rgb = peel_rgb * (1.0 - socket_edge[:, None]) + c_peel_crown[None, :] * socket_edge[:, None]

# --- B. STEM (deeper dark olive-umber) ---
c_stem_side = hex_lin("#3C321B")
c_stem_top = hex_lin("#534628")
c_stem_dark = hex_lin("#1F190C")
w_cap = np.clip((no[:, 2] - 0.45) / 0.45, 0.0, 1.0) * np.clip((z - 0.96) / 0.03, 0.0, 1.0)
stem_rgb = c_stem_side[None, :] * (1.0 - w_cap[:, None]) + c_stem_top[None, :] * w_cap[:, None]
w_stem_base = np.clip((0.89 - z) / 0.038, 0.0, 1.0)
stem_rgb = stem_rgb * (1.0 - 0.75 * w_stem_base[:, None]) + c_stem_dark[None, :] * (0.75 * w_stem_base[:, None])

# --- C. ARMS & LEGS (richer warm khaki-taupe with deep socket/underside AO) ---
c_limb_base = hex_lin("#9B8764")
c_limb_hi = hex_lin("#B5A07B")
c_limb_ao = hex_lin("#63533A")
up_sh = np.clip(0.45 + 0.55 * no[:, 2], 0.0, 1.0)
front_sh = np.clip(0.75 + 0.25 * (-no[:, 1]), 0.55, 1.0)
limb_rgb = (
    c_limb_base[None, :] * (0.68 + 0.32 * up_sh[:, None]) * front_sh[:, None]
    + c_limb_hi[None, :] * (0.18 * ridge_hi[:, None])
)
# Inner-thigh / under-arm / ankle-crease / socket AO
inner_limb = np.clip(1.0 - (np.abs(x) - 0.08) / 0.09, 0.0, 1.0) * np.clip((0.17 - z) / 0.12, 0.0, 1.0) * 0.35
under_arm = np.clip(-no[:, 2], 0.0, 1.0) * np.clip((z - 0.16) / 0.08, 0.0, 1.0) * 0.32
limb_ao_w = np.clip(valley_ao * 0.85 + inner_limb + under_arm + np.clip(m_peel * 2.2, 0.0, 0.55), 0.0, 0.82)
limb_rgb = limb_rgb * (1.0 - limb_ao_w[:, None]) + c_limb_ao[None, :] * limb_ao_w[:, None]

# --- D. CAT HEAD / FACE (moodier, richer sculpted taupe-tabby matching reference!) ---
c_fur_base = hex_lin("#A48F71")
c_fur_light = hex_lin("#C2AE8F")
c_fur_tabby = hex_lin("#705A41")
c_fur_rim = hex_lin("#5E4B35")
c_socket_dark = hex_lin("#4F3E2D")
c_muzzle = hex_lin("#DFD8CF")
c_muzzle_shade = hex_lin("#998777")
c_nose_pink = hex_lin("#BA7B75")
c_nostril = hex_lin("#4A2B29")
c_mouth = hex_lin("#422D2A")
c_eyeliner = hex_lin("#14110F")

head_rgb = c_fur_base[None, :] * (1.0 - 0.30 * ridge_hi[:, None]) + c_fur_light[None, :] * (0.30 * ridge_hi[:, None])

# Broad hood/temple/cheek wrap shadow (darker as face curves back toward the banana hood rim!)
face_center_d = np.sqrt((x / 0.135) ** 2 + ((z - 0.495) / 0.125) ** 2)
hood_wrap = np.clip((face_center_d - 0.58) / 0.48, 0.0, 1.0) ** 1.25 * 0.58
head_rgb = head_rgb * (1.0 - hood_wrap[:, None]) + c_fur_rim[None, :] * hood_wrap[:, None]

# Forehead tabby M-stripes + sculpted fur valleys (z > 0.508)
fh_mask = np.clip((z - 0.505) / 0.035, 0.0, 1.0)
ax = np.abs(x) + 0.14 * (z - 0.56)
b1 = np.exp(-((ax - 0.024) / 0.015) ** 2)
b2 = np.exp(-((ax - 0.076) / 0.018) ** 2)
tabby_w = np.clip((0.62 * b1 + 0.50 * b2 + 0.65 * valley_ao) * fh_mask, 0.0, 0.85)
head_rgb = head_rgb * (1.0 - tabby_w[:, None]) + c_fur_tabby[None, :] * tabby_w[:, None]

# Deep sad eye-socket, inner brow furrow & tear-trough shadow around both eyes
eye_sock_d = np.minimum(
    np.sqrt(((x + 0.080) / 0.056) ** 2 + ((z - 0.498) / 0.036) ** 2),
    np.sqrt(((x - 0.080) / 0.056) ** 2 + ((z - 0.498) / 0.036) ** 2),
)
tear_trough = np.minimum(
    np.sqrt(((x + 0.048) / 0.024) ** 2 + ((z - 0.472) / 0.022) ** 2),
    np.sqrt(((x - 0.048) / 0.024) ** 2 + ((z - 0.472) / 0.022) ** 2),
)
w_sock = np.clip((1.15 - np.minimum(eye_sock_d, tear_trough)) / 0.45, 0.0, 1.0) * 0.48
head_rgb = head_rgb * (1.0 - w_sock[:, None]) + c_socket_dark[None, :] * w_sock[:, None]

# Pale sad-brow highlight arches right above the inner-top of each eye (x = +-0.066, z = 0.530)
brow_d = np.minimum(
    np.sqrt(((x + 0.066) / 0.038) ** 2 + ((z - 0.530) / 0.015) ** 2),
    np.sqrt(((x - 0.066) / 0.038) ** 2 + ((z - 0.530) / 0.015) ** 2),
)
w_brow = np.clip(1.0 - brow_d, 0.0, 1.0) ** 1.4 * 0.52
head_rgb = head_rgb * (1.0 - w_brow[:, None]) + c_fur_light[None, :] * w_brow[:, None]

# Soft cheek stripes beside eyes (z in 0.44..0.51, |x| > 0.095)
cheek_w = np.clip((np.abs(x) - 0.095) / 0.04, 0.0, 1.0) * np.exp(-((z - 0.476) / 0.022) ** 2) * 0.55
head_rgb = head_rgb * (1.0 - cheek_w[:, None]) + c_fur_tabby[None, :] * cheek_w[:, None]

# Extra contact shadow right at the banana peel rim
rim_w = np.clip(m_peel * 2.8, 0.0, 0.78)
head_rgb = head_rgb * (1.0 - rim_w[:, None]) + c_fur_rim[None, :] * rim_w[:, None]

# Shaded off-white whisker pads & softer shaded chin (like reference: bright puffs, shaded lower chin!)
pad_l = np.sqrt(((x + 0.035) / 0.043) ** 2 + ((z - 0.426) / 0.022) ** 2)
pad_r = np.sqrt(((x - 0.035) / 0.043) ** 2 + ((z - 0.426) / 0.022) ** 2)
pads_d = np.minimum(pad_l, pad_r)
w_pads = np.clip((1.08 - pads_d) / 0.38, 0.0, 1.0) * np.clip((-y - 0.175) / 0.028, 0.0, 1.0)
chin_d = np.sqrt((x / 0.040) ** 2 + ((z - 0.399) / 0.014) ** 2)
w_chin = np.clip((1.08 - chin_d) / 0.38, 0.0, 1.0) * np.clip((-y - 0.165) / 0.028, 0.0, 1.0)
head_rgb = head_rgb * (1.0 - 0.85 * w_pads[:, None]) + c_muzzle[None, :] * (0.85 * w_pads[:, None])
head_rgb = head_rgb * (1.0 - 0.55 * w_chin[:, None]) + c_muzzle_shade[None, :] * (0.55 * w_chin[:, None])

# Rosy-taupe mouth & philtrum groove shading inside the muzzle
mouth_area = np.clip(1.0 - np.sqrt((x / 0.045) ** 2 + ((z - 0.413) / 0.024) ** 2), 0.0, 1.0)
w_mouth = np.clip(valley_ao * 1.65, 0.0, 0.88) * mouth_area
head_rgb = head_rgb * (1.0 - w_mouth[:, None]) + c_mouth[None, :] * w_mouth[:, None]

# Sculpted Nose pad (dusty rose-pink tip + dark nostrils + subtle bridge shadow above)
nose_half_w = np.clip(0.006 + 0.018 * ((z - 0.433) / 0.022), 0.005, 0.024)
nose_d = np.sqrt((x / nose_half_w) ** 2 + ((z - 0.444) / 0.0120) ** 2)
w_nose = np.clip((1.08 - nose_d) / 0.25, 0.0, 1.0) * np.clip((-y - 0.215) / 0.012, 0.0, 1.0)
nose_col = c_nose_pink[None, :] * (1.0 - 0.72 * valley_ao[:, None]) + c_nostril[None, :] * (0.72 * valley_ao[:, None])
head_rgb = head_rgb * (1.0 - w_nose[:, None]) + nose_col * w_nose[:, None]

# Deep dark eyeliner right around the sculpted eyelid crease
w_liner = np.clip(m_eye_rim * 2.6, 0.0, 0.92)
head_rgb = head_rgb * (1.0 - w_liner[:, None]) + c_eyeliner[None, :] * w_liner[:, None]

# --- E. DEEP JET-BLACK WET GLOSSY EYES (smaller, subtler tear glint like reference!) ---
c_eye_black = hex_lin("#040406")
c_eye_tear = hex_lin("#484E57")
c_eye_spec = hex_lin("#DCE2EB")

eye_rgb = np.broadcast_to(c_eye_black, (n_v, 3)).copy()
for sx in (-1.0, 1.0):
    ex0 = sx * 0.082
    ez0 = 0.502
    # Subtle dark-slate lower watery meniscus (keeps 85% of the eye deep jet-black!)
    tear_d = np.sqrt(((x - (ex0 - sx * 0.005)) / 0.022) ** 2 + ((z - (ez0 - 0.012)) / 0.0075) ** 2)
    w_tear = np.clip((1.0 - tear_d) / 0.45, 0.0, 1.0) * 0.36
    eye_rgb = eye_rgb * (1.0 - w_tear[:, None]) + c_eye_tear[None, :] * w_tear[:, None]
    # Small crisp wet tear catchlight on upper-inner dome
    sp1 = np.sqrt(((x - (ex0 - sx * 0.011)) / 0.0068) ** 2 + ((z - (ez0 + 0.006)) / 0.0048) ** 2)
    w_sp1 = np.clip((1.0 - sp1) / 0.35, 0.0, 1.0) * 0.86
    sp2 = np.sqrt(((x - (ex0 + sx * 0.012)) / 0.0038) ** 2 + ((z - (ez0 - 0.006)) / 0.0032) ** 2)
    w_sp2 = np.clip((1.0 - sp2) / 0.40, 0.0, 1.0) * 0.52
    w_sp = np.maximum(w_sp1, w_sp2)
    eye_rgb = eye_rgb * (1.0 - w_sp[:, None]) + c_eye_spec[None, :] * w_sp[:, None]

# Combine non-eye regions smoothly, then lock eye vertices strictly to eye_rgb!
w_sum = m_peel + m_stem + m_head_f + m_limbs + 1e-6
body_rgb = (
    peel_rgb * m_peel[:, None]
    + stem_rgb * m_stem[:, None]
    + head_rgb * m_head_f[:, None]
    + limb_rgb * m_limbs[:, None]
) / w_sum[:, None]

final_rgb = np.where(m_eyes_hard[:, None], eye_rgb, body_rgb)
rgba = np.concatenate([np.clip(final_rgb, 0.0, 1.0), np.ones((n_v, 1), dtype=np.float32)], axis=1)

# Scale final geometry to 0.82 m height for Kitten Tower!
co_game = co * 0.82
mesh.vertices.foreach_set("co", co_game.ravel())
mesh.update()

if "Col" in mesh.color_attributes:
    mesh.color_attributes.remove(mesh.color_attributes["Col"])
ca = mesh.color_attributes.new(name="Col", type="BYTE_COLOR", domain="POINT")
ca.data.foreach_set("color", rgba.ravel())

# Two materials: slot 0 = Matte/Satin Body & Fur, slot 1 = Wet Glossy Eyes!
def make_vc_mat(name, rough, coat=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    nt.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat
    return m

mat_body = make_vc_mat("BananaCatBody", rough=0.68, coat=0.0)
mat_eyes = make_vc_mat("BananaCatEyes", rough=0.06, coat=1.0)
mesh.materials.clear()
mesh.materials.append(mat_body)
mesh.materials.append(mat_eyes)

# Assign polygon material_index = 1 if >= 2 vertices of the triangle are eye vertices
poly_mat = np.zeros(len(mesh.polygons), dtype=np.int32)
for pi, p in enumerate(mesh.polygons):
    eye_cnt = sum(1 for vi in p.vertices if m_eyes_hard[vi])
    if eye_cnt >= 2:
        poly_mat[pi] = 1
mesh.polygons.foreach_set("material_index", poly_mat)
mesh.update()

os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)
bpy.ops.export_scene.gltf(
    filepath=OUT_GLB,
    export_format="GLB",
    use_selection=True,
    export_yup=True,
    export_materials="EXPORT",
    export_vertex_color="MATERIAL",
)
print("EXPORTED_PRO_BANANA_CAT=" + OUT_GLB)

# ==============================================================================
# 4. RENDER 3 STUDIO VERIFICATION VIEWS IN BLENDER (FRONT, 3/4, SIDE)
# ==============================================================================
scene = bpy.context.scene
scene.render.engine = "BLENDER_EEVEE"
scene.render.resolution_x = 800
scene.render.resolution_y = 800
scene.view_settings.view_transform = "Standard"

world = bpy.data.worlds.new("StudioWorld")
world.use_nodes = True
bg = world.node_tree.nodes.get("Background")
bg.inputs["Color"].default_value = (0.45, 0.42, 0.38, 1.0)
bg.inputs["Strength"].default_value = 0.85
scene.world = world

key_d = bpy.data.lights.new("Key", type="SUN")
key_d.energy = 2.4
key = bpy.data.objects.new("Key", key_d)
scene.collection.objects.link(key)
key.rotation_euler = (math.radians(58.0), 0.0, math.radians(24.0))

fill_d = bpy.data.lights.new("Fill", type="SUN")
fill_d.energy = 1.0
fill = bpy.data.objects.new("Fill", fill_d)
scene.collection.objects.link(fill)
fill.rotation_euler = (math.radians(95.0), 0.0, math.radians(-40.0))

for vname, az_deg in [("front", 0.0), ("three_quarter", -34.0), ("side", -85.0)]:
    az = math.radians(az_deg)
    dist_c = 1.8
    cam_d = bpy.data.cameras.new(f"Cam_{vname}")
    cam_d.type = "ORTHO"
    cam_d.ortho_scale = 0.96
    cam = bpy.data.objects.new(f"Cam_{vname}", cam_d)
    scene.collection.objects.link(cam)
    cam.location = (math.sin(az) * dist_c, -math.cos(az) * dist_c, 0.41)
    cam.rotation_euler = (math.radians(90.0), 0.0, az)
    scene.camera = cam
    scene.render.filepath = os.path.join(OUT_DIR, f"render_{vname}.png")
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)

bm.free()
print("RENDERS_COMPLETE")
