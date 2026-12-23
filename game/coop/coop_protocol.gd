extends RefCounted
## Kitten Tower co-op protocol v1 — shared constants and pure validation helpers.
##
## Used by the authoritative room service (res://server/) and by the shipping
## client adapter (res://game/coop/coop_client.gd, including its offline solo
## session). No secrets, credentials or test issuers live here; private room
## codes are six-hex access codes, not authentication.
##
## Transport: Godot native ENetMultiplayerPeer, reliable RPCs.
## Node path: "CoopNet" relative to the MultiplayerAPI root path ("/root" in the
## game and on the server, so the node lives at /root/CoopNet on both sides).

const PROTOCOL_VERSION := 1

const MAX_PLAYERS := 4
const MAX_ROOMS := 32
const MAX_DISPLAY_NAME := 20
const MAX_CAT_ID := 24
const MAX_COSMETIC_ID := 24

const MAX_SECTION := 63
const MAX_CHECKPOINT := 255
const MAX_COINS := 99999
const MAX_COINS_PER_REPORT := 25
const MAX_TREATS := 32

const DEFAULT_CLAIM_TTL_MS := 5000
const MIN_CLAIM_TTL_MS := 100
const MAX_CLAIM_TTL_MS := 10000

const DEFAULT_RECONNECT_GRACE_MS := 30000

const LOOPBACK_HOST := "127.0.0.1"
const DEFAULT_HUB_PORT := 28700
const LOOPBACK_PORT_BASE := 28700
const LOOPBACK_PORT_SPAN := 1000

const MAX_REQUEST_KEYS := 12
const MAX_PAYLOAD_JSON_CHARS := 1024
const RATE_WINDOW_MS := 10000
const MAX_REQUESTS_PER_WINDOW := 120
const MAX_CLAIMS_PER_WINDOW := 40

const REQUEST_KEYS := {
	"ping": ["t"],
	"create": ["code", "display_name", "cat_id", "cosmetic_id"],
	"join": ["code", "display_name", "cat_id", "cosmetic_id"],
	"resume": ["code", "player_id", "resume_token"],
	"leave": [],
	"close": [],
	"sync": [],
	"progress": ["section", "checkpoint", "coins_delta", "treat"],
	"claim": ["prop", "ttl_ms"],
	"release": ["prop"],
}

const CODE_CHARS := "0123456789ABCDEF"
const ID_PATTERN := "^[a-z0-9][a-z0-9-]{0,23}$"
const PROP_PATTERN := "^[a-z0-9][a-z0-9-]{0,31}(:[a-z0-9-]{1,20})?$"


static func _is_int(value: Variant) -> bool:
	return typeof(value) == TYPE_INT


## Normalizes a six-hex room code (trim + uppercase). Returns "" when invalid.
static func normalize_code(raw: Variant) -> String:
	if typeof(raw) != TYPE_STRING:
		return ""
	var code: String = str(raw).strip_edges().to_upper()
	if code.length() != 6:
		return ""
	for index in range(code.length()):
		if not CODE_CHARS.contains(code[index]):
			return ""
	return code


static func is_valid_code(code: String) -> bool:
	return normalize_code(code) != ""


## Deterministic loopback port for a six-hex room code (local staging shards).
## Range: [LOOPBACK_PORT_BASE, LOOPBACK_PORT_BASE + LOOPBACK_PORT_SPAN - 1].
static func port_for_code(code: String) -> int:
	var normalized := normalize_code(code)
	if normalized.is_empty():
		return -1
	return LOOPBACK_PORT_BASE + (normalized.hex_to_int() % LOOPBACK_PORT_SPAN)


static func generate_code() -> String:
	var bytes := Crypto.new().generate_random_bytes(3)
	return bytes.hex_encode().to_upper()


## Random 128-bit capability token used only to resume one's own seat after a
## drop. It is per-seat, rotated on every resume, never broadcast to others and
## never logged. It is not a service credential.
static func generate_token() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func generate_player_id() -> String:
	return "p" + Crypto.new().generate_random_bytes(4).hex_encode()


