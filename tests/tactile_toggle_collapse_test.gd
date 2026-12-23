extends Node
## Fourth-pass tactile contract test (headless, Dummy audio):
##   Godot_v4.7.2-stable_win64_console.exe --headless --audio-driver Dummy --path . res://tests/tactile_toggle_collapse_test.tscn
## Covers (real TactileProp handlers, real PropFactory builders):
##   A. POP-IT: dome-out -> concave dimple-in -> pop-back-out toggle, visible geometry never vanishes,
##      persistence, step vs landing, respawn reset (fresh build), part_at mapping for every bubble.
##   B. PINK BAR: progressive cracks -> warning grace -> real split (halves + shards tumble, hollow reveals,
##      colliders genuinely off; fair grace >= 2.9 s; grace is uninterrupted).
##   C. WAFER RELAY: landing cracks/sags the cat's column while non-support columns genuinely break and
##      fall (colliders removed per column); last island collapses after the cat hops off; fair support.
##   D. LOOSE CHUNKS: butter crust shards break off; snap-heart chocolate breaks into two halves.
##   E. SQUISH: soft props sustain a visible dent + bulge while the cat stands, dip harder on landing,
##      follow a step, and spring back after on_cat_left; rigid props never deform.

var _fails: Array = []
var _checks := 0
var _root: Node3D
var _cat: Node3D

func _ready() -> void:
	_root = Node3D.new()
	_root.name = "TactileTestRoot"
	add_child(_root)
	_cat = Node3D.new()
	_cat.name = "WeightCat"
	add_child(_cat)
	call_deferred("_run")

func _ok(cond: bool, msg: String) -> bool:
	_checks += 1
	if not cond:
		_fails.append(msg)
		print("FAIL ", msg)
	return cond

func _near(a: float, b: float, eps: float) -> bool:
	return absf(a - b) <= eps

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

## Poll per frame until pred() is true (or timeout); returns elapsed seconds. Wall-clock based.
func _wait_until(pred: Callable, timeout: float = 5.0) -> float:
	var t0 := Time.get_ticks_msec()
	while not bool(pred.call()):
		await get_tree().process_frame
		if Time.get_ticks_msec() - t0 > int(timeout * 1000.0):
			break
	return float(Time.get_ticks_msec() - t0) / 1000.0

func _build(fam: String, variant: String, theme: String, landing: int = 0) -> TactileProp:
	var p: TactileProp = PropFactory.build(fam, variant, theme, landing, Vector3(0.0, 0.0, -1.0))
	_root.add_child(p)
	p.position = Vector3.ZERO
	return p

func _world(p: TactileProp, local_x: float, local_z: float) -> Vector3:
	return p.to_global(Vector3(local_x, 0.02, local_z))

func _contact(p: TactileProp, local_x: float, local_z: float, land: bool, cat: Node3D = null, strength: float = 1.0) -> void:
	var c: Node3D = _cat if cat == null else cat
	c.global_position = p.to_global(Vector3(local_x, 0.0, local_z))
	p.handle_contact(c, _world(p, local_x, local_z), land, strength)

func _free(p: Node) -> void:
	if p != null and is_instance_valid(p):
		p.queue_free()

func _vis_bounds(root: Node3D) -> AABB:
	var inv := root.global_transform.affine_inverse()
	var out := AABB()
	var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m3: MeshInstance3D = mi
		if not m3.is_visible_in_tree():
			continue
		var rel: Transform3D = inv * m3.global_transform
		var ab: AABB = rel * m3.get_aabb()
		out = ab if first else out.merge(ab)
		first = false
	return out

func _vis_mesh_count(root: Node3D) -> int:
	var n := 0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).is_visible_in_tree():
			n += 1
	return n

func _shape_of(c) -> CollisionShape3D:
	for ch in c.get_children():
		if ch is CollisionShape3D:
			return ch
	return null

func _log_has(event: String, family: String, extra_key: String = "", extra_val: String = "") -> bool:
	for e in Game.contact_log:
		if str(e.get("family", "")) == family and str(e.get("event", "")) == event:
			if extra_key == "" or str(e.get(extra_key, "")) == extra_val:
				return true
	return false

# ===========================================================================
# A. POP-IT
# ===========================================================================

