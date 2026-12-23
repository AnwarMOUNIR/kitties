class_name ChaseCamera
extends Camera3D
## Reference-locked close chase camera: ~6.6 cat heights back, ~40° down, FOV 58°,
## cat lower-centre at 12-16% frame height, next 2-3 landings in the upper half.
## Orbit independent of cat yaw; camera-relative movement; clamped inside room.

const DIST := 4.25
const ELEV_DEG := 38.0
const ANCHOR_UP := 0.42
const LOOK_HEIGHT := 0.42
const LOOK_AHEAD := 0.75
const FOV_DEG := 58.0
const CAMERA_SMOOTH := 11.0
const MOUSE_SENS := 0.0030
const PITCH_MIN := 14.0
const PITCH_MAX := 62.0

var yaw := 0.0                 # camera look heading: 0 = looking along -Z
var pitch_elev_deg := ELEV_DEG
var target: Node3D = null
var room_bounds := AABB(Vector3(-5.2, 0.4, -6.6), Vector3(10.4, 10.6, 13.0))
var has_bounds := false
var manual_timer := 0.0
var follow_smoothing := true
var _cam_pos := Vector3(0, 5.0, 8.0)
var _look_target := Vector3.ZERO
var _initialized := false
var _kick := 0.0
var _kick_vel := 0.0
var _zoom_offset := 0.0
var _mouse_captured_ok := true
var _base_fov := FOV_DEG

func _ready() -> void:
	fov = FOV_DEG
	near = 0.08
	far = 110.0
	current = true
	process_priority = 20
	set_process_unhandled_input(true)
	# Soft camera-side spot that follows the view so the cat's back/coat reads
	# warmly in third-person (chase & lounges) even when room key light faces it.
	# Narrow cone: lifts the hero and its landing, not the foreground side props.
	var fill := SpotLight3D.new()
	fill.name = "ChaseFill"
	fill.light_color = Color("#FFE8CC")
	fill.light_energy = 3.4
	fill.spot_range = 10.0
	fill.spot_angle = 27.0
	fill.spot_attenuation = 1.0
	fill.light_specular = 0.3
	fill.shadow_enabled = false
	fill.position = Vector3(0.0, 0.2, 0.0)
	add_child(fill)

func setup(p_target: Node3D, start_yaw: float = 0.0, bounds: AABB = AABB(), use_bounds: bool = false) -> void:
	target = p_target
	yaw = start_yaw
	manual_timer = 0.0
	has_bounds = use_bounds
	if use_bounds:
		room_bounds = bounds
	_initialized = false
	if target and is_inside_tree():
		snap()

func forward_flat() -> Vector3:
	return Vector3(sin(yaw), 0.0, -cos(yaw))

func right_flat() -> Vector3:
	return Vector3(cos(yaw), 0.0, sin(yaw))

func snap() -> void:
	if target == null:
		return
	var cat_pos := target.global_position
	var fwd := forward_flat()
	var elev := deg_to_rad(pitch_elev_deg)
	var back := DIST * cos(elev)
	var up_h := DIST * sin(elev)
	var desired := cat_pos + Vector3(0, ANCHOR_UP + up_h, 0) - fwd * back
	if has_bounds:
		desired = _clamp_inside(desired)
	_cam_pos = desired
	_look_target = cat_pos + Vector3(0, LOOK_HEIGHT, 0) + fwd * LOOK_AHEAD
	global_position = _cam_pos
	look_at(_look_target, Vector3.UP)
	_initialized = true

func orbit(dx: float, dy: float) -> void:
	var sens := float(Settings.get_value("camera_sensitivity", 1.0))
	# Standard third-person look: moving the mouse right turns the view right,
	# mouse down looks down. The camera never fights the player's chosen view.
	yaw += dx * MOUSE_SENS * sens
	pitch_elev_deg = clampf(pitch_elev_deg + dy * 0.0024 * sens * (-1.0 if bool(Settings.get_value("invert_y", false)) else 1.0), PITCH_MIN, PITCH_MAX)

func orbit_axes(x: float, y: float, delta: float) -> void:
	if absf(x) < 0.05 and absf(y) < 0.05:
		return
	var sens := float(Settings.get_value("camera_sensitivity", 1.0))
	yaw += x * 2.4 * sens * delta
	var inv := -1.0 if bool(Settings.get_value("invert_y", false)) else 1.0
	pitch_elev_deg = clampf(pitch_elev_deg + y * 1.6 * sens * delta * inv, PITCH_MIN, PITCH_MAX)

