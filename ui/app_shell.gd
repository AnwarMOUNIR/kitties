extends Node
## Kitten Tower application shell: owns the live 3D world (home diorama, studio,
## gameplay tower, lounges), the UI layers, screen routing, pause/photo/emote modals,
## audio transitions and the exported-build QA hooks (--qa-smoke).

const SCREEN_SCRIPTS := {
	"home": "res://ui/home_screen.gd",
	"cat-select": "res://ui/cat_select_screen.gd",
	"wardrobe": "res://ui/wardrobe_screen.gd",
	"settings": "res://ui/settings_screen.gd",
	"credits": "res://ui/credits_screen.gd",
	"lounges": "res://ui/lounges_screen.gd",
	"rooms": "res://ui/rooms_screen.gd",
	"error-retry": "res://ui/error_screen.gd",
}

var world_root: Node3D
var ui_root: Control
var screen_root: Control
var fade_rect: ColorRect
var hud: KTHud
var stage: MenuStage
var gameplay: GameplayWorld
var lounge_world: LoungeWorld
var overlay: Control
var screen: Control
var current_screen := ""
var world_mode := "none"
var _qa_args: PackedStringArray = []
var _qa_mode := ""
var _transitioning := false
var _current_theme := ""
var _paused_by_modal := false
var _photo_mode := false
var _landing_photo := false
var _emote_target := "gameplay"
var _wardrobe_return: Dictionary = {}
var _lounge_ctx: Dictionary = {}
var _retry_action := "home"
var _drag_active := false
var _photo_dir := "user://photos"
var _session_started := false
var _menu_music := "title"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	name = "AppShell"
	_qa_args = OS.get_cmdline_user_args()
	for a in _qa_args:
		if a.begins_with("--qa-"):
			_qa_mode = a.get_slice("=", 0)
			break
	_build_layers()
	_build_hud()
	Game.bind(self)
	_connect_game()
	InputSetup.ensure_actions()
	Save.start_session()
	if _qa_mode == "--qa-smoke":
		call_deferred("_run_qa_smoke")
		return
	# Straight into Home — no loading screen on boot.
	show_screen("home")

func _build_layers() -> void:
	world_root = Node3D.new()
	world_root.name = "WorldRoot"
	add_child(world_root)
	var layer := CanvasLayer.new()
	layer.name = "UILayer"
	layer.layer = 10
	add_child(layer)
	ui_root = Control.new()
	ui_root.name = "UIRoot"
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui_root)
	screen_root = Control.new()
	screen_root.name = "ScreenRoot"
	screen_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(screen_root)
	# modal/scrim layer sits above screens, below fade
	fade_rect = ColorRect.new()
	fade_rect.name = "Fade"
	fade_rect.color = Color(0.13, 0.09, 0.15, 0.0)
	fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(fade_rect)

func _build_hud() -> void:
	hud = KTHud.new()
	hud.name = "HUD"
	hud.visible = false
	ui_root.add_child(hud)
	hud.resume_requested.connect(_resume_from_pause)
	hud.restart_requested.connect(_restart_from_checkpoint)
	hud.exit_home_requested.connect(_exit_to_home)
	hud.emote_selected.connect(_on_emote_selected)
	hud.loop_continue_requested.connect(_on_loop_continue)
	hud.loop_home_requested.connect(_on_loop_home)
	hud.photo_capture_requested.connect(_capture_climb_photo)
	hud.photo_exit_requested.connect(_exit_photo_mode)

func _connect_game() -> void:
	Game.toast_requested.connect(_on_toast)
	Game.emote_requested.connect(func(): _open_emote_wheel("gameplay"))

func _on_toast(text: String, kind: String = "info") -> void:
	if current_screen == "gameplay" and world_mode == "gameplay":
		hud.toast(text, kind)
	elif overlay != null and is_instance_valid(overlay) and overlay.has_method("toast"):
		overlay.toast(text, kind)
	elif current_screen == "cat-select":
		# lightweight floating confirmation for direct cat purchases
		pass

func _has_arg(prefix: String) -> bool:
	for a in _qa_args:
		if a.begins_with(prefix):
			return true
	return false

func _arg_value(prefix: String, fallback: String = "") -> String:
	for a in _qa_args:
		if a.begins_with(prefix):
			return a.get_slice("=", 1)
	return fallback

