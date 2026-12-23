class_name SafePad
extends StaticBody3D
## Diegetic cozy pad / checkpoint: porcelain plinth, original black paw-summon emblem,
## neon ring + glow, optional paw-knocker lounge door (mid pads), exit portal arch.
## Collision top is at local y=0 and matches the visible rounded plinth.

const PAD_HEIGHT := 0.55

var kind := "start"
var theme: Dictionary = {}
var pad_size := Vector2(2.6, 1.8)
var has_lounge := false
var lounge_id := ""
var lounge_name := ""
var finale := false
var ring: MeshInstance3D
var ring_mat: StandardMaterial3D
var door_node: Node3D
var door_local := Vector3.ZERO
var portal_node: Node3D
var portal_mat: StandardMaterial3D
var glow_light: OmniLight3D
var _t := 0.0
var _pulse := 0.0
var _base_ring_scale := Vector3.ONE
var _pulse_mat: StandardMaterial3D
var _label_lounge: Label3D

func setup(p_kind: String, p_theme: Dictionary, p_size: Vector2, opts: Dictionary = {}) -> void:
	kind = p_kind
	theme = p_theme
	pad_size = p_size
	has_lounge = bool(opts.get("lounge", false))
	lounge_id = str(opts.get("lounge_id", ""))
	lounge_name = str(opts.get("lounge_name", ""))
	finale = bool(opts.get("finale", false))
	name = "SafePad_" + kind
	collision_layer = 1
	collision_mask = 0
	set_meta("is_safepad", true)
	set_meta("pad_kind", kind)
	set_meta("pad_node", self)
	_build()
	set_process(true)

func _mat(color: Color, kind_: String = "porcelain") -> StandardMaterial3D:
	match kind_:
		"porcelain":
			return MeshKit.mat(color, {"roughness": 0.52, "specular": 0.46, "clearcoat": 0.22, "clearcoat_roughness": 0.35, "rim": 0.22, "rim_tint": 0.4})
		"trim":
			return MeshKit.mat(color, {"roughness": 0.55, "specular": 0.45, "rim": 0.2})
		"glow":
			return MeshKit.mat(color, {"emission": color, "emission_energy": 1.8, "roughness": 0.35, "specular": 0.5, "rim": 0.2})
		_:
			return MeshKit.mat(color, {"roughness": 0.6})

