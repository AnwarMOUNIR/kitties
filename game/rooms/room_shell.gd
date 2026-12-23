class_name RoomShell
extends Node3D
## Enclosed checker-toy room shell: world-space two-tone checker walls/floor/ceiling,
## trim, lighting rig, environment (Forward+, glow, SSAO), and authored theme dressing
## clusters at the frame edges. Interior bounds: 11.0 W × 11.5 H × 13.9 D.

const HALF_W := 5.5
const Z_MIN := -7.0
const Z_MAX := 6.9
const HEIGHT := 11.5
const DIM := 13.9
const BOUNDS := AABB(Vector3(-5.5, 0.0, -7.0), Vector3(11.0, 11.5, 13.9))

var theme_id := "toy-cupboard"
var section_idx := 0
var theme: Dictionary = {}
var world_env: WorldEnvironment
var env: Environment
var sun: DirectionalLight3D
var cat_fill: OmniLight3D
var check_mat: ShaderMaterial
var floor_mat: ShaderMaterial
var _mats: Dictionary = {}
var _dressing_root: Node3D
var _t := 0.0

func setup(p_theme_id: String, p_section_idx: int) -> void:
	theme_id = p_theme_id
	section_idx = p_section_idx
	theme = Catalog.theme(p_theme_id)
	_build_environment()
	_build_shell()
	_build_lights()
	_build_dressing()
	set_process(true)

func _m(color, opts: Dictionary = {}) -> StandardMaterial3D:
	var c: Color = color if color is Color else Color(str(color))
	var key: String = c.to_html() + JSON.stringify(opts)
	if _mats.has(key):
		return _mats[key]
	var m: StandardMaterial3D
	if opts.has("emission"):
		m = MeshKit.mat(c, {"roughness": float(opts.get("roughness", 0.4)), "specular": float(opts.get("spec", 0.5)), "emission": opts["emission"], "emission_energy": float(opts.get("energy", 1.4))})
	elif opts.get("wood", false):
		m = MeshKit.painted_wood(c, opts)
	elif opts.get("paper", false):
		m = MeshKit.paper(c, opts)
	elif opts.get("gloss", false):
		m = MeshKit.glossy(c, opts)
	else:
		m = MeshKit.mat(c, opts)
	_mats[key] = m
	return m

func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(str(theme.get("wall_b", "#EFBD8C"))).darkened(0.12)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(str(theme.get("ambient_color", "#FFEACF")))
	env.ambient_light_energy = float(theme.get("ambient_energy", 0.65))
	env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.86
	env.tonemap_white = 5.0
	env.glow_enabled = true
	env.glow_intensity = 0.30
	env.glow_strength = 0.95
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.14
	env.glow_hdr_scale = 1.35
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.ssao_enabled = true
	env.ssao_radius = 0.9
	env.ssao_intensity = 1.9
	env.ssao_power = 1.4
	env.ssao_detail = 0.5
	env.ssao_light_affect = 0.12
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.09
	env.adjustment_saturation = 1.1
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

func _build_shell() -> void:
	var shader: Shader = load("res://game/rooms/checker.gdshader")
	check_mat = ShaderMaterial.new()
	check_mat.shader = shader
	check_mat.set_shader_parameter("color_a", Color(str(theme.get("wall_a", "#F6D8A8"))))
	check_mat.set_shader_parameter("color_b", Color(str(theme.get("wall_b", "#EFBD8C"))))
	check_mat.set_shader_parameter("grout_color", Color(str(theme.get("trim", "#FFEBC6"))))
	check_mat.set_shader_parameter("tile_size", 0.55)
	check_mat.set_shader_parameter("grout_width", 0.034)
	check_mat.set_shader_parameter("grout_strength", 0.36)
	check_mat.set_shader_parameter("roughness", 0.87)
	check_mat.set_shader_parameter("grain_strength", 0.04)
	check_mat.set_shader_parameter("tile_variation", 0.03)
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = shader
	floor_mat.set_shader_parameter("color_a", Color(str(theme.get("floor_a", "#F8E3BE"))))
	floor_mat.set_shader_parameter("color_b", Color(str(theme.get("floor_b", "#F1C99B"))))
	floor_mat.set_shader_parameter("grout_color", Color(str(theme.get("trim", "#FFEBC6"))).darkened(0.08))
	floor_mat.set_shader_parameter("tile_size", 0.55)
	floor_mat.set_shader_parameter("grout_width", 0.03)
	floor_mat.set_shader_parameter("grout_strength", 0.42)
	floor_mat.set_shader_parameter("roughness", 0.62)
	floor_mat.set_shader_parameter("grain_strength", 0.05)
	floor_mat.set_shader_parameter("tile_variation", 0.04)
	floor_mat.set_shader_parameter("sheen", 0.6)
	# planes (explicit bases so normals face inward)
	_plane_mesh("Floor", Vector2(11.0, DIM), floor_mat, Transform3D(Basis.IDENTITY, Vector3(0, 0.0, -0.05)))
	_plane_mesh("Ceiling", Vector2(11.0, DIM), check_mat, Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1)), Vector3(0, HEIGHT, -0.05)))
	# left wall (facing +X): local X→+Z, local Y→+X, local Z→+Y
	_plane_mesh("WallLeft", Vector2(DIM, HEIGHT), check_mat, Transform3D(Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)), Vector3(-HALF_W, HEIGHT * 0.5, -0.05)))
	# right wall (facing -X): local X→-Z, local Y→-X, local Z→+Y
	_plane_mesh("WallRight", Vector2(DIM, HEIGHT), check_mat, Transform3D(Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)), Vector3(HALF_W, HEIGHT * 0.5, -0.05)))
	# back wall (facing +Z): local X→-X, local Y→+Z, local Z→+Y
	_plane_mesh("WallBack", Vector2(11.0, HEIGHT), check_mat, Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)), Vector3(0, HEIGHT * 0.5, Z_MIN)))
	# front wall (facing -Z): local X→+X, local Y→-Z, local Z→+Y
	_plane_mesh("WallFront", Vector2(11.0, HEIGHT), check_mat, Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), Vector3(0, HEIGHT * 0.5, Z_MAX)))
	# collision: room walls + safety floor + ceiling
	_room_collider()
	# painted trim: baseboard, cornice, corner posts, rainbow top band
	var trim_col := Color(str(theme.get("trim", "#FFEBC6")))
	var accent := Color(str(theme.get("accent", "#D94A3B")))
	var accent2 := Color(str(theme.get("accent2", "#7CC242")))
	var wall_b := Color(str(theme.get("wall_b", "#EFBD8C")))
	var cream := Color(str(theme.get("cream", "#FFF6E4")))
	var dark := Color(str(theme.get("dark", "#4A2A22")))
	var m_trim := _m(trim_col, {"roughness": 0.5, "wood": false})
	var m_wood := _m(Color(str(theme.get("steel", "#C9B08C"))).lerp(Color("#B9854E"), 0.55), {"roughness": 0.58, "wood": true})
	var m_accent := _m(accent, {"roughness": 0.48})
	var m_accent2 := _m(accent2, {"roughness": 0.48})
	# baseboards along side + back walls
	MeshKit.soft_box(self, Vector3(-HALF_W + 0.11, 0.16, -0.05), Vector3(0.18, 0.32, DIM - 0.1), m_wood, 0.32, Vector3.ZERO, 18, 8, false)
	MeshKit.soft_box(self, Vector3(HALF_W - 0.11, 0.16, -0.05), Vector3(0.18, 0.32, DIM - 0.1), m_wood, 0.32, Vector3.ZERO, 18, 8, false)
	MeshKit.soft_box(self, Vector3(0, 0.16, Z_MIN + 0.11), Vector3(11.0 - 0.1, 0.32, 0.18), m_wood, 0.32, Vector3.ZERO, 18, 8, false)
	MeshKit.soft_box(self, Vector3(0, 0.16, Z_MAX - 0.11), Vector3(11.0 - 0.1, 0.32, 0.18), m_wood, 0.32, Vector3.ZERO, 18, 8, false)
	# thin painted skirting stripe
	MeshKit.soft_box(self, Vector3(-HALF_W + 0.05, 0.42, -0.05), Vector3(0.1, 0.1, DIM - 0.1), m_accent, 0.4, Vector3.ZERO, 12, 6, false)
	MeshKit.soft_box(self, Vector3(HALF_W - 0.05, 0.42, -0.05), Vector3(0.1, 0.1, DIM - 0.1), m_accent, 0.4, Vector3.ZERO, 12, 6, false)
	# cornice
	MeshKit.soft_box(self, Vector3(-HALF_W + 0.12, HEIGHT - 0.22, -0.05), Vector3(0.24, 0.36, DIM - 0.1), m_trim, 0.36, Vector3.ZERO, 18, 8, false)
	MeshKit.soft_box(self, Vector3(HALF_W - 0.12, HEIGHT - 0.22, -0.05), Vector3(0.24, 0.36, DIM - 0.1), m_trim, 0.36, Vector3.ZERO, 18, 8, false)
	MeshKit.soft_box(self, Vector3(0, HEIGHT - 0.22, Z_MIN + 0.12), Vector3(11.0, 0.36, 0.24), m_trim, 0.36, Vector3.ZERO, 18, 8, false)
	# corner posts: chunky striped toy pillars
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var px: float = (HALF_W - 0.22) * float(sx)
			var pz := (Z_MIN + 0.22) if sz < 0 else (Z_MAX - 0.22)
			MeshKit.soft_box(self, Vector3(px, HEIGHT * 0.5, pz), Vector3(0.46, HEIGHT, 0.46), m_trim, 0.35, Vector3.ZERO, 20, 10, false)
			for k in 5:
				MeshKit.soft_box(self, Vector3(px, 1.6 + 2.0 * float(k), pz), Vector3(0.5, 0.34, 0.5), m_accent if k % 2 == 0 else m_accent2, 0.4, Vector3.ZERO, 16, 8, false)
	# rainbow painted top band around side walls (subtle toy-room framing)
	var stripe_cols := [Color("#E64B45"), Color("#F28A3C"), Color("#F4C63C"), Color("#57B84C"), Color("#35B6B0"), Color("#3F7FE0"), Color("#7E4FD1")]
	for i in 7:
		var c: Color = stripe_cols[i]
		var m := _m(c, {"roughness": 0.46})
		var yy := 9.95 + 0.11 * float(i)
		MeshKit.soft_box(self, Vector3(-HALF_W + 0.05, yy, -0.05), Vector3(0.07, 0.095, DIM - 0.6), m, 0.45, Vector3.ZERO, 8, 4, false)
		MeshKit.soft_box(self, Vector3(HALF_W - 0.05, yy, -0.05), Vector3(0.07, 0.095, DIM - 0.6), m, 0.45, Vector3.ZERO, 8, 4, false)
		MeshKit.soft_box(self, Vector3(0, yy, Z_MIN + 0.05), Vector3(11.0 - 0.8, 0.095, 0.07), m, 0.45, Vector3.ZERO, 8, 4, false)