func _test_popit() -> void:
	Game.contact_log.clear()
	for variant in ["pop-it-stair-panel", "pop-it-bridge", "pop-it-wheel-arch"]:
		var p := _build("pop-it-panel", str(variant), "toy-cupboard", 0)
		var bubbles: Array = p.state["bubbles"]
		var cols := int(p.state["cols"])
		var rows := int(p.state["rows"])
		var tag: String = "popit/" + str(variant)
		_ok(bubbles.size() == cols * rows, tag + " bubble count != cols*rows")
		# --- initial state + mapping ---
		var init_ok := true
		var map_ok := true
		var geom_ok := true
		for i in bubbles.size():
			var b: Dictionary = bubbles[i]
			var dome: Node3D = b.get("dome")
			var dent: Node3D = b.get("dent")
			var rim: Node3D = b.get("rim")
			if dome == null or dent == null or rim == null or not is_instance_valid(dome) or not is_instance_valid(dent) or not is_instance_valid(rim):
				geom_ok = false
				continue
			if bool(b.get("pressed", true)) or not dome.visible or dent.visible or not rim.visible:
				init_ok = false
			var c := i % cols
			var r := i / cols
			var bx := float(b["x"])
			var bz := float(b["z"])
			if p.part_at(Vector3(bx, 0.0, bz)) != i:
				map_ok = false
			# also check the two corners inside the cell map to the same bubble
			var px0 := float(p.state["panel_x0"])
			var px1 := float(p.state["panel_x1"])
			var pz0 := float(p.state["panel_z0"])
			var pz1 := float(p.state["panel_z1"])
			var cw := (px1 - px0) / float(cols)
			var rd := (pz1 - pz0) / float(rows)
			if p.part_at(Vector3(px0 + cw * (float(c) + 0.08), 0.0, pz0 + rd * (float(r) + 0.06))) != i:
				map_ok = false
			if p.part_at(Vector3(px0 + cw * (float(c) + 0.92), 0.0, pz0 + rd * (float(r) + 0.94))) != i:
				map_ok = false
		_ok(init_ok, tag + " all bubbles must start domed-out (pressed=false, dome visible, dent hidden, ring visible)")
		_ok(map_ok, tag + " part_at mapping must match every row/column of bubbles")
		_ok(geom_ok, tag + " every bubble needs node/dome/dent/rim sub-nodes")
		# visible out-state geometry (domed button, not hidden under strips)
		var b0: Dictionary = bubbles[cols + 2]  # middle row, third column
		var out_bb := _vis_bounds(b0["node"])
		_ok(out_bb.end.y > 0.055, tag + " out dome should rise clearly above the panel: %.3f" % out_bb.end.y)
		_ok(_vis_mesh_count(b0["node"]) >= 3, tag + " out bubble needs dome+highlight+ring meshes")
		# --- press IN (landing) ---
		var bx0 := float(b0["x"])
		var bz0 := float(b0["z"])
		_contact(p, bx0 * 0.9, bz0 * 0.9, true)
		await _wait(0.22)
		_ok(bool(b0.get("pressed", false)) == true, tag + " landing must pop bubble IN")
		_ok(not (b0["dome"] as Node3D).visible and (b0["dent"] as Node3D).visible, tag + " pressed bubble must hide dome and show concave dimple")
		_ok((b0["rim"] as Node3D).visible, tag + " socket ring must stay visible when pressed")
		var in_bb := _vis_bounds(b0["node"])
		_ok(_vis_mesh_count(b0["node"]) >= 2, tag + " pressed bubble visible geometry vanished (meshes=%d)" % _vis_mesh_count(b0["node"]))
		_ok(in_bb.size.x > 0.16 and in_bb.size.z > 0.20, tag + " pressed dimple collapsed in size: " + str(in_bb.size))
		_ok(in_bb.end.y < out_bb.end.y - 0.02, tag + " pressed dimple must sit lower than the domed crown (in %.3f vs out %.3f)" % [in_bb.end.y, out_bb.end.y])
		_ok(float((b0["node"] as Node3D).get_meta("last_dent_depth", -1.0)) <= 0.0 or in_bb.position.y < 0.02, tag + " dimple should dip below the ring plane")
		_ok((b0["node"] as Node3D).scale.is_equal_approx(Vector3.ONE), tag + " bubble root itself must never be scaled away")
		_ok(_log_has("pop", "pop-it-panel", "toggle", "in"), tag + " IN pop not logged")
		# --- persists while loaded ---
		await _wait(0.55)
		_ok(bool(b0["pressed"]) == true and (b0["dent"] as Node3D).visible and not (b0["dome"] as Node3D).visible, tag + " pressed state must persist while loaded")
		# --- pop back OUT (walking step / footfall) ---
		await _wait(0.09)
		_contact(p, bx0 * 0.9, bz0 * 0.9, false)
		await _wait(0.3)
		_ok(bool(b0.get("pressed", true)) == false, tag + " second footfall must pop the bubble back OUT")
		_ok((b0["dome"] as Node3D).visible and not (b0["dent"] as Node3D).visible, tag + " popped-out bubble must show dome again")
		_ok(_log_has("pop", "pop-it-panel", "toggle", "out"), tag + " OUT pop not logged")
		var back_bb := _vis_bounds(b0["node"])
		_ok(_near(back_bb.end.y, out_bb.end.y, 0.02), tag + " dome did not return to original height: %.3f vs %.3f" % [back_bb.end.y, out_bb.end.y])
		# --- every single bubble toggles both ways through real contacts ---
		var all_ok := true
		var mapping_ok := true
		var step_some := 0
		for i in bubbles.size():
			var b: Dictionary = bubbles[i]
			var bx := float(b["x"])
			var bz := float(b["z"])
			if p.part_at(Vector3(bx, 0.0, bz)) != i:
				mapping_ok = false
				continue
			# alternate landing / step contact, moving the cat to each bubble
			var is_land := (i % 2 == 0)
			await _wait(0.085)
			_contact(p, bx, bz, is_land)
			await _wait(0.09)
			if not bool(b.get("pressed", false)):
				all_ok = false
				continue
			await _wait(0.085)
			_contact(p, bx + 0.01, bz, not is_land)
			await _wait(0.09)
			if bool(b.get("pressed", true)):
				all_ok = false
			if not is_land:
				step_some += 1
			# leave every bubble pressed once more so we can test persistence + reset
			await _wait(0.085)
			_contact(p, bx, bz, false)
			await _wait(0.08)
		_ok(mapping_ok, tag + " part_at mismatch during full sweep")
		_ok(all_ok, tag + " not every bubble toggled in AND back out via real contacts")
		_ok(step_some >= 5, tag + " step (non-landing) contacts did not toggle bubbles")
		# persistent pressed state for all, then respawn = fresh prop built by the world
		var all_pressed := true
		for b in bubbles:
			if not bool(b.get("pressed", false)):
				all_pressed = false
		_ok(all_pressed, tag + " all bubbles should stay pressed until toggled")
		_free(p)
		await get_tree().process_frame
		var p2 := _build("pop-it-panel", str(variant), "toy-cupboard", 0)
		var fresh_ok := true
		for b in p2.state["bubbles"]:
			if bool(b.get("pressed", true)) or not (b["dome"] as Node3D).visible or (b["dent"] as Node3D).visible:
				fresh_ok = false
		_ok(fresh_ok, tag + " respawn (fresh build) must reset all bubbles to domed-out")
		_free(p2)
		await get_tree().process_frame
		print("PASS popit ", variant, " bubbles=", bubbles.size(), " pressed-out-reset ok")

