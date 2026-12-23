class_name PlayerController
extends CharacterBody3D
## Feels-like-the-reels chibi platformer controller on Jolt Physics.
## Camera-relative movement, coyote time, jump buffer, variable jump, sprint,
## crouch + ledge guard, grounded footstep/landing contact events, procedural rig.

signal stepped(world_pos: Vector3, collider: Object, speed: float)
signal landed(strength: float, world_pos: Vector3, collider: Object)
signal jumped()
signal meowed()
signal emote_wheel_requested()
signal interacted()
signal fell_out()
signal photo_requested()

const RUN_SPEED := 4.3
const SPRINT_SPEED := 5.3
const CROUCH_SPEED := 2.25
const JUMP_VELOCITY := 7.7
const GRAVITY := 21.0
const ACCEL := 34.0
const AIR_ACCEL := 19.0
const FRICTION := 38.0
const COYOTE := 0.12
const JUMP_BUFFER := 0.13
const CAPSULE_RADIUS := 0.26
const CAPSULE_HEIGHT := 0.82
const FOOTSTEP_DIST := 0.42
const KILL_Y := -4.0

var cat_def: Dictionary = {}
var rig: CatRig
var camera_rig: ChaseCamera
var capsule: CollisionShape3D
var control_enabled := true
var input_enabled := true
var auto_control := false
var facing_yaw := 0.0
var _coyote := 0.0
var _buffer := 0.0
var _jump_cut_done := false
var _was_on_floor := true
var _last_vy := 0.0
var _step_accum := 0.0
var _last_floor_collider: Object = null
var _jump_was_pressed := false
var _emote_was_pressed := false
var _meow_was_pressed := false
var _crouching := false
var _spawn_pos := Vector3.ZERO
var _floor_ray_len := 0.85
var _step_grace := 0.0
var _air_time := 0.0
var _ledge_guard := false
var fall_limit_y := -3.0
var speed_multiplier := 1.0
var can_move := true
var _external_move := Vector2.ZERO
var _external_jump := false
var _external_jump_hold := false
var _external_crouch := false
var _external_sprint := false

func setup(p_cat_def: Dictionary, equipped: Dictionary = {}) -> void:
	cat_def = p_cat_def
	name = "PlayerCat"
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.22
	floor_max_angle = deg_to_rad(46.0)
	floor_stop_on_slope = true
	safe_margin = 0.02
	max_slides = 6
	up_direction = Vector3.UP
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	# capsule collision
	capsule = CollisionShape3D.new()
	capsule.name = "Capsule"
	var shape := CapsuleShape3D.new()
	shape.radius = CAPSULE_RADIUS
	shape.height = CAPSULE_HEIGHT
	capsule.shape = shape
	capsule.position = Vector3(0, CAPSULE_HEIGHT * 0.5, 0)
	add_child(capsule)
	# visual rig
	rig = CatBuilder.build(cat_def, {"equipped": equipped})
	rig.name = "Rig"
	add_child(rig)
	set_physics_process(true)
	reset_physics_interpolation()

func spawn_at(pos: Vector3, yaw: float = 0.0, p_camera: ChaseCamera = null) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	facing_yaw = yaw
	rig.rotation.y = yaw
	_spawn_pos = pos
	_last_floor_collider = null
	_was_on_floor = true
	_step_accum = 0.0
	_coyote = 0.0
	_buffer = 0.0
	if p_camera:
		camera_rig = p_camera
		camera_rig.setup(self, yaw, camera_rig.room_bounds, camera_rig.has_bounds)

func face_dir(dir: Vector3) -> void:
	if dir.length() > 0.05:
		facing_yaw = atan2(-dir.x, -dir.z)
		rig.rotation.y = facing_yaw

func get_facing_yaw() -> float:
	return facing_yaw

func set_control(on: bool) -> void:
	control_enabled = on
	if not on:
		rig.set_motion(0.0, is_on_floor(), velocity.y, false)