func _build() -> void:
	var accent := Color(str(theme.get("accent", "#D94A3B")))
	var glow := Color(str(theme.get("glow", "#FFF3C4")))
	var trim := Color(str(theme.get("trim", "#FFEBC6")))
	var cream := Color(str(theme.get("cream", "#FFF6E4")))
	var dark := Color(str(theme.get("dark", "#4A2A22")))
	var wall_b := Color(str(theme.get("wall_b", "#EFBD8C")))
	var wall_a := Color(str(theme.get("wall_a", "#F6D6A4")))
	var neck := Color("#35FF74") if kind == "mid" else accent
	if kind == "exit":
		neck = Color("#FFE066") if not finale else Color("#FF7A3A")
	# --- collider: top exactly at local y=0 ---
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(pad_size.x, PAD_HEIGHT, pad_size.y)
	cs.shape = box
	cs.position = Vector3(0, -PAD_HEIGHT * 0.5, 0)
	add_child(cs)
	# --- visible plinth (rounded, chunky, top slightly inset below collision top) ---
	var m_plinth := _mat(trim.lerp(wall_a, 0.45).lerp(wall_b, 0.12), "porcelain")
	MeshKit.soft_box(self, Vector3(0, -PAD_HEIGHT * 0.5 - 0.005, 0), Vector3(pad_size.x, PAD_HEIGHT, pad_size.y), m_plinth, 0.3, Vector3.ZERO, 28, 14)
	# coloured skirt band
	var m_trim := _mat(trim, "trim")
	MeshKit.soft_box(self, Vector3(0, -PAD_HEIGHT + 0.09, 0), Vector3(pad_size.x + 0.06, 0.19, pad_size.y + 0.06), _mat(wall_b.lerp(accent, 0.25), "trim"), 0.32, Vector3.ZERO, 28, 10)
	# inset top panel (porcelain/cream, subtle checker hint)
	var top_col := trim.lerp(wall_a, 0.32) if kind != "exit" else Color("#FFE4B0")
	MeshKit.soft_box(self, Vector3(0, -0.022, 0), Vector3(pad_size.x - 0.22, 0.055, pad_size.y - 0.22), _mat(top_col, "porcelain"), 0.4, Vector3.ZERO, 28, 10)
	# painted accent rim around the top edge (reads as a toy pad, not a white slab)
	var rim := MeshKit.torus(self, Vector3(0, -0.035, 0), 0.9, 1.0, _mat(accent, "trim"), Vector3.ZERO, false)
	rim.scale = Vector3(pad_size.x * 0.5, 0.45, pad_size.y * 0.5)
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# corner studs + tiny stars (shape + colour redundant with ring)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var stud := MeshKit.sphere(self, Vector3((pad_size.x * 0.5 - 0.26) * sx, 0.012, (pad_size.y * 0.5 - 0.26) * sz), Vector3(0.07, 0.045, 0.07), _mat(glow.lerp(neck, 0.4), "glow"), Vector3.ZERO, false, 16)
			stud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# --- neon rounded ring (torus + inner accent) ---
	ring_mat = _mat(neck, "glow")
	ring_mat.emission_energy_multiplier = 1.35
	ring = MeshKit.torus(self, Vector3(0, 0.015, 0), 0.52, 0.62, ring_mat, Vector3.ZERO, false)
	ring.scale = Vector3(1.0, 0.32, 1.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_base_ring_scale = ring.scale
	# secondary inner ring (shape redundancy)
	var inner := MeshKit.torus(self, Vector3(0, 0.012, 0), 0.42, 0.455, _mat(cream, "porcelain"), Vector3.ZERO, false)
	inner.scale = Vector3(1.0, 0.25, 1.0)
	inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# --- original black paw-summon emblem ---
	var offset := Vector3.ZERO
	if has_lounge:
		offset = Vector3(pad_size.x * 0.17, 0, 0.06)
	var paw_mat := MeshKit.mat(dark, {"roughness": 0.42, "specular": 0.4})
	MeshKit.paw(self, Vector3(offset.x, 0.006, offset.z), 0.52, paw_mat)
	# little glow halo around paw
	var halo := MeshKit.torus(self, Vector3(offset.x, 0.008, offset.z), 0.34, 0.39, _mat(neck.lerp(cream, 0.35), "glow"), Vector3.ZERO, false)
	halo.scale = Vector3(1.0, 0.16, 1.0)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# --- emitted pad light ---
	glow_light = OmniLight3D.new()
	glow_light.light_color = neck.lerp(Color.WHITE, 0.35)
	glow_light.light_energy = 0.65 if kind != "exit" else 1.0
	glow_light.omni_range = 3.4
	glow_light.omni_attenuation = 1.4
	glow_light.position = Vector3(0, 0.9, 0.2)
	glow_light.shadow_enabled = false
	add_child(glow_light)
	# --- kind-specific dressing ---
	if kind == "mid":
		# Diegetic checkpoint sign: a mid pad is a saved spawn, not just decoration.
		_build_checkpoint_sign()
	if has_lounge and kind == "mid":
		_build_lounge_door()
	if kind == "exit":
		_build_exit_portal()
	if kind == "start":
		# tiny welcome arrows on the top, cream + accent
		for k in 2:
			var arrow := MeshKit.soft_box(self, Vector3(0, 0.01, 0.48) + Vector3(0, 0, -0.18 * k), Vector3(0.36, 0.03, 0.11), _mat(neck.lerp(cream, 0.25), "glow"), 0.5, Vector3(0, 0.0, 0.0), 12, 6, false)
			arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _build_lounge_door() -> void:
	door_node = Node3D.new()
	door_node.name = "LoungeDoor"
	var accent := Color(str(theme.get("accent", "#D94A3B")))
	var trim := Color(str(theme.get("trim", "#FFEBC6")))
	var wall_b := Color(str(theme.get("wall_b", "#EFBD8C")))
	var cream := Color(str(theme.get("cream", "#FFF6E4")))
	var dark := Color(str(theme.get("dark", "#4A2A22")))
	door_local = Vector3(-pad_size.x * 0.34, 0.0, -pad_size.y * 0.18)
	door_node.position = door_local
	add_child(door_node)
	var d := door_node
	# frame: chunky rounded arch (soft capsule-like outer + inner panel)
	var m_frame := MeshKit.painted_wood(wall_b.lerp(accent, 0.35), {"roughness": 0.5})
	var m_door := MeshKit.painted_wood(accent.lerp(cream, 0.35), {"roughness": 0.46})
	var m_door_d := MeshKit.painted_wood(accent.lerp(dark, 0.22), {"roughness": 0.5})
	# two frame posts + arched top (torus segment replaced by rounded block + ring)
	MeshKit.soft_box(d, Vector3(-0.37, 0.78, 0), Vector3(0.20, 1.56, 0.20), m_frame, 0.45, Vector3.ZERO, 16, 10)
	MeshKit.soft_box(d, Vector3(0.37, 0.78, 0), Vector3(0.20, 1.56, 0.20), m_frame, 0.45, Vector3.ZERO, 16, 10)
	MeshKit.torus(d, Vector3(0, 1.56, 0), 0.27, 0.48, m_frame, Vector3(PI * 0.5, 0, 0), true)
	# door slab with rounded top
	MeshKit.soft_box(d, Vector3(0, 0.68, 0.045), Vector3(0.66, 1.38, 0.13), m_door, 0.5, Vector3.ZERO, 20, 12)
	MeshKit.soft_box(d, Vector3(0, 0.68, 0.115), Vector3(0.48, 1.12, 0.03), m_door_d, 0.5, Vector3.ZERO, 16, 10, false)
	# little glowing porthole
	var m_pane := MeshKit.mat(Color("#FFE9B8"), {"emission": Color("#FFD98A"), "emission_energy": 1.4, "roughness": 0.25, "specular": 0.6})
	MeshKit.torus(d, Vector3(0, 1.06, 0.135), 0.12, 0.18, MeshKit.mat(Color("#C89A58"), {"roughness": 0.35, "metallic": 0.5}), Vector3(PI * 0.5, 0, 0), false)
	MeshKit.cylinder(d, Vector3(0, 1.06, 0.128), 0.125, 0.035, m_pane, Vector3(PI * 0.5, 0, 0), 0.125, 20, false)
	# paw knocker (black emblem, vertical, facing +Z)
	MeshKit.paw(d, Vector3(0, 0.62, 0.145), 0.40, MeshKit.mat(dark, {"roughness": 0.38, "specular": 0.45}), Vector3(PI * 0.5, 0, 0))
	# brass knob + hinges
	MeshKit.sphere(d, Vector3(0.25, 0.64, 0.15), Vector3(0.045, 0.045, 0.04), MeshKit.mat(Color("#E8B65A"), {"roughness": 0.25, "metallic": 0.8}), Vector3.ZERO, false, 14)
	for hy in [0.42, 1.0]:
		MeshKit.soft_box(d, Vector3(-0.39, hy, 0.1), Vector3(0.12, 0.11, 0.07), MeshKit.mat(Color("#E8B65A"), {"roughness": 0.28, "metallic": 0.8}), 0.4, Vector3.ZERO, 12, 6, false)
	# warm threshold light
	var door_light := OmniLight3D.new()
	door_light.light_color = Color("#FFD58A")
	door_light.light_energy = 0.9
	door_light.omni_range = 2.4
	door_light.position = Vector3(0, 1.0, 0.45)
	door_light.shadow_enabled = false
	d.add_child(door_light)
	# little step mat
	MeshKit.soft_box(d, Vector3(0, -0.02, 0.30), Vector3(0.86, 0.07, 0.38), MeshKit.mat(accent.lerp(cream, 0.45), {"roughness": 0.85}), 0.35, Vector3.ZERO, 16, 6, false)

func _build_exit_portal() -> void:
	portal_node = Node3D.new()
	portal_node.name = "ExitPortal"
	portal_node.position = Vector3(0, 0, -pad_size.y * 0.36)
	add_child(portal_node)
	var p := portal_node
	var accent := Color(str(theme.get("accent", "#D94A3B")))
	var glow := Color(str(theme.get("glow", "#FFF3C4")))
	var trim := Color(str(theme.get("trim", "#FFEBC6")))
	var wall_b := Color(str(theme.get("wall_b", "#EFBD8C")))
	var cream := Color(str(theme.get("cream", "#FFF6E4")))
	var dark := Color(str(theme.get("dark", "#4A2A22")))
	var m_frame: StandardMaterial3D
	var m_glow: StandardMaterial3D
	if finale:
		m_frame = MeshKit.mat(Color("#3A3348"), {"roughness": 0.34, "metallic": 0.7, "specular": 0.7})
		m_glow = MeshKit.mat(Color("#FF8A3A"), {"emission": Color("#FF7A2E"), "emission_energy": 2.2, "roughness": 0.4})
		# rivets on furnace door frame
		for r in 6:
			var a := PI + PI * float(r) / 5.0
			MeshKit.sphere(p, Vector3(cos(a) * 0.86, 1.72 + sin(a) * 0.86, 0.12), Vector3(0.055, 0.055, 0.045), MeshKit.mat(Color("#D99A4A"), {"roughness": 0.28, "metallic": 0.8}), Vector3.ZERO, false, 12)
	else:
		m_frame = MeshKit.painted_wood(wall_b.lerp(accent, 0.42), {"roughness": 0.48})
		m_glow = MeshKit.mat(glow.lerp(accent, 0.35), {"emission": glow.lerp(accent, 0.3), "emission_energy": 1.5, "roughness": 0.35})
	# posts
	for sx in [-1, 1]:
		MeshKit.soft_box(p, Vector3(0.82 * sx, 0.86, 0), Vector3(0.26, 1.72, 0.28), m_frame, 0.42, Vector3.ZERO, 20, 12)
	# arch ring (full torus; lower part sits behind pad)
	MeshKit.torus(p, Vector3(0, 1.72, 0), 0.62, 0.88, m_frame, Vector3(PI * 0.5, 0, 0), true)
	# glowing portal disc with concentric portal rings (shape+colour read)
	portal_mat = m_glow
	MeshKit.cylinder(p, Vector3(0, 1.55, -0.02), 0.64, 0.06, portal_mat, Vector3(PI * 0.5, 0, 0), 0.64, 36, false)
	var swirl := MeshKit.torus(p, Vector3(0, 1.55, 0.04), 0.24, 0.34, MeshKit.mat(cream, {"emission": cream, "emission_energy": 0.8, "roughness": 0.5}), Vector3(PI * 0.5, 0, 0), false)
	swirl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# paw emblem in the portal
	MeshKit.paw(p, Vector3(0, 1.55, 0.07), 0.66, MeshKit.mat(dark if not finale else Color("#3A1A10"), {"roughness": 0.45}), Vector3(PI * 0.5, 0, 0))
	# step / threshold
	MeshKit.soft_box(p, Vector3(0, 0.06, 0.45), Vector3(2.1, 0.12, 0.5), m_frame, 0.35, Vector3.ZERO, 20, 8, false)
	# portal light
	var pl := OmniLight3D.new()
	pl.light_color = Color("#FFB45C") if finale else glow.lerp(accent, 0.2)
	pl.light_energy = 1.35
	pl.omni_range = 4.2
	pl.position = Vector3(0, 1.5, 0.7)
	pl.shadow_enabled = false
	p.add_child(pl)

func _build_checkpoint_sign() -> void:
	# Small cream plaque on a post at the back-right corner of every mid pad:
	# reads "CHECKPOINT" from the chase camera and explains why the pad glows green.
	var accent := Color(str(theme.get("accent", "#D94A3B")))
	var cream := Color(str(theme.get("cream", "#FFF6E4")))
	var dark := Color(str(theme.get("dark", "#4A2A22")))
	var wall_b := Color(str(theme.get("wall_b", "#EFBD8C")))
	var sx := pad_size.x * 0.31
	var sz := -pad_size.y * 0.30
	var m_post := _mat(wall_b.lerp(accent, 0.28), "trim")
	MeshKit.cylinder(self, Vector3(sx, 0.24, sz), 0.036, 0.48, m_post, Vector3.ZERO, 0.036, 12)
	MeshKit.soft_box(self, Vector3(sx, 0.52, sz), Vector3(0.74, 0.27, 0.075), _mat(cream, "porcelain"), 0.42, Vector3.ZERO, 16, 8)
	MeshKit.soft_box(self, Vector3(sx, 0.52, sz + 0.041), Vector3(0.64, 0.19, 0.03), _mat(accent.lerp(cream, 0.28), "trim"), 0.42, Vector3.ZERO, 16, 8, false)
	MeshKit.label(self, "CHECKPOINT", Vector3(sx, 0.52, sz + 0.062), 0.102, dark, Vector3.ZERO, 0, cream, true, true)
	# tiny checkpoint studs either side of the plaque (shape + colour redundant)
	for s in [-1.0, 1.0]:
		var stud := MeshKit.sphere(self, Vector3(sx + 0.34 * s, 0.52, sz + 0.045), Vector3(0.035, 0.035, 0.03), _mat(Color("#35FF74") if kind == "mid" else accent, "glow"), Vector3.ZERO, false, 12)
		stud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func door_world_pos() -> Vector3:
	if not has_lounge or door_node == null:
		return Vector3.ZERO
	return door_node.to_global(Vector3(0, 0.75, 0.25))

func portal_world_pos() -> Vector3:
	if portal_node == null:
		return Vector3.ZERO
	return portal_node.to_global(Vector3(0, 1.2, 0.2))

func pulse(strength: float = 1.0) -> void:
	_pulse = 1.0
	if ring_mat:
		var tw := create_tween()
		if not Settings.is_reduced_motion():
			tw.tween_property(ring, "scale", Vector3(1.12, 0.42, 1.12), 0.12).set_trans(Tween.TRANS_SINE)
			tw.tween_property(ring, "scale", _base_ring_scale, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(ring_mat, "emission_energy_multiplier", 3.2 * strength, 0.1)
		tw.tween_property(ring_mat, "emission_energy_multiplier", 1.35, 0.6)

func _process(delta: float) -> void:
	_t += delta
	if ring_mat and not Settings.is_reduced_motion():
		var pulse_v := 0.12 * sin(_t * 2.2)
		ring_mat.emission_energy_multiplier = 1.35 + pulse_v + _pulse * 1.3
	if glow_light and not Settings.is_reduced_effects():
		glow_light.light_energy = (0.65 if kind != "exit" else 1.0) + 0.08 * sin(_t * 2.0 + 1.0)
	if _pulse > 0.0:
		_pulse = maxf(0.0, _pulse - delta * 1.6)