# ===========================================================================
# B. PINK BAR break
# ===========================================================================

func _test_pinkbar() -> void:
	Game.contact_log.clear()
	var p := _build("heart-chocolate-crack", "crackable-pink-bar", "candy-factory", 0)
	var cg: Array = p.state["crack_groups"]
	var chunks: Array = p.state.get("break_chunks", [])
	_ok(chunks.size() >= 6, "pinkbar should have >=6 break chunks, got " + str(chunks.size()))
	_ok(p.state["intact_node"].visible and not p.state["break_hollow"].visible, "pinkbar must start intact with hollow hidden")
	_ok(p.state["intact_node"].find_children("*", "MeshInstance3D", true, false).size() >= 10, "pinkbar intact shell geometry missing")
	_ok(p.state.get("chunk_root") is Node3D and not (p.state["chunk_root"] as Node3D).visible, "pinkbar chunk root hidden at start")
	for c in p.colliders:
		_ok(c.collision_layer == 1 and not (_shape_of(c) as CollisionShape3D).disabled, "pinkbar colliders must start active")
	# --- hit 1: hairline cracks + fair grace timer ---
	_contact(p, 0.10, 0.12, true)
	var t_hit1 := Time.get_ticks_msec()
	await _wait(0.14)
	_ok(int(p.state.get("hits", 0)) == 1, "pinkbar hit1 hits != 1")
	_ok(cg[0]["node"].visible and not cg[1]["node"].visible, "pinkbar hit1 must show only hairline cracks (stage 1)")
	_ok(not bool(p.state.get("collapsed", false)), "pinkbar must not collapse on first hit")
	var grace := int(p.state.get("collapse_at", 0)) - t_hit1
	_ok(grace >= 3000 and grace <= 3200, "pinkbar fair grace after hit1 should be ~3.1s, got " + str(grace) + "ms")
	var warn_in := int(p.state.get("warn_at", 0)) - t_hit1
	_ok(warn_in >= 1500 and warn_in < grace, "pinkbar warning should precede collapse (warn %dms, collapse %dms)" % [warn_in, grace])
	for c in p.colliders:
		_ok(c.collision_layer == 1, "pinkbar colliders must stay active during grace")
	# --- hit 2: wide fissure cracks ---
	await _wait(0.1)
	_contact(p, 0.12, 0.10, true)
	await _wait(0.2)
	_ok(int(p.state.get("hits", 0)) == 2, "pinkbar hit2 hits != 2")
	_ok(cg[0]["node"].visible and cg[1]["node"].visible, "pinkbar hit2 must widen cracks to stage 2")
	var bb1 := _vis_bounds(cg[0]["node"])
	var bb2 := _vis_bounds(cg[1]["node"])
	_ok(bb2.size.x > bb1.size.x * 1.15 or bb2.size.z > bb1.size.z * 1.15, "pinkbar stage-2 cracks should be visibly wider/longer than stage 1: %.2f vs %.2f" % [bb2.size.x, bb1.size.x])
	_ok(not bool(p.state.get("collapsed", false)), "pinkbar must still stand right after hit2 (grace window)")
	# --- poll until the warning fires (cat still on the bar): support must still exist ---
	await _wait_until(func() -> bool: return p._warned, 3.0)
	_ok(p._warned == true, "pinkbar warning did not fire during grace")
	_ok(_log_has("warn", "heart-chocolate-crack"), "pinkbar warn not logged")
	_ok(not bool(p.state.get("collapsed", false)), "pinkbar collapsed before grace ended")
	for c in p.colliders:
		_ok(c.collision_layer == 1, "pinkbar colliders must remain during the warning window")
	_ok(cg[1]["node"].visible, "pinkbar stage-2 cracks must be visible through the warning window")
	# --- at collapse: real break (poll frames until the grace timer expires) ---
	await _wait_until(func() -> bool: return bool(p.state.get("collapsed", false)), 2.5)
	_ok(bool(p.state.get("collapsed", false)) == true, "pinkbar did not collapse when grace expired")
	_ok(p._collapsed == true, "pinkbar _collapsed flag not set")
	for c in p.colliders:
		_ok(c.collision_layer == 0, "pinkbar collider layer must be removed on collapse")
		_ok((_shape_of(c) as CollisionShape3D).disabled, "pinkbar collider shape must be disabled on collapse")
	_ok(p.state["intact_node"].visible == false, "pinkbar intact shell must be hidden on collapse")
	_ok(p.state["break_hollow"].visible == true, "pinkbar hollow shell must be revealed on collapse")
	_ok((p.state["chunk_root"] as Node3D).visible == true, "pinkbar chunk root must be visible on collapse")
	_ok(_log_has("collapse", "heart-chocolate-crack"), "pinkbar collapse not logged")
	await _wait(0.24)
	var moved := 0
	var airborne := 0
	var visible_chunks := 0
	for ch in chunks:
		var n: Node3D = ch["node"]
		if n.visible and n.is_visible_in_tree():
			visible_chunks += 1
		if absf(n.position.x) > 0.3 or absf(n.position.z) > 0.45 or absf(n.rotation.x) > 0.2:
			moved += 1
		if absf(n.position.y) > 0.04 or n.rotation.length() > 0.3:
			airborne += 1
	_ok(visible_chunks >= 6, "pinkbar break chunks must be visible while breaking, got " + str(visible_chunks))
	_ok(moved >= 5, "pinkbar chunks must separate/tumble on break, moved=" + str(moved))
	_ok(airborne >= 4, "pinkbar chunks must visibly fly/tumble on break, airborne=" + str(airborne))
	await _wait(0.95)
	var fallen := 0
	for ch in chunks:
		if (ch["node"] as Node3D).position.y < -0.8:
			fallen += 1
	_ok(fallen >= 5, "pinkbar chunks should tumble far below the shell after break, fallen=" + str(fallen))
	# repeated contact after collapse is ignored (no re-break, stays collapsed)
	_contact(p, 0.1, 0.1, true)
	await _wait(0.1)
	_ok(bool(p.state.get("collapsed", false)) and p._collapsed, "pinkbar must stay collapsed")
	_free(p)
	await get_tree().process_frame
	# respawn = fresh build: intact, cracks hidden, colliders active, chunks hidden
	var p2 := _build("heart-chocolate-crack", "crackable-pink-bar", "candy-factory", 0)
	var f_ok: bool = bool(p2.state["intact_node"].visible) and not bool(p2.state["break_hollow"].visible) and not bool((p2.state["chunk_root"] as Node3D).visible)
	for g in p2.state["crack_groups"]:
		if (g["node"] as Node3D).visible:
			f_ok = false
	for c in p2.colliders:
		if c.collision_layer != 1:
			f_ok = false
	_ok(f_ok, "pinkbar respawn (fresh build) must reset intact shell, cracks and colliders")
	_free(p2)
	await get_tree().process_frame
	print("PASS pinkbar break: chunks=", chunks.size(), " moved=", moved, " fallen=", fallen, " grace=", grace, "ms")

