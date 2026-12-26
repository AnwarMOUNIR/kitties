class_name TowerShaft
extends Node3D
## Fourth-pass endless tower backdrop (lead-owned; GameplayWorld duck-types this file).
## Streams themed checker bands around the perimeter climb so the tower never ends and
## no loading screen/fade/hand-off is ever needed. One persistent global environment +
## key light + cat fill; theme colours crossfade on theme change (no blank frame).
## API: setup(); add_band(ordinal, section_idx, theme_id, height) -> Node3D;
##      has_band(ordinal); remove_band(ordinal); live_band_count();
##      set_theme(theme_id, instant=false); update_fill(cat_pos).

const HALF_W := 5.5
const Z_MIN := -7.0
const Z_MAX := 6.9
const Z_C := -0.05
const DEPTH := 13.9
const WIDTH := 11.0
const WALL_T := 0.12

var _bands: Dictionary = {}
var _theme_cache: Dictionary = {}
var _solids: Dictionary = {}
var _env: Environment
var _world_env: WorldEnvironment
var _sun: DirectionalLight3D
var _fill: OmniLight3D
var _cur_theme := ""
var _theme_tw: Tween

func setup() -> void:
	if _env != null:
		return
	name = "TowerShaft"
	_build_environment()
	_build_lights()

func live_band_count() -> int:
	return _bands.size()

func has_band(ordinal: int) -> bool:
	return _bands.has(ordinal)

func remove_band(ordinal: int) -> void:
	if not _bands.has(ordinal):
		return
	var b = _bands[ordinal]
	_bands.erase(ordinal)
	if b != null and is_instance_valid(b):
		b.queue_free()

# ---------------------------------------------------------------------------
# Global environment + lights
# ---------------------------------------------------------------------------

func _build_environment() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color("#E8B989")
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color("#FFEACF")
	_env.ambient_light_energy = 0.68
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 0.9
	_env.tonemap_white = 5.0
	_env.glow_enabled = true
	_env.glow_intensity = 0.3
	_env.glow_strength = 0.95
	_env.glow_bloom = 0.03
	_env.glow_hdr_threshold = 1.14
	_env.glow_hdr_scale = 1.35
	_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	_env.ssao_enabled = true
	_env.ssao_radius = 0.9
	_env.ssao_intensity = 1.75
	_env.ssao_power = 1.4
	_env.ssao_detail = 0.5
	_env.ssao_light_affect = 0.12
	_env.adjustment_enabled = true
	_env.adjustment_brightness = 1.0
	_env.adjustment_contrast = 1.08
	_env.adjustment_saturation = 1.1
	_env.fog_enabled = true
	_env.fog_light_color = Color("#F7E7D2")
	_env.fog_density = 0.0022
	_world_env = WorldEnvironment.new()
	_world_env.name = "TowerEnvironment"
	_world_env.environment = _env
	add_child(_world_env)

func _build_lights() -> void:
	_sun = DirectionalLight3D.new()
	_sun.name = "TowerKeyLight"
	_sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	_sun.light_color = Color("#FFF2DE")
	_sun.light_energy = 1.32
	_sun.shadow_enabled = true
	_sun.shadow_opacity = 0.84
	_sun.shadow_blur = 1.6
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_max_distance = 30.0
	_sun.directional_shadow_split_1 = 0.28
	_sun.directional_shadow_fade_start = 0.9
	_sun.directional_shadow_blend_splits = true
	_sun.shadow_bias = 0.035
	_sun.shadow_normal_bias = 1.3
	_sun.light_specular = 0.5
	add_child(_sun)
	_fill = OmniLight3D.new()
	_fill.name = "TowerCatFill"
	_fill.light_color = Color("#FFF2DE")
	_fill.light_energy = 0.62
	_fill.omni_range = 8.0
	_fill.omni_attenuation = 1.5
	_fill.shadow_enabled = false
	_fill.position = Vector3(0.0, 3.0, 1.5)
	add_child(_fill)

func update_fill(cat_pos: Vector3) -> void:
	if _fill != null and is_instance_valid(_fill):
		var target := cat_pos + Vector3(0.6, 2.9, 1.4)
		_fill.position = _fill.position.lerp(target, 0.14)

func set_theme(theme_id: String, instant: bool = false) -> void:
	if _env == null:
		setup()
	var th: Dictionary = Catalog.theme(theme_id)
	if th.is_empty():
		return
	var bg := Color(str(th.get("wall_b", "#EFBD8C"))).darkened(0.24)
	var amb := Color(str(th.get("ambient_color", "#FFEACF")))
	var amb_e := float(th.get("ambient_energy", 0.66))
	var sun_c := Color(str(th.get("light_color", "#FFF2DE")))
	var sun_e := float(th.get("key_energy", 1.34))
	var fill_c := Color(str(th.get("glow", "#FFF3C4"))).lerp(sun_c, 0.45)
	var fill_e := 0.62 if amb_e > 0.62 else 0.82
	var pitch := float(th.get("light_pitch", -50.0))
	var yaw := float(th.get("light_yaw", -30.0))
	if _theme_tw != null and _theme_tw.is_valid():
		_theme_tw.kill()
	if instant or _cur_theme == "":
		_env.background_color = bg
		_env.ambient_light_color = amb
		_env.ambient_light_energy = amb_e
		_env.fog_light_color = Color(str(th.get("wall_b", "#EFBD8C"))).lerp(Color.WHITE, 0.55)
		_sun.light_color = sun_c
		_sun.light_energy = sun_e
		_sun.rotation_degrees = Vector3(pitch, yaw, 0.0)
		_fill.light_color = fill_c
		_fill.light_energy = fill_e
		_cur_theme = theme_id
		return
	# Smooth palette crossfade over ~0.9 s; never blocks input or blanks the frame.
	_theme_tw = create_tween().set_parallel(true)
	_theme_tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_theme_tw.tween_property(_env, "background_color", bg, 0.9)
	_theme_tw.tween_property(_env, "ambient_light_color", amb, 0.9)
	_theme_tw.tween_property(_env, "ambient_light_energy", amb_e, 0.9)
	_theme_tw.tween_property(_env, "fog_light_color", Color(str(th.get("wall_b", "#EFBD8C"))).lerp(Color.WHITE, 0.55), 0.9)
	_theme_tw.tween_property(_sun, "light_color", sun_c, 0.9)
	_theme_tw.tween_property(_sun, "light_energy", sun_e, 0.9)
	_theme_tw.tween_property(_sun, "rotation_degrees", Vector3(pitch, yaw, 0.0), 0.9)
	_theme_tw.tween_property(_fill, "light_color", fill_c, 0.9)
	_theme_tw.tween_property(_fill, "light_energy", fill_e, 0.9)
	_cur_theme = theme_id

# ---------------------------------------------------------------------------
# Shared materials (cached once per theme / role; bands freed but materials reused)
# ---------------------------------------------------------------------------

