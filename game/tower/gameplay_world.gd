class_name GameplayWorld
extends Node3D
## Endless auto-streaming tower climb (fourth pass). ONE continuous world per run:
## a vertical tower of 6.5 m themed bands; each logical section is a perimeter ring
## of 12 bigger landings (11 props + 1 mid cosy pad) hugging the room edges, plus
## its start pad (which is the previous section's boundary pad). Landings stream in
## a small horizon ahead of the cat and are freed once below the rising lava; there
## is NO per-section hand-off, teleport, rebuild or loading pause. Crossing a
## boundary lands the cat on the next section's start pad in the same world and
## emits `section_advanced`; the world itself books Game.on_safepad("exit"/"mid"),
## Save checkpoints, Game.loop_bonus(), Game.set_section() and the lava/checkpoint.

signal section_advanced(prev_idx: int, next_idx: int, theme_id: String, wrapped: bool)
signal exit_reached(section_idx: int, finale: bool)   ## legacy, never emitted in product
signal lounge_requested(lounge_id: String)
signal emote_wheel_requested()
signal prompt_changed(text: String)
signal respawned(pad: String, reason: String)
signal chase_warning_changed(warn: bool)
signal contact_logged(entry: Dictionary)
signal photo_requested()
signal toast_requested(text: String, kind: String)

const STEPS := 13                 # start pad + 12 landings (11 props + mid) per section
const BAND_H := 6.5
const START_TOP_Y := 0.55
const STEP_RISE := 0.50
const MID_IDX := 6
const SPAWN_AHEAD := 6            # landings spawned ahead of the cat (top end never visible)
const CLEANUP_EVERY := 12         # frames between cleanup sweeps
const LAVA_START_GAP := 3.2       # start/respawn gap: no lava warning in the first ~4 s while idle
const LAVA_TRACK_GAP := 4.4       # lava never lags further than this below the cat
const CHASE_RISE := 0.26
const CHASE_RISE_FINALE := 0.30
const LOUNGE_INTERACT_DIST := 1.95

var section_idx := 0              # current logical section (0..31)
var section_ordinal := 0          # absolute section ordinal since run start (grows with loops)
var mode := "chase"
var start_pad_name := "start"
var precollected: Array = []
var section: Dictionary = {}
var layout: Dictionary = {}
var theme: Dictionary = {}
var shaft: Node3D
var props_root: Node3D
var pads_root: Node3D
var coins_root: Node3D
var props_by_slot: Dictionary = {}
var start_pad: SafePad
var mid_pad: SafePad
var exit_pad: SafePad
var player: PlayerController
var camera: ChaseCamera
var lava_plane: MeshInstance3D
var lava_light: OmniLight3D
var lava_mat: ShaderMaterial
var companion_rig: CatRig
var boiler_rig: CatRig
var coins: Array = []
var current_prop: TactileProp
var checkpoint_pad := "start"
var checkpoint_pos := Vector3.ZERO
var checkpoint_yaw := 0.0
var checkpoint_y := 0.55
var respawn_pad_name := "start"
var exit_triggered := false
var prebuilt := false
var qa_fast := false

# --- endless streaming state -------------------------------------------------
var _cur_ordinal := 0             # section ordinal the cat is currently climbing
var _cur_seq := 0                 # highest route node reached by the cat
var _cp_seq := 0                  # route sequence of the active checkpoint (start or mid)
var _front_seq := -1              # highest route node spawned (or being spawned)
var _scope_lo := 0                # lowest live route node sequence
var _props: Dictionary = {}       # seq -> TactileProp
var _pads: Dictionary = {}        # seq -> SafePad
var _coins: Dictionary = {}       # seq -> coin dict
var _bands: Dictionary = {}       # ordinal -> band node
var _layouts: Dictionary = {}     # ordinal -> layout in band-local coords
var _collected: Dictionary = {}   # coin seqs collected
var _mid_touched: Dictionary = {} # seqs whose mid pad was already touched
var _start_confirmed: Dictionary = {}
var _cp_cam_yaw := 0.0
var _has_shaft := false
var _env: Environment
var _sun: DirectionalLight3D
var _cam_bound_o := -999
var _frame_i := 0
var _cleanup_tick := 0
var _loop_count := 0
# test/instrumentation counters
var spawn_events := 0
var last_spawn_frame := -1
var advance_events := 0
var last_advance_frame := -1
var last_advance_breakdown: Dictionary = {}
var last_band_build_ms := 0.0
var last_node_build_ms := 0.0
var _last_spawn_frame := -100
var freed_events := 0

# --- misc state --------------------------------------------------------------
var _finished := false
var _respawning := false
var _prompt := ""
var _t := 0.0
var _chase_warn := false
var _caught_grace := 0.0
var _lounge_locked_until := 0.0
var _contact_forward_count := 0
var lava_y := -2.2
var _fallback_mats: Dictionary = {}

# ============================================================================
# Build / setup
# ============================================================================

func build(p_section_idx: int, p_mode: String = "chase", pad: String = "start", opts: Dictionary = {}) -> void:
	section_idx = clampi(p_section_idx, 0, Catalog.total_sections() - 1)
	prebuilt = bool(opts.get("prebuild", false))
	mode = p_mode if p_mode in ["chill", "chase"] else "chase"
	start_pad_name = pad if pad in ["start", "mid"] else "start"
	precollected = opts.get("precollected", [])
	qa_fast = bool(opts.get("qa_fast", false))
	section_ordinal = section_idx
	_cur_ordinal = section_ordinal
	section = Catalog.SECTIONS[section_idx]
	theme = Catalog.theme(str(section["theme"]))
	name = "GameplayWorld_%s" % str(section["id"])

	# themed tower shaft (lead-owned tower_shaft.gd if present; compact fallback otherwise)
	_shaft_setup()

	props_root = Node3D.new(); props_root.name = "Props"; add_child(props_root)
	pads_root = Node3D.new(); pads_root.name = "Pads"; add_child(pads_root)
	coins_root = Node3D.new(); coins_root.name = "Coins"; add_child(coins_root)
	_build_walls()

	# player + camera (same as before)
	player = PlayerController.new()
	var cid := str(Save.data.get("equipped", {}).get("cat", "tigrou"))
	if not Catalog.CAT_BY_ID.has(cid) or not Save.owns_cat(cid):
		cid = "tigrou"
	player.setup(Catalog.cat(cid), Save.data.get("equipped", {}))
	add_child(player)
	camera = ChaseCamera.new()
	camera.name = "ChaseCamera"
	add_child(camera)
	player.camera_rig = camera
	player.stepped.connect(_on_stepped)
	player.landed.connect(_on_landed)
	player.jumped.connect(_on_jumped)
	player.emote_wheel_requested.connect(func(): emote_wheel_requested.emit())
	player.interacted.connect(_on_interact)
	player.photo_requested.connect(func(): photo_requested.emit())

	# precollected coin slots of the starting section
	for slot in precollected:
		_collected[int(slot) + _cur_ordinal * STEPS + 1] = true

	_build_lava()
	_init_checkpoint(start_pad_name, true)
	Game.log_contact("__world__", str(section["id"]), "section_enter", false, player.global_position, {"theme": section["theme"], "mode": mode})
	_contact_forward_count = 0
	set_physics_process(true)
	set_process(true)

