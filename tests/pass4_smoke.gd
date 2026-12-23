extends Node
## Fourth-pass verification: retired loading UI, quiet HUD, ONE continuous endless climb.
## Proves: AppShell boots straight to Home with no loading screen; gameplay builds a single
## GameplayWorld with no prebuild/swap; the real-input bot climbs section 0 to its boundary
## and continues into section 1 on the SAME world + SAME player node with NO teleport/wait/
## fade/pause/toast; section 31 wraps straight to section 0 on the same nodes with the bonus
## banked silently and no loop modal; respawn still shows exactly one short message.
## Run headless: Godot --headless --fixed-fps 60 --path . res://tests/pass4_smoke.tscn

var shell: Node
var checks := 0
var fails := 0
var lines: Array = []
var _adv_events: Array = []

func _ready() -> void:
	call_deferred("_run")

func chk(name: String, cond: bool, detail: String = "") -> void:
	checks += 1
	if not cond:
		fails += 1
	var m := ("PASS " if cond else "FAIL ") + name + (" :: " + detail if detail != "" else "")
	lines.append(m)
	print(m)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _toasts() -> int:
	return shell.hud.toast_box.get_child_count() if shell.hud != null and shell.hud.toast_box != null else -1

func _release() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right", "jump"]:
		Input.action_release(a)

func _move(flat: Vector3, cam_yaw: float, strength: float) -> void:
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

func _release_move() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		Input.action_release(a)

func _rect(world: GameplayWorld, col) -> Dictionary:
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
	return {"center": base + Vector3(lc.x * c + lc.z * s, 0.0, -lc.x * s + lc.z * c), "yaw": yaw, "hw": hw, "hd": hd}

func _edge(rect: Dictionary, p: Vector3, dir: Vector3) -> float:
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

func _drive_boundary(world: GameplayWorld, from_section: int, max_sec: float = 28.0) -> Dictionary:
	var out := {"ok": false, "advanced_to": -1, "same_world": false, "same_player": false, "why": "", "frames": 0, "events": []}
	if world == null or not is_instance_valid(world) or world.player == null:
		out["why"] = "no_world"; return out
	var wid := world.get_instance_id()
	var pid := world.player.get_instance_id()
	var local_events: Array = []
	var cb := func(prev: int, next: int, theme_id: String, wrapped: bool) -> void:
		local_events.append({"prev": prev, "next": next, "theme": theme_id, "wrapped": wrapped,
			"at_ms": Time.get_ticks_msec(), "player_id": world.player.get_instance_id() if world.player != null else -1,
			"world_id": world.get_instance_id(), "paused": get_tree().paused})
	if world.has_signal("section_advanced"):
		world.section_advanced.connect(cb)
	var standing_seq: int = int(world.stream_state()["checkpoint_seq"])
	var frames := 0
	var max_frames := int(max_sec * 60.0)
	var jump_hold := 0
	var ground_frames := 0
	_release()
	await _wait(0.15)
	while frames < max_frames:
		if not is_instance_valid(world):
			out["why"] = "world_gone"; break
		await get_tree().physics_frame
		frames += 1
		if not is_instance_valid(world) or world.player == null:
			out["why"] = "player_gone"; break
		if world.section_idx != from_section or not local_events.is_empty():
			break
		if bool(world.get("_respawning")) or not world.player.control_enabled:
			_release()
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
		if on_floor:
			world.camera.yaw = atan2(flat.x, -flat.z) if dist > 0.05 else world.camera.yaw
			var rect := _rect(world, col)
			var ed := _edge(rect, p, dir) if not rect.is_empty() else 0.35
			var jumping := Input.is_action_pressed("jump")
			if ground_frames >= 3 and not jumping and jump_hold == 0 and (dist <= 1.45 or ed <= 0.48):
				Input.action_press("jump")
				jump_hold = 16
				ground_frames = 0
			_move(flat, world.camera.yaw, 1.0)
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
	_release()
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
		out["why"] = "world_freed_at_boundary"
	if not out["ok"] and out["why"] == "":
		out["why"] = "no_section_advance (section=%d standing_seq=%d)" % [world.section_idx if is_instance_valid(world) else -9, standing_seq]
	for e in local_events:
		_adv_events.append(e)
	return out

