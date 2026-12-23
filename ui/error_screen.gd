extends Control
## Error / retry — a soft painted warm backdrop (works even when the 3D room fails)
## with a centred cream panel: toy door + paw + bandage illustration, a plain cause,
## an honest offline/save callout where relevant, Try again and Back to Home.
## Payload: {"title"?: str, "body"?: str, "retry"|"retry_action"?: "home"|"network"|"save"|"missing",
##           "kind"?: str, "callout"?: str}. Calls app.retry_last() / app.go_home().

var app: Node
var payload: Dictionary = {}
var _built := false
var _leaving := false
var _retry_busy := false
var _retry_action := "home"
var _missing := false
var _save_state := false
var _network_state := false

var _card_margin: MarginContainer
var _panel: PanelContainer
var _panel_w := 820.0
var _title_label: Label
var _body_label: Label
var _callout_panel: PanelContainer
var _callout_label: Label
var retry_button: Button
var home_button: Button

class ErrorArt extends Control:
	## Original little vignette: a warm toy door with a paw knocker, a bandage plaster
	## and a fallen toy ball. Drawn with UIKit tokens only.

	func _init() -> void:
		custom_minimum_size = Vector2(200, 160)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	func _rr(r: Rect2, rad: int, bg: Color, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.set_corner_radius_all(rad)
		sb.corner_detail = 10
		sb.anti_aliasing = true
		if bw > 0:
			sb.border_color = border
			sb.set_border_width_all(bw)
		draw_style_box(sb, r)

	func _ellipse(c: Vector2, rx: float, ry: float, col: Color, n: int = 24) -> void:
		var pts := PackedVector2Array()
		for i in n:
			var a := TAU * float(i) / float(n)
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		draw_colored_polygon(pts, col)

	func _paw(c: Vector2, s: float, col: Color) -> void:
		_ellipse(c + Vector2(0, 0.30 * s), s * 0.46, s * 0.38, col)
		for o in [Vector2(-0.52, -0.24), Vector2(-0.19, -0.56), Vector2(0.19, -0.56), Vector2(0.52, -0.24)]:
			_ellipse(c + o * s, s * 0.17, s * 0.22, col)

	func _star(c: Vector2, r: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in 8:
			var a := -PI * 0.5 + TAU * float(i) / 8.0
			var rr := r if i % 2 == 0 else r * 0.34
			pts.append(c + Vector2(cos(a), sin(a)) * rr)
		draw_colored_polygon(pts, col)

	func _draw() -> void:
		if size.x <= 0.0 or size.y <= 0.0:
			return
		var c := Vector2(100, 84)
		# soft honey halo behind the door
		draw_circle(c, 68.0, Color(UIKit.HONEY_SOFT, 0.95))
		draw_arc(c, 68.0, 0.0, TAU, 48, Color(UIKit.HONEY, 0.30), 2.0, true)
		# ground shadow
		_ellipse(Vector2(102, 139), 70.0, 9.0, Color(UIKit.INK, 0.11))

		# toy door
		_rr(Rect2(64, 24, 74, 112), 20, UIKit.HONEY.lerp(UIKit.SURFACE, 0.28), UIKit.HONEY_DARK, 3)
		_rr(Rect2(73, 34, 56, 92), 14, UIKit.HONEY_SOFT.lerp(UIKit.SURFACE, 0.25), Color(UIKit.HONEY_DARK, 0.35), 2)
		# warm light peeking from the latch side
		draw_rect(Rect2(119, 38, 5, 84), Color(UIKit.PAPER, 0.75))
		_paw(Vector2(101, 76), 23.0, UIKit.ROSE_PRESS)
		draw_circle(Vector2(120, 84), 5.2, UIKit.HONEY_DARK)
		draw_circle(Vector2(118.4, 82.4), 1.8, Color(UIKit.WHITE, 0.65))

		# fallen toy ball (mint with honey stripe)
		_ellipse(Vector2(46, 136), 15.0, 4.0, Color(UIKit.INK, 0.12))
		draw_circle(Vector2(46, 123), 13.0, UIKit.MINT)
		draw_arc(Vector2(46, 123), 13.0, 0.0, TAU, 28, Color(UIKit.SUCCESS, 0.55), 2.0, true)
		draw_arc(Vector2(46, 123), 8.6, 2.3, 4.0, 12, Color(UIKit.HONEY, 0.92), 3.4, true)
		draw_circle(Vector2(42.2, 118.4), 3.0, Color(UIKit.WHITE, 0.55))

		# bandage plaster (rotated)
		draw_set_transform(Vector2(161, 121), -0.36, Vector2.ONE)
		_rr(Rect2(-27, -11, 54, 22), 9, UIKit.SURFACE, UIKit.LINE_STRONG, 2)
		_rr(Rect2(-10, -7, 20, 14), 5, UIKit.ROSE_SOFT, Color(UIKit.ROSE, 0.35), 1)
		for d in [Vector2(-19, -5), Vector2(-19, 5), Vector2(19, -5), Vector2(19, 5)]:
			draw_circle(d, 1.6, UIKit.LINE_STRONG)
		for d2 in [Vector2(-3.5, 0), Vector2(3.5, 0), Vector2(0, -3.2)]:
			draw_circle(d2, 1.2, Color(UIKit.ROSE, 0.55))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		# tiny sparkles
		_star(Vector2(154, 42), 8.0, Color(UIKit.HONEY, 0.95))
		_star(Vector2(52, 62), 5.5, Color(UIKit.ROSE, 0.70))
		_star(Vector2(176, 86), 4.5, Color(UIKit.MINT, 0.85))
		draw_circle(Vector2(40, 92), 2.4, Color(UIKit.SKY, 0.65))
		draw_circle(Vector2(166, 62), 2.0, Color(UIKit.ROSE, 0.55))

func setup(p_app: Node, p_payload: Dictionary = {}) -> void:
	app = p_app
	payload = p_payload
	name = "ErrorScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_built = true
	_resolve_mode()
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)
	_build()
	_focus_retry.call_deferred()

func _resolve_mode() -> void:
	var retry_raw := str(payload.get("retry_action", payload.get("retry", "home")))
	var kind := str(payload.get("kind", ""))
	_retry_action = retry_raw
	_save_state = retry_raw == "save" or kind == "save"
	_network_state = retry_raw == "network" or kind == "network"
	_missing = bool(payload.get("missing", false)) or retry_raw == "missing" or kind == "missing"

func _resolve_texts() -> Dictionary:
	var title := str(payload.get("title", "")).strip_edges()
	if title == "":
		title = Loc.t("error.title")
	var body := str(payload.get("body", "")).strip_edges()
	if body == "":
		if _network_state:
			body = Loc.t("error.network")
		elif _missing:
			body = Loc.t("error.missing")
		else:
			body = Loc.t("error.body")
	var callout := ""
	var mode := ""
	if _save_state:
		callout = str(payload.get("callout", Loc.t("error.save_body"))).strip_edges()
		mode = "save"
	elif _network_state:
		callout = str(payload.get("callout", Loc.t("rooms.offline_fallback"))).strip_edges()
		mode = "network"
	elif payload.has("callout") and str(payload["callout"]).strip_edges() != "":
		callout = str(payload["callout"]).strip_edges()
		mode = "info"
	return {"title": title, "body": body, "callout": callout, "mode": mode}

func _fs(base: float) -> int:
	var ts := clampf(float(Settings.get_value("text_scale", 1.0)), 0.85, 1.35)
	return int(round(maxf(13.0, base * ts)))

func _vp_size() -> Vector2:
	var vs := get_viewport_rect().size
	if vs.x <= 0.0:
		vs = Vector2(1920, 1080)
	return vs

func _panel_width(sw: float) -> float:
	return minf(clampf(sw * 0.55, 620.0, 820.0), sw - 48.0)

func _build() -> void:
	var vs := _vp_size()
	_panel_w = _panel_width(vs.x)

	_card_margin = MarginContainer.new()
	_card_margin.name = "CardCenter"
	_card_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card_margin.add_theme_constant_override("margin_left", 24)
	_card_margin.add_theme_constant_override("margin_right", 24)
	_card_margin.add_theme_constant_override("margin_top", 20)
	_card_margin.add_theme_constant_override("margin_bottom", 20)
	_card_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_card_margin)

	var center := CenterContainer.new()
	center.name = "Center"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_margin.add_child(center)

	_panel = UIKit.backdrop_panel({
		"bg": Color(UIKit.SURFACE, 0.98),
		"radius": 34,
		"pad": 0,
		"border": Color(UIKit.WHITE, 0.94),
		"border_w": 2,
		"shadow": true,
		"shadow_size": 34,
		"shadow_color": Color(0.20, 0.10, 0.06, 0.28),
	})
	_panel.name = "ErrorPanel"
	_panel.custom_minimum_size.x = _panel_w
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(_panel)

	var inner := MarginContainer.new()
	inner.name = "Inner"
	inner.add_theme_constant_override("margin_left", 34)
	inner.add_theme_constant_override("margin_right", 34)
	inner.add_theme_constant_override("margin_top", 22)
	inner.add_theme_constant_override("margin_bottom", 28)
	_panel.add_child(inner)

	var v := UIKit.vbox(0)
	v.name = "Content"
	inner.add_child(v)

	var art := ErrorArt.new()
	art.name = "ErrorArt"
	v.add_child(art)

	var eyebrow := UIKit.hbox(6)
	eyebrow.alignment = BoxContainer.ALIGNMENT_CENTER
	eyebrow.name = "Eyebrow"
	eyebrow.add_child(UIKit.icon("paw", 14, UIKit.ROSE_PRESS))
	eyebrow.add_child(UIKit.label(Loc.t("app.title").to_upper(), {"size": _fs(12), "weight": 700, "color": UIKit.ROSE_PRESS}))
	v.add_child(eyebrow)
	v.add_child(UIKit.spacer(1, 2))

	var texts := _resolve_texts()
	_title_label = UIKit.label(str(texts["title"]), {"font": "display", "size": _fs(36), "weight": 600, "color": UIKit.INK, "align": "center", "wrap": true, "line_spacing": 3})
	_title_label.name = "ErrorTitle"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_title_label)
	v.add_child(UIKit.spacer(1, 8))

	_body_label = UIKit.label(str(texts["body"]), {"size": _fs(18), "weight": 500, "color": UIKit.INK_SOFT, "align": "center", "wrap": true, "line_spacing": 5})
	_body_label.name = "ErrorBody"
	_body_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_body_label)

	# context callout (save-recovered note / honest offline fallback / explicit callout)
	_callout_panel = _build_callout(str(texts["callout"]), str(texts["mode"]))
	v.add_child(_callout_panel)

	v.add_child(UIKit.spacer(1, 20))
	var actions := UIKit.hbox(12)
	actions.name = "Actions"
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(actions)

	retry_button = UIKit.button(Loc.t("error.retry"), {"kind": "primary", "icon": "play", "size": "lg", "min_width": 204, "on_press": _on_retry})
	retry_button.name = "RetryButton"
	_scale_button_label(retry_button, 19)
	actions.add_child(retry_button)

	home_button = UIKit.button(Loc.t("error.home"), {"kind": "secondary", "icon": "home", "size": "lg", "min_width": 224, "on_press": _go_home})
	home_button.name = "HomeButton"
	_scale_button_label(home_button, 19)
	actions.add_child(home_button)