func is_qa() -> bool:
	return _qa_mode != ""

# ===========================================================================
# Navigation
# ===========================================================================

func show_screen(id: String, payload: Dictionary = {}) -> void:
	if _transitioning and id != "gameplay":
		return
	_unpause()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	match id:
		"gameplay":
			_start_gameplay(payload)
			return
		"home":
			_show_home(payload)
			return
		"cat-select":
			_show_studio_screen("cat-select", payload)
			return
		"wardrobe":
			_show_studio_screen("wardrobe", payload)
			return
		"error-retry":
			_retry_action = str(payload.get("retry", "home"))
			_show_info_screen("error-retry", payload)
			return
		_:
			if SCREEN_SCRIPTS.has(id):
				_show_info_screen(id, payload)
			else:
				_show_info_screen("error-retry", {"retry": "home", "body": Loc.t("error.missing")})

func _free_screen() -> void:
	if screen != null and is_instance_valid(screen):
		screen.queue_free()
	screen = null

func _free_stage() -> void:
	if stage != null and is_instance_valid(stage):
		stage.queue_free()
	stage = null

func _free_gameplay() -> void:
	if gameplay != null and is_instance_valid(gameplay):
		gameplay.queue_free()
	gameplay = null

func _free_lounge() -> void:
	if lounge_world != null and is_instance_valid(lounge_world):
		lounge_world.queue_free()
	lounge_world = null
	if overlay != null and is_instance_valid(overlay):
		overlay.queue_free()
	overlay = null

func _clear_all_worlds() -> void:
	_free_gameplay()
	_free_lounge()
	_free_stage()
	if hud != null:
		hud.visible = false
		hud.close_modal()
	world_mode = "none"

func _show_home(payload: Dictionary = {}) -> void:
	Save.flush_pending()
	Game.run_active = false if not payload.get("keep_run", false) else Game.run_active
	_free_gameplay()
	_free_lounge()
	_free_screen()
	hud.visible = false
	hud.close_modal()
	world_mode = "menu"
	if stage == null or not is_instance_valid(stage) or stage.mode != "home":
		_free_stage()
		stage = MenuStage.new()
		stage.name = "HomeStage"
		world_root.add_child(stage)
		stage.setup("home", {"cat": str(Save.data.get("equipped", {}).get("cat", "tigrou")), "equipped": Save.data.get("equipped", {})})
	_add_screen("home", {})
	current_screen = "home"
	AudioDir.stop_ambience(0.3)
	AudioDir.set_lava(false)
	AudioDir.play_music("title", 0.7)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fade_in()

func _show_studio_screen(id: String, payload: Dictionary) -> void:
	_free_gameplay()
	_free_lounge()
	_free_screen()
	hud.visible = false
	hud.close_modal()
	world_mode = "menu"
	_free_stage()
	stage = MenuStage.new()
	stage.name = "StudioStage"
	world_root.add_child(stage)
	stage.setup("studio", {})
	_add_screen(id, payload)
	current_screen = id
	AudioDir.stop_ambience(0.3)
	AudioDir.play_music("title", 0.7)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fade_in()

func _show_info_screen(id: String, payload: Dictionary) -> void:
	_free_gameplay()
	_free_lounge()
	_free_screen()
	hud.visible = false
	hud.close_modal()
	world_mode = "menu"
	# Owner direction (fourth pass): loading screens are retired entirely from
	# the product — info/error screens always sit over the live Home diorama.
	if stage == null or not is_instance_valid(stage) or stage.mode != "home":
		_free_stage()
		stage = MenuStage.new()
		stage.name = "HomeStage"
		world_root.add_child(stage)
		stage.setup("home", {"cat": str(Save.data.get("equipped", {}).get("cat", "tigrou")), "equipped": Save.data.get("equipped", {})})
	_add_screen(id, payload)
	current_screen = id
	AudioDir.stop_ambience(0.3)
	AudioDir.play_music("title", 0.7)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fade_in()

func _add_screen(id: String, payload: Dictionary) -> void:
	var path: String = SCREEN_SCRIPTS.get(id, "")
	if path == "" or not ResourceLoader.exists(path):
		path = SCREEN_SCRIPTS["home"]
		id = "home"
	var scr = load(path).new()
	screen = scr
	screen_root.add_child(scr)
	if scr.has_method("setup"):
		scr.setup(self, payload)
	current_screen = id

