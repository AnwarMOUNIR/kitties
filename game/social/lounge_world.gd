class_name LoungeWorld
extends Node3D
## The four cozy lounges: Warm Laundry, Rooftop Café, Aquarium, Piano Den.
## Real walkable 3D rooms explored in standard third-person: the shared ChaseCamera
## follows the cat (mouse / right-stick look, camera-relative WASD, V recenter), every
## piece of furniture is a real StaticBody3D collider, and each station has a reachable
## approach anchor that drives the prompt + E/X / shortcut interaction.

signal prompt_changed(text: String, kind: String)
signal interaction(kind: String)
signal emote_wheel_requested()
signal toast_requested(text: String, kind: String)

const ROOM_BOUNDS := AABB(Vector3(-4.6, 0.0, -4.0), Vector3(9.2, 5.0, 8.6))
## Camera is kept inside the real walls (x ±5.2, z -4.4..4.95) by ChaseCamera's own
## bounds clamp (0.38 m margin) plus the furniture ray in LoungeChaseCamera below.
const CAMERA_BOUNDS := AABB(Vector3(-5.2, 0.45, -4.4), Vector3(10.4, 4.55, 9.35))
const SPAWN_POS := Vector3(0.0, 0.04, 1.0)
const SPAWN_YAW := 0.0
const PLAYER_RADIUS := 0.26

## ChaseCamera + a 3D ray from the cat's shoulder to the desired camera point so the
## camera never sits inside tall furniture (counter, backdrop, piano, mirror, jukebox,
## drums, towel tower, door frame...). All other behaviour (standard look, bounds clamp,
## V recenter, pitch limits, FOV) comes unchanged from the shared ChaseCamera.
class LoungeChaseCamera:
	extends ChaseCamera
	var blockers: Array = []
	var blocker_radius := 0.26
	var last_block_name := ""
	var last_block_safe := -1.0

	func _clamp_inside(p: Vector3) -> Vector3:
		var c: Vector3 = super._clamp_inside(p)
		if target == null or not is_instance_valid(target) or blockers.is_empty():
			return c
		var anchor: Vector3 = target.global_position + Vector3(0.0, 0.94, 0.0)
		var delta: Vector3 = c - anchor
		var dist: float = delta.length()
		if dist < 0.05:
			return c
		var dir: Vector3 = delta / dist
		var best: float = 1.0
		for item in blockers:
			var a: AABB = item["aabb"]
			var hit: float = _segment_aabb(anchor, dir, a, dist)
			if hit >= 0.0 and hit < best:
				best = hit
		if best < 1.0:
			# Never move PAST the blocker entry: back off by the camera radius, and if
			# there is not even room for that, sit a few cm in front of the hit point
			# (e.g. cat backed against the photo backdrop at low pitch) rather than
			# clamping to a fixed minimum that would land inside the blocker.
			var hit_dist: float = best * dist
			var safe: float = hit_dist - blocker_radius
			if safe < 0.2:
				safe = maxf(0.06, hit_dist - 0.06)
			c = anchor + dir * minf(safe, dist)
			c = super._clamp_inside(c)
			last_block_name = str(_nearest_blocker(anchor, dir, best))
			last_block_safe = safe
		else:
			last_block_name = ""
			last_block_safe = -1.0
		return c

	func _nearest_blocker(o: Vector3, d: Vector3, best_t: float) -> String:
		var best_name := "?"
		var best_d := 1e9
		for item in blockers:
			var a: AABB = item["aabb"]
			var hit: float = _segment_aabb(o, d, a, 1e9)
			if hit >= 0.0 and absf(hit - best_t) < 0.001 and hit < best_d:
				best_d = hit
				best_name = str(item.get("name", "?"))
		return best_name

	## Slab test: distance along `d` where the ray first enters `a`, or -1 when it misses
	## (or starts inside, in which case the cat anchor itself is the fallback).
	func _segment_aabb(o: Vector3, d: Vector3, a: AABB, max_dist: float) -> float:
		if a.has_point(o):
			return -1.0
		var tmin: float = 0.0
		var tmax: float = max_dist
		for axis in 3:
			var oa: float = o[axis]
			var da: float = d[axis]
			var mn: float = a.position[axis]
			var mx: float = a.end[axis]
			if absf(da) < 0.00001:
				if oa < mn or oa > mx:
					return -1.0
			else:
				var t1: float = (mn - oa) / da
				var t2: float = (mx - oa) / da
				if t1 > t2:
					var tt: float = t1
					t1 = t2
					t2 = tt
				tmin = maxf(tmin, t1)
				tmax = minf(tmax, t2)
				if tmin > tmax:
					return -1.0
		return tmin if tmin >= 0.0 and tmin <= max_dist else -1.0

var lounge_id := "warm-laundry"
var lounge: Dictionary = {}
var theme_name := ""
var player: PlayerController
var camera: ChaseCamera
var env: Environment
var env_node: WorldEnvironment
var sun: DirectionalLight3D
var prompt_text := ""
var prompt_kind := ""
var _prompt_tick := 0.0
var stations: Dictionary = {}
var pals: Array = []
var _t := 0.0
var _treat_fx: Array = []
var _world_mat_cache: Dictionary = {}
var _piano_notes: Array = []
var _flash: OmniLight3D
var from_run := false
var _solid_root: Node3D
var _solid_bodies: Array[StaticBody3D] = []
var _camera_blockers: Array = []
var _spawn_protect := 0.0

func build(p_id: String, p_from_run: bool = false) -> void:
	lounge_id = p_id if Catalog.LOUNGE_BY_ID.has(p_id) else "warm-laundry"
	lounge = Catalog.lounge(lounge_id)
	from_run = p_from_run
	name = "LoungeWorld_" + lounge_id
	_build_room()
	_build_stations()
	_build_player()
	_build_camera()
	_build_pals()
	set_process(true)
	set_physics_process(true)

func _col(key: String, fallback: String = "#FFF4DF") -> Color:
	return Color(str(lounge.get(key, fallback)))

func _m(color, opts: Dictionary = {}) -> StandardMaterial3D:
	var c: Color = color if color is Color else Color(str(color))
	return MeshKit.mat(c, opts)

# --- collision helpers -----------------------------------------------------

func _add_solid(key: String, pos: Vector3, yaw: float = 0.0) -> StaticBody3D:
	var sb := StaticBody3D.new()
	var base := "Solid_" + key
	var nm := base
	var idx := 2
	while _solid_root.has_node(nm):
		nm = base + "_" + str(idx)
		idx += 1
	sb.name = nm
	sb.collision_layer = 1
	sb.collision_mask = 0
	sb.position = pos
	sb.rotation.y = yaw
	_solid_root.add_child(sb)
	_solid_bodies.append(sb)
	return sb

func _shape_box(sb: StaticBody3D, center: Vector3, size: Vector3) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = center
	sb.add_child(cs)
	return cs

func _shape_cyl(sb: StaticBody3D, center: Vector3, radius: float, height: float) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = radius
	sh.height = height
	cs.shape = sh
	cs.position = center
	sb.add_child(cs)
	return cs

func _shape_local_aabb(cs: CollisionShape3D) -> AABB:
	if cs.shape is BoxShape3D:
		var half: Vector3 = (cs.shape as BoxShape3D).size * 0.5
		return AABB(cs.position - half, half * 2.0)
	if cs.shape is CylinderShape3D:
		var sh: CylinderShape3D = cs.shape
		return AABB(cs.position - Vector3(sh.radius, sh.height * 0.5, sh.radius), Vector3(sh.radius * 2.0, sh.height, sh.radius * 2.0))
	return AABB()

func _transform_aabb(a: AABB, xf: Transform3D) -> AABB:
	var out := AABB(xf * a.position, Vector3.ZERO)
	for i in 8:
		var corner: Vector3 = a.position + Vector3(a.size.x * float(i & 1), a.size.y * float((i >> 1) & 1), a.size.z * float((i >> 2) & 1))
		out = out.expand(xf * corner)
	return out

func _finalize_solids() -> void:
	_camera_blockers.clear()
	for sb in _solid_bodies:
		if not is_instance_valid(sb):
			continue
		var xf: Transform3D = sb.global_transform if sb.is_inside_tree() else sb.transform
		var merged := AABB()
		var first := true
		for ch in sb.get_children():
			if not (ch is CollisionShape3D):
				continue
			var la: AABB = _shape_local_aabb(ch as CollisionShape3D)
			if la.size == Vector3.ZERO:
				continue
			var wa: AABB = _transform_aabb(la, xf)
			# Per-shape camera blockers (not one merged box per body) so low tables or
			# slim parasol poles do not push the camera around unnecessarily.
			_camera_blockers.append({"name": str(sb.name), "aabb": wa.grow(0.03)})
			merged = wa if first else merged.merge(wa)
			first = false
		if not first:
			sb.set_meta("world_aabb", merged)

# --- room ------------------------------------------------------------------

