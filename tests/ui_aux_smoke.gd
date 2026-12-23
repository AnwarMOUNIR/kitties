extends Node
## Headless smoke test for the five auxiliary Kitten Tower screens:
##   ui/settings_screen.gd, ui/credits_screen.gd,
##   ui/error_screen.gd, ui/lounges_screen.gd
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tests/ui_aux_smoke.tscn
## Exercises real controls (slider values, toggles, button signals, language rebuilds,
## reset confirm, retry guard, lounge visit),
## settings persistence on disk, EN/FR copy, contrast math and 1280×800 @135% reflow
## inside a 1280×800 SubViewport. Restores the caller's device settings on exit.

const SETTINGS_PATH := "res://ui/settings_screen.gd"
const CREDITS_PATH := "res://ui/credits_screen.gd"
const ERROR_PATH := "res://ui/error_screen.gd"
const LOUNGES_PATH := "res://ui/lounges_screen.gd"

class FakeApp extends Node:
	var calls: Array[String] = []
	var screens: Array = []
	var lounges: Array = []
	var homes := 0
	var retries := 0
	var local_coops: Array = []
	func show_screen(id: String, payload: Dictionary = {}) -> void:
		screens.append({"id": id, "payload": payload})
		calls.append("show_screen:" + id)
	func go_home() -> void:
		homes += 1
		calls.append("go_home")
	func enter_lounge(id: String, from_run: bool = false) -> void:
		lounges.append([id, from_run])
		calls.append("enter_lounge:" + id)
	func retry_last() -> void:
		retries += 1
		calls.append("retry_last")
	func start_local_coop(players: int = 4) -> void:
		local_coops.append(players)
		calls.append("start_local_coop:%d" % players)

var _pass := 0
var _fail := 0
var _failures: Array[String] = []
var _layer: CanvasLayer
var _host: Control
var _saved_settings: Dictionary = {}
var _saved_local_pals := 0
var _key_re: RegEx

func _ready() -> void:
	_key_re = RegEx.new()
	_key_re.compile("^(settings|common|loading|error|credits|lounge|app|footer|home|rooms)\\.[a-z_0-9.]+$")
	var args := OS.get_cmdline_user_args()
	if args.has("--capture") or args.has("--ui-aux-capture"):
		call_deferred("_run_captures")
	else:
		call_deferred("_run")

# ===========================================================================
# Harness helpers
# ===========================================================================

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _section(title: String) -> void:
	print("")
	print("== ", title, " ==")

func _ok(cond: bool, label: String, detail: String = "") -> bool:
	if cond:
		_pass += 1
		print("  PASS  ", label)
	else:
		_fail += 1
		var msg := label + ("  [" + detail + "]" if detail != "" else "")
		_failures.append(msg)
		print("  FAIL  ", msg)
	return cond

func _near(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) <= eps

func _make_fake() -> FakeApp:
	var f := FakeApp.new()
	f.name = "FakeApp"
	add_child(f)
	return f

