extends Node
## Evidence capture runner (source builds; hidden desktop only):
##   --qa-evidence --only=props,themes,catscenes,lounges --out redo-state/evidence/raw
## Produces raw 1920x1080 captures from the real game: 18 prop family galleries, in-game
## prop/signature captures using real player input, 32 theme section starts, 14 cat
## in-game shots and 4 walkable lounges. Board composition happens offline in tools/.

var out_root := "redo-state/evidence/raw"
var only: PackedStringArray = []
var _shell: Node = null

func _ready() -> void:
	for i in OS.get_cmdline_user_args().size():
		var a := OS.get_cmdline_user_args()[i]
		if a.begins_with("--only="):
			only = a.get_slice("=", 1).split(",")
		elif a == "--only" and i + 1 < OS.get_cmdline_user_args().size():
			only = OS.get_cmdline_user_args()[i + 1].split(",")
		elif a.begins_with("--out="):
			out_root = a.get_slice("=", 1)
		elif a == "--out" and i + 1 < OS.get_cmdline_user_args().size():
			out_root = OS.get_cmdline_user_args()[i + 1]
	call_deferred("_run")

func _want(n: String) -> bool:
	return only.is_empty() or only.has(n)

func _abs(p: String) -> String:
	return p if p.is_absolute_path() else ProjectSettings.globalize_path("res://").path_join(p).simplify_path()

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(rel: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := _abs(out_root).path_join(rel)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := img.save_png(path)
	print("EV_SHOT ", rel, " ", img.get_size(), " err=", err)

func _run() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_size(Vector2i(1920, 1080))
		await _frames(2)
	print("EVIDENCE_BEGIN only=", only)
	Save.data["seen_onboarding"] = true
	Save.data["owned_cats"] = ["tigrou", "mochi"]
	Save.data["coins"] = 420
	Save.data["equipped"] = {"cat": "tigrou", "head": "", "eyes": "", "body": "", "back": "", "paws": "", "trail": "sparkle"}
	Save.data["companion"] = {"enabled": true, "cat": "mochi"}
	if _want("propboards"):
		await _capture_prop_boards()
	if _want("propingame"):
		await _capture_prop_ingame()
	if _want("themes"):
		await _capture_themes()
	if _want("catscenes"):
		await _capture_catscenes()
	if _want("emotes"):
		await _capture_emotes()
	if _want("lounges"):
		await _capture_lounges()
	print("EVIDENCE_DONE")
	get_tree().quit(0)

# ===========================================================================
# Prop galleries (all variants, clean studio stage)
# ===========================================================================

func _prop_stage(theme_id: String, family_id: String) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#E9C79E")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#FFF0DC")
	env.ambient_light_energy = 0.36
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.78
	env.glow_enabled = true
	env.glow_intensity = 0.18
	env.glow_bloom = 0.02
	env.ssao_enabled = true
	env.ssao_intensity = 1.6
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var cam := Camera3D.new()
	cam.fov = 36.0
	cam.position = Vector3(0, 2.25, 4.5)
	root.add_child(cam)
	cam.look_at(Vector3(0, 0.56, -0.25), Vector3.UP)
	cam.current = true
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46, -28, 0)
	sun.light_energy = 0.82
	sun.light_color = Color("#FFF3E2")
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.75
	sun.shadow_blur = 1.6
	sun.directional_shadow_max_distance = 16.0
	root.add_child(sun)
	var fill := OmniLight3D.new()
	fill.position = Vector3(-1.6, 2.2, 2.2)
	fill.light_energy = 0.42
	fill.light_color = Color("#FFE8CC")
	fill.omni_range = 7.0
	root.add_child(fill)
	# neutral warm studio shell
	var chk: Shader = load("res://game/rooms/checker.gdshader")
	var wm := ShaderMaterial.new()
	wm.shader = chk
	var th: Dictionary = Catalog.theme(theme_id)
	var accent := Color(str(th.get("accent", "#E8577E")))
	var wall_a := Color("#F4D7B0").lerp(accent, 0.14)
	var wall_b := Color("#E9C396").lerp(accent, 0.18)
	wm.set_shader_parameter("color_a", wall_a)
	wm.set_shader_parameter("color_b", wall_b)
	wm.set_shader_parameter("grout_color", Color("#FFF0D8"))
	wm.set_shader_parameter("tile_size", 0.48)
	wm.set_shader_parameter("grout_width", 0.028)
	wm.set_shader_parameter("grout_strength", 0.3)
	wm.set_shader_parameter("roughness", 0.9)
	var fm := ShaderMaterial.new()
	fm.shader = chk
	fm.set_shader_parameter("color_a", Color("#F8E1C2"))
	fm.set_shader_parameter("color_b", Color("#F0D2AC").lerp(accent, 0.08))
	fm.set_shader_parameter("grout_color", Color("#FFF0D8"))
	fm.set_shader_parameter("tile_size", 0.48)
	fm.set_shader_parameter("grout_width", 0.028)
	fm.set_shader_parameter("grout_strength", 0.3)
	fm.set_shader_parameter("roughness", 0.7)
	for spec in [[Vector2(11, 9), fm, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.3))], [Vector2(11, 5.6), wm, Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)), Vector3(0, 2.8, -2.65))], [Vector2(9, 5.6), wm, Transform3D(Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)), Vector3(-5.25, 2.8, 0.3))], [Vector2(9, 5.6), wm, Transform3D(Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)), Vector3(5.25, 2.8, 0.3))]]:
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = spec[0]
		mi.mesh = pm
		mi.material_override = spec[1]
		mi.transform = spec[2]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	# 2x2 pedestals
	for px in [-1.08, 1.08]:
		for pz in [0.58, -1.2]:
			MeshKit.cylinder(root, Vector3(px, 0.11, pz), 0.80, 0.22, MeshKit.mat(Color("#F2D6B0"), {"roughness": 0.6}), Vector3.ZERO, 0.84, 36)
			MeshKit.torus(root, Vector3(px, 0.225, pz), 0.68, 0.82, MeshKit.mat(accent.lerp(Color("#F6DFC0"), 0.42), {"roughness": 0.55}), Vector3.ZERO, false)
	return root