func _plane_mesh(node_name: String, size: Vector2, material: Material, xf: Transform3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.material_override = material
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

func _room_collider() -> void:
	var body := StaticBody3D.new()
	body.name = "RoomCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("is_room_wall", true)
	add_child(body)
	var specs := [
		[Vector3(11.6, 0.3, 14.2), Vector3(0, -0.16, -0.05)],     # floor below
		[Vector3(11.6, 0.3, 14.2), Vector3(0, HEIGHT + 0.1, -0.05)], # ceiling
		[Vector3(0.3, HEIGHT, 14.2), Vector3(-HALF_W - 0.14, HEIGHT * 0.5, -0.05)],
		[Vector3(0.3, HEIGHT, 14.2), Vector3(HALF_W + 0.14, HEIGHT * 0.5, -0.05)],
		[Vector3(11.6, HEIGHT, 0.3), Vector3(0, HEIGHT * 0.5, Z_MIN - 0.14)],
		[Vector3(11.6, HEIGHT, 0.3), Vector3(0, HEIGHT * 0.5, Z_MAX + 0.14)],
	]
	for s in specs:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = s[0]
		cs.shape = box
		cs.position = s[1]
		body.add_child(cs)

func _build_lights() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "KeyLight"
	sun.rotation_degrees = Vector3(float(theme.get("light_pitch", -50.0)), float(theme.get("light_yaw", -30.0)), 0.0)
	sun.light_color = Color(str(theme.get("light_color", "#FFF2DE")))
	sun.light_energy = float(theme.get("key_energy", 1.35))
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.86
	sun.shadow_blur = 1.5
	sun.light_angular_distance = 1.3
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 28.0
	sun.directional_shadow_split_1 = 0.28
	sun.directional_shadow_fade_start = 0.9
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.035
	sun.shadow_normal_bias = 1.3
	sun.light_specular = 0.55
	add_child(sun)
	# warm fill that follows the cat (world repositions it each frame)
	cat_fill = OmniLight3D.new()
	cat_fill.name = "CatFill"
	cat_fill.light_color = Color(str(theme.get("light_color", "#FFF2DE"))).lerp(Color.WHITE, 0.25)
	cat_fill.light_energy = 0.3 if float(theme.get("ambient_energy", 0.65)) > 0.55 else 0.75
	cat_fill.omni_range = 7.5
	cat_fill.omni_attenuation = 1.5
	cat_fill.shadow_enabled = false
	cat_fill.position = Vector3(0, 4.0, 1.5)
	add_child(cat_fill)
	# static warmth at the exit corner and shelf pockets
	for spec in [[Vector3(-3.6, 8.6, -5.2), 0.2], [Vector3(3.8, 8.2, 3.0), 0.17], [Vector3(0, 9.6, -2.0), 0.2]]:
		var l := OmniLight3D.new()
		l.light_color = Color(str(theme.get("glow", "#FFF3C4")))
		l.light_energy = float(spec[1])
		l.omni_range = 8.0
		l.omni_attenuation = 1.6
		l.shadow_enabled = false
		l.position = spec[0]
		add_child(l)

func update_fill(cat_pos: Vector3) -> void:
	if cat_fill:
		var target := cat_pos + Vector3(0.6, 2.9, 1.4)
		cat_fill.position = cat_fill.position.lerp(target, 0.12)

# ===========================================================================
# Dressing
# ===========================================================================

func _build_dressing() -> void:
	_dressing_root = Node3D.new()
	_dressing_root.name = "Dressing"
	add_child(_dressing_root)
	# shared motifs across every room: paper lanterns, star-crack decals, paw sign
	var accent := Color(str(theme.get("accent", "#D94A3B")))
	var dark := Color(str(theme.get("dark", "#4A2A22")))
	var cream := Color(str(theme.get("cream", "#FFF6E4")))
	# hanging paper lanterns (clusters at upper corners, away from route view)
	_lantern(Vector3(-4.3, 8.3, -4.2), 0.42, accent.lerp(cream, 0.28))
	_lantern(Vector3(-4.85, 9.2, -1.4), 0.34, Color(str(theme.get("accent2", "#7CC242"))).lerp(cream, 0.34))
	_lantern(Vector3(4.4, 8.6, -3.0), 0.4, cream.lerp(accent, 0.18))
	_lantern(Vector3(4.85, 9.5, 1.2), 0.32, accent.lerp(cream, 0.45))
	_lantern(Vector3(1.8, 9.7, -5.4), 0.3, Color(str(theme.get("glow", "#FFE9A8"))))
	# star-crack wall + floor decals (original motif; away from route tops)
	var m_crack := _m(dark.darkened(0.25), {"roughness": 0.82})
	_wall_decal(Vector3(-3.4, 3.2, Z_MIN + 0.022), 0.62, m_crack, 0, 5 + section_idx)
	_wall_decal(Vector3(3.7, 2.4, Z_MIN + 0.022), 0.46, m_crack, 0, 8 + section_idx)
	_wall_decal(Vector3(-HALF_W + 0.022, 4.5, 2.4), 0.52, m_crack, 1, 11 + section_idx)
	_wall_decal(Vector3(HALF_W - 0.022, 3.0, -2.4), 0.46, m_crack, 2, 6 + section_idx)
	_wall_decal(Vector3(-2.2, 3.0, Z_MAX - 0.022), 0.55, m_crack, 3, 29 + section_idx)
	_wall_decal(Vector3(1.4, 8.1, Z_MAX - 0.022), 0.42, m_crack, 3, 33 + section_idx)
	_floor_decal(Vector3(-4.55, 0.012, 0.9), 0.55, m_crack, 14 + section_idx)
	_floor_decal(Vector3(4.3, 0.012, -2.8), 0.48, m_crack, 19 + section_idx)
	_floor_decal(Vector3(-3.9, 0.012, -4.7), 0.4, m_crack, 23 + section_idx)
	# front-wall return-lane dressing: shelf with chunky blocks, paw plaque, star
	var accent2 := Color(str(theme.get("accent2", "#7CC242")))
	var blue_c := Color(str(theme.get("blue", "#3E7FD1")))
	var m_front_wood := _m(Color("#C58C58").lerp(accent, 0.16), {"roughness": 0.56, "wood": true})
	MeshKit.soft_box(_dressing_root, Vector3(-1.9, 4.42, Z_MAX - 0.36), Vector3(2.9, 0.18, 0.64), m_front_wood, 0.42, Vector3.ZERO, 22, 10)
	for s in [-1, 1]:
		MeshKit.soft_box(_dressing_root, Vector3(-1.9 + 1.0 * float(s), 4.14, Z_MAX - 0.44), Vector3(0.2, 0.44, 0.52), m_front_wood, 0.42, Vector3.ZERO, 16, 8)
	var front_cols := [accent, accent2, blue_c, Color(str(theme.get("glow", "#FFE9A8"))), accent.lerp(cream, 0.35)]
	for k in 4:
		var fs := 0.56 + 0.08 * float(k % 2)
		MeshKit.soft_box(_dressing_root, Vector3(-2.75 + 0.62 * float(k), 4.52 + fs * 0.5, Z_MAX - 0.42 + 0.05 * float(k % 2)), Vector3(fs, fs, fs), _m(front_cols[(k + section_idx) % front_cols.size()], {"roughness": 0.46, "specular": 0.48}), 0.38, Vector3(0, 0.22 * float(k - 1), 0.06 * float(k % 2)), 18, 10)
	_jar(Vector3(-0.66, 4.52, Z_MAX - 0.42), 0.3, 0.58, front_cols)
	_paw_sign(Vector3(-3.85, 7.15, Z_MAX - 0.07), 0.6, 3, cream, accent)
	_paw_sign(Vector3(HALF_W - 0.07, 3.65, 0.2), 0.54, 2, cream, accent)
	_paw_sign(Vector3(-HALF_W + 0.07, 5.55, -5.2), 0.48, 1, cream, accent2)
	match theme_id:
		"toy-cupboard":
			_dress_toy()
		"butter-bakery":
			_dress_butter()
		"piano-loft":
			_dress_piano()
		"kiwi-boba":
			_dress_kiwi()
		"honey-keyboard":
			_dress_honey()
		"candy-factory":
			_dress_candy()
		"midnight-kitchen":
			_dress_midnight()
		"larrys-boiler":
			_dress_boiler()
		_:
			_dress_toy()

func _lantern(pos: Vector3, size: float, color: Color) -> void:
	var m := _m(color, {"emission": color.lerp(Color.WHITE, 0.15), "emission_energy": 0.85, "roughness": 0.6})
	var s := MeshKit.sphere(_dressing_root, pos, Vector3(size, size * 1.22, size), m, Vector3.ZERO, false, 20)
	MeshKit.torus(_dressing_root, pos + Vector3(0, size * 1.12, 0), size * 0.18, size * 0.32, _m(Color(str(theme.get("trim", "#FFEBC6"))), {"roughness": 0.5}), Vector3.ZERO, false)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, size * 1.12 + 0.9, 0), 0.018, 1.8, _m(Color("#7A5A44"), {"roughness": 0.7}), Vector3.ZERO, 0.018, 6, false)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, -size * 1.25, 0), 0.02, 0.16, _m(Color("#E8BC62"), {"roughness": 0.3, "metallic": 0.7}), Vector3.ZERO, 0.02, 8, false)

func _wall_decal(pos: Vector3, size: float, material: Material, wall: int, seed_val: int) -> void:
	var node := MeshKit.star_crack(_dressing_root, Vector3.ZERO, size, material, Vector3.ZERO, 7, seed_val)
	node.position = pos
	match wall:
		0:
			node.basis = Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))
		1:
			node.basis = Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))
		2:
			node.basis = Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0))
		3:
			node.basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))

func _floor_decal(pos: Vector3, size: float, material: Material, seed_val: int) -> void:
	MeshKit.star_crack(_dressing_root, pos, size, material, Vector3.ZERO, 7, seed_val)

func _paw_sign(pos: Vector3, size: float, wall: int, bg: Color, fg: Color) -> void:
	var root := Node3D.new()
	root.name = "PawSign"
	_dressing_root.add_child(root)
	root.position = pos
	match wall:
		0:
			root.basis = Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))
		1:
			root.basis = Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))
		2:
			root.basis = Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0))
		3:
			root.basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	# bg is a rounded plaque facing +Z in local space (local Y is front)
	var m_bg := _m(bg, {"roughness": 0.55})
	var m_fg := _m(fg, {"roughness": 0.45})
	MeshKit.cylinder(root, Vector3(0, 0.02, 0), size, 0.08, m_bg, Vector3(PI * 0.5, 0, 0), size, 32, false)
	MeshKit.torus(root, Vector3(0, 0.07, 0), size * 0.78, size * 0.92, m_fg, Vector3(PI * 0.5, 0, 0), false)
	MeshKit.paw(root, Vector3(0, 0.075, 0), size * 1.1, m_fg, Vector3(PI * 0.5, 0, 0))

# --- toy cupboard: shelves of painted blocks, jar of crayons, wooden rainbow, toy chest ---