static func is_valid_id(value: Variant, pattern: String = ID_PATTERN) -> bool:
	if typeof(value) != TYPE_STRING:
		return false
	var regex := RegEx.new()
	regex.compile(pattern)
	return regex.search(str(value)) != null


static func is_valid_prop(prop: Variant) -> bool:
	return is_valid_id(prop, PROP_PATTERN)


static func is_valid_treat(treat: Variant) -> bool:
	return is_valid_id(treat, ID_PATTERN)


## Sanitizes a display name: trims, strips control characters and clamps length.
static func sanitize_display_name(raw: Variant) -> String:
	if typeof(raw) != TYPE_STRING:
		return ""
	var out := ""
	for character in str(raw).strip_edges():
		if character.unicode_at(0) >= 32 and character.unicode_at(0) != 127:
			out += character
		if out.length() >= MAX_DISPLAY_NAME:
			break
	return out


## Validates and normalizes a player profile. Returns
## {"ok": bool, "error": String, "profile": {display_name, cat_id, cosmetic_id}}.
static func validate_profile(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "invalid_profile", "profile": {}}
	var display_name := sanitize_display_name(raw.get("display_name", ""))
	if display_name.is_empty():
		return {"ok": false, "error": "invalid_profile", "profile": {}}
	var cat_id: Variant = raw.get("cat_id", "tigrou")
	if not is_valid_id(cat_id):
		return {"ok": false, "error": "invalid_profile", "profile": {}}
	var cosmetic_id: Variant = raw.get("cosmetic_id", "")
	if typeof(cosmetic_id) != TYPE_STRING:
		return {"ok": false, "error": "invalid_profile", "profile": {}}
	if not cosmetic_id.is_empty() and not is_valid_id(cosmetic_id):
		return {"ok": false, "error": "invalid_profile", "profile": {}}
	if str(cat_id).length() > MAX_CAT_ID or cosmetic_id.length() > MAX_COSMETIC_ID:
		return {"ok": false, "error": "invalid_profile", "profile": {}}
	return {
		"ok": true,
		"error": "",
		"profile": {
			"display_name": display_name,
			"cat_id": str(cat_id),
			"cosmetic_id": cosmetic_id,
		},
	}


static func fresh_state() -> Dictionary:
	return {
		"section": 0,
		"checkpoint": 0,
		"coins": 0,
		"treats": [],
	}


static func fresh_claims() -> Dictionary:
	return {}