func _capture_prop_boards() -> void:
	var families: Array = Catalog.FAMILIES if Catalog.get("FAMILIES") != null else Catalog.FAMILY_BY_ID.values()
	for f in families:
		var fid := str(f["id"])
		var variants: Array = f.get("variants", [])
		var theme_id := str(f.get("theme", "toy-cupboard"))
		var stage := _prop_stage(theme_id, fid)
		var pos := [Vector3(-1.08, 0.23, 0.58), Vector3(1.08, 0.23, 0.58), Vector3(-1.08, 0.23, -1.2), Vector3(1.08, 0.23, -1.2)]
		for i in mini(4, variants.size()):
			var p: TactileProp = PropFactory.build(fid, str(variants[i]), theme_id, i, Vector3(0, 0, -1))
			p.position = pos[i]
			p.rotation.y = 0.34
			p.scale = Vector3(0.64, 0.64, 0.64)
			for c in p.colliders:
				if c != null and is_instance_valid(c):
					c.collision_layer = 0
			stage.add_child(p)
		await _wait(0.5)
		await _shot("props/%s.png" % fid)
		stage.queue_free()
		await _frames(3)

# ===========================================================================
# In-game prop / cat captures with the real player controller
# ===========================================================================

func _find_family_slot(fid: String) -> Dictionary:
	## Fourth pass: landing nodes are a continuous stream (seq = section*STEPS + 1 + slot).
	var best := {}
	for sec in Catalog.SECTIONS:
		var sidx := int(sec.get("index", 0))
		var lay: Dictionary = SectionLayout.build(sec)
		for s in lay["slots"]:
			if str(s.get("type", "")) == "prop" and str(s.get("family", "")) == fid:
				var seq := sidx * GameplayWorld.STEPS + 1 + int(s["slot"])
				if best.is_empty() or seq < int(best["seq"]):
					best = {"section": sidx, "slot": int(s["slot"]), "landing": int(s.get("landing_index", 0)), "seq": seq}
		if not best.is_empty():
			break
	return best