func go_home() -> void:
	_unpause()
	Game.go_home()

func close_lounges() -> void:
	go_home()

func start_run(mode: String = "chase") -> void:
	_local_pals = 0
	Game.local_pals = 0
	Game.start_run("chase", {})

func continue_run() -> void:
	_local_pals = 0
	Game.local_pals = 0
	Game.continue_run()

func start_local_coop(players: int = 4) -> void:
	_local_pals = clampi(players - 1, 1, 3)
	Game.local_pals = _local_pals
	Game.start_run("chase", {"section": 0})

var _local_pals := 0

func get_menu_stage() -> MenuStage:
	return stage

func enter_lounge(id: String, from_run: bool = false) -> void:
	Game.enter_lounge(id, from_run)

func retry_last() -> void:
	match _retry_action:
		"network":
			show_screen("rooms")
		_:
			go_home()

func close_wardrobe() -> void:
	if not _wardrobe_return.is_empty():
		var ctx := _wardrobe_return.duplicate(true)
		_wardrobe_return = {}
		Game.in_lounge = true
		Game.lounge_id = str(ctx.get("lounge", "warm-laundry"))
		show_lounge(Game.lounge_id, bool(ctx.get("from_run", false)))
	else:
		go_home()

func open_wardrobe_from_lounge(id: String, from_run: bool) -> void:
	_wardrobe_return = {"lounge": id, "from_run": from_run}
	_show_studio_screen("wardrobe", {"return_to": "lounge"})

func buy_cat_direct(cid: String) -> void:
	var res: Dictionary = Save.purchase_offer("cat:" + cid)
	if res.get("ok", false):
		AudioDir.play_ui("success")
		hud.toast(Loc.t("wardrobe.unlocked_cat", {"name": str(Catalog.cat(cid).get("name", cid))}), "success")
		show_screen("cat-select", {"cat": cid})
	else:
		AudioDir.play_ui("error")
		hud.toast(Loc.t("wardrobe.insufficient") if str(res.get("reason", "")) == "insufficient" else Loc.t("wardrobe.owned_error"), "warning")

# ===========================================================================
# Gameplay
# ===========================================================================

func _start_gameplay(payload: Dictionary) -> void:
	_unpause()
	_transitioning = false
	_photo_mode = false
	_free_lounge()
	_free_screen()
	_free_stage()
	_free_gameplay()
	hud.close_modal()
	hud.visible = true
	hud.set_prompt("")
	hud.set_chase_warn(false)
	hud.set_hud_visible(true)
	world_mode = "gameplay"
	current_screen = "gameplay"
	var section := int(payload.get("section", Game.section_index))
	var pad := str(payload.get("pad", "start"))
	# One endless climb with rising lava; no product-side mode split.
	Game.mode = "chase"
	Game.section_index = section
	Game.run_active = true
	Game.in_lounge = false
	gameplay = GameplayWorld.new()
	gameplay.name = "GameplayWorld"
	world_root.add_child(gameplay)
	gameplay.build(section, Game.mode, pad, {"qa_fast": is_qa(), "precollected": Game.get("pending_precollected") if Game.get("pending_precollected") != null else []})
	_wire_gameplay(gameplay)
	var theme_id := str(Catalog.SECTIONS[clampi(section, 0, Catalog.total_sections() - 1)].get("theme", "toy-cupboard"))
	_current_theme = theme_id
	AudioDir.play_ambience(theme_id, 0.7)
	AudioDir.play_music("chase", 0.5)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if not is_qa() and not _photo_mode else Input.MOUSE_MODE_VISIBLE

func _wire_gameplay(g: GameplayWorld) -> void:
	g.lounge_requested.connect(_on_lounge_requested)
	g.emote_wheel_requested.connect(func(): _open_emote_wheel("gameplay"))
	g.prompt_changed.connect(func(t: String): hud.set_prompt(t))
	g.chase_warning_changed.connect(func(w: bool): hud.set_chase_warn(w))
	g.photo_requested.connect(func(): _enter_photo_mode())
	g.respawned.connect(_on_respawned)
	if g.has_signal("section_advanced"):
		g.section_advanced.connect(_on_section_advanced)

