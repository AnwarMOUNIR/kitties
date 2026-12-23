extends Node
## Runtime audio director: buses, loop crossfades, pooled one-shots, contact library,
## meows, emotes, UI cues and round-robin variation. Original synthesized assets only.

signal contact_played(family: String, event: String, path: String)

const BUS_NAMES := ["Music", "SFX", "Contact", "Ambience", "Voice", "UI"]
const POOL_SIZES := {"contact": 12, "sfx": 10, "ui": 4, "voice": 4}

var _pools: Dictionary = {}
var _pool_cursor: Dictionary = {"contact": 0, "sfx": 0, "ui": 0, "voice": 0}
var _music_players: Array[AudioStreamPlayer] = []
var _ambience_players: Array[AudioStreamPlayer] = []
var _loop_players: Dictionary = {}
var _music_active := 0
var _ambience_active := 0
var current_music_key := ""
var current_ambience_key := ""
var _missing_logged: Dictionary = {}
var _rr: Dictionary = {}
var contact_count := 0
var sfx_count := 0
var last_contact_family := ""
var last_contact_event := ""
var last_contact_path := ""
var last_contact_msec := 0
var _last_contact_frame := -1
var _fade_tween_music: Tween
var _fade_tween_amb: Tween

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	_build_pools()
	Settings.apply_audio()

func _ensure_buses() -> void:
	for bus_name in BUS_NAMES:
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		var has_limiter := false
		for i in AudioServer.get_bus_effect_count(master):
			if AudioServer.get_bus_effect(master, i) is AudioEffectLimiter:
				has_limiter = true
		if not has_limiter:
			var lim := AudioEffectLimiter.new()
			lim.ceiling_db = -0.6
			lim.threshold_db = -1.2
			lim.soft_clip_db = 1.5
			lim.soft_clip_ratio = 4.0
			AudioServer.add_bus_effect(master, lim)
		AudioServer.set_bus_send(master, "Master")

func _build_pools() -> void:
	for kind in POOL_SIZES.keys():
		_pools[kind] = []
		for i in POOL_SIZES[kind]:
			var p := AudioStreamPlayer.new()
			p.bus = {"contact": "Contact", "sfx": "SFX", "ui": "UI", "voice": "Voice"}[kind]
			p.process_mode = Node.PROCESS_MODE_ALWAYS
			add_child(p)
			_pools[kind].append(p)
	for i in 2:
		var mp := AudioStreamPlayer.new()
		mp.bus = "Music"
		mp.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(mp)
		_music_players.append(mp)
		var ap := AudioStreamPlayer.new()
		ap.bus = "Ambience"
		ap.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(ap)
		_ambience_players.append(ap)

# --- stream loading ---

func _load_stream(path: String, loop: bool = false) -> AudioStream:
	if not ResourceLoader.exists(path):
		if not _missing_logged.has(path):
			_missing_logged[path] = true
			# Audio may still be importing in dev; final build verifies every path.
			print("[audio] missing stream: ", path)
		return null
	var st = load(path)
	if st == null:
		return null
	if loop:
		if st is AudioStreamOggVorbis:
			(st as AudioStreamOggVorbis).loop = true
		elif st is AudioStreamWAV:
			var w := st as AudioStreamWAV
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(w.get_length() * w.mix_rate)
	return st

func _play_pool(kind: String, path: String, volume_db: float = 0.0, pitch: float = 1.0) -> bool:
	var st := _load_stream(path, false)
	if st == null:
		return false
	var pool: Array = _pools[kind]
	var cursor := int(_pool_cursor.get(kind, 0))
	var player: AudioStreamPlayer = pool[cursor % pool.size()]
	_pool_cursor[kind] = (cursor + 1) % pool.size()
	player.stream = st
	player.volume_db = volume_db
	player.pitch_scale = clampf(pitch, 0.5, 2.0)
	player.play()
	return true

func _variant(base: String, names: Array, index: int, ext: String = "wav") -> String:
	# names: candidate suffixes without extension (e.g. ["-01","-02","-03"] or ["-01"]).
	var order := index % names.size()
	for offset in names.size():
		var suffix: String = names[(order + offset) % names.size()]
		var p := base + suffix + "." + ext
		if ResourceLoader.exists(p):
			return p
	return base + names[0] + "." + ext

func _rr_pick(key: String, count: int = 3) -> int:
	var v := int(_rr.get(key, 0))
	_rr[key] = (v + 1) % max(1, count)
	return v

# --- contact library ---

