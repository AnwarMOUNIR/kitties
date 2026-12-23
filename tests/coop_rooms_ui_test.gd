extends Node
## Rooms-screen headless integration test (ui/rooms_screen.gd vs the real hub server).
##
## Runs the real `ui/rooms_screen.gd` control headless against a real
## `server/run_coop_server.gd` hub on 127.0.0.1:28700 (the address the Rooms
## screen uses), and verifies the UI actually creates/joins/draws rooms and
## falls back offline:
##   1. Rooms screen instantiates headless and starts with no client/room.
##   2. `_create_room()` creates a real hub room; the code, host card, "(You)"
##      label and offline/loopback chip are drawn from the adapter snapshot.
##   3. A second real client (separate SceneMultiplayer API) joins by code; the
##      open Rooms screen redraws with 2 players (ProbePaw + host).
##   4. Joining through the UI code field after leaving works; host migrates to
##      the earlier-connected seat; UI redraws correctly.
##   5. Joining a well-formed unknown code through the UI surfaces a visible
##      error and does not enter a room.
##   6. With the hub stopped, `_create_room()` falls back to a clearly labelled
##      OFFLINE room (room.offline, code OFFLINE, offline chip) and clears busy.
##   7. Hub server log clean; full room code not logged.
##
## Run:
##   python tools\coop_rooms_ui_test.py   (recommended; generates the tiny harness scene)
##   Godot --headless --path . res://dist/coop/harness/rooms_ui_test.tscn -- --log-dir=<abs redo-state/coop>
## The script runs as a scene (not --script) so project autoloads (Loc/Save/Catalog/
## Settings/AudioDir) exist exactly as they do in the real game shell.
## Logs: <log-dir>/coop_rooms_ui_test.log, coop_rooms_ui_test_result.json,
##       server-rooms-ui.log (+ .ready.json). Exit 0 on PASS.

const Protocol = preload("res://game/coop/coop_protocol.gd")
const CoopClient = preload("res://game/coop/coop_client.gd")
const ROOMS_PORT := 28700
const PROBE_NAME := "ProbePaw"

class StubApp extends Node:
	var calls: Array = []
	func start_local_coop(players: int) -> void:
		calls.append("start_local_coop:%d" % players)
	func go_home() -> void:
		calls.append("go_home")
	func show_screen(id: String, payload: Dictionary = {}) -> void:
		calls.append("show_screen:%s" % id)

var _root_dir: String = ""
var _exe: String = ""
var _log_dir: String = ""
var _log_lines: Array[String] = []
var _checks_total: int = 0
var _checks_passed: int = 0
var _failures: Array[String] = []
var _started_ms: int = 0
var _probe: Node = null
var _probe_holder: Node = null
var _probe_joined: Array = []
var _probe_errors: Array = []
var _probe_resumed: Array = []


func _ready() -> void:
	_run()


func _run() -> void:
	await get_tree().process_frame
	_started_ms = Time.get_ticks_msec()
	_root_dir = ProjectSettings.globalize_path("res://").simplify_path()
	if _root_dir.ends_with("/"):
		_root_dir = _root_dir.substr(0, _root_dir.length() - 1)
	var log_arg := ""
	var exe_arg := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--log-dir="):
			log_arg = arg.get_slice("=", 1)
		elif arg.begins_with("--godot-exe="):
			exe_arg = arg.get_slice("=", 1)
	_log_dir = log_arg if not log_arg.is_empty() else _root_dir.path_join("redo-state/coop")
	DirAccess.make_dir_recursive_absolute(_log_dir)
	_exe = _resolve_exe(exe_arg)
	_write("COOP_ROOMS_UI_TEST start")
	_write("  godot=%s" % str(Engine.get_version_info().get("string", "?")))
	_write("  project=%s" % _root_dir)
	_write("  server_exe=%s" % _exe)
	_write("  log_dir=%s" % _log_dir)
	_write("  hub=%s:%d" % [Protocol.LOOPBACK_HOST, ROOMS_PORT])
	if not FileAccess.file_exists(_exe):
		_check("server executable exists", false, _exe)
		await _finish(false, {})
		return
	if not ResourceLoader.exists("res://ui/rooms_screen.gd"):
		_check("ui/rooms_screen.gd exists", false)
		await _finish(false, {})
		return
	var server: Dictionary = await _start_server("rooms-ui", [
		"--port", str(ROOMS_PORT),
		"--bind", Protocol.LOOPBACK_HOST,
		"--reconnect-grace-ms", "8000",
	])
	if not server.has("ready"):
		_check("hub server becomes ready on 127.0.0.1:28700", false, "port may be in use; see %s" % server.get("log_path", ""))
		await _finish(false, server)
		return
	_check("hub server ready on 127.0.0.1:28700", int(server.ready.get("port", 0)) == ROOMS_PORT, str(server.ready))
	await _run_ui_flow(server)


