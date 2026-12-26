extends Control
## Wardrobe & Shop: try on before buying, buy and equip separately, zero-power cosmetics.
## Tabs: Costumes (12 sets / 26 pieces) · Trails (6) · Cats (12 + prices).
## Owned and previewable items can be tried on the live 3D studio cat.

var app: Node
var stage: MenuStage
var tab := "costumes"
var _tabs_box: HBoxContainer
var preview_cat := "tigrou"
var try_on: Dictionary = {}
var selected_set := "chicken-cozy"
var selected_trail := "sparkle"
var selected_cat := "mochi"
var list_box: VBoxContainer
var detail_box: VBoxContainer
var stage_chip: PanelContainer
var stage_chip_label: Label
var coins_label: Label
var _first_focus_done := false
var _status_msg := ""

func setup(p_app: Node, payload: Dictionary = {}) -> void:
	app = p_app
	name = "WardrobeScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_cat = str(payload.get("cat", Save.data.get("equipped", {}).get("cat", "tigrou")))
	if not Catalog.CAT_BY_ID.has(preview_cat) or not Save.owns_cat(preview_cat):
		preview_cat = str(Save.data.get("equipped", {}).get("cat", "tigrou"))
	try_on = Save.data.get("equipped", {}).duplicate(true)
	if payload.has("tab"):
		tab = str(payload["tab"])
	if payload.has("focus") and str(payload["focus"]).begins_with("cat:"):
		tab = "cats"
		selected_cat = str(payload["focus"]).get_slice(":", 1)
	stage = app.get_menu_stage()
	_build()
	_refresh_all()
	UIKit.focus_first(get_tree(), self)

func _ts() -> float:
	return clampf(float(Settings.get_value("text_scale", 1.0)), 0.85, 1.35)

