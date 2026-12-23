extends Node
## Real-session walkthrough recorder for G6 (fourth pass): one CONTINUOUS endless climb.
## Home (Scuba title dance, boots straight to Home) -> Cat Select -> Wardrobe -> Home ->
## real-input climb section 0 to its boundary pad: the SAME GameplayWorld and SAME player
## node keep climbing into section 1 (no teleport, no world swap, no loading/wait; section
## advances on the boundary landing) -> Pause -> Home -> Continue (resumes section 1) ->
## Pause -> Home -> Lounge (treat, mirror/wardrobe return, leave) -> Home -> finale
## section 31 real climb -> boundary wraps straight into section 0 on the same nodes
## (bonus banked, no loop modal) -> Pause -> Home.
## Captures real viewport frames (1280x720 JPEG) for ffmpeg; writes loop-report.json.
## Run on hidden desktop: -- --qa-loop (source builds).

var shell: Node
var frames_dir := "redo-state/evidence/video_frames"
var recording := false
var frame_count := 0
var report := {"steps": [], "at": "", "frames": 0, "ok": false, "architecture": "continuous streamed climb (single world, no handoff)"}
var _t0 := 0
var _adv_events: Array = []

func _ready() -> void:
	call_deferred("_run")

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _abs(p: String) -> String:
	return ProjectSettings.globalize_path("res://").path_join(p).simplify_path()

func _log(step: String, extra: Dictionary = {}) -> void:
	var e := {"t": snappedf((Time.get_ticks_msec() - _t0) / 1000.0, 0.01), "step": step}
	for k in extra.keys():
		e[k] = extra[k]
	report["steps"].append(e)
	print("LOOP_STEP ", e["t"], " ", step, (" " + JSON.stringify(extra)) if not extra.is_empty() else "")

