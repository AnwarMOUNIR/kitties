extends RefCounted
## Authoritative co-op room rules for Kitten Tower.
##
## Pure room/seat/state/claim authority with no network dependencies: the
## server node (res://server/coop_server.gd) feeds it sanitized peer ids and
## RPC payloads and dispatches the returned actions. Every decision is made
## here from server-side state; clients only send intents.
##
## Responsibilities:
##  - 1-4 player private rooms keyed by six-hex codes (or one forced code per
##    loopback staging shard).
##  - create / join / leave / close / reconnect (capability-token resume).
##  - host migration on leave, disconnect and resume.
##  - room isolation: state, claims and broadcasts never cross rooms.
##  - shared climb state: section, checkpoint, coins, treats (validated).
##  - exclusive prop/piano contention claims with release and expiry.
##  - rate limiting and strict payload validation.
##
## Actions returned to the transport: [{peer: int, kind: String, payload: Dictionary}]
## Only seats and peers on the server are trusted (see docs/COOP_PROTOCOL.md).

const Protocol = preload("res://game/coop/coop_protocol.gd")

var max_rooms: int = Protocol.MAX_ROOMS
var claim_ttl_ms: int = Protocol.DEFAULT_CLAIM_TTL_MS
var max_claim_ttl_ms: int = Protocol.MAX_CLAIM_TTL_MS
var reconnect_grace_ms: int = Protocol.DEFAULT_RECONNECT_GRACE_MS
## Non-empty in loopback shard mode: this server hosts exactly one room with
## this code (clients derive the loopback port from the code).
var forced_code: String = ""
var max_requests_per_window: int = Protocol.MAX_REQUESTS_PER_WINDOW
var max_claims_per_window: int = Protocol.MAX_CLAIMS_PER_WINDOW
var rate_window_ms: int = Protocol.RATE_WINDOW_MS
var log_requests: bool = false

## Public (tests/diagnostics only; do not ship to clients).
var rooms: Dictionary = {}          # code -> room
var peer_to_player: Dictionary = {} # peer_id (int) -> player_id
var player_to_room: Dictionary = {} # player_id -> code
var logs: Array[String] = []

var _rate: Dictionary = {}          # peer_id -> {start, count, claims}
var _join_seq: int = 0

# ---------------------------------------------------------------------------
# Public entry points (transport-facing)
# ---------------------------------------------------------------------------

func handle(peer_id: int, kind: Variant, payload: Variant) -> Array:
	var actions: Array = []
	if typeof(peer_id) != TYPE_INT or peer_id <= 1:
		return actions
	var now := Time.get_ticks_msec()
	if typeof(kind) != TYPE_STRING:
		_error(actions, peer_id, "?", "invalid_request")
		return actions
	var request_kind: String = kind
	if not _take_rate(peer_id, request_kind, now):
		_error(actions, peer_id, request_kind, "rate_limited")
		return actions
	if not Protocol.payload_size_ok(payload):
		_error(actions, peer_id, request_kind, "request_too_large")
		return actions
	var requires_protocol := request_kind in ["create", "join", "resume"]
	var envelope := Protocol.validate_request(request_kind, payload, requires_protocol)
	if not envelope.ok:
		_error(actions, peer_id, request_kind, str(envelope.error))
		return actions
	var request: Dictionary = payload
	if request.has("protocol"):
		request = request.duplicate()
		request.erase("protocol")
	if log_requests:
		logs.append("request peer=%d kind=%s" % [peer_id, request_kind])
	match request_kind:
		"ping":
			_handle_ping(peer_id, request, now, actions)
		"create":
			_handle_create(peer_id, request, now, actions)
		"join":
			_handle_join(peer_id, request, now, actions)
		"resume":
			_handle_resume(peer_id, request, now, actions)
		"leave":
			_handle_leave(peer_id, request, now, actions)
		"close":
			_handle_close(peer_id, request, now, actions)
		"sync":
			_handle_sync(peer_id, request, now, actions)
		"progress":
			_handle_progress(peer_id, request, now, actions)
		"claim":
			_handle_claim(peer_id, request, now, actions)
		"release":
			_handle_release(peer_id, request, now, actions)
		_:
			_error(actions, peer_id, request_kind, "unknown_request")
	return actions


