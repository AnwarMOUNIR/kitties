class_name TactileProp
extends Node3D
## Base class for every interactive giant prop. Layout/visuals/colliders come from
## PropFactory; real paw contact (walk + land) drives material-specific visual
## response, original sound, persistent state and fair-play rules.
## Collision stays stable except the explicitly telegraphed pink-bar collapse and
## the moving boiler plate (AnimatableBody3D).

signal collapsed(prop: TactileProp)

var family_id := ""
var variant_id := ""
var theme_id := "toy-cupboard"
var landing_index := 0
var heading := Vector3(0, 0, -1)
var top_size := Vector2(2.4, 1.7)
var colliders: Array = []
var debris_root: Node3D
var state: Dictionary = {}
var contact_count := 0
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _last_land_ms := -1000
var _last_part_ms: Dictionary = {}
var _last_flake_ms := -1000
var _last_landing := false
var _cat_on: Node = null
var _active_part := -1
var _squash_tweens: Dictionary = {}
var _wobble_tweens: Dictionary = {}
var _node_tw: Dictionary = {}
var _mat_cache: Dictionary = {}
var _warned := false
var _steam_phase := 0.0
var _steam_cat: Node = null
var _drip_timer := 0.0
var _collapsed := false
# ---- fourth pass: sustained weight squish + breakables ----
var _weight := 0.0
var _weight_vel := 0.0
var _weight_impulse := 0.0
var _squish_cfg: Dictionary = {}
var _squish_roots: Array = []
var _squish_base: Dictionary = {}
var _squish_ready := false
var _cat_lp := Vector3.ZERO
var _has_cat_lp := false
var _break_started := false

func configure(p_family: String, p_variant: String, p_theme: String, p_landing_index: int, p_heading: Vector3) -> void:
	family_id = p_family
	variant_id = p_variant
	theme_id = p_theme
	landing_index = p_landing_index
	heading = p_heading
	_rng.seed = hash(family_id + ":" + variant_id + ":" + str(landing_index))
	name = "Prop_%s_%s" % [family_id, variant_id]
	debris_root = Node3D.new()
	debris_root.name = "Debris"
	add_child(debris_root)

func _mat(color: Color, opts: Dictionary = {}) -> StandardMaterial3D:
	var key := color.to_html() + JSON.stringify(opts)
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := MeshKit.mat(color, opts)
	_mat_cache[key] = m
	return m

func _col(v) -> Color:
	if v is Color:
		return v
	return Color(str(v))

# ---------------------------------------------------------------------------
# Colliders
# ---------------------------------------------------------------------------

func add_box_collider(size: Vector3, center: Vector3 = Vector3.ZERO, part: int = 0, animatable: bool = false, meta: Dictionary = {}) -> PhysicsBody3D:
	var body: PhysicsBody3D
	if animatable:
		var ab := AnimatableBody3D.new()
		ab.sync_to_physics = true
		body = ab
	else:
		body = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = center
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# Honest full-deck landing collider: use the authored/visible top deck size.
	# Second pass removed the old 1.56 x 1.20 trim that made hitboxes smaller than
	# the art. Layout spacing now accounts for real deck depth (SectionLayout), so
	# the only cap is the outer authored collision envelope (2.45 x 1.62).
	box.size = Vector3(minf(size.x, 2.45), size.y, minf(size.z, 1.62))
	cs.shape = box
	body.add_child(cs)
	body.set_meta("prop_node", self)
	body.set_meta("prop_family", family_id)
	body.set_meta("prop_variant", variant_id)
	body.set_meta("part", part)
	for k in meta.keys():
		body.set_meta(k, meta[k])
	add_child(body)
	colliders.append(body)
	# top surface at local y = 0 if center.y = -size.y/2
	if part == 0 and not meta.has("secondary"):
		top_size = Vector2(size.x, size.z)
	return body

func add_cylinder_collider(radius: float, height: float, center: Vector3 = Vector3.ZERO, part: int = 0, meta: Dictionary = {}) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = center
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	cs.shape = cyl
	body.add_child(cs)
	body.set_meta("prop_node", self)
	body.set_meta("prop_family", family_id)
	body.set_meta("prop_variant", variant_id)
	body.set_meta("part", part)
	for k in meta.keys():
		body.set_meta(k, meta[k])
	add_child(body)
	colliders.append(body)
	top_size = Vector2(radius * 2.0, radius * 2.0)
	return body

func disable_colliders() -> void:
	for c in colliders:
		if c == null or not is_instance_valid(c):
			continue
		for ch in c.get_children():
			if ch is CollisionShape3D:
				(ch as CollisionShape3D).disabled = true
		c.collision_layer = 0

# ---------------------------------------------------------------------------
# Contact entry points (called by world on real footfall / landing)
# ---------------------------------------------------------------------------

func handle_contact(cat: Node, world_pos: Vector3, is_landing: bool, strength: float) -> void:
	if _collapsed:
		return
	_cat_on = cat
	_last_landing = is_landing
	contact_count += 1
	var lp := to_local(world_pos)
	var part := part_at(lp)
	var now := Time.get_ticks_msec()
	if is_landing:
		if now - _last_land_ms < 90:
			return
		_last_land_ms = now
		_last_part_ms[part] = now
	else:
		var last := int(_last_part_ms.get(part, -100000))
		if now - last < 75:
			return
		_last_part_ms[part] = now
	# soft props take the cat's weight (sustained while standing; landing is stronger)
	if not _squish_cfg.is_empty() or _soft_cfg().size() > 0:
		_weight_kick(is_landing, strength, lp)
	_react(lp, part, is_landing, strength, cat)

func on_cat_left(cat: Node) -> void:
	if cat == null or _cat_on == cat:
		_cat_on = null
		_steam_cat = null
	# release sustained key/bar interactions
	if family_id in ["playable-piano", "giant-keyboard", "honeycomb-keys", "rainbow-xylophone"] and _active_part >= 0:
		_release_part(_active_part)
		_active_part = -1
	# wafer relay: once the cat hops off, the surviving wafer columns give way behind it
	if family_id == "gummy-wafer-buttons" and variant_id == "wafer-collapse-relay":
		_wafer_schedule_leave()

func on_signature(cat: Node) -> void:
	var ev := "extra"
	var fam := Catalog.family(family_id)
	var events: Dictionary = fam.get("events", {})
	if events.has("extra"):
		ev = str(events["extra"])
	var color := Color(str(Catalog.theme(theme_id).get("accent", "#FFD66B")))
	_sparkle(Vector3(0, 0.18, 0.0), color, 9)
	match family_id:
		"crayon-stair": _play("wax", landing_index, -2.0, 1.0)
		"pop-it-panel": _play("pop", 6, -3.0, 1.2)
		"wrapped-butter": _play("pat", landing_index, -2.0, 1.05)
		"dough-rolling-pin": _play("wood", landing_index, -2.0, 1.0)
		"gummy-wafer-buttons": _play("click", landing_index, -2.0, 1.1)
		"heart-chocolate-crack": _play("foil", landing_index, -2.0, 1.0)
		"playable-piano": _play("note", 5, -1.0, 1.0)
		"kiwi-cup": _play("seeds", landing_index, -2.0, 1.05)
		"boba-jelly": _play("sparkle", landing_index, -2.0, 1.1)
		"wooden-close-shell": _play("knock", landing_index, -2.0, 1.0)
		"rainbow-xylophone": _play("bar", 7, -1.5, 1.0)
		"rainbow-discs-planks": _play("knock", landing_index, -2.0, 1.05)
		"honeycomb-keys": _play("drip", landing_index, -2.0, 1.0)
		"bee-jellies-honey": _play("buzz", landing_index, -2.0, 1.1)
		"midnight-appliances": _play("ding", landing_index, -2.0, 1.0)
		"boiler-steam-valves": _play("hiss", landing_index, -2.5, 1.0)
		"boiler-hot-plates": _play("chain", landing_index, -2.5, 1.0)
		"giant-keyboard": _play("click", landing_index, -2.0, 1.1)
	Game.log_contact(family_id, variant_id, "signature", _last_landing, global_position + Vector3(0, 0.2, 0), {"part": -1, "cat": str(cat.get("cat_def").get("id", "")) if cat != null and cat.get("cat_def") != null else ""})

# ---------------------------------------------------------------------------
# Part mapping
# ---------------------------------------------------------------------------

func part_at(local_pos: Vector3) -> int:
	match family_id:
		"playable-piano", "giant-keyboard", "honeycomb-keys":
			var n := int(state.get("key_count", 6))
			var x0 := float(state.get("key_x0", -1.05))
			var x1 := float(state.get("key_x1", 1.05))
			var t := clampf((local_pos.x - x0) / maxf(0.001, x1 - x0), 0.0, 0.9999)
			return int(t * float(n))
		"rainbow-xylophone":
			var n2 := int(state.get("bar_count", 8))
			var bx0 := float(state.get("bar_x0", -1.05))
			var bx1 := float(state.get("bar_x1", 1.05))
			var t2 := clampf((local_pos.x - bx0) / maxf(0.001, bx1 - bx0), 0.0, 0.9999)
			return int(t2 * float(n2))
		"pop-it-panel":
			var cols := int(state.get("cols", 7))
			var rows := int(state.get("rows", 3))
			var px0 := float(state.get("panel_x0", -1.02))
			var px1 := float(state.get("panel_x1", 1.02))
			var pz0 := float(state.get("panel_z0", -0.58))
			var pz1 := float(state.get("panel_z1", 0.58))
			var cx := clampi(int((local_pos.x - px0) / maxf(0.001, px1 - px0) * float(cols)), 0, cols - 1)
			var cz := clampi(int((local_pos.z - pz0) / maxf(0.001, pz1 - pz0) * float(rows)), 0, rows - 1)
			return clampi(cz * cols + cx, 0, cols * rows - 1)
	return 0

