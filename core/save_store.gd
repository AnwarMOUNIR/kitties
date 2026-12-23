extends Node
## Profile, economy, ownership, checkpoint and atomic persistence.
## Fresh redo schema (v1). No dependency on the archived old project's saves.

signal changed
signal coins_changed(amount: int, reason: String)
signal purchase_made(offer: Dictionary, result: Dictionary)

const PRIMARY := "user://profile.json"
const BACKUP := "user://profile.bak.json"
const TMP := "user://profile.tmp.json"
const SCHEMA := 1
const STARTING_COINS := 180

var data: Dictionary = {}
var loaded_from_backup := false
var recovery_note := ""
var last_error := ""
var _test_profile: bool = false
var _batch_depth := 0
var _batch_dirty := false
var _defer_token := 0
var _defer_active := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	reload()

func _default_profile() -> Dictionary:
	return {
		"schema": SCHEMA,
		"created_at": _now(),
		"updated_at": _now(),
		"coins": STARTING_COINS,
		"owned_cats": Catalog.starter_owned_cats(),
		"owned_pieces": [],
		"owned_sets": [],
		"owned_trails": Catalog.starter_owned_trails(),
		"equipped": Catalog.default_equipped(),
		"companion": {"enabled": true, "cat": "", "quiet": false},
		"emote": "wave",
		"tutorial": {"first_pad": false, "met_mochi": false, "lounge_entered": false, "purchased": false, "piano_played": false},
		"checkpoint": {"valid": false, "section_index": 0, "mode": "chase", "lounge": "", "pad": "start"},
		"stats": {"sections_cleared": 0, "loops": 0, "coins_earned": 0, "treats_eaten": 0, "photos": 0, "best_section": 0, "chase_clears": 0, "coop_visits": 0, "max_players": 1},
		"seen_onboarding": false,
		"last_play": "",
		"session_count": 0,
	}

func _now() -> String:
	return Time.get_datetime_string_from_system(true) + "Z"

func _exit_tree() -> void:
	# Never lose a batched/deferred runtime save on quit.
	flush_pending()

func reload() -> void:
	_defer_token += 1
	_defer_active = false
	_batch_depth = 0
	_batch_dirty = false
	loaded_from_backup = false
	recovery_note = ""
	last_error = ""
	var result := _try_read(PRIMARY)
	if result["ok"]:
		data = _normalize(result["data"])
		_migrate_in_memory()
		return
	if result["future"]:
		recovery_note = "Save was from a newer version; kept a copy and loaded backup."
		_archive_bad_file(PRIMARY, "future")
	var b := _try_read(BACKUP)
	if b["ok"]:
		data = _normalize(b["data"])
		_migrate_in_memory()
		loaded_from_backup = true
		if recovery_note == "":
			recovery_note = "Main save could not be read; recovered from backup."
		save_now()
		return
	if not result["missing"] or FileAccess.file_exists(BACKUP):
		recovery_note = "Save files were unreadable; started a fresh profile and kept the old file as .corrupt."
		_archive_bad_file(PRIMARY, "corrupt")
		_archive_bad_file(BACKUP, "corrupt")
	data = _normalize(_default_profile())
	save_now()

func _archive_bad_file(path: String, suffix: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var src := ProjectSettings.globalize_path(path)
	var dst := ProjectSettings.globalize_path(path + "." + suffix)
	DirAccess.copy_absolute(src, dst)

func _try_read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "missing": true, "future": false, "data": {}}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "missing": false, "future": false, "data": {}}
	var txt := f.get_as_text()
	f.close()
	if txt.strip_edges() == "":
		return {"ok": false, "missing": false, "future": false, "data": {}}
	var parsed = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return {"ok": false, "missing": false, "future": false, "data": {}}
	var d: Dictionary = parsed
	if not d.has("schema") or not (d["schema"] is int or d["schema"] is float):
		return {"ok": false, "missing": false, "future": false, "data": {}}
	var schema := int(d["schema"])
	if schema > SCHEMA:
		return {"ok": false, "missing": false, "future": true, "data": d}
	if schema < 1:
		return {"ok": false, "missing": false, "future": false, "data": {}}
	# Structural sanity: required blocks and plausible values.
	if not d.has("coins") or not d.has("owned_cats") or not (d.get("equipped") is Dictionary):
		return {"ok": false, "missing": false, "future": false, "data": {}}
	if not (d["owned_cats"] is Array) or float(d["coins"]) < 0.0 or float(d["coins"]) > 1000000.0:
		return {"ok": false, "missing": false, "future": false, "data": {}}
	return {"ok": true, "missing": false, "future": false, "data": d}