## Called by the transport when ENet reports that a peer vanished. The seat is
## kept for reconnect_grace_ms so the same player can resume it with their
## capability token; claims held by that player are released immediately and
## host duties migrate right away.
func on_peer_disconnected(peer_id: int) -> Array:
	var actions: Array = []
	var now := Time.get_ticks_msec()
	_rate.erase(peer_id)
	var pid: String = str(peer_to_player.get(peer_id, ""))
	if pid.is_empty():
		return actions
	peer_to_player.erase(peer_id)
	var code: String = str(player_to_room.get(pid, ""))
	if code.is_empty() or not rooms.has(code):
		return actions
	var room: Dictionary = rooms[code]
	if not room.players.has(pid):
		return actions
	var player: Dictionary = room.players[pid]
	player.connected = false
	player.peer_id = 0
	player.disconnected_at_ms = now
	var claims_changed: bool = _release_member_claims(room, pid)
	room.last_activity_ms = now
	if reconnect_grace_ms <= 0:
		_drop_member(room, pid)
		if room.members.is_empty():
			rooms.erase(code)
			logs.append("room_removed code=%s reason=last_left" % _mask(code))
			return actions
		room.revision = int(room.revision) + 1
		_broadcast_room(actions, room, "member_left", now)
		logs.append("seat_left player=%s room=%s" % [pid, _mask(code)])
		return actions
	var host_changed: bool = _recompute_host(room)
	room.revision = int(room.revision) + 1
	_broadcast_room(actions, room, "member_disconnected", now)
	logs.append("seat_disconnected player=%s room=%s grace_ms=%d host_changed=%s claims_released=%s" % [pid, _mask(code), reconnect_grace_ms, str(host_changed), str(claims_changed)])
	return actions


## Periodic maintenance: expire claims and disconnected seats whose reconnect
## grace elapsed, and remove empty rooms.
func tick(now_ms: int) -> Array:
	var actions: Array = []
	for code in rooms.keys():
		if not rooms.has(code):
			continue
		var room: Dictionary = rooms[code]
		var changed := false
		if Protocol.expire_claims(room.claims, now_ms):
			changed = true
		var expired: Array = []
		for pid in room.members:
			var player: Dictionary = room.players[pid]
			if not player.connected and now_ms - int(player.disconnected_at_ms) > reconnect_grace_ms:
				expired.append(pid)
		for pid in expired:
			_drop_member(room, pid)
			changed = true
		if room.members.is_empty():
			rooms.erase(code)
			logs.append("room_removed code=%s reason=grace_expired" % _mask(code))
			continue
		if changed:
			room.revision = int(room.revision) + 1
			room.last_activity_ms = now_ms
			_broadcast_room(actions, room, "tick", now_ms)
	return actions


## Drains the authority log so the transport can print it.
func take_logs() -> Array:
	var out: Array = logs.duplicate()
	logs.clear()
	return out

# ---------------------------------------------------------------------------
# Request handlers
# ---------------------------------------------------------------------------

func _handle_ping(peer_id: int, request: Dictionary, now: int, actions: Array) -> void:
	var token: Variant = request.get("t", 0)
	var stamp := 0
	if typeof(token) == TYPE_INT and absi(int(token)) <= 2000000000:
		stamp = int(token)
	_emit(actions, peer_id, "pong", {"t": stamp, "server_ms": now})