func _shaft_setup() -> void:
	_has_shaft = false
	shaft = null
	var script = load("res://game/rooms/tower_shaft.gd")
	if script != null and script.can_instantiate():
		var inst = script.new()
		if inst != null and inst is Node3D and inst.has_method("add_band"):
			shaft = inst
			shaft.name = "TowerShaft"
			add_child(shaft)
			if shaft.has_method("setup"):
				shaft.call("setup")
			_has_shaft = true
	if not _has_shaft:
		if shaft != null and is_instance_valid(shaft):
			shaft.queue_free()
			shaft = null
		_fallback_env()
	_set_theme_visual(str(section["theme"]), true)

func _set_theme_visual(theme_id: String, instant: bool = false) -> void:
	if _has_shaft and shaft != null and shaft.has_method("set_theme"):
		shaft.call("set_theme", theme_id, instant)
	elif _env != null:
		_fallback_apply_theme(theme_id)

# --- compact fallback env + band (used only if tower_shaft.gd is unavailable) ----
func _fallback_env() -> void:
	var t := Catalog.theme(str(section["theme"]))
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 0.86
	_env.tonemap_white = 5.0
	_env.glow_enabled = true
	_env.glow_intensity = 0.30
	_env.glow_strength = 0.95
	_env.glow_bloom = 0.03
	_env.glow_hdr_threshold = 1.14
	_env.glow_hdr_scale = 1.35
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.09
	_env.adjustment_saturation = 1.1
	var we := WorldEnvironment.new(); we.name = "FallbackEnv"; we.environment = _env; add_child(we)
	_sun = DirectionalLight3D.new(); _sun.name = "FallbackSun"; _sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 30.0
	add_child(_sun)
	_fallback_apply_theme(str(section["theme"]))

func _fallback_apply_theme(theme_id: String) -> void:
	var t := Catalog.theme(theme_id)
	if _env == null:
		return
	_env.background_color = Color(str(t.get("wall_b", "#EFBD8C"))).darkened(0.12)
	_env.ambient_light_color = Color(str(t.get("ambient_color", "#FFEACF")))
	_env.ambient_light_energy = float(t.get("ambient_energy", 0.65))
	_env.adjustment_brightness = 1.0
	if _sun != null:
		_sun.rotation_degrees = Vector3(float(t.get("light_pitch", -50.0)), float(t.get("light_yaw", -30.0)), 0.0)
		_sun.light_color = Color(str(t.get("light_color", "#FFF2DE")))
		_sun.light_energy = float(t.get("key_energy", 1.35))

func _fallback_mat(c: Color, glow: bool = false) -> StandardMaterial3D:
	var key := c.to_html() + str(glow)
	if _fallback_mats.has(key):
		return _fallback_mats[key]
	var m: StandardMaterial3D
	if glow:
		m = MeshKit.mat(c, {"emission": c, "emission_energy": 1.3, "roughness": 0.5})
	else:
		m = MeshKit.painted_wood(c, {"roughness": 0.62})
	_fallback_mats[key] = m
	return m

func _fallback_make_band(o: int, theme_id: String) -> Node3D:
	var band := Node3D.new()
	band.name = "FallbackBand_%d" % o
	band.position = Vector3(0, float(o) * BAND_H, 0)
	add_child(band)
	var th := Catalog.theme(theme_id)
	var accent := Color(str(th.get("accent", "#D94A3B")))
	var trim := Color(str(th.get("trim", "#FFEBC6")))
	var wall_b := Color(str(th.get("wall_b", "#EFBD8C")))
	var cream := Color(str(th.get("cream", "#FFF6E4")))
	# floor + 4 walls (checker shader is world-space, so bands tile seamlessly)
	var chk := ShaderMaterial.new(); chk.shader = load("res://game/rooms/checker.gdshader")
	chk.set_shader_parameter("color_a", Color(str(th.get("wall_a", "#F6D8A8"))))
	chk.set_shader_parameter("color_b", wall_b)
	chk.set_shader_parameter("grout_color", trim)
	chk.set_shader_parameter("tile_size", 0.55)
	var fl := ShaderMaterial.new(); fl.shader = load("res://game/rooms/checker.gdshader")
	fl.set_shader_parameter("color_a", Color(str(th.get("floor_a", "#F8E3BE"))))
	fl.set_shader_parameter("color_b", Color(str(th.get("floor_b", "#F1C99B"))))
	fl.set_shader_parameter("grout_color", trim.darkened(0.08))
	fl.set_shader_parameter("tile_size", 0.55)
	for spec in [
		["Floor", Vector2(11.0, 13.9), fl, Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.05))],
		["WallL", Vector2(13.9, BAND_H), chk, Transform3D(Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)), Vector3(-5.5, BAND_H * 0.5, -0.05))],
		["WallR", Vector2(13.9, BAND_H), chk, Transform3D(Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)), Vector3(5.5, BAND_H * 0.5, -0.05))],
		["WallB", Vector2(11.0, BAND_H), chk, Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)), Vector3(0, BAND_H * 0.5, -7.0))],
		["WallF", Vector2(11.0, BAND_H), chk, Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), Vector3(0, BAND_H * 0.5, 6.9))],
	]:
		var mi := MeshInstance3D.new(); mi.name = spec[0]
		var pm := PlaneMesh.new(); pm.size = spec[1]; mi.mesh = pm
		mi.material_override = spec[2]; mi.transform = spec[3]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		band.add_child(mi)
	# trims: baseboard + top beam ring + corner posts + 2 lanterns
	var m_trim := _fallback_mat(trim)
	var m_acc := _fallback_mat(accent)
	for sx in [-1.0, 1.0]:
		MeshKit.soft_box(band, Vector3((5.38) * sx, 0.16, -0.05), Vector3(0.18, 0.32, 13.6), m_trim, 0.32, Vector3.ZERO, 16, 6, false)
		MeshKit.soft_box(band, Vector3((5.34) * sx, BAND_H - 0.18, -0.05), Vector3(0.26, 0.3, 13.7), _fallback_mat(accent.lerp(trim, 0.45)), 0.36, Vector3.ZERO, 16, 6, false)
		for sz in [-1.0, 1.0]:
			MeshKit.soft_box(band, Vector3(5.2 * sx, BAND_H * 0.5, (6.72 if sz > 0 else -6.82)), Vector3(0.46, BAND_H, 0.46), _fallback_mat(accent.lerp(trim, 0.25)), 0.35, Vector3.ZERO, 14, 8, false)
	for sz in [-1.0, 1.0]:
		MeshKit.soft_box(band, Vector3(0, 0.16, (-6.88 if sz < 0 else 6.78)), Vector3(10.6, 0.32, 0.18), m_trim, 0.32, Vector3.ZERO, 16, 6, false)
		MeshKit.soft_box(band, Vector3(0, BAND_H - 0.18, (-6.88 if sz < 0 else 6.78)), Vector3(10.6, 0.3, 0.26), _fallback_mat(accent.lerp(trim, 0.45)), 0.36, Vector3.ZERO, 16, 6, false)
	for k in 2:
		var lx := -3.8 + 7.6 * float(k)
		MeshKit.sphere(band, Vector3(lx, BAND_H - 1.15, -6.2), Vector3(0.34, 0.42, 0.34), _fallback_mat(Color(str(th.get("glow", "#FFE9A8"))), true), Vector3.ZERO, false, 16)
	var ol := OmniLight3D.new(); ol.light_color = Color(str(th.get("glow", "#FFE9A8"))); ol.light_energy = 0.5; ol.omni_range = 8.0; ol.shadow_enabled = false
	ol.position = Vector3(0, BAND_H * 0.55, 0.5); band.add_child(ol)
	return band