## External movement hook for automated QA/drivers. Normal gameplay uses InputMap actions;
## `auto_control` lets a test harness push the same movement/jump semantics through this API.
func set_external_input(move: Vector2, jump: bool, jump_hold: bool = false, crouch: bool = false, sprint: bool = false) -> void:
	_external_move = move
	_external_crouch = crouch
	_external_sprint = sprint
	if jump and not _external_jump:
		_buffer = JUMP_BUFFER
	_external_jump = jump
	_external_jump_hold = jump_hold

func _current_move_vector() -> Vector2:
	if auto_control:
		return _external_move
	if input_enabled:
		return InputSetup.move_vector()
	return Vector2.ZERO

func _jump_pressed() -> bool:
	if auto_control:
		return _external_jump and not _jump_was_pressed
	return input_enabled and Input.is_action_just_pressed("jump")

func _jump_held() -> bool:
	if auto_control:
		return _external_jump_hold or _external_jump
	return input_enabled and Input.is_action_pressed("jump")

func _crouch_held() -> bool:
	if auto_control:
		return _external_crouch
	return input_enabled and Input.is_action_pressed("crouch")

func _sprint_held() -> bool:
	if auto_control:
		return _external_sprint
	return input_enabled and Input.is_action_pressed("sprint")

func _physics_process(delta: float) -> void:
	if not control_enabled:
		rig.set_motion(0.0, true, 0.0, false)
		return
	# camera-relative move basis
	var yaw := camera_rig.yaw if camera_rig != null and is_instance_valid(camera_rig) else 0.0
	var fwd := Vector3(sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, sin(yaw))
	var mv := _current_move_vector()
	if not can_move:
		mv = Vector2.ZERO
	var wish := fwd * (-mv.y) + right * mv.x
	if wish.length() > 1.0:
		wish = wish.normalized()
	var moving := wish.length() > 0.08

	# jump input: buffer + coyote
	if _jump_pressed():
		_buffer = JUMP_BUFFER
	_jump_was_pressed = _external_jump if auto_control else (input_enabled and Input.is_action_pressed("jump"))
	_buffer = maxf(0.0, _buffer - delta)
	if is_on_floor():
		_coyote = COYOTE
	else:
		_coyote = maxf(0.0, _coyote - delta)
	if _buffer > 0.0 and _coyote > 0.0:
		velocity.y = JUMP_VELOCITY
		_buffer = 0.0
		_coyote = 0.0
		_jump_cut_done = false
		_was_on_floor = false
		rig.jump()
		AudioDir.play_sfx("jump", 2, -7.0, 1.0 + randf_range(-0.03, 0.05))
		jumped.emit()
	# variable jump height: releasing early cuts upward speed
	if not _jump_held() and velocity.y > 2.6 and not _jump_cut_done:
		velocity.y *= 0.55
		_jump_cut_done = true
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
		velocity.y = maxf(velocity.y, -23.0)
		_air_time += delta
	else:
		_air_time = 0.0

	# crouch + ledge guard
	var want_crouch := _crouch_held() and is_on_floor() and not _jump_held()
	_crouching = want_crouch
	_ledge_guard = false
	if _crouching and moving and is_on_floor():
		# guard against walking off an edge while crouched
		var probe_from := global_position + Vector3(wish.x, 0, wish.z).normalized() * 0.55 + Vector3(0, 0.38, 0) + wish.normalized() * 0.2
		var q := PhysicsRayQueryParameters3D.create(probe_from, probe_from + Vector3(0, -1.0, 0))
		q.exclude = [get_rid()]
		q.collision_mask = 1
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			_ledge_guard = true
			wish = Vector3.ZERO
			moving = false

	# target speed
	var top_speed := RUN_SPEED
	if _crouching:
		top_speed = CROUCH_SPEED
	elif _sprint_held():
		top_speed = SPRINT_SPEED
	top_speed *= speed_multiplier
	var target_h := wish * top_speed
	var accel := ACCEL if is_on_floor() else AIR_ACCEL
	if moving:
		velocity.x = move_toward(velocity.x, target_h.x, accel * delta)
		velocity.z = move_toward(velocity.z, target_h.z, accel * delta)
	else:
		var fr := FRICTION if is_on_floor() else 5.0
		velocity.x = move_toward(velocity.x, 0.0, fr * delta)
		velocity.z = move_toward(velocity.z, 0.0, fr * delta)

	# remember pre-move floor state
	var was_floor := _was_on_floor
	var pre_vy := velocity.y
	if is_on_floor() and velocity.y < 0.0:
		velocity.y = -0.5
	_last_vy = pre_vy
	move_and_slide()

	var on_floor := is_on_floor()
	# update visual facing
	var hv := Vector2(velocity.x, velocity.z)
	if hv.length() > 0.35:
		var target_yaw := atan2(-velocity.x, -velocity.z)
		facing_yaw = lerp_angle(facing_yaw, target_yaw, 1.0 - exp(-14.0 * delta))
		rig.rotation.y = facing_yaw
	rig.set_motion(hv.length(), on_floor, velocity.y, _crouching)

	# floor collider + landing/step events
	if on_floor:
		var col := _find_floor_collider()
		if col != null:
			_last_floor_collider = col
		if not was_floor and _air_time > 0.08:
			var strength := clampf(absf(_last_vy) / 9.5, 0.35, 1.35)
			rig.land(strength)
			landed.emit(strength, global_position, _last_floor_collider)
			_step_accum = 0.0
			_step_grace = 0.12
		elif _step_grace > 0.0:
			_step_grace = maxf(0.0, _step_grace - delta)
		else:
			var dist := Vector2(velocity.x, velocity.z).length() * delta
			_step_accum += dist
			if _step_accum >= FOOTSTEP_DIST:
				_step_accum = 0.0
				stepped.emit(global_position, _last_floor_collider, Vector2(velocity.x, velocity.z).length())
		_was_on_floor = true
	else:
		_was_on_floor = false
		_step_accum = 0.0

	# gameplay action buttons (not while in modal/emote animation control)
	if input_enabled and not auto_control:
		if Input.is_action_just_pressed("meow"):
			trigger_meow()
		if Input.is_action_just_pressed("emote"):
			emote_wheel_requested.emit()
		if Input.is_action_just_pressed("interact"):
			interacted.emit()
		if Input.is_action_just_pressed("photo"):
			photo_requested.emit()

	# out-of-world safety
	if global_position.y < fall_limit_y or global_position.y < KILL_Y:
		fell_out.emit()

