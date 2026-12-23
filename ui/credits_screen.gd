extends Control
## Credits — a warm cream paper sheet over the dimmed home diorama.
## Original-team credit, tech stack, OFL typefaces, original-asset statement,
## reference-media note, thanks; version from Catalog.VERSION; EN/FR via Loc.

const MAX_PANEL_W := 1180.0

var app: Node
var _text_scale := 1.0
var _built := false
var _leaving := false
var _outer: MarginContainer
var _panel: PanelContainer
var _scroll: ScrollContainer
var _grid: GridContainer
var _panel_w := MAX_PANEL_W
var _back_button: Button
var _close_button: Button

func setup(p_app: Node, _payload: Dictionary = {}) -> void:
	app = p_app
	name = "CreditsScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_built = true
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)
	_build()
	_focus_back.call_deferred()

func _fs(base: float) -> int:
	return int(round(maxf(13.0, base * _text_scale)))

func _vp_size() -> Vector2:
	var vs := get_viewport_rect().size
	if vs.x <= 0.0:
		vs = Vector2(1920, 1080)
	return vs

func _gutter(sw: float) -> float:
	var target := minf(MAX_PANEL_W, sw - 48.0)
	return maxf(12.0, floorf((sw - target) * 0.5))

func _apply_margins(sw: float, sh: float) -> void:
	if _outer == null:
		return
	var g := int(_gutter(sw))
	_outer.add_theme_constant_override("margin_left", g)
	_outer.add_theme_constant_override("margin_right", g)
	var v := 28 if sh >= 900.0 else 16
	_outer.add_theme_constant_override("margin_top", v)
	_outer.add_theme_constant_override("margin_bottom", v)

func _build() -> void:
	_text_scale = clampf(float(Settings.get_value("text_scale", 1.0)), 0.85, 1.35)
	var vs := _vp_size()
	_panel_w = minf(MAX_PANEL_W, vs.x - _gutter(vs.x) * 2.0)

	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = Color(UIKit.OVERLAY_INK, 0.35)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(scrim)

	_outer = MarginContainer.new()
	_outer.name = "OuterMargin"
	_outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_outer)
	_apply_margins(vs.x, vs.y)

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
	_panel.name = "CreditsPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_outer.add_child(_panel)

	var inner := MarginContainer.new()
	inner.name = "Inner"
	inner.add_theme_constant_override("margin_left", 34)
	inner.add_theme_constant_override("margin_right", 34)
	inner.add_theme_constant_override("margin_top", 24)
	inner.add_theme_constant_override("margin_bottom", 18)
	_panel.add_child(inner)

	var page := UIKit.vbox(0)
	page.name = "Page"
	inner.add_child(page)
	page.add_child(_build_header())
	page.add_child(UIKit.spacer(1, 12))
	page.add_child(_build_scroll())
	page.add_child(UIKit.spacer(1, 10))
	page.add_child(_build_footer())