func _drive_until_family(world: GameplayWorld, fid: String, max_sec: float = 16.0) -> bool:
	# Real-input bot (same edge-walk + air-brake logic as route_test): climbs the
	# continuous stream until standing on a landing of the requested prop family.
	var frames := 0
	var max_frames := int(max_sec * 60.0)
	var jump_hold := 0
	var ground_frames := 0
	var standing_seq: int = int(world.stream_state()["checkpoint_seq"])
	_ev_release()
	Input.action_release("jump")
	await _wait(0.15)
	while frames < max_frames:
		await get_tree().physics_frame
		frames += 1
		if not is_instance_valid(world) or world.player == null:
			break
		if bool(world.get("_respawning")) or not world.player.control_enabled:
			_ev_release()
			Input.action_release("jump")
			jump_hold = 0
			ground_frames = 0
			standing_seq = int(world.stream_state()["checkpoint_seq"])
			continue
		var player: PlayerController = world.player
		var p: Vector3 = player.global_position
		var on_floor: bool = player.is_on_floor()
		var col = player._last_floor_collider if on_floor else null
		if on_floor and col != null:
			var s_now: int = int(world.seq_from_collider(col))
			if s_now >= 0:
				standing_seq = s_now
				ground_frames += 1
			var prop: TactileProp = world._prop_from_collider(col)
			if prop != null and prop.family_id == fid:
				_ev_release()
				Input.action_release("jump")
				return true
		elif not on_floor:
			ground_frames = 0
		var target_seq: int = standing_seq + 1
		var info: Dictionary = world.node_info(target_seq)
		if info.is_empty():
			continue
		var tpos: Vector3 = info["pos"]
		var to: Vector3 = tpos - p
		var flat := Vector3(to.x, 0.0, to.z)
		var dist: float = flat.length()
		var dir: Vector3 = flat / dist if dist > 0.001 else Vector3.ZERO
		var yaw_to := atan2(flat.x, -flat.z) if dist > 0.05 else world.camera.yaw
		if on_floor:
			world.camera.yaw = yaw_to
			var rect := _ev_rect(world, col)
			var ed := _ev_edge(rect, p, dir) if not rect.is_empty() else 0.35
			var jumping := Input.is_action_pressed("jump")
			if ground_frames >= 3 and not jumping and jump_hold == 0 and (dist <= 1.45 or ed <= 0.48):
				Input.action_press("jump")
				jump_hold = 16
				ground_frames = 0
			_ev_move(flat, world.camera.yaw, 1.0)
			if jump_hold > 0:
				jump_hold -= 1
				if jump_hold == 0:
					Input.action_release("jump")
		else:
			if jump_hold > 0:
				jump_hold -= 1
				if jump_hold == 0:
					Input.action_release("jump")
			var dy: float = tpos.y - p.y
			var vy: float = player.velocity.y
			var disc: float = vy * vy + 42.0 * dy
			var t_land: float = 0.16
			if disc >= 0.0:
				t_land = maxf(0.08, (vy + sqrt(disc)) / 21.0)
			var vdes: Vector3 = flat / maxf(t_land, 0.10)
			var sp: float = vdes.length()
			if sp > 4.2:
				vdes = vdes * (4.2 / sp)
			if dist < 0.16:
				vdes = Vector3.ZERO
			var vcur := Vector3(player.velocity.x, 0.0, player.velocity.z)
			var dv := vdes - vcur
			_ev_release()
			if dv.length() > 0.18 and dist > 0.12:
				world.camera.yaw = atan2(dv.x, -dv.z)
				Input.action_press("move_forward", clampf(dv.length() / 2.2, 0.25, 1.0))
		# fall safety: respawn inside stream world resets via checkpoint_seq on next loop
		if p.y < float(world.get("lava_y")) - 0.1:
			break
	_ev_release()
	Input.action_release("jump")
	return false

func _ev_release() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		Input.action_release(a)

