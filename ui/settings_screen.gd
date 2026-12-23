extends Control
## Settings — warm paper sheet over the live diorama.
## Sound (7 buses + mute), camera, comfort & accessibility, language, display.
## Every control writes live through Settings.set_value (auto-persisted). Wide screens
## get two columns (Sound | Camera + Comfort + Display); narrow screens and 150% text
## stack into a single scrollable column. Esc / B / Start closes (or cancels reset).

const WIDE_BREAKPOINT := 1340.0
const MAX_PANEL_W := 1520.0
const GUTTER := 24.0

var app: Node
var _payload: Dictionary = {}
var _built := false
var _text_scale := 1.0
var _wide := true
var _panel_w := 1520.0

var _outer_margin: MarginContainer
var _panel: PanelContainer
var _scroll: ScrollContainer
var _scroll_margin: MarginContainer
var _body_grid: GridContainer
var _left_col: VBoxContainer
var _right_col: VBoxContainer
var _saved_chip: PanelContainer
var _toast: PanelContainer
var _toast_label: Label
var _toast_until := 0
var _preview_label: Label
var _preview_panel: PanelContainer
var _confirming_reset := false
var _confirm_row: HBoxContainer

var _focus_targets: Dictionary = {}
var _pending_focus := ""
var _pending_scroll := -1
var _pending_toast := ""
var _rebuild_queued := false
var _leaving := false

func setup(p_app: Node, payload: Dictionary = {}) -> void:
	app = p_app
	_payload = payload
	name = "SettingsScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_built = true
	_confirming_reset = false
	Settings.language_changed.connect(_on_language_changed)
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)
	_build_all()
	_finish_rebuild("slider_master", -1)
	set_process(true)

func _ready() -> void:
	# setup() may run before the node enters the tree (tests); focus once it is in.
	if _built and not _focus_targets.is_empty():
		_finish_rebuild("slider_master", -1)

func _fs(base: float) -> int:
	return int(round(maxf(13.0, base * _text_scale)))

func _vp_size() -> Vector2:
	var vs := get_viewport_rect().size
	if vs.x <= 0.0:
		vs = Vector2(1920, 1080)
	return vs

func _gutter(sw: float) -> float:
	var side := 20.0 if sw < 1200.0 else 40.0
	var target := minf(MAX_PANEL_W, sw - side * 2.0)
	return maxf(12.0, floorf((sw - target) * 0.5))