func _build() -> void:
	# top bar
	var top := UIKit.hbox(12)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 44; top.offset_right = -44; top.offset_top = 28
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	top.add_child(UIKit.button(Loc.t("common.back"), {"kind": "secondary", "icon": "back", "size": "md", "on_press": func(): app.close_wardrobe()}))
	top.add_child(UIKit.spacer(4, 0))
	var title_panel := UIKit.backdrop_panel({"pad": 0, "radius": 22, "shadow_size": 18})
	top.add_child(title_panel)
	var tt := UIKit.vbox(0)
	title_panel.add_child(tt)
	var tsb: StyleBoxFlat = title_panel.get_theme_stylebox("panel")
	tsb.content_margin_left = 18; tsb.content_margin_right = 22; tsb.content_margin_top = 7; tsb.content_margin_bottom = 8
	tt.add_child(UIKit.label(Loc.t("wardrobe.title"), {"font": "display", "size": int(34 * _ts()), "weight": 600, "color": UIKit.INK}))
	tt.add_child(UIKit.label(Loc.t("wardrobe.subtitle"), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "width": 700}))
	top.add_child(UIKit.spacer(1, 0))
	var coin_chip := UIKit.panel({"bg": UIKit.HONEY_SOFT, "radius": 999, "pad": 0, "border": Color("#F0D08C"), "border_w": 1, "shadow": true, "shadow_size": 10})
	var csb: StyleBoxFlat = coin_chip.get_theme_stylebox("panel")
	csb.content_margin_left = 12; csb.content_margin_right = 16; csb.content_margin_top = 6; csb.content_margin_bottom = 6
	var ch := UIKit.hbox(6)
	coin_chip.add_child(ch)
	ch.add_child(UIKit.icon("coin", 22, UIKit.HONEY_DARK))
	coins_label = UIKit.label(str(int(Save.data.get("coins", 0))), {"size": 19, "weight": 700, "color": Color("#6B470F")})
	ch.add_child(coins_label)
	coin_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(coin_chip)

	# left list panel
	var left := UIKit.backdrop_panel({"pad": 0, "radius": 26, "shadow_size": 24})
	left.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left.offset_left = 44; left.offset_right = 592; left.offset_top = 118; left.offset_bottom = -40
	add_child(left)
	var lm := MarginContainer.new()
	lm.add_theme_constant_override("margin_left", 20); lm.add_theme_constant_override("margin_right", 16); lm.add_theme_constant_override("margin_top", 16); lm.add_theme_constant_override("margin_bottom", 14)
	left.add_child(lm)
	var lv := UIKit.vbox(10)
	lm.add_child(lv)
	# tabs (rebuilt on tab change so the active tab is always highlighted!)
	_tabs_box = UIKit.hbox(6)
	lv.add_child(_tabs_box)
	_rebuild_tabs()
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	lv.add_child(sc)
	list_box = UIKit.vbox(6)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list_box)

	# right detail panel
	var right := UIKit.backdrop_panel({"pad": 0, "radius": 26, "shadow_size": 24})
	right.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right.offset_right = -44; right.offset_left = -474; right.offset_top = 118; right.offset_bottom = -40
	add_child(right)
	var rm := MarginContainer.new()
	rm.add_theme_constant_override("margin_left", 22); rm.add_theme_constant_override("margin_right", 22); rm.add_theme_constant_override("margin_top", 18); rm.add_theme_constant_override("margin_bottom", 16)
	right.add_child(rm)
	var dsc := ScrollContainer.new()
	dsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dsc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	dsc.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	rm.add_child(dsc)
	detail_box = UIKit.vbox(10)
	detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dsc.add_child(detail_box)

	# center stage chip + rotation controls
	stage_chip = UIKit.panel({"bg": Color("#FFF8EEF2"), "radius": 999, "pad": 0, "border": Color("#EBD9C5"), "border_w": 1, "shadow": true, "shadow_size": 12})
	stage_chip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	stage_chip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	stage_chip.offset_top = 120
	stage_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage_chip)
	var sh := UIKit.hbox(6)
	stage_chip.add_child(sh)
	var ssb: StyleBoxFlat = stage_chip.get_theme_stylebox("panel")
	ssb.content_margin_left = 12; ssb.content_margin_right = 16; ssb.content_margin_top = 6; ssb.content_margin_bottom = 6
	sh.add_child(UIKit.icon("hanger", 16, UIKit.ROSE))
	stage_chip_label = UIKit.label("", {"size": 13, "weight": 700, "color": UIKit.INK})
	sh.add_child(stage_chip_label)
	var hint := UIKit.panel({"bg": Color("#FFF8EEEC"), "radius": 999, "pad": 0, "border": Color("#EBD9C5"), "border_w": 1, "shadow": true, "shadow_size": 12})
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint.offset_bottom = -36
	add_child(hint)
	var hh := UIKit.hbox(6)
	hint.add_child(hh)
	var hsb: StyleBoxFlat = hint.get_theme_stylebox("panel")
	hsb.content_margin_left = 14; hsb.content_margin_right = 8; hsb.content_margin_top = 6; hsb.content_margin_bottom = 6
	hh.add_child(UIKit.icon("paw", 15, UIKit.ROSE))
	hh.add_child(UIKit.label(Loc.t("wardrobe.rotate_hint"), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT}))
	hh.add_child(UIKit.button(Loc.t("catselect.front"), {"kind": "ghost", "icon": "eye", "size": "sm", "on_press": func(): stage.set_yaw(0.0)}))
	hh.add_child(UIKit.button(Loc.t("catselect.rear"), {"kind": "ghost", "icon": "paw", "size": "sm", "on_press": func(): stage.set_yaw(PI)}))

func _rebuild_tabs() -> void:
	if _tabs_box == null:
		return
	for ch in _tabs_box.get_children():
		ch.queue_free()
	for t in [["costumes", "hanger", "wardrobe.tab.costumes"], ["trails", "sparkle", "wardrobe.tab.trails"], ["cats", "cat", "wardrobe.tab.cats"]]:
		var on: bool = tab == str(t[0])
		var b := UIKit.button(Loc.t(t[2]), {"kind": "primary" if on else "secondary", "icon": t[1], "size": "md", "on_press": func():
			tab = t[0]
			_status_msg = ""
			_refresh_all()})
		b.name = "Tab_" + t[0]
		_tabs_box.add_child(b)

func _refresh_all() -> void:
	_rebuild_tabs()
	coins_label.text = str(int(Save.data.get("coins", 0)))
	_refresh_stage()
	_refresh_list()
	_refresh_detail()