func _handle_create(peer_id: int, request: Dictionary, now: int, actions: Array) -> void:
	if peer_to_player.has(peer_id):
		_error(actions, peer_id, "create", "already_in_room")
		return
	var profile_result := Protocol.validate_profile(request)
	if not profile_result.ok:
		_error(actions, peer_id, "create", str(profile_result.error))
		return
	var code := ""
	if not forced_code.is_empty():
		if request.has("code") and not str(request.get("code", "")).is_empty():
			if Protocol.normalize_code(request.get("code")) != forced_code:
				_error(actions, peer_id, "create", "invalid_code")
				return
		code = forced_code
		if rooms.has(code):
			_error(actions, peer_id, "create", "room_unavailable")
			return
	else:
		if request.has("code") and not str(request.get("code", "")).is_empty():
			_error(actions, peer_id, "create", "invalid_request")
			return
		if rooms.size() >= max_rooms:
			_error(actions, peer_id, "create", "rooms_full")
			return
		for attempt in range(64):
			var candidate := Protocol.generate_code()
			if not rooms.has(candidate):
				code = candidate
				break
		if code.is_empty():
			_error(actions, peer_id, "create", "room_unavailable")
			return
	var pid := _new_player_id()
	var token := Protocol.generate_token()
	var profile: Dictionary = profile_result.profile
	_join_seq += 1
	var player := {
		"player_id": pid,
		"slot": 0,
		"display_name": profile.display_name,
		"cat_id": profile.cat_id,
		"cosmetic_id": profile.cosmetic_id,
		"connected": true,
		"peer_id": peer_id,
		"resume_token": token,
		"joined_seq": _join_seq,
		"disconnected_at_ms": 0,
	}
	var room := {
		"code": code,
		"created_at_ms": now,
		"last_activity_ms": now,
		"revision": 1,
		"host_player_id": pid,
		"members": [pid],
		"players": {pid: player},
		"state": Protocol.fresh_state(),
		"claims": Protocol.fresh_claims(),
	}
	rooms[code] = room
	peer_to_player[peer_id] = pid
	player_to_room[pid] = code
	_emit(actions, peer_id, "welcome", _welcome(room, player, now, false))
	logs.append("room_created room=%s host=%s members=1" % [_mask(code), pid])


func _handle_join(peer_id: int, request: Dictionary, now: int, actions: Array) -> void:
	if peer_to_player.has(peer_id):
		_error(actions, peer_id, "join", "already_in_room")
		return
	if not request.has("code"):
		_error(actions, peer_id, "join", "invalid_code")
		return
	var code := Protocol.normalize_code(request.get("code", ""))
	if code.is_empty():
		_error(actions, peer_id, "join", "invalid_code")
		return
	if not forced_code.is_empty() and code != forced_code:
		_error(actions, peer_id, "join", "room_not_found")
		return
	if not rooms.has(code):
		_error(actions, peer_id, "join", "room_not_found")
		return
	var profile_result := Protocol.validate_profile(request)
	if not profile_result.ok:
		_error(actions, peer_id, "join", str(profile_result.error))
		return
	var room: Dictionary = rooms[code]
	if room.members.size() >= Protocol.MAX_PLAYERS:
		_error(actions, peer_id, "join", "room_full")
		return
	var pid := _new_player_id()
	var token := Protocol.generate_token()
	var profile: Dictionary = profile_result.profile
	_join_seq += 1
	var slot := _free_slot(room)
	var player := {
		"player_id": pid,
		"slot": slot,
		"display_name": profile.display_name,
		"cat_id": profile.cat_id,
		"cosmetic_id": profile.cosmetic_id,
		"connected": true,
		"peer_id": peer_id,
		"resume_token": token,
		"joined_seq": _join_seq,
		"disconnected_at_ms": 0,
	}
	room.members.append(pid)
	room.players[pid] = player
	room.revision = int(room.revision) + 1
	room.last_activity_ms = now
	peer_to_player[peer_id] = pid
	player_to_room[pid] = code
	_emit(actions, peer_id, "welcome", _welcome(room, player, now, false))
	_broadcast_room(actions, room, "member_joined", now, peer_id)
	logs.append("room_joined room=%s player=%s slot=%d members=%d" % [_mask(code), pid, slot, room.members.size()])


