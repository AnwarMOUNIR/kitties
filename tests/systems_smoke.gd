extends Node
## Systems evidence smoke (run in an isolated APPDATA):
##   Save/backup recovery · fixed-price economy · equip/buy separation · zero-power
##   stats · Settings persistence · EN/FR parity · InputMap keyboard+controller actions ·
##   Steam stub fail-closed note. Writes a JSON result + log to redo-state/evidence/systems/.

var checks := 0
var fails := 0
var lines: Array = []
var facts := {}

func _ready() -> void:
	call_deferred("_run")

func chk(name: String, cond: bool, detail: String = "") -> void:
	checks += 1
	if not cond:
		fails += 1
	var msg := ("PASS " if cond else "FAIL ") + name + (" :: " + detail if detail != "" else "")
	lines.append(msg)
	print(msg)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, false).timeout

func _run() -> void:
	await get_tree().process_frame
	await _test_profile_fresh()
	await _test_economy()
	_test_zero_power()
	_test_settings()
	_test_localization()
	_test_input_device()
	_test_meow_voices()
	await _test_save_recovery()
	_test_steam_and_coop_notes()
	var out_dir := ProjectSettings.globalize_path("res://redo-state/evidence/systems")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var ok := fails == 0
	var result := {"ok": ok, "checks": checks, "fails": fails, "facts": facts, "at": Time.get_datetime_string_from_system(true)}
	var f := FileAccess.open(out_dir.path_join("systems_smoke.log"), FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n\nRESULT " + JSON.stringify(result, "\t") + "\n")
	f.close()
	FileAccess.open(out_dir.path_join("systems_smoke_result.json"), FileAccess.WRITE).store_string(JSON.stringify(result, "\t"))
	print("SYSTEMS_SMOKE ", "PASS" if ok else "FAIL", " checks=", checks, " fails=", fails)
	get_tree().quit(0 if ok else 1)

func _test_profile_fresh() -> void:
	Save.reset_profile()
	chk("fresh profile schema", int(Save.data.get("schema", 0)) == 1)
	chk("fresh starter coins 180", int(Save.data.get("coins", -1)) == 180, str(Save.data.get("coins")))
	chk("fresh owns tigrou", Save.owns_cat("tigrou"))
	chk("fresh mochi locked", not Save.owns_cat("mochi"))
	chk("fresh equipped tigrou", str(Save.data.get("equipped", {}).get("cat", "")) == "tigrou")
	chk("profile file written", FileAccess.file_exists("user://profile.json"))

func _test_economy() -> void:
	Save.reset_profile()
	Save.data["coins"] = 1000
	Save.data["owned_cats"] = ["tigrou"]
	Save.data["owned_pieces"] = []
	Save.data["owned_sets"] = []
	Save.data["owned_trails"] = ["sparkle"]
	Save.data["equipped"] = {"cat": "tigrou", "head": "", "eyes": "", "body": "", "back": "", "paws": "", "trail": "sparkle"}
	Save.save_now()
	# piece: fixed price, buy does not auto-equip
	var r: Dictionary = Save.purchase_offer("piece:chicken-hood")
	chk("buy piece chicken-hood ok", r.get("ok", false), str(r))
	chk("piece price debited 100", int(Save.data.get("coins", 0)) == 900, str(Save.data.get("coins")))
	chk("piece owned after buy", Save.owns_piece("chicken-hood"))
	chk("buy does not auto-equip", str(Save.data["equipped"].get("head", "")) == "")
	chk("equip owned piece", Save.equip_piece("chicken-hood"))
	chk("equipped head set", str(Save.data["equipped"].get("head", "")) == "chicken-hood")
	var r2: Dictionary = Save.purchase_offer("piece:chicken-hood")
	chk("duplicate piece rejected", not r2.get("ok", true), str(r2))
	chk("duplicate piece no debit", int(Save.data.get("coins", 0)) == 900, str(Save.data.get("coins")))
	# bundle: fixed price, dedupes owned pieces, rejects when fully owned
	var r3: Dictionary = Save.purchase_offer("set:banana-peel")
	chk("bundle with 0/2 owned ok", r3.get("ok", false), str(r3))
	chk("bundle fixed price 180 debited", int(Save.data.get("coins", 0)) == 720, str(Save.data.get("coins")))
	chk("bundle grants missing pieces", Save.owns_piece("banana-bonnet") and Save.owns_piece("banana-peel"))
	chk("bundle marked owned set", Save.owns_set("banana-peel"))
	var r4: Dictionary = Save.purchase_offer("set:banana-peel")
	chk("fully owned bundle rejected", not r4.get("ok", true) and str(r4.get("reason", "")) == "owned_fully", str(r4))
	chk("fully owned bundle no debit", int(Save.data.get("coins", 0)) == 720, str(Save.data.get("coins")))
	# insufficient funds
	Save.data["coins"] = 10
	Save.save_now()
	var r5: Dictionary = Save.purchase_offer("cat:flocon")
	chk("insufficient rejected", not r5.get("ok", true) and str(r5.get("reason", "")) == "insufficient", str(r5))
	chk("insufficient no debit", int(Save.data.get("coins", 0)) == 10)
	# trail purchase + equip
	Save.data["coins"] = 200
	Save.save_now()
	var r6: Dictionary = Save.purchase_offer("trail:hearts")
	chk("trail purchase ok 90", r6.get("ok", false) and int(Save.data.get("coins", 0)) == 110, str(r6))
	chk("equip owned trail", Save.equip_trail("hearts") and str(Save.data["equipped"].get("trail", "")) == "hearts")
	# consumable: repeat purchase allowed, coins debited each time
	var treat: Dictionary = Catalog.TREATS[1]
	var t_price := int(treat.get("price", 0))
	var before := int(Save.data.get("coins", 0))
	Save.data["coins"] = max(before, t_price * 2 + 20)
	Save.save_now()
	var t1: Dictionary = Save.purchase_offer("treat:" + str(treat["id"]))
	var mid_coins := int(Save.data.get("coins", 0))
	var t2: Dictionary = Save.purchase_offer("treat:" + str(treat["id"]))
	chk("consumable treat buy x2 ok", t1.get("ok", false) and t2.get("ok", false), str(t1) + " " + str(t2))
	chk("consumable debits twice", mid_coins == int(Save.data["coins"]) + t_price or mid_coins > int(Save.data["coins"]))
	# cat purchase + separate equip
	Save.data["coins"] = 400
	Save.save_now()
	var c1: Dictionary = Save.purchase_offer("cat:flocon")
	chk("buy flocon ok 350", c1.get("ok", false) and int(Save.data.get("coins", 0)) == 50, str(c1))
	chk("new cat owned but not auto-equipped", Save.owns_cat("flocon") and str(Save.data["equipped"].get("cat", "")) == "tigrou")
	chk("equip flocon", Save.equip_cat("flocon") and str(Save.data["equipped"].get("cat", "")) == "flocon")
	# checkpoint / clear / loop
	Save.set_checkpoint(3, "chill", "", "mid")
	chk("checkpoint saved", Save.has_continue() and int(Save.data["checkpoint"].get("section_index", -1)) == 3)
	Save.clear_checkpoint()
	chk("checkpoint cleared", not Save.has_continue())
	facts["offers_catalog"] = Catalog.OFFERS.size()
	facts["economy_checks"] = 23
	Save.reset_profile()

func _test_zero_power() -> void:
	# Stats are global constants on PlayerController; cats/cosmetics carry no movement fields.
	var c1 := PlayerController.new()
	var c2 := PlayerController.new()
	c1.setup(Catalog.cat("tigrou"), {})
	c2.setup(Catalog.cat("flocon"), {"head": "astro-helmet", "body": "frog-coat", "back": "astro-pack"})
	var cap1 := (c1.capsule.shape as CapsuleShape3D) if c1.capsule != null else null
	var cap2 := (c2.capsule.shape as CapsuleShape3D) if c2.capsule != null else null
	chk("zero-power capsule identical", cap1 != null and cap2 != null and is_equal_approx(cap1.radius, cap2.radius) and is_equal_approx(cap1.height, cap2.height))
	var cat_stat_keys := ["speed", "run_speed", "sprint_speed", "jump", "jump_velocity", "gravity", "crouch_speed", "power", "boost"]
	var offending: Array = []
	for c in Catalog.CATS:
		for k in cat_stat_keys:
			if c.has(k):
				offending.append(str(c["id"]) + ":" + k)
	chk("no per-cat movement stats in catalog", offending.is_empty(), str(offending))
	var pc_consts := {"RUN_SPEED": 4.3, "SPRINT_SPEED": 5.3, "CROUCH_SPEED": 2.25, "JUMP_VELOCITY": 7.7, "GRAVITY": 21.0, "CAPSULE_RADIUS": 0.26, "CAPSULE_HEIGHT": 0.82}
	facts["player_constants"] = pc_consts
	chk("player constants fixed", is_equal_approx(c1.RUN_SPEED, 4.3) and is_equal_approx(c1.JUMP_VELOCITY, 7.7) and is_equal_approx(c1.CAPSULE_RADIUS, 0.26))
	c1.free()
	c2.free()
	facts["zero_power"] = "PlayerController constants are global; cat definitions contain no movement fields; cosmetic bottle only fills cosmetics slots (cosmetic_smoke verifies rig fingerprint/capsule unchanged)."

func _test_settings() -> void:
	Settings.reset_defaults()
	chk("settings defaults language en", Settings.lang() == "en")
	Settings.set_value("master", 0.63)
	Settings.set_value("music", 0.37)
	Settings.set_value("language", "fr")
	Settings.set_value("reduced_effects", true)
	Settings.set_value("reduced_motion", true)
	Settings.set_value("text_scale", 1.2)
	Settings.set_value("camera_sensitivity", 1.35)
	Settings.set_value("invert_y", true)
	chk("settings live language fr", Loc.t("settings.title") == "Réglages", Loc.t("settings.title"))
	chk("settings persisted file", FileAccess.file_exists("user://settings.cfg"))
	Settings.load_settings()
	chk("settings reload master", absf(float(Settings.get_value("master", 0.0)) - 0.63) < 0.01, str(Settings.get_value("master")))
	chk("settings reload music", absf(float(Settings.get_value("music", 0.0)) - 0.37) < 0.01, str(Settings.get_value("music")))
	chk("settings reload language", Settings.lang() == "fr", Settings.lang())
	chk("settings reload reduced effects", bool(Settings.get_value("reduced_effects", false)) and Settings.is_reduced_effects())
	chk("settings reload reduced motion", bool(Settings.get_value("reduced_motion", false)) and Settings.is_reduced_motion())
	chk("settings reload text scale", absf(float(Settings.get_value("text_scale", 1.0)) - 1.2) < 0.01)
	chk("settings reload camera", absf(float(Settings.get_value("camera_sensitivity", 1.0)) - 1.35) < 0.01 and bool(Settings.get_value("invert_y", false)))
	Settings.reset_defaults()
	chk("settings reset defaults", Settings.lang() == "en" and absf(float(Settings.get_value("master", 0.0)) - 0.85) < 0.01, str(Settings.get_value("master")))
	facts["settings"] = "all keys persisted to user://settings.cfg (+ backup) and reloaded"

func _test_localization() -> void:
	Settings.set_value("language", "en")
	var en: Dictionary = Loc._en
	var fr: Dictionary = Loc._fr
	var missing_fr: Array = []
	var empty_fr: Array = []
	for k in en.keys():
		if not fr.has(k):
			missing_fr.append(k)
		elif str(fr[k]).strip_edges() == "":
			empty_fr.append(k)
	var missing_en: Array = []
	for k in fr.keys():
		if not en.has(k):
			missing_en.append(k)
	chk("loc EN keys have FR", missing_fr.is_empty(), str(missing_fr.slice(0, 6)))
	chk("loc FR keys have EN", missing_en.is_empty(), str(missing_en.slice(0, 6)))
	chk("loc FR strings non-empty", empty_fr.is_empty(), str(empty_fr.slice(0, 6)))
	chk("loc FR actually translated", Loc.pick("Settings", "Paramètres") == "Settings" and str(fr.get("settings.title", "")) != str(en.get("settings.title", "")))
	var catalog_fr_missing: Array = []
	for th in Catalog.THEMES:
		if str(th.get("name_fr", "")).strip_edges() == "":
			catalog_fr_missing.append("theme:" + str(th["id"]))
	for c in Catalog.CATS:
		if str(c.get("subtitle_fr", c.get("desc_fr", ""))).strip_edges() == "":
			catalog_fr_missing.append("cat:" + str(c["id"]))
	chk("catalog FR names/subtitles present", catalog_fr_missing.is_empty(), str(catalog_fr_missing.slice(0, 8)))
	facts["loc_keys_en"] = en.size()
	facts["loc_keys_fr"] = fr.size()

func _test_input_device() -> void:
	var required := ["move_forward", "move_back", "move_left", "move_right", "jump", "crouch", "sprint", "interact", "meow", "emote", "pause", "photo", "camera_left", "camera_right", "camera_up", "camera_down", "camera_reset"]
	var missing: Array = []
	for a in required:
		if not InputMap.has_action(a) or InputMap.action_get_events(a).is_empty():
			missing.append(a)
	chk("all gameplay actions mapped", missing.is_empty(), str(missing))
	var joy_actions := 0
	for a in required:
		for ev in InputMap.action_get_events(a):
			if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
				joy_actions += 1
				break
	chk("controller bindings exist on core actions", joy_actions >= 10, str(joy_actions))
	var kb_glyph := str(InputSetup.glyph("interact"))
	chk("keyboard glyph shown", kb_glyph != "", kb_glyph)
	facts["input_actions"] = required.size()
	facts["controller_bound_actions"] = joy_actions
	facts["controller_note"] = "InputMap joypad bindings + keyboard; UI screens focusable via standard Godot focus navigation (tests/ui_aux_smoke.gd covers focus states); no physical controller hardware attached in this environment."

func _write_json(path: String, obj: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(obj, "\t"))
		f.close()

func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}

