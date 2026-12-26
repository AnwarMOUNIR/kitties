class_name KTHud
extends Control
## Minimal in-game HUD + modal overlays (pause, controls, emote wheel, loop celebration,
## photo mode, chase warning). Gameplay view stays clean: only tiny fading toasts,
## one contextual prompt, and a compact Chase warning pill appear during play.

signal resume_requested()
signal restart_requested()
signal exit_home_requested()
signal emote_selected(id: String)
signal loop_continue_requested()
signal loop_home_requested()
signal photo_capture_requested()
signal photo_exit_requested()

var toast_box: VBoxContainer
var prompt_pill: PanelContainer
var prompt_label: Label
var prompt_key: Label
var chase_pill: PanelContainer
var chase_label: Label
var modal_root: Control
var modal_scrim: ColorRect
var modal_panel: PanelContainer
var modal_kind := ""
var _prompt := ""
var _chase_warn := false
var _photo := false
var _hud_hidden := false
var _controls_open := false
var _pause_mute_btn: Button

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_static()
	InputSetup.device_changed.connect(func(_k): _refresh_prompt())
	Game.coins_changed.connect(func(_a): if modal_kind == "pause": _refresh_pause_stats())

func _build_static() -> void:
	toast_box = UIKit.vbox(8)
	toast_box.name = "Toasts"
	toast_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	toast_box.offset_bottom = -34
	toast_box.alignment = BoxContainer.ALIGNMENT_END
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast_box)
	prompt_pill = UIKit.panel({"bg": Color("#FFF8EEF2"), "radius": 999, "pad": 0, "border": Color("#EBD9C5"), "border_w": 1, "shadow": true, "shadow_size": 16})
	prompt_pill.name = "Prompt"
	prompt_pill.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt_pill.grow_vertical = Control.GROW_DIRECTION_BEGIN
	prompt_pill.offset_bottom = -96
	prompt_pill.visible = false
	prompt_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(prompt_pill)
	var ph := UIKit.hbox(8)
	ph.name = "Row"
	ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_pill.add_child(ph)
	var sb: StyleBoxFlat = prompt_pill.get_theme_stylebox("panel")
	sb.content_margin_left = 10
	sb.content_margin_right = 20
	sb.content_margin_top = 9
	sb.content_margin_bottom = 9
	ph.add_child(UIKit.badge("paw", UIKit.ROSE, UIKit.WHITE, 34))
	prompt_key = UIKit.label("E", {"size": 15, "weight": 700, "color": Color("#6B470F")})
	var key_panel := PanelContainer.new()
	key_panel.add_theme_stylebox_override("panel", UIKit.stylebox(UIKit.HONEY_SOFT, 10, Color("#F0D08C"), 1, 0))
	var ksb: StyleBoxFlat = key_panel.get_theme_stylebox("panel")
	ksb.content_margin_left = 10; ksb.content_margin_right = 10; ksb.content_margin_top = 4; ksb.content_margin_bottom = 4
	key_panel.add_child(prompt_key)
	key_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key_panel.name = "KeyCap"
	ph.add_child(key_panel)
	prompt_label = UIKit.label("", {"size": 17, "weight": 700, "color": UIKit.INK})
	ph.add_child(prompt_label)
	# chase warning pill (top centre)
	chase_pill = UIKit.panel({"bg": Color("#FFF0DEEE"), "radius": 999, "pad": 0, "border": Color("#E8A44A"), "border_w": 2, "shadow": true, "shadow_size": 14})
	chase_pill.name = "ChaseWarning"
	chase_pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	chase_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	chase_pill.offset_top = 30
	chase_pill.visible = false
	chase_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(chase_pill)
	var ch := UIKit.hbox(8)
	ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chase_pill.add_child(ch)
	var csb: StyleBoxFlat = chase_pill.get_theme_stylebox("panel")
	csb.content_margin_left = 16; csb.content_margin_right = 20; csb.content_margin_top = 8; csb.content_margin_bottom = 8
	ch.add_child(UIKit.icon("chase", 22, Color("#B4530F")))
	chase_label = UIKit.label(Loc.t("chase.warn"), {"size": 16, "weight": 700, "color": Color("#6B3A08")})
	ch.add_child(chase_label)
	# modal layer
	modal_root = Control.new()
	modal_root.name = "Modals"
	modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_root.visible = false
	add_child(modal_root)