func _build_room() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	var accent := _col("accent", "#F0A7B8")
	env.background_color = _col("wall_b", "#EAA0B4").darkened(0.08)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = _col("wall_a", "#F6C6D2").lerp(Color("#FFF3E4"), 0.5)
	env.ambient_light_energy = 0.40 if lounge_id in ["rooftop-cafe", "warm-laundry"] else 0.34
	env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.78
	env.glow_enabled = true
	env.glow_intensity = 0.26
	env.glow_bloom = 0.025
	env.glow_hdr_threshold = 1.08
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.ssao_enabled = true
	env.ssao_radius = 0.9
	env.ssao_intensity = 1.7
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.08
	env_node = WorldEnvironment.new()
	env_node.environment = env
	add_child(env_node)
	# checker shell (world-space shader)
	var shader: Shader = load("res://game/rooms/checker.gdshader")
	var wm := ShaderMaterial.new()
	wm.shader = shader
	wm.set_shader_parameter("color_a", _col("wall_a", "#F6C6D2"))
	wm.set_shader_parameter("color_b", _col("wall_b", "#EAA0B4"))
	wm.set_shader_parameter("grout_color", _col("trim", "#FFF3E4"))
	wm.set_shader_parameter("tile_size", 0.55)
	wm.set_shader_parameter("grout_width", 0.032)
	wm.set_shader_parameter("grout_strength", 0.34)
	wm.set_shader_parameter("roughness", 0.88)
	var fm := ShaderMaterial.new()
	fm.shader = shader
	fm.set_shader_parameter("color_a", _col("floor_a", "#FCE6E6"))
	fm.set_shader_parameter("color_b", _col("floor_b", "#F3C9CF"))
	fm.set_shader_parameter("grout_color", _col("trim", "#FFF3E4"))
	fm.set_shader_parameter("tile_size", 0.55)
	fm.set_shader_parameter("grout_width", 0.03)
	fm.set_shader_parameter("grout_strength", 0.36)
	fm.set_shader_parameter("roughness", 0.62)
	fm.set_shader_parameter("sheen", 0.55)
	_plane("Floor", Vector2(11.0, 9.2), fm, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.2)))
	_plane("BackWall", Vector2(11.0, 5.2), wm, Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)), Vector3(0, 2.6, -4.4)))
	_plane("LeftWall", Vector2(9.2, 5.2), wm, Transform3D(Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)), Vector3(-5.2, 2.6, 0.2)))
	_plane("RightWall", Vector2(9.2, 5.2), wm, Transform3D(Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)), Vector3(5.2, 2.6, 0.2)))
	# soft ceiling canopy (caps top of view, keeps room enclosed)
	_plane("Ceiling", Vector2(11.0, 9.2), wm, Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1)), Vector3(0, 5.2, 0.2)))
	# baseboards
	var trim := _col("trim", "#FFF3E4")
	var wood := _m(Color("#C58C58"), {"roughness": 0.58})
	MeshKit.soft_box(self, Vector3(0, 0.14, -4.3), Vector3(10.8, 0.28, 0.18), wood, 0.35, Vector3.ZERO, 16, 8, false)
	MeshKit.soft_box(self, Vector3(-5.1, 0.14, 0.2), Vector3(0.18, 0.28, 8.8), wood, 0.35, Vector3.ZERO, 16, 8, false)
	MeshKit.soft_box(self, Vector3(5.1, 0.14, 0.2), Vector3(0.18, 0.28, 8.8), wood, 0.35, Vector3.ZERO, 16, 8, false)
	# floor + outer-wall colliders
	var body := StaticBody3D.new()
	body.name = "RoomCollider"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	for spec in [[Vector3(11.6, 0.4, 9.6), Vector3(0, -0.2, 0.2)], [Vector3(0.4, 5.0, 9.2), Vector3(-5.35, 2.5, 0.2)], [Vector3(0.4, 5.0, 9.2), Vector3(5.35, 2.5, 0.2)], [Vector3(11.0, 5.0, 0.4), Vector3(0, 2.5, -4.55)], [Vector3(11.0, 5.0, 0.4), Vector3(0, 2.5, 4.95)]]:
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = spec[0]
		cs.shape = bx
		cs.position = spec[1]
		body.add_child(cs)
	# solid furniture live under one root so tests can enumerate them
	_solid_root = Node3D.new()
	_solid_root.name = "Solids"
	add_child(_solid_root)
	# lights
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46, -30, 0)
	sun.light_color = Color("#FFF0DC")
	sun.light_energy = 0.80 if lounge_id != "aquarium" else 0.62
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.8
	sun.shadow_blur = 1.8
	sun.light_angular_distance = 1.5
	sun.directional_shadow_max_distance = 18.0
	add_child(sun)
	for p in [[Vector3(-2.8, 2.6, -3.0), accent, 0.62, 5.0], [Vector3(2.8, 2.8, -2.0), Color("#FFF0CC"), 0.55, 5.0], [Vector3(0, 3.4, 1.8), Color("#FFEACC"), 0.62, 6.0]]:
		var l := OmniLight3D.new()
		l.light_color = (p[1] as Color).lerp(Color("#FFF3E4"), 0.45)
		l.light_energy = float(p[2])
		l.omni_range = float(p[3])
		l.position = p[0]
		l.shadow_enabled = false
		add_child(l)
	# (Hero back fill now comes from ChaseCamera's camera-child ChaseFill light, owned
	# by the lead's ChaseCamera; an extra lounge RugFill/RugKey overexposed the rug, so
	# the lounges rely on the shared camera fill + their own warm ambient/point lights.)
	_build_decor()
	match lounge_id:
		"warm-laundry": _decor_laundry()
		"rooftop-cafe": _decor_cafe()
		"aquarium": _decor_aquarium()
		"piano-den": _decor_piano()
	_finalize_solids()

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

# --- camera + player -------------------------------------------------------

func _build_camera() -> void:
	if player == null:
		return
	var cam: LoungeChaseCamera = LoungeChaseCamera.new()
	cam.name = "LoungeChaseCamera"
	cam.blockers = _camera_blockers
	add_child(cam)
	cam.setup(player, SPAWN_YAW, CAMERA_BOUNDS, true)
	cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
	cam.fov = ChaseCamera.FOV_DEG
	cam.current = true
	camera = cam
	player.camera_rig = cam
	player.spawn_at(SPAWN_POS, SPAWN_YAW)
	cam.yaw = SPAWN_YAW
	cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
	cam.snap()

func _build_player() -> void:
	var cid := str(Save.data.get("equipped", {}).get("cat", "tigrou"))
	if not Save.owns_cat(cid):
		cid = "tigrou"
	player = PlayerController.new()
	player.name = "LoungePlayer"
	player.setup(Catalog.cat(cid), Save.data.get("equipped", {}))
	player.fall_limit_y = -6.0
	player.camera_rig = null
	player.control_enabled = true
	add_child(player)
	player.spawn_at(SPAWN_POS, SPAWN_YAW)
	player.interacted.connect(_on_interact)
	player.emote_wheel_requested.connect(func(): emote_wheel_requested.emit())
	player.photo_requested.connect(func(): interaction.emit("photo"))
	player.fell_out.connect(_on_player_fell_out)

func _build_pals() -> void:
	var cid := str(Save.data.get("equipped", {}).get("cat", "tigrou"))
	var companion_id := Save.companion_look(cid, str(Save.data.get("companion", {}).get("cat", "")))
	var count := clampi(int(Game.get("local_pals")), 0, 3) if Game.get("local_pals") != null else 0
	# Pals/companion sit OFF-AXIS at the sides of the rug and deeper into the room, never
	# on the player's sightline or above the hero's head, and clear of every collider.
	var spots := [Vector3(-1.15, 0.0, 0.0), Vector3(-1.75, 0.0, -1.35), Vector3(1.1, 0.0, 0.15), Vector3(1.0, 0.0, -1.45)]
	var ids: Array = [companion_id]
	if count > 0:
		var others := ["mochi", "button", "miette", "citron", "pistache", "flocon"]
		for k in count:
			if others[k] != cid:
				ids.append(others[k])
	for i in ids.size():
		if i >= spots.size():
			break
		var rig := CatBuilder.build(Catalog.cat(str(ids[i])), {"preview": true})
		rig.scale = Vector3(0.78, 0.78, 0.78) if i == 0 else Vector3.ONE
		rig.position = spots[i]
		var side_x: float = float((spots[i] as Vector3).x)
		rig.rotation.y = PI + (-0.3 if side_x < 0.0 else 0.3)
		add_child(rig)
		rig.play_emote(["sit", "wave", "cheer", "pose"][i % 4], true)
		pals.append(rig)

# --- stations --------------------------------------------------------------

func _station(kind: String, label_key: String, pos: Vector3, radius: float = 1.25) -> void:
	stations[kind] = {"pos": pos, "label": label_key, "radius": radius}