func _run() -> void:
	Save.reset_profile()
	Save.data["seen_onboarding"] = true
	Save.data["owned_cats"] = ["tigrou", "mochi"]
	Save.save_now()
	# --- Boot: straight to Home, no loading screen at all ---
	shell = load("res://ui/app_shell.gd").new()
	add_child(shell)
	await _frames(1)
	shell._qa_mode = "--pass4-test"
	await _wait(0.4)
	chk("boot goes straight to Home", shell.current_screen == "home", str(shell.current_screen))
	chk("boot fade is transparent (no dark/loading flash)", shell.fade_rect.color.a <= 0.001, str(shell.fade_rect.color.a))
	chk("loading screen component retired", not ResourceLoader.exists("res://ui/loading_screen.gd"))
	chk("old prebuild/swap machinery removed", not shell.has_method("_perform_swap") and not shell.has_method("_on_exit_reached") and shell.get("_prebuilt_gameplay") == null)

	# --- Start continuous climb: one world, one player, quiet HUD ---
	shell.start_run("chase")
	await _wait(0.35)
	var w0: GameplayWorld = shell.gameplay
	chk("gameplay starts immediately", shell.current_screen == "gameplay" and w0 != null and is_instance_valid(w0))
	if w0 == null:
		_finish(); return
	var wid0 := w0.get_instance_id()
	var pid0 := w0.player.get_instance_id()
	chk("world exposes continuous section_advanced signal", w0.has_signal("section_advanced"))
	chk("no HUD toasts at climb start", _toasts() == 0, "toasts=%d" % _toasts())
	var coins0 := int(Save.data.get("coins", 0))
	Game.on_safepad("mid", 0)
	Game.notify_coin_collected()
	Game.on_safepad("exit", 0)
	Game.on_safepad("start", 0)
	await _frames(3)
	chk("routine pads/coins/clears add no bottom toasts", _toasts() == 0, "toasts=%d" % _toasts())
	chk("rewards still banked silently", int(Save.data.get("coins", 0)) > coins0, "+%d" % (int(Save.data.get("coins", 0)) - coins0))
	# reset the manual awards/checkpoint so the climb proof starts clean
	Game.run_awarded = {}
	Game.reset_transition_guard()

	# --- Real-input continuous boundary: section 0 -> section 1 on the same nodes ---
	var r0: Dictionary = await _drive_boundary(w0, 0, 28.0)
	var still: GameplayWorld = shell.gameplay
	chk("climb reaches section-0 boundary", r0["ok"] and int(r0["advanced_to"]) == 1, "adv=%s why=%s frames=%d" % [str(r0["advanced_to"]), str(r0["why"]), int(r0["frames"])])
	chk("same GameplayWorld after boundary (no swap/rebuild)", int(r0.get("same_world", false)) and still != null and still.get_instance_id() == wid0)
	chk("same player node after boundary (no teleport/respawn)", int(r0.get("same_player", false)) and still.player.get_instance_id() == pid0)
	chk("boundary landing is not paused and stays in gameplay", not bool(r0.get("player_paused", true)) and shell.current_screen == "gameplay" and shell.world_mode == "gameplay" and not get_tree().paused)
	chk("HUD stays visible through boundary", shell.hud.visible)
	chk("no fade/dark layer during boundary", shell.fade_rect.color.a <= 0.001, str(shell.fade_rect.color.a))
	chk("no loading/loop modal at boundary and no bottom toast spam", not shell.hud.is_modal_open() and _toasts() == 0, "toasts=%d" % _toasts())
	chk("Game.section_index and world section agree on 1", Game.section_index == 1 and still.section_idx == 1, "game=%d world=%d" % [Game.section_index, still.section_idx])
	chk("section_advanced event fired exactly once with prev=0,next=1", _adv_events.size() == 1 and int(_adv_events[0]["prev"]) == 0 and int(_adv_events[0]["next"]) == 1, str(_adv_events.size()))
	await _wait(0.45)
	chk("world keeps running in section 1 on same nodes", is_instance_valid(still) and shell.gameplay == still and shell.gameplay.player.get_instance_id() == pid0 and shell.gameplay.section_idx == 1)

	# --- Finale section 31: boundary wraps straight into section 0 on the same nodes ---
	Game.launch_section("chase", 31, "start")
	await _wait(0.5)
	var w31: GameplayWorld = shell.gameplay
	chk("section 31 builds in a fresh world at start", w31 != null and w31.section_idx == 31 and shell.current_screen == "gameplay")
	var coins_before := int(Game.run_coins)
	if w31 != null:
		var rf: Dictionary = await _drive_boundary(w31, 31, 28.0)
		var after: GameplayWorld = shell.gameplay
		chk("section-31 boundary wraps to section 0", rf["ok"] and int(rf["advanced_to"]) == 0 and Game.section_index == 0, "adv=%s why=%s" % [str(rf["advanced_to"]), str(rf["why"])])
		chk("wrap stays on same world + same player (no handoff/teleport)", int(rf.get("same_world", false)) and int(rf.get("same_player", false)) and after != null and after.get_instance_id() == w31.get_instance_id() and after.player.get_instance_id() == w31.player.get_instance_id())
		chk("wrap bonus banked silently (no toast, no loop modal)", int(Game.run_coins) - coins_before >= 100 and _toasts() == 0 and not shell.hud.modal_is("loop") and not shell.hud.is_modal_open(), "delta=%d toasts=%d" % [int(Game.run_coins) - coins_before, _toasts()])
		chk("no loading/fade at wrap", shell.fade_rect.color.a <= 0.001 and not get_tree().paused and shell.current_screen == "gameplay")

	# --- Respawn: still one short message, same continuous world ---
	shell.go_home()
	await _wait(0.25)
	chk("Home cleans up gameplay", shell.current_screen == "home" and (shell.gameplay == null or not is_instance_valid(shell.gameplay)))
	shell.start_run("chase")
	await _wait(0.25)
	var wr: GameplayWorld = shell.gameplay
	if wr != null:
		var wr_id := wr.get_instance_id()
		wr._request_respawn("lava")
		await _wait(0.8)
		chk("respawn keeps same world (no reload)", shell.gameplay == wr and wr.get_instance_id() == wr_id)
		chk("respawn shows one short message (not spam)", _toasts() == 1, "toasts=%d" % _toasts())
		chk("respawn restores player control and unpaused", not get_tree().paused and wr.player != null and not wr._respawning)
	shell.go_home()
	await _wait(0.2)
	_finish()

func _finish() -> void:
	Save.reset_profile()
	var summary := "PASS4_SMOKE_%s checks=%d fails=%d" % ["PASS" if fails == 0 else "FAIL", checks, fails]
	print(summary)
	var dir := ProjectSettings.globalize_path("res://redo-state/controlsfix")
	DirAccess.make_dir_recursive_absolute(dir)
	FileAccess.open(dir.path_join("pass4_smoke.log"), FileAccess.WRITE).store_string("\n".join(lines) + "\n" + summary + "\n")
	FileAccess.open(dir.path_join("pass4_smoke_result.json"), FileAccess.WRITE).store_string(JSON.stringify({"checks": checks, "fails": fails, "ok": fails == 0, "summary": summary, "advance_events": _adv_events}, "\t"))
	get_tree().quit(0 if fails == 0 else 1)