func _contact_path(family: String, event: String, index: int) -> String:
	var base := "res://audio/contact/%s/" % family
	var tooltip := ""
	if family == "pop-it-panel" and event == "pop":
		tooltip = "pop-%02d" % (index % 5 + 1)
	elif family in ["playable-piano", "giant-keyboard", "honeycomb-keys"] and event == "note":
		var maxn := 12 if family == "playable-piano" else 6
		tooltip = "note-%02d" % (index % maxn + 1)
	elif family == "rainbow-xylophone" and event == "bar":
		tooltip = "bar-%02d" % (index % 8 + 1)
	if tooltip != "":
		var direct := base + tooltip + ".wav"
		if ResourceLoader.exists(direct):
			return direct
	# round-robin -01..-03 if present, else single <event>.wav
	var v := _rr_pick("contact:%s:%s" % [family, event], 3)
	for i in 3:
		var n := ((v + i) % 3) + 1
		var p := base + "%s-%02d.wav" % [event, n]
		if ResourceLoader.exists(p):
			return p
	for candidate in [base + event + ".wav", base + event + "-01.wav"]:
		if ResourceLoader.exists(candidate):
			return candidate
	return base + event + "-01.wav"

func play_contact(family: String, event: String, index: int = 0, volume_db: float = -1.5, pitch: float = 1.0) -> bool:
	var path := _contact_path(family, event, index)
	var st := _load_stream(path, false)
	contact_count += 1
	last_contact_family = family
	last_contact_event = event
	last_contact_path = path
	last_contact_msec = Time.get_ticks_msec()
	if not _play_pool_stream("contact", st, volume_db, pitch):
		contact_played.emit(family, event, path)
		return false
	contact_played.emit(family, event, path)
	return true

func play_family_event(family: String, event_key: String, extra: Dictionary = {}) -> bool:
	var fam := Catalog.family(family)
	var events: Dictionary = fam.get("events", {})
	var ev := str(events.get(event_key, event_key))
	var idx := int(extra.get("part", 0))
	var db := float(extra.get("volume_db", -1.5))
	var pitch := float(extra.get("pitch", 1.0))
	return play_contact(family, ev, idx, db, pitch)

func _play_pool_stream(kind: String, st: AudioStream, volume_db: float = 0.0, pitch: float = 1.0) -> bool:
	if st == null:
		return false
	var pool: Array = _pools[kind]
	var cursor := int(_pool_cursor.get(kind, 0))
	var player: AudioStreamPlayer = pool[cursor % pool.size()]
	_pool_cursor[kind] = (cursor + 1) % pool.size()
	player.stream = st
	player.volume_db = volume_db
	player.pitch_scale = clampf(pitch, 0.5, 2.0)
	player.play()
	return true

# --- one-shots ---

func _sfx_path(key: String, variant_count: int = 3) -> String:
	var direct := "res://audio/sfx/" + key + ".wav"
	if ResourceLoader.exists(direct):
		return direct
	var v := _rr_pick("sfx:" + key, variant_count)
	for i in variant_count:
		var n := ((v + i) % variant_count) + 1
		var p := "res://audio/sfx/%s-%02d.wav" % [key, n]
		if ResourceLoader.exists(p):
			return p
	return "res://audio/sfx/%s-01.wav" % key

func play_sfx(key: String, variant_count: int = 3, volume_db: float = -2.0, pitch: float = 1.0) -> bool:
	sfx_count += 1
	var path := _sfx_path(key, variant_count)
	var st := _load_stream(path, false)
	return _play_pool_stream("sfx", st, volume_db, pitch)

func play_loop(key: String, path: String, active: bool, volume_db: float = -6.0) -> void:
	if active:
		if _loop_players.has(key) and _loop_players[key] != null:
			var existing: AudioStreamPlayer = _loop_players[key]
			if existing.playing:
				existing.volume_db = volume_db
				return
			existing.play()
			return
		var p := AudioStreamPlayer.new()
		p.bus = "Ambience"
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		p.stream = _load_stream(path, true)
		p.volume_db = volume_db
		if p.stream != null:
			p.play()
		_loop_players[key] = p
	else:
		if _loop_players.has(key) and _loop_players[key] != null:
			var e: AudioStreamPlayer = _loop_players[key]
			e.stop()
			e.queue_free()
			_loop_players.erase(key)

func play_ui(key: String) -> void:
	var path := "res://audio/ui/%s.wav" % key
	var st := _load_stream(path, false)
	if st == null:
		return
	_play_pool_stream("ui", st, -4.0, 1.0)

func play_meow(cat_id: String, pitch: float = 1.0, volume_db: float = -2.0) -> void:
	var idx := Catalog.cat_meow_index(cat_id)
	var path := "res://audio/meows/meow-%02d.wav" % idx
	var st := _load_stream(path, false)
	_play_pool_stream("voice", st, volume_db, pitch)

func play_emote(id: String) -> void:
	var path := "res://audio/emotes/emote-%s.wav" % id
	var st := _load_stream(path, false)
	_play_pool_stream("voice", st, -3.0, 1.0)

