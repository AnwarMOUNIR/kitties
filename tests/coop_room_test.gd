extends SceneTree
## Kitten Tower co-op room loopback test (4 real clients against the real server).
##
## Run at project root:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . \
##       --script res://tests/coop_room_test.gd -- --log-dir=<abs redo-state/coop>
##
## What it proves (all through the actual server process and real ENet loopback):
##  1. Offline fallback when the service is unreachable; unavailable state when
##     fallback is disabled; offline progress/claim validation.
##  2. Hub mode (one ENet server, several rooms):
##     - create with a random six-hex code, join by code up to 4 seats,
##     - invalid / short / unknown codes and full-room rejection,
##     - shared climb state (section, checkpoint, coins, treats) broadcast to
##       all members and validated (skip/range/duplicate/delta checks),
##     - exclusive prop/piano claims: grant, conflict, independent key ids,
##       renew, release, not-holder denial, TTL expiry and re-claim,
##     - two rooms on the same hub are isolated (state, claims, broadcasts),
##     - seat reconnect with resume token (same player id, state preserved,
##       claims released on drop, live updates resume),
##     - automatic reconnect after a transport drop,
##     - host migration on leave and on disconnect, host-only close, room removal,
##     - request flood rate limiting.
##  3. Loopback shard mode: six-hex code -> deterministic loopback port, single
##     forced-code room, state/claim contention, wrong-code rejection.
##  4. Exported server entry scene (`res://server/server_entry.tscn`, root node
##     named "CoopNet"): the same entry the Linux headless build switches to
##     when the `coop_server` feature tag is present, booted as the main scene
##     via `--path . res://server/server_entry.tscn`.
##
## Logs: <log-dir>/coop_room_test.log, coop_room_test_result.json,
##       server-hub.log, server-shard.log, server-entry.log (+ ready json).
##       Exit 0 on PASS.
## The test only uses local loopback ports 28731 / 28759 / 28742 / 28797 / 28798.

const Protocol = preload("res://game/coop/coop_protocol.gd")
const CoopClient = preload("res://game/coop/coop_client.gd")

const HUB_HOST := "127.0.0.1"
const HUB_PORT := 28731
const SHARD_CODE := "A1B2C3"  # 0xA1B2C3 % 1000 = 59 -> port 28759
const SHARD_PORT := 28759
const ENTRY_PORT := 28742
const UNUSED_PORT_A := 28797
const UNUSED_PORT_B := 28798

var _root_dir: String = ""
var _exe: String = ""
var _log_dir: String = ""
var _log_lines: Array[String] = []
var _checks_total: int = 0
var _checks_passed: int = 0
var _failures: Array[String] = []
var _cap: Dictionary = {}
var _clients: Dictionary = {}
var _holders: Dictionary = {}
var _servers: Array = []
var _server_logs: Array[String] = []
var _started_ms: int = 0
var _fatal: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	_started_ms = Time.get_ticks_msec()
	_root_dir = ProjectSettings.globalize_path("res://").simplify_path()
	if _root_dir.ends_with("/"):
		_root_dir = _root_dir.substr(0, _root_dir.length() - 1)
	var exe_arg := ""
	var log_arg := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--godot-exe="):
			exe_arg = arg.get_slice("=", 1)
		elif arg.begins_with("--log-dir="):
			log_arg = arg.get_slice("=", 1)
	_log_dir = log_arg if not log_arg.is_empty() else _root_dir.path_join("redo-state/coop")
	DirAccess.make_dir_recursive_absolute(_log_dir)
	_exe = _resolve_exe(exe_arg)
	_write("COOP_ROOM_TEST start")
	_write("  godot=%s" % str(Engine.get_version_info().get("string", "?")))
	_write("  project=%s" % _root_dir)
	_write("  server_exe=%s" % _exe)
	_write("  log_dir=%s" % _log_dir)
	_write("  hub_port=%d shard_code=%s shard_port=%d" % [HUB_PORT, SHARD_CODE, SHARD_PORT])
	_write("  entry_port=%d" % ENTRY_PORT)
	if not FileAccess.file_exists(_exe):
		_check("server executable exists", false, _exe)
		await _finish()
		return
	_make_clients()
	await _phase_offline()
	if not _fatal:
		await _phase_hub()
	if not _fatal:
		await _phase_shard()
	if not _fatal:
		await _phase_entry_scene()
	await _finish()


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


func _make_clients() -> void:
	var specs := [
		[1, "Miette", "miette", "hat-ribbon"],
		[2, "Tigrou", "tigrou", "scarf-red"],
		[3, "Button", "button", ""],
		[4, "Flocon", "flocon", "socks-cream"],
		[5, "Citron", "citron", ""],
	]
	for spec in specs:
		var index: int = int(spec[0])
		var holder := Node.new()
		holder.name = "C%d" % index
		root.add_child(holder)
		var api := SceneMultiplayer.new()
		api.root_path = "/root/C%d" % index
		set_multiplayer(api, "/root/C%d" % index)
		var client: Node = CoopClient.new()
		client.name = "CoopNet"
		client.display_name = str(spec[1])
		client.cat_id = str(spec[2])
		client.cosmetic_id = str(spec[3])
		client.enable_offline_fallback = false
		client.auto_reconnect = false
		client.connect_timeout_s = 2.0
		holder.add_child(client)
		_holders[index] = holder
		_clients[index] = client
		_cap[client] = _new_cap()
		_wire(client)


func _wire(client: Node) -> void:
	client.connection_state_changed.connect(func(state: String) -> void:
		_cap[client].states.append(state)
	)
	client.room_joined.connect(func(room: Dictionary) -> void:
		_cap[client].joined.append(room)
	)
	client.room_updated.connect(func(room: Dictionary) -> void:
		_cap[client].updated.append(room)
	)
	client.session_resumed.connect(func(room: Dictionary) -> void:
		_cap[client].resumed.append(room)
	)
	client.room_left.connect(func(reason: String) -> void:
		_cap[client].left.append(reason)
	)
	client.claim_result.connect(func(result: Dictionary) -> void:
		_cap[client].claims.append(result)
	)
	client.server_error.connect(func(code: String, request: String) -> void:
		_cap[client].errors.append({"code": code, "request": request})
	)
	client.offline_started.connect(func(reason: String) -> void:
		_cap[client].offline.append(reason)
	)
	client.reconnecting.connect(func(attempt: int, total: int) -> void:
		_cap[client].reconnects.append({"attempt": attempt, "total": total})
	)
	client.pong_received.connect(func(payload: Dictionary) -> void:
		_cap[client].pongs.append(payload)
	)


func _new_cap() -> Dictionary:
	return {
		"states": [],
		"joined": [],
		"updated": [],
		"resumed": [],
		"left": [],
		"claims": [],
		"errors": [],
		"offline": [],
		"reconnects": [],
		"pongs": [],
	}