func _theme_mats(theme_id: String) -> Dictionary:
	if _theme_cache.has(theme_id):
		return _theme_cache[theme_id]
	var th: Dictionary = Catalog.theme(theme_id)
	var wall_mat := ShaderMaterial.new()
	wall_mat.shader = load("res://game/rooms/checker.gdshader")
	wall_mat.set_shader_parameter("color_a", Color(str(th.get("wall_a", "#F6D8A8"))))
	wall_mat.set_shader_parameter("color_b", Color(str(th.get("wall_b", "#EFBD8C"))))
	wall_mat.set_shader_parameter("grout_color", Color(str(th.get("trim", "#FFEBC6"))))
	wall_mat.set_shader_parameter("tile_size", 0.55)
	wall_mat.set_shader_parameter("grout_width", 0.034)
	wall_mat.set_shader_parameter("grout_strength", 0.38)
	wall_mat.set_shader_parameter("roughness", 0.87)
	wall_mat.set_shader_parameter("grain_strength", 0.04)
	wall_mat.set_shader_parameter("tile_variation", 0.03)
	wall_mat.set_shader_parameter("checker_offset", 0.0)
	wall_mat.set_shader_parameter("sheen", 0.0)
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = load("res://game/rooms/checker.gdshader")
	floor_mat.set_shader_parameter("color_a", Color(str(th.get("floor_a", "#F8E3BE"))))
	floor_mat.set_shader_parameter("color_b", Color(str(th.get("floor_b", "#F1C99B"))))
	floor_mat.set_shader_parameter("grout_color", Color(str(th.get("trim", "#FFEBC6"))).darkened(0.08))
	floor_mat.set_shader_parameter("tile_size", 0.55)
	floor_mat.set_shader_parameter("grout_width", 0.032)
	floor_mat.set_shader_parameter("grout_strength", 0.42)
	floor_mat.set_shader_parameter("roughness", 0.66)
	floor_mat.set_shader_parameter("grain_strength", 0.05)
	floor_mat.set_shader_parameter("tile_variation", 0.04)
	floor_mat.set_shader_parameter("checker_offset", 0.37)
	floor_mat.set_shader_parameter("sheen", 0.55)
	var cols := {
		"trim": Color(str(th.get("trim", "#FFEBC6"))),
		"cream": Color(str(th.get("cream", "#FFF7EA"))),
		"dark": Color(str(th.get("dark", "#4A2A22"))),
		"accent": Color(str(th.get("accent", "#D94A3B"))),
		"accent2": Color(str(th.get("accent2", "#F2A65A"))),
		"glow": Color(str(th.get("glow", "#FFE9A8"))),
		"blue": Color(str(th.get("blue", "#4FA8D8"))),
		"violet": Color(str(th.get("violet", "#8F5BE8"))),
		"steel": Color(str(th.get("steel", "#9AA4B2"))),
		"wall_a": Color(str(th.get("wall_a", "#F6D8A8"))),
		"wall_b": Color(str(th.get("wall_b", "#EFBD8C"))),
	}
	var tm := {"wall": wall_mat, "floor": floor_mat, "c": cols, "theme": theme_id}
	_theme_cache[theme_id] = tm
	return tm

func _solid(tm: Dictionary, role: String, kind: String = "paper", opts: Dictionary = {}) -> StandardMaterial3D:
	var key := "%s|%s|%s|%s" % [tm["theme"], role, kind, JSON.stringify(opts)]
	if _solids.has(key):
		return _solids[key]
	var raw = tm["c"].get(role, tm["c"].get("trim", Color("#FFF0D8")))
	var c: Color = raw if raw is Color else Color(str(raw))
	var m: StandardMaterial3D
	match kind:
		"glossy":
			m = MeshKit.glossy(c, opts)
		"painted":
			m = MeshKit.painted_wood(c, opts)
		"emissive":
			var o := {"roughness": 0.35, "emission": c, "emission_energy": float(opts.get("energy", 1.6))}
			m = MeshKit.mat(c, o)
		_:
			m = MeshKit.paper(c, opts)
	_solids[key] = m
	return m

func _mixcolor(a: Color, b: Color, t: float) -> Color:
	return a.lerp(b, clampf(t, 0.0, 1.0))

# ---------------------------------------------------------------------------
# Bands
# ---------------------------------------------------------------------------

func add_band(ordinal: int, section_idx: int, theme_id: String, height: float = 6.5) -> Node3D:
	if _bands.has(ordinal):
		return _bands[ordinal]
	if _env == null:
		setup()
	var tm := _theme_mats(theme_id)
	var band := Node3D.new()
	band.name = "TowerBand_%02d" % ordinal
	band.position = Vector3(0.0, float(ordinal) * height, 0.0)
	band.set_meta("theme_id", theme_id)
	band.set_meta("section_idx", section_idx)
	add_child(band)
	_walls(band, tm, height)
	# Perimeter pass-through wall ledges removed per playtest so platforms can use the space closer to the walls.
	_wainscot(band, tm, height)
	_frieze(band, tm, height)
	_panels_and_motifs(band, tm, theme_id, ordinal, height, section_idx)
	_bands[ordinal] = band
	return band

func _wall_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _walls(band: Node3D, tm: Dictionary, height: float) -> void:
	var wm: Material = tm["wall"]
	# Four thick checker walls; inner faces exactly at x=±5.5, z=-7.0 / +6.9.
	_wall_box(band, Vector3(-HALF_W - WALL_T * 0.5, height * 0.5, Z_C), Vector3(WALL_T, height, DEPTH + WALL_T * 2.0), wm)
	_wall_box(band, Vector3(HALF_W + WALL_T * 0.5, height * 0.5, Z_C), Vector3(WALL_T, height, DEPTH + WALL_T * 2.0), wm)
	_wall_box(band, Vector3(0.0, height * 0.5, Z_MIN - WALL_T * 0.5), Vector3(WIDTH, height, WALL_T), wm)
	_wall_box(band, Vector3(0.0, height * 0.5, Z_MAX + WALL_T * 0.5), Vector3(WIDTH, height, WALL_T), wm)

