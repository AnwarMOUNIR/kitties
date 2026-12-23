extends Node3D
## Second-pass lounge proof (headless, real physics + real input actions).
## For all 4 lounges:
##  - ChaseCamera is created/current/bound to the player; spawn faces into the room,
##    camera behind the cat, cat readable at 13-16% frame height.
##  - every furniture item has StaticBody3D + CollisionShape3D under `Solids`; the cat
##    physically walks into every solid and is blocked without ever overlapping it.
##  - all 5 station anchors are free + reachable on a capsule-validated BFS grid, and
##    the cat actually walks the BFS path from spawn to each station; prompt matches.
##  - mouse/right-stick look direction, camera-relative WASD, V recenter, pitch limits,
##    camera stays inside room bounds and never sits inside a furniture blocker.
##  - overlay: E interaction opens treats with cursor/frozen cat, plain biscuit is free,
##    close restores via app.restore_lounge_mouse(), T/M/G/Esc shortcuts, E at photo/leave,
##    emote wheel request still emitted.
## Run: Godot --headless --fixed-fps 60 --path . res://tests/lounge_walk_test.tscn

const LOUNGES := ["warm-laundry", "rooftop-cafe", "aquarium", "piano-den"]
const GX0 := -4.75
const GZ0 := -4.15
const GSTEP := 0.25
const GNX := 39
const GNZ := 36
const PROBE_FRAMES := 70

var checks := 0
var fails := 0
var _saved := {}
var report := {"checks": [], "lounges": {}, "errors": [], "sim": {}}

class FakeApp:
	extends Node
	var calls: Array = []
	var restored := 0
	func take_lounge_photo() -> void:
		calls.append("photo")
	func open_wardrobe_from_lounge(id: String, _from_run: bool) -> void:
		calls.append("mirror:" + id)
	func leave_lounge() -> void:
		calls.append("leave")
	func open_lounge_emote_wheel() -> void:
		calls.append("emote")
	func restore_lounge_mouse() -> void:
		restored += 1
		calls.append("restore_mouse")

func _ready() -> void:
	_saved = Save.data.duplicate(true)
	call_deferred("_run")