func _normalize(raw: Dictionary) -> Dictionary:
	var base := _default_profile()
	base["schema"] = SCHEMA
	base["created_at"] = str(raw.get("created_at", base["created_at"]))
	base["updated_at"] = str(raw.get("updated_at", base["updated_at"]))
	base["coins"] = int(clampf(float(raw.get("coins", STARTING_COINS)), 0.0, 1000000.0))
	base["owned_cats"] = _valid_cats(raw.get("owned_cats", []))
	for cid in Catalog.starter_owned_cats():
		if not base["owned_cats"].has(cid):
			base["owned_cats"].push_front(cid)
	base["owned_pieces"] = _valid_pieces(raw.get("owned_pieces", []))
	base["owned_sets"] = _valid_sets(raw.get("owned_sets", []))
	# Deduplicate sets from pieces.
	for p in base["owned_pieces"]:
		var pset := str(Catalog.PIECE_BY_ID[p]["set"])
		if not base["owned_sets"].has(pset) and _set_complete(pset, base["owned_pieces"]):
			base["owned_sets"].append(pset)
	base["owned_trails"] = _valid_trails(raw.get("owned_trails", []))
	base["equipped"] = _normalize_equipped(raw.get("equipped", {}), base)
	var comp = raw.get("companion", {})
	if comp is Dictionary:
		var cc := str(comp.get("cat", ""))
		if cc != "" and not base["owned_cats"].has(cc):
			cc = ""
		base["companion"] = {"enabled": bool(comp.get("enabled", true)), "cat": cc, "quiet": bool(comp.get("quiet", false))}
	var em := str(raw.get("emote", "wave"))
	base["emote"] = em if Catalog.EMOTE_IDS.has(em) else "wave"
	var tut = raw.get("tutorial", {})
	if tut is Dictionary:
		for k in base["tutorial"].keys():
			base["tutorial"][k] = bool(tut.get(k, false))
	var cp = raw.get("checkpoint", {})
	if cp is Dictionary:
		var si := int(clampf(float(cp.get("section_index", 0)), 0.0, float(Catalog.total_sections() - 1)))
		var mode := str(cp.get("mode", "chase"))
		if not ["chill", "chase"].has(mode):
			mode = "chase"
		var lng := str(cp.get("lounge", ""))
		if lng != "" and not Catalog.LOUNGE_BY_ID.has(lng):
			lng = ""
		var pad := str(cp.get("pad", "start"))
		if not ["start", "mid", "exit"].has(pad):
			pad = "start"
		base["checkpoint"] = {"valid": bool(cp.get("valid", false)), "section_index": si, "mode": mode, "lounge": lng, "pad": pad}
	var st = raw.get("stats", {})
	if st is Dictionary:
		for k in base["stats"].keys():
			base["stats"][k] = int(max(0, int(st.get(k, 0))))
	base["seen_onboarding"] = bool(raw.get("seen_onboarding", false))
	base["last_play"] = str(raw.get("last_play", ""))
	base["session_count"] = int(max(0, int(raw.get("session_count", 0))))
	return base

func _valid_cats(arr) -> Array:
	var out: Array = []
	if arr is Array:
		for x in arr:
			if Catalog.CAT_BY_ID.has(str(x)) and Catalog.CAT_BY_ID[str(x)]["kind"] in ["original", "bonus"] and not out.has(str(x)):
				out.append(str(x))
	return out

func _valid_pieces(arr) -> Array:
	var out: Array = []
	if arr is Array:
		for x in arr:
			if Catalog.PIECE_BY_ID.has(str(x)) and not out.has(str(x)):
				out.append(str(x))
	return out

func _valid_sets(arr) -> Array:
	var out: Array = []
	if arr is Array:
		for x in arr:
			if Catalog.SET_BY_ID.has(str(x)) and not out.has(str(x)):
				out.append(str(x))
	return out

func _valid_trails(arr) -> Array:
	var out: Array = []
	if arr is Array:
		for x in arr:
			if Catalog.TRAIL_BY_ID.has(str(x)) and not out.has(str(x)):
				out.append(str(x))
	return out

func _set_complete(set_id: String, owned: Array) -> bool:
	if not Catalog.SET_BY_ID.has(set_id):
		return false
	for pid in Catalog.SET_BY_ID[set_id]["pieces"]:
		if not owned.has(pid):
			return false
	return true

