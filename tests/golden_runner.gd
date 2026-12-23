extends Node
## Golden-room visual + route test runner (loaded by App only under --qa-golden).
## Runs in the real project context (autoloads + Forward+ GPU, hidden offscreen window).

var out_dir := "redo-state/gates/G2-room-prop-match/iter1"
var tag := "golden"
var section_idx := 0
var mode := "chase"
var do_drive := true
var world: GameplayWorld

func _parse_args() -> void:
	var arr := OS.get_cmdline_user_args()
	for i in arr.size():
		var a := arr[i]
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
		elif a == "--out" and i + 1 < arr.size():
			out_dir = arr[i + 1]
		elif a.begins_with("--tag="):
			tag = a.get_slice("=", 1)
		elif a == "--tag" and i + 1 < arr.size():
			tag = arr[i + 1]
		elif a.begins_with("--section="):
			section_idx = int(a.get_slice("=", 1))
		elif a == "--section" and i + 1 < arr.size():
			section_idx = int(arr[i + 1])
		elif a.begins_with("--mode="):
			mode = a.get_slice("=", 1)
		elif a == "--mode" and i + 1 < arr.size():
			mode = arr[i + 1]
		elif a == "--no-drive":
			do_drive = false

func _ready() -> void:
	_parse_args()
	print("QA_ARGS=", OS.get_cmdline_user_args(), " OUT_DIR=", out_dir)
	call_deferred("_run")

func _shot(name: String) -> void:
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir_abs := _abs_path(out_dir)
	DirAccess.make_dir_recursive_absolute(dir_abs)
	var path := dir_abs.path_join(tag + "-" + name + ".png")
	var err := img.save_png(path)
	print("SHOT ", path, " ", img.get_size(), " err=", err)

func _abs_path(p: String) -> String:
	if p.is_absolute_path():
		return p
	return ProjectSettings.globalize_path("res://").path_join(p).simplify_path()