func _apply_outer_margins(sw: float, sh: float) -> void:
	if _outer_margin == null:
		return
	var g := int(_gutter(sw))
	_outer_margin.add_theme_constant_override("margin_left", g)
	_outer_margin.add_theme_constant_override("margin_right", g)
	var v := 28 if sh >= 900.0 else 16
	_outer_margin.add_theme_constant_override("margin_top", v)
	_outer_margin.add_theme_constant_override("margin_bottom", v)

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _build_all() -> void:
	_text_scale = clampf(float(Settings.get_value("text_scale", 1.0)), 0.85, 1.35)
	var vs := _vp_size()
	_wide = vs.x >= WIDE_BREAKPOINT
	_panel_w = minf(MAX_PANEL_W, vs.x - _gutter(vs.x) * 2.0)
	_focus_targets.clear()
	_saved_chip = null
	_toast = null
	_toast_label = null
	_preview_label = null
	_preview_panel = null
	_confirm_row = null
	_scroll = null
	_body_grid = null

	# warm dark scrim so the paper sheet floats over the 3D home diorama
	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = Color(UIKit.OVERLAY_INK, 0.35)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(scrim)

	_outer_margin = MarginContainer.new()
	_outer_margin.name = "OuterMargin"
	_outer_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_outer_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_outer_margin)
	_apply_outer_margins(vs.x, vs.y)

	_panel = UIKit.backdrop_panel({
		"bg": Color(UIKit.PAPER, 0.972),
		"radius": 32,
		"pad": 0,
		"border": Color(UIKit.WHITE, 0.92),
		"border_w": 2,
		"shadow": true,
		"shadow_size": 34,
		"shadow_color": Color(0.16, 0.08, 0.05, 0.30),
	})
	_panel.name = "SettingsPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_outer_margin.add_child(_panel)

	var inner := MarginContainer.new()
	inner.name = "Inner"
	inner.add_theme_constant_override("margin_left", 32)
	inner.add_theme_constant_override("margin_right", 32)
	inner.add_theme_constant_override("margin_top", 16)
	inner.add_theme_constant_override("margin_bottom", 14)
	_panel.add_child(inner)

	var page := UIKit.vbox(0)
	page.name = "Page"
	inner.add_child(page)
	page.add_child(_build_header())
	page.add_child(UIKit.spacer(1, 8))
	page.add_child(_build_scroll())
	page.add_child(UIKit.spacer(1, 4))
	page.add_child(_build_footer())

	# transient toast pill (bottom centre of the screen, above the sheet edge)
	_toast = UIKit.panel({
		"bg": UIKit.HONEY_SOFT,
		"radius": 999,
		"pad": 0,
		"border": Color(UIKit.HONEY_DARK, 0.55),
		"border_w": 2,
		"shadow": true,
		"shadow_size": 18,
	})
	_toast.name = "SettingsToast"
	_toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.offset_bottom = -18
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.visible = false
	add_child(_toast)
	var th := UIKit.hbox(8)
	th.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.add_child(th)
	var tsb: StyleBoxFlat = _toast.get_theme_stylebox("panel")
	tsb.content_margin_left = 16
	tsb.content_margin_right = 22
	tsb.content_margin_top = 9
	tsb.content_margin_bottom = 9
	th.add_child(UIKit.icon("check_circle", 20, UIKit.SUCCESS))
	_toast_label = UIKit.label("", {"size": _fs(15), "weight": 700, "color": UIKit.INK})
	_toast_label.name = "ToastLabel"
	th.add_child(_toast_label)