func _reset(client: Node) -> void:
	_cap[client] = _new_cap()

# ---------------------------------------------------------------------------
# Phase 1 — offline fallback and unavailable state
# ---------------------------------------------------------------------------

func _phase_offline() -> void:
	_write("")
	_write("--- Phase 1: offline fallback / unavailable service")
	var c5: Node = _clients[5]
	_reset(c5)
	c5.enable_offline_fallback = true
	c5.auto_reconnect = false
	c5.connect_timeout_s = 1.0
	c5.connect_and_create(HUB_HOST, UNUSED_PORT_A)
	var went_offline: bool = await _wait(func() -> bool: return c5.is_offline() and not _cap[c5].joined.is_empty(), 6.0)
	_check("offline: unreachable service falls back to local solo room", went_offline, "state=%s errors=%s" % [c5.get_state_name(), str(_cap[c5].errors)])
	_check("offline: offline_started reason reported", not _cap[c5].offline.is_empty(), str(_cap[c5].offline))
	_check("offline: room is labelled offline with OFFLINE code", bool(c5.get_room().get("offline", false)) and c5.get_code() == "OFFLINE", str(c5.get_room().get("code")))
	_check("offline: local player is host", c5.is_host() and c5.get_player_id() == "local" and c5.get_room().players.size() == 1, str(c5.get_room().players))
	_reset(c5)
	c5.report_progress(1, 1, 3, "cookie")
	await _wait(func() -> bool: return not _cap[c5].updated.is_empty(), 2.0)
	_check("offline: progress applies locally", _state_is(c5.get_state(), 1, 1, 3, 1) and str(c5.get_state().treats[0]) == "cookie", str(c5.get_state()))
	await _expect_error(c5, "progress_out_of_range", func() -> void: c5.report_progress(5, -1, 0, ""), "offline: progress validation rejects section skips")
	await _expect_error(c5, "treat_already_taken", func() -> void: c5.report_progress(-1, -1, 0, "cookie"), "offline: duplicate treat rejected")
	_reset(c5)
	c5.claim("piano")
	await _wait(func() -> bool: return not _cap[c5].claims.is_empty(), 2.0)
	var cr: Dictionary = _last_claim(c5)
	_check("offline: claim granted to local player", bool(cr.get("ok", false)) and str(cr.get("holder", "")) == "local" and c5.get_claims().has("piano"), str(cr))
	_reset(c5)
	c5.claim("piano")
	await _wait(func() -> bool: return not _cap[c5].claims.is_empty(), 2.0)
	_check("offline: re-claim renews own claim", bool(_last_claim(c5).get("renewed", false)), str(_last_claim(c5)))
	_reset(c5)
	c5.release("piano")
	await _wait(func() -> bool: return not _cap[c5].claims.is_empty(), 2.0)
	_check("offline: release frees claim", bool(_last_claim(c5).get("released", false)) and not c5.get_claims().has("piano"), str(_last_claim(c5)))
	_reset(c5)
	c5.claim("wrapped-butter", 200)
	await _wait(func() -> bool: return c5.get_claims().has("wrapped-butter"), 2.0)
	var expired: bool = await _wait(func() -> bool: return not c5.get_claims().has("wrapped-butter"), 2.5)
	_check("offline: claim expires after TTL", expired, str(c5.get_claims()))
	_reset(c5)
	c5.leave_room()
	await _wait(func() -> bool: return not _cap[c5].left.is_empty(), 2.0)
	_check("offline: leave ends offline session", _cap[c5].left.has("left") and not c5.is_in_room() and c5.get_state_name() == "idle", "left=%s state=%s" % [str(_cap[c5].left), c5.get_state_name()])
	# Unavailable without fallback
	_reset(c5)
	c5.enable_offline_fallback = false
	c5.connect_timeout_s = 1.0
	c5.connect_and_create(HUB_HOST, UNUSED_PORT_B)
	var unavailable: bool = await _wait(func() -> bool: return c5.get_state_name() == "unavailable", 6.0)
	_check("unavailable: no fallback reports unavailable state", unavailable, "state=%s errors=%s" % [c5.get_state_name(), str(_cap[c5].errors)])
	_check("unavailable: offline_started not emitted", _cap[c5].offline.is_empty() and not c5.is_offline())
	_check("unavailable: service_unavailable error reported", _has_error(c5, "service_unavailable"), str(_cap[c5].errors))
	c5.disconnect_service(false)

# ---------------------------------------------------------------------------
# Phase 2 — hub mode with two isolated rooms
# ---------------------------------------------------------------------------