func _build_stations() -> void:
	# Anchors are free standing spots where the cat actually stands to use a station;
	# radii are generous enough that the prompt appears on the approach.
	match lounge_id:
		"piano-den":
			_station("treats", "lounge.treats", Vector3(-2.45, 0.0, -2.05), 1.25)
			_station("photo", "lounge.photo", Vector3(0.85, 0.0, -2.6), 1.3)
			_station("mirror", "lounge.wardrobe", Vector3(-3.4, 0.0, -0.3), 1.25)
			_station("music", "lounge.piano", Vector3(2.45, 0.0, 1.95), 1.35)
			_station("leave", "lounge.leave", Vector3(3.9, 0.0, 2.55), 1.0)
		_:
			_station("treats", "lounge.treats", Vector3(-2.35, 0.0, -2.05), 1.25)
			_station("photo", "lounge.photo", Vector3(2.65, 0.0, -2.6), 1.3)
			_station("mirror", "lounge.wardrobe", Vector3(-3.4, 0.0, -0.3), 1.25)
			_station("music", "lounge.feature.music", Vector3(3.35, 0.0, -0.4), 1.3)
			_station("leave", "lounge.leave", Vector3(3.9, 0.0, 2.55), 1.0)

func _build_decor() -> void:
	# shared cozy centre rug + paw emblem
	MeshKit.cylinder(self, Vector3(0, 0.012, 0.6), 2.15, 0.024, _m(_col("floor_a", "#FCE6E6").lerp(_col("accent", "#F0A7B8"), 0.22), {"roughness": 0.85}), Vector3.ZERO, 2.15, 44, false)
	MeshKit.torus(self, Vector3(0, 0.03, 0.6), 1.9, 2.08, _m(_col("accent", "#F0A7B8").lerp(Color("#FFF4DF"), 0.2), {"roughness": 0.7}), Vector3.ZERO, false)
	MeshKit.paw(self, Vector3(0, 0.03, 0.9), 0.62, _m(_col("accent", "#F0A7B8").darkened(0.28), {"roughness": 0.6}), Vector3(0, PI, 0))
	# glazed exit door on the right wall, near the front
	_door(Vector3(4.85, 0.0, 2.55), -PI * 0.5)
	# string lights across the ceiling
	var cols := [_col("accent", "#F0A7B8"), _col("trim", "#FFF3E4"), _col("floor_a", "#FCE6E6").lerp(Color("#FFD66B"), 0.4)]
	for k in 9:
		var x := -4.4 + 1.1 * float(k)
		var y := 3.85 + 0.22 * sin(float(k) * 0.8)
		var z := -3.9 + 0.35 * float(k % 2)
		MeshKit.sphere(self, Vector3(x, y, z), Vector3(0.13, 0.16, 0.13), _m((cols[k % cols.size()] as Color).lerp(Color.WHITE, 0.15), {"emission": cols[k % cols.size()], "emission_energy": 1.5, "roughness": 0.4}), Vector3.ZERO, false, 14)
	MeshKit.cylinder(self, Vector3(0, 4.05, -3.7), 0.015, 9.0, _m(Color("#7A5A44"), {"roughness": 0.7}), Vector3(0, 0, PI * 0.5), 0.015, 6, false)

func _door(pos: Vector3, yaw: float) -> void:
	var d := Node3D.new()
	add_child(d)
	d.position = pos
	d.rotation.y = yaw
	var trim := _col("trim", "#FFF3E4")
	var accent := _col("accent", "#F0A7B8")
	MeshKit.soft_box(d, Vector3(0, 1.15, 0), Vector3(1.5, 2.3, 0.26), _m(trim.lerp(Color("#C58C58"), 0.35), {"roughness": 0.55}), 0.46, Vector3.ZERO, 22, 12)
	MeshKit.soft_box(d, Vector3(0, 1.08, 0.13), Vector3(1.12, 2.0, 0.1), _m(accent.lerp(Color("#FFF4DF"), 0.3), {"roughness": 0.48}), 0.48, Vector3.ZERO, 20, 10)
	MeshKit.cylinder(d, Vector3(0, 1.55, 0.2), 0.26, 0.05, _m(Color("#FFE5A8"), {"emission": Color("#FFD98A"), "emission_energy": 1.3, "roughness": 0.3}), Vector3(PI * 0.5, 0, 0), 0.26, 24, false)
	MeshKit.paw(d, Vector3(0, 0.82, 0.22), 0.36, _m(Color("#3B2A26"), {"roughness": 0.45}), Vector3(PI * 0.5, 0, 0))
	MeshKit.torus(d, Vector3(0, 1.7, 0.18), 0.3, 0.4, _m(Color("#E8BC62"), {"roughness": 0.3, "metallic": 0.7}), Vector3(PI * 0.5, 0, 0), false)
	# paw mat
	MeshKit.soft_box(d, Vector3(0, 0.025, 0.65), Vector3(1.5, 0.05, 0.8), _m(accent.lerp(Color("#FFF4DF"), 0.45), {"roughness": 0.85}), 0.4, Vector3.ZERO, 18, 6, false)
	# the door frame itself is solid (the outer wall collider stays behind it)
	var sb := _add_solid("door_frame", pos, yaw)
	_shape_box(sb, Vector3(0, 1.15, 0), Vector3(1.5, 2.3, 0.3))

# --- themed furniture ------------------------------------------------------

func _decor_laundry() -> void:
	var cream := Color("#FFF3E4")
	var pink := _col("accent", "#F0A7B8")
	var mint := Color("#BFE8E0")
	# two washing-machine drums along the left-back wall
	for i in 2:
		var x := -4.45 + 1.25 * float(i)
		var z := -3.7
		MeshKit.soft_box(self, Vector3(x, 0.68, z), Vector3(1.25, 1.36, 1.25), _m(Color("#FFF8F0"), {"roughness": 0.4, "specular": 0.55}), 0.42, Vector3.ZERO, 22, 12)
		MeshKit.torus(self, Vector3(x, 0.74, z + 0.65), 0.34, 0.46, _m(Color("#D8C2B8"), {"roughness": 0.35, "metallic": 0.45}), Vector3(PI * 0.5, 0, 0), false)
		MeshKit.cylinder(self, Vector3(x, 0.74, z + 0.63), 0.34, 0.08, _m(Color("#BFDCE8"), {"roughness": 0.12, "transparent": true, "alpha": 0.7, "emission": Color("#BFDCE8"), "emission_energy": 0.2}), Vector3(PI * 0.5, 0, 0), 0.34, 24, false)
		MeshKit.sphere(self, Vector3(x, 0.7, z + 0.69), Vector3(0.24, 0.24, 0.12), _m([pink, mint][i].lerp(cream, 0.25), {"roughness": 0.7}), Vector3.ZERO, false, 18)
		MeshKit.soft_box(self, Vector3(x - 0.4, 1.02, z + 0.67), Vector3(0.2, 0.12, 0.08), _m(Color("#E8BC62"), {"roughness": 0.35, "metallic": 0.6}), 0.4, Vector3.ZERO, 10, 4, false)
		var sb := _add_solid("washer_%d" % i, Vector3(x, 0.0, z))
		_shape_box(sb, Vector3(0, 0.68, 0), Vector3(1.3, 1.36, 1.3))
	# woven basket with rolled towels tucked in the back gap beside the counter (keeps
	# the lane in front of the washers open so the cat can walk up to them)
	MeshKit.cylinder(self, Vector3(-0.45, 0.36, -3.8), 0.52, 0.62, _m(Color("#D9B07C"), {"roughness": 0.82}), Vector3.ZERO, 0.6, 24)
	for k in 4:
		var a := TAU * float(k) / 4.0
		MeshKit.cylinder(self, Vector3(-0.45 + cos(a) * 0.26, 0.78, -3.8 + sin(a) * 0.26), 0.18, 0.44, _m([pink, cream, mint, cream][k], {"roughness": 0.88}), Vector3(0.2 * sin(a), 0, 0.2 * cos(a)), 0.18, 16)
	var sb_basket := _add_solid("towel_basket", Vector3(-0.45, 0.0, -3.8))
	_shape_cyl(sb_basket, Vector3(0, 0.49, 0), 0.54, 0.98)
	# towel stack tower against the left wall
	for i in 5:
		MeshKit.soft_box(self, Vector3(-4.55, 0.2 + 0.3 * float(i), -1.48), Vector3(1.05 - 0.06 * float(i), 0.28, 0.8 - 0.04 * float(i)), _m([pink, cream, mint, cream, pink][i].lerp(Color("#FFF4DF"), 0.25), {"roughness": 0.88}), 0.52, Vector3(0, 0.14 * float(i - 2), 0.05 * float(i % 2)), 20, 10)
	var sb_towel := _add_solid("towel_stack", Vector3(-4.55, 0.0, -1.48))
	_shape_box(sb_towel, Vector3(0, 0.77, 0), Vector3(1.08, 1.54, 0.84))
	# stations: counter back-left, mirror left, music corner right, photo spot back-right
	_treat_counter(Vector3(-2.35, 0.0, -3.15), pink, cream)
	_mirror(Vector3(-4.55, 0.0, -0.35), -0.55, pink, cream)
	_music_corner(Vector3(4.45, 0.0, -0.4), -0.6, pink, cream)
	_photo_spot(Vector3(2.5, 0.0, -3.5), pink, cream)
	# hanging socks on a line across the right-back
	for k in 5:
		var x2 := 1.6 + 0.56 * float(k)
		var c2: Color = [pink, mint, cream, pink, mint][k]
		MeshKit.soft_box(self, Vector3(x2, 2.85 - 0.03 * float(k % 2), -2.25), Vector3(0.3, 0.5, 0.11), _m(c2.lerp(cream, 0.2), {"roughness": 0.9}), 0.55, Vector3(0, 0, 0.12 * float(k - 2)), 14, 8)
		MeshKit.sphere(self, Vector3(x2 + 0.04, 2.55, -2.25), Vector3(0.2, 0.16, 0.13), _m(c2, {"roughness": 0.9}), Vector3.ZERO, false, 14)
	MeshKit.cylinder(self, Vector3(2.7, 3.2, -2.25), 0.015, 3.1, _m(Color("#7A5A44"), {"roughness": 0.7}), Vector3(0, 0, PI * 0.5), 0.015, 6, false)
	# cozy beanbags flanking the spawn rug (foreground framing, clear centre corridor)
	_seat(Vector3(-1.7, 0.0, 2.4), 0.88, 0.52, pink)
	_seat(Vector3(1.6, 0.0, 2.4), 0.88, 0.52, mint)