func _ev_move(flat: Vector3, cam_yaw: float, strength: float) -> void:
	var dist := flat.length()
	_ev_release()
	if dist < 0.03:
		return
	var dir := flat / dist
	var fwd := Vector3(sin(cam_yaw), 0.0, -cos(cam_yaw))
	var right := Vector3(cos(cam_yaw), 0.0, sin(cam_yaw))
	var lx: float = dir.dot(right)
	var ly: float = dir.dot(fwd)
	if ly > 0.10:
		Input.action_press("move_forward", clampf(ly * strength, 0.0, 1.0))
	elif ly < -0.10:
		Input.action_press("move_back", clampf(-ly * strength, 0.0, 1.0))
	if lx > 0.10:
		Input.action_press("move_right", clampf(lx * strength, 0.0, 1.0))
	elif lx < -0.10:
		Input.action_press("move_left", clampf(-lx * strength, 0.0, 1.0))

func _ev_rect(world: GameplayWorld, col) -> Dictionary:
	if col == null or not is_instance_valid(col):
		return {}
	var cs: CollisionShape3D = null
	for ch in col.get_children():
		if ch is CollisionShape3D:
			cs = ch
			break
	if cs == null:
		return {}
	var hw := 0.0
	var hd := 0.0
	if cs.shape is BoxShape3D:
		var bs: Vector3 = (cs.shape as BoxShape3D).size
		hw = bs.x * 0.5
		hd = bs.z * 0.5
	elif cs.shape is CylinderShape3D:
		hw = (cs.shape as CylinderShape3D).radius
		hd = hw
	else:
		return {}
	var body: Node3D = col
	var yaw: float = body.global_rotation.y
	var base: Vector3 = body.global_position
	var prop: TactileProp = world._prop_from_collider(col)
	var pad: SafePad = world._safe_pad_from_collider(col)
	var lc: Vector3
	var scl := 1.0
	if prop != null:
		base = prop.global_position
		scl = prop.scale.x
		lc = (col.position + cs.position) * scl
	elif pad != null:
		base = pad.global_position
		lc = cs.position
	else:
		return {}
	hw *= scl
	hd *= scl
	var c := cos(yaw)
	var s := sin(yaw)
	var center := base + Vector3(lc.x * c + lc.z * s, 0.0, -lc.x * s + lc.z * c)
	return {"center": center, "yaw": yaw, "hw": hw, "hd": hd}

func _ev_edge(rect: Dictionary, p: Vector3, dir: Vector3) -> float:
	if rect.is_empty() or dir.length() < 0.05:
		return 0.0
	var yaw: float = float(rect["yaw"])
	var c := cos(yaw)
	var s := sin(yaw)
	var center: Vector3 = rect["center"]
	var dx := p.x - center.x
	var dz := p.z - center.z
	var lx := c * dx - s * dz
	var lz := s * dx + c * dz
	var ux := c * dir.x - s * dir.z
	var uz := s * dir.x + c * dir.z
	var hw: float = float(rect["hw"]) - 0.06
	var hd: float = float(rect["hd"]) - 0.06
	var t := 1e9
	if absf(ux) > 0.0001:
		t = minf(t, ((hw if ux > 0.0 else -hw) - lx) / ux)
	if absf(uz) > 0.0001:
		t = minf(t, ((hd if uz > 0.0 else -hd) - lz) / uz)
	return t

func _new_world(section_idx: int, mode: String = "chase") -> GameplayWorld:
	Game.mode = mode
	Game.section_index = section_idx
	Game.run_awarded = {}
	Game.run_active = true
	var w := GameplayWorld.new()
	add_child(w)
	w.build(section_idx, mode, "start", {"qa_fast": true})
	return w

