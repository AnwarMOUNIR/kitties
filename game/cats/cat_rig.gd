class_name CatRig
extends Node3D
## Procedural chibi plush-toy rig + 18-clip animation set (idle, walk, run, jump,
## crouch, land, fall, meow, wave, spin, clap, keys, pose, invite, stretch, bow,
## cheer, groom, sleepy, signature). No external art or animation files; every
## cat shares the collision envelope and this animation set. Cosmetics attach to slots.

const EMOTE_DURATIONS := {
	"wave": 1.5, "spin": 1.15, "sit": 3.2, "clap": 1.5, "keys": 1.8, "pose": 2.1,
	"stretch": 1.8, "bow": 1.35, "cheer": 1.45, "groom": 2.2, "sleepy": 2.7, "meow": 1.25,
	"invite": 1.7, "scuba": 2.4,
}
const SIGNATURE_EMOTE := {
	"tigrou": "pose", "mochi": "wave", "flocon": "sleepy", "button": "keys",
	"citron": "cheer", "ombre": "pose", "miette": "groom", "pistache": "spin",
	"msemen-kitty": "stretch", "couscous-cat": "cheer", "microwave-kitty": "pose",
	"boba-cat": "sleepy", "banana-cat": "spin", "companion": "wave", "boiler-cat": "clap",
}

var cat_def: Dictionary = {}
var cat_id := "tigrou"
var visual: Node3D
var body_pivot: Node3D
var head_pivot: Node3D
var ear_l: Node3D
var ear_r: Node3D
var arm_l: Node3D
var arm_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var tail_pivot: Node3D
var eye_l: Node3D
var eye_r: Node3D
var mouth_closed: Node3D
var mouth_open: Node3D
var brow_l: Node3D
var brow_r: Node3D
var cosmetic_slots: Dictionary = {}
var base_ear_l_rot := Vector3.ZERO
var base_ear_r_rot := Vector3.ZERO
var base_arm_l_rot := Vector3.ZERO
var base_arm_r_rot := Vector3.ZERO
var base_tail_rot := Vector3.ZERO
var base_head_pos := Vector3(0, 0.425, -0.01)
var base_body_y := 0.20
var base_eye_scale := Vector3.ONE
var eye_style := "round"
var visual_height := 0.86
var is_companion := false
var is_antagonist := false
var preview_mode := false
## Owner-directed legacy shared body wrapper (KittenBody). When set, its skeletal clips are
## driven from this rig's public state after the standard rig state update. Null = original
## procedural body (fallback / Boiler Cat).
var legacy_body: Node = null

# Motion inputs
var motion_speed := 0.0
var motion_grounded := true
var motion_vy := 0.0
var motion_crouch := false

# Animation state
var _t := 0.0
var _run_phase := 0.0
var _crouch_blend := 0.0
var _land_t := 0.0
var _land_energy := 0.0
var _jump_stretch := 0.0
var _blink_t := 0.0
var _blink_next := 2.2
var _ear_twitch_t := 0.0
var _ear_twitch_next := 3.4
var _emote_id := ""
var _emote_t := 0.0
var _emote_dur := 0.0
var _emote_loop := false
var _meow_t := 0.0
var _signature_t := 0.0
var _spin_angle := 0.0
var _sitting := 0.0
var _happy := 0.0
var _move_input_yaw := 0.0
var _grounded_prev := true
var _last_vy := 0.0

func bind(parts: Dictionary) -> void:
	for k in parts.keys():
		set(k, parts[k])
	base_ear_l_rot = ear_l.rotation if ear_l else Vector3.ZERO
	base_ear_r_rot = ear_r.rotation if ear_r else Vector3.ZERO
	base_arm_l_rot = arm_l.rotation if arm_l else Vector3.ZERO
	base_arm_r_rot = arm_r.rotation if arm_r else Vector3.ZERO
	base_tail_rot = tail_pivot.rotation if tail_pivot else Vector3.ZERO
	base_head_pos = head_pivot.position if head_pivot else base_head_pos
	base_body_y = body_pivot.position.y if body_pivot else base_body_y
	if eye_l:
		base_eye_scale = eye_l.scale
	_grounded_prev = motion_grounded

