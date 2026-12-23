extends Node
## Application/domain state: navigation, run state, checkpoints, rewards, contacts.
## UI and 3D worlds call these methods; App owns concrete screens and world nodes.

signal screen_changed(id: String, payload: Dictionary)
signal run_started(mode: String, section_idx: int)
signal section_changed(idx: int)
signal section_cleared(idx: int, mode: String)
signal loop_completed(next_loop: int)
signal lounge_entered(lounge_id: String)
signal lounge_returned(lounge_id: String)
signal toast_requested(text: String, kind: String)
signal contact_event(entry: Dictionary)
signal coins_changed(amount: int)
signal pause_requested()
signal emote_requested()
signal save_recovered(note: String)

var app: Node = null
var screen := "home"
var mode := "chase"   # single product mode: endless climb with rising lava
var section_index := 0
var run_active := false
var in_lounge := false
var lounge_id := ""
var lounge_from_run := false
var run_coins := 0
var run_started_msec := 0
var run_awarded: Dictionary = {}
var contact_log: Array = []
var qa_mode := false
var qa_save_contacts := false
var local_pals := 0
var last_safepad := ""
var last_safepad_msec := 0
var last_contact_msec := 0
var _pending_section_transition := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("Kitten Tower %s · Godot %s · physics=%s · renderer=%s" % [Catalog.VERSION, Engine.get_version_info().get("string", "?"), ProjectSettings.get_setting("physics/3d/physics_engine", "unset"), ProjectSettings.get_setting("rendering/renderer/rendering_method", "unset")])

func bind(app_node: Node) -> void:
	app = app_node

func is_run_active() -> bool:
	return run_active and app != null

func show_screen(id: String, payload: Dictionary = {}) -> void:
	screen = id
	screen_changed.emit(id, payload)
	if app:
		app.show_screen(id, payload)

func go_home() -> void:
	run_active = false
	in_lounge = false
	lounge_id = ""
	screen = "home"
	show_screen("home", {})

func start_run(run_mode: String = "chase", opts: Dictionary = {}) -> void:
	# Owner playtest: there is one endless lava climb. The argument is accepted for
	# call-site compatibility (tests/harnesses) but the product always plays this mode.
	mode = "chase"
	var start_idx := 0
	var pad := "start"
	if opts.has("section"):
		start_idx = clampi(int(opts["section"]), 0, Catalog.total_sections() - 1)
	elif opts.get("resume", false) and Save.has_continue():
		var cp: Dictionary = Save.continue_target()
		start_idx = clampi(int(cp.get("section_index", 0)), 0, Catalog.total_sections() - 1)
		mode = "chase"
		pad = str(cp.get("pad", "start"))
	run_active = true
	in_lounge = false
	lounge_id = ""
	lounge_from_run = false
	section_index = start_idx
	run_coins = 0
	run_awarded = {}
	run_started_msec = Time.get_ticks_msec()
	_pending_section_transition = false
	Save.mark_tutorial("first_pad") if false else null
	if not opts.get("resume", false):
		Save.clear_checkpoint()
	Game.show_screen("gameplay", {"section": section_index, "mode": mode, "pad": pad})
	run_started.emit(mode, section_index)

func continue_run() -> bool:
	if not Save.has_continue():
		start_run("chase", {})
		return false
	var cp: Dictionary = Save.continue_target()
	start_run(str(cp.get("mode", "chase")), {"resume": true})
	return true

func launch_section(run_mode: String, idx: int, pad: String = "start") -> void:
	mode = "chase"
	run_active = true
	in_lounge = false
	lounge_id = ""
	section_index = clampi(idx, 0, Catalog.total_sections() - 1)
	_pending_section_transition = false
	Game.show_screen("gameplay", {"section": section_index, "mode": mode, "pad": pad})

func set_section(idx: int) -> void:
	section_index = clampi(idx, 0, Catalog.total_sections() - 1)
	section_changed.emit(section_index)

func enter_lounge(id: String, from_run: bool = true) -> void:
	if not Catalog.LOUNGE_BY_ID.has(id):
		return
	lounge_id = id
	in_lounge = true
	lounge_from_run = from_run
	Save.mark_tutorial("lounge_entered")
	if from_run:
		Save.set_checkpoint(section_index, mode, id, "mid")
	run_active = from_run or run_active
	screen = "lounge"
	lounge_entered.emit(id)
	if app:
		app.show_lounge(id, from_run)