func _bands_of(path: String) -> void:
	pass

func _build_walls() -> void:
	# permanent invisible tower walls (4 thin boxes, tall enough for any loop)
	var body := StaticBody3D.new()
	body.name = "TowerWalls"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("is_room_wall", true)
	add_child(body)
	var specs := [
		[Vector3(0.24, 900.0, 14.2), Vector3(-5.62, 430.0, -0.05)],
		[Vector3(0.24, 900.0, 14.2), Vector3(5.62, 430.0, -0.05)],
		[Vector3(11.6, 900.0, 0.24), Vector3(0.0, 430.0, -7.12)],
		[Vector3(11.6, 900.0, 0.24), Vector3(0.0, 430.0, 7.02)],
	]
	for s in specs:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = s[0]
		cs.shape = box
		cs.position = s[1]
		body.add_child(cs)

func _make_coin_node(pos: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.name = "PawCoin"
	var gold := MeshKit.mat(Color("#FFD45C"), {"roughness": 0.24, "metallic": 0.68, "specular": 0.85, "emission": Color("#FFC83C"), "emission_energy": 0.55, "rim": 0.3})
	var cream := MeshKit.mat(Color("#FFF3CC"), {"roughness": 0.3, "specular": 0.7, "emission": Color("#FFF3CC"), "emission_energy": 0.35})
	var dark := MeshKit.mat(Color("#9C6A1E"), {"roughness": 0.42, "metallic": 0.4})
	MeshKit.cylinder(root, Vector3.ZERO, 0.2, 0.055, gold, Vector3(PI * 0.5, 0, 0), 0.2, 28)
	MeshKit.torus(root, Vector3(0, 0, 0.03), 0.16, 0.195, cream, Vector3(PI * 0.5, 0, 0), false)
	MeshKit.torus(root, Vector3(0, 0, -0.03), 0.16, 0.195, cream, Vector3(PI * 0.5, 0, 0), false)
	MeshKit.paw(root, Vector3(0, 0.0, 0.0), 0.23, dark, Vector3(PI * 0.5, 0, 0))
	var halo := MeshKit.mat(Color("#FFE9A8"), {"transparent": true, "alpha": 0.22, "emission": Color("#FFE9A8"), "emission_energy": 1.4, "roughness": 0.4, "unshaded": false})
	MeshKit.sphere(root, Vector3.ZERO, Vector3(0.3, 0.3, 0.1), halo, Vector3.ZERO, false, 18)
	return root

func _build_lava() -> void:
	lava_plane = MeshInstance3D.new()
	lava_plane.name = "Lava"
	var pm := PlaneMesh.new()
	pm.size = Vector2(11.0, 13.9)
	lava_plane.mesh = pm
	lava_mat = ShaderMaterial.new()
	lava_mat.shader = load("res://game/rooms/lava.gdshader")
	lava_mat.set_shader_parameter("color_deep", Color("#C43A1E"))
	lava_mat.set_shader_parameter("color_mid", Color("#FF6A2A"))
	lava_mat.set_shader_parameter("color_hot", Color("#FFD06A"))
	lava_mat.set_shader_parameter("speed", 0.42 if not Settings.is_reduced_effects() else 0.16)
	lava_plane.material_override = lava_mat
	lava_plane.position = Vector3(0, -2.2, -0.05)
	lava_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lava_plane)
	lava_light = OmniLight3D.new()
	lava_light.light_color = Color("#FF8A4A")
	lava_light.light_energy = 0.9
	lava_light.omni_range = 8.0
	lava_light.omni_attenuation = 1.5
	lava_light.position = Vector3(0, 0.4, 0)
	lava_light.shadow_enabled = false
	add_child(lava_light)
	for k in 7:
		var b := MeshKit.sphere(lava_plane, Vector3(-4.2 + 1.4 * float(k), 0.06, -5.0 + 1.5 * float(k % 4)), Vector3(0.28, 0.1, 0.28), MeshKit.mat(Color("#FFC46A"), {"emission": Color("#FFB04A"), "emission_energy": 1.8, "roughness": 0.3}), Vector3.ZERO, false, 16)
		b.name = "Ember_%d" % k
		b.set_meta("base_x", b.position.x)
		b.set_meta("phase", float(k) * 0.9)
	if mode != "chase":
		lava_plane.visible = false
		lava_light.visible = false

# ============================================================================
# Route nodes: layout cache + streaming
# ============================================================================

func _ord(seq: int) -> int:
	return seq / STEPS

func _lvl(seq: int) -> int:
	return seq % STEPS

func _logical_of(o: int) -> int:
	return posmod(o, Catalog.total_sections())

func _layout_for(o: int) -> Dictionary:
	if _layouts.has(o):
		return _layouts[o]
	var logical := _logical_of(o)
	var sec: Dictionary = Catalog.SECTIONS[logical]
	var lay := SectionLayout.build(sec)
	lay["ordinal"] = o
	lay["index"] = logical
	lay["section_id"] = sec["id"]
	_layers_clean(lay)
	_layouts[o] = lay
	return lay

func _layers_clean(_lay: Dictionary) -> void:
	pass

func _global_layout(o: int) -> Dictionary:
	## Current-section view used by external hooks (world coordinates).
	var src := _layout_for(o)
	var lay: Dictionary = src.duplicate(true)
	var by := float(o) * BAND_H
	lay["start"]["pos"].y += by
	lay["exit"]["pos"].y += by
	for s in lay["slots"]:
		s["pos"].y += by
	for c in lay["coins"]:
		c["pos"].y += by
	lay["ordinal"] = o
	lay["index"] = _logical_of(o)
	lay["section_id"] = str(Catalog.SECTIONS[lay["index"]]["id"])
	lay["theme"] = str(Catalog.SECTIONS[lay["index"]]["theme"])
	return lay