# ===========================================================================
# C. WAFER RELAY
# ===========================================================================

func _test_wafer() -> void:
	Game.contact_log.clear()
	var p := _build("gummy-wafer-buttons", "wafer-collapse-relay", "candy-factory", 0)
	var blocks: Array = p.state["wafer_blocks"]
	var bodies: Array = p.state["wafer_col_bodies"]
	_ok(blocks.size() == 6, "wafer should have 6 breakable blocks")
	_ok(bodies.size() == 3 and p.colliders.size() == 3, "wafer should have 3 per-column colliders")
	for b in bodies:
		_ok(b.collision_layer == 1 and not (_shape_of(b) as CollisionShape3D).disabled, "wafer column colliders start active")
		_ok((_shape_of(b).shape as BoxShape3D).size.y >= 0.57, "wafer collider height")
		_ok(_near(b.position.y + (_shape_of(b).shape as BoxShape3D).size.y * 0.5, 0.0, 0.02), "wafer column collider top must be y=0")
	for h in p.state["wafer_col_holes"]:
		_ok(not (h as Node3D).visible, "wafer holes hidden at start")
	# --- land on LEFT column: left is the island, centre+right columns break & tumble ---
	_contact(p, -0.78, 0.02, true)
	await _wait(0.07)
	_ok(int(p.state.get("wafer_hits", 0)) == 1, "wafer hit counter")
	_ok(not bool(p.state["wafer_col_broken"][0]), "wafer column under the cat must not break")
	var cracks_vis := (p.state["wafer_cracks"][0] as Node3D).visible and (p.state["wafer_cracks"][3] as Node3D).visible
	_ok(cracks_vis, "wafer support column should show collapse cracks under the cat")
	await _wait(0.48)
	_ok(p.state["wafer_col_broken"] == [false, true, true], "wafer relay should break the two non-support columns, got " + str(p.state["wafer_col_broken"]))
	_ok(bodies[0].collision_layer == 1 and not (_shape_of(bodies[0]) as CollisionShape3D).disabled, "wafer support column collider must stay active under the cat")
	for ci in [1, 2]:
		_ok(bodies[ci].collision_layer == 0 and (_shape_of(bodies[ci]) as CollisionShape3D).disabled, "wafer broken column %d collider must be removed" % ci)
		_ok((p.state["wafer_col_holes"][ci] as Node3D).visible == true, "wafer broken column %d hole must reveal" % ci)
	_ok(not (p.state["wafer_col_holes"][0] as Node3D).visible, "wafer support column hole must stay hidden while cat is on it")
	var moved_blocks := 0
	var broken_blocks := 0
	for blk in blocks:
		if bool(blk.get("broken", false)):
			broken_blocks += 1
			var bn: Node3D = blk["node"]
			if bn.get_parent() == p.state["wafer_chunk_root"] and (bn.position.y < -0.015 or absf(bn.rotation.x) > 0.08 or absf(bn.position.z - float(blk["cz"])) > 0.08 or absf(bn.position.x - float(blk["cx"])) > 0.06):
				moved_blocks += 1
	_ok(broken_blocks == 4, "wafer relay should have broken 4 blocks (2 columns), got " + str(broken_blocks))
	_ok(moved_blocks >= 4, "wafer broken blocks must actually move/tumble away, got " + str(moved_blocks))
	_ok(not bool(p.state.get("wafer_done", false)) and not p._collapsed, "wafer must not be fully collapsed while cat stands on the island")
	await _wait(0.55)
	# --- cat walks on the island, then hops off: the island collapses behind it ---
	_contact(p, -0.72, 0.12, false)
	await _wait(0.12)
	_ok(not bool(p.state["wafer_col_broken"][0]), "wafer island must hold while the cat is standing on it")
	p.on_cat_left(_cat)
	_cat.global_position = Vector3(3.5, 0.0, 0.0)
	await _wait(0.36)
	_ok(bool(p.state["wafer_col_broken"][0]) == true, "wafer island should break after the cat hops off")
	await _wait(0.5)
	_ok(bool(p.state.get("wafer_done", false)) == true and p._collapsed and bool(p.state.get("collapsed", false)), "wafer relay should complete after the cat leaves")
	for ci in 3:
		_ok(bodies[ci].collision_layer == 0 and (_shape_of(bodies[ci]) as CollisionShape3D).disabled, "wafer column %d collider must be off after full collapse" % ci)
		_ok((p.state["wafer_col_holes"][ci] as Node3D).visible, "wafer hole %d must be visible after full collapse" % ci)
	await _wait(0.55)
	var fallen := 0
	for blk in blocks:
		if bool(blk.get("broken", false)) and (blk["node"] as Node3D).position.y < -0.35:
			fallen += 1
	_ok(fallen >= 5, "wafer blocks should tumble down after collapse, fallen=" + str(fallen))
	_ok(_log_has("wafer_collapse", "gummy-wafer-buttons"), "wafer collapse not logged")
	_contact(p, 0.0, 0.0, true)
	await _wait(0.1)
	_ok(p._collapsed, "wafer must remain collapsed after ignored contact")
	_free(p)
	await get_tree().process_frame
	# --- fresh landing in the dead CENTRE keeps the centre island (support column = landing column) ---
	var p2 := _build("gummy-wafer-buttons", "wafer-collapse-relay", "candy-factory", 0)
	_contact(p2, 0.0, 0.0, true)
	await _wait(0.42)
	_ok(p2.state["wafer_col_broken"] == [true, false, true], "wafer landing on centre must keep centre island, got " + str(p2.state["wafer_col_broken"]))
	var b2: Array = p2.state["wafer_col_bodies"]
	_ok(b2[1].collision_layer == 1 and b2[0].collision_layer == 0 and b2[2].collision_layer == 0, "wafer centre landing collider state wrong")
	_ok(not bool(p2.state.get("wafer_done", false)), "wafer centre island must persist while cat stays")
	p2.on_cat_left(_cat)
	_cat.global_position = Vector3(3.5, 0.0, 0.0)
	await _wait(0.9)
	_ok(p2.state["wafer_col_broken"] == [true, true, true] and p2._collapsed, "wafer centre island must collapse after leave")
	_free(p2)
	await get_tree().process_frame
	# respawn (fresh build) resets relay state and colliders
	var p3 := _build("gummy-wafer-buttons", "wafer-collapse-relay", "candy-factory", 0)
	_ok(p3.state["wafer_col_broken"] == [false, false, false] and p3.state.get("wafer_hits", -1) == 0 and not p3._collapsed, "wafer respawn must reset relay state")
	for c in p3.colliders:
		_ok(c.collision_layer == 1, "wafer respawn colliders must be active")
	_free(p3)
	await get_tree().process_frame
	print("PASS wafer relay: island=[0] while centre landing keeps [1]; blocks_fallen=", fallen)