func _phase_hub() -> void:
	_write("")
	_write("--- Phase 2: hub mode, four clients, two rooms")
	for i in range(1, 6):
		var c: Node = _clients[i]
		_reset(c)
		c.enable_offline_fallback = false
		c.auto_reconnect = false
		c.connect_timeout_s = 2.0
	var c1: Node = _clients[1]
	var c2: Node = _clients[2]
	var c3: Node = _clients[3]
	var c4: Node = _clients[4]
	var c5: Node = _clients[5]
	var hub: Dictionary = await _start_server("hub", [
		"--port", str(HUB_PORT),
		"--bind", HUB_HOST,
		"--claim-ttl-ms", "400",
		"--reconnect-grace-ms", "8000",
		"--max-rooms", "8",
	])
	if not hub.has("ready"):
		_fatal = true
		return
	_check("hub: server ready file reports hub mode and port", str(hub.ready.get("mode", "")) == "hub" and int(hub.ready.get("port", 0)) == HUB_PORT, str(hub.ready))

	# --- create ---
	c1.connect_and_create(HUB_HOST, HUB_PORT)
	var joined1: bool = await _wait(func() -> bool: return not _cap[c1].joined.is_empty(), 5.0)
	_check("create: first client creates a room", joined1 and c1.is_in_room(), "state=%s errors=%s" % [c1.get_state_name(), str(_cap[c1].errors)])
	var code_a: String = c1.get_code()
	var p1: String = c1.get_player_id()
	_check("create: room code is six uppercase hex", Protocol.is_valid_code(code_a), code_a)
	_check("create: creator is host in slot 0", c1.is_host() and not p1.is_empty() and c1.get_room().players.size() == 1 and int(c1.get_room().players[0].slot) == 0, str(c1.get_room().players))
	_check("create: shared climb state starts fresh", _state_is(c1.get_state(), 0, 0, 0, 0), str(c1.get_state()))
	_check("create: snapshot exposes no resume token or peer id", not JSON.stringify(c1.get_room()).contains("resume_token") and not JSON.stringify(c1.get_room()).contains("peer_id"), "snapshot fields: " + str(c1.get_room().keys()))
	_check("create: server never sends its own welcome token in room updates", c1.get_room().players[0].get("resume_token", null) == null)

	# --- join x3 ---
	_reset(c1)
	c2.connect_and_join(HUB_HOST, HUB_PORT, code_a)
	var j2: bool = await _wait(func() -> bool: return not _cap[c2].joined.is_empty(), 5.0)
	_check("join: second client joins by six-hex code", j2 and c2.get_code() == code_a and not c2.is_host() and c2.get_player_id() != p1, "state=%s errors=%s" % [c2.get_state_name(), str(_cap[c2].errors)])
	var seen2: bool = await _wait(func() -> bool: return c1.get_room().players.size() == 2 and not _cap[c1].updated.is_empty(), 3.0)
	_check("join: host receives membership update", seen2, "players=%d updates=%d" % [c1.get_room().players.size(), _cap[c1].updated.size()])
	_reset(c1)
	c3.connect_and_join(HUB_HOST, HUB_PORT, code_a)
	await _wait(func() -> bool: return not _cap[c3].joined.is_empty(), 5.0)
	await _wait(func() -> bool: return c1.get_room().players.size() == 3, 3.0)
	_reset(c1)
	c4.connect_and_join(HUB_HOST, HUB_PORT, code_a)
	await _wait(func() -> bool: return not _cap[c4].joined.is_empty(), 5.0)
	var full: bool = await _wait(func() -> bool: return c1.get_room().players.size() == 4 and c2.get_room().players.size() == 4 and c4.is_in_room(), 3.0)
	_check("join: four clients fill the four-seat room", full and c4.is_in_room(), "c1=%d c2=%d c4=%s" % [c1.get_room().players.size(), c2.get_room().players.size(), c4.get_state_name()])
	var slots: Array = []
	for player in c1.get_room().players:
		slots.append(int(player.slot))
	slots.sort()
	_check("join: unique slots 0..3", slots == [0, 1, 2, 3], str(slots))
	_check("join: host flag only on creator", c1.is_host() and not c2.is_host() and not c3.is_host() and not c4.is_host())
	_check("join: profile fields reach peers (name, cat, cosmetic)", _player_field(c1, c2.get_player_id(), "cat_id") == "tigrou" and _player_field(c1, c2.get_player_id(), "display_name") == "Tigrou" and _player_field(c1, c2.get_player_id(), "cosmetic_id") == "scarf-red", str(c1.get_room().players))

	# --- invalid codes and full room ---
	c5.connect_service(HUB_HOST, HUB_PORT)
	var c5_up: bool = await _wait(func() -> bool: return c5.get_state_name() == "connected", 4.0)
	_check("join: peer connects to service without a room", c5_up and not c5.is_in_room(), c5.get_state_name())
	_reset(c5)
	await _expect_error(c5, "invalid_code", func() -> void: c5.join_room("ZZZZZZ"), "invalid: non-hex code rejected")
	await _expect_error(c5, "invalid_code", func() -> void: c5.join_room("ABC"), "invalid: short code rejected")
	await _expect_error(c5, "invalid_code", func() -> void: c5.join_room("12345G"), "invalid: code with a non-hex character rejected")
	await _expect_error(c5, "room_not_found", func() -> void: c5.join_room("FEDCBA"), "invalid: well-formed unknown code rejected")
	await _expect_error(c5, "room_not_found", func() -> void: c5.join_room("fedcba"), "invalid: lowercase normalizes then misses")
	await _expect_error(c5, "room_full", func() -> void: c5.join_room(code_a), "invalid: fifth player rejected from full room")
	_check("invalid: rejected joiner stays out of the room", not c5.is_in_room() and c5.get_state_name() == "connected", "state=%s room=%s" % [c5.get_state_name(), str(c5.get_room())])
	await _expect_error(c5, "not_in_room", func() -> void: c5.report_progress(0, -1, 1, ""), "validation: non-member cannot change shared state")
	await _expect_error(c5, "not_in_room", func() -> void: c5.claim("piano"), "validation: non-member cannot claim props")
	await _expect_error(c5, "not_in_room", func() -> void: c5.release("piano"), "validation: non-member cannot release props")
	await _expect_error(c5, "not_in_room", func() -> void: c5.close_room(), "validation: non-member cannot close a room")
	await _expect_error(c5, "not_in_room", func() -> void: c5.request_sync(), "validation: non-member sync rejected")

	# --- shared climb state ---
	_reset(c1)
	_reset(c2)
	_reset(c3)
	_reset(c4)
	c1.report_progress(1, 1, 10, "cookie")
	var st_ok: bool = await _wait(func() -> bool: return _all_state([c1, c2, c3, c4], 1, 1, 10, 1), 4.0)
	_check("state: C1 progress reaches all four clients", st_ok, _states_text([c1, c2, c3, c4]))
	c2.report_progress(-1, -1, 5, "milk")
	st_ok = await _wait(func() -> bool: return _all_state([c1, c2, c3, c4], 1, 1, 15, 2), 4.0)
	_check("state: C2 coins and treat merge into shared state", st_ok, _states_text([c1, c2, c3, c4]))
	c3.report_progress(2, 2, 20, "tart")
	st_ok = await _wait(func() -> bool: return _all_state([c1, c2, c3, c4], 2, 2, 35, 3), 4.0)
	_check("state: C3 advances section and checkpoint", st_ok, _states_text([c1, c2, c3, c4]))
	_reset(c4)
	await _expect_error(c4, "progress_out_of_range", func() -> void: c4.report_progress(5, -1, 0, ""), "validation: section jump above +1 rejected")
	await _expect_error(c4, "progress_out_of_range", func() -> void: c4.report_progress(-1, 9, 0, ""), "validation: checkpoint jump above +1 rejected")
	await _expect_error(c4, "coins_out_of_range", func() -> void: c4.report_progress(-1, -1, 26, ""), "validation: coin delta above per-report cap rejected")
	await _expect_error(c4, "coins_out_of_range", func() -> void: c4.report_progress(-1, -1, -5, ""), "validation: negative coin delta rejected")
	await _expect_error(c4, "treat_already_taken", func() -> void: c4.report_progress(-1, -1, 0, "cookie"), "validation: duplicate treat rejected")
	await _expect_error(c4, "invalid_treat", func() -> void: c4.report_progress(-1, -1, 0, "Bad Treat!"), "validation: malformed treat id rejected")
	await _sleep_ms(250)
	_check("validation: rejected progress leaves shared state unchanged", _state_is(c1.get_state(), 2, 2, 35, 3), str(c1.get_state()))
	var rev_before: int = int(c1.get_room().revision)
	_reset(c1)
	c1.report_progress(0, -1, 0, "")
	await _wait(func() -> bool: return not _cap[c1].updated.is_empty(), 2.0)
	_check("state: stale section report is a monotonic no-op", _state_is(c1.get_state(), 2, 2, 35, 3) and int(c1.get_room().revision) == rev_before, "state=%s rev=%d/%d" % [str(c1.get_state()), int(c1.get_room().revision), rev_before])

	# --- prop / piano contention claims ---
	_reset(c1)
	_reset(c2)
	_reset(c3)
	_reset(c4)
	var p2: String = c2.get_player_id()
	c2.claim("piano")
	await _wait(func() -> bool: return not _cap[c2].claims.is_empty(), 2.0)
	var cr: Dictionary = _last_claim(c2)
	_check("claim: first claimant granted exclusive piano", bool(cr.get("ok", false)) and str(cr.get("holder", "")) == p2 and not bool(cr.get("renewed", true)) and int(cr.get("expires_in_ms", 0)) > 0, str(cr))
	var shared_claim: bool = await _wait(func() -> bool: return _claim_holder(c1, "piano") == p2 and _claim_holder(c3, "piano") == p2 and _claim_holder(c4, "piano") == p2, 3.0)
	_check("claim: claim broadcast to all room members", shared_claim, "c1=%s c3=%s c4=%s" % [str(c1.get_claims()), str(c3.get_claims()), str(c4.get_claims())])
	_reset(c1)
	c1.claim("piano")
	await _wait(func() -> bool: return not _cap[c1].claims.is_empty(), 2.0)
	cr = _last_claim(c1)
	_check("claim: second cat denied while piano is owned", not bool(cr.get("ok", true)) and str(cr.get("error", "")) == "claim_conflict" and str(cr.get("holder", "")) == p2, str(cr))
	_reset(c1)
	c1.claim("piano:key-c4")
	await _wait(func() -> bool: return not _cap[c1].claims.is_empty(), 2.0)
	cr = _last_claim(c1)
	_check("claim: distinct piano key id is independently claimable", bool(cr.get("ok", false)) and str(cr.get("holder", "")) == c1.get_player_id(), str(cr))
	_reset(c1)
	c1.release("piano")
	await _wait(func() -> bool: return not _cap[c1].claims.is_empty(), 2.0)
	cr = _last_claim(c1)
	_check("release: non-holder cannot release another cat's claim", not bool(cr.get("ok", true)) and str(cr.get("error", "")) == "not_holder" and _claim_holder(c2, "piano") == p2, str(cr))
	_reset(c2)
	c2.claim("piano")
	await _wait(func() -> bool: return not _cap[c2].claims.is_empty(), 2.0)
	cr = _last_claim(c2)
	_check("claim: holder renews its own claim", bool(cr.get("ok", false)) and bool(cr.get("renewed", false)) and int(cr.get("expires_in_ms", 0)) > 0, str(cr))
	_reset(c2)
	c2.release("piano")
	await _wait(func() -> bool: return not _cap[c2].claims.is_empty(), 2.0)
	cr = _last_claim(c2)
	_check("release: holder releases piano", bool(cr.get("ok", false)) and bool(cr.get("released", false)), str(cr))
	var freed: bool = await _wait(func() -> bool: return c1.get_claims().is_empty() and c2.get_claims().is_empty() and c3.get_claims().is_empty(), 3.0)
	_check("release: claim removal broadcast to members", freed, str(c1.get_claims()))
	_reset(c1)
	c1.claim("piano")
	await _wait(func() -> bool: return not _cap[c1].claims.is_empty(), 2.0)
	cr = _last_claim(c1)
	_check("claim: piano claimable again after release", bool(cr.get("ok", false)) and str(cr.get("holder", "")) == c1.get_player_id(), str(cr))
	_reset(c1)
	c1.release("piano")
	await _wait(func() -> bool: return not _cap[c1].claims.is_empty(), 2.0)
	_reset(c3)
	c3.claim("wrapped-butter", 250)
	await _wait(func() -> bool: return not _cap[c3].claims.is_empty() and bool(_last_claim(c3).get("ok", false)), 2.0)
	var expired_remote: bool = await _wait(func() -> bool: return not c1.get_claims().has("wrapped-butter") and not c3.get_claims().has("wrapped-butter") and not c4.get_claims().has("wrapped-butter"), 3.0)
	_check("claim: claim expires after server TTL and is swept", expired_remote, "c1=%s c3=%s" % [str(c1.get_claims()), str(c3.get_claims())])
	_reset(c4)
	c4.claim("wrapped-butter")
	await _wait(func() -> bool: return not _cap[c4].claims.is_empty(), 2.0)
	cr = _last_claim(c4)
	_check("claim: expired prop claimable by another cat", bool(cr.get("ok", false)) and str(cr.get("holder", "")) == c4.get_player_id(), str(cr))
	_reset(c4)
	c4.release("wrapped-butter")
	await _wait(func() -> bool: return not _cap[c4].claims.is_empty(), 2.0)
	_reset(c1)
	c1.claim("Piano Key!")
	await _wait(func() -> bool: return not _cap[c1].claims.is_empty(), 2.0)
	cr = _last_claim(c1)
	_check("claim: malformed prop id rejected", not bool(cr.get("ok", true)) and str(cr.get("error", "")) == "invalid_prop", str(cr))

	# --- two-room isolation on the same hub ---
	_reset(c4)
	_reset(c1)
	c4.leave_room()
	var left4: bool = await _wait(func() -> bool: return _cap[c4].left.has("left") and c1.get_room().players.size() == 3, 3.0)
	_check("isolation: C4 leaves room A, host sees three players", left4 and not c4.is_in_room(), "left=%s players=%d" % [str(_cap[c4].left), c1.get_room().players.size()])
	_reset(c5)
	c5.create_room()
	var joined_b: bool = await _wait(func() -> bool: return not _cap[c5].joined.is_empty(), 4.0)
	var code_b: String = c5.get_code()
	_check("isolation: second room created on same hub with distinct code", joined_b and Protocol.is_valid_code(code_b) and code_b != code_a and c5.is_host(), "codeA=%s codeB=%s errors=%s" % [code_a, code_b, str(_cap[c5].errors)])
	_reset(c4)
	c4.join_room(code_b)
	var j4b: bool = await _wait(func() -> bool: return not _cap[c4].joined.is_empty() and c5.get_room().players.size() == 2, 4.0)
	_check("isolation: C4 joins room B", j4b and c4.get_code() == code_b and c5.get_room().players.size() == 2, "code=%s errors=%s" % [c4.get_code(), str(_cap[c4].errors)])
	_reset(c1)
	_reset(c2)
	_reset(c3)
	_reset(c4)
	_reset(c5)
	var rev_a: int = int(c1.get_room().revision)
	c5.report_progress(1, 1, 7, "cookie")
	c5.claim("piano", 5000)
	await _wait(func() -> bool: return _state_is(c5.get_state(), 1, 1, 7, 1) and _claim_holder(c5, "piano") == c5.get_player_id() and _claim_holder(c4, "piano") == c5.get_player_id(), 3.0)
	_check("isolation: room B state and claim applied inside room B", _state_is(c5.get_state(), 1, 1, 7, 1) and _claim_holder(c4, "piano") == c5.get_player_id(), "B state=%s claims=%s" % [str(c5.get_state()), str(c5.get_claims())])
	_reset(c4)
	c4.report_progress(-1, -1, 4, "tart")
	await _wait(func() -> bool: return _state_is(c5.get_state(), 1, 1, 11, 2), 3.0)
	await _sleep_ms(500)
	_check("isolation: room B broadcasts never reach room A clients", _cap[c1].updated.is_empty() and _cap[c2].updated.is_empty() and _cap[c3].updated.is_empty(), "updates c1=%d c2=%d c3=%d" % [_cap[c1].updated.size(), _cap[c2].updated.size(), _cap[c3].updated.size()])
	_check("isolation: room A state, claims and revision untouched by room B", int(c1.get_room().revision) == rev_a and _state_is(c1.get_state(), 2, 2, 35, 3) and c1.get_claims().is_empty(), "rev=%d/%d state=%s claims=%s" % [int(c1.get_room().revision), rev_a, str(c1.get_state()), str(c1.get_claims())])
	_reset(c1)
	c1.claim("piano", 5000)
	await _wait(func() -> bool: return not _cap[c1].claims.is_empty() and _claim_holder(c1, "piano") == c1.get_player_id() and _claim_holder(c5, "piano") == c5.get_player_id(), 3.0)
	var both_pianos: bool = bool(_last_claim(c1).get("ok", false)) and _claim_holder(c1, "piano") == c1.get_player_id() and _claim_holder(c5, "piano") == c5.get_player_id()
	_check("isolation: same prop id claimable independently in each room", both_pianos, "A claims=%s B claims=%s" % [str(c1.get_claims()), str(c5.get_claims())])
	_reset(c1)
	c1.release("piano")
	await _wait(func() -> bool: return not _cap[c1].claims.is_empty(), 2.0)
	_reset(c2)
	await _expect_error(c2, "already_in_room", func() -> void: c2.join_room(code_b), "isolation: member of A cannot join B without leaving A")
	_reset(c5)
	c5.release("piano")
	await _wait(func() -> bool: return not _cap[c5].claims.is_empty(), 2.0)
	_reset(c4)
	c4.leave_room()
	await _wait(func() -> bool: return _cap[c4].left.has("left"), 3.0)
	_reset(c4)
	c4.join_room(code_a)
	var rejoin4: bool = await _wait(func() -> bool: return not _cap[c4].joined.is_empty() and c1.get_room().players.size() == 4, 4.0)
	_check("isolation: C4 returns to room A, which still has four seats", rejoin4 and c4.get_code() == code_a and c1.get_room().players.size() == 4, "code=%s players=%d errors=%s" % [c4.get_code(), c1.get_room().players.size(), str(_cap[c4].errors)])

	# --- seat reconnect (explicit, non-host) ---
	var p2_before: String = c2.get_player_id()
	_reset(c2)
	c2.claim("giant-keyboard")
	await _wait(func() -> bool: return not _cap[c2].claims.is_empty() and _claim_holder(c1, "giant-keyboard") == p2_before, 3.0)
	_check("reconnect: C2 holds a claim before dropping", _claim_holder(c2, "giant-keyboard") == p2_before and bool(_last_claim(c2).get("ok", false)), str(c2.get_claims()))
	_reset(c1)
	_reset(c2)
	c2.disconnect_service(true)
	var dropped: bool = await _wait(func() -> bool: return c2.get_state_name() == "disconnected" and _player_connected(c1, p2_before) == false, 4.0)
	_check("reconnect: server marks seat disconnected and keeps it in grace", dropped, "state=%s players=%s" % [c2.get_state_name(), str(c1.get_room().players)])
	_check("reconnect: dropped player's claims are released immediately", not c1.get_claims().has("giant-keyboard") and c1.get_room().players.size() == 4, str(c1.get_claims()))
	_reset(c2)
	c2.resume_session()
	var resumed: bool = await _wait(func() -> bool: return not _cap[c2].resumed.is_empty() and c2.get_state_name() == "in_room", 5.0)
	_check("reconnect: resume restores the same seat and player id", resumed and c2.get_player_id() == p2_before and c2.get_code() == code_a, "state=%s pid=%s errors=%s" % [c2.get_state_name(), c2.get_player_id(), str(_cap[c2].errors)])
	_check("reconnect: shared state survives the drop", _state_is(c2.get_state(), 2, 2, 35, 3), str(c2.get_state()))
	var seen_up: bool = await _wait(func() -> bool: return _player_connected(c1, p2_before) == true, 3.0)
	_check("reconnect: other members see C2 online again", seen_up, str(c1.get_room().players))
	_reset(c2)
	c1.report_progress(-1, -1, 1, "")
	var got_up: bool = await _wait(func() -> bool: return _state_is(c2.get_state(), 2, 2, 36, 3), 3.0)
	_check("reconnect: resumed client receives live updates again", got_up, str(c2.get_state()))

	# --- automatic reconnect after a transport drop ---
	var p3: String = c3.get_player_id()
	c3.auto_reconnect = true
	c3.reconnect_delay_s = 0.25
	c3.reconnect_attempts = 10
	c3.connect_timeout_s = 1.5
	_reset(c3)
	_reset(c1)
	c3.simulate_network_drop()
	var saw_reconnecting: bool = await _wait(func() -> bool: return _cap[c3].states.has("reconnecting"), 3.0)
	var back: bool = await _wait(func() -> bool: return not _cap[c3].resumed.is_empty() and c3.get_state_name() == "in_room", 9.0)
	_check("auto-reconnect: transport drop enters reconnecting state", saw_reconnecting, str(_cap[c3].states))
	_check("auto-reconnect: client resumes same seat automatically", back and c3.get_player_id() == p3 and c3.get_code() == code_a and not _cap[c3].reconnects.is_empty(), "state=%s pid=%s errors=%s" % [c3.get_state_name(), c3.get_player_id(), str(_cap[c3].errors)])
	c3.auto_reconnect = false
	var c3_back: bool = await _wait(func() -> bool: return _player_connected(c1, p3) == true, 3.0)
	_check("auto-reconnect: members see C3 online again", c3_back, str(c1.get_room().players))

	# --- host migration and close (room A) ---
	_reset(c4)
	await _expect_error(c4, "not_host", func() -> void: c4.close_room(), "host: non-host close denied")
	_reset(c1)
	_reset(c2)
	_reset(c3)
	_reset(c4)
	c1.leave_room()
	var migrated: bool = await _wait(func() -> bool: return _cap[c1].left.has("left") and c2.is_host(), 4.0)
	_check("host: host leaves room A", migrated and not c1.is_in_room(), "left=%s state=%s" % [str(_cap[c1].left), c1.get_state_name()])
	_check("host: host migrates to earliest connected remaining seat", c2.is_host() and not c3.is_host() and not c4.is_host(), "c2_host=%s host_pid=%s" % [str(c2.is_host()), str(c2.get_room().get("host_player_id", ""))])
	var others_host: bool = await _wait(func() -> bool: return str(c3.get_room().get("host_player_id", "")) == c2.get_player_id() and str(c4.get_room().get("host_player_id", "")) == c2.get_player_id(), 3.0)
	_check("host: new host propagated to remaining members", others_host and c2.get_room().players.size() == 3, "c3=%s c4=%s players=%d" % [str(c3.get_room().get("host_player_id", "")), str(c4.get_room().get("host_player_id", "")), c2.get_room().players.size()])
	_reset(c2)
	_reset(c3)
	_reset(c4)
	c2.close_room()
	var closed: bool = await _wait(func() -> bool: return _cap[c2].left.has("host_closed") and _cap[c3].left.has("host_closed") and _cap[c4].left.has("host_closed"), 4.0)
	_check("host: new host closes room for every member", closed, "c2=%s c3=%s c4=%s" % [str(_cap[c2].left), str(_cap[c3].left), str(_cap[c4].left)])
	_check("host: closed room clears client room state", not c2.is_in_room() and not c3.is_in_room() and not c4.is_in_room() and c2.get_state_name() == "connected", "states=%s,%s,%s" % [c2.get_state_name(), c3.get_state_name(), c4.get_state_name()])
	_reset(c3)
	await _expect_error(c3, "room_not_found", func() -> void: c3.join_room(code_a), "host: closed room code no longer joins")

	# --- host disconnect migration and close (room B) ---
	_reset(c5)
	_reset(c4)
	c5.auto_reconnect = false
	c4.connect_and_join(HUB_HOST, HUB_PORT, code_b)
	var j4b2: bool = await _wait(func() -> bool: return not _cap[c4].joined.is_empty() and c5.get_room().players.size() == 2, 4.0)
	_check("host: C4 joins room B for host-disconnect migration", j4b2 and c4.get_code() == code_b, "state=%s errors=%s" % [c4.get_state_name(), str(_cap[c4].errors)])
	var p5: String = c5.get_player_id()
	_reset(c5)
	_reset(c4)
	c5.simulate_network_drop()
	var b_migrated: bool = await _wait(func() -> bool: return c4.is_host() and _player_connected(c4, p5) == false, 5.0)
	_check("host: host disconnect migrates host to remaining connected seat", b_migrated, "c4_host=%s host_pid=%s players=%s" % [str(c4.is_host()), str(c4.get_room().get("host_player_id", "")), str(c4.get_room().players)])
	_check("host: dropped host seat stays in reconnect grace", c4.get_room().players.size() == 2 and _player_connected(c4, p5) == false, str(c4.get_room().players))
	_reset(c4)
	c4.close_room()
	var b_closed: bool = await _wait(func() -> bool: return _cap[c4].left.has("host_closed"), 4.0)
	_check("host: migrated host can close room B", b_closed and not c4.is_in_room(), str(_cap[c4].left))
	_check("host: dropped host without fallback reports unavailable", c5.get_state_name() == "unavailable" and not c5.is_in_room(), "state=%s errors=%s" % [c5.get_state_name(), str(_cap[c5].errors)])

	# --- request flood rate limiting ---
	_reset(c5)
	c5.enable_offline_fallback = false
	c5.auto_reconnect = false
	c5.connect_service(HUB_HOST, HUB_PORT)
	await _wait(func() -> bool: return c5.get_state_name() == "connected", 4.0)
	_reset(c5)
	for i in range(140):
		c5.ping(i)
	await _wait(func() -> bool: return _cap[c5].pongs.size() + _error_count(c5, "rate_limited") >= 140, 8.0)
	var limited: int = _error_count(c5, "rate_limited")
	_check("validation: request flood is rate limited", limited >= 1, "rate_limited=%d pongs=%d" % [limited, _cap[c5].pongs.size()])
	_check("validation: legitimate pings answered before the limit", _cap[c5].pongs.size() >= 60 and not _cap[c5].pongs.is_empty(), "pongs=%d" % _cap[c5].pongs.size())
	c5.disconnect_service(false)

	await _stop_server(hub)
	var hub_log := _read_file(hub.log_path)
	_check("hub: server log saved with ready marker", hub_log.contains("COOP_SERVER_READY"), hub.log_path)
	_check("hub: server log free of script/runtime errors", not hub_log.contains("SCRIPT ERROR") and not hub_log.contains("ERROR:"), _first_error_line(hub_log))
	_check("hub: server logs mask full room codes", not hub_log.contains(code_a) and not hub_log.contains(code_b), "room code appeared verbatim in server log")

