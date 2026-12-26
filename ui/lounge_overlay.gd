extends Control
## Lounge HUD + treat counter modal. Sits over the live walkable LoungeWorld.
## Clean overlay: title + subtitles top-left, coins top-right, one prompt pill and a
## compact action bar at the bottom; all stations are also reachable with E/X in-world.

var app: Node
var world: LoungeWorld
var lounge: Dictionary = {}
var from_run := false
var coins_label: Label
var prompt_pill: PanelContainer
var prompt_label: Label
var prompt_key: Label
var toast_box: VBoxContainer
var modal_root: Control
var modal_kind := ""
var modal_panel: PanelContainer
var _prompt := ""
var _error_msg := ""
var _had_control := true
var _modal_was_open := false

func setup(p_app: Node, p_world: LoungeWorld, p_lounge: Dictionary, p_from_run: bool) -> void:
	app = p_app
	world = p_world
	lounge = p_lounge
	from_run = p_from_run
	name = "LoungeOverlay"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	if world != null:
		world.prompt_changed.connect(_on_prompt)
		world.interaction.connect(_on_world_interaction)
		world.emote_wheel_requested.connect(func(): app.open_lounge_emote_wheel())
	Save.coins_changed.connect(func(_a, _r): _refresh_coins())

func _ts() -> float:
	return clampf(float(Settings.get_value("text_scale", 1.0)), 0.85, 1.35)

