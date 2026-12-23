extends Node
## Real-window input probe (hidden desktop, non-QA product path): confirms the mouse
## cursor is captured in the single endless climb and a genuine InputEventMouseMotion
## through the engine turns the chase camera right — not just direct orbit() calls.

var shell: Node

func _ready() -> void:
	call_deferred("_run")

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _run() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await get_tree().process_frame
	await get_tree().process_frame
	Save.reset_profile()
	Save.save_now()
	shell = load("res://ui/app_shell.gd").new()
	add_child(shell)
	await _wait(1.5)
	shell.start_run("chase")
	await _wait(2.2)
	var out: Array = []
	var ok := true
	var w = shell.gameplay
	out.append("screen=" + str(shell.current_screen) + " mode=" + str(Game.mode) + " mouse_mode=" + str(Input.mouse_mode) + " captured_const=" + str(Input.MOUSE_MODE_CAPTURED))
	if w == null:
		ok = false
		out.append("FAIL no gameplay world")
	else:
		var cam: ChaseCamera = w.camera
		var y0: float = cam.yaw
		var mm := InputEventMouseMotion.new()
		mm.relative = Vector2(120, 0)
		Input.parse_input_event(mm)
		await _wait(0.35)
		var dy: float = cam.yaw - y0
		out.append("real_mouse_motion_dyaw=" + str(snappedf(dy, 0.001)) + " yaw=" + str(snappedf(cam.yaw, 0.001)))
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			ok = false
			out.append("FAIL cursor not captured on product gameplay path")
		if dy < 0.05:
			ok = false
			out.append("FAIL real mouse motion did not turn view right")
		# second opposite motion
		var y1: float = cam.yaw
		var mm2 := InputEventMouseMotion.new()
		mm2.relative = Vector2(-60, 0)
		Input.parse_input_event(mm2)
		await _wait(0.3)
		out.append("left_motion_dyaw=" + str(snappedf(cam.yaw - y1, 0.001)))
		if cam.yaw - y1 > -0.02:
			ok = false
			out.append("FAIL mouse left did not turn view left")
		out.append("lava_visible=" + str(w.lava_plane != null and w.lava_plane.visible) + " checkpoint_pad=" + str(w.checkpoint_pad))
	var outdir := ProjectSettings.globalize_path("res://redo-state/controlsfix")
	DirAccess.make_dir_recursive_absolute(outdir)
	FileAccess.open(outdir.path_join("window_probe.log"), FileAccess.WRITE).store_string("\n".join(out) + "\n")
	FileAccess.open(outdir.path_join("window_probe_result.json"), FileAccess.WRITE).store_string(JSON.stringify({"ok": ok, "lines": out}, "\t"))
	for l in out:
		print("WINDOW_PROBE ", l)
	print("WINDOW_PROBE_", "PASS" if ok else "FAIL")
	AudioDir.stop_all()
	await _wait(0.2)
	get_tree().quit(0 if ok else 1)