# ===========================================================================
# D. LOOSE CHUNKS (butter crust, chocolate snap-heart)
# ===========================================================================

func _test_loose_chunks() -> void:
	Game.contact_log.clear()
	var p := _build("wrapped-butter", "butter-stair-slab", "butter-bakery", 0)
	var loose: Array = p.state.get("loose_chunks", [])
	_ok(loose.size() == 3, "butter should carry 3 loose crust chips")
	var vis0 := 0
	for ch in loose:
		if (ch["node"] as Node3D).is_visible_in_tree():
			vis0 += 1
	_ok(vis0 == 3, "butter crust chips should be visible as part of the crust before breaking")
	_contact(p, 0.22, 0.10, true)
	await _wait(0.3)
	var broken := 0
	var det := 0
	for ch in loose:
		if bool(ch.get("broken", false)):
			broken += 1
			var n: Node3D = ch["node"]
			if n.get_parent() == p:
				det += 1
	_ok(broken == 2, "butter landing should break off 2 crust chips, got " + str(broken))
	_ok(det == 2, "broken butter chips must detach from the squish root, detached=" + str(det))
	await _wait(0.8)
	var fell := 0
	for ch in loose:
		if bool(ch.get("broken", false)) and (ch["node"] as Node3D).position.y < -0.5:
			fell += 1
	_ok(fell >= 1, "broken butter chips must tumble off the slab, fell=" + str(fell))
	_ok(_log_has("flake", "wrapped-butter"), "butter flake event not logged")
	_free(p)
	await get_tree().process_frame
	# second butter variant carries chips too
	var pc := _build("wrapped-butter", "cracked-butter-island", "butter-bakery", 0)
	_ok(pc.state.get("loose_chunks", []).size() == 3, "cracked-butter-island should also carry loose crust chips")
	_free(pc)
	await get_tree().process_frame
	# chocolate snap-heart on the heart box
	var ph := _build("heart-chocolate-crack", "heart-box-landing-pad", "candy-factory", 0)
	var snap: Array = ph.state.get("snap_chunks", [])
	_ok(snap.size() == 2, "heart box should carry a 2-half snap heart")
	_ok((snap[0]["node"] as Node3D).is_visible_in_tree() and (snap[1]["node"] as Node3D).is_visible_in_tree(), "snap heart halves visible before landing")
	var before_gap := ((snap[0]["node"] as Node3D).global_position.distance_to((snap[1]["node"] as Node3D).global_position))
	_contact(ph, 0.06, 0.10, true)
	await _wait(0.34)
	_ok(bool(snap[0].get("broken", false)) and bool(snap[1].get("broken", false)), "landing on the heart box must snap the chocolate heart in two")
	var after_gap := ((snap[0]["node"] as Node3D).global_position.distance_to((snap[1]["node"] as Node3D).global_position))
	_ok(after_gap > before_gap + 0.25, "snap heart halves must separate: %.2f -> %.2f" % [before_gap, after_gap])
	_ok(_log_has("chocolate_snap", "heart-chocolate-crack"), "chocolate_snap event not logged")
	await _wait(0.75)
	_ok((snap[0]["node"] as Node3D).position.y < -0.3 and (snap[1]["node"] as Node3D).position.y < -0.3, "snap heart halves should tumble off the box")
	_free(ph)
	await get_tree().process_frame
	print("PASS loose chunks: butter_chips_broken=2/3, snap_heart_split gap=%.2f" % after_gap)