func _decor_cafe() -> void:
	var cream := Color("#FFF0D6")
	var amber := _col("accent", "#FFB25C")
	var coral := Color("#E07A5F")
	# sunset skyline cutouts on back wall
	for k in 7:
		var x := -4.4 + 1.35 * float(k)
		var h := 0.8 + 0.45 * float((k * 3) % 4)
		MeshKit.soft_box(self, Vector3(x, 1.7 + h * 0.5, -4.22), Vector3(1.15, h + 0.6, 0.12), _m([Color("#F4B27C"), Color("#E89A6A"), Color("#D98662"), Color("#F7C690")][k % 4], {"roughness": 0.8}), 0.4, Vector3.ZERO, 14, 8, false)
	MeshKit.sphere(self, Vector3(2.4, 3.2, -4.15), Vector3(0.95, 0.95, 0.15), _m(Color("#FFE1A0"), {"emission": Color("#FFD98A"), "emission_energy": 0.8, "roughness": 0.6}), Vector3.ZERO, false, 26)
	# awning stripes across the top back
	for k in 10:
		MeshKit.soft_box(self, Vector3(-4.3 + 0.95 * float(k), 3.55, -4.05), Vector3(0.9, 0.44, 0.3), _m([coral, cream][k % 2], {"roughness": 0.8}), 0.5, Vector3(0, 0, 0.02), 14, 6, false)
	# two café tables (parasol + two chairs each) on the front-left / front-right
	_cafe_table(Vector3(-2.75, 0.0, 2.7), amber, cream, coral, true)
	# near-right table has no parasol so it frames the hero without blocking the right side
	_cafe_table(Vector3(2.45, 0.0, 1.55), amber, cream, coral, false)
	# stations
	_treat_counter(Vector3(-2.35, 0.0, -3.15), amber, cream)
	_mirror(Vector3(-4.55, 0.0, -0.35), -0.55, amber, cream)
	_music_corner(Vector3(4.45, 0.0, -0.4), -0.6, amber, cream)
	_photo_spot(Vector3(2.5, 0.0, -3.5), amber, cream)
	# potted plants flanking the back corners
	_plant(Vector3(-4.6, 0.0, -2.15))
	_plant(Vector3(4.6, 0.0, -2.1))

func _decor_aquarium() -> void:
	var blue := _col("accent", "#5CC9D6")
	var cream := Color("#EAF8F6")
	var deep := Color("#2F6F92")
	# big glass viewing windows on back & right walls with stylized fish
	for spec in [[Vector3(-2.9, 2.35, -4.3), 2.5, 1.9, 0.0], [Vector3(0.2, 2.45, -4.3), 2.7, 2.1, 0.0], [Vector3(4.95, 2.2, -2.35), 2.0, 1.8, -PI * 0.5]]:
		var win := Node3D.new()
		add_child(win)
		win.position = spec[0]
		win.rotation.y = spec[3]
		MeshKit.soft_box(win, Vector3.ZERO, Vector3(spec[1] + 0.34, spec[2] + 0.34, 0.22), _m(Color("#DCEFE8"), {"roughness": 0.5}), 0.45, Vector3.ZERO, 24, 10)
		MeshKit.soft_box(win, Vector3(0, 0, 0.13), Vector3(spec[1], spec[2], 0.12), _m(deep.lerp(blue, 0.5), {"roughness": 0.12, "specular": 0.7, "transparent": true, "alpha": 0.82, "emission": blue, "emission_energy": 0.28}), 0.46, Vector3.ZERO, 24, 10)
		# fish
		for f in 4:
			var fx: float = -float(spec[1]) * 0.3 + 0.36 * float(f)
			var fy: float = -float(spec[2]) * 0.22 + 0.28 * float((f * 2) % 3)
			var fc: Color = [Color("#FFD66B"), Color("#F78A7C"), Color("#FFE9B8"), Color("#B48AE8")][f % 4]
			MeshKit.sphere(win, Vector3(fx, fy, 0.22), Vector3(0.22, 0.13, 0.06), _m(fc, {"roughness": 0.4, "emission": fc, "emission_energy": 0.2}), Vector3.ZERO, false, 14)
			MeshKit.cone(win, Vector3(fx + 0.24, fy, 0.22), 0.13, 0.03, 0.22, _m(fc, {"roughness": 0.4}), Vector3(0, 0, -PI * 0.5), 12, false)
			MeshKit.sphere(win, Vector3(fx - 0.08, fy + 0.03, 0.27), Vector3(0.025, 0.025, 0.02), _m(Color("#2A2A36"), {"roughness": 0.3}), Vector3.ZERO, false, 8)
		# seaweed + bubbles
		for s in 2:
			MeshKit.cylinder(win, Vector3(-spec[1] * 0.36 + spec[1] * 0.2 * float(s), -spec[2] * 0.24 + 0.28, 0.2), 0.08, 0.9, _m(Color("#5FBF8A"), {"roughness": 0.75}), Vector3(0.15 * float(s), 0, 0.15), 0.05, 12, false)
		for b in 5:
			MeshKit.sphere(win, Vector3(-0.7 + 0.36 * float(b), -0.2 + 0.24 * float((b * 2) % 4), 0.24), Vector3(0.05, 0.05, 0.03), _m(Color("#E3FAFF"), {"transparent": true, "alpha": 0.65, "emission": Color("#E3FAFF"), "emission_energy": 0.6, "roughness": 0.1}), Vector3.ZERO, false, 10)
	# bubble lamps hanging from ceiling
	for k in 4:
		var pos := Vector3(-3.1 + 2.0 * float(k), 3.35 + 0.22 * float(k % 2), -1.4 + 0.7 * float(k % 2))
		MeshKit.cylinder(self, pos + Vector3(0, 0.76, 0), 0.014, 1.3, _m(Color("#6A8FA2"), {"roughness": 0.5}), Vector3.ZERO, 0.014, 6, false)
		MeshKit.sphere(self, pos, Vector3(0.34, 0.34, 0.34), _m(blue.lerp(cream, 0.55), {"roughness": 0.14, "transparent": true, "alpha": 0.7, "emission": blue, "emission_energy": 0.45}), Vector3.ZERO, false, 22)
		MeshKit.sphere(self, pos + Vector3(0.12, 0.12, 0.22), Vector3(0.08, 0.08, 0.06), _m(Color("#FFFFFF"), {"emission": Color("#FFFFFF"), "emission_energy": 1.0, "roughness": 0.2}), Vector3.ZERO, false, 10)
	# stations
	_treat_counter(Vector3(-2.35, 0.0, -3.15), blue, cream)
	_mirror(Vector3(-4.55, 0.0, -0.35), -0.55, blue, cream)
	_music_corner(Vector3(4.45, 0.0, -0.4), -0.6, blue, cream)
	_photo_spot(Vector3(2.5, 0.0, -3.5), blue, cream)
	# shell seats near the tanks (solid) + two foreground beanbags
	_shell(Vector3(-4.3, 0.0, -1.95), Color("#F7D9C4"))
	_shell(Vector3(4.3, 0.0, -1.9), Color("#F7D9C4"))
	_shell(Vector3(-0.25, 0.0, -3.85), Color("#F2C9B4"))
	_seat(Vector3(-1.7, 0.0, 2.4), 0.88, 0.52, blue.lerp(cream, 0.35))
	_seat(Vector3(1.6, 0.0, 2.4), 0.88, 0.52, Color("#9FE3D8"))