func _build_header() -> Control:
	var header := UIKit.hbox(16)
	header.name = "Header"
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.alignment = BoxContainer.ALIGNMENT_BEGIN

	var titles := UIKit.vbox(2)
	titles.name = "Titles"
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var eyebrow := UIKit.hbox(6)
	eyebrow.add_child(UIKit.icon("settings", 15, UIKit.ROSE_PRESS))
	eyebrow.add_child(UIKit.label(Loc.t("app.title").to_upper(), {"size": _fs(12), "weight": 700, "color": UIKit.ROSE_PRESS}))
	titles.add_child(eyebrow)

	var title_row := UIKit.hbox(12)
	title_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	var title := UIKit.label(Loc.t("settings.title"), {"font": "display", "size": _fs(40), "weight": 600, "color": UIKit.INK})
	title.name = "PageTitle"
	title_row.add_child(title)
	_saved_chip = UIKit.chip(Loc.t("settings.saved"), {"icon": "check_circle", "bg": UIKit.SUCCESS_SOFT, "fg": UIKit.SUCCESS, "size": _fs(12)})
	_saved_chip.name = "SavedChip"
	_saved_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(_saved_chip)
	titles.add_child(title_row)
	titles.add_child(UIKit.label(Loc.t("settings.subtitle"), {"size": _fs(16), "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "line_spacing": 3}))
	header.add_child(titles)

	var back := _btn(Loc.t("settings.back"), {"kind": "secondary", "icon": "back", "size": "md", "on_press": _go_home})
	back.name = "BackButton"
	back.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_focus_targets["BackButton"] = back
	header.add_child(back)
	return header

func _build_scroll() -> Control:
	_scroll = ScrollContainer.new()
	_scroll.name = "SettingsScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.follow_focus = true
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(0, 180)
	_scroll.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_scroll.mouse_filter = Control.MOUSE_FILTER_PASS

	_scroll_margin = MarginContainer.new()
	_scroll_margin.name = "ScrollMargin"
	_scroll_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll_margin.add_theme_constant_override("margin_left", 2)
	_scroll_margin.add_theme_constant_override("margin_right", 14)
	_scroll_margin.add_theme_constant_override("margin_top", 2)
	_scroll_margin.add_theme_constant_override("margin_bottom", 6)
	_scroll.add_child(_scroll_margin)

	_body_grid = GridContainer.new()
	_body_grid.name = "BodyGrid"
	_body_grid.columns = 2 if _wide else 1
	_body_grid.add_theme_constant_override("h_separation", 18)
	_body_grid.add_theme_constant_override("v_separation", 6)
	_body_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll_margin.add_child(_body_grid)

	_left_col = UIKit.vbox(14)
	_left_col.name = "LeftColumn"
	_left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_grid.add_child(_left_col)
	_right_col = UIKit.vbox(14)
	_right_col.name = "RightColumn"
	_right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_grid.add_child(_right_col)

	_build_sound_card(_left_col)
	_build_camera_card(_right_col)
	_build_accessibility_card(_right_col)
	_build_display_card(_right_col)
	return _scroll

func _card(parent: Control, card_name: String, icon_name: String, badge_bg: Color, badge_fg: Color, title: String) -> VBoxContainer:
	var panel := UIKit.panel({
		"bg": UIKit.SURFACE,
		"radius": 22,
		"pad": 0,
		"border": UIKit.LINE,
		"border_w": 1,
		"shadow": false,
	})
	panel.name = card_name
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(panel)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 24)
	m.add_theme_constant_override("margin_right", 24)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(m)
	var v := UIKit.vbox(8)
	v.name = "Body"
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(v)
	var head := UIKit.hbox(10)
	head.name = "CardHeader"
	head.add_child(UIKit.badge(icon_name, badge_bg, badge_fg, 34))
	var htitle := UIKit.label(title, {"font": "display", "size": _fs(21), "weight": 600, "color": UIKit.INK})
	htitle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	htitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(htitle)
	v.add_child(head)
	return v

func _soft_divider() -> ColorRect:
	var c := ColorRect.new()
	c.custom_minimum_size.y = 1
	c.color = UIKit.LINE
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

func _btn(text: String, opts: Dictionary = {}) -> Button:
	var b := UIKit.button(text, opts)
	_scale_button_label(b, int(opts.get("label_size", 18)))
	return b

func _scale_button_label(b: Button, base_size: int) -> void:
	var content := b.get_node_or_null("Content")
	if content == null:
		return
	for ch in content.get_children():
		if ch is Label:
			(ch as Label).add_theme_font_size_override("font_size", _fs(float(base_size)))

func _choice_button(text: String, selected: bool, node_key: String, icon_name: String, on_press: Callable) -> Button:
	var kind := "primary" if selected else "secondary"
	var opts := {"kind": kind, "size": "md", "on_press": on_press, "full_width": true}
	if selected:
		opts["icon"] = "check"
	elif icon_name != "":
		opts["icon"] = icon_name
	var b := _btn(text, opts)
	b.name = node_key
	b.set_meta("selected", selected)
	b.tooltip_text = text + (" · " + Loc.t("common.selected") if selected else "")
	_focus_targets["choice_" + node_key] = b
	return b

func _build_sound_card(parent: Control) -> void:
	var v := _card(parent, "Card_sound", "sound", UIKit.ROSE_SOFT, UIKit.ROSE_PRESS, Loc.t("settings.audio"))
	var rows := [
		["master", "settings.master", 0.85],
		["music", "settings.music", 0.55],
		["sfx", "settings.sfx", 0.85],
		["contact", "settings.contact", 0.95],
		["voice", "settings.voice", 0.85],
		["ambience", "settings.ambience", 0.45],
		["ui", "settings.ui", 0.70],
	]
	for r in rows:
		_add_slider(v, str(r[0]), Loc.t(str(r[1])), {"min": 0.0, "max": 1.0, "step": 0.05, "percent": true, "default": float(r[2])})
	v.add_child(_soft_divider())
	_add_toggle(v, "mute", Loc.t("settings.mute"), "", {})

func _build_camera_card(parent: Control) -> void:
	var v := _card(parent, "Card_camera", "eye", UIKit.SKY_SOFT, UIKit.SKY, Loc.t("settings.camera"))
	_add_slider(v, "camera_sensitivity", Loc.t("settings.sensitivity"), {"min": 0.3, "max": 2.5, "step": 0.05, "percent": false, "default": 1.0})
	v.add_child(_soft_divider())
	_add_toggle(v, "invert_y", Loc.t("settings.invert"), "", {})

func _build_accessibility_card(parent: Control) -> void:
	var v := _card(parent, "Card_accessibility", "heart", UIKit.MINT_SOFT, UIKit.SUCCESS, Loc.t("settings.accessibility"))
	_add_toggle(v, "reduced_effects", Loc.t("settings.reduced_effects"), Loc.t("settings.reduced_effects_desc"), {})
	_add_toggle(v, "reduced_motion", Loc.t("settings.reduced_motion"), Loc.t("settings.reduced_motion_desc"), {})
	v.add_child(_soft_divider())
	_add_slider(v, "text_scale", Loc.t("settings.text_scale"), {"min": 0.85, "max": 1.35, "step": 0.05, "percent": true, "default": 1.0})
	v.add_child(_build_preview())
	v.add_child(_build_language_row())

func _build_preview() -> PanelContainer:
	_preview_panel = UIKit.panel({"bg": UIKit.SURFACE_ALT, "radius": 14, "pad": 0, "border": UIKit.LINE, "border_w": 1, "shadow": false})
	_preview_panel.name = "TextPreview"
	_preview_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 14)
	m.add_theme_constant_override("margin_right", 14)
	m.add_theme_constant_override("margin_top", 5)
	m.add_theme_constant_override("margin_bottom", 5)
	_preview_panel.add_child(m)
	var h := UIKit.hbox(10)
	m.add_child(h)
	var kicker := UIKit.label(Loc.t("common.preview").to_upper(), {"size": _fs(12), "weight": 700, "color": UIKit.INK_FAINT})
	kicker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(kicker)
	_preview_label = UIKit.label(Loc.t("app.subtitle"), {"size": _fs(17), "weight": 600, "color": UIKit.INK, "wrap": true, "line_spacing": 2})
	_preview_label.name = "PreviewLabel"
	_preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_preview_label)
	return _preview_panel