func _ledge(band: Node3D, tm: Dictionary) -> void:
	# Open-centre floor rim: perimeter ledge 0.95 m wide at the band base; the centre
	# stays open so lava/rising tower keep reading as a shaft (no opaque lid).
	var fm: Material = tm["floor"]
	var ring_w := 0.95
	# back / front strips span full width
	_wall_box(band, Vector3(0.0, -0.02, Z_MIN + ring_w * 0.5), Vector3(WIDTH, 0.08, ring_w), fm)
	_wall_box(band, Vector3(0.0, -0.02, Z_MAX - ring_w * 0.5), Vector3(WIDTH, 0.08, ring_w), fm)
	# left / right strips between them
	var inner_z := DEPTH - 2.0 * ring_w
	_wall_box(band, Vector3(-HALF_W + ring_w * 0.5, -0.02, Z_C), Vector3(ring_w, 0.08, inner_z), fm)
	_wall_box(band, Vector3(HALF_W - ring_w * 0.5, -0.02, Z_C), Vector3(ring_w, 0.08, inner_z), fm)
	# Inner lip trim (thin cream rail around the open centre) for a finished floor edge.
	var lip: Material = _solid(tm, "trim", "paper")
	_wall_box(band, Vector3(0.0, 0.015, Z_MIN + ring_w - 0.045), Vector3(WIDTH - 0.18, 0.06, 0.09), lip)
	_wall_box(band, Vector3(0.0, 0.015, Z_MAX - ring_w + 0.045), Vector3(WIDTH - 0.18, 0.06, 0.09), lip)
	_wall_box(band, Vector3(-HALF_W + ring_w - 0.045, 0.015, Z_C), Vector3(0.09, 0.06, inner_z - 0.18), lip)
	_wall_box(band, Vector3(HALF_W - ring_w + 0.045, 0.015, Z_C), Vector3(0.09, 0.06, inner_z - 0.18), lip)

func _wainscot(band: Node3D, tm: Dictionary, height: float) -> void:
	# Cream baseboard + mid rail + crown rail inside all four walls.
	var base_m: Material = _solid(tm, "cream", "paper")
	var rail_m: Material = _solid(tm, "trim", "painted")
	for sx in [-1.0, 1.0]:
		var bx: float = float(sx) * (HALF_W - 0.055)
		_wall_box(band, Vector3(bx, 0.17, Z_C), Vector3(0.11, 0.26, DEPTH - 0.04), base_m)
		_wall_box(band, Vector3(bx - float(sx) * 0.005, 1.08, Z_C), Vector3(0.12, 0.10, DEPTH - 0.04), rail_m)
		_wall_box(band, Vector3(bx, height - 0.17, Z_C), Vector3(0.13, 0.26, DEPTH - 0.04), base_m)
	for sz in [-1.0, 1.0]:
		var bz: float = (Z_MIN + 0.055) if float(sz) < 0.0 else (Z_MAX - 0.055)
		_wall_box(band, Vector3(0.0, 0.17, bz), Vector3(WIDTH - 0.04, 0.26, 0.11), base_m)
		_wall_box(band, Vector3(0.0, 1.08, bz + float(sz) * 0.005), Vector3(WIDTH - 0.04, 0.10, 0.12), rail_m)
		_wall_box(band, Vector3(0.0, height - 0.17, bz), Vector3(WIDTH - 0.04, 0.26, 0.13), base_m)
	# Soft wainscot band between baseboard and mid rail: tinted strips just proud of wall.
	var c: Color = _mixcolor(tm["c"]["wall_a"], tm["c"]["trim"], 0.35).darkened(0.04)
	var m := MeshKit.paper(c, {"roughness": 0.9})
	for side in [-1.0, 1.0]:
		_wall_box(band, Vector3(float(side) * (HALF_W - 0.028), 0.64, Z_C), Vector3(0.045, 0.68, DEPTH - 0.22), m)
		_wall_box(band, Vector3(0.0, 0.64, (Z_MIN + 0.028) if float(side) < 0.0 else (Z_MAX - 0.028)), Vector3(WIDTH - 0.22, 0.68, 0.045), m)

func _frieze(band: Node3D, tm: Dictionary, height: float) -> void:
	# Cozy string of warm glow beads under the crown rail — shared motif across themes.
	var glow_c: Color = tm["c"]["glow"]
	var m := _glow_mat(tm, glow_c)
	var y := height - 0.46
	for wall in [0, 1, 2, 3]:
		var half_len := 6.55 if wall in [0, 2] else 5.05
		var n := 8 if wall in [0, 2] else 6
		for i in n:
			var lat := lerpf(-half_len, half_len, (float(i) + 0.5) / float(n))
			var p := _wall_point(wall, lat, y, 0.07)
			MeshKit.sphere(band, p, Vector3(0.062, 0.068, 0.05), m, Vector3.ZERO, false, 8)
		# thin dark wire sagging under the beads
		var wire_m: Material = _solid(tm, "dark", "paper")
		_wall_box(band, _wall_point(wall, 0.0, y + 0.085, 0.045), Vector3(half_len * 2.0 + 0.2, 0.018, 0.018) if wall in [1, 3] else Vector3(0.018, 0.018, half_len * 2.0 + 0.2), wire_m)

func _glow_mat(tm: Dictionary, c: Color) -> StandardMaterial3D:
	var key := "%s|glowbead|%s" % [tm["theme"], c.to_html()]
	if _solids.has(key):
		return _solids[key]
	var m := MeshKit.mat(c, {"roughness": 0.32, "emission": c, "emission_energy": 1.7})
	_solids[key] = m
	return m

# wall ids: 0 left (x=-5.5, faces +X), 1 back (z=-7, faces +Z), 2 right (x=+5.5, faces -X), 3 front (z=+6.9, faces -Z)
func _wall_point(wall: int, lateral: float, y: float, inward: float = 0.0) -> Vector3:
	match wall:
		0:
			return Vector3(-HALF_W + inward, y, Z_C - lateral)
		1:
			return Vector3(lateral, y, Z_MIN + inward)
		2:
			return Vector3(HALF_W - inward, y, Z_C + lateral)
		_:
			return Vector3(-lateral, y, Z_MAX - inward)

func _anchor(band: Node3D, wall: int, lateral: float, y: float, inward: float = 0.035) -> Node3D:
	var n := Node3D.new()
	band.add_child(n)
	match wall:
		0:
			n.position = Vector3(-HALF_W + inward, y, Z_C - lateral)
			n.rotation.y = PI * 0.5
		1:
			n.position = Vector3(lateral, y, Z_MIN + inward)
			n.rotation.y = 0.0
		2:
			n.position = Vector3(HALF_W - inward, y, Z_C + lateral)
			n.rotation.y = -PI * 0.5
		_:
			n.position = Vector3(-lateral, y, Z_MAX - inward)
			n.rotation.y = PI
	return n

# --- primitive helpers in wall-anchor space (local X = lateral, Y = up, Z = into room) ---

