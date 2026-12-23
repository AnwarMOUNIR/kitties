extends Node3D
## Cat beauty capture + build/anim smoke runner (hidden desktop only).
## Usage (via tools/hidden_run.ps1):
##   res://tests/cat_beauty_runner.tscn -- --out=redo-state/cats --only=core
##   res://tests/cat_beauty_runner.tscn -- --out=redo-state/cats                 (everything)
##   res://tests/cat_beauty_runner.tscn -- --smoke=1                            (build/anim smoke only)
## Outputs 1920x1080 beauty boards, 1024x1024 per-cat roster fronts/backs/3-4,
## 1920x480 motion strips for the 12 playable cats, and an internal old-vs-new sheet.

const STUDIO_BG := Color("#2E2C34")
const FLOOR_COL := Color("#433F42")
const KEY_COL := Color("#FFF0DA")
const FILL_COL := Color("#C5D4FF")
const RIM_COL := Color("#FFD6A4")
const PLAYABLE_KINDS := ["original", "bonus"]

var out_dir := "redo-state/cats"
var only: PackedStringArray = []
var do_smoke := false
var do_roster := true
var do_core := true
var holder: Node3D
var camera: Camera3D
var roster_holder: Node3D
var _cat_cache := {}
var _labels: Array = []

func _ready() -> void:
	var arr := OS.get_cmdline_user_args()
	for i in arr.size():
		var a := arr[i]
		if a.begins_with("--out=") and a.get_slice("=", 1) != "":
			out_dir = a.get_slice("=", 1)
		elif a == "--out" and i + 1 < arr.size():
			out_dir = arr[i + 1]
		elif a.begins_with("--only=") and a.get_slice("=", 1) != "":
			only = a.get_slice("=", 1).split(",")
		elif a == "--only" and i + 1 < arr.size():
			only = arr[i + 1].split(",")
		elif a.begins_with("--smoke="):
			do_smoke = a.get_slice("=", 1) == "1"
		elif a == "--smoke":
			do_smoke = true
		elif a.begins_with("--roster="):
			do_roster = a.get_slice("=", 1) == "1"
		elif a.begins_with("--core="):
			do_core = a.get_slice("=", 1) == "1"
	call_deferred("_run")

func _abs(p: String) -> String:
	if p.is_absolute_path():
		return p
	return ProjectSettings.globalize_path("res://").path_join(p).simplify_path()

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

# ---------------------------------------------------------------------------
# Studio setup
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

	# soft studio sweep: big matte disc + subtle backdrop gradient plane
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
	var pos := target + Vector3(sin(yaw) * dist, height, cos(yaw) * dist)
	camera.position = pos
	camera.look_at(target, Vector3.UP)

func _clear_holder() -> void:
	if holder == null:
		return
	for c in holder.get_children():
		holder.remove_child(c)
		c.queue_free()

func _spawn_cat(id: String, pos: Vector3 = Vector3.ZERO, yaw: float = 0.0, as_playable: bool = true) -> CatRig:
	var def := _cat(id)
	if def.is_empty():
		push_error("unknown cat " + id)
		return null
	var rig := CatBuilder.build(def, {"preview": false})
	rig.set_process(false)
	rig.set_physics_process(false)
	holder.add_child(rig)
	rig.position = pos
	rig.rotation = Vector3(0, yaw, 0)
	return rig

func _cat_mesh_count(rig: Node) -> int:
	return rig.find_children("*", "MeshInstance3D", true, false).size()

func _ensure_dir(p: String) -> void:
	DirAccess.make_dir_recursive_absolute(p)

func _grab(name: String, sub: String = "", crop_sq: int = 0, resize_sq: int = 0) -> Image:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null:
		push_error("null viewport image for " + name)
		return null
	img.convert(Image.FORMAT_RGBA8)
	var d := _abs(out_dir)
	if sub != "":
		d = d.path_join(sub)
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
	print("CAT_SHOT ", path, " ", img.get_size(), " err=", err)
	return img

func _yaw_of(angle: String) -> float:
	match angle:
		"front":
			return PI
		"back":
			return 0.0
		"34":
			return PI - 0.62
		"side":
			return PI * 0.5
		"34back":
			return 0.62
	return PI

func _pose_static_view(angle: String) -> void:
	match angle:
		"back":
			_aim_cam(0.0, 3.05, 0.86, Vector3(0, 0.47, 0.02), 28.0)
		"34":
			_aim_cam(PI - 0.62, 3.05, 0.74, Vector3(0, 0.46, 0.01), 28.0)
		"side":
			_aim_cam(PI * 0.5, 3.05, 0.70, Vector3(0, 0.46, 0.01), 28.0)
		_:
			_aim_cam(PI, 3.05, 0.72, Vector3(0, 0.46, 0.0), 28.0)

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

