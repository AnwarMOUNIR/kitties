"""Shared studio/render helpers for the Kitten Tower third-pass cat rig evidence.
Headless-only: no windows. Used by render_*.py scripts under tools/cat3/.
"""
import bpy, math, os
from mathutils import Vector, Matrix, Euler

ROOT = r"C:\Users\Anwar\Documents\kitties"
OUT_DIR = os.path.join(ROOT, "redo-state", "cat3")
SKIN_DIR = os.path.join(ROOT, "assets", "skins")

FLOOR_RGB = (0.255, 0.205, 0.195)
WORLD_RGB = (0.022, 0.021, 0.034)


def set_engine(engine="EEVEE", res=(1024, 1024), samples=32):
    sc = bpy.context.scene
    eng = engine.upper()
    sc.render.engine = "BLENDER_EEVEE" if eng == "EEVEE" else "CYCLES"
    if sc.render.engine == "CYCLES":
        sc.cycles.device = "CPU"
        sc.cycles.samples = samples
        sc.cycles.use_denoising = True
        sc.cycles.max_bounces = 4
    else:
        try:
            sc.eevee.taa_render_samples = samples
        except Exception:
            pass
        for attr, val in [("use_shadows", True), ("use_raytracing", True), ("use_gtao", True)]:
            if hasattr(sc.eevee, attr):
                try:
                    setattr(sc.eevee, attr, val)
                except Exception:
                    pass
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.resolution_percentage = 100
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGB"
    sc.render.image_settings.compression = 30
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "AgX"
    for look in ("AgX - Medium High Contrast", "Medium High Contrast", "AgX - Base Contrast"):
        try:
            sc.view_settings.look = look
            break
        except Exception:
            continue
    sc.view_settings.exposure = 0.0
    sc.render.use_file_extension = True
    sc.render.threads_mode = "AUTO"


def _mat(name, color, rough=0.9, spec=0.3):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    try:
        bsdf.inputs["Specular IOR Level"].default_value = spec
    except Exception:
        pass
    return m


def _aim(obj, target):
    d = Vector(target) - obj.location
    obj.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def make_studio(floor=True, shadow=True):
    """Build the review studio (ground, 3 area lights, world). Returns dict of objects."""
    sc = bpy.context.scene
    col = bpy.data.collections.new("STUDIO")
    sc.collection.children.link(col)

    world = bpy.data.worlds.get("Cat3World") or bpy.data.worlds.new("Cat3World")
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (*WORLD_RGB, 1.0)
    bg.inputs["Strength"].default_value = 1.0
    sc.world = world

    if floor:
        bpy.ops.mesh.primitive_plane_add(size=40.0, location=(0, 0, 0))
        g = bpy.context.active_object
        g.name = "StudioFloor"
        for c in list(g.users_collection):
            c.objects.unlink(g)
        col.objects.link(g)
        g.data.materials.append(_mat("StudioFloorMat", FLOOR_RGB, rough=0.93, spec=0.2))
        if not shadow:
            g.visible_shadow = False

    def area(name, loc, target, energy, size, color, shape="DISK"):
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy = energy
        ld.shape = shape
        ld.size = size
        ld.color = color
        ob = bpy.data.objects.new(name, ld)
        ob.location = loc
        col.objects.link(ob)
        _aim(ob, target)
        return ob

    lights = {
        "key": area("StudioKey", (1.05, 1.95, 2.05), (0, 0.02, 0.44), 150.0, 1.6, (1.0, 0.94, 0.86)),
        "fill": area("StudioFill", (-1.85, 1.35, 1.15), (0, 0.02, 0.40), 44.0, 2.2, (0.80, 0.88, 1.0)),
        "rim": area("StudioRim", (0.55, -1.85, 1.85), (0, 0.0, 0.46), 170.0, 1.0, (1.0, 0.86, 0.72)),
    }

    cd = bpy.data.cameras.new("StudioCam")
    cd.lens = 80.0
    cd.sensor_width = 36.0
    cd.clip_start = 0.05
    cd.clip_end = 100.0
    cam = bpy.data.objects.new("StudioCam", cd)
    col.objects.link(cam)
    sc.camera = cam
    return {"col": col, "cam": cam, "lights": lights}


def place_camera(az_deg=0.0, el_deg=8.0, dist=2.3, target=(0.0, 0.05, 0.36), lens=80.0, ortho=None):
    cam = bpy.context.scene.camera
    cam.data.lens = lens
    tgt = Vector(target)
    az = math.radians(az_deg)
    el = math.radians(el_deg)
    cam.location = tgt + Vector((dist * math.sin(az) * math.cos(el), dist * math.cos(az) * math.cos(el), dist * math.sin(el)))
    _aim(cam, tgt)
    if ortho is not None:
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = ortho
    else:
        cam.data.type = "PERSP"
    bpy.context.view_layer.update()


def render_still(path, frame=None):
    sc = bpy.context.scene
    if frame is not None:
        sc.frame_set(int(frame))
    sc.render.filepath = path
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.render.render(write_still=True)
    print("RENDERED", path, flush=True)


def use_skin(mesh_obj, skin_name):
    """Swap the albedo image of the GLB material for tigrou.png etc. (render-only; mirrors
    KittenBody._apply_skin which only swaps base colour and keeps normal + ORM)."""
    mat = mesh_obj.data.materials[0]
    path = os.path.join(SKIN_DIR, skin_name + ".png")
    if not os.path.exists(path):
        raise FileNotFoundError(path)
    img = bpy.data.images.load(path, check_existing=True)
    img.name = "SKIN_" + skin_name
    for n in mat.node_tree.nodes:
        if n.type == "TEX_IMAGE" and n.image is not None and n.image.name.startswith("Image_0"):
            n.image = img
            return True
    # fallback: image linked to Base Color
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    for l in mat.node_tree.links:
        if l.to_node == bsdf and l.to_socket.name == "Base Color" and l.from_node.type == "TEX_IMAGE":
            l.from_node.image = img
            return True
    raise RuntimeError("could not find albedo image node")


def apply_skin_if_requested(mesh_obj, argv_skin=None):
    skin = argv_skin or "tigrou"
    if skin != "legacy":
        use_skin(mesh_obj, skin)
    return skin
