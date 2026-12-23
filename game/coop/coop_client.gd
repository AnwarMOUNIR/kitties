extends Node
## Kitten Tower co-op client adapter (shipping game-side code).
##
## Use from the game:
##   var CoopClient = preload("res://game/coop/coop_client.gd")
##   var client = CoopClient.install(get_tree(), "Miette", "miette", "hat-ribbon")
##   client.enable_offline_fallback = true       # local solo session if service unreachable
##   client.connect_and_create("127.0.0.1", 28700)   # or connect_and_join(host, port, code)
##   # or loopback staging (code -> deterministic loopback port):
##   client.connect_loopback(code); client.create_room(code)   # / join_room(code)
##
## RPC layout: this node is installed as a direct child of SceneTree.root named
## "CoopNet" (path "CoopNet" relative to the default MultiplayerAPI root
## "/root"), matching the server node. Do not rename it or parent it deeper.
##
## The server is authoritative. This adapter only sends intents (create / join /
## resume / leave / close / sync / progress / claim / release / ping) and
## applies the snapshots and events it receives. It never trusts or invents
## other players' state. If the service is unreachable or a reconnect fails it
## can fall back to a clearly-labelled local offline solo session
## (`room.offline == true`) that uses the same protocol validation rules.
##
## No secrets, credentials or test issuers: a room code is a private six-hex
## access code and `resume_token` is a per-seat capability returned only to its
## owner.

const Protocol = preload("res://game/coop/coop_protocol.gd")

signal connection_state_changed(state: String)
signal room_joined(room: Dictionary)
signal room_updated(room: Dictionary)
signal session_resumed(room: Dictionary)
signal room_left(reason: String)
signal claim_result(result: Dictionary)
signal server_error(code: String, request: String)
signal offline_started(reason: String)
signal reconnecting(attempt: int, max_attempts: int)
signal pong_received(payload: Dictionary)

const STATE_IDLE := "idle"
const STATE_CONNECTING := "connecting"
const STATE_CONNECTED := "connected"
const STATE_IN_ROOM := "in_room"
const STATE_RECONNECTING := "reconnecting"
const STATE_OFFLINE := "offline"
const STATE_UNAVAILABLE := "unavailable"
const STATE_DISCONNECTED := "disconnected"

## Player profile (validated server-side).
var display_name: String = "Kitten"
var cat_id: String = "tigrou"
var cosmetic_id: String = ""

## Behaviour switches.
var enable_offline_fallback: bool = true
var auto_reconnect: bool = true
var reconnect_attempts: int = 8
var reconnect_delay_s: float = 0.5
var connect_timeout_s: float = 4.0

var _state: String = STATE_IDLE
var _offline: bool = false
var _room: Dictionary = {}
var _player_id: String = ""
var _resume_token: String = ""
var _target_host: String = ""
var _target_port: int = 0
var _resume: Dictionary = {}
var _pending: Dictionary = {}
var _peer: ENetMultiplayerPeer
var _connected: bool = false
var _intentional: bool = false
var _send_resume_on_connect: bool = false
var _awaiting_resume_reply: bool = false
var _conn_failed: bool = false
var _resume_outcome: String = ""
var _resume_non_retryable: bool = false
var _reconnect_running: bool = false
var _connect_deadline_ms: int = 0
var _resume_reply_deadline_ms: int = 0
var _offline_sweep_ms: int = 0
var _last_error: Dictionary = {}


static func install(tree: SceneTree, p_display_name: String = "Kitten", p_cat_id: String = "tigrou", p_cosmetic_id: String = "") -> Node:
	var script: Script = load("res://game/coop/coop_client.gd")
	var client: Node = script.new()
	client.name = "CoopNet"
	client.display_name = p_display_name
	client.cat_id = p_cat_id
	client.cosmetic_id = p_cosmetic_id
	tree.root.add_child(client)
	return client