## Continuous endless climb: the single GameplayWorld streams landings ahead and
## advances logical sections internally. There is no world swap, teleport, wait,
## fade or loading screen at a section boundary — only the ambience updates when
## the tower moves into a new theme.
func _on_section_advanced(_prev_idx: int, _next_idx: int, theme_id: String, _wrapped: bool) -> void:
	if theme_id != _current_theme:
		_current_theme = theme_id
		AudioDir.play_ambience(theme_id, 0.35)
	Game.reset_transition_guard()
	hud.set_chase_warn(false)
	hud.set_prompt("")

func _on_respawned(pad: String, reason: String) -> void:
	if gameplay != null and is_instance_valid(gameplay):
		hud.set_chase_warn(gameplay.is_chase_warning())
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if not is_qa() else Input.MOUSE_MODE_VISIBLE

func _on_loop_continue() -> void:
	_unpause()
	Game.reset_transition_guard()
	Game.launch_section(Game.mode, 0, "start")

func _on_loop_home() -> void:
	_unpause()
	Game.go_home()

func _on_lounge_requested(lounge_id: String) -> void:
	if lounge_id == "":
		return
	Game.enter_lounge(lounge_id, true)

func show_lounge(lounge_id: String, from_run: bool = false) -> void:
	_unpause()
	_free_gameplay()
	_free_stage()
	_free_screen()
	_free_lounge()
	hud.visible = false
	hud.close_modal()
	world_mode = "lounge"
	current_screen = "lounge"
	_lounge_ctx = {"id": lounge_id, "from_run": from_run}
	var lounge: Dictionary = Catalog.lounge(lounge_id)
	lounge_world = LoungeWorld.new()
	lounge_world.name = "LoungeWorld"
	world_root.add_child(lounge_world)
	lounge_world.build(lounge_id, from_run)
	var ov_script = load("res://ui/lounge_overlay.gd")
	overlay = ov_script.new()
	ui_root.add_child(overlay)
	overlay.setup(self, lounge_world, lounge, from_run)
	Game.in_lounge = true
	Game.lounge_id = lounge_id
	Game.screen = "lounge"
	AudioDir.stop_ambience(0.4)
	AudioDir.set_lava(false)
	AudioDir.play_music(str(lounge.get("music", "lounge-warm-laundry")), 0.6)
	AudioDir.set_purr(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if is_qa() else Input.MOUSE_MODE_CAPTURED
	_fade_in(0.22)

func restore_lounge_mouse() -> void:
	# Called by LoungeOverlay after a modal closes: go back to standard captured
	# third-person mouse look in the lounge.
	if world_mode == "lounge" and not is_qa() and not _photo_mode:
		var modal_open: bool = overlay != null and is_instance_valid(overlay) and overlay.has_method("is_modal_open") and bool(overlay.is_modal_open())
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if modal_open else Input.MOUSE_MODE_CAPTURED

func open_lounge_emote_wheel() -> void:
	_open_emote_wheel("lounge")

func take_lounge_photo() -> void:
	if overlay == null or lounge_world == null:
		return
	if overlay.is_modal_open():
		overlay.close_modal()
	lounge_world.photo_pose()
	await get_tree().process_frame
	overlay.visible = false
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := _abs_photo_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("lounge-%s.png" % Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_"))
	img.save_png(path)
	overlay.visible = true
	AudioDir.play_ui("success")
	Save.record_stat("photos", 1)
	var n := int(Save.data.get("stats", {}).get("photos", 0))
	overlay.toast(Loc.t("lounge.photo_taken", {"n": n}), "success")

func _abs_photo_dir() -> String:
	return ProjectSettings.globalize_path(_photo_dir)

func leave_lounge() -> void:
	if overlay != null and is_instance_valid(overlay) and overlay.is_modal_open():
		overlay.close_modal()
		return
	AudioDir.set_purr(false)
	if Game.in_lounge and bool(_lounge_ctx.get("from_run", false)) and Game.run_active:
		Game.return_from_lounge()
	else:
		Game.in_lounge = false
		Game.lounge_id = ""
		Game.go_home()

func _on_pause_pressed() -> void:
	if world_mode == "gameplay" and gameplay != null and is_instance_valid(gameplay) and not gameplay._finished:
		if hud.modal_is("pause") or hud.is_modal_open():
			return
		_paused_by_modal = true
		get_tree().paused = true
		Save.flush_pending()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hud.visible = true
		hud.show_pause()
	elif world_mode == "lounge":
		if overlay != null and is_instance_valid(overlay) and overlay.has_method("is_modal_open") and overlay.is_modal_open():
			overlay.close_modal()
			restore_lounge_mouse()
		else:
			leave_lounge()
	elif current_screen in ["cat-select", "wardrobe", "settings", "credits", "rooms", "lounges", "error-retry"]:
		if current_screen == "wardrobe":
			close_wardrobe()
		else:
			go_home()

func _resume_from_pause() -> void:
	_unpause()
	if current_screen == "gameplay":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if not is_qa() else Input.MOUSE_MODE_VISIBLE

func _restart_from_checkpoint() -> void:
	_unpause()
	Save.flush_pending()
	if gameplay != null and is_instance_valid(gameplay):
		var pad := gameplay.respawn_pad_name
		var sec := Game.section_index
		var md := Game.mode
		_free_gameplay()
		_transitioning = true
		_start_gameplay({"section": sec, "mode": md, "pad": pad})
		_transitioning = false

func _exit_to_home() -> void:
	_unpause()
	Save.flush_pending()
	Game.go_home()

func _unpause() -> void:
	_paused_by_modal = false
	if is_inside_tree():
		get_tree().paused = false

# ===========================================================================
# Modals: emote wheel, photo mode, pause input
# ===========================================================================

func _open_emote_wheel(target: String) -> void:
	if hud == null:
		return
	if _photo_mode or _transitioning:
		return
	if world_mode != "gameplay" and world_mode != "lounge":
		return
	if hud.is_modal_open():
		return
	_emote_target = target
	_paused_by_modal = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.visible = true
	hud.show_emote_wheel(str(Save.data.get("emote", "wave")))

func _on_emote_selected(id: String) -> void:
	_unpause()
	if _emote_target == "lounge" and lounge_world != null and is_instance_valid(lounge_world):
		lounge_world.play_emote(id)
		if overlay != null:
			overlay.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		if gameplay != null and is_instance_valid(gameplay):
			gameplay.play_emote(id)
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if not is_qa() else Input.MOUSE_MODE_VISIBLE

func _enter_photo_mode() -> void:
	if world_mode != "gameplay" or gameplay == null or _transitioning:
		return
	_photo_mode = true
	gameplay.set_player_control(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.visible = true
	hud.show_photo_bar()

func _exit_photo_mode() -> void:
	if not _photo_mode:
		return
	_photo_mode = false
	hud.end_photo_mode()
	if gameplay != null and is_instance_valid(gameplay) and not gameplay._finished:
		gameplay.set_player_control(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if not is_qa() else Input.MOUSE_MODE_VISIBLE

func _capture_climb_photo() -> void:
	if not _photo_mode or gameplay == null:
		return
	hud.visible = false
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := _abs_photo_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("climb-%s.png" % Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_"))
	img.save_png(path)
	hud.visible = true
	Save.record_stat("photos", 1)
	hud.show_photo_bar()
	var n := int(Save.data.get("stats", {}).get("photos", 0))
	hud.toast(Loc.t("photo.saved") + " · " + Loc.t("lounge.photo_taken", {"n": n}), "success")

# ===========================================================================
# Input
# ===========================================================================

func _unhandled_input(event: InputEvent) -> void:
	# Clicking the 3D view after alt-tab / cursor release re-captures the mouse for
	# standard third-person look (no need to hold any mouse button).
	if not is_qa() and world_mode in ["gameplay", "lounge"] and not _photo_mode and not get_tree().paused:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var modal_open: bool = hud.is_modal_open() or (overlay != null and is_instance_valid(overlay) and overlay.has_method("is_modal_open") and bool(overlay.is_modal_open()))
			if not modal_open and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Studio drag-to-rotate (only unhandled drags on the 3D area rotate the cat)
	if current_screen in ["cat-select", "wardrobe"] and stage != null and is_instance_valid(stage):
		if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_drag_active = (event as InputEventMouseButton).pressed
		elif event is InputEventMouseMotion and _drag_active:
			stage.rotate_by((event as InputEventMouseMotion).relative.x)
	if event.is_action_pressed("pause"):
		if get_tree().paused and hud.is_modal_open():
			return
		if world_mode == "gameplay" and _photo_mode:
			get_viewport().set_input_as_handled()
			_exit_photo_mode()
			return
		get_viewport().set_input_as_handled()
		_on_pause_pressed()
		return
	if event.is_action_pressed("photo") and world_mode == "gameplay" and not _photo_mode:
		get_viewport().set_input_as_handled()
		_enter_photo_mode()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		Save.save_now()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		# After alt-tabbing back into a climb/lounge, restore standard captured
		# mouse-look unless a menu/modal is open.
		if not is_qa() and world_mode in ["gameplay", "lounge"] and not get_tree().paused and not _photo_mode:
			var modal_open: bool = hud.is_modal_open() or (overlay != null and is_instance_valid(overlay) and overlay.has_method("is_modal_open") and bool(overlay.is_modal_open()))
			if not modal_open:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# ===========================================================================
# Fades
# ===========================================================================

func _fade_in(dur: float = 0.28) -> void:
	# Product has no loading/dark fade: screens and section hand-offs appear instantly.
	if fade_rect == null:
		return
	fade_rect.color.a = 0.0

func _fade_out(dur: float = 0.18) -> void:
	if fade_rect == null:
		return
	fade_rect.color.a = 0.0

# ===========================================================================
# QA hooks (exported build)
# ===========================================================================

func _smoke_wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _run_qa_smoke() -> void:
	var ev := {"ok": false, "screens": [], "errors": [], "build": Catalog.VERSION, "godot": str(Engine.get_version_info().get("string", "")), "physics": str(ProjectSettings.get_setting("physics/3d/physics_engine", "")), "renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")), "timestamp": Time.get_datetime_string_from_system(true)}
	print("QA_SMOKE_BEGIN")
	await get_tree().process_frame
	await _smoke_wait(0.4)
	# Home
	show_screen("home")
	await _smoke_wait(0.9)
	ev["screens"].append("home")
	if current_screen != "home" or screen == null:
		ev["errors"].append("home_not_shown")
	print("QA_SMOKE_STEP home screen=", current_screen)
	# Cat select
	show_screen("cat-select", {"cat": "tigrou"})
	await _smoke_wait(0.8)
	ev["screens"].append("cat-select")
	if current_screen != "cat-select" or stage == null or stage.cat_rig == null:
		ev["errors"].append("cat_select_not_shown")
	print("QA_SMOKE_STEP cat-select screen=", current_screen)
	# Play (normal route: equip + start run)
	if not Save.owns_cat("tigrou"):
		ev["errors"].append("starter_cat_missing")
	Save.equip_cat("tigrou")
	start_run("chase")
	await _smoke_wait(1.1)
	ev["screens"].append("gameplay")
	var on_floor := false
	var cat_pos := Vector3.ZERO
	if gameplay != null and is_instance_valid(gameplay) and gameplay.player != null:
		on_floor = gameplay.player.is_on_floor()
		cat_pos = gameplay.player.global_position
	if current_screen != "gameplay" or gameplay == null or not on_floor:
		ev["errors"].append("gameplay_not_ready")
	ev["cat_pos"] = [snappedf(cat_pos.x, 0.01), snappedf(cat_pos.y, 0.01), snappedf(cat_pos.z, 0.01)]
	ev["on_floor"] = on_floor
	ev["section"] = Game.section_index
	ev["mode"] = Game.mode
	ev["window"] = [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y]
	ev["viewport"] = [int(get_viewport().get_visible_rect().size.x), int(get_viewport().get_visible_rect().size.y)]
	ev["ok"] = ev["errors"].is_empty() and ev["screens"] == ["home", "cat-select", "gameplay"]
	var f := FileAccess.open("user://qa_smoke.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(ev, "\t"))
		f.close()
	if ev["ok"]:
		print("QA_SMOKE PASS screens=home,cat-select,gameplay on_floor=", on_floor, " section=", Game.section_index, " build=", Catalog.VERSION)
		AudioDir.stop_all()
		await _smoke_wait(0.2)
		get_tree().quit(0)
	else:
		print("QA_SMOKE FAIL errors=", ev["errors"], " screens=", ev["screens"], " on_floor=", on_floor)
		AudioDir.stop_all()
		await _smoke_wait(0.2)
		get_tree().quit(1)
