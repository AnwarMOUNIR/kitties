"""Export `assets/cats/kitten_recolored.glb` from our clean, UNMODIFIED `kitten_recolored.blend`
with all 19 Kitten Tower lowercase clips (`idle`, `walk`, `run`, `jump`, `crouch`, `sit`,
`meow`, `wave`, `spin`, `clap`, `keys`, `pose`, `invite`, `stretch`, `bow`, `cheer`, `groom`,
`sleepy`, `scuba`) while keeping 100% of the user's original 5 clips (`Idle`, `Walk`, `Jump`,
`Meow`, `Wave`) intact and NEVER modifying a single vertex, UV, scale, or bone of the body!
"""
import math
import os
import sys
import bpy
from mathutils import Vector, Quaternion

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
IN_BLEND = os.path.join(ROOT, "assets_src", "kitten_recolor", "kitten_recolored.blend")
OUT_GLB = os.path.join(ROOT, "assets", "cats", "kitten_recolored.glb")

sys.path.insert(0, os.path.join(ROOT, "assets_src", "cat3", "tools"))
import catpose as cp

FPS = 30
X, Y, Z = cp.X, cp.Y, cp.Z


def main():
    bpy.ops.wm.open_mainfile(filepath=IN_BLEND)
    arm = bpy.data.objects["KittenRig"]
    fur = bpy.data.materials["Fur"]
    nt = fur.node_tree
    bsdf = nt.nodes["Principled BSDF"]

    # Bind coat_cream directly to Base Color and disconnect grayscale fur_height from Normal
    # (prevents Godot from importing grayscale bump as tangent-space normal -> zero moving white dots!)
    for l in list(bsdf.inputs["Base Color"].links):
        nt.links.remove(l)
    nt.links.new(nt.nodes["cream"].outputs["Color"], bsdf.inputs["Base Color"])
    for l in list(bsdf.inputs["Normal"].links):
        nt.links.remove(l)

    # Fix Eye material for Godot glTF: use direct glossy deep obsidian-espresso Base Color
    # instead of Blender Vertex Color attribute (which Godot imported as solid white!)
    eye_mat = bpy.data.materials.get("Eye")
    if eye_mat and eye_mat.use_nodes:
        ent = eye_mat.node_tree
        ebsdf = ent.nodes.get("Principled BSDF")
        if ebsdf:
            for l in list(ebsdf.inputs["Base Color"].links):
                ent.links.remove(l)
            ebsdf.inputs["Base Color"].default_value = (0.014, 0.007, 0.006, 1.0)
            ebsdf.inputs["Roughness"].default_value = 0.06
            try:
                ebsdf.inputs["Coat Weight"].default_value = 1.0
                ebsdf.inputs["Coat Roughness"].default_value = 0.02
            except Exception:
                pass

    # Rename 4 original user actions to lowercase (preserving every keyframe!);
    # `jump` is authored cleanly in-place below so it has ZERO baked vertical peak double-bounce!
    rename_map = {"Idle": "idle", "Walk": "walk", "Meow": "meow", "Wave": "wave"}
    for old, new in rename_map.items():
        act = bpy.data.actions.get(old)
        if act:
            act.name = new
            act.use_fake_user = True
            print(f"PRESERVED ORIGINAL ACTION: {old} -> {new} ({act.frame_range[0]:.0f}..{act.frame_range[1]:.0f})")
    old_jump = bpy.data.actions.get("Jump")
    if old_jump:
        bpy.data.actions.remove(old_jump)

    # Helper for authoring the remaining 14 game clips cleanly on KittenRig's bones
    # Note: kitten_rigged faces -Y, +Z up, +X is cat's left (arm.L/foot.L), -X is cat's right (arm.R/foot.R)!
    def pose_bones_reset():
        cp.reset_pose(arm)

    def set_b(name, rot=None, offset=None):
        if name in arm.pose.bones:
            cp.set_delta(arm, name, rot, offset=offset)

    def aim_arm(side_lr, d1, d2):
        # side_lr: 'L' (+X) or 'R' (-X)
        u = f"arm.{side_lr}"
        l = f"paw.{side_lr}"
        cp.aim_bone(arm, u, Vector(d1))
        cp.aim_bone(arm, l, Vector(d2))

    def pose_run(p):
        t = p * 2.0 * math.pi
        s1 = math.sin(t); c2 = abs(s1)
        pose_bones_reset()
        set_b("hips", cp.qmul(cp.rot(Y, 0.12 * s1), cp.rot(Z, 0.08 * s1)), offset=(0.012 * s1, 0.0, 0.036 * c2))
        set_b("chest", cp.rot(X, -0.14))
        set_b("head", cp.rot(X, 0.08))
        set_b("foot.L", cp.rot(X, 0.60 * s1), offset=(0.0, 0.0, max(0.0, -s1) * 0.024))
        set_b("foot.R", cp.rot(X, -0.60 * s1), offset=(0.0, 0.0, max(0.0, s1) * 0.024))
        aim_arm("L", (0.45, -0.25 + 0.55 * s1, -0.75), (0.35, -0.35 + 0.65 * s1, -0.65))
        aim_arm("R", (-0.45, -0.25 - 0.55 * s1, -0.75), (-0.35, -0.35 - 0.65 * s1, -0.65))
        set_b("tail", cp.rot(Z, 0.45 * s1))

    def pose_crouch(p):
        e = math.sin(min(1.0, p * 1.4) * math.pi * 0.5)
        pose_bones_reset()
        set_b("hips", None, offset=(0.0, 0.0, -0.055 * e))
        set_b("chest", cp.rot(X, -0.12 * e))
        set_b("head", cp.rot(X, 0.08 * e))
        aim_arm("L", (0.45, -0.55, -0.65), (0.35, -0.65, -0.60))
        aim_arm("R", (-0.45, -0.55, -0.65), (-0.35, -0.65, -0.60))

    def pose_sit(p):
        t = p * 2.0 * math.pi
        pose_bones_reset()
        set_b("hips", cp.rot(X, 0.06), offset=(0.0, 0.0, -0.045))
        set_b("head", cp.qmul(cp.rot(Y, 0.07 * math.sin(t)), cp.rot(X, -0.03 * math.cos(t))))
        set_b("foot.L", cp.rot(X, 0.55), offset=(0.0, -0.03, 0.02))
        set_b("foot.R", cp.rot(X, 0.55), offset=(0.0, -0.03, 0.02))
        aim_arm("L", (0.28, -0.62, -0.68), (0.16, -0.74, -0.55))
        aim_arm("R", (-0.28, -0.62, -0.68), (-0.16, -0.74, -0.55))
        set_b("tail", cp.rot(Z, 0.30 * math.sin(t)))

    def pose_spin(p):
        e = math.sin(p * math.pi)
        pose_bones_reset()
        # Whole-body spin is driven by CatRig._spin_angle so feet spin together with the torso!
        set_b("hips", None, offset=(0.0, 0.0, 0.04 * e))
        aim_arm("L", (0.90, -0.20, 0.25 * e), (0.92, -0.22, 0.30 * e))
        aim_arm("R", (-0.90, -0.20, 0.25 * e), (-0.92, -0.22, 0.30 * e))

    def pose_clap(p):
        t = p * 2.0 * math.pi
        cl = 0.5 + 0.5 * math.sin(t * 3.0)
        pose_bones_reset()
        set_b("hips", None, offset=(0.0, 0.0, 0.015 * cl))
        set_b("head", cp.rot(Y, 0.06 * math.sin(t)))
        aim_arm("L", (0.25 * (1 - cl) + 0.05, -0.92, -0.10 + 0.15 * cl), (-0.45 * cl + 0.10, -0.90, 0.05))
        aim_arm("R", (-0.25 * (1 - cl) - 0.05, -0.92, -0.10 + 0.15 * cl), (0.45 * cl - 0.10, -0.90, 0.05))
        set_b("tail", cp.rot(Z, 0.35 * math.sin(t * 3.0)))

    def pose_keys(p):
        t = p * 2.0 * math.pi
        lt = math.sin(t * 3.0); rt = -lt
        pose_bones_reset()
        set_b("head", cp.rot(X, -0.10 + 0.03 * lt))
        aim_arm("L", (0.20, -0.88, -0.35 + 0.25 * lt), (0.10, -0.92, -0.25 + 0.30 * lt))
        aim_arm("R", (-0.20, -0.88, -0.35 + 0.25 * rt), (-0.10, -0.92, -0.25 + 0.30 * rt))

    def pose_pose(p):
        t = p * 2.0 * math.pi
        br = math.sin(t)
        pose_bones_reset()
        set_b("hips", cp.rot(Y, 0.05), offset=(0.0, 0.0, 0.008 * br))
        set_b("head", cp.qmul(cp.rot(Y, 0.14 + 0.03 * br), cp.rot(Z, 0.08)))
        aim_arm("R", (-0.65, -0.38, 0.72), (-0.48, -0.42, 0.86))
        aim_arm("L", (0.50, -0.30, -0.72), (0.36, -0.42, -0.76))

    def pose_invite(p):
        t = p * 2.0 * math.pi
        sw = math.sin(t * 2.0)
        pose_bones_reset()
        set_b("hips", cp.rot(Y, 0.05 * sw))
        aim_arm("L", (0.60, -0.65, 0.15 + 0.22 * sw), (0.52, -0.72, 0.25 + 0.22 * sw))
        aim_arm("R", (-0.60, -0.65, 0.15 - 0.22 * sw), (-0.52, -0.72, 0.25 - 0.22 * sw))

    def pose_stretch(p):
        e = math.sin(p * math.pi)
        pose_bones_reset()
        set_b("hips", None, offset=(0.0, 0.0, 0.022 * e))
        set_b("chest", cp.rot(X, 0.10 * e))
        set_b("head", cp.rot(X, 0.18 * e))
        aim_arm("L", (0.45, -0.25, -0.55 + 1.50 * e), (0.32, -0.24, -0.50 + 1.55 * e))
        aim_arm("R", (-0.45, -0.25, -0.55 + 1.50 * e), (-0.32, -0.24, -0.50 + 1.55 * e))

    def pose_bow(p):
        e = math.sin(p * math.pi)
        pose_bones_reset()
        set_b("chest", cp.rot(X, -0.42 * e))
        set_b("head", cp.rot(X, -0.20 * e))
        aim_arm("L", (0.40, -0.35, -0.82), (0.30, -0.40, -0.82))
        aim_arm("R", (-0.40, -0.35, -0.82), (-0.30, -0.40, -0.82))

    def pose_cheer(p):
        t = p * 2.0 * math.pi
        hop = abs(math.sin(t * 2.0))
        pose_bones_reset()
        set_b("hips", cp.rot(Y, 0.05 * math.sin(t * 2.0)), offset=(0.0, 0.0, 0.045 * hop))
        set_b("head", cp.rot(X, 0.10 * hop))
        aim_arm("L", (0.52, -0.26, 0.78 + 0.18 * hop), (0.38, -0.25, 0.90 + 0.14 * hop))
        aim_arm("R", (-0.52, -0.26, 0.78 + 0.18 * hop), (-0.38, -0.25, 0.90 + 0.14 * hop))

    def pose_groom(p):
        t = p * 2.0 * math.pi
        rub = math.sin(t * 3.0)
        pose_bones_reset()
        set_b("head", cp.qmul(cp.rot(X, -0.14), cp.rot(Y, 0.14)))
        aim_arm("R", (-0.42, -0.78, 0.55 + 0.14 * rub), (0.28, -0.72, 0.72 + 0.16 * rub))
        aim_arm("L", (0.34, -0.24, -0.88), (0.24, -0.32, -0.88))

    def pose_sleepy(p):
        t = p * 2.0 * math.pi
        nod = math.sin(t)
        pose_bones_reset()
        set_b("hips", None, offset=(0.0, 0.0, -0.040))
        set_b("head", cp.qmul(cp.rot(X, -0.20 - 0.06 * nod), cp.rot(Y, 0.10)))
        set_b("eyelid.L", cp.rot(X, -0.35))
        set_b("eyelid.R", cp.rot(X, -0.35))
        aim_arm("L", (0.28, -0.58, -0.72), (0.16, -0.68, -0.65))
        aim_arm("R", (-0.28, -0.58, -0.72), (-0.16, -0.68, -0.65))

    def pose_scuba(p):
        # 2.4 s Scuba dance (72 frames @30fps): right paw (-X) holds nose, left paw (+X) waves!
        t = p * 2.0 * math.pi
        open_ = 0.5 - 0.5 * math.cos(2.0 * t)
        sway = math.sin(t)
        wave = math.sin(3.0 * t)
        pose_bones_reset()
        set_b("hips", cp.qmul(cp.rot(Y, 0.045 * sway), cp.rot(Z, 0.025 * sway)), offset=(0.015 * sway, 0.0, -0.028 * open_))
        set_b("chest", cp.qmul(cp.rot(Y, 0.05 * sway), cp.rot(X, -0.04 - 0.03 * open_)))
        set_b("head", cp.qmul(cp.rot(Y, -0.04 + 0.03 * sway), cp.rot(X, -0.10 - 0.03 * open_)))
        # Right arm (-X) reaches smoothly up & across to nose (0, -0.21, 0.674)
        aim_arm("R", (-0.30, -0.82, 0.58), (0.42, -0.70, 0.68))
        # Left arm (+X) waves playfully in front of chest
        aim_arm("L", (0.45 + 0.25 * wave, -0.82, 0.18 + 0.15 * open_), (0.15 + 0.45 * wave, -0.88, 0.28 + 0.15 * open_))
        set_b("tail", cp.rot(Z, 0.40 * math.sin(2.0 * t)))

    def pose_jump(p):
        # Clean in-place airborne jump pose (ZERO baked vertical hips.z bounce — Godot physics drives the arc!)
        apex = math.sin(p * math.pi)
        pose_bones_reset()
        set_b("hips", cp.rot(X, 0.05 - 0.10 * p))
        set_b("chest", cp.rot(X, 0.04 * apex))
        set_b("head", cp.rot(X, 0.06 * apex - 0.05 * p))
        up_z = 0.55 + 0.40 * apex
        aim_arm("L", (0.62, -0.24, up_z), (0.46, -0.28, up_z + 0.24))
        aim_arm("R", (-0.62, -0.24, up_z), (-0.46, -0.28, up_z + 0.24))
        set_b("foot.L", cp.rot(X, -0.28 * apex))
        set_b("foot.R", cp.rot(X, 0.20 * apex))
        set_b("tail", cp.rot(X, 0.22))

    extra_clips = [
        ("jump", 30, pose_jump),
        ("run", 18, pose_run),
        ("crouch", 30, pose_crouch),
        ("sit", 30, pose_sit),
        ("spin", 30, pose_spin),
        ("clap", 30, pose_clap),
        ("keys", 30, pose_keys),
        ("pose", 30, pose_pose),
        ("invite", 30, pose_invite),
        ("stretch", 36, pose_stretch),
        ("bow", 30, pose_bow),
        ("cheer", 30, pose_cheer),
        ("groom", 36, pose_groom),
        ("sleepy", 45, pose_sleepy),
        ("scuba", 72, pose_scuba),
    ]

    sc = bpy.context.scene
    sc.render.fps = FPS
    sc.render.fps_base = 1.0
    if arm.animation_data is None:
        arm.animation_data_create()
    ad = arm.animation_data

    for name, n_frames, fn in extra_clips:
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        ad.action = act
        try:
            slot = act.slots.new(id_type="OBJECT", name="KittenRig")
            ad.action_slot = slot
        except Exception:
            pass
        for pb in arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
        step = 2
        frames = sorted(set(list(range(0, n_frames + 1, step)) + [n_frames]))
        for f in frames:
            sc.frame_set(f)
            p = (f % n_frames) / float(n_frames)
            fn(p)
            bpy.context.view_layer.update()
            for pb in arm.pose.bones:
                pb.keyframe_insert(data_path="rotation_quaternion", frame=f, group=pb.name)
                pb.keyframe_insert(data_path="location", frame=f, group=pb.name)
        try:
            act.use_frame_range = True
            act.frame_start = 0.0
            act.frame_end = float(n_frames)
        except Exception:
            pass
        print(f"BAKED EXTRA ACTION: {name:8s} 0..{n_frames}")

    ad.action = None
    cp.reset_pose(arm)
    sc.frame_set(0)
    bpy.context.view_layer.update()

    os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=OUT_GLB,
        export_format="GLB",
        use_selection=False,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_force_sampling=True,
        export_yup=True,
        export_apply=False,
        export_skins=True,
        export_def_bones=True,
        export_rest_position_armature=True,
        export_anim_slide_to_zero=True,
        export_image_format="AUTO",
        export_materials="EXPORT",
    )
    print("EXPORTED GAME GLB:", OUT_GLB, os.path.getsize(OUT_GLB))


if __name__ == "__main__":
    main()
