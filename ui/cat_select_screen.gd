extends Control
## Cat Select: roster on the left, live 3D studio cat in the centre, details + actions right.

var app: Node
var stage: MenuStage
var selected_id := "tigrou"
var show_back := false
var roster_buttons: Dictionary = {}
var detail_box: VBoxContainer
var center_hint: Label

func setup(p_app: Node, payload: Dictionary = {}) -> void:
	app = p_app
	name = "CatSelectScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	selected_id = str(payload.get("cat", Save.data.get("equipped", {}).get("cat", "tigrou")))
	if not Catalog.CAT_BY_ID.has(selected_id):
		selected_id = "tigrou"
	stage = app.get_menu_stage()
	_build()
	_select(selected_id, true)
	if roster_buttons.has(selected_id):
		roster_buttons[selected_id].call_deferred("grab_focus")

func _ts() -> float:
	return clampf(float(Settings.get_value("text_scale", 1.0)), 0.85, 1.35)

func _build() -> void:
	# top bar
	var top := UIKit.hbox(12)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 44
	top.offset_right = -44
	top.offset_top = 30
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	top.add_child(UIKit.button(Loc.t("common.back"), {"kind": "secondary", "icon": "back", "size": "md", "on_press": func(): app.go_home()}))
	top.add_child(UIKit.spacer(4, 0))
	var title_panel := UIKit.backdrop_panel({"pad": 0, "radius": 22, "shadow_size": 18})
	top.add_child(title_panel)
	var ttl := UIKit.vbox(0)
	title_panel.add_child(ttl)
	var tsb: StyleBoxFlat = title_panel.get_theme_stylebox("panel")
	tsb.content_margin_left = 18; tsb.content_margin_right = 22; tsb.content_margin_top = 7; tsb.content_margin_bottom = 8
	ttl.add_child(UIKit.label(Loc.t("catselect.title"), {"font": "display", "size": int(34 * _ts()), "weight": 600, "color": UIKit.INK}))
	ttl.add_child(UIKit.label(Loc.t("catselect.subtitle"), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "width": 620}))
	top.add_child(UIKit.spacer(1, 0))
	top.add_child(UIKit.coin_chip(int(Save.data.get("coins", 0))))

	# left roster panel
	var left := UIKit.backdrop_panel({"pad": 0, "radius": 26, "shadow_size": 24})
	left.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left.offset_left = 44
	left.offset_top = 118
	left.offset_bottom = -40
	left.offset_right = 458
	add_child(left)
	var lm := MarginContainer.new()
	lm.add_theme_constant_override("margin_left", 18); lm.add_theme_constant_override("margin_right", 18); lm.add_theme_constant_override("margin_top", 16); lm.add_theme_constant_override("margin_bottom", 14)
	left.add_child(lm)
	var lv := UIKit.vbox(8)
	lm.add_child(lv)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	lv.add_child(sc)
	var list := UIKit.vbox(6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	_add_group(list, Loc.t("catselect.originals"), Catalog.CATS.filter(func(c): return c["kind"] == "original"))
	_add_group(list, Loc.t("catselect.bonus"), Catalog.CATS.filter(func(c): return c["kind"] == "bonus"))
	_add_group(list, Loc.t("catselect.cast"), Catalog.CATS.filter(func(c): return c["kind"] in ["companion", "antagonist"]), true)

	# right details panel
	var right := UIKit.backdrop_panel({"pad": 0, "radius": 26, "shadow_size": 24})
	right.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right.offset_right = -44
	right.offset_left = -466
	right.offset_top = 118
	right.offset_bottom = -40
	add_child(right)
	var rm := MarginContainer.new()
	rm.add_theme_constant_override("margin_left", 26); rm.add_theme_constant_override("margin_right", 26); rm.add_theme_constant_override("margin_top", 22); rm.add_theme_constant_override("margin_bottom", 20)
	right.add_child(rm)
	detail_box = UIKit.vbox(0)
	rm.add_child(detail_box)

	# bottom-centre rotation controls
	var hint_panel := UIKit.panel({"bg": Color("#FFF8EEEC"), "radius": 999, "pad": 0, "border": Color("#EBD9C5"), "border_w": 1, "shadow": true, "shadow_size": 12})
	hint_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint_panel.offset_bottom = -36
	add_child(hint_panel)
	var hh := UIKit.hbox(8)
	hint_panel.add_child(hh)
	var hsb: StyleBoxFlat = hint_panel.get_theme_stylebox("panel")
	hsb.content_margin_left = 14; hsb.content_margin_right = 12; hsb.content_margin_top = 6; hsb.content_margin_bottom = 6
	hh.add_child(UIKit.icon("paw", 16, UIKit.ROSE))
	center_hint = UIKit.label(Loc.t("catselect.rotate"), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT})
	hh.add_child(center_hint)
	hh.add_child(UIKit.button(Loc.t("catselect.front"), {"kind": "ghost", "icon": "eye", "size": "sm", "on_press": func(): _set_side(false)}))
	hh.add_child(UIKit.button(Loc.t("catselect.rear"), {"kind": "ghost", "icon": "paw", "size": "sm", "on_press": func(): _set_side(true)}))