func _wb(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _disc(parent: Node3D, pos: Vector3, radius: float, mat: Material, depth: float = 0.07, sides: int = 20) -> MeshInstance3D:
	return MeshKit.cylinder(parent, pos + Vector3(0, 0, depth * 0.5), radius, depth, mat, Vector3(PI * 0.5, 0, 0), radius, sides, false)

func _ball(parent: Node3D, pos: Vector3, radii: Vector3, mat: Material, segs: int = 12) -> MeshInstance3D:
	return MeshKit.sphere(parent, pos, radii, mat, Vector3.ZERO, false, segs)

func _hb(parent: Node3D, pos: Vector3, radius: float, length: float, mat: Material, sides: int = 14) -> MeshInstance3D:
	# horizontal cylinder along local X, touching the wall plane (for pipes/rolling pins/crayons)
	return MeshKit.cylinder(parent, pos, radius, length, mat, Vector3(0, 0, PI * 0.5), radius, sides, false)

func _sparkle(parent: Node3D, pos: Vector3, size: float, mat: Material, thick: float = 0.04) -> void:
	_wb(parent, pos, Vector3(size, size * 0.26, thick), mat, Vector3(0, 0, PI * 0.25))
	_wb(parent, pos, Vector3(size, size * 0.26, thick), mat, Vector3(0, 0, -PI * 0.25))

func _heart(parent: Node3D, pos: Vector3, size: float, mat: Material) -> void:
	_ball(parent, pos + Vector3(-size * 0.22, size * 0.16, 0.045), Vector3(size * 0.32, size * 0.32, 0.05), mat, 12)
	_ball(parent, pos + Vector3(size * 0.22, size * 0.16, 0.045), Vector3(size * 0.32, size * 0.32, 0.05), mat, 12)
	_wb(parent, pos + Vector3(0, -size * 0.09, 0.045), Vector3(size * 0.58, size * 0.58, 0.08), mat, Vector3(0, 0, PI * 0.25))

func _lantern(parent: Node3D, pos: Vector3, radius: float, body: Material, trim: Material, cord: Material) -> void:
	# pos = lantern centre; attach pendant cord upward
	_ball(parent, pos, Vector3(radius, radius * 1.18, radius), body, 14)
	MeshKit.cylinder(parent, pos + Vector3(0, radius * 1.06, 0), radius * 0.34, radius * 0.26, trim, Vector3.ZERO, radius * 0.26, 12, false)
	MeshKit.cylinder(parent, pos + Vector3(0, -radius * 1.06, 0), radius * 0.30, radius * 0.22, trim, Vector3.ZERO, radius * 0.22, 12, false)
	_wb(parent, pos + Vector3(0, radius * 1.18 + 0.35, 0), Vector3(0.022, 0.7, 0.022), cord)

# ---------------------------------------------------------------------------
# Panels + theme motifs (deterministic per band)
# ---------------------------------------------------------------------------

func _panels_and_motifs(band: Node3D, tm: Dictionary, theme_id: String, ordinal: int, height: float, section_idx: int) -> void:
	# Large pastel wallpaper panels on each wall (behind motifs) to give each themed
	# lap a composed, authored look instead of bare checker tiles.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%d" % [theme_id, ordinal])
	var panel_c: Color = _mixcolor(tm["c"]["wall_a"], tm["c"]["cream"], 0.46)
	var panel_m := MeshKit.paper(panel_c, {"roughness": 0.88, "specular": 0.24, "rim": 0.12})
	var frame_m: Material = _solid(tm, "trim", "painted")
	# back wall: two broad panels; front wall: two; side walls: two each — kept clear of baseboard/rails.
	for wall in [0, 1, 2, 3]:
		var half_len := 6.1 if wall in [0, 2] else 4.65
		var pairs := [[-half_len * 0.56, height * 0.50], [half_len * 0.56, height * 0.50]]
		for pr in pairs:
			var an := _anchor(band, wall, float(pr[0]) + rng.randf_range(-0.12, 0.12), float(pr[1]))
			var pw := 2.35 if wall in [1, 3] else 2.55
			var ph := height - 2.55
			_wb(an, Vector3(0, 0, 0.012), Vector3(pw, ph, 0.035), panel_m)
			# soft rounded-look trim strips around panel
			for sy in [-1.0, 1.0]:
				_wb(an, Vector3(0, sy * (ph * 0.5 + 0.03), 0.03), Vector3(pw + 0.14, 0.085, 0.055), frame_m)
			for sx in [-1.0, 1.0]:
				_wb(an, Vector3(sx * (pw * 0.5 + 0.035), 0, 0.03), Vector3(0.085, ph + 0.14, 0.055), frame_m)
	# Theme-specific motif layout. Spots: [wall, lateral, y, variant]
	var spots: Array = []
	match theme_id:
		"toy-cupboard":
			_build_toy(band, tm, rng, height, ordinal)
		"butter-bakery":
			_build_bakery(band, tm, rng, height, ordinal)
		"piano-loft":
			_build_piano(band, tm, rng, height, ordinal)
		"kiwi-boba":
			_build_kiwi(band, tm, rng, height, ordinal)
		"honey-keyboard":
			_build_honey(band, tm, rng, height, ordinal)
		"candy-factory":
			_build_candy(band, tm, rng, height, ordinal)
		"midnight-kitchen":
			_build_midnight(band, tm, rng, height, ordinal)
		_:
			_build_boiler(band, tm, rng, height, ordinal)

func _spot_list(variant: int = 0) -> Array:
	# wall, lateral, y-fraction (used with band height); deterministic placements clear of rails.
	var base := [
		[1, -2.95, 0.57], [1, 3.05, 0.60], [1, 0.05, 0.80],
		[0, 4.75, 0.58], [0, -4.7, 0.60], [0, 0.1, 0.80],
		[2, 4.75, 0.58], [2, -4.7, 0.60], [2, 0.1, 0.80],
		[3, -2.9, 0.58], [3, 3.0, 0.60],
	]
	if variant % 2 == 1:
		for s in base:
			s[1] = -float(s[1]) + (0.28 if int(s[0]) in [1, 3] else 0.0)
	return base

func _sparkly_corner(band: Node3D, tm: Dictionary, height: float, ordinal: int) -> void:
	# Hanging paper stars / crescent garlands in the upper corners of each band.
	var accent: Material = _solid(tm, "accent", "paper")
	var accent2: Material = _solid(tm, "accent2", "paper")
	var cream: Material = _solid(tm, "cream", "paper")
	var cord: Material = _solid(tm, "dark", "paper")
	for wall in [0, 2]:
		for k in 2:
			var lat := (4.9 if wall == 0 else -4.9) * (1.0 if k == 0 else -1.0)
			var an := _anchor(band, wall, lat + (0.4 if ordinal % 2 == 0 else -0.4), height - 1.15)
			_wb(an, Vector3(0, 0.85, 0.05), Vector3(0.022, 1.7, 0.022), cord)
			_sparkle(an, Vector3(0, 0.0, 0.06), 0.62, accent if k == 0 else accent2)
			_sparkle(an, Vector3(0, -0.58, 0.06), 0.34, cream)
	# little star confetti pinned around the panels
	for i in 5:
		var wall: int = [0, 1, 2, 1, 2][i]
		var lat: float = float([-3.4, -1.4, 3.6, 1.7, -2.0][i]) + (0.5 if ordinal % 2 == 1 else 0.0)
		var y: float = height * float([0.78, 0.76, 0.80, 0.76, 0.79][i])
		var an2 := _anchor(band, wall, lat, y)
		_sparkle(an2, Vector3(0, 0, 0.05), 0.3 + 0.07 * float(i % 3), accent2 if i % 2 == 0 else cream)

func _build_toy(band: Node3D, tm: Dictionary, rng: RandomNumberGenerator, height: float, ordinal: int) -> void:
	var c: Dictionary = tm["c"]
	var mats: Array = [
		MeshKit.paper(c["accent"]), MeshKit.paper(c["blue"]), MeshKit.paper(c["accent2"]),
		MeshKit.paper(c["violet"].lerp(c["cream"], 0.22)), MeshKit.paper(Color("#7CC242")), MeshKit.paper(Color("#F2A65A")),
	]
	var cream: Material = _solid(tm, "cream", "paper")
	var wood: Material = _solid(tm, "trim", "painted")
	var spots := _spot_list(ordinal)
	for i in spots.size():
		var s: Array = spots[i]
		var an := _anchor(band, int(s[0]), float(s[1]) + rng.randf_range(-0.25, 0.25), height * float(s[2]) + rng.randf_range(-0.2, 0.2))
		match i % 4:
			0:
				# crayon stick lying across the panel with a tip and paper band
				var col := mats[i % mats.size()] as Material
				_hb(an, Vector3(-0.15, 0, 0.10), 0.145, 0.82, col)
				MeshKit.cone(an, Vector3(0.37, 0, 0.10), 0.145, 0.015, 0.24, col, Vector3(0, 0, -PI * 0.5), 14, false)
				_wb(an, Vector3(-0.08, 0, 0.13), Vector3(0.24, 0.30, 0.10), cream)
				_wb(an, Vector3(-0.08, 0.04, 0.18), Vector3(0.24, 0.075, 0.02), MeshKit.paper(c["accent2"]))
			1:
				# paper star pair
				_sparkle(an, Vector3(0.06, 0.04, 0.07), 0.8, cream)
				_sparkle(an, Vector3(-0.4, -0.28, 0.08), 0.42, mats[(i + 2) % mats.size()] as Material)
				_ball(an, Vector3(0.42, 0.34, 0.07), Vector3(0.07, 0.07, 0.05), mats[(i + 1) % mats.size()] as Material, 10)
			2:
				# chunky toy block + little ball
				_wb(an, Vector3(-0.08, 0, 0.11), Vector3(0.62, 0.62, 0.2), mats[(i + 3) % mats.size()] as Material, Vector3(0, 0, 0.12))
				_wb(an, Vector3(-0.08, 0, 0.215), Vector3(0.36, 0.36, 0.035), cream, Vector3(0, 0, 0.12))
				_ball(an, Vector3(0.5, -0.24, 0.11), Vector3(0.18, 0.18, 0.16), mats[(i + 1) % mats.size()] as Material, 12)
			_:
				# mini paper lantern cluster
				_lantern(an, Vector3(-0.16, 0.1, 0.16), 0.27, mats[(i + 4) % mats.size()] as Material, wood, _solid(tm, "dark", "paper"))
				_lantern(an, Vector3(0.36, -0.26, 0.16), 0.20, mats[(i + 2) % mats.size()] as Material, wood, _solid(tm, "dark", "paper"))
	_sparkly_corner(band, tm, height, ordinal)

func _build_bakery(band: Node3D, tm: Dictionary, rng: RandomNumberGenerator, height: float, ordinal: int) -> void:
	var c: Dictionary = tm["c"]
	var butter := MeshKit.paper(Color("#FFE38A"), {"roughness": 0.55, "rim": 0.18})
	var pink := MeshKit.paper(Color("#F7A8B8"))
	var cream: Material = _solid(tm, "cream", "paper")
	var wood := MeshKit.painted_wood(Color("#C98A52"))
	var dough := MeshKit.paper(Color("#F4D7AE"))
	var spots := _spot_list(ordinal)
	for i in spots.size():
		var s: Array = spots[i]
		var an := _anchor(band, int(s[0]), float(s[1]) + rng.randf_range(-0.22, 0.22), height * float(s[2]) + rng.randf_range(-0.16, 0.16))
		match i % 3:
			0:
				# giant butter pat medallion: pink rim, cream ring, pale butter centre
				_disc(an, Vector3(0, 0, 0.02), 0.58, pink, 0.09, 24)
				_disc(an, Vector3(0, 0, 0.09), 0.47, cream, 0.07, 24)
				_disc(an, Vector3(0, 0, 0.14), 0.36, butter, 0.07, 24)
				_wb(an, Vector3(-0.12, 0.10, 0.205), Vector3(0.28, 0.08, 0.03), cream, Vector3(0, 0, -0.5))
				_sparkle(an, Vector3(0.56, 0.42, 0.06), 0.28, cream)
			1:
				# rolling pin on a hook
				_hb(an, Vector3(0, 0.02, 0.12), 0.15, 0.86, wood)
				for sx in [-1.0, 1.0]:
					_hb(an, Vector3(sx * 0.57, 0.02, 0.12), 0.07, 0.26, pink)
					_ball(an, Vector3(sx * 0.73, 0.02, 0.12), Vector3(0.10, 0.10, 0.10), pink, 10)
				_wb(an, Vector3(0, 0.26, 0.05), Vector3(0.05, 0.28, 0.04), cream)
			2:
				# croissant crescent (stacked balls) + little butter curl
				for k in 5:
					var a := lerpf(-0.95, 0.95, float(k) / 4.0)
					_ball(an, Vector3(sin(a) * 0.46, cos(a) * 0.22 - 0.18, 0.10 + 0.03 * float(k % 2)), Vector3(0.20 - 0.025 * absf(float(k) - 2.0), 0.17, 0.15), dough, 12)
				_ball(an, Vector3(0.44, 0.34, 0.10), Vector3(0.15, 0.12, 0.11), butter, 12)
	_sparkly_corner(band, tm, height, ordinal)

func _build_piano(band: Node3D, tm: Dictionary, rng: RandomNumberGenerator, height: float, ordinal: int) -> void:
	var c: Dictionary = tm["c"]
	var dark: Material = _solid(tm, "dark", "glossy")
	var cream: Material = _solid(tm, "cream", "paper")
	var glow_m := MeshKit.mat(c["glow"], {"emission": c["glow"], "emission_energy": 1.4, "roughness": 0.35})
	var blue := MeshKit.glossy(c["blue"])
	var violet := MeshKit.paper(c["violet"])
	# Piano-key frieze along the back wall (white keys with raised black keys).
	var an0 := _anchor(band, 1, 0.0, height - 1.02)
	for k in 11:
		var kx := -3.2 + 0.64 * float(k)
		_wb(an0, Vector3(kx, 0, 0.05), Vector3(0.58, 0.62, 0.10), cream)
		if k % 7 in [0, 1, 3, 4, 5]:
			_wb(an0, Vector3(kx + 0.30, 0.16, 0.13), Vector3(0.34, 0.40, 0.12), dark)
	for sx in [-1.0, 1.0]:
		_wb(an0, Vector3(sx * 3.68, 0, 0.04), Vector3(0.36, 0.86, 0.16), MeshKit.glossy(c["accent"]))
	# Music notes on the side walls + swipe of neon
	for wall in [0, 2]:
		for k in 3:
			var lat := (-4.0 + 4.0 * float(k)) * float(1 if wall == 2 else -1) * 0.9
			var an := _anchor(band, wall, lat, height * (0.54 + 0.10 * float((k + ordinal) % 2)))
			var note_m: Material = blue if k % 2 == 0 else glow_m
			_ball(an, Vector3(0, 0, 0.12), Vector3(0.21, 0.16, 0.07), note_m, 12)
			_wb(an, Vector3(0.19, 0.34, 0.11), Vector3(0.075, 0.72, 0.07), note_m, Vector3(0, 0, 0.08))
			if k == 1:
				_ball(an, Vector3(0.46, 0.24, 0.12), Vector3(0.17, 0.13, 0.06), note_m, 12)
				_wb(an, Vector3(0.62, 0.48, 0.11), Vector3(0.07, 0.6, 0.07), note_m, Vector3(0, 0, 0.08))
				_wb(an, Vector3(0.42, 0.78, 0.11), Vector3(0.46, 0.075, 0.07), note_m, Vector3(0, 0, 0.06))
	_wb(_anchor(band, 1, 0.0, height - 1.52), Vector3(0, 0, 0.05), Vector3(8.4, 0.07, 0.06), MeshKit.mat(c["glow"], {"emission": c["glow"], "emission_energy": 1.6}))
	_sparkly_corner(band, tm, height, ordinal)

func _build_kiwi(band: Node3D, tm: Dictionary, rng: RandomNumberGenerator, height: float, ordinal: int) -> void:
	var c: Dictionary = tm["c"]
	var skin := MeshKit.paper(Color("#9A6A3A"))
	var flesh := MeshKit.glossy(Color("#8FD24E"))
	var cream: Material = _solid(tm, "cream", "paper")
	var seed_m: Material = _solid(tm, "dark", "glossy")
	var pearl := MeshKit.glossy(Color("#3C3148"))
	var lav := MeshKit.glossy(c["violet"].lerp(Color("#D9C2FF"), 0.35))
	var spots := _spot_list(ordinal)
	for i in spots.size():
		var s: Array = spots[i]
		var an := _anchor(band, int(s[0]), float(s[1]) + rng.randf_range(-0.2, 0.2), height * float(s[2]) + rng.randf_range(-0.14, 0.14))
		match i % 3:
			0:
				# kiwi slice
				_disc(an, Vector3(0, 0, 0.02), 0.62, skin, 0.09, 26)
				_disc(an, Vector3(0, 0, 0.09), 0.54, flesh, 0.07, 26)
				_disc(an, Vector3(0, 0, 0.15), 0.20, cream, 0.06, 20)
				for k in 9:
					var a := TAU * float(k) / 9.0
					_ball(an, Vector3(cos(a) * 0.36, sin(a) * 0.36, 0.18), Vector3(0.055, 0.085, 0.035), seed_m, 8)
			1:
				# boba pearls tumbling with a lavender jelly cube
				for k in 5:
					var a := TAU * float(k) / 5.0 + 0.3
					_ball(an, Vector3(cos(a) * 0.34, sin(a) * 0.30, 0.15), Vector3(0.19, 0.19, 0.17), pearl, 12)
				_wb(an, Vector3(0, 0, 0.10), Vector3(0.36, 0.36, 0.18), lav, Vector3(0, 0, 0.3))
				_sparkle(an, Vector3(0.62, 0.42, 0.06), 0.3, cream)
			2:
				# halved kiwi wedge (green half-disc + seeds) with glossy bead
				MeshKit.cylinder(an, Vector3(0, 0, 0.08), 0.5, 0.10, flesh, Vector3(PI * 0.5, 0, 0.45), 0.5, 26, false)
				_disc(an, Vector3(0.04, 0.02, 0.12), 0.19, cream, 0.06, 18)
				for k in 5:
					_ball(an, Vector3(-0.26 + 0.15 * float(k), -0.2 + 0.12 * float(k % 3), 0.20), Vector3(0.05, 0.075, 0.035), seed_m, 8)
				_ball(an, Vector3(0.5, 0.3, 0.12), Vector3(0.19, 0.19, 0.16), lav, 12)
	_sparkly_corner(band, tm, height, ordinal)

func _build_honey(band: Node3D, tm: Dictionary, rng: RandomNumberGenerator, height: float, ordinal: int) -> void:
	var c: Dictionary = tm["c"]
	var amber := MeshKit.glossy(Color("#FFC24D"))
	var honey := MeshKit.glossy(Color("#F2A21E"))
	var cream: Material = _solid(tm, "cream", "paper")
	var dark: Material = _solid(tm, "dark", "glossy")
	var comb_dark := MeshKit.glossy(Color("#C88422"))
	# Big honeycomb cluster on the back wall
	var anb := _anchor(band, 1, 0.0, height * 0.58)
	for k in 7:
		var ang := TAU * float(k) / 6.0 + PI / 6.0
		var hx := cos(ang) * 0.62
		var hy := sin(ang) * 0.62
		_disc(anb, Vector3(hx, hy, 0.02), 0.43, comb_dark, 0.10, 6)
		_disc(anb, Vector3(hx, hy, 0.08), 0.35, amber, 0.11, 6)
		_disc(anb, Vector3(hx, hy, 0.14), 0.24, honey, 0.08, 6)
	_disc(anb, Vector3(0, 0, 0.12), 0.48, comb_dark, 0.10, 6)
	_disc(anb, Vector3(0, 0, 0.18), 0.37, amber, 0.11, 6)
	# Drips below the comb
	for k in 3:
		_ball(anb, Vector3(-0.24 + 0.24 * float(k), -0.62 - 0.12 * float(k % 2), 0.10), Vector3(0.11, 0.2 + 0.06 * float(k % 2), 0.1), honey, 12)
	var spots := _spot_list(ordinal)
	for i in spots.size():
		if i == 2 or i == 5 or i == 8:
			continue  # keep upper-centre back wall for the comb cluster
		var s: Array = spots[i]
		var an := _anchor(band, int(s[0]), float(s[1]) + rng.randf_range(-0.22, 0.22), height * float(s[2]) + rng.randf_range(-0.16, 0.16))
		match i % 3:
			0:
				# bee: striped body + wings
				_ball(an, Vector3(0, 0, 0.16), Vector3(0.30, 0.21, 0.18), amber, 14)
				for k in 2:
					_wb(an, Vector3(-0.08 + 0.18 * float(k), 0, 0.30), Vector3(0.075, 0.28, 0.08), dark, Vector3(0, 0, 0.35))
				_ball(an, Vector3(0.28, 0.02, 0.16), Vector3(0.13, 0.12, 0.11), dark, 12)
				for sx in [-1.0, 1.0]:
					_ball(an, Vector3(0.04 * sx, 0.26, 0.10), Vector3(0.2, 0.12, 0.045), MeshKit.paper(c["cream"].lerp(Color.WHITE, 0.4)), 12)
			1:
				# glossy honey-drop diamonds
				for k in 3:
					_ball(an, Vector3(-0.36 + 0.36 * float(k), 0.1 * float(k % 2), 0.12), Vector3(0.16, 0.24 + 0.06 * float(k % 2), 0.14), honey, 12)
				_sparkle(an, Vector3(0.44, 0.34, 0.07), 0.3, cream)
			_:
				# letter block accent
				_wb(an, Vector3(0, 0, 0.10), Vector3(0.56, 0.56, 0.16), amber, Vector3(0, 0, rng.randf_range(-0.16, 0.16)))
				_wb(an, Vector3(0, 0, 0.19), Vector3(0.40, 0.40, 0.04), cream)
				_sparkle(an, Vector3(0.0, 0.0, 0.22), 0.26, MeshKit.paper(c["dark"]), 0.035)
	_sparkly_corner(band, tm, height, ordinal)

func _build_candy(band: Node3D, tm: Dictionary, rng: RandomNumberGenerator, height: float, ordinal: int) -> void:
	var c: Dictionary = tm["c"]
	var pink := MeshKit.glossy(Color("#FF5C8A"))
	var rose := MeshKit.glossy(Color("#F7A8B8"))
	var mint := MeshKit.glossy(c["trim"])
	var choc := MeshKit.glossy(Color("#5A2B22"))
	var cream: Material = _solid(tm, "cream", "paper")
	var spots := _spot_list(ordinal)
	for i in spots.size():
		var s: Array = spots[i]
		var an := _anchor(band, int(s[0]), float(s[1]) + rng.randf_range(-0.22, 0.22), height * float(s[2]) + rng.randf_range(-0.16, 0.16))
		match i % 4:
			0:
				# big candy heart with piped highlight
				_heart(an, Vector3(0, 0, 0.12), 1.02, pink)
				_wb(an, Vector3(-0.12, 0.16, 0.285), Vector3(0.26, 0.07, 0.035), cream, Vector3(0, 0, 0.55))
			1:
				# lollipop swirl
				_disc(an, Vector3(-0.12, 0.12, 0.06), 0.44, cream, 0.09, 22)
				_disc(an, Vector3(-0.12, 0.12, 0.11), 0.34, pink, 0.08, 22)
				_disc(an, Vector3(-0.12, 0.12, 0.16), 0.22, cream, 0.08, 22)
				_disc(an, Vector3(-0.12, 0.12, 0.21), 0.11, pink, 0.07, 18)
				_wb(an, Vector3(-0.12, -0.62, 0.08), Vector3(0.085, 0.66, 0.08), cream)
				_sparkle(an, Vector3(0.44, 0.46, 0.07), 0.3, mint)
			2:
				# gummy bear-ish blob cluster + wafer square
				_wb(an, Vector3(0, 0, 0.09), Vector3(0.62, 0.62, 0.15), MeshKit.paper(Color("#F1D7A2")), Vector3(0, 0, 0.15))
				_wb(an, Vector3(0, 0, 0.175), Vector3(0.44, 0.44, 0.04), MeshKit.paper(Color("#FFF0CC")), Vector3(0, 0, 0.15))
				_ball(an, Vector3(-0.32, 0.34, 0.12), Vector3(0.17, 0.16, 0.13), mint, 12)
				_ball(an, Vector3(0.32, 0.36, 0.12), Vector3(0.17, 0.16, 0.13), rose, 12)
			3:
				# chocolate bonbon + cream heart pair
				_heart(an, Vector3(0.3, 0.24, 0.09), 0.52, choc)
				_heart(an, Vector3(-0.34, -0.16, 0.09), 0.68, rose)
				_ball(an, Vector3(0.44, -0.34, 0.12), Vector3(0.22, 0.2, 0.17), choc, 12)
				_wb(an, Vector3(0.44, -0.30, 0.28), Vector3(0.22, 0.06, 0.03), cream, Vector3(0, 0, 0.35))
	_sparkly_corner(band, tm, height, ordinal)

func _build_midnight(band: Node3D, tm: Dictionary, rng: RandomNumberGenerator, height: float, ordinal: int) -> void:
	var c: Dictionary = tm["c"]
	var cream: Material = _solid(tm, "cream", "paper")
	var copper := MeshKit.glossy(Color("#D98A52"))
	var steel := MeshKit.glossy(c["steel"])
	var violet := MeshKit.glossy(c["violet"])
	var glow_m := MeshKit.mat(c["glow"], {"emission": c["glow"], "emission_energy": 1.6, "roughness": 0.32})
	# Crescent moon + stars on the back wall
	var anb := _anchor(band, 1, 0.0, height * 0.62)
	_disc(anb, Vector3(0, 0, 0.05), 0.62, cream, 0.08, 26)
	# bite out of the moon with a wall-coloured disc offset right/up
	var wall_flat: Material = MeshKit.paper(_mixcolor(c["wall_a"], c["cream"], 0.46).darkened(0.02), {"roughness": 0.88, "specular": 0.24})
	_disc(anb, Vector3(0.26, 0.14, 0.105), 0.54, wall_flat, 0.07, 26)
	for k in 5:
		_sparkle(anb, Vector3(-0.82 + 0.24 * float(k), 0.72 - 0.34 * float(k % 3), 0.07), 0.26 + 0.06 * float(k % 2), glow_m if k % 2 == 0 else cream)
	var spots := _spot_list(ordinal)
	for i in spots.size():
		if i == 2:
			continue
		var s: Array = spots[i]
		var an := _anchor(band, int(s[0]), float(s[1]) + rng.randf_range(-0.22, 0.22), height * float(s[2]) + rng.randf_range(-0.16, 0.16))
		match i % 3:
			0:
				# copper pot silhouette with lid knob & handles
				_disc(an, Vector3(0, 0, 0.06), 0.5, copper, 0.10, 24)
				_disc(an, Vector3(0, 0, 0.14), 0.40, MeshKit.glossy(Color("#B86C3A")), 0.07, 24)
				_ball(an, Vector3(0, 0, 0.25), Vector3(0.11, 0.11, 0.09), steel, 12)
				for sx in [-1.0, 1.0]:
					_wb(an, Vector3(sx * 0.56, 0.02, 0.16), Vector3(0.24, 0.10, 0.11), copper)
				_sparkle(an, Vector3(0.62, 0.48, 0.07), 0.28, glow_m)
			1:
				# hanging copper ladle & glow orb
				_wb(an, Vector3(0, 0.2, 0.09), Vector3(0.07, 1.2, 0.07), steel)
				_ball(an, Vector3(0, -0.46, 0.14), Vector3(0.27, 0.24, 0.14), copper, 14)
				_ball(an, Vector3(0.46, 0.36, 0.11), Vector3(0.17, 0.17, 0.12), glow_m, 12)
				_sparkle(an, Vector3(-0.42, 0.56, 0.08), 0.32, cream)
			2:
				# purple enamel mug + steam curls
				_wb(an, Vector3(-0.05, -0.04, 0.12), Vector3(0.56, 0.62, 0.26), violet, Vector3(0, 0, 0.06))
				_disc(an, Vector3(-0.05, 0.27, 0.08), 0.31, MeshKit.glossy(c["cream"]), 0.22, 22)
				_wb(an, Vector3(0.42, 0.02, 0.12), Vector3(0.32, 0.34, 0.12), violet)
				_wb(an, Vector3(0.58, 0.02, 0.12), Vector3(0.09, 0.22, 0.12), MeshKit.paper(c["wall_b"]))
				for k in 2:
					_ball(an, Vector3(-0.14 + 0.22 * float(k), 0.62 + 0.1 * float(k), 0.10), Vector3(0.07, 0.15, 0.07), cream, 10)
	_sparkly_corner(band, tm, height, ordinal)

func _build_boiler(band: Node3D, tm: Dictionary, rng: RandomNumberGenerator, height: float, ordinal: int) -> void:
	var c: Dictionary = tm["c"]
	var copper := MeshKit.glossy(Color("#D28A45"))
	var steel := MeshKit.glossy(c["steel"])
	var brass := MeshKit.glossy(Color("#E8BC62"))
	var cream: Material = _solid(tm, "cream", "paper")
	var dark: Material = _solid(tm, "dark", "glossy")
	var ember := MeshKit.mat(Color("#FF8A3A"), {"emission": Color("#FF8A3A"), "emission_energy": 1.9, "roughness": 0.35})
	# Brass boiler porthole on the back wall with warm furnace glow + rivet ring
	var anb := _anchor(band, 1, 0.0, height * 0.58)
	_disc(anb, Vector3(0, 0, 0.04), 0.78, steel, 0.12, 28)
	_disc(anb, Vector3(0, 0, 0.12), 0.66, copper, 0.10, 28)
	_disc(anb, Vector3(0, 0, 0.19), 0.43, dark, 0.08, 24)
	_disc(anb, Vector3(0, 0, 0.24), 0.30, ember, 0.06, 20)
	for k in 10:
		var a := TAU * float(k) / 10.0
		_ball(anb, Vector3(cos(a) * 0.58, sin(a) * 0.58, 0.23), Vector3(0.06, 0.06, 0.045), brass, 8)
	# riveted horizontal pipe + valve wheel across the back wall
	var anp := _anchor(band, 1, 0.0, height * 0.86)
	_hb(anp, Vector3(0, 0, 0.09), 0.10, 7.6, steel)
	for k in 8:
		_ball(anp, Vector3(-3.5 + 1.0 * float(k), 0, 0.19), Vector3(0.085, 0.085, 0.06), brass, 8)
	MeshKit.torus(anp, Vector3(-2.7, 0.0, 0.14), 0.22, 0.34, copper, Vector3(PI * 0.5, 0, 0), false)
	_wb(anp, Vector3(-2.7, 0.0, 0.15), Vector3(0.42, 0.075, 0.07), copper)
	_wb(anp, Vector3(-2.7, 0.0, 0.15), Vector3(0.075, 0.42, 0.07), copper)
	MeshKit.torus(anp, Vector3(2.4, 0.0, 0.14), 0.22, 0.34, copper, Vector3(PI * 0.5, 0, 0), false)
	_wb(anp, Vector3(2.4, 0.0, 0.15), Vector3(0.42, 0.075, 0.07), copper)
	var spots := _spot_list(ordinal)
	for i in spots.size():
		if i == 2 or i == 5 or i == 8:
			continue
		var s: Array = spots[i]
		var an := _anchor(band, int(s[0]), float(s[1]) + rng.randf_range(-0.22, 0.22), height * float(s[2]) + rng.randf_range(-0.16, 0.16))
		match i % 3:
			0:
				# vertical riveted pipe segment with elbow & flange
				_wb(an, Vector3(0, 0, 0.12), Vector3(0.22, 1.5, 0.2), steel)
				for k in 3:
					_ball(an, Vector3(0, -0.55 + 0.55 * float(k), 0.24), Vector3(0.075, 0.075, 0.055), brass, 8)
				_wb(an, Vector3(0, -0.72, 0.15), Vector3(0.42, 0.13, 0.28), copper)
				_wb(an, Vector3(0, 0.74, 0.15), Vector3(0.36, 0.12, 0.25), copper)
				_ball(an, Vector3(0.44, 0.54, 0.13), Vector3(0.17, 0.17, 0.15), ember, 12)
			1:
				# pressure gauge
				_disc(an, Vector3(0, 0, 0.06), 0.48, brass, 0.12, 24)
				_disc(an, Vector3(0, 0, 0.14), 0.37, cream, 0.08, 24)
				_wb(an, Vector3(0.10, 0.12, 0.23), Vector3(0.055, 0.34, 0.05), dark, Vector3(0, 0, -0.7))
				_ball(an, Vector3(0, 0, 0.26), Vector3(0.07, 0.07, 0.05), copper, 10)
				for k in 5:
					var a := lerpf(-2.2, -0.9, float(k) / 4.0)
					_ball(an, Vector3(cos(a) * 0.29, sin(a) * 0.29 + 0.0, 0.22), Vector3(0.022, 0.022, 0.03), dark, 6)
			2:
				# warm furnace vent: grate slats glowing behind bars
				_wb(an, Vector3(0, 0, 0.08), Vector3(0.86, 0.72, 0.14), steel)
				_wb(an, Vector3(0, 0, 0.17), Vector3(0.68, 0.54, 0.08), ember)
				for k in 4:
					_wb(an, Vector3(-0.27 + 0.18 * float(k), 0, 0.22), Vector3(0.07, 0.62, 0.08), copper)
				for sx in [-1.0, 1.0]:
					_ball(an, Vector3(sx * 0.45, 0.28, 0.17), Vector3(0.06, 0.06, 0.05), brass, 8)
		# warm ember glow lamps on side walls
		for wall in [0, 2]:
			for k in 2:
				var lan := _anchor(band, wall, (4.7 if k == 0 else -4.6) * (1.0 if wall == 0 else -1.0), height * (0.30 + 0.52 * float(k)))
				_ball(lan, Vector3(0, 0, 0.16), Vector3(0.18, 0.18, 0.14), ember, 12)
				MeshKit.torus(lan, Vector3(0, 0, 0.10), 0.17, 0.25, steel, Vector3(PI * 0.5, 0, 0), false)