func _build_header() -> Control:
	var header := UIKit.hbox(16)
	header.name = "Header"
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(UIKit.badge("paw", UIKit.ROSE, UIKit.WHITE, 60))
	var titles := UIKit.vbox(1)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var eyebrow := UIKit.hbox(6)
	eyebrow.add_child(UIKit.icon("sparkle", 14, UIKit.ROSE_PRESS))
	eyebrow.add_child(UIKit.label(Loc.t("app.title").to_upper(), {"size": _fs(12), "weight": 700, "color": UIKit.ROSE_PRESS}))
	titles.add_child(eyebrow)
	var title := UIKit.label(Loc.t("credits.title"), {"font": "display", "size": _fs(42), "weight": 600, "color": UIKit.INK})
	title.name = "PageTitle"
	titles.add_child(title)
	titles.add_child(UIKit.label(Loc.t("credits.subtitle"), {"size": _fs(16), "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "line_spacing": 3}))
	header.add_child(titles)
	_close_button = _btn("", {"kind": "secondary", "icon": "close", "size": "md", "icon_only": true, "min_width": 52, "on_press": _go_home, "tooltip": Loc.t("common.back")})
	_close_button.name = "CloseButton"
	_close_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	header.add_child(_close_button)
	return header

func _btn(text: String, opts: Dictionary = {}) -> Button:
	var o := opts.duplicate()
	if bool(o.get("icon_only", false)):
		# UIKit.icon_button builds an icon-only pill around the same button factory.
		var b := UIKit.icon_button(str(o.get("icon", "close")), o)
		_scale_button_label(b, 18)
		return b
	o.erase("icon_only")
	var b := UIKit.button(text, o)
	_scale_button_label(b, int(o.get("label_size", 18)))
	return b

func _scale_button_label(b: Button, base_size: int) -> void:
	var content := b.get_node_or_null("Content")
	if content == null:
		return
	for ch in content.get_children():
		if ch is Label:
			(ch as Label).add_theme_font_size_override("font_size", _fs(float(base_size)))

func _build_scroll() -> Control:
	_scroll = ScrollContainer.new()
	_scroll.name = "CreditsScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.follow_focus = true
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(0, 160)
	_scroll.add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	var m := MarginContainer.new()
	m.name = "ScrollMargin"
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_left", 2)
	m.add_theme_constant_override("margin_right", 14)
	m.add_theme_constant_override("margin_top", 2)
	m.add_theme_constant_override("margin_bottom", 8)
	_scroll.add_child(m)

	var content := UIKit.vbox(14)
	content.name = "Content"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(content)

	content.add_child(_build_team_card())
	_grid = GridContainer.new()
	_grid.name = "FactGrid"
	_grid.columns = 2 if _panel_w >= 980.0 else 1
	_grid.add_theme_constant_override("h_separation", 14)
	_grid.add_theme_constant_override("v_separation", 14)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(_grid)
	_grid.add_child(_info_card("TechCard", "controller", UIKit.SKY_SOFT, UIKit.SKY, Loc.t("credits.tech")))
	_grid.add_child(_info_card("FontsCard", "star", UIKit.HONEY_SOFT, UIKit.HONEY_DARK, Loc.t("credits.fonts")))
	_grid.add_child(_info_card("AssetsCard", "heart", UIKit.MINT_SOFT, UIKit.SUCCESS, Loc.t("credits.assets")))
	_grid.add_child(_info_card("ReferenceCard", "eye", UIKit.SURFACE_ALT, UIKit.INK_SOFT, Loc.t("credits.reference")))
	content.add_child(_build_thanks())
	return _scroll

func _build_team_card() -> PanelContainer:
	var p := UIKit.panel({
		"bg": UIKit.ROSE_SOFT.lerp(UIKit.SURFACE, 0.45),
		"radius": 24,
		"pad": 0,
		"border": Color(UIKit.ROSE, 0.28),
		"border_w": 1,
		"shadow": false,
	})
	p.name = "TeamCard"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 24)
	m.add_theme_constant_override("margin_right", 24)
	m.add_theme_constant_override("margin_top", 20)
	m.add_theme_constant_override("margin_bottom", 20)
	p.add_child(m)
	var h := UIKit.hbox(18)
	m.add_child(h)
	var badge := UIKit.badge("paw", UIKit.ROSE, UIKit.WHITE, 64)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(badge)
	var v := UIKit.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var kicker := UIKit.label(Loc.t("credits.original").to_upper(), {"size": _fs(12), "weight": 700, "color": UIKit.ROSE_PRESS})
	v.add_child(kicker)
	var heading := UIKit.label(Loc.t("credits.design"), {"font": "display", "size": _fs(26), "weight": 600, "color": UIKit.INK, "wrap": true, "line_spacing": 3})
	heading.name = "TeamHeading"
	v.add_child(heading)
	h.add_child(v)
	return p

func _info_card(card_name: String, icon_name: String, badge_bg: Color, badge_fg: Color, text: String) -> PanelContainer:
	var p := UIKit.panel({
		"bg": UIKit.SURFACE,
		"radius": 20,
		"pad": 0,
		"border": UIKit.LINE,
		"border_w": 1,
		"shadow": false,
	})
	p.name = card_name
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	p.add_child(m)
	var h := UIKit.hbox(12)
	m.add_child(h)
	var badge := UIKit.badge(icon_name, badge_bg, badge_fg, 38)
	badge.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(badge)
	var l := UIKit.label(text, {"size": _fs(16), "weight": 600, "color": UIKit.INK, "wrap": true, "line_spacing": 4})
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	return p

func _build_thanks() -> PanelContainer:
	var p := UIKit.panel({
		"bg": UIKit.HONEY_SOFT,
		"radius": 22,
		"pad": 0,
		"border": Color(UIKit.HONEY, 0.42),
		"border_w": 1,
		"shadow": false,
	})
	p.name = "ThanksBand"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_right", 22)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	p.add_child(m)
	var h := UIKit.hbox(10)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	m.add_child(h)
	var ic := UIKit.icon("heart", 22, UIKit.ROSE)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ic)
	var l := UIKit.label(Loc.t("credits.thanks"), {"font": "display", "size": _fs(20), "weight": 600, "color": UIKit.INK, "wrap": true, "align": "center", "line_spacing": 2})
	l.name = "ThanksLabel"
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	return p

func _build_footer() -> Control:
	var footer := UIKit.hbox(14)
	footer.name = "Footer"
	footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ver := UIKit.chip(Loc.t("footer.version", {"version": Catalog.VERSION}), {"icon": "globe", "bg": UIKit.SURFACE_ALT, "fg": UIKit.INK_SOFT, "size": _fs(13), "border": UIKit.LINE, "border_w": 1})
	ver.name = "VersionChip"
	ver.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(ver)
	footer.add_child(UIKit.spacer(1, 0))
	_back_button = _btn(Loc.t("settings.back"), {"kind": "primary", "icon": "home", "size": "lg", "on_press": _go_home, "label_size": 20})
	_back_button.name = "BackButton"
	footer.add_child(_back_button)
	return footer

func _focus_back() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if _back_button != null and is_instance_valid(_back_button):
		_back_button.grab_focus()

func _on_resized() -> void:
	if not _built or not is_inside_tree():
		return
	var vs := get_viewport_rect().size
	if vs.x <= 0.0:
		return
	_apply_margins(vs.x, vs.y)
	if _grid != null and is_instance_valid(_grid):
		var cols := 2 if minf(MAX_PANEL_W, vs.x - _gutter(vs.x) * 2.0) >= 980.0 else 1
		_grid.columns = cols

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
		AudioDir.play_ui("back")
		_go_home()