func _run_ui_flow(server: Dictionary) -> void:
	var app := StubApp.new()
	app.name = "StubApp"
	get_tree().root.add_child(app)
	var rooms_script: Script = load("res://ui/rooms_screen.gd")
	var screen: Control = rooms_script.new()
	screen.name = "RoomsScreenTest"
	get_tree().root.add_child(screen)
	screen.setup(app, {"players": 4})
	await get_tree().process_frame
	await get_tree().process_frame
	_check("ui: RoomsScreen instantiates headless with stub app", screen != null and screen.get_parent() == get_tree().root and screen.client == null and get_tree().root.get_node_or_null("CoopNet") == null, "client=%s coopnet=%s" % [str(screen.client), str(get_tree().root.get_node_or_null("CoopNet"))])
	var first_texts := _collect_texts(screen)
	_check("ui: initial Rooms screen draws title/actions", not first_texts.is_empty() and first_texts.size() > 3, "texts=%d" % first_texts.size())

	# --- 1. create through the UI ---
	screen._create_room()
	var created: bool = await _wait(func() -> bool: return screen.client != null and is_instance_valid(screen.client) and screen.client.is_in_room(), 9.0)
	_check("ui create: Rooms screen creates a hub room", created, "state=%s busy=%s" % [_client_state(screen), str(screen.get("_busy"))])
	var code_a: String = str(screen.client.get_code()) if created else ""
	var host_pid: String = str(screen.client.get_player_id()) if created else ""
	_check("ui create: real hub room code is six uppercase hex", Protocol.is_valid_code(code_a), code_a)
	_check("ui create: adapter is online (not offline fallback)", created and not screen.client.is_offline() and bool(screen.client.is_host()), "offline=%s host=%s" % [str(screen.client.is_offline()) if created else "?", str(screen.client.is_host()) if created else "?"])
	_check("ui create: busy flag cleared after join", created and not bool(screen.get("_busy")), "busy=%s" % str(screen.get("_busy")))
	var texts_a := _collect_texts(screen)
	_check("ui create: room code drawn in the room panel", _texts_contain(texts_a, code_a), "texts=" + _clip(texts_a))
	_check("ui create: host card shows name, Host and (You)", _texts_contain(texts_a, "Host") and _texts_contain(texts_a, "(You)"), "texts=" + _clip(texts_a))
	_check("ui create: loopback chip drawn for online room", _texts_contain(texts_a, "loopback"), "texts=" + _clip(texts_a))

	# --- 2. second real client joins; host screen redraws ---
	var probe_joined: bool = await _join_probe_client(code_a)
	_check("probe: second real client joins hub room by code", probe_joined and _probe.is_in_room() and _probe.get_code() == code_a and not _probe_errors.has("room_not_found"), "state=%s errors=%s" % [_probe.get_state_name(), str(_probe_errors)])
	var saw_two: bool = await _wait(func() -> bool: return screen.client.get_room().get("players", []).size() == 2 and _texts_contain(_collect_texts(screen), PROBE_NAME), 6.0)
	_check("ui redraw: host screen updates to two players after join", saw_two, "players=%s texts=%s" % [str(screen.client.get_room().get("players", []).size()), _clip(_collect_texts(screen))])
	var texts_two := _collect_texts(screen)
	_check("ui redraw: joiner name and code drawn on host screen", _texts_contain(texts_two, PROBE_NAME) and _texts_contain(texts_two, code_a), "texts=" + _clip(texts_two))
	_check("ui redraw: host still marked Host and (You)", _texts_contain(texts_two, "Host") and _texts_contain(texts_two, "(You)"), "texts=" + _clip(texts_two))

	# --- 3. leave then join through the UI code field ---
	screen._leave_room()
	var left_ok: bool = await _wait(func() -> bool: return screen.client != null and not screen.client.is_in_room() and _probe.is_in_room(), 5.0)
	_check("ui join: leaving via UI removes host from room; probe stays", left_ok, "host_in_room=%s probe_in_room=%s" % [str(screen.client.is_in_room()) if screen.client != null else "?", str(_probe.is_in_room())])
	screen.code_input.text = code_a
	screen._join_room()
	var rejoined: bool = await _wait(func() -> bool: return screen.client != null and screen.client.is_in_room() and screen.client.get_code() == code_a and _texts_contain(_collect_texts(screen), PROBE_NAME), 9.0)
	_check("ui join: entering code and pressing Join enters the existing room", rejoined, "state=%s error=%s busy=%s" % [_client_state(screen), str(screen.get("_error")), str(screen.get("_busy"))])
	if rejoined:
		var players: Array = screen.client.get_room().get("players", [])
		_check("ui join: room now holds probe + host", players.size() == 2 and screen.client.get_room().get("you", "") == screen.client.get_player_id(), "players=%d you=%s" % [players.size(), str(screen.client.get_room().get("you", ""))])
		_check("ui join: host migrated to earlier-connected probe", bool(_probe.is_host()) and not bool(screen.client.is_host()), "probe_host=%s screen_host=%s" % [str(_probe.is_host()), str(screen.client.is_host())])
		var texts_rejoin := _collect_texts(screen)
		_check("ui join: host marker and (You) redrawn after host migration", _texts_contain(texts_rejoin, "Host") and _texts_contain(texts_rejoin, "(You)") and not bool(screen.get("_busy")), "texts=" + _clip(texts_rejoin))

	# --- 4. invalid / unknown code through the UI ---
	screen._leave_room()
	await _wait(func() -> bool: return screen.client != null and not screen.client.is_in_room(), 5.0)
	screen.code_input.text = "FEDCBA"
	screen._join_room()
	var err_shown: bool = await _wait(func() -> bool: return not bool(screen.get("_busy")) and str(screen.get("_error")) != "" and screen.client != null and not screen.client.is_in_room(), 6.0)
	var err_text: String = str(screen.get("_error"))
	_check("ui join: unknown six-hex code shows a visible error and stays out of the room", err_shown and not screen.client.is_in_room(), "error='%s' busy=%s state=%s" % [err_text, str(screen.get("_busy")), _client_state(screen)])
	_check("ui join: error chip drawn in room panel", err_shown and _texts_contain(_collect_texts(screen), err_text), "texts=" + _clip(_collect_texts(screen)))

	# --- 5. offline fallback with hub stopped ---
	_probe.disconnect_service(false)
	await _stop_server(server)
	await _sleep_ms(400)
	screen._create_room()
	var went_offline: bool = await _wait(func() -> bool: return screen.client != null and is_instance_valid(screen.client) and screen.client.is_in_room() and screen.client.is_offline() and not bool(screen.get("_busy")), 9.0)
	_check("ui offline: create with hub stopped falls back to local offline room", went_offline, "state=%s offline=%s in_room=%s busy=%s error=%s" % [_client_state(screen), str(screen.client.is_offline()) if screen.client != null else "?", str(screen.client.is_in_room()) if screen.client != null else "?", str(screen.get("_busy")), str(screen.get("_error"))])
	if went_offline:
		_check("ui offline: room is labelled OFFLINE", screen.client.get_code() == "OFFLINE" and bool(screen.client.get_room().get("offline", false)) and bool(screen.client.is_host()), "code=%s room=%s" % [screen.client.get_code(), _clip(_collect_texts(screen))])
		var texts_off := _collect_texts(screen)
		_check("ui offline: offline chip and OFFLINE code drawn", _texts_contain(texts_off, "OFFLINE") and _texts_contain(texts_off, Loc.t("home.offline")), "expected_chip='%s' texts=%s" % [Loc.t("home.offline"), _clip(texts_off)])
		_check("ui offline: host card shows (You) in offline room", _texts_contain(texts_off, "(You)") and _texts_contain(texts_off, "Host"), "texts=" + _clip(texts_off))

	# --- cleanup ---
	if screen != null and is_instance_valid(screen):
		screen.queue_free()
	if _probe_holder != null and is_instance_valid(_probe_holder):
		_probe_holder.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	var server_log := _read_file(server.log_path)
	var server_log_clean := server_log.contains("COOP_SERVER_READY") and not server_log.contains("SCRIPT ERROR") and not server_log.contains("ERROR:")
	_check("hub: rooms-ui server log saved and clean", server_log_clean, _first_error_line(server_log))
	_check("hub: full room code never logged verbatim by server", not server_log.contains(code_a), "room code appeared in server log")
	await _finish(true, server)