func node_info(seq: int) -> Dictionary:
	## Planned (spawn-independent) global info for any route node sequence.
	var o := _ord(seq)
	var lvl := _lvl(seq)
	var lay := _layout_for(o)
	var by := float(o) * BAND_H
	if lvl == 0:
		var e: Dictionary = lay["start"]
		return {"seq": seq, "kind": "start", "pos": e["pos"] + Vector3(0, by, 0), "yaw": float(e["yaw"]), "cam_yaw": float(e["cam_yaw"]), "ordinal": o, "section": _logical_of(o), "slot": -1}
	var sl: Dictionary = lay["slots"][lvl - 1]
	return {"seq": seq, "kind": str(sl["type"]), "pos": sl["pos"] + Vector3(0, by, 0), "yaw": float(sl["yaw"]), "cam_yaw": float(sl["cam_yaw"]), "ordinal": o, "section": _logical_of(o), "slot": int(sl["slot"]), "family": str(sl.get("family", "")), "variant": str(sl.get("variant", ""))}

func _ensure_band(o: int) -> void:
	if _bands.has(o):
		return
	var logical := _logical_of(o)
	var theme_id := str(Catalog.SECTIONS[logical]["theme"])
	var _b0 := Time.get_ticks_usec()
	if _has_shaft and shaft != null and shaft.has_method("add_band"):
		var b = shaft.call("add_band", o, logical, theme_id, BAND_H)
		_bands[o] = b
	else:
		_bands[o] = _fallback_make_band(o, theme_id)
	last_band_build_ms = snappedf(float(Time.get_ticks_usec() - _b0) / 1000.0, 1)

func _drop_band(o: int) -> void:
	if not _bands.has(o):
		return
	if _has_shaft and shaft != null and shaft.has_method("remove_band"):
		shaft.call("remove_band", o)
	else:
		var b = _bands[o]
		if b != null and is_instance_valid(b):
			b.queue_free()
	_bands.erase(o)

func _ensure_band_for_seq(seq: int) -> void:
	_ensure_band(_ord(seq))

func _spawn_node(seq: int) -> void:
	if _props.has(seq) or _pads.has(seq) or seq < 0:
		return
	var o := _ord(seq)
	var lvl := _lvl(seq)
	var logical := _logical_of(o)
	var sec: Dictionary = Catalog.SECTIONS[logical]
	var theme_id := str(sec["theme"])
	var th: Dictionary = Catalog.theme(theme_id)
	var lay := _layout_for(o)
	var by := float(o) * BAND_H
	_ensure_band(o)
	var _n0 := Time.get_ticks_usec()
	if lvl == 0:
		var e: Dictionary = lay["start"]
		var pad := SafePad.new()
		pad.setup("start", th, SectionLayout.START_SIZE)
		pad.position = Vector3(e["pos"].x, by + e["pos"].y, e["pos"].z)
		pad.rotation.y = float(e["yaw"])
		pad.set_meta("endless_seq", seq)
		pad.set_meta("pad_kind", "start")
		pads_root.add_child(pad)
		_pads[seq] = pad
	elif lvl == 1 + MID_IDX:
		var e2: Dictionary = lay["slots"][MID_IDX]
		var lounge_id := str(sec.get("lounge", ""))
		var msize := SectionLayout.mid_pad_size(logical, theme_id)
		var pad2 := SafePad.new()
		pad2.setup("mid", th, msize, {
			"lounge": lounge_id != "",
			"lounge_id": lounge_id,
			"lounge_name": Loc.t("theme." + str(Catalog.lounge(lounge_id).get("id", ""))) if lounge_id != "" else "",
		})
		if lounge_id != "":
			var lname: String = str(Catalog.lounge(lounge_id).get("name", lounge_id))
			if pad2._label_lounge:
				pad2._label_lounge.text = ""
			pad2.lounge_name = lname
		pad2.position = Vector3(e2["pos"].x, by + e2["pos"].y, e2["pos"].z)
		pad2.rotation.y = float(e2["yaw"])
		pad2.set_meta("endless_seq", seq)
		pad2.set_meta("pad_kind", "mid")
		pad2.set_meta("lounge_id", lounge_id)
		pads_root.add_child(pad2)
		_pads[seq] = pad2
	else:
		var slot := lvl - 1
		var e3: Dictionary = lay["slots"][slot]
		if str(e3["type"]) != "prop":
			return
		var p: TactileProp = PropFactory.build(str(e3["family"]), str(e3["variant"]), theme_id, int(e3["landing_index"]), e3["heading"])
		p.position = Vector3(e3["pos"].x, by + e3["pos"].y, e3["pos"].z)
		p.rotation.y = float(e3["yaw"])
		var ps := float(lay.get("prop_scale", 1.0))
		p.scale = Vector3(ps, ps, ps)
		p.collapsed.connect(_on_prop_collapsed)
		props_root.add_child(p)
		_props[seq] = p
		for c in p.colliders:
			if c != null and is_instance_valid(c):
				c.set_meta("endless_seq", seq)
		_add_deck_slab_if_partial(p, e3, seq)
		# coin for this slot?
		for cd in lay["coins"]:
			if int(cd["slot"]) == slot:
				var cseq := seq
				if not _collected.has(cseq):
					var node := _make_coin_node(Vector3(cd["pos"].x, by + cd["pos"].y, cd["pos"].z))
					coins_root.add_child(node)
					_coins[cseq] = {"node": node, "pos": Vector3(cd["pos"].x, by + cd["pos"].y, cd["pos"].z), "slot": slot, "seq": cseq, "collected": false, "phase": float(cseq) * 0.7}
	last_node_build_ms = snappedf(float(Time.get_ticks_usec() - _n0) / 1000.0, 1)
	spawn_events += 1
	last_spawn_frame = _frame_i
	_scope_dirty = true

var _scope_dirty := true

## A few big decks are backed only by round slice/bonbon colliders that leave parts of
## the visible top (and even the far edge) unlandable. Fourth-pass honesty rule: the
## whole visible deck must be landable, so add a thin full-footprint slab (local top
## y = 0, child of the scaled prop) for these non-round variants. Round platforms
## (discs, kiwi cup, steam island) keep their honest circular collider.
const PARTIAL_DECK_VARIANTS := ["heart-box-landing-pad", "chocolate-bonbon-stair", "kiwi-slice-raft"]

func _add_deck_slab_if_partial(p: TactileProp, e3: Dictionary, seq: int) -> void:
	if not PARTIAL_DECK_VARIANTS.has(str(e3.get("variant", ""))):
		return
	var ts := p.top_size
	var body := StaticBody3D.new()
	body.name = "DeckSlab"
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector3(0.0, -0.11, 0.0)
	body.set_meta("prop_node", p)
	body.set_meta("prop_family", str(e3.get("family", "")))
	body.set_meta("prop_variant", str(e3.get("variant", "")))
	body.set_meta("part", 0)
	body.set_meta("endless_seq", seq)
	body.set_meta("deck_slab", true)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(minf(ts.x, 2.45), 0.22, minf(ts.y, 1.62))
	cs.shape = box
	body.add_child(cs)
	p.add_child(body)
	p.colliders.append(body)

