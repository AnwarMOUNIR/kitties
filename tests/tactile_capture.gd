extends Node
## Tactile fourth-pass capture harness. HIDDEN DESKTOP ONLY, via tools/hidden_run.ps1:
##   tools/hidden_run.ps1 -Exe <Godot_console.exe> -GameArgLine '--path . res://tests/tactile_capture.tscn -- --only=popit,pinkbar' -Log ... -ErrLog ...
## Renders before/during/after strips of the real prop builders + TactileProp mechanisms
## with the actual legacy rig cat as the weight. Writes PNGs under redo-state/tactile4/captures/.

const OUT_DIR := "res://redo-state/tactile4/captures/"
const FLOOR_Y := -1.16

var _only: Array = []
var _cam: Camera3D
var _stage: Node3D
var _cat: Node3D
var _cat_kind := ""
var _shots: Array = []
var _studio_nodes: Array = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = Array(a.get_slice("=", 1).split(","))
	call_deferred("_run")

func _want(name: String) -> bool:
	return _only.is_empty() or _only.has(name) or _only.has("all")

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _theme(theme_id: String) -> Dictionary:
	return Catalog.theme(theme_id)

func _build_studio(theme_id: String, wall_back := false) -> void:
	var t := _theme(theme_id)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(str(t.get("wall_b", "#EAD3BC")))
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(str(t.get("ambient_color", "#FFF1E2")))
	env.ambient_light_energy = float(t.get("ambient_energy", 0.6))
	env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.86
	env.tonemap_white = 5.0
	env.glow_enabled = true
	env.glow_intensity = 0.30
	env.glow_strength = 0.95
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.14
	env.glow_hdr_scale = 1.35
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_studio_nodes.append(we)
	var dl := DirectionalLight3D.new()
	dl.rotation_degrees = Vector3(float(t.get("light_pitch", -50.0)), float(t.get("light_yaw", -30.0)), 0.0)
	dl.light_color = Color(str(t.get("light_color", "#FFF2DF")))
	dl.light_energy = float(t.get("key_energy", 1.32))
	dl.shadow_enabled = true
	dl.directional_shadow_max_distance = 26.0
	add_child(dl)
	_studio_nodes.append(dl)
	var ol := OmniLight3D.new()
	ol.position = Vector3(0.0, 2.6, 3.4)
	ol.light_color = Color(str(t.get("light_color", "#FFE9CC")))
	ol.light_energy = 0.35 if float(t.get("ambient_energy", 0.6)) > 0.55 else 0.8
	ol.omni_range = 12.0
	add_child(ol)
	_studio_nodes.append(ol)
	var floor_col: Color = Color(str(t.get("floor_a", "#F6E3C8"))).lerp(Color(str(t.get("wall_a", "#F6E3C8"))), 0.25)
	var fl := MeshKit.soft_box(self, Vector3(0.0, FLOOR_Y - 0.15, 0.0), Vector3(20.0, 0.3, 16.0), MeshKit.paper(floor_col.darkened(0.06), {"roughness": 0.9}), 0.2, Vector3.ZERO, 20, 8, false)
	_studio_nodes.append(fl)
	_stage = Node3D.new()
	_stage.name = "TactileStage"
	add_child(_stage)
	_cam = Camera3D.new()
	add_child(_cam)
	_cam.fov = 36.0
	_cam.current = true

func _clear_stage() -> void:
	if _stage != null:
		for c in _stage.get_children():
			_stage.remove_child(c)
			c.queue_free()
	for sn in _studio_nodes:
		if sn != null and is_instance_valid(sn):
			remove_child(sn)
			sn.queue_free()
	_studio_nodes.clear()
	_cat = null
	_shots.clear()

func _look_from(pos: Vector3, target: Vector3, fov: float = 36.0) -> void:
	_cam.position = pos
	_cam.fov = fov
	_cam.look_at(target, Vector3.UP)

func _shot(name: String) -> void:
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var abs_path := ProjectSettings.globalize_path(OUT_DIR + name + ".png")
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var err := img.save_png(abs_path)
	_shots.append(name)
	print("TACTILE_SHOT ", name, " err=", err)