func _handle_resume(peer_id: int, request: Dictionary, now: int, actions: Array) -> void:
	if peer_to_player.has(peer_id):
		_error(actions, peer_id, "resume", "already_in_room")
		return
	var code := Protocol.normalize_code(request.get("code", ""))
	if code.is_empty():
		_error(actions, peer_id, "resume", "invalid_code")
		return
	if not rooms.has(code):
		_error(actions, peer_id, "resume", "room_not_found")
		return
	var room: Dictionary = rooms[code]
	var pid: Variant = request.get("player_id", "")
	var token: Variant = request.get("resume_token", "")
	if typeof(pid) != TYPE_STRING or typeof(token) != TYPE_STRING:
		_error(actions, peer_id, "resume", "resume_denied")
		return
	if not room.players.has(pid):
		_error(actions, peer_id, "resume", "resume_denied")
		return
	var player: Dictionary = room.players[pid]
	var stored_token: String = str(player.resume_token)
	var supplied: String = str(token)
	var token_ok: bool = stored_token.length() > 0 and supplied.length() == stored_token.length() and Crypto.new().constant_time_compare(supplied.to_utf8_buffer(), stored_token.to_utf8_buffer())
	if not token_ok:
		_error(actions, peer_id, "resume", "resume_denied")
		logs.append("resume_denied room=%s player=%s reason=token" % [_mask(code), str(pid)])
		return
	if player.connected:
		_error(actions, peer_id, "resume", "already_connected")
		return
	if now - int(player.disconnected_at_ms) > reconnect_grace_ms:
		_drop_member(room, pid)
		if room.members.is_empty():
			rooms.erase(code)
			logs.append("room_removed code=%s reason=grace_expired" % _mask(code))
		else:
			room.revision = int(room.revision) + 1
			_broadcast_room(actions, room, "member_removed", now)
		_error(actions, peer_id, "resume", "resume_expired")
		return
	var old_seq: int = int(player.joined_seq)
	player.connected = true
	player.peer_id = peer_id
	player.disconnected_at_ms = 0
	player.resume_token = Protocol.generate_token()
	player.joined_seq = old_seq
	peer_to_player[peer_id] = pid
	player_to_room[pid] = code
	_recompute_host(room)
	room.revision = int(room.revision) + 1
	room.last_activity_ms = now
	_emit(actions, peer_id, "welcome", _welcome(room, player, now, true))
	_broadcast_room(actions, room, "resumed", now, peer_id)
	logs.append("resume_ok room=%s player=%s" % [_mask(code), pid])


func _handle_leave(peer_id: int, request: Dictionary, now: int, actions: Array) -> void:
	var pid: String = str(peer_to_player.get(peer_id, ""))
	if pid.is_empty():
		_error(actions, peer_id, "leave", "not_in_room")
		return
	var code: String = str(player_to_room.get(pid, ""))
	if code.is_empty() or not rooms.has(code):
		peer_to_player.erase(peer_id)
		_error(actions, peer_id, "leave", "not_in_room")
		return
	var room: Dictionary = rooms[code]
	peer_to_player.erase(peer_id)
	_drop_member(room, pid)
	_emit(actions, peer_id, "left", {"ok": true, "code": code, "reason": "left"})
	if room.members.is_empty():
		rooms.erase(code)
		logs.append("room_removed code=%s reason=last_left" % _mask(code))
		return
	_recompute_host(room)
	room.revision = int(room.revision) + 1
	room.last_activity_ms = now
	_broadcast_room(actions, room, "member_left", now)
	logs.append("room_left room=%s player=%s members=%d" % [_mask(code), pid, room.members.size()])


func _handle_close(peer_id: int, request: Dictionary, now: int, actions: Array) -> void:
	var pid: String = str(peer_to_player.get(peer_id, ""))
	if pid.is_empty():
		_error(actions, peer_id, "close", "not_in_room")
		return
	var code: String = str(player_to_room.get(pid, ""))
	if code.is_empty() or not rooms.has(code):
		peer_to_player.erase(peer_id)
		_error(actions, peer_id, "close", "not_in_room")
		return
	var room: Dictionary = rooms[code]
	if str(room.host_player_id) != pid:
		_error(actions, peer_id, "close", "not_host")
		return
	for member_pid in room.members.duplicate():
		var member: Dictionary = room.players[member_pid]
		var member_peer: int = int(member.peer_id)
		if member.connected and member_peer > 1:
			_emit(actions, member_peer, "room_closed", {"ok": true, "code": code, "reason": "host_closed"})
			peer_to_player.erase(member_peer)
		player_to_room.erase(member_pid)
	rooms.erase(code)
	logs.append("room_closed room=%s host=%s members=%d" % [_mask(code), pid, room.members.size()])


func _handle_sync(peer_id: int, request: Dictionary, now: int, actions: Array) -> void:
	var pid: String = str(peer_to_player.get(peer_id, ""))
	var room: Dictionary = _room_for_player(pid)
	if room.is_empty():
		_error(actions, peer_id, "sync", "not_in_room")
		return
	_emit(actions, peer_id, "room", {"room": _snapshot(room, now), "reason": "sync"})