func _scale_button_label(b: Button, base_size: int) -> void:
	var content := b.get_node_or_null("Content")
	if content == null:
		return
	for ch in content.get_children():
		if ch is Label:
			(ch as Label).add_theme_font_size_override("font_size", _fs(float(base_size)))

func _build_callout(text: String, mode: String) -> PanelContainer:
	var bg := UIKit.HONEY_SOFT
	var border := Color(UIKit.HONEY, 0.42)
	var fg := UIKit.INK
	var icon_name := "globe"
	var icon_col := UIKit.HONEY_DARK
	if mode == "save":
		bg = UIKit.SUCCESS_SOFT
		border = Color(UIKit.SUCCESS, 0.38)
		fg = Color(UIKit.SUCCESS.darkened(0.32), 1.0)
		icon_name = "check_circle"
		icon_col = UIKit.SUCCESS
	elif mode == "info":
		bg = UIKit.SKY_SOFT
		border = Color(UIKit.SKY, 0.38)
		fg = Color(UIKit.SKY.darkened(0.42), 1.0)
		icon_name = "paw"
		icon_col = UIKit.SKY
	var p := UIKit.panel({"bg": bg, "radius": 18, "pad": 0, "border": border, "border_w": 1, "shadow": false})
	p.name = "ErrorCallout"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.visible = text != ""
	if text == "":
		return p
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	p.add_child(m)
	var h := UIKit.hbox(10)
	m.add_child(h)
	var ic := UIKit.icon(icon_name, 22, icon_col)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ic)
	_callout_label = UIKit.label(text, {"size": _fs(15), "weight": 600, "color": fg, "wrap": true, "line_spacing": 3})
	_callout_label.name = "CalloutLabel"
	_callout_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_callout_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_callout_label)
	return p