# ---------------------------------------------------------------------------
# Phase 3 — loopback shard mode (code -> deterministic port)
# ---------------------------------------------------------------------------

func _phase_shard() -> void:
	_write("")
	_write("--- Phase 3: loopback shard mode (six-hex code -> deterministic loopback port)")
	var c3: Node = _clients[3]
	var c4: Node = _clients[4]
	var c5: Node = _clients[5]
	var mapped := Protocol.port_for_code(SHARD_CODE)
	_check("shard: six-hex code maps deterministically to loopback port", mapped == SHARD_PORT and Protocol.port_for_code(SHARD_CODE.to_lower()) == SHARD_PORT and mapped >= 28700 and mapped <= 29699, "port=%d" % mapped)
	var shard: Dictionary = await _start_server("shard", [
		"--room-code", SHARD_CODE,
		"--claim-ttl-ms", "400",
		"--reconnect-grace-ms", "3000",
	])
	if not shard.has("ready"):
		_fatal = true
		return
	_check("shard: server binds the code-derived loopback port", str(shard.ready.get("mode", "")) == "shard" and int(shard.ready.get("port", 0)) == SHARD_PORT and str(shard.ready.get("bind", "")) == HUB_HOST, str(shard.ready))
	for c in [c3, c4, c5]:
		_reset(c)
		c.auto_reconnect = false
		c.enable_offline_fallback = false
		c.connect_timeout_s = 2.0
	var cerr: int = c3.connect_loopback(SHARD_CODE)
	_check("shard: connect_loopback derives 127.0.0.1 and the mapped port", cerr == OK and str(c3.get_target().get("host", "")) == HUB_HOST and int(c3.get_target().get("port", 0)) == SHARD_PORT, str(c3.get_target()))
	c3.create_room(SHARD_CODE)
	var j3: bool = await _wait(func() -> bool: return not _cap[c3].joined.is_empty(), 5.0)
	_check("shard: room created with the forced shard code", j3 and c3.get_code() == SHARD_CODE and c3.is_host(), "code=%s errors=%s" % [c3.get_code(), str(_cap[c3].errors)])
	_reset(c3)
	c4.connect_loopback(SHARD_CODE)
	c4.join_room(SHARD_CODE)
	var j4: bool = await _wait(func() -> bool: return not _cap[c4].joined.is_empty() and c3.get_room().players.size() == 2, 5.0)
	_check("shard: second player joins the shard room by code", j4 and c4.get_code() == SHARD_CODE and c3.get_room().players.size() == 2, "state=%s errors=%s" % [c4.get_state_name(), str(_cap[c4].errors)])
	_reset(c3)
	_reset(c4)
	c4.report_progress(1, 1, 2, "milk")
	var sh_state: bool = await _wait(func() -> bool: return _state_is(c3.get_state(), 1, 1, 2, 1), 3.0)
	_check("shard: shared state works over the code-derived loopback transport", sh_state, str(c3.get_state()))
	_reset(c3)
	_reset(c4)
	c3.claim("playable-piano")
	await _wait(func() -> bool: return not _cap[c3].claims.is_empty(), 2.0)
	c4.claim("playable-piano")
	await _wait(func() -> bool: return not _cap[c4].claims.is_empty(), 2.0)
	_check("shard: piano contention works in the shard room", bool(_last_claim(c3).get("ok", false)) and not bool(_last_claim(c4).get("ok", true)) and str(_last_claim(c4).get("error", "")) == "claim_conflict", "c3=%s c4=%s" % [str(_last_claim(c3)), str(_last_claim(c4))])
	_reset(c3)
	c3.release("playable-piano")
	await _wait(func() -> bool: return not _cap[c3].claims.is_empty(), 2.0)
	# Joining a different six-hex code on the shard is rejected.
	_reset(c5)
	c5.connect_service(HUB_HOST, SHARD_PORT)
	await _wait(func() -> bool: return c5.get_state_name() == "connected", 4.0)
	_reset(c5)
	await _expect_error(c5, "room_not_found", func() -> void: c5.join_room("B2C3D4"), "shard: a different six-hex code is rejected")
	_reset(c4)
	c4.leave_room()
	await _wait(func() -> bool: return _cap[c4].left.has("left"), 3.0)
	_reset(c4)
	c4.join_room(SHARD_CODE)
	await _wait(func() -> bool: return not _cap[c4].joined.is_empty(), 4.0)
	_reset(c3)
	_reset(c4)
	c3.close_room()
	var sh_closed: bool = await _wait(func() -> bool: return _cap[c3].left.has("host_closed") and _cap[c4].left.has("host_closed"), 4.0)
	_check("shard: host closes the shard room", sh_closed and not c3.is_in_room() and not c4.is_in_room(), "c3=%s c4=%s" % [str(_cap[c3].left), str(_cap[c4].left)])
	await _stop_server(shard)
	var shard_log := _read_file(shard.log_path)
	_check("shard: server log saved and clean", shard_log.contains("COOP_SERVER_READY") and not shard_log.contains("SCRIPT ERROR") and not shard_log.contains("ERROR:"), _first_error_line(shard_log))
	_check("shard: full shard code never logged verbatim", not shard_log.contains(SHARD_CODE), "shard code appeared verbatim in server log")