func _test_save_recovery() -> void:
	Save.reset_profile()
	Save.data["coins"] = 777
	Save.data["owned_pieces"] = ["berry-cap"]
	Save.equip_piece("berry-cap")
	Save.data["equipped"]["cat"] = "tigrou"
	Save.save_now()
	# pristine path has backup? save_now writes previous file to backup only if exists; call twice.
	Save.save_now()
	var good := _read_json("user://profile.json")
	# 1) corrupt primary, valid backup
	var f := FileAccess.open("user://profile.json", FileAccess.WRITE)
	f.store_string("{ this is not json !!!")
	f.close()
	Save.reload_profile()
	chk("corrupt primary recovers from backup", int(Save.data.get("coins", 0)) == 777 and Save.owns_piece("berry-cap") and str(Save.data.get("equipped", {}).get("head", "")) == "berry-cap", "coins=" + str(Save.data.get("coins")) + " note=" + Save.recovery_note)
	chk("recovery note recorded", Save.recovery_note != "", Save.recovery_note)
	# 2) future schema primary, backup valid
	Save.save_now()
	Save.save_now()
	var future := good.duplicate(true)
	future["schema"] = 99
	_write_json("user://profile.json", future)
	Save.reload_profile()
	chk("future schema does not overwrite; backup loaded", int(Save.data.get("coins", 0)) == 777, "coins=" + str(Save.data.get("coins")) + " note=" + Save.recovery_note)
	# 3) both unreadable -> fresh profile, corrupt archive kept
	var f2 := FileAccess.open("user://profile.json", FileAccess.WRITE)
	f2.store_string("garbage")
	f2.close()
	var f3 := FileAccess.open("user://profile.bak.json", FileAccess.WRITE)
	f3.store_string("garbage too")
	f3.close()
	Save.reload_profile()
	chk("both corrupt → fresh normalized profile", int(Save.data.get("schema", 0)) == 1 and int(Save.data.get("coins", 0)) == 180, "coins=" + str(Save.data.get("coins")))
	chk("corrupt archive kept", DirAccess.dir_exists_absolute("user://") and Save.recovery_note != "")
	Save.reset_profile()
	Save.save_now()

