"""Fourth-pass Scuba lab: diagnostics + renders of the scuba4_pose candidate.

usage: blender -b --factory-startup --python tools/cat3/scuba4_lab.py -- <tag> [phases...]
phases are loop phases p in [0,1). Default: strip phases 0.2,0.6,1.0,1.4,1.8,2.2 s.
"""
import bpy, sys, os, math, json
from mathutils import Vector
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import render_utils as ru
import catpose as cp
import scuba4_pose as sp

ROOT = r"C:\Users\Anwar\Documents\kitties"
OUT = os.path.join(ROOT, "redo-state", "cat3", "lab4")
os.makedirs(OUT, exist_ok=True)
EXTRA = []
if "--" in sys.argv:
    EXTRA = sys.argv[sys.argv.index("--") + 1:]
TAG = EXTRA[0] if EXTRA else "v5"
PHASES = [float(x) for x in EXTRA[1:]] if len(EXTRA) > 1 else [0.2 / 2.4, 0.6 / 2.4, 1.0 / 2.4, 1.4 / 2.4, 1.8 / 2.4, 2.2 / 2.4]

bpy.ops.wm.open_mainfile(filepath=os.path.join(ROOT, "assets_src", "cat3", "kitten_clean.blend"))
sc = bpy.context.scene
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
mesh = next(o for o in bpy.data.objects if o.type == "MESH" and o.name == "KittenBody")
if arm.animation_data:
    arm.animation_data.action = None
    for tr in arm.animation_data.nla_tracks:
        tr.mute = True
RES = 820
ru.set_engine("EEVEE", res=(RES, RES), samples=24)
ru.use_skin(mesh, "tigrou")
ru.make_studio()
vg = {g.index: g.name for g in mesh.vertex_groups}
DOM = []
for v in mesh.data.vertices:
    best = max(v.groups, key=lambda g: g.weight, default=None)
    DOM.append(vg[best.group] if best else "")
PAW_BONES = ("Paw1", "Paw-1", "Fore1", "Fore-1")


def eval_clouds():
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    ev = mesh.evaluated_get(dg)
    em = ev.to_mesh()
    acc = {}
    for i, n in enumerate(DOM):
        if n in PAW_BONES:
            acc.setdefault(n, []).append(em.vertices[i].co.copy())
    ev.to_mesh_clear()
    return acc


def report(tag, p, info):
    acc = eval_clouds()
    eyes = {"L": cp.pose_head_point(arm, "Head", sp.EYE_L), "R": cp.pose_head_point(arm, "Head", sp.EYE_R)}
    out = {}
    for n in ("Paw1", "Fore1", "Paw-1", "Fore-1"):
        pts = acc.get(n, [])
        if not pts:
            continue
        mn = Vector((min(q.x for q in pts), min(q.y for q in pts), min(q.z for q in pts)))
        mx = Vector((max(q.x for q in pts), max(q.y for q in pts), max(q.z for q in pts)))
        ctr = sum(pts, Vector()) / len(pts)
        out[n] = dict(ctr=[round(v, 3) for v in ctr], mn=[round(v, 3) for v in mn], mx=[round(v, 3) for v in mx])
        # occlusion risk: paw vertices in front of an eye and inside its disc window (x,z)
        for ek, e in eyes.items():
            cnt = sum(1 for q in pts if q.y > e.y + 0.004 and abs(q.x - e.x) < sp.EYE_RX and abs(q.z - e.z) < sp.EYE_RZ)
            out[n]["eye" + ek] = cnt
    out["nose"] = [round(v, 3) for v in info["nose"]]
    out["eyes"] = {k: [round(v, 3) for v in e] for k, e in eyes.items()}
    print("DIAG", tag, f"t={p*2.4:.2f}s p={p:.3f} wave={info['wave']:+.2f} open={info['open']:.2f}", json.dumps(out))


def render(tag, p, cams):
    info = sp.pose_scuba(arm, p)
    bpy.context.view_layer.update()
    report(tag, p, info)
    for cname, az, el, dist, tgt in cams:
        ru.place_camera(az_deg=az, el_deg=el, dist=dist, target=tgt)
        ru.render_still(os.path.join(OUT, f"{TAG}_{tag}_{cname}.png"))


if __name__ == "__main__":
    cams = [("front", 0, 8.0, 2.30, (0, 0.04, 0.36)),
            ("34", 22, 7.5, 2.30, (0, 0.04, 0.36)),
            ("face", 6, 5.0, 1.32, (0.0, 0.08, 0.50))]
    for i, p in enumerate(PHASES):
        render(f"f{i}", p, cams)
    print("LAB4 DONE")