# ---------------------------------------------------------------------------
# Phase 4 — exported server entry scene (the headless build's server entry)
# ---------------------------------------------------------------------------

func _phase_entry_scene() -> void:
	_write("")
	_write("--- Phase 4: exported server entry scene (res://server/server_entry.tscn)")
	var c3: Node = _clients[3]
	var c4: Node = _clients[4]
	var server: Dictionary = await _start_server("entry", [
		"--port", str(ENTRY_PORT),
		"--bind", HUB_HOST,
		"--claim-ttl-ms", "400",
		"--reconnect-grace-ms", "2000",
	], true)
	if not server.has("ready"):
		_fatal = true
		return
	_check("entry: server_entry.tscn boots as main scene and listens", str(server.ready.get("mode", "")) == "hub" and int(server.ready.get("port", 0)) == ENTRY_PORT, str(server.ready))
	for c in [c3, c4]:
		_reset(c)
		c.auto_reconnect = false
		c.enable_offline_fallback = false
		c.connect_timeout_s = 2.0
	c3.connect_and_create(HUB_HOST, ENTRY_PORT)
	var j3: bool = await _wait(func() -> bool: return not _cap[c3].joined.is_empty(), 5.0)
	_check("entry: room created over the exported entry scene", j3 and c3.is_host() and Protocol.is_valid_code(c3.get_code()), "state=%s errors=%s" % [c3.get_state_name(), str(_cap[c3].errors)])
	var entry_code: String = c3.get_code()
	_reset(c3)
	c4.connect_and_join(HUB_HOST, ENTRY_PORT, entry_code)
	var j4: bool = await _wait(func() -> bool: return not _cap[c4].joined.is_empty() and c3.get_room().players.size() == 2, 5.0)
	_check("entry: second client joins over the exported entry scene", j4 and c4.get_code() == entry_code, "state=%s errors=%s" % [c4.get_state_name(), str(_cap[c4].errors)])
	_reset(c3)
	_reset(c4)
	c4.report_progress(1, 1, 3, "milk")
	var e_state: bool = await _wait(func() -> bool: return _state_is(c3.get_state(), 1, 1, 3, 1), 3.0)
	_check("entry: shared state syncs over the exported entry scene", e_state, str(c3.get_state()))
	_reset(c3)
	_reset(c4)
	c3.claim("playable-piano")
	await _wait(func() -> bool: return not _cap[c3].claims.is_empty(), 2.0)
	c4.claim("playable-piano")
	await _wait(func() -> bool: return not _cap[c4].claims.is_empty(), 2.0)
	_check("entry: piano contention enforced over the exported entry scene", bool(_last_claim(c3).get("ok", false)) and not bool(_last_claim(c4).get("ok", true)) and str(_last_claim(c4).get("error", "")) == "claim_conflict", "c3=%s c4=%s" % [str(_last_claim(c3)), str(_last_claim(c4))])
	_reset(c3)
	c3.release("playable-piano")
	await _wait(func() -> bool: return not _cap[c3].claims.is_empty(), 2.0)
	_reset(c3)
	_reset(c4)
	c3.close_room()
	var e_closed: bool = await _wait(func() -> bool: return _cap[c3].left.has("host_closed") and _cap[c4].left.has("host_closed"), 4.0)
	_check("entry: host closes the room over the exported entry scene", e_closed, "c3=%s c4=%s" % [str(_cap[c3].left), str(_cap[c4].left)])
	await _stop_server(server)
	var entry_log := _read_file(server.log_path)
	_check("entry: entry-scene server log saved and clean", entry_log.contains("COOP_SERVER_READY") and not entry_log.contains("SCRIPT ERROR") and not entry_log.contains("ERROR:"), _first_error_line(entry_log))