const SPAWN_EVERY_FRAMES := 8   # ~0.13 s between node builds; catch-up at 3 when low

func _stream_step() -> void:
	## At most ONE prop OR ONE band per spawn slot, paced over time so a landing's
	## build cost never lands in one heavy frame, and never on a boundary frame.
	var need: int = _cur_seq + SPAWN_AHEAD
	if _front_seq >= need or _front_seq >= _cur_seq + STEPS * 4:
		return
	var behind: int = need - _front_seq
	var every := 3 if behind >= SPAWN_AHEAD - 1 else SPAWN_EVERY_FRAMES
	if _frame_i - _last_spawn_frame < every or _frame_i == last_advance_frame:
		return
	var nxt := _front_seq + 1
	var o := _ord(nxt)
	if not _bands.has(o):
		_ensure_band(o)
		_last_spawn_frame = _frame_i
		_scope_dirty = true
		return
	_front_seq = nxt
	_spawn_node(nxt)
	_last_spawn_frame = _frame_i

func _free_seq(seq: int) -> void:
	if _props.has(seq):
		var p = _props[seq]
		if p != null and is_instance_valid(p):
			p.queue_free()
		_props.erase(seq)
		freed_events += 1
	if _pads.has(seq):
		var pd = _pads[seq]
		if pd != null and is_instance_valid(pd):
			pd.queue_free()
		_pads.erase(seq)
		freed_events += 1
	if _coins.has(seq):
		var c: Dictionary = _coins[seq]
		var cn = c.get("node")
		if cn != null and is_instance_valid(cn):
			cn.queue_free()
		_coins.erase(seq)

func _cleanup_below_lava() -> void:
	## Free any landing / pad / coin / band that has sunk below the lava.
	var low := _cur_seq - 30
	for seq in _props.keys():
		if seq >= _cur_seq:
			continue
		var info := node_info(seq)
		if float(info["pos"].y) < lava_y - 0.7 or seq < low:
			_free_seq(seq)
	for seq in _pads.keys():
		if seq == _cp_seq or seq >= _cur_seq:
			continue
		var info2 := node_info(seq)
		if float(info2["pos"].y) < lava_y - 0.7 or seq < low:
			_free_seq(seq)
	for seq in _coins.keys():
		if _collected.has(seq):
			_free_seq(seq)
			continue
		var c: Dictionary = _coins[seq]
		if float(c["pos"].y) < lava_y - 0.7 or seq < low:
			_free_seq(seq)
	# bands
	for o in _bands.keys():
		if o >= _cur_ordinal:
			continue
		if _o_has_live_nodes(o):
			continue
		if float(o) * BAND_H + BAND_H < lava_y - 1.0:
			_drop_band(o)
			_layouts.erase(o)
	_scope_dirty = true

func _o_has_live_nodes(o: int) -> bool:
	var lo := o * STEPS
	var hi := lo + STEPS
	for k in _props:
		if k >= lo and k < hi:
			return true
	for k in _pads:
		if k >= lo and k < hi:
			return true
	return false

func _live_back_seq() -> int:
	var lo := 1 << 30
	for k in _props:
		lo = mini(lo, k)
	for k in _pads:
		lo = mini(lo, k)
	for k in _coins:
		lo = mini(lo, k)
	if lo == (1 << 30):
		return _cur_seq
	return lo

func _sync_current() -> void:
	## Refresh the per-current-section compat surface (layout, props_by_slot, pads).
	layout = _global_layout(_cur_ordinal)
	props_by_slot.clear()
	for seq in _props:
		if _ord(seq) == _cur_ordinal:
			props_by_slot[_lvl(seq) - 1] = _props[seq]
	start_pad = _pads.get(_cur_ordinal * STEPS)
	mid_pad = _pads.get(_cur_ordinal * STEPS + 1 + MID_IDX)
	exit_pad = _pads.get((_cur_ordinal + 1) * STEPS)
	_scope_dirty = false

func live_counts() -> Dictionary:
	return {
		"props": _props.size(), "pads": _pads.size(), "coins": _coins.size(),
		"bands": _bands.size(), "total_children": get_child_count(),
		"props_root_children": props_root.get_child_count() if props_root != null else 0,
		"pads_root_children": pads_root.get_child_count() if pads_root != null else 0,
		"coins_root_children": coins_root.get_child_count() if coins_root != null else 0,
		"shaft_children": shaft.get_child_count() if shaft != null and is_instance_valid(shaft) else 0,
	}

func stream_state() -> Dictionary:
	return {
		"cur_seq": _cur_seq, "front_seq": _front_seq, "back_seq": _live_back_seq(),
		"spawned_ahead": _front_seq - _cur_seq, "cur_ordinal": _cur_ordinal,
		"section_idx": section_idx, "loop": _loop_count, "checkpoint_seq": _cp_seq,
	}

func seq_from_collider(col) -> int:
	if col == null or not is_instance_valid(col):
		return -1
	if col.has_meta("endless_seq"):
		return int(col.get_meta("endless_seq"))
	return -1

# ============================================================================
# Checkpoint / initial spawn
# ============================================================================

func _init_checkpoint(pad_name: String, initial: bool = false) -> void:
	section_ordinal = _cur_ordinal
	var start_seq := _cur_ordinal * STEPS
	checkpoint_pad = pad_name
	if pad_name == "mid":
		_cp_seq = start_seq + 1 + MID_IDX
	else:
		_cp_seq = start_seq
	_cur_seq = _cp_seq
	_front_seq = _cp_seq - 1
	_ensure_band(_ord(_cp_seq))
	_spawn_node(_cp_seq)
	_last_spawn_frame = _frame_i
	var info := node_info(_cp_seq)
	var node_y := float(info["pos"].y)
	checkpoint_pos = Vector3(info["pos"].x, node_y + 0.03, info["pos"].z)
	checkpoint_y = node_y
	checkpoint_yaw = float(info["yaw"])
	_cp_cam_yaw = float(info["cam_yaw"])
	respawn_pad_name = "start" if pad_name == "start" else "mid"
	# camera bounds for this band before spawning the player
	_cam_bound_o = -999
	_update_camera_bounds()
	lava_y = checkpoint_y - LAVA_START_GAP
	if lava_plane != null:
		lava_plane.position.y = lava_y
	if lava_light != null:
		lava_light.position.y = lava_y + 0.6
	player.spawn_at(checkpoint_pos, checkpoint_yaw, camera)
	camera.yaw = _cp_cam_yaw
	camera.snap()
	_caught_grace = 1.0
	if initial:
		Game.on_safepad("start", section_idx)
		if pad_name == "mid":
			Game.on_safepad("mid", section_idx)
			_mid_touched[_cp_seq] = true
	_start_confirmed[_cp_seq] = true
	_scope_dirty = true

