class_name MenuStage
extends Node3D
## Live 3D menu stages: "home" (toy-cupboard diorama with the player's cat + pal)
## and "studio" (pedestal cat preview with signature prop for Cat Select / Wardrobe).
## Menus always sit on the real game art, not flat illustrations.

const TOY_WALL_A := "#F6D6A4"
const TOY_WALL_B := "#EFBF8A"
const TOY_FLOOR_A := "#FBE8CA"
const TOY_FLOOR_B := "#F6DAB2"

var mode := "home"
var env: Environment
var world_env: WorldEnvironment
var camera: Camera3D
var sun: DirectionalLight3D
var fill_light: OmniLight3D
var wall_mat: ShaderMaterial
var floor_mat: ShaderMaterial
var set_root: Node3D
var cat_root: Node3D
var cat_rig: CatRig
var featured_cat: String = "tigrou"
var equipped: Dictionary = {}
var buddy_rig: CatRig
var prop_node: TactileProp
var podium: Node3D
var _yaw := 0.0
var _yaw_target := 0.0
var _t := 0.0
var _cam_base := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _featured_base_pos := Vector3.ZERO
var _phase := 0

func setup(p_mode: String, opts: Dictionary = {}) -> void:
	mode = p_mode
	_phase = int(opts.get("phase", 0))
	_build_environment()
	_build_shell()
	_build_lights()
	_build_camera()
	set_root = Node3D.new()
	set_root.name = "Set"
	add_child(set_root)
	if mode == "studio":
		_build_studio(opts)
	else:
		_build_home(opts)
	set_process(true)

func _mat(c, opts: Dictionary = {}) -> StandardMaterial3D:
	var col: Color = c if c is Color else Color(str(c))
	return MeshKit.mat(col, opts)

func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#F3D3A2")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#FFE9CC")
	env.ambient_light_energy = 0.46
	env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.91
	env.tonemap_white = 5.0
	env.glow_enabled = true
	env.glow_intensity = 0.34
	env.glow_strength = 0.95
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.12
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.ssao_enabled = true
	env.ssao_radius = 0.8
	env.ssao_intensity = 1.7
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.08
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

func _build_shell() -> void:
	var shader: Shader = load("res://game/rooms/checker.gdshader")
	wall_mat = ShaderMaterial.new()
	wall_mat.shader = shader
	wall_mat.set_shader_parameter("color_a", Color(TOY_WALL_A))
	wall_mat.set_shader_parameter("color_b", Color(TOY_WALL_B))
	wall_mat.set_shader_parameter("grout_color", Color("#FFF0D6"))
	wall_mat.set_shader_parameter("tile_size", 0.55)
	wall_mat.set_shader_parameter("grout_width", 0.03)
	wall_mat.set_shader_parameter("grout_strength", 0.34)
	wall_mat.set_shader_parameter("roughness", 0.88)
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = shader
	floor_mat.set_shader_parameter("color_a", Color(TOY_FLOOR_A))
	floor_mat.set_shader_parameter("color_b", Color(TOY_FLOOR_B))
	floor_mat.set_shader_parameter("grout_color", Color("#FFF0D6"))
	floor_mat.set_shader_parameter("tile_size", 0.55)
	floor_mat.set_shader_parameter("grout_width", 0.03)
	floor_mat.set_shader_parameter("grout_strength", 0.36)
	floor_mat.set_shader_parameter("roughness", 0.64)
	floor_mat.set_shader_parameter("sheen", 0.5)
	_plane("Floor", Vector2(11.0, 9.0), floor_mat, Transform3D(Basis.IDENTITY, Vector3(0, 0.0, 0.3)))
	_plane("BackWall", Vector2(11.0, 6.0), wall_mat, Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)), Vector3(0, 3.0, -2.9)))
	_plane("LeftWall", Vector2(9.0, 6.0), wall_mat, Transform3D(Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)), Vector3(-5.4, 3.0, 0.4)))
	_plane("RightWall", Vector2(9.0, 6.0), wall_mat, Transform3D(Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)), Vector3(5.4, 3.0, 0.4)))
	# baseboard + rainbow band
	var accent := Color("#DD4B36")
	var cream := Color("#FFF4DF")
	MeshKit.soft_box(self, Vector3(-5.28, 0.14, 0.4), Vector3(0.16, 0.28, 8.8), _mat(Color("#C58C58"), {"roughness": 0.58}), 0.35, Vector3.ZERO, 16, 8, false)
	MeshKit.soft_box(self, Vector3(5.28, 0.14, 0.4), Vector3(0.16, 0.28, 8.8), _mat(Color("#C58C58"), {"roughness": 0.58}), 0.35, Vector3.ZERO, 16, 8, false)
	MeshKit.soft_box(self, Vector3(0, 0.14, -2.78), Vector3(10.8, 0.28, 0.16), _mat(Color("#C58C58"), {"roughness": 0.58}), 0.35, Vector3.ZERO, 16, 8, false)
	# painted trim band high on the back wall
	var band_cols := ["#E64B45", "#F28A3C", "#F4C63C", "#57B84C", "#35B6B0", "#3F7FE0", "#7E4FD1"]
	for i in band_cols.size():
		MeshKit.soft_box(self, Vector3(0, 5.34 + 0.075 * float(i), -2.83), Vector3(10.5, 0.065, 0.06), _mat(Color(band_cols[i]), {"roughness": 0.55}), 0.45, Vector3.ZERO, 8, 4, false)