func _refresh_stage() -> void:
	var eq := try_on.duplicate(true)
	stage.show_cat(preview_cat, eq, {"emote": "pose" if tab == "costumes" else ("wave" if tab == "cats" else "pose"), "loop": true, "yaw": stage._yaw_target})
	var previewing := _is_previewing()
	if previewing:
		stage_chip_label.text = Loc.t("wardrobe.previewing") + " · " + _preview_summary()
		stage_chip.visible = true
	else:
		stage_chip.visible = false

func _is_previewing() -> bool:
	var base: Dictionary = Save.data.get("equipped", {})
	for slot in ["head", "eyes", "body", "back", "paws"]:
		if str(try_on.get(slot, "")) != str(base.get(slot, "")):
			return true
	if preview_cat != str(base.get("cat", "")):
		return true
	return false

func _preview_summary() -> String:
	var names: Array = []
	for slot in ["head", "eyes", "body", "back", "paws"]:
		var pid := str(try_on.get(slot, ""))
		if pid != "" and pid != str(Save.data.get("equipped", {}).get(slot, "")):
			names.append(Loc.content_name(Catalog.PIECE_BY_ID[pid]))
	if preview_cat != str(Save.data.get("equipped", {}).get("cat", "")):
		names.append(str(Catalog.cat(preview_cat).get("name", preview_cat)))
	return ", ".join(names) if names.size() > 0 else Loc.t("wardrobe.current_look")

# ---------------------------------------------------------------------------
# Left list
# ---------------------------------------------------------------------------

func _refresh_list() -> void:
	for ch in list_box.get_children():
		list_box.remove_child(ch)
		ch.queue_free()
	match tab:
		"costumes":
			_build_sets_list()
		"trails":
			_build_trails_list()
		"cats":
			_build_cats_list()

func _build_sets_list() -> void:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_child(grid)
	for s in Catalog.COSTUME_SETS:
		var sid := str(s["id"])
		var owned_n := 0
		for pid in s["pieces"]:
			if Save.owns_piece(str(pid)):
				owned_n += 1
		var done := owned_n == (s["pieces"] as Array).size()
		var accent := Color(str(s["accent"]))
		var b := Button.new()
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(252, 68)
		b.text = ""
		var sel := sid == selected_set
		_style_selectable(b, sel)
		var h := UIKit.hbox(10)
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 10; h.offset_right = -10
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(h)
		h.add_child(UIKit.badge("hanger", accent.lerp(Color("#FFF4DF"), 0.25), accent.darkened(0.4), 38))
		var v := UIKit.vbox(0)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(UIKit.label(Loc.content_name(s), {"size": 15, "weight": 700, "color": UIKit.INK, "align": "left"}))
		v.add_child(UIKit.label(Loc.t("wardrobe.set_progress", {"owned": owned_n, "total": (s["pieces"] as Array).size()}) + " · " + str(int(s["price"])) + " " + Loc.t("common.coins"), {"size": 12, "weight": 600, "color": UIKit.INK_SOFT}))
		h.add_child(v)
		h.add_child(UIKit.icon("check_circle" if done else "lock" if owned_n == 0 else "star", 18, UIKit.SUCCESS if done else UIKit.INK_FAINT))
		b.pressed.connect(func():
			AudioDir.play_ui("click")
			selected_set = sid
			_status_msg = ""
			_refresh_all())
		grid.add_child(b)