func _spawn(fam: String, variant: String, theme: String, landing: int = 0) -> TactileProp:
	var p: TactileProp = PropFactory.build(fam, variant, theme, landing, Vector3(0.0, 0.0, -1.0))
	_stage.add_child(p)
	p.position = Vector3.ZERO
	return p

func _bounds_min_y(p: Node3D) -> float:
	var inv := p.global_transform.affine_inverse()
	var min_y := 99.0
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		var m3: MeshInstance3D = mi
		if not m3.is_visible_in_tree():
			continue
		var rel: Transform3D = inv * m3.global_transform
		var ab: AABB = rel * m3.get_aabb()
		min_y = minf(min_y, ab.position.y)
	return min_y

func _add_pedestal(p: Node3D, theme_id: String, shrink: float = 0.82) -> void:
	var t := _theme(theme_id)
	var bottom := _bounds_min_y(p)
	if bottom > FLOOR_Y + 0.05:
		var h := (FLOOR_Y - bottom)
		var top_col: Color = Color(str(t.get("steel", "#D9C4A8"))).lerp(Color(str(t.get("wall_a", "#EAD3BC"))), 0.35)
		var ped := MeshKit.soft_box(_stage, Vector3(p.position.x, bottom - h * 0.5 + 0.01, p.position.z), Vector3(p.top_size.x * shrink, h, p.top_size.y * shrink), MeshKit.paper(top_col.darkened(0.12), {"roughness": 0.78}), 0.28, Vector3.ZERO, 24, 8)
		ped.name = "Pedestal"
		ped.set_meta("pedestal", true)
		MeshKit.soft_box(_stage, Vector3(p.position.x, bottom - 0.03, p.position.z), Vector3(p.top_size.x * (shrink + 0.08), 0.06, p.top_size.y * (shrink + 0.08)), MeshKit.paper(top_col.lightened(0.2), {"roughness": 0.7}), 0.4, Vector3.ZERO, 22, 6, false)

func _pick_cat(kind: String) -> CatRig:
	var cid := "tigrou"
	if kind == "mochi":
		cid = "mochi"
	elif kind == "flocon":
		cid = "flocon"
	var rig: CatRig = CatBuilder.build(Catalog.cat(cid), {"preview": true})
	rig.preview_mode = true
	rig.rotation.y = PI
	_stage.add_child(rig)
	return rig

func _place_cat(local_on_prop: Vector3, prop: Node3D) -> void:
	if _cat == null or not is_instance_valid(_cat):
		_cat = _pick_cat(_cat_kind)
	(_cat as Node3D).global_position = prop.to_global(local_on_prop)

func _cat_away(side: float = 1.9) -> void:
	if _cat != null and is_instance_valid(_cat):
		(_cat as Node3D).global_position = Vector3(side, FLOOR_Y, 0.35)
		(_cat as Node3D).rotation.y = PI * 0.85

func _contact(p: TactileProp, local_pos: Vector3, land: bool, strength: float = 1.0, move_cat: bool = true) -> void:
	if move_cat:
		_place_cat(Vector3(local_pos.x, 0.0, local_pos.z), p)
	p.handle_contact(_cat, p.to_global(local_pos), land, strength)

# ---------------------------------------------------------------------------
# Scenario runners
# ---------------------------------------------------------------------------