# ===========================================================================
# E. SQUISH (sustained weight)
# ===========================================================================

const SOFT_CASES := [
	["wrapped-butter", "butter-stair-slab", "butter-bakery", 0.22, 0.18, 0.07],
	["wrapped-butter", "cracked-butter-island", "butter-bakery", 0.18, 0.12, 0.07],
	["dough-rolling-pin", "proofing-dough-pads", "butter-bakery", 0.20, 0.20, 0.07],
	["gummy-wafer-buttons", "gummy-bounce-pad", "candy-factory", 0.30, 0.10, 0.07],
	["boba-jelly", "pearl-jelly-pad", "kiwi-boba", 0.15, 0.10, 0.07],
	["boba-jelly", "boba-cup", "kiwi-boba", 0.10, 0.10, 0.07],
	["bee-jellies-honey", "bee-jelly-hop-pads", "honey-keyboard", 0.62, 0.42, 0.07],
	["kiwi-cup", "kiwi-cup", "kiwi-boba", 0.20, 0.15, 0.07],
	["honeycomb-keys", "honey-drop-turn", "honey-keyboard", 0.10, 0.10, 0.045],
	["heart-chocolate-crack", "heart-box-landing-pad", "candy-factory", 0.06, 0.10, 0.05],
]

func _squish_nodes(p: TactileProp) -> Array:
	var arr: Array = []
	var top = p.state.get("top_node")
	if top is Node3D and is_instance_valid(top):
		arr.append(top)
	var bn = p.state.get("bounce_node")
	if bn is Node3D and is_instance_valid(bn) and not arr.has(bn):
		arr.append(bn)
	for r in p._squish_roots:
		if r is Node3D and is_instance_valid(r) and not arr.has(r):
			arr.append(r)
	return arr

