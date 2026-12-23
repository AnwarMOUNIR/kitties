"""Fourth-pass Scuba bake: replace ONLY the `scuba` action in the shipped clean rig source with
the new scuba4_pose choreography, save the .blend, export the GLB (19 actions), back up the old
GLB/blend first and verify the exported GLB JSON.

Run: blender -b --factory-startup --python tools/cat3/bake_scuba4.py
"""
import bpy, os, sys, shutil, hashlib, json, time
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import catpose as cp
import scuba4_pose as sp

ROOT = r"C:\Users\Anwar\Documents\kitties"
SRC_BLEND = os.path.join(ROOT, "assets_src", "cat3", "kitten_clean.blend")
OUT_GLB = os.path.join(ROOT, "assets", "cats", "kitten_clean.glb")
BACKUP = os.path.join(ROOT, "redo-state", "cat3", "backup_pre_scuba4")
EVI = os.path.join(ROOT, "redo-state", "cat3")
FPS = 30
N_FRAMES = 72            # 2.4 s @30fps; frame 72 == frame 0 (seamless loop)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def backup():
    os.makedirs(BACKUP, exist_ok=True)
    for src, name in ((OUT_GLB, "kitten_clean_prev.glb"), (SRC_BLEND, "kitten_clean_prev.blend")):
        if os.path.exists(src) and not os.path.exists(os.path.join(BACKUP, name)):
            shutil.copy2(src, os.path.join(BACKUP, name))
            print("BACKUP", name, sha256(os.path.join(BACKUP, name)), os.path.getsize(os.path.join(BACKUP, name)))


def main():
    backup()
    bpy.ops.wm.open_mainfile(filepath=SRC_BLEND)
    sc = bpy.context.scene
    sc.render.fps = FPS
    sc.render.fps_base = 1.0
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    mesh = next(o for o in bpy.data.objects if o.type == "MESH" and o.name == "KittenBody")
    print("OPENED", bpy.data.filepath, "objects", [o.name for o in bpy.data.objects])
    print("BONES", [b.name for b in arm.data.bones])
    print("ACTIONS BEFORE", sorted(a.name for a in bpy.data.actions))

    ad = arm.animation_data
    ad.action = None
    for tr in ad.nla_tracks:
        tr.mute = True
        if tr.name == "scuba":
            ad.nla_tracks.remove(tr)
    old = bpy.data.actions.get("scuba")
    if old is not None:
        bpy.data.actions.remove(old)
    cp.reset_pose(arm)
    sc.frame_set(0)
    bpy.context.view_layer.update()

    # ---------------- bake the new scuba action (all deform bones keyed every frame) ----------
    act = bpy.data.actions.new("scuba")
    act.use_fake_user = True
    ad.action = act
    try:
        slot = act.slots.new(id_type="OBJECT", name="KittenRig")
        ad.action_slot = slot
    except Exception as e:
        print("slot note", e)
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
    for f in range(0, N_FRAMES + 1):
        sc.frame_set(f)
        sp.pose_scuba(arm, f / float(N_FRAMES))
        bpy.context.view_layer.update()
        for pb in arm.pose.bones:
            pb.keyframe_insert(data_path="rotation_quaternion", frame=f, group=pb.name)
            pb.keyframe_insert(data_path="location", frame=f, group=pb.name)
            pb.keyframe_insert(data_path="scale", frame=f, group=pb.name)
    # linear keys (the exporter samples every frame anyway; keeps the curve exactly periodic)
    nfc = 0
    for layer in act.layers:
        for strip in layer.strips:
            for sl in act.slots:
                cb = strip.channelbag(sl)
                if cb:
                    for fc in cb.fcurves:
                        for kp in fc.keyframe_points:
                            kp.interpolation = "LINEAR"
                        fc.update()
                        nfc += 1
    try:
        act.use_frame_range = True
        act.frame_start = 0
        act.frame_end = float(N_FRAMES)
    except Exception as e:
        print("frame range note", e)
    print("SCUBA ACTION", act.name, "fcurves", nfc, "range", tuple(round(v, 2) for v in act.frame_range), "slots", [(s.identifier, s.target_id_type) for s in act.slots])

    # seam check: frame 0 vs frame 72 pose must be identical
    def sample(f):
        sc.frame_set(f)
        bpy.context.view_layer.update()
        out = {}
        for pb in arm.pose.bones:
            out[pb.name] = (tuple(pb.location), tuple(pb.rotation_quaternion), tuple(pb.scale))
        return out
    s0, s72 = sample(0), sample(72)
    seam = max(abs(a - b) for bn in s0 for k in range(3) for a, b in zip(s0[bn][k], s72[bn][k]))
    print("SEAM max |frame0-frame72| =", seam)

    # save source blend with rest pose / no active action
    ad.action = None
    cp.reset_pose(arm)
    sc.frame_start = 0
    sc.frame_end = N_FRAMES
    sc.frame_set(0)
    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=SRC_BLEND)
    print("SAVED BLEND", SRC_BLEND, os.path.getsize(SRC_BLEND))

    # export GLB: same settings as the shipped clean export
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    mesh.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(
        filepath=OUT_GLB, export_format="GLB", use_selection=True,
        export_animations=True, export_animation_mode="ACTIONS",
        export_force_sampling=True, export_optimize_animation_size=False,
        export_yup=True, export_apply=False, export_skins=True,
        export_def_bones=False, export_rest_position_armature=True,
        export_anim_slide_to_zero=True, export_image_format="AUTO",
        export_materials="EXPORT", export_extras=False,
    )
    print("EXPORTED GLB", OUT_GLB, os.path.getsize(OUT_GLB), "sha256", sha256(OUT_GLB))

    # ---------------- verify GLB JSON ---------------------------------------------------------
    from inspect_glb import read_glb
    j, b = read_glb(OUT_GLB)
    names = [a.get("name") for a in j.get("animations", [])]
    print("GLB animations", len(names), sorted(names))
    for a in j.get("animations", []):
        if a.get("name") in ("scuba", "idle", "wave"):
            ins = sorted(set(s["input"] for s in a["samplers"]))
            mn = min(j["accessors"][k]["min"][0] for k in ins)
            mx = max(j["accessors"][k]["max"][0] for k in ins)
            nk = max(j["accessors"][k]["count"] for k in ins)
            print(f"  {a['name']}: t=[{mn:.4f},{mx:.4f}] keys={nk} channels={len(a['channels'])}")
    skin = j["skins"][0]
    print("skin joints", [j["nodes"][k]["name"] for k in skin["joints"]])
    print("images", [(im.get("name"), im.get("mimeType")) for im in j.get("images", [])])
    prim = j["meshes"][0]["primitives"][0]
    print("mesh0 attrs", sorted(prim["attributes"].keys()), "material", prim.get("material"))
    rep = {"glb": OUT_GLB, "sha256": sha256(OUT_GLB), "size": os.path.getsize(OUT_GLB),
           "animations": names, "seam": seam, "fcurves": nfc,
           "backup": os.path.join(BACKUP, "kitten_clean_prev.glb")}
    json.dump(rep, open(os.path.join(EVI, "scuba4_build_report.json"), "w"), indent=1)
    print("BAKE DONE")


if __name__ == "__main__":
    main()
