extends Control
## Home: live toy-cupboard diorama on the right, cream paper navigation panel on the left.
## One clear primary action (Climb the Tower), Continue / Larry Chase next, secondary
## destinations in a compact 2-column nav grid. First-run onboarding overlays once.

var app: Node
var onboarding_open := false
var _onboard_root: Control

func setup(p_app: Node, _payload: Dictionary = {}) -> void:
	app = p_app
	name = "HomeScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	if not bool(Save.data.get("seen_onboarding", false)):
		_show_onboarding()
	else:
		UIKit.focus_first(get_tree(), self)

func _ts() -> float:
	return clampf(float(Settings.get_value("text_scale", 1.0)), 0.85, 1.35)

func _build() -> void:
	var sw := get_viewport_rect().size.x
	var panel_w := clampf(sw * 0.29, 460.0, 560.0)
	# soft gradient scrim behind the panel edge for readability
	var grad := TextureRect.new()
	var gt := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.23, 0.14, 0.1, 0.28))
	g.set_color(1, Color(0.23, 0.14, 0.1, 0.0))
	gt.gradient = g
	gt.fill_from = Vector2(0, 0.5)
	gt.fill_to = Vector2(1, 0.5)
	gt.width = 900
	gt.height = 8
	grad.texture = gt
	grad.stretch_mode = TextureRect.STRETCH_SCALE
	grad.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	grad.offset_right = panel_w + 360
	grad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(grad)

	var panel := UIKit.backdrop_panel({"pad": 0, "radius": 32, "shadow_size": 30})
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_left = 48
	panel.offset_top = 40
	panel.offset_bottom = -40
	panel.offset_right = 48 + panel_w
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 30)
	margin.add_theme_constant_override("margin_bottom", 26)
	panel.add_child(margin)
	var root := UIKit.vbox(0)
	margin.add_child(root)

	# brand row
	var brand := UIKit.hbox(14)
	brand.add_child(UIKit.badge("paw", UIKit.ROSE, UIKit.WHITE, 58))
	var bt := UIKit.vbox(0)
	bt.add_child(UIKit.label(Loc.t("app.title"), {"font": "display", "size": int(48 * _ts()), "weight": 600, "color": UIKit.INK}))
	bt.add_child(UIKit.label("A TINY CAT · GIANT TOYS · COZY CLIMBS", {"size": 12, "weight": 700, "color": UIKit.ROSE, "uppercase": true}))
	brand.add_child(bt)
	root.add_child(brand)
	root.add_child(UIKit.spacer(0, 14))
	root.add_child(UIKit.label(Loc.t("app.subtitle"), {"size": int(19 * _ts()), "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "width": panel_w - 72, "line_spacing": 3}))
	root.add_child(UIKit.spacer(0, 16))

	# player stats chips
	var stats := UIKit.hbox(8)
	stats.add_child(UIKit.coin_chip(int(Save.data.get("coins", 0))))
	var owned := 0
	for c in Catalog.all_playable_cats():
		if Save.owns_cat(str(c["id"])):
			owned += 1
	stats.add_child(UIKit.chip(Loc.t("home.cats_owned", {"n": owned}), {"icon": "cat", "bg": UIKit.ROSE_SOFT, "fg": Color("#9B2F4C"), "size": 13, "border": Color("#F4C4D2"), "border_w": 1}))
	var best := int(Save.data.get("stats", {}).get("best_section", 0))
	var pct := int(round(float(best) / float(max(1, Catalog.total_sections())) * 100.0))
	stats.add_child(UIKit.chip(Loc.t("home.progress", {"pct": pct}), {"icon": "star", "bg": UIKit.MINT_SOFT, "fg": Color("#1E6E60"), "size": 13, "border": Color("#BFE8E0"), "border_w": 1}))
	root.add_child(stats)
	root.add_child(UIKit.spacer(0, 18))

	# primary action: Play or Continue
	var has_continue := Save.has_continue() and bool(Save.data.get("checkpoint", {}).get("valid", false))
	if has_continue:
		var cp: Dictionary = Save.continue_target()
		var sec: Dictionary = Catalog.SECTIONS[clampi(int(cp.get("section_index", 0)), 0, Catalog.total_sections() - 1)]
		var theme_nm := Loc.t("theme." + str(sec.get("theme", "toy-cupboard")))
		var sec_nm := Loc.pick(str(sec.get("name", "")), str(sec.get("name_fr", sec.get("name", ""))))
		var cont_btn := UIKit.button(Loc.t("home.continue"), {"kind": "primary", "icon": "play", "size": "xl", "full_width": true, "on_press": func(): app.continue_run()})
		root.add_child(cont_btn)
		root.add_child(UIKit.spacer(0, 6))
		var detail := UIKit.hbox(8)
		detail.add_child(UIKit.icon("paw", 15, UIKit.MINT))
		detail.add_child(UIKit.label(Loc.t("home.continue_detail", {"theme": theme_nm, "section": sec_nm}), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT}))
		root.add_child(detail)
		root.add_child(UIKit.spacer(0, 10))
		root.add_child(UIKit.button(Loc.t("home.play"), {"kind": "secondary", "icon": "sparkle", "size": "lg", "full_width": true, "on_press": func(): app.start_run("chase")}))
	else:
		root.add_child(UIKit.button(Loc.t("home.play"), {"kind": "primary", "icon": "play", "size": "xl", "full_width": true, "on_press": func(): app.start_run("chase")}))
		root.add_child(UIKit.spacer(0, 5))
		root.add_child(UIKit.label(Loc.t("home.fresh"), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT}))
	root.add_child(UIKit.spacer(0, 12))
	# One endless climb: lava rises behind you; safe pads push it back and checkpoint.
	var hint_card := UIKit.panel({"bg": UIKit.HONEY_SOFT, "border": Color("#F0D79B"), "border_w": 1, "radius": 18, "pad": 12, "shadow": false})
	var hint_row := UIKit.hbox(10)
	hint_card.add_child(hint_row)
	hint_row.add_child(UIKit.badge("chase", Color("#FFE39A"), Color("#7A5414"), 38))
	var hint_text := UIKit.label(Loc.t("mode.chase_desc"), {"size": 13, "weight": 600, "color": Color("#5A3B0C"), "wrap": true, "width": panel_w - 150, "line_spacing": 2})
	hint_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint_row.add_child(hint_text)
	root.add_child(hint_card)
	root.add_child(UIKit.spacer(0, 12))

	# secondary navigation 2-column grid
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	root.add_child(grid)
	var nav := [
		["home.roster", "cat", func(): app.show_screen("cat-select")],
		["home.wardrobe", "hanger", func(): app.show_screen("wardrobe")],
		["home.lounges", "heart", func(): app.show_screen("lounges")],
		["home.rooms", "controller", func(): app.show_screen("rooms")],
		["home.settings", "settings", func(): app.show_screen("settings")],
		["home.credits", "star", func(): app.show_screen("credits")],
	]
	for n in nav:
		var b := UIKit.button(Loc.t(n[0]), {"kind": "secondary", "icon": n[1], "size": "md", "on_press": n[2], "full_width": true, "align": "left"})
		b.custom_minimum_size.x = (panel_w - 72 - 8) * 0.5
		grid.add_child(b)
	root.add_child(UIKit.spacer(1, 0))
	root.add_child(UIKit.spacer(0, 10))
	# footer
	var foot := UIKit.hbox(8)
	foot.add_child(UIKit.icon("globe", 14, UIKit.INK_FAINT))
	foot.add_child(UIKit.label(Loc.t("home.footer"), {"size": 12, "weight": 600, "color": UIKit.INK_FAINT}))
	foot.add_child(UIKit.spacer(1, 0))
	foot.add_child(UIKit.chip("v" + Catalog.VERSION + " · " + Loc.t("home.offline"), {"bg": UIKit.SURFACE_ALT, "fg": UIKit.INK_SOFT, "size": 11}))
	root.add_child(foot)

	# top-right coin chip on the diorama
	var tr := UIKit.hbox(8)
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr.offset_right = -48
	tr.offset_top = 40
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.add_child(UIKit.coin_chip(int(Save.data.get("coins", 0)), {"bg": Color("#FFF8EEF2"), "border": Color("#EBD9C5")}))
	add_child(tr)
	# featured cat name card bottom-right
	var feat: String = str(Save.data.get("equipped", {}).get("cat", "tigrou"))
	var cdef := Catalog.cat(feat)
	if not cdef.is_empty():
		var card := UIKit.panel({"bg": Color("#FFF8EEF0"), "radius": 20, "pad": 14, "border": Color("#FFF1E0"), "border_w": 1, "shadow": true, "shadow_size": 18})
		card.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		card.grow_vertical = Control.GROW_DIRECTION_BEGIN
		card.offset_right = -48
		card.offset_bottom = -40
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ch := UIKit.hbox(10)
		ch.add_child(UIKit.badge("cat", UIKit.team_accent(feat), UIKit.WHITE, 42))
		var cv := UIKit.vbox(0)
		cv.add_child(UIKit.label(str(cdef.get("name", "")), {"font": "display", "size": 22, "weight": 600, "color": UIKit.INK}))
		cv.add_child(UIKit.label(Loc.content_sub(cdef), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT}))
		ch.add_child(cv)
		card.add_child(ch)
		add_child(card)

