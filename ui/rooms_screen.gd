extends Control
## Co-op Rooms: create / join private six-hex loopback rooms (authoritative room service
## from server/), see players, start a local climb with pals, or join an offline fallback.
## Online public rooms / Steam lobbies are config-gated and clearly explained as staging.

var app: Node
var client: Node = null
var code_input: LineEdit
var status_label: Label
var players_box: VBoxContainer
var code_label: Label
var room_panel: VBoxContainer
var action_box: HBoxContainer
var local_players := 4
var _status := ""
var _error := ""
var _busy := false
var _poll := 0.0

const CoopScript := preload("res://game/coop/coop_client.gd")

func setup(p_app: Node, payload: Dictionary = {}) -> void:
	app = p_app
	name = "RoomsScreen"
	local_players = clampi(int(payload.get("players", 4)), 2, 4)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	UIKit.focus_first(get_tree(), self)

func _ts() -> float:
	return clampf(float(Settings.get_value("text_scale", 1.0)), 0.85, 1.35)

func _build() -> void:
	var scrim := ColorRect.new()
	scrim.color = Color(UIKit.OVERLAY_INK.r, UIKit.OVERLAY_INK.g, UIKit.OVERLAY_INK.b, 0.34)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)
	var top := UIKit.hbox(12)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 48; top.offset_right = -48; top.offset_top = 30
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	top.add_child(UIKit.button(Loc.t("common.back"), {"kind": "secondary", "icon": "back", "size": "md", "on_press": func(): _leave_and_home()}))
	top.add_child(UIKit.spacer(4, 0))
	var tt := UIKit.vbox(0)
	tt.add_child(UIKit.label(Loc.t("rooms.title"), {"font": "display", "size": int(38 * _ts()), "weight": 600, "color": UIKit.INK}))
	tt.add_child(UIKit.label(Loc.t("rooms.subtitle"), {"size": 14, "weight": 600, "color": UIKit.INK_SOFT}))
	top.add_child(tt)
	top.add_child(UIKit.spacer(1, 0))
	top.add_child(UIKit.coin_chip(int(Save.data.get("coins", 0))))

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.offset_top = 70
	center.offset_bottom = -24
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var row := UIKit.hbox(20)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(row)

	# left: create / join / local co-op
	var left := UIKit.backdrop_panel({"pad": 26, "radius": 28, "shadow_size": 26})
	left.custom_minimum_size = Vector2(540, 0)
	left.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(left)
	var lv := UIKit.vbox(12)
	left.add_child(lv)
	lv.add_child(UIKit.label(Loc.t("rooms.create"), {"font": "display", "size": int(26 * _ts()), "weight": 600, "color": UIKit.INK}))
	lv.add_child(UIKit.label(Loc.t("rooms.online_title") + " — " + Loc.t("rooms.online_body"), {"size": 13, "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "width": 480, "line_spacing": 3}))
	lv.add_child(UIKit.button(Loc.t("rooms.create"), {"kind": "primary", "icon": "controller", "size": "lg", "full_width": true, "on_press": func(): _create_room()}))
	var join_row := UIKit.hbox(8)
	code_input = LineEdit.new()
	code_input.placeholder_text = Loc.t("rooms.code_placeholder")
	code_input.max_length = 6
	code_input.custom_minimum_size = Vector2(190, 52)
	code_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_input.add_theme_font_override("font", UIKit.font("body", 700))
	code_input.add_theme_font_size_override("font_size", 20)
	code_input.add_theme_color_override("font_color", UIKit.INK)
	code_input.add_theme_color_override("font_placeholder_color", UIKit.INK_FAINT)
	code_input.add_theme_stylebox_override("normal", UIKit.stylebox(UIKit.SURFACE, 14, UIKit.LINE_STRONG, 2, 12))
	code_input.add_theme_stylebox_override("focus", UIKit.stylebox(UIKit.SURFACE, 14, UIKit.FOCUS, 2, 12))
	code_input.text_changed.connect(func(t: String): code_input.text = _clean_code(t); code_input.caret_column = code_input.text.length())
	code_input.text_submitted.connect(func(_t): _join_room())
	join_row.add_child(code_input)
	join_row.add_child(UIKit.button(Loc.t("rooms.join_btn"), {"kind": "mint", "icon": "play", "size": "md", "on_press": func(): _join_room()}))
	lv.add_child(join_row)
	lv.add_child(UIKit.label(Loc.t("rooms.offline_fallback"), {"size": 12, "weight": 600, "color": UIKit.INK_SOFT, "wrap": true, "width": 480}))
	lv.add_child(_divider())
	lv.add_child(UIKit.label(Loc.t("rooms.local_title"), {"font": "display", "size": int(24 * _ts()), "weight": 600, "color": UIKit.INK}))
	lv.add_child(UIKit.label(Loc.t("rooms.start_local_desc"), {"size": 13, "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "width": 480, "line_spacing": 3}))
	var seats := UIKit.hbox(8)
	seats.add_child(UIKit.label(Loc.t("rooms.local_seats"), {"size": 14, "weight": 700, "color": UIKit.INK}))
	for n in [2, 3, 4]:
		var on: bool = local_players == int(n)
		var b := UIKit.button(str(n), {"kind": "primary" if on else "secondary", "size": "sm", "min_width": 58, "on_press": func():
			local_players = int(n)
			_rebuild()})
		seats.add_child(b)
	seats.add_child(UIKit.spacer(1, 0))
	seats.add_child(UIKit.button(Loc.t("rooms.start_local"), {"kind": "honey", "icon": "play", "size": "md", "on_press": func(): app.start_local_coop(local_players)}))
	lv.add_child(seats)

	# right: room status
	var right := UIKit.backdrop_panel({"pad": 26, "radius": 28, "shadow_size": 26})
	right.custom_minimum_size = Vector2(600, 0)
	right.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(right)
	var rv := UIKit.vbox(10)
	right.add_child(rv)
	room_panel = rv
	_build_room_panel()

func _divider() -> ColorRect:
	var c := ColorRect.new()
	c.custom_minimum_size.y = 1
	c.color = UIKit.LINE
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

func _clean_code(t: String) -> String:
	var out := ""
	for ch in t.to_upper():
		if "0123456789ABCDEF".contains(ch) and out.length() < 6:
			out += ch
	return out

func _build_room_panel() -> void:
	for ch in room_panel.get_children():
		room_panel.remove_child(ch)
		ch.queue_free()
	var room: Dictionary = client.get_room() if client != null and is_instance_valid(client) else {}
	var in_room := not room.is_empty() and bool(client.is_in_room()) if client != null and is_instance_valid(client) else false
	var head := UIKit.hbox(10)
	head.add_child(UIKit.badge("controller", UIKit.ROSE_SOFT, UIKit.ROSE_PRESS, 46))
	var hv := UIKit.vbox(0)
	hv.add_child(UIKit.label(Loc.t("rooms.players") if in_room else Loc.t("coop.lobby"), {"font": "display", "size": int(26 * _ts()), "weight": 600, "color": UIKit.INK}))
	if in_room:
		var code := str(room.get("code", client.get_code()))
		hv.add_child(UIKit.label(Loc.t("rooms.code") + ": " + code, {"size": 15, "weight": 700, "color": UIKit.INK_SOFT}))
	else:
		hv.add_child(UIKit.label(Loc.t("rooms.waiting") if _busy else Loc.t("rooms.online_title"), {"size": 13, "weight": 600, "color": UIKit.INK_SOFT}))
	head.add_child(hv)
	head.add_child(UIKit.spacer(1, 0))
	if in_room:
		head.add_child(UIKit.button(Loc.t("rooms.copy"), {"kind": "ghost", "icon": "check", "size": "sm", "on_press": func():
			DisplayServer.clipboard_set(str(room.get("code", client.get_code())))
			_status = Loc.t("common.copied")
			_build_room_panel()}))
	room_panel.add_child(head)
	if in_room:
		var code_pill := UIKit.panel({"bg": UIKit.HONEY_SOFT, "border": Color("#F0D08C"), "border_w": 1, "radius": 18, "pad": 14, "shadow": false})
		var ch := UIKit.hbox(12)
		code_pill.add_child(ch)
		ch.add_child(UIKit.icon("paw", 26, UIKit.HONEY_DARK))
		var code_big := UIKit.label(str(room.get("code", client.get_code())), {"font": "display", "size": int(38 * _ts()), "weight": 600, "color": Color("#5A3B0C")})
		ch.add_child(code_big)
		ch.add_child(UIKit.spacer(1, 0))
		if bool(room.get("offline", false)) or (client != null and client.is_offline()):
			ch.add_child(UIKit.chip(Loc.t("home.offline"), {"icon": "globe", "bg": UIKit.SURFACE, "fg": UIKit.INK_SOFT, "size": 12}))
		else:
			ch.add_child(UIKit.chip("loopback", {"icon": "check_circle", "bg": UIKit.SUCCESS_SOFT, "fg": Color("#1E6E51"), "size": 12}))
		room_panel.add_child(code_pill)
		# players
		var players: Array = room.get("players", [])
		var my_id := str(room.get("you", ""))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		room_panel.add_child(grid)
		for i in maxi(4, players.size()):
			var card := UIKit.panel({"bg": UIKit.SURFACE if i < players.size() else UIKit.SURFACE_ALT, "border": UIKit.LINE, "border_w": 1, "radius": 14, "pad": 10, "shadow": false})
			card.custom_minimum_size = Vector2(252, 58)
			var ph := UIKit.hbox(8)
			card.add_child(ph)
			if i < players.size():
				var pl: Dictionary = players[i]
				var cat_id := str(pl.get("cat_id", "tigrou"))
				ph.add_child(UIKit.badge("cat", UIKit.team_accent(cat_id).lerp(Color("#FFF4DF"), 0.3), UIKit.team_accent(cat_id).darkened(0.35), 34))
				var pv := UIKit.vbox(0)
				var nm := str(pl.get("display_name", pl.get("name", "Kitten")))
				pv.add_child(UIKit.label(nm + (" (" + Loc.t("rooms.you") + ")" if str(pl.get("player_id", "")) == my_id or str(pl.get("id", "")) == my_id else ""), {"size": 14, "weight": 700, "color": UIKit.INK}))
				pv.add_child(UIKit.label(("Host · " if bool(pl.get("is_host", pl.get("host", false))) or str(pl.get("player_id", pl.get("id", ""))) == str(room.get("host_player_id", "")) else "") + str(Catalog.cat(cat_id).get("name", cat_id)), {"size": 11, "weight": 600, "color": UIKit.INK_SOFT}))
				ph.add_child(pv)
			else:
				ph.add_child(UIKit.badge("paw", UIKit.SURFACE_ALT, UIKit.INK_FAINT, 34))
				ph.add_child(UIKit.label(Loc.t("rooms.not_ready") if i == players.size() else Loc.t("rooms.waiting"), {"size": 13, "weight": 600, "color": UIKit.INK_FAINT}))
			grid.add_child(card)
		room_panel.add_child(UIKit.label(Loc.t("rooms.waiting") if players.size() < 2 else Loc.t("rooms.claim_hint"), {"size": 12, "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "width": 540}))
		var actions := UIKit.hbox(8)
		actions.add_child(UIKit.button(Loc.t("rooms.host_action"), {"kind": "primary", "icon": "play", "size": "md", "on_press": func(): _start_from_room(players.size()), "full_width": true}))
		actions.add_child(UIKit.button(Loc.t("rooms.leave"), {"kind": "secondary", "icon": "back", "size": "md", "on_press": func(): _leave_room(), "full_width": true}))
		room_panel.add_child(actions)
	else:
		var empty := UIKit.panel({"bg": UIKit.SURFACE_ALT, "border": UIKit.LINE, "border_w": 1, "radius": 18, "pad": 20, "shadow": false})
		var ev := UIKit.vbox(8)
		empty.add_child(ev)
		ev.add_child(UIKit.label(Loc.t("loading.title") if _busy else Loc.t("rooms.online_title"), {"size": 17, "weight": 700, "color": UIKit.INK}))
		ev.add_child(UIKit.label(Loc.t("rooms.connecting") if _busy else Loc.t("rooms.online_body"), {"size": 13, "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "width": 510, "line_spacing": 3}))
		if _error != "":
			ev.add_child(UIKit.chip(_error, {"icon": "close", "bg": UIKit.DANGER_SOFT, "fg": Color("#8E2A25"), "size": 12}))
		room_panel.add_child(empty)
		room_panel.add_child(UIKit.label(Loc.t("rooms.claim_hint"), {"size": 12, "weight": 500, "color": UIKit.INK_SOFT, "wrap": true, "width": 540}))
	if _status != "":
		room_panel.add_child(UIKit.chip(_status, {"icon": "check", "bg": UIKit.SUCCESS_SOFT, "fg": Color("#1E6E51"), "size": 12}))

func _ensure_client(offline_fallback: bool) -> Node:
	# The co-op adapter is installed as /root/CoopNet (MultiplayerAPI path convention).
	var existing := get_tree().root.get_node_or_null("CoopNet")
	if existing != null and is_instance_valid(existing) and existing.has_method("connect_and_create") and existing != client:
		existing.queue_free()
		await get_tree().process_frame
	if client == null or not is_instance_valid(client):
		var cat := str(Save.data.get("equipped", {}).get("cat", "tigrou"))
		client = CoopScript.install(get_tree(), str(Save.data.get("profile_name", "Kitten")), cat, str(Save.data.get("equipped", {}).get("head", "")))
		client.enable_offline_fallback = offline_fallback
		client.connect_timeout_s = 2.2
		client.reconnect_attempts = 2
		client.connection_state_changed.connect(_on_conn_state)
		client.room_joined.connect(_on_room)
		client.room_updated.connect(_on_room)
		client.offline_started.connect(_on_offline)
		client.server_error.connect(_on_error)
		client.room_left.connect(_on_left)
	client.enable_offline_fallback = offline_fallback
	return client

func _create_room() -> void:
	if _busy:
		return
	_busy = true; _error = ""; _status = ""
	_build_room_panel()
	await _ensure_client(true)
	client.connect_and_create("127.0.0.1", 28700, "")

func _join_room() -> void:
	if _busy:
		return
	var code := _clean_code(code_input.text)
	if code.length() != 6:
		_error = Loc.t("rooms.error_code")
		_build_room_panel()
		AudioDir.play_ui("error")
		return
	_busy = true; _error = ""; _status = ""
	_build_room_panel()
	await _ensure_client(false)
	client.connect_and_join("127.0.0.1", 28700, code)

func _on_conn_state(state: String) -> void:
	if state in ["connected", "in_room", "offline", "unavailable", "disconnected"]:
		pass

func _on_room(room: Dictionary) -> void:
	_busy = false
	_error = ""
	_status = ""
	_build_room_panel()

func _on_offline(reason: String) -> void:
	_busy = false
	_status = "Local fallback room (" + reason + ")"
	_build_room_panel()

func _on_error(code: String, _req: String) -> void:
	_busy = false
	match code:
		"invalid_code", "room_not_found": _error = Loc.t("rooms.error_invalid")
		"room_full": _error = Loc.t("rooms.error_room_full")
		"bad_code": _error = Loc.t("rooms.error_code")
		_: _error = Loc.t("rooms.error_connection")
	AudioDir.play_ui("error")
	_build_room_panel()

func _on_left(_reason: String) -> void:
	_busy = false
	_status = Loc.t("rooms.left", {"code": client.get_code() if client != null else ""}) if _reason == "" else Loc.t("rooms.disconnected")
	_build_room_panel()

func _leave_room() -> void:
	if client != null and is_instance_valid(client):
		client.leave_room()
	_busy = false
	_status = ""
	_build_room_panel()

func _start_from_room(n: int) -> void:
	var count := clampi(maxi(2, n), 2, 4)
	if client != null and is_instance_valid(client) and client.is_connected_to_service():
		client.report_progress(0, 0, 0, "")
	app.start_local_coop(count)

func _leave_and_home() -> void:
	if client != null and is_instance_valid(client) and client.is_in_room():
		client.leave_room()
	app.go_home()

func _rebuild() -> void:
	app.show_screen("rooms", {"players": local_players})

func _process(delta: float) -> void:
	_poll += delta
	if _poll > 0.4:
		_poll = 0.0
		if _busy and client != null and is_instance_valid(client):
			var st := str(client.get_state_name())
			if st in ["unavailable", "disconnected", "offline", "in_room"] and not client.is_offline():
				_busy = false
				_build_room_panel()

func _exit_tree() -> void:
	if client != null and is_instance_valid(client):
		if client.is_in_room():
			client.leave_room()
		client.queue_free()
		client = null
