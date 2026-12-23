"""Fourth-pass Scuba — final proof renders from the saved clean .blend (assets_src/cat3).

Renders (redo-state/cat3/):
  v4_rest_{front,34,side,back}.png            1000x1000 rig+look at rest
  v4_scuba_f{06,18,30,42,54,66}_{front,34}.png 6 frames x 2 cameras (t=0.2/0.6/1.0/1.4/1.8/2.2s)
  v4_scuba_hero_34.png, v4_scuba_hero_front.png  1024 hero shots (frame 18 outer / frame 6 inner)
  v4_scuba_closeup_{face,outer,inner}.png     face close-ups at contact
  v4_metrics.json                             evaluated mesh stats at frame 18 for GLB re-import check
"""
import bpy, os, sys, json, math
from mathutils import Vector
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import render_utils as ru
import catpose as cp
import scuba4_pose as sp

ROOT = r"C:\Users\Anwar\Documents\kitties"
EVI = os.path.join(ROOT, "redo-state", "cat3")
TMP = os.path.join(EVI, "v4_panels")
os.makedirs(TMP, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=os.path.join(ROOT, "assets_src", "cat3", "kitten_clean.blend"))
sc = bpy.context.scene
sc.render.fps = 30
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
mesh = next(o for o in bpy.data.objects if o.type == "MESH" and o.name == "KittenBody")
for tr in arm.animation_data.nla_tracks:
    tr.mute = True
arm.animation_data.action = None
cp.reset_pose(arm)
sc.frame_set(0)
ru.use_skin(mesh, "tigrou")
ru.make_studio()
act = bpy.data.actions["scuba"]
arm.animation_data.action = act
try:
    arm.animation_data.action_slot = act.slots[0]
except Exception as e:
    print("slot note", e)

# ---- metrics at frame 18 (compare against fresh GLB re-import) -------------------------------
sc.frame_set(18)
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get()
ev = mesh.evaluated_get(dg)
em = ev.to_mesh()
allco = [v.co.copy() for v in em.vertices]
vg = {g.index: g.name for g in mesh.vertex_groups}
dom = []
for v in mesh.data.vertices:
    best = max(v.groups, key=lambda g: g.weight, default=None)
    dom.append(vg[best.group] if best else "")
paw1 = [em.vertices[i].co.copy() for i, n in enumerate(dom) if n == "Paw1"]
pawm1 = [em.vertices[i].co.copy() for i, n in enumerate(dom) if n == "Paw-1"]
ev.to_mesh_clear()
def stats(pts):
    mn = [min(p[i] for p in pts) for i in range(3)]
    mx = [max(p[i] for p in pts) for i in range(3)]
    ctr = [sum(p[i] for p in pts) / len(pts) for i in range(3)]
    return {"ctr": [round(x, 5) for x in ctr], "mn": [round(x, 5) for x in mn], "mx": [round(x, 5) for x in mx], "n": len(pts)}
met = {"frame": 18, "all": stats(allco), "Paw1": stats(paw1), "Paw-1": stats(pawm1)}
# seam check on evaluated geometry: frame 0 vs 72
def geom_hash(f):
    sc.frame_set(f)
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    ev = mesh.evaluated_get(dg); em = ev.to_mesh()
    pts = [em.vertices[i].co.copy() for i in range(0, len(em.vertices), 97)]
    ev.to_mesh_clear()
    return pts
g0, g72 = geom_hash(0), geom_hash(72)
met["seam_geom_max_diff"] = max((a - b).length for a, b in zip(g0, g72))
json.dump(met, open(os.path.join(EVI, "v4_metrics.json"), "w"), indent=1)
print("METRICS", json.dumps(met))

# ---- rest views ------------------------------------------------------------------------------
arm.animation_data.action = None
cp.reset_pose(arm)
sc.frame_set(0)
ru.set_engine("EEVEE", res=(1000, 1000), samples=32)
for name, az in [("front", 0), ("34", 30), ("side", 82), ("back", 175)]:
    ru.place_camera(az_deg=az, el_deg=7.0, dist=2.15, target=(0, 0.04, 0.36))
    ru.render_still(os.path.join(EVI, f"v4_rest_{name}.png"))

# ---- scuba frames ----------------------------------------------------------------------------
arm.animation_data.action = act
try:
    arm.animation_data.action_slot = act.slots[0]
except Exception:
    pass
FRAMES = [6, 18, 30, 42, 54, 66]
ru.set_engine("EEVEE", res=(768, 768), samples=32)
for f in FRAMES:
    sc.frame_set(f)
    ru.place_camera(az_deg=0, el_deg=7.0, dist=2.12, target=(0, 0.04, 0.365))
    ru.render_still(os.path.join(TMP, f"v4_scuba_f{f:02d}_front.png"))
    ru.place_camera(az_deg=24, el_deg=7.0, dist=2.12, target=(0, 0.04, 0.365))
    ru.render_still(os.path.join(TMP, f"v4_scuba_f{f:02d}_34.png"))

# ---- hero shots ------------------------------------------------------------------------------
ru.set_engine("EEVEE", res=(1024, 1024), samples=40)
sc.frame_set(18)
ru.place_camera(az_deg=19, el_deg=5.5, dist=2.05, target=(0, 0.05, 0.37))
ru.render_still(os.path.join(EVI, "v4_scuba_hero_34.png"))
sc.frame_set(6)
ru.place_camera(az_deg=12, el_deg=6.0, dist=2.05, target=(0, 0.05, 0.37))
ru.render_still(os.path.join(EVI, "v4_scuba_hero_front.png"))

# ---- close-ups -------------------------------------------------------------------------------
ru.set_engine("EEVEE", res=(1000, 1000), samples=40)
for tag, f, az in [("face", 6, 5), ("outer", 18, 5), ("inner", 30, 8)]:
    sc.frame_set(f)
    ru.place_camera(az_deg=az, el_deg=3.5, dist=1.22, target=(0.0, 0.085, 0.475))
    ru.render_still(os.path.join(EVI, f"v4_scuba_closeup_{tag}.png"))
print("FINAL RENDERS DONE")
