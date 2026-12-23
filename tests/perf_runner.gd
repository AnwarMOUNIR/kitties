extends Node
## Real gameplay performance probe at 1920x1080: loads the golden toy-cupboard room,
## warms up, then measures frame times for ~6 s (vsync off) and writes p95/avg/1%-low.
## Run on hidden desktop: Godot --path . res://tests/perf_runner.tscn

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Save.data["equipped"]["cat"] = "tigrou"
	Game.mode = "chase"
	Game.section_index = 0
	var w := GameplayWorld.new()
	add_child(w)
	w.build(0, "chase", "start", {"qa_fast": true})
	await get_tree().create_timer(2.0, true, false, true).timeout
	# let the first landing + camera settle, then measure 6 seconds of live gameplay
	var frames: Array = []
	var t0 := Time.get_ticks_usec()
	var last := t0
	while (Time.get_ticks_usec() - t0) < 6_000_000:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var dt := float(now - last) / 1_000_000.0
		last = now
		if dt > 0.0005 and dt < 0.5:
			frames.append(1.0 / dt)
	frames.sort()
	var n := frames.size()
	var avg := 0.0
	for f in frames:
		avg += f
	avg /= maxf(1.0, float(n))
	var p95_low: float = 0.0   # 5th percentile fps (95% of frames faster)
	var p99_low: float = 0.0
	var p95_high: float = 0.0
	if n > 0:
		p95_low = float(frames[clampi(int(float(n) * 0.05), 0, n - 1)])
		p99_low = float(frames[clampi(int(float(n) * 0.01), 0, n - 1)])
		p95_high = float(frames[clampi(int(float(n) * 0.95), 0, n - 1)])
	var result := {
		"resolution": [1920, 1080], "renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")),
		"gpu": RenderingServer.get_video_adapter_name(), "vsync": "disabled", "frames": n, "seconds": 6.0,
		"fps_avg": snappedf(avg, 0.1), "fps_p95_low": snappedf(p95_low, 0.1), "fps_p99_low": snappedf(p99_low, 0.1),
		"fps_p95_high": snappedf(p95_high, 0.1), "fps_p95": snappedf(p95_low, 0.1),
		"scene": "golden toy-cupboard-01, cat on start pad, live camera + particles + audio dummy",
		"at": Time.get_datetime_string_from_system(true)
	}
	var out := ProjectSettings.globalize_path("res://redo-state/evidence/perf")
	DirAccess.make_dir_recursive_absolute(out)
	FileAccess.open(out.path_join("perf.json"), FileAccess.WRITE).store_string(JSON.stringify(result, "\t"))
	print("PERF_RESULT ", JSON.stringify(result))
	await get_tree().create_timer(0.2).timeout
	get_tree().quit(0)
