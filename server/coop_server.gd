extends Node
## Kitten Tower authoritative co-op room server (Godot 4.7.2, native ENet).
##
## Node name MUST be "CoopNet" so the RPC path matches the client adapter:
##  - dev/staging: res://server/run_coop_server.gd adds this node to /root
##  - exported Linux headless build: server/server_entry.tscn is the main scene
##    root, also named "CoopNet" (/root/CoopNet).
##
## Run (dev):   Godot --headless --path . --script res://server/run_coop_server.gd -- --port 28700
## Run (build): KittenTowerServer.x86_64 --headless -- --port 28700
##
## Options (after `--`):
##   --port <n>                  hub listen port (default 28700; ignored when --room-code
##                               is set unless explicitly provided)
##   --bind <ip>                 bind address (default 127.0.0.1 for local staging)
##   --room-code <6 HEX>         loopback shard mode: host exactly this room on the
##                               deterministic loopback port for the code
##   --max-rooms <n>             hub room cap (default 32)
##   --claim-ttl-ms <n>          default claim lifetime (default 5000)
##   --max-claim-ttl-ms <n>      hard claim lifetime cap (default 10000)
##   --reconnect-grace-ms <n>    how long a disconnected seat is held (default 30000; 0 disables)
##   --ready-file <path>         write a JSON readiness file once listening
##   --log-requests              log every request line (peer/kind only)
##   --quiet                     suppress routine lines
##
## The server is authoritative: clients only send intents. No secrets, test
## issuers or external services are involved. See docs/COOP_PROTOCOL.md.

const Authority = preload("res://server/coop_authority.gd")
const Protocol = preload("res://game/coop/coop_protocol.gd")

const READY_MARKER := "COOP_SERVER_READY"

var authority: RefCounted
var _peer: ENetMultiplayerPeer
var _config: Dictionary = {}
var _tick_accum: float = 0.0
var _tick_interval: float = 0.05
var _started: bool = false
var _quiet: bool = false

@rpc("any_peer", "call_remote", "reliable")
func coop_request(kind: Variant, payload: Variant) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	var actions: Array = authority.handle(sender, kind, payload)
	_dispatch(actions)
	_flush_logs()


@rpc("authority", "call_remote", "reliable")
func coop_event(_kind: Variant, _payload: Variant) -> void:
	# Server sends events; it never accepts them from clients.
	pass


func _ready() -> void:
	_config = _parse_args(OS.get_cmdline_user_args())
	_quiet = bool(_config.get("quiet", false))
	authority = Authority.new()
	authority.max_rooms = int(_config.get("max_rooms", Protocol.MAX_ROOMS))
	authority.claim_ttl_ms = int(_config.get("claim_ttl_ms", Protocol.DEFAULT_CLAIM_TTL_MS))
	authority.max_claim_ttl_ms = int(_config.get("max_claim_ttl_ms", Protocol.MAX_CLAIM_TTL_MS))
	authority.reconnect_grace_ms = int(_config.get("reconnect_grace_ms", Protocol.DEFAULT_RECONNECT_GRACE_MS))
	authority.log_requests = bool(_config.get("log_requests", false))
	var forced := Protocol.normalize_code(_config.get("room_code", ""))
	if not str(_config.get("room_code", "")).is_empty() and forced.is_empty():
		_fail("invalid --room-code (need six hex characters)")
		return
	authority.forced_code = forced
	var port := 0
	if _config.get("port") != null:
		port = int(_config.get("port", 0))
	elif not forced.is_empty():
		port = Protocol.port_for_code(forced)
	else:
		port = Protocol.DEFAULT_HUB_PORT
	if port < 1024 or port > 65535:
		_fail("invalid port %d" % port)
		return
	var bind := str(_config.get("bind", Protocol.LOOPBACK_HOST))
	_peer = ENetMultiplayerPeer.new()
	_peer.set_bind_ip(bind)
	var max_clients: int = maxi(64, authority.max_rooms * int(Protocol.MAX_PLAYERS) + 8)
	var err := _peer.create_server(port, max_clients)
	if err != OK:
		_fail("bind failed on %s:%d (%s)" % [bind, str(port), error_string(err)])
		return
	multiplayer.multiplayer_peer = _peer
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_started = true
	var mode := "shard" if not forced.is_empty() else "hub"
	_write_ready_file(port, bind, mode)
	print("%s port=%d bind=%s mode=%s protocol=%d" % [READY_MARKER, port, bind, mode, Protocol.PROTOCOL_VERSION])
	if not _quiet:
		print("COOP_SERVER config max_rooms=%d claim_ttl_ms=%d reconnect_grace_ms=%d forced_code=%s" % [authority.max_rooms, authority.claim_ttl_ms, authority.reconnect_grace_ms, "set" if not forced.is_empty() else "none"])


