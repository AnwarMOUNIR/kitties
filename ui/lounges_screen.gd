extends Control
## Lounges — pick one of the four cozy social rooms. A cream header bar (back, title,
## where-shall-we-curl-up line, live local-pals chip) plus a responsive 2×2 grid of
## cards over the dimmed home diorama. Each card carries a large lounge-accent header
## with its original icon badge, localized name + subtitle, real feature chips and a
## single rose Visit action. Back / Esc / B returns home.

const MAX_CONTENT_W := 1540.0
const WIDE_BREAKPOINT := 1360.0

const LOUNGE_ICONS := {
	"warm-laundry": "heart",
	"rooftop-cafe": "biscuit",
	"aquarium": "fish",
	"piano-den": "music",
}
const LOUNGE_FEATURES := {
	"warm-laundry": ["seats", "treats", "photo", "mirror", "music"],
	"rooftop-cafe": ["seats", "treats", "photo", "mirror", "music"],
	"aquarium": ["seats", "treats", "photo", "mirror", "music"],
	"piano-den": ["seats", "treats", "photo", "mirror", "piano"],
}
const FEATURE_ICONS := {
	"seats": "paw",
	"treats": "treat",
	"photo": "camera",
	"mirror": "hanger",
	"music": "music",
	"piano": "music",
}

## Large accent-coloured card header painted behind the badge + title block.
class AccentHeader extends MarginContainer:
	var accent := UIKit.ROSE
	var deep := UIKit.INK

	func _init() -> void:
		add_theme_constant_override("margin_left", 22)
		add_theme_constant_override("margin_right", 22)
		add_theme_constant_override("margin_top", 18)
		add_theme_constant_override("margin_bottom", 18)
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 0.0 or h <= 0.0:
			return
		var bg := accent.lerp(UIKit.SURFACE, 0.40)
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.corner_radius_top_left = 26
		sb.corner_radius_top_right = 26
		sb.corner_radius_bottom_left = 0
		sb.corner_radius_bottom_right = 0
		sb.anti_aliasing = true
		sb.corner_detail = 10
		draw_style_box(sb, Rect2(0, 0, w, h))
		# soft checker wash in the deep accent tone on the right-hand side
		var tile := 44.0
		var cols := 5
		var x0 := w - tile * float(cols)
		var rows := int(ceil(h / tile)) + 1
		for ry in rows:
			for cx in cols:
				if (cx + ry) % 2 == 0:
					continue
				var x := x0 + float(cx) * tile
				if x + tile <= 0.0:
					continue
				var rx := maxf(x, 0.0)
				draw_rect(Rect2(rx, float(ry) * tile, x + tile - rx, tile), Color(deep, 0.055))
		# soft light bloom top-right
		draw_circle(Vector2(w - 30.0, 4.0), 74.0, Color(UIKit.SURFACE, 0.26))
		# hairline where the accent header meets the paper body
		draw_rect(Rect2(0, h - 1.5, w, 1.5), Color(deep, 0.18))

var app: Node
var _built := false
var _leaving := false
var _text_scale := 1.0
var _pals := 1
var _gutter := 24.0
var _page_margin: MarginContainer
var _scroll: ScrollContainer
var _grid: GridContainer
var _top_bar: PanelContainer
var _focus_targets: Dictionary = {}
var _visit_buttons: Array[Button] = []
var _rebuild_queued := false
var _pending_focus := ""
var _pending_scroll := -1

func setup(p_app: Node, _payload: Dictionary = {}) -> void:
	app = p_app
	name = "LoungesScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_built = true
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)
	if not Settings.language_changed.is_connected(_on_language_changed):
		Settings.language_changed.connect(_on_language_changed)
	_build()
	_focus_initial.call_deferred()

func _fs(base: float) -> int:
	return int(round(maxf(13.0, base * _text_scale)))

