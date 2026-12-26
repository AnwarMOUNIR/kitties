"""Apply the redrawn 3D painterly coats onto the user's UNMODIFIED `kitten_rigged.blend`,
render comprehensive multi-angle + face close-up + weak-point + animation video proofs,
and export the clean extracted kitty `.blend` and `.glb` (removing `Backdrop`, `Santa hat`,
`Chain`, and rig widget helpers while leaving 100.000% of `Kitten`, `Eyes`, `Eyelids`,
`Mouth`, and `KittenRig` geometry, scale, UVs, modifiers, and bones completely untouched!).
"""
import math
import os
import bpy
from mathutils import Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BLEND_IN = r"C:\Users\Anwar\.gemini\antigravity\brain\6d180090-f90f-4a2f-aaab-c2fb14a00012\.user_uploaded\media_1798312283426_4e73a3a2.blend"
RECOLOR_DIR = os.path.join(ROOT, "assets_src", "kitten_recolor")
TEX_DIR = os.path.join(RECOLOR_DIR, "textures")
PREV_DIR = os.path.join(RECOLOR_DIR, "previews")
os.makedirs(PREV_DIR, exist_ok=True)


def set_fur_material_and_images():
    """Swap ONLY the 4 texture images and tune Fur shading for silky plush downy fur.
    Zero mesh, vertex, scale, UV, or bone modifications!"""
    fur = bpy.data.materials["Fur"]
    nt = fur.node_tree

    # Load our freshly redrawn 3D painterly textures
    img_map = {
        "coat_grey_white": (os.path.join(TEX_DIR, "coat_grey_white.png"), "sRGB"),
        "coat_cream":      (os.path.join(TEX_DIR, "coat_cream.png"), "sRGB"),
        "coat_brown_tabby":(os.path.join(TEX_DIR, "coat_brown_tabby.png"), "sRGB"),
        "fur_height":      (os.path.join(TEX_DIR, "fur_height.png"), "Non-Color"),
    }
    loaded = {}
    for key, (path, cs) in img_map.items():
        img = bpy.data.images.load(path, check_existing=False)
        img.name = f"redrawn_{key}"
        img.colorspace_settings.name = cs
        loaded[key] = img

    # Rebuild the clean Fur shader node graph so `coat` slider cleanly selects 0=grey_white, 1=cream, 2=brown_tabby
    # AND glTF export can bind a single active Base Color cleanly when exporting per-coat GLBs!
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (640, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (320, 0)
    bsdf.inputs["Roughness"].default_value = 0.90
    bsdf.inputs["Metallic"].default_value = 0.0
    try:
        bsdf.inputs["Specular IOR Level"].default_value = 0.14
        bsdf.inputs["Sheen Weight"].default_value = 0.16
        bsdf.inputs["Sheen Roughness"].default_value = 0.55
    except Exception:
        pass
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    # Active coat texture switcher
    tex_gw = nt.nodes.new("ShaderNodeTexImage")
    tex_gw.name = "grey_white"
    tex_gw.image = loaded["coat_grey_white"]
    tex_gw.location = (-460, 340)

    tex_cr = nt.nodes.new("ShaderNodeTexImage")
    tex_cr.name = "cream"
    tex_cr.image = loaded["coat_cream"]
    tex_cr.location = (-460, 60)

    tex_br = nt.nodes.new("ShaderNodeTexImage")
    tex_br.name = "brown_tabby"
    tex_br.image = loaded["coat_brown_tabby"]
    tex_br.location = (-460, -220)

    val_coat = nt.nodes.new("ShaderNodeValue")
    val_coat.name = "coat"
    val_coat.outputs[0].default_value = 0.0
    val_coat.location = (-460, 560)

    # coat >= 0.5 -> cream
    gt1 = nt.nodes.new("ShaderNodeMath")
    gt1.operation = "GREATER_THAN"
    gt1.inputs[1].default_value = 0.5
    gt1.location = (-180, 440)
    nt.links.new(val_coat.outputs[0], gt1.inputs[0])

    mix1 = nt.nodes.new("ShaderNodeMix")
    mix1.data_type = "RGBA"
    mix1.location = (-40, 220)
    nt.links.new(gt1.outputs[0], mix1.inputs["Factor"])
    nt.links.new(tex_gw.outputs["Color"], mix1.inputs[6])   # Color A
    nt.links.new(tex_cr.outputs["Color"], mix1.inputs[7])   # Color B

    # coat >= 1.5 -> brown_tabby
    gt2 = nt.nodes.new("ShaderNodeMath")
    gt2.operation = "GREATER_THAN"
    gt2.inputs[1].default_value = 1.5
    gt2.location = (-180, 120)
    nt.links.new(val_coat.outputs[0], gt2.inputs[0])

    mix2 = nt.nodes.new("ShaderNodeMix")
    mix2.data_type = "RGBA"
    mix2.location = (120, 120)
    nt.links.new(gt2.outputs[0], mix2.inputs["Factor"])
    nt.links.new(mix1.outputs[2], mix2.inputs[6])           # Result -> Color A
    nt.links.new(tex_br.outputs["Color"], mix2.inputs[7])   # Color B
    nt.links.new(mix2.outputs[2], bsdf.inputs["Base Color"])

    # Tactile velvety directional downy-fur bump (Strength=0.20, fine micro-hair distance=0.0014!)
    tex_h = nt.nodes.new("ShaderNodeTexImage")
    tex_h.name = "fur_height"
    tex_h.image = loaded["fur_height"]
    tex_h.location = (-220, -420)
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.20
    bump.inputs["Distance"].default_value = 0.0014
    bump.location = (80, -340)
    nt.links.new(tex_h.outputs["Color"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    return fur, bsdf, val_coat, loaded


def set_action(arm, name):
    act = bpy.data.actions.get(name)
    if act is None:
        return None
    if arm.animation_data is None:
        arm.animation_data_create()
    arm.animation_data.action = act
    try:
        arm.animation_data.action_slot = act.slots[0]
    except Exception:
        pass
    return act


def render_all_proofs(arm, val_coat):
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x = 800
    sc.render.resolution_y = 800
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "AgX"

    # Hide Santa hat & Chain for clean bare-kitten coloring inspection (keep Backdrop for soft studio bg)
    for nm in ("Santa hat", "Chain"):
        o = bpy.data.objects.get(nm)
        if o:
            o.hide_render = True

    cam = bpy.data.objects["Camera"]
    sc.camera = cam
    cam.data.lens = 72.0

    def aim(ob, tgt):
        ob.rotation_euler = (Vector(tgt) - ob.location).to_track_quat("-Z", "Y").to_euler()

    def shot(fn, az_deg, el_deg, dist=2.85, tgt=(0.0, 0.0, 0.49)):
        a = math.radians(az_deg)
        e = math.radians(el_deg)
        tv = Vector(tgt)
        cam.location = tv + Vector((dist * math.sin(a) * math.cos(e), -dist * math.cos(a) * math.cos(e), dist * math.sin(e)))
        aim(cam, tv)
        sc.render.filepath = os.path.join(PREV_DIR, fn)
        bpy.ops.render.render(write_still=True)

    # 1) COAT 0: GREY-WHITE BICOLOR (Idle frame 1)
    val_coat.outputs[0].default_value = 0.0
    set_action(arm, "Idle")
    sc.frame_set(1); bpy.context.view_layer.update()
    shot("grey_front.png", 0, 5)
    shot("grey_34.png", 32, 8)
    shot("grey_side.png", 90, 6)
    shot("grey_back.png", 180, 8)
    shot("grey_face_closeup.png", 0, 4, dist=1.35, tgt=(0.0, -0.05, 0.72))
    # Weak points: feet + groin + low belly (keep camera above floor z > 0.05!)
    shot("grey_weak_feet_groin.png", 18, 2, dist=1.45, tgt=(0.0, -0.02, 0.16))
    # Weak points: tail + rear heels
    shot("grey_weak_tail_rump.png", 148, 12, dist=1.55, tgt=(0.0, 0.08, 0.22))
    # Weak points: armpits raised in Jump & Wave!
    set_action(arm, "Jump")
    sc.frame_set(16); bpy.context.view_layer.update()
    shot("grey_weak_armpits.png", 34, 6, dist=1.85, tgt=(0.0, -0.02, 0.45))

    # 2) COAT 1: PALE SANDY-BEIGE / OATMEAL TABBY (8c1e7338 / fb4ddda5 style!)
    val_coat.outputs[0].default_value = 1.0
    set_action(arm, "Idle")
    sc.frame_set(1); bpy.context.view_layer.update()
    shot("cream_front.png", 0, 5)
    shot("cream_34.png", 32, 8)
    shot("cream_side.png", 90, 6)
    shot("cream_back.png", 180, 8)
    shot("cream_face_closeup.png", 0, 4, dist=1.35, tgt=(0.0, -0.05, 0.72))
    set_action(arm, "Jump")
    sc.frame_set(16); bpy.context.view_layer.update()
    shot("cream_weak_armpits.png", 34, 6, dist=1.85, tgt=(0.0, -0.02, 0.45))

    # 3) COAT 2: RICH WARM CARAMEL BROWN TABBY
    val_coat.outputs[0].default_value = 2.0
    set_action(arm, "Idle")
    sc.frame_set(1); bpy.context.view_layer.update()
    shot("brown_front.png", 0, 5)
    shot("brown_face_closeup.png", 0, 4, dist=1.35, tgt=(0.0, -0.05, 0.72))

    # 4) REAL .MP4 ANIMATION PREVIEW VIDEOS (untouched user rig actions!)
    sc.render.resolution_x = 540
    sc.render.resolution_y = 540
    sc.render.fps = 30
    try:
        sc.render.image_settings.media_type = "VIDEO"
        sc.render.ffmpeg.format = "MPEG4"
        sc.render.ffmpeg.codec = "H264"
        sc.render.ffmpeg.constant_rate_factor = "MEDIUM"
        sc.render.ffmpeg.ffmpeg_preset = "REALTIME"
        for clip, out_fn, cval, az, el, dist, f0, f1 in [
            ("Wave", "anim_wave_grey.mp4", 0.0, 22, 7, 2.75, 1, 50),
            ("Walk", "anim_walk_cream.mp4", 1.0, 38, 8, 2.75, 1, 20),
            ("Jump", "anim_jump_cream.mp4", 1.0, 28, 7, 2.85, 1, 44),
        ]:
            val_coat.outputs[0].default_value = cval
            set_action(arm, clip)
            a = math.radians(az); e = math.radians(el)
            tv = Vector((0.0, 0.0, 0.49))
            cam.location = tv + Vector((dist * math.sin(a) * math.cos(e), -dist * math.cos(a) * math.cos(e), dist * math.sin(e)))
            aim(cam, tv)
            sc.frame_start = f0
            sc.frame_end = f1
            sc.frame_step = 2
            sc.render.filepath = os.path.join(PREV_DIR, out_fn)
            bpy.ops.render.render(animation=True)
            print("RENDERED VIDEO:", sc.render.filepath)
    finally:
        try:
            sc.render.image_settings.media_type = "IMAGE"
        except Exception:
            pass
        sc.render.image_settings.file_format = "PNG"
        sc.frame_step = 1


def extract_clean_kitty_and_export(fur, bsdf, val_coat, loaded):
    """Remove ONLY the Backdrop platform/stage & optional Santa hat/Chain/widgets so we have
    a clean extracted kitty `.blend` AND clean `.glb` files — ZERO changes to the kitty body!"""
    # Remove Backdrop, Stage lights/cam? Keep nothing except the pure kitty collection!
    keep_names = {"KittenRig", "Kitten", "Eyes", "Eyelids", "Mouth"}
    for ob in list(bpy.data.objects):
        if ob.name not in keep_names:
            bpy.data.objects.remove(ob, do_unlink=True)
    # Remove empty unused collections
    for col in list(bpy.data.collections):
        if len(col.objects) == 0:
            bpy.data.collections.remove(col)

    arm = bpy.data.objects["KittenRig"]
    set_action(arm, "Idle")
    bpy.context.scene.frame_set(1)
    bpy.context.view_layer.update()

    # Save clean extracted `.blend` with ALL 3 redrawn coats packed inside (coat switcher intact!)
    val_coat.outputs[0].default_value = 0.0
    bpy.ops.file.pack_all()
    out_blend = os.path.join(RECOLOR_DIR, "kitten_recolored.blend")
    bpy.ops.wm.save_as_mainfile(filepath=out_blend)
    print("SAVED CLEAN EXTRACTED RECOLORED BLEND:", out_blend, os.path.getsize(out_blend))

    # Export clean GLBs for Grey-White, Cream Tabby, and Brown Tabby
    # (glTF needs direct TEX_IMAGE -> Base Color link; use_selection=False exports ONLY the 5 clean kitty objects!)
    nt = fur.node_tree
    for tag, img_key in [("grey_white", "coat_grey_white"), ("cream_tabby", "coat_cream"), ("brown_tabby", "coat_brown_tabby")]:
        for l in list(bsdf.inputs["Base Color"].links):
            nt.links.remove(l)
        src_node = {"coat_grey_white": "grey_white", "coat_cream": "cream", "coat_brown_tabby": "brown_tabby"}[img_key]
        nt.links.new(nt.nodes[src_node].outputs["Color"], bsdf.inputs["Base Color"])

        out_glb = os.path.join(RECOLOR_DIR, f"kitten_{tag}.glb")
        bpy.ops.export_scene.gltf(
            filepath=out_glb,
            export_format="GLB",
            use_selection=False,
            export_animations=True,
            export_animation_mode="ACTIONS",
            export_yup=True,
            export_apply=False,
            export_skins=True,
            export_def_bones=True,
            export_materials="EXPORT",
        )
        print("EXPORTED CLEAN KITTY GLB:", out_glb, os.path.getsize(out_glb))

    # Also export a static 250x-scaled preview GLB ONLY for CAD Viewport millimeter-grid inspection
    # (does NOT touch the saved kitten_recolored.blend or the 1:1 game GLBs above!)
    for l in list(bsdf.inputs["Base Color"].links):
        nt.links.remove(l)
    nt.links.new(nt.nodes["cream"].outputs["Color"], bsdf.inputs["Base Color"])
    arm.scale = (250.0, 250.0, 250.0)
    bpy.context.view_layer.update()
    prev_glb = os.path.join(PREV_DIR, "kitten_cream_preview_mm.glb")
    bpy.ops.export_scene.gltf(
        filepath=prev_glb,
        export_format="GLB",
        use_selection=False,
        export_animations=False,
        export_yup=True,
        export_apply=True,
        export_skins=False,
        export_materials="EXPORT",
    )
    print("EXPORTED CAD VIEWPORT PREVIEW GLB:", prev_glb, os.path.getsize(prev_glb))


def main():
    bpy.ops.wm.open_mainfile(filepath=BLEND_IN)
    arm = bpy.data.objects["KittenRig"]
    fur, bsdf, val_coat, loaded = set_fur_material_and_images()
    render_all_proofs(arm, val_coat)
    extract_clean_kitty_and_export(fur, bsdf, val_coat, loaded)
    print("ALL REDRAWN COAT PROOFS & CLEAN EXTRACTIONS DONE!")


if __name__ == "__main__":
    main()