# ---------------------------------------------------------------------------
# RPC endpoint
# ---------------------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func coop_event(kind: Variant, payload: Variant) -> void:
	if multiplayer.is_server():
		return
	if typeof(kind) != TYPE_STRING or typeof(payload) != TYPE_DICTIONARY:
		return
	var event_kind: String = kind
	var data: Dictionary = payload
	match event_kind:
		"welcome":
			_handle_welcome(data)
		"room":
			_handle_room(data)
		"claim_result":
			claim_result.emit(data)
		"error":
			_handle_error(data)
		"pong":
			pong_received.emit(data)
		"left":
			_handle_left(data)
		"room_closed":
			_handle_room_closed(data)
		_:
			pass


@rpc("any_peer", "call_remote", "reliable")
func coop_request(_kind: Variant, _payload: Variant) -> void:
	# Clients only receive `coop_event`; requests flow client -> server.
	pass

# ---------------------------------------------------------------------------
# Public API — state
# ---------------------------------------------------------------------------

func get_state_name() -> String:
	return _state


func is_offline() -> bool:
	return _offline


func is_in_room() -> bool:
	return not _room.is_empty() and (_state == STATE_IN_ROOM or _state == STATE_OFFLINE)


func is_connected_to_service() -> bool:
	return _connected


func is_host() -> bool:
	return not _room.is_empty() and not _player_id.is_empty() and str(_room.get("host_player_id", "")) == _player_id


func get_room() -> Dictionary:
	return _room.duplicate(true)


func get_player_id() -> String:
	return _player_id


func get_code() -> String:
	return str(_room.get("code", ""))


func get_state() -> Dictionary:
	return _room.get("state", {}).duplicate(true)


func get_claims() -> Dictionary:
	return _room.get("claims", {}).duplicate(true)


func get_last_error() -> Dictionary:
	return _last_error.duplicate(true)


func has_resume_session() -> bool:
	return not _resume.is_empty()


func get_target() -> Dictionary:
	return {"host": _target_host, "port": _target_port}

# ---------------------------------------------------------------------------
# Public API — connection and room lifecycle
# ---------------------------------------------------------------------------

## Fresh connection to a hub (or shard) service. Clears any previous session.
func connect_service(host: String, port: int) -> Error:
	_leave_offline_silently()
	_room = {}
	_player_id = ""
	_resume_token = ""
	_resume = {}
	_pending = {}
	_send_resume_on_connect = false
	_target_host = host
	_target_port = port
	return _open_connection()


## Connects to the loopback port derived from a six-hex room code (local
## staging shards). Pair with create_room(code) or join_room(code).
func connect_loopback(code: String) -> Error:
	var port := Protocol.port_for_code(code)
	if port < 0:
		server_error.emit("invalid_code", "connect")
		return ERR_INVALID_PARAMETER
	return connect_service(Protocol.LOOPBACK_HOST, port)


func connect_and_create(host: String, port: int, code: String = "") -> Error:
	var err := connect_service(host, port)
	if err != OK:
		return err
	create_room(code)
	return OK


func connect_and_join(host: String, port: int, code: String) -> Error:
	var err := connect_service(host, port)
	if err != OK:
		return err
	join_room(code)
	return OK


## Creates a private room. In hub mode the server generates the six-hex code;
## in loopback shard mode pass the shard's code. If a connection is already in
## progress the request is queued until the transport is up.
func create_room(code: String = "") -> void:
	if _offline:
		server_error.emit("already_in_room", "create")
		return
	if _state == STATE_IN_ROOM:
		server_error.emit("already_in_room", "create")
		return
	if _connected:
		_pending = {}
		_set_state(STATE_CONNECTING)
		_send_create(code)
		return
	_pending = {"kind": "create", "code": code}
	if _target_host.is_empty():
		server_error.emit("not_connected", "create")
		return
	if _state != STATE_CONNECTING:
		_open_connection()


func join_room(code: String) -> void:
	if _offline:
		server_error.emit("already_in_room", "join")
		return
	if _state == STATE_IN_ROOM:
		server_error.emit("already_in_room", "join")
		return
	if _connected:
		_pending = {}
		_set_state(STATE_CONNECTING)
		_send_join(str(code))
		return
	_pending = {"kind": "join", "code": str(code)}
	if _target_host.is_empty():
		server_error.emit("not_connected", "join")
		return
	if _state != STATE_CONNECTING:
		_open_connection()