func _run() -> void:
	var mode := "capture"
	if do_smoke and not do_core and not do_roster:
		mode = "smoke"
	print("CAT_BEAUTY_START out=", _abs(out_dir), " only=", only, " smoke=", do_smoke, " roster=", do_roster, " core=", do_core)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_size(Vector2i(1920, 1080))
		await _frames(3)
	if mode == "capture":
		_setup_studio()
		await _frames(3)
		if do_core:
			await _capture_core()
		if do_roster:
			await _capture_roster()
	if do_smoke:
		await _run_smoke()
	print("CAT_BEAUTY_DONE")
	get_tree().quit(0)

func _capture_core() -> void:
	# --- Tigrou: hero turnaround board (1920x1080) ---
	if _want("tigrou"):
		_clear_holder()
		_spawn_cat("tigrou")
		for angle in ["front", "34", "side", "rear"]:
			_pose_static_view("side" if angle == "rear" else angle)
			if angle == "rear":
				_aim_cam(0.0, 3.05, 0.84, Vector3(0, 0.47, 0.02), 28.0)
			await _grab("tigrou-" + angle)
		_clear_holder()
	# --- Supporting cats: front/hero board ---
	if _want("support"):
		for id in ["mochi", "miette", "flocon", "button"]:
			_clear_holder()
			_spawn_cat(id)
			_pose_static_view("front")
			await _grab(id + "-front")
		_clear_holder()
	# --- All 12 playable cats lineup ---
	if _want("lineup"):
		_clear_holder()
		var ids := _playable_ids()
		var per_row := 6
		for i in ids.size():
			var row := i / per_row
			var col := i % per_row
			var x := (float(col) - 2.5) * 1.02 + (0.0 if row == 0 else 0.42)
			var z := -0.45 + float(row) * 1.80
			_spawn_cat(str(ids[i]), Vector3(x, 0, z))
		_aim_cam(PI, 8.2, 3.25, Vector3(0, 0.30, 0.35), 31.0)
		await _grab("all-12-lineup")
		_clear_holder()
		_labels.clear()
	# --- internal-only old-vs-new comparison sheet ---
	if _want("compare"):
		await _capture_compare()

func _capture_compare() -> void:
	var canvas := Image.create(1920, 1080, false, Image.FORMAT_RGBA8)
	canvas.fill(Color("#26242B"))
	var old_front := "res://_legacy/pre-redo-20261216-1415/test-results/kitten-reference/front.png"
	var old_tabby := "res://_legacy/pre-redo-20261216-1415/test-results/kitchen-reference/tabby-front.png"
	if not FileAccess.file_exists(old_tabby):
		old_tabby = "res://_legacy/pre-redo-20261216-1415/test-results/tabby-front.png"
	for pair in [[old_front, 0], [old_tabby, 1]]:
		var p := _abs(str(pair[0]))
		if not FileAccess.file_exists(p):
			continue
		var im := Image.load_from_file(p)
		if im == null:
			continue
		im.convert(Image.FORMAT_RGBA8)
		if int(pair[1]) == 1:
			# crop the tabby in the legacy gameplay frame
			var cw := mini(300, im.get_width() - 500)
			im = im.get_region(Rect2i(530, 330, cw, mini(300, im.get_height() - 330)))
		im.resize(620, 620, Image.INTERPOLATE_LANCZOS)
		canvas.blit_rect(im, Rect2i(0, 0, 620, 620), Vector2i(20 + int(pair[1]) * 640, 230))
	# new tigrou closeup, square crop from the fresh front capture
	var new_path := _abs(out_dir).path_join("tigrou-front.png")
	if FileAccess.file_exists(new_path):
		var ni := Image.load_from_file(new_path)
		if ni != null:
			ni.convert(Image.FORMAT_RGBA8)
			var s := mini(ni.get_width(), ni.get_height())
			ni = ni.get_region(Rect2i((ni.get_width() - s) / 2, (ni.get_height() - s) / 2, s, s))
			ni.resize(620, 620, Image.INTERPOLATE_LANCZOS)
			canvas.blit_rect(ni, Rect2i(0, 0, 620, 620), Vector2i(1300, 230))
	_ensure_dir(_abs(out_dir))
	var cp := _abs(out_dir).path_join("comparison-old-vs-new.png")
	canvas.save_png(cp)
	print("CAT_COMPARE ", cp, " (internal only: old legacy refs left/middle vs new procedural Tigrou right)")

func _capture_roster() -> void:
	for id in _roster_ids():
		_clear_holder()
		var rig := _spawn_cat(id)
		if rig == null:
			continue
		# studio 3/4, front and rear views, 1024x1024 each
		for angle in ["front", "34", "back"]:
			_pose_static_view(angle)
			await _grab(id + "-" + angle, "roster", 1080, 1024)
		# motion strip for playable cats: 4 expressive beats (wave / cheer / pose / jump)
		if not (id in ["companion", "boiler-cat"]):
			await _capture_motion_strip(id, rig)
		_clear_holder()