func _join_probe_client(code: String) -> bool:
	_probe_holder = Node.new()
	_probe_holder.name = "JoinProbe"
	get_tree().root.add_child(_probe_holder)
	await get_tree().process_frame
	var api := SceneMultiplayer.new()
	api.root_path = "/root/JoinProbe"
	get_tree().set_multiplayer(api, "/root/JoinProbe")
	_probe = CoopClient.new()
	_probe.name = "CoopNet"
	_probe.display_name = PROBE_NAME
	_probe.cat_id = "mochi"
	_probe.cosmetic_id = ""
	_probe.enable_offline_fallback = false
	_probe.auto_reconnect = false
	_probe.connect_timeout_s = 2.0
	_probe_holder.add_child(_probe)
	_probe.room_joined.connect(func(room: Dictionary) -> void: _probe_joined.append(room))
	_probe.session_resumed.connect(func(room: Dictionary) -> void: _probe_resumed.append(room))
	_probe.server_error.connect(func(err_code: String, _req: String) -> void: _probe_errors.append(err_code))
	_probe.connect_and_join(Protocol.LOOPBACK_HOST, ROOMS_PORT, code)
	return await _wait(func() -> bool: return _probe.is_in_room() and _probe.get_code() == code, 7.0)

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _collect_texts(node: Node) -> Array:
	var out: Array = []
	_collect_texts_rec(node, out)
	return out