func _vp_size() -> Vector2:
	var vs := get_viewport_rect().size
	if vs.x <= 0.0:
		vs = Vector2(1920, 1080)
	return vs

func _gutter_for(sw: float) -> float:
	var side := 20.0 if sw < 1200.0 else 40.0
	var target := minf(MAX_CONTENT_W, sw - side * 2.0)
	return maxf(12.0, floorf((sw - target) * 0.5))

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _build() -> void:
	_text_scale = clampf(float(Settings.get_value("text_scale", 1.0)), 0.85, 1.35)
	_leaving = false
	_focus_targets.clear()
	_visit_buttons.clear()
	_rebuild_queued = false
	_pending_focus = ""
	_pending_scroll = -1
	_pals = clampi(int(Game.local_pals) + 1, 1, 4)
	var vs := _vp_size()

	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = Color(UIKit.OVERLAY_INK, 0.35)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(scrim)

	_page_margin = MarginContainer.new()
	_page_margin.name = "PageMargin"
	_page_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_page_margin)
	_apply_page_margins(vs.x, vs.y)

	var page := UIKit.vbox(14)
	page.name = "Page"
	_page_margin.add_child(page)

	page.add_child(_build_top_bar())

	_scroll = ScrollContainer.new()
	_scroll.name = "LoungesScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.follow_focus = true
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	page.add_child(_scroll)

	var sm := MarginContainer.new()
	sm.name = "ScrollMargin"
	sm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sm.add_theme_constant_override("margin_left", 4)
	sm.add_theme_constant_override("margin_right", 14)
	sm.add_theme_constant_override("margin_top", 2)
	sm.add_theme_constant_override("margin_bottom", 14)
	_scroll.add_child(sm)

	_grid = GridContainer.new()
	_grid.name = "LoungeGrid"
	_grid.columns = 2 if vs.x >= WIDE_BREAKPOINT else 1
	_grid.add_theme_constant_override("h_separation", 18)
	_grid.add_theme_constant_override("v_separation", 18)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sm.add_child(_grid)

	for i in Catalog.LOUNGES.size():
		var lounge: Dictionary = Catalog.LOUNGES[i]
		_grid.add_child(_make_card(lounge, i))

func _apply_page_margins(sw: float, sh: float) -> void:
	if _page_margin == null:
		return
	_gutter = _gutter_for(sw)
	_page_margin.add_theme_constant_override("margin_left", int(_gutter))
	_page_margin.add_theme_constant_override("margin_right", int(_gutter))
	_page_margin.add_theme_constant_override("margin_top", 22 if sh >= 760.0 else 14)
	_page_margin.add_theme_constant_override("margin_bottom", 18 if sh >= 760.0 else 12)

func _scale_button_label(b: Button, base_size: int) -> void:
	var content := b.get_node_or_null("Content")
	if content == null:
		return
	for ch in content.get_children():
		if ch is Label:
			(ch as Label).add_theme_font_size_override("font_size", _fs(float(base_size)))