func _build_trails_list() -> void:
	for t in Catalog.TRAILS:
		var tid := str(t["id"])
		var owned := Save.owns_trail(tid)
		var equipped := str(Save.data.get("equipped", {}).get("trail", "")) == tid
		var accent := Color(str(t["accent"]))
		var b := Button.new()
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(460, 76)
		b.text = ""
		_style_selectable(b, tid == selected_trail)
		var h := UIKit.hbox(12)
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 12; h.offset_right = -12
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(h)
		h.add_child(UIKit.badge("sparkle", accent.lerp(Color("#FFF4DF"), 0.3), accent.darkened(0.45), 42))
		var v := UIKit.vbox(0)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(UIKit.label(Loc.content_name(t), {"size": 16, "weight": 700, "color": UIKit.INK}))
		v.add_child(UIKit.label(Loc.content_blurb(t), {"size": 12, "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "width": 310}))
		h.add_child(v)
		if equipped:
			h.add_child(UIKit.chip(Loc.t("common.equipped"), {"icon": "check", "bg": UIKit.SUCCESS_SOFT, "fg": Color("#1E6E51"), "size": 11}))
		elif owned:
			h.add_child(UIKit.chip(Loc.t("common.owned"), {"bg": UIKit.SURFACE_ALT, "fg": UIKit.INK_SOFT, "size": 11}))
		else:
			h.add_child(UIKit.chip(str(int(t["price"])), {"icon": "coin", "bg": UIKit.HONEY_SOFT, "fg": Color("#6B470F"), "size": 12}))
		b.pressed.connect(func():
			AudioDir.play_ui("click")
			selected_trail = tid
			_status_msg = ""
			_refresh_all())
		list_box.add_child(b)

func _build_cats_list() -> void:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_child(grid)
	for c in Catalog.all_playable_cats():
		var cid := str(c["id"])
		var owned := Save.owns_cat(cid)
		var equipped := str(Save.data.get("equipped", {}).get("cat", "")) == cid
		var accent := UIKit.team_accent(cid)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(252, 68)
		b.text = ""
		_style_selectable(b, cid == selected_cat)
		var h := UIKit.hbox(10)
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 10; h.offset_right = -10
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(h)
		h.add_child(UIKit.badge("cat", accent.lerp(Color("#FFF4DF"), 0.3), accent.darkened(0.4), 38))
		var v := UIKit.vbox(0)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(UIKit.label(str(c["name"]), {"size": 15, "weight": 700, "color": UIKit.INK}))
		v.add_child(UIKit.label(Loc.t("common.equipped") if equipped else (Loc.t("common.owned") if owned else Loc.t("catselect.unlock_coins", {"price": int(c["price"])})), {"size": 12, "weight": 600, "color": UIKit.INK_SOFT}))
		h.add_child(v)
		if owned:
			h.add_child(UIKit.icon("check_circle", 18, UIKit.SUCCESS))
		else:
			h.add_child(UIKit.icon("lock", 16, UIKit.INK_FAINT))
		b.pressed.connect(func():
			AudioDir.play_ui("click")
			selected_cat = cid
			_status_msg = ""
			_try_cat(cid))
		grid.add_child(b)

func _style_selectable(b: Button, selected: bool) -> void:
	b.add_theme_stylebox_override("normal", UIKit.stylebox(UIKit.ROSE_SOFT if selected else UIKit.SURFACE, 16, UIKit.ROSE if selected else UIKit.LINE, 2 if selected else 1, 0))
	b.add_theme_stylebox_override("hover", UIKit.stylebox(Color("#FDE7EE") if selected else Color("#FFF7EC"), 16, UIKit.ROSE if selected else Color("#D8BFA8"), 2 if selected else 1, 0))
	b.add_theme_stylebox_override("pressed", UIKit.stylebox(UIKit.ROSE_SOFT, 16, UIKit.ROSE, 2, 0))
	b.add_theme_stylebox_override("focus", UIKit._focus_ring(16))

# ---------------------------------------------------------------------------
# Right detail
# ---------------------------------------------------------------------------

func _refresh_detail() -> void:
	for ch in detail_box.get_children():
		detail_box.remove_child(ch)
		ch.queue_free()
	if _status_msg != "":
		var msg := UIKit.panel({"bg": UIKit.WARNING_SOFT, "border": Color("#E8C27C"), "border_w": 1, "radius": 14, "pad": 10, "shadow": false})
		msg.add_child(UIKit.label(_status_msg, {"size": 13, "weight": 700, "color": Color("#6B3A08"), "wrap": true, "width": 350}))
		detail_box.add_child(msg)
	match tab:
		"costumes":
			_build_set_detail()
		"trails":
			_build_trail_detail()
		"cats":
			_build_cat_detail()

func _build_set_detail() -> void:
	var s: Dictionary = Catalog.SET_BY_ID[selected_set]
	var accent := Color(str(s["accent"]))
	var owned_n := 0
	for pid in s["pieces"]:
		if Save.owns_piece(str(pid)):
			owned_n += 1
	var total_n := (s["pieces"] as Array).size()
	var full_owned := owned_n == total_n
	var head := UIKit.hbox(10)
	head.add_child(UIKit.badge("hanger", accent.lerp(Color("#FFF4DF"), 0.25), accent.darkened(0.4), 46))
	var hv := UIKit.vbox(0)
	hv.add_child(UIKit.label(Loc.content_name(s), {"font": "display", "size": int(26 * _ts()), "weight": 600, "color": UIKit.INK}))
	hv.add_child(UIKit.label(Loc.t("wardrobe.set_progress", {"owned": owned_n, "total": total_n}) + " · " + Loc.t("wardrobe.equip_hint"), {"size": 12, "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "width": 280}))
	head.add_child(hv)
	detail_box.add_child(head)
	detail_box.add_child(UIKit.spacer(0, 2))
	var no_cosmetics := bool(Catalog.cat(preview_cat).get("no_cosmetics", false))
	if no_cosmetics:
		detail_box.add_child(UIKit.chip("Special cat · cannot wear costumes", {"icon": "lock", "bg": UIKit.ROSE_SOFT, "fg": Color("#9B2F4C"), "size": 12}))
	# pieces
	for pid in s["pieces"]:
		var p: Dictionary = Catalog.PIECE_BY_ID[str(pid)]
		var owned := Save.owns_piece(str(pid))
		var slot := str(p["slot"])
		var is_equipped := (not no_cosmetics) and (str(Save.data.get("equipped", {}).get(slot, "")) == str(pid) or (str(try_on.get(slot, "")) == str(pid)))
		var card := UIKit.panel({"bg": UIKit.SURFACE, "border": UIKit.ROSE if is_equipped else UIKit.LINE, "border_w": 2 if is_equipped else 1, "radius": 16, "pad": 12, "shadow": false})
		var v := UIKit.vbox(8)
		card.add_child(v)
		var tr := UIKit.hbox(8)
		tr.add_child(UIKit.label(Loc.content_name(p), {"size": 16, "weight": 700, "color": UIKit.INK}))
		tr.add_child(UIKit.chip(Loc.t("wardrobe.slot." + slot), {"bg": accent.lerp(Color("#FFF4DF"), 0.72), "fg": accent.darkened(0.45), "size": 11}))
		tr.add_child(UIKit.spacer(1, 0))
		if str(Save.data.get("equipped", {}).get(slot, "")) == str(pid):
			tr.add_child(UIKit.chip(Loc.t("common.equipped"), {"icon": "check", "bg": UIKit.SUCCESS_SOFT, "fg": Color("#1E6E51"), "size": 11}))
		elif str(try_on.get(slot, "")) == str(pid):
			tr.add_child(UIKit.chip(Loc.t("wardrobe.previewing"), {"icon": "eye", "bg": UIKit.ROSE_SOFT, "fg": Color("#9B2F4C"), "size": 11}))
		v.add_child(tr)
		var row := UIKit.hbox(6)
		var saved_eq := str(Save.data.get("equipped", {}).get(slot, "")) == str(pid)
		var tried_on := str(try_on.get(slot, "")) == str(pid) and not saved_eq
		if not no_cosmetics:
			if tried_on:
				row.add_child(UIKit.button(Loc.t("common.unequip"), {"kind": "ghost", "icon": "close", "size": "sm", "on_press": func(): _untry_slot(slot)}))
			elif not saved_eq:
				row.add_child(UIKit.button(Loc.t("common.try_on"), {"kind": "secondary", "icon": "eye", "size": "sm", "on_press": func(): _try_piece(str(pid))}))
			if owned:
				if saved_eq:
					row.add_child(UIKit.button(Loc.t("common.unequip"), {"kind": "ghost", "icon": "close", "size": "sm", "on_press": func(): _unequip_slot(slot)}))
				else:
					row.add_child(UIKit.button(Loc.t("common.equip"), {"kind": "primary", "icon": "check", "size": "sm", "on_press": func(): _equip_piece(str(pid))}))
			else:
				var price := int(p["price"])
				var enough := int(Save.data.get("coins", 0)) >= price
				row.add_child(UIKit.button(Loc.t("wardrobe.buy_piece", {"price": price}), {"kind": "honey" if enough else "secondary", "icon": "coin", "size": "sm", "on_press": func(): _buy("piece:" + str(pid))}))
		elif not owned:
			var price := int(p["price"])
			var enough := int(Save.data.get("coins", 0)) >= price
			row.add_child(UIKit.button(Loc.t("wardrobe.buy_piece", {"price": price}), {"kind": "honey" if enough else "secondary", "icon": "coin", "size": "sm", "on_press": func(): _buy("piece:" + str(pid))}))
		v.add_child(row)
		detail_box.add_child(card)
	# bundle
	detail_box.add_child(UIKit.spacer(0, 2))
	var price_s := int(s["price"])
	if full_owned:
		detail_box.add_child(UIKit.chip(Loc.t("wardrobe.owned_fully"), {"icon": "check_circle", "bg": UIKit.SUCCESS_SOFT, "fg": Color("#1E6E51"), "size": 13}))
	else:
		var enough_s := int(Save.data.get("coins", 0)) >= price_s
		detail_box.add_child(UIKit.button(Loc.t("wardrobe.buy_set", {"price": price_s}), {"kind": "honey" if enough_s else "secondary", "icon": "coin", "size": "md", "full_width": true, "on_press": func(): _buy("set:" + selected_set)}))
		var note := Loc.t("wardrobe.set_bundle_note")
		if owned_n > 0:
			note += " (" + Loc.t("wardrobe.set_progress", {"owned": owned_n, "total": total_n}) + ")"
		detail_box.add_child(UIKit.label(note, {"size": 12, "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "width": 360}))
	detail_box.add_child(UIKit.spacer(0, 4))
	detail_box.add_child(UIKit.label(Loc.t("wardrobe.purchase_note"), {"size": 12, "weight": 600, "color": Color("#1E6E60"), "wrap": true, "width": 360}))
	var clear := UIKit.button(Loc.t("wardrobe.reset_look"), {"kind": "ghost", "icon": "back", "size": "sm", "on_press": func(): _reset_try()})
	detail_box.add_child(clear)

func _build_trail_detail() -> void:
	var t: Dictionary = Catalog.TRAIL_BY_ID[selected_trail]
	var owned := Save.owns_trail(selected_trail)
	var equipped := str(Save.data.get("equipped", {}).get("trail", "")) == selected_trail
	var accent := Color(str(t["accent"]))
	var head := UIKit.hbox(10)
	head.add_child(UIKit.badge("sparkle", accent.lerp(Color("#FFF4DF"), 0.3), accent.darkened(0.45), 46))
	var hv := UIKit.vbox(0)
	hv.add_child(UIKit.label(Loc.content_name(t), {"font": "display", "size": int(26 * _ts()), "weight": 600, "color": UIKit.INK}))
	hv.add_child(UIKit.label(Loc.t("wardrobe.tab.trails"), {"size": 12, "weight": 700, "color": UIKit.INK_FAINT, "uppercase": true}))
	head.add_child(hv)
	detail_box.add_child(head)
	detail_box.add_child(UIKit.label(Loc.content_blurb(t), {"size": 15, "weight": 500, "color": UIKit.INK, "wrap": true, "width": 360, "line_spacing": 4}))
	detail_box.add_child(UIKit.spacer(0, 4))
	if equipped:
		detail_box.add_child(UIKit.chip(Loc.t("common.equipped"), {"icon": "check", "bg": UIKit.SUCCESS_SOFT, "fg": Color("#1E6E51"), "size": 13}))
		detail_box.add_child(UIKit.button(Loc.t("common.unequip"), {"kind": "ghost", "icon": "close", "size": "md", "on_press": func(): _equip_trail("sparkle")}))
	elif owned:
		detail_box.add_child(UIKit.chip(Loc.t("common.owned"), {"icon": "check_circle", "bg": UIKit.SURFACE_ALT, "fg": UIKit.INK_SOFT, "size": 13}))
		detail_box.add_child(UIKit.button(Loc.t("common.equip"), {"kind": "primary", "icon": "check", "size": "md", "full_width": true, "on_press": func(): _equip_trail(selected_trail)}))
	else:
		var price := int(t["price"])
		var enough := int(Save.data.get("coins", 0)) >= price
		detail_box.add_child(UIKit.button(Loc.t("wardrobe.trail_locked", {"price": price}), {"kind": "honey" if enough else "secondary", "icon": "coin", "size": "md", "full_width": true, "on_press": func(): _buy("trail:" + selected_trail)}))
		detail_box.add_child(UIKit.label(Loc.t("wardrobe.purchase_note"), {"size": 12, "weight": 600, "color": Color("#1E6E60"), "wrap": true, "width": 360}))
	detail_box.add_child(UIKit.spacer(0, 4))
	detail_box.add_child(UIKit.label(Loc.t("wardrobe.equip_hint"), {"size": 12, "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "width": 360}))

func _build_cat_detail() -> void:
	var c := Catalog.cat(selected_cat)
	if c.is_empty():
		return
	var owned := Save.owns_cat(selected_cat)
	var equipped := str(Save.data.get("equipped", {}).get("cat", "")) == selected_cat
	var accent := UIKit.team_accent(selected_cat)
	var head := UIKit.hbox(10)
	head.add_child(UIKit.badge("cat", accent.lerp(Color("#FFF4DF"), 0.3), accent.darkened(0.4), 46))
	var hv := UIKit.vbox(0)
	hv.add_child(UIKit.label(str(c["name"]), {"font": "display", "size": int(26 * _ts()), "weight": 600, "color": UIKit.INK}))
	hv.add_child(UIKit.label(Loc.content_sub(c), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT}))
	head.add_child(hv)
	detail_box.add_child(head)
	detail_box.add_child(UIKit.label(Loc.content_personality(c), {"size": 15, "weight": 500, "color": UIKit.INK, "wrap": true, "width": 360, "line_spacing": 4}))
	detail_box.add_child(UIKit.spacer(0, 4))
	var fam := Catalog.family(str(c.get("signature_prop", "")))
	if not fam.is_empty():
		detail_box.add_child(UIKit.chip(Loc.t("catselect.signature") + ": " + Loc.content_name(fam), {"icon": "star", "bg": UIKit.HONEY_SOFT, "fg": Color("#6B470F"), "size": 13, "border": Color("#F0D08C"), "border_w": 1}))
		detail_box.add_child(UIKit.spacer(0, 4))
	if equipped:
		detail_box.add_child(UIKit.chip(Loc.t("catselect.selected", {"name": c["name"]}), {"icon": "check_circle", "bg": UIKit.MINT_SOFT, "fg": Color("#1E6E60"), "size": 13}))
		detail_box.add_child(UIKit.button(Loc.t("catselect.play", {"name": c["name"]}), {"kind": "primary", "icon": "play", "size": "md", "full_width": true, "on_press": func(): app.start_run("chase")}))
	elif owned:
		detail_box.add_child(UIKit.button(Loc.t("common.equip") + " · " + str(c["name"]), {"kind": "primary", "icon": "check", "size": "md", "full_width": true, "on_press": func(): _equip_cat(selected_cat)}))
		detail_box.add_child(UIKit.label(Loc.t("wardrobe.cat_owned"), {"size": 12, "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "width": 360}))
	else:
		var price := int(c.get("price", 0))
		var enough := int(Save.data.get("coins", 0)) >= price
		detail_box.add_child(UIKit.button(Loc.t("wardrobe.cat_buy", {"name": c["name"], "price": price}), {"kind": "honey" if enough else "secondary", "icon": "coin", "size": "md", "full_width": true, "on_press": func(): _buy("cat:" + selected_cat)}))
		if not enough:
			detail_box.add_child(UIKit.label(Loc.t("wardrobe.insufficient"), {"size": 12, "weight": 600, "color": Color("#9B2F4C"), "wrap": true, "width": 360}))
	detail_box.add_child(UIKit.spacer(0, 4))
	detail_box.add_child(UIKit.button(Loc.t("common.try_on"), {"kind": "secondary", "icon": "eye", "size": "sm", "on_press": func(): _try_cat(selected_cat)}))
	detail_box.add_child(UIKit.label(Loc.t("wardrobe.purchase_note"), {"size": 12, "weight": 600, "color": Color("#1E6E60"), "wrap": true, "width": 360}))

# ---------------------------------------------------------------------------
# Actions (try, buy, equip are separate)
# ---------------------------------------------------------------------------

func _try_piece(pid: String) -> void:
	var p: Dictionary = Catalog.PIECE_BY_ID.get(pid, {})
	if p.is_empty():
		return
	try_on[str(p["slot"])] = pid
	_status_msg = ""
	_refresh_stage()
	_refresh_detail()
	AudioDir.play_ui("toggle")

func _untry_slot(slot: String) -> void:
	try_on[slot] = str(Save.data.get("equipped", {}).get(slot, ""))
	_status_msg = ""
	_refresh_stage()
	_refresh_detail()
	AudioDir.play_ui("toggle")

func _equip_piece(pid: String) -> void:
	if not Save.owns_piece(pid):
		_status_msg = Loc.t("wardrobe.insufficient")
		_refresh_detail()
		return
	Save.equip_piece(pid)
	try_on = Save.data.get("equipped", {}).duplicate(true)
	var p: Dictionary = Catalog.PIECE_BY_ID[pid]
	_status_msg = Loc.t("wardrobe.equipped_toast", {"name": Loc.content_name(p)})
	AudioDir.play_ui("success")
	_refresh_all()

func _unequip_slot(slot: String) -> void:
	Save.unequip_slot(slot)
	try_on = Save.data.get("equipped", {}).duplicate(true)
	_status_msg = Loc.t("wardrobe.unequip_toast")
	AudioDir.play_ui("toggle")
	_refresh_all()

func _equip_cat(cid: String) -> void:
	if not Save.owns_cat(cid):
		return
	Save.equip_cat(cid)
	try_on = Save.data.get("equipped", {}).duplicate(true)
	preview_cat = cid
	_status_msg = Loc.t("wardrobe.equipped_toast", {"name": str(Catalog.cat(cid).get("name", cid))})
	AudioDir.play_ui("success")
	_refresh_all()

func _try_cat(cid: String) -> void:
	preview_cat = cid
	try_on = Save.data.get("equipped", {}).duplicate(true)
	_refresh_stage()
	_refresh_detail()
	_refresh_list()
	AudioDir.play_ui("toggle")

func _equip_trail(tid: String) -> void:
	if not Save.owns_trail(tid):
		return
	Save.equip_trail(tid)
	_status_msg = Loc.t("wardrobe.trail_equipped", {"name": Loc.content_name(Catalog.TRAIL_BY_ID[tid])})
	AudioDir.play_ui("success")
	_refresh_all()

func _reset_try() -> void:
	try_on = Save.data.get("equipped", {}).duplicate(true)
	preview_cat = str(Save.data.get("equipped", {}).get("cat", preview_cat))
	_status_msg = Loc.t("wardrobe.unequip_toast")
	_refresh_all()

func _buy(offer_id: String) -> void:
	var res: Dictionary = Save.purchase_offer(offer_id)
	if res.get("ok", false):
		var o: Dictionary = res.get("offer", {})
		AudioDir.play_ui("success")
		if str(o.get("kind", "")) == "cat":
			_status_msg = Loc.t("wardrobe.unlocked_cat", {"name": str(o.get("name", ""))})
			selected_cat = str(o.get("ref", selected_cat))
			try_on = Save.data.get("equipped", {}).duplicate(true)
			preview_cat = selected_cat
		elif str(o.get("kind", "")) == "set":
			_status_msg = Loc.t("wardrobe.buy_success")
		else:
			_status_msg = Loc.t("wardrobe.buy_success")
		_refresh_all()
	else:
		var reason := str(res.get("reason", "invalid"))
		AudioDir.play_ui("error")
		if reason == "insufficient":
			_status_msg = Loc.t("wardrobe.insufficient")
		elif reason == "owned_fully":
			_status_msg = Loc.t("wardrobe.owned_fully")
		else:
			_status_msg = Loc.t("wardrobe.owned_error")
		_refresh_detail()
		coins_label.text = str(int(Save.data.get("coins", 0)))