func _run() -> void:
	get_window().size = Vector2i(1280, 900)
	await get_tree().process_frame
	if _want("popit"):
		await _scenario_popit("pop-it-stair-panel", "popit")
		await _scenario_popit("pop-it-wheel-arch", "popit-wheel")
	if _want("pinkbar"):
		await _scenario_pinkbar()
	if _want("wafer"):
		await _scenario_wafer()
	if _want("butter"):
		await _soft_scenario("butter", "wrapped-butter", "butter-stair-slab", "butter-bakery", Vector3(0.22, 0.0, 0.18), "tigrou")
	if _want("cracked_butter"):
		await _soft_scenario("cracked_butter", "wrapped-butter", "cracked-butter-island", "butter-bakery", Vector3(0.18, 0.0, 0.12), "tigrou")
	if _want("dough"):
		await _soft_scenario("dough", "dough-rolling-pin", "proofing-dough-pads", "butter-bakery", Vector3(0.20, 0.0, 0.20), "miette")
	if _want("gummy"):
		await _soft_scenario("gummy", "gummy-wafer-buttons", "gummy-bounce-pad", "candy-factory", Vector3(0.30, 0.0, 0.10), "citron")
	if _want("boba"):
		await _soft_scenario("boba", "boba-jelly", "pearl-jelly-pad", "kiwi-boba", Vector3(0.15, 0.0, 0.10), "flocon")
	if _want("bee"):
		await _soft_scenario("bee", "bee-jellies-honey", "bee-jelly-hop-pads", "honey-keyboard", Vector3(0.62, 0.0, 0.42), "tigrou")
	if _want("kiwi"):
		await _soft_scenario("kiwi", "kiwi-cup", "kiwi-cup", "kiwi-boba", Vector3(0.20, 0.0, 0.15), "flocon")
	if _want("honey"):
		await _soft_scenario("honey", "honeycomb-keys", "honey-drop-turn", "honey-keyboard", Vector3(0.10, 0.0, 0.10), "tigrou")
	if _want("rigid"):
		await _soft_scenario("rigid", "boiler-hot-plates", "moving-boiler-plate", "larrys-boiler", Vector3(0.10, 0.0, 0.10), "tigrou")
	if _want("heartbox"):
		await _scenario_heartbox()
	print("TACTILE_CAPTURE_DONE scenarios_shots=", _shots.size())
	get_tree().quit(0)

func _soft_log(tag: String, phase: String, p: TactileProp) -> void:
	var info := ""
	for k in ["top_node", "bounce_node"]:
		var n = p.state.get(k)
		if n is Node3D and is_instance_valid(n):
			info += " %s[pos_y=%.3f scale_y=%.3f]" % [k, (n as Node3D).position.y, (n as Node3D).scale.y]
	var roots: Array = []
	for r in p._squish_roots:
		if r is Node3D and is_instance_valid(r):
			roots.append("%s:%.3f/%.3f" % [str((r as Node3D).name), (r as Node3D).position.y, (r as Node3D).scale.y])
	print("TACTILE_SOFT ", tag, " phase=", phase, " deform_s=", "%.3f" % float(p.get_meta("deform_s", 0.0)), info, " roots=[", ", ".join(roots), "]")

func _soft_scenario(tag: String, fam: String, variant: String, theme: String, stand: Vector3, cat_kind: String) -> void:
	_clear_stage()
	_build_studio(theme)
	_cat_kind = cat_kind
	var p := _spawn(fam, variant, theme, 0)
	_add_pedestal(p, theme)
	_look_from(Vector3(0.46, 2.36, 3.44), Vector3(0.0, -0.22, 0.06), 34.0)
	if tag == "rigid" or tag == "honey":
		_look_from(Vector3(0.52, 2.60, 3.86), Vector3(0.0, -0.26, 0.04), 34.0)
	await _shot(tag + "-1-before")
	_soft_log(tag, "before", p)
	_contact(p, Vector3(stand.x, 0.02, stand.z), true, 1.0)
	await _wait(0.11)
	await _shot(tag + "-2-landed")
	_soft_log(tag, "landed", p)
	await _wait(0.75)
	await _shot(tag + "-3-standing")
	_soft_log(tag, "standing", p)
	# small step shift to show weight stays engaged (and step ripple)
	_contact(p, Vector3(stand.x - 0.14, 0.02, stand.z - 0.06), false, 0.85)
	await _wait(0.34)
	await _shot(tag + "-4-stepped")
	_soft_log(tag, "stepped", p)
	p.on_cat_left(_cat)
	_cat_away()
	await _wait(0.22)
	await _shot(tag + "-5-recovering")
	_soft_log(tag, "recovering", p)
	await _wait(0.75)
	await _shot(tag + "-5-after")
	_soft_log(tag, "after", p)
	_clear_stage()

