class_name KitSlider
extends Control
## Accessible custom slider: mouse drag/click + keyboard/controller left/right + visible focus.
## Cream track, rose fill, chunky knob; respects text/contrast tokens from UIKit.

signal value_changed(value: float)

var min_value := 0.0
var max_value := 1.0
var step := 0.05
var value := 0.5:
	set(v):
		var nv := clampf(v, min_value, max_value)
		if step > 0.0:
			nv = clampf(snappedf(nv, step), min_value, max_value)
		if not is_equal_approx(nv, value):
			value = nv
			queue_redraw()
			value_changed.emit(value)
		else:
			value = nv
var _dragging := false
var _focused := false

func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(240, 34)
	focus_entered.connect(func(): _focused = true; queue_redraw())
	focus_exited.connect(func(): _focused = false; queue_redraw())
	mouse_entered.connect(func(): AudioDir.play_ui("hover"))

func _norm() -> float:
	return clampf((value - min_value) / maxf(0.0001, max_value - min_value), 0.0, 1.0)

func _set_from_x(x: float) -> void:
	var w := maxf(1.0, size.x - 28.0)
	var t := clampf((x - 14.0) / w, 0.0, 1.0)
	value = lerpf(min_value, max_value, t)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				grab_focus()
				_set_from_x(mb.position.x)
			else:
				_dragging = false
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			value = value + step
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			value = value - step
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_set_from_x((event as InputEventMouseMotion).position.x)
		accept_event()
	elif event is InputEventKey and (event as InputEventKey).pressed:
		var k := (event as InputEventKey).keycode
		if k == KEY_LEFT or k == KEY_A:
			value = value - step
			accept_event()
		elif k == KEY_RIGHT or k == KEY_D:
			value = value + step
			accept_event()
		elif k == KEY_HOME:
			value = min_value
			accept_event()
		elif k == KEY_END:
			value = max_value
			accept_event()

func _draw() -> void:
	var w := size.x
	var h := size.y
	var cy := h * 0.5
	var x0 := 14.0
	var x1 := w - 14.0
	var track := Rect2(x0, cy - 5.0, x1 - x0, 10.0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = UIKit.SURFACE_DEEP
	sb.set_corner_radius_all(999)
	draw_style_box(sb, track)
	var kn := Rect2(x0 + (x1 - x0) * _norm() - 12.0, cy - 12.0, 24.0, 24.0)
	var fill := Rect2(x0, cy - 5.0, maxf(10.0, (x1 - x0) * _norm()), 10.0)
	var fbs := StyleBoxFlat.new()
	fbs.bg_color = UIKit.ROSE
	fbs.set_corner_radius_all(999)
	draw_style_box(fbs, fill)
	if _focused:
		draw_arc(Vector2(kn.position.x + 12.0, cy), 19.0, 0.0, TAU, 32, UIKit.FOCUS, 3.0, true)
	draw_circle(Vector2(kn.position.x + 12.0, cy), 13.0, Color(0.25, 0.12, 0.1, 0.18))
	draw_circle(Vector2(kn.position.x + 12.0, cy), 11.5, UIKit.WHITE)
	draw_arc(Vector2(kn.position.x + 12.0, cy), 11.5, 0.0, TAU, 28, UIKit.ROSE, 3.0, true)
	draw_circle(Vector2(kn.position.x + 12.0, cy), 3.6, UIKit.ROSE)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