func _capture_prop_ingame() -> void:
	var families: Array = Catalog.FAMILIES if Catalog.get("FAMILIES") != null else Catalog.FAMILY_BY_ID.values()
	for f in families:
		var fid := str(f["id"])
		var at := _find_family_slot(fid)
		if at.is_empty():
			print("EV_MISS prop ", fid)
			continue
		# equip a signature cat for this family if any
		var prev_cat: String = str(Save.data.get("equipped", {}).get("cat", "tigrou"))
		var sig_cats: Array = f.get("signature_cats", [])
		if not sig_cats.is_empty():
			Save.data["equipped"]["cat"] = str(sig_cats[0])
		var w := _new_world(int(at["section"]), "chase")
		await _wait(1.0)
		var ok := await _drive_until_family(w, fid)
		await _wait(0.42)
		await _shot("props/ingame/%s.png" % fid)
		print("EV_PROP_INGAME ", fid, " section=", at["section"], " ok=", ok)
		Save.data["equipped"]["cat"] = prev_cat
		w.queue_free()
		await _frames(3)

func _capture_catscenes() -> void:
	# Start-of-climb in-game capture for all playable cats + cast.
	for c in Catalog.CATS:
		var cid := str(c["id"])
		Save.data["equipped"]["cat"] = cid
		var w := _new_world(0, "chase")
		await _wait(1.0)
		await _shot("cats/ingame/%s.png" % cid)
		print("EV_CAT_INGAME ", cid)
		w.queue_free()
		await _frames(3)
	# Signature moment capture for each playable cat on its signature prop.
	for c in Catalog.CATS:
		var cid := str(c["id"])
		if not (str(c.get("kind", "")) in ["original", "bonus"]):
			continue
		var fid := str(c.get("signature_prop", ""))
		var at := _find_family_slot(fid)
		if at.is_empty():
			print("EV_MISS cat signature ", cid)
			continue
		Save.data["equipped"]["cat"] = cid
		var w := _new_world(int(at["section"]), "chase")
		await _wait(0.8)
		var ok := await _drive_until_family(w, fid)
		await _wait(0.5)
		await _shot("cats/signature/%s.png" % cid)
		print("EV_CAT_SIGNATURE ", cid, " family=", fid, " section=", at["section"], " ok=", ok)
		w.queue_free()
		await _frames(3)
	Save.data["equipped"]["cat"] = "tigrou"

# ===========================================================================
# Themes (32 section starts)
# ===========================================================================

func _capture_themes() -> void:
	Save.data["equipped"]["cat"] = "tigrou"
	for sec in Catalog.SECTIONS:
		var idx := int(sec.get("index", 0))
		var theme_id := str(sec.get("theme", "toy-cupboard"))
		var sid := str(sec.get("id", "section-%02d" % idx))
		var w := _new_world(idx, "chase")
		await _wait(1.25)
		await _shot("themes/%s/%s.png" % [theme_id, sid])
		w.queue_free()
		await _frames(3)
		print("EV_THEME ", sid)

func _capture_emotes() -> void:
	var st := MenuStage.new()
	add_child(st)
	st.setup("studio", {})
	await _wait(0.5)
	st.show_cat("tigrou", {}, {"emote": "idle", "loop": true, "yaw": 0.18})
	await _wait(0.8)
	for id in Catalog.EMOTE_IDS:
		st.set_cat_emote(str(id), true)
		await _wait(0.55)
		await _shot("emotes/%s.png" % str(id))
		print("EV_EMOTE ", id)
	st.queue_free()
	await _frames(3)

# ===========================================================================
# Lounges (real walkable LoungeWorld + overlay via AppShell)
# ===========================================================================

func _capture_lounges() -> void:
	_shell = load("res://ui/app_shell.gd").new()
	add_child(_shell)
	await _wait(1.6)
	for lid in ["warm-laundry", "rooftop-cafe", "aquarium", "piano-den"]:
		_shell.show_lounge(lid, false)
		await _wait(2.0)
		await _shot("lounges/%s.png" % lid)
		if lid == "warm-laundry" and _shell.overlay != null:
			_shell.overlay._open_treats()
			await _wait(0.5)
			await _shot("lounges/warm-laundry-treats.png")
			_shell.overlay.close_modal()
			await _wait(0.3)
		if lid == "piano-den":
			# capture music corner via overlay action (real notes)
			_shell.overlay._do_action("music")
			await _wait(1.0)
			await _shot("lounges/piano-den-music.png")
		print("EV_LOUNGE ", lid)
	_shell.go_home()
	await _wait(0.5)
