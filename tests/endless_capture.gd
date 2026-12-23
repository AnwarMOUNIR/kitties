extends Node
## Hidden-desktop capture director for the endless tower (fourth pass).
## Drives the real PlayerController with real Input actions (same edge-walk +
## air-steer bot as tests/route_test.gd) and saves viewport frames at chosen
## moments: start, lanes/corners, mid pad, approach, boundary frame, post-boundary
## (theme change) and wrap. Run ONLY on the hidden desktop with Dummy audio:
##   tools/hidden_run.ps1 -Exe <console.exe> -GameArgLine '--audio-driver Dummy --path . res://tests/endless_capture.tscn -- --start=3 --name=themeboundary --stop_after=4'

var start_section := 0
var name_tag := "run"
var stop_after_section := -1   # logical section index at which to stop (after landing on its boundary)
var bot_on := true
var world: GameplayWorld

var shots_dir := "res://redo-state/endless/shots/"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--start="):
			start_section = int(a.get_slice("=", 1))
		elif a.begins_with("--name="):
			name_tag = a.get_slice("=", 1)
		elif a.begins_with("--stop_after="):
			stop_after_section = int(a.get_slice("=", 1))
	call_deferred("_run")

func _release_move() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		Input.action_release(a)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _run() -> void:
	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shots_dir))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.mode = "chase"
	Game.section_index = start_section
	Game.run_awarded = {}
	Game.run_active = true
	world = GameplayWorld.new()
	world.name = "GameplayWorld"
	add_child(world)
	world.build(start_section, "chase", "start", {"qa_fast": true})
	var frames := 0
	var adv_events: Array = []
	world.section_advanced.connect(func(prev: int, next: int, theme_id: String, wrapped: bool):
		adv_events.append({"prev": prev, "next": next, "theme": theme_id, "wrapped": wrapped, "frame": frames, "at_ms": Time.get_ticks_msec()})
	)
	print("CAPTURE_BEGIN name=", name_tag, " start=", start_section, " audio_driver=", AudioServer.get_driver_name() if AudioServer.has_method("get_driver_name") else "n/a")
	await _wait(0.25)
	var jumps := 0
	var standing_seq: int = int(world.stream_state()["checkpoint_seq"])
	var start_seq := standing_seq
	var ground_frames := 0
	var jump_hold := 0
	var last_p: Vector3 = world.player.global_position
	var still_t := 0.0
	var max_frames := 60 * 20
	var pending_label := ""
	var pending_delay := 0
	var adv_frame := -100
	var post_shots := {2: "post_2f", 20: "post_20f", 70: "post_70f"}
	var post_done := {}
	var adv_count_seen := 0
	var shot_index := 0
	var initial_done := false
	var mid_done := false
	var corner_done := {}
	# initial start shot
	await _shot("start")
	initial_done = true
	while frames < max_frames:
		await get_tree().physics_frame
		frames += 1
		var player: PlayerController = world.player
		if player == null or not is_instance_valid(player):
			break
		if pending_label != "":
			pending_delay -= 1
			if pending_delay <= 0:
				_release_move()
				Input.action_release("jump")
				await _wait(0.06)
				await _shot(pending_label)
				pending_label = ""
		if adv_events.size() > adv_count_seen:
			adv_count_seen = adv_events.size()
			adv_frame = frames
			post_done.erase("boundary")
			post_done.erase("2")
			post_done.erase("20")
			post_done.erase("70")
		if world._respawning or not player.control_enabled:
			_release_move()
			Input.action_release("jump")
			jump_hold = 0
			ground_frames = 0
			standing_seq = int(world.stream_state()["checkpoint_seq"])
			await get_tree().physics_frame
			frames += 1
			continue
		var p: Vector3 = player.global_position
		var on_floor: bool = player.is_on_floor()
		var col = player._last_floor_collider if on_floor else null
		if on_floor and col != null:
			var s_now: int = world.seq_from_collider(col)
			if s_now >= 0:
				standing_seq = s_now
				ground_frames += 1
		elif not on_floor:
			ground_frames = 0
		var target_seq := standing_seq + 1
		var info: Dictionary = world.node_info(target_seq)
		var tpos: Vector3 = info["pos"]
		var to: Vector3 = tpos - p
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
				jumps += 1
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
			var dy: float = tpos.y - p.y
			var vy: float = player.velocity.y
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
			var vcur := Vector3(player.velocity.x, 0.0, player.velocity.z)
			var dv := vdes - vcur
			_release_move()
			if dv.length() > 0.30 and dist > 0.12:
				world.camera.yaw = atan2(dv.x, -dv.z)
				if dv.dot(vdes) > 0.0:
					Input.action_press("move_forward", 1.0)
				else:
					Input.action_press("move_forward", clampf(dv.length() / 1.4, 0.4, 1.0))
		if on_floor and p.distance_to(last_p) < 0.012:
			still_t += 1.0 / 60.0
			if still_t > 1.2:
				still_t = 0.0
				Input.action_press("jump")
				jump_hold = 12
		else:
			still_t = 0.0
		last_p = p
		# ---------------- capture triggers ----------------
		var lvl := standing_seq % world.STEPS
		var o := standing_seq / world.STEPS
		var sec_l := o % 32
		var pfx := "s%02d_" % sec_l
		if on_floor and pending_label == "":
			var key := "%d:%d" % [o, lvl]
			if lvl == 1 and not corner_done.has(key):
				corner_done[key] = true
				pending_label = pfx + "slot00_first_landing"; pending_delay = 5
			elif lvl == 2 and not corner_done.has(key) and corner_done.size() < 16:
				corner_done[key] = true
				pending_label = pfx + "slot01_left_lane"; pending_delay = 5
			elif lvl == 4 and not corner_done.has(key):
				corner_done[key] = true
				pending_label = pfx + "slot03_backleft_corner"; pending_delay = 6
			elif lvl == 6 and not corner_done.has(key):
				corner_done[key] = true
				pending_label = pfx + "slot05_back_row"; pending_delay = 6
			elif lvl == 7 and not mid_done:
				mid_done = true
				pending_label = pfx + "slot06_mid_pad"; pending_delay = 8
			elif lvl == 9 and not corner_done.has(key):
				corner_done[key] = true
				pending_label = pfx + "slot08_right_lane"; pending_delay = 5
			elif lvl == 11 and not corner_done.has(key):
				corner_done[key] = true
				pending_label = pfx + "slot10_frontright_corner"; pending_delay = 6
			elif lvl == 12 and not corner_done.has(key):
				corner_done[key] = true
				pending_label = pfx + "slot11_before_boundary"; pending_delay = 5
			# right after a boundary crossing
			if adv_frame > 0 and frames == adv_frame and not post_done.has("boundary"):
				post_done["boundary"] = true
				pending_label = "boundary_frame"; pending_delay = 1
			if adv_frame > 0 and post_shots.has(frames - adv_frame) and not post_done.has(str(frames - adv_frame)):
				var kk := frames - adv_frame
				post_done[str(kk)] = true
				pending_label = post_shots[kk]; pending_delay = 1
		if stop_after_section > 0 and adv_events.size() >= stop_after_section and frames > adv_frame + 85 and pending_label == "":
			break
		if frames >= max_frames:
			break
	_release_move()
	Input.action_release("jump")
	await _wait(0.2)
	print("CAPTURE_DONE name=", name_tag, " frames=", frames, " advances=", adv_events.size(), " shots=", shot_index, " standing_seq=", standing_seq, " x_pending=", pending_label)
	world.queue_free()
	await get_tree().process_frame
	get_tree().quit(0)