func _handle_progress(peer_id: int, request: Dictionary, now: int, actions: Array) -> void:
	var pid: String = str(peer_to_player.get(peer_id, ""))
	var room: Dictionary = _room_for_player(pid)
	if room.is_empty():
		_error(actions, peer_id, "progress", "not_in_room")
		return
	var result := Protocol.apply_progress(room.state, request)
	if not result.ok:
		_error(actions, peer_id, "progress", str(result.error))
		return
	if result.changed:
		room.state = result.state
		room.revision = int(room.revision) + 1
		room.last_activity_ms = now
		_broadcast_room(actions, room, "state", now)
		logs.append("progress room=%s player=%s section=%d checkpoint=%d coins=%d treats=%d" % [_mask(str(room.code)), pid, int(room.state.section), int(room.state.checkpoint), int(room.state.coins), room.state.treats.size()])
	else:
		_emit(actions, peer_id, "room", {"room": _snapshot(room, now), "reason": "noop"})


func _handle_claim(peer_id: int, request: Dictionary, now: int, actions: Array) -> void:
	var pid: String = str(peer_to_player.get(peer_id, ""))
	var room: Dictionary = _room_for_player(pid)
	if room.is_empty():
		_error(actions, peer_id, "claim", "not_in_room")
		return
	var prop: Variant = request.get("prop", "")
	if typeof(prop) != TYPE_STRING:
		_emit(actions, peer_id, "claim_result", {"ok": false, "prop": "", "error": "invalid_prop", "holder": "", "expires_in_ms": 0})
		return
	var ttl: Variant = null
	if request.has("ttl_ms"):
		ttl = request.get("ttl_ms")
	var result := Protocol.apply_claim(room.claims, pid, str(prop), ttl, now, claim_ttl_ms, max_claim_ttl_ms)
	if not result.ok:
		_emit(actions, peer_id, "claim_result", {
			"ok": false,
			"prop": str(prop),
			"error": str(result.error),
			"holder": str(result.holder),
			"expires_in_ms": maxi(0, int(result.expires_at_ms) - now),
		})
		return
	room.claims = result.claims
	room.revision = int(room.revision) + 1
	room.last_activity_ms = now
	_emit(actions, peer_id, "claim_result", {
		"ok": true,
		"prop": str(prop),
		"error": "",
		"holder": pid,
		"renewed": bool(result.renewed),
		"expires_in_ms": int(result.expires_at_ms) - now,
	})
	_broadcast_room(actions, room, "claims", now)
	logs.append("claim room=%s player=%s prop=%s renewed=%s" % [_mask(str(room.code)), pid, str(prop), str(result.renewed)])


func _handle_release(peer_id: int, request: Dictionary, now: int, actions: Array) -> void:
	var pid: String = str(peer_to_player.get(peer_id, ""))
	var room: Dictionary = _room_for_player(pid)
	if room.is_empty():
		_error(actions, peer_id, "release", "not_in_room")
		return
	var prop: Variant = request.get("prop", "")
	if typeof(prop) != TYPE_STRING:
		_emit(actions, peer_id, "claim_result", {"ok": false, "prop": "", "error": "invalid_prop", "holder": ""})
		return
	var result := Protocol.apply_release(room.claims, pid, str(prop), now)
	if not result.ok:
		_emit(actions, peer_id, "claim_result", {"ok": false, "prop": str(prop), "error": str(result.error), "holder": str(result.holder)})
		return
	if result.changed:
		room.claims = result.claims
		room.revision = int(room.revision) + 1
		room.last_activity_ms = now
		_broadcast_room(actions, room, "claims", now)
	_emit(actions, peer_id, "claim_result", {"ok": true, "prop": str(prop), "error": "", "released": bool(result.changed)})
	logs.append("release room=%s player=%s prop=%s released=%s" % [_mask(str(room.code)), pid, str(prop), str(result.changed)])

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

func _mask(code: String) -> String:
	if code.length() <= 2:
		return "****"
	return "****" + code.substr(code.length() - 2, 2)


func _emit(actions: Array, peer: int, kind: String, payload: Dictionary) -> void:
	actions.append({"peer": peer, "kind": kind, "payload": payload})


func _error(actions: Array, peer: int, request_kind: String, code: String) -> void:
	_emit(actions, peer, "error", {"ok": false, "request": request_kind, "error": code})
	logs.append("request_denied peer=%d kind=%s error=%s" % [peer, request_kind, code])


