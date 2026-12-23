extends Node
## Continuous endless-climb route proof (fourth pass): ONE GameplayWorld, real
## `Input.action_*` controls, no teleports, no forced arrivals. The bot walks to the
## edge of the landing it is really standing on, hops to the next streamed landing,
## air-steers onto the bigger deck, and keeps climbing across section boundaries
## (theme changes, wrap) without any hand-off. Also records per-frame wall time
## (overall / boundary frames / spawn frames) and live node counts to prove there is
## no build stall at a section boundary and cleanup stays bounded.
## Run: Godot --headless --fixed-fps 60 --path . res://tests/route_test.tscn -- --count=32
## Writes redo-state/endless/route-endless.json (+ redo-state/route-test-endless.json)

var mode := "chase"
var start_section := 0
var count_sections := 32
var trace := false
var world: GameplayWorld

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mode="):
			mode = a.get_slice("=", 1)
		elif a.begins_with("--count="):
			count_sections = int(a.get_slice("=", 1))
		elif a.begins_with("--start="):
			start_section = int(a.get_slice("=", 1))
		elif a == "--trace":
			trace = true
	call_deferred("_run")

func _release_move() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		Input.action_release(a)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _pct(arr: Array, p: float) -> float:
	if arr.is_empty():
		return 0.0
	var a := arr.duplicate()
	a.sort()
	var i := clampi(int(ceil(p * float(a.size()))) - 1, 0, a.size() - 1)
	return float(a[i])