func _decor_piano() -> void:
	var wood := Color("#8E5A48")
	var velvet := Color("#7A2F48")
	var gold := Color("#E8BC62")
	var cream := Color("#F6E7CC")
	# deep wood wainscot panels + warm sconces
	for k in 4:
		MeshKit.soft_box(self, Vector3(-3.6 + 2.4 * float(k), 1.2, -4.22), Vector3(2.1, 2.2, 0.14), _m(Color("#6E4438"), {"roughness": 0.6, "wood": true}), 0.35, Vector3.ZERO, 18, 8, false)
		MeshKit.torus(self, Vector3(-3.6 + 2.4 * float(k), 3.05, -4.1), 0.16, 0.24, _m(gold, {"roughness": 0.3, "metallic": 0.75}), Vector3(PI * 0.5, 0, 0), false)
		MeshKit.sphere(self, Vector3(-3.6 + 2.4 * float(k), 3.05, -4.12), Vector3(0.17, 0.2, 0.1), _m(Color("#FFE2A0"), {"emission": Color("#FFD98A"), "emission_energy": 1.8, "roughness": 0.4}), Vector3.ZERO, false, 14)
	# the grand piano IS the music corner in the Piano Den (centre-right, solid)
	_grand_piano(Vector3(3.15, 0.0, -0.6), velvet, cream, gold)
	# record player cabinet in the back-right corner
	_record_cabinet(Vector3(4.62, 0.0, -3.55), -PI * 0.5)
	# stations: counter back-left, photo back-centre, mirror left, piano centre-right
	_treat_counter(Vector3(-2.45, 0.0, -3.15), velvet, cream)
	_photo_spot(Vector3(0.65, 0.0, -3.55), velvet, cream)
	_mirror(Vector3(-4.55, 0.0, -0.35), -0.55, velvet, cream)
	# velvet cushions along the front (framing the spawn, keeping the door lane clear)
	_seat(Vector3(-2.75, 0.0, 3.2), 0.88, 0.54, velvet)
	_seat(Vector3(-0.75, 0.0, 3.75), 0.82, 0.52, Color("#9B4B68"))
	_seat(Vector3(1.15, 0.0, 4.0), 0.74, 0.5, Color("#6A3A7A"))
	# framed record sleeves on the left wall
	for k in 3:
		MeshKit.soft_box(self, Vector3(-4.05, 2.2 + 0.02 * float(k), -3.4 + 1.25 * float(k)), Vector3(0.12, 1.0, 1.0), _m([Color("#E8BC62"), Color("#C25A7A"), Color("#7FC2B0")][k], {"roughness": 0.5}), 0.3, Vector3.ZERO, 16, 8, false)
		MeshKit.cylinder(self, Vector3(-3.97, 2.2, -3.4 + 1.25 * float(k)), 0.34, 0.05, _m(Color("#2C2230"), {"roughness": 0.4}), Vector3(0, 0, PI * 0.5), 0.34, 24, false)

# --- reusable solid furniture ------------------------------------------------

func _treat_counter(pos: Vector3, accent: Color, cream: Color) -> void:
	var wood := _m(Color("#C58C58"), {"roughness": 0.56})
	MeshKit.soft_box(self, pos + Vector3(0, 0.5, 0), Vector3(2.1, 1.0, 0.95), _m(accent.lerp(cream, 0.45), {"roughness": 0.62}), 0.44, Vector3.ZERO, 22, 10)
	MeshKit.soft_box(self, pos + Vector3(0, 1.04, 0), Vector3(2.35, 0.16, 1.15), wood.duplicate() as StandardMaterial3D, 0.42, Vector3.ZERO, 22, 8)
	MeshKit.soft_box(self, pos + Vector3(0, 0.36, 0.49), Vector3(1.5, 0.42, 0.08), _m(cream, {"roughness": 0.75}), 0.42, Vector3.ZERO, 16, 6, false)
	# tiered cake stand + treats
	MeshKit.cylinder(self, pos + Vector3(-0.42, 1.34, -0.05), 0.1, 0.44, _m(Color("#E8BC62"), {"roughness": 0.3, "metallic": 0.65}), Vector3.ZERO, 0.1, 16)
	for i in 2:
		MeshKit.cylinder(self, pos + Vector3(-0.42, 1.26 + 0.24 * float(i), -0.05), 0.44 - 0.14 * float(i), 0.07, _m(cream, {"roughness": 0.55}), Vector3.ZERO, 0.44 - 0.14 * float(i), 24)
		for k in 5:
			var a := TAU * float(k) / 5.0 + 0.4 * float(i)
			var tc: Color = [Color("#F58E82"), Color("#F4C63C"), Color("#9CCB74"), Color("#C6A0E6"), Color("#F2B8C4")][(k + i) % 5]
			MeshKit.sphere(self, pos + Vector3(-0.42 + cos(a) * (0.3 - 0.1 * float(i)), 1.36 + 0.24 * float(i), -0.05 + sin(a) * (0.3 - 0.1 * float(i))), Vector3(0.1, 0.075, 0.1), _m(tc, {"roughness": 0.5}), Vector3.ZERO, false, 12)
	# big teapot / jar
	MeshKit.sphere(self, pos + Vector3(0.48, 1.32, 0.05), Vector3(0.26, 0.24, 0.26), _m(accent.lerp(cream, 0.2), {"roughness": 0.3, "specular": 0.6}), Vector3.ZERO, true, 20)
	MeshKit.torus(self, pos + Vector3(0.48, 1.48, 0.05), 0.13, 0.18, _m(Color("#E8BC62"), {"roughness": 0.3, "metallic": 0.6}), Vector3.ZERO, false)
	MeshKit.cone(self, pos + Vector3(0.76, 1.34, 0.05), 0.07, 0.02, 0.24, _m(accent.lerp(cream, 0.2), {"roughness": 0.35}), Vector3(0, 0, -PI * 0.5), 12)
	MeshKit.paw(self, pos + Vector3(0, 1.125, 0.34), 0.3, _m(Color("#3B2A26"), {"roughness": 0.45}), Vector3(PI * 0.5, 0, 0))
	# solid: body + slab footprint, then cake stand + teapot poking above the top
	var sb := _add_solid("treat_counter", pos)
	_shape_box(sb, Vector3(0, 0.56, 0), Vector3(2.35, 1.12, 1.15))
	_shape_cyl(sb, Vector3(-0.42, 1.37, -0.05), 0.44, 0.5)
	_shape_cyl(sb, Vector3(0.48, 1.34, 0.05), 0.27, 0.44)

func _mirror(pos: Vector3, yaw: float, accent: Color, cream: Color) -> void:
	var g := Node3D.new()
	add_child(g)
	g.position = pos
	g.rotation.y = yaw
	# standing oval mirror with gold frame + hat hooks
	MeshKit.torus(g, Vector3(0, 1.25, 0), 0.52, 0.7, _m(Color("#E8BC62"), {"roughness": 0.28, "metallic": 0.75}), Vector3(PI * 0.5, 0, 0), true)
	MeshKit.cylinder(g, Vector3(0, 1.25, -0.02), 0.58, 0.08, _m(Color("#CFE6EE"), {"roughness": 0.08, "specular": 0.8, "metallic": 0.35}), Vector3(PI * 0.5, 0, 0), 0.58, 32)
	MeshKit.soft_box(g, Vector3(0, 0.24, 0), Vector3(1.1, 0.48, 0.6), _m(accent.lerp(cream, 0.35), {"roughness": 0.6}), 0.45, Vector3.ZERO, 20, 8)
	for s in [-1, 1]:
		MeshKit.soft_box(g, Vector3(0.45 * float(s), 0.48, 0), Vector3(0.16, 0.96, 0.44), _m(Color("#C58C58"), {"roughness": 0.56}), 0.42, Vector3.ZERO, 14, 8)
	MeshKit.paw(g, Vector3(0, 0.32, 0.32), 0.26, _m(Color("#3B2A26"), {"roughness": 0.5}), Vector3(PI * 0.5, 0, 0))
	MeshKit.torus(g, Vector3(0.72, 1.0, 0), 0.12, 0.18, _m(Color("#E8BC62"), {"roughness": 0.3, "metallic": 0.7}), Vector3(PI * 0.5, 0, 0), false)
	MeshKit.sphere(g, Vector3(0.72, 1.0, 0.04), Vector3(0.07, 0.07, 0.05), _m(accent, {"roughness": 0.5}), Vector3.ZERO, false, 12)
	var sb := _add_solid("mirror", pos, yaw)
	_shape_box(sb, Vector3(0, 0.97, 0), Vector3(1.42, 1.94, 0.64))