func leave_room() -> void:
	if _offline:
		_end_offline()
		room_left.emit("left")
		return
	if _state == STATE_IN_ROOM and _connected:
		_send_request("leave", {})
		return
	# Not connected, or reconnecting: abandon the seat locally.
	if not _room.is_empty() or not _resume.is_empty():
		_clear_session()
		_intentional = true
		_close_peer_quietly()
		_set_state(STATE_DISCONNECTED)
		room_left.emit("left")


func close_room() -> void:
	if _offline:
		_end_offline()
		room_left.emit("host_closed")
		return
	if _connected:
		_send_request("close", {})
		return
	server_error.emit("not_connected", "close")


## Leaves the transport without leaving the seat (when keep_resume is true) so
## resume_session() can re-attach to the same seat inside the reconnect grace.
func disconnect_service(keep_resume: bool = true) -> void:
	if _offline:
		return
	_intentional = true
	_pending = {}
	_connect_deadline_ms = 0
	_awaiting_resume_reply = false
	_resume_reply_deadline_ms = 0
	if keep_resume and not _room.is_empty() and not _player_id.is_empty():
		_resume = {
			"host": _target_host,
			"port": _target_port,
			"code": str(_room.get("code", "")),
			"player_id": _player_id,
			"token": _resume_token,
		}
		_close_peer_quietly()
		_set_state(STATE_DISCONNECTED)
	else:
		_close_peer_quietly()
		_clear_session()
		_set_state(STATE_DISCONNECTED)


## Re-attaches to the stored seat (new transport connection + resume token).
func resume_session() -> void:
	if _resume.is_empty():
		server_error.emit("no_resume_session", "resume")
		return
	if _offline:
		_leave_offline_silently()
	_target_host = str(_resume.host)
	_target_port = int(_resume.port)
	_pending = {}
	_send_resume_on_connect = true
	_resume_outcome = ""
	_resume_non_retryable = false
	_awaiting_resume_reply = false
	_intentional = false
	_conn_failed = false
	_open_connection()


## Test/staging helper: drop the transport without telling the server, so the
## normal disconnect detection + auto-reconnect / offline fallback paths run.
func simulate_network_drop() -> void:
	if _offline:
		return
	_intentional = false
	if _peer != null:
		_peer.close()
	_connected = false
	_on_transport_dropped("simulated_drop")


## Starts a clearly-labelled local solo session that mirrors the online API
## (no network, one local player). Safe to call from an offline menu entry.
func start_offline(reason: String = "manual") -> void:
	if _offline and not _room.is_empty():
		return
	_intentional = true
	_close_peer_quietly()
	_pending = {}
	_resume = {}
	_clear_session()
	_build_offline_room(null, reason)
	offline_started.emit(reason)
	_set_state(STATE_OFFLINE)
	room_joined.emit(_room)

# ---------------------------------------------------------------------------
# Public API — room actions
# ---------------------------------------------------------------------------

func request_sync() -> void:
	if _offline:
		room_updated.emit(_room)
		return
	_send_request("sync", {})


func report_progress(section: int = -1, checkpoint: int = -1, coins_delta: int = 0, treat: String = "") -> void:
	var payload: Dictionary = {}
	if section >= 0:
		payload["section"] = section
	if checkpoint >= 0:
		payload["checkpoint"] = checkpoint
	if coins_delta != 0:
		payload["coins_delta"] = coins_delta
	if not treat.is_empty():
		payload["treat"] = treat
	if payload.is_empty():
		return
	if _offline:
		_offline_progress(payload)
		return
	if not _send_request("progress", payload):
		server_error.emit("not_connected", "progress")


func claim(prop: String, ttl_ms: int = 0) -> void:
	if _offline:
		_offline_claim(prop, ttl_ms)
		return
	var payload: Dictionary = {"prop": prop}
	if ttl_ms > 0:
		payload["ttl_ms"] = ttl_ms
	if not _send_request("claim", payload):
		server_error.emit("not_connected", "claim")


func release(prop: String) -> void:
	if _offline:
		_offline_release(prop)
		return
	if not _send_request("release", {"prop": prop}):
		server_error.emit("not_connected", "release")