## Pure shared-climb state transition. Validates the whole request before
## mutating. Returns {"ok", "error", "state" (new copy), "changed"}.
static func apply_progress(current: Dictionary, payload: Variant) -> Dictionary:
	if typeof(payload) != TYPE_DICTIONARY:
		return {"ok": false, "error": "invalid_request", "state": current.duplicate(true), "changed": false}
	var request: Dictionary = payload
	if request.is_empty():
		return {"ok": false, "error": "invalid_request", "state": current.duplicate(true), "changed": false}
	for key in request:
		if not (key in ["section", "checkpoint", "coins_delta", "treat"]):
			return {"ok": false, "error": "invalid_request", "state": current.duplicate(true), "changed": false}
	var next: Dictionary = current.duplicate(true)
	var changed := false
	if request.has("section"):
		var requested_section: Variant = request["section"]
		if not _is_int(requested_section):
			return {"ok": false, "error": "invalid_request", "state": current.duplicate(true), "changed": false}
		if requested_section < 0 or requested_section > MAX_SECTION:
			return {"ok": false, "error": "progress_out_of_range", "state": current.duplicate(true), "changed": false}
		if requested_section > int(next["section"]) + 1:
			return {"ok": false, "error": "progress_out_of_range", "state": current.duplicate(true), "changed": false}
		if requested_section > int(next["section"]):
			next["section"] = requested_section
			changed = true
	if request.has("checkpoint"):
		var requested_checkpoint: Variant = request["checkpoint"]
		if not _is_int(requested_checkpoint):
			return {"ok": false, "error": "invalid_request", "state": current.duplicate(true), "changed": false}
		if requested_checkpoint < 0 or requested_checkpoint > MAX_CHECKPOINT:
			return {"ok": false, "error": "progress_out_of_range", "state": current.duplicate(true), "changed": false}
		if requested_checkpoint > int(next["checkpoint"]) + 1:
			return {"ok": false, "error": "progress_out_of_range", "state": current.duplicate(true), "changed": false}
		if requested_checkpoint > int(next["checkpoint"]):
			next["checkpoint"] = requested_checkpoint
			changed = true
	if request.has("coins_delta"):
		var delta: Variant = request["coins_delta"]
		if not _is_int(delta):
			return {"ok": false, "error": "invalid_request", "state": current.duplicate(true), "changed": false}
		if delta < 0 or delta > MAX_COINS_PER_REPORT:
			return {"ok": false, "error": "coins_out_of_range", "state": current.duplicate(true), "changed": false}
		if int(next["coins"]) + delta > MAX_COINS:
			return {"ok": false, "error": "coins_out_of_range", "state": current.duplicate(true), "changed": false}
		if delta > 0:
			next["coins"] = int(next["coins"]) + delta
			changed = true
	if request.has("treat"):
		var treat: Variant = request["treat"]
		if not is_valid_treat(treat):
			return {"ok": false, "error": "invalid_treat", "state": current.duplicate(true), "changed": false}
		var treats: Array = next["treats"]
		if treats.has(treat):
			return {"ok": false, "error": "treat_already_taken", "state": current.duplicate(true), "changed": false}
		if treats.size() >= MAX_TREATS:
			return {"ok": false, "error": "treat_limit", "state": current.duplicate(true), "changed": false}
		treats.append(str(treat))
		changed = true
	return {"ok": true, "error": "", "state": next, "changed": changed}


## Pure exclusive-claim transition. A claim is "one cat interacts at a time"
## per prop/note id. Returns {"ok", "error", "claims" (new copy), "changed",
## "renewed", "expires_at_ms", "holder"}.
static func apply_claim(claims: Dictionary, player_id: String, prop: String, requested_ttl_ms: Variant, now_ms: int, default_ttl_ms: int, max_ttl_ms: int) -> Dictionary:
	var next: Dictionary = claims.duplicate(true)
	if not is_valid_prop(prop):
		return {"ok": false, "error": "invalid_prop", "claims": next, "changed": false, "renewed": false, "expires_at_ms": 0, "holder": ""}
	var ttl := default_ttl_ms
	if requested_ttl_ms != null:
		if not _is_int(requested_ttl_ms):
			return {"ok": false, "error": "invalid_request", "claims": next, "changed": false, "renewed": false, "expires_at_ms": 0, "holder": ""}
		if requested_ttl_ms < 0:
			return {"ok": false, "error": "invalid_request", "claims": next, "changed": false, "renewed": false, "expires_at_ms": 0, "holder": ""}
		if requested_ttl_ms > 0:
			ttl = clampi(requested_ttl_ms, MIN_CLAIM_TTL_MS, max_ttl_ms)
	else:
		ttl = clampi(default_ttl_ms, MIN_CLAIM_TTL_MS, max_ttl_ms)
	var existing: Variant = next.get(prop, null)
	if typeof(existing) == TYPE_DICTIONARY:
		var holder: String = str(existing.get("player_id", ""))
		var expires_at: int = int(existing.get("expires_at_ms", 0))
		if expires_at > now_ms and holder != player_id:
			return {
				"ok": false,
				"error": "claim_conflict",
				"claims": next,
				"changed": false,
				"renewed": false,
				"expires_at_ms": expires_at,
				"holder": holder,
			}
		if expires_at > now_ms and holder == player_id:
			existing["expires_at_ms"] = now_ms + ttl
			next[prop] = existing
			return {"ok": true, "error": "", "claims": next, "changed": true, "renewed": true, "expires_at_ms": now_ms + ttl, "holder": player_id}
	next[prop] = {
		"player_id": player_id,
		"expires_at_ms": now_ms + ttl,
		"claimed_at_ms": now_ms,
	}
	return {"ok": true, "error": "", "claims": next, "changed": true, "renewed": false, "expires_at_ms": now_ms + ttl, "holder": player_id}