# ---------------------------------------------------------------------------
# Reaction dispatch
# ---------------------------------------------------------------------------

func _log(event: String, part: int = 0, extra: Dictionary = {}) -> void:
	Game.log_contact(family_id, variant_id, event, _last_landing, global_position + Vector3(0, 0.02, 0), extra)
	if _cat_on != null and is_instance_valid(_cat_on) and _cat_on.has_method("get_facing_yaw"):
		pass

func _play(event: String, index: int = 0, db: float = -1.5, pitch: float = 1.0) -> void:
	AudioDir.play_contact(family_id, event, index, db, pitch)

func _kick(amount: float = 0.35) -> void:
	# Second pass: prop mechanisms carry the reaction. Camera kick is a small
	# punctuation (58% less than the first-pass values), never the main event.
	amount *= 0.42
	if amount < 0.06:
		return
	if _cat_on != null and is_instance_valid(_cat_on) and _cat_on.get("camera_rig") != null:
		var cam = _cat_on.get("camera_rig")
		if cam != null and cam.has_method("kick"):
			cam.kick(amount)

func _kill_tween(key: String) -> void:
	if _node_tw.has(key):
		var old: Tween = _node_tw[key]
		if old != null and old.is_valid():
			old.kill()
		_node_tw.erase(key)

func _track(key: String, tw: Tween) -> Tween:
	_node_tw[key] = tw
	return tw

func _node_base_y(node: Node3D, key: String) -> float:
	var bk := "_basey_" + key
	if not state.has(bk):
		state[bk] = node.position.y
	return float(state[bk])

