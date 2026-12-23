extends Node3D
## Playtest-2 cat cast capture runner (hidden desktop only, via tools/hidden_run.ps1).
## Usage:
##   res://tests/cat_capture2.tscn -- --out=redo-state/cats2 [--only=lineup,roster,tigrou,scuba,wardrobe]
## Outputs into redo-state/cats2/:
##   <id>-front.png / <id>-back.png / <id>-34.png / <id>-motion.png  (12 playable + companion + Boiler)
##   tigrou-front.png / tigrou-rear.png / tigrou-34.png / tigrou-side.png  (1920x1080 turnaround)
##   all-12-lineup.png, wardrobe-fit-all12.png, scuba-title-strip.png

const STUDIO_BG := Color("#2E2C34")
const FLOOR_COL := Color("#433F42")
const KEY_COL := Color("#FFF0DA")
const FILL_COL := Color("#C5D4FF")
const RIM_COL := Color("#FFD6A4")
const PLAYABLE_KINDS := ["original", "bonus"]
const WARDROBE_EQ := {"head": "chicken-hood", "eyes": "office-specs", "body": "berry-cape", "back": "astro-pack", "paws": "piano-mittens"}

var out_dir := "redo-state/cats2"
var only: PackedStringArray = []
var holder: Node3D
var camera: Camera3D
var _cat_cache := {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
		elif a.begins_with("--only="):
			only = a.get_slice("=", 1).split(",")
	call_deferred("_run")

func _want(tag: String) -> bool:
	return only.is_empty() or only.has(tag) or only.has("all")

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _all_cats() -> Array:
	if _cat_cache.is_empty() and Catalog != null:
		for c in Catalog.CATS:
			_cat_cache[str(c["id"])] = c
	return Catalog.CATS

func _cat(id: String) -> Dictionary:
	_all_cats()
	return _cat_cache.get(id, {})

func _playable_ids() -> Array:
	var ids: Array = []
	for c in _all_cats():
		if str(c.get("kind", "")) in PLAYABLE_KINDS:
			ids.append(str(c["id"]))
	return ids

func _roster_ids() -> Array:
	var ids := _playable_ids()
	ids.append("companion")
	ids.append("boiler-cat")
	return ids

func _abs(p: String) -> String:
	if p.is_absolute_path():
		return p
	return ProjectSettings.globalize_path("res://").path_join(p).simplify_path()

# ---------------------------------------------------------------------------
# Studio
# ---------------------------------------------------------------------------
func _setup_studio() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = STUDIO_BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#8B87A2")
	env.ambient_light_energy = 0.72
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.32
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.ssao_enabled = true
	env.ssao_radius = 0.35
	env.ssao_intensity = 1.3
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.03
	env.adjustment_saturation = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.light_color = KEY_COL
	key.light_energy = 1.22
	key.rotation_degrees = Vector3(-42.0, 34.0, 0.0)
	key.shadow_enabled = true
	key.shadow_blur = 4.0
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 12.0
	key.light_angular_distance = 2.4
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.light_color = FILL_COL
	fill.light_energy = 0.62
	fill.rotation_degrees = Vector3(-16.0, -52.0, 0.0)
	fill.shadow_enabled = false
	add_child(fill)
	var rim := DirectionalLight3D.new()
	rim.light_color = RIM_COL
	rim.light_energy = 1.05
	rim.rotation_degrees = Vector3(-24.0, 158.0, 0.0)
	rim.shadow_enabled = false
	add_child(rim)
	var floor_mi := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 9.0
	disc.bottom_radius = 9.0
	disc.height = 0.04
	disc.radial_segments = 64
	disc.rings = 1
	floor_mi.mesh = disc
	floor_mi.material_override = MeshKit.mat(FLOOR_COL, {"roughness": 0.86, "specular": 0.16, "rim": 0.0})
	floor_mi.position = Vector3(0, -0.0205, 0)
	add_child(floor_mi)
	camera = Camera3D.new()
	camera.fov = 28.0
	camera.near = 0.05
	camera.far = 60.0
	camera.current = true
	add_child(camera)
	holder = Node3D.new()
	holder.name = "Cats"
	add_child(holder)

func _aim_cam(yaw: float, dist: float, height: float, target: Vector3, fov: float = 28.0) -> void:
	camera.fov = fov
	camera.position = target + Vector3(sin(yaw) * dist, height, cos(yaw) * dist)
	camera.look_at(target, Vector3.UP)

func _clear_holder() -> void:
	if holder == null:
		return
	for c in holder.get_children():
		holder.remove_child(c)
		c.queue_free()
	for l in get_children():
		if l is Label3D:
			remove_child(l)
			l.queue_free()

func _spawn(id: String, pos: Vector3 = Vector3.ZERO, yaw: float = 0.0, equipped: Variant = null, processing: bool = false) -> CatRig:
	var def := _cat(id)
	var opts: Dictionary = {"preview": false}
	if equipped is Dictionary:
		opts["equipped"] = equipped
	var rig := CatBuilder.build(def, opts)
	if rig == null:
		return null
	if not processing:
		rig.set_process(false)
		rig.set_physics_process(false)
	holder.add_child(rig)
	rig.position = pos
	rig.rotation = Vector3(0, yaw, 0)
	return rig

func _ensure_dir(p: String) -> void:
	DirAccess.make_dir_recursive_absolute(p)

func _grab(name: String, crop_sq: int = 0, resize_sq: int = 0, bg: Color = STUDIO_BG) -> Image:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null:
		push_error("null viewport image for " + name)
		return null
	img.convert(Image.FORMAT_RGBA8)
	var d := _abs(out_dir)
	_ensure_dir(d)
	if crop_sq > 0:
		var side := mini(crop_sq, mini(img.get_width(), img.get_height()))
		var offx := (img.get_width() - side) / 2
		var offy := (img.get_height() - side) / 2
		img = img.get_region(Rect2i(offx, offy, side, side))
		if resize_sq > 0 and resize_sq != side:
			img.resize(resize_sq, resize_sq, Image.INTERPOLATE_LANCZOS)
	var path := d.path_join(name + ".png")
	var err := img.save_png(path)
	print("CAT2_SHOT ", path, " ", img.get_size(), " err=", err)
	return img

func _yaw_of(angle: String) -> float:
	match angle:
		"front": return PI
		"back": return 0.0
		"34": return PI - 0.62
		"side": return PI * 0.5
		"34back": return 0.62
	return PI

func _pose_static_view(angle: String) -> void:
	match angle:
		"back":
			_aim_cam(0.0, 3.25, 0.86, Vector3(0, 0.48, 0.06), 28.0)
		"34":
			_aim_cam(PI - 0.62, 3.25, 0.74, Vector3(0, 0.47, 0.02), 28.0)
		"side":
			_aim_cam(PI * 0.5, 3.25, 0.70, Vector3(0, 0.47, 0.04), 28.0)
		"rear":
			_aim_cam(0.0, 3.25, 0.86, Vector3(0, 0.48, 0.06), 28.0)
		_:
			_aim_cam(PI, 3.25, 0.72, Vector3(0, 0.47, 0.03), 28.0)

func _grab_raw_square() -> Image:
	await _frames(2)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null:
		return null
	img.convert(Image.FORMAT_RGBA8)
	var side := mini(img.get_width(), img.get_height())
	return img.get_region(Rect2i((img.get_width() - side) / 2, (img.get_height() - side) / 2, side, side))

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
func _run() -> void:
	print("CAT2_START out=", _abs(out_dir), " only=", only)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_size(Vector2i(1920, 1080))
		await _frames(3)
	_setup_studio()
	await _frames(3)
	if _want("tigrou"):
		await _capture_tigrou()
	if _want("lineup"):
		await _capture_lineup()
	if _want("scuba"):
		await _capture_scuba()
	if _want("wardrobe"):
		await _capture_wardrobe()
	if _want("roster"):
		await _capture_roster()
	print("CAT2_DONE")
	get_tree().quit(0)

func _capture_tigrou() -> void:
	_clear_holder()
	_spawn("tigrou")
	for angle in ["front", "34", "side", "rear"]:
		_pose_static_view(angle)
		await _grab("tigrou-" + angle)
	_clear_holder()

func _capture_lineup() -> void:
	_clear_holder()
	var ids := _playable_ids()
	var per_row := 6
	for i in ids.size():
		var row := i / per_row
		var col := i % per_row
		var x := (float(col) - 2.5) * 1.16 + (0.0 if row == 0 else 0.36)
		var z := -0.55 + float(row) * 1.95
		_spawn(str(ids[i]), Vector3(x, 0, z))
		# top row: name above the cat; front row: caption printed on the floor in front of it
		var lpos := Vector3(x, 1.02, z + 0.05) if row == 1 else Vector3(x, 0.022, z - 0.63)
		var lab := MeshKit.label(self, str(_cat(str(ids[i])).get("name", ids[i])).to_upper(), lpos, 0.105, Color("#F6E7D2"), Vector3(0, PI, 0), 8, Color("#2A2228"), true, true)
		lab.no_depth_test = row == 1
	_aim_cam(PI, 8.9, 3.35, Vector3(0, 0.36, 0.45), 31.0)
	await _grab("all-12-lineup")
	_clear_holder()

func _capture_scuba() -> void:
	_clear_holder()
	var rig := _spawn("tigrou", Vector3.ZERO, 0.0, null, true)
	# Home 3/4 angle (camera on the cat's front-right, +x), nudged 9° more frontal so the
	# nose-plug + waving paw both read clearly in the 4-frame strip.
	_aim_cam(PI - 0.16, 3.30, 0.62, Vector3(0, 0.52, 0.0), 29.0)
	rig.play_emote("scuba", true)
	# cumulative t = 0.22, 0.60, 1.02, 1.80 s: wave right / left / right / left, knees closed / open / closed / open
	var waits := [0.22, 0.38, 0.42, 0.78]
	var frames: Array = []
	for wsec in waits:
		await _wait(wsec)
		frames.append(await _grab_raw_square())
	var strip := Image.create(1920, 480, false, Image.FORMAT_RGBA8)
	strip.fill(STUDIO_BG)
	for i in frames.size():
		var fr: Image = frames[i]
		if fr == null:
			continue
		fr.resize(480, 480, Image.INTERPOLATE_LANCZOS)
		strip.blit_rect(fr, Rect2i(0, 0, 480, 480), Vector2i(i * 480, 0))
	_ensure_dir(_abs(out_dir))
	var path := _abs(out_dir).path_join("scuba-title-strip.png")
	strip.save_png(path)
	print("CAT2_SCUBA ", path)
	_clear_holder()

func _capture_roster() -> void:
	for id in _roster_ids():
		_clear_holder()
		var rig := _spawn(id)
		if rig == null:
			continue
		for angle in ["front", "34", "back"]:
			_pose_static_view(angle)
			await _grab(id + "-" + angle, 1080, 1024)
		if not (id in ["companion", "boiler-cat"]):
			await _capture_motion_strip(id)
		_clear_holder()

func _capture_motion_strip(id: String) -> void:
	_clear_holder()
	var rig2 := _spawn(id, Vector3.ZERO, 0.0, null, true)
	_aim_cam(PI, 3.35, 0.84, Vector3(0, 0.52, 0.0), 30.0)
	var frames: Array = []
	rig2.play_emote("wave", false)
	await _wait(0.42)
	frames.append(await _grab_raw_square())
	rig2.play_emote("cheer", false)
	await _wait(0.36)
	frames.append(await _grab_raw_square())
	rig2.play_signature()
	await _wait(0.42)
	frames.append(await _grab_raw_square())
	rig2.clear_emote()
	rig2.set_motion(0.0, false, 5.5, false)
	rig2.jump()
	await _wait(0.20)
	frames.append(await _grab_raw_square())
	var strip := Image.create(1920, 480, false, Image.FORMAT_RGBA8)
	strip.fill(STUDIO_BG)
	for i in frames.size():
		var fr: Image = frames[i]
		if fr == null:
			continue
		fr.resize(480, 480, Image.INTERPOLATE_LANCZOS)
		strip.blit_rect(fr, Rect2i(0, 0, 480, 480), Vector2i(i * 480, 0))
	_ensure_dir(_abs(out_dir))
	var path := _abs(out_dir).path_join(id + "-motion.png")
	strip.save_png(path)
	print("CAT2_MOTION ", path)

# ---------------------------------------------------------------------------
# Wardrobe fit contact sheet (4x3 grid, 1024 px cells → 4096 wide)
# ---------------------------------------------------------------------------
func _capture_wardrobe() -> void:
	# 4x3 contact sheet, 1024 px per cat cell. Each cell shows FRONT + BACK of the same cat
	# wearing head+eyes+body+back+paws pieces, so every equipped slot is visible.
	var ids := _playable_ids()
	var cols := 4
	var rows := 3
	var cell_w := 1.72
	var cell_h := 1.56
	var title_h := 0.42
	var foot_h := 0.20
	var world_w := cols * cell_w
	var world_h := title_h + rows * cell_h + foot_h
	var px_w := 4096
	var px_h := int(round(px_w * world_h / world_w))
	var vp := SubViewport.new()
	vp.name = "WardrobeSheet"
	vp.size = Vector2i(px_w, px_h)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	add_child(vp)
	var world := Node3D.new()
	vp.add_child(world)
	# cream studio environment (matches the cosmetic_smoke contact sheets)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#EAD6BC")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#FFF0DF")
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.90
	env.glow_enabled = false
	env.ssao_enabled = true
	env.ssao_radius = 0.5
	env.ssao_intensity = 1.3
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var key := DirectionalLight3D.new()
	key.light_color = Color("#FFF2DF")
	key.light_energy = 1.02
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 30.0
	key.shadow_bias = 0.03
	key.directional_shadow_blend_splits = true
	world.add_child(key)
	key.look_at_from_position(Vector3(-4.5, world_h * 0.75 + 3.0, 9.0), Vector3(0.0, world_h * 0.48, 0.0), Vector3.UP)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("#EAF2FF")
	fill.light_energy = 0.18
	fill.shadow_enabled = false
	world.add_child(fill)
	fill.look_at_from_position(Vector3(6.0, world_h * 0.7 + 2.0, 6.0), Vector3(0.0, world_h * 0.45, 0.0), Vector3.UP)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = world_h
	cam.near = 0.05
	cam.far = 60.0
	cam.current = true
	world.add_child(cam)
	cam.position = Vector3(0.0, world_h * 0.5, 14.0)
	cam.rotation = Vector3.ZERO
	var m_shelf := MeshKit.mat(Color("#FFF7EA"), {"roughness": 0.55, "specular": 0.35, "rim": 0.2, "rim_tint": 0.5})
	var m_rim := MeshKit.mat(Color("#E7D2BA"), {"roughness": 0.7, "specular": 0.25})
	var m_shadow := MeshKit.mat(Color("#3A2618"), {"roughness": 0.9, "transparent": true, "alpha": 0.18})
	var cat_scale := 0.84
	for i in ids.size():
		var cid := str(ids[i])
		var cdef := _cat(cid)
		var col := i % cols
		var row := i / cols
		var cell_cx := -world_w * 0.5 + (float(col) + 0.5) * cell_w
		var cell_top := world_h - title_h - float(row) * cell_h
		var base_y := cell_top - 1.28
		for view_i in 2:
			var front := view_i == 0
			var x := cell_cx + (-0.39 if front else 0.39)
			var rig := CatBuilder.build(cdef, {"equipped": WARDROBE_EQ})
			rig.set_process(false)
			rig.set_physics_process(false)
			world.add_child(rig)
			rig.position = Vector3(x, base_y, 0.0)
			rig.rotation.y = PI if front else 0.0
			rig.scale = Vector3.ONE * cat_scale
			var sh := MeshKit.cylinder(world, Vector3(x, base_y + 0.004, 0.01), 0.22, 0.004, m_shadow, Vector3.ZERO, 0.22, 28, false)
			sh.scale = Vector3(1.0, 1.0, 0.82)
		var shelf := MeshKit.cylinder(world, Vector3(cell_cx, base_y - 0.030, 0.0), 0.82, 0.06, m_shelf, Vector3.ZERO, 0.82, 44)
		shelf.scale = Vector3(1.0, 1.0, 0.55)
		var rim := MeshKit.torus(world, Vector3(cell_cx, base_y - 0.006, 0.0), 0.74, 0.825, m_rim)
		rim.scale = Vector3(1.0, 1.0, 0.55)
		rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		MeshKit.label(world, "FRONT", Vector3(cell_cx - 0.39, base_y - 0.085, 0.25), 0.031, Color("#8A7462"), Vector3.ZERO, 0, Color("#EAD6BC"), true, true)
		MeshKit.label(world, "BACK", Vector3(cell_cx + 0.39, base_y - 0.085, 0.25), 0.031, Color("#8A7462"), Vector3.ZERO, 0, Color("#EAD6BC"), true, true)
		MeshKit.label(world, str(cdef.get("name", cid)).to_upper(), Vector3(cell_cx, cell_top - 0.135, 0.6), 0.076, Color("#3E241C"), Vector3.ZERO, 0, Color("#F2E2CA"), true, true)
		MeshKit.label(world, str(cdef.get("coat", {}).get("pattern", "")) + " · " + str(cdef.get("coat", {}).get("tail_type", "")), Vector3(cell_cx, cell_top - 0.235, 0.6), 0.038, Color("#7A6250"), Vector3.ZERO, 0, Color("#EAD6BC"), true, true)
	MeshKit.label(world, "WARDROBE FIT · ALL 12 CATS", Vector3(0.0, world_h - title_h * 0.5 - 0.01, 0.8), 0.135, Color("#3E241C"), Vector3.ZERO, 0, Color("#F2E2CA"), true, true)
	MeshKit.label(world, "chicken-hood · office-specs · berry-cape · astro-pack · piano-mittens — bone-follow anchors on the shared legacy skeleton (front + back per cat)", Vector3(0.0, 0.085, 0.8), 0.046, Color("#7A6250"), Vector3.ZERO, 0, Color("#EAD6BC"), false, true)
	for k in 5:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var img: Image = vp.get_texture().get_image()
	var path := _abs(out_dir).path_join("wardrobe-fit-all12.png")
	var err := img.save_png(path)
	print("CAT2_WARDROBE ", path, " ", img.get_size(), " err=", err)
	vp.queue_free()
	await _frames(2)
