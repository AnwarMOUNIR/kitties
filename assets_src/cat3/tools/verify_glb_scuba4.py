"""Fresh-Blender re-import verification of the exported assets/cats/kitten_clean.glb.

Checks: 19 actions incl scuba (2.4 s / 73 keys), 16-bone skin, 31052-vert mesh, material + 3
embedded JPEG textures, and that evaluating `scuba` at frame 18 after glTF round-trip reproduces
the .blend pose (compare evaluated mesh stats against redo-state/cat3/v4_metrics.json).
"""
import bpy, os, sys, json
from mathutils import Vector

ROOT = r"C:\Users\Anwar\Documents\kitties"
GLB = os.path.join(ROOT, "assets", "cats", "kitten_clean.glb")
MET = json.load(open(os.path.join(ROOT, "redo-state", "cat3", "v4_metrics.json")))
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.fps = 30
sc.render.fps_base = 1.0
bpy.ops.import_scene.gltf(filepath=GLB)
ico = bpy.data.objects.get("Icosphere")
if ico:
    bpy.data.objects.remove(ico, do_unlink=True)
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
mesh = next(o for o in bpy.data.objects if o.type == "MESH" and o.name == "KittenBody")
print("OBJECTS", [(o.type, o.name, o.parent.name if o.parent else None) for o in bpy.data.objects])
print("ARM", arm.name, "BONES", [b.name for b in arm.data.bones])
me = mesh.data
print("MESH verts", len(me.vertices), "polys", len(me.polygons), "uv", [u.name for u in me.uv_layers], "mats", [m.name for m in me.materials], "vgroups", len(mesh.vertex_groups))
mat = me.materials[0]
print("MATERIAL nodes", [(n.type, getattr(n, 'image', None) and n.image.name) for n in mat.node_tree.nodes if n.type in ("TEX_IMAGE", "BSDF_PRINCIPLED")])
print("IMAGES", [(im.name, tuple(im.size), bool(im.packed_file)) for im in bpy.data.images])
acts = {a.name: a for a in bpy.data.actions}
print("ACTIONS", len(acts), sorted(acts))
for nm in ("scuba", "idle", "wave", "jump"):
    a = acts.get(nm) or next((v for k, v in acts.items() if k.endswith(nm)), None)
    if a:
        print(f"  action {a.name}: range {tuple(round(x, 2) for x in a.frame_range)}")
assert len(acts) == 19, len(acts)
sa = acts.get("scuba") or next(v for k, v in acts.items() if k.endswith(":scuba") or k.endswith("|scuba"))
ad = arm.animation_data
for tr in ad.nla_tracks:
    tr.mute = True
ad.action = sa
try:
    ad.action_slot = sa.slots[0]
except Exception as e:
    print("slot note", e)
# let Blender evaluate the imported action and sample frame 18 (t = 0.6 s)
sc.frame_set(18)
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get()
ev = mesh.evaluated_get(dg)
em = ev.to_mesh()
vg = {g.index: g.name for g in mesh.vertex_groups}
dom = []
for v in me.vertices:
    best = max(v.groups, key=lambda g: g.weight, default=None)
    dom.append(vg[best.group] if best else "")
def stats(pts):
    mn = [min(p[i] for p in pts) for i in range(3)]
    mx = [max(p[i] for p in pts) for i in range(3)]
    ctr = [sum(p[i] for p in pts) / len(pts) for i in range(3)]
    return {"ctr": ctr, "mn": mn, "mx": mx, "n": len(pts)}
allco = [em.vertices[i].co.copy() for i in range(len(me.vertices))]
paw1 = [em.vertices[i].co.copy() for i, n in enumerate(dom) if n == "Paw1"]
pawm1 = [em.vertices[i].co.copy() for i, n in enumerate(dom) if n == "Paw-1"]
ev.to_mesh_clear()
got = {"all": stats(allco), "Paw1": stats(paw1), "Paw-1": stats(pawm1)}
print("REIMPORT frame18 stats:")
for k in got:
    diff_c = max(abs(got[k]["ctr"][i] - MET[k]["ctr"][i]) for i in range(3))
    diff_mx = max(abs(got[k]["mx"][i] - MET[k]["mx"][i]) for i in range(3))
    diff_mn = max(abs(got[k]["mn"][i] - MET[k]["mn"][i]) for i in range(3))
    print(f"  {k}: n={got[k]['n']} (blend {MET[k]['n']}) ctr={[round(x,4) for x in got[k]['ctr']]} max|dctr|={diff_c:.4f} max|dmn|={diff_mn:.4f} max|dmx|={diff_mx:.4f}")
# loop seam after round-trip: frame 0 vs 72 evaluated
def geoms(f):
    sc.frame_set(f)
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    ev = mesh.evaluated_get(dg); em = ev.to_mesh()
    pts = [em.vertices[i].co.copy() for i in range(0, len(em.vertices), 97)]
    ev.to_mesh_clear()
    return pts
g0, g72 = geoms(0), geoms(72)
print("SEAM roundtrip max |f0-f72| =", round(max((a - b).length for a, b in zip(g0, g72)), 6))
print("VERIFY DONE")