func _run() -> void:
	_release_move()
	Input.action_release("jump")
	Game.mode = mode
	Game.section_index = start_section
	Game.run_awarded = {}
	Game.run_active = true
	Game.in_lounge = false
	world = GameplayWorld.new()
	world.name = "GameplayWorld"
	add_child(world)
	var t_build0 := Time.get_ticks_usec()
	world.build(start_section, mode, "start", {"qa_fast": true})
	var build_ms := float(Time.get_ticks_usec() - t_build0) / 1000.0
	var adv_events: Array = []
	var respawn_log: Array = []
	world.section_advanced.connect(func(prev: int, next: int, theme_id: String, wrapped: bool):
		adv_events.append({"prev": prev, "next": next, "theme": theme_id, "wrapped": wrapped, "frame": 0, "t_ms": 0.0})
	)
	world.respawned.connect(func(pad: String, reason: String):
		respawn_log.append("%s:%s" % [pad, reason])
	)
	var _cm0: Dictionary = world.camera_measure()
	print("ROUTE_TEST_BEGIN endless mode=", mode, " start=", start_section, " count=", count_sections, " build_ms=", snappedf(build_ms, 0.1), " start_camera=", {"dist_m": _cm0.get("camera_distance_m", -1), "dist_H": _cm0.get("camera_distance_cat_heights", -1), "pitch_deg": _cm0.get("camera_pitch_down_deg", -1), "center_top_pct": _cm0.get("cat_center_from_top_pct", -1), "height_pct": _cm0.get("cat_screen_height_pct", -1)}, "cam_pos=", world.camera.global_position.snapped(Vector3(0.01,0.01,0.01)))
	var targets_total := count_sections
	await _wait(0.2)
	var start_ms := Time.get_ticks_msec()
	var max_frames := 60 * 16 * count_sections + 1200
	var frames := 0
	var jumps := 0
	var nudges := 0
	var ground_frames := 0
	var jump_hold := 0
	var still_t := 0.0
	var standing_seq: int = int(world.stream_state()["checkpoint_seq"])
	var last_p: Vector3 = world.player.global_position
	var warmup_frames := 90
	var last_us := Time.get_ticks_usec()
	var seen_adv := 0
	var seen_spawn := world.spawn_events
	var frame_us: Array = []
	var boundary_us: Array = []
	var spawn_us: Array = []
	var max_live := {"props": 0, "pads": 0, "coins": 0, "bands": 0, "total_children": 0}
	var slow_frames: Array = []
	var max_ahead := 0
	var min_ahead := 999
	var advance_done := false
	var fail_reason := ""
	var trace_next := 0
	while frames < max_frames:
		await get_tree().physics_frame
		frames += 1
		var now_us := Time.get_ticks_usec()
		var dt_us := now_us - last_us
		last_us = now_us
		if not is_instance_valid(world) or world.player == null:
			fail_reason = "world_gone"
			break
		# ---- cleanup / stream stats (every frame; cheap dict sizes) ----
		var lc: Dictionary = world.live_counts()
		for k in max_live.keys():
			if int(lc.get(k, 0)) > int(max_live[k]):
				max_live[k] = int(lc[k])
		var st: Dictionary = world.stream_state()
		var ahead := int(st["spawned_ahead"])
		max_ahead = maxi(max_ahead, ahead)
		min_ahead = mini(min_ahead, ahead)
		# ---- frame-time classification ----
		if frames > warmup_frames:
			frame_us.append(dt_us)
			if dt_us > 22000:
				slow_frames.append({"frame": frames, "ms": snappedf(float(dt_us) / 1000.0, 1), "band_ms": world.last_band_build_ms, "node_ms": world.last_node_build_ms, "spawned": world.spawn_events, "advanced": world.advance_events, "standing": standing_seq})
			if world.advance_events != seen_adv:
				boundary_us.append(dt_us)
				seen_adv = world.advance_events
				if not adv_events.is_empty():
					adv_events[adv_events.size() - 1]["frame"] = frames
					adv_events[adv_events.size() - 1]["t_ms"] = snappedf(float(Time.get_ticks_msec() - start_ms), 1.0)
					adv_events[adv_events.size() - 1]["frame_ms"] = snappedf(float(dt_us) / 1000.0, 1)
					adv_events[adv_events.size() - 1]["breakdown"] = world.last_advance_breakdown.duplicate()
			if world.spawn_events != seen_spawn:
				spawn_us.append(dt_us)
				seen_spawn = world.spawn_events
		else:
			seen_adv = world.advance_events
			seen_spawn = world.spawn_events
		# ---- completion: landed on the boundary pad that starts section start+count ----
		if standing_seq >= (start_section + count_sections) * world.STEPS and world.player.is_on_floor():
			advance_done = true
			break
		# ---- respawn handling ----
		if world._respawning or not world.player.control_enabled:
			_release_move()
			Input.action_release("jump")
			jump_hold = 0
			ground_frames = 0
			standing_seq = int(world.stream_state()["checkpoint_seq"])
			await get_tree().physics_frame
			frames += 1
			last_us = Time.get_ticks_usec()
			continue
		var player: PlayerController = world.player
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
				if trace and frames >= trace_next:
					trace_next = frames + 20
					print("  JUMP target_seq=", target_seq, " p=", p.snapped(Vector3(0.01, 0.01, 0.01)), " ed=", snappedf(ed, 0.01), " dist=", snappedf(dist, 0.01), " kind=", info["kind"], " sec=", info["section"], " slot=", info["slot"], " rect=", rect, " tgt=", tpos.snapped(Vector3(0.01, 0.01, 0.01)), " cur=", col.name if col != null else "null")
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
		# ---- stuck recovery ----
		if on_floor and p.distance_to(last_p) < 0.012:
			still_t += 1.0 / 60.0
			if still_t > 1.25:
				still_t = 0.0
				nudges += 1
				Input.action_press("jump")
				jump_hold = 12
				if trace:
					print("  NUDGE target_seq=", target_seq, " p=", p.snapped(Vector3(0.01, 0.01, 0.01)))
				if nudges > 24:
					fail_reason = "stuck_at_seq_%d_pos_%s" % [target_seq, str(p.snapped(Vector3(0.1, 0.1, 0.1)))]
					break
		else:
			still_t = 0.0
		last_p = p
		if trace and frames % 120 == 0:
			print("  TRACE f=", frames, " standing=", standing_seq, " target=", target_seq, " p=", p.snapped(Vector3(0.01, 0.01, 0.01)), " floor=", on_floor, " dist=", snappedf(dist, 0.01), " ahead=", ahead, " live=", lc.get("props", 0), "/", lc.get("pads", 0), "/", lc.get("bands", 0))
	_release_move()
	Input.action_release("jump")
	await _wait(0.1)
	var wall_ms := float(Time.get_ticks_msec() - start_ms)
	var respawns: int = respawn_log.size()
	var completed := int((standing_seq - start_section * world.STEPS) / world.STEPS) if standing_seq >= start_section * world.STEPS else 0
	var ok: bool = advance_done and respawns == 0 and nudges == 0 and fail_reason == ""
	var frame_stats := {
		"overall_frames": frame_us.size(),
		"overall_avg_ms": snappedf(_avg(frame_us) / 1000.0, 2),
		"overall_p99_ms": snappedf(_pct(frame_us, 0.99) / 1000.0, 2),
		"overall_max_ms": snappedf(_pct(frame_us, 1.0) / 1000.0, 2),
		"boundary_frames": boundary_us.size(),
		"boundary_max_ms": snappedf(_pct(boundary_us, 1.0) / 1000.0, 2),
		"boundary_p99_ms": snappedf(_pct(boundary_us, 0.99) / 1000.0, 2),
		"boundary_avg_ms": snappedf(_avg(boundary_us) / 1000.0, 2),
		"boundary_samples_ms": _fmt_ms(boundary_us),
		"spawn_frames": spawn_us.size(),
		"spawn_max_ms": snappedf(_pct(spawn_us, 1.0) / 1000.0, 2),
		"spawn_p99_ms": snappedf(_pct(spawn_us, 0.99) / 1000.0, 2),
		"spawn_avg_ms": snappedf(_avg(spawn_us) / 1000.0, 2),
	}
	var report := {
		"mode": mode, "start_section": start_section, "count_requested": count_sections,
		"completed_sections": completed, "ok": ok, "why": fail_reason,
		"jumps": jumps, "nudges": nudges, "respawns": respawns, "respawn_log": respawn_log,
		"frames": frames, "sim_time_s": snappedf(float(frames) / 60.0, 2), "wall_time_s": snappedf(wall_ms / 1000.0, 2),
		"build_ms": snappedf(build_ms, 0.1),
		"advances": adv_events, "advance_count": adv_events.size(),
		"wrapped": adv_events.any(func(e): return bool(e["wrapped"])),
		"frame_stats": frame_stats,
		"live_max": max_live, "spawn_ahead_max": max_ahead, "spawn_ahead_min": min_ahead,
		"slow_frames_gt22ms": slow_frames.slice(0, 80), "slow_frame_count": slow_frames.size(),
		"spawn_events": world.spawn_events, "freed_events": world.freed_events,
		"contacts": Game.contact_log.size(),
	}
	print("ROUTE_TEST_", "PASS" if ok else "FAIL", " sections_completed=", completed, "/", count_sections, " jumps=", jumps, " respawns=", respawns, " nudges=", nudges, " frames=", frames, " sim_s=", report["sim_time_s"], " wall_s=", report["wall_time_s"], " why=", fail_reason)
	print("ROUTE_STATS boundary_max_ms=", frame_stats["boundary_max_ms"], " boundary_avg_ms=", frame_stats["boundary_avg_ms"], " overall_avg_ms=", frame_stats["overall_avg_ms"], " overall_p99_ms=", frame_stats["overall_p99_ms"], " overall_max_ms=", frame_stats["overall_max_ms"], " spawn_max_ms=", frame_stats["spawn_max_ms"], " spawn_avg_ms=", frame_stats["spawn_avg_ms"])
	print("ROUTE_LIVE_MAX props=", max_live["props"], " pads=", max_live["pads"], " coins=", max_live["coins"], " bands=", max_live["bands"], " children=", max_live["total_children"], " ahead_max=", max_ahead, " ahead_min=", min_ahead)
	for fn in ["res://redo-state/endless/route-endless.json", "res://redo-state/route-test-endless.json"]:
		var f := FileAccess.open(fn, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(report, "\t"))
			f.close()
	world.queue_free()
	world = null
	await get_tree().process_frame
	get_tree().quit(0 if ok else 1)

func _avg(arr: Array) -> float:
	if arr.is_empty():
		return 0.0
	var s := 0.0
	for v in arr:
		s += float(v)
	return s / float(arr.size())

func _fmt_ms(arr: Array) -> Array:
	var out: Array = []
	for v in arr:
		out.append(snappedf(float(v) / 1000.0, 1))
	return out

# --- support footprint of the collider the cat is actually standing on ---------

func _rect_from_collider(col) -> Dictionary:
	if col == null or not is_instance_valid(col):
		return {}
	var prop: TactileProp = world._prop_from_collider(col)
	var pad: SafePad = world._safe_pad_from_collider(col)
	if prop != null and is_instance_valid(prop):
		# Support footprint = union of every walk-plane collider of the prop (main box
		# plus any world-added full-deck slab / shape colliders), scaled uniformly.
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

## Distance (along flat dir) from the cat's centre to the support deck's edge.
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