func _scenario_popit(variant: String, tag: String) -> void:
	_clear_stage()
	_build_studio("toy-cupboard")
	_cat_kind = "mochi"
	var p := _spawn("pop-it-panel", variant, "toy-cupboard", 0)
	_add_pedestal(p, "toy-cupboard")
	_look_from(Vector3(0.55, 3.05, 4.35), Vector3(0.0, -0.12, 0.08), 34.0)
	await _shot(tag + "-1-before")
	var bubbles: Array = p.state["bubbles"]
	var cols := int(p.state["cols"])
	var rows := int(p.state["rows"])
	var press_ids: Array = []
	if cols >= 7:
		press_ids = [9, 10, 11, 12, 16]
	else:
		press_ids = [6, 7, 8, 11]
	for id in press_ids:
		var b: Dictionary = bubbles[int(id)]
		var lp := Vector3(float(b["x"]), 0.0, float(b["z"]))
		_contact(p, lp, int(id) == int(press_ids[0]), 1.0)
		await _wait(0.22)
	# park the cat at the front-right corner bubble (stepped, so it flips in too)
	var corner_i := rows * cols - 1
	var cb: Dictionary = bubbles[corner_i]
	_contact(p, Vector3(float(cb["x"]), 0.0, float(cb["z"])), false, 0.8)
	await _wait(0.42)
	await _shot(tag + "-2-pressed")
	_look_from(Vector3(0.20, 1.72, 2.30), Vector3(0.0, 0.05, 0.30), 33.0)
	await _wait(0.08)
	await _shot(tag + "-2b-pressed-close")
	# toggle back out: re-press three of them, press one new one, and step off the corner bubble
	var toggle_ids: Array = press_ids.slice(0, 3)
	toggle_ids.append(14)
	for id in toggle_ids:
		var b2: Dictionary = bubbles[int(id)]
		_contact(p, Vector3(float(b2["x"]), 0.0, float(b2["z"])), true, 1.0)
		await _wait(0.22)
	_contact(p, Vector3(float(cb["x"]), 0.0, float(cb["z"])), false, 0.8)
	await _wait(0.42)
	_look_from(Vector3(0.55, 3.05, 4.35), Vector3(0.0, -0.12, 0.08), 34.0)
	await _shot(tag + "-3-repressed")
	_look_from(Vector3(0.20, 1.72, 2.30), Vector3(0.0, 0.05, 0.30), 33.0)
	await _wait(0.08)
	await _shot(tag + "-3b-repressed-close")
	# write per-bubble state evidence
	var pressed_ids: Array = []
	for i in bubbles.size():
		if bool(bubbles[i].get("pressed", false)):
			pressed_ids.append(i)
	print("TACTILE_POPIT ", variant, " cols=", cols, " rows=", rows, " pressed=", pressed_ids, " contact_count=", p.contact_count)
	_clear_stage()

func _scenario_pinkbar() -> void:
	_clear_stage()
	_build_studio("candy-factory")
	_cat_kind = "ombre"
	var p := _spawn("heart-chocolate-crack", "crackable-pink-bar", "candy-factory", 0)
	_add_pedestal(p, "candy-factory")
	_look_from(Vector3(0.65, 3.05, 4.55), Vector3(0.0, -0.42, 0.0), 36.0)
	await _shot("pinkbar-1-before")
	_contact(p, Vector3(0.10, 0.02, 0.12), true, 1.0)
	await _wait(0.42)
	await _shot("pinkbar-2-crack1")
	await _wait(0.25)
	_contact(p, Vector3(0.12, 0.02, 0.10), true, 1.0)
	await _wait(0.42)
	await _shot("pinkbar-3-crack2")
	print("TACTILE_PINKBAR before collapse hits=", p.state.get("hits"), " stage=", p.state.get("stage"), " collapse_in_ms=", int(p.state.get("collapse_at", 0)) - Time.get_ticks_msec())
	# stay on it to show the floor gives way after the telegraphed grace
	await _wait(1.05)
	await _shot("pinkbar-4-warn")
	print("TACTILE_PINKBAR warn hits=", p.state.get("hits"), " stage=", p.state.get("stage"), " chunks=", p.state.get("break_chunks", []).size())
	# cat hops off during the grace window (fair play), then the bar breaks behind it
	p.on_cat_left(_cat)
	_cat_away(-1.95)
	var until := int(p.state.get("collapse_at", 0)) - Time.get_ticks_msec()
	if until > 0:
		await _wait(float(until) / 1000.0 + 0.22)
	await _shot("pinkbar-5-broken")
	await _wait(0.85)
	await _shot("pinkbar-6-fallen")
	var chunks_info: Array = []
	for c in p.state.get("break_chunks", []):
		var cn = c.get("node")
		if cn is Node3D and is_instance_valid(cn):
			chunks_info.append("%s:y=%.2f,vis=%s" % [str((cn as Node3D).name), (cn as Node3D).position.y, str((cn as Node3D).visible)])
	print("TACTILE_PINKBAR after collapse collapsed=", p.state.get("collapsed"), " intact_visible=", p.state["intact_node"].visible, " hollow_visible=", p.state["break_hollow"].visible, " chunks=[", ", ".join(chunks_info), "] colliders_off=", p.colliders.all(func(c): return c.collision_layer == 0))
	_clear_stage()