func set_motion(speed: float, grounded: bool, vy: float, crouch: bool = false) -> void:
	motion_speed = speed
	motion_grounded = grounded
	motion_vy = vy
	motion_crouch = crouch
	if not grounded and _grounded_prev:
		if _emote_id != "" and not _emote_loop and not preview_mode:
			cancel_emote()
	_grounded_prev = grounded
	_last_vy = vy

func land(strength: float = 1.0) -> void:
	_land_t = 1.0
	_land_energy = clampf(strength, 0.35, 1.35)
	if _emote_id != "" and not _emote_loop and not preview_mode:
		cancel_emote()

func jump() -> void:
	_jump_stretch = 1.0
	if _emote_id != "" and not _emote_loop and not preview_mode:
		cancel_emote()

func set_crouch(on: bool) -> void:
	motion_crouch = on

func play_emote(id: String, loop: bool = false) -> bool:
	if not EMOTE_DURATIONS.has(id) and id != "invite":
		return false
	_emote_id = id
	_emote_t = 0.0
	_emote_dur = float(EMOTE_DURATIONS.get(id, 1.5))
	_emote_loop = loop
	_meow_t = 0.0
	if id == "meow":
		_meow_t = 0.75
	return true

func play_meow() -> void:
	_meow_t = 0.72
	if _emote_id == "" or _emote_id == "sleepy":
		_emote_id = "meow"
		_emote_t = 0.0
		_emote_dur = 0.8
		_emote_loop = false

func play_signature() -> void:
	_signature_t = 1.25
	var eid := str(SIGNATURE_EMOTE.get(cat_id, "pose"))
	play_emote(eid, false)
	_emote_dur = 1.35

func cancel_emote() -> void:
	_emote_id = ""
	_emote_t = 0.0
	_emote_loop = false
	_spin_angle = 0.0

func clear_emote() -> void:
	cancel_emote()
	_meow_t = 0.0
	_signature_t = 0.0
	_sitting = 0.0

func is_emoting() -> bool:
	return _emote_id != ""

func current_emote() -> String:
	return _emote_id

func _process(delta: float) -> void:
	if preview_mode:
		motion_speed = 0.0
		motion_grounded = true
	_t += delta
	if _land_t > 0.0:
		_land_t = maxf(0.0, _land_t - delta / 0.30)
	if _jump_stretch > 0.0:
		_jump_stretch = maxf(0.0, _jump_stretch - delta / 0.26)
	# Emote timing
	if _emote_id != "":
		_emote_t += delta
		if not _emote_loop and _emote_t >= _emote_dur:
			_emote_id = ""
			_spin_angle = 0.0
		elif preview_mode and not _emote_loop and _emote_t >= _emote_dur:
			# Loop preview emotes gracefully in the wardrobe/studio.
			_emote_t = 0.0
	if _meow_t > 0.0:
		_meow_t = maxf(0.0, _meow_t - delta)
	if _signature_t > 0.0:
		_signature_t = maxf(0.0, _signature_t - delta)
	# Blink scheduling
	_blink_next -= delta
	if _blink_next <= 0.0 and _blink_t <= 0.0:
		_blink_t = 1.0
		_blink_next = randf_range(2.4, 5.2)
	if _blink_t > 0.0:
		_blink_t = maxf(0.0, _blink_t - delta / 0.13)
	_ear_twitch_next -= delta
	if _ear_twitch_next <= 0.0:
		_ear_twitch_t = 1.0
		_ear_twitch_next = randf_range(2.6, 6.2)
	if _ear_twitch_t > 0.0:
		_ear_twitch_t = maxf(0.0, _ear_twitch_t - delta / 0.24)
	# Crouch blend
	_crouch_blend = move_toward(_crouch_blend, 1.0 if (motion_crouch and motion_grounded and _emote_id == "") else 0.0, delta * 8.0)
	_move_input_yaw = 0.0
	_animate(delta)
	if legacy_body != null and legacy_body.has_method("sync"):
		legacy_body.sync(self, delta)