func _reset_from_checkpoint() -> void:
	## Respawn/reset: rebuild everything from the active checkpoint onward (props
	## get fresh state; collected coins stay banked; bands for the checkpoint
	## section are rebuilt if they were freed below lava).
	var cp_o := _ord(_cp_seq)
	for seq in _props.keys():
		if seq >= _cp_seq:
			_free_seq(seq)
	for seq in _pads.keys():
		if seq >= _cp_seq:
			_free_seq(seq)
	for seq in _coins.keys():
		if seq >= _cp_seq:
			_free_seq(seq)
	for o in _bands.keys():
		if o > cp_o:
			_drop_band(o)
			_layouts.erase(o)
	_ensure_band(cp_o)
	_cur_seq = _cp_seq
	_front_seq = _cp_seq
	_spawn_node(_cp_seq)
	_last_spawn_frame = _frame_i
	_scope_dirty = true

func _checkpoint_info_from_seq(seq: int) -> Dictionary:
	return node_info(seq)

# ============================================================================
# Contact handling (same hooks as before)
# ============================================================================

func _prop_from_collider(collider) -> TactileProp:
	if collider == null or not is_instance_valid(collider):
		return null
	if collider.has_meta("prop_node"):
		var p = collider.get_meta("prop_node")
		if p is TactileProp and is_instance_valid(p):
			return p
	return null

func _safe_pad_from_collider(collider) -> SafePad:
	if collider == null or not is_instance_valid(collider):
		return null
	if collider.has_meta("is_safepad"):
		var p = collider.get_meta("pad_node")
		if p is SafePad and is_instance_valid(p):
			return p
	return null

func _on_stepped(world_pos: Vector3, collider: Object, speed: float) -> void:
	if _finished or _respawning:
		return
	var pad := _safe_pad_from_collider(collider)
	if pad != null:
		_touch_pad(pad)
		return
	var prop := _prop_from_collider(collider)
	if prop != null:
		if current_prop != prop:
			if current_prop != null and is_instance_valid(current_prop):
				current_prop.on_cat_left(player)
			current_prop = prop
		if not prop._collapsed:
			prop.handle_contact(player, world_pos, false, clampf(speed / 4.3, 0.35, 1.2))
	else:
		if current_prop != null and is_instance_valid(current_prop):
			current_prop.on_cat_left(player)
			current_prop = null

func _on_landed(strength: float, world_pos: Vector3, collider: Object) -> void:
	if _finished or _respawning:
		return
	AudioDir.play_sfx("land", 3, -8.0 + 2.0 * clampf(strength - 0.4, 0.0, 1.0), 1.0 + randf_range(-0.04, 0.04))
	camera.kick(0.22 * strength)
	var pad := _safe_pad_from_collider(collider)
	if pad != null:
		if current_prop != null and is_instance_valid(current_prop):
			current_prop.on_cat_left(player)
			current_prop = null
		_touch_pad(pad)
		return
	var prop := _prop_from_collider(collider)
	if prop != null:
		var seq := seq_from_collider(collider)
		if seq > _cur_seq:
			_cur_seq = seq
		if current_prop != null and is_instance_valid(current_prop) and current_prop != prop:
			current_prop.on_cat_left(player)
		current_prop = prop
		if not prop._collapsed:
			prop.handle_contact(player, world_pos, true, strength)
		return
	if collider != null and is_instance_valid(collider) and collider.has_meta("is_room_wall"):
		_request_respawn("fall")

func _on_jumped() -> void:
	if current_prop != null and is_instance_valid(current_prop):
		current_prop.on_cat_left(player)
		current_prop = null

func _on_prop_collapsed(_prop: TactileProp) -> void:
	pass

func _touch_pad(pad: SafePad, silent: bool = false) -> void:
	if _finished or _respawning:
		return
	var seq := int(pad.get_meta("endless_seq", -1))
	if seq < 0:
		return
	var kind := str(pad.get_meta("pad_kind", "start"))
	if kind == "start":
		var node_o := _ord(seq)
		if node_o > _cur_ordinal:
			if _cross_boundary(seq):
				if seq > _cur_seq:
					_cur_seq = seq
			return
		if seq > _cur_seq:
			_cur_seq = seq
		if not _start_confirmed.has(seq):
			_start_confirmed[seq] = true
			Save.begin_batch()
			Save.set_checkpoint(section_idx, mode, "", "start")
			Save.end_batch(false)
			Save.schedule_save()
			pad.pulse(0.6)
		return
	if kind == "mid":
		if seq > _cur_seq:
			_cur_seq = seq
		if _mid_touched.has(seq):
			return
		_mid_touched[seq] = true
		var node_o := _ord(seq)
		var logical := _logical_of(node_o)
		pad.pulse(1.0)
		AudioDir.play_sfx("safepad", 1, -4.0)
		Save.begin_batch()
		var res := Game.on_safepad("mid", logical)
		_set_checkpoint_to_mid(seq)
		Save.end_batch(false)
		Save.schedule_save()
		if mode == "chase":
			chase_warning_changed.emit(false)
		if not silent and res.get("first_pad", false):
			AudioDir.play_ui("success")
		Game.log_contact("__world__", str(Catalog.SECTIONS[logical]["id"]), "safepad_mid", true, pad.global_position, {"theme": str(Catalog.SECTIONS[logical]["theme"])})
		return

func _set_checkpoint_to_mid(seq: int) -> void:
	## Mid safe pad is a REAL checkpoint: respawn/lava/continue return here.
	var info := node_info(seq)
	var node_y := float(info["pos"].y)
	checkpoint_pad = "mid"
	_cp_seq = seq
	checkpoint_pos = Vector3(info["pos"].x, node_y + 0.03, info["pos"].z)
	checkpoint_y = node_y
	checkpoint_yaw = float(info["yaw"])
	_cp_cam_yaw = float(info["cam_yaw"])
	respawn_pad_name = "mid"
	if mode == "chase":
		lava_y = node_y - 2.8
		if lava_plane:
			lava_plane.position.y = lava_y
		if lava_light:
			lava_light.position.y = lava_y + 0.6