func _capture_motion_strip(id: String, rig: CatRig) -> void:
	# fresh rig with processing enabled so the real CatRig animation drives the poses
	_clear_holder()
	var h2 := Node3D.new()
	add_child(h2)
	var rig2 := CatBuilder.build(_cat(id), {"preview": false})
	h2.add_child(rig2)
	_aim_cam(PI, 3.25, 0.84, Vector3(0, 0.52, 0.0), 30.0)
	var frames: Array = []
	# 1) wave (greeting)
	rig2.play_emote("wave", false)
	await _wait(0.42)
	frames.append(await _grab_raw_square())
	# 2) cheer (arms up, hop)
	rig2.play_emote("cheer", false)
	await _wait(0.36)
	frames.append(await _grab_raw_square())
	# 3) signature pose (per-cat personality)
	rig2.play_signature()
	await _wait(0.42)
	frames.append(await _grab_raw_square())
	# 4) jump apex
	rig2.clear_emote()
	rig2.set_motion(0.0, false, 5.5, false)
	rig2.jump()
	await _wait(0.20)
	frames.append(await _grab_raw_square())
	# compose 4 x 480 into a 1920x480 strip
	var strip := Image.create(1920, 480, false, Image.FORMAT_RGBA8)
	strip.fill(STUDIO_BG)
	for i in frames.size():
		var fr: Image = frames[i]
		if fr == null:
			continue
		fr.resize(480, 480, Image.INTERPOLATE_LANCZOS)
		strip.blit_rect(fr, Rect2i(0, 0, 480, 480), Vector2i(i * 480, 0))
	var d := _abs(out_dir).path_join("roster")
	_ensure_dir(d)
	var path := d.path_join(id + "-motion.png")
	strip.save_png(path)
	print("CAT_MOTION ", path, " beats=wave,cheer,signature,jump")
	h2.queue_free()
	await _frames(1)

func _grab_raw_square() -> Image:
	await _frames(2)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null:
		return null
	img.convert(Image.FORMAT_RGBA8)
	var side := mini(img.get_width(), img.get_height())
	return img.get_region(Rect2i((img.get_width() - side) / 2, (img.get_height() - side) / 2, side, side))

func _run_smoke() -> void:
	# Build every cat + companion + antagonist and burst every emote, locomotion, jump/land
	# and signature clip, asserting the rig contract (slots, parts, no script errors, mesh budget).
	var ok := 0
	var failed := 0
	var worst_meshes := 0
	for c in _all_cats():
		var id := str(c["id"])
		var rig := CatBuilder.build(c, {"preview": false})
		if rig == null:
			failed += 1
			print("CAT_SMOKE_FAIL build ", id)
			continue
		add_child(rig)
		rig.set_process(false)
		var meshes := _cat_mesh_count(rig)
		worst_meshes = maxi(worst_meshes, meshes)
		var problems: Array = []
		for slot in ["head", "eyes", "body", "back", "paws_l", "paws_r"]:
			if not rig.cosmetic_slots.has(slot) or rig.cosmetic_slots[slot] == null:
				problems.append("missing_slot_" + slot)
		for part in ["body_pivot", "head_pivot", "tail_pivot", "arm_l", "arm_r", "leg_l", "leg_r", "ear_l", "ear_r", "mouth_closed", "mouth_open"]:
			if rig.get(part) == null and not (part.begins_with("mouth_") and id == "microwave-kitty"):
				problems.append("missing_part_" + part)
		if meshes > 160:
			problems.append("mesh_budget_" + str(meshes))
		# emote burst
		for eid in rig.EMOTE_DURATIONS.keys():
			if not rig.play_emote(str(eid), false):
				problems.append("emote_reject_" + str(eid))
			for k in 6:
				rig._process(0.05)
		rig.play_signature()
		for k in 8:
			rig._process(0.05)
		rig.play_meow()
		for k in 12:
			rig._process(0.05)
		rig.set_motion(4.2, true, 0.0, false)
		for k in 10:
			rig._process(0.05)
		rig.jump()
		for k in 6:
			rig._process(0.05)
		rig.land(1.1)
		for k in 6:
			rig._process(0.05)
		rig.set_motion(0.0, true, 0.0, true)
		for k in 6:
			rig._process(0.05)
		rig.clear_emote()
		rig.set_motion(0.0, true, 0.0, false)
		for k in 3:
			rig._process(0.05)
		if problems.is_empty():
			ok += 1
			print("CAT_SMOKE_PASS ", id, " meshes=", meshes, " height=", snappedf(rig.visual_height, 0.001), " emotes=", rig.EMOTE_DURATIONS.size())
		else:
			failed += 1
			print("CAT_SMOKE_FAIL ", id, " problems=", problems)
		remove_child(rig)
		rig.free()
	print("CAT_SMOKE_SUMMARY built=", ok, " failed=", failed, " worst_meshes=", worst_meshes)
