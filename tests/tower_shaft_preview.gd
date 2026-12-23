extends Node
## Lead preview for the streamed endless tower backdrop (TowerShaft).
## Builds one band per theme at its real ordinal, renders an in-band 3/4 view + a
## theme palette sheet, and checks API/timing. Hidden desktop only via tools/hidden_run.ps1.

const OUT := "redo-state/endless/shaft"
const H := 6.5
const THEMES := ["toy-cupboard", "butter-bakery", "piano-loft", "kiwi-boba", "honey-keyboard", "candy-factory", "midnight-kitchen", "larrys-boiler"]
var shaft
var cam: Camera3D

func _ready() -> void:
	call_deferred("_run")

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _run() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + OUT))
	shaft = load("res://game/rooms/tower_shaft.gd").new()
	add_child(shaft)
	shaft.setup()
	cam = Camera3D.new()
	cam.fov = 58.0
	cam.current = true
	add_child(cam)
	print("SHAFT_PREVIEW start")
	# add one band per theme at its real ordinal (0,4,8,...,28) so geometry sits at real y
	var ms_total := 0
	var max_ms := 0.0
	for t in THEMES.size():
		var ordinal := t * 4
		var t0 := Time.get_ticks_usec()
		var band = shaft.add_band(ordinal, ordinal, THEMES[t], H)
		var ms := float(Time.get_ticks_usec() - t0) / 1000.0
		ms_total += int(ms)
		max_ms = maxf(max_ms, ms)
		print("SHAFT_BAND theme=", THEMES[t], " ordinal=", ordinal, " ms=", snappedf(ms, 0.1), " has=", shaft.has_band(ordinal), " live=", shaft.live_band_count(), " node=", band.name if band != null else "null")
	print("SHAFT_TIMING total_ms=", ms_total, " max_ms=", snappedf(max_ms, 0.1))
	# Render one composed in-band view per theme from a chase-like 3/4 angle looking along the band.
	for t in THEMES.size():
		var ordinal := t * 4
		var base_y := float(ordinal) * H
		shaft.set_theme(THEMES[t], true)
		shaft.update_fill(Vector3(-2.6, base_y + 2.1, 1.2))
		# camera inside the band, near the front-left, looking up/along toward the back wall & right edge
		cam.global_position = Vector3(-1.9, base_y + 2.25, 3.9)
		cam.look_at(Vector3(1.8, base_y + 2.9, -4.4), Vector3.UP)
		await _wait(0.35)
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(ProjectSettings.globalize_path("res://%s/band-%s.png" % [OUT, THEMES[t]]))
		print("SHAFT_SHOT ", THEMES[t])
	# one shot looking down the shaft from high in the toy band (tower feeling)
	shaft.set_theme("toy-cupboard", true)
	cam.global_position = Vector3(3.2, 5.8, 4.6)
	cam.look_at(Vector3(-2.4, 1.8, -3.6), Vector3.UP)
	await _wait(0.3)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://%s/shaft-view.png" % OUT))
	# cleanup API proof
	shaft.remove_band(0)
	await _wait(0.15)
	print("SHAFT_CLEANUP has0=", shaft.has_band(0), " live=", shaft.live_band_count())
	print("SHAFT_PREVIEW_DONE")
	get_tree().quit(0)