func _cross_boundary(seq: int) -> bool:
	## Cat landed on the next section's start pad: advance the endless climb in the
	## SAME world. No teleport/rebuild/loading; all progression booked exactly like
	## the old exit pad + AppShell hand-off (exit award +30, loop bonus, checkpoint).
	var next_o := _cur_ordinal + 1
	if seq != next_o * STEPS:
		return false
	var prev_idx := _logical_of(_cur_ordinal)
	var next_idx := _logical_of(next_o)
	var wrapped := next_idx == 0
	var _tb0 := Time.get_ticks_usec()
	Save.begin_batch()
	Game.on_safepad("exit", prev_idx)
	if wrapped:
		Game.loop_bonus()
		_loop_count += 1
	Game.set_section(next_idx)
	Game.reset_transition_guard()
	Save.end_batch(false)
	var _tb1 := Time.get_ticks_usec()
	Save.schedule_save()
	var _tb2 := Time.get_ticks_usec()
	_cur_ordinal = next_o
	section_ordinal = next_o
	section_idx = next_idx
	section = Catalog.SECTIONS[next_idx]
	theme = Catalog.theme(str(section["theme"]))
	_cp_seq = seq
	checkpoint_pad = "start"
	var info := node_info(seq)
	var node_y := float(info["pos"].y)
	checkpoint_pos = Vector3(info["pos"].x, node_y + 0.03, info["pos"].z)
	checkpoint_y = node_y
	checkpoint_yaw = float(info["yaw"])
	_cp_cam_yaw = float(info["cam_yaw"])
	respawn_pad_name = "start"
	_start_confirmed[seq] = true
	exit_triggered = true
	advance_events += 1
	last_advance_frame = _frame_i
	_set_theme_visual(str(section["theme"]), false)
	var _tb3 := Time.get_ticks_usec()
	_scope_dirty = true
	_sync_current()
	var _tb4 := Time.get_ticks_usec()
	last_advance_breakdown = {"exit_call_ms": snappedf(float(_tb1 - _tb0) / 1000.0, 2), "loop_set_ms": snappedf(float(_tb2 - _tb1) / 1000.0, 2), "theme_ms": snappedf(float(_tb3 - _tb2) / 1000.0, 2), "sync_ms": snappedf(float(_tb4 - _tb3) / 1000.0, 2)}
	AudioDir.play_sfx("safepad", 1, -3.5)
	AudioDir.play_sfx("coin", 2, -6.0)
	Game.log_contact("__world__", str(section["id"]), "section_enter", false, player.global_position, {"theme": section["theme"], "mode": mode})
	section_advanced.emit(prev_idx, next_idx, str(section["theme"]), wrapped)
	return true

func _on_interact() -> void:
	if _finished or _respawning:
		return
	var pad := _lounge_pad_near()
	if pad != null:
		var dp := pad.door_world_pos()
		var dist := Vector2(player.global_position.x - dp.x, player.global_position.z - dp.z).length()
		var ok := dist <= LOUNGE_INTERACT_DIST and absf(player.global_position.y - pad.global_position.y) < 1.6
		if not ok and current_prop == null and player.is_on_floor():
			ok = Vector2(player.global_position.x - dp.x, player.global_position.z - dp.z).length() <= 2.5 and absf(player.global_position.y - pad.global_position.y) < 0.8
		if ok:
			if Time.get_ticks_msec() < _lounge_locked_until:
				return
			_lounge_locked_until = Time.get_ticks_msec() + 500
			if current_prop != null and is_instance_valid(current_prop):
				current_prop.on_cat_left(player)
				current_prop = null
			player.set_control(false)
			AudioDir.play_sfx("door", 1, -4.0)
			lounge_requested.emit(str(pad.get_meta("lounge_id", "")))

func _lounge_pad_near() -> SafePad:
	var best: SafePad = null
	var best_d := 1e9
	for seq in _pads:
		var pad = _pads[seq]
		if pad == null or not is_instance_valid(pad) or pad.kind != "mid" or not pad.has_lounge:
			continue
		var d := Vector2(player.global_position.x - pad.global_position.x, player.global_position.y - pad.global_position.y).length()
		if absf(player.global_position.y - pad.global_position.y) < 2.2 and d < best_d:
			best_d = d
			best = pad
	return best

# ============================================================================
# Respawn
# ============================================================================

func _request_respawn(reason: String = "fall") -> void:
	if _respawning or _finished:
		return
	_respawning = true
	player.set_control(false)
	player._last_floor_collider = null
	AudioDir.play_sfx("respawn", 1, -5.0)
	if current_prop != null and is_instance_valid(current_prop):
		current_prop.on_cat_left(player)
		current_prop = null
	Game.toast(Loc.t("toast.chase_caught") if reason == "lava" else Loc.t("toast.respawn"), "warning")
	await get_tree().create_timer(0.24, false).timeout
	if not is_inside_tree():
		return
	_reset_from_checkpoint()
	# checkpoint section/logical index for the HUD + camera
	var cp_o := _ord(_cp_seq)
	if cp_o != _cur_ordinal:
		_cur_ordinal = cp_o
		section_ordinal = cp_o
		section_idx = _logical_of(cp_o)
		section = Catalog.SECTIONS[section_idx]
		theme = Catalog.theme(str(section["theme"]))
		Game.set_section(section_idx)
		_set_theme_visual(str(section["theme"]), true)
	_cam_bound_o = -999
	_update_camera_bounds()
	lava_y = checkpoint_y - LAVA_START_GAP
	if lava_plane != null:
		lava_plane.position.y = lava_y
	if lava_light != null:
		lava_light.position.y = lava_y + 0.6
	player.spawn_at(checkpoint_pos, checkpoint_yaw, camera)
	camera.yaw = _cp_cam_yaw
	camera.snap()
	player.set_control(true)
	_respawning = false
	_caught_grace = 1.2
	_scope_dirty = true
	respawned.emit(checkpoint_pad, reason)

# ============================================================================
# Coins
# ============================================================================

func _collect_coin(seq: int) -> void:
	if not _coins.has(seq):
		return
	var c: Dictionary = _coins[seq]
	if bool(c.get("collected", false)):
		return
	c["collected"] = true
	_collected[seq] = true
	var node: Node3D = c["node"]
	AudioDir.play_coin()
	AudioDir.play_ui("success")
	Save.begin_batch()
	Game.notify_coin_collected()
	Save.end_batch(false)
	Save.schedule_save()
	for k in 5:
		var s := MeshKit.sphere(node.get_parent(), node.position, Vector3(0.06, 0.06, 0.06), MeshKit.mat(Color("#FFE58A"), {"emission": Color("#FFE58A"), "emission_energy": 2.2, "unshaded": true}), Vector3.ZERO, false, 10)
		var a := TAU * float(k) / 5.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(s, "position", node.position + Vector3(cos(a) * 0.45, 0.32 + 0.1 * float(k % 2), sin(a) * 0.45), 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "scale", Vector3.ZERO, 0.32).set_delay(0.1)
		tw.chain().tween_callback(s.queue_free)
	node.queue_free()
	_coins.erase(seq)

# ============================================================================
# Per-frame
# ============================================================================

func _update_camera_bounds() -> void:
	if camera == null or not is_instance_valid(camera):
		return
	var o := _ord(_cur_seq)
	if o == _cam_bound_o:
		return
	_cam_bound_o = o
	var by := float(o) * BAND_H
	# Camera bounds are a touch wider than the walkable room so the chase camera can sit
	# inside the front wall (z max ~6.87 < wall 6.9) instead of snapping close at the start.
	camera.set_room_bounds(AABB(Vector3(-5.6, by - 0.9, -7.32), Vector3(11.2, 12.7, 14.58)))