func _add_group(parent: VBoxContainer, title: String, cats: Array, compact: bool = false) -> void:
	var head := UIKit.hbox(8)
	head.add_child(UIKit.label(title.to_upper(), {"size": 12, "weight": 700, "color": UIKit.INK_FAINT}))
	head.add_child(UIKit.spacer(1, 0))
	parent.add_child(head)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	parent.add_child(grid)
	for c in cats:
		var cid := str(c["id"])
		var owned: bool = Save.owns_cat(cid) if str(c["kind"]) in ["original", "bonus"] else true
		var accent := UIKit.team_accent(cid)
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_ALL
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.custom_minimum_size = Vector2(188, 46)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.text = ""
		btn.add_theme_stylebox_override("normal", UIKit.stylebox(UIKit.SURFACE, 14, UIKit.LINE, 1, 0))
		btn.add_theme_stylebox_override("hover", UIKit.stylebox(Color("#FFF7EC"), 14, Color("#D8BFA8"), 1, 0))
		btn.add_theme_stylebox_override("pressed", UIKit.stylebox(UIKit.ROSE_SOFT, 14, UIKit.ROSE, 2, 0))
		btn.add_theme_stylebox_override("hover_pressed", UIKit.stylebox(UIKit.ROSE_SOFT, 14, UIKit.ROSE, 2, 0))
		btn.add_theme_stylebox_override("focus", UIKit._focus_ring(14))
		var h := UIKit.hbox(8)
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 8; h.offset_right = -8; h.offset_top = 0; h.offset_bottom = 0
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(h)
		var dot := UIKit.badge("cat" if str(c["kind"]) in ["original", "bonus"] else ("heart" if str(c["kind"]) == "companion" else "chase"), accent.lerp(Color("#FFF4DF"), 0.35), accent.darkened(0.25), 30)
		h.add_child(dot)
		var nm := UIKit.label(str(c["name"]), {"size": 14, "weight": 700, "color": UIKit.INK, "align": "left"})
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		h.add_child(nm)
		if str(c["kind"]) in ["original", "bonus"]:
			if owned:
				h.add_child(UIKit.icon("check", 14, UIKit.SUCCESS))
			else:
				h.add_child(UIKit.icon("lock", 14, UIKit.INK_FAINT))
		btn.mouse_entered.connect(func(): AudioDir.play_ui("hover"))
		btn.focus_entered.connect(func():
			if selected_id != cid:
				_select(cid, false))
		btn.pressed.connect(func():
			AudioDir.play_ui("click")
			_select(cid, false))
		grid.add_child(btn)
		roster_buttons[cid] = btn
	parent.add_child(UIKit.spacer(0, 2))

func _select(cat_id: String, first: bool = false) -> void:
	selected_id = cat_id
	show_back = false
	for id in roster_buttons.keys():
		var b: Button = roster_buttons[id]
		if id == cat_id:
			b.add_theme_stylebox_override("normal", UIKit.stylebox(UIKit.ROSE_SOFT, 14, UIKit.ROSE, 2, 0))
			b.add_theme_stylebox_override("hover", UIKit.stylebox(UIKit.ROSE_SOFT, 14, UIKit.ROSE, 2, 0))
		else:
			b.add_theme_stylebox_override("normal", UIKit.stylebox(UIKit.SURFACE, 14, UIKit.LINE, 1, 0))
			b.add_theme_stylebox_override("hover", UIKit.stylebox(Color("#FFF7EC"), 14, Color("#D8BFA8"), 1, 0))
	var c := Catalog.cat(cat_id)
	var eq: Dictionary = {}
	if cat_id == str(Save.data.get("equipped", {}).get("cat", "")):
		eq = Save.data.get("equipped", {})
	stage.show_cat(cat_id, eq, {"emote": str(c.get("idle_emote", "wave")), "loop": true, "yaw": 0.0})
	center_hint.text = Loc.t("catselect.rotate")
	_build_details(c)
	if first:
		UIKit.focus_first(get_tree(), self)