func _build() -> void:
	var accent := Color(str(lounge.get("accent", "#F0A7B8")))
	# top-left title bar
	var top := UIKit.hbox(10)
	top.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top.offset_left = 40; top.offset_top = 30
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	var back := UIKit.button(Loc.t("lounge.leave"), {"kind": "secondary", "icon": "back", "size": "md", "no_focus": true, "on_press": func(): _do_action("leave")})
	top.add_child(back)
	var title_panel := UIKit.backdrop_panel({"pad": 0, "radius": 24, "shadow_size": 20})
	top.add_child(title_panel)
	var hs := UIKit.hbox(10)
	title_panel.add_child(hs)
	var sb: StyleBoxFlat = title_panel.get_theme_stylebox("panel")
	sb.content_margin_left = 14; sb.content_margin_right = 20; sb.content_margin_top = 8; sb.content_margin_bottom = 8
	hs.add_child(UIKit.badge("heart" if world == null or world.lounge_id != "piano-den" else "music", accent.lerp(Color("#FFF4DF"), 0.2), accent.darkened(0.42), 42))
	var tv := UIKit.vbox(0)
	tv.add_child(UIKit.label(Loc.content_name(lounge), {"font": "display", "size": int(26 * _ts()), "weight": 600, "color": UIKit.INK}))
	tv.add_child(UIKit.label(Loc.content_sub(lounge), {"size": 12, "weight": 600, "color": UIKit.INK_SOFT}))
	hs.add_child(tv)
	# top-right coins + player chip
	var tr := UIKit.hbox(8)
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr.offset_right = -40; tr.offset_top = 30
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tr)
	tr.add_child(UIKit.chip(Loc.t("lounge.local_coop", {"n": 1 + min(3, int(Game.get("local_pals")) if Game.get("local_pals") != null else 0)}), {"icon": "controller", "bg": Color("#FFF8EEF2"), "fg": UIKit.INK_SOFT, "size": 12, "border": Color("#EBD9C5"), "border_w": 1}))
	var cp := UIKit.panel({"bg": Color("#FFF8EEF2"), "radius": 999, "pad": 0, "border": Color("#EBD9C5"), "border_w": 1, "shadow": true, "shadow_size": 12})
	var csb: StyleBoxFlat = cp.get_theme_stylebox("panel")
	csb.content_margin_left = 12; csb.content_margin_right = 16; csb.content_margin_top = 8; csb.content_margin_bottom = 8
	var ch := UIKit.hbox(6)
	cp.add_child(ch)
	ch.add_child(UIKit.icon("coin", 22, UIKit.HONEY_DARK))
	coins_label = UIKit.label(str(int(Save.data.get("coins", 0))), {"size": 18, "weight": 700, "color": Color("#6B470F")})
	ch.add_child(coins_label)
	tr.add_child(cp)

	# toasts (above bottom bar)
	toast_box = UIKit.vbox(8)
	toast_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	toast_box.offset_bottom = -126
	toast_box.alignment = BoxContainer.ALIGNMENT_END
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast_box)

	# prompt pill (centre bottom, above bar)
	prompt_pill = UIKit.panel({"bg": Color("#FFF8EEF4"), "radius": 999, "pad": 0, "border": Color("#EBD9C5"), "border_w": 1, "shadow": true, "shadow_size": 14})
	prompt_pill.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt_pill.grow_vertical = Control.GROW_DIRECTION_BEGIN
	prompt_pill.offset_bottom = -104
	prompt_pill.visible = false
	prompt_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(prompt_pill)
	var ph := UIKit.hbox(8)
	ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_pill.add_child(ph)
	var psb: StyleBoxFlat = prompt_pill.get_theme_stylebox("panel")
	psb.content_margin_left = 10; psb.content_margin_right = 18; psb.content_margin_top = 8; psb.content_margin_bottom = 8
	ph.add_child(UIKit.badge("paw", UIKit.ROSE, UIKit.WHITE, 32))
	var keyp := PanelContainer.new()
	keyp.add_theme_stylebox_override("panel", UIKit.stylebox(UIKit.HONEY_SOFT, 10, Color("#F0D08C"), 1, 0))
	var ksb: StyleBoxFlat = keyp.get_theme_stylebox("panel")
	ksb.content_margin_left = 10; ksb.content_margin_right = 10; ksb.content_margin_top = 4; ksb.content_margin_bottom = 4
	keyp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_key = UIKit.label(InputSetup.glyph("interact"), {"size": 14, "weight": 700, "color": Color("#6B470F")})
	keyp.add_child(prompt_key)
	ph.add_child(keyp)
	prompt_label = UIKit.label("", {"size": 16, "weight": 700, "color": UIKit.INK})
	ph.add_child(prompt_label)

	# bottom action bar: clickable with a visible cursor, and labelled with keyboard
	# shortcuts because the mouse is captured for third-person look while walking.
	var bar := UIKit.panel({"bg": Color("#FFF8EEF5"), "radius": 999, "pad": 0, "border": Color("#EBD9C5"), "border_w": 1, "shadow": true, "shadow_size": 18})
	bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_bottom = -26
	add_child(bar)
	var bh := UIKit.hbox(6)
	bar.add_child(bh)
	var bsb: StyleBoxFlat = bar.get_theme_stylebox("panel")
	bsb.content_margin_left = 12; bsb.content_margin_right = 12; bsb.content_margin_top = 8; bsb.content_margin_bottom = 8
	bh.add_child(_keycap("T"))
	bh.add_child(UIKit.button(Loc.t("lounge.treats"), {"kind": "primary", "icon": "cookie", "size": "sm", "no_focus": true, "on_press": func(): _open_treats()}))
	bh.add_child(_keycap("F9"))
	bh.add_child(UIKit.button(Loc.t("lounge.photo"), {"kind": "secondary", "icon": "camera", "size": "sm", "no_focus": true, "on_press": func(): _do_action("photo")}))
	bh.add_child(_keycap("M"))
	bh.add_child(UIKit.button(Loc.t("lounge.wardrobe"), {"kind": "secondary", "icon": "hanger", "size": "sm", "no_focus": true, "on_press": func(): _do_action("mirror")}))
	bh.add_child(_keycap("G"))
	bh.add_child(UIKit.button(Loc.t("lounge.piano" if world != null and world.lounge_id == "piano-den" else "lounge.feature.music"), {"kind": "secondary", "icon": "music", "size": "sm", "no_focus": true, "on_press": func(): _do_action("music")}))
	bh.add_child(_keycap("Esc"))
	bh.add_child(UIKit.button(Loc.t("lounge.leave"), {"kind": "ghost", "icon": "back", "size": "sm", "no_focus": true, "on_press": func(): _do_action("leave")}))

	# compact controls hint (bottom-left), keeps the captured-mouse control model discoverable
	var hint := UIKit.panel({"bg": Color("#FFF8EED9"), "radius": 999, "pad": 0, "border": Color("#EBD9C5"), "border_w": 1, "shadow": true, "shadow_size": 10})
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint.offset_left = 40
	hint.offset_bottom = -30
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)
	var hsb: StyleBoxFlat = hint.get_theme_stylebox("panel")
	hsb.content_margin_left = 14; hsb.content_margin_right = 16; hsb.content_margin_top = 6; hsb.content_margin_bottom = 6
	var hh := UIKit.hbox(6)
	hh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_child(hh)
	var hi := UIKit.icon("controller", 16, UIKit.INK_SOFT)
	hi.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hh.add_child(hi)
	hh.add_child(UIKit.label(_controls_hint_text(), {"size": 11, "weight": 600, "color": UIKit.INK_SOFT}))

	modal_root = Control.new()
	modal_root.name = "LoungeModals"
	modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_root.visible = false
	add_child(modal_root)