func _music_corner(pos: Vector3, yaw: float, accent: Color, cream: Color) -> void:
	var g := Node3D.new()
	add_child(g)
	g.position = pos
	g.rotation.y = yaw
	# retro jukebox / record player on a wooden cabinet
	MeshKit.soft_box(g, Vector3(0, 0.45, 0), Vector3(1.15, 0.9, 0.72), _m(Color("#C58C58"), {"roughness": 0.56, "wood": true}), 0.42, Vector3.ZERO, 22, 10)
	MeshKit.soft_box(g, Vector3(0, 1.05, 0), Vector3(0.95, 0.65, 0.5), _m(accent.lerp(cream, 0.25), {"roughness": 0.38, "specular": 0.55}), 0.5, Vector3.ZERO, 22, 12)
	MeshKit.cylinder(g, Vector3(0, 1.1, 0.26), 0.3, 0.06, _m(Color("#2C2230"), {"roughness": 0.3}), Vector3(PI * 0.5, 0, 0), 0.3, 26, false)
	MeshKit.torus(g, Vector3(0, 1.1, 0.3), 0.18, 0.25, _m(Color("#FFD66B"), {"emission": Color("#FFD66B"), "emission_energy": 1.2, "roughness": 0.35}), Vector3(PI * 0.5, 0, 0), false)
	for s in [-1, 1]:
		MeshKit.cylinder(g, Vector3(0.38 * float(s), 0.8, 0.37), 0.11, 0.08, _m(Color("#2C2230"), {"roughness": 0.4}), Vector3(PI * 0.5, 0, 0), 0.11, 20, false)
		MeshKit.cylinder(g, Vector3(0.38 * float(s), 0.8, 0.41), 0.07, 0.04, _m(Color("#FFE4A8"), {"emission": Color("#FFE4A8"), "emission_energy": 0.8}), Vector3(PI * 0.5, 0, 0), 0.07, 16, false)
	MeshKit.paw(g, Vector3(0, 0.52, 0.38), 0.28, _m(Color("#3B2A26"), {"roughness": 0.5}), Vector3(PI * 0.5, 0, 0))
	# floating music notes
	for k in 3:
		var npos := Vector3(-0.5 + 0.5 * float(k), 2.0 + 0.2 * float(k % 2), 0.1)
		MeshKit.sphere(g, npos, Vector3(0.12, 0.09, 0.05), _m(accent, {"emission": accent, "emission_energy": 0.7, "roughness": 0.4}), Vector3.ZERO, false, 14)
		MeshKit.soft_box(g, npos + Vector3(0.11, 0.2, 0), Vector3(0.045, 0.44, 0.045), _m(accent, {"emission": accent, "emission_energy": 0.7, "roughness": 0.4}), 0.4, Vector3.ZERO, 8, 4, false)
	var sb := _add_solid("music_corner", pos, yaw)
	_shape_box(sb, Vector3(0, 0.69, 0.02), Vector3(1.26, 1.38, 0.88))

func _grand_piano(pos: Vector3, velvet: Color, cream: Color, gold: Color, yaw: float = -0.45) -> void:
	var g := Node3D.new()
	add_child(g)
	g.position = pos
	g.rotation.y = yaw
	# body: big rounded glossy black/wood shape + open lid + keys
	MeshKit.soft_box(g, Vector3(0, 0.82, -0.25), Vector3(2.1, 0.52, 1.5), _m(Color("#2A2230"), {"roughness": 0.16, "specular": 0.65, "clearcoat": 0.8, "clearcoat_roughness": 0.1}), 0.52, Vector3.ZERO, 26, 12)
	MeshKit.soft_box(g, Vector3(0, 1.28, -0.6), Vector3(1.9, 0.14, 1.0), _m(Color("#3B2E48"), {"roughness": 0.2, "specular": 0.6}), 0.5, Vector3(-0.32, 0, 0), 24, 10)
	# white key rail facing room (+Z side)
	for k in 8:
		MeshKit.soft_box(g, Vector3(-0.78 + 0.22 * float(k), 0.78, 0.64), Vector3(0.2, 0.16, 0.72), _m(cream, {"roughness": 0.24, "specular": 0.6}), 0.4, Vector3.ZERO, 14, 6, false)
	for k in [1, 3, 5, 6]:
		MeshKit.soft_box(g, Vector3(-0.78 + 0.22 * float(k) + 0.11, 0.9, 0.5), Vector3(0.12, 0.13, 0.42), _m(Color("#1E1830"), {"roughness": 0.2, "specular": 0.6}), 0.4, Vector3.ZERO, 12, 5, false)
	MeshKit.soft_box(g, Vector3(0, 0.72, 0.98), Vector3(2.15, 0.12, 0.28), _m(gold, {"roughness": 0.3, "metallic": 0.7}), 0.42, Vector3.ZERO, 18, 6, false)
	for s in [-1, 1]:
		MeshKit.soft_box(g, Vector3(0.86 * float(s), 0.38, 0.55), Vector3(0.18, 0.76, 0.18), _m(Color("#2A2230"), {"roughness": 0.28, "specular": 0.5}), 0.42, Vector3.ZERO, 14, 8)
		MeshKit.soft_box(g, Vector3(0.86 * float(s), 0.22, 0.8), Vector3(0.28, 0.12, 0.28), _m(gold, {"roughness": 0.3, "metallic": 0.7}), 0.42, Vector3.ZERO, 12, 6)
	# sheet music stand + notes
	MeshKit.soft_box(g, Vector3(0, 1.0, 0.48), Vector3(0.62, 0.44, 0.05), _m(cream, {"roughness": 0.7}), 0.35, Vector3(-0.2, 0, 0), 12, 6, false)
	for k in 3:
		MeshKit.soft_box(g, Vector3(-0.16 + 0.16 * float(k), 1.01, 0.515), Vector3(0.08, 0.03, 0.03), _m(Color("#5A4A6E"), {"roughness": 0.6}), 0.4, Vector3.ZERO, 8, 4, false)
	# velvet stool
	MeshKit.cylinder(g, Vector3(0, 0.5, 1.38), 0.38, 0.22, _m(velvet, {"roughness": 0.9}), Vector3.ZERO, 0.38, 24)
	MeshKit.cylinder(g, Vector3(0, 0.24, 1.38), 0.09, 0.5, _m(gold, {"roughness": 0.3, "metallic": 0.7}), Vector3.ZERO, 0.09, 14)
	# solid: piano body + raised lid + key bed (walkable at 0.86 m) + stool
	var sb := _add_solid("grand_piano", pos, yaw)
	_shape_box(sb, Vector3(0, 0.56, -0.25), Vector3(2.15, 1.12, 1.5))
	_shape_box(sb, Vector3(0, 1.32, -0.6), Vector3(1.95, 0.52, 1.1))
	_shape_box(sb, Vector3(0, 0.44, 0.84), Vector3(2.15, 0.88, 0.76))
	_shape_cyl(sb, Vector3(0, 0.31, 1.38), 0.42, 0.62)

func _record_cabinet(pos: Vector3, yaw: float) -> void:
	var g := Node3D.new()
	add_child(g)
	g.position = pos
	g.rotation.y = yaw
	MeshKit.soft_box(g, Vector3(0, 0.42, 0), Vector3(1.7, 0.84, 0.9), _m(Color("#6E4438"), {"roughness": 0.55, "wood": true}), 0.42, Vector3.ZERO, 22, 10)
	MeshKit.cylinder(g, Vector3(0, 0.9, 0), 0.42, 0.1, _m(Color("#2C2230"), {"roughness": 0.32}), Vector3.ZERO, 0.42, 28)
	MeshKit.cylinder(g, Vector3(0, 0.96, 0), 0.16, 0.04, _m(Color("#7A2F48"), {"roughness": 0.5}), Vector3.ZERO, 0.16, 20)
	MeshKit.cylinder(g, Vector3(0.43, 1.02, 0.1), 0.025, 0.48, _m(Color("#E8BC62"), {"roughness": 0.3, "metallic": 0.75}), Vector3(0.5, 0, -0.6), 0.02, 10)
	# little brass record sleeve rack on the front
	MeshKit.soft_box(g, Vector3(-0.45, 0.5, 0.46), Vector3(0.52, 0.52, 0.06), _m(Color("#C25A7A"), {"roughness": 0.55}), 0.3, Vector3.ZERO, 14, 6, false)
	var sb := _add_solid("record_cabinet", pos, yaw)
	_shape_box(sb, Vector3(0, 0.42, 0), Vector3(1.74, 0.84, 0.94))
	_shape_cyl(sb, Vector3(0, 0.92, 0), 0.42, 0.18)