# ---------------------------------------------------------------------------
# Gameplay HUD
# ---------------------------------------------------------------------------

func set_hud_visible(v: bool) -> void:
	_hud_hidden = not v
	toast_box.visible = v
	prompt_pill.visible = v and _prompt != ""
	chase_pill.visible = v and _chase_warn

func set_prompt(text: String) -> void:
	_prompt = text
	_refresh_prompt()

func _refresh_prompt() -> void:
	if prompt_pill == null:
		return
	var show := _prompt != "" and not _hud_hidden and modal_kind == "" and not _photo
	prompt_pill.visible = show
	if show:
		prompt_label.text = _prompt
		prompt_key.text = InputSetup.glyph("interact")

func set_chase_warn(warn: bool) -> void:
	_chase_warn = warn
	if chase_pill != null:
		chase_pill.visible = warn and not _hud_hidden and modal_kind == "" and not _photo

func toast(text: String, kind: String = "info") -> void:
	if toast_box == null:
		return
	while toast_box.get_child_count() >= 3:
		var old := toast_box.get_child(0)
		toast_box.remove_child(old)
		old.queue_free()
	var cfg := {"info": ["paw", UIKit.SURFACE, UIKit.INK, UIKit.LINE], "success": ["check_circle", UIKit.SUCCESS_SOFT, Color("#1E6E51"), Color("#BFE5D6")], "warning": ["chase", UIKit.WARNING_SOFT, Color("#6B3A08"), Color("#E8A44A")], "coin": ["coin", UIKit.HONEY_SOFT, Color("#6B470F"), Color("#F0D08C")], "signature": ["sparkle", UIKit.ROSE_SOFT, Color("#9B2F4C"), Color("#F4B5C5")], "error": ["close", UIKit.DANGER_SOFT, Color("#8E2A25"), Color("#E9B4B0")]}
	var c: Array = cfg.get(kind, cfg["info"])
	var p := UIKit.panel({"bg": c[1], "radius": 999, "pad": 0, "border": c[3], "border_w": 1, "shadow": true, "shadow_size": 12})
	var sb: StyleBoxFlat = p.get_theme_stylebox("panel")
	sb.content_margin_left = 14; sb.content_margin_right = 20; sb.content_margin_top = 9; sb.content_margin_bottom = 9
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := UIKit.hbox(8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(h)
	h.add_child(UIKit.icon(c[0], 20, c[2]))
	h.add_child(UIKit.label(text, {"size": 16, "weight": 700, "color": c[2]}))
	toast_box.add_child(p)
	p.modulate.a = 0.0
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(p, "modulate:a", 1.0, 0.16)
	p.position.y += 8
	tw.tween_property(p, "position:y", p.position.y - 8, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(2.0 if kind in ["info", "coin"] else 2.4)
	tw.chain().tween_property(p, "modulate:a", 0.0, 0.35)
	tw.chain().tween_callback(p.queue_free)

# ---------------------------------------------------------------------------
# Modals
# ---------------------------------------------------------------------------

func _open_modal(kind: String, content: Control, scrim_alpha: float = 0.62) -> void:
	modal_kind = kind
	_clear_modal()
	modal_root.visible = true
	modal_scrim = ColorRect.new()
	modal_scrim.color = Color(UIKit.OVERLAY_INK.r, UIKit.OVERLAY_INK.g, UIKit.OVERLAY_INK.b, scrim_alpha)
	modal_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_root.add_child(modal_scrim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_root.add_child(center)
	modal_panel = content
	center.add_child(content)
	_refresh_prompt()
	set_chase_warn(_chase_warn)
	AudioDir.play_ui("open" if ResourceLoader.exists("res://audio/ui/open.wav") else "toggle")

func _clear_modal() -> void:
	if modal_root == null:
		return
	for c in modal_root.get_children():
		modal_root.remove_child(c)
		c.queue_free()
	modal_root.visible = false
	modal_panel = null
	_controls_open = false

func close_modal() -> void:
	modal_kind = ""
	_clear_modal()
	_refresh_prompt()
	set_chase_warn(_chase_warn)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if get_tree().paused else Input.mouse_mode

func is_modal_open() -> bool:
	return modal_kind != ""

func modal_is(kind: String) -> bool:
	return modal_kind == kind

func _key_hint(action: String, label_text: String = "") -> Control:
	var h := UIKit.hbox(6)
	var keyp := PanelContainer.new()
	keyp.add_theme_stylebox_override("panel", UIKit.stylebox(UIKit.SURFACE_ALT, 8, UIKit.LINE_STRONG, 1, 0))
	var sb: StyleBoxFlat = keyp.get_theme_stylebox("panel")
	sb.content_margin_left = 9; sb.content_margin_right = 9; sb.content_margin_top = 3; sb.content_margin_bottom = 3
	keyp.add_child(UIKit.label(InputSetup.glyph(action), {"size": 13, "weight": 700, "color": UIKit.INK_SOFT}))
	h.add_child(keyp)
	if label_text != "":
		h.add_child(UIKit.label(label_text, {"size": 14, "weight": 600, "color": UIKit.INK_SOFT}))
	return h

func show_pause() -> void:
	if modal_kind != "":
		return
	AudioDir.play_ui("pause")
	var panel := UIKit.dark_panel({"pad": 32, "radius": 28})
	panel.custom_minimum_size = Vector2(760, 0)
	var root := UIKit.vbox(18)
	panel.add_child(root)
	var top := UIKit.hbox(14)
	top.add_child(UIKit.badge("pause", Color("#3D3150"), UIKit.PAPER_ON_DARK, 48))
	var tt := UIKit.vbox(2)
	tt.add_child(UIKit.label(Loc.t("pause.title"), {"font": "display", "size": 34, "weight": 600, "color": UIKit.PAPER_ON_DARK}))
	tt.add_child(UIKit.label(Loc.t("pause.subtitle"), {"size": 15, "color": Color("#C9BCD9")}))
	top.add_child(tt)
	top.add_child(UIKit.spacer(1, 0))
	top.add_child(UIKit.coin_chip(int(Save.data.get("coins", 0)), {"bg": Color("#3D3150"), "fg": Color("#FFD66B")}))
	root.add_child(top)
	# stats row
	var stats := UIKit.hbox(12)
	stats.name = "Stats"
	root.add_child(stats)
	_fill_pause_stats(stats)
	# controls summary
	var ctrl_card := UIKit.panel({"bg": Color("#2C233A"), "border": Color("#413556"), "border_w": 1, "radius": 18, "pad": 16, "shadow": false})
	var cg := UIKit.vbox(6)
	ctrl_card.add_child(cg)
	var ch := UIKit.hbox(10)
	ch.add_child(UIKit.icon("controller", 20, Color("#FFD66B")))
	ch.add_child(UIKit.label(Loc.t("controls.title"), {"size": 16, "weight": 700, "color": UIKit.PAPER_ON_DARK}))
	ch.add_child(UIKit.spacer(1, 0))
	ch.add_child(UIKit.label(Loc.t("controls.tip1"), {"size": 13, "color": Color("#B9ACC9")}))
	cg.add_child(ch)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 6)
	cg.add_child(grid)
	for pair in [["move", "controls.move"], ["jump", "controls.jump"], ["camera", "controls.camera"], ["interact", "controls.interact"], ["crouch", "controls.crouch"], ["meow", "controls.meow"], ["sprint", "controls.sprint"], ["emote", "controls.emote"]]:
		var row := UIKit.hbox(8)
		row.custom_minimum_size.x = 310
		row.add_child(_key_hint(pair[0], ""))
		row.add_child(UIKit.label(Loc.t(pair[1]), {"size": 14, "color": Color("#D9CDE6")}))
		grid.add_child(row)
	root.add_child(ctrl_card)
	# actions
	var btns := UIKit.hbox(12)
	var btn := UIKit.button(Loc.t("pause.resume"), {"kind": "primary", "icon": "play", "size": "lg", "on_press": func(): _resume_from_pause(), "full_width": true})
	btns.add_child(btn)
	root.add_child(btns)
	var row2 := UIKit.hbox(10)
	row2.add_child(UIKit.button(Loc.t("pause.restart"), {"kind": "secondary", "icon": "back", "size": "md", "on_press": func(): restart_requested.emit(), "full_width": true}))
	_pause_mute_btn = UIKit.button(Loc.t("pause.mute"), {"kind": "secondary", "icon": "sound" if not bool(Settings.get_value("mute", false)) else "close", "size": "md", "on_press": func(): _toggle_mute(), "full_width": true})
	row2.add_child(_pause_mute_btn)
	row2.add_child(UIKit.button(Loc.t("pause.home"), {"kind": "secondary", "icon": "home", "size": "md", "on_press": func(): exit_home_requested.emit(), "full_width": true}))
	root.add_child(row2)
	root.add_child(UIKit.label(Loc.t("pause.exit_confirm"), {"size": 13, "color": Color("#A99BB9")}))
	_open_modal("pause", panel)
	UIKit.focus_first(get_tree(), panel)

func _toggle_mute() -> void:
	var m := not bool(Settings.get_value("mute", false))
	Settings.set_value("mute", m)
	modal_kind = ""
	_clear_modal()
	show_pause()

func _fill_pause_stats(stats: HBoxContainer) -> void:
	for c in stats.get_children():
		c.queue_free()
	var theme_name := Loc.t("theme." + str(Catalog.SECTIONS[Game.section_index].get("theme", "toy-cupboard")))
	var sec: Dictionary = Catalog.SECTIONS[Game.section_index]
	var data := [
		["play", Loc.t("pause.mode"), Loc.t("mode.endless")],
		["cat", Loc.t("pause.section"), theme_name + " · " + Loc.pick(str(sec.get("name", "")), str(sec.get("name_fr", sec.get("name", ""))))],
		["coin", Loc.t("pause.coins"), str(int(Game.run_coins))],
	]
	for d in data:
		var card := UIKit.panel({"bg": Color("#2C233A"), "border": Color("#413556"), "border_w": 1, "radius": 16, "pad": 12, "shadow": false})
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var h := UIKit.hbox(10)
		h.add_child(UIKit.badge(d[0], Color("#3D3150"), Color("#FFD66B") if d[0] == "coin" else Color("#E8D9F5"), 36))
		var v := UIKit.vbox(0)
		v.add_child(UIKit.label(d[1], {"size": 12, "weight": 700, "color": Color("#A99BB9"), "uppercase": true}))
		v.add_child(UIKit.label(d[2], {"size": 15, "weight": 700, "color": UIKit.PAPER_ON_DARK}))
		h.add_child(v)
		card.add_child(h)
		stats.add_child(card)

func _refresh_pause_stats() -> void:
	if modal_kind == "pause" and modal_panel != null:
		var stats := modal_panel.find_child("Stats", true, false)
		if stats is HBoxContainer:
			_fill_pause_stats(stats)

func _resume_from_pause() -> void:
	close_modal()
	resume_requested.emit()

func show_loop(bonus: int) -> void:
	var panel := UIKit.dark_panel({"pad": 36, "radius": 30})
	panel.custom_minimum_size = Vector2(720, 0)
	var root := UIKit.vbox(16)
	panel.add_child(root)
	var top := UIKit.hbox(14)
	top.add_child(UIKit.badge("sparkle", Color("#4A3A22"), Color("#FFD66B"), 58))
	var tt := UIKit.vbox(2)
	tt.add_child(UIKit.label(Loc.t("loop.title"), {"font": "display", "size": 38, "weight": 600, "color": UIKit.PAPER_ON_DARK}))
	tt.add_child(UIKit.label(Loc.t("loop.bonus", {"n": bonus}), {"size": 17, "weight": 700, "color": Color("#FFD66B")}))
	top.add_child(tt)
	root.add_child(top)
	root.add_child(UIKit.label(Loc.t("loop.body"), {"size": 17, "color": Color("#E3D6EE"), "wrap": true, "width": 640, "line_spacing": 4}))
	var row := UIKit.hbox(12)
	row.add_child(UIKit.button(Loc.t("loop.continue"), {"kind": "primary", "icon": "play", "size": "lg", "on_press": func(): close_modal(); loop_continue_requested.emit(), "full_width": true}))
	row.add_child(UIKit.button(Loc.t("loop.home"), {"kind": "secondary", "icon": "home", "size": "lg", "on_press": func(): close_modal(); loop_home_requested.emit(), "full_width": true}))
	root.add_child(row)
	_open_modal("loop", panel, 0.55)
	UIKit.focus_first(get_tree(), panel)

func show_emote_wheel(current_emote: String = "wave") -> void:
	if modal_kind != "":
		return
	var panel := UIKit.dark_panel({"pad": 28, "radius": 28})
	panel.custom_minimum_size = Vector2(820, 0)
	var root := UIKit.vbox(14)
	panel.add_child(root)
	var top := UIKit.hbox(12)
	top.add_child(UIKit.badge("star", Color("#4A3A22"), Color("#FFD66B"), 44))
	top.add_child(UIKit.label(Loc.t("prompt.emote"), {"font": "display", "size": 28, "weight": 600, "color": UIKit.PAPER_ON_DARK}))
	top.add_child(UIKit.spacer(1, 0))
	top.add_child(_key_hint("back", Loc.t("common.close")))
	root.add_child(top)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	root.add_child(grid)
	var icons := {"wave": "paw", "spin": "sparkle", "sit": "heart", "clap": "star", "keys": "music", "pose": "camera", "stretch": "paw", "bow": "heart", "cheer": "sparkle", "groom": "paw", "sleepy": "clock", "meow": "paw"}
	for id in Catalog.EMOTE_IDS:
		var b := UIKit.button(Loc.t("emote." + id), {"kind": "primary" if id == current_emote else "secondary", "icon": icons.get(id, "paw"), "size": "md", "min_width": 180, "on_press": func(): close_modal(); emote_selected.emit(id), "full_width": true})
		grid.add_child(b)
	root.add_child(UIKit.label(Loc.t("controls.tip2"), {"size": 13, "color": Color("#B9ACC9"), "wrap": true, "width": 760}))
	_open_modal("emote", panel, 0.5)
	UIKit.focus_first(get_tree(), panel)

func show_photo_bar() -> void:
	_photo = true
	_hud_hidden = true
	toast_box.visible = false
	prompt_pill.visible = false
	chase_pill.visible = false
	_clear_modal()
	modal_kind = "photo"
	modal_root.visible = true
	var bar := UIKit.panel({"bg": Color("#221A2EE8"), "radius": 999, "pad": 0, "border": Color("#3B3050"), "border_w": 1, "shadow": true, "shadow_size": 18})
	bar.name = "PhotoBar"
	bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_bottom = -34
	modal_root.add_child(bar)
	var h := UIKit.hbox(10)
	bar.add_child(h)
	var sb: StyleBoxFlat = bar.get_theme_stylebox("panel")
	sb.content_margin_left = 14; sb.content_margin_right = 14; sb.content_margin_top = 10; sb.content_margin_bottom = 10
	h.add_child(UIKit.button(Loc.t("photo.capture"), {"kind": "primary", "icon": "camera", "size": "sm", "on_press": func(): photo_capture_requested.emit()}))
	h.add_child(UIKit.button(Loc.t("photo.exit"), {"kind": "dark", "icon": "close", "size": "sm", "on_press": func(): photo_exit_requested.emit()}))
	var hint := UIKit.label(Loc.t("photo.hint"), {"size": 14, "color": Color("#D9CDE6")})
	h.add_child(hint)
	UIKit.focus_first(get_tree(), bar)

func end_photo_mode() -> void:
	_photo = false
	_hud_hidden = false
	modal_kind = ""
	_clear_modal()
	toast_box.visible = true
	_refresh_prompt()
	set_chase_warn(_chase_warn)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		if modal_kind == "pause":
			get_viewport().set_input_as_handled()
			_resume_from_pause()
		elif modal_kind == "emote":
			get_viewport().set_input_as_handled()
			close_modal()
			resume_requested.emit()
		elif modal_kind == "loop":
			get_viewport().set_input_as_handled()
		elif modal_kind == "photo":
			get_viewport().set_input_as_handled()
			photo_exit_requested.emit()
