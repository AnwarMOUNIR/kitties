extends Node
## Lounge third-person capture + live input coherence check (hidden desktop only).
## Drives the real AppShell + LoungeWorld + LoungeOverlay for all 4 lounges at 1920x1080,
## checks real captured-mouse look / modal mouse modes, and saves captures + a JSON report.
## Usage (via tools/hidden_run.ps1, never a visible window):
##   Godot --path . res://tests/lounge_capture_runner.tscn -- --out=redo-state/loungefix

var out_dir := "redo-state/loungefix"
var only: PackedStringArray = []
var shell: Node
var _shots := 0
var _report := {"lounge": {}, "checks": [], "errors": []}
var _saved_profile := {}
var _saved_data := {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out=") and a.get_slice("=", 1) != "":
			out_dir = a.get_slice("=", 1)
		elif a.begins_with("--only=") and a.get_slice("=", 1) != "":
			only = a.get_slice("=", 1).split(",")
	call_deferred("_run")

func _abs(p: String) -> String:
	return p if p.is_absolute_path() else ProjectSettings.globalize_path("res://").path_join(p).simplify_path()

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := _abs(out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join(name + ".png")
	var err := img.save_png(path)
	_shots += 1
	print("LOUNGE_SHOT ", path, " ", img.get_size(), " err=", err)

func _chk(name: String, cond: bool, detail: String = "") -> void:
	_report["checks"].append({"name": name, "ok": cond, "detail": detail})
	if not cond:
		_report["errors"].append(name + " :: " + detail)
	print(("PASS " if cond else "FAIL "), name, (" :: " + detail if detail != "" else ""))

func _prepare_profile() -> void:
	_saved_profile = Save.data.duplicate(true)
	Save.data["seen_onboarding"] = true
	Save.data["coins"] = 420
	Save.data["owned_cats"] = ["tigrou", "mochi"]
	Save.data["owned_pieces"] = ["chicken-hood", "berry-cap"]
	Save.data["owned_sets"] = []
	Save.data["owned_trails"] = ["sparkle", "hearts"]
	Save.data["equipped"] = {"cat": "tigrou", "head": "", "eyes": "", "body": "", "back": "", "paws": "", "trail": "sparkle"}
	Save.data["stats"]["best_section"] = 5
	Save.data["stats"]["sections_cleared"] = 6
	Save.data["checkpoint"] = {"valid": true, "section_index": 4, "mode": "chill", "lounge": "", "pad": "mid"}
	Save.data["tutorial"] = {"first_pad": true, "met_mochi": true, "lounge_entered": true, "purchased": false, "piano_played": false}
	Save.data["session_count"] = 2
	Save.data["last_play"] = Time.get_datetime_string_from_system(true) + "Z"
	Save.save_now()
	Game.local_pals = 0

func _run() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_size(Vector2i(1920, 1080))
		await _frames(2)
	_prepare_profile()
	shell = load("res://ui/app_shell.gd").new()
	add_child(shell)
	await _wait(1.8)
	var first_lounge := true
	for lid in ["warm-laundry", "rooftop-cafe", "aquarium", "piano-den"]:
		if not only.is_empty() and not only.has(lid) and not only.has("modal"):
			continue
		shell.show_lounge(lid, false)
		await _wait(2.2)
		var w: LoungeWorld = shell.lounge_world
		var ov = shell.overlay
		var info := {"solids": 0, "stations": w.stations.keys(), "mouse_enter": Input.mouse_mode}
		if w == null or w.player == null or w.camera == null:
			_chk(lid + " world built", false, "missing world/player/camera")
			continue
		var cam: ChaseCamera = w.camera
		var pl: PlayerController = w.player
		info["camera_current"] = cam.is_current()
		info["camera_is_chase"] = cam is ChaseCamera
		info["camera_rig_bound"] = pl.camera_rig == cam
		info["camera_pos"] = [snappedf(cam.global_position.x, 0.01), snappedf(cam.global_position.y, 0.01), snappedf(cam.global_position.z, 0.01)]
		info["player_pos"] = [snappedf(pl.global_position.x, 0.01), snappedf(pl.global_position.y, 0.01), snappedf(pl.global_position.z, 0.01)]
		info["spawn_cam_dist_m"] = snappedf(cam.global_position.distance_to(pl.global_position), 0.01)
		if cam is LoungeWorld.LoungeChaseCamera:
			var lc := cam as LoungeWorld.LoungeChaseCamera
			info["spawn_cam_pulled_by"] = lc.last_block_name
			info["spawn_cam_safe_dist"] = snappedf(lc.last_block_safe, 0.01)
		info["measure"] = cam.measure_cat_screen(pl.global_position, 0.86)
		info["prompt"] = w.prompt_kind
		var solids := w.get_node_or_null("Solids")
		info["solids"] = solids.get_child_count() if solids != null else 0
		_chk(lid + " ChaseCamera current + bound", cam.is_current() and cam is ChaseCamera and pl.camera_rig == cam)
		_chk(lid + " captured mouse on entry", Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "mode=%d" % Input.mouse_mode)
		_chk(lid + " furniture solids present", info["solids"] >= 8, str(info["solids"]))
		# --- real captured-mouse look through the engine input pipeline ---
		var y0: float = cam.yaw
		var p0: float = cam.pitch_elev_deg
		var ev := InputEventMouseMotion.new()
		ev.relative = Vector2(140.0, -50.0)
		ev.position = Vector2(960, 540)
		Input.parse_input_event(ev)
		await _frames(3)
		var dyaw: float = cam.yaw - y0
		var dpitch: float = cam.pitch_elev_deg - p0
		info["mouse_dyaw"] = snappedf(dyaw, 0.001)
		info["mouse_dpitch"] = snappedf(dpitch, 0.01)
		_chk(lid + " real mouse motion turns view right", dyaw > 0.02, "dyaw=%.3f" % dyaw)
		_chk(lid + " mouse down lowers pitch elevation", dpitch < -0.01, "dpitch=%.2f" % dpitch)
		# reset camera behind the cat for the hero frame
		cam.yaw = 0.0
		cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
		cam.snap()
		await _wait(0.35)
		await _shot(lid)
		# proof of prompt + station approach: stand at the treats anchor, camera behind
		var anchor: Vector3 = w.stations["treats"]["pos"]
		pl.spawn_at(Vector3(anchor.x, 0.04, anchor.z), 0.0)
		cam.yaw = 0.0
		cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
		cam.snap()
		await _wait(0.45)
		info["prompt_at_treats"] = w.prompt_kind
		info["prompt_text_at_treats"] = w.prompt_text
		_chk(lid + " treats prompt at station", w.prompt_kind == "treats", w.prompt_text)
		await _shot(lid + "-at-treats")
		# restore spawn view for the modal shot
		pl.spawn_at(LoungeWorld.SPAWN_POS, LoungeWorld.SPAWN_YAW)
		cam.yaw = LoungeWorld.SPAWN_YAW
		cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
		cam.snap()
		await _wait(0.3)
		if lid == "warm-laundry":
			ov._open_treats()
			await _wait(0.55)
			_chk("treat modal shows cursor", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "mode=%d" % Input.mouse_mode)
			_chk("treat modal freezes cat", pl.control_enabled == false)
			var btn := _find_biscuit_confirm(ov)
			_chk("treat modal plain-biscuit confirm button present", btn != null)
			await _shot("warm-laundry-treats")
			if btn != null:
				var coins0 := int(Save.data.get("coins", 0))
				btn.emit_signal("pressed")
				await _wait(0.4)
				info["plain_biscuit_ok"] = int(Save.data.get("coins", 0)) == coins0 and ov.modal_kind == ""
				_chk("plain biscuit free + modal closed", info["plain_biscuit_ok"], "coins=%d modal=%s" % [int(Save.data.get("coins", 0)), ov.modal_kind])
				await _frames(3)
				_chk("modal close restores captured mouse", Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "mode=%d" % Input.mouse_mode)
				_chk("modal close restores player control", pl.control_enabled == true)
		_report["lounge"][lid] = info
		first_lounge = false
	# Quick E interaction through the real pipeline: stand at photo, emit interact action.
	shell.show_lounge("warm-laundry", false)
	await _wait(1.6)
	var w2: LoungeWorld = shell.lounge_world
	var pa: Vector3 = w2.stations["music"]["pos"]
	w2.player.spawn_at(Vector3(pa.x, 0.04, pa.z), 0.0)
	await _wait(0.4)
	_chk("music prompt reachable", w2.prompt_kind == "music", w2.prompt_kind)
	_report["checks"].append({"name": "capture_done", "ok": true, "detail": "shots=%d" % _shots})
	DirAccess.make_dir_recursive_absolute(_abs(out_dir))
	var f := FileAccess.open(_abs(out_dir).path_join("capture_report.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_report, "\t"))
		f.close()
	# Restore the in-memory profile (same QA-fixture convention as ui_capture_runner;
	# we deliberately do not save here because concurrent QA runners share user://).
	if not _saved_profile.is_empty():
		Save.data = _saved_profile
	print("LOUNGE_CAPTURE ", "PASS" if _report["errors"].is_empty() else "FAIL", " shots=", _shots, " checks=", _report["checks"].size(), " errors=", _report["errors"])
	get_tree().quit(0 if _report["errors"].is_empty() else 1)

func _find_biscuit_confirm(ov) -> Button:
	if ov == null or ov.modal_root == null:
		return null
	for b in ov.modal_root.find_children("*", "Button", true, false):
		var btn := b as Button
		if btn == null:
			continue
		for ch in btn.find_children("*", "Label", true, false):
			var txt := (ch as Label).text.to_lower()
			if txt == "confirm" or txt == "confirmer":
				return btn
	return null