func _normalize_equipped(eq, base: Dictionary) -> Dictionary:
	var out := Catalog.default_equipped()
	if eq is Dictionary:
		var cid := str(eq.get("cat", ""))
		if base["owned_cats"].has(cid):
			out["cat"] = cid
		else:
			out["cat"] = str(base["owned_cats"][0]) if not base["owned_cats"].is_empty() else "tigrou"
		for slot in ["head", "eyes", "body", "back", "paws"]:
			var pid := str(eq.get(slot, ""))
			if pid != "" and base["owned_pieces"].has(pid) and str(Catalog.PIECE_BY_ID[pid]["slot"]) == slot:
				out[slot] = pid
			else:
				out[slot] = ""
		# Ensure each slot holds at most one piece.
		var used := []
		for slot in ["head", "eyes", "body", "back", "paws"]:
			var pid2: String = out[slot]
			if pid2 != "" and used.has(pid2):
				out[slot] = ""
			elif pid2 != "":
				used.append(pid2)
		var tr := str(eq.get("trail", "sparkle"))
		if base["owned_trails"].has(tr):
			out["trail"] = tr
		else:
			out["trail"] = "sparkle"
	else:
		out["cat"] = str(base["owned_cats"][0]) if not base["owned_cats"].is_empty() else "tigrou"
	return out

func _migrate_in_memory() -> void:
	# Hooks for future schema migrations; currently v1 only.
	pass

## Batching / deferred autosave (fourth pass, continuous climb).
## Runtime rewards/checkpoint/coins happen several times per second; writing and
## fsyncing the profile synchronously each time caused a 45–60 ms stall on the
## boundary landing ("short loading" feel). Wrap multi-step runtime mutations in
## begin_batch()/end_batch(false) and schedule_save(delay) so at most one write
## happens off the boundary frame. Explicit save_now() stays synchronous for
## menus, purchases, tests and shutdown.
func begin_batch() -> void:
	_batch_depth += 1

func end_batch(sync_now: bool = true) -> void:
	_batch_depth = maxi(0, _batch_depth - 1)
	if _batch_depth == 0 and _batch_dirty:
		if sync_now:
			flush_pending()
		else:
			schedule_save(0.35)

func schedule_save(delay_sec: float = 0.35) -> void:
	_batch_dirty = true
	_defer_token += 1
	_defer_active = true
	_deferred_flush(_defer_token, maxf(0.05, delay_sec))

func _deferred_flush(tok: int, delay_sec: float) -> void:
	if not is_inside_tree():
		return
	await get_tree().create_timer(delay_sec, true, false, true).timeout
	if tok != _defer_token:
		return
	_defer_active = false
	if _batch_depth == 0 and _batch_dirty:
		_batch_dirty = false
		_write_now()

func flush_pending() -> void:
	_defer_token += 1
	_defer_active = false
	if _batch_dirty and _batch_depth == 0:
		_batch_dirty = false
		_write_now()

func is_save_pending() -> bool:
	return _batch_dirty or _batch_depth > 0

func save_now() -> bool:
	if _batch_depth > 0:
		_batch_dirty = true
		return true
	_defer_token += 1
	_defer_active = false
	_batch_dirty = false
	return _write_now()

func _write_now() -> bool:
	data["updated_at"] = _now()
	data["schema"] = SCHEMA
	var txt := JSON.stringify(data, "\t")
	var tmp_path := ProjectSettings.globalize_path(TMP)
	var primary_path := ProjectSettings.globalize_path(PRIMARY)
	var backup_path := ProjectSettings.globalize_path(BACKUP)
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	if f == null:
		last_error = "Could not open temp save file"
		push_warning(last_error)
		return false
	f.store_string(txt)
	f.flush()
	f.close()
	# Validate temp before swapping.
	var check = JSON.parse_string(FileAccess.get_file_as_string(TMP))
	if not (check is Dictionary):
		last_error = "Temp save validation failed"
		return false
	if FileAccess.file_exists(PRIMARY):
		DirAccess.copy_absolute(primary_path, backup_path)
	DirAccess.remove_absolute(primary_path)
	var err := DirAccess.rename_absolute(tmp_path, primary_path)
	if err != OK:
		last_error = "Could not swap save file: %s" % err
		# Fallback: direct write.
		var f2 := FileAccess.open(PRIMARY, FileAccess.WRITE)
		if f2:
			f2.store_string(txt)
			f2.close()
			last_error = ""
			return true
		return false
	last_error = ""
	changed.emit()
	return true

func reload_profile() -> void:
	reload()
	changed.emit()

func reset_profile() -> void:
	data = _normalize(_default_profile())
	data["session_count"] = 1
	save_now()
	changed.emit()
	coins_changed.emit(0, "reset")

# --- helpers ---