func _animate(delta: float) -> void:
	var spd := absf(motion_speed)
	var moving := spd > 0.25 and motion_grounded
	var air := not motion_grounded
	var run_amt := clampf(spd / 4.0, 0.0, 1.15)
	_run_phase += delta * (3.2 + spd * 2.15) * (1.0 if moving else 0.0)
	# --- base reset ---
	if visual:
		visual.rotation = Vector3(0, _spin_angle, 0)
		visual.position = Vector3.ZERO
	if body_pivot:
		body_pivot.position = Vector3(0, base_body_y, 0)
		body_pivot.rotation = Vector3.ZERO
		body_pivot.scale = Vector3.ONE
	if head_pivot:
		head_pivot.position = base_head_pos
		head_pivot.rotation = Vector3.ZERO
	if ear_l:
		ear_l.rotation = base_ear_l_rot
	if ear_r:
		ear_r.rotation = base_ear_r_rot
	if arm_l:
		arm_l.rotation = base_arm_l_rot
	if arm_r:
		arm_r.rotation = base_arm_r_rot
	if tail_pivot:
		tail_pivot.rotation = base_tail_rot
	if leg_l:
		leg_l.position = Vector3(-0.145, 0.27, 0.02)
		leg_l.rotation = Vector3.ZERO
		leg_l.scale = Vector3.ONE
	if leg_r:
		leg_r.position = Vector3(0.145, 0.27, 0.02)
		leg_r.rotation = Vector3.ZERO
		leg_r.scale = Vector3.ONE

	var breathe := sin(_t * 2.15) * 0.012
	var squash := 0.0
	if _land_t > 0.0:
		squash = sin(_land_t * PI) * _land_energy
	var crouch := _crouch_blend
	var sit := 0.0
	var emote_e := 0.0
	var emote_p := 0.0
	if _emote_id != "":
		emote_p = clampf(_emote_t / maxf(0.001, _emote_dur), 0.0, 1.0)
		emote_e = sin(minf(1.0, emote_p * 1.25) * PI) if not _emote_loop else 0.72 + 0.28 * sin(_emote_t * 3.0)
		if _emote_loop:
			emote_e = 0.8 + 0.2 * sin(_emote_t * 2.6)

	# --- locomotion ---
	if moving and _emote_id == "":
		var sw := sin(_run_phase)
		var bob := absf(sin(_run_phase)) * (0.030 + 0.018 * run_amt)
		body_pivot.position.y = base_body_y + bob
		body_pivot.rotation.x = -0.10 * run_amt
		body_pivot.rotation.z = sw * 0.055 * run_amt
		head_pivot.rotation.x = 0.05 * run_amt + sin(_run_phase * 2.0) * 0.025
		head_pivot.rotation.z = -sw * 0.05 * run_amt
		head_pivot.position.y = base_head_pos.y + bob * 0.45
		leg_l.rotation.x = sw * 0.72 * run_amt
		leg_r.rotation.x = -sw * 0.72 * run_amt
		leg_l.position.y = 0.27 + maxf(0.0, sw) * 0.035 * run_amt
		leg_r.position.y = 0.27 + maxf(0.0, -sw) * 0.035 * run_amt
		arm_l.rotation.x = base_arm_l_rot.x - sw * 0.52 * run_amt
		arm_r.rotation.x = base_arm_r_rot.x + sw * 0.52 * run_amt
		arm_l.rotation.z = base_arm_l_rot.z - 0.12 * run_amt
		arm_r.rotation.z = base_arm_r_rot.z + 0.12 * run_amt
		tail_pivot.rotation.y = base_tail_rot.y + sin(_run_phase * 0.9) * 0.24 * run_amt
		tail_pivot.rotation.x = base_tail_rot.x - 0.10 * run_amt
		ear_l.rotation.x = base_ear_l_rot.x + sin(_run_phase * 2.0) * 0.07
		ear_r.rotation.x = base_ear_r_rot.x - sin(_run_phase * 2.0) * 0.07
	else:
		# IDLE / air baseline, breathing + gentle life
		if not air:
			body_pivot.scale = Vector3(1.0 + breathe, 1.0 - breathe * 0.7, 1.0 + breathe)
			body_pivot.position.y = base_body_y + sin(_t * 2.15 + 0.4) * 0.006
			body_pivot.rotation.z = sin(_t * 0.8) * 0.02
			head_pivot.rotation.x = sin(_t * 1.35 + 0.5) * 0.045 + 0.02
			head_pivot.rotation.z = sin(_t * 0.95) * 0.065
			head_pivot.rotation.y = sin(_t * 0.62) * 0.11
			head_pivot.position.y = base_head_pos.y + sin(_t * 2.15 + 0.6) * 0.004
			arm_l.rotation.x = base_arm_l_rot.x + sin(_t * 2.0) * 0.055
			arm_r.rotation.x = base_arm_r_rot.x + sin(_t * 2.0 + 0.8) * 0.055
			tail_pivot.rotation.y = base_tail_rot.y + sin(_t * 1.7) * 0.26
			tail_pivot.rotation.x = base_tail_rot.x + sin(_t * 1.25 + 0.4) * 0.10
			ear_l.rotation.z = base_ear_l_rot.z + sin(_t * 1.1) * 0.035
			ear_r.rotation.z = base_ear_r_rot.z - sin(_t * 1.1 + 0.4) * 0.035
		# Air poses
		if air:
			var rise := clampf(motion_vy / 7.0, -1.0, 1.0)
			if motion_vy > 0.0:
				body_pivot.scale = Vector3(0.93, 1.09, 0.96)
				body_pivot.rotation.x = -0.12
				leg_l.rotation.x = -0.65
				leg_r.rotation.x = -0.45
				leg_l.position.y = 0.30
				leg_r.position.y = 0.30
				arm_l.rotation.x = base_arm_l_rot.x - 1.25
				arm_r.rotation.x = base_arm_r_rot.x - 1.25
				arm_l.rotation.z = base_arm_l_rot.z - 0.45
				arm_r.rotation.z = base_arm_r_rot.z + 0.45
				tail_pivot.rotation.x = base_tail_rot.x - 0.35
				ear_l.rotation.x = base_ear_l_rot.x + 0.18
				ear_r.rotation.x = base_ear_r_rot.x + 0.18
				head_pivot.rotation.x = 0.12
			else:
				body_pivot.scale = Vector3(1.06, 0.96, 1.04)
				body_pivot.rotation.x = 0.08
				leg_l.rotation.x = -0.35
				leg_r.rotation.x = 0.25
				leg_l.position.y = 0.29
				leg_r.position.y = 0.29
				arm_l.rotation.x = base_arm_l_rot.x - 0.9
				arm_r.rotation.x = base_arm_r_rot.x - 0.9
				arm_l.rotation.z = base_arm_l_rot.z - 0.8
				arm_r.rotation.z = base_arm_r_rot.z + 0.8
				tail_pivot.rotation.x = base_tail_rot.x - 0.55
				ear_l.rotation.x = base_ear_l_rot.x - 0.12
				ear_r.rotation.x = base_ear_r_rot.x - 0.12
				head_pivot.rotation.x = -0.10
			# add a little rise influence
			body_pivot.position.y += 0.02 * rise

	# --- landing squash ---
	if squash > 0.0:
		body_pivot.scale = Vector3(1.0 + 0.14 * squash, 1.0 - 0.24 * squash, 1.0 + 0.14 * squash)
		body_pivot.position.y = base_body_y - 0.075 * squash
		head_pivot.position.y = base_head_pos.y - 0.055 * squash
		head_pivot.rotation.x += 0.12 * squash
		leg_l.position.x -= 0.025 * squash
		leg_r.position.x += 0.025 * squash
		arm_l.rotation.z -= 0.35 * squash
		arm_r.rotation.z += 0.35 * squash
		tail_pivot.rotation.x -= 0.22 * squash

	# --- crouch / ledge guard ---
	if crouch > 0.001:
		body_pivot.scale.y *= 1.0 - 0.27 * crouch
		body_pivot.position.y -= 0.105 * crouch
		body_pivot.rotation.x += 0.08 * crouch
		head_pivot.position.y -= 0.055 * crouch
		head_pivot.rotation.x += 0.14 * crouch
		leg_l.position.x -= 0.035 * crouch
		leg_r.position.x += 0.035 * crouch
		arm_l.rotation.x = lerpf(arm_l.rotation.x, base_arm_l_rot.x - 0.55, crouch)
		arm_r.rotation.x = lerpf(arm_r.rotation.x, base_arm_r_rot.x - 0.55, crouch)
		ear_l.rotation.x = base_ear_l_rot.x - 0.22 * crouch
		ear_r.rotation.x = base_ear_r_rot.x - 0.22 * crouch
		tail_pivot.rotation.x = base_tail_rot.x - 0.25 * crouch

	# --- emotes ---
	if _emote_id != "" and not _emote_loop and not preview_mode and ((moving and spd > 0.55) or air):
		cancel_emote()
		emote_e = 0.0
		emote_p = 0.0
	if _emote_id != "":
		_apply_emote(_emote_id, emote_e, emote_p, delta)

	# --- meow face / mouth ---
	var mouth_amt := 0.0
	if _meow_t > 0.0:
		mouth_amt = sin(clampf(1.0 - _meow_t / 0.72, 0.0, 1.0) * PI)
	if _emote_id == "meow":
		mouth_amt = maxf(mouth_amt, emote_e)
	if mouth_open:
		mouth_open.visible = mouth_amt > 0.06
		mouth_open.scale = Vector3(0.6 + 0.55 * mouth_amt, 0.35 + 0.85 * mouth_amt, 1.0)
		mouth_open.position.y = 0.584 - 0.012 * mouth_amt
	if mouth_closed:
		mouth_closed.visible = mouth_amt <= 0.06

	# --- eyes / blink / expression ---
	var blink_scale := 1.0
	if _blink_t > 0.0:
		blink_scale = 0.12 + 0.88 * absf(_blink_t * 2.0 - 1.0)
	if _emote_id == "sleepy":
		blink_scale = minf(blink_scale, 0.18)
	if _emote_id == "cheer" or _emote_id == "clap":
		blink_scale = minf(blink_scale, 0.55)
	if eye_style == "sleepy" and _emote_id != "meow":
		blink_scale *= 0.68
	if eye_l:
		eye_l.scale = Vector3(base_eye_scale.x, base_eye_scale.y * blink_scale, base_eye_scale.z)
	if eye_r:
		eye_r.scale = Vector3(base_eye_scale.x, base_eye_scale.y * blink_scale, base_eye_scale.z)

	# --- ear twitch ---
	if _ear_twitch_t > 0.0 and _emote_id == "":
		var tw := sin(_ear_twitch_t * PI) * 0.20
		if ear_l:
			ear_l.rotation.z += tw
		if ear_r:
			ear_r.rotation.z -= tw * 0.6

	# --- signature shimmer / bounce ---
	if _signature_t > 0.0 and _emote_id == "":
		body_pivot.position.y += sin(_t * 14.0) * 0.015