func _photo_spot(pos: Vector3, accent: Color, cream: Color) -> void:
	var g := Node3D.new()
	add_child(g)
	g.position = pos
	g.rotation.y = 0.22
	# arched photo backdrop with paw + stars
	MeshKit.arc(g, Vector3(0, 0.02, 0), 1.3, 1.62, 0.14, _m(accent.lerp(cream, 0.3), {"roughness": 0.5, "double_sided": true}), 0.0, PI, 26)
	MeshKit.soft_box(g, Vector3(0, 1.34, -0.06), Vector3(2.66, 2.68, 0.16), _m(accent.lerp(cream, 0.55), {"roughness": 0.72}), 0.5, Vector3.ZERO, 26, 12)
	for k in 6:
		var a := -PI * 0.82 + PI * 0.64 * float(k) / 5.0
		MeshKit.sphere(g, Vector3(cos(a) * 1.36, 1.32 + sin(a) * 1.36, 0.06), Vector3(0.13, 0.13, 0.08), _m(Color("#FFE08A"), {"emission": Color("#FFE08A"), "emission_energy": 1.3, "roughness": 0.4}), Vector3.ZERO, false, 14)
	MeshKit.paw(g, Vector3(0, 1.9, 0.06), 0.62, _m(accent.darkened(0.22), {"roughness": 0.55}), Vector3(PI * 0.5, 0, 0))
	# camera on tripod facing the cat
	MeshKit.soft_box(g, Vector3(-0.9, 0.96, 1.05), Vector3(0.44, 0.32, 0.3), _m(Color("#3B3450"), {"roughness": 0.36, "metallic": 0.45}), 0.4, Vector3.ZERO, 16, 8)
	MeshKit.cylinder(g, Vector3(-0.9, 0.96, 1.22), 0.14, 0.12, _m(Color("#262233"), {"roughness": 0.2}), Vector3(PI * 0.5, 0, 0), 0.14, 20)
	MeshKit.torus(g, Vector3(-0.9, 0.96, 1.29), 0.1, 0.145, _m(Color("#E8BC62"), {"roughness": 0.3, "metallic": 0.7}), Vector3(PI * 0.5, 0, 0), false)
	MeshKit.cylinder(g, Vector3(-0.9, 0.48, 1.05), 0.045, 0.7, _m(Color("#4A4258"), {"roughness": 0.4, "metallic": 0.4}), Vector3.ZERO, 0.045, 12)
	for k in 3:
		var a2 := TAU * float(k) / 3.0 + 0.3
		MeshKit.cylinder(g, Vector3(-0.9 + cos(a2) * 0.2, 0.2, 1.05 + sin(a2) * 0.2), 0.035, 0.52, _m(Color("#4A4258"), {"roughness": 0.4, "metallic": 0.4}), Vector3(sin(a2) * 0.45, 0, -cos(a2) * 0.45), 0.035, 10)
	MeshKit.cylinder(g, Vector3(0, 0.015, 0.5), 1.35, 0.03, _m(accent.lerp(cream, 0.45), {"roughness": 0.85}), Vector3.ZERO, 1.35, 36, false)
	MeshKit.torus(g, Vector3(0, 0.035, 0.5), 1.2, 1.34, _m(cream, {"roughness": 0.7}), Vector3.ZERO, false)
	# solid: backdrop arch/board (3.24 m wide at floor) + tripod column
	var sb := _add_solid("photo_spot", pos, 0.22)
	_shape_box(sb, Vector3(0, 1.34, -0.05), Vector3(3.26, 2.68, 0.36))
	_shape_cyl(sb, Vector3(-0.9, 0.6, 1.05), 0.36, 1.2)

func _seat(pos: Vector3, radius: float, height: float, color: Color) -> void:
	MeshKit.cylinder(self, pos + Vector3(0, height * 0.5, 0), radius, height, _m(color.lerp(Color("#FFF4DF"), 0.16), {"roughness": 0.88}), Vector3.ZERO, radius * 0.92, 28)
	MeshKit.cylinder(self, pos + Vector3(0, height * 0.86, 0), radius * 0.86, height * 0.38, _m(color.lerp(Color("#FFF4DF"), 0.28), {"roughness": 0.9}), Vector3.ZERO, radius * 0.72, 28)
	MeshKit.paw(self, pos + Vector3(0, height + 0.002, radius * 0.32), radius * 0.42, _m(color.darkened(0.25), {"roughness": 0.7}), Vector3(0, PI, 0))
	var sb := _add_solid("cushion", pos)
	_shape_cyl(sb, Vector3(0, height * 0.52, 0), radius + 0.02, height + 0.04)

func _shell(pos: Vector3, color: Color) -> void:
	MeshKit.sphere(self, pos + Vector3(0, 0.36, 0), Vector3(0.62, 0.34, 0.55), _m(color, {"roughness": 0.6}), Vector3.ZERO, true, 20)
	# ribbed inner cushion so the shell reads as a seat
	MeshKit.sphere(self, pos + Vector3(0, 0.55, 0.02), Vector3(0.4, 0.16, 0.34), _m(color.lerp(Color("#FFF4DF"), 0.35), {"roughness": 0.85}), Vector3.ZERO, false, 18)
	MeshKit.paw(self, pos + Vector3(0, 0.4, 0.42), 0.26, _m(color.darkened(0.25), {"roughness": 0.7}), Vector3(0, PI, 0))
	var sb := _add_solid("shell_seat", pos)
	_shape_cyl(sb, Vector3(0, 0.36, 0), 0.62, 0.72)

func _plant(pos: Vector3) -> void:
	MeshKit.cylinder(self, pos + Vector3(0, 0.3, 0), 0.3, 0.6, _m(Color("#D98A62"), {"roughness": 0.75}), Vector3.ZERO, 0.38, 18)
	for k in 4:
		var a := TAU * float(k) / 4.0 + 0.4
		MeshKit.sphere(self, pos + Vector3(cos(a) * 0.26, 0.88 + 0.1 * float(k % 2), sin(a) * 0.26), Vector3(0.28, 0.4, 0.18), _m(Color("#6FBF6A"), {"roughness": 0.8}), Vector3(0.2 * sin(a), 0, 0.2 * cos(a)), false, 14)
	var sb := _add_solid("plant", pos)
	_shape_cyl(sb, Vector3(0, 0.62, 0), 0.42, 1.24)

func _cafe_table(pos: Vector3, amber: Color, cream: Color, coral: Color, with_parasol: bool = true) -> void:
	MeshKit.cylinder(self, pos + Vector3(0, 0.7, 0), 0.62, 0.1, _m(cream, {"roughness": 0.45, "specular": 0.5}), Vector3.ZERO, 0.62, 28)
	MeshKit.cylinder(self, pos + Vector3(0, 0.36, 0), 0.08, 0.7, _m(Color("#B9854E"), {"roughness": 0.4, "metallic": 0.35}), Vector3.ZERO, 0.08, 14)
	MeshKit.cylinder(self, pos + Vector3(0, 0.04, 0), 0.34, 0.08, _m(Color("#B9854E"), {"roughness": 0.4, "metallic": 0.35}), Vector3.ZERO, 0.34, 20)
	if with_parasol:
		# parasol
		MeshKit.cylinder(self, pos + Vector3(0, 1.5, 0), 0.04, 1.6, _m(Color("#B9854E"), {"roughness": 0.5}), Vector3.ZERO, 0.04, 10)
		MeshKit.cone(self, pos + Vector3(0, 2.35, 0), 1.15, 0.08, 0.55, _m(amber.lerp(cream, 0.25), {"roughness": 0.7}), Vector3.ZERO, 28)
		for k in 6:
			var a := TAU * float(k) / 6.0
			MeshKit.cone(self, pos + Vector3(cos(a) * 0.56, 2.08, sin(a) * 0.56), 0.56, 0.06, 0.5, _m(coral if k % 2 == 0 else cream, {"roughness": 0.7}), Vector3(0.42 * sin(a), 0, -0.42 * cos(a)), 18)
	# cups + croissant plate
	MeshKit.cylinder(self, pos + Vector3(0.2, 0.79, 0.16), 0.12, 0.1, _m(Color("#FFF8EE"), {"roughness": 0.35}), Vector3.ZERO, 0.1, 16)
	MeshKit.cylinder(self, pos + Vector3(-0.2, 0.755, -0.1), 0.28, 0.04, _m(Color("#FFF8EE"), {"roughness": 0.4}), Vector3.ZERO, 0.28, 20)
	for k in 2:
		MeshKit.sphere(self, pos + Vector3(-0.26 + 0.14 * float(k), 0.82, -0.12 + 0.08 * float(k)), Vector3(0.14, 0.09, 0.1), _m(Color("#E8B66A"), {"roughness": 0.75}), Vector3(0, 0.5 * float(k), 0.2), false, 14)
	# two chairs (solid)
	for s in [-1, 1]:
		var cx := pos.x + 0.95 * float(s)
		MeshKit.soft_box(self, Vector3(cx, 0.45, pos.z + 0.1 * float(s)), Vector3(0.62, 0.1, 0.62), _m(amber.lerp(cream, 0.2), {"roughness": 0.62}), 0.42, Vector3.ZERO, 18, 8)
		MeshKit.soft_box(self, Vector3(cx + 0.22 * float(s), 0.84, pos.z), Vector3(0.12, 0.78, 0.62), _m(amber.lerp(cream, 0.2), {"roughness": 0.62}), 0.45, Vector3.ZERO, 16, 8)
		for lx in [-0.22, 0.22]:
			for lz in [-0.22, 0.22]:
				MeshKit.cylinder(self, Vector3(cx + lx, 0.2, pos.z + lz), 0.04, 0.42, _m(Color("#B9854E"), {"roughness": 0.45}), Vector3.ZERO, 0.04, 10)
	# solid: round table top + stem footprint, both chairs (seat and back), parasol pole
	var sb := _add_solid("cafe_table", pos)
	_shape_cyl(sb, Vector3(0, 0.38, 0), 0.64, 0.76)
	if with_parasol:
		_shape_cyl(sb, Vector3(0, 1.5, 0), 0.07, 1.5)
	for s in [-1, 1]:
		var lx2: float = 0.95 * float(s)
		var lz2: float = 0.1 * float(s)
		_shape_box(sb, Vector3(lx2, 0.25, lz2), Vector3(0.68, 0.5, 0.68))
		_shape_box(sb, Vector3(lx2 + 0.22 * float(s), 0.615, 0.0), Vector3(0.16, 1.23, 0.66))