func _shot(label: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	shot_index += 1
	var fn := "%s%s_%02d_%s.png" % [shots_dir, name_tag, shot_index, label]
	var err := img.save_png(ProjectSettings.globalize_path(fn))
	print("SHOT ", name_tag, " ", shot_index, " ", label, " err=", err)

var shot_index := 0

func _rect_from_collider(col) -> Dictionary:
	if col == null or not is_instance_valid(col):
		return {}
	var prop: TactileProp = world._prop_from_collider(col)
	var pad: SafePad = world._safe_pad_from_collider(col)
	if prop != null and is_instance_valid(prop):
		var minx := 1e9; var maxx := -1e9; var minz := 1e9; var maxz := -1e9
		for c in prop.colliders:
			if c == null or not is_instance_valid(c):
				continue
			var ccs: CollisionShape3D = null
			for ch in c.get_children():
				if ch is CollisionShape3D:
					ccs = ch
					break
			if ccs == null:
				continue
			var ctop := 0.0; var chw := 0.0; var chd := 0.0
			var ccx: float = c.position.x + ccs.position.x
			var ccz: float = c.position.z + ccs.position.z
			if ccs.shape is BoxShape3D:
				var s3: Vector3 = (ccs.shape as BoxShape3D).size
				ctop = c.position.y + ccs.position.y + s3.y * 0.5
				chw = s3.x * 0.5; chd = s3.z * 0.5
			elif ccs.shape is CylinderShape3D:
				var cy := ccs.shape as CylinderShape3D
				ctop = c.position.y + ccs.position.y + cy.height * 0.5
				chw = cy.radius; chd = cy.radius
			else:
				continue
			if ctop < -0.06:
				continue
			minx = minf(minx, ccx - chw); maxx = maxf(maxx, ccx + chw)
			minz = minf(minz, ccz - chd); maxz = maxf(maxz, ccz + chd)
		if maxx <= minx or maxz <= minz:
			return {}
		var scl: float = prop.scale.x
		var yaw: float = prop.global_rotation.y
		var off := Vector3((minx + maxx) * 0.5, 0.0, (minz + maxz) * 0.5) * scl
		var cc := cos(yaw); var ss := sin(yaw)
		var center: Vector3 = prop.global_position + Vector3(off.x * cc + off.z * ss, 0.0, -off.x * ss + off.z * cc)
		return {"center": center, "yaw": yaw, "hw": (maxx - minx) * 0.5 * scl, "hd": (maxz - minz) * 0.5 * scl}
	if pad == null:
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
	var yaw2: float = float(pad.global_rotation.y)
	var lc: Vector3 = cs.position
	var c2 := cos(yaw2)
	var s2 := sin(yaw2)
	var center2: Vector3 = pad.global_position + Vector3(lc.x * c2 + lc.z * s2, 0.0, -lc.x * s2 + lc.z * c2)
	return {"center": center2, "yaw": yaw2, "hw": hw, "hd": hd}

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