func _plane(nm: String, size: Vector2, material: Material, xf: Transform3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.material_override = material
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

func _build_lights() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "KeyLight"
	sun.rotation_degrees = Vector3(-46, -32, 0)
	sun.light_color = Color("#FFF2DE")
	sun.light_energy = 1.08
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.82
	sun.shadow_blur = 1.6
	sun.light_angular_distance = 1.4
	sun.directional_shadow_max_distance = 18.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	add_child(sun)
	fill_light = OmniLight3D.new()
	fill_light.name = "WarmFill"
	fill_light.light_color = Color("#FFE7C4")
	fill_light.light_energy = 0.7
	fill_light.omni_range = 9.0
	fill_light.omni_attenuation = 1.4
	fill_light.position = Vector3(1.2, 2.8, 2.4)
	fill_light.shadow_enabled = false
	add_child(fill_light)

func _build_camera() -> void:
	camera = Camera3D.new()
	camera.name = "StageCamera"
	camera.fov = 34.0
	camera.near = 0.05
	camera.far = 80.0
	add_child(camera)
	camera.current = true

func _build_studio(opts: Dictionary) -> void:
	_cam_base = Vector3(0.42, 1.06, 3.05)
	_cam_look = Vector3(0.0, 0.66, 0.0)
	camera.position = _cam_base
	camera.look_at(_cam_look, Vector3.UP)
	# pedestal
	podium = Node3D.new()
	podium.name = "Podium"
	set_root.add_child(podium)
	MeshKit.cylinder(podium, Vector3(0, 0.11, 0), 1.12, 0.22, MeshKit.mat(Color("#FFF2DE"), {"roughness": 0.46, "specular": 0.5, "rim": 0.25}), Vector3.ZERO, 1.06, 36)
	MeshKit.torus(podium, Vector3(0, 0.215, 0), 0.92, 1.04, MeshKit.mat(Color("#E8577E"), {"roughness": 0.42, "emission": Color("#E8577E"), "emission_energy": 0.2}), Vector3.ZERO, false)
	MeshKit.paw(podium, Vector3(0, 0.226, 0.92), 0.32, MeshKit.mat(Color("#3B2A26"), {"roughness": 0.45}), Vector3(0, PI, 0))
	MeshKit.torus(podium, Vector3(0, 0.005, 0), 1.22, 1.34, MeshKit.mat(Color("#F2B8C4"), {"roughness": 0.6}), Vector3.ZERO, false)
	# backdrop arch + big soft shapes (behind the cat, gives depth)
	MeshKit.arc(set_root, Vector3(0, 0.02, -1.9), 1.42, 1.72, 0.3, MeshKit.mat(Color("#F7C7D3"), {"roughness": 0.72, "double_sided": true}), 0.0, PI, 30, Vector3.ZERO, false)
	MeshKit.arc(set_root, Vector3(0, 0.02, -1.98), 1.86, 2.1, 0.26, MeshKit.mat(Color("#FBE3B8"), {"roughness": 0.72, "double_sided": true}), 0.0, PI, 30, Vector3.ZERO, false)
	# floating toy accents in the backdrop
	var acc := Color("#E8577E")
	for k in 5:
		var a := -1.25 + 0.62 * float(k)
		MeshKit.sphere(set_root, Vector3(sin(a) * 2.2, 2.1 + 0.28 * float(k % 2), -1.6 - 0.25 * float(k % 3)), Vector3(0.13, 0.13, 0.13), MeshKit.mat([Color("#FFD66B"), Color("#9FE3D2"), Color("#F7A8BC"), Color("#B7D6F2"), Color("#F6C943")][k], {"roughness": 0.45, "emission": Color("#FFF3CC"), "emission_energy": 0.15}), Vector3.ZERO, false, 16)
	# rug + scattered toys on floor edges
	MeshKit.cylinder(set_root, Vector3(0, 0.012, 0.3), 1.85, 0.024, MeshKit.mat(Color("#FBE3C6"), {"roughness": 0.82}), Vector3.ZERO, 1.85, 40, false)
	MeshKit.torus(set_root, Vector3(0, 0.03, 0.3), 1.7, 1.82, MeshKit.mat(Color("#F2A8B8"), {"roughness": 0.7}), Vector3.ZERO, false)
	# small side props: toy blocks + a round shelf on the right
	_studio_blocks(Vector3(-1.7, 0.32, -0.4), 0.62)
	_studio_blocks(Vector3(1.82, 0.3, 0.35), 0.56)
	# little shelf on the back-left with jar + stars
	MeshKit.soft_box(set_root, Vector3(-2.15, 1.06, -2.35), Vector3(1.6, 0.14, 0.5), MeshKit.painted_wood(Color("#C58C58"), {"roughness": 0.56}), 0.42, Vector3.ZERO, 20, 8)
	for k in 3:
		var bc: Color = [Color("#E8577E"), Color("#F4C63C"), Color("#57B84C")][k]
		MeshKit.soft_box(set_root, Vector3(-2.65 + 0.5 * float(k), 1.42 + 0.02 * float(k), -2.3), Vector3(0.4, 0.4, 0.4), MeshKit.mat(bc, {"roughness": 0.46}), 0.38, Vector3(0, 0.25 * float(k), 0), 16, 8)
	# warm rim light behind the cat
	var rim := OmniLight3D.new()
	rim.light_color = Color("#FFD9A8")
	rim.light_energy = 1.4
	rim.omni_range = 4.0
	rim.position = Vector3(-1.2, 1.6, -1.5)
	rim.shadow_enabled = false
	add_child(rim)
	if opts.has("backdrop"):
		set_backdrop_colors(opts["backdrop"])

func _studio_blocks(pos: Vector3, s: float) -> void:
	var cols := [Color("#E8577E"), Color("#F4C63C"), Color("#57B84C"), Color("#5E9FE5")]
	for i in 3:
		MeshKit.soft_box(set_root, pos + Vector3(0.42 * float(i - 1), 0.32 + 0.28 * float(i % 2), 0.12 * float(i % 2)), Vector3(s * (1.0 - 0.1 * float(i)), s * (1.0 - 0.1 * float(i)), s), MeshKit.mat(cols[(i + _phase) % cols.size()], {"roughness": 0.46}), 0.38, Vector3(0, 0.3 * float(i), 0), 18, 9)

func set_backdrop_colors(accent: Color) -> void:
	var cream := Color("#FFF4DF")
	wall_mat.set_shader_parameter("color_a", accent.lerp(cream, 0.74))
	wall_mat.set_shader_parameter("color_b", accent.lerp(cream, 0.6))
	floor_mat.set_shader_parameter("color_a", cream)
	floor_mat.set_shader_parameter("color_b", accent.lerp(cream, 0.82))
	env.background_color = accent.lerp(cream, 0.66)
	fill_light.light_color = accent.lerp(Color("#FFE7C4"), 0.65)

func _build_home(opts: Dictionary) -> void:
	_cam_base = Vector3(2.55, 1.92, 5.25)
	_cam_look = Vector3(-0.45, 0.98, -0.25)
	camera.position = _cam_base
	camera.look_at(_cam_look, Vector3.UP)
	# --- toy-cupboard diorama ---
	# big round play rug
	MeshKit.cylinder(set_root, Vector3(0.25, 0.015, 0.25), 2.9, 0.03, _mat(Color("#FBE3C6"), {"roughness": 0.84}), Vector3.ZERO, 2.9, 48, false)
	MeshKit.torus(set_root, Vector3(0.25, 0.03, 0.25), 2.66, 2.84, _mat(Color("#E8577E"), {"roughness": 0.62}), Vector3.ZERO, false)
	# hero props arranged as a playful still-life
	var p_crayon: TactileProp = PropFactory.build("crayon-stair", "crayon-stair", "toy-cupboard", 0, Vector3(0, 0, -1))
	p_crayon.position = Vector3(-0.35, 0.46, -0.55)
	p_crayon.rotation.y = 0.34
	set_root.add_child(p_crayon)
	var p_pop: TactileProp = PropFactory.build("pop-it-panel", "pop-it-stair-panel", "toy-cupboard", 1, Vector3(0, 0, -1))
	p_pop.position = Vector3(0.72, 0.5, 0.32)
	p_pop.rotation.y = -0.2
	set_root.add_child(p_pop)
	var p_shell: TactileProp = PropFactory.build("wooden-close-shell", "closing-shell-pad", "toy-cupboard", 2, Vector3(0, 0, -1))
	p_shell.position = Vector3(-1.72, 0.82, -1.25)
	p_shell.rotation.y = 0.5
	set_root.add_child(p_shell)
	var p_xylo: TactileProp = PropFactory.build("rainbow-xylophone", "xylophone-bridge", "toy-cupboard", 3, Vector3(0, 0, -1))
	p_xylo.position = Vector3(1.72, 0.94, -1.55)
	p_xylo.rotation.y = -0.32
	set_root.add_child(p_xylo)
	var p_disc: TactileProp = PropFactory.build("rainbow-discs-planks", "disc-stack", "toy-cupboard", 4, Vector3(0, 0, -1))
	p_disc.position = Vector3(2.34, 0.46, 0.95)
	p_disc.rotation.y = 0.0
	p_disc.scale = Vector3(0.72, 0.72, 0.72)
	set_root.add_child(p_disc)
	# a few toy blocks + jar + lanterns
	_studio_blocks(Vector3(-2.55, 0.32, 0.65), 0.66)
	_studio_blocks(Vector3(2.9, 0.32, -0.5), 0.58)
	MeshKit.sphere(set_root, Vector3(-2.45, 1.04, 0.72), Vector3(0.42, 0.42, 0.42), _mat(Color("#E8577E"), {"roughness": 0.46}), Vector3.ZERO, true, 20)
	_lantern(Vector3(-2.65, 3.15, -2.2), 0.36, Color("#FFD66B"))
	_lantern(Vector3(2.65, 3.3, -2.0), 0.32, Color("#F7A8BC"))
	_lantern(Vector3(0.4, 3.55, -2.35), 0.28, Color("#9FE3D2"))
	# shelf + blocks on back wall, paw plaque, star
	MeshKit.soft_box(set_root, Vector3(0.35, 1.5, -2.72), Vector3(2.7, 0.16, 0.5), MeshKit.painted_wood(Color("#C58C58"), {"roughness": 0.56}), 0.42, Vector3.ZERO, 22, 9)
	for k in 4:
		MeshKit.soft_box(set_root, Vector3(-0.72 + 0.66 * float(k), 1.9 + 0.03 * float(k), -2.68), Vector3(0.5, 0.5, 0.5), _mat([Color("#E64B45"), Color("#F4C63C"), Color("#57B84C"), Color("#3F7FE0")][k], {"roughness": 0.46}), 0.38, Vector3(0, 0.22 * float(k), 0.05), 18, 9)
	MeshKit.paw(set_root, Vector3(2.55, 2.15, -2.82), 0.56, _mat(Color("#FFF4DF"), {"roughness": 0.55}), Vector3(PI * 0.5, 0, 0))
	MeshKit.star_crack(set_root, Vector3(-2.55, 2.1, -2.82), 0.42, _mat(Color("#44261E"), {"roughness": 0.8}), Vector3(PI, PI * 0.5, 0), 7, 9)
	# featured cat on the pop-it + buddy on a big toy block
	featured_cat = str(opts.get("cat", Save.data.get("equipped", {}).get("cat", "tigrou")))
	equipped = opts.get("equipped", Save.data.get("equipped", {}))
	cat_root = Node3D.new()
	cat_root.name = "FeaturedCat"
	set_root.add_child(cat_root)
	cat_root.position = Vector3(0.72, 0.53, 0.34)
	cat_rig = CatBuilder.build(Catalog.cat(featured_cat), {"equipped": equipped, "preview": true})
	cat_rig.name = "HomeCatRig"
	cat_root.add_child(cat_rig)
	cat_rig.rotation.y = PI + 0.28
	_play_home_dance(cat_rig)
	# buddy: the other reel-coat cat
	var buddy_id := "mochi" if featured_cat != "mochi" else "tigrou"
	var block_pos := Vector3(-1.35, 0.0, 0.72)
	MeshKit.soft_box(set_root, block_pos + Vector3(0, 0.32, 0), Vector3(0.82, 0.64, 0.82), _mat(Color("#F4C63C"), {"roughness": 0.46}), 0.38, Vector3(0, 0.18, 0), 20, 10)
	MeshKit.soft_box(set_root, block_pos + Vector3(0, 0.63, 0.29), Vector3(0.54, 0.54, 0.06), _mat(Color("#FFF4DF"), {"roughness": 0.55}), 0.36, Vector3(0, 0.18, 0), 14, 6, false)
	buddy_rig = CatBuilder.build(Catalog.cat(buddy_id), {"preview": true})
	buddy_rig.position = block_pos + Vector3(0, 0.66, 0.02)
	buddy_rig.rotation.y = PI - 0.42
	set_root.add_child(buddy_rig)
	buddy_rig.play_emote("sit" if buddy_id == "mochi" else "wave", true)
	# keep stage yaw control on the featured cat
	_yaw = 0.28
	_yaw_target = 0.28

func _lantern(pos: Vector3, s: float, color: Color) -> void:
	var m := _mat(color, {"emission": color.lerp(Color.WHITE, 0.1), "emission_energy": 0.75, "roughness": 0.6})
	MeshKit.sphere(set_root, pos, Vector3(s, s * 1.2, s), m, Vector3.ZERO, false, 20)
	MeshKit.torus(set_root, pos + Vector3(0, s * 1.1, 0), s * 0.18, s * 0.32, _mat(Color("#FFF0D6"), {"roughness": 0.5}), Vector3.ZERO, false)
	MeshKit.cylinder(set_root, pos + Vector3(0, s * 1.1 + 0.9, 0), 0.015, 1.8, _mat(Color("#8A5A3A"), {"roughness": 0.7}), Vector3.ZERO, 0.015, 6, false)

# --- studio cat management ---

func show_cat(cat_id: String, p_equipped: Dictionary = {}, opts: Dictionary = {}) -> void:
	featured_cat = cat_id if Catalog.CAT_BY_ID.has(cat_id) else "tigrou"
	equipped = p_equipped.duplicate(true)
	if not Catalog.CAT_BY_ID.has(featured_cat):
		featured_cat = "tigrou"
	if cat_root != null and is_instance_valid(cat_root):
		cat_root.queue_free()
		cat_root = null
		cat_rig = null
	if prop_node != null and is_instance_valid(prop_node):
		prop_node.queue_free()
		prop_node = null
	cat_root = Node3D.new()
	cat_root.name = "StudioCat"
	set_root.add_child(cat_root)
	cat_root.position = Vector3(0, 0.24, 0.05)
	cat_rig = CatBuilder.build(Catalog.cat(featured_cat), {"equipped": equipped, "preview": true})
	cat_rig.name = "StudioCatRig"
	cat_root.add_child(cat_rig)
	var emote := str(opts.get("emote", Catalog.cat(featured_cat).get("idle_emote", "pose")))
	if bool(opts.get("loop", true)):
		cat_rig.play_emote("" if emote == "" else emote, true)
	_yaw_target = float(opts.get("yaw", 0.0))
	_yaw = _yaw_target
	cat_rig.rotation.y = PI + _yaw
	# cat accent backdrop
	var accent_override = opts.get("accent", null)
	set_backdrop_colors(accent_override if accent_override is Color else UIKit.team_accent(featured_cat))
	# signature prop beside the pedestal
	var fam_id := str(Catalog.cat(featured_cat).get("signature_prop", ""))
	if fam_id != "" and Catalog.FAMILY_BY_ID.has(fam_id):
		var fam: Dictionary = Catalog.family(fam_id)
		var variants: Array = fam.get("variants", ["default"])
		var variant := str(variants[0])
		if fam_id == "wrapped-butter":
			variant = "butter-stair-slab"
		elif fam_id == "playable-piano":
			variant = "one-octave-bridge"
		prop_node = PropFactory.build(fam_id, variant, str(fam.get("theme", "toy-cupboard")), 0, Vector3(0, 0, -1))
		prop_node.position = Vector3(1.42, 0.44, -0.62)
		prop_node.rotation.y = 0.26
		prop_node.scale = Vector3(0.72, 0.72, 0.72)
		set_root.add_child(prop_node)
		# static signature prop, no physics interactions in menu: keep colliders harmless
		for c in prop_node.colliders:
			c.collision_layer = 0

func set_cat_emote(id: String, loop: bool = true) -> void:
	if cat_rig != null and is_instance_valid(cat_rig):
		cat_rig.play_emote(id, loop)

func set_equipped(equipped_new: Dictionary) -> void:
	if cat_rig == null or not is_instance_valid(cat_rig):
		return
	equipped = equipped_new.duplicate(true)
	CosmeticBuilder.apply(cat_rig, equipped)

func rotate_by(dx: float) -> void:
	_yaw_target += dx * 0.011

func set_yaw(yaw: float) -> void:
	_yaw_target = yaw
	_yaw = yaw
	if cat_rig != null and is_instance_valid(cat_rig):
		cat_rig.rotation.y = PI + _yaw

func play_home_greeting() -> void:
	if cat_rig != null and is_instance_valid(cat_rig):
		_play_home_dance(cat_rig)

func _play_home_dance(rig: CatRig) -> void:
	# Title screen: a recognisable Scuba dance (paw on nose, other paw waving in
	# front, knees bouncing) when the legacy rig supports it; natural wave fallback.
	if rig == null or not is_instance_valid(rig):
		return
	if rig.play_emote("scuba", true):
		return
	rig.play_emote("wave", true)

func _process(delta: float) -> void:
	_t += delta
	_yaw = lerp(_yaw, _yaw_target, 1.0 - exp(-10.0 * delta))
	if cat_rig != null and is_instance_valid(cat_rig):
		cat_rig.rotation.y = PI + _yaw
	# gentle camera float (disabled by reduced motion)
	if camera != null and not Settings.is_reduced_motion():
		var drift := Vector3(sin(_t * 0.22) * 0.07, sin(_t * 0.31 + 0.6) * 0.035, 0.0)
		camera.position = _cam_base + drift
		camera.look_at(_cam_look, Vector3.UP)
