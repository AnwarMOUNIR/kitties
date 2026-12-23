extends Node
## Input map and device-aware prompts. Keyboard/mouse + controller parity.
## Actions are registered in code so the game boots identically from source and exported PCK.

signal device_changed(kind: String)

const DEADZONE := 0.28
var last_device: String = "kbm"  # "kbm" or "pad"
var _device_emit_at := 0.0

const ACTION_KEYS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE, KEY_K],
	"crouch": [KEY_CTRL, KEY_C],
	"sprint": [KEY_SHIFT],
	"interact": [KEY_E, KEY_F],
	"meow": [KEY_Q],
	"emote": [KEY_R],
	"pause": [KEY_ESCAPE, KEY_P],
	"photo": [KEY_F9],
	"camera_reset": [KEY_V],
}

const ACTION_PAD_BUTTONS := {
	"jump": [JOY_BUTTON_A],
	"crouch": [JOY_BUTTON_B],
	"interact": [JOY_BUTTON_X],
	"emote": [JOY_BUTTON_LEFT_SHOULDER],
	"meow": [JOY_BUTTON_RIGHT_SHOULDER],
	"sprint": [JOY_BUTTON_LEFT_STICK],
	"pause": [JOY_BUTTON_START],
	"camera_reset": [JOY_BUTTON_RIGHT_STICK],
}

const ACTION_PAD_AXES := {
	"move_left": [[JOY_AXIS_LEFT_X, -1.0]],
	"move_right": [[JOY_AXIS_LEFT_X, 1.0]],
	"move_forward": [[JOY_AXIS_LEFT_Y, -1.0]],
	"move_back": [[JOY_AXIS_LEFT_Y, 1.0]],
	"camera_left": [[JOY_AXIS_RIGHT_X, -1.0]],
	"camera_right": [[JOY_AXIS_RIGHT_X, 1.0]],
	"camera_up": [[JOY_AXIS_RIGHT_Y, -1.0]],
	"camera_down": [[JOY_AXIS_RIGHT_Y, 1.0]],
}

const MOVE_ACTIONS := ["move_forward", "move_back", "move_left", "move_right"]
const CAMERA_ACTIONS := ["camera_left", "camera_right", "camera_up", "camera_down"]

var _ui_done := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ensure_actions()

func ensure_actions() -> void:
	for action in ACTION_KEYS.keys():
		_ensure_action(action)
		for key in ACTION_KEYS[action]:
			_add_key(action, key)
	for action in ACTION_PAD_BUTTONS.keys():
		_ensure_action(action)
		for btn in ACTION_PAD_BUTTONS[action]:
			_add_joy_button(action, btn)
	for action in ACTION_PAD_AXES.keys():
		_ensure_action(action)
		for pair in ACTION_PAD_AXES[action]:
			_add_joy_axis(action, pair[0], pair[1])
	_ensure_action("camera_left")
	_ensure_action("camera_right")
	_ensure_action("camera_up")
	_ensure_action("camera_down")
	_ensure_ui_actions()

func _ensure_action(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, DEADZONE)
	else:
		InputMap.action_set_deadzone(action, DEADZONE)

func _add_key(action: String, keycode: int) -> void:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == keycode:
			return
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	ev.keycode = keycode
	InputMap.action_add_event(action, ev)

func _add_joy_button(action: String, button: int) -> void:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == button:
			return
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)

func _add_joy_axis(action: String, axis: int, value: float) -> void:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadMotion:
			var m := ev as InputEventJoypadMotion
			if m.axis == axis and signf(m.axis_value) == signf(value):
				return
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)

func _ensure_ui_actions() -> void:
	if _ui_done:
		return
	_ui_done = true
	# Built-in ui_* actions exist; make controller + keyboard coverage explicit for menus.
	_add_joy_button("ui_accept", JOY_BUTTON_A)
	_add_joy_button("ui_cancel", JOY_BUTTON_B)
	_add_joy_button("ui_up", JOY_BUTTON_DPAD_UP)
	_add_joy_button("ui_down", JOY_BUTTON_DPAD_DOWN)
	_add_joy_button("ui_left", JOY_BUTTON_DPAD_LEFT)
	_add_joy_button("ui_right", JOY_BUTTON_DPAD_RIGHT)
	_add_joy_axis("ui_up", JOY_AXIS_LEFT_Y, -1.0)
	_add_joy_axis("ui_down", JOY_AXIS_LEFT_Y, 1.0)
	_add_joy_axis("ui_left", JOY_AXIS_LEFT_X, -1.0)
	_add_joy_axis("ui_right", JOY_AXIS_LEFT_X, 1.0)
	_add_key("ui_accept", KEY_ENTER)
	_add_key("ui_accept", KEY_SPACE)
	_add_key("ui_cancel", KEY_ESCAPE)
	_add_key("ui_cancel", KEY_BACKSPACE)

func _input(event: InputEvent) -> void:
	var kind := ""
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		# Ignore tiny stick noise.
		if event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) < 0.35:
			return
		kind = "pad"
	elif event is InputEventKey or event is InputEventMouseButton or event is InputEventMouseMotion:
		kind = "kbm"
	if kind != "" and kind != last_device:
		last_device = kind
		device_changed.emit(kind)

func is_pad() -> bool:
	return last_device == "pad"

## Returns a short glyph for prompts, using the last active device.
func glyph(action: String) -> String:
	if is_pad():
		match action:
			"jump": return "A"
			"crouch": return "B"
			"interact": return "X"
			"emote": return "LB"
			"meow": return "RB"
			"sprint": return "L3"
			"pause": return "Start"
			"confirm": return "A"
			"back": return "B"
			"camera": return "R-stick"
			"camera_reset": return "R3"
			_: return "A"
	match action:
		"jump": return "Space"
		"crouch": return "Ctrl"
		"interact": return "E"
		"emote": return "R"
		"meow": return "Q"
		"sprint": return "Shift"
		"pause": return "Esc"
		"confirm": return "Enter"
		"back": return "Esc"
		"camera": return "Mouse"
		"camera_reset": return "V"
		_: return "Enter"

func move_vector() -> Vector2:
	return Input.get_vector("move_left", "move_right", "move_forward", "move_back")

func look_vector() -> Vector2:
	var v := Vector2.ZERO
	if is_pad() or Input.is_joy_known(0):
		v.x = Input.get_axis("camera_left", "camera_right")
		v.y = Input.get_axis("camera_up", "camera_down")
	return Vector2(
		clampf(v.x, -1.0, 1.0),
		clampf(v.y, -1.0, 1.0)
	)