func _build_language_row() -> Control:
	var box := UIKit.vbox(6)
	box.name = "LanguageRow"
	box.add_child(UIKit.label(Loc.t("settings.language"), {"size": _fs(16), "weight": 600, "color": UIKit.INK}))
	var h := UIKit.hbox(8)
	h.name = "LanguageChoices"
	var current := str(Settings.get_value("language", "en"))
	for item in [["en", "settings.english"], ["fr", "settings.french"]]:
		var code := str(item[0])
		var b := _choice_button(Loc.t(str(item[1])), current == code, "Language_" + code, "globe", func(): _set_language(code))
		h.add_child(b)
	box.add_child(h)
	return box

func _build_display_card(parent: Control) -> void:
	var v := _card(parent, "Card_display", "controller", UIKit.HONEY_SOFT, UIKit.HONEY_DARK, Loc.t("settings.display"))
	_add_toggle(v, "fullscreen", Loc.t("settings.fullscreen"), "", {})
	v.add_child(_soft_divider())
	var qbox := UIKit.vbox(4)
	qbox.name = "QualityRow"
	qbox.add_child(UIKit.label(Loc.t("settings.quality"), {"size": _fs(16), "weight": 600, "color": UIKit.INK}))
	var qh := UIKit.hbox(8)
	qh.name = "QualityChoices"
	var current := str(Settings.get_value("quality", "high"))
	for item in [["high", "settings.high"], ["standard", "settings.standard"]]:
		var qcode := str(item[0])
		var b := _choice_button(Loc.t(str(item[1])), current == qcode, "Quality_" + qcode, "star", func(): _set_quality(qcode))
		qh.add_child(b)
	qbox.add_child(qh)
	v.add_child(qbox)
	v.add_child(UIKit.label(Loc.t("settings.quality_note"), {"size": _fs(13), "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "line_spacing": 2}))

func _add_slider(parent: Control, key: String, title: String, opts: Dictionary) -> KitSlider:
	var o := {"min": 0.0, "max": 1.0, "step": 0.05, "percent": true}
	o.merge(opts, true)
	var value := clampf(float(Settings.get_value(key, o.get("default", 0.0))), float(o["min"]), float(o["max"]))
	var row := UIKit.slider_row(title, value, func(v: float): _on_slider(key, v), o)
	row.name = "Row_" + key
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 2)
	var top := row.get_child(0)
	if top is HBoxContainer and top.get_child_count() >= 3:
		var tl := top.get_child(0) as Label
		if tl != null:
			tl.add_theme_font_size_override("font_size", _fs(16))
		var vl := top.get_child(2) as Label
		if vl != null:
			vl.name = "Value_" + key
			vl.add_theme_font_size_override("font_size", _fs(14))
			if not bool(o["percent"]):
				# UIKit.slider_row always seeds the readout with "%" — show a plain factor instead.
				vl.text = str(snappedf(value, 0.01))
	var sl := row.get_child(1) as KitSlider
	if sl != null:
		sl.name = "Slider_" + key
		sl.set_meta("setting_key", key)
		sl.custom_minimum_size.y = 30
		_focus_targets["slider_" + key] = sl
	parent.add_child(row)
	return sl

func _add_toggle(parent: Control, key: String, title: String, desc: String, _opts: Dictionary) -> Button:
	var row := UIKit.hbox(16)
	row.name = "Row_" + key
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tv := UIKit.vbox(2)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tv.add_child(UIKit.label(title, {"size": _fs(16), "weight": 600, "color": UIKit.INK, "wrap": true}))
	if desc != "":
		var dl := UIKit.label(desc, {"size": _fs(13), "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "line_spacing": 2})
		tv.add_child(dl)
	row.add_child(tv)
	var val := bool(Settings.get_value(key, false))
	var tg := UIKit.toggle(val, func(on: bool): _on_toggle(key, on), {"width": 96})
	tg.name = "Toggle_" + key
	tg.set_meta("setting_key", key)
	tg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for ch in tg.get_children():
		if ch is Label:
			(ch as Label).add_theme_font_size_override("font_size", _fs(15))
	row.add_child(tg)
	_focus_targets["toggle_" + key] = tg
	parent.add_child(row)
	return tg

func _build_footer() -> Control:
	var footer := UIKit.hbox(16)
	footer.name = "Footer"
	footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var note := UIKit.hbox(8)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var hi := UIKit.icon("heart", 18, UIKit.ROSE)
	hi.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	note.add_child(hi)
	var nl := UIKit.label(Loc.t("settings.commitment"), {"size": _fs(13), "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "line_spacing": 2})
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	note.add_child(nl)
	footer.add_child(note)

	_confirm_row = UIKit.hbox(8)
	_confirm_row.name = "ResetActions"
	_confirm_row.alignment = BoxContainer.ALIGNMENT_END
	_confirm_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(_confirm_row)
	_refresh_reset_actions()
	return footer

func _refresh_reset_actions() -> void:
	if _confirm_row == null:
		return
	for ch in _confirm_row.get_children():
		_confirm_row.remove_child(ch)
		ch.queue_free()
	_focus_targets.erase("ResetButton")
	_focus_targets.erase("ResetConfirmButton")
	_focus_targets.erase("ResetCancelButton")
	if _confirming_reset:
		var prompt := UIKit.label(Loc.t("settings.reset"), {"size": _fs(14), "weight": 700, "color": UIKit.INK_SOFT})
		prompt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_confirm_row.add_child(prompt)
		var cancel := _btn(Loc.t("common.cancel"), {"kind": "ghost", "size": "md", "on_press": _cancel_reset})
		cancel.name = "ResetCancelButton"
		_confirm_row.add_child(cancel)
		var confirm := _btn(Loc.t("common.confirm"), {"kind": "danger", "icon": "check", "size": "md", "on_press": _confirm_reset})
		confirm.name = "ResetConfirmButton"
		_confirm_row.add_child(confirm)
		_focus_targets["ResetCancelButton"] = cancel
		_focus_targets["ResetConfirmButton"] = confirm
	else:
		var reset := _btn(Loc.t("settings.reset"), {"kind": "secondary", "icon": "settings", "size": "md", "on_press": _request_reset})
		reset.name = "ResetButton"
		_confirm_row.add_child(reset)
		_focus_targets["ResetButton"] = reset

# ---------------------------------------------------------------------------
# Live changes (every write goes through Settings.set_value → auto-persist)
# ---------------------------------------------------------------------------

func _on_slider(key: String, v: float) -> void:
	Settings.set_value(key, v)
	_flash_saved()
	if key == "text_scale":
		_update_preview()

func _on_toggle(key: String, on: bool) -> void:
	Settings.set_value(key, on)
	_flash_saved()

func _on_language_changed(_lang: String) -> void:
	if not _built or not is_inside_tree():
		return
	if _pending_focus == "":
		_pending_focus = _current_focus_key()
	_queue_rebuild()

func _set_language(code: String) -> void:
	if str(Settings.get_value("language", "en")) == code:
		return
	_pending_focus = "choice_Language_" + code
	Settings.set_value("language", code)
	_queue_rebuild()

func _set_quality(code: String) -> void:
	if str(Settings.get_value("quality", "high")) == code:
		return
	_pending_focus = "choice_Quality_" + code
	Settings.set_value("quality", code)
	_flash_saved()
	_queue_rebuild()

func _update_preview() -> void:
	if _preview_label == null or not is_instance_valid(_preview_label):
		return
	var ts := clampf(float(Settings.get_value("text_scale", 1.0)), 0.85, 1.35)
	_preview_label.add_theme_font_size_override("font_size", int(round(maxf(13.0, 17.0 * ts))))

func _flash_saved() -> void:
	if _saved_chip == null or not is_instance_valid(_saved_chip):
		return
	if Settings.is_reduced_motion() or not is_inside_tree():
		return
	_saved_chip.modulate = Color(1, 1, 1, 0.5)
	var tw := create_tween()
	tw.tween_property(_saved_chip, "modulate", Color(1, 1, 1, 1), 0.28)

func _request_reset() -> void:
	_confirming_reset = true
	_pending_focus = "ResetCancelButton"
	_queue_rebuild()

func _cancel_reset() -> void:
	_confirming_reset = false
	_pending_focus = "ResetButton"
	_queue_rebuild()

func _confirm_reset() -> void:
	_pending_focus = "ResetButton"
	_pending_scroll = 0
	_pending_toast = Loc.t("settings.reset_done")
	_confirming_reset = false
	Settings.reset_defaults()
	_queue_rebuild()

func _show_toast(text: String) -> void:
	if _toast == null or _toast_label == null:
		return
	_toast_label.text = text
	_toast.visible = true
	_toast.modulate = Color(1, 1, 1, 1)
	_toast_until = Time.get_ticks_msec() + 2400
	if Settings.is_reduced_motion() or not is_inside_tree():
		return
	_toast.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_toast, "modulate:a", 1.0, 0.16)

func _process(_delta: float) -> void:
	if _toast_until > 0 and Time.get_ticks_msec() >= _toast_until:
		_toast_until = 0
		if _toast != null and is_instance_valid(_toast):
			_toast.visible = false

# ---------------------------------------------------------------------------
# Rebuild / focus / navigation
# ---------------------------------------------------------------------------

func _current_focus_key() -> String:
	for k in _focus_targets.keys():
		var c = _focus_targets[k]
		if c != null and is_instance_valid(c) and c.has_focus():
			return str(k)
	return ""

func _queue_rebuild() -> void:
	if not _built:
		return
	if _scroll != null and is_instance_valid(_scroll) and _pending_scroll < 0:
		_pending_scroll = _scroll.scroll_vertical
	if _pending_focus == "":
		_pending_focus = _current_focus_key()
	if _rebuild_queued:
		return
	_rebuild_queued = true
	_do_rebuild.call_deferred()

func _do_rebuild() -> void:
	_rebuild_queued = false
	if not is_inside_tree():
		return
	var focus_key := _pending_focus
	var scroll := _pending_scroll
	_pending_focus = ""
	_pending_scroll = -1
	_teardown()
	_build_all()
	if _pending_toast != "":
		var msg := _pending_toast
		_pending_toast = ""
		_show_toast(msg)
	_finish_rebuild(focus_key, scroll)

func _teardown() -> void:
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	_focus_targets.clear()
	_scroll = null
	_scroll_margin = null
	_body_grid = null
	_left_col = null
	_right_col = null
	_saved_chip = null
	_toast = null
	_toast_label = null
	_preview_label = null
	_preview_panel = null
	_confirm_row = null

func _finish_rebuild(focus_key: String, scroll: int) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if _scroll != null and is_instance_valid(_scroll) and scroll >= 0:
		_scroll.scroll_vertical = scroll
	var key := focus_key
	if key == "" or not _focus_targets.has(key):
		key = "slider_master" if _focus_targets.has("slider_master") else ("BackButton" if _focus_targets.has("BackButton") else "")
	if key != "":
		var target = _focus_targets.get(key)
		if target != null and is_instance_valid(target) and target.is_inside_tree():
			target.grab_focus()
	await get_tree().process_frame
	if _scroll != null and is_instance_valid(_scroll) and _scroll.is_inside_tree() and scroll >= 0:
		_scroll.scroll_vertical = scroll

func _on_resized() -> void:
	if not _built or not is_inside_tree():
		return
	var vs := get_viewport_rect().size
	if vs.x <= 0.0:
		return
	_apply_outer_margins(vs.x, vs.y)
	var now_wide := vs.x >= WIDE_BREAKPOINT
	if now_wide != _wide:
		_pending_focus = _current_focus_key()
		_queue_rebuild()

func _go_home() -> void:
	if _leaving:
		return
	_leaving = true
	if app != null and is_instance_valid(app) and app.has_method("go_home"):
		app.go_home()

func _input(event: InputEvent) -> void:
	if not _built:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		if get_viewport() != null:
			get_viewport().set_input_as_handled()
		if _confirming_reset:
			_cancel_reset()
		else:
			AudioDir.play_ui("back")
			_go_home()
		return
	# Controller D-pad on a focused slider (KitSlider handles keyboard itself).
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		var f := get_viewport().gui_get_focus_owner() if get_viewport() != null else null
		if f is KitSlider:
			var sl := f as KitSlider
			if event.is_action_pressed("ui_left"):
				sl.value -= sl.step
				get_viewport().set_input_as_handled()
			elif event.is_action_pressed("ui_right"):
				sl.value += sl.step
				get_viewport().set_input_as_handled()