func _dress_toy() -> void:
	var dark := Color("#4A2A22")
	var cream := Color("#FFF6E4")
	var wood := Color("#C58C58")
	var wood_d := Color("#9A623C")
	var accent := Color("#D94A3B")
	var rainbow := [Color("#E64B45"), Color("#F28A3C"), Color("#F4C63C"), Color("#57B84C"), Color("#35B6B0"), Color("#3F7FE0"), Color("#7E4FD1")]
	var m_wood := _m(wood, {"roughness": 0.58, "wood": true})
	var m_wood_d := _m(wood_d, {"roughness": 0.6, "wood": true})
	# left wall shelves + toy clusters
	_shelf(-HALF_W + 0.34, 3.1, -2.1, 0, 2.7, m_wood, m_wood_d)
	_toy_blocks(Vector3(-4.86, 3.4, -2.8), 0.58, rainbow, 3, 12 + section_idx)
	_jar(Vector3(-4.85, 3.42, -1.35), 0.34, 0.62, rainbow)
	# left low cabinet with blocks & rainbow arch toy
	_shelf(-HALF_W + 0.36, 1.4, -0.7, 0, 2.5, m_wood, m_wood_d)
	_toy_blocks(Vector3(-4.84, 1.72, -1.25), 0.52, rainbow, 4, 21 + section_idx)
	_jar(Vector3(-4.84, 1.72, 0.15), 0.3, 0.58, rainbow)
	# right wall shelves
	_shelf(HALF_W - 0.34, 4.3, -1.4, 1, 2.8, m_wood, m_wood_d)
	_toy_blocks(Vector3(4.86, 4.62, -2.1), 0.6, rainbow, 3, 31 + section_idx)
	_jar(Vector3(4.85, 4.62, -0.5), 0.32, 0.56, rainbow)
	_shelf(HALF_W - 0.36, 2.0, 2.0, 1, 2.4, m_wood, m_wood_d)
	_toy_blocks(Vector3(4.84, 2.32, 1.5), 0.54, rainbow, 3, 41 + section_idx)
	_big_disc_side(Vector3(4.84, 2.34, 2.82), 0.42, rainbow[(section_idx + 1) % rainbow.size()], rainbow[(section_idx + 4) % rainbow.size()])
	# back-wall rainbow arch toy sitting on the floor + paw plaque
	_wood_rainbow(Vector3(-2.65, 0.06, Z_MIN + 0.42), 1.35, rainbow, 0)
	_paw_sign(Vector3(-4.2, 6.4, Z_MIN + 0.07), 0.62, 0, cream, accent)
	# big toy chest on the floor right side
	_toy_chest(Vector3(3.7, 0.42, 3.0), 1.35, 0.84, 0.9, wood, wood_d, accent, cream)
	# giant pencil leaning in the back-left corner
	_giant_pencil(Vector3(-4.3, 2.6, -5.9), 3.0, 0.22, Color("#F4C63C"), Color("#F2A8B8"), Vector3(0.22, 0.4, 0.34))
	# floor blocks at edges (kept away from the start view so the route reads cleanly)
	_toy_blocks(Vector3(4.4, 0.42, -4.4), 0.72, rainbow, 2, 51 + section_idx)
	_toy_blocks(Vector3(-4.35, 0.36, -4.5), 0.62, rainbow, 2, 61 + section_idx)
	_toy_blocks(Vector3(4.62, 0.34, 1.0), 0.56, rainbow, 2, 71 + section_idx)
	# stack of discs near back right (below exit view)
	stack_discs(Vector3(4.35, 0.5, -1.2), [0.62, 0.5, 0.38], rainbow, 1)
	# big soft star on back wall
	_star_wall(Vector3(0.0, 7.6, Z_MIN + 0.08), 0.72, rainbow[2])
	# wall shelf near exit for layered depth
	_shelf(-HALF_W + 0.34, 6.2, -4.2, 0, 2.2, m_wood, m_wood_d)
	_toy_blocks(Vector3(-4.86, 6.52, -4.6), 0.54, rainbow, 2, 71 + section_idx)

func _dress_butter() -> void:
	var cream := Color("#FFF3DD")
	var rose := Color("#E84578")
	var butter := Color("#FFE08A")
	var pink := Color("#F4A9C2")
	var m_w := _m(Color("#C58C58"), {"roughness": 0.58, "wood": true})
	_shelf(-HALF_W + 0.34, 3.0, -2.0, 0, 2.8, m_w, _m(Color("#9A623C"), {"roughness": 0.6}))
	_butter_stack(Vector3(-4.82, 3.32, -2.7), 3, 0.62, rose, cream, butter)
	_butter_stack(Vector3(-4.82, 3.32, -0.95), 2, 0.56, pink.lerp(rose, 0.3), cream, butter)
	_shelf(HALF_W - 0.34, 4.2, -1.0, 1, 2.6, m_w, _m(Color("#9A623C"), {"roughness": 0.6}))
	_butter_stack(Vector3(4.82, 4.52, -1.65), 3, 0.6, rose, cream, butter)
	_butter_stack(Vector3(4.82, 4.52, 0.1), 2, 0.52, Color("#F3B5D0"), cream, butter)
	_floor_butter_stack(Vector3(4.1, 0.0, 3.2), 3, rose, cream, butter)
	_floor_butter_stack(Vector3(-4.2, 0.0, -4.6), 2, Color("#F3B5D0"), cream, butter)
	_rolling_pin_leaning(Vector3(-4.66, 2.3, -5.8), 2.6, Color("#D9A25C"), Color("#FFF0DC"), 0.34)
	_paw_sign(Vector3(4.15, 6.6, Z_MIN + 0.07), 0.56, 0, cream, rose)
	_giant_cookie(Vector3(3.8, 0.7, -4.7), 0.7, Color("#E8BC7A"), Color("#6B3A28"))
	_jar(Vector3(-4.8, 2.0, 2.0), 0.34, 0.66, [Color("#FFE08A"), Color("#F7C6D6"), Color("#FFF3DD")])
	# hanging butter pats mobile
	for k in 3:
		MeshKit.soft_box(_dressing_root, Vector3(-3.6 + 0.7 * k, 8.1 - 0.18 * k, -4.0), Vector3(0.52, 0.3, 0.52), _m(rose.lerp(cream, 0.2 + 0.15 * k), {"roughness": 0.8}), 0.48, Vector3(0.2, 0.4 * k, 0.2), 16, 8)

func _dress_piano() -> void:
	var navy := Color("#102572")
	var neon := Color("#35FF74")
	var white := Color("#F2F6FF")
	var blue := Color("#6E8FFF")
	var m_dark := _m(navy, {"roughness": 0.4, "gloss": true})
	# giant key stacks along the side walls
	_key_stack(Vector3(-4.55, 2.0, -2.4), 0.72, 5, white, navy, 0, 0.1)
	_key_stack(Vector3(-4.55, 4.9, -2.4), 0.62, 4, white, navy, 0, -0.08)
	_key_stack(Vector3(4.55, 2.4, 1.0), 0.72, 5, white, navy, 1, 0.08)
	_key_stack(Vector3(4.55, 5.2, 1.0), 0.62, 4, white, navy, 1, -0.1)
	# neon glow strips along baseboards + vertical accents
	var m_neon := _m(neon, {"emission": neon, "emission_energy": 2.6, "roughness": 0.35})
	MeshKit.soft_box(_dressing_root, Vector3(-HALF_W + 0.16, 1.0, -1.2), Vector3(0.07, 0.09, 6.0), m_neon, 0.4, Vector3.ZERO, 8, 4, false)
	MeshKit.soft_box(_dressing_root, Vector3(HALF_W - 0.16, 1.0, -1.2), Vector3(0.07, 0.09, 6.0), m_neon, 0.4, Vector3.ZERO, 8, 4, false)
	MeshKit.soft_box(_dressing_root, Vector3(-2.6, 8.9, Z_MIN + 0.1), Vector3(4.2, 0.09, 0.07), m_neon, 0.4, Vector3.ZERO, 8, 4, false)
	# big treble clef-like swirl / notes
	for k in 4:
		_note(Vector3(-3.9 + 0.8 * k, 8.2 + 0.3 * (k % 2), Z_MIN + 0.3), 0.42 + 0.08 * (k % 2), white if k % 2 == 0 else blue, 0)
	# metronome & music stand at floor edge
	_metronome(Vector3(4.2, 0.8, -4.4), 1.0, navy, white, neon)
	_giant_piano_bench(Vector3(-4.1, 0.42, 3.2), 1.4, 0.76, 0.72, navy, blue)
	# giant vinyl / record
	MeshKit.cylinder(_dressing_root, Vector3(4.5, 6.4, -4.4), 0.85, 0.12, m_dark, Vector3(0, 0, PI * 0.5), 0.85, 36)
	MeshKit.cylinder(_dressing_root, Vector3(4.42, 6.4, -4.4), 0.3, 0.06, _m(blue, {"roughness": 0.4}), Vector3(0, 0, PI * 0.5), 0.3, 28)
	_paw_sign(Vector3(0.2, 6.8, Z_MIN + 0.07), 0.58, 0, white, navy)

func _dress_kiwi() -> void:
	var kiwigreen := Color("#7FBF4A")
	var boba := Color("#A573D8")
	var cream := Color("#FFF7E3")
	var teal := Color("#3FB7A8")
	var m_w := _m(Color("#C58C58"), {"roughness": 0.58, "wood": true})
	# giant kiwi halves on side shelves
	_shelf(-HALF_W + 0.34, 3.1, -2.0, 0, 2.6, m_w, _m(Color("#9A623C"), {"roughness": 0.6}))
	_kiwi_half(Vector3(-4.76, 3.38, -2.6), 0.67, 0.42, kiwigreen)
	_kiwi_half(Vector3(-4.76, 3.38, -1.2), 0.55, 0.36, kiwigreen.lerp(cream, 0.1))
	# boba pearl jars on right shelf
	_shelf(HALF_W - 0.34, 3.8, -0.8, 1, 2.5, m_w, _m(Color("#9A623C"), {"roughness": 0.6}))
	_pearl_jar(Vector3(4.8, 4.08, -1.4), 0.38, 0.8, boba)
	_pearl_jar(Vector3(4.8, 4.08, -0.25), 0.3, 0.62, Color("#6A4A92"))
	# jelly blocks / translucent cushions
	_jelly_blob(Vector3(4.1, 0.5, 2.9), 0.9, 0.55, 0.8, Color("#C8B4F2"))
	_jelly_blob(Vector3(-4.2, 0.42, 2.8), 0.8, 0.5, 0.72, Color("#B8E6D4"))
	# big teal sea-wave wall panel on back-left (enclosed room window art)
	var m_sea := _m(teal, {"emission": teal, "emission_energy": 0.25, "roughness": 0.45})
	var m_sea2 := _m(Color("#8FD8CE"), {"emission": Color("#8FD8CE"), "emission_energy": 0.2, "roughness": 0.5})
	MeshKit.soft_box(_dressing_root, Vector3(-2.9, 2.1, Z_MIN + 0.1), Vector3(2.6, 2.0, 0.16), m_sea, 0.5, Vector3.ZERO, 24, 12)
	MeshKit.soft_box(_dressing_root, Vector3(-2.9, 2.7, Z_MIN + 0.15), Vector3(2.2, 0.9, 0.12), m_sea2, 0.55, Vector3.ZERO, 22, 10)
	MeshKit.sphere(_dressing_root, Vector3(-2.9, 3.0, Z_MIN + 0.3), Vector3(0.9, 0.45, 0.2), _m(cream, {"roughness": 0.7}), Vector3.ZERO, false, 20)
	# giant boba cup with straw at the floor edge
	_boba_cup_prop(Vector3(3.9, 0.75, -4.5), 0.62, 1.5, boba, cream, teal)
	# kiwi slice mobile
	for k in 3:
		_kiwi_slice(Vector3(-3.8 + 0.9 * k, 8.3 - 0.2 * k, -4.2), 0.42 + 0.08 * k, kiwigreen, cream, 0)
	_paw_sign(Vector3(4.0, 6.7, Z_MIN + 0.07), 0.54, 0, cream, kiwigreen)