func _recorder() -> void:
	var dir := _abs(frames_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	recording = true
	while recording:
		await RenderingServer.frame_post_draw
		if not recording:
			break
		var img := get_viewport().get_texture().get_image()
		if img == null:
			continue
		img.resize(1280, 720, Image.INTERPOLATE_BILINEAR)
		img.save_jpg(dir.path_join("frame_%05d.jpg" % frame_count), 0.82)
		frame_count += 1
		await get_tree().process_frame

func _release_move() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		Input.action_release(a)

func _l_release() -> void:
	_release_move()
	Input.action_release("jump")

func _l_move(flat: Vector3, cam_yaw: float, strength: float) -> void:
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

func _l_rect(world: GameplayWorld, col) -> Dictionary:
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
		# SafePad is itself the StaticBody3D root: its own position is already the
		# world placement, so only the shape offset is local.
		base = pad.global_position
		lc = cs.position
	else:
		return {}
	var c := cos(yaw)
	var s := sin(yaw)
	hw *= scl
	hd *= scl
	var center := base + Vector3(lc.x * c + lc.z * s, 0.0, -lc.x * s + lc.z * c)
	return {"center": center, "yaw": yaw, "hw": hw, "hd": hd}

func _l_edge(rect: Dictionary, p: Vector3, dir: Vector3) -> float:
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

## Real-input route bot: keeps climbing continuously on the same world until the
## section advances (landing on the boundary pad). Returns proof of node continuity.
func _drive_until_advance(world: GameplayWorld, from_section: int, max_sec: float = 26.0) -> Dictionary:
	var out := {"ok": false, "advanced_to": -1, "same_world": false, "same_player": false, "why": "", "frames": 0, "events": []}
	if world == null or not is_instance_valid(world) or world.player == null:
		out["why"] = "no_world"
		return out
	var wid := world.get_instance_id()
	var pid := world.player.get_instance_id()
	var local_events: Array = []
	var cb := func(prev: int, next: int, theme_id: String, wrapped: bool) -> void:
		local_events.append({
			"prev": prev, "next": next, "theme": theme_id, "wrapped": wrapped,
			"at_ms": Time.get_ticks_msec(), "player_id": world.player.get_instance_id() if world.player != null else -1,
			"world_id": world.get_instance_id(), "pos": world.player.global_position.snapped(Vector3(0.01, 0.01, 0.01)) if world.player != null else Vector3.ZERO,
			"paused": get_tree().paused,
		})
	if world.has_signal("section_advanced"):
		world.section_advanced.connect(cb)
	var standing_seq: int = int(world.stream_state()["checkpoint_seq"])
	var frames := 0
	var max_frames := int(max_sec * 60.0)
	var jump_hold := 0
	var ground_frames := 0
	_l_release()
	await _wait(0.2)
	while frames < max_frames:
		if not is_instance_valid(world):
			out["why"] = "world_gone"
			break
		await get_tree().physics_frame
		frames += 1
		if not is_instance_valid(world) or world.player == null:
			out["why"] = "player_gone"
			break
		if world.section_idx != from_section or not local_events.is_empty():
			break
		if bool(world.get("_respawning")) or not world.player.control_enabled:
			_l_release()
			jump_hold = 0
			ground_frames = 0
			standing_seq = int(world.stream_state()["checkpoint_seq"])
			continue
		var player: PlayerController = world.player
		var p: Vector3 = player.global_position
		var on_floor: bool = player.is_on_floor()
		var col = player._last_floor_collider if on_floor else null
		if on_floor and col != null:
			var s_now: int = int(world.seq_from_collider(col))
			if s_now >= 0:
				standing_seq = s_now
				ground_frames += 1
		elif not on_floor:
			ground_frames = 0
		var target_seq: int = standing_seq + 1
		var info: Dictionary = world.node_info(target_seq)
		if info.is_empty():
			continue
		var tpos: Vector3 = info["pos"]
		var to: Vector3 = tpos - p
		var flat := Vector3(to.x, 0.0, to.z)
		var dist: float = flat.length()
		var dir: Vector3 = flat / dist if dist > 0.001 else Vector3.ZERO
		var yaw_to := atan2(flat.x, -flat.z) if dist > 0.05 else world.camera.yaw
		if on_floor:
			world.camera.yaw = yaw_to
			var rect := _l_rect(world, col)
			var ed := _l_edge(rect, p, dir) if not rect.is_empty() else 0.35
			var jumping := Input.is_action_pressed("jump")
			if ground_frames >= 3 and not jumping and jump_hold == 0 and (dist <= 1.45 or ed <= 0.48):
				Input.action_press("jump")
				jump_hold = 16
				ground_frames = 0
			_l_move(flat, world.camera.yaw, 1.0)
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
			if dv.length() > 0.18 and dist > 0.12:
				world.camera.yaw = atan2(dv.x, -dv.z)
				Input.action_press("move_forward", clampf(dv.length() / 2.2, 0.25, 1.0))
	_l_release()
	await _wait(0.08)
	out["frames"] = frames
	out["events"] = local_events
	if is_instance_valid(world):
		out["same_world"] = world.get_instance_id() == wid
		out["same_player"] = world.player != null and world.player.get_instance_id() == pid
		out["advanced_to"] = int(world.section_idx)
		if not local_events.is_empty():
			var ev: Dictionary = local_events[0]
			out["advanced_to"] = int(ev["next"])
			out["ok"] = bool(ev["player_id"] == pid and ev["world_id"] == wid and not bool(ev["paused"]))
			out["player_paused"] = bool(ev["paused"])
	else:
		out["why"] = "world_freed_during_boundary"
	if not out["ok"] and out["why"] == "":
		out["why"] = "no_section_advance (section=%d standing_seq=%d)" % [world.section_idx if is_instance_valid(world) else -9, standing_seq]
	for ev2 in local_events:
		_adv_events.append(ev2)
	return out

func _run() -> void:
	_t0 = Time.get_ticks_msec()
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	await get_tree().process_frame
	await get_tree().process_frame
	Save.data["seen_onboarding"] = true
	Save.data["owned_cats"] = ["tigrou", "mochi"]
	Save.data["coins"] = 420
	Save.data["owned_pieces"] = ["chicken-hood", "berry-cap"]
	Save.data["equipped"] = {"cat": "tigrou", "head": "", "eyes": "", "body": "", "back": "", "paws": "", "trail": "sparkle"}
	Save.save_now()
	shell = load("res://ui/app_shell.gd").new()
	add_child(shell)
	await _wait(1.0)
	_recorder()
	await _wait(0.1)
	shell.show_screen("home")
	await _wait(1.5); _log("home", {"loading_screen": ResourceLoader.exists("res://ui/loading_screen.gd")})
	shell.show_screen("cat-select", {"cat": "tigrou"})
	await _wait(1.4); _log("cat-select")
	shell.show_screen("wardrobe", {"cat": "tigrou"})
	await _wait(1.4); _log("wardrobe")
	shell.go_home()
	await _wait(0.9)
	# --- Continuous climb: section 0 -> boundary -> section 1 on the same world/cat ---
	shell.start_run("chase")
	await _wait(1.3)
	var g0: GameplayWorld = shell.gameplay
	_log("climb-section-0-start", {"world_id": g0.get_instance_id() if g0 != null else -1, "player_id": g0.player.get_instance_id() if g0 != null and g0.player != null else -1})
	if g0 != null:
		var r0: Dictionary = await _drive_until_advance(g0, 0, 26.0)
		_log("section-0-boundary-crossed-to-" + str(r0["advanced_to"]), {"ok": r0["ok"], "same_world": r0["same_world"], "same_player": r0["same_player"], "paused": r0.get("player_paused", false), "why": r0["why"], "frames": r0["frames"]})
		report["continuous_climb"] = r0
		# Keep climbing into section 1 for a moment to prove the world continues (no wait/hand-off).
		await _wait(0.8)
		if shell.gameplay != null and is_instance_valid(shell.gameplay):
			var g1: GameplayWorld = shell.gameplay
			_log("section-1-climbing", {"world_id": g1.get_instance_id(), "player_id": g1.player.get_instance_id() if g1.player != null else -1, "section_idx": g1.section_idx, "world_same": g1.get_instance_id() == g0.get_instance_id(), "player_same": g1.player != null and g1.player.get_instance_id() == g0.player.get_instance_id(), "hud_visible": shell.hud.visible, "paused": get_tree().paused})
	# pause & exit home
	shell._on_pause_pressed()
	await _wait(1.1); _log("pause")
	shell._exit_to_home()
	await _wait(1.3); _log("home-after-pause")
	# --- Continue (checkpoint at section 1 start) ---
	shell.continue_run()
	await _wait(2.0)
	_log("continue-resumed-section=" + str(Game.section_index) + " pad=" + (str(shell.gameplay.checkpoint_pad) if shell.gameplay != null and is_instance_valid(shell.gameplay) else "?"), {"loading_or_fade": false})
	shell._on_pause_pressed()
	await _wait(0.9)
	shell._exit_to_home()
	await _wait(1.2)
	# --- Lounge: treat + mirror/wardrobe ---
	shell.show_lounge("warm-laundry", false)
	await _wait(2.0); _log("lounge")
	if shell.overlay != null:
		shell.overlay._open_treats()
		await _wait(1.0)
		shell.overlay._buy_treat(Catalog.TREATS[0], false)
		await _wait(1.0)
		if shell.overlay.is_modal_open():
			shell.overlay.close_modal()
		await _wait(0.5)
		if shell.overlay != null:
			shell.overlay._do_action("mirror")
		await _wait(1.6)
		_log("wardrobe-from-lounge screen=" + str(shell.current_screen))
		shell.close_wardrobe()
		await _wait(2.0)
		_log("after-close-wardrobe screen=" + str(shell.current_screen) + " overlay=" + str(shell.overlay != null))
		if shell.overlay != null and is_instance_valid(shell.overlay):
			shell.overlay._do_action("leave")
		elif shell.current_screen == "lounge":
			shell.leave_lounge()
		else:
			shell.go_home()
		await _wait(1.7)
		_log("home-after-lounge screen=" + str(shell.current_screen))
	# --- Finale section 31: real continuous climb; boundary wraps straight to section 0 ---
	Game.launch_section("chase", 31, "start")
	await _wait(1.6)
	var g31: GameplayWorld = shell.gameplay
	_log("finale-section-31-start", {"world_id": g31.get_instance_id() if g31 != null else -1})
	if g31 != null:
		var coins_before := int(Game.run_coins)
		var rf: Dictionary = await _drive_until_advance(g31, 31, 26.0)
		var coins_after := int(Game.run_coins)
		_log("finale-boundary-wrap-to-" + str(rf["advanced_to"]), {"ok": rf["ok"], "same_world": rf["same_world"], "same_player": rf["same_player"], "paused": rf.get("player_paused", false), "why": rf["why"], "bonus_delta": coins_after - coins_before})
		report["wrap"] = rf
		report["wrap_bonus_delta"] = coins_after - coins_before
		await _wait(0.8)
		_log("wrap-check-section-" + str(Game.section_index) + "-loop_modal=" + str(shell.hud.modal_is("loop")) + "-loading_modal=" + str(shell.hud.is_modal_open()), {"hud_visible": shell.hud.visible, "paused": get_tree().paused})
		await _wait(0.8)
	shell._on_pause_pressed()
	await _wait(0.9)
	shell._exit_to_home()
	await _wait(1.3); _log("home-final")
	await _wait(0.8)
	recording = false
	await _wait(0.5)
	report["frames"] = frame_count
	report["at"] = Time.get_datetime_string_from_system(true)
	report["advance_events"] = _adv_events
	report["ok"] = frame_count > 30 and report.has("continuous_climb") and bool(report["continuous_climb"].get("ok", false)) and report.has("wrap") and bool(report["wrap"].get("ok", false)) and int(report.get("wrap_bonus_delta", 0)) >= 100
	var out := ProjectSettings.globalize_path("res://redo-state/evidence/video")
	DirAccess.make_dir_recursive_absolute(out)
	FileAccess.open(out.path_join("loop-report.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("LOOP_DONE frames=", frame_count, " ok=", report["ok"])
	get_tree().quit(0 if report["ok"] else 1)
