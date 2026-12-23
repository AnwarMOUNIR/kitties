extends Node
## Verifies second-pass controls & checkpoints:
##  - standard third-person look: mouse right → yaw right; no auto-align fight while moving; V recenters
##  - WASD camera-relative (W runs along camera look, D strafes right)
##  - safe pads are real checkpoints: mid touch → saved pad, respawn returns to mid, reload/continue resumes mid
##  - product start_run always selects the single endless lava mode
## Run headless: Godot --headless --fixed-fps 60 --path . res://tests/controls_checkpoint_test.tscn -- --profile=iso

var checks := 0
var fails := 0
var lines: Array = []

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

func _release() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right", "jump"]:
		Input.action_release(a)

func _run() -> void:
	Save.reset_profile()
	Save.data["equipped"]["cat"] = "tigrou"
	Save.save_now()
	# --- product single mode ---
	Game.start_run("chill", {})
	chk("start_run('chill') selects single endless lava mode", Game.mode == "chase", Game.mode)
	# clean up any app-less side effects
	await get_tree().process_frame
	Game.run_active = false

	var w := GameplayWorld.new()
	add_child(w)
	w.build(0, "chase", "start", {"qa_fast": true})
	var cam: ChaseCamera = w.camera
	var p: PlayerController = w.player
	await _wait(0.4)
	chk("lava present by default", w.lava_plane != null and w.lava_plane.visible)
	chk("camera is ChaseCamera current", cam.is_current() and p.camera_rig == cam)

	# --- mouse look direction ---
	var y0 := cam.yaw
	# Directly exercise the look handler (headless cannot capture a real cursor).
	cam.orbit(100, 0)
	chk("mouse right turns view right (yaw increases)", cam.yaw > y0 + 0.02, "dyaw=%.3f" % (cam.yaw - y0))
	var p0 := cam.pitch_elev_deg
	cam.orbit(0, 100)
	chk("mouse down looks down (higher elevation)", cam.pitch_elev_deg > p0 + 0.02, "dpitch=%.2f" % (cam.pitch_elev_deg - p0))

	# --- no auto-align fight while moving ---
	w.player.spawn_at(w.layout["start"]["pos"] + Vector3(0, 0.04, 0), float(w.layout["start"]["yaw"]), cam)
	await _wait(0.2)
	cam.yaw = 0.73
	cam.pitch_elev_deg = 38.0
	Input.action_press("move_forward")
	await _wait(0.6)
	Input.action_release("move_forward")
	chk("camera yaw not yanked while moving (no auto-align)", absf(angle_difference(cam.yaw, 0.73)) < 0.06, "yaw=%.3f" % cam.yaw)

	# --- camera-relative W ---
	var start_p: Vector3 = w.layout["start"]["pos"]
	w.player.spawn_at(start_p + Vector3(0, 0.04, 0), 0.0, cam)
	await _wait(0.3)
	# --- V recenter behind cat (before moving, on the pad) ---
	cam.yaw = 1.9
	var v_down := InputEventAction.new()
	v_down.action = "camera_reset"
	v_down.pressed = true
	Input.parse_input_event(v_down)
	await _wait(0.1)
	var v_up := InputEventAction.new()
	v_up.action = "camera_reset"
	v_up.pressed = false
	Input.parse_input_event(v_up)
	await _wait(0.1)
	chk("V recenters camera behind cat facing", absf(angle_difference(cam.yaw, p.get_facing_yaw())) < 0.12, "yaw=%.2f facing=%.2f" % [cam.yaw, p.get_facing_yaw()])
	cam.yaw = PI * 0.5   # looking along +X
	await _wait(0.05)
	var a := p.global_position
	Input.action_press("move_forward")
	await _wait(0.22)
	Input.action_release("move_forward")
	await _wait(0.1)
	var b := p.global_position
	chk("W moves along camera facing (+X when looking +X)", b.x > a.x + 0.2 and absf(b.z - a.z) < 0.25, "dx=%.2f dz=%.2f" % [b.x - a.x, b.z - a.z])

	# --- safe pad checkpoint ---
	# Fourth pass: landings stream in ~6 ahead, so the mid safe pad (landing 7 of
	# this section) may not be spawned yet while standing on the start pad. Ask
	# the stream to spawn it now, then exercise the real SafePad touch logic.
	if w.mid_pad == null:
		var mid_seq: int = int(w.stream_state()["cur_ordinal"]) * w.STEPS + 1 + w.MID_IDX
		w._spawn_node(mid_seq)
		w._sync_current()
	w._touch_pad(w.mid_pad)
	chk("mid pad sets world checkpoint_pad", w.checkpoint_pad == "mid", w.checkpoint_pad)
	var cp: Dictionary = Save.data.get("checkpoint", {})
	chk("mid pad saves checkpoint with pad=mid", bool(cp.get("valid", false)) and str(cp.get("pad", "")) == "mid" and int(cp.get("section_index", -1)) == 0, str(cp))
	var mid_pos: Vector3 = w.layout["slots"][int(w.layout["mid_idx"])]["pos"]
	# force a lava/fall respawn and verify we return to the mid pad
	w._request_respawn("lava")
	await _wait(0.8)
	var dmid := Vector2(p.global_position.x - mid_pos.x, p.global_position.z - mid_pos.z).length()
	chk("respawn after touching mid pad returns to mid pad", dmid < 1.0 and absf(p.global_position.y - (mid_pos.y + 0.03)) < 0.35, "d=%.2f pos=%s mid=%s" % [dmid, str(p.global_position.snapped(Vector3(0.01,0.01,0.01))), str(mid_pos)])
	chk("respawn preserves mid checkpoint_pad", w.checkpoint_pad == "mid", w.checkpoint_pad)

	# --- reload profile & resume at mid ---
	Save.save_now()
	Save.reload_profile()
	var cp2: Dictionary = Save.continue_target()
	chk("checkpoint survives reload", bool(cp2.get("valid", false)) and str(cp2.get("pad", "")) == "mid" and int(cp2.get("section_index", -1)) == 0, str(cp2))
	w.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	Save.save_now()
	var w2 := GameplayWorld.new()
	add_child(w2)
	w2.build(int(cp2.get("section_index", 0)), "chase", str(cp2.get("pad", "start")), {"qa_fast": true})
	await _wait(0.4)
	var mid2: Vector3 = w2.layout["slots"][int(w2.layout["mid_idx"])]["pos"]
	var d2 := Vector2(w2.player.global_position.x - mid2.x, w2.player.global_position.z - mid2.z).length()
	chk("continuing loads at mid checkpoint", w2.checkpoint_pad == "mid" and d2 < 1.2, "cp=%s d=%.2f" % [w2.checkpoint_pad, d2])
	chk("checkpoint world has lava", w2.lava_plane != null)
	w2.queue_free()
	await get_tree().process_frame

	# --- start pad fallback checkpoint ---
	var w3 := GameplayWorld.new()
	add_child(w3)
	w3.build(1, "chase", "start", {"qa_fast": true})
	await _wait(0.4)
	chk("fresh section starts with start checkpoint", w3.checkpoint_pad == "start" and str(Save.data.get("checkpoint", {}).get("pad", "")) == "start", str(Save.data.get("checkpoint", {})))
	Save.set_checkpoint(1, "chase", "", "start")
	Save.clear_checkpoint()
	w3.queue_free()
	await get_tree().process_frame

	var out := ProjectSettings.globalize_path("res://redo-state/controlsfix")
	DirAccess.make_dir_recursive_absolute(out)
	var ok := fails == 0
	lines.append("")
	lines.append("CONTROLS_CHECKPOINT_%s checks=%d fails=%d" % ["PASS" if ok else "FAIL", checks, fails])
	var f := FileAccess.open(out.path_join("controls_checkpoint.log"), FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	FileAccess.open(out.path_join("controls_checkpoint_result.json"), FileAccess.WRITE).store_string(JSON.stringify({"ok": ok, "checks": checks, "fails": fails}, "\t"))
	print(lines[lines.size() - 1])
	get_tree().quit(0 if ok else 1)