func play_coin() -> void:
	play_sfx("coin", 2, -4.0, 1.0 + randf_range(-0.04, 0.04))

func footstep_for_family(family: String) -> String:
	match family:
		"wrapped-butter", "dough-rolling-pin": return "footstep-paper"
		"gummy-wafer-buttons", "boba-jelly", "kiwi-cup": return "footstep-jelly"
		"playable-piano", "giant-keyboard", "rainbow-xylophone", "honeycomb-keys": return "footstep-wood"
		"crayon-stair", "wooden-close-shell", "rainbow-discs-planks", "heart-chocolate-crack", "bee-jellies-honey", "midnight-appliances": return "footstep-wood"
		"boiler-steam-valves", "boiler-hot-plates": return "footstep-metal"
		_: return "footstep-soft"

func play_footstep(family: String, volume_db: float = -8.0) -> void:
	play_sfx(footstep_for_family(family), 3, volume_db, 1.0 + randf_range(-0.05, 0.05))

# --- music / ambience ---

func _crossfade(players: Array, target_slot: int, key: String, base_path: String, loop: bool, fade: float, volume_db: float) -> void:
	var new_player: AudioStreamPlayer = players[target_slot]
	var old_player: AudioStreamPlayer = players[1 - target_slot]
	var st := _load_stream(base_path, loop)
	if st == null:
		return
	if new_player.playing:
		new_player.stop()
	new_player.stream = st
	new_player.volume_db = -36.0
	new_player.play()
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(new_player, "volume_db", volume_db, maxf(0.05, fade)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if old_player.playing:
		tw.tween_property(old_player, "volume_db", -40.0, maxf(0.05, fade)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(func(): if old_player.playing: old_player.stop())

func play_music(key: String, fade: float = 0.6) -> void:
	if key == current_music_key and key != "":
		return
	if key == "":
		stop_music(fade)
		return
	var path := "res://audio/music/%s.ogg" % key
	if not ResourceLoader.exists(path):
		path = "res://audio/music/%s.wav" % key
	current_music_key = key
	_music_active = 1 - _music_active
	_crossfade(_music_players, _music_active, key, path, true, fade, -2.0)

func stop_music(fade: float = 0.4) -> void:
	current_music_key = ""
	for p in _music_players:
		if p.playing:
			var tw := create_tween()
			tw.tween_property(p, "volume_db", -40.0, maxf(0.05, fade))
			tw.tween_callback(func(): p.stop())

func play_ambience(theme_id: String, fade: float = 0.8) -> void:
	var key := "theme-" + theme_id
	if key == current_ambience_key:
		return
	var path := "res://audio/ambience/%s.ogg" % key
	if not ResourceLoader.exists(path):
		path = "res://audio/ambience/%s.wav" % key
	current_ambience_key = key
	_ambience_active = 1 - _ambience_active
	_crossfade(_ambience_players, _ambience_active, key, path, true, fade, -6.0)

func stop_ambience(fade: float = 0.5) -> void:
	current_ambience_key = ""
	for p in _ambience_players:
		if p.playing:
			var tw := create_tween()
			tw.tween_property(p, "volume_db", -40.0, maxf(0.05, fade))
			tw.tween_callback(func(): p.stop())

func set_lava(active: bool) -> void:
	play_loop("lava", "res://audio/sfx/lava-loop.ogg", active, -7.0)

func set_steam(active: bool) -> void:
	play_loop("steam", "res://audio/sfx/steam-loop.ogg", active, -12.0)

func set_purr(active: bool) -> void:
	play_loop("purr", "res://audio/sfx/purr-loop.ogg", active, -12.0)

func stop_all_loops() -> void:
	for k in _loop_players.keys():
		if _loop_players[k] != null:
			_loop_players[k].stop()
	_loop_players.clear()

func stop_all() -> void:
	stop_music(0.1)
	stop_ambience(0.1)
	stop_all_loops()
	for kind in _pools.keys():
		for p in _pools[kind]:
			p.stop()

func _exit_tree() -> void:
	# Stop and detach every stream so exported builds exit without lingering playback resources.
	stop_all()
	for kind in _pools.keys():
		for p in _pools[kind]:
			if p != null and is_instance_valid(p):
				p.stream = null
	for p in _music_players:
		if p != null and is_instance_valid(p):
			p.stop()
			p.stream = null
	for p in _ambience_players:
		if p != null and is_instance_valid(p):
			p.stop()
			p.stream = null
	for k in _loop_players.keys():
		var lp = _loop_players[k]
		if lp != null and is_instance_valid(lp):
			lp.stop()
			lp.stream = null
	_loop_players.clear()