## Visible press give: the visual node sinks and springs back to its stored base
## (base captured once; repeated contacts never drift).
func _dip(node, amount: float, dur: float = 0.24) -> void:
	if node == null or not is_instance_valid(node) or not (node is Node3D):
		return
	if Settings.is_reduced_motion():
		return
	var n := node as Node3D
	var key := "dip_" + str(n.get_instance_id())
	var by := _node_base_y(n, str(n.get_instance_id()))
	_kill_tween(key)
	var tw := create_tween()
	tw.tween_property(n, "position:y", by - amount, maxf(0.05, dur * 0.32)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(n, "position:y", by, dur).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_track(key, tw)

func _bounce_node(node, amount: float, dur: float = 0.34) -> void:
	if node == null or not is_instance_valid(node) or not (node is Node3D):
		return
	if Settings.is_reduced_motion():
		return
	var n := node as Node3D
	var key := "dip_" + str(n.get_instance_id())
	var by := _node_base_y(n, str(n.get_instance_id()))
	_kill_tween(key)
	var tw := create_tween()
	tw.tween_property(n, "position:y", by + amount, dur * 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(n, "position:y", by, dur * 0.70).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_track(key, tw)

# ---------------------------------------------------------------------------
# Fourth pass — sustained weight squish for soft tactile props
# While the cat stands on the prop the visible body actually compresses: the
# deform roots are scaled about the walk plane AND shifted down by the same
# amount as the compression, so their base stays grounded while the walk face
# visibly sinks under the paws, and the sides bulge out. Landing adds an
# impulse dip; leaving lets the spring push it back to rest.
# ---------------------------------------------------------------------------

func _soft_cfg() -> Dictionary:
	match family_id:
		"wrapped-butter":
			return {"amt": 0.175, "bulge": 0.82, "h": 0.72, "kick_land": 0.80, "kick_step": 0.30, "tilt": 0.075}
		"dough-rolling-pin":
			return {"amt": 0.155, "bulge": 0.68, "h": 0.68, "kick_land": 0.80, "kick_step": 0.28, "tilt": 0.06}
		"gummy-wafer-buttons":
			if variant_id == "wafer-collapse-relay":
				return {}
			return {"amt": 0.165, "bulge": 0.82, "h": 0.64, "kick_land": 0.90, "kick_step": 0.32, "tilt": 0.06}
		"heart-chocolate-crack":
			if variant_id == "crackable-pink-bar":
				return {}
			return {"amt": 0.115, "bulge": 0.56, "h": 0.72, "kick_land": 0.65, "kick_step": 0.24, "tilt": 0.05}
		"kiwi-cup":
			return {"amt": 0.155, "bulge": 0.70, "h": 0.72, "kick_land": 0.85, "kick_step": 0.30, "tilt": 0.065}
		"boba-jelly":
			return {"amt": 0.185, "bulge": 0.86, "h": 0.66, "kick_land": 0.95, "kick_step": 0.34, "tilt": 0.065}
		"bee-jellies-honey":
			return {"amt": 0.175, "bulge": 0.84, "h": 0.66, "kick_land": 0.95, "kick_step": 0.36, "tilt": 0.0}
		"honeycomb-keys":
			return {"amt": 0.095, "bulge": 0.52, "h": 0.62, "kick_land": 0.60, "kick_step": 0.22, "tilt": 0.035}
	return {}

func _ensure_squish() -> void:
	if _squish_ready:
		return
	_squish_ready = true
	_squish_cfg = _soft_cfg()
	if _squish_cfg.is_empty():
		return
	var roots: Array = []
	if family_id == "bee-jellies-honey":
		var bn = state.get("bounce_node")
		if bn is Node3D:
			roots.append(bn)
	else:
		for ch in get_children():
			if not (ch is Node3D):
				continue
			if ch is PhysicsBody3D or ch == debris_root:
				continue
			var n := ch as Node3D
			if n.position.length() > 0.012:
				continue
			if not n.visible:
				continue
			if str(n.name) in ["BreakChunks", "Rails", "BreakHollow"]:
				continue
			roots.append(n)
	_squish_roots = roots
	for r in roots:
		_squish_base[r] = {"pos": (r as Node3D).position, "scale": (r as Node3D).scale}
	var top = state.get("top_node")
	if top is Node3D and is_instance_valid(top):
		if not _squish_base.has(top):
			_squish_base[top] = {"pos": (top as Node3D).position, "scale": (top as Node3D).scale}
		state["_tilt_base"] = (top as Node3D).rotation

func _weight_kick(is_landing: bool, strength: float, lp: Vector3) -> void:
	_ensure_squish()
	if _squish_cfg.is_empty():
		return
	_cat_lp = lp
	_has_cat_lp = true
	var k := float(_squish_cfg.get("kick_land", 0.8) if is_landing else _squish_cfg.get("kick_step", 0.28))
	_weight_impulse = maxf(_weight_impulse, k * clampf(strength, 0.45, 1.25))

func _update_weight(delta: float) -> void:
	if not _squish_ready:
		_ensure_squish()
	if _squish_cfg.is_empty():
		return
	var engaged := false
	if _cat_on != null and is_instance_valid(_cat_on) and _cat_on is Node3D:
		var c3 := _cat_on as Node3D
		if c3.is_inside_tree():
			var lc: Vector3 = to_local(c3.global_position)
			# safety auto-release if the cat left without on_cat_left (jump/teleport)
			if absf(lc.x) <= maxf(top_size.x, 2.0) * 0.5 + 0.95 and absf(lc.z) <= maxf(top_size.y, 1.6) * 0.5 + 0.95 and lc.y > -1.8 and lc.y < 1.5:
				engaged = true
				_cat_lp = Vector3(lc.x, 0.0, lc.z)
				_has_cat_lp = true
			else:
				_cat_on = null
	# weight spring: quick ramp onto the prop, bouncy recovery when it leaves
	var target := 1.0 if engaged else 0.0
	_weight_vel += (target - _weight) * 190.0 * delta
	_weight_vel *= exp(-19.0 * delta)
	_weight = clampf(_weight + _weight_vel * delta, 0.0, 1.35)
	_weight_impulse *= exp(-5.2 * delta)
	if _weight_impulse < 0.002:
		_weight_impulse = 0.0
	if not engaged and absf(_weight) < 0.003 and absf(_weight_vel) < 0.02 and _weight_impulse <= 0.0:
		_weight = 0.0
		_weight_vel = 0.0
	var amt := float(_squish_cfg.get("amt", 0.1))
	var bulge := float(_squish_cfg.get("bulge", 0.5))
	var h := float(_squish_cfg.get("h", 0.7))
	var s := clampf(amt * (_weight + _weight_impulse), -0.04, 0.27)
	set_meta("deform_s", s)
	var sy := 1.0 - s
	var sxz := 1.0 + bulge * s
	for r in _squish_roots:
		if r == null or not is_instance_valid(r):
			continue
		var b: Dictionary = _squish_base.get(r, {})
		if b.is_empty():
			continue
		var n := r as Node3D
		var bpos: Vector3 = b["pos"]
		var bscale: Vector3 = b["scale"]
		n.position = Vector3(bpos.x, bpos.y - h * s, bpos.z)
		n.scale = Vector3(bscale.x * sxz, bscale.y * sy, bscale.z * sxz)
	# localised paw dent: the walk face leans toward the cat's standing point
	var top = state.get("top_node")
	if top is Node3D and is_instance_valid(top) and float(_squish_cfg.get("tilt", 0.0)) > 0.0:
		var tn := top as Node3D
		var base_rot: Vector3 = state.get("_tilt_base", Vector3.ZERO)
		var tl := float(_squish_cfg.get("tilt", 0.0))
		var lx := _cat_lp.x if _has_cat_lp else 0.0
		var lz := _cat_lp.z if _has_cat_lp else 0.0
		var wv := clampf(_weight + _weight_impulse * 0.5, 0.0, 1.15)
		tn.rotation = Vector3(base_rot.x + clampf(lz * tl, -0.09, 0.09) * wv, base_rot.y, base_rot.z + clampf(-lx * tl, -0.09, 0.09) * wv)

func _react(lp: Vector3, part: int, is_landing: bool, strength: float, cat: Node) -> void:
	var accent := Color(str(Catalog.theme(theme_id).get("accent", "#FFD66B")))
	var land := is_landing
	match family_id:
		"crayon-stair":
			_squash(state.get("body_node"), 0.14 if land else 0.075, 0.22)
			_dip(state.get("body_node"), 0.045 if land else 0.02)
			_play("chip" if land else "crinkle", landing_index, -2.5)
			if land:
				_play("wax", landing_index, -5.0, 0.92 + 0.03 * (landing_index % 4))
				_burst(Vector3(lp.x * 0.4, 0.03, lp.z * 0.4), _col(state.get("wax_color", Color("#D94A3B"))), 6, 0.12)
				_add_flake(Vector3(lp.x + _rng.randf_range(-0.22, 0.22), 0.024, lp.z + _rng.randf_range(-0.2, 0.2)), _col(state.get("chip_color", Color("#F9E8CE"))), 0.075)
				_add_flake(Vector3(lp.x + _rng.randf_range(-0.3, 0.3), 0.024, lp.z + _rng.randf_range(-0.24, 0.24)), _col(state.get("chip_color", Color("#F9E8CE"))), 0.06)
				_kick(0.3)
				_log("chip", 0, {"landing": true})
			else:
				if _rng.randf() < 0.75:
					_burst(lp + Vector3(0, 0.03, 0), _col(state.get("wax_color", Color("#D94A3B"))), 3, 0.08)
				if _rng.randf() < 0.55:
					_add_flake(Vector3(lp.x + _rng.randf_range(-0.18, 0.18), 0.022, lp.z + _rng.randf_range(-0.16, 0.16)), _col(state.get("chip_color", Color("#F9E8CE"))), 0.055)
				_log("crinkle")
		"pop-it-panel":
			_react_popit(lp, part, land)
		"wooden-close-shell":
			if land and not bool(state.get("closed", false)):
				state["closed"] = true
				_play("creak", landing_index, -2.0)
				_play("knock", landing_index, -3.5)
				_close_shell()
				_log("creak", 0, {"landing": true})
				_burst(Vector3(0, 0.03, 0.0), _col(state.get("dust_color", Color("#F6D9A8"))), 5, 0.07)
				_sparkle(Vector3(0, 0.08, 0.1), Color("#FFE9B8"), 4)
				_kick(0.35)
			else:
				_play("knock", landing_index, -2.2, 1.0 + (0.05 if land else -0.03))
				_wobble(state.get("group_node"), 0.045 if land else 0.02)
				_squash(state.get("group_node"), 0.06 if land else 0.025, 0.18)
				_dip(state.get("group_node"), 0.035 if land else 0.015)
				if land:
					_kick(0.22)
				_log("knock", 0, {"closed": bool(state.get("closed", false))})
		"rainbow-xylophone":
			_react_xylophone(lp, part, land)
		"rainbow-discs-planks":
			_squash(state.get("squash_node"), 0.085 if land else 0.035, 0.2)
			_wobble(state.get("rock_node", self), 0.045 if land else 0.02)
			_dip(state.get("rock_node"), 0.035 if land else 0.012)
			if variant_id in ["disc-stack", "round-disc-crossing", "half-disc-turn"]:
				_spin(state.get("rock_node"), 0.34 if land else 0.14)
			if land:
				_play("thunk", landing_index, -1.8, 0.94 + 0.04 * (landing_index % 4))
				_burst(Vector3(lp.x * 0.5, 0.04, lp.z * 0.4), Color("#E8C58A"), 3, 0.06)
				_kick(0.36)
				_log("thunk", 0, {"landing": true})
			else:
				_play("knock", landing_index, -3.4, 0.95 + 0.05 * (landing_index % 3))
				_log("knock")
		"wrapped-butter":
			# sustained body squish comes from _update_weight; here: crumb/flake spray + crust crackle
			var chips_broken := _break_loose_chunks(2 if land else (1 if strength >= 0.8 else 0), lp)
			_play("flake" if land else "crinkle", landing_index, -2.2)
			if land:
				_play("pat", landing_index, -4.5, 0.94)
				_burst(Vector3(lp.x * 0.5, 0.035, lp.z * 0.4), Color("#F7E6B8"), 6, 0.11)
				_add_persistent_flakes(lp, Color("#F5E0A8"), 3)
				_add_persistent_flakes(lp, Color("#FFF3D0"), 1, 0.05)
				_kick(0.32)
				_log("flake", 0, {"landing": true, "chips": chips_broken})
			else:
				if _rng.randf() < 0.8:
					_burst(lp + Vector3(0, 0.03, 0), Color("#F7E6B8"), 2, 0.065)
				if _rng.randf() < 0.6:
					_add_persistent_flakes(lp, Color("#F5E0A8"), 1)
				_log("crinkle", 0, {"chips": chips_broken})
		"dough-rolling-pin":
			_play("crumble" if land else "dough", landing_index, -2.4)
			if state.has("pin_node") and state["pin_node"] != null:
				_roll_pin(0.95 if land else 0.38, 1.0 if land else -1.0)
			if land:
				_play("wood" if state.has("pin_node") and state["pin_node"] != null else "dough", landing_index, -4.0)
				_burst(Vector3(lp.x * 0.4, 0.04, lp.z * 0.3), Color("#FFF3D8"), 5, 0.11, "puff")
				_add_persistent_flakes(lp, Color("#F4D9A4"), 2)
				_kick(0.28)
				_log("crumble", 0, {"landing": true})
			else:
				if _rng.randf() < 0.65:
					_burst(lp + Vector3(0, 0.03, 0), Color("#FFF3D8"), 2, 0.07, "puff")
				_log("dough")
		"gummy-wafer-buttons":
			_react_gummy(lp, land)
		"heart-chocolate-crack":
			if variant_id == "crackable-pink-bar":
				_react_pink_bar(lp, land)
			else:
				_wobble(state.get("candy_node"), 0.09 if land else 0.04)
				_squash(state.get("candy_node"), 0.13 if land else 0.05, 0.22)
				_play("foil" if (land or _rng.randf() < 0.7) else "snap", landing_index, -2.4, 0.95 + 0.03 * (landing_index % 3))
				if land:
					var snapped := _break_loose_chunks(2, lp, "snap_chunks")
					_play("snap", landing_index, -4.8, 1.06)
					_kick(0.22)
					_sparkle(Vector3(lp.x * 0.4, 0.07, lp.z * 0.3), Color("#FFD1D8"), 4)
					_add_persistent_flakes(lp, Color("#5A3324"), 2, 0.05)
					if snapped > 0:
						_burst(Vector3(-0.36, 0.12, 0.64), Color("#8A5236"), 7, 0.075)
						_burst(Vector3(-0.36, 0.13, 0.64), Color("#FFF0D8"), 4, 0.055)
						_log("chocolate_snap", 0, {"landing": true, "halves": snapped})
				_log("foil", 0, {"landing": land})
		"playable-piano", "giant-keyboard", "honeycomb-keys":
			_react_key(lp, part, land, cat)
		"kiwi-cup":
			_play("flesh", landing_index, -2.4, 0.95 + 0.03 * (landing_index % 3))
			if land:
				_play("seeds", landing_index, -4.2)
				_burst(Vector3(lp.x * 0.5, 0.04, lp.z * 0.35), Color("#2E2A20"), 6, 0.06, "seed")
				_add_persistent_flakes(lp, Color("#3E3A28"), 3, 0.036)
				_sparkle(Vector3(lp.x * 0.4, 0.07, lp.z * 0.3), Color("#B6E36A"), 3)
				_kick(0.26)
				_log("seeds", 0, {"landing": true})
			else:
				if _rng.randf() < 0.6:
					_burst(lp + Vector3(0, 0.04, 0), Color("#2E2A20"), 2, 0.042, "seed")
				if _rng.randf() < 0.4:
					_play("glass", landing_index, -5.0)
				if _rng.randf() < 0.45:
					_add_persistent_flakes(lp, Color("#3E3A28"), 1, 0.032)
				_log("flesh")
		"boba-jelly":
			_sink_jelly(land)
			_play("boing" if land else "clink", landing_index, -2.6, 0.95 + 0.03 * (landing_index % 3))
			if land:
				_play("sparkle", landing_index, -4.0)
				_sparkle(Vector3(lp.x * 0.4, 0.08, lp.z * 0.3), accent.lerp(Color("#F4B8FF"), 0.5), 7 if not Settings.is_reduced_effects() else 3)
				_kick(0.16)
				_log("boing", 0, {"landing": true})
			else:
				_log("clink")
		"bee-jellies-honey":
			# weight squish / bounce is driven by _update_weight on the bounce group
			_wobble(state.get("bounce_node", self), 0.045 if land else 0.018)
			state["bee_excite"] = minf(1.6, float(state.get("bee_excite", 0.0)) + (1.1 if land else 0.55))
			_play("buzz" if land else "wood", landing_index, -2.8, 1.0 + 0.04 * (landing_index % 3))
			if land:
				_play("squish", landing_index, -3.8)
				_kick(0.22)
				_log("squish", 0, {"landing": true})
			else:
				_log("buzz")
		"midnight-appliances":
			_squash(state.get("top_node"), 0.09 if land else 0.04, 0.2)
			_dip(state.get("top_node"), 0.035 if land else 0.014)
			_play("clack" if not state.has("toast_node") else "spring", landing_index, -2.2)
			if state.has("toast_node") and state["toast_node"] != null:
				_pop_toast(0.26 if land else 0.11)
				_play("bell" if land else "ding", landing_index, -3.4, 0.98)
				_sparkle(Vector3(0.0, 0.22, 0.0), Color("#FFD58A"), 4 if land else 2)
			elif land:
				_play("ding", landing_index, -3.4)
			if state.has("ladle_node") and state["ladle_node"] != null:
				state["ladle_impulse"] = (1.0 if land else 0.45)
			if land:
				_kick(0.24)
			_log("spring" if state.has("toast_node") else "clack", 0, {"landing": land})
		"boiler-steam-valves":
			_squash(state.get("top_node"), 0.08 if land else 0.035, 0.2)
			_dip(state.get("top_node"), 0.03 if land else 0.012)
			_wobble(state.get("rock_node", self), 0.035 if land else 0.015)
			_play("clank", landing_index, -1.8, 0.95 + 0.04 * (landing_index % 3))
			if land:
				_play("hiss", landing_index, -4.5)
				_turn_valve(PI * 0.5)
				_steam_cat = cat
				if _steam_phase <= 0.0:
					_steam_phase = 0.01
				_steam_cloud(Vector3(0, 0.08, 0), 4, 0.15)
				_kick(0.28)
				_log("clank", 0, {"landing": true})
			else:
				_turn_valve(PI * 0.16)
				_play("whistle", landing_index, -6.5, 0.95)
				_log("clank")
		"boiler-hot-plates":
			_squash(state.get("rock_node"), 0.075 if land else 0.03, 0.2)
			_dip(state.get("rock_node"), 0.035 if land else 0.012)
			_wobble(state.get("rock_node"), 0.03 if land else 0.012)
			if state.has("moving_collider"):
				state["moving_boost"] = 1.8 if land else 1.3
			if state.has("ladle_node") and state["ladle_node"] != null:
				state["ladle_impulse"] = (1.0 if land else 0.45)
			_play("clank" if land else "chain", landing_index, -2.0, 0.96 + 0.03 * (landing_index % 3))
			if land:
				_play("chain", landing_index, -4.2)
				_play("steam", landing_index, -7.0)
				_steam_cloud(Vector3(lp.x * 0.5, 0.06, lp.z * 0.4), 5, 0.13)
				_sparkle(Vector3(lp.x * 0.45, 0.07, lp.z * 0.35), Color("#FF9A4A"), 5)
				_kick(0.24)
				_log("chain", 0, {"landing": true})
			else:
				_steam_cloud(Vector3(lp.x * 0.5, 0.05, lp.z * 0.4), 2, 0.085)
				_log("clank")
		_:
			_log("step")

# ---------------------------------------------------------------------------
# Per-family visible mechanisms
# ---------------------------------------------------------------------------

func _react_popit(lp: Vector3, part: int, land: bool) -> void:
	var bubbles: Array = state.get("bubbles", [])
	if part < 0 or part >= bubbles.size():
		return
	var b: Dictionary = bubbles[part]
	var node: Node3D = b["node"]
	if node == null or not is_instance_valid(node):
		return
	# Toggle both ways: every footfall flips the silicone crown (out -> concave dimple,
	# dimple -> pops back out). State persists per bubble while the section is loaded
	# and resets when the world rebuilds props on respawn.
	var was_pressed := bool(b.get("pressed", false))
	var now_pressed := not was_pressed
	b["pressed"] = now_pressed
	var dome: Node3D = b.get("dome")
	var dent: Node3D = b.get("dent")
	var rim: Node3D = b.get("rim")
	if dome != null and not is_instance_valid(dome):
		dome = null
	if dent != null and not is_instance_valid(dent):
		dent = null
	if rim != null and not is_instance_valid(rim):
		rim = null
	var bx := float(b.get("x", 0.0))
	var bz := float(b.get("z", 0.0))
	# dent leans slightly toward the paw that pressed it
	var tilt := Vector3(clampf((lp.z - bz) * 0.12, -0.16, 0.16), 0.0, clampf(-(lp.x - bx) * 0.12, -0.16, 0.16))
	var key := "pop_" + str(node.get_instance_id())
	_kill_tween(key)
	b.erase("tw")
	var rim_base: Vector3 = rim.get_meta("base_scale", rim.scale) if rim != null else Vector3.ONE
	var tw := create_tween()
	if now_pressed:
		# POP IN: the dome squashes down into the socket, then the concave crater
		# settles (ring stays; dimple clearly dips below the panel plane).
		if dome != null:
			dome.visible = true
			dome.scale = Vector3.ONE
			dome.position = Vector3.ZERO
			tw.tween_property(dome, "scale", Vector3(1.14, 0.14, 1.14), 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(dome, "position:y", -0.030, 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.tween_callback(func() -> void:
				if dome != null and is_instance_valid(dome):
					dome.visible = false
					dome.scale = Vector3.ONE
					dome.position = Vector3.ZERO)
		if dent != null:
			dent.visible = true
			dent.rotation = tilt * 0.3
			dent.scale = Vector3(1.26, 0.32, 1.26)
			tw.tween_property(dent, "scale", Vector3.ONE, 0.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(dent, "rotation", tilt, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if rim != null:
			tw.parallel().tween_property(rim, "scale", rim_base * 1.06, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.tween_property(rim, "scale", rim_base, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_play("pop", part, -1.2 if land else -2.4, 1.0 + 0.035 * float(part % 5))
	else:
		# POP BACK OUT: crater folds away, dome springs up with overshoot.
		if dent != null:
			tw.tween_property(dent, "scale", Vector3(1.24, 0.20, 1.24), 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.tween_callback(func() -> void:
				if dent != null and is_instance_valid(dent):
					dent.visible = false
					dent.scale = Vector3.ONE
					dent.rotation = Vector3.ZERO)
		else:
			tw.tween_interval(0.06)
		if dome != null:
			dome.visible = true
			dome.position = Vector3.ZERO
			dome.scale = Vector3(1.10, 0.20, 1.10)
			tw.tween_property(dome, "scale", Vector3(0.95, 1.16, 0.95), 0.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(dome, "scale", Vector3.ONE, 0.17).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		if rim != null:
			tw.parallel().tween_property(rim, "scale", rim_base * 1.06, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.tween_property(rim, "scale", rim_base, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_play("pop", part, -1.5 if land else -2.6, 1.20 + 0.03 * float(part % 5))
	b["tw"] = tw
	_track(key, tw)
	# the whole silicone panel jiggles with the paw; landing is stronger than a step
	var grp = state.get("group_node")
	if land:
		_wobble(grp, 0.014)
		_dip(grp, 0.012, 0.24)
		_kick(0.2)
	else:
		_kick(0.06)
	_log("pop", part, {"col": part % int(state.get("cols", 7)), "row": part / int(state.get("cols", 7)), "landing": land, "toggle": "in" if now_pressed else "out", "pressed": now_pressed, "x": bx, "z": bz})

func _react_xylophone(lp: Vector3, part: int, land: bool) -> void:
	var bars: Array = state.get("bars", [])
	if bars.is_empty():
		return
	part = clampi(part, 0, bars.size() - 1)
	var redip := _active_part == part
	if not redip:
		if _active_part >= 0 and _active_part < bars.size():
			_release_bar(_active_part)
		_active_part = part
		_press_bar(part, false)
	else:
		_press_bar(part, true)
	_wobble(state.get("rock_node"), 0.022 if land else 0.009)
	_squash(state.get("rock_node"), 0.045 if land else 0.02, 0.2)
	_play("bar", part, -1.2, 1.0)
	if land:
		_play("thunk", landing_index, -4.5)
		_kick(0.2)
		_burst(Vector3(lp.x * 0.5, 0.05, lp.z * 0.3), Color("#FFE9B8"), 3, 0.055)
	_log("bar", part, {"landing": land, "redip": redip})

func _react_key(lp: Vector3, part: int, is_landing: bool, _cat: Node) -> void:
	var keys: Array = state.get("keys", [])
	if keys.is_empty():
		return
	var count := keys.size()
	part = clampi(part, 0, count - 1)
	var redip := _active_part == part and bool(keys[part].get("pressed", false))
	if _active_part != part:
		if _active_part >= 0 and _active_part < keys.size():
			_release_part(_active_part)
		_active_part = part
		_press_key(part, false)
	else:
		# repeat contact on the same key: re-dip it visibly (previously only a sound played)
		_press_key(part, true)
	var is_honey := family_id == "honeycomb-keys"
	var is_kb := family_id == "giant-keyboard"
	if is_honey:
		_play("tap", part, -2.6)
		_play("note", part, -1.3, 1.0)
		_pulse_drip(0.13 if is_landing else 0.07)
	elif is_kb:
		_play("click", landing_index, -2.6, 0.95 + 0.06 * float(part % 4))
		_play("note", part, -2.2, 1.0)
	else:
		_play("click", part, -4.8, 0.92 + 0.04 * float(part % 5))
		_play("note", part, -1.1, 1.0)
	if is_landing:
		_kick(0.16)
	_log("note", part, {"landing": is_landing, "key": part, "redip": redip})
	if is_honey and is_landing:
		_sparkle(Vector3(lp.x * 0.6, 0.08, lp.z * 0.3), Color("#FFE066"), 4)

func _press_key(part: int, redip: bool = false) -> void:
	var keys: Array = state.get("keys", [])
	if part < 0 or part >= keys.size():
		return
	var b: Dictionary = keys[part]
	var node: Node3D = b["node"]
	if node == null or not is_instance_valid(node):
		return
	if not b.has("base_y"):
		b["base_y"] = node.position.y
	if not b.has("base_rot"):
		b["base_rot"] = Vector3(0.0, node.rotation.y, node.rotation.z)
	var tw: Tween = b.get("tw")
	if tw != null and tw.is_valid():
		tw.kill()
	var base_y := float(b["base_y"])
	var base_rot: Vector3 = b["base_rot"]
	var dip := float(b.get("dip", 0.065))
	if redip:
		tw = create_tween()
		tw.tween_property(node, "position:y", base_y - dip * 1.65, 0.045).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(node, "rotation:x", base_rot.x - 0.075, 0.045)
		tw.tween_property(node, "position:y", base_y - dip, 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(node, "rotation:x", base_rot.x - 0.04, 0.10)
	else:
		tw = create_tween().set_parallel(true)
		tw.tween_property(node, "position:y", base_y - dip, 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(node, "rotation:x", base_rot.x - 0.04, 0.055)
	b["tw"] = tw
	b["pressed"] = true

func _release_part(part: int) -> void:
	if family_id == "rainbow-xylophone":
		_release_bar(part)
		return
	var keys: Array = state.get("keys", [])
	if part < 0 or part >= keys.size():
		return
	var b: Dictionary = keys[part]
	var node: Node3D = b["node"]
	if node == null or not is_instance_valid(node):
		return
	var tw: Tween = b.get("tw")
	if tw != null and tw.is_valid():
		tw.kill()
	var base_y := float(b.get("base_y", 0.0))
	var base_rot: Vector3 = b.get("base_rot", Vector3(0.0, node.rotation.y, node.rotation.z))
	tw = create_tween().set_parallel(true)
	tw.tween_property(node, "position:y", base_y, 0.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "rotation:x", base_rot.x, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	b["tw"] = tw
	b["pressed"] = false
	if family_id == "playable-piano":
		_play("click", part, -7.0, 1.08)
	elif family_id == "honeycomb-keys":
		_play("tap", part, -6.0, 1.12)
	elif family_id == "giant-keyboard":
		_play("click", part, -6.5, 1.05)

func _press_bar(part: int, redip: bool = false) -> void:
	var bars: Array = state.get("bars", [])
	if part < 0 or part >= bars.size():
		return
	var b: Dictionary = bars[part]
	var node: Node3D = b["node"]
	if node == null or not is_instance_valid(node):
		return
	var tw: Tween = b.get("tw")
	if tw != null and tw.is_valid():
		tw.kill()
	var base_y := float(b.get("base_y", node.position.y))
	if not b.has("base_y"):
		b["base_y"] = base_y
	if redip:
		tw = create_tween()
		tw.tween_property(node, "position:y", base_y - 0.115, 0.05).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(node, "position:y", base_y - 0.062, 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		tw = create_tween()
		tw.tween_property(node, "position:y", base_y - 0.062, 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	b["tw"] = tw
	b["pressed"] = true

func _release_bar(part: int) -> void:
	var bars: Array = state.get("bars", [])
	if part < 0 or part >= bars.size():
		return
	var b: Dictionary = bars[part]
	var node: Node3D = b["node"]
	if node == null or not is_instance_valid(node):
		return
	var tw: Tween = b.get("tw")
	if tw != null and tw.is_valid():
		tw.kill()
	var base_y := float(b.get("base_y", 0.0))
	tw = create_tween()
	tw.tween_property(node, "position:y", base_y, 0.17).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	b["tw"] = tw
	b["pressed"] = false

func _react_gummy(lp: Vector3, land: bool) -> void:
	if variant_id == "wafer-collapse-relay":
		_wafer_contact(lp, land)
		return
	# gummy / sprinkle variants: the sustained gel squish is driven by _update_weight
	_play("wafer" if land else "squish", landing_index, -2.2)
	if variant_id in ["gummy-bounce-pad", "sprinkle-raft"]:
		_play("squish", landing_index, -3.0, 0.95 if land else 1.06)
	elif land:
		_play("squish", landing_index, -4.0)
	if variant_id in ["candy-button-belt", "sprinkle-raft"] and land:
		_play("click", landing_index, -3.0, 1.08)
		_burst(Vector3(lp.x * 0.4, 0.06, lp.z * 0.3), Color(str(Catalog.theme(theme_id).get("accent", "#FFD66B"))), 6, 0.09)
	_kick(0.26 if land else 0.0)
	_log("wafer" if land else "squish", 0, {"landing": land})

# ---------------------------------------------------------------------------
# Breakables: chunk shatter helper, loose crust/chocolate chunks, wafer relay
# ---------------------------------------------------------------------------

## Launches rigid chunk nodes: horizontal scatter, hop, then gravity fall while tumbling.
func _break_chunks(chunks: Array, base_delay: float = 0.0) -> void:
	for ch in chunks:
		if not (ch is Dictionary):
			continue
		var n = ch.get("node")
		if not (n is Node3D) or not is_instance_valid(n):
			continue
		var c := n as Node3D
		c.visible = true
		var rest: Vector3 = ch.get("rest", c.position)
		var rest_rot: Vector3 = ch.get("rot", c.rotation)
		var vel: Vector3 = ch.get("vel", Vector3(0.0, 0.45, 0.2))
		var spin: Vector3 = ch.get("spin", Vector3(0.6, 0.25, 0.5))
		var delay := base_delay + float(ch.get("delay", 0.0))
		var dur := float(ch.get("dur", 1.05))
		var fall := float(ch.get("fall", 2.8))
		var key := "chunk_" + str(c.get_instance_id())
		_kill_tween(key)
		c.position = rest
		c.rotation = rest_rot
		var tw := create_tween().set_parallel(true)
		tw.tween_property(c, "position:x", rest.x + vel.x, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT).set_delay(delay)
		tw.tween_property(c, "position:z", rest.z + vel.z, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT).set_delay(delay)
		var hop := dur * 0.32
		tw.tween_property(c, "position:y", rest.y + vel.y, hop).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT).set_delay(delay)
		tw.tween_property(c, "position:y", rest.y - fall, dur - hop).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN).set_delay(delay + hop)
		tw.tween_property(c, "rotation:x", rest_rot.x + spin.x, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT).set_delay(delay)
		tw.tween_property(c, "rotation:y", rest_rot.y + spin.y, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT).set_delay(delay)
		tw.tween_property(c, "rotation:z", rest_rot.z + spin.z, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT).set_delay(delay)
		ch["tw"] = tw
		_track(key, tw)
		ch["broken"] = true

## Detaches the next unbroken loose pieces (butter crust corners, chocolate halves)
## from their deformed parent, then lets them break off and tumble away.
func _break_loose_chunks(max_count: int, lp: Vector3, key: String = "loose_chunks") -> int:
	var arr: Array = state.get(key, [])
	var picked: Array = []
	for ch in arr:
		if picked.size() >= max_count:
			break
		if not (ch is Dictionary) or bool(ch.get("broken", false)):
			continue
		var n = ch.get("node")
		if not (n is Node3D) or not is_instance_valid(n):
			continue
		var c := n as Node3D
		var local_xf: Transform3D = global_transform.affine_inverse() * c.global_transform
		if c.get_parent() != self:
			c.get_parent().remove_child(c)
			add_child(c)
		c.transform = local_xf
		ch["rest"] = c.position
		ch["rot"] = c.rotation
		if not ch.has("vel"):
			var dirx := signf(c.position.x - lp.x * 0.4)
			ch["vel"] = Vector3(dirx * (0.35 + 0.25 * _rng.randf()), 0.46, 0.32 + 0.25 * _rng.randf())
		if not ch.has("spin"):
			ch["spin"] = Vector3(1.6 + _rng.randf() * 1.2, 0.6 * signf(ch["vel"].x), -1.8 * signf(ch["vel"].x))
		picked.append(ch)
	if picked.size() > 0:
		_break_chunks(picked, 0.0)
	return picked.size()

func _wafer_col_of(lp: Vector3) -> int:
	return clampi(int(floor((lp.x + 1.14) / 0.76)), 0, 2)

func _wafer_contact(lp: Vector3, land: bool) -> void:
	if state.get("wafer_done", false) or state.get("wafer_blocks", []).is_empty():
		return
	var now := Time.get_ticks_msec()
	var hits := int(state.get("wafer_hits", 0)) + 1
	state["wafer_hits"] = hits
	var col := _wafer_col_of(lp)
	var relay: Dictionary = state.get("wafer_relay", {})
	var broken_arr: Array = state.get("wafer_col_broken", [false, false, false])
	if relay.is_empty():
		relay = {"active": true, "support_col": col, "due": {}, "order": 0}
		state["wafer_relay"] = relay
	var due: Dictionary = relay["due"]
	var old_support := int(relay.get("support_col", col))
	for ci in 3:
		if bool(broken_arr[ci]):
			continue
		if ci == col:
			due.erase(ci)
		elif not due.has(ci):
			due[ci] = now + 110 + 105 * int(relay.get("order", 0))
			relay["order"] = int(relay.get("order", 0)) + 1
	if old_support != col and old_support >= 0 and not bool(broken_arr[old_support]) and not due.has(old_support):
		due[old_support] = now + 160
	relay["support_col"] = col
	state["wafer_relay"] = relay
	# the column under the cat cracks, sags and stays as the last island until the cat leaves
	_wafer_sag(col)
	_wafer_show_col_cracks(col)
	_play("wafer" if land else "squish", landing_index, -2.2)
	_play("squish", landing_index, -3.6, 0.90)
	if land:
		_play("wafer", landing_index, -3.4, 1.08)
		_play("wafer", landing_index, -2.6, 0.92 + 0.04 * float(col))
		_burst(Vector3(lp.x * 0.5, 0.05, lp.z * 0.4), Color("#F2D9A8"), 7, 0.085)
		_burst(Vector3(lp.x * 0.5, 0.055, lp.z * 0.4), Color("#C79E62"), 4, 0.065)
		_add_persistent_flakes(lp, Color("#F2D9A8"), 3)
		_kick(0.34)
	else:
		_add_persistent_flakes(lp, Color("#F2D9A8"), 1)
		_kick(0.08)
	_log("wafer", 0, {"landing": land, "col": col, "hits": hits, "support": col})

func _wafer_sag(col: int) -> void:
	for blk in state.get("wafer_blocks", []):
		if int(blk.get("col", -1)) != col or bool(blk.get("broken", false)):
			continue
		var n: Node3D = blk.get("node")
		if n == null or not is_instance_valid(n):
			continue
		var bk := "_wb_" + str(n.get_instance_id())
		if not state.has(bk):
			state[bk] = {"pos": n.position, "rot": n.rotation}
		var base: Dictionary = state[bk]
		var key := "wsag_" + str(n.get_instance_id())
		_kill_tween(key)
		var row := int(blk.get("row", 0))
		var tw := create_tween().set_parallel(true)
		tw.tween_property(n, "position:y", float(base["pos"].y) - (0.095 if row == 1 else 0.05), 0.17).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.tween_property(n, "rotation:x", (0.085 if row == 1 else -0.07), 0.19).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_track(key, tw)

func _wafer_show_col_cracks(col: int) -> void:
	var crack_nodes: Array = state.get("wafer_cracks", [])
	var blocks: Array = state.get("wafer_blocks", [])
	for i in mini(crack_nodes.size(), blocks.size()):
		var n = crack_nodes[i]
		if n is Node3D and is_instance_valid(n) and int(blocks[i].get("col", -1)) == col:
			(n as Node3D).visible = true

func _wafer_break_col(col: int, slam: bool = false) -> void:
	var broken_arr: Array = state.get("wafer_col_broken", [false, false, false])
	if col < 0 or col > 2 or bool(broken_arr[col]):
		return
	broken_arr[col] = true
	state["wafer_col_broken"] = broken_arr
	var bodies: Array = state.get("wafer_col_bodies", [])
	if col < bodies.size() and bodies[col] is PhysicsBody3D:
		var body: PhysicsBody3D = bodies[col]
		for ch in body.get_children():
			if ch is CollisionShape3D:
				(ch as CollisionShape3D).disabled = true
		body.collision_layer = 0
	var holes: Array = state.get("wafer_col_holes", [])
	if col < holes.size() and holes[col] is Node3D and is_instance_valid(holes[col]):
		(holes[col] as Node3D).visible = true
	_wafer_show_col_cracks(col)
	var chunk_root = state.get("wafer_chunk_root")
	for blk in state.get("wafer_blocks", []):
		if bool(blk.get("broken", false)) or int(blk.get("col", -1)) != col:
			continue
		var n: Node3D = blk.get("node")
		if n == null or not is_instance_valid(n):
			continue
		_kill_tween("wsag_" + str(n.get_instance_id()))
		if chunk_root is Node3D and is_instance_valid(chunk_root) and n.get_parent() != chunk_root:
			var keep: Transform3D = n.transform
			n.get_parent().remove_child(n)
			chunk_root.add_child(n)
			n.transform = keep
		var row := int(blk.get("row", 0))
		var dirx := -1.0 if col == 0 else (1.0 if col == 2 else (-0.55 + 1.1 * float(row)))
		var chop := {"node": n, "rest": n.position, "rot": n.rotation, "vel": Vector3(dirx * 0.78, 0.44 + 0.26 * float(row), -0.32 + 0.66 * float(row)), "spin": Vector3(1.35 + 0.5 * float(row), 0.35 * dirx, 1.6 * dirx + 0.5), "delay": 0.03 * float(row), "dur": 1.10, "fall": 2.9}
		_break_chunks([chop], 0.0)
		blk["broken"] = true
	var colx := -0.76 + 0.76 * float(col)
	_burst(Vector3(colx, 0.06, 0.0), Color("#F2D9A8"), 9 if slam else 7, 0.10)
	_burst(Vector3(colx, 0.07, 0.0), Color("#C79E62"), 5, 0.075)
	_burst(Vector3(colx, 0.08, 0.0), Color("#FFF4E8"), 4, 0.055)
	_play("squish", landing_index, -2.4, 0.9 + 0.06 * float(col))
	_play("wafer", landing_index, -2.3, 0.9 + 0.05 * float(col))
	_log("wafer_collapse", col, {"landing": slam, "col": col})

func _wafer_schedule_leave() -> void:
	if state.get("wafer_done", false):
		return
	var relay: Dictionary = state.get("wafer_relay", {})
	if relay.is_empty():
		return
	var now := Time.get_ticks_msec()
	var due: Dictionary = relay.get("due", {})
	var broken_arr: Array = state.get("wafer_col_broken", [false, false, false])
	var order := 0
	for ci in 3:
		if not bool(broken_arr[ci]) and not due.has(ci):
			due[ci] = now + 240 + 120 * order
			order += 1
	relay["due"] = due
	relay["support_col"] = -1
	state["wafer_relay"] = relay

func _wafer_update() -> void:
	if state.get("wafer_done", false):
		return
	var relay = state.get("wafer_relay", {})
	if relay.is_empty() or not bool(relay.get("active", false)):
		return
	var now := Time.get_ticks_msec()
	var due: Dictionary = relay.get("due", {})
	for ci in 3:
		if not due.has(ci):
			continue
		if now >= int(due[ci]):
			due.erase(ci)
			_wafer_break_col(ci, false)
	relay["due"] = due
	var broken_arr: Array = state.get("wafer_col_broken", [false, false, false])
	var all_broken := true
	for b in broken_arr:
		if not bool(b):
			all_broken = false
	if all_broken:
		state["wafer_done"] = true
		state["wafer_relay"] = {}
		_collapsed = true
		state["collapsed"] = true
		disable_colliders()
		_play("wafer", landing_index, -1.2, 0.82)
		_play("squish", landing_index, -2.2, 0.86)
		_burst(Vector3(0.0, 0.07, 0.0), Color("#F2D9A8"), 10, 0.11)
		_sparkle(Vector3(0.0, 0.1, 0.05), Color("#FFE2B0"), 6)
		_log("collapse", 0, {"landing": false, "blocks": 6})
		collapsed.emit(self)

func _close_shell() -> void:
	var lid: Node3D = state.get("lid_node")
	var lid_col = state.get("lid_collider")
	if lid != null and is_instance_valid(lid):
		var by := float(state.get("lid_base_y", lid.position.y))
		var tw := create_tween().set_parallel(true)
		tw.tween_property(lid, "position:y", by - 0.22, 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(lid, "rotation:x", 0.075, 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		_track("lid", tw)
	if lid_col != null and is_instance_valid(lid_col):
		var base_c: Vector3 = state.get("lid_collider_base", lid_col.position)
		var tw2 := create_tween()
		tw2.tween_property(lid_col, "position", base_c + Vector3(0, -0.22, 0), 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		_track("lidcol", tw2)
	# lower half rises to meet the lid (snaps shut)
	var bottom: Node3D = state.get("bottom_node")
	if bottom != null and is_instance_valid(bottom):
		var by2 := float(state.get("bottom_base_y", bottom.position.y))
		var tw3 := create_tween()
		tw3.tween_property(bottom, "position:y", by2 + 0.11, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		_track("bottom", tw3)

func _react_pink_bar(lp: Vector3, is_landing: bool) -> void:
	var now := Time.get_ticks_msec()
	if bool(state.get("collapsed", false)):
		return
	var hits := int(state.get("hits", 0)) + 1
	state["hits"] = hits
	_squash(state.get("top_node"), 0.085 if is_landing else 0.04, 0.2)
	_wobble(state.get("top_node"), 0.035 if is_landing else 0.018)
	_dip(state.get("top_node"), 0.03 if is_landing else 0.012)
	if hits == 1:
		_show_cracks(1)
		state["collapse_at"] = now + 3100
		state["warn_at"] = now + 1900
		_warned = false
		_play("snap", landing_index, -1.6)
		_play("creak", landing_index, -4.0)
		_sparkle(Vector3(lp.x * 0.5, 0.07, lp.z * 0.4), Color("#FFC2CE"), 5)
		_burst(Vector3(lp.x * 0.4, 0.05, lp.z * 0.3), Color("#F4A0B8"), 4, 0.08)
		_log("snap", 0, {"landing": is_landing, "stage": 1})
	elif hits == 2 and not _warned:
		_show_cracks(2)
		_play("creak", landing_index, -2.0, 0.92)
		_play("snap", landing_index, -3.6, 1.08)
		_burst(Vector3(lp.x * 0.4, 0.06, lp.z * 0.3), Color("#F4A0B8"), 6, 0.085)
		_kick(0.3)
		_log("creak", 0, {"stage": 2})
	else:
		_play("creak" if not _warned else "snap", landing_index, -4.5, 0.95)
		_log("creak", 0, {"stage": int(state.get("stage", 1))})

func _show_cracks(stage: int) -> void:
	state["stage"] = maxi(int(state.get("stage", 0)), stage)
	for grp in state.get("crack_groups", []):
		var g: Node3D = grp.get("node")
		if g == null or not is_instance_valid(g):
			continue
		if int(grp.get("stage", 1)) <= stage:
			g.visible = true

func _pop_toast(amount: float = 0.24) -> void:
	var toast: Node3D = state.get("toast_node")
	if toast == null or not is_instance_valid(toast):
		return
	var by := float(state.get("toast_base_y", toast.position.y))
	if not state.has("toast_base_y"):
		state["toast_base_y"] = by
	_kill_tween("toast")
	var tw := create_tween()
	tw.tween_property(toast, "position:y", by + amount, 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.32)
	tw.tween_property(toast, "position:y", by, 0.30).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	_track("toast", tw)

func _pulse_drip(amount: float = 0.13) -> void:
	var drip: Node3D = state.get("drip_node")
	if drip == null or not is_instance_valid(drip):
		return
	var by := float(state.get("drip_base_y", drip.position.y))
	if not state.has("drip_base_y"):
		state["drip_base_y"] = by
	_kill_tween("drip")
	var tw := create_tween()
	tw.tween_property(drip, "position:y", by - amount, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(drip, "position:y", by, 0.42).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	_track("drip", tw)

func _turn_valve(amount: float = PI * 0.5) -> void:
	var valve: Node3D = state.get("valve_node")
	if valve == null or not is_instance_valid(valve):
		return
	_kill_tween("valve")
	var target := float(state.get("valve_target", valve.rotation.y)) + amount
	state["valve_target"] = target
	var tw := create_tween()
	tw.tween_property(valve, "rotation:y", target, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_track("valve", tw)

func _sink_jelly(is_landing: bool) -> void:
	# The gel body sinks and bulges via _update_weight (sustained while the cat stands,
	# stronger on landing); pearls tremble and settle locally here.
	var pearls: Node3D = state.get("pearls_node")
	if pearls != null and is_instance_valid(pearls):
		if not state.has("pearl_bases"):
			var arr: Array = []
			for c in pearls.get_children():
				if c is Node3D:
					arr.append((c as Node3D).position)
			state["pearl_bases"] = arr
		var bases: Array = state["pearl_bases"]
		var idx := 0
		for c in pearls.get_children():
			if c is Node3D and idx < bases.size():
				var n := c as Node3D
				var base: Vector3 = bases[idx]
				var key := "pearl_%d_%d" % [pearls.get_instance_id(), idx]
				_kill_tween(key)
				var amp := (0.055 if is_landing else 0.028) * (0.7 + 0.5 * _rng.randf())
				var tw := create_tween()
				tw.tween_property(n, "position:y", base.y - amp, 0.08).set_delay(0.012 * float(idx % 6)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				tw.tween_property(n, "position:y", base.y, 0.34).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
				_track(key, tw)
			idx += 1

func _roll_pin(amount: float, dirn: float = 1.0) -> void:
	var pin: Node3D = state.get("pin_node")
	if pin == null or not is_instance_valid(pin):
		return
	if not state.has("pin_base_rot"):
		state["pin_base_rot"] = pin.rotation
		state["pin_base_pos"] = pin.position
	var base_rot: Vector3 = state["pin_base_rot"]
	var base_pos: Vector3 = state["pin_base_pos"]
	_kill_tween("pin")
	var tw := create_tween().set_parallel(true)
	tw.tween_property(pin, "rotation:x", base_rot.x + amount * dirn, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(pin, "position:z", base_pos.z + 0.10 * dirn, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_property(pin, "rotation:x", base_rot.x, 0.36).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(pin, "position:z", base_pos.z, 0.36).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_track("pin", tw)

# ---------------------------------------------------------------------------
# FX helpers
# ---------------------------------------------------------------------------

func _squash(node, amount: float, duration: float = 0.2) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not (node is Node3D):
		return
	if Settings.is_reduced_motion():
		return
	var n := node as Node3D
	if not state.has("_squash_base_" + str(n.get_instance_id())):
		state["_squash_base_" + str(n.get_instance_id())] = n.scale
	var base: Vector3 = state["_squash_base_" + str(n.get_instance_id())]
	if _squash_tweens.has(n) and _squash_tweens[n] != null and _squash_tweens[n].is_valid():
		_squash_tweens[n].kill()
	var tw := create_tween()
	tw.tween_property(n, "scale", Vector3(base.x * (1.0 + amount * 0.4), base.y * (1.0 - amount), base.z * (1.0 + amount * 0.4)), duration * 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(n, "scale", base, duration * 0.9).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_squash_tweens[n] = tw

func _wobble(node, amount: float = 0.04) -> void:
	if node == null or not is_instance_valid(node) or not (node is Node3D):
		return
	if Settings.is_reduced_motion():
		return
	var n := node as Node3D
	if not state.has("_wob_base_" + str(n.get_instance_id())):
		state["_wob_base_" + str(n.get_instance_id())] = n.rotation
	var base: Vector3 = state["_wob_base_" + str(n.get_instance_id())]
	if _wobble_tweens.has(n) and _wobble_tweens[n] != null and _wobble_tweens[n].is_valid():
		_wobble_tweens[n].kill()
	var tw := create_tween()
	tw.tween_property(n, "rotation:z", base.z + amount, 0.06).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(n, "rotation:z", base.z - amount * 0.6, 0.1)
	tw.tween_property(n, "rotation:z", base.z, 0.22).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_wobble_tweens[n] = tw

func _spin(node, amount: float) -> void:
	if node == null or not is_instance_valid(node) or not (node is Node3D):
		return
	if Settings.is_reduced_motion():
		return
	var n := node as Node3D
	var bkey := "_spin_base_" + str(n.get_instance_id())
	if not state.has(bkey):
		state[bkey] = n.rotation.y
	var base_y: float = float(state[bkey])
	var key := "spin_" + str(n.get_instance_id())
	_kill_tween(key)
	var tw := create_tween()
	tw.tween_property(n, "rotation:y", base_y + amount, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(n, "rotation:y", base_y, 0.44).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_track(key, tw)

func _add_flake(local_pos: Vector3, color: Color, size: float) -> void:
	if debris_root == null:
		return
	var cap := 12 if Settings.is_reduced_effects() else 30
	var current := 0
	for c in debris_root.get_children():
		if c.has_meta("flake"):
			current += 1
	if current >= cap:
		return
	var m := _mat(color, {"roughness": 0.82, "specular": 0.25})
	var s := MeshKit.soft_box(debris_root, Vector3(local_pos.x, 0.022 + _rng.randf_range(0.0, 0.012), local_pos.z), Vector3(size, size * 0.38, size * 0.82), m, 0.55, Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(0.0, TAU), _rng.randf_range(-0.3, 0.3)), 10, 5, false)
	s.set_meta("flake", true)
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _add_persistent_flakes(lp: Vector3, color: Color, count: int, size_hint: float = -1.0) -> void:
	for i in count:
		var p := Vector3(lp.x + _rng.randf_range(-0.34, 0.34), 0, lp.z + _rng.randf_range(-0.28, 0.28))
		# keep on the visible landing top
		p.x = clampf(p.x, -top_size.x * 0.42, top_size.x * 0.42)
		p.z = clampf(p.z, -top_size.y * 0.40, top_size.y * 0.40)
		_add_flake(p, color, size_hint if size_hint > 0.0 else _rng.randf_range(0.045, 0.085))

func _burst(local_pos: Vector3, color: Color, count: int, size: float = 0.08, kind: String = "chip") -> void:
	if Settings.is_reduced_effects():
		count = maxi(1, int(ceil(float(count) * 0.35)))
	if count <= 0:
		return
	var m := _mat(color, {"roughness": 0.65 if kind != "puff" else 0.95, "emission": color if kind == "seed" else Color.BLACK, "emission_energy": 0.0})
	for i in count:
		var node: Node3D
		if kind == "puff":
			node = MeshKit.sphere(self, local_pos, Vector3(size * 1.5, size * 1.3, size * 1.5), m, Vector3.ZERO, false, 12)
			(node as MeshInstance3D).material_override = MeshKit.mat(color, {"roughness": 0.95, "transparent": true, "alpha": 0.65})
		elif kind == "seed":
			node = MeshKit.sphere(self, local_pos, Vector3(size, size * 0.75, size), m, Vector3.ZERO, false, 10)
		else:
			node = MeshKit.soft_box(self, local_pos, Vector3(size * 1.5, size * 0.7, size * 1.1), m, 0.5, Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0, TAU), _rng.randf_range(-1, 1)), 10, 5, false)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang := _rng.randf_range(0, TAU)
		var spd := _rng.randf_range(0.25, 0.7)
		var up := _rng.randf_range(0.28, 0.62) if kind != "puff" else _rng.randf_range(0.12, 0.3)
		var end_pos := local_pos + Vector3(cos(ang) * spd, up, sin(ang) * spd)
		var tw := create_tween().set_parallel(true)
		tw.tween_property(node, "position", end_pos, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(node, "scale", Vector3.ZERO, 0.22).set_delay(0.14)
		tw.tween_property(node, "rotation", node.rotation + Vector3(_rng.randf_range(-3, 3), _rng.randf_range(-3, 3), _rng.randf_range(-3, 3)), 0.36)
		tw.chain().tween_callback(node.queue_free)

func _steam_cloud(local_pos: Vector3, count: int, size: float) -> void:
	# Actual rising, expanding, fading steam puffs (not just a camera shake).
	if Settings.is_reduced_effects():
		count = maxi(1, int(ceil(float(count) * 0.4)))
	var m := _mat(Color("#FFF6EA"), {"roughness": 0.95, "transparent": true, "alpha": 0.55})
	for i in count:
		var off := Vector3(_rng.randf_range(-0.15, 0.15), _rng.randf_range(0.02, 0.14), _rng.randf_range(-0.15, 0.15))
		var s := _rng.randf_range(size * 0.75, size * 1.35)
		var node := MeshKit.sphere(self, local_pos + off, Vector3(s, s * 0.85, s), m, Vector3.ZERO, false, 12)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if node is MeshInstance3D:
			(node as MeshInstance3D).material_override = m
		var end_pos := local_pos + off + Vector3(_rng.randf_range(-0.16, 0.16), _rng.randf_range(0.55, 0.95), _rng.randf_range(-0.14, 0.14))
		var tw := create_tween()
		tw.tween_property(node, "position", end_pos, 0.72).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(node, "scale", Vector3(s * 1.8, s * 1.6, s * 1.8), 0.58).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(node, "scale", Vector3.ZERO, 0.26).set_delay(0.04)
		tw.tween_callback(node.queue_free)

func _sparkle(local_pos: Vector3, color: Color, count: int = 7) -> void:
	if Settings.is_reduced_effects():
		count = maxi(1, int(ceil(float(count) * 0.4)))
	var m := MeshKit.mat(color, {"emission": color, "emission_energy": 2.0, "roughness": 0.3, "unshaded": true})
	for i in count:
		var s := _rng.randf_range(0.035, 0.07)
		var node := MeshKit.sphere(self, local_pos, Vector3(s, s, s), m, Vector3.ZERO, false, 10)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang := _rng.randf_range(0, TAU)
		var rad := _rng.randf_range(0.16, 0.5)
		var end_pos := local_pos + Vector3(cos(ang) * rad, _rng.randf_range(0.18, 0.55), sin(ang) * rad)
		var tw := create_tween().set_parallel(true)
		tw.tween_property(node, "position", end_pos, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(node, "scale", Vector3.ZERO, 0.38).set_delay(0.12)
		tw.chain().tween_callback(node.queue_free)

func _add_crack_lines(lp: Vector3, count: int) -> void:
	var m := _mat(Color("#3A2420"), {"roughness": 0.85})
	for i in count:
		var c := lp + Vector3(_rng.randf_range(-0.3, 0.3), 0.03, _rng.randf_range(-0.22, 0.22))
		var line := MeshKit.soft_box(debris_root, c, Vector3(_rng.randf_range(0.16, 0.34), 0.014, 0.03), m, 0.5, Vector3(0, _rng.randf_range(0, TAU), 0), 8, 4, false)
		line.set_meta("flake", true)
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# ---------------------------------------------------------------------------
# Ambient / timed behaviour
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	_update_weight(delta)
	if family_id == "gummy-wafer-buttons" and variant_id == "wafer-collapse-relay":
		_wafer_update()
	match family_id:
		"heart-chocolate-crack":
			if variant_id == "crackable-pink-bar" and not _collapsed:
				var now := Time.get_ticks_msec()
				if state.has("collapse_at"):
					if not _warned and now >= int(state.get("warn_at", 0)):
						_warned = true
						_show_cracks(2)
						_play("warn", landing_index, -1.0, 0.95)
						_log("warn", 0, {"stage": 2})
						_wobble(state.get("top_node"), 0.06)
						_dip(state.get("top_node"), 0.03)
						_burst(Vector3(0, 0.05, 0), Color("#F4A0B8"), 4, 0.07)
						_kick(0.22)
					if now >= int(state.get("collapse_at", 0)):
						_collapse_pink_bar()
		"boiler-steam-valves":
			if _steam_phase > 0.0:
				_steam_phase += delta
				if _steam_phase > 1.2 and not state.get("steam_warned", false):
					state["steam_warned"] = true
					_play("whistle", landing_index, -5.0, 0.9)
					_steam_puff(false)
				if _steam_phase > 1.8:
					state["steam_warned"] = false
					_steam_phase = 0.0
					_steam_puff(true)
					_play("hiss", landing_index, -3.4, 0.92)
					_log("hiss", 0, {"pulse": true})
					# soft fair steam lift if the cat is hugging the vent corner (never a drop)
					if _cat_on != null and is_instance_valid(_cat_on) and _cat_on is CharacterBody3D:
						var vent_lp: Vector3 = state.get("vent_local", Vector3(-0.85, 0, -0.5))
						if to_local((_cat_on as Node3D).global_position).distance_to(vent_lp) < 0.52:
							var cb := _cat_on as CharacterBody3D
							cb.velocity.y = maxf(cb.velocity.y, 3.6)
		"midnight-appliances":
			if state.has("ladle_node") and state["ladle_node"] != null:
				var ln: Node3D = state["ladle_node"]
				var imp := float(state.get("ladle_impulse", 0.0))
				state["ladle_impulse"] = maxf(0.0, imp - delta * 3.2)
				if not Settings.is_reduced_effects():
					ln.rotation.z = float(state.get("ladle_base_rot", 0.0)) + sin(_t * 1.5 + float(landing_index)) * 0.16 + sin(_t * 7.0) * 0.36 * imp
		"boiler-hot-plates":
			if state.has("moving_collider") and state["moving_collider"] != null:
				var mc: Node3D = state["moving_collider"]
				var base_x := float(state.get("moving_base_x", mc.position.x))
				var amp := float(state.get("moving_amp", 0.26))
				var boost := float(state.get("moving_boost", 1.0))
				state["moving_boost"] = maxf(1.0, boost - delta * 1.6)
				mc.position.x = base_x + sin(_t * 1.15 + 0.6) * amp * boost
			if state.has("ladle_node") and state["ladle_node"] != null:
				var ln2: Node3D = state["ladle_node"]
				var imp2 := float(state.get("ladle_impulse", 0.0))
				state["ladle_impulse"] = maxf(0.0, imp2 - delta * 3.2)
				if not Settings.is_reduced_effects():
					ln2.rotation.z = float(state.get("ladle_base_rot", 0.0)) + sin(_t * 1.1) * 0.22 + sin(_t * 6.8) * 0.36 * imp2
		"honeycomb-keys":
			_drip_timer += delta
			if _drip_timer > 4.2:
				_drip_timer = 0.0
				var drip: Node3D = state.get("drip_node")
				if drip != null and is_instance_valid(drip):
					var by := float(state.get("drip_base_y", drip.position.y))
					_kill_tween("drip")
					var tw := create_tween()
					tw.tween_property(drip, "position:y", by - 0.16, 1.4).set_trans(Tween.TRANS_SINE)
					tw.tween_property(drip, "position:y", by, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
					_track("drip", tw)
		"boba-jelly":
			if state.has("pearls_node") and state["pearls_node"] != null and not Settings.is_reduced_effects():
				var pn: Node3D = state["pearls_node"]
				pn.rotation.y = sin(_t * 0.7 + float(landing_index)) * 0.05
		"bee-jellies-honey":
			var wings: Array = state.get("wings", [])
			var ex := float(state.get("bee_excite", 0.0))
			state["bee_excite"] = maxf(0.0, ex - delta * 1.4)
			if wings.size() > 0 and not Settings.is_reduced_effects():
				var amp2 := 0.30 + 0.26 * ex
				var spd := 30.0 + 26.0 * ex
				for w in wings:
					if w != null and is_instance_valid(w):
						(w as Node3D).rotation.z = float(state.get("wing_base", 0.0)) + sin(_t * spd + float(landing_index)) * amp2
		"rainbow-xylophone", "playable-piano", "giant-keyboard":
			pass

func _steam_puff(big: bool) -> void:
	var vent_lp: Vector3 = state.get("vent_local", Vector3(-0.85, 0, -0.5))
	_steam_cloud(vent_lp + Vector3(0, 0.10, 0), 7 if big else 3, 0.20 if big else 0.12)
	if state.has("gauge_needle") and state["gauge_needle"] != null:
		var gn: Node3D = state["gauge_needle"]
		if not state.has("gauge_base_rot"):
			state["gauge_base_rot"] = gn.rotation.z
		var base_z := float(state["gauge_base_rot"])
		_kill_tween("gauge")
		var tw := create_tween()
		tw.tween_property(gn, "rotation:z", base_z + (1.05 if big else 0.62), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(gn, "rotation:z", base_z, 0.55).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		_track("gauge", tw)

func _collapse_pink_bar() -> void:
	if _collapsed:
		return
	_collapsed = true
	state["collapsed"] = true
	disable_colliders()
	_play("snap", landing_index, -0.5, 0.8)
	_play("warn", landing_index, -1.8, 0.85)
	# the intact shell disappears and is replaced by torn halves + shards that really tumble away
	var top = state.get("intact_node", state.get("top_node"))
	if top is Node3D and is_instance_valid(top):
		var tn := top as Node3D
		_kill_tween("dip_" + str(tn.get_instance_id()))
		if _squash_tweens.has(tn) and _squash_tweens[tn] != null and _squash_tweens[tn].is_valid():
			_squash_tweens[tn].kill()
		if _wobble_tweens.has(tn) and _wobble_tweens[tn] != null and _wobble_tweens[tn].is_valid():
			_wobble_tweens[tn].kill()
		tn.visible = false
	var hollow = state.get("break_hollow")
	if hollow is Node3D and is_instance_valid(hollow):
		var hn := hollow as Node3D
		hn.visible = true
		hn.scale = Vector3(1.05, 0.55, 1.05)
		var htw := create_tween()
		htw.tween_property(hn, "scale", Vector3.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_track("hollow", htw)
	var croot = state.get("chunk_root")
	if croot is Node3D and is_instance_valid(croot):
		(croot as Node3D).visible = true
	_break_chunks(state.get("break_chunks", []), 0.0)
	_burst(Vector3(0.0, 0.06, 0.0), Color("#F4A0B8"), 16, 0.14)
	_burst(Vector3(0.0, 0.07, 0.0), Color("#FFE4C4"), 8, 0.085)
	_burst(Vector3(0.0, 0.06, 0.0), Color("#FF7DA3"), 8, 0.09)
	_sparkle(Vector3(0.0, 0.1, 0.0), Color("#FFD1D8"), 10)
	_kick(0.5)
	_log("collapse", 0, {"landing": false, "chunks": state.get("break_chunks", []).size()})
	collapsed.emit(self)