func _build_top_bar() -> PanelContainer:
	_top_bar = UIKit.backdrop_panel({"pad": 0, "radius": 26, "shadow_size": 24})
	_top_bar.name = "TopBar"
	_top_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	var m := MarginContainer.new()
	m.name = "BarInner"
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 20)
	m.add_theme_constant_override("margin_top", 14)
	m.add_theme_constant_override("margin_bottom", 14)
	_top_bar.add_child(m)
	var row := UIKit.hbox(14)
	row.name = "BarRow"
	m.add_child(row)

	var back := UIKit.button(Loc.t("settings.back"), {"kind": "secondary", "icon": "back", "size": "md", "on_press": _go_home})
	back.name = "BackButton"
	_scale_button_label(back, 17)
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_focus_targets["BackButton"] = back
	row.add_child(back)

	var titles := UIKit.vbox(0)
	titles.name = "Titles"
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var title := UIKit.label(Loc.t("lounge.title"), {"font": "display", "size": _fs(38), "weight": 600, "color": UIKit.INK})
	title.name = "PageTitle"
	titles.add_child(title)
	var sub := UIKit.label(Loc.t("lounge.choose"), {"size": _fs(16), "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "line_spacing": 2})
	sub.name = "PageSubtitle"
	titles.add_child(sub)
	row.add_child(titles)

	var pals_chip := UIKit.chip(Loc.t("lounge.local_coop", {"n": _pals}), {"icon": "controller", "bg": UIKit.SURFACE_ALT, "fg": UIKit.INK_SOFT, "size": _fs(13), "border": UIKit.LINE, "border_w": 1})
	pals_chip.name = "PalsChip"
	pals_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pals_chip)
	return _top_bar

func _icon_for(id: String) -> String:
	return str(LOUNGE_ICONS.get(id, "paw"))

func _make_card(lounge: Dictionary, idx: int) -> PanelContainer:
	var lid := str(lounge.get("id", "lounge-%d" % idx))
	var accent := Color(str(lounge.get("accent", ""))) if str(lounge.get("accent", "")) != "" else UIKit.ROSE
	var deep := accent.lerp(UIKit.INK, 0.76)
	var icon_name := _icon_for(lid)
	var display_name := Loc.content_name(lounge)
	var subtitle := Loc.content_sub(lounge)

	var card := UIKit.panel({
		"bg": UIKit.SURFACE,
		"radius": 26,
		"pad": 0,
		"border": UIKit.LINE,
		"border_w": 1,
		"shadow": true,
		"shadow_size": 24,
		"shadow_color": Color(0.22, 0.11, 0.06, 0.22),
	})
	card.name = "Card_" + lid
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.set_meta("lounge_id", lid)

	var v := UIKit.vbox(0)
	v.name = "CardBody"
	card.add_child(v)

	# --- large accent header (drawn) + icon badge, name, subtitle, faint watermark ---
	var header := AccentHeader.new()
	header.name = "Header_" + lid
	header.accent = accent
	header.deep = deep
	v.add_child(header)
	var hrow := UIKit.hbox(16)
	hrow.name = "HeaderRow"
	header.add_child(hrow)
	var badge := UIKit.badge(icon_name, Color(UIKit.SURFACE, 0.96), deep, 76)
	badge.name = "Badge_" + lid
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hrow.add_child(badge)
	var tv := UIKit.vbox(2)
	tv.name = "Names"
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var name_lbl := UIKit.label(display_name, {"font": "display", "size": _fs(30), "weight": 600, "color": deep, "wrap": true, "line_spacing": 2})
	name_lbl.name = "Name_" + lid
	tv.add_child(name_lbl)
	var sub_lbl := UIKit.label(subtitle, {"size": _fs(15), "weight": 600, "color": deep, "wrap": true, "line_spacing": 3})
	sub_lbl.name = "Subtitle_" + lid
	tv.add_child(sub_lbl)
	hrow.add_child(tv)
	var mark := UIKit.icon(icon_name, 90, Color(deep, 0.24))
	mark.name = "Mark_" + lid
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.size_flags_horizontal = Control.SIZE_SHRINK_END
	hrow.add_child(mark)

	# --- cream body: real feature chips + one rose Visit action ---
	var bm := MarginContainer.new()
	bm.name = "BodyMargin"
	bm.add_theme_constant_override("margin_left", 22)
	bm.add_theme_constant_override("margin_right", 22)
	bm.add_theme_constant_override("margin_top", 16)
	bm.add_theme_constant_override("margin_bottom", 20)
	v.add_child(bm)
	var bv := UIKit.vbox(14)
	bv.name = "BodyContent"
	bv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bm.add_child(bv)

	var chips := HFlowContainer.new()
	chips.name = "Chips_" + lid
	chips.add_theme_constant_override("h_separation", 8)
	chips.add_theme_constant_override("v_separation", 8)
	chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bv.add_child(chips)
	var feats: Array = LOUNGE_FEATURES.get(lid, ["seats", "treats", "photo"])
	for feat in feats:
		var fkey := str(feat)
		var chip := UIKit.chip(Loc.t("lounge.feature." + fkey), {
			"icon": str(FEATURE_ICONS.get(fkey, "paw")),
			"bg": accent.lerp(UIKit.PAPER, 0.72),
			"fg": deep,
			"size": _fs(13),
		})
		chip.name = "Chip_%s_%s" % [lid, fkey]
		chips.add_child(chip)

	var visit := UIKit.button(Loc.t("lounge.enter", {"name": display_name}), {
		"kind": "primary",
		"icon": "paw",
		"size": "lg",
		"full_width": true,
		"on_press": func(): _visit(lid),
	})
	visit.name = "Visit_" + lid
	visit.set_meta("lounge_id", lid)
	_scale_button_label(visit, 20)
	bv.add_child(visit)
	_visit_buttons.append(visit)
	_focus_targets["Visit_" + lid] = visit
	return card

# ---------------------------------------------------------------------------
# Actions / focus / rebuilds
# ---------------------------------------------------------------------------

func _visit(lid: String) -> void:
	if _leaving:
		return
	if app == null or not is_instance_valid(app) or not app.has_method("enter_lounge"):
		return
	_leaving = true
	app.enter_lounge(lid, false)

func _go_home() -> void:
	if _leaving:
		return
	_leaving = true
	if app != null and is_instance_valid(app) and app.has_method("go_home"):
		app.go_home()

func _focus_initial() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var target: Button = null
	if _visit_buttons.size() > 0 and is_instance_valid(_visit_buttons[0]):
		target = _visit_buttons[0]
	elif _focus_targets.has("BackButton") and is_instance_valid(_focus_targets["BackButton"]):
		target = _focus_targets["BackButton"]
	if target != null and target.is_inside_tree():
		target.grab_focus()

func _current_focus_key() -> String:
	for k in _focus_targets.keys():
		var c = _focus_targets[k]
		if c != null and is_instance_valid(c) and c.has_focus():
			return str(k)
	return ""

func _on_language_changed(_lang: String) -> void:
	if not _built or not is_inside_tree() or _rebuild_queued:
		return
	_pending_focus = _current_focus_key()
	_pending_scroll = _scroll.scroll_vertical if _scroll != null and is_instance_valid(_scroll) else 0
	_rebuild_queued = true
	_do_rebuild.call_deferred()

func _teardown() -> void:
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	_focus_targets.clear()
	_visit_buttons.clear()
	_scroll = null
	_grid = null
	_page_margin = null
	_top_bar = null
	_rebuild_queued = false

func _do_rebuild() -> void:
	_rebuild_queued = false
	if not is_inside_tree():
		return
	var fk := _pending_focus
	var sc := _pending_scroll
	_pending_focus = ""
	_pending_scroll = -1
	_teardown()
	_build()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if _scroll != null and is_instance_valid(_scroll) and sc >= 0:
		_scroll.scroll_vertical = sc
	if fk != "" and _focus_targets.has(fk):
		var t = _focus_targets[fk]
		if t != null and is_instance_valid(t) and t.is_inside_tree():
			t.grab_focus()
			return
	_focus_initial()

func _on_resized() -> void:
	if not _built or not is_inside_tree():
		return
	var vs := get_viewport_rect().size
	if vs.x <= 0.0:
		return
	_apply_page_margins(vs.x, vs.y)
	if _grid != null and is_instance_valid(_grid):
		_grid.columns = 2 if vs.x >= WIDE_BREAKPOINT else 1

func _input(event: InputEvent) -> void:
	if not _built:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		if get_viewport() != null:
			get_viewport().set_input_as_handled()
		AudioDir.play_ui("back")
		_go_home()