func _apply_emote(id: String, e: float, p: float, _delta: float) -> void:
	match id:
		"wave":
			arm_r.rotation.z = base_arm_r_rot.z + 1.65 * e
			arm_r.rotation.x = base_arm_r_rot.x - 0.35 * e
			arm_r.rotation.y = sin(_emote_t * 12.0) * 0.35 * e
			head_pivot.rotation.z = -0.18 * e
			head_pivot.rotation.x = 0.08 * e
			tail_pivot.rotation.y += 0.3 * e
		"spin":
			_spin_angle = TAU * clampf(p * 1.02, 0.0, 1.0)
			if p > 0.05 and p < 0.95:
				body_pivot.position.y += 0.10 * sin(p * PI)
				arm_l.rotation.z -= 0.9 * e
				arm_r.rotation.z += 0.9 * e
				tail_pivot.rotation.x -= 0.4 * e
		"sit":
			body_pivot.position.y = base_body_y - 0.13 * e
			body_pivot.rotation.x = 0.16 * e
			body_pivot.scale.y *= 1.0 - 0.10 * e
			leg_l.rotation.x = -1.05 * e
			leg_r.rotation.x = -1.05 * e
			leg_l.position.z = 0.02 + 0.09 * e
			leg_r.position.z = 0.02 + 0.09 * e
			arm_l.rotation.x = base_arm_l_rot.x - 0.35 * e
			arm_r.rotation.x = base_arm_r_rot.x - 0.35 * e
			head_pivot.rotation.z = sin(_t * 1.4) * 0.09 * e
			tail_pivot.rotation.x += 0.35 * e
			tail_pivot.rotation.z = 0.35 * e
		"clap":
			arm_l.rotation.x = base_arm_l_rot.x - 1.15 * e
			arm_r.rotation.x = base_arm_r_rot.x - 1.15 * e
			arm_l.rotation.z = base_arm_l_rot.z + 0.35 * e + sin(_emote_t * 15.0) * 0.28 * e
			arm_r.rotation.z = base_arm_r_rot.z - 0.35 * e - sin(_emote_t * 15.0) * 0.28 * e
			head_pivot.rotation.x = 0.10 * e + sin(_emote_t * 15.0) * 0.04 * e
			body_pivot.position.y += absf(sin(_emote_t * 15.0)) * 0.018 * e
			ear_l.rotation.z += 0.12 * e
			ear_r.rotation.z -= 0.12 * e
		"keys":
			arm_l.rotation.x = base_arm_l_rot.x - 1.25 * e
			arm_r.rotation.x = base_arm_r_rot.x - 1.25 * e
			arm_l.rotation.z = base_arm_l_rot.z + 0.15 * e + sin(_emote_t * 12.0) * 0.22 * e
			arm_r.rotation.z = base_arm_r_rot.z - 0.15 * e - sin(_emote_t * 12.0 + 1.2) * 0.22 * e
			head_pivot.rotation.x = 0.16 * e + sin(_emote_t * 6.0) * 0.05 * e
			head_pivot.rotation.z = sin(_emote_t * 3.0) * 0.10 * e
			tail_pivot.rotation.y += sin(_emote_t * 6.0) * 0.3 * e
			body_pivot.position.y += absf(sin(_emote_t * 6.0)) * 0.015 * e
		"pose":
			arm_r.rotation.z = base_arm_r_rot.z + 1.9 * e
			arm_r.rotation.x = base_arm_r_rot.x - 0.25 * e
			arm_l.rotation.z = base_arm_l_rot.z - 0.55 * e
			head_pivot.rotation.z = 0.16 * e
			head_pivot.rotation.x = -0.06 * e
			body_pivot.rotation.z = 0.07 * e
			tail_pivot.rotation.z = 0.35 * e
			head_pivot.position.y = base_head_pos.y + 0.01 * e
		"stretch":
			body_pivot.scale = Vector3(0.94, 1.16, 0.95) * Vector3(1, 1, 1)
			body_pivot.position.y = base_body_y + 0.05 * e
			arm_l.rotation.x = base_arm_l_rot.x - 1.75 * e
			arm_r.rotation.x = base_arm_r_rot.x - 1.75 * e
			arm_l.rotation.z = base_arm_l_rot.z - 0.35 * e
			arm_r.rotation.z = base_arm_r_rot.z + 0.35 * e
			head_pivot.rotation.x = -0.24 * e
			tail_pivot.rotation.x = base_tail_rot.x - 0.75 * e
			ear_l.rotation.x = base_ear_l_rot.x - 0.15 * e
			ear_r.rotation.x = base_ear_r_rot.x - 0.15 * e
		"bow":
			body_pivot.rotation.x = 0.62 * e
			body_pivot.position.y = base_body_y - 0.045 * e
			head_pivot.rotation.x = 0.35 * e
			arm_l.rotation.x = base_arm_l_rot.x - 0.45 * e
			arm_r.rotation.x = base_arm_r_rot.x - 0.45 * e
			arm_l.rotation.z = base_arm_l_rot.z - 0.45 * e
			arm_r.rotation.z = base_arm_r_rot.z + 0.45 * e
			tail_pivot.rotation.x = base_tail_rot.x - 0.35 * e
		"cheer":
			arm_l.rotation.z = base_arm_l_rot.z - 1.95 * e
			arm_r.rotation.z = base_arm_r_rot.z + 1.95 * e
			arm_l.rotation.x = base_arm_l_rot.x - 0.35 * e
			arm_r.rotation.x = base_arm_r_rot.x - 0.35 * e
			body_pivot.position.y = base_body_y + absf(sin(_emote_t * 9.0)) * 0.09 * e
			head_pivot.rotation.x = -0.14 * e
			ear_l.rotation.z += 0.15 * e
			ear_r.rotation.z -= 0.15 * e
			tail_pivot.rotation.x = base_tail_rot.x - 0.55 * e
			tail_pivot.rotation.y += sin(_emote_t * 9.0) * 0.35 * e
		"groom":
			head_pivot.rotation.x = 0.32 * e
			head_pivot.rotation.z = -0.26 * e
			arm_r.rotation.x = base_arm_r_rot.x - 1.5 * e
			arm_r.rotation.z = base_arm_r_rot.z - 0.55 * e + sin(_emote_t * 10.0) * 0.18 * e
			arm_l.rotation.x = base_arm_l_rot.x - 0.35 * e
			body_pivot.rotation.z = -0.06 * e
			tail_pivot.rotation.y += sin(_emote_t * 4.0) * 0.22 * e
			tail_pivot.rotation.x = base_tail_rot.x + 0.2 * e
		"sleepy":
			body_pivot.position.y = base_body_y - 0.12 * e
			body_pivot.rotation.x = 0.16 * e
			body_pivot.scale.y *= 1.0 - 0.09 * e
			leg_l.rotation.x = -1.0 * e
			leg_r.rotation.x = -1.0 * e
			arm_l.rotation.x = base_arm_l_rot.x - 0.4 * e
			arm_r.rotation.x = base_arm_r_rot.x - 0.4 * e
			head_pivot.rotation.x = 0.24 * e + sin(_emote_t * 2.0) * 0.06 * e
			head_pivot.rotation.z = 0.14 * e
			ear_l.rotation.x = base_ear_l_rot.x - 0.26 * e
			ear_r.rotation.x = base_ear_r_rot.x - 0.26 * e
			tail_pivot.rotation.x += 0.32 * e
			tail_pivot.rotation.z = 0.38 * e
		"meow":
			head_pivot.rotation.x = -0.18 * e
			head_pivot.position.y = base_head_pos.y + 0.012 * e
			ear_l.rotation.x = base_ear_l_rot.x - 0.12 * e
			ear_r.rotation.x = base_ear_r_rot.x - 0.12 * e
			arm_l.rotation.x = base_arm_l_rot.x - 0.2 * e
			arm_r.rotation.x = base_arm_r_rot.x - 0.2 * e
			tail_pivot.rotation.y += sin(_emote_t * 8.0) * 0.25 * e
		"invite":
			arm_l.rotation.x = base_arm_l_rot.x - 0.75 * e
			arm_r.rotation.x = base_arm_r_rot.x - 0.75 * e
			arm_l.rotation.z = base_arm_l_rot.z - 0.75 * e
			arm_r.rotation.z = base_arm_r_rot.z + 0.75 * e
			head_pivot.rotation.z = 0.14 * e
			head_pivot.rotation.x = 0.08 * e
			body_pivot.rotation.x = -0.06 * e
			tail_pivot.rotation.y += sin(_emote_t * 7.0) * 0.3 * e
		"scuba":
			# Procedural fallback (Boiler Cat only — legacy cats use KittenBody._pose_scuba):
			# nose-plug paw + waving paw + knee bounce/sway, 2.4 s seamless loop.
			var sp_p := fposmod(_emote_t, 2.4) / 2.4 * TAU
			var sp_open := 0.5 - 0.5 * cos(sp_p * 2.0)
			var sp_wave := sin(sp_p * 4.0)
			body_pivot.position.y = base_body_y - 0.022 * sp_open
			body_pivot.rotation.z = 0.09 * sin(sp_p)
			body_pivot.rotation.x = 0.05 + 0.03 * cos(sp_p * 2.0)
			head_pivot.rotation.z = -0.15 * sin(sp_p)
			head_pivot.rotation.x = 0.12 - 0.08 * cos(sp_p * 2.0)
			head_pivot.rotation.y = 0.12 * sin(sp_p)
			# arm_r (+x) plugs the nose; arm_l (-x) waves in front of the face
			arm_r.rotation = Vector3(-1.95, 0.35, 0.35)
			arm_r.position = Vector3(0.205 - 0.035, 0.28 + 0.055 - 0.01 * sp_open, -0.055 - 0.11)
			arm_l.rotation = Vector3(-1.6, 0.35 + 0.35 * sp_wave, -0.55 - 0.28 * sp_wave)
			arm_l.position = Vector3(-0.205 + 0.025 + 0.015 * sp_wave, 0.28 + 0.07, -0.055 - 0.065)
			leg_l.position.x = -0.145 - 0.045 * sp_open
			leg_r.position.x = 0.145 + 0.045 * sp_open
			leg_l.rotation.x = -0.16 * sp_open
			leg_r.rotation.x = -0.16 * sp_open
			tail_pivot.rotation.y += 0.35 * sin(sp_p * 2.0 + 0.5)
			ear_l.rotation.z += 0.08 * sin(sp_p * 2.0)
			ear_r.rotation.z -= 0.08 * sin(sp_p * 2.0)