# ---------------------------------------------------------------------------
# Server process helpers
# ---------------------------------------------------------------------------

func _start_server(name: String, extra_args: Array, entry_scene: bool = false) -> Dictionary:
	var ready_path := _log_dir.path_join("server-%s.ready.json" % name)
	var log_path := _log_dir.path_join("server-%s.log" % name)
	for stale in [ready_path, log_path]:
		if FileAccess.file_exists(stale):
			DirAccess.remove_absolute(stale)
	var args: Array = [
		"--headless",
		"--path", _root_dir,
		"--log-file", log_path,
	]
	if entry_scene:
		# Same entry the exported Linux headless build switches to via the
		# `coop_server` feature tag in core/app.gd.
		args.append("res://server/server_entry.tscn")
	else:
		args.append_array(["--script", "res://server/run_coop_server.gd"])
	args.append("--")
	args.append_array(extra_args)
	args.append_array(["--ready-file", ready_path])
	var pid := OS.create_process(_exe, args, false)
	var server := {"name": name, "pid": pid, "ready_path": ready_path, "log_path": log_path}
	_servers.append(server)
	if pid <= 0:
		_check("server %s spawns" % name, false, "OS.create_process failed for " + _exe)
		return server
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline:
		if FileAccess.file_exists(ready_path):
			var text := FileAccess.get_file_as_string(ready_path).strip_edges()
			if not text.is_empty():
				var parsed: Variant = JSON.parse_string(text)
				if typeof(parsed) == TYPE_DICTIONARY:
					server["ready"] = parsed
					_server_logs.append(log_path)
					_write("server[%s] ready pid=%d %s" % [name, pid, str(parsed)])
					return server
		if not OS.is_process_running(pid):
			break
		await process_frame
	var log_text := _read_file(log_path)
	_write("server[%s] failed to become ready. log:\n%s" % [name, log_text])
	_check("server %s becomes ready" % name, false, "timeout or early exit; see %s" % log_path)
	return server