func _find_floor_collider() -> Object:
	# Primary: the support reported by the character's own move-and-slide (always in
	# sync with Jolt's solver). Backup: a vertical ray that starts above the capsule
	# and ends below the room floor.
	for i in get_slide_collision_count():
		var sc := get_slide_collision(i)
		if sc != null and sc.get_normal().y > 0.45:
			return sc.get_collider()
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 1.35, 0), global_position + Vector3(0, -2.0, 0))
	q.exclude = [get_rid()]
	q.collision_mask = 1
	q.collide_with_bodies = true
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return null
	return hit.get("collider")

func trigger_meow() -> void:
	rig.play_meow()
	AudioDir.play_meow(str(cat_def.get("id", "tigrou")))
	meowed.emit()

func play_emote(id: String, loop: bool = false) -> bool:
	return rig.play_emote(id, loop)

func cancel_emote() -> void:
	rig.cancel_emote()

func play_signature() -> void:
	rig.play_signature()

func respawn(pos: Vector3, yaw: float = 0.0) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	facing_yaw = yaw
	rig.rotation.y = yaw
	rig.clear_emote()
	rig.set_motion(0.0, true, 0.0, false)
	_coyote = 0.0
	_buffer = 0.0
	_step_accum = 0.0
	_was_on_floor = true
	if camera_rig and is_instance_valid(camera_rig):
		camera_rig.yaw = yaw
		camera_rig.snap()

func current_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()

func is_crouching() -> bool:
	return _crouching

func is_ledge_guarding() -> bool:
	return _ledge_guard

func is_airborne() -> bool:
	return not is_on_floor()