func _scenario_wafer() -> void:
	_clear_stage()
	_build_studio("candy-factory")
	_cat_kind = "citron"
	var p := _spawn("gummy-wafer-buttons", "wafer-collapse-relay", "candy-factory", 0)
	_add_pedestal(p, "candy-factory")
	_look_from(Vector3(0.65, 3.05, 4.55), Vector3(0.0, -0.42, 0.0), 36.0)
	await _shot("wafer-1-before")
	# land on the LEFT wafer column: it cracks/sags and stays as the island under the cat
	_contact(p, Vector3(-0.78, 0.02, 0.02), true, 1.0)
	await _wait(0.15)
	await _shot("wafer-2-cracked")
	await _wait(0.24)
	await _shot("wafer-3-breaking")
	await _wait(0.55)
	await _shot("wafer-4-island")
	print("TACTILE_WAFER island hits=", p.state.get("wafer_hits"), " broken_cols=", p.state.get("wafer_col_broken"), " done=", p.state.get("wafer_done"), " colliders_layers=", p.colliders.map(func(c): return c.collision_layer))
	# hop off: the surviving island collapses behind the cat
	p.on_cat_left(_cat)
	_cat_away(1.95)
	await _wait(0.42)
	await _shot("wafer-5-collapsing")
	await _wait(0.75)
	await _shot("wafer-6-collapsed")
	print("TACTILE_WAFER done hits=", p.state.get("wafer_hits"), " broken_cols=", p.state.get("wafer_col_broken"), " done=", p.state.get("wafer_done"), " collapsed=", p.state.get("collapsed"), " colliders_layers=", p.colliders.map(func(c): return c.collision_layer))
	_clear_stage()

func _scenario_heartbox() -> void:
	_clear_stage()
	_build_studio("candy-factory")
	_cat_kind = "ombre"
	var p := _spawn("heart-chocolate-crack", "heart-box-landing-pad", "candy-factory", 0)
	_add_pedestal(p, "candy-factory")
	_look_from(Vector3(0.52, 2.85, 4.15), Vector3(0.0, -0.30, 0.06), 35.0)
	await _shot("heartbox-1-before")
	_contact(p, Vector3(0.06, 0.02, 0.10), true, 1.0)
	await _wait(0.22)
	await _shot("heartbox-2-snapped")
	await _wait(0.55)
	await _shot("heartbox-3-after")
	var sl: Array = []
	for c in p.state.get("snap_chunks", []):
		var n = c.get("node")
		if n is Node3D and is_instance_valid(n):
			sl.append("%s:y=%.2f,rot_z=%.2f,broken=%s" % [str((n as Node3D).name), (n as Node3D).position.y, (n as Node3D).rotation.z, str(c.get("broken"))])
	print("TACTILE_HEARTBOX snap halves=[", ", ".join(sl), "] candy_pos_y=", p.state["candy_node"].position.y)
	_clear_stage()