func _dress_honey() -> void:
	var honey := Color("#E3A22E")
	var amber := Color("#FFB45C")
	var comb := Color("#4F2712")
	var cream := Color("#FFF0C4")
	var glowc := Color("#F8EF3F")
	var m_wood := _m(Color("#B97A3C"), {"roughness": 0.56, "wood": true})
	# giant honeycomb blocks stacked at side edges
	for k in 4:
		_hex_stack(Vector3(-4.45, 0.45 + 0.42 * k, -2.2 + 0.3 * (k % 2)), 0.72 - 0.06 * k, honey.lerp(amber, 0.3 * (k % 2)))
	for k in 3:
		_hex_stack(Vector3(4.45, 0.45 + 0.42 * k, 1.0 - 0.3 * (k % 2)), 0.68 - 0.06 * k, honey.lerp(comb, 0.14 * k))
	# golden honey dome on the back-left shelf
	_shelf(-HALF_W + 0.34, 3.2, -2.8, 0, 2.6, m_wood, _m(Color("#8E5A2E"), {"roughness": 0.6}))
	_honey_dome(Vector3(-4.72, 3.55, -3.3), 0.7, honey, amber, cream)
	_honey_dome(Vector3(-4.72, 3.52, -2.0), 0.52, honey, amber, cream)
	# honeycomb wall panel on right + glow strip
	MeshKit.soft_box(_dressing_root, Vector3(4.65, 5.6, -2.4), Vector3(0.5, 3.4, 2.4), _m(amber.lerp(honey, 0.4), {"roughness": 0.45, "gloss": true}), 0.42, Vector3.ZERO, 22, 12)
	for r in 4:
		for c in 3:
			var p := Vector3(4.38 + 0.02 * (r % 2), 4.4 + 0.62 * float(r), -3.2 + 0.7 * float(c))
			MeshKit.cylinder(_dressing_root, p, 0.25, 0.1, _m(comb.lerp(honey, 0.32 + 0.12 * ((r + c) % 3)), {"roughness": 0.5, "gloss": true}), Vector3(0, 0, PI * 0.5), 0.25, 6)
	# glow strip along back-left wall base
	var m_glow := _m(glowc, {"emission": glowc, "emission_energy": 2.8, "roughness": 0.3})
	MeshKit.soft_box(_dressing_root, Vector3(-HALF_W + 0.16, 1.0, -1.0), Vector3(0.07, 0.1, 6.4), m_glow, 0.4, Vector3.ZERO, 8, 4, false)
	MeshKit.soft_box(_dressing_root, Vector3(-3.0, 8.7, Z_MIN + 0.1), Vector3(4.6, 0.1, 0.07), m_glow, 0.4, Vector3.ZERO, 8, 4, false)
	# bee jelly friends hanging / sitting at edges
	for k in 3:
		_bee_jelly_dec(Vector3(3.9 + 0.45 * k, 1.0 + 0.35 * (k % 2), 2.6 + 0.6 * k), 0.44, honey, comb, cream)
	_bee_jelly_dec(Vector3(-3.9, 0.75, 3.6), 0.5, honey, comb, cream)
	_honey_dipper_dec(Vector3(4.1, 2.4, -4.8), 1.8, Color("#D9A25C"), honey)
	_paw_sign(Vector3(4.0, 7.2, Z_MIN + 0.07), 0.56, 0, cream, comb)

func _dress_candy() -> void:
	var red := Color("#D81F35")
	var pink := Color("#F26A86")
	var mint := Color("#9FF0D8")
	var choc := Color("#6B2A2F")
	var cream := Color("#FFF4E8")
	var m_w := _m(Color("#E8B8C4"), {"roughness": 0.5, "wood": true})
	# giant lollipops and candy jars along side walls
	_lollipop(Vector3(-4.45, 0.0, 2.4), 1.9, 0.62, red, cream)
	_lollipop(Vector3(-4.7, 0.0, -2.0), 1.5, 0.48, pink.lerp(mint, 0.4), cream)
	_lollipop(Vector3(4.5, 0.0, -2.8), 1.7, 0.52, mint.lerp(red, 0.25), cream)
	# heart box wall display / shelf
	_shelf(HALF_W - 0.34, 3.4, -0.8, 1, 2.5, m_w, _m(Color("#B45A6E"), {"roughness": 0.55}))
	_big_heart_box(Vector3(4.72, 3.72, -1.5), 1.0, 0.36, red, choc, pink, cream)
	_jar(Vector3(4.72, 3.7, 0.0), 0.32, 0.62, [red, pink, mint, Color("#FFD35C")])
	_shelf(-HALF_W + 0.34, 4.6, -1.4, 0, 2.5, m_w, _m(Color("#B45A6E"), {"roughness": 0.55}))
	_jar(Vector3(-4.72, 4.9, -2.1), 0.36, 0.7, [Color("#FFD35C"), red, mint, pink])
	_jar(Vector3(-4.72, 4.9, -0.7), 0.3, 0.58, [pink, cream, choc, mint])
	# giant gummy cubes on floor edges
	_gummy_cube(Vector3(4.05, 0.42, 2.8), 0.8, mint.lerp(Color("#FFD35C"), 0.35))
	_gummy_cube(Vector3(3.75, 0.36, 3.65), 0.62, red.lerp(pink, 0.4))
	_gummy_cube(Vector3(-4.15, 0.38, -4.6), 0.7, pink.lerp(cream, 0.25))
	# candy cane swirl pillars near back wall
	for s in [-1, 1]:
		_candy_cane(Vector3(4.55 * s, 0.0, -5.6), 2.3, red, cream, 0.3 * s)
	# bunting flags in candy colours across back wall (upper, away from route)
	_bunting(Vector3(-4.6, 9.2, Z_MIN + 0.25), Vector3(4.6, 9.2, Z_MIN + 0.25), 9, [red, pink, mint, Color("#FFD35C"), cream])
	# big heart wall sign
	_heart_wall_sign(Vector3(-2.4, 2.4, Z_MIN + 0.09), 1.3, red, pink, cream)
	_paw_sign(Vector3(4.0, 6.9, Z_MIN + 0.07), 0.52, 0, cream, red)

func _dress_midnight() -> void:
	var copper := Color("#F08A4B")
	var cream := Color("#FFE7C2")
	var mint := Color("#7FD8C4")
	var dark := Color("#17142B")
	var purple := Color("#3D3563")
	var m_wood := _m(Color("#5A3A2E"), {"roughness": 0.55, "wood": true})
	var m_metal := _m(Color("#4B4660"), {"roughness": 0.35, "metallic": 0.6})
	# copper pot rack: pans hanging from a rail on the left wall
	for k in 3:
		var z := -2.6 + 0.9 * k
		MeshKit.cylinder(_dressing_root, Vector3(-4.78, 5.2, z), 0.52 - 0.06 * k, 0.14, _m(copper.lerp(cream, 0.15 * k), {"roughness": 0.32, "metallic": 0.55}), Vector3(0, 0, PI * 0.5), 0.52 - 0.06 * k, 28)
		MeshKit.cylinder(_dressing_root, Vector3(-4.78, 5.2, z), 0.4 - 0.04 * k, 0.16, _m(Color("#2A2538"), {"roughness": 0.5}), Vector3(0, 0, PI * 0.5), 0.4 - 0.04 * k, 28)
		MeshKit.cylinder(_dressing_root, Vector3(-4.84, 5.72, z), 0.07, 0.55, _m(Color("#D9A25C"), {"roughness": 0.35, "metallic": 0.5}), Vector3(0, 0, 0.2), 0.05, 14)
	MeshKit.soft_box(_dressing_root, Vector3(-4.86, 5.86, -1.7), Vector3(0.12, 0.12, 2.8), m_metal, 0.4, Vector3.ZERO, 12, 6)
	# wide counter / shelf on right wall with toaster + timer + toast
	_shelf(HALF_W - 0.42, 2.7, -1.6, 1, 3.2, m_wood, _m(Color("#3A261E"), {"roughness": 0.6}))
	_toaster_dec(Vector3(4.82, 3.12, -2.4), 0.85, 0.7, copper, cream, mint)
	_clock_dec(Vector3(4.84, 3.3, -0.7), 0.5, copper, cream)
	_jar(Vector3(4.82, 3.02, 0.1), 0.3, 0.55, [Color("#FFE7C2"), copper, Color("#C85A38")])
	# chopping board + ladle at floor edge
	MeshKit.soft_box(_dressing_root, Vector3(-4.22, 0.42, 2.6), Vector3(1.1, 0.16, 0.82), MeshKit.painted_wood(Color("#C58C58"), {"roughness": 0.55}), 0.42, Vector3(0, 0.2, 0), 22, 10)
	_ladle_dec(Vector3(-4.18, 1.35, 2.6), 1.5, copper, 0.4)
	# copper pots on floor back-right
	_stack_pots(Vector3(4.05, 0.0, -4.7), 1.0, copper, cream, purple)
	# warm copper strips + glow
	var m_glow := _m(copper, {"emission": copper, "emission_energy": 1.8, "roughness": 0.35})
	MeshKit.soft_box(_dressing_root, Vector3(-HALF_W + 0.15, 0.95, -1.2), Vector3(0.07, 0.09, 6.0), m_glow, 0.4, Vector3.ZERO, 8, 4, false)
	MeshKit.soft_box(_dressing_root, Vector3(HALF_W - 0.15, 0.95, -1.2), Vector3(0.07, 0.09, 6.0), m_glow, 0.4, Vector3.ZERO, 8, 4, false)
	# big warm window-panel on back-left (night sky with stars, original)
	MeshKit.soft_box(_dressing_root, Vector3(-2.7, 2.6, Z_MIN + 0.1), Vector3(2.8, 2.3, 0.14), _m(purple, {"roughness": 0.6}), 0.5, Vector3.ZERO, 24, 12)
	for k in 7:
		var sx := -3.8 + 0.4 * float(k)
		var sy := 2.1 + 0.42 * float(k % 4)
		MeshKit.sphere(_dressing_root, Vector3(sx, sy, Z_MIN + 0.22), Vector3(0.07, 0.07, 0.05), _m(cream, {"emission": cream, "emission_energy": 1.8}), Vector3.ZERO, false, 10)
	MeshKit.sphere(_dressing_root, Vector3(-1.9, 3.1, Z_MIN + 0.22), Vector3(0.42, 0.42, 0.12), _m(cream, {"emission": cream, "emission_energy": 1.3}), Vector3.ZERO, false, 22)
	_paw_sign(Vector3(3.9, 6.4, Z_MIN + 0.07), 0.56, 0, cream, copper)