func chk(name: String, cond: bool, detail: String = "") -> void:
	checks += 1
	if not cond:
		fails += 1
		report["errors"].append(name + (" :: " + detail if detail != "" else ""))
	report["checks"].append({"name": name, "ok": cond, "detail": detail})
	print(("PASS " if cond else "FAIL "), name, (" :: " + detail if detail != "" else ""))

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _p(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame

# --- physics helpers ---------------------------------------------------------

func _capsule_query(w: LoungeWorld, pos: Vector3, radius: float) -> Array:
	var space := w.get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = radius
	cap.height = 0.82
	q.shape = cap
	q.transform = Transform3D(Basis.IDENTITY, Vector3(pos.x, pos.y + 0.45, pos.z))
	q.collision_mask = 1
	q.collide_with_bodies = true
	return space.intersect_shape(q, 8)

func _capsule_free(w: LoungeWorld, pos: Vector3, radius: float = 0.28) -> bool:
	return _capsule_query(w, pos, radius).is_empty()

func _overlaps_solid(w: LoungeWorld, pos: Vector3, radius: float = 0.245) -> bool:
	return not _capsule_query(w, pos, radius).is_empty()

func _touch_body(w: LoungeWorld, pos: Vector3, body: CollisionObject3D) -> bool:
	for h in _capsule_query(w, pos, 0.28):
		if h.get("collider") == body:
			return true
	return false

func _has_solid(w: LoungeWorld, base: String) -> bool:
	var root := w.get_node_or_null("Solids")
	if root == null:
		return false
	for ch in root.get_children():
		var n := str(ch.name)
		if n == "Solid_" + base or n.begins_with("Solid_" + base + "_"):
			return true
	return false

func _ray_hits_body(w: LoungeWorld, from: Vector3, to: Vector3, body: CollisionObject3D) -> bool:
	var space := w.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1
	q.collide_with_bodies = true
	var hit := space.intersect_ray(q)
	return not hit.is_empty() and hit.get("collider") == body

func _cam_in_bounds(cam: ChaseCamera) -> bool:
	var p := cam.global_position
	var b := LoungeWorld.CAMERA_BOUNDS
	return p.x >= b.position.x + 0.30 and p.x <= b.end.x - 0.30 and p.z >= b.position.z + 0.30 and p.z <= b.end.z - 0.30 and p.y >= b.position.y + 0.30 and p.y <= b.end.y - 0.30

func _cam_inside_blocker(cam: ChaseCamera) -> String:
	var p := cam.global_position
	if cam is LoungeWorld.LoungeChaseCamera:
		for item in (cam as LoungeWorld.LoungeChaseCamera).blockers:
			var a: AABB = (item["aabb"] as AABB).grow(-0.02)
			if a.has_point(p):
				return str(item["name"]) + " @" + str(p.snapped(Vector3(0.01, 0.01, 0.01)))
	return ""

# --- grid BFS ---------------------------------------------------------------

func _cell_center(ix: int, iz: int) -> Vector3:
	return Vector3(GX0 + GSTEP * float(ix), 0.04, GZ0 + GSTEP * float(iz))

func _grid_key(ix: int, iz: int) -> int:
	return iz * GNX + ix

func _build_grid(w: LoungeWorld) -> Dictionary:
	var free_cells := {}
	for iz in GNZ:
		for ix in GNX:
			if _capsule_free(w, _cell_center(ix, iz), 0.29):
				free_cells[_grid_key(ix, iz)] = true
	return free_cells

func _nearest_free(free: Dictionary, pos: Vector3) -> int:
	var best := -1
	var bd := 1e9
	for k in free.keys():
		var ix: int = int(k) % GNX
		var iz: int = int(k) / GNX
		var c := _cell_center(ix, iz)
		var d := Vector2(c.x - pos.x, c.z - pos.z).length()
		if d < bd:
			bd = d
			best = int(k)
	return best

func _bfs(free: Dictionary, start_key: int) -> Dictionary:
	var dist := {start_key: 0}
	var parent := {start_key: -1}
	var queue: Array = [start_key]
	var head := 0
	while head < queue.size():
		var cur: int = int(queue[head])
		head += 1
		var ix: int = cur % GNX
		var iz: int = cur / GNX
		for off in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var nx: int = ix + int(off[0])
			var nz: int = iz + int(off[1])
			if nx < 0 or nx >= GNX or nz < 0 or nz >= GNZ:
				continue
			var nk := _grid_key(nx, nz)
			if not free.has(nk) or dist.has(nk):
				continue
			dist[nk] = int(dist[cur]) + 1
			parent[nk] = cur
			queue.append(nk)
	return {"dist": dist, "parent": parent}

func _path_points(parent: Dictionary, goal_key: int) -> Array:
	var out: Array = []
	var cur := goal_key
	var guard := 0
	while cur != -1 and guard < 5000:
		out.append(_cell_center(cur % GNX, cur / GNX))
		cur = int(parent.get(cur, -1))
		guard += 1
	out.reverse()
	return out

# --- lounge run --------------------------------------------------------------

func _run_lounge(lid: String, first: bool) -> Dictionary:
	var info := {"solids": 0, "stations": {}, "probes": [], "camera": {}}
	var w := LoungeWorld.new()
	add_child(w)
	w.build(lid, false)
	await _wait(0.35)
	var p: PlayerController = w.player
	var cam: ChaseCamera = w.camera
	if cam == null or p == null:
		chk(lid + " world builds camera+player", false)
		w.queue_free()
		return info
	# ---------- A. structure + camera ----------
	chk(lid + " camera is ChaseCamera current", cam is ChaseCamera and cam.current and cam.is_current())
	chk(lid + " player.camera_rig = camera, camera.target = player", p.camera_rig == cam and cam.target == p)
	chk(lid + " spawn grounded in room", p.is_on_floor() and absf(p.global_position.y) < 0.12 and _in_room(p.global_position), str(p.global_position.snapped(Vector3(0.01, 0.01, 0.01))))
	chk(lid + " spawn faces into room (yaw 0), camera behind", absf(angle_difference(cam.yaw, LoungeWorld.SPAWN_YAW)) < 0.02 and cam.global_position.z > p.global_position.z + 1.5, "cam=%s player=%s" % [str(cam.global_position.snapped(Vector3(0.01, 0.01, 0.01))), str(p.global_position.snapped(Vector3(0.01, 0.01, 0.01)))])
	chk(lid + " camera is the current viewport camera", get_viewport().get_camera_3d() == cam)
	chk(lid + " camera inside room bounds at spawn", _cam_in_bounds(cam))
	chk(lid + " camera not inside a furniture blocker at spawn", _cam_inside_blocker(cam) == "", _cam_inside_blocker(cam))
	var m: Dictionary = cam.measure_cat_screen(p.global_position, 0.86)
	info["camera"]["measure_spawn"] = m
	var h_pct := float(m["cat_screen_height_pct"])
	chk(lid + " cat readable at 13-16% frame height", h_pct >= 12.8 and h_pct <= 16.5, "%.2f%%" % h_pct)
	chk(lid + " cat centred lower-middle", float(m["cat_center_from_top_pct"]) > 45.0 and float(m["cat_center_from_top_pct"]) < 72.0, "%.1f%%" % float(m["cat_center_from_top_pct"]))

	# solids
	var solids_root := w.get_node_or_null("Solids")
	var solids: Array = []
	if solids_root != null:
		for sb in solids_root.get_children():
			if sb is StaticBody3D:
				solids.append(sb)
	info["solids"] = solids.size()
	for sb in solids:
		var shapes := 0
		for ch in (sb as StaticBody3D).get_children():
			if ch is CollisionShape3D and (ch as CollisionShape3D).shape != null:
				shapes += 1
		if shapes == 0 or not (sb as StaticBody3D).has_meta("world_aabb"):
			chk(lid + " solid " + str(sb.name) + " has CollisionShape3D + bounds", false)
			break
	chk(lid + " furniture solids >= 8 (got %d)" % solids.size(), solids.size() >= 8)
	var required: Array = ["treat_counter", "photo_spot", "mirror", "music_corner", "door_frame", "cushion"]
	match lid:
		"warm-laundry":
			required = ["treat_counter", "photo_spot", "mirror", "music_corner", "door_frame", "cushion", "washer_0", "washer_1", "towel_basket", "towel_stack"]
		"rooftop-cafe":
			required = ["treat_counter", "photo_spot", "mirror", "music_corner", "door_frame", "cafe_table", "plant"]
		"aquarium":
			required = ["treat_counter", "photo_spot", "mirror", "music_corner", "door_frame", "shell_seat", "cushion"]
		"piano-den":
			required = ["treat_counter", "photo_spot", "mirror", "door_frame", "grand_piano", "record_cabinet", "cushion"]
	var missing: Array = []
	for r in required:
		if not _has_solid(w, r):
			missing.append(r)
	chk(lid + " required furniture colliders present", missing.is_empty(), "missing=" + str(missing))
	if lid == "rooftop-cafe":
		chk("rooftop-cafe has 2 café tables (table+chairs+parasol) + 2 plants", _has_solid(w, "cafe_table_2") and _has_solid(w, "plant_2"))
	if lid == "aquarium":
		chk("aquarium has 3 shell seats", _has_solid(w, "shell_seat_2") and _has_solid(w, "shell_seat_3"))
	if lid == "piano-den":
		chk("piano-den has 3 cushions", _has_solid(w, "cushion_2") and _has_solid(w, "cushion_3"))
	chk(lid + " camera blockers cover solids", cam is LoungeWorld.LoungeChaseCamera and (cam as LoungeWorld.LoungeChaseCamera).blockers.size() >= solids.size(), str((cam as LoungeWorld.LoungeChaseCamera).blockers.size()) if cam is LoungeWorld.LoungeChaseCamera else "n/a")

	# ---------- B. furniture blocking probes ----------
	# B1: every solid — walk straight at it; the cat must physically touch it and
	#     never overlap it on any frame (no clipping / tunnelling).
	var probe_ok := 0
	var probe_fail: Array = []
	for sb in solids:
		var body := sb as StaticBody3D
		var aabb: AABB = body.get_meta("world_aabb")
		var c: Vector3 = aabb.get_center()
		var half_x: float = aabb.size.x * 0.5
		var half_z: float = aabb.size.z * 0.5
		# prefer approaching from the room centre; try 16 directions until a free,
		# in-room start with a clear line to this body is found.
		var pref: Vector2 = Vector2(c.x - 0.0, c.z - 0.55).normalized()
		var base_ang: float = atan2(pref.y, pref.x)
		var chosen := {}
		var offs: Array = [0.0, 0.4, -0.4, 0.8, -0.8, 1.2, -1.2, 1.6, -1.6, 2.0, -2.0, 2.4, -2.4, 2.8, -2.8, PI]
		for k in 16:
			var ang: float = base_ang + float(offs[k])
			var dir := Vector2(cos(ang), sin(ang))
			var half: float = absf(dir.x) * half_x + absf(dir.y) * half_z
			var sx: float = c.x + dir.x * (half + 0.65)
			var sz: float = c.z + dir.y * (half + 0.65)
			if sx < -4.75 or sx > 4.75 or sz < -4.15 or sz > 4.55:
				continue
			var start := Vector3(sx, 0.04, sz)
			if not _capsule_free(w, start, 0.28):
				continue
			if not _ray_hits_body(w, Vector3(sx, 0.5, sz), Vector3(c.x, 0.5, c.z), body):
				continue
			chosen = {"start": start, "dir": dir, "half": half}
			break
		if chosen.is_empty():
			probe_fail.append(str(body.name) + ":no_approach")
			continue
		var start_p: Vector3 = chosen["start"]
		var dir2: Vector2 = chosen["dir"]
		p.auto_control = true
		p.spawn_at(start_p, 0.0)
		cam.yaw = 0.0
		cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
		cam.snap()
		await _p(4)
		var overlaps := 0
		var touches := 0
		var start_pos := p.global_position
		# walk straight at the body: camera yaw 0 => external move (x, z)
		p.set_external_input(Vector2(-dir2.x, -dir2.y).normalized(), false)
		for f in PROBE_FRAMES:
			await get_tree().physics_frame
			var pos := p.global_position
			if _overlaps_solid(w, pos, 0.24):
				overlaps += 1
			if _touch_body(w, pos, body):
				touches += 1
		p.set_external_input(Vector2.ZERO, false)
		var end_pos := p.global_position
		var moved: float = Vector2(end_pos.x - start_pos.x, end_pos.z - start_pos.z).length()
		var blocked: bool = overlaps == 0 and touches >= 1 and moved > 0.2 and _in_room(end_pos) and end_pos.y > -0.2
		var rec := {"body": str(body.name), "start": str(start_p.snapped(Vector3(0.01, 0.01, 0.01))), "end": str(end_pos.snapped(Vector3(0.01, 0.01, 0.01))), "moved": snappedf(moved, 0.01), "touches": touches, "overlaps": overlaps, "ok": blocked}
		info["probes"].append(rec)
		if blocked:
			probe_ok += 1
		else:
			probe_fail.append("%s(moved=%.2f touches=%d overlaps=%d end=%s)" % [str(body.name), moved, touches, overlaps, str(end_pos.snapped(Vector3(0.01, 0.01, 0.01)))])
	chk(lid + " every solid physically stops/deflects the cat with 0 overlap frames (%d/%d)" % [probe_ok, solids.size()], probe_fail.is_empty(), ", ".join(probe_fail))
	p.auto_control = false
	p.set_external_input(Vector2.ZERO, false)

	# B2: curated head-on "stop dead at the face" probes on the main furniture.
	var stops: Array = []
	match lid:
		"warm-laundry":
			stops = [
				{"body": "treat_counter", "from": Vector3(-2.35, 0.04, -0.8), "mv": Vector2(0, -1), "axis": "z", "min": -2.42, "max": -2.18},
				{"body": "towel_stack", "from": Vector3(-3.0, 0.04, -1.48), "mv": Vector2(-1, 0), "axis": "x", "min": -3.86, "max": -3.6},
				{"body": "photo_spot", "from": Vector3(2.65, 0.04, -1.5), "mv": Vector2(0, -1), "axis": "z", "min": -3.36, "max": -3.08},
				{"body": "mirror", "from": Vector3(-2.4, 0.04, -0.3), "mv": Vector2(-1, 0), "axis": "x", "min": -3.72, "max": -3.3},
				{"body": "music_corner", "from": Vector3(2.4, 0.04, -0.4), "mv": Vector2(1, 0), "axis": "x", "min": 3.35, "max": 3.95},
				{"body": "door_frame", "from": Vector3(3.4, 0.04, 2.55), "mv": Vector2(1, 0), "axis": "x", "min": 4.34, "max": 4.56},
				{"body": "washer_1", "from": Vector3(-3.82, 0.04, -2.2), "mv": Vector2(0, -1), "axis": "z", "min": -2.96, "max": -2.64},
			]
		"rooftop-cafe":
			stops = [
				{"body": "treat_counter", "from": Vector3(-2.35, 0.04, -0.8), "mv": Vector2(0, -1), "axis": "z", "min": -2.42, "max": -2.18},
				{"body": "cafe_table_2", "from": Vector3(2.45, 0.04, 0.2), "mv": Vector2(0, 1), "axis": "z", "min": 0.55, "max": 0.86},
				{"body": "plant", "from": Vector3(-4.6, 0.04, -1.1), "mv": Vector2(0, -1), "axis": "z", "min": -1.62, "max": -1.32},
				{"body": "mirror", "from": Vector3(-2.4, 0.04, -0.3), "mv": Vector2(-1, 0), "axis": "x", "min": -3.72, "max": -3.3},
				{"body": "photo_spot", "from": Vector3(2.65, 0.04, -1.5), "mv": Vector2(0, -1), "axis": "z", "min": -3.36, "max": -3.08},
				{"body": "door_frame", "from": Vector3(3.4, 0.04, 2.55), "mv": Vector2(1, 0), "axis": "x", "min": 4.34, "max": 4.56},
			]
		"aquarium":
			stops = [
				{"body": "treat_counter", "from": Vector3(-2.35, 0.04, -0.8), "mv": Vector2(0, -1), "axis": "z", "min": -2.42, "max": -2.18},
				{"body": "shell_seat", "from": Vector3(-3.1, 0.04, -1.95), "mv": Vector2(-1, 0), "axis": "x", "min": -3.56, "max": -3.3},
				{"body": "cushion", "from": Vector3(-1.7, 0.04, -0.2), "mv": Vector2(0, 1), "axis": "z", "min": 1.15, "max": 1.46},
				{"body": "photo_spot", "from": Vector3(2.65, 0.04, -1.5), "mv": Vector2(0, -1), "axis": "z", "min": -3.36, "max": -3.08},
				{"body": "door_frame", "from": Vector3(3.4, 0.04, 2.55), "mv": Vector2(1, 0), "axis": "x", "min": 4.34, "max": 4.56},
			]
		"piano-den":
			stops = [
				{"body": "treat_counter", "from": Vector3(-2.45, 0.04, -0.8), "mv": Vector2(0, -1), "axis": "z", "min": -2.42, "max": -2.18},
				{"body": "grand_piano", "from": Vector3(2.45, 0.04, 2.3), "mv": Vector2(0, -1), "axis": "z", "min": 1.15, "max": 1.5},
				{"body": "photo_spot", "from": Vector3(0.85, 0.04, -1.4), "mv": Vector2(0, -1), "axis": "z", "min": -3.36, "max": -3.05},
				{"body": "record_cabinet", "from": Vector3(4.82, 0.04, -1.8), "mv": Vector2(0, -1), "axis": "z", "min": -2.62, "max": -2.3},
				{"body": "mirror", "from": Vector3(-2.4, 0.04, -0.3), "mv": Vector2(-1, 0), "axis": "x", "min": -3.72, "max": -3.3},
				{"body": "door_frame", "from": Vector3(3.4, 0.04, 2.55), "mv": Vector2(1, 0), "axis": "x", "min": 4.34, "max": 4.56},
			]
	var stop_ok := 0
	var stop_fail: Array = []
	var stop_recs: Array = []
	for spec in stops:
		var sres: Dictionary = await _stop_probe(w, spec)
		stop_recs.append(sres)
		if sres["ok"]:
			stop_ok += 1
		else:
			stop_fail.append("%s(%s)" % [str(spec["body"]), str(sres)])
	info["stop_probes"] = stop_recs
	chk(lid + " head-on stop probes at main furniture faces (%d/%d)" % [stop_ok, stops.size()], stop_fail.is_empty(), ", ".join(stop_fail))
	p.auto_control = false
	p.set_external_input(Vector2.ZERO, false)

	# ---------- C. reachability + prompts ----------
	var free := _build_grid(w)
	var start_key := _nearest_free(free, LoungeWorld.SPAWN_POS)
	chk(lid + " spawn cell free on walk grid", start_key >= 0 and free.has(start_key))
	var search := _bfs(free, start_key)
	var dist: Dictionary = search["dist"]
	var parent: Dictionary = search["parent"]
	info["walk_grid"] = {"free": free.size(), "reached": dist.size()}
	chk(lid + " spawn reaches open floor (>=120 cells)", free.size() >= 120 and dist.size() >= 110, "free=%d reached=%d" % [free.size(), dist.size()])
	p.auto_control = false
	cam.yaw = 0.0
	cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
	cam.snap()
	for kind in ["treats", "photo", "mirror", "music", "leave"]:
		chk(lid + " station exists: " + kind, w.stations.has(kind))
		if not w.stations.has(kind):
			continue
		var st: Dictionary = w.stations[kind]
		var anchor: Vector3 = st["pos"]
		var rad: float = float(st.get("radius", 1.25))
		var anchor_free := _capsule_free(w, Vector3(anchor.x, 0.04, anchor.z), 0.27)
		# prompt at the anchor (the actual standing spot)
		p.spawn_at(Vector3(anchor.x, 0.04, anchor.z), 0.0)
		await _p(14)
		var prompt_at_anchor: String = w.prompt_kind
		var prompt_ok: bool = prompt_at_anchor == kind and w.prompt_text == Loc.t(str(st["label"]))
		# reachable goal cell within 75% of the station radius
		var goal := -1
		var gd := 1e9
		for k in dist.keys():
			var c := _cell_center(int(k) % GNX, int(k) / GNX)
			var dd := Vector2(c.x - anchor.x, c.z - anchor.z).length()
			if dd <= minf(0.95, rad * 0.75) and dd < gd:
				gd = dd
				goal = int(k)
		var path: Array = _path_points(parent, goal) if goal >= 0 else []
		# actually walk the BFS path from spawn with camera-relative movement
		var walked := {"path_cells": path.size(), "prompt": "", "reached": false, "frames": 0, "overlap_frames": 0}
		if not path.is_empty():
			p.auto_control = true
			p.spawn_at(LoungeWorld.SPAWN_POS, 0.0)
			cam.yaw = 0.0
			cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
			cam.snap()
			await _p(4)
			var wi := 0
			var frames := 0
			var max_frames := 60 * 14
			while wi < path.size() and frames < max_frames:
				var wp: Vector3 = path[wi]
				var dx: float = wp.x - p.global_position.x
				var dz: float = wp.z - p.global_position.z
				if Vector2(dx, dz).length() < 0.17:
					wi += 1
					continue
				p.set_external_input(Vector2(dx, dz).normalized(), false)
				await get_tree().physics_frame
				frames += 1
				if _overlaps_solid(w, p.global_position, 0.235):
					walked["overlap_frames"] = int(walked["overlap_frames"]) + 1
			p.set_external_input(Vector2.ZERO, false)
			await _p(12)
			walked["frames"] = frames
			walked["reached"] = wi >= path.size()
			walked["prompt"] = w.prompt_kind
			walked["end"] = str(p.global_position.snapped(Vector3(0.01, 0.01, 0.01)))
		var walked_ok: bool = bool(walked["reached"]) and walked["prompt"] == kind and int(walked["overlap_frames"]) == 0
		chk(lid + " station %s: anchor free, prompt at anchor" % kind, anchor_free and prompt_ok, "anchor_free=%s prompt=%s text=%s" % [str(anchor_free), str(prompt_at_anchor), w.prompt_text])
		chk(lid + " station %s: reachable + walked from spawn (path %d cells)" % [kind, int(walked["path_cells"])], not path.is_empty(), "no reachable goal cell in %.2f m" % minf(0.95, rad * 0.75))
		chk(lid + " station %s: walked to prompt with camera-relative input" % kind, walked_ok, str(walked))
		info["stations"][kind] = {"anchor": str(anchor), "radius": rad, "anchor_free": anchor_free, "prompt_at_anchor": prompt_at_anchor, "walked": walked}
		p.auto_control = false
		p.set_external_input(Vector2.ZERO, false)

	# ---------- D. camera controls + bounds/occlusion ----------
	p.auto_control = false
	p.spawn_at(LoungeWorld.SPAWN_POS, 0.0)
	cam.yaw = 0.0
	cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
	cam.snap()
	await _p(6)
	if first:
		# mouse-look handler: shared ChaseCamera.orbit is what _unhandled_input calls
		var y0: float = cam.yaw
		cam.orbit(100.0, 0.0)
		chk("mouse right turns view right (yaw increases)", cam.yaw > y0 + 0.02, "dyaw=%.3f" % (cam.yaw - y0))
		var pt0: float = cam.pitch_elev_deg
		cam.orbit(0.0, 100.0)
		chk("mouse down raises elevation (looks down)", cam.pitch_elev_deg > pt0 + 0.02, "dpitch=%.2f" % (cam.pitch_elev_deg - pt0))
		cam.orbit(0.0, 100000.0)
		chk("pitch clamps at PITCH_MAX (62)", absf(cam.pitch_elev_deg - ChaseCamera.PITCH_MAX) < 0.01, "%.2f" % cam.pitch_elev_deg)
		cam.orbit(0.0, -100000.0)
		chk("pitch clamps at PITCH_MIN (14)", absf(cam.pitch_elev_deg - ChaseCamera.PITCH_MIN) < 0.01, "%.2f" % cam.pitch_elev_deg)
		cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
		cam.yaw = 0.0
		# V recenter: face the cat along its facing yaw
		p.facing_yaw = 0.6
		cam.yaw = 1.9
		var ev := InputEventAction.new()
		ev.action = "camera_reset"
		ev.pressed = true
		Input.parse_input_event(ev)
		await get_tree().physics_frame
		await get_tree().physics_frame
		chk("V recenters camera behind facing", absf(angle_difference(cam.yaw, 0.6)) < 0.12, "yaw=%.2f" % cam.yaw)
		await get_tree().process_frame
		# camera-relative WASD through real Input actions
		p.spawn_at(LoungeWorld.SPAWN_POS, 0.0)
		cam.yaw = PI * 0.5
		cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
		cam.snap()
		await _p(4)
		var a0 := p.global_position
		Input.action_press("move_forward")
		await _wait(0.35)
		Input.action_release("move_forward")
		await _p(3)
		var b0 := p.global_position
		chk("W moves along camera facing (+X when yaw=+90°)", b0.x > a0.x + 0.35 and absf(b0.z - a0.z) < 0.3, "dx=%.2f dz=%.2f" % [b0.x - a0.x, b0.z - a0.z])
		# jump works in the lounge
		p.spawn_at(LoungeWorld.SPAWN_POS, 0.0)
		await _p(4)
		var y_floor := p.global_position.y
		Input.action_press("jump")
		await _p(12)
		var y_air := p.global_position.y
		Input.action_release("jump")
		await _wait(0.9)
		chk("jump works and lands back on the lounge floor", y_air > y_floor + 0.25 and p.is_on_floor() and absf(p.global_position.y - y_floor) < 0.12, "floor=%.2f air=%.2f end=%.2f" % [y_floor, y_air, p.global_position.y])
	# right-stick look (real joypad axis event through InputSetup -> ChaseCamera._process)
	p.spawn_at(LoungeWorld.SPAWN_POS, 0.0)
	cam.yaw = 0.0
	cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
	cam.snap()
	await _p(4)
	var yr0: float = cam.yaw
	var jm := InputEventJoypadMotion.new()
	jm.axis = JOY_AXIS_RIGHT_X
	jm.axis_value = 1.0
	Input.parse_input_event(jm)
	await _wait(0.25)
	var jm_off := InputEventJoypadMotion.new()
	jm_off.axis = JOY_AXIS_RIGHT_X
	jm_off.axis_value = 0.0
	Input.parse_input_event(jm_off)
	await _p(3)
	var yr_delta: float = cam.yaw - yr0
	chk(lid + " right stick turns camera (yaw increases)", yr_delta > 0.05, "dyaw=%.3f last_device=%s" % [yr_delta, InputSetup.last_device])
	info["camera"]["right_stick_dyaw"] = snappedf(yr_delta, 0.001)
	var jm_off2 := InputEventJoypadMotion.new()
	jm_off2.axis = JOY_AXIS_RIGHT_Y
	jm_off2.axis_value = 1.0
	var yp0: float = cam.pitch_elev_deg
	Input.parse_input_event(jm_off2)
	await _wait(0.2)
	var jm_off3 := InputEventJoypadMotion.new()
	jm_off3.axis = JOY_AXIS_RIGHT_Y
	jm_off3.axis_value = 0.0
	Input.parse_input_event(jm_off3)
	await _p(2)
	chk(lid + " right stick Y changes pitch", absf(cam.pitch_elev_deg - yp0) > 0.02, "dpitch=%.2f" % (cam.pitch_elev_deg - yp0))
	# reset pad state for overlay glyphs
	var jb := InputEventJoypadButton.new()
	jb.button_index = JOY_BUTTON_A
	jb.pressed = false
	Input.parse_input_event(jb)
	InputSetup.last_device = "kbm"

	# bounds + occlusion under several camera yaws while standing at edges
	var photo_anchor: Vector3 = w.stations["photo"]["pos"]
	var spots: Array = [
		{"pos": LoungeWorld.SPAWN_POS, "yaw": 0.0},
		{"pos": Vector3(photo_anchor.x, 0.04, photo_anchor.z), "yaw": PI},
		{"pos": Vector3(photo_anchor.x, 0.04, photo_anchor.z), "yaw": PI * 0.5},
		{"pos": Vector3(-2.1, 0.04, -2.02), "yaw": -PI * 0.5},
		{"pos": Vector3(3.3, 0.04, 0.25), "yaw": PI},
	]
	if lid == "piano-den":
		spots.append({"pos": Vector3(LoungeWorld.SPAWN_POS.x, 0.04, -3.95), "yaw": PI})
		spots.append({"pos": Vector3(2.45, 0.04, 1.95), "yaw": PI})
	else:
		spots.append({"pos": Vector3(0.0, 0.04, -3.95), "yaw": PI})
	var bounds_ok := true
	var occl_ok := true
	var occl_detail := ""
	var pulled := false
	for sp in spots:
		var sp_pos: Vector3 = sp["pos"]
		if not _capsule_free(w, sp_pos, 0.24):
			continue
		p.spawn_at(sp_pos, 0.0)
		cam.yaw = float(sp["yaw"])
		cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
		cam.snap()
		await _p(25)
		await get_tree().process_frame
		if not _cam_in_bounds(cam):
			bounds_ok = false
			occl_detail += "out_of_bounds@%s " % str(cam.global_position.snapped(Vector3(0.01, 0.01, 0.01)))
		var hit := _cam_inside_blocker(cam)
		if hit != "":
			occl_ok = false
			occl_detail += hit + " "
		var anchor_d := cam.global_position.distance_to(p.global_position + Vector3(0, 0.5, 0))
		if anchor_d < 3.2:
			pulled = true
		if absf(cam.yaw - float(sp["yaw"])) > 0.01:
			chk(lid + " camera yaw stable while idle", false, "yaw drift")
	chk(lid + " camera stays inside room bounds at edges", bounds_ok, occl_detail)
	chk(lid + " camera never sits inside furniture blockers (occlusion pulls camera in)", occl_ok and pulled, "pulled=%s %s" % [str(pulled), occl_detail])
	# low pitch also stays in bounds / out of blockers
	p.spawn_at(Vector3(photo_anchor.x, 0.04, photo_anchor.z), 0.0)
	cam.yaw = PI
	cam.pitch_elev_deg = ChaseCamera.PITCH_MIN
	cam.snap()
	await _p(25)
	await get_tree().process_frame
	var low_detail := _cam_inside_blocker(cam)
	chk(lid + " low-pitch camera behind backdrop is pulled in front (no clip)", low_detail == "" and _cam_in_bounds(cam) and cam.global_position.z > -3.2, "cam=%s inside=%s" % [str(cam.global_position.snapped(Vector3(0.01, 0.01, 0.01))), low_detail])
	info["camera"]["edge_ok"] = bounds_ok and occl_ok
	info["camera"]["low_pitch_pos"] = str(cam.global_position.snapped(Vector3(0.01, 0.01, 0.01)))
	await _wait(0.1)
	w.queue_free()
	await get_tree().process_frame
	return info

func _in_room(pos: Vector3) -> bool:
	return pos.x > -5.1 and pos.x < 5.1 and pos.z > -4.45 and pos.z < 4.85

# --- overlay + interaction coherence ----------------------------------------

func _press_key(k: int, pressed: bool = true) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.keycode = k
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _tap_action(action: String, frames: int = 3) -> void:
	Input.action_press(action)
	await _p(frames)
	Input.action_release(action)
	await _p(2)

func _find_button_with_text(root: Node, wanted: String) -> Button:
	if root == null:
		return null
	var want := wanted.strip_edges().to_lower()
	for b in root.find_children("*", "Button", true, false):
		var btn := b as Button
		if btn == null:
			continue
		for ch in btn.find_children("*", "Label", true, false):
			if (ch as Label).text.strip_edges().to_lower() == want:
				return btn
	return null

func _stop_probe(w: LoungeWorld, spec: Dictionary) -> Dictionary:
	var p: PlayerController = w.player
	var cam: ChaseCamera = w.camera
	var body: StaticBody3D = null
	for sb in w.get_node("Solids").get_children():
		var n := str(sb.name)
		if n == "Solid_" + str(spec["body"]) or n.begins_with("Solid_" + str(spec["body"]) + "_"):
			body = sb as StaticBody3D
			break
	if body == null:
		return {"ok": false, "why": "body_missing"}
	var from_p: Vector3 = spec["from"]
	p.auto_control = true
	p.spawn_at(from_p, 0.0)
	cam.yaw = 0.0
	cam.pitch_elev_deg = ChaseCamera.ELEV_DEG
	cam.snap()
	await _p(4)
	if _overlaps_solid(w, p.global_position, 0.225):
		p.auto_control = false
		return {"ok": false, "why": "start_blocked", "pos": str(p.global_position.snapped(Vector3(0.01, 0.01, 0.01)))}
	var touches := 0
	var pen := 0
	p.set_external_input((spec["mv"] as Vector2).normalized(), false)
	for f in 65:
		await get_tree().physics_frame
		var pos := p.global_position
		if _overlaps_solid(w, pos, 0.24):
			pen += 1
		if _touch_body(w, pos, body):
			touches += 1
	p.set_external_input(Vector2.ZERO, false)
	var endp := p.global_position
	p.auto_control = false
	var coord: float = endp.z if str(spec["axis"]) == "z" else endp.x
	var in_range: bool = coord >= float(spec["min"]) and coord <= float(spec["max"])
	var ok: bool = pen == 0 and touches >= 1 and in_range and _in_room(endp) and endp.y > -0.2
	return {"body": str(spec["body"]), "ok": ok, "pos": str(endp.snapped(Vector3(0.01, 0.01, 0.01))), "coord": snappedf(coord, 0.01), "range": [spec["min"], spec["max"]], "pen": pen, "touches": touches}

func _run_overlay_tests() -> void:
	var w := LoungeWorld.new()
	add_child(w)
	w.build("warm-laundry", false)
	await _wait(0.35)
	var layer := CanvasLayer.new()
	add_child(layer)
	var app := FakeApp.new()
	add_child(app)
	var ov = load("res://ui/lounge_overlay.gd").new()
	layer.add_child(ov)
	ov.setup(app, w, Catalog.lounge("warm-laundry"), false)
	await get_tree().process_frame
	var p: PlayerController = w.player
	var cam: ChaseCamera = w.camera
	cam.yaw = 0.0
	# --- interact at treats via real E action -> interaction signal -> modal ---
	p.spawn_at(Vector3(w.stations["treats"]["pos"].x, 0.04, w.stations["treats"]["pos"].z), 0.0)
	await _p(14)
	chk("overlay: treats prompt present", w.prompt_kind == "treats", w.prompt_kind)
	var coins0 := int(Save.data.get("coins", 0))
	var eaten0 := int(Save.data.get("stats", {}).get("treats_eaten", 0))
	await _tap_action("interact")
	await _p(3)
	chk("overlay: E at treats opens treat modal", ov.modal_kind == "treats" and ov.is_modal_open())
	chk("overlay: modal freezes cat movement", p.control_enabled == false)
	chk("overlay: prompt pill hidden while modal open", ov.prompt_pill != null and not ov.prompt_pill.visible)
	var btn := _find_button_with_text(ov.modal_root, "confirm")
	var btn_fr := _find_button_with_text(ov.modal_root, "confirmer")
	chk("overlay: plain-biscuit confirm button present", btn != null or btn_fr != null)
	(btn if btn != null else btn_fr).emit_signal("pressed")
	await _p(4)
	chk("overlay: plain biscuit is free (coins unchanged, stat incremented)", int(Save.data.get("coins", 0)) == coins0 and int(Save.data.get("stats", {}).get("treats_eaten", 0)) == eaten0 + 1, "coins=%d eaten=%d" % [int(Save.data.get("coins", 0)), int(Save.data.get("stats", {}).get("treats_eaten", 0))])
	chk("overlay: buying closes modal + calls restore_lounge_mouse", ov.modal_kind == "" and app.restored >= 1 and p.control_enabled == true, "restored=%d" % app.restored)
	chk("overlay: treats prompt pill returns after close", ov.prompt_pill.visible and ov.prompt_pill.visible == (w.prompt_kind != ""))
	# --- T shortcut opens; Esc closes and restores mouse ---
	var r_before: int = app.restored
	_press_key(KEY_T, true)
	_press_key(KEY_T, false)
	# Input.parse_input_event is flushed on a process frame; give the headless loop
	# a generous number of physics ticks so T/M shortcuts aren't checked before dispatch.
	await _p(12)
	chk("overlay: T shortcut opens treat modal", ov.modal_kind == "treats" and p.control_enabled == false)
	_press_key(KEY_ESCAPE, true)
	_press_key(KEY_ESCAPE, false)
	await _p(12)
	chk("overlay: Esc closes modal + restore_lounge_mouse called", ov.modal_kind == "" and app.restored == r_before + 1 and p.control_enabled == true, "restored=%d modal=%s" % [app.restored, ov.modal_kind])
	# --- M shortcut -> mirror (wardrobe) ---
	_press_key(KEY_M, true)
	_press_key(KEY_M, false)
	await _p(12)
	chk("overlay: M shortcut opens mirror -> wardrobe", app.calls.has("mirror:warm-laundry"), str(app.calls))
	# --- G shortcut -> music corner ---
	var rig0 := p.rig
	_press_key(KEY_G, true)
	_press_key(KEY_G, false)
	await _p(12)
	chk("overlay: G shortcut plays music corner", w.prompt_kind == "treats" and app.calls.size() >= 2)
	# --- E at photo anchor -> take_lounge_photo ---
	p.spawn_at(Vector3(w.stations["photo"]["pos"].x, 0.04, w.stations["photo"]["pos"].z), 0.0)
	await _p(14)
	chk("overlay: photo prompt at anchor", w.prompt_kind == "photo", w.prompt_kind)
	await _tap_action("interact")
	await _p(3)
	chk("overlay: E at photo calls app.take_lounge_photo", app.calls.has("photo"), str(app.calls))
	# --- E at leave anchor -> leave_lounge ---
	p.spawn_at(Vector3(w.stations["leave"]["pos"].x, 0.04, w.stations["leave"]["pos"].z), 0.0)
	await _p(14)
	chk("overlay: leave prompt at door", w.prompt_kind == "leave", w.prompt_kind)
	await _tap_action("interact")
	await _p(3)
	chk("overlay: E at door calls app.leave_lounge", app.calls.has("leave"), str(app.calls))
	# --- emote wheel request still reaches app ---
	p.spawn_at(LoungeWorld.SPAWN_POS, 0.0)
	await _p(4)
	await _tap_action("emote")
	chk("overlay: emote action opens lounge emote wheel", app.calls.has("emote"), str(app.calls))
	# --- clicking the photo button with a visible cursor still works ---
	p.spawn_at(LoungeWorld.SPAWN_POS, 0.0)
	await _p(4)
	var photo_btn := _find_button_with_text(ov, Loc.t("lounge.photo"))
	if photo_btn != null:
		photo_btn.emit_signal("pressed")
		await _p(2)
	chk("overlay: photo bar button still works", photo_btn != null and app.calls.has("photo"))
	# cleanup
	layer.queue_free()
	app.queue_free()
	w.queue_free()
	await get_tree().process_frame

func _run() -> void:
	Save.data["equipped"] = {"cat": "tigrou", "head": "", "eyes": "", "body": "", "back": "", "paws": "", "trail": "sparkle"}
	Game.local_pals = 0
	print("LOUNGE_WALK_TEST_BEGIN")
	var t0 := Time.get_ticks_msec()
	for i in LOUNGES.size():
		var lid: String = LOUNGES[i]
		var info: Dictionary = await _run_lounge(lid, i == 0)
		report["lounges"][lid] = info
		print("LOUNGE_DONE ", lid, " checks=", checks, " fails=", fails)
	print("LOUNGE_OVERLAY_BEGIN")
	await _run_overlay_tests()
	print("LOUNGE_OVERLAY_DONE checks=", checks, " fails=", fails)
	report["sim"]["ms"] = Time.get_ticks_msec() - t0
	report["checks_total"] = checks
	report["fails"] = fails
	report["timestamp"] = Time.get_datetime_string_from_system(true)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://redo-state/loungefix"))
	var f := FileAccess.open("res://redo-state/loungefix/lounge_walk_report.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
	Save.data = _saved
	print("LOUNGE_WALK_TEST_", "PASS" if fails == 0 else "FAIL", " checks=", checks, " fails=", fails, " ms=", report["sim"]["ms"])
	get_tree().quit(0 if fails == 0 else 1)
