"""Kitten Tower third pass — clean, easier-to-animate kitten model rebuilt from the approved legacy cat.

Deliverable: assets_src/cat3/kitten_clean.blend + assets/cats/kitten_clean.glb + rendered proof.
What it is:
  * The approved legacy Meshy kitten mesh/UV/material is preserved (exact look + all 14 2D skins).
  * The clean rig keeps the smooth, gap-free legacy skinning for torso/head/arms/legs/tail, and
    adds real weighted child joints that the legacy clips don't need but future animations can use:
    Shin1/Foot1, Shin-1/Foot-1 (knees/ankles) and Tail2/Tail3 (tail chain). Weights are smoothly
    redistributed along height / tail length, so legacy actions (which only rotate Hind/Tail)
    deform exactly as before (children inherit their parent's rotation with identity local pose).
  * New authored `scuba` Action (2.4 s seamless 30 fps loop): proper clean FK/pose animation on
    the extended rig — head bowed toward the raised paw which presses the nose/muzzle (below
    both eyes), free paw raised to head height and waving clearly left<->right, hips/legs splay
    open-close + body bounce/sway + tail wag. No huge shoulder translations / face-sweeping arm,
    so the approved smooth skinning stays clean & un-distorted.
  * Blender source + action library = the expansion path: open .blend, tweak/add an Action on
    KittenRig (all bones keyed), export GLB (export_test settings); KittenBody samples any clip
    by name from the GLB. See assets_src/cat3/README.md.
"""
import bpy, json, math, os, sys
from collections import defaultdict
from mathutils import Vector, Quaternion
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import render_utils as ru
import catpose as cp

ROOT = r"C:\Users\Anwar\Documents\kitties"
LEGACY = os.path.join(ROOT, "_legacy", "pre-redo-20261216-1415", "assets", "kitten.glb")
OUT_SRC = os.path.join(ROOT, "assets_src", "cat3")
OUT_GLB = os.path.join(ROOT, "assets", "cats", "kitten_clean.glb")
OUT_EVI = os.path.join(ROOT, "redo-state", "cat3")
os.makedirs(OUT_SRC, exist_ok=True); os.makedirs(OUT_EVI, exist_ok=True)

NEW_BONES = [
    ("Shin1",  (0.100, 0.045, 0.150), (0.102, 0.070, 0.075), "Hind1",  (0, 1, 0)),
    ("Foot1",  (0.102, 0.070, 0.075), (0.104, 0.150, 0.038), "Shin1",  (0, 0, 1)),
    ("Shin-1", (-0.100, 0.045, 0.150), (-0.102, 0.070, 0.075), "Hind-1", (0, 1, 0)),
    ("Foot-1", (-0.102, 0.070, 0.075), (-0.104, 0.150, 0.038), "Shin-1", (0, 0, 1)),
    ("Tail2",  (0.0, -0.150, 0.218), (0.0, -0.200, 0.232), "Tail",  (0, 0, 1)),
    ("Tail3",  (0.0, -0.200, 0.232), (0.0, -0.250, 0.245), "Tail2", (0, 0, 1)),
]