func _dress_boiler() -> void:
	var violet := Color("#4A2291")
	var orange := Color("#FF8A2A")
	var glowc := Color("#FFD23F")
	var steel := Color("#6C7484")
	var cream := Color("#FFE1B0")
	var ember := Color("#FF6A3A")
	var m_iron := _m(Color("#3A3A4C"), {"roughness": 0.36, "metallic": 0.65})
	var m_steel := _m(steel, {"roughness": 0.34, "metallic": 0.7})
	var m_brass := _m(Color("#D99A4A"), {"roughness": 0.3, "metallic": 0.8})
	var m_hazard_y := _m(glowc, {"roughness": 0.5})
	var m_hazard_k := _m(Color("#221B2E"), {"roughness": 0.6})
	# hazard stripe trim along baseboards (yellow/black diagonal blocks)
	for side in [-1, 1]:
		for k in 14:
			var zz := -5.8 + 0.85 * float(k)
			MeshKit.soft_box(_dressing_root, Vector3((HALF_W - 0.19) * side, 0.85, zz), Vector3(0.06, 0.26, 0.44), m_hazard_y if k % 2 == 0 else m_hazard_k, 0.35, Vector3(0, 0, 0.5), 10, 5, false)
	# big boiler tanks against side walls
	_boiler_tank(Vector3(-4.6, 0.0, -2.6), 1.35, 3.4, Color("#3A3A4C"), Color("#6C7484"), Color("#D99A4A"), orange, cream)
	_boiler_tank(Vector3(4.6, 0.0, 1.4), 1.2, 3.0, Color("#3A3A4C"), Color("#6C7484"), Color("#D99A4A"), orange, cream)
	# pipe runs along walls and ceiling corners
	for k in 3:
		_pipe_run(Vector3(-HALF_W + 0.45, 5.4 + 0.4 * k, -5.6), Vector3(-HALF_W + 0.45, 5.4 + 0.4 * k, 5.8), 0.16 - 0.03 * k, m_steel if k % 2 == 0 else m_brass)
		_pipe_run(Vector3(HALF_W - 0.45, 6.2 + 0.4 * k, -5.8), Vector3(HALF_W - 0.45, 6.2 + 0.4 * k, 4.8), 0.15 - 0.03 * k, m_brass if k % 2 == 0 else m_steel)
	_pipe_run(Vector3(-5.0, 8.8, Z_MIN + 0.5), Vector3(5.0, 8.8, Z_MIN + 0.5), 0.2, m_steel)
	# gauges & valves on the back wall
	for k in 3:
		_gauge_dec(Vector3(-1.2 + 1.2 * float(k), 5.4 + 0.3 * (k % 2), Z_MIN + 0.22), 0.46, Color("#D99A4A"), cream, ember, 0.4 * k - 0.3)
	# glowing furnace grate on back-right (below exit)
	_furnace_grate(Vector3(4.1, 0.55, Z_MIN + 0.1), 1.9, 1.7, Color("#3A3A4C"), ember, orange, glowc)
	# ember neon strips along floor edges
	var m_glow := _m(glowc, {"emission": glowc, "emission_energy": 2.4, "roughness": 0.35})
	MeshKit.soft_box(_dressing_root, Vector3(-HALF_W + 0.15, 1.05, -1.0), Vector3(0.07, 0.1, 7.0), m_glow, 0.4, Vector3.ZERO, 8, 4, false)
	MeshKit.soft_box(_dressing_root, Vector3(HALF_W - 0.15, 1.05, -1.0), Vector3(0.07, 0.1, 7.0), m_glow, 0.4, Vector3.ZERO, 8, 4, false)
	# chain hoist / boiler tools on left wall
	for k in 3:
		MeshKit.torus(_dressing_root, Vector3(-4.9, 6.4, -0.6 + 0.5 * k), 0.14, 0.22, m_iron, Vector3(0.3, 0.2 * k, 0.2), false)
	_paw_sign(Vector3(-4.4, 7.4, Z_MIN + 0.08), 0.6, 0, Color("#2A1C3A"), ember)

# ---------------------------------------------------------------------------
# Dressing primitives
# ---------------------------------------------------------------------------

func _shelf(x: float, y: float, z: float, side: int, length: float, mat_a: Material, mat_b: Material) -> void:
	# side: 0 = left wall, 1 = right wall
	var dir := 1.0 if side == 0 else -1.0
	var plank := MeshKit.soft_box(_dressing_root, Vector3(x, y, z), Vector3(0.62, 0.16, length), mat_a, 0.42, Vector3.ZERO, 22, 10)
	# lip / back trim
	MeshKit.soft_box(_dressing_root, Vector3(x - dir * 0.32, y + 0.16, z), Vector3(0.12, 0.28, length), mat_b, 0.4, Vector3.ZERO, 16, 8)
	# brackets
	for bz in [-length * 0.38, length * 0.38]:
		MeshKit.soft_box(_dressing_root, Vector3(x - dir * 0.18, y - 0.26, z + bz), Vector3(0.42, 0.34, 0.14), mat_b, 0.42, Vector3(0, 0, 0.0), 14, 8)

func _toy_blocks(origin: Vector3, size: float, palette: Array, count: int, seed_val: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	for i in count:
		var c: Color = palette[(i + seed_val) % palette.size()]
		var s := size * rng.randf_range(0.82, 1.1)
		var pos := origin + Vector3(rng.randf_range(-0.22, 0.22), (s * 0.5) + (s * 0.92 if i >= count - 1 else 0.0), float(i) * 0.62 * (1.0 if origin.x < 0 else -1.0) * 0.0 + rng.randf_range(-0.48, 0.48))
		if i > 0:
			pos.z = origin.z + (float(i) - 0.5 * float(count - 1)) * 0.58
			pos.y = origin.y + (0.0 if i < count - 1 else s * 0.5)
		else:
			pos.z = origin.z - 0.28 * float(count - 1)
		var m := _m(c, {"roughness": 0.46, "specular": 0.48, "wood": false})
		MeshKit.soft_box(_dressing_root, Vector3(origin.x, pos.y, pos.z), Vector3(s, s, s), m, 0.38, Vector3(0, rng.randf_range(-0.3, 0.3), 0), 20, 10)
		# painted inset square on camera-facing face with a letter-like mark
		var m_in := _m(c.lerp(Color("#FFF4E0"), 0.22), {"roughness": 0.5})
		MeshKit.soft_box(_dressing_root, Vector3(origin.x + (0.2 if origin.x < 0 else -0.2), pos.y + 0.02, pos.z + s * 0.36), Vector3(s * 0.56, s * 0.56, 0.05), m_in, 0.36, Vector3(0, 0, 0), 14, 6, false)

func _jar(pos: Vector3, radius: float, height: float, fill_cols: Array) -> void:
	var glass := MeshKit.mat(Color("#FFF7EC"), {"roughness": 0.12, "specular": 0.7, "transparent": true, "alpha": 0.42})
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height * 0.5, 0), radius, height, glass, Vector3.ZERO, radius * 0.92, 22, false)
	MeshKit.torus(_dressing_root, pos + Vector3(0, height + 0.02, 0), radius * 0.74, radius * 1.02, _m(Color("#E8BC62"), {"roughness": 0.3, "metallic": 0.65}), Vector3.ZERO, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(pos.x * 100 + pos.z * 17 + pos.y * 7)
	for i in 7:
		var c: Color = fill_cols[i % fill_cols.size()]
		var a := rng.randf_range(0, TAU)
		var rr := rng.randf_range(0.0, radius * 0.55)
		MeshKit.sphere(_dressing_root, pos + Vector3(cos(a) * rr, rng.randf_range(0.08, height * 0.72), sin(a) * rr), Vector3(radius * 0.34, radius * 0.3, radius * 0.34), _m(c, {"roughness": 0.42, "specular": 0.5}), Vector3.ZERO, false, 14)

func _wood_rainbow(pos: Vector3, width: float, rainbow: Array, wall_side: int) -> void:
	# proper chunky wooden rainbow arches (half rings standing on their feet)
	for i in 7:
		var r_out := width * (1.0 - 0.105 * float(i))
		var r_in := r_out - width * 0.088
		var c: Color = rainbow[i % rainbow.size()]
		var m := MeshKit.painted_wood(c, {"roughness": 0.46, "specular": 0.48, "double_sided": true})
		MeshKit.arc(_dressing_root, pos + Vector3(0, 0, 0.07 * float(i)), r_in, r_out, 0.16, m, 0.0, PI, 28, Vector3.ZERO, true)
	if wall_side == 0:
		# little cloud feet at both ends
		for s in [-1, 1]:
			MeshKit.sphere(_dressing_root, pos + Vector3(s * width * 0.92, width * 0.1, 0.12), Vector3(width * 0.2, width * 0.16, width * 0.24), _m(Color("#FFF8EC"), {"roughness": 0.85}), Vector3.ZERO, false, 16)
			MeshKit.sphere(_dressing_root, pos + Vector3(s * width * 0.74, width * 0.06, 0.14), Vector3(width * 0.14, width * 0.11, width * 0.2), _m(Color("#FFF8EC"), {"roughness": 0.85}), Vector3.ZERO, false, 14)

func _toy_chest(pos: Vector3, w: float, h: float, d: float, wood: Color, wood_d: Color, accent: Color, cream: Color) -> void:
	MeshKit.soft_box(_dressing_root, pos, Vector3(w, h, d), _m(wood, {"roughness": 0.56, "wood": true}), 0.4, Vector3(0, 0.1, 0), 24, 12)
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, h * 0.62, 0), Vector3(w * 1.04, h * 0.42, d * 1.04), _m(wood_d, {"roughness": 0.55, "wood": true}), 0.48, Vector3(0, 0.12, 0), 24, 10)
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, h * 0.1, d * 0.51), Vector3(w * 0.78, h * 0.5, 0.07), _m(accent, {"roughness": 0.5}), 0.46, Vector3.ZERO, 18, 8)
	MeshKit.paw(_dressing_root, pos + Vector3(0, h * 0.12, d * 0.56), 0.36, _m(cream, {"roughness": 0.5}), Vector3(PI * 0.5, 0, 0))
	for s in [-1, 1]:
		MeshKit.soft_box(_dressing_root, pos + Vector3(s * w * 0.38, h * 0.56, d * 0.54), Vector3(0.14, 0.2, 0.06), _m(Color("#E8BC62"), {"roughness": 0.3, "metallic": 0.7}), 0.4, Vector3.ZERO, 12, 6, false)

func _giant_pencil(pos: Vector3, length: float, radius: float, body_col: Color, eraser_col: Color, rot: Vector3) -> void:
	var root := Node3D.new()
	_dressing_root.add_child(root)
	root.position = pos
	root.rotation = rot
	var m_body := _m(body_col, {"roughness": 0.5, "specular": 0.45})
	MeshKit.cylinder(root, Vector3(0, length * 0.5, 0), radius, length, m_body, Vector3.ZERO, radius, 6)
	MeshKit.cylinder(root, Vector3(0, length + 0.16, 0), radius, 0.34, _m(Color("#F2D9B8"), {"roughness": 0.7, "wood": true}), Vector3.ZERO, 0.015, 6)
	MeshKit.cylinder(root, Vector3(0, length + 0.24, 0), 0.015, 0.12, _m(Color("#3A2E2A"), {"roughness": 0.6}), Vector3.ZERO, 0.008, 8)
	MeshKit.cylinder(root, Vector3(0, -0.12, 0), radius * 1.04, 0.24, _m(Color("#E8BC62"), {"roughness": 0.35, "metallic": 0.6}), Vector3.ZERO, radius * 1.04, 18)
	MeshKit.cylinder(root, Vector3(0, -0.34, 0), radius * 0.95, 0.22, _m(eraser_col, {"roughness": 0.8}), Vector3.ZERO, radius * 0.95, 18)

func stack_discs(pos: Vector3, radii: Array, rainbow: Array, col_off: int) -> void:
	var y := 0.0
	for i in radii.size():
		var r: float = radii[i]
		var c: Color = rainbow[(i + col_off) % rainbow.size()]
		MeshKit.cylinder(_dressing_root, Vector3(pos.x, pos.y - 0.5 + y + 0.16, pos.z), r, 0.32, _m(c, {"roughness": 0.5, "specular": 0.4}), Vector3(0, 0.4 * float(i), 0), r, 28)
		MeshKit.torus(_dressing_root, Vector3(pos.x, pos.y - 0.5 + y + 0.325, pos.z), r * 0.72, r * 0.78, _m(Color("#FFF4E0"), {"roughness": 0.55}), Vector3(0, 0.4 * float(i), 0), false)
		y += 0.34