func _set_side(back: bool) -> void:
	show_back = back
	stage.set_yaw(PI if back else 0.0)

func _build_details(c: Dictionary) -> void:
	for ch in detail_box.get_children():
		detail_box.remove_child(ch)
		ch.queue_free()
	var cid := str(c["id"])
	var accent := UIKit.team_accent(cid)
	var kind := str(c["kind"])
	var owned: bool = Save.owns_cat(cid) if kind in ["original", "bonus"] else true
	# header
	var head := UIKit.hbox(12)
	head.add_child(UIKit.badge("cat" if kind in ["original", "bonus"] else ("heart" if kind == "companion" else "chase"), accent.lerp(Color("#FFF4DF"), 0.25), accent.darkened(0.35), 56))
	var hv := UIKit.vbox(0)
	hv.add_child(UIKit.label(str(c["name"]), {"font": "display", "size": int(32 * _ts()), "weight": 600, "color": UIKit.INK}))
	hv.add_child(UIKit.label(Loc.content_sub(c), {"size": 15, "weight": 600, "color": UIKit.INK_SOFT}))
	head.add_child(hv)
	head.add_child(UIKit.spacer(1, 0))
	var tag := Loc.t("catselect." + kind) if kind in ["companion", "antagonist"] else (Loc.t("common.owned") if owned else Loc.t("common.locked"))
	var tag_bg := UIKit.SUCCESS_SOFT if owned else UIKit.SURFACE_ALT
	var tag_fg := Color("#1E6E51") if owned else UIKit.INK_SOFT
	if kind == "antagonist":
		tag_bg = UIKit.DANGER_SOFT; tag_fg = Color("#8E2A25")
	head.add_child(UIKit.chip(tag, {"bg": tag_bg, "fg": tag_fg, "size": 12}))
	detail_box.add_child(head)
	detail_box.add_child(UIKit.spacer(0, 12))
	detail_box.add_child(UIKit.label(Loc.content_personality(c), {"size": 15, "weight": 500, "color": UIKit.INK, "wrap": true, "width": 360, "line_spacing": 4}))
	detail_box.add_child(UIKit.spacer(0, 14))
	# signature prop
	var fam := Catalog.family(str(c.get("signature_prop", "")))
	if not fam.is_empty():
		var sc := UIKit.panel({"bg": UIKit.HONEY_SOFT, "border": Color("#F0D79B"), "border_w": 1, "radius": 18, "pad": 12, "shadow": false})
		var sh := UIKit.hbox(10)
		sh.add_child(UIKit.badge("star", Color("#FFE39A"), Color("#7A5414"), 38))
		var sv := UIKit.vbox(0)
		sv.add_child(UIKit.label(Loc.t("catselect.signature").to_upper(), {"size": 11, "weight": 700, "color": Color("#8A6420")}))
		sv.add_child(UIKit.label(Loc.content_name(fam), {"size": 16, "weight": 700, "color": Color("#4B320B")}))
		sh.add_child(sv)
		sc.add_child(sh)
		detail_box.add_child(sc)
		detail_box.add_child(UIKit.spacer(0, 10))
	# small facts row
	var facts := UIKit.hbox(8)
	facts.add_child(UIKit.chip(Loc.content_sub(c).to_upper(), {"bg": UIKit.SURFACE_ALT, "fg": UIKit.INK_SOFT, "size": 11}))
	if kind in ["original", "bonus"]:
		facts.add_child(UIKit.chip(("★ " + Loc.content_name(fam)) if not fam.is_empty() else Loc.t("catselect.starter"), {"bg": accent.lerp(Color("#FFF4DF"), 0.72), "fg": accent.darkened(0.45), "size": 11}))
	detail_box.add_child(facts)
	detail_box.add_child(UIKit.spacer(0, 14))
	detail_box.add_child(_divider())
	detail_box.add_child(UIKit.spacer(0, 12))
	# ownership / actions
	if kind in ["original", "bonus"]:
		if owned:
			var is_current := str(Save.data.get("equipped", {}).get("cat", "")) == cid
			if is_current:
				detail_box.add_child(UIKit.chip(Loc.t("catselect.selected", {"name": c["name"]}), {"icon": "check_circle", "bg": UIKit.MINT_SOFT, "fg": Color("#1E6E60"), "size": 13, "border": Color("#BFE8E0"), "border_w": 1}))
				detail_box.add_child(UIKit.spacer(0, 8))
			detail_box.add_child(UIKit.button(Loc.t("catselect.play", {"name": c["name"]}), {"kind": "primary", "icon": "play", "size": "lg", "full_width": true, "on_press": func():
				Save.equip_cat(cid)
				app.start_run("chase")}))
		elif str(c.get("unlock", "")) == "tutorial":
			detail_box.add_child(UIKit.chip(Loc.t("catselect.unlock_tutorial"), {"icon": "paw", "bg": UIKit.ROSE_SOFT, "fg": Color("#9B2F4C"), "size": 13, "border": Color("#F4C4D2"), "border_w": 1}))
			detail_box.add_child(UIKit.spacer(0, 10))
			detail_box.add_child(UIKit.button(Loc.t("home.play"), {"kind": "primary", "icon": "play", "size": "lg", "full_width": true, "on_press": func(): app.start_run("chase")}))
			detail_box.add_child(UIKit.spacer(0, 8))
			detail_box.add_child(UIKit.label(Loc.t("catselect.unlock_tutorial"), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "width": 360}))
		else:
			var price := int(c.get("price", 0))
			detail_box.add_child(UIKit.chip(Loc.t("catselect.locked"), {"icon": "lock", "bg": UIKit.SURFACE_ALT, "fg": UIKit.INK_SOFT, "size": 13}))
			detail_box.add_child(UIKit.spacer(0, 10))
			var enough := int(Save.data.get("coins", 0)) >= price
			detail_box.add_child(UIKit.button(Loc.t("wardrobe.cat_buy", {"name": c["name"], "price": price}), {"kind": "primary" if enough else "secondary", "icon": "coin" if enough else "lock", "size": "lg", "full_width": true, "on_press": func(): app.buy_cat_direct(cid)}))
			detail_box.add_child(UIKit.spacer(0, 8))
			detail_box.add_child(UIKit.label(Loc.t("catselect.unlock_coins", {"price": price}), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "width": 360}))
			detail_box.add_child(UIKit.spacer(0, 8))
			detail_box.add_child(UIKit.button(Loc.t("home.wardrobe"), {"kind": "secondary", "icon": "hanger", "size": "md", "full_width": true, "on_press": func(): app.show_screen("wardrobe", {"cat": cid})}))
	else:
		detail_box.add_child(UIKit.label(Loc.t("catselect.not_playable") if kind == "antagonist" else Loc.t("common.optional"), {"size": 14, "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "width": 360}))
		detail_box.add_child(UIKit.spacer(0, 10))
		if kind != "antagonist":
			detail_box.add_child(UIKit.chip(Loc.t("catselect.companion") + " · " + Loc.t("common.optional"), {"icon": "heart", "bg": UIKit.MINT_SOFT, "fg": Color("#1E6E60"), "size": 13, "border": Color("#BFE8E0"), "border_w": 1}))
			detail_box.add_child(UIKit.spacer(0, 8))
			detail_box.add_child(UIKit.label(Loc.t("catselect.personality") + ": " + Loc.content_personality(c), {"size": 13, "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "width": 360}))
	if not owned and kind in ["original", "bonus"]:
		detail_box.add_child(UIKit.spacer(0, 14))
		detail_box.add_child(UIKit.label(Loc.t("catselect.earn") + " · " + Loc.t("catselect.free_starter"), {"size": 12, "weight": 600, "color": UIKit.INK_FAINT}))

func _divider() -> ColorRect:
	var c := ColorRect.new()
	c.custom_minimum_size.y = 1
	c.color = UIKit.LINE
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c
