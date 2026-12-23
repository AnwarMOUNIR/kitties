extends Node
## Device settings: audio volumes/mute, language, camera, accessibility, text scale.
## Stored atomically under user:// with a backup; applied to Godot audio buses.

signal changed(key: String)
signal language_changed(lang: String)

const PRIMARY := "user://settings.cfg"
const BACKUP := "user://settings.bak.cfg"
const DEFAULTS := {
	"master": 0.85,
	"music": 0.55,
	"sfx": 0.85,
	"contact": 0.95,
	"voice": 0.85,
	"ambience": 0.45,
	"ui": 0.70,
	"mute": false,
	"language": "en",
	"camera_sensitivity": 1.0,
	"invert_y": false,
	"reduced_effects": false,
	"reduced_motion": false,
	"text_scale": 1.0,
	"quality": "high",
	"fullscreen": false,
	"show_hints": true,
}
const BUS_KEYS := {"master": "Master", "music": "Music", "sfx": "SFX", "contact": "Contact", "voice": "Voice", "ambience": "Ambience", "ui": "UI"}

var data: Dictionary = {}
var recovery_note := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	data = DEFAULTS.duplicate(true)
	load_settings()
	apply_all()

func load_settings() -> void:
	recovery_note = ""
	data = DEFAULTS.duplicate(true)
	var loaded := _read_cfg(PRIMARY)
	if loaded.is_empty():
		loaded = _read_cfg(BACKUP)
		if not loaded.is_empty():
			recovery_note = "Settings recovered from backup."
	var changed_any := false
	for k in DEFAULTS.keys():
		if loaded.has(k):
			var v = loaded[k]
			if typeof(v) == typeof(DEFAULTS[k]) or (DEFAULTS[k] is float and (v is int or v is float)):
				data[k] = v
				changed_any = true
	data["master"] = clampf(float(data["master"]), 0.0, 1.0)
	for k in ["music", "sfx", "contact", "voice", "ambience", "ui"]:
		data[k] = clampf(float(data[k]), 0.0, 1.0)
	data["camera_sensitivity"] = clampf(float(data["camera_sensitivity"]), 0.3, 2.5)
	data["text_scale"] = clampf(float(data["text_scale"]), 0.85, 1.35)
	if not ["en", "fr"].has(str(data["language"])):
		data["language"] = "en"
	if not ["high", "standard"].has(str(data["quality"])):
		data["quality"] = "high"
	if not changed_any and not _read_cfg(PRIMARY).is_empty():
		recovery_note = "Settings reset to defaults (invalid file)."

func _read_cfg(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var cfg := ConfigFile.new()
	var err := cfg.load(path)
	if err != OK:
		return {}
	var out := {}
	for section in ["audio", "display", "accessibility", "controls", "game"]:
		if cfg.has_section(section):
			for key in cfg.get_section_keys(section):
				var full := str(key)
				if section == "audio" and not DEFAULTS.has(full):
					full = str(key)
				out[full] = cfg.get_value(section, key)
	# tolerate flat files
	for key in cfg.get_section_keys("settings") if cfg.has_section("settings") else []:
		out[str(key)] = cfg.get_value("settings", key)
	return out

func save_settings() -> void:
	var cfg := ConfigFile.new()
	for k in data.keys():
		var section := "game"
		if BUS_KEYS.has(k) or k == "mute":
			section = "audio"
		elif k in ["language", "text_scale", "fullscreen", "quality"]:
			section = "display"
		elif k in ["reduced_effects", "reduced_motion"]:
			section = "accessibility"
		elif k in ["camera_sensitivity", "invert_y"]:
			section = "controls"
		cfg.set_value(section, k, data[k])
	var err := cfg.save(PRIMARY)
	if err != OK:
		push_warning("Settings save failed: %s" % err)
		return
	if FileAccess.file_exists(PRIMARY):
		DirAccess.copy_absolute(ProjectSettings.globalize_path(PRIMARY), ProjectSettings.globalize_path(BACKUP))

func set_value(key: String, value) -> void:
	if not DEFAULTS.has(key):
		return
	if key == "master" or key in ["music", "sfx", "contact", "voice", "ambience", "ui"]:
		value = clampf(float(value), 0.0, 1.0)
	if key == "camera_sensitivity":
		value = clampf(float(value), 0.3, 2.5)
	if key == "text_scale":
		value = clampf(float(value), 0.85, 1.35)
	data[key] = value
	apply_all()
	save_settings()
	changed.emit(key)
	if key == "language":
		language_changed.emit(str(value))

func get_value(key: String, fallback = null):
	return data.get(key, DEFAULTS.get(key, fallback))

func apply_all() -> void:
	apply_audio()
	apply_display()
	if is_inside_tree():
		var vp := get_viewport()
		if vp:
			apply_quality(vp)

func apply_audio() -> void:
	var mute := bool(data.get("mute", false))
	for key in BUS_KEYS.keys():
		var bus_name: String = BUS_KEYS[key]
		var idx := AudioServer.get_bus_index(bus_name)
		if idx < 0:
			continue
		var v := float(data.get(key, 1.0))
		AudioServer.set_bus_mute(idx, mute or v <= 0.001)
		AudioServer.set_bus_volume_db(idx, linear_to_db(clampf(v, 0.001, 1.0)))
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, mute)

func apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want_full := bool(data.get("fullscreen", false))
	if is_inside_tree():
		var mode := DisplayServer.window_get_mode()
		if want_full and mode != DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		elif not want_full and mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

func apply_quality(vp: Viewport) -> void:
	var high := str(data.get("quality", "high")) == "high"
	vp.msaa_3d = Viewport.MSAA_4X if high else Viewport.MSAA_2X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if high else Viewport.SCREEN_SPACE_AA_DISABLED

func is_reduced_effects() -> bool:
	return bool(data.get("reduced_effects", false))

func is_reduced_motion() -> bool:
	return bool(data.get("reduced_motion", false))

func lang() -> String:
	return str(data.get("language", "en"))

func reset_defaults() -> void:
	data = DEFAULTS.duplicate(true)
	apply_all()
	save_settings()
	changed.emit("all")
	language_changed.emit(lang())
