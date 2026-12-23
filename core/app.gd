extends Node
## Kitten Tower application shell. Boots the real product, owns the 3D world + UI
## layers, routes Home → Cat Select → Play/Chase/Lounge/Wardrobe/etc., and exposes
## QA hooks (--qa-smoke, --qa-golden, --qa-ui, ...). No debug UI in product views.

var _args: PackedStringArray = []
var _qa_mode := ""
var _qa_runner: Node = null

func _ready() -> void:
	if OS.has_feature("coop_server"):
		get_tree().change_scene_to_file.call_deferred("res://server/server_entry.tscn")
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputSetup.ensure_actions()
	_args = OS.get_cmdline_user_args()
	for a in _args:
		if a.begins_with("--qa-"):
			_qa_mode = a.get_slice("=", 0)
			break
	if _qa_mode == "--qa-golden" or _qa_mode.begins_with("--qa-golden"):
		var script_path := "res://tests/golden_runner.gd"
		if ResourceLoader.exists(script_path):
			_qa_runner = load(script_path).new()
			add_child(_qa_runner)
			return
	if _qa_mode == "--qa-ui" or _qa_mode == "--qa-loop":
		var runner_path := "res://tests/ui_capture_runner.gd" if _qa_mode == "--qa-ui" else "res://tests/loop_runner.gd"
		if ResourceLoader.exists(runner_path):
			_qa_runner = load(runner_path).new()
			add_child(_qa_runner)
			return
	if _qa_mode == "--qa-evidence":
		var ev_path := "res://tests/evidence_runner.gd"
		if ResourceLoader.exists(ev_path):
			_qa_runner = load(ev_path).new()
			add_child(_qa_runner)
			return
	# Normal product boot (UI built in ui/app_shell.gd, loaded lazily)
	var shell_path := "res://ui/app_shell.gd"
	if ResourceLoader.exists(shell_path):
		var shell = load(shell_path).new()
		add_child(shell)
		return
	# Minimal fallback so the project still boots during bring-up
	var lbl := Label.new()
	lbl.text = "Kitten Tower"
	add_child(lbl)