func _big_disc_side(pos: Vector3, radius: float, col_a: Color, col_b: Color) -> void:
	# decorative disc leaning on the wall
	MeshKit.cylinder(_dressing_root, pos, radius, 0.2, _m(col_a, {"roughness": 0.46, "specular": 0.46}), Vector3(0, 0, PI * 0.5), radius, 28)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0.11, 0, 0), radius * 0.9, 0.06, _m(col_b, {"roughness": 0.46, "specular": 0.46}), Vector3(0, 0, PI * 0.5), radius * 0.9, 28)
	MeshKit.torus(_dressing_root, pos + Vector3(0.14, 0, 0), radius * 0.5, radius * 0.56, _m(Color("#FFF4E0"), {"roughness": 0.55}), Vector3(0, 0, PI * 0.5), false)

func _star_wall(pos: Vector3, size: float, color: Color) -> void:
	MeshKit.star_crack(_dressing_root, pos, size, _m(color, {"roughness": 0.42, "emission": color, "emission_energy": 0.25}), Vector3(0, 0, PI * 0.5), 5, 7)

func _butter_stack(pos: Vector3, count: int, size: float, wrap: Color, cream: Color, butter: Color) -> void:
	var y := 0.0
	for i in count:
		var s := size * (1.0 - 0.06 * float(i))
		MeshKit.soft_box(_dressing_root, Vector3(pos.x, pos.y + y + s * 0.28, pos.z + 0.08 * float(i)), Vector3(s, s * 0.56, s * 0.74), _m(wrap.lerp(cream, 0.1 * float(i)), {"roughness": 0.82, "paper": true}), 0.44, Vector3(0, 0.15 * float(i), 0), 20, 10)
		MeshKit.soft_box(_dressing_root, Vector3(pos.x + (0.3 if pos.x < 0 else -0.3) + 0.02, pos.y + y + s * 0.28, pos.z), Vector3(0.08, s * 0.48, s * 0.66), _m(cream, {"roughness": 0.85}), 0.4, Vector3.ZERO, 12, 6, false)
		MeshKit.label(_dressing_root, "MELLOW", Vector3(pos.x + (0.32 if pos.x < 0 else -0.32), pos.y + y + s * 0.31, pos.z), 0.115, wrap.darkened(0.35), Vector3(0, PI * 0.5 * (1.0 if pos.x < 0 else -1.0), 0), 0, cream, true, true)
		y += s * 0.54

func _floor_butter_stack(pos: Vector3, count: int, wrap: Color, cream: Color, butter: Color) -> void:
	_butter_stack(Vector3(pos.x, 0.0, pos.z), count, 1.0, wrap, cream, butter)
	# crumpled paper at the base
	for i in 3:
		MeshKit.sphere(_dressing_root, pos + Vector3(-0.6 + 0.5 * float(i), 0.12, 0.62), Vector3(0.22, 0.14, 0.2), _m(cream.lerp(wrap, 0.2), {"roughness": 0.86}), Vector3(0, 0.6 * float(i), 0), false, 12)

func _rolling_pin_leaning(pos: Vector3, length: float, wood: Color, cream: Color, radius: float) -> void:
	var root := Node3D.new()
	_dressing_root.add_child(root)
	root.position = pos
	root.rotation = Vector3(0.18, 0, 0.34)
	MeshKit.cylinder(root, Vector3(0, length * 0.5, 0), radius, length, _m(wood, {"roughness": 0.52, "wood": true}), Vector3.ZERO, radius, 24)
	for s in [-1, 1]:
		MeshKit.cylinder(root, Vector3(0, s * (length * 0.5 + 0.28), 0), radius * 0.5, 0.56, _m(wood.darkened(0.12), {"roughness": 0.55}), Vector3.ZERO, radius * 0.5, 18)
		MeshKit.sphere(root, Vector3(0, s * (length * 0.5 + 0.58), 0), Vector3(radius * 0.62, radius * 0.62, radius * 0.62), _m(cream, {"roughness": 0.5}), Vector3.ZERO, false, 14)

func _giant_cookie(pos: Vector3, radius: float, base: Color, chip: Color) -> void:
	MeshKit.cylinder(_dressing_root, pos, radius, 0.24, _m(base, {"roughness": 0.82}), Vector3.ZERO, radius, 30)
	var rng := RandomNumberGenerator.new(); rng.seed = 42
	for i in 9:
		var a := rng.randf_range(0, TAU); var r := rng.randf_range(0.1, radius * 0.72)
		MeshKit.sphere(_dressing_root, pos + Vector3(cos(a) * r, 0.13 + rng.randf_range(0, 0.02), sin(a) * r), Vector3(0.085, 0.05, 0.085), _m(chip, {"roughness": 0.55}), Vector3.ZERO, false, 12)

func _key_stack(pos: Vector3, size: float, count: int, white: Color, navy: Color, side: int, tilt: float) -> void:
	var root := Node3D.new()
	_dressing_root.add_child(root)
	root.position = pos
	root.rotation = Vector3(0, 0, tilt + (PI * 0.5 if side == 0 else -PI * 0.5) * 0.0)
	var m_w := _m(white, {"roughness": 0.28, "specular": 0.6, "gloss": true})
	var m_n := _m(navy, {"roughness": 0.24, "specular": 0.6, "gloss": true})
	for i in count:
		var y := float(i) * size * 0.42
		var x := (float(i) - float(count - 1) * 0.5) * size * 0.72
		MeshKit.soft_box(_dressing_root, pos + Vector3(x * 0.38, y + size * 0.3, 0.3 * float(i % 2)), Vector3(size, size * 0.42, size * 1.9), m_w, 0.34, Vector3(0, 0, 0.08 * float(i % 2)), 22, 10)
		if i % 2 == 0:
			MeshKit.soft_box(_dressing_root, pos + Vector3(x * 0.38 + size * 0.2, y + size * 0.6, 0.34), Vector3(size * 0.44, size * 0.36, size * 1.2), m_n, 0.36, Vector3(0, 0, 0.08 * float(i % 2)), 18, 8)
	# side panel
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, size * 0.35 + float(count - 1) * size * 0.21, 0), Vector3(size * 0.34, tree_h(count, size), size * 2.1), m_n, 0.4, Vector3.ZERO, 18, 8)

func tree_h(count: int, size: float) -> float:
	return float(count) * size * 0.42 + 0.2

func _note(pos: Vector3, size: float, color: Color, _variant: int) -> void:
	var m := _m(color, {"roughness": 0.42, "emission": color, "emission_energy": 0.35})
	MeshKit.sphere(_dressing_root, pos, Vector3(size * 0.62, size * 0.46, size * 0.22), m, Vector3(0, 0, -0.35), false, 16)
	MeshKit.soft_box(_dressing_root, pos + Vector3(size * 0.52, size * 0.85, 0), Vector3(size * 0.16, size * 1.7, size * 0.16), m, 0.4, Vector3(0, 0, -0.05), 10, 6, false)
	MeshKit.soft_box(_dressing_root, pos + Vector3(size * 0.76, size * 1.6, 0), Vector3(size * 0.62, size * 0.2, size * 0.16), m, 0.45, Vector3(0, 0, -0.35), 10, 6, false)

func _metronome(pos: Vector3, height: float, navy: Color, white: Color, neon: Color) -> void:
	var root := Node3D.new()
	_dressing_root.add_child(root)
	root.position = pos
	var m_d := _m(navy, {"roughness": 0.36, "gloss": true})
	MeshKit.cylinder(root, Vector3(0, height * 0.5, 0), 0.62, height, m_d, Vector3(0, 0, 0), 0.16, 4)
	MeshKit.soft_box(root, Vector3(0, height * 0.82, 0), Vector3(0.28, height * 0.4, 0.1), _m(white, {"roughness": 0.4}), 0.4, Vector3(0, 0, 0.35), 12, 6)
	MeshKit.sphere(root, Vector3(0.08, height * 0.7, 0.17), Vector3(0.09, 0.09, 0.05), _m(neon, {"emission": neon, "emission_energy": 1.6}), Vector3.ZERO, false, 12)
	MeshKit.soft_box(root, Vector3(0, 0.08, 0), Vector3(1.0, 0.16, 0.9), _m(Color("#E8BC62"), {"roughness": 0.3, "metallic": 0.65}), 0.42, Vector3.ZERO, 18, 8)

func _giant_piano_bench(pos: Vector3, w: float, h: float, d: float, navy: Color, blue: Color) -> void:
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, h, 0), Vector3(w, 0.26, d), _m(blue.lerp(navy, 0.35), {"roughness": 0.42, "gloss": true}), 0.46, Vector3.ZERO, 22, 10)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			MeshKit.soft_box(_dressing_root, pos + Vector3(w * 0.38 * sx, h * 0.5, d * 0.32 * sz), Vector3(0.2, h, 0.2), _m(navy, {"roughness": 0.4, "gloss": true}), 0.42, Vector3.ZERO, 16, 8)
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, h + 0.2, 0), Vector3(w * 0.86, 0.12, d * 0.8), _m(Color("#FFF4E6"), {"roughness": 0.8}), 0.5, Vector3.ZERO, 22, 8)

func _kiwi_half(pos: Vector3, radius: float, height: float, flesh: Color) -> void:
	var brown := Color("#8A5A3A")
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height * 0.5, 0), radius, height, _m(brown, {"roughness": 0.9}), Vector3.ZERO, radius, 30)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height + 0.01, 0), radius * 0.92, 0.06, _m(flesh, {"roughness": 0.42, "specular": 0.55}), Vector3.ZERO, radius * 0.92, 30)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height + 0.04, 0), radius * 0.32, 0.04, _m(Color("#F4F0CC"), {"roughness": 0.5}), Vector3.ZERO, radius * 0.32, 20)
	for i in 14:
		var a := TAU * float(i) / 14.0
		MeshKit.sphere(_dressing_root, pos + Vector3(cos(a) * radius * 0.56, height + 0.055, sin(a) * radius * 0.56), Vector3(0.026, 0.016, 0.045), _m(Color("#2E2A20"), {"roughness": 0.5}), Vector3(0, -a, 0), false, 8)

func _kiwi_slice(pos: Vector3, radius: float, flesh: Color, cream: Color, rot: float) -> void:
	var root := Node3D.new()
	_dressing_root.add_child(root)
	root.position = pos
	root.rotation = Vector3(PI * 0.5, rot, 0)
	var m_skin := _m(Color("#8A5A3A"), {"roughness": 0.9})
	var m_flesh := _m(flesh, {"roughness": 0.42, "specular": 0.55})
	var m_core := _m(cream, {"roughness": 0.5})
	MeshKit.cylinder(root, Vector3.ZERO, radius, 0.16, m_skin, Vector3.ZERO, radius, 30)
	MeshKit.cylinder(root, Vector3(0, 0.085, 0), radius * 0.9, 0.03, m_flesh, Vector3.ZERO, radius * 0.9, 30, false)
	MeshKit.cylinder(root, Vector3(0, 0.1, 0), radius * 0.3, 0.025, m_core, Vector3.ZERO, radius * 0.3, 20, false)
	for i in 12:
		var a := TAU * float(i) / 12.0
		MeshKit.sphere(root, Vector3(cos(a) * radius * 0.55, 0.105, sin(a) * radius * 0.55), Vector3(0.024, 0.014, 0.04), _m(Color("#2E2A20"), {"roughness": 0.5}), Vector3(0, -a, 0), false, 8)