func _physics_process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	_frame_i += 1
	_t += delta
	_caught_grace = maxf(0.0, _caught_grace - delta)
	if _finished:
		return
	if not _respawning:
		var pp := player.global_position
		# coins (only near the cat; live set is small)
		for seq in _coins.keys():
			var c: Dictionary = _coins[seq]
			if bool(c.get("collected", false)):
				continue
			var cp: Vector3 = c["pos"]
			if Vector2(pp.x - cp.x, pp.z - cp.z).length() < 0.72 and absf((pp.y + 0.35) - cp.y) < 1.15:
				_collect_coin(seq)
		# track current prop / release on air; pads touched while walking
		var col: Object = player._last_floor_collider if player.is_on_floor() else null
		if player.is_on_floor():
			var p_now := _prop_from_collider(col)
			if p_now != current_prop:
				if current_prop != null and is_instance_valid(current_prop):
					current_prop.on_cat_left(player)
				current_prop = p_now
			if p_now == null and col != null:
				var pad_now := _safe_pad_from_collider(col)
				if pad_now != null:
					_touch_pad(pad_now)
				var seq_now := seq_from_collider(col)
				if seq_now > _cur_seq:
					_cur_seq = seq_now
		else:
			if current_prop != null and is_instance_valid(current_prop):
				current_prop.on_cat_left(player)
				current_prop = null
		# streaming: one node per frame ahead; periodic cleanup below lava
		_stream_step()
		_cleanup_tick += 1
		if _cleanup_tick >= CLEANUP_EVERY:
			_cleanup_tick = 0
			_cleanup_below_lava()
		if _scope_dirty:
			_sync_current()
		_update_camera_bounds()
		# lava: rises continuously, never lags more than LAVA_TRACK_GAP below the cat
		if mode == "chase" and lava_plane != null:
			if _caught_grace <= 0.0:
				var rise := CHASE_RISE_FINALE if (_cur_ordinal % 32 == 31) else CHASE_RISE
				lava_y += rise * delta
				lava_y = maxf(lava_y, pp.y - LAVA_TRACK_GAP)
			lava_plane.position.y = lava_y
			if lava_light:
				lava_light.position.y = lava_y + 0.5
				lava_light.light_energy = 0.9 if not Settings.is_reduced_effects() else 0.5
			var gap := pp.y - lava_y
			var warn := gap < 2.0 and gap > 0.1
			if warn != _chase_warn:
				_chase_warn = warn
				chase_warning_changed.emit(warn)
			if gap < 0.12 and _caught_grace <= 0.0:
				_request_respawn("lava")
				return
		# out-of-world fall safety (missed jump below the lava / into the shaft)
		if pp.y < lava_y - 1.3 or pp.y < checkpoint_y - 9.0:
			_request_respawn("fall")
			return
		# interaction prompt for the nearest lounge pad
		var prompt := ""
		var lp := _lounge_pad_near()
		if lp != null:
			var dp := lp.door_world_pos()
			var dist := Vector2(pp.x - dp.x, pp.z - dp.z).length()
			if dist <= LOUNGE_INTERACT_DIST + 0.35 and absf(pp.y - lp.global_position.y) < 1.5:
				var lid := str(lp.get_meta("lounge_id", ""))
				var lname := str(Catalog.lounge(lid).get("name", ""))
				var ln := lname
				if Loc.is_fr():
					ln = str(Catalog.lounge(lid).get("name_fr", lname))
				prompt = Loc.t("hud.prompt.enter_lounge", {"name": ln})
		if prompt != _prompt:
			_prompt = prompt
			prompt_changed.emit(prompt)

func _process(delta: float) -> void:
	_t += delta
	if _has_shaft and shaft != null and shaft.has_method("update_fill") and player != null and is_instance_valid(player):
		shaft.call("update_fill", player.global_position)
	# coins spin / bob
	for seq in _coins:
		var c: Dictionary = _coins[seq]
		if bool(c.get("collected", false)):
			continue
		var node: Node3D = c.get("node")
		if node == null or not is_instance_valid(node):
			continue
		node.rotation.y = _t * 2.2 + float(c["phase"])
		node.position.y = float(c["pos"].y) + 0.07 * sin(_t * 2.6 + float(c["phase"]))
	# lava embers drift
	if lava_plane != null and mode == "chase":
		for ch in lava_plane.get_children():
			if ch is Node3D and ch.name.begins_with("Ember_"):
				var ph := float(ch.get_meta("phase", 0.0))
				var bx := float(ch.get_meta("base_x", ch.position.x))
				ch.position.x = bx + sin(_t * 0.8 + ph) * 0.35
				ch.position.y = 0.05 + 0.04 * sin(_t * 1.7 + ph)
	if companion_rig != null and is_instance_valid(companion_rig) and player != null:
		_animate_companion(delta)

func _animate_companion(delta: float) -> void:
	var target := player.global_position - player.rig.global_transform.basis.z * 0.95 + player.rig.global_transform.basis.x * 0.55
	if target.y > player.global_position.y - 0.3:
		target.y = player.global_position.y
	var cur := companion_rig.global_position
	var dist := cur.distance_to(target)
	if dist > 5.5:
		companion_rig.global_position = target
		return
	var spd := 0.0
	if dist > 0.25:
		var new_pos := cur.lerp(target, 1.0 - exp(-5.0 * delta))
		new_pos.y = cur.y
		var vel := (new_pos - cur) / maxf(0.001, delta)
		spd = Vector2(vel.x, vel.z).length()
		companion_rig.global_position = companion_rig.global_position.lerp(new_pos, 0.8)
		if spd > 0.3:
			companion_rig.rotation.y = lerp_angle(companion_rig.rotation.y, atan2(-vel.x, -vel.z), 1.0 - exp(-9.0 * delta))
	companion_rig.set_motion(clampf(spd, 0.0, 4.2), true, 0.0, false)

# ============================================================================
# External hooks for App / QA
# ============================================================================

func activate_prebuilt() -> void:
	## Legacy no-op: there is no prebuilt world/hand-off any more.
	prebuilt = false

func play_emote(id: String) -> void:
	if player != null and is_instance_valid(player):
		if player.play_emote(id, false):
			AudioDir.play_emote(id)

func trigger_meow() -> void:
	if player != null:
		player.trigger_meow()

func camera_measure() -> Dictionary:
	if camera == null or player == null:
		return {}
	return camera.measure_cat_screen(player.global_position, player.rig.visual_height if player.rig else 0.87)

func route_targets() -> Array:
	## Ordered targets for the current section through its boundary pad (global coords).
	var out: Array = []
	if _scope_dirty or layout.is_empty():
		_sync_current()
	for s in layout["slots"]:
		out.append({"pos": s["pos"], "kind": s["type"], "yaw": s["yaw"], "cam_yaw": s["cam_yaw"], "slot": s["slot"]})
	out.append({"pos": layout["exit"]["pos"], "kind": "exit", "yaw": layout["exit"]["yaw"], "cam_yaw": layout["exit"]["cam_yaw"], "slot": -1})
	return out

func set_player_control(on: bool) -> void:
	if player != null and is_instance_valid(player):
		player.set_control(on)

func is_chase_warning() -> bool:
	return _chase_warn

func get_chase_gap() -> float:
	if player == null:
		return 99.0
	return player.global_position.y - lava_y