func _keycap(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", UIKit.stylebox(Color("#FFF4DF"), 8, Color("#D9B98E"), 1, 0))
	var sb: StyleBoxFlat = p.get_theme_stylebox("panel")
	sb.content_margin_left = 7; sb.content_margin_right = 7; sb.content_margin_top = 2; sb.content_margin_bottom = 2
	p.add_child(UIKit.label(text, {"size": 11, "weight": 700, "color": Color("#7A5A44")}))
	return p

func _controls_hint_text() -> String:
	if Loc.is_fr():
		return "ZQSD : marcher · Souris : viser · Espace : saut · E : agir · V : recentrer"
	return "WASD: move · Mouse: look · Space: jump · E: interact · V: recenter"

func _refresh_coins() -> void:
	if coins_label != null:
		coins_label.text = str(int(Save.data.get("coins", 0)))

func _on_prompt(text: String, kind: String) -> void:
	_prompt = text
	if prompt_pill == null:
		return
	prompt_pill.visible = text != "" and modal_kind == ""
	if text != "":
		prompt_label.text = text
		prompt_key.text = InputSetup.glyph("interact")

func _on_world_interaction(kind: String) -> void:
	_do_action(kind)

func _do_action(kind: String) -> void:
	match kind:
		"treats":
			_open_treats()
		"photo":
			if modal_kind != "":
				return
			app.take_lounge_photo()
		"mirror", "wardrobe":
			if modal_kind != "":
				return
			app.open_wardrobe_from_lounge(world.lounge_id, from_run)
		"music", "piano":
			if modal_kind != "":
				return
			world.music_corner()
		"leave":
			if modal_kind == "treats":
				close_modal()
				return
			app.leave_lounge()

func toast(text: String, kind: String = "info") -> void:
	if toast_box == null:
		return
	var cfg := {"info": ["paw", UIKit.SURFACE, UIKit.INK, UIKit.LINE], "success": ["check_circle", UIKit.SUCCESS_SOFT, Color("#1E6E51"), Color("#BFE5D6")], "warning": ["chase", UIKit.WARNING_SOFT, Color("#6B3A08"), Color("#E8A44A")]}
	var c: Array = cfg.get(kind, cfg["info"])
	var p := UIKit.panel({"bg": c[1], "radius": 999, "pad": 0, "border": c[3], "border_w": 1, "shadow": true, "shadow_size": 12})
	var sb: StyleBoxFlat = p.get_theme_stylebox("panel")
	sb.content_margin_left = 14; sb.content_margin_right = 18; sb.content_margin_top = 8; sb.content_margin_bottom = 8
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := UIKit.hbox(8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(h)
	h.add_child(UIKit.icon(c[0], 18, c[2]))
	h.add_child(UIKit.label(text, {"size": 15, "weight": 700, "color": c[2]}))
	toast_box.add_child(p)
	var tw := create_tween()
	tw.tween_interval(2.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.35)
	tw.tween_callback(p.queue_free)

# ---------------------------------------------------------------------------
# Treat counter modal
# ---------------------------------------------------------------------------

func _open_treats() -> void:
	if modal_kind != "":
		return
	modal_kind = "treats"
	_enter_modal_state()
	_clear_modal()
	modal_root.visible = true
	var scrim := ColorRect.new()
	scrim.color = Color(UIKit.OVERLAY_INK.r, UIKit.OVERLAY_INK.g, UIKit.OVERLAY_INK.b, 0.55)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_root.add_child(scrim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_root.add_child(center)
	modal_panel = UIKit.backdrop_panel({"pad": 26, "radius": 28, "shadow_size": 34})
	modal_panel.custom_minimum_size = Vector2(1020, 0)
	center.add_child(modal_panel)
	_build_treats_content()
	if prompt_pill != null:
		prompt_pill.visible = false

## Modal state: show the cursor so the treat cards/Close button can be clicked, and
## freeze the cat so captured-mouse WASD does not walk it around behind the scrim.
func _enter_modal_state() -> void:
	_modal_was_open = true
	if world != null and is_instance_valid(world) and world.player != null and is_instance_valid(world.player):
		_had_control = world.player.control_enabled
		world.player.control_enabled = false
		world.player.velocity = Vector3.ZERO
		world.player.set_external_input(Vector2.ZERO, false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _leave_modal_state() -> void:
	if world != null and is_instance_valid(world) and world.player != null and is_instance_valid(world.player):
		world.player.control_enabled = _had_control
	_restore_lounge_mouse()

func _restore_lounge_mouse() -> void:
	# AppShell owns mouse capture for the lounge (and keeps it visible in QA modes /
	# photo mode); when the app has no such hook fall back to CAPTURED in real play.
	if app != null and is_instance_valid(app) and app.has_method("restore_lounge_mouse"):
		app.restore_lounge_mouse()
		return
	if not _is_qa_like() and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _is_qa_like() -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-"):
			return true
	return false

func _build_treats_content() -> void:
	for ch in modal_panel.get_children():
		modal_panel.remove_child(ch)
		ch.queue_free()
	var root := UIKit.vbox(12)
	modal_panel.add_child(root)
	var top := UIKit.hbox(12)
	top.add_child(UIKit.badge("cookie", UIKit.HONEY_SOFT, UIKit.HONEY_DARK, 50))
	var tv := UIKit.vbox(0)
	tv.add_child(UIKit.label(Loc.t("lounge.treats"), {"font": "display", "size": int(30 * _ts()), "weight": 600, "color": UIKit.INK}))
	tv.add_child(UIKit.label(Loc.t("lounge.share_note"), {"size": 13, "weight": 500, "color": UIKit.INK_SOFT}))
	top.add_child(tv)
	top.add_child(UIKit.spacer(1, 0))
	top.add_child(UIKit.coin_chip(int(Save.data.get("coins", 0))))
	top.add_child(UIKit.button(Loc.t("common.close"), {"kind": "ghost", "icon": "close", "size": "sm", "on_press": func(): close_modal()}))
	root.add_child(top)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 470
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	root.add_child(scroll)
	var list := UIKit.vbox(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for t in Catalog.TREATS:
		list.add_child(_treat_row(t, false))
	var pr := UIKit.hbox(8)
	pr.add_child(UIKit.label(Loc.t("lounge.shared").to_upper(), {"size": 12, "weight": 700, "color": UIKit.INK_FAINT}))
	pr.add_child(UIKit.spacer(1, 0))
	list.add_child(pr)
	for p in Catalog.PLATTERS:
		list.add_child(_treat_row(p, true))

func _treat_row(t: Dictionary, is_platter: bool) -> PanelContainer:
	var accent := Color(str(t.get("accent", "#F2B8C4")))
	var tid := str(t["id"])
	var price := int(t.get("price", 0))
	var icon_name := "platter" if is_platter else {"biscuit": "biscuit", "fish": "fish", "drop": "heart", "cookie": "cookie", "kiwi": "kiwi", "honey": "honey", "boba": "boba"}.get(str(t.get("icon", "biscuit")), "biscuit")
	var card := UIKit.panel({"bg": UIKit.SURFACE, "border": UIKit.LINE, "border_w": 1, "radius": 16, "pad": 12, "shadow": false})
	var row := UIKit.hbox(12)
	card.add_child(row)
	row.add_child(UIKit.badge(icon_name, accent.lerp(Color("#FFF4DF"), 0.25), accent.darkened(0.42), 44))
	var v := UIKit.vbox(0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UIKit.label(Loc.content_name(t), {"size": 16, "weight": 700, "color": UIKit.INK}))
	v.add_child(UIKit.label(Loc.content_blurb(t), {"size": 12, "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "width": 430}))
	row.add_child(v)
	if price == 0:
		row.add_child(UIKit.chip(Loc.t("common.free"), {"icon": "heart", "bg": UIKit.MINT_SOFT, "fg": Color("#1E6E60"), "size": 12}))
	else:
		row.add_child(UIKit.chip(str(price), {"icon": "coin", "bg": UIKit.HONEY_SOFT, "fg": Color("#6B470F"), "size": 13}))
	var can := int(Save.data.get("coins", 0)) >= price
	row.add_child(UIKit.button(Loc.t("common.buy") if price > 0 else Loc.t("common.confirm"), {"kind": "primary" if can else "secondary", "icon": "coin" if price > 0 else "heart", "size": "sm", "min_width": 112, "on_press": func(): _buy_treat(t, is_platter)}))
	return card

func _buy_treat(t: Dictionary, is_platter: bool) -> void:
	var tid := str(t["id"])
	var offer_id := ("platter:" if is_platter else "treat:") + tid
	var price := int(t.get("price", 0))
	# The plain biscuit is always free; it has no store offer id, so grant it directly.
	var res: Dictionary = {"ok": true} if price <= 0 else Save.purchase_offer(offer_id)
	if not res.get("ok", false):
		AudioDir.play_ui("error")
		var msg := Loc.t("wardrobe.insufficient") if str(res.get("reason", "")) == "insufficient" else Loc.t("wardrobe.owned_error")
		toast(msg, "warning")
		if _error_msg == "":
			_error_msg = msg
		return
	_refresh_coins()
	world.react_treat(tid, is_platter)
	if is_platter:
		Save.record_stat("treats_eaten", 2)
		toast(Loc.t("lounge.platter_shared", {"name": Loc.content_name(t)}), "success")
	else:
		Save.record_stat("treats_eaten", 1)
		toast(Loc.t("lounge.treat_eaten", {"name": Loc.content_name(t)}), "success")
	close_modal()

func close_modal() -> void:
	var was_open := modal_kind != ""
	modal_kind = ""
	_clear_modal()
	if was_open or _modal_was_open:
		_modal_was_open = false
		_leave_modal_state()
	if prompt_pill != null and _prompt != "":
		prompt_pill.visible = true

func _clear_modal() -> void:
	if modal_root == null:
		return
	for ch in modal_root.get_children():
		modal_root.remove_child(ch)
		ch.queue_free()
	modal_root.visible = false
	modal_panel = null

func is_modal_open() -> bool:
	return modal_kind != ""

# ---------------------------------------------------------------------------
# Keyboard shortcuts (captured mouse): T treats · M mirror · G music · Esc closes
# the treat modal; E/X station interaction comes through PlayerController.interacted.
# F9 photo and Esc-to-leave are handled by PlayerController / AppShell.
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not visible or world == null or not is_instance_valid(world):
		return
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	var k: int = ke.physical_keycode
	if k == 0:
		k = ke.keycode
	if modal_kind != "":
		if k == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			close_modal()
		return
	var acted := true
	match k:
		KEY_T:
			_do_action("treats")
		KEY_M:
			_do_action("mirror")
		KEY_G, KEY_J:
			if world != null and world.prompt_kind == "music":
				_do_action("music")
			else:
				acted = false
		_:
			acted = false
	if acted:
		get_viewport().set_input_as_handled()