func _collect_texts_rec(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is Label or child is Button or child is LinkButton or child is CheckButton:
			var t := str(child.get("text"))
			if not t.is_empty():
				out.append(t)
		elif child is RichTextLabel:
			var rt := str(child.get("text"))
			if not rt.is_empty():
				out.append(rt)
		elif child is LineEdit:
			var le := str(child.get("text"))
			if not le.is_empty():
				out.append(le)
		_collect_texts_rec(child, out)


func _texts_contain(texts: Array, needle: String) -> bool:
	if needle.is_empty():
		return false
	for t in texts:
		if str(t).contains(needle):
			return true
	return false


func _clip(texts: Array, limit: int = 12) -> String:
	var shown: Array = []
	for i in range(mini(texts.size(), limit)):
		shown.append(str(texts[i]).replace("\n", " ").substr(0, 60))
	return "[" + " | ".join(shown) + "]"


func _client_state(screen: Control) -> String:
	if screen == null or screen.client == null or not is_instance_valid(screen.client):
		return "<none>"
	return str(screen.client.get_state_name())


func _resolve_exe(exe_arg: String) -> String:
	if not exe_arg.is_empty():
		return exe_arg
	var env_exe := OS.get_environment("KITTEN_GODOT_EXE")
	if not env_exe.is_empty():
		return env_exe
	for name in ["Godot_v4.7.2-stable_win64.exe", "Godot_v4.7.2-stable_win64_console.exe"]:
		var candidate := _root_dir.path_join(name)
		if FileAccess.file_exists(candidate):
			return candidate
	return OS.get_executable_path()


func _start_server(name: String, extra_args: Array) -> Dictionary:
	var ready_path := _log_dir.path_join("server-%s.ready.json" % name)
	var log_path := _log_dir.path_join("server-%s.log" % name)
	for stale in [ready_path, log_path]:
		if FileAccess.file_exists(stale):
			DirAccess.remove_absolute(stale)
	var args: Array = [
		"--headless",
		"--path", _root_dir,
		"--log-file", log_path,
		"--script", "res://server/run_coop_server.gd",
		"--",
	]
	args.append_array(extra_args)
	args.append_array(["--ready-file", ready_path])
	var pid := OS.create_process(_exe, args, false)
	var server := {"name": name, "pid": pid, "ready_path": ready_path, "log_path": log_path}
	if pid <= 0:
		_check("server %s spawns" % name, false, "OS.create_process failed")
		return server
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline:
		if FileAccess.file_exists(ready_path):
			var text := FileAccess.get_file_as_string(ready_path).strip_edges()
			if not text.is_empty():
				var parsed: Variant = JSON.parse_string(text)
				if typeof(parsed) == TYPE_DICTIONARY:
					server["ready"] = parsed
					_write("server[%s] ready pid=%d %s" % [name, pid, str(parsed)])
					return server
		if not OS.is_process_running(pid):
			break
		await get_tree().process_frame
	_write("server[%s] failed to become ready. log:\n%s" % [name, _read_file(log_path)])
	return server


func _stop_server(server: Dictionary) -> void:
	var pid: int = int(server.get("pid", 0))
	if pid <= 0 or not OS.is_process_running(pid):
		return
	OS.kill(pid)
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and OS.is_process_running(pid):
		await get_tree().process_frame
	if OS.is_process_running(pid):
		OS.execute("taskkill", ["/PID", str(pid), "/T", "/F"], [])


func _write(text: String) -> void:
	print(text)
	_log_lines.append(text)


func _check(name: String, condition: bool, detail: String = "") -> bool:
	_checks_total += 1
	if condition:
		_checks_passed += 1
		_write("[PASS] " + name)
		return true
	var line := name if detail.is_empty() else "%s :: %s" % [name, detail]
	_failures.append(line)
	_write("[FAIL] " + line)
	return false


func _wait(predicate: Callable, timeout_s: float = 5.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(predicate.call()):
			return true
		await get_tree().process_frame
	return bool(predicate.call())


func _sleep_ms(ms: int) -> void:
	var deadline := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _read_file(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


func _first_error_line(text: String) -> String:
	for line in text.split("\n"):
		if line.contains("ERROR") or line.contains("SCRIPT ERROR"):
			return line
	return ""


func _write_file(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("could not write " + path)
		return
	file.store_string(text)
	file.close()


func _finish(server_ok: bool, _server: Dictionary) -> void:
	var duration := float(Time.get_ticks_msec() - _started_ms) / 1000.0
	var passed := _failures.is_empty() and _checks_total > 0 and _checks_passed == _checks_total
	_write("")
	if passed:
		_write("COOP_ROOMS_UI_TEST PASS checks=%d/%d duration_s=%.1f" % [_checks_passed, _checks_total, duration])
	else:
		_write("COOP_ROOMS_UI_TEST FAIL checks=%d/%d failures=%d duration_s=%.1f" % [_checks_passed, _checks_total, _failures.size(), duration])
		for failure in _failures:
			_write("  FAILED: " + failure)
	var summary := {
		"pass": passed,
		"checks_total": _checks_total,
		"checks_passed": _checks_passed,
		"failures": _failures,
		"duration_s": duration,
		"port": ROOMS_PORT,
		"server_log": _log_dir.path_join("server-rooms-ui.log"),
		"godot": str(Engine.get_version_info().get("string", "")),
		"project_dir": _root_dir,
		"finished_at_utc": Time.get_datetime_string_from_system(true),
	}
	_write_file(_log_dir.path_join("coop_rooms_ui_test_result.json"), JSON.stringify(summary, "  ") + "\n")
	_write_file(_log_dir.path_join("coop_rooms_ui_test.log"), "\n".join(_log_lines) + "\n")
	get_tree().quit(0 if passed else 1)