func _take_rate(peer: int, kind: String, now: int) -> bool:
	var window: Dictionary = _rate.get(peer, {"start": now, "count": 0, "claims": 0})
	if now - int(window.start) >= rate_window_ms:
		window = {"start": now, "count": 0, "claims": 0}
	window.count = int(window.count) + 1
	if kind in ["claim", "release"]:
		window.claims = int(window.claims) + 1
	_rate[peer] = window
	return int(window.count) <= max_requests_per_window and int(window.claims) <= max_claims_per_window


func _new_player_id() -> String:
	for attempt in range(64):
		var candidate := Protocol.generate_player_id()
		if not player_to_room.has(candidate):
			return candidate
	return "p" + Crypto.new().generate_random_bytes(8).hex_encode()


func _free_slot(room: Dictionary) -> int:
	var used: Array = []
	for pid in room.members:
		used.append(int(room.players[pid].slot))
	for slot in range(Protocol.MAX_PLAYERS):
		if not used.has(slot):
			return slot
	return room.members.size()


func _room_for_player(pid: String) -> Dictionary:
	if pid.is_empty():
		return {}
	var code: String = str(player_to_room.get(pid, ""))
	if code.is_empty() or not rooms.has(code):
		return {}
	var room: Dictionary = rooms[code]
	if not room.players.has(pid):
		return {}
	return room


func _room_for_peer(peer_id: int) -> Dictionary:
	return _room_for_player(str(peer_to_player.get(peer_id, "")))


func _recompute_host(room: Dictionary) -> bool:
	var previous: String = str(room.host_player_id)
	var best_pid := ""
	var best_seq := 2147483647
	for pid in room.members:
		var player: Dictionary = room.players[pid]
		if not player.connected:
			continue
		var seq := int(player.joined_seq)
		if seq < best_seq:
			best_seq = seq
			best_pid = pid
	room.host_player_id = best_pid
	return previous != best_pid


func _release_member_claims(room: Dictionary, pid: String) -> bool:
	var changed := false
	for prop in room.claims.keys():
		var entry: Variant = room.claims[prop]
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("player_id", "")) == pid:
			room.claims.erase(prop)
			changed = true
	return changed


## Removes a seat from a room (claims released, player mapping cleared). Host
## recomputation and room deletion are the caller's responsibility.
func _drop_member(room: Dictionary, pid: String) -> void:
	_release_member_claims(room, pid)
	room.members.erase(pid)
	room.players.erase(pid)
	player_to_room.erase(pid)
	if room.members.has(pid):
		room.members.erase(pid)


func _snapshot(room: Dictionary, now: int) -> Dictionary:
	var players: Array = []
	var host_pid: String = str(room.host_player_id)
	for pid in room.members:
		var player: Dictionary = room.players[pid]
		players.append({
			"player_id": str(pid),
			"slot": int(player.slot),
			"display_name": str(player.display_name),
			"cat_id": str(player.cat_id),
			"cosmetic_id": str(player.cosmetic_id),
			"connected": bool(player.connected),
			"is_host": str(pid) == host_pid,
		})
	players.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.slot) < int(b.slot))
	return {
		"code": str(room.code),
		"protocol": Protocol.PROTOCOL_VERSION,
		"revision": int(room.revision),
		"max_players": Protocol.MAX_PLAYERS,
		"host_player_id": host_pid,
		"state": room.state.duplicate(true),
		"claims": Protocol.public_claims(room.claims, now),
		"players": players,
	}


func _welcome(room: Dictionary, player: Dictionary, now: int, resumed: bool) -> Dictionary:
	return {
		"ok": true,
		"protocol": Protocol.PROTOCOL_VERSION,
		"code": str(room.code),
		"player_id": str(player.player_id),
		"resume_token": str(player.resume_token),
		"resumed": resumed,
		"room": _snapshot(room, now),
	}


func _broadcast_room(actions: Array, room: Dictionary, reason: String, now: int, exclude_peer: int = -1) -> void:
	var snapshot := _snapshot(room, now)
	for pid in room.members:
		var player: Dictionary = room.players[pid]
		if not player.connected:
			continue
		var peer: int = int(player.peer_id)
		if peer <= 1 or peer == exclude_peer:
			continue
		_emit(actions, peer, "room", {"room": snapshot.duplicate(true), "reason": reason})