func _big_heart_box(pos: Vector3, size: float, depth: float, red: Color, choc: Color, pink: Color, cream: Color) -> void:
	var root := Node3D.new()
	_dressing_root.add_child(root)
	root.position = pos
	root.rotation = Vector3(-0.16, 0.0, 0.0)
	MeshKit.extrude(root, Vector3.ZERO, MeshKit.heart_points(size), depth, _m(red, {"roughness": 0.36, "specular": 0.55, "gloss": true}), Vector3.ZERO, true)
	MeshKit.extrude(root, Vector3(0, depth * 0.55, 0), MeshKit.heart_points(size * 0.84), depth * 0.55, _m(choc, {"roughness": 0.26, "specular": 0.62, "gloss": true}), Vector3.ZERO, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for k in 7:
		var a := TAU * float(k) / 7.0 + 0.2
		var rr := size * 0.27
		var p := Vector3(cos(a) * rr, depth * 0.92, sin(a) * rr * 0.82)
		MeshKit.extrude(root, p, MeshKit.heart_points(size * 0.2), 0.07, _m(pink.lerp(choc, 0.25 + 0.16 * float(k % 3)), {"roughness": 0.24, "specular": 0.62, "gloss": true}), Vector3(0, rng.randf_range(-0.4, 0.4), 0), false)
	# tiny foil edge
	MeshKit.torus(root, Vector3(0, depth * 0.28, 0), size * 0.42, size * 0.47, _m(cream, {"roughness": 0.3, "metallic": 0.35, "specular": 0.6}), Vector3.ZERO, false)

func _pearl_jar(pos: Vector3, radius: float, height: float, color: Color) -> void:
	var glass := MeshKit.mat(Color("#F4ECFF"), {"roughness": 0.1, "specular": 0.7, "transparent": true, "alpha": 0.32})
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height * 0.5, 0), radius, height, glass, Vector3.ZERO, radius, 24, false)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height + 0.06, 0), radius * 1.04, 0.14, _m(Color("#E8D8C8"), {"roughness": 0.5}), Vector3.ZERO, radius * 1.04, 24)
	var rng := RandomNumberGenerator.new(); rng.seed = int(pos.x * 13 + pos.z * 7)
	for i in 11:
		var a := rng.randf_range(0, TAU); var rr := rng.randf_range(0, radius * 0.58)
		MeshKit.sphere(_dressing_root, pos + Vector3(cos(a) * rr, rng.randf_range(0.14, height * 0.75), sin(a) * rr), Vector3(radius * 0.22, radius * 0.22, radius * 0.22), _m(color.darkened(0.1 * float(i % 3)), {"roughness": 0.2, "specular": 0.65, "gloss": true}), Vector3.ZERO, false, 12)

func _jelly_blob(pos: Vector3, radius: float, h: float, d: float, color: Color) -> void:
	var m := MeshKit.mat(color, {"roughness": 0.14, "specular": 0.7, "transparent": true, "alpha": 0.78, "emission": color, "emission_energy": 0.12})
	MeshKit.soft_box(_dressing_root, pos, Vector3(radius, h, d), m, 0.72, Vector3(0, 0.2, 0.1), 24, 12)
	MeshKit.sphere(_dressing_root, pos + Vector3(radius * 0.3, h * 0.42, 0.2), Vector3(radius * 0.22, h * 0.12, d * 0.2), MeshKit.mat(Color("#FFFFFF"), {"roughness": 0.1, "emission": Color("#FFFFFF"), "emission_energy": 0.4, "transparent": true, "alpha": 0.5}), Vector3.ZERO, false, 14)

func _boba_cup_prop(pos: Vector3, radius: float, height: float, boba: Color, cream: Color, straw: Color) -> void:
	var glass := MeshKit.mat(Color("#F6EEFF"), {"roughness": 0.08, "specular": 0.7, "transparent": true, "alpha": 0.36})
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height * 0.5, 0), radius, height, glass, Vector3.ZERO, radius * 1.12, 26, false)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height + 0.05, 0), radius * 1.18, 0.14, _m(cream, {"roughness": 0.5}), Vector3.ZERO, radius * 1.18, 26)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0.2, height + 0.52, 0.05), 0.11, 1.05, _m(straw, {"roughness": 0.45, "emission": straw, "emission_energy": 0.3}), Vector3(0, 0, -0.26), 0.11, 16)
	var rng := RandomNumberGenerator.new(); rng.seed = 77
	for i in 14:
		var a := rng.randf_range(0, TAU); var rr := rng.randf_range(0, radius * 0.62)
		MeshKit.sphere(_dressing_root, pos + Vector3(cos(a) * rr, rng.randf_range(0.14, height * 0.5), sin(a) * rr), Vector3(radius * 0.24, radius * 0.24, radius * 0.24), _m(boba.darkened(0.25 + 0.06 * float(i % 3)), {"roughness": 0.16, "specular": 0.7, "gloss": true}), Vector3.ZERO, false, 12)

func _hex_stack(pos: Vector3, radius: float, color: Color) -> void:
	MeshKit.cylinder(_dressing_root, pos, radius, radius * 0.9, _m(color, {"roughness": 0.4, "specular": 0.5, "gloss": true}), Vector3(0, 0.2, 0), radius, 6)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, radius * 0.47, 0), radius * 0.76, radius * 0.6, _m(Color("#FFE08A"), {"roughness": 0.36, "specular": 0.55, "gloss": true}), Vector3(0, 0.2, 0), radius * 0.76, 6)

func _honey_dome(pos: Vector3, radius: float, honey: Color, amber: Color, cream: Color) -> void:
	var m := MeshKit.glossy(honey, {"roughness": 0.1, "clearcoat": 0.85, "clearcoat_roughness": 0.08, "emission": amber, "emission_energy": 0.18})
	MeshKit.sphere(_dressing_root, pos + Vector3(0, radius * 0.86, 0), Vector3(radius, radius * 0.95, radius), m, Vector3.ZERO, true, 28)
	MeshKit.torus(_dressing_root, pos + Vector3(0, radius * 0.08, 0), radius * 0.8, radius * 1.04, _m(cream, {"roughness": 0.46}), Vector3.ZERO, false)
	MeshKit.sphere(_dressing_root, pos + Vector3(radius * 0.32, radius * 1.2, radius * 0.55), Vector3(radius * 0.18, radius * 0.12, radius * 0.14), MeshKit.mat(Color("#FFFFFF"), {"roughness": 0.1, "emission": Color("#FFFFFF"), "emission_energy": 0.5}), Vector3.ZERO, false, 14)

func _bee_jelly_dec(pos: Vector3, size: float, yellow: Color, dark: Color, cream: Color) -> void:
	var root := Node3D.new()
	_dressing_root.add_child(root)
	root.position = pos
	MeshKit.sphere(root, Vector3.ZERO, Vector3(size, size * 0.9, size * 0.94), _m(yellow.lerp(cream, 0.12), {"roughness": 0.55}), Vector3.ZERO, true, 20)
	for k in 2:
		MeshKit.torus(root, Vector3(0.12 * float(k - 1) + 0.02, 0, 0), size * 0.72, size * 0.98, _m(dark, {"roughness": 0.6}), Vector3(PI * 0.5, 0, 0), false)
	for s in [-1, 1]:
		var wing := MeshKit.sphere(root, Vector3(0.16 * s, size * 0.72, -0.1), Vector3(size * 0.55, size * 0.1, size * 0.34), MeshKit.mat(cream, {"roughness": 0.2, "transparent": true, "alpha": 0.62, "emission": cream, "emission_energy": 0.3}), Vector3(0, 0, 0.5 * s), false, 14)
		wing.name = "Wing"
	for s in [-1, 1]:
		MeshKit.sphere(root, Vector3(0.16 * s, -size * 0.05, size * 0.86), Vector3(0.08, 0.08, 0.07), _m(Color("#2A2228"), {"roughness": 0.2}), Vector3.ZERO, false, 10)
		MeshKit.sphere(root, Vector3(0.16 * s, -size * 0.03, size * 0.9), Vector3(0.03, 0.03, 0.02), _m(Color("#FFFFFF"), {"emission": Color("#FFFFFF"), "emission_energy": 0.5}), Vector3.ZERO, false, 8)
	# little smile / stinger
	MeshKit.cone(root, Vector3(0, -size * 0.56, -size * 0.1), 0.06, 0.005, 0.2, _m(dark, {"roughness": 0.6}), Vector3(PI, 0, 0), 8, false)

func _honey_dipper_dec(pos: Vector3, height: float, wood: Color, honey: Color) -> void:
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height * 0.5, 0), 0.12, height, _m(wood, {"roughness": 0.52, "wood": true}), Vector3(0, 0, 0.16), 0.09, 18)
	MeshKit.sphere(_dressing_root, pos + Vector3(0.02, height + 0.28, 0), Vector3(0.32, 0.3, 0.32), _m(wood, {"roughness": 0.52, "wood": true}), Vector3.ZERO, true, 22)
	for k in 3:
		MeshKit.torus(_dressing_root, pos + Vector3(0.02, height + 0.2 + 0.1 * float(k), 0), 0.24 + 0.02 * float(k), 0.32 + 0.02 * float(k), _m(honey, {"roughness": 0.14, "gloss": true, "emission": honey, "emission_energy": 0.2}), Vector3.ZERO, false)

func _lollipop(pos: Vector3, height: float, radius: float, swirl: Color, cream: Color) -> void:
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height * 0.42, 0), 0.075, height * 0.84, _m(Color("#FFF4E6"), {"roughness": 0.6}), Vector3(0, 0, 0.06), 0.075, 14)
	for k in 3:
		var c := swirl.lerp(cream, 0.28 * float(k)) if k % 2 == 0 else cream.lerp(swirl, 0.22)
		MeshKit.cylinder(_dressing_root, pos + Vector3(0, height * 0.86, 0.05 * float(k)), radius * (1.0 - 0.22 * float(k)), 0.13, _m(c, {"roughness": 0.34, "specular": 0.6, "gloss": true}), Vector3(0.12, 0, 0), radius * (1.0 - 0.22 * float(k)), 30)
	MeshKit.sphere(_dressing_root, pos + Vector3(-radius * 0.3, height * 0.86 + radius * 0.42, radius * 0.18), Vector3(radius * 0.22, radius * 0.12, radius * 0.16), MeshKit.mat(Color("#FFFFFF"), {"roughness": 0.1, "emission": Color("#FFFFFF"), "emission_energy": 0.6}), Vector3.ZERO, false, 14)

func _gummy_cube(pos: Vector3, size: float, color: Color) -> void:
	var m := MeshKit.mat(color, {"roughness": 0.18, "specular": 0.65, "clearcoat": 0.7, "transparent": true, "alpha": 0.82, "emission": color, "emission_energy": 0.14})
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, size * 0.42, 0), Vector3(size, size * 0.84, size), m, 0.6, Vector3(0, 0.28, 0), 22, 12)
	for k in 3:
		MeshKit.sphere(_dressing_root, pos + Vector3(-size * 0.22 + size * 0.22 * k, size * 0.58, size * 0.4), Vector3(0.055, 0.055, 0.03), _m(Color("#FFF8EC"), {"emission": Color("#FFF8EC"), "emission_energy": 0.5}), Vector3.ZERO, false, 10)