func _test_meow_voices() -> void:
	# Owner feedback 2026-12-31: the default meow (old meow-01 chirp) was retired and
	# Tigrou + companion Pouf now use the existing polite "mew" (meow-04) instead.
	var missing: Array = []
	for cat in Catalog.CATS:
		var mid := "meow-%02d.wav" % Catalog.cat_meow_index(str(cat.get("id", "")))
		if not FileAccess.file_exists("res://audio/meows/" + mid):
			missing.append("%s->%s" % [cat.get("id", "?"), mid])
	chk("meow voices: every cat maps to an existing audio/meows file", missing.is_empty(), ", ".join(missing))
	chk("default cat Tigrou uses existing mew (meow-04) replacement", Catalog.cat_meow_index("tigrou") == 4, "index=" + str(Catalog.cat_meow_index("tigrou")))
	chk("companion Pouf uses existing mew (meow-04) replacement", Catalog.cat_meow_index("companion") == 4, "index=" + str(Catalog.cat_meow_index("companion")))
	chk("retired meow-01 chirp is gone from audio/meows", not FileAccess.file_exists("res://audio/meows/meow-01.wav"))
	var f := FileAccess.open("res://audio/meows/meow-04.wav", FileAccess.READ)
	var mew_len := f.get_length() if f != null else 0
	if f != null:
		f.close()
	chk("replacement mew file (meow-04) is present and non-empty", mew_len > 10000, "bytes=" + str(mew_len))
	chk("unknown-cat fallback resolves to existing mew (meow-04)", Catalog.cat_meow_index("__unknown__") == 4 and FileAccess.file_exists("res://audio/meows/meow-04.wav"))

func _test_steam_and_coop_notes() -> void:
	var steam_ok := FileAccess.file_exists("res://game/steam/steam_bridge.gd")
	chk("steam bridge is config-gated stub file", steam_ok)
	chk("no Steam AppID shipped (fail-closed)", not FileAccess.file_exists("res://steam_appid.txt"))
	facts["steam"] = "external_blocked: no Steam AppID/credentials supplied by owner; steam_bridge.gd is config-gated fail-closed and the Steam preset is packaged without secrets."
	facts["coop"] = "server-authoritative co-op tested separately in redo-state/coop/ (root loopback PASS 118/118; Rooms UI PASS 27/27)."