func _process(delta: float) -> void:
	if not _started:
		return
	_tick_accum += delta
	if _tick_accum < _tick_interval:
		return
	_tick_accum = 0.0
	var actions: Array = authority.tick(Time.get_ticks_msec())
	if not actions.is_empty():
		_dispatch(actions)
		_flush_logs()


func _on_peer_connected(peer_id: int) -> void:
	if not _quiet:
		print("COOP_SERVER peer_connected peer=%d" % peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	if not _quiet:
		print("COOP_SERVER peer_disconnected peer=%d" % peer_id)
	if authority == null:
		return
	var actions: Array = authority.on_peer_disconnected(peer_id)
	if not actions.is_empty():
		_dispatch(actions)
	_flush_logs()


func _dispatch(actions: Array) -> void:
	if actions.is_empty() or _peer == null:
		return
	var connected: PackedInt32Array = multiplayer.get_peers()
	for action in actions:
		var target_id: int = int(action.get("peer", 0))
		if target_id <= 1 or not connected.has(target_id):
			continue
		var kind: Variant = action.get("kind", "")
		var payload: Variant = action.get("payload", {})
		coop_event.rpc_id(target_id, kind, payload)


func _flush_logs() -> void:
	if authority == null:
		return
	for line in authority.take_logs():
		if not _quiet:
			print("COOP_SERVER " + str(line))


func _write_ready_file(port: int, bind: String, mode: String) -> void:
	var path := str(_config.get("ready_file", ""))
	if path.is_empty():
		return
	var absolute := path
	if not absolute.is_absolute_path():
		absolute = ProjectSettings.globalize_path("res://").path_join(absolute)
	var directory := absolute.get_base_dir()
	if not directory.is_empty():
		DirAccess.make_dir_recursive_absolute(directory)
	var file := FileAccess.open(absolute, FileAccess.WRITE)
	if file == null:
		printerr("COOP_SERVER could not write ready file: %s" % absolute)
		return
	var record := {
		"status": "ready",
		"port": port,
		"bind": bind,
		"mode": mode,
		"pid": OS.get_process_id(),
		"ready_at_ms": Time.get_ticks_msec(),
		"protocol": Protocol.PROTOCOL_VERSION,
	}
	file.store_string(JSON.stringify(record) + "\n")
	file.close()


func _fail(message: String) -> void:
	_started = false
	printerr("COOP_SERVER_ERROR " + message)
	if is_inside_tree():
		get_tree().quit(2)


func _parse_args(args: PackedStringArray) -> Dictionary:
	var out := {
		"port": null,
		"bind": Protocol.LOOPBACK_HOST,
		"max_rooms": Protocol.MAX_ROOMS,
		"claim_ttl_ms": Protocol.DEFAULT_CLAIM_TTL_MS,
		"max_claim_ttl_ms": Protocol.MAX_CLAIM_TTL_MS,
		"reconnect_grace_ms": Protocol.DEFAULT_RECONNECT_GRACE_MS,
		"room_code": "",
		"ready_file": "",
		"log_requests": false,
		"quiet": false,
	}
	var index := 0
	while index < args.size():
		var token := args[index]
		if token.begins_with("--"):
			var key := token.substr(2)
			var value := ""
			var has_value := false
			var eq := key.find("=")
			if eq >= 0:
				value = key.substr(eq + 1)
				key = key.substr(0, eq)
				has_value = true
			match key:
				"log-requests":
					out["log_requests"] = true
				"quiet":
					out["quiet"] = true
				"port":
					if not has_value and index + 1 < args.size():
						index += 1
						value = args[index]
					out["port"] = int(value)
				"bind":
					if not has_value and index + 1 < args.size():
						index += 1
						value = args[index]
					out["bind"] = value
				"max-rooms":
					if not has_value and index + 1 < args.size():
						index += 1
						value = args[index]
					out["max_rooms"] = int(value)
				"claim-ttl-ms":
					if not has_value and index + 1 < args.size():
						index += 1
						value = args[index]
					out["claim_ttl_ms"] = int(value)
				"max-claim-ttl-ms":
					if not has_value and index + 1 < args.size():
						index += 1
						value = args[index]
					out["max_claim_ttl_ms"] = int(value)
				"reconnect-grace-ms":
					if not has_value and index + 1 < args.size():
						index += 1
						value = args[index]
					out["reconnect_grace_ms"] = int(value)
				"room-code":
					if not has_value and index + 1 < args.size():
						index += 1
						value = args[index]
					out["room_code"] = value
				"ready-file":
					if not has_value and index + 1 < args.size():
						index += 1
						value = args[index]
					out["ready_file"] = value
				_:
					printerr("COOP_SERVER ignoring unknown option --%s" % key)
		index += 1
	return out