## Pure claim release. Returns {"ok", "error", "claims", "changed", "holder"}.
static func apply_release(claims: Dictionary, player_id: String, prop: String, now_ms: int) -> Dictionary:
	var next: Dictionary = claims.duplicate(true)
	if not is_valid_prop(prop):
		return {"ok": false, "error": "invalid_prop", "claims": next, "changed": false, "holder": ""}
	if not next.has(prop):
		return {"ok": true, "error": "", "claims": next, "changed": false, "holder": ""}
	var existing: Dictionary = next[prop]
	var holder: String = str(existing.get("player_id", ""))
	var expires_at: int = int(existing.get("expires_at_ms", 0))
	if expires_at <= now_ms:
		next.erase(prop)
		return {"ok": true, "error": "", "claims": next, "changed": true, "holder": holder}
	if holder != player_id:
		return {"ok": false, "error": "not_holder", "claims": next, "changed": false, "holder": holder}
	next.erase(prop)
	return {"ok": true, "error": "", "claims": next, "changed": true, "holder": holder}


## Removes expired claims in place. Returns true when anything was removed.
static func expire_claims(claims: Dictionary, now_ms: int) -> bool:
	var expired: Array = []
	for prop in claims:
		var entry: Variant = claims[prop]
		if typeof(entry) != TYPE_DICTIONARY or int(entry.get("expires_at_ms", 0)) <= now_ms:
			expired.append(prop)
	for prop in expired:
		claims.erase(prop)
	return not expired.is_empty()


## Public claim map for room snapshots: prop -> {player_id, expires_in_ms}.
static func public_claims(claims: Dictionary, now_ms: int) -> Dictionary:
	var out := {}
	for prop in claims:
		var entry: Variant = claims[prop]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var remaining: int = maxi(0, int(entry.get("expires_at_ms", 0)) - now_ms)
		if remaining <= 0:
			continue
		out[str(prop)] = {"player_id": str(entry.get("player_id", "")), "expires_in_ms": remaining}
	return out


## Validates the top-level request envelope shared by server and client.
## Returns {"ok", "error"}. `request_protocol` is required for room-entry
## requests and validated when present on any request.
static func validate_request(kind: String, payload: Variant, require_protocol: bool = false) -> Dictionary:
	if not REQUEST_KEYS.has(kind):
		return {"ok": false, "error": "unknown_request"}
	if typeof(payload) != TYPE_DICTIONARY:
		return {"ok": false, "error": "invalid_request"}
	var request: Dictionary = payload
	if request.size() > MAX_REQUEST_KEYS:
		return {"ok": false, "error": "invalid_request"}
	var allowed: Array = REQUEST_KEYS[kind]
	for key in request:
		if typeof(key) != TYPE_STRING:
			return {"ok": false, "error": "invalid_request"}
		if key == "protocol":
			continue
		if not allowed.has(key):
			return {"ok": false, "error": "invalid_request"}
	if request.has("protocol"):
		if not _is_int(request["protocol"]) or int(request["protocol"]) != PROTOCOL_VERSION:
			return {"ok": false, "error": "protocol_mismatch"}
	elif require_protocol:
		return {"ok": false, "error": "protocol_mismatch"}
	return {"ok": true, "error": ""}


static func payload_size_ok(payload: Variant) -> bool:
	if typeof(payload) != TYPE_DICTIONARY:
		return false
	return JSON.stringify(payload).length() <= MAX_PAYLOAD_JSON_CHARS