func ping(t: int = 0) -> void:
	if _offline:
		return
	_send_request("ping", {"t": t})

# ---------------------------------------------------------------------------
# Node lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	if multiplayer == null:
		push_warning("CoopClient: no MultiplayerAPI available; only offline sessions will work.")
		return
	if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.connect(_on_connected_to_server)
	if not multiplayer.connection_failed.is_connected(_on_connection_failed):
		multiplayer.connection_failed.connect(_on_connection_failed)
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _offline:
		if _room.is_empty():
			return
		if now - _offline_sweep_ms < 100:
			return
		_offline_sweep_ms = now
		if Protocol.expire_claims(_room.claims, now):
			_room.revision = int(_room.revision) + 1
			room_updated.emit(_room.duplicate(true))
		return
	if _reconnect_running:
		return
	if not _connected and _connect_deadline_ms > 0 and now > _connect_deadline_ms:
		_connect_deadline_ms = 0
		_close_peer_quietly()
		_on_transport_failure("connect_timeout")
		return
	if _awaiting_resume_reply and _resume_reply_deadline_ms > 0 and now > _resume_reply_deadline_ms:
		_resume_reply_deadline_ms = 0
		_awaiting_resume_reply = false
		_resume_outcome = "error"
		_handle_service_unavailable("resume_timeout")

# ---------------------------------------------------------------------------
# Transport internals
# ---------------------------------------------------------------------------

func _open_connection() -> Error:
	if _target_host.is_empty() or _target_port <= 0:
		_handle_service_unavailable("no_target")
		return ERR_UNCONFIGURED
	_intentional = false
	_conn_failed = false
	_connected = false
	_connect_deadline_ms = 0
	_awaiting_resume_reply = false
	_resume_reply_deadline_ms = 0
	_close_peer_quietly()
	_intentional = false
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(_target_host, _target_port)
	if err != OK:
		_peer = null
		_handle_service_unavailable("connect_failed")
		return err
	multiplayer.multiplayer_peer = _peer
	_connect_deadline_ms = Time.get_ticks_msec() + int(maxf(connect_timeout_s, 0.5) * 1000.0)
	_set_state(STATE_CONNECTING)
	return OK


func _close_peer_quietly() -> void:
	_intentional = true
	if multiplayer != null:
		var old := _peer
		if multiplayer.multiplayer_peer != null:
			multiplayer.multiplayer_peer = null
		_peer = null
		if old != null:
			old.close()
	_connected = false


func _set_state(new_state: String) -> void:
	if _state == new_state:
		return
	_state = new_state
	connection_state_changed.emit(_state)


func _send_request(kind: String, payload: Dictionary) -> bool:
	if _offline or not _connected or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return false
	if _peer == null:
		return false
	coop_request.rpc_id(1, kind, payload)
	return true


func _send_create(code: String) -> void:
	var profile := _profile()
	var payload: Dictionary = {
		"protocol": Protocol.PROTOCOL_VERSION,
		"display_name": profile.display_name,
		"cat_id": profile.cat_id,
		"cosmetic_id": profile.cosmetic_id,
	}
	if not code.is_empty():
		payload["code"] = code
	_send_request("create", payload)


func _send_join(code: String) -> void:
	var profile := _profile()
	_send_request("join", {
		"protocol": Protocol.PROTOCOL_VERSION,
		"code": code,
		"display_name": profile.display_name,
		"cat_id": profile.cat_id,
		"cosmetic_id": profile.cosmetic_id,
	})


func _send_resume() -> void:
	if _resume.is_empty():
		return
	_send_request("resume", {
		"protocol": Protocol.PROTOCOL_VERSION,
		"code": str(_resume.code),
		"player_id": str(_resume.player_id),
		"resume_token": str(_resume.token),
	})


func _profile() -> Dictionary:
	var result := Protocol.validate_profile({"display_name": display_name, "cat_id": cat_id, "cosmetic_id": cosmetic_id})
	if result.ok:
		return result.profile
	return {"display_name": "Kitten", "cat_id": "tigrou", "cosmetic_id": ""}