func _wait_frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _wait_physics(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _diag_scene() -> void:
	var rows: Array = []
	var cam := world.camera
	var inv: Transform3D = cam.global_transform.affine_inverse()
	var aspect: float = 1920.0 / 1080.0
	var tanv: float = tan(deg_to_rad(cam.fov * 0.5))
	for n in get_tree().root.find_children("*", "MeshInstance3D", true, false):
		if not is_instance_valid(n) or n.mesh == null:
			continue
		var a: AABB = n.get_aabb()
		var xf: Transform3D = n.global_transform
		var sc := xf.basis.get_scale()
		var sz := Vector3(a.size.x * absf(sc.x), a.size.y * absf(sc.y), a.size.z * absf(sc.z))
		var center: Vector3 = xf * a.get_center()
		var vc: Vector3 = inv * center
		var depth: float = -vc.z
		if depth < 0.05:
			continue
		var ndcx: float = vc.x / (depth * tanv * aspect)
		var ndcy: float = vc.y / (depth * tanv)
		var sp := Vector2((ndcx * 0.5 + 0.5) * 1920.0, (0.5 - ndcy * 0.5) * 1080.0)
		var apparent: float = maxf(sz.x, maxf(sz.y, sz.z)) / maxf(0.2, depth)
		if sp.y > -100.0 and sp.y < 260.0 and sp.x > 650.0 and sp.x < 2050.0 and apparent > 0.18:
			var chain: Array = []
			var p: Node = n
			for i in 5:
				if p == null:
					break
				chain.append(str(p.name))
				p = p.get_parent()
			rows.append([snappedf(apparent, 0.01), snappedf(sp.y, 1.0), snappedf(depth, 0.1), "/".join(chain), str(xf.origin), str(sz)])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	for r in rows.slice(0, 22):
		print("BIG ", r)

func _run() -> void:
	# Exact 1920x1080 captures from a hidden offscreen borderless window.
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_size(Vector2i(1920, 1080))
		await get_tree().process_frame
		await get_tree().process_frame
	print("QA_GOLDEN_START section=", section_idx, " mode=", mode, " root_size=", get_viewport().get_visible_rect().size)
	world = GameplayWorld.new()
	get_tree().root.add_child(world)
	world.build(section_idx, mode, "start")
	_diag_scene()
	await _wait_physics(50)
	await _wait_frames(20)
	await _shot("start")
	print("MEASURE_START=", JSON.stringify(world.camera_measure()))
	# Orbit view (real camera orbit)
	world.camera.orbit(-160.0, 0.0)
	await _wait_frames(34)
	await _shot("orbit-left")
	world.camera.yaw = float(world.layout["start"]["cam_yaw"])
	world.camera.snap()
	# cat front in room (capture likeness in real lighting)
	world.player.facing_yaw += PI
	world.player.rig.rotation.y = world.player.facing_yaw
	world.camera.pitch_elev_deg = 28.0
	world.camera.orbit(0.0, 0.0)
	await _wait_frames(28)
	await _shot("cat-front-room")
	world.player.facing_yaw -= PI
	world.player.rig.rotation.y = world.player.facing_yaw
	world.camera.pitch_elev_deg = 40.8
	world.camera.yaw = float(world.layout["start"]["cam_yaw"])
	world.camera.snap()
	await _wait_frames(18)
	if do_drive:
		for target_slot in [0, 1, 2]:
			var ok := await _drive_to_slot(target_slot, 8.0)
			print("DRIVE slot=", target_slot, " ok=", ok, " pos=", world.player.global_position)
			await _shot("landing-%d" % (target_slot + 1))
			if target_slot == 0:
				print("MEASURE_LANDING1=", JSON.stringify(world.camera_measure()))
		# walk back and forth across current prop for walking contact evidence
		await _walk_on_current(0.9)
		await _shot("contact-walk")
	# top-down orbit showing enclosure
	world.camera.orbit(0.0, 420.0)
	await _wait_frames(34)
	await _shot("orbit-high")
	# 9:16 capture at same default framing
	world.camera.pitch_elev_deg = 40.8
	world.camera.yaw = float(world.layout["start"]["cam_yaw"])
	if world.player:
		world.camera.setup(world.player, float(world.layout["start"]["cam_yaw"]), RoomShell.BOUNDS, true)
	DisplayServer.window_set_size(Vector2i(608, 1080))
	await _wait_frames(10)
	await _shot("start-9x16")
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await _wait_frames(6)
	print("CONTACTS=", Game.contact_log.size())
	Game.flush_contact_log(_abs_path(out_dir).path_join(tag + "-contacts.json"))
	print("QA_GOLDEN_DONE")
	get_tree().quit(0)

func _release_move() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		Input.action_release(a)

func _drive_to_slot(slot_idx: int, timeout_s: float) -> bool:
	# Real-input bot on the continuous stream world: walk to the deck edge, jump,
	# steer/brake toward the target landing centre, stop once standing on it.
	var base_seq: int = int(world.stream_state()["cur_ordinal"]) * world.STEPS
	var target_seq: int = base_seq + 1 + slot_idx
	var t0 := Time.get_ticks_msec()
	var jump_hold := 0
	var ground_frames := 0
	var standing_seq: int = int(world.stream_state()["checkpoint_seq"])
	_release_move()
	Input.action_release("jump")
	await get_tree().physics_frame
	while Time.get_ticks_msec() - t0 < int(timeout_s * 1000.0):
		await get_tree().physics_frame
		if not is_instance_valid(world) or world.player == null:
			break
		if bool(world.get("_respawning")) or not world.player.control_enabled:
			_release_move()
			Input.action_release("jump")
			jump_hold = 0
			ground_frames = 0
			standing_seq = int(world.stream_state()["checkpoint_seq"])
			continue
		var p: Vector3 = world.player.global_position
		var on_floor: bool = world.player.is_on_floor()
		var col = world.player._last_floor_collider if on_floor else null
		if on_floor and col != null:
			var s_now: int = int(world.seq_from_collider(col))
			if s_now >= 0:
				standing_seq = s_now
				ground_frames += 1
			var prop: TactileProp = world._prop_from_collider(col)
			if prop != null and standing_seq == target_seq:
				_release_move()
				Input.action_release("jump")
				for _s in 8:
					await get_tree().physics_frame
				return true
		elif not on_floor:
			ground_frames = 0
		var info: Dictionary = world.node_info(target_seq)
		if info.is_empty():
			continue
		var target: Vector3 = info["pos"]
		var to := target - p
		var flat := Vector3(to.x, 0.0, to.z)
		var dist: float = flat.length()
		var dir: Vector3 = flat / dist if dist > 0.001 else Vector3.ZERO
		var yaw_to := atan2(flat.x, -flat.z) if dist > 0.05 else world.camera.yaw
		if on_floor:
			world.camera.yaw = yaw_to
			var rect := _rect_from_collider(col)
			var ed := _edge_dist(rect, p, dir) if not rect.is_empty() else 0.35
			var jumping := Input.is_action_pressed("jump")
			if ground_frames >= 3 and not jumping and jump_hold == 0 and (dist <= 1.45 or ed <= 0.48):
				Input.action_press("jump")
				jump_hold = 16
				ground_frames = 0
			_move_toward(flat, world.camera.yaw, 1.0)
			if jump_hold > 0:
				jump_hold -= 1
				if jump_hold == 0:
					Input.action_release("jump")
		else:
			if jump_hold > 0:
				jump_hold -= 1
				if jump_hold == 0:
					Input.action_release("jump")
			var dy: float = target.y - p.y
			var vy: float = world.player.velocity.y
			var disc: float = vy * vy + 42.0 * dy
			var t_land: float = 0.16
			if disc >= 0.0:
				t_land = maxf(0.08, (vy + sqrt(disc)) / 21.0)
			var vdes: Vector3 = flat / maxf(t_land, 0.10)
			var sp: float = vdes.length()
			if sp > 4.2:
				vdes = vdes * (4.2 / sp)
			if dist < 0.16:
				vdes = Vector3.ZERO
			var vcur := Vector3(world.player.velocity.x, 0.0, world.player.velocity.z)
			var dv := vdes - vcur
			_release_move()
			if dv.length() > 0.18 and dist > 0.12:
				world.camera.yaw = atan2(dv.x, -dv.z)
				Input.action_press("move_forward", clampf(dv.length() / 2.2, 0.25, 1.0))
	_release_move()
	Input.action_release("jump")
	return false

func _rect_from_collider(col) -> Dictionary:
	if col == null or not is_instance_valid(col):
		return {}
	var cs: CollisionShape3D = null
	for ch in col.get_children():
		if ch is CollisionShape3D:
			cs = ch
			break
	if cs == null:
		return {}
	var hw := 0.0
	var hd := 0.0
	if cs.shape is BoxShape3D:
		var bs: Vector3 = (cs.shape as BoxShape3D).size
		hw = bs.x * 0.5
		hd = bs.z * 0.5
	elif cs.shape is CylinderShape3D:
		hw = (cs.shape as CylinderShape3D).radius
		hd = hw
	else:
		return {}
	var body: Node3D = col
	var yaw: float = body.global_rotation.y
	var base: Vector3 = body.global_position
	var prop: TactileProp = world._prop_from_collider(col)
	var pad: SafePad = world._safe_pad_from_collider(col)
	var lc: Vector3
	var scl := 1.0
	if prop != null:
		base = prop.global_position
		scl = prop.scale.x
		lc = (col.position + cs.position) * scl
	elif pad != null:
		base = pad.global_position
		lc = cs.position
	else:
		return {}
	hw *= scl
	hd *= scl
	var c := cos(yaw)
	var s := sin(yaw)
	var center := base + Vector3(lc.x * c + lc.z * s, 0.0, -lc.x * s + lc.z * c)
	return {"center": center, "yaw": yaw, "hw": hw, "hd": hd}

func _edge_dist(rect: Dictionary, p: Vector3, dir: Vector3) -> float:
	if rect.is_empty() or dir.length() < 0.05:
		return 0.0
	var yaw: float = float(rect["yaw"])
	var c := cos(yaw)
	var s := sin(yaw)
	var center: Vector3 = rect["center"]
	var dx := p.x - center.x
	var dz := p.z - center.z
	var lx := c * dx - s * dz
	var lz := s * dx + c * dz
	var ux := c * dir.x - s * dir.z
	var uz := s * dir.x + c * dir.z
	var hw: float = float(rect["hw"]) - 0.06
	var hd: float = float(rect["hd"]) - 0.06
	var t := 1e9
	if absf(ux) > 0.0001:
		t = minf(t, ((hw if ux > 0.0 else -hw) - lx) / ux)
	if absf(uz) > 0.0001:
		t = minf(t, ((hd if uz > 0.0 else -hd) - lz) / uz)
	return t

func _move_toward(flat: Vector3, cam_yaw: float, strength: float) -> void:
	var dist := flat.length()
	_release_move()
	if dist < 0.03:
		return
	var dir := flat / dist
	var fwd := Vector3(sin(cam_yaw), 0.0, -cos(cam_yaw))
	var right := Vector3(cos(cam_yaw), 0.0, sin(cam_yaw))
	var lx: float = dir.dot(right)
	var ly: float = dir.dot(fwd)
	if ly > 0.10:
		Input.action_press("move_forward", clampf(ly * strength, 0.0, 1.0))
	elif ly < -0.10:
		Input.action_press("move_back", clampf(-ly * strength, 0.0, 1.0))
	if lx > 0.10:
		Input.action_press("move_right", clampf(lx * strength, 0.0, 1.0))
	elif lx < -0.10:
		Input.action_press("move_left", clampf(-lx * strength, 0.0, 1.0))

func _walk_on_current(steps: float) -> void:
	var start := world.player.global_position
	var t0 := Time.get_ticks_msec()
	Input.action_press("move_forward")
	await get_tree().physics_frame
	while Time.get_ticks_msec() - t0 < 600 and world.player.global_position.distance_to(start) < steps:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	await _wait_physics(20)
	Input.action_press("move_back")
	await get_tree().physics_frame
	while Time.get_ticks_msec() - t0 < 1400 and world.player.global_position.distance_to(start) > 0.18:
		await get_tree().physics_frame
	Input.action_release("move_back")
	await _wait_physics(20)