def sm(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def redistribute_weights(mesh):
    """Move part of the legacy smooth Hind/Tail weights onto the new child joints."""
    me = mesh.data
    vgn = {g.index: g.name for g in mesh.vertex_groups}
    for name in ("Shin1", "Foot1", "Shin-1", "Foot-1", "Tail2", "Tail3"):
        if mesh.vertex_groups.get(name) is None:
            mesh.vertex_groups.new(name=name)
    stats = defaultdict(float)
    for v in me.vertices:
        w = {vgn[g.group]: g.weight for g in v.groups if g.weight > 1e-7}
        z = v.co.z; y = v.co.y
        changed = False
        for hind, shin, foot in (("Hind1", "Shin1", "Foot1"), ("Hind-1", "Shin-1", "Foot-1")):
            wh = w.get(hind, 0.0)
            if wh > 1e-6:
                # below z=.085 all leg weight is shin/foot; smooth band .085..125
                shin_f = 1.0 - sm(0.082, 0.128, z)
                foot_f = 1.0 - sm(0.032, 0.072, z)
                wf = wh * foot_f
                ws = wh * max(0.0, shin_f - foot_f)
                wh2 = wh - wf - ws
                w[hind] = wh2
                if ws > 0: w[shin] = w.get(shin, 0.0) + ws
                if wf > 0: w[foot] = w.get(foot, 0.0) + wf
                stats[shin] += ws; stats[foot] += wf; changed = True
        wt = w.get("Tail", 0.0)
        if wt > 1e-6:
            t2 = 1.0 - sm(-0.160, -0.108, y)   # further back -> Tail2
            t3 = 1.0 - sm(-0.222, -0.168, y)   # tip -> Tail3
            w3 = wt * t3; w2 = wt * max(0.0, t2 - t3); w1 = wt * (1.0 - t2)
            w["Tail"] = w1
            if w2 > 0: w["Tail2"] = w.get("Tail2", 0.0) + w2
            if w3 > 0: w["Tail3"] = w.get("Tail3", 0.0) + w3
            stats["Tail2"] += w2; stats["Tail3"] += w3; changed = True
        if changed:
            # normalize all weights, rewrite groups
            s = sum(w.values())
            if s > 1e-9:
                for k, val in w.items():
                    if val > 1e-6:
                        mesh.vertex_groups[k].add([v.index], val / s, "REPLACE")
    for k, val in stats.items():
        print("WEIGHT_SPLIT", k, round(val, 1))


def stretch(arm, bone, sy):
    pb = arm.pose.bones[bone]
    pb.scale = (1.0, sy, 1.0)
    bpy.context.view_layer.update()


def arm_pose(arm, side, shoulder_offset, dir1, dir2, len1=1.0, len2=1.0):
    upper = "Fore1" if side > 0 else "Fore-1"; lower = "Paw1" if side > 0 else "Paw-1"
    S = cp.rest_head(arm, upper) + Vector(shoulder_offset)
    cp.aim_bone(arm, upper, Vector(dir1), head_pos=S)
    stretch(arm, upper, len1)
    cp.aim_bone(arm, lower, Vector(dir2))
    stretch(arm, lower, len2)


def pose_scuba(arm, p):
    """One Scuba pose at normalized phase p in [0,1). 2.4 s loop, 2 knee/bounce beats, 3 wave sweeps."""
    open_ = 0.5 - 0.5 * math.cos(p * 4.0 * math.pi)
    sway = math.sin(p * 2.0 * math.pi)
    wave = math.sin(p * 6.0 * math.pi)
    beat = p * 4.0 * math.pi
    cp.reset_pose(arm)
    # whole-body bounce & gentle sway; knees splay open/close at the hips
    cp.set_delta(arm, "Root", cp.qmul(cp.rot(cp.Y, 0.06 * sway), cp.rot(cp.Z, 0.045 * sway)),
                 offset=(0.012 * sway, 0.0, -0.024 * open_))
    # optional smooth knee bend: lower legs counter-rotate so paws stay flat-ish as hips splay
    cp.set_delta(arm, "Shin1", cp.rot(cp.Y, 0.16 * open_))
    cp.set_delta(arm, "Foot1", cp.rot(cp.Y, -0.06 * open_))
    cp.set_delta(arm, "Shin-1", cp.rot(cp.Y, -0.16 * open_))
    cp.set_delta(arm, "Foot-1", cp.rot(cp.Y, 0.06 * open_))
    # torso/chest soft counter-lean
    cp.set_delta(arm, "Spine", cp.qmul(cp.rot(cp.Y, -0.07 * sway), cp.rot(cp.X, 0.03 + 0.03 * open_)))
    # head bows toward the raised paw (down/forward) + slight tilt and sway; both eyes stay visible
    cp.set_delta(arm, "Head", cp.qmul(cp.rot(cp.X, -0.33 - 0.055 * open_), cp.rot(cp.Y, 0.14 + 0.04 * sway), cp.rot(cp.Z, 0.07 * sway)))
    # tail: happy wag distributed down the 3-bone chain
    cp.set_delta(arm, "Tail", cp.qmul(cp.rot(cp.Y, 0.30 * math.sin(p * 4.0 * math.pi + 0.5)), cp.rot(cp.X, 0.10 * math.cos(beat))))
    cp.set_delta(arm, "Tail2", cp.rot(cp.Y, 0.22 * math.sin(p * 4.0 * math.pi + 0.5 - 0.45)))
    cp.set_delta(arm, "Tail3", cp.rot(cp.Y, 0.26 * math.sin(p * 4.0 * math.pi + 0.5 - 0.9)))
    # nose/muzzle paw (+X side): paw raised across the front & resting on the bowed nose/mouth
    arm_pose(arm, +1, (-0.062, 0.082, -0.002), (-0.50, 0.44, 0.74), (-0.82, 0.42, 0.39), 1.30, 1.05)
    # free arm (-X side): raised to head height, sweeps clearly out <-> in beside the face
    arm_pose(arm, -1, (0.010, 0.050, 0.0), (-0.56 + 0.14 * wave, 0.40, 0.74), (-0.78 + 0.46 * wave, 0.48, 0.36), 1.10, 1.0)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.fps = 30; sc.render.fps_base = 1.0
    bpy.ops.import_scene.gltf(filepath=LEGACY)
    ico = bpy.data.objects.get("Icosphere")
    if ico:
        me_ico = ico.data; bpy.data.objects.remove(ico, do_unlink=True)
        if me_ico and me_ico.users == 0: bpy.data.meshes.remove(me_ico)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    mesh = next(o for o in bpy.data.objects if o.type == "MESH" and o.name == "KittenBody")
    arm.name = "KittenRig"; arm.data.name = "KittenRig"; mesh.data.name = "KittenBody"
    if arm.animation_data:
        for tr in arm.animation_data.nla_tracks: tr.mute = True
        arm.animation_data.action = None
    print("ACTIONS_IMPORTED", [(a.name, tuple(round(v, 2) for v in a.frame_range)) for a in sorted(bpy.data.actions, key=lambda a: a.name)])
    # add new child joints
    bpy.context.view_layer.objects.active = arm
    for o in bpy.data.objects: o.select_set(o == arm)
    bpy.ops.object.mode_set(mode="EDIT")
    ebs = arm.data.edit_bones
    for name, head, tail, par, roll_hint in NEW_BONES:
        eb = ebs.new(name); eb.head = Vector(head); eb.tail = Vector(tail)
        eb.parent = ebs[par]; eb.use_connect = False; eb.use_deform = True
        eb.align_roll(Vector(roll_hint))
    bpy.ops.object.mode_set(mode="OBJECT")
    # functional extra joints: redistribute weights (legacy actions deform identically)
    redistribute_weights(mesh)
    print("BONES", [(b.name, b.parent.name if b.parent else None) for b in arm.data.bones])

    # ---------------- author the Scuba action ------------------------------------------------
    cp.reset_pose(arm)
    act = bpy.data.actions.new("scuba"); act.use_fake_user = True
    arm.animation_data.action = act
    try:
        slot = act.slots.new(id_type="OBJECT", name="KittenRig")
        arm.animation_data.action_slot = slot
    except Exception as e:
        print("slot note", e)
    frames = list(range(0, 73, 2))
    for f in frames:
        sc.frame_set(f)
        pose_scuba(arm, (f % 72) / 72.0)
        bpy.context.view_layer.update()
        for pb in arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
            pb.keyframe_insert(data_path="rotation_quaternion", frame=f, group=pb.name)
            pb.keyframe_insert(data_path="location", frame=f, group=pb.name)
            pb.keyframe_insert(data_path="scale", frame=f, group=pb.name)
    # linear interpolation for exact loop sampling
    try:
        for layer in act.layers:
            for strip in layer.strips:
                for sl in act.slots:
                    cb = strip.channelbag(sl)
                    if cb:
                        for fc in cb.fcurves:
                            for kp in fc.keyframe_points:
                                kp.interpolation = "LINEAR"
                            fc.update()
    except Exception as e:
        print("linear note", e)
    try:
        act.use_frame_range = True; act.frame_start = 0; act.frame_end = 72
    except Exception: pass
    sc.frame_start = 0; sc.frame_end = 72
    arm.animation_data.action = None
    cp.reset_pose(arm)
    sc.frame_set(0)
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"; pb.location = (0, 0, 0); pb.rotation_quaternion = (1, 0, 0, 0); pb.scale = (1, 1, 1)
    sc.frame_set(0)
    bpy.context.view_layer.update()

    # ---------------- save source + export clean GLB ----------------------------------------
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT_SRC, "kitten_clean.blend"))
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True); mesh.select_set(True)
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
    print("EXPORTED", OUT_GLB, os.path.getsize(OUT_GLB))

    # ---------------- renders for review -----------------------------------------------------
    ru.set_engine("EEVEE", res=(900, 900), samples=24)
    ru.use_skin(mesh, "tigrou")
    ru.make_studio()
    cp.reset_pose(arm)
    for name, az in [("front", 0), ("34", 30), ("side", 82), ("back", 175)]:
        ru.place_camera(az_deg=az, el_deg=8.0, dist=2.35, target=(0, 0.03, 0.36))
        ru.render_still(os.path.join(OUT_EVI, f"rest_{name}.png"))
    arm.animation_data.action = act
    try: arm.animation_data.action_slot = act.slots[0]
    except Exception: pass
    for f in (0, 12, 18, 30, 42, 54, 66):
        sc.frame_set(f)
        ru.place_camera(az_deg=14, el_deg=7.0, dist=2.25, target=(0, 0.03, 0.37))
        ru.render_still(os.path.join(OUT_EVI, f"scuba_f{f:02d}.png"))
    for an, f in [("wave", 12), ("clap", 10), ("sit", 12), ("jump", 10), ("run", 10), ("cheer", 10), ("bow", 12), ("sleepy", 12)]:
        a = bpy.data.actions.get(an)
        if a is None: continue
        arm.animation_data.action = a
        try: arm.animation_data.action_slot = a.slots[0]
        except Exception: pass
        sc.frame_set(f)
        ru.place_camera(az_deg=16, el_deg=8.0, dist=2.3, target=(0, 0.03, 0.36))
        ru.render_still(os.path.join(OUT_EVI, f"clip_{an}.png"))
    print("CLEAN FINAL DONE")


if __name__ == "__main__":
    main()