func _show_onboarding() -> void:
	if onboarding_open:
		return
	onboarding_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_onboard_root = Control.new()
	_onboard_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_onboard_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_onboard_root)
	var scrim := ColorRect.new()
	scrim.color = Color(UIKit.OVERLAY_INK.r, UIKit.OVERLAY_INK.g, UIKit.OVERLAY_INK.b, 0.58)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_onboard_root.add_child(scrim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_onboard_root.add_child(center)
	var panel := UIKit.backdrop_panel({"pad": 36, "radius": 32, "shadow_size": 34})
	panel.custom_minimum_size = Vector2(820, 0)
	center.add_child(panel)
	var root := UIKit.vbox(16)
	panel.add_child(root)
	var top := UIKit.hbox(14)
	top.add_child(UIKit.badge("paw", UIKit.ROSE, UIKit.WHITE, 62))
	var tv := UIKit.vbox(2)
	tv.add_child(UIKit.label(Loc.t("onboarding.title"), {"font": "display", "size": 38, "weight": 600, "color": UIKit.INK}))
	tv.add_child(UIKit.label(Loc.t("app.subtitle"), {"size": 16, "weight": 600, "color": UIKit.INK_SOFT}))
	top.add_child(tv)
	root.add_child(top)
	root.add_child(UIKit.label(Loc.t("onboarding.body"), {"size": 18, "weight": 500, "color": UIKit.INK, "wrap": true, "width": 740, "line_spacing": 5}))
	var tips := UIKit.vbox(8)
	for t in [["play", "onboarding.tip1"], ["heart", "onboarding.tip2"], ["chase", "onboarding.tip3"]]:
		var h := UIKit.hbox(10)
		h.add_child(UIKit.badge(t[0], UIKit.HONEY_SOFT, UIKit.HONEY_DARK, 36))
		var lb := UIKit.label(Loc.t(t[1]), {"size": 16, "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "width": 670, "line_spacing": 3})
		lb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(lb)
		tips.add_child(h)
	root.add_child(tips)
	root.add_child(UIKit.spacer(0, 4))
	var row := UIKit.hbox(12)
	row.add_child(UIKit.button(Loc.t("onboarding.start"), {"kind": "primary", "icon": "play", "size": "lg", "full_width": true, "on_press": func():
		_close_onboarding()
		app.start_run("chase")}))
	row.add_child(UIKit.button(Loc.t("onboarding.skip"), {"kind": "ghost", "size": "lg", "full_width": true, "on_press": func(): _close_onboarding(); UIKit.focus_first(get_tree(), self)}))
	root.add_child(row)
	_onboard_root.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_onboard_root, "modulate:a", 1.0, 0.22)
	UIKit.focus_first(get_tree(), panel)

func _close_onboarding() -> void:
	Save.note_seen_onboarding()
	onboarding_open = false
	if _onboard_root != null and is_instance_valid(_onboard_root):
		_onboard_root.queue_free()
		_onboard_root = null

func dismiss_onboarding_for_qa() -> void:
	if onboarding_open:
		_close_onboarding()