func _on_retry() -> void:
	if _retry_busy:
		return
	_retry_busy = true
	if retry_button != null and is_instance_valid(retry_button):
		retry_button.disabled = true
	AudioDir.play_ui("click")
	if app != null and is_instance_valid(app) and app.has_method("retry_last"):
		app.retry_last()
	if is_inside_tree():
		var timer := get_tree().create_timer(0.9)
		timer.timeout.connect(_end_retry_busy)

func _end_retry_busy() -> void:
	_retry_busy = false
	if retry_button != null and is_instance_valid(retry_button):
		retry_button.disabled = false

func _focus_retry() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if retry_button != null and is_instance_valid(retry_button) and not retry_button.disabled:
		retry_button.grab_focus()

func _go_home() -> void:
	if _leaving:
		return
	_leaving = true
	if app != null and is_instance_valid(app) and app.has_method("go_home"):
		app.go_home()

func _on_resized() -> void:
	queue_redraw()
	if _panel != null and is_instance_valid(_panel):
		var vs := get_viewport_rect().size
		if vs.x > 0.0:
			_panel_w = _panel_width(vs.x)
			_panel.custom_minimum_size.x = _panel_w

func _input(event: InputEvent) -> void:
	if not _built:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		if get_viewport() != null:
			get_viewport().set_input_as_handled()
		AudioDir.play_ui("back")
		_go_home()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_ENTER_TREE:
		queue_redraw()