func kick(amount: float) -> void:
	if Settings.is_reduced_effects() or Settings.is_reduced_motion():
		return
	_kick_vel += amount

func _unhandled_input(event: InputEvent) -> void:
	if not is_current():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		orbit(mm.relative.x, mm.relative.y)

func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var cat_pos := target.global_position
	# read right-stick orbit
	var look := InputSetup.look_vector()
	if look.length() > 0.06:
		orbit_axes(look.x, look.y, delta)
	if Input.is_action_just_pressed("camera_reset"):
		if target.has_method("get_facing_yaw"):
			yaw = target.get_facing_yaw()
		pitch_elev_deg = ELEV_DEG
	var fwd := forward_flat()
	var elev := deg_to_rad(pitch_elev_deg)
	var back := DIST * cos(elev)
	var up_h := DIST * sin(elev)
	var desired := cat_pos + Vector3(0, ANCHOR_UP + up_h, 0) - fwd * back
	if has_bounds:
		desired = _clamp_inside(desired)
	# spring smoothing (position follows cat instantly; smoothing is on top)
	if not _initialized or not follow_smoothing:
		_cam_pos = desired
		_initialized = true
	else:
		var k := 1.0 - exp(-CAMERA_SMOOTH * delta)
		_cam_pos = _cam_pos.lerp(desired, k)
	if has_bounds:
		_cam_pos = _clamp_inside(_cam_pos)
	# tiny kick recovery
	if absf(_kick_vel) > 0.001 or absf(_kick) > 0.001:
		_kick_vel = lerpf(_kick_vel, 0.0, 1.0 - exp(-16.0 * delta))
		_kick = lerpf(_kick, 0.0, 1.0 - exp(-12.0 * delta))
		_cam_pos.y += _kick * 0.05
	var want_look := cat_pos + Vector3(0, LOOK_HEIGHT, 0) + fwd * LOOK_AHEAD
	_look_target = _look_target.lerp(want_look, 1.0 - exp(-CAMERA_SMOOTH * 1.3 * delta)) if _initialized else want_look
	global_position = _cam_pos
	if _cam_pos.distance_to(_look_target) > 0.05:
		look_at(_look_target, Vector3.UP)

func _clamp_inside(p: Vector3) -> Vector3:
	var m := 0.38
	var min_p := room_bounds.position + Vector3(m, m, m)
	var max_p := room_bounds.position + room_bounds.size - Vector3(m, m, m)
	return Vector3(clampf(p.x, min_p.x, max_p.x), clampf(p.y, min_p.y, max_p.y), clampf(p.z, min_p.z, max_p.z))

func set_room_bounds(b: AABB) -> void:
	room_bounds = b
	has_bounds = true

func set_zoom(offset: float) -> void:
	_zoom_offset = offset

# --- measurement helpers for G3 evidence ---
func measure_cat_screen(target_root: Vector3, visual_height: float = 0.87) -> Dictionary:
	var vp_size := get_viewport().get_visible_rect().size
	var bottom := unproject_position(target_root + Vector3(0, 0.01, 0))
	var top := unproject_position(target_root + Vector3(0, visual_height, 0))
	var center := unproject_position(target_root + Vector3(0, visual_height * 0.5, 0))
	var h_pct := absf(bottom.y - top.y) / vp_size.y * 100.0
	return {
		"cat_screen_height_pct": snappedf(h_pct, 0.01),
		"cat_center_from_top_pct": snappedf(center.y / vp_size.y * 100.0, 0.01),
		"cat_top_from_top_pct": snappedf(top.y / vp_size.y * 100.0, 0.01),
		"cat_feet_from_top_pct": snappedf(bottom.y / vp_size.y * 100.0, 0.01),
		"camera_distance_m": snappedf(global_position.distance_to(target_root), 0.01),
		"camera_distance_cat_heights": snappedf(global_position.distance_to(target_root) / 0.82, 0.01),
		"camera_pitch_down_deg": snappedf(rad_to_deg(asin(clampf((global_position.y - target_root.y) / maxf(0.001, global_position.distance_to(target_root)), -1.0, 1.0))), 0.01),
		"fov": fov,
	}