func _on_connected_to_server() -> void:
	_intentional = false
	_connected = true
	_conn_failed = false
	_connect_deadline_ms = 0
	if _reconnect_running or _send_resume_on_connect:
		_send_resume_on_connect = false
		_awaiting_resume_reply = true
		_resume_outcome = ""
		_resume_non_retryable = false
		_resume_reply_deadline_ms = Time.get_ticks_msec() + int(maxf(connect_timeout_s, 0.5) * 1000.0)
		_send_resume()
		return
	if not _pending.is_empty():
		var pending: Dictionary = _pending
		_pending = {}
		if str(pending.get("kind", "")) == "create":
			_send_create(str(pending.get("code", "")))
		elif str(pending.get("kind", "")) == "join":
			_send_join(str(pending.get("code", "")))
		return
	_set_state(STATE_CONNECTED)


func _on_connection_failed() -> void:
	_connected = false
	_conn_failed = true
	_connect_deadline_ms = 0
	if _reconnect_running:
		return
	if _state in [STATE_OFFLINE, STATE_UNAVAILABLE, STATE_IDLE, STATE_DISCONNECTED]:
		return
	_on_transport_failure("connection_failed")


func _on_server_disconnected() -> void:
	_connected = false
	if _intentional:
		_intentional = false
		return
	if _offline:
		return
	if _state in [STATE_OFFLINE, STATE_UNAVAILABLE, STATE_DISCONNECTED, STATE_IDLE]:
		return
	if _reconnect_running:
		return
	_on_transport_dropped("server_disconnected")


func _on_transport_failure(reason: String) -> void:
	if _reconnect_running:
		return
	if _state in [STATE_OFFLINE, STATE_UNAVAILABLE, STATE_IDLE, STATE_DISCONNECTED]:
		return
	_on_transport_dropped(reason)


func _on_transport_dropped(reason: String) -> void:
	if _reconnect_running:
		return
	if auto_reconnect and not _resume.is_empty() and not _room.is_empty():
		_auto_reconnect()
		return
	_handle_service_unavailable(reason)


func _auto_reconnect() -> void:
	if _reconnect_running:
		return
	if _resume.is_empty():
		_handle_service_unavailable("no_resume_session")
		return
	_reconnect_running = true
	_intentional = false
	_connected = false
	_awaiting_resume_reply = false
	_resume_outcome = ""
	_resume_non_retryable = false
	_set_state(STATE_RECONNECTING)
	var attempts := maxi(1, reconnect_attempts)
	for attempt in range(1, attempts + 1):
		if _state != STATE_RECONNECTING:
			break
		reconnecting.emit(attempt, attempts)
		_connected = false
		_conn_failed = false
		_resume_outcome = ""
		_awaiting_resume_reply = false
		_intentional = true
		_close_peer_quietly()
		_intentional = false
		_target_host = str(_resume.get("host", _target_host))
		_target_port = int(_resume.get("port", _target_port))
		_send_resume_on_connect = true
		var peer := ENetMultiplayerPeer.new()
		var err := peer.create_client(_target_host, _target_port)
		if err != OK:
			await _sleep(reconnect_delay_s)
			continue
		_peer = peer
		multiplayer.multiplayer_peer = _peer
		_connect_deadline_ms = Time.get_ticks_msec() + int(maxf(connect_timeout_s, 0.5) * 1000.0)
		while not _connected and not _conn_failed and Time.get_ticks_msec() < _connect_deadline_ms and _state == STATE_RECONNECTING:
			await get_tree().process_frame
		_connect_deadline_ms = 0
		if not _connected or _state != STATE_RECONNECTING:
			_send_resume_on_connect = false
			_intentional = true
			_close_peer_quietly()
			_intentional = false
			if _state != STATE_RECONNECTING:
				break
			await _sleep(reconnect_delay_s)
			continue
		_resume_reply_deadline_ms = Time.get_ticks_msec() + int(maxf(connect_timeout_s, 0.5) * 1000.0)
		while _awaiting_resume_reply and Time.get_ticks_msec() < _resume_reply_deadline_ms and _state == STATE_RECONNECTING:
			await get_tree().process_frame
		_resume_reply_deadline_ms = 0
		_awaiting_resume_reply = false
		if _resume_outcome == "ok" and _state == STATE_IN_ROOM:
			_reconnect_running = false
			return
		_intentional = true
		_close_peer_quietly()
		_intentional = false
		if _resume_non_retryable:
			break
		if _state != STATE_RECONNECTING:
			break
		await _sleep(reconnect_delay_s)
	_reconnect_running = false
	_send_resume_on_connect = false
	_awaiting_resume_reply = false
	if _state == STATE_IN_ROOM:
		return
	_handle_service_unavailable("reconnect_failed")