func _candy_cane(pos: Vector3, height: float, red: Color, cream: Color, tilt: float) -> void:
	var root := Node3D.new()
	_dressing_root.add_child(root)
	root.position = pos
	root.rotation.z = tilt
	for k in 9:
		MeshKit.cylinder(root, Vector3(0, 0.22 + 0.26 * float(k), 0), 0.115, 0.27, _m(red if k % 2 == 0 else cream, {"roughness": 0.34, "specular": 0.55, "gloss": true}), Vector3.ZERO, 0.115, 18)
	for k in 5:
		var a := PI * 0.5 - PI * float(k) / 4.0 * 0.85
		MeshKit.sphere(root, Vector3(0.26 * (1.0 - cos(a)), 2.62 + 0.26 * sin(a), 0), Vector3(0.13, 0.13, 0.13), _m(red if k % 2 == 0 else cream, {"roughness": 0.34, "specular": 0.55, "gloss": true}), Vector3.ZERO, false, 14)

func _bunting(a: Vector3, b: Vector3, count: int, cols: Array) -> void:
	for i in count:
		var t := (float(i) + 0.5) / float(count)
		var p := a.lerp(b, t) + Vector3(0, -0.32 * sin(t * PI), 0)
		MeshKit.soft_box(_dressing_root, p, Vector3(0.34, 0.4, 0.05), _m(cols[i % cols.size()], {"roughness": 0.7, "paper": true}), 0.5, Vector3(0, 0, 0.06 * (float(i % 3) - 1.0)), 12, 6, false)
		MeshKit.cylinder(_dressing_root, p + Vector3(0, 0.28, 0), 0.014, 0.16, _m(Color("#7A5A44"), {"roughness": 0.7}), Vector3.ZERO, 0.014, 6, false)

func _heart_wall_sign(pos: Vector3, size: float, red: Color, pink: Color, cream: Color) -> void:
	var root := Node3D.new()
	_dressing_root.add_child(root)
	root.position = pos
	root.basis = Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))
	MeshKit.heart_decal(root, Vector3(0, 0.06, 0), size, _m(pink.lerp(cream, 0.35), {"roughness": 0.55}), Vector3(0, 0, 0), 0.12)
	MeshKit.heart_decal(root, Vector3(0, 0.11, 0), size * 0.72, _m(red, {"roughness": 0.42, "specular": 0.5}), Vector3(0, 0, 0), 0.1)
	MeshKit.paw(root, Vector3(0, 0.18, 0.03), size * 0.5, _m(cream, {"roughness": 0.5}), Vector3(PI * 0.5, 0, 0))

func _toaster_dec(pos: Vector3, w: float, h: float, copper: Color, cream: Color, mint: Color) -> void:
	var m_body := _m(cream.lerp(copper, 0.25), {"roughness": 0.34, "metallic": 0.35, "specular": 0.65})
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, h * 0.5, 0), Vector3(w, h, w * 0.8), m_body, 0.45, Vector3.ZERO, 22, 12)
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, h * 0.98, 0), Vector3(w * 0.84, 0.08, w * 0.62), _m(Color("#3A2E2A"), {"roughness": 0.6}), 0.4, Vector3.ZERO, 16, 6, false)
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, h * 1.1, 0), Vector3(w * 0.6, 0.36, w * 0.38), _m(Color("#E8B65A"), {"roughness": 0.55}), 0.45, Vector3(0, 0.15, 0), 16, 8)
	MeshKit.cylinder(_dressing_root, pos + Vector3(-w * 0.32, h * 0.52, w * 0.42), 0.18, 0.1, _m(copper, {"roughness": 0.3, "metallic": 0.7}), Vector3(PI * 0.5, 0, 0), 0.18, 20)

func _clock_dec(pos: Vector3, radius: float, copper: Color, cream: Color) -> void:
	MeshKit.cylinder(_dressing_root, pos, radius, 0.16, _m(copper, {"roughness": 0.3, "metallic": 0.65}), Vector3(0, 0, PI * 0.5), radius, 28)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0.1, 0, 0), radius * 0.8, 0.06, _m(cream, {"roughness": 0.5}), Vector3(0, 0, PI * 0.5), radius * 0.8, 28)
	MeshKit.soft_box(_dressing_root, pos + Vector3(0.15, radius * 0.18, 0), Vector3(0.04, radius * 0.6, 0.06), _m(Color("#2A2228"), {"roughness": 0.5}), 0.4, Vector3(0.4, 0, 0), 8, 4, false)
	MeshKit.soft_box(_dressing_root, pos + Vector3(0.15, radius * 0.05, radius * 0.16), Vector3(0.04, radius * 0.46, 0.06), _m(Color("#2A2228"), {"roughness": 0.5}), 0.4, Vector3(-0.9, 0, 0), 8, 4, false)

func _ladle_dec(pos: Vector3, height: float, copper: Color, tilt: float) -> void:
	var root := Node3D.new()
	_dressing_root.add_child(root)
	root.position = pos
	root.rotation.z = tilt
	MeshKit.cylinder(root, Vector3(0, height * 0.5, 0), 0.07, height, _m(copper, {"roughness": 0.3, "metallic": 0.7}), Vector3.ZERO, 0.07, 16)
	MeshKit.sphere(root, Vector3(0, 0.04, 0), Vector3(0.28, 0.16, 0.24), _m(copper, {"roughness": 0.3, "metallic": 0.7}), Vector3.ZERO, true, 20)
	MeshKit.sphere(root, Vector3(0, 0.11, 0), Vector3(0.22, 0.07, 0.18), _m(Color("#FFE7C2"), {"roughness": 0.5}), Vector3.ZERO, false, 18)

func _stack_pots(pos: Vector3, radius: float, copper: Color, cream: Color, purple: Color) -> void:
	for k in 3:
		var r := radius * (1.0 - 0.16 * float(k))
		MeshKit.cylinder(_dressing_root, pos + Vector3(0, 0.25 + 0.4 * float(k), 0), r, 0.36, _m(copper.lerp(cream, 0.12 * float(k)), {"roughness": 0.32, "metallic": 0.6}), Vector3.ZERO, r * 1.06, 26)
		MeshKit.torus(_dressing_root, pos + Vector3(0, 0.45 + 0.4 * float(k), 0), r * 0.94, r * 1.08, _m(purple.lerp(copper, 0.4), {"roughness": 0.35, "metallic": 0.5}), Vector3.ZERO, false)

func _boiler_tank(pos: Vector3, radius: float, height: float, iron: Color, steel: Color, brass: Color, orange: Color, cream: Color) -> void:
	var m_i := _m(iron, {"roughness": 0.36, "metallic": 0.65})
	var m_s := _m(steel, {"roughness": 0.32, "metallic": 0.7})
	var m_b := _m(brass, {"roughness": 0.28, "metallic": 0.8})
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, height * 0.5, 0), radius, height, m_i, Vector3.ZERO, radius, 30)
	MeshKit.sphere(_dressing_root, pos + Vector3(0, height, 0), Vector3(radius, radius * 0.55, radius), m_s, Vector3.ZERO, true, 28)
	for k in 4:
		MeshKit.torus(_dressing_root, pos + Vector3(0, 0.3 + height * 0.25 * float(k), 0), radius * 0.98, radius * 1.06, m_b, Vector3.ZERO, false)
	for k in 8:
		var a := TAU * float(k) / 8.0
		MeshKit.sphere(_dressing_root, pos + Vector3(cos(a) * radius * 0.99, 0.3, sin(a) * radius * 0.99), Vector3(0.06, 0.06, 0.06), m_b, Vector3.ZERO, false, 10)
	# gauge + glowing window
	_gauge_dec(pos + Vector3(0, height * 0.62, radius + 0.03), 0.42, Color("#D99A4A"), cream, orange, 0.3)
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, height * 0.82, radius * 0.72), Vector3(0.5, 0.36, 0.1), _m(orange, {"emission": orange, "emission_energy": 1.8, "roughness": 0.4}), 0.45, Vector3.ZERO, 14, 8, false)

func _pipe_run(a: Vector3, b: Vector3, radius: float, mat: Material) -> void:
	var mid := (a + b) * 0.5
	var dir := b - a
	var length := dir.length()
	var node := MeshKit.cylinder(_dressing_root, mid, radius, length, mat, Vector3.ZERO, radius, 18)
	# orient cylinder Y axis along dir
	var up := dir.normalized()
	var axis := Vector3.UP.cross(up)
	if axis.length() > 0.001:
		node.basis = Basis(axis.normalized(), Vector3.UP.angle_to(up)) * Basis.IDENTITY
	# flanges
	for t in [0.12, 0.5, 0.88]:
		var p := a.lerp(b, t)
		MeshKit.torus(_dressing_root, p, radius * 1.02, radius * 1.3, mat, Vector3.ZERO, false)

func _gauge_dec(pos: Vector3, radius: float, brass: Color, cream: Color, needle_col: Color, needle_ang: float) -> void:
	MeshKit.torus(_dressing_root, pos, radius * 0.72, radius, _m(brass, {"roughness": 0.28, "metallic": 0.8}), Vector3(PI * 0.5, 0, 0), false)
	MeshKit.cylinder(_dressing_root, pos + Vector3(0, 0, -0.02), radius * 0.74, 0.08, _m(cream, {"roughness": 0.55}), Vector3(PI * 0.5, 0, 0), radius * 0.74, 24, false)
	MeshKit.soft_box(_dressing_root, pos + Vector3(sin(needle_ang) * radius * 0.3, cos(needle_ang) * radius * 0.3, 0.04), Vector3(radius * 0.07, radius * 0.6, 0.04), _m(needle_col, {"roughness": 0.4}), 0.4, Vector3(0, 0, -needle_ang), 8, 4, false)
	MeshKit.sphere(_dressing_root, pos + Vector3(0, 0, 0.06), Vector3(radius * 0.1, radius * 0.1, 0.05), _m(brass, {"roughness": 0.28, "metallic": 0.8}), Vector3.ZERO, false, 10)

func _furnace_grate(pos: Vector3, w: float, h: float, iron: Color, ember: Color, orange: Color, glowc: Color) -> void:
	var m_i := _m(iron, {"roughness": 0.4, "metallic": 0.6})
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, h * 0.5, 0), Vector3(w, h, 0.36), m_i, 0.38, Vector3.ZERO, 22, 12)
	MeshKit.soft_box(_dressing_root, pos + Vector3(0, h * 0.46, 0.2), Vector3(w * 0.78, h * 0.62, 0.14), _m(ember, {"emission": orange, "emission_energy": 2.0, "roughness": 0.45}), 0.42, Vector3.ZERO, 20, 10, false)
	for k in 5:
		MeshKit.soft_box(_dressing_root, pos + Vector3(0, h * 0.2 + h * 0.13 * float(k), 0.26), Vector3(w * 0.84, 0.07, 0.08), m_i, 0.45, Vector3.ZERO, 10, 4, false)
	for k in 4:
		MeshKit.cylinder(_dressing_root, pos + Vector3(-w * 0.35 + w * 0.23 * float(k), h * 0.9, 0.2), 0.08, 0.16, _m(glowc, {"emission": glowc, "emission_energy": 2.8}), Vector3(0, 0, PI * 0.5), 0.08, 12, false)

func _process(delta: float) -> void:
	_t += delta
	if cat_fill and not Settings.is_reduced_effects():
		cat_fill.light_energy = (0.32 if float(theme.get("ambient_energy", 0.65)) > 0.55 else 0.8) + 0.03 * sin(_t * 1.8)