# ---------------------------------------------------------------------------
# Painted warm backdrop: paper checker fading into soft colour pools and a
# faint paw trail. Keeps the error state cozy even if the 3D room never loaded.
# ---------------------------------------------------------------------------

func _ellipse(c: Vector2, rx: float, ry: float, rot: float, col: Color, n: int = 20) -> void:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	draw_colored_polygon(pts, col)

func _paw(c: Vector2, s: float, rot: float, col: Color) -> void:
	_ellipse(c + Vector2(0, 0.30 * s).rotated(rot), s * 0.46, s * 0.38, rot, col)
	for o in [Vector2(-0.52, -0.24), Vector2(-0.19, -0.56), Vector2(0.19, -0.56), Vector2(0.52, -0.24)]:
		_ellipse(c + (o * s).rotated(rot), s * 0.17, s * 0.22, rot, col)

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	draw_rect(Rect2(0, 0, w, h), UIKit.PAPER)
	var tile := clampf(minf(w, h) * 0.10, 68.0, 112.0)
	var cols := int(ceil(w / tile)) + 1
	var rows := int(ceil(h / tile)) + 1
	var tint := UIKit.SURFACE_ALT.lerp(UIKit.PAPER, 0.34)
	for ry in rows:
		for cx in cols:
			if (cx + ry) % 2 == 0:
				continue
			draw_rect(Rect2(cx * tile, ry * tile, tile + 1.0, tile + 1.0), tint)
	var r := minf(w, h)
	# soft colour pools in the corners
	draw_circle(Vector2(w * 0.12, h * 0.84), r * 0.32, Color(UIKit.ROSE_SOFT, 0.72))
	draw_circle(Vector2(w * 0.88, h * 0.16), r * 0.34, Color(UIKit.HONEY_SOFT, 0.90))
	draw_circle(Vector2(w * 0.92, h * 0.92), r * 0.22, Color(UIKit.MINT_SOFT, 0.72))
	# faint paw trail along the bottom-left & top-right corners
	for i in 4:
		var t := float(i) / 3.0
		_paw(Vector2(lerpf(w * 0.05, w * 0.19, t), lerpf(h * 0.93, h * 0.80, t)), 20.0 + 3.0 * float(i % 2), 0.42, Color(UIKit.ROSE, 0.17))
		_paw(Vector2(lerpf(w * 0.82, w * 0.95, t), lerpf(h * 0.07, h * 0.22, t)), 18.0 + 3.0 * float(i % 2), -0.42, Color(UIKit.ROSE, 0.14))