func owns_cat(id: String) -> bool:
	if id in ["companion", "boiler-cat"]:
		return true
	return data["owned_cats"].has(id)

func owns_piece(id: String) -> bool:
	return data["owned_pieces"].has(id)

func owns_set(id: String) -> bool:
	return _set_complete(id, data["owned_pieces"])

func owns_trail(id: String) -> bool:
	return data["owned_trails"].has(id)

func owns_offer(o: Dictionary) -> bool:
	match str(o.get("kind", "")):
		"cat": return owns_cat(str(o.get("ref", "")))
		"piece": return owns_piece(str(o.get("ref", "")))
		"set": return owns_set(str(o.get("ref", "")))
		"trail": return owns_trail(str(o.get("ref", "")))
		_: return false

func offer_owned_count(o: Dictionary) -> int:
	if str(o.get("kind", "")) != "set":
		return 1 if owns_offer(o) else 0
	var n := 0
	for pid in Catalog.SET_BY_ID[str(o["ref"])]["pieces"]:
		if owns_piece(pid):
			n += 1
	return n

func add_coins(amount: int, reason: String = "play") -> void:
	if amount == 0:
		return
	var before: int = int(data["coins"])
	data["coins"] = max(0, before + amount)
	if amount > 0:
		data["stats"]["coins_earned"] = int(data["stats"].get("coins_earned", 0)) + amount
	save_now()
	coins_changed.emit(int(data["coins"]) - before, reason)

func spend_coins(amount: int, reason: String = "purchase") -> bool:
	amount = max(0, amount)
	if int(data["coins"]) < amount:
		return false
	data["coins"] = int(data["coins"]) - amount
	coins_changed.emit(-amount, reason)
	return true

## Purchase a fixed-price offer. Returns {ok, reason, offer, granted, price}.
## Reasons: "ok", "insufficient", "owned_fully", "invalid".
## Bundles debit the disclosed fixed price, grant only unowned pieces (dedupe),
## and reject fully-owned purchases.
func purchase_offer(offer_or_id) -> Dictionary:
	var o: Dictionary = {}
	if offer_or_id is Dictionary:
		o = offer_or_id
	else:
		var oid := str(offer_or_id)
		if Catalog.OFFER_BY_ID.has(oid):
			o = Catalog.OFFER_BY_ID[oid]
		else:
			return {"ok": false, "reason": "invalid", "offer": {}, "granted": [], "price": 0}
	if o.is_empty():
		return {"ok": false, "reason": "invalid", "offer": {}, "granted": [], "price": 0}
	var kind := str(o["kind"])
	var price := int(o["price"])
	var granted: Array = []
	if kind in ["treat", "platter"]:
		if int(data["coins"]) < price:
			return {"ok": false, "reason": "insufficient", "offer": o, "granted": [], "price": price}
		data["coins"] = int(data["coins"]) - price
		data["stats"]["coins_spent"] = int(data["stats"].get("coins_spent", 0)) + price
		save_now()
		coins_changed.emit(-price, kind)
		var cres := {"ok": true, "reason": "ok", "offer": o, "granted": [o["ref"]], "price": price, "consumable": true}
		purchase_made.emit(o, cres)
		return cres
	if owns_offer(o):
		return {"ok": false, "reason": "owned_fully", "offer": o, "granted": [], "price": price}
	if int(data["coins"]) < price:
		return {"ok": false, "reason": "insufficient", "offer": o, "granted": [], "price": price}
	# Debit disclosed fixed price.
	data["coins"] = int(data["coins"]) - price
	data["stats"]["coins_spent"] = int(data["stats"].get("coins_spent", 0)) + price
	match kind:
		"cat":
			var cid := str(o["ref"])
			if not data["owned_cats"].has(cid):
				data["owned_cats"].append(cid)
				granted.append(cid)
		"piece":
			var pid := str(o["ref"])
			if not data["owned_pieces"].has(pid):
				data["owned_pieces"].append(pid)
				granted.append(pid)
				var pset := str(Catalog.PIECE_BY_ID[pid]["set"])
				if _set_complete(pset, data["owned_pieces"]) and not data["owned_sets"].has(pset):
					data["owned_sets"].append(pset)
		"set":
			var sid := str(o["ref"])
			for pid2 in Catalog.SET_BY_ID[sid]["pieces"]:
				if not data["owned_pieces"].has(pid2):
					data["owned_pieces"].append(pid2)
					granted.append(pid2)
			if not data["owned_sets"].has(sid):
				data["owned_sets"].append(sid)
		"trail":
			var tid := str(o["ref"])
			if not data["owned_trails"].has(tid):
				data["owned_trails"].append(tid)
				granted.append(tid)
		_:
			data["coins"] = int(data["coins"]) + price
			return {"ok": false, "reason": "invalid", "offer": o, "granted": [], "price": 0}
	data["tutorial"]["purchased"] = true
	save_now()
	coins_changed.emit(-price, kind)
	var res := {"ok": true, "reason": "ok", "offer": o, "granted": granted, "price": price}
	purchase_made.emit(o, res)
	return res