func _stop_server(server: Dictionary) -> void:
	var pid: int = int(server.get("pid", 0))
	if pid <= 0 or not OS.is_process_running(pid):
		return
	OS.kill(pid)
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and OS.is_process_running(pid):
		await process_frame
	if OS.is_process_running(pid):
		OS.execute("taskkill", ["/PID", str(pid), "/T", "/F"], [])

# ---------------------------------------------------------------------------
# Test helpers
# ---------------------------------------------------------------------------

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
		await process_frame
	return bool(predicate.call())


func _sleep_ms(ms: int) -> void:
	var deadline := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < deadline:
		await process_frame


func _expect_error(client: Node, code: String, action: Callable, label: String, timeout_s: float = 3.0) -> bool:
	var before: int = _cap[client].errors.size()
	action.call()
	var ok: bool = await _wait(func() -> bool: return _error_in_range(client, before, code), timeout_s)
	if ok:
		return _check(label, true)
	var got: Array = []
	for i in range(before, _cap[client].errors.size()):
		got.append(str(_cap[client].errors[i].get("code", "")))
	return _check(label, false, "expected error '%s', got %s (state=%s)" % [code, str(got), client.get_state_name()])


func _error_in_range(client: Node, from_index: int, code: String) -> bool:
	var errors: Array = _cap[client].errors
	for i in range(from_index, errors.size()):
		if str(errors[i].get("code", "")) == code:
			return true
	return false