# --- interaction -----------------------------------------------------------

func _physics_process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	_prompt_tick += delta
	if _prompt_tick < 0.08:
		return
	_prompt_tick = 0.0
	var best_kind := ""
	var best_dist := 999.0
	var pp := player.global_position
	for kind in stations.keys():
		var st: Dictionary = stations[kind]
		var sp: Vector3 = st["pos"]
		var d := Vector2(pp.x - sp.x, pp.z - sp.z).length()
		if d <= float(st.get("radius", 1.25)) and d < best_dist:
			best_dist = d
			best_kind = kind
	var txt := ""
	if best_kind != "":
		txt = Loc.t(str(stations[best_kind]["label"]))
	if txt != prompt_text or best_kind != prompt_kind:
		prompt_text = txt
		prompt_kind = best_kind
		prompt_changed.emit(prompt_text, prompt_kind)

func _on_interact() -> void:
	if prompt_kind == "":
		return
	if prompt_kind == "leave":
		interaction.emit("leave")
	else:
		interaction.emit(prompt_kind)

func _on_player_fell_out() -> void:
	_respawn_player()

func _respawn_player() -> void:
	if player == null or not is_instance_valid(player):
		return
	player.spawn_at(SPAWN_POS, SPAWN_YAW)
	player.camera_rig = camera
	if camera != null and is_instance_valid(camera):
		camera.yaw = SPAWN_YAW
		camera.pitch_elev_deg = ChaseCamera.ELEV_DEG
		camera.snap()

func _process(delta: float) -> void:
	_t += delta
	if player != null and is_instance_valid(player):
		# Last-resort guard only: real walls + furniture do the containment. If the
		# cat somehow ends up outside the room or under the floor, bring it home.
		var p := player.global_position
		if p.y < -0.35 or p.x < -5.05 or p.x > 5.05 or p.z < -4.3 or p.z > 4.8:
			_respawn_player()
	# gentle idle animation for pals
	for i in pals.size():
		if pals[i] != null and is_instance_valid(pals[i]) and not (pals[i] as CatRig).is_emoting():
			pals[i].play_emote("wave", true)

func play_emote(id: String) -> void:
	if player != null and is_instance_valid(player):
		player.play_emote(id, false)
		AudioDir.play_emote(id)

func react_treat(treat_id: String, shared: bool = false) -> void:
	if player == null:
		return
	player.rig.play_emote("cheer", false)
	AudioDir.play_meow(str(player.cat_def.get("id", "tigrou")), 1.08)
	AudioDir.play_sfx("treat", 1, -4.0)
	var target_pos := player.global_position + Vector3(0, 1.15, 0)
	var kind := "cookie"
	for t in Catalog.TREATS:
		if t["id"] == treat_id:
			kind = str(t.get("icon", "cookie"))
	for p in Catalog.PLATTERS:
		if p["id"] == treat_id:
			kind = "platter"
	_spawn_treat_fx(target_pos, kind)
	if shared:
		for i in pals.size():
			if pals[i] != null and is_instance_valid(pals[i]):
				pals[i].play_emote("cheer", false)
				_spawn_treat_fx((pals[i] as Node3D).global_position + Vector3(0, 1.0, 0), kind)

func _spawn_treat_fx(at: Vector3, kind: String) -> void:
	var root := Node3D.new()
	add_child(root)
	root.position = at
	# simple iconic treat shape
	match kind:
		"fish":
			MeshKit.soft_box(root, Vector3.ZERO, Vector3(0.42, 0.2, 0.16), _m(Color("#F58E82"), {"roughness": 0.5}), 0.6, Vector3.ZERO, 16, 8)
			MeshKit.sphere(root, Vector3(0.26, 0, 0), Vector3(0.16, 0.14, 0.1), _m(Color("#F58E82"), {"roughness": 0.5}), Vector3.ZERO, false, 12)
		"boba":
			MeshKit.cylinder(root, Vector3.ZERO, 0.18, 0.34, _m(Color("#C6A0E6"), {"roughness": 0.2, "transparent": true, "alpha": 0.8}), Vector3.ZERO, 0.2, 18)
			for k in 3:
				MeshKit.sphere(root, Vector3(-0.06 + 0.06 * float(k), -0.08, 0.05 * float(k % 2)), Vector3(0.06, 0.06, 0.06), _m(Color("#3B2748"), {"roughness": 0.2}), Vector3.ZERO, false, 10)
		"honey":
			MeshKit.sphere(root, Vector3.ZERO, Vector3(0.22, 0.17, 0.22), _m(Color("#F0BE5A"), {"roughness": 0.25, "specular": 0.6}), Vector3.ZERO, false, 18)
			MeshKit.torus(root, Vector3(0, 0.12, 0), 0.09, 0.14, _m(Color("#FFF0C8"), {"roughness": 0.5}), Vector3.ZERO, false)
		"kiwi":
			MeshKit.cylinder(root, Vector3.ZERO, 0.22, 0.12, _m(Color("#8A5A3A"), {"roughness": 0.8}), Vector3.ZERO, 0.22, 20)
			MeshKit.cylinder(root, Vector3(0, 0.07, 0), 0.2, 0.04, _m(Color("#9CCB74"), {"roughness": 0.4}), Vector3.ZERO, 0.2, 20)
		"platter":
			MeshKit.cylinder(root, Vector3(0, -0.08, 0), 0.5, 0.08, _m(Color("#FFF4DF"), {"roughness": 0.35}), Vector3.ZERO, 0.5, 28)
			for k in 5:
				var a := TAU * float(k) / 5.0
				MeshKit.sphere(root, Vector3(cos(a) * 0.28, 0.06, sin(a) * 0.28), Vector3(0.14, 0.1, 0.14), _m([Color("#F58E82"), Color("#E8C68C"), Color("#F0BE5A"), Color("#9CCB74"), Color("#F2B8C4")][k], {"roughness": 0.55}), Vector3.ZERO, false, 12)
		_:
			MeshKit.cylinder(root, Vector3.ZERO, 0.22, 0.12, _m(Color("#E8C68C"), {"roughness": 0.7}), Vector3.ZERO, 0.22, 22)
			for k in 4:
				var a2 := TAU * float(k) / 4.0
				MeshKit.sphere(root, Vector3(cos(a2) * 0.12, 0.07, sin(a2) * 0.12), Vector3(0.045, 0.035, 0.045), _m(Color("#8A5A34"), {"roughness": 0.6}), Vector3.ZERO, false, 8)
	root.scale = Vector3(0.3, 0.3, 0.3)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(root, "scale", Vector3.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(root, "position:y", at.y + 0.14, 0.9).set_trans(Tween.TRANS_SINE)
	tw.chain().tween_interval(0.55)
	tw.chain().tween_property(root, "scale", Vector3.ZERO, 0.25)
	tw.chain().tween_callback(root.queue_free)
	# hearts / sparkles
	for k in 6:
		var s := MeshKit.sphere(root, Vector3(cos(TAU * float(k) / 6.0) * 0.36, 0.18 + 0.08 * float(k % 2), sin(TAU * float(k) / 6.0) * 0.36), Vector3(0.055, 0.055, 0.055), _m([Color("#FF8FA8"), Color("#FFD66B"), Color("#FFF4DF")][k % 3], {"emission": Color("#FFD66B"), "emission_energy": 1.6, "roughness": 0.4, "unshaded": true}), Vector3.ZERO, false, 10)
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tw2 := create_tween().set_parallel(true)
		tw2.tween_property(s, "position:y", s.position.y + 0.45, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw2.tween_property(s, "scale", Vector3.ZERO, 0.55).set_delay(0.18)
		tw2.chain().tween_callback(s.queue_free)

func photo_pose() -> void:
	if player != null and is_instance_valid(player):
		player.rig.play_emote("pose", false)
		player.facing_yaw = 0.0
		player.rig.rotation.y = PI
		AudioDir.play_emote("pose")
	for p in pals:
		if p != null and is_instance_valid(p):
			p.play_emote("cheer", true)

func music_corner() -> void:
	if player != null and is_instance_valid(player):
		player.rig.play_emote("keys", false)
		for k in 4:
			var n: int = [0, 2, 4, 5][k]
			AudioDir.play_contact("playable-piano", "note", n, -3.0)
			await get_tree().create_timer(0.17, false).timeout
	AudioDir.play_emote("keys")

func fling_stars(origin: Vector3) -> void:
	pass