func _sleep(seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(maxf(seconds, 0.01) * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _handle_service_unavailable(reason: String) -> void:
	if _state == STATE_OFFLINE:
		return
	_connected = false
	_awaiting_resume_reply = false
	_resume_reply_deadline_ms = 0
	_connect_deadline_ms = 0
	_send_resume_on_connect = false
	_conn_failed = false
	var had_session: bool = not _room.is_empty()
	if enable_offline_fallback:
		_fallback_to_offline(reason)
		return
	_intentional = true
	_close_peer_quietly()
	_intentional = false
	_clear_session()
	_pending = {}
	_set_state(STATE_UNAVAILABLE)
	server_error.emit("service_unavailable", reason)
	if had_session:
		room_left.emit("connection_lost")


func _fallback_to_offline(reason: String) -> void:
	var carried: Variant = null
	if not _room.is_empty() and typeof(_room.get("state")) == TYPE_DICTIONARY:
		carried = _room.state.duplicate(true)
	_intentional = true
	_close_peer_quietly()
	_intentional = false
	_clear_session()
	_pending = {}
	_build_offline_room(carried, reason)
	offline_started.emit(reason)
	_set_state(STATE_OFFLINE)
	room_joined.emit(_room)

# ---------------------------------------------------------------------------
# Incoming events
# ---------------------------------------------------------------------------

func _handle_welcome(payload: Dictionary) -> void:
	if typeof(payload.get("room")) != TYPE_DICTIONARY:
		return
	var room: Dictionary = payload.room
	var resumed: bool = bool(payload.get("resumed", false))
	_room = room.duplicate(true)
	_player_id = str(payload.get("player_id", ""))
	_resume_token = str(payload.get("resume_token", ""))
	# Convenience for the game UI (rooms screen): which seat is ours. The server
	# snapshot itself is identical for every member and has no "you" field.
	_room["you"] = _player_id
	_offline = false
	_pending = {}
	_awaiting_resume_reply = false
	_resume_reply_deadline_ms = 0
	_resume_outcome = "ok"
	_connect_deadline_ms = 0
	_resume = {
		"host": _target_host,
		"port": _target_port,
		"code": str(room.get("code", "")),
		"player_id": _player_id,
		"token": _resume_token,
	}
	_set_state(STATE_IN_ROOM)
	if resumed:
		session_resumed.emit(_room.duplicate(true))
		room_updated.emit(_room.duplicate(true))
	else:
		room_joined.emit(_room.duplicate(true))


func _handle_room(payload: Dictionary) -> void:
	if typeof(payload.get("room")) != TYPE_DICTIONARY:
		return
	if _state != STATE_IN_ROOM:
		return
	_room = payload.room.duplicate(true)
	_room["you"] = _player_id
	room_updated.emit(_room.duplicate(true))


func _handle_error(payload: Dictionary) -> void:
	_last_error = payload.duplicate(true)
	var code := str(payload.get("error", "unknown"))
	var request := str(payload.get("request", ""))
	if _awaiting_resume_reply:
		_awaiting_resume_reply = false
		_resume_reply_deadline_ms = 0
		_resume_outcome = "error"
		if code in ["resume_denied", "resume_expired", "room_not_found", "already_connected", "invalid_code", "protocol_mismatch"]:
			_resume_non_retryable = true
		server_error.emit(code, request)
		return
	_pending = {}
	server_error.emit(code, request)
	if _state == STATE_CONNECTING and _room.is_empty():
		_set_state(STATE_CONNECTED)


func _handle_left(payload: Dictionary) -> void:
	var reason := str(payload.get("reason", "left"))
	_clear_session()
	_pending = {}
	_set_state(STATE_CONNECTED if _connected else STATE_DISCONNECTED)
	room_left.emit(reason)


func _handle_room_closed(payload: Dictionary) -> void:
	var reason := str(payload.get("reason", "host_closed"))
	_clear_session()
	_pending = {}
	_set_state(STATE_CONNECTED if _connected else STATE_DISCONNECTED)
	room_left.emit(reason)

# ---------------------------------------------------------------------------
# Session helpers
# ---------------------------------------------------------------------------

func _clear_session() -> void:
	_room = {}
	_player_id = ""
	_resume_token = ""
	_resume = {}
	_intentional = false
	_leave_offline_silently()


func _leave_offline_silently() -> void:
	_offline = false
	_room = {}


func _end_offline() -> void:
	_offline = false
	_room = {}
	_player_id = ""
	_resume_token = ""
	_set_state(STATE_IDLE)

# ---------------------------------------------------------------------------
# Offline solo session (same protocol validation, local-only)
# ---------------------------------------------------------------------------

func _build_offline_room(carried_state: Variant, reason: String) -> void:
	var profile := _profile()
	var pid := "local"
	var state := Protocol.fresh_state()
	if typeof(carried_state) == TYPE_DICTIONARY:
		var carried: Dictionary = carried_state
		for key in ["section", "checkpoint", "coins", "treats"]:
			if carried.has(key):
				state[key] = carried[key]
		if typeof(state.get("treats")) != TYPE_ARRAY:
			state["treats"] = []
	_room = {
		"code": "OFFLINE",
		"protocol": Protocol.PROTOCOL_VERSION,
		"revision": 1,
		"max_players": Protocol.MAX_PLAYERS,
		"host_player_id": pid,
		"you": pid,
		"state": state,
		"claims": {},
		"players": [{
			"player_id": pid,
			"slot": 0,
			"display_name": profile.display_name,
			"cat_id": profile.cat_id,
			"cosmetic_id": profile.cosmetic_id,
			"connected": true,
			"is_host": true,
		}],
		"offline": true,
		"offline_reason": reason,
	}
	_player_id = pid
	_resume_token = ""
	_offline = true
	_offline_sweep_ms = Time.get_ticks_msec()


func _offline_progress(payload: Dictionary) -> void:
	var result := Protocol.apply_progress(_room.state, payload)
	if not result.ok:
		_last_error = {"ok": false, "request": "progress", "error": str(result.error)}
		server_error.emit(str(result.error), "progress")
		return
	if result.changed:
		_room.state = result.state
		_room.revision = int(_room.revision) + 1
		room_updated.emit(_room.duplicate(true))


func _offline_claim(prop: String, ttl_ms: int) -> void:
	var ttl: Variant = null if ttl_ms <= 0 else ttl_ms
	var now := Time.get_ticks_msec()
	var result := Protocol.apply_claim(_room.claims, _player_id, prop, ttl, now, Protocol.DEFAULT_CLAIM_TTL_MS, Protocol.MAX_CLAIM_TTL_MS)
	if not result.ok:
		claim_result.emit({"ok": false, "prop": prop, "error": str(result.error), "holder": str(result.holder), "expires_in_ms": maxi(0, int(result.expires_at_ms) - now)})
		return
	_room.claims = result.claims
	_room.revision = int(_room.revision) + 1
	claim_result.emit({"ok": true, "prop": prop, "error": "", "holder": _player_id, "renewed": bool(result.renewed), "expires_in_ms": int(result.expires_at_ms) - now})
	room_updated.emit(_room.duplicate(true))


func _offline_release(prop: String) -> void:
	var now := Time.get_ticks_msec()
	var result := Protocol.apply_release(_room.claims, _player_id, prop, now)
	if not result.ok:
		claim_result.emit({"ok": false, "prop": prop, "error": str(result.error), "holder": str(result.holder)})
		return
	if result.changed:
		_room.claims = result.claims
		_room.revision = int(_room.revision) + 1
		room_updated.emit(_room.duplicate(true))
	claim_result.emit({"ok": true, "prop": prop, "error": "", "released": bool(result.changed)})