func _error_count(client: Node, code: String) -> int:
	var total := 0
	for error in _cap[client].errors:
		if str(error.get("code", "")) == code:
			total += 1
	return total


func _has_error(client: Node, code: String) -> bool:
	return _error_count(client, code) > 0


func _last_claim(client: Node) -> Dictionary:
	var claims: Array = _cap[client].claims
	if claims.is_empty():
		return {}
	return claims[claims.size() - 1]


func _claim_holder(client: Node, prop: String) -> String:
	var claims: Dictionary = client.get_claims()
	if not claims.has(prop):
		return ""
	var entry: Variant = claims[prop]
	if typeof(entry) != TYPE_DICTIONARY:
		return ""
	return str(entry.get("player_id", ""))


func _player_connected(client: Node, player_id: String) -> bool:
	for player in client.get_room().get("players", []):
		if str(player.get("player_id", "")) == player_id:
			return bool(player.get("connected", false))
	return false


func _player_field(client: Node, player_id: String, field: String) -> String:
	for player in client.get_room().get("players", []):
		if str(player.get("player_id", "")) == player_id:
			return str(player.get(field, ""))
	return ""


func _state_is(state: Dictionary, section: int, checkpoint: int, coins: int, treats_count: int) -> bool:
	if typeof(state) != TYPE_DICTIONARY:
		return false
	if int(state.get("section", -1)) != section:
		return false
	if int(state.get("checkpoint", -1)) != checkpoint:
		return false
	if int(state.get("coins", -1)) != coins:
		return false
	if typeof(state.get("treats")) != TYPE_ARRAY:
		return false
	return state.treats.size() == treats_count


func _all_state(clients: Array, section: int, checkpoint: int, coins: int, treats_count: int) -> bool:
	for client in clients:
		if not _state_is(client.get_state(), section, checkpoint, coins, treats_count):
			return false
	return true


func _states_text(clients: Array) -> String:
	var parts: Array = []
	for client in clients:
		parts.append("%s:%s" % [client.display_name, str(client.get_state())])
	return " | ".join(parts)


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


func _finish() -> void:
	for server in _servers:
		await _stop_server(server)
	var duration := float(Time.get_ticks_msec() - _started_ms) / 1000.0
	var passed := _failures.is_empty() and _checks_total > 0 and _checks_passed == _checks_total
	_write("")
	if passed:
		_write("COOP_TEST PASS checks=%d/%d duration_s=%.1f" % [_checks_passed, _checks_total, duration])
	else:
		_write("COOP_TEST FAIL checks=%d/%d failures=%d duration_s=%.1f" % [_checks_passed, _checks_total, _failures.size(), duration])
		for failure in _failures:
			_write("  FAILED: " + failure)
	var summary := {
		"pass": passed,
		"checks_total": _checks_total,
		"checks_passed": _checks_passed,
		"failures": _failures,
		"duration_s": duration,
		"hub_port": HUB_PORT,
		"shard_code": SHARD_CODE,
		"shard_port": SHARD_PORT,
		"server_logs": _server_logs,
		"godot": str(Engine.get_version_info().get("string", "")),
		"project_dir": _root_dir,
		"server_exe": _exe,
		"finished_at_utc": Time.get_datetime_string_from_system(true),
	}
	_write_file(_log_dir.path_join("coop_room_test_result.json"), JSON.stringify(summary, "  ") + "\n")
	_write_file(_log_dir.path_join("coop_room_test.log"), "\n".join(_log_lines) + "\n")
	quit(0 if passed else 1)