func return_from_lounge() -> void:
	if not lounge_id:
		return
	var old := lounge_id
	lounge_id = ""
	in_lounge = false
	if lounge_from_run and run_active:
		Save.set_checkpoint(section_index, mode, "", "mid")
		lounge_returned.emit(old)
		Game.show_screen("gameplay", {"section": section_index, "mode": mode, "pad": "mid"})
	else:
		lounge_returned.emit(old)
		go_home()

func leave_run_to_home() -> void:
	run_active = false
	in_lounge = false
	lounge_id = ""
	go_home()

func request_pause() -> void:
	pause_requested.emit()

func request_emote_wheel() -> void:
	emote_requested.emit()

func toast(text: String, kind: String = "info") -> void:
	toast_requested.emit(text, kind)

func add_run_coins(amount: int, reason: String = "play") -> void:
	if amount <= 0:
		return
	Save.add_coins(amount, reason)
	run_coins += amount
	coins_changed.emit(amount)

## Called by ModernWorld on real contact with a safe pad.
## kind = "start" | "mid" | "exit".
func on_safepad(kind: String, sec_idx: int) -> Dictionary:
	var akey := "%d:%s" % [sec_idx, kind]
	var repeated := run_awarded.has(akey)
	var out := {"awarded": 0, "mochi_unlocked": false, "lounge": "", "first_pad": false, "request_lounge": false}
	if kind == "start":
		if not repeated:
			run_awarded[akey] = true
			Save.set_checkpoint(sec_idx, mode, "", "start")
		last_safepad = "start"
		last_safepad_msec = Time.get_ticks_msec()
		return out
	if kind == "mid":
		last_safepad = "mid"
		last_safepad_msec = Time.get_ticks_msec()
		var lng := str(Catalog.SECTIONS[sec_idx].get("lounge", ""))
		out["lounge"] = lng
		if not repeated:
			run_awarded[akey] = true
			out["awarded"] = 15
			add_run_coins(15, "cozy_pad")
			if not bool(Save.data["tutorial"]["first_pad"]):
				out["first_pad"] = true
				Save.mark_tutorial("first_pad")
				if Save.unlock_mochi():
					out["mochi_unlocked"] = true
		Save.set_checkpoint(sec_idx, mode, lng, "mid")
		# Clear highlighted checkpoint state, save award info for HUD.
		return out
	if kind == "exit":
		last_safepad = "exit"
		last_safepad_msec = Time.get_ticks_msec()
		if not repeated:
			run_awarded[akey] = true
			out["awarded"] = 30
			add_run_coins(30, "section_clear")
			Save.record_section_clear(sec_idx, mode)
		var next_idx := Catalog.next_section_index(sec_idx)
		Save.set_checkpoint(next_idx, mode, "", "start")
		if not _pending_section_transition:
			_pending_section_transition = true
			section_cleared.emit(sec_idx, mode)
		return out
	return out

func notify_coin_collected() -> void:
	add_run_coins(1, "coin")

func loop_bonus() -> int:
	var n := 100
	add_run_coins(n, "loop_bonus")
	return n

func reset_transition_guard() -> void:
	_pending_section_transition = false

func log_contact(family: String, variant: String, event: String, is_landing: bool, world_pos: Vector3, extra: Dictionary = {}) -> void:
	last_contact_msec = Time.get_ticks_msec()
	var entry := {
		"t_ms": last_contact_msec,
		"family": family,
		"variant": variant,
		"event": event,
		"landing": is_landing,
		"x": snappedf(world_pos.x, 0.01),
		"y": snappedf(world_pos.y, 0.01),
		"z": snappedf(world_pos.z, 0.01),
		"audio_ms": AudioDir.last_contact_msec,
	}
	for k in extra.keys():
		entry[k] = extra[k]
	contact_log.append(entry)
	if contact_log.size() > 20000:
		contact_log = contact_log.slice(contact_log.size() - 10000)
	contact_event.emit(entry)

func flush_contact_log(path: String = "user://contact_log.json") -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"generated": Time.get_datetime_string_from_system(true), "count": contact_log.size(), "entries": contact_log}, "\t"))
	f.close()
	return true
