extends Node
## UI capture runner (source builds only): drives the real AppShell screens on a hidden
## desktop and saves 1920x1080 gameplay/menu screenshots for evidence + design review.
## Usage: ... -- --qa-ui --out redo-state/evidence/ui --only home,cat-select,...

var out_dir := "redo-state/evidence/ui"
var only: PackedStringArray = []
var shell: Node
var _shots := 0

func _ready() -> void:
	var arr := OS.get_cmdline_user_args()
	for i in arr.size():
		var a := arr[i]
		if a.begins_with("--out=") and a.get_slice("=", 1) != "":
			out_dir = a.get_slice("=", 1)
		elif a == "--out" and i + 1 < arr.size():
			out_dir = arr[i + 1]
		elif a.begins_with("--only=") and a.get_slice("=", 1) != "":
			only = a.get_slice("=", 1).split(",")
		elif a == "--only" and i + 1 < arr.size():
			only = arr[i + 1].split(",")
	call_deferred("_run")

func _want(n: String) -> bool:
	return only.is_empty() or only.has(n)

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
	print("UI_SHOT ", path, " ", img.get_size(), " err=", err)

func _prepare_profile() -> void:
	# Deterministic QA fixture: cozy mid-progress profile, never written to release data.
	Save.data["seen_onboarding"] = true
	Save.data["coins"] = 420
	Save.data["owned_cats"] = ["tigrou", "mochi"]
	Save.data["owned_pieces"] = ["chicken-hood", "berry-cap"]
	Save.data["owned_sets"] = []
	Save.data["owned_trails"] = ["sparkle", "hearts"]
	Save.data["equipped"] = {"cat": "tigrou", "head": "", "eyes": "", "body": "", "back": "", "paws": "", "trail": "sparkle"}
	Save.data["stats"]["best_section"] = 5
	Save.data["stats"]["sections_cleared"] = 6
	Save.data["checkpoint"] = {"valid": true, "section_index": 4, "mode": "chase", "lounge": "", "pad": "mid"}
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
	await _wait(1.6)
	if _want("home"):
		shell.show_screen("home")
		await _wait(1.5)
		await _shot("home")
		# First-run onboarding overlay
		Save.data["seen_onboarding"] = false
		shell.show_screen("home")
		await _wait(1.0)
		await _shot("onboarding")
		if shell.screen != null and shell.screen.has_method("dismiss_onboarding_for_qa"):
			shell.screen.dismiss_onboarding_for_qa()
		Save.data["seen_onboarding"] = true
		await _wait(0.3)
	# Cat Select
	if _want("cat-select"):
		shell.show_screen("cat-select", {"cat": "tigrou"})
		await _wait(1.4)
		await _shot("cat-select")
		await _shot("cat-select-front")
		shell.show_screen("cat-select", {"cat": "mochi"})
		await _wait(1.2)
		if shell.stage != null:
			shell.stage.set_yaw(PI)
		await _wait(0.8)
		await _shot("cat-select-mochi-rear")
	# Wardrobe
	if _want("wardrobe"):
		shell.show_screen("wardrobe", {"cat": "tigrou"})
		await _wait(1.4)
		await _shot("wardrobe")
		await _shot("wardrobe-costumes")
		# try on a locked piece (preview before buying) and capture
		if shell.screen != null and shell.screen.has_method("_try_piece"):
			shell.screen._try_piece("berry-cap")
			await _wait(0.6)
			await _shot("wardrobe-preview")
		if shell.screen != null:
			shell.screen.tab = "trails"
			shell.screen._refresh_all()
			await _wait(0.5)
			await _shot("wardrobe-trails")
			shell.screen.tab = "cats"
			shell.screen._refresh_all()
			await _wait(0.5)
			await _shot("wardrobe-cats")
	# Settings / credits / lounges / rooms if screens exist
	if _want("settings") and ResourceLoader.exists("res://ui/settings_screen.gd"):
		shell.show_screen("settings")
		await _wait(0.9)
		await _shot("settings")
	if _want("credits") and ResourceLoader.exists("res://ui/credits_screen.gd"):
		shell.show_screen("credits")
		await _wait(0.8)
		await _shot("credits")
	if _want("lounges") and ResourceLoader.exists("res://ui/lounges_screen.gd"):
		shell.show_screen("lounges")
		await _wait(0.8)
		await _shot("lounges")
	if _want("rooms"):
		shell.show_screen("rooms")
		await _wait(0.8)
		await _shot("rooms")
	if _want("error") and ResourceLoader.exists("res://ui/error_screen.gd"):
		shell.show_screen("error-retry", {"body": Loc.t("error.network"), "retry": "network"})
		await _wait(0.7)
		await _shot("error-retry")
	# French pass (live language switch rebuild)
	if _want("fr"):
		Settings.set_value("language", "fr")
		shell.show_screen("home")
		await _wait(1.2)
		await _shot("home-fr")
		shell.show_screen("cat-select", {"cat": "tigrou"})
		await _wait(1.0)
		await _shot("cat-select-fr")
		shell.show_screen("settings")
		await _wait(0.8)
		await _shot("settings-fr")
		Settings.set_value("language", "en")
		await _wait(0.3)
	# Gameplay
	if _want("gameplay"):
		shell.start_run("chase")
		await _wait(2.2)
		await _shot("gameplay-start")
		# pause overlay
		shell._on_pause_pressed()
		await _wait(0.6)
		await _shot("pause")
		shell.hud._resume_from_pause()
		await _wait(0.4)
		# emote wheel
		shell._open_emote_wheel("gameplay")
		await _wait(0.5)
		await _shot("emote-wheel")
		shell._on_emote_selected("wave")
		await _wait(0.6)
		await _shot("gameplay-wave")
	# Lounge (capture one lounge with overlay + treats modal)
	if _want("lounge"):
		shell.show_lounge("warm-laundry", false)
		await _wait(1.8)
		await _shot("lounge-warm-laundry")
		if shell.overlay != null:
			shell.overlay._open_treats()
			await _wait(0.6)
			await _shot("lounge-treats")
			shell.overlay.close_modal()
	# Endless climb — lava is always present now (same single mode; captured again at
	# the start so the evidence set has a second warm-up angle of the golden room).
	if _want("chase"):
		shell.start_run("chase")
		await _wait(2.2)
		await _shot("chase-start")
	print("UI_CAPTURE_DONE shots=", _shots)
	get_tree().quit(0)