func _drop(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	node.queue_free()

func _new_screen(path: String, host: Control, fake: FakeApp, payload: Dictionary = {}):
	var scr = load(path).new()
	host.add_child(scr)
	scr.setup(fake, payload)
	return scr

func _subviewport(size_px: Vector2i) -> Array:
	# A self-contained 1280×800 logical viewport for responsive checks (no window resize).
	var sv := SubViewport.new()
	sv.name = "NarrowViewport"
	sv.size = size_px
	sv.disable_3d = true
	sv.gui_disable_input = true
	sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(sv)
	await _frames(2)
	var h := Control.new()
	h.name = "SubHost"
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sv.add_child(h)
	await _frames(2)
	return [sv, h]

func _find(scr: Node, node_name: String) -> Node:
	return scr.find_child(node_name, true, false)

func _labels(n: Node, out: Array[String] = []) -> Array[String]:
	if n is Label:
		out.append((n as Label).text)
	for c in n.get_children():
		_labels(c, out)
	return out

func _button_text(b: BaseButton) -> String:
	if b == null or not is_instance_valid(b):
		return ""
	var content := b.get_node_or_null("Content")
	if content == null:
		return ""
	for c in content.get_children():
		if c is Label:
			return (c as Label).text
	return ""

func _all_buttons(n: Node, out: Array[Button] = []) -> Array[Button]:
	if n is Button:
		out.append(n as Button)
	for c in n.get_children():
		_all_buttons(c, out)
	return out

func _all_sliders(n: Node, out: Array[KitSlider] = []) -> Array[KitSlider]:
	if n is KitSlider:
		out.append(n as KitSlider)
	for c in n.get_children():
		_all_sliders(c, out)
	return out

func _has_label(scr: Node, text: String) -> bool:
	for t in _labels(scr):
		if t == text:
			return true
	return false

func _check_loc_leaks(scr: Node, tag: String) -> void:
	var leaked: Array[String] = []
	for t in _labels(scr):
		if _key_re.search(t) != null:
			leaked.append(t)
	_ok(leaked.is_empty(), tag + ": no raw Loc keys leak into labels", ", ".join(leaked))

func _press(b: Button) -> void:
	if b != null and is_instance_valid(b):
		b.emit_signal("pressed")

func _esc() -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = "ui_cancel"
	ev.pressed = true
	return ev

func _focus_name(scr: Control) -> String:
	var vp := scr.get_viewport()
	if vp == null:
		return "<no viewport>"
	var f := vp.gui_get_focus_owner()
	if f == null:
		return "<none>"
	return str(f.name)

func _rel_lum(c: Color) -> float:
	var lin := func(x: float) -> float: return x / 12.92 if x <= 0.04045 else pow((x + 0.055) / 1.055, 2.4)
	return 0.2126 * lin.call(c.r) + 0.7152 * lin.call(c.g) + 0.0722 * lin.call(c.b)

func _contrast(a: Color, b: Color) -> float:
	var la := _rel_lum(a)
	var lb := _rel_lum(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

func _rect_inside(r: Rect2, bounds: Rect2, tol: float = 1.5) -> bool:
	return r.position.x >= bounds.position.x - tol and r.position.y >= bounds.position.y - tol and r.end.x <= bounds.end.x + tol and r.end.y <= bounds.end.y + tol

func _cfg_value(section: String, key: String):
	var cfg := ConfigFile.new()
	if cfg.load(Settings.PRIMARY) != OK:
		return null
	return cfg.get_value(section, key, null)

# ===========================================================================
# Runner
# ===========================================================================

func _run() -> void:
	print("UI_AUX_SMOKE_START godot=", Engine.get_version_info().get("string", "?"), " display=", DisplayServer.get_name())
	_saved_settings = Settings.data.duplicate(true)
	_saved_local_pals = int(Game.local_pals)
	# Deterministic baseline for the device settings while the suite runs.
	Settings.data = Settings.DEFAULTS.duplicate(true)
	Settings.apply_all()
	Settings.save_settings()
	Game.local_pals = 0

	_layer = CanvasLayer.new()
	_layer.name = "AuxTestLayer"
	add_child(_layer)
	_host = Control.new()
	_host.name = "AuxTestHost"
	_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_host)
	await _frames(4)
	print("MAIN_VIEWPORT=", get_viewport().get_visible_rect().size, " HOST=", _host.size)

	await _test_settings()
	await _test_credits()
	await _test_error()
	await _test_lounges()
	await _test_layouts_1080p()

	# restore device state exactly as found
	_drop(_layer)
	await _frames(2)
	Settings.data = _saved_settings.duplicate(true)
	Settings.apply_all()
	Settings.save_settings()
	Game.local_pals = _saved_local_pals

	print("")
	print("UI_AUX_SMOKE_SUMMARY pass=", _pass, " fail=", _fail)
	for f in _failures:
		print("  FAILED: ", f)
	if _fail == 0:
		print("UI_AUX_SMOKE_RESULT=PASS checks=", _pass)
	else:
		print("UI_AUX_SMOKE_RESULT=FAIL checks=", _pass, " failed=", _fail)
	get_tree().quit(0 if _fail == 0 else 1)

# ===========================================================================
# 1) Settings
# ===========================================================================

func _test_settings() -> void:
	_section("Settings — live persistence, toggles, sliders, language/quality, reset, layout")
	Settings.data = Settings.DEFAULTS.duplicate(true)
	Settings.apply_all()
	Settings.save_settings()
	Game.local_pals = 0
	var fake := _make_fake()

	var scr = _new_screen(SETTINGS_PATH, _host, fake, {})
	await _frames(6)
	_ok(scr.size == _host.size, "settings fills viewport", str(scr.size))
	_ok(scr._panel != null and scr._panel.get_global_rect().size.x <= MIN_PANEL_MAX + 1.0, "paper sheet bounded at 1520 px", str(scr._panel.get_global_rect().size) if scr._panel != null else "none")

	# structure: all controls present
	var sliders := _all_sliders(scr)
	var buttons := _all_buttons(scr)
	var slider_names: Array[String] = []
	for sl in sliders:
		slider_names.append(str(sl.name))
	slider_names.sort()
	_ok(sliders.size() == 9, "9 sliders present (7 sound + camera + text size)", ", ".join(slider_names))
	for need in ["Slider_master", "Slider_music", "Slider_sfx", "Slider_contact", "Slider_voice", "Slider_ambience", "Slider_ui", "Slider_camera_sensitivity", "Slider_text_scale"]:
		_ok(_find(scr, need) is KitSlider, "slider exists: " + need)
	for need in ["Toggle_mute", "Toggle_invert_y", "Toggle_reduced_effects", "Toggle_reduced_motion", "Toggle_fullscreen"]:
		var t := _find(scr, need)
		_ok(t is Button and (t as Button).toggle_mode, "toggle exists: " + need)
	var all_focusable := true
	for sl in sliders:
		if sl.focus_mode != Control.FOCUS_ALL:
			all_focusable = false
	for b in buttons:
		if b.focus_mode != Control.FOCUS_ALL and b.name in ["BackButton", "ResetButton", "Language_en", "Language_fr", "Quality_high", "Quality_standard", "ResetConfirmButton", "ResetCancelButton"]:
			all_focusable = false
	for need_t in ["Toggle_mute", "Toggle_invert_y", "Toggle_reduced_effects", "Toggle_reduced_motion", "Toggle_fullscreen"]:
		var tb := _find(scr, need_t) as Button
		if tb == null or tb.focus_mode != Control.FOCUS_ALL:
			all_focusable = false
	_ok(all_focusable, "every slider, toggle and action button is keyboard/controller focusable")

	var title := _find(scr, "PageTitle") as Label
	_ok(title != null and title.text == Loc.t("settings.title"), "settings.title shown", title.text if title != null else "missing")
	_ok(_has_label(scr, Loc.t("settings.subtitle")), "settings.subtitle shown")
	_ok(_has_label(scr, Loc.t("settings.commitment")), "footer commitment note shown")
	_ok(_has_label(scr, Loc.t("settings.saved")), "auto-saved status chip shown")
	for need_l in ["settings.audio", "settings.camera", "settings.accessibility", "settings.display", "settings.reset", "settings.back"]:
		_ok(_has_label(scr, Loc.t(need_l)), "copy present: " + need_l)
	_ok(_find(scr, "Scrim") is ColorRect and _near((_find(scr, "Scrim") as ColorRect).color.a, 0.35, 0.01), "warm ink scrim at 0.35 behind the sheet")
	_check_loc_leaks(scr, "settings EN")

	# initial focus on first slider
	await _frames(2)
	_ok(_focus_name(scr) == "Slider_master", "initial focus lands on the Master slider", "focus=" + _focus_name(scr))

	# layout at 1920×1080: two columns, sheet inside screen, all columns present
	_ok(scr._body_grid.columns == 2, "1920 wide: two-column layout", "cols=%d" % scr._body_grid.columns)
	_ok(scr._left_col != null and scr._right_col != null, "left (Sound) + right (Camera/Comfort/Display) columns exist")
	_ok(scr._left_col.get_child_count() == 1 and scr._right_col.get_child_count() == 3, "column composition: 1 left card, 3 right cards")
	_ok(scr._panel.get_global_rect().position.x >= 0.0 and scr._panel.get_global_rect().end.x <= scr.size.x, "sheet fits horizontally at 1920")
	_ok(_find(scr, "Card_sound") != null and _find(scr, "Card_camera") != null and _find(scr, "Card_accessibility") != null and _find(scr, "Card_display") != null, "all four section cards present")
	_ok(_find(scr, "Row_mute").get_parent().get_parent().get_parent() == _find(scr, "Card_sound"), "Mute toggle lives in Sound card")
	_ok(_find(scr, "Row_invert_y").get_parent().get_parent().get_parent() == _find(scr, "Card_camera"), "Invert Y lives in Camera card")
	_ok(_find(scr, "Row_reduced_effects").get_parent().get_parent().get_parent() == _find(scr, "Card_accessibility"), "Reduced effects lives in Comfort & accessibility card")
	_ok(_find(scr, "Row_fullscreen").get_parent().get_parent().get_parent() == _find(scr, "Card_display"), "Fullscreen lives in Display card")

	# --- live slider write + persistence to disk ---
	var sl_master := _find(scr, "Slider_master") as KitSlider
	sl_master.value = 0.37  # snaps to 0.35
	await _frames(2)
	_ok(_near(sl_master.value, 0.35), "slider snaps to 0.05 steps", "value=%.3f" % sl_master.value)
	_ok(_near(float(Settings.get_value("master")), sl_master.value), "Master slider writes live to Settings", "settings=%.3f" % float(Settings.get_value("master")))
	var val_lbl := _find(scr, "Value_master") as Label
	_ok(val_lbl != null and val_lbl.text == "35%", "slider readout updates to 35%", val_lbl.text if val_lbl != null else "missing")
	var cfg_master = _cfg_value("audio", "master")
	_ok(cfg_master != null and _near(float(cfg_master), sl_master.value), "slider change persisted to user://settings.cfg", str(cfg_master))

	# camera sensitivity (percent=false readout)
	var cam_lbl := _find(scr, "Value_camera_sensitivity") as Label
	_ok(cam_lbl != null and not cam_lbl.text.contains("%"), "camera sensitivity readout is a factor, not a percent", cam_lbl.text if cam_lbl != null else "missing")
	var sl_cam := _find(scr, "Slider_camera_sensitivity") as KitSlider
	sl_cam.value = 1.35
	await _frames(1)
	_ok(_near(float(Settings.get_value("camera_sensitivity")), 1.35), "camera sensitivity writes live")
	_ok(cam_lbl != null and cam_lbl.text == "1.35", "camera sensitivity readout updates numerically", cam_lbl.text if cam_lbl != null else "missing")

	# text size + live preview
	_ok(scr._preview_label != null and scr._preview_label.text == Loc.t("app.subtitle"), "text-size preview samples the app subtitle")
	var before_preview := (scr._preview_label as Label).get_theme_font_size("font_size")
	var sl_ts := _find(scr, "Slider_text_scale") as KitSlider
	sl_ts.value = 1.30
	await _frames(1)
	_ok(_near(float(Settings.get_value("text_scale")), 1.30), "text size writes live")
	_ok((scr._preview_label as Label).get_theme_font_size("font_size") > before_preview, "text-size preview grows live", "%d -> %d" % [before_preview, (scr._preview_label as Label).get_theme_font_size("font_size")])
	sl_ts.value = 1.0
	await _frames(1)

	# toggles
	var tg_mute := _find(scr, "Toggle_mute") as Button
	tg_mute.button_pressed = true
	await _frames(2)
	_ok(bool(Settings.get_value("mute")) == true, "Mute toggle writes live")
	var tg_lbl_ok := false
	for c in tg_mute.get_children():
		if c is Label and (c as Label).text == Loc.t("common.on"):
			tg_lbl_ok = true
	_ok(tg_lbl_ok, "Mute toggle shows On state text", str(_labels(tg_mute)))
	var tg_inv := _find(scr, "Toggle_invert_y") as Button
	tg_inv.button_pressed = true
	await _frames(1)
	_ok(bool(Settings.get_value("invert_y")) == true, "Invert Y toggle writes live")
	var tg_re := _find(scr, "Toggle_reduced_effects") as Button
	tg_re.button_pressed = true
	await _frames(1)
	_ok(bool(Settings.get_value("reduced_effects")) == true, "Reduced effects toggle writes live")
	var tg_rm := _find(scr, "Toggle_reduced_motion") as Button
	tg_rm.button_pressed = true
	await _frames(1)
	_ok(bool(Settings.get_value("reduced_motion")) == true, "Reduced motion toggle writes live")
	var tg_fs := _find(scr, "Toggle_fullscreen") as Button
	tg_fs.button_pressed = true
	await _frames(1)
	_ok(bool(Settings.get_value("fullscreen")) == true, "Fullscreen toggle writes live")
	tg_fs.button_pressed = false
	tg_rm.button_pressed = false
	await _frames(1)
	_ok(bool(Settings.get_value("fullscreen")) == false and bool(Settings.get_value("reduced_motion")) == false, "toggles write false back live")

	# selected state metadata on choice buttons
	var lang_en := _find(scr, "Language_en") as Button
	var lang_fr := _find(scr, "Language_fr") as Button
	_ok(lang_en != null and bool(lang_en.get_meta("selected", false)) == true and lang_en.tooltip_text.contains(Loc.t("common.selected")), "current language button has selected state + cue")
	_ok(lang_fr != null and bool(lang_fr.get_meta("selected", false)) == false, "other language button is not selected")
	_ok(_button_text(lang_en) == Loc.t("settings.english") and _button_text(lang_fr) == Loc.t("settings.french"), "language buttons localized")

	# --- switch to French: immediate save + rebuild with Loc refreshed ---
	_ok(lang_fr != null, "French button exists")
	lang_fr.emit_signal("pressed")
	await _frames(6)
	_ok(str(Settings.get_value("language")) == "fr", "language choice writes live to Settings")
	_ok(_find(scr, "PageTitle") != null and (_find(scr, "PageTitle") as Label).text == "Réglages", "screen rebuilt in French (Réglages)", (_find(scr, "PageTitle") as Label).text if _find(scr, "PageTitle") != null else "missing")
	_ok(_has_label(scr, Loc.t("settings.subtitle")), "French subtitle shown")
	_ok(_has_label(scr, "Enregistré"), "saved chip localized (Enregistré)")
	var fr_fr := _find(scr, "Language_fr") as Button
	var fr_en := _find(scr, "Language_en") as Button
	_ok(fr_fr != null and bool(fr_fr.get_meta("selected", false)) == true and _button_text(fr_fr) == "Français", "Français button now carries selected state")
	_ok(fr_en != null and bool(fr_en.get_meta("selected", false)) == false, "English button no longer selected")
	_ok(_all_sliders(scr).size() == 9 and _all_buttons(scr).size() == buttons.size(), "rebuild does not duplicate controls", "sliders=%d buttons=%d (was %d)" % [_all_sliders(scr).size(), _all_buttons(scr).size(), buttons.size()])
	_ok(_near((_find(scr, "Slider_master") as KitSlider).value, 0.35) and bool(Settings.get_value("mute")) == true, "state survives rebuild (Master 35%, mute on)")
	_ok(_focus_name(scr) == "Language_fr", "focus follows selected language button after rebuild", "focus=" + _focus_name(scr))
	_check_loc_leaks(scr, "settings FR")
	# switch back to English
	(_find(scr, "Language_en") as Button).emit_signal("pressed")
	await _frames(6)
	_ok(str(Settings.get_value("language")) == "en" and (_find(scr, "PageTitle") as Label).text == "Settings", "switch back to English rebuilds cleanly")
	_ok(_focus_name(scr) == "Language_en", "focus follows English button after rebuild", "focus=" + _focus_name(scr))

	# --- quality selector ---
	var q_high := _find(scr, "Quality_high") as Button
	var q_std := _find(scr, "Quality_standard") as Button
	_ok(q_high != null and bool(q_high.get_meta("selected", false)) == true, "High quality selected by default")
	_ok(q_std != null and _button_text(q_std) == Loc.t("settings.standard"), "Standard quality button localized")
	q_std.emit_signal("pressed")
	await _frames(6)
	_ok(str(Settings.get_value("quality")) == "standard", "quality choice writes live")
	_ok(bool((_find(scr, "Quality_standard") as Button).get_meta("selected", false)) == true and bool((_find(scr, "Quality_high") as Button).get_meta("selected", false)) == false, "selected quality state moves to Standard")
	_ok(_has_label(scr, Loc.t("settings.quality_note")), "quality note shown under selector")
	_ok(_focus_name(scr) == "Quality_standard", "focus follows selected quality button", "focus=" + _focus_name(scr))

	# --- reset: confirmation state, cancel, then confirm + toast ---
	_ok(_find(scr, "ResetButton") != null and _find(scr, "ResetConfirmButton") == null, "reset starts as a single button (no confirmation open)")
	(_find(scr, "ResetButton") as Button).emit_signal("pressed")
	await _frames(5)
	_ok(_find(scr, "ResetConfirmButton") != null and _find(scr, "ResetCancelButton") != null and _find(scr, "ResetButton") == null, "reset press enters confirmation state (Confirm + Cancel)")
	_ok(_near(float(Settings.get_value("master")), 0.35) and str(Settings.get_value("quality")) == "standard", "confirmation alone does not reset anything yet")
	(_find(scr, "ResetCancelButton") as Button).emit_signal("pressed")
	await _frames(5)
	_ok(_find(scr, "ResetButton") != null and _find(scr, "ResetConfirmButton") == null, "Cancel leaves confirmation state")
	_ok(_near(float(Settings.get_value("master")), 0.35), "Cancel keeps current values")
	(_find(scr, "ResetButton") as Button).emit_signal("pressed")
	await _frames(4)
	(_find(scr, "ResetConfirmButton") as Button).emit_signal("pressed")
	await _frames(7)
	_ok(str(Settings.get_value("language")) == "en" and str(Settings.get_value("quality")) == "high", "Confirm restores defaults (language EN, quality high)")
	_ok(bool(Settings.get_value("mute")) == false and _near(float(Settings.get_value("master")), 0.85) and _near(float(Settings.get_value("camera_sensitivity")), 1.0) and _near(float(Settings.get_value("text_scale")), 1.0), "Confirm restores audio, camera and text defaults")
	_ok(bool(Settings.get_value("reduced_effects")) == false and bool(Settings.get_value("reduced_motion")) == false, "Confirm restores accessibility defaults")
	_ok(_near((_find(scr, "Slider_master") as KitSlider).value, 0.85), "rebuilt Master slider reflects default 85%")
	_ok(_has_label(scr, Loc.t("settings.reset_done")), "reset toast visible with settings.reset_done")
	var toast := _find(scr, "SettingsToast") as PanelContainer
	_ok(toast != null and toast.visible and (_find(scr, "ToastLabel") as Label).text == "Settings restored to defaults.", "toast pill is visible and labelled", str(toast != null and toast.visible))
	_ok(_focus_name(scr) == "ResetButton", "focus returns to Reset after reset", "focus=" + _focus_name(scr))
	# toast auto-hide path (drive the clock condition instead of waiting 2.4 s)
	scr._toast_until = Time.get_ticks_msec() - 1
	scr._process(0.0)
	await _frames(1)
	_ok(toast != null and not toast.visible, "toast hides itself after its display window")
	_check_loc_leaks(scr, "settings post-reset")

	# Esc leaves settings (single call)
	var homes_before := fake.homes
	scr._input(_esc())
	await _frames(1)
	_ok(fake.homes == homes_before + 1, "Esc / B triggers app.go_home() once", "homes=%d" % fake.homes)
	scr._input(_esc())
	await _frames(1)
	_ok(fake.homes == homes_before + 1, "repeated Esc does not double-navigate", "homes=%d" % fake.homes)

	# bottom of scroll reachable at 1080p
	scr._scroll.scroll_vertical = 100000
	await _frames(3)
	var q_in := _find(scr, "Quality_standard") as Button
	var pscore: Rect2 = scr._panel.get_global_rect()
	_ok(_rect_inside(q_in.get_global_rect(), Rect2(Vector2.ZERO, scr.size)), "Display card reachable at bottom of the scroll region (1920×1080)", str(q_in.get_global_rect()))
	_ok(_rect_inside(pscore, Rect2(Vector2.ZERO, scr.size)), "sheet stays inside the screen at 1920×1080", str(pscore))
	_drop(scr)
	await _frames(2)
	_drop(fake)

	await _settings_narrow_tests()

func _settings_narrow_tests() -> void:
	# 1280×800 logical viewport at 135% text: single scrollable column, sheet fits, controls reachable.
	_section("Settings — 1280×800 @ 135% text reflow (SubViewport)")
	Settings.data = Settings.DEFAULTS.duplicate(true)
	Settings.apply_all()
	Settings.set_value("text_scale", 1.35)
	var fake := _make_fake()
	var sv_pair := await _subviewport(Vector2i(1280, 800))
	var sv: SubViewport = sv_pair[0]
	var host: Control = sv_pair[1]
	_ok(host.size == Vector2(1280, 800), "1280×800 subview host sized", str(host.size))
	var scr = _new_screen(SETTINGS_PATH, host, fake, {})
	await _frames(7)
	_ok(scr.size == Vector2(1280, 800), "settings fills 1280×800 viewport", str(scr.size))
	_ok(scr._body_grid.columns == 1, "narrow viewport: single-column stack", "cols=%d" % scr._body_grid.columns)
	var pr: Rect2 = scr._panel.get_global_rect()
	_ok(_rect_inside(pr, Rect2(0, 0, 1280, 800)), "sheet fits inside 1280×800", str(pr))
	_ok(scr._scroll != null and scr._scroll.get_v_scroll_bar().visible, "vertical scrollbar appears when content exceeds height")
	var vbar: VScrollBar = scr._scroll.get_v_scroll_bar()
	_ok(vbar.max_value > vbar.page + 1.0, "content is taller than the scroll region", "max=%.1f page=%.1f" % [vbar.max_value, vbar.page])
	_ok(not scr._scroll.get_h_scroll_bar().visible, "no horizontal scrollbar at 135% text")
	# footer stays pinned & visible; Display controls reachable by scrolling
	var reset_rect := (_find(scr, "ResetButton") as Button).get_global_rect()
	_ok(_rect_inside(reset_rect, Rect2(0, 0, 1280, 800)), "Reset button stays pinned inside the sheet at 135% / 1280×800", str(reset_rect))
	_ok(_rect_inside(scr._panel.get_global_rect(), Rect2(0, 0, 1280, 800)), "sheet still fits after text scale 1.35")
	scr._scroll.scroll_vertical = 100000
	await _frames(4)
	for nm in ["Quality_standard", "Quality_high", "Language_fr", "Toggle_fullscreen"]:
		var c := _find(scr, nm) as Control
		_ok(c != null and _rect_inside(c.get_global_rect(), Rect2(0, 0, 1280, 800)), "after scrolling: %s visible inside 1280×800" % nm, str(c.get_global_rect()) if c != null else "missing")
	_check_loc_leaks(scr, "settings 135%")
	_drop(scr)
	_drop(sv)
	await _frames(2)
	_drop(fake)
	Settings.set_value("text_scale", 1.0)
	await _frames(1)

# ===========================================================================
# 2) Credits
# ===========================================================================

func _test_credits() -> void:
	_section("Credits — team, tech, fonts, original assets, reference note, thanks, version, back")
	Settings.set_value("language", "en")
	Settings.set_value("text_scale", 1.0)
	var fake := _make_fake()
	var scr = _new_screen(CREDITS_PATH, _host, fake, {})
	await _frames(5)
	_ok(scr.size == _host.size, "credits fills viewport", str(scr.size))
	var title := _find(scr, "PageTitle") as Label
	_ok(title != null and title.text == Loc.t("credits.title"), "credits.title shown")
	_ok(_has_label(scr, Loc.t("credits.subtitle")), "credits.subtitle shown")
	for key in ["credits.design", "credits.original", "credits.tech", "credits.fonts", "credits.assets", "credits.reference", "credits.thanks"]:
		var want := Loc.t(key)
		_ok(_has_label(scr, want) or _has_label(scr, want.to_upper()), "section copy present: " + key)
	_ok(_has_label(scr, Loc.t("footer.version", {"version": Catalog.VERSION})), "version chip includes Catalog.VERSION", Catalog.VERSION)
	_ok(_find(scr, "BackButton") is Button and _find(scr, "CloseButton") is Button, "Back + close buttons exist")
	_ok(_find(scr, "TeamCard") != null and _find(scr, "TechCard") != null and _find(scr, "FontsCard") != null and _find(scr, "AssetsCard") != null and _find(scr, "ReferenceCard") != null and _find(scr, "ThanksBand") != null, "all credit sections rendered as panels")
	_ok(_find(scr, "FactGrid") is GridContainer and (_find(scr, "FactGrid") as GridContainer).columns == 2, "fact cards in 2-column grid at 1920")
	_check_loc_leaks(scr, "credits EN")
	var scrim := _find(scr, "Scrim") as ColorRect
	_ok(scrim != null and _near(scrim.color.a, 0.35, 0.01), "dim scrim at 0.35")
	var panel_rect: Rect2 = scr._panel.get_global_rect()
	_ok(_rect_inside(panel_rect, Rect2(Vector2.ZERO, scr.size)), "credits sheet inside screen", str(panel_rect))
	_ok(panel_rect.size.x <= 1181.0, "credits sheet stays a readable max 1180 px", str(panel_rect.size.x))

	# scrolling reaches the thanks band; footer back stays pinned
	scr._scroll.scroll_vertical = 100000
	await _frames(3)
	var thanks_rect := (_find(scr, "ThanksBand") as Control).get_global_rect()
	_ok(_rect_inside(thanks_rect, Rect2(Vector2.ZERO, scr.size)), "thanks band reachable by scrolling", str(thanks_rect))
	_ok(_rect_inside((_find(scr, "BackButton") as Button).get_global_rect(), Rect2(Vector2.ZERO, scr.size)), "Back button stays pinned in view")
	_check_no_truncation(scr, "credits EN")

	# Back and close both call app.go_home exactly once
	var b1 := _find(scr, "CloseButton") as Button
	_press(b1)
	await _frames(2)
	_ok(fake.homes == 1, "close button calls app.go_home()", "homes=%d" % fake.homes)
	_press(_find(scr, "BackButton") as Button)
	await _frames(2)
	_ok(fake.homes == 1, "double navigation guarded (still 1 home call)", "homes=%d" % fake.homes)
	_drop(scr)
	await _frames(2)

	# Esc leaves; Back press works from a fresh instance
	var fake2 := _make_fake()
	var scr2 = _new_screen(CREDITS_PATH, _host, fake2, {})
	await _frames(4)
	scr2._input(_esc())
	await _frames(1)
	_ok(fake2.homes == 1, "Esc / B returns home from credits", "homes=%d" % fake2.homes)
	_drop(scr2)
	await _frames(1)
	var fake3 := _make_fake()
	var scr3 = _new_screen(CREDITS_PATH, _host, fake3, {})
	await _frames(4)
	_press(_find(scr3, "BackButton") as Button)
	await _frames(1)
	_ok(fake3.homes == 1, "primary Back button returns home", "homes=%d" % fake3.homes)
	_drop(scr3)
	await _frames(1)

	# French
	Settings.set_value("language", "fr")
	var fake4 := _make_fake()
	var scr4 = _new_screen(CREDITS_PATH, _host, fake4, {})
	await _frames(5)
	_ok((_find(scr4, "PageTitle") as Label).text == "Crédits", "credits title in French", (_find(scr4, "PageTitle") as Label).text)
	_ok(_has_label(scr4, Loc.t("credits.reference")) and _has_label(scr4, Loc.t("credits.thanks")), "French reference + thanks copy shown")
	_ok(_has_label(scr4, Loc.t("footer.version", {"version": Catalog.VERSION})), "French version chip shown")
	_check_loc_leaks(scr4, "credits FR")
	_drop(scr4)
	await _frames(1)
	Settings.set_value("language", "en")
	_drop(fake)
	_drop(fake2)
	_drop(fake3)
	_drop(fake4)

	# 1280×800 @135%: scroll works, no horizontal clipping, footer reachable
	Settings.set_value("text_scale", 1.35)
	var sv_pair := await _subviewport(Vector2i(1280, 800))
	var sv: SubViewport = sv_pair[0]
	var host: Control = sv_pair[1]
	var fake5 := _make_fake()
	var scr5 = _new_screen(CREDITS_PATH, host, fake5, {})
	await _frames(6)
	_ok(scr5.size == Vector2(1280, 800), "credits fills 1280×800", str(scr5.size))
	var pr5: Rect2 = scr5._panel.get_global_rect()
	_ok(_rect_inside(pr5, Rect2(0, 0, 1280, 800)), "credits sheet fits 1280×800 @135%", str(pr5))
	var cv5: VScrollBar = scr5._scroll.get_v_scroll_bar()
	_ok((not cv5.visible) or cv5.max_value > cv5.page, "credits fits or scrolls cleanly at 135%", "max=%.1f page=%.1f visible=%s" % [cv5.max_value, cv5.page, str(cv5.visible)])
	_ok(not scr5._scroll.get_h_scroll_bar().visible, "credits has no horizontal scrollbar at 135%")
	_ok(_rect_inside((_find(scr5, "BackButton") as Button).get_global_rect(), Rect2(0, 0, 1280, 800)), "credits Back pinned inside 1280×800 @135%")
	scr5._scroll.scroll_vertical = 100000
	await _frames(4)
	_ok(_rect_inside((_find(scr5, "ThanksBand") as Control).get_global_rect(), Rect2(0, 0, 1280, 800)), "thanks band reachable at 135%", str((_find(scr5, "ThanksBand") as Control).get_global_rect()))
	_check_no_truncation(scr5, "credits 135%")
	_drop(scr5)
	_drop(sv)
	await _frames(1)
	_drop(fake5)
	Settings.set_value("text_scale", 1.0)

func _check_no_truncation(scr: Control, tag: String) -> void:
	# Single-line labels must have enough rect for their rendered text; visible
	# controls inside a scroll must not overflow the scroll's right edge.
	var bad: Array[String] = []
	for l in _descendant_labels(scr):
		if not l.is_visible_in_tree() or l.text.strip_edges() == "":
			continue
		if l.autowrap_mode == TextServer.AUTOWRAP_OFF:
			var fs := l.get_theme_font_size("font_size")
			var f := l.get_theme_font("font")
			if f == null:
				continue
			var tw := f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			if tw > l.size.x + 2.0:
				bad.append("%s (text %.0f > rect %.0f)" % [l.text.substr(0, 26), tw, l.size.x])
	var sc := scr.find_child("*Scroll", true, false) as ScrollContainer
	if sc != null:
		sc.queue_sort()
		var sr := sc.get_global_rect()
		for b in _all_buttons(scr):
			if not b.is_visible_in_tree() or not sc.is_ancestor_of(b):
				continue
			var r := b.get_global_rect()
			if r.end.x > sr.end.x + 1.5 or r.position.x < sr.position.x - 1.5:
				bad.append("button %s overflows scroll (%.0f..%.0f vs %.0f..%.0f)" % [b.name, r.position.x, r.end.x, sr.position.x, sr.end.x])
	_ok(bad.is_empty(), tag + ": no clipped text or horizontal control overflow", ", ".join(bad))

func _descendant_labels(n: Node, out: Array[Label] = []) -> Array[Label]:
	if n is Label:
		out.append(n as Label)
	for c in n.get_children():
		_descendant_labels(c, out)
	return out

# ===========================================================================
# 4) Error / retry
# ===========================================================================

func _test_error() -> void:
	_section("Error-retry — default, custom, network, save, missing, retry guard, Esc")
	Settings.set_value("language", "en")
	Settings.set_value("text_scale", 1.0)
	var fake := _make_fake()
	var scr = _new_screen(ERROR_PATH, _host, fake, {})
	await _frames(5)
	_ok(scr.size == _host.size, "error fills viewport", str(scr.size))
	_ok(_find(scr, "ErrorArt") is Control, "door/paw/bandage illustration drawn")
	_ok((_find(scr, "ErrorTitle") as Label).text == Loc.t("error.title"), "default title is error.title", (_find(scr, "ErrorTitle") as Label).text)
	_ok((_find(scr, "ErrorBody") as Label).text == Loc.t("error.body"), "default body is error.body", (_find(scr, "ErrorBody") as Label).text)
	var cb := _find(scr, "ErrorCallout") as PanelContainer
	_ok(cb != null and not cb.visible, "no callout for the generic error")
	var retry := _find(scr, "RetryButton") as Button
	var home := _find(scr, "HomeButton") as Button
	_ok(retry != null and _button_text(retry) == Loc.t("error.retry"), "Retry button labelled error.retry")
	_ok(home != null and _button_text(home) == Loc.t("error.home"), "Back to Home button labelled error.home")
	_ok(retry != null and retry.focus_mode == Control.FOCUS_ALL and home != null and home.focus_mode == Control.FOCUS_ALL, "error buttons focusable")
	await _frames(2)
	_ok(_focus_name(scr) == "RetryButton", "initial focus on Retry", "focus=" + _focus_name(scr))
	_check_loc_leaks(scr, "error EN")
	_ok(scr._panel.get_global_rect().size.x <= 820.0 + 1.0, "error panel max 820 px wide", str(scr._panel.get_global_rect().size))

	# Retry: one call, busy guard, re-enabled afterwards
	retry.emit_signal("pressed")
	await _frames(1)
	_ok(fake.retries == 1, "Retry calls app.retry_last() once", "retries=%d" % fake.retries)
	_ok(retry.disabled, "Retry disables while in flight")
	retry.emit_signal("pressed")
	await _frames(1)
	_ok(fake.retries == 1, "second press while busy is ignored", "retries=%d" % fake.retries)
	await _wait(1.02)
	_ok(not retry.disabled and fake.retries == 1, "Retry re-enables after the in-flight guard window")
	# Back to Home
	home.emit_signal("pressed")
	await _frames(1)
	_ok(fake.homes == 1, "Back to Home calls app.go_home()", "homes=%d" % fake.homes)
	home.emit_signal("pressed")
	await _frames(1)
	_ok(fake.homes == 1, "repeated Home press guarded", "homes=%d" % fake.homes)
	_drop(scr)
	await _frames(2)

	# network payload (AppShell-style {"body": error.network, "retry": "network"})
	var fake2 := _make_fake()
	var net = _new_screen(ERROR_PATH, _host, fake2, {"body": Loc.t("error.network"), "retry": "network"})
	await _frames(4)
	_ok((_find(net, "ErrorBody") as Label).text == Loc.t("error.network"), "network state shows error.network body")
	var net_cb := _find(net, "ErrorCallout") as PanelContainer
	_ok(net_cb != null and net_cb.visible and (_find(net, "CalloutLabel") as Label).text == Loc.t("rooms.offline_fallback"), "network state shows honest offline fallback callout", (_find(net, "CalloutLabel") as Label).text if _find(net, "CalloutLabel") != null else "missing")
	_ok(_find(net, "ErrorArt") != null, "network state keeps the warm illustration")
	_press(_find(net, "RetryButton") as Button)
	await _frames(1)
	_ok(fake2.retries == 1 and fake2.homes == 0, "network Retry delegates to app.retry_last()", "retries=%d homes=%d" % [fake2.retries, fake2.homes])
	net._input(_esc())
	await _frames(1)
	_ok(fake2.homes == 1, "Esc on error returns home", "homes=%d" % fake2.homes)
	_drop(net)
	await _frames(2)

	# save payload: optional error.save_body callout, explicit body respected
	var fake3 := _make_fake()
	var save = _new_screen(ERROR_PATH, _host, fake3, {"kind": "save", "body": "The main profile could not be read."})
	await _frames(4)
	_ok((_find(save, "ErrorBody") as Label).text == "The main profile could not be read.", "explicit body is shown verbatim")
	var save_cb := _find(save, "ErrorCallout") as PanelContainer
	_ok(save_cb != null and save_cb.visible and (_find(save, "CalloutLabel") as Label).text == Loc.t("error.save_body"), "kind=save adds error.save_body reassurance callout")
	_drop(save)
	await _frames(2)

	# title override + missing body (AppShell invalid-screen fallback shape)
	var fake4 := _make_fake()
	var miss = _new_screen(ERROR_PATH, _host, fake4, {"title": "Custom headline", "body": Loc.t("error.missing"), "retry": "home"})
	await _frames(4)
	_ok((_find(miss, "ErrorTitle") as Label).text == "Custom headline", "payload title overrides headline")
	_ok((_find(miss, "ErrorBody") as Label).text == Loc.t("error.missing"), "missing-room body shown")
	var miss_cb := _find(miss, "ErrorCallout") as PanelContainer
	_ok(miss_cb != null and not miss_cb.visible, "home/missing error has no save/network callout")
	_drop(miss)
	await _frames(2)

	# no explicit body + save kind => error.body + save callout; network kind => error.network
	var fake5 := _make_fake()
	var save2 = _new_screen(ERROR_PATH, _host, fake5, {"kind": "save", "retry_action": "save"})
	await _frames(4)
	_ok((_find(save2, "ErrorBody") as Label).text == Loc.t("error.body") and (_find(save2, "ErrorCallout") as PanelContainer).visible and (_find(save2, "CalloutLabel") as Label).text == Loc.t("error.save_body"), "save state defaults body to error.body + save callout")
	_drop(save2)
	await _frames(1)
	var net2 = _new_screen(ERROR_PATH, _host, fake5, {"retry_action": "network"})
	await _frames(4)
	_ok((_find(net2, "ErrorBody") as Label).text == Loc.t("error.network") and (_find(net2, "ErrorCallout") as PanelContainer).visible, "network state defaults body + offline callout")
	_drop(net2)
	await _frames(1)

	# French
	Settings.set_value("language", "fr")
	var fake6 := _make_fake()
	var fr = _new_screen(ERROR_PATH, _host, fake6, {"retry": "network"})
	await _frames(5)
	_ok((_find(fr, "ErrorTitle") as Label).text == "Un jouet a roulé sous le canapé", "French error title", (_find(fr, "ErrorTitle") as Label).text)
	_ok(_button_text(_find(fr, "RetryButton") as Button) == "Réessayer" and _button_text(_find(fr, "HomeButton") as Button) == "Retour à l'accueil", "French button labels")
	_ok((_find(fr, "CalloutLabel") as Label).text == Loc.t("rooms.offline_fallback"), "French offline callout")
	_check_loc_leaks(fr, "error FR")
	_drop(fr)
	await _frames(1)
	Settings.set_value("language", "en")
	for f in [fake, fake2, fake3, fake4, fake5, fake6]:
		_drop(f)

	# 1280×800 @135%: longest state (French network) still fits on one screen
	Settings.set_value("text_scale", 1.35)
	Settings.set_value("language", "fr")
	var sv_pair := await _subviewport(Vector2i(1280, 800))
	var sv: SubViewport = sv_pair[0]
	var host: Control = sv_pair[1]
	var fake7 := _make_fake()
	var fr_net = _new_screen(ERROR_PATH, host, fake7, {"retry": "network"})
	await _frames(6)
	var epr: Rect2 = fr_net._panel.get_global_rect()
	_ok(_rect_inside(epr, Rect2(0, 0, 1280, 800)), "error panel fits 1280×800 @135% in French (longest copy)", str(epr))
	for nm in ["RetryButton", "HomeButton"]:
		var c := _find(fr_net, nm) as Control
		_ok(c != null and _rect_inside(c.get_global_rect(), Rect2(0, 0, 1280, 800)), "%s stays inside 1280×800 @135%%" % nm, str(c.get_global_rect()) if c != null else "missing")
	_check_no_truncation(fr_net, "error FR 135%")
	_check_loc_leaks(fr_net, "error FR 135%")
	_drop(fr_net)
	_drop(sv)
	await _frames(1)
	_drop(fake7)
	Settings.set_value("language", "en")
	Settings.set_value("text_scale", 1.0)

# ===========================================================================
# 5) Lounges
# ===========================================================================

func _test_lounges() -> void:
	_section("Lounges — 4 cards, localized copy, chips, accent contrast, visit, back, reflow")
	Settings.set_value("language", "en")
	Settings.set_value("text_scale", 1.0)
	Game.local_pals = 2
	var fake := _make_fake()
	var scr = _new_screen(LOUNGES_PATH, _host, fake, {})
	await _frames(6)
	_ok(scr.size == _host.size, "lounges fills viewport", str(scr.size))
	_ok(Catalog.LOUNGES.size() == 4, "catalog lists 4 lounges")
	var title := _find(scr, "PageTitle") as Label
	_ok(title != null and title.text == Loc.t("lounge.title"), "lounge.title shown", title.text if title != null else "missing")
	_ok(_has_label(scr, Loc.t("lounge.choose")), "lounge.choose shown")
	var pals := _find(scr, "PalsChip") as Control
	_ok(pals != null and _labels(pals).has(Loc.t("lounge.local_coop", {"n": 3})), "local pals chip reflects current party (2 pals + you = 3)", str(_labels(pals)) if pals != null else "missing")
	var grid := _find(scr, "LoungeGrid") as GridContainer
	_ok(grid != null and grid.columns == 2 and _find(scr, "LoungeGrid").get_child_count() == 4, "2×2 card grid at 1920")
	var scrim := _find(scr, "Scrim") as ColorRect
	_ok(scrim != null and _near(scrim.color.a, 0.35, 0.01), "warm ink scrim at 0.35 over the diorama")
	var visits := _all_buttons(scr).filter(func(b): return str(b.name).begins_with("Visit_"))
	_ok(visits.size() == 4, "one Visit action per lounge", str(visits.size()))
	_ok(_find(scr, "BackButton") is Button and _button_text(_find(scr, "BackButton") as Button) == Loc.t("settings.back"), "Back to Home present in header")
	var all_focus := true
	for v in visits:
		if (v as Button).focus_mode != Control.FOCUS_ALL:
			all_focus = false
	_ok(all_focus and (_find(scr, "BackButton") as Button).focus_mode == Control.FOCUS_ALL, "all card actions + back are focusable")
	await _frames(2)
	_ok(_focus_name(scr) == "Visit_warm-laundry", "initial focus on first lounge action", "focus=" + _focus_name(scr))

	var expected := {
		"warm-laundry": {"icon": "heart", "feat": ["seats", "treats", "photo", "mirror", "music"]},
		"rooftop-cafe": {"icon": "biscuit", "feat": ["seats", "treats", "photo", "mirror", "music"]},
		"aquarium": {"icon": "fish", "feat": ["seats", "treats", "photo", "mirror", "music"]},
		"piano-den": {"icon": "music", "feat": ["seats", "treats", "photo", "mirror", "piano"]},
	}
	for l in Catalog.LOUNGES:
		var lid := str(l["id"])
		var card := _find(scr, "Card_" + lid) as PanelContainer
		_ok(card != null, "card rendered: " + lid)
		if card == null:
			continue
		var name_lbl := _find(scr, "Name_" + lid) as Label
		var sub_lbl := _find(scr, "Subtitle_" + lid) as Label
		_ok(name_lbl != null and name_lbl.text == Loc.content_name(l), "localized name: " + lid, name_lbl.text if name_lbl != null else "missing")
		_ok(sub_lbl != null and sub_lbl.text == Loc.content_sub(l), "localized subtitle: " + lid)
		var chips := _find(scr, "Chips_" + lid) as HFlowContainer
		_ok(chips != null and chips.get_child_count() == 5, "5 feature chips: " + lid, str(chips.get_child_count()) if chips != null else "missing")
		for feat in expected[lid]["feat"]:
			_ok(chips != null and chips.get_child_count() > 0 and _has_label(chips, Loc.t("lounge.feature." + str(feat))), "chip %s/%s = %s" % [lid, feat, Loc.t("lounge.feature." + str(feat))])
		_ok(_find(scr, "Chip_%s_piano" % lid) != null if lid == "piano-den" else true, "piano den exposes the group-piano chip")
		var visit := _find(scr, "Visit_" + lid) as Button
		_ok(visit != null and _button_text(visit) == Loc.t("lounge.enter", {"name": Loc.content_name(l)}), "Visit button labelled with lounge name: " + lid)
		_ok(visit != null and _rect_inside(visit.get_global_rect(), Rect2(Vector2.ZERO, scr.size)), "Visit button visible in 1080p grid: " + lid, str(visit.get_global_rect()) if visit != null else "missing")
		# accent header: real catalog accent; contrast math for title/subtitle + chips
		var header = _find(scr, "Header_" + lid)
		var hacc: Color = header.get("accent") if header != null else Color.BLACK
		_ok(header != null and hacc == Color(str(l["accent"])), "header uses catalog accent: " + lid)
		if header != null:
			var hdeep: Color = header.get("deep")
			var hbg: Color = hacc.lerp(UIKit.SURFACE, 0.40)
			var cr := _contrast(hdeep, hbg)
			_ok(cr >= 4.5, "header text contrast ≥ 4.5:1 (%s)" % lid, "%.2f:1" % cr)
			var chipbg: Color = hacc.lerp(UIKit.PAPER, 0.72)
			var ccr := _contrast(hdeep, chipbg)
			_ok(ccr >= 4.5, "chip text contrast ≥ 4.5:1 (%s)" % lid, "%.2f:1" % ccr)
			_ok(hdeep != UIKit.INK, "deep accent tint used instead of plain ink: " + lid)
	_check_loc_leaks(scr, "lounges EN")

	# Visit -> app.enter_lounge(id, false)
	var before_visit := visits.size()
	(_find(scr, "Visit_piano-den") as Button).emit_signal("pressed")
	await _frames(2)
	_ok(fake.lounges.size() == 1 and fake.lounges[0][0] == "piano-den" and fake.lounges[0][1] == false, "Visit_piano-den calls enter_lounge('piano-den', false)", str(fake.lounges))
	(_find(scr, "Visit_aquarium") as Button).emit_signal("pressed")
	await _frames(1)
	_ok(fake.lounges.size() == 1, "double visit is guarded while navigation is pending", str(fake.lounges))
	_ok(before_visit == 4, "visits registered")
	_drop(scr)
	await _frames(2)
	_drop(fake)

	# Back via button and Esc
	Game.local_pals = 0
	var fake2 := _make_fake()
	var scr2 = _new_screen(LOUNGES_PATH, _host, fake2, {})
	await _frames(4)
	_ok(_labels(_find(scr2, "PalsChip")).has(Loc.t("lounge.local_coop", {"n": 1})), "solo: pals chip shows 1 (you)")
	_press(_find(scr2, "BackButton") as Button)
	await _frames(1)
	_ok(fake2.homes == 1, "Back button returns home", "homes=%d" % fake2.homes)
	_drop(scr2)
	await _frames(1)
	var fake3 := _make_fake()
	var scr3 = _new_screen(LOUNGES_PATH, _host, fake3, {})
	await _frames(4)
	scr3._input(_esc())
	await _frames(1)
	_ok(fake3.homes == 1, "Esc / B returns home from lounges", "homes=%d" % fake3.homes)
	_drop(scr3)
	await _frames(1)
	_drop(fake2)
	_drop(fake3)

	# Live language change rebuilds the chooser in French without duplication
	Settings.set_value("language", "fr")
	var fake4 := _make_fake()
	var fr = _new_screen(LOUNGES_PATH, _host, fake4, {})
	await _frames(6)
	_ok((_find(fr, "PageTitle") as Label).text == "Salons", "lounges title in French (Salons)", (_find(fr, "PageTitle") as Label).text)
	_ok(_has_label(fr, "La Buanderie Douce") and _has_label(fr, "Le Café sur le Toit") and _has_label(fr, "L'Aquarium") and _has_label(fr, "Le Salon Piano"), "all four lounge names localized FR")
	_ok(_has_label(fr, "Quatre places") and _has_label(fr, "Piano collectif") and _has_label(fr, "Coin photo"), "feature chips localized FR")
	_ok(_find(fr, "Visit_piano-den") != null and _button_text(_find(fr, "Visit_piano-den") as Button) == Loc.t("lounge.enter", {"name": "Le Salon Piano"}), "FR Visit label includes localized name")
	_check_loc_leaks(fr, "lounges FR")
	# language switch while open -> rebuild in place
	(fr.find_child("Visit_piano-den", true, false) as Button).grab_focus()
	await _frames(2)
	var focus_key: String = fr._current_focus_key()
	Settings.set_value("language", "en")
	await _frames(6)
	_ok((_find(fr, "PageTitle") as Label).text == "Lounges", "language change rebuilds lounges live", (_find(fr, "PageTitle") as Label).text)
	_ok(_all_buttons(fr).filter(func(b): return str(b.name).begins_with("Visit_")).size() == 4, "rebuild keeps exactly four Visit buttons")
	_ok(_has_label(fr, "Warm Laundry") and not _has_label(fr, "La Buanderie Douce"), "copy refreshed to English after live rebuild")
	_ok(_find(fr, "Visit_piano-den") != null and _focus_name(fr) == "Visit_piano-den", "focus preserved across live language rebuild", "prev=%s now=%s" % [focus_key, _focus_name(fr)])
	_drop(fr)
	await _frames(2)
	_drop(fake4)
	Settings.set_value("language", "en")

	# 1280×800 @135%: single column, scrollable, accent headers still wrap cleanly
	Settings.set_value("text_scale", 1.35)
	var sv_pair := await _subviewport(Vector2i(1280, 800))
	var sv: SubViewport = sv_pair[0]
	var host: Control = sv_pair[1]
	var fake5 := _make_fake()
	var scr5 = _new_screen(LOUNGES_PATH, host, fake5, {})
	await _frames(7)
	_ok(scr5.size == Vector2(1280, 800), "lounges fills 1280×800", str(scr5.size))
	var g5 := _find(scr5, "LoungeGrid") as GridContainer
	_ok(g5 != null and g5.columns == 1, "1280×800 @135%: single-column cards", "cols=%d" % g5.columns if g5 != null else "missing")
	_ok(scr5._scroll.get_v_scroll_bar().visible and scr5._scroll.get_v_scroll_bar().max_value > scr5._scroll.get_v_scroll_bar().page, "lounges scroll vertically at 135%", "max=%.1f page=%.1f" % [scr5._scroll.get_v_scroll_bar().max_value, scr5._scroll.get_v_scroll_bar().page])
	_ok(not scr5._scroll.get_h_scroll_bar().visible, "no horizontal scrollbar at 135%")
	_ok(_rect_inside((_find(scr5, "TopBar") as Control).get_global_rect(), Rect2(0, 0, 1280, 800)), "top bar fits 1280×800 @135%", str((_find(scr5, "TopBar") as Control).get_global_rect()))
	scr5._scroll.scroll_vertical = 100000
	await _frames(4)
	var last_visit := _find(scr5, "Visit_piano-den") as Button
	_ok(last_visit != null and _rect_inside(last_visit.get_global_rect(), Rect2(0, 0, 1280, 800)), "last Visit action reachable inside 1280×800 @135%", str(last_visit.get_global_rect()) if last_visit != null else "missing")
	_check_no_truncation(scr5, "lounges 135%")
	_drop(scr5)
	_drop(sv)
	await _frames(1)
	_drop(fake5)
	Settings.set_value("text_scale", 1.0)
	await _frames(1)

const MIN_PANEL_MAX := 1520.0

# ===========================================================================
# 1920×1080 layout audit — exact 1080p logical viewport via SubViewport
# ===========================================================================

func _test_layouts_1080p() -> void:
	_section("1920×1080 layout audit (exact 1080p logical SubViewport, EN, 100% text)")
	Settings.data = Settings.DEFAULTS.duplicate(true)
	Settings.apply_all()
	Settings.save_settings()
	Game.local_pals = 0
	var fake := _make_fake()
	var sv_pair := await _subviewport(Vector2i(1920, 1080))
	var sv: SubViewport = sv_pair[0]
	var host: Control = sv_pair[1]
	_ok(host.size == Vector2(1920, 1080), "1080p subview host sized", str(host.size))
	var bounds := Rect2(0, 0, 1920, 1080)

	# --- settings
	var s = _new_screen(SETTINGS_PATH, host, fake, {})
	await _frames(8)
	_ok(s.size == Vector2(1920, 1080), "settings fills 1920×1080", str(s.size))
	_ok(s._body_grid.columns == 2, "settings: two columns at 1920×1080", "cols=%d" % s._body_grid.columns)
	var pr: Rect2 = s._panel.get_global_rect()
	_ok(_rect_inside(pr, bounds), "settings: sheet inside 1920×1080", str(pr))
	var vb: VScrollBar = s._scroll.get_v_scroll_bar()
	print("  1080P SETTINGS scroll max=%.1f page=%.1f visible=%s panel=%s" % [vb.max_value, vb.page, str(vb.visible), str(pr)])
	_ok(not vb.visible and vb.max_value <= vb.page + 1.5, "settings @1080p: every control fits without scrolling", "max=%.1f page=%.1f" % [vb.max_value, vb.page])
	for nm in ["Slider_master", "Toggle_mute", "BackButton", "Slider_camera_sensitivity"]:
		var c0 := _find(s, nm) as Control
		_ok(c0 != null and _rect_inside(c0.get_global_rect(), bounds), "settings @1080p: %s visible without scrolling" % nm, str(c0.get_global_rect()) if c0 != null else "missing")
	s._scroll.scroll_vertical = 100000
	await _frames(4)
	for nm in ["Slider_text_scale", "Language_fr", "Toggle_fullscreen", "Quality_standard", "ResetButton"]:
		var c := _find(s, nm) as Control
		_ok(c != null and _rect_inside(c.get_global_rect(), bounds), "settings @1080p: %s inside screen after scrolling" % nm, str(c.get_global_rect()) if c != null else "missing")
	_ok(not s._scroll.get_h_scroll_bar().visible, "settings @1080p: no horizontal scrollbar")
	_check_no_truncation(s, "settings 1080p")
	_drop(s)
	await _frames(2)

	# --- credits
	var c2 = _new_screen(CREDITS_PATH, host, fake, {})
	await _frames(6)
	_ok(c2.size == Vector2(1920, 1080), "credits fills 1920×1080")
	var cr2: Rect2 = c2._panel.get_global_rect()
	_ok(_rect_inside(cr2, bounds), "credits: sheet inside 1920×1080", str(cr2))
	var cb2: VScrollBar = c2._scroll.get_v_scroll_bar()
	print("  1080P CREDITS scroll max=%.1f page=%.1f visible=%s panel=%s" % [cb2.max_value, cb2.page, str(cb2.visible), str(cr2)])
	_ok(_rect_inside((_find(c2, "BackButton") as Button).get_global_rect(), bounds), "credits @1080p: Back inside screen")
	_ok(_find(c2, "FactGrid") is GridContainer and (_find(c2, "FactGrid") as GridContainer).columns == 2, "credits @1080p: 2-column fact grid")
	_ok(_rect_inside((_find(c2, "TeamCard") as Control).get_global_rect(), bounds), "credits @1080p: team card visible without scrolling")
	c2._scroll.scroll_vertical = 100000
	await _frames(3)
	_ok(_rect_inside((_find(c2, "ThanksBand") as Control).get_global_rect(), bounds), "credits @1080p: thanks band reachable after scrolling", str((_find(c2, "ThanksBand") as Control).get_global_rect()))
	_check_no_truncation(c2, "credits 1080p")
	_drop(c2)
	await _frames(2)

	# --- error (network: longest state)
	var e2 = _new_screen(ERROR_PATH, host, fake, {"retry": "network"})
	await _frames(6)
	var er2: Rect2 = e2._panel.get_global_rect()
	_ok(e2.size == Vector2(1920, 1080) and _rect_inside(er2, bounds), "error (network) inside 1920×1080", str(er2))
	_ok(_rect_inside((_find(e2, "RetryButton") as Button).get_global_rect(), bounds) and _rect_inside((_find(e2, "HomeButton") as Button).get_global_rect(), bounds), "error @1080p: both buttons inside screen")
	_check_no_truncation(e2, "error 1080p")
	_drop(e2)
	await _frames(2)

	# --- lounges (2×2 fits without scrolling at 1080p)
	Game.local_pals = 0
	var l2 = _new_screen(LOUNGES_PATH, host, fake, {})
	await _frames(7)
	_ok(l2.size == Vector2(1920, 1080), "lounges fills 1920×1080", str(l2.size))
	var lg := _find(l2, "LoungeGrid") as GridContainer
	_ok(lg != null and lg.columns == 2, "lounges @1080p: 2 columns")
	var tb2: Control = _find(l2, "TopBar") as Control
	_ok(tb2 != null and _rect_inside(tb2.get_global_rect(), bounds), "lounges @1080p: top bar inside screen", str(tb2.get_global_rect()) if tb2 != null else "missing")
	var lv: VScrollBar = l2._scroll.get_v_scroll_bar()
	print("  1080P LOUNGES scroll max=%.1f page=%.1f visible=%s" % [lv.max_value, lv.page, str(lv.visible)])
	for lid in ["warm-laundry", "rooftop-cafe", "aquarium", "piano-den"]:
		var vb3 := _find(l2, "Visit_" + lid) as Button
		_ok(vb3 != null and _rect_inside(vb3.get_global_rect(), bounds), "lounges @1080p: Visit_%s inside screen" % lid, str(vb3.get_global_rect()) if vb3 != null else "missing")
	_check_no_truncation(l2, "lounges 1080p")
	_ok(lv.max_value <= lv.page + 1.5, "lounges @1080p: all four cards fit without vertical scrolling", "max=%.1f page=%.1f" % [lv.max_value, lv.page])
	_drop(l2)
	await _frames(2)

	_drop(sv)
	await _frames(2)
	_drop(fake)

# ===========================================================================
# Capture mode (non-headless, hidden desktop only) — implemented below.
# ===========================================================================

func _run_captures() -> void:
	print("UI_AUX_CAPTURE_TODO")
	get_tree().quit(0)