# --- equipping (cosmetic only; never affects physics, collision or rewards) ---

func equip_cat(id: String) -> bool:
	if not owns_cat(id) or not Catalog.CAT_BY_ID.has(id):
		return false
	if not data["owned_cats"].has(id):
		return false
	data["equipped"]["cat"] = id
	save_now()
	changed.emit()
	return true

func equip_piece(piece_id: String) -> bool:
	if piece_id == "":
		return false
	if not owns_piece(piece_id) or not Catalog.PIECE_BY_ID.has(piece_id):
		return false
	var slot := str(Catalog.PIECE_BY_ID[piece_id]["slot"])
	data["equipped"][slot] = piece_id
	save_now()
	changed.emit()
	return true

func unequip_slot(slot: String) -> bool:
	if not data["equipped"].has(slot):
		return false
	data["equipped"][slot] = ""
	save_now()
	changed.emit()
	return true

func equip_trail(id: String) -> bool:
	if not owns_trail(id) or not Catalog.TRAIL_BY_ID.has(id):
		return false
	data["equipped"]["trail"] = id
	save_now()
	changed.emit()
	return true

func set_emote(id: String) -> bool:
	if not Catalog.EMOTE_IDS.has(id):
		return false
	data["emote"] = id
	save_now()
	changed.emit()
	return true

func set_companion(enabled: bool, cat_id: String = "", quiet: bool = false) -> void:
	if cat_id != "" and not owns_cat(cat_id):
		cat_id = ""
	data["companion"] = {"enabled": enabled, "cat": cat_id, "quiet": quiet}
	save_now()
	changed.emit()

func companion_look(player_cat: String, companion_cat: String) -> String:
	if companion_cat != "" and owns_cat(companion_cat):
		return companion_cat
	if companion_cat == "" and player_cat != "":
		return player_cat
	return "companion"

# --- tutorial and checkpoints ---

func unlock_mochi() -> bool:
	if data["owned_cats"].has("mochi"):
		return false
	data["owned_cats"].append("mochi")
	data["tutorial"]["met_mochi"] = true
	save_now()
	changed.emit()
	return true

func mark_tutorial(flag: String) -> void:
	if data["tutorial"].has(flag):
		data["tutorial"][flag] = true
		save_now()

func set_checkpoint(section_idx: int, mode: String, lounge: String = "", pad: String = "start") -> void:
	if not ["start", "mid", "exit"].has(pad):
		pad = "start"
	data["checkpoint"] = {"valid": true, "section_index": clampi(section_idx, 0, Catalog.total_sections() - 1), "mode": mode, "lounge": lounge, "pad": pad}
	data["stats"]["best_section"] = max(int(data["stats"].get("best_section", 0)), int(data["checkpoint"]["section_index"]))
	save_now()

func clear_checkpoint() -> void:
	data["checkpoint"]["valid"] = false
	save_now()

func record_section_clear(section_idx: int, mode: String) -> void:
	data["stats"]["sections_cleared"] = int(data["stats"].get("sections_cleared", 0)) + 1
	data["stats"]["best_section"] = max(int(data["stats"].get("best_section", 0)), section_idx)
	if section_idx >= Catalog.total_sections() - 1:
		data["stats"]["loops"] = int(data["stats"].get("loops", 0)) + 1
	if mode == "chase":
		data["stats"]["chase_clears"] = int(data["stats"].get("chase_clears", 0)) + 1
	save_now()

func record_stat(key: String, delta: int = 1) -> void:
	data["stats"][key] = int(data["stats"].get(key, 0)) + delta
	save_now()

func start_session() -> void:
	data["session_count"] = int(data.get("session_count", 0)) + 1
	data["last_play"] = _now()
	data["seen_onboarding"] = data.get("seen_onboarding", false)
	save_now()

func note_seen_onboarding() -> void:
	data["seen_onboarding"] = true
	save_now()

func has_continue() -> bool:
	return bool(data.get("checkpoint", {}).get("valid", false))

func continue_target() -> Dictionary:
	var cp: Dictionary = data.get("checkpoint", {})
	if not bool(cp.get("valid", false)):
		return {}
	return cp