func _test_squish() -> void:
	for cs in SOFT_CASES:
		var fam: String = cs[0]
		var variant: String = cs[1]
		var theme: String = cs[2]
		var sx: float = cs[3]
		var sz: float = cs[4]
		var min_s: float = cs[5]
		var tag := "squish/%s/%s" % [fam, variant]
		var p := _build(fam, variant, theme, 0)
		_contact(p, sx, sz, true)
		var nodes := _squish_nodes(p)
		_ok(nodes.size() >= 1, tag + " no deform nodes")
		_ok(p._squish_cfg.size() > 0 and p._squish_roots.size() >= 1, tag + " soft config/roots not initialised")
		# sample the landing dip curve (real time): peak must beat the sustained dent
		var peak := 0.0
		var t := 0.0
		while t < 0.4:
			await _wait(0.02)
			t += 0.02
			peak = maxf(peak, float(p.get_meta("deform_s", 0.0)))
		# sustained while the cat keeps standing
		var samples: Array = []
		for i in 3:
			await _wait(0.16)
			samples.append(float(p.get_meta("deform_s", 0.0)))
		var stand_s: float = samples[1]
		_ok(stand_s >= min_s, tag + " sustained squash too small while standing: %.3f (need >= %.3f)" % [stand_s, min_s])
		_ok(peak > stand_s * 1.04, tag + " landing dip should be stronger than standing: peak %.3f vs standing %.3f" % [peak, stand_s])
		_ok(absf(samples[0] - samples[2]) < maxf(0.02, stand_s * 0.25), tag + " squash not sustained over time: " + str(samples))
		# top face actually lowers and body bulges
		var tn: Node3D = null
		if p.state.get("top_node") is Node3D:
			tn = p.state.get("top_node")
		elif p.state.get("bounce_node") is Node3D:
			tn = p.state.get("bounce_node")
		elif p._squish_roots.size() > 0 and p._squish_roots[0] is Node3D:
			tn = p._squish_roots[0]
		_ok(tn != null, tag + " no top/bounce node to measure")
		if tn != null:
			_ok(tn.position.y <= -0.045, tag + " walk face must lower under weight: top y=%.3f" % tn.position.y)
			_ok(tn.scale.y <= 0.935, tag + " walk face must compress: scale.y=%.3f" % tn.scale.y)
			_ok(tn.scale.x >= 1.03 and tn.scale.z >= 1.03, tag + " soft body should bulge sideways: scale.xz=%.3f/%.3f" % [tn.scale.x, tn.scale.z])
		# a walking step keeps the weight engaged (and ripples)
		_contact(p, sx - 0.12, sz - 0.06, false, null, 0.85)
		await _wait(0.14)
		var step_s := float(p.get_meta("deform_s", 0.0))
		_ok(step_s >= stand_s * 0.85, tag + " step lost the sustained squash: %.3f vs %.3f" % [step_s, stand_s])
		# leave: partial spring-back first, then full recovery
		p.on_cat_left(_cat)
		_cat.global_position = Vector3(4.2, 0.0, 0.0)
		await _wait(0.14)
		var rec_s := float(p.get_meta("deform_s", 0.0))
		_ok(rec_s < stand_s * 0.7, tag + " should start springing back after leaving: %.3f vs %.3f" % [rec_s, stand_s])
		await _wait(1.0)
		_ok(float(p.get_meta("deform_s", 0.0)) <= 0.004, tag + " did not recover after leaving: deform_s=%.4f" % float(p.get_meta("deform_s", 0.0)))
		if tn != null:
			_ok(_near(tn.position.y, 0.0, 0.012), tag + " top did not return to y=0: %.4f" % tn.position.y)
			_ok(_near(tn.scale.y, 1.0, 0.012) and _near(tn.scale.x, 1.0, 0.02), tag + " scale did not return to rest: " + str(tn.scale))
		print("SQUISH ", fam, "/", variant, " peak=%.3f standing=%.3f step=%.3f recovering=%.3f after=%.4f top_y=%.3f" % [peak, stand_s, step_s, rec_s, float(p.get_meta("deform_s", 0.0)), tn.position.y if tn != null else 0.0])
		_free(p)
		await get_tree().process_frame
	# rigid controls: no weight deformation at all
	for rc in [["boiler-hot-plates", "moving-boiler-plate", "larrys-boiler"], ["midnight-appliances", "toast-pop-up-pad", "midnight-kitchen"], ["playable-piano", "one-octave-bridge", "piano-loft"]]:
		var rp := _build(rc[0], rc[1], rc[2], 0)
		_ok(rp._squish_cfg.is_empty() and rp._squish_roots.is_empty(), rc[0] + " should not be a soft weight-squish prop")
		_contact(rp, 0.08, 0.06, true)
		await _wait(0.3)
		_ok(float(rp.get_meta("deform_s", 0.0)) == 0.0, rc[1] + " rigid prop must not deform from weight")
		var rtn = rp.state.get("top_node")
		if rtn is Node3D:
			_ok(_near((rtn as Node3D).scale.y, 1.0, 0.03), rc[1] + " rigid top_node scale changed")
		_free(rp)
		await get_tree().process_frame
	print("PASS squish: 10 soft cases sustained-dent/recover, 3 rigid controls untouched")

func _run() -> void:
	print("TACTILE_TEST_START")
	await _test_popit()
	await _test_pinkbar()
	await _test_wafer()
	await _test_loose_chunks()
	await _test_squish()
	await get_tree().process_frame
	print("TACTILE_TEST_RESULT %s checks=%d fails=%d" % ["PASS" if _fails.is_empty() else "FAIL", _checks, _fails.size()])
	if not _fails.is_empty():
		print("FAILURES:")
		for f in _fails:
			print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)
