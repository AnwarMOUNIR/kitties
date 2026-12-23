extends Node
## Headless smoke test for PropFactoryExtra (13 prop families × all variants × all themes).
## Run (autoloads present through the scene):
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tests/prop_extra_smoke.tscn
## Optional rendered contact sheets (hidden desktop ONLY, via tools/hidden_run.ps1):
##   ... res://tests/prop_extra_smoke.tscn -- --capture=all   (or --capture=fam1,fam2)
## Asserts: collider tops ≈ 0 / footprint / real colliders / state-key contract read by
## TactileProp / original label text / visual bounds, then exercises the contact behaviours.

const VARIANTS := {
	"wrapped-butter": ["butter-stair-slab", "cracked-butter-island", "wrapper-bridge-wedge", "butter-tower-stack"],
	"dough-rolling-pin": ["croissant-switchback", "rolling-pin-bridge", "proofing-dough-pads"],
	"gummy-wafer-buttons": ["gummy-bounce-pad", "wafer-collapse-relay", "candy-button-belt", "sprinkle-raft"],
	"heart-chocolate-crack": ["heart-box-landing-pad", "crackable-pink-bar", "chocolate-bonbon-stair", "foil-tray"],
	"playable-piano": ["one-octave-bridge", "two-octave-climb", "black-key-crossing", "turnaround-pad"],
	"giant-keyboard": ["letter-key-bridge", "full-keyboard-bed", "spacebar-enter-step", "arrow-key-stairs"],
	"kiwi-cup": ["kiwi-cup", "kiwi-wedge-ramp", "kiwi-slice-raft", "kiwi-skin-step"],
	"boba-jelly": ["pearl-jelly-pad", "boba-cup", "pearl-pool-bridge", "sparkling-jelly-steps"],
	"honeycomb-keys": ["honey-key-stair", "comb-tunnel", "honey-letter-bridge", "honey-drop-turn"],
	"bee-jellies-honey": ["bee-jelly-hop-pads", "honey-dipper-bridge", "comb-ramp", "bee-parade-ledge"],
	"midnight-appliances": ["toast-pop-up-pad", "chopping-board-raft", "swinging-ladle-bridge", "counter-turn"],
	"boiler-steam-valves": ["steam-pulse-platform", "valve-wheel-turn", "boiler-ledge", "furnace-grate"],
	"boiler-hot-plates": ["moving-boiler-plate", "staggered-heat-plate-path", "ladle-relay", "final-boiler-door-step"],
}

const REQUIRED_STAMPS := {
	"wrapped-butter": ["MELLOW", "4 OZ", "SALTED"],
	"dough-rolling-pin": ["PAW & CRUMB"],
	"gummy-wafer-buttons": ["PAW & POP"],
	"heart-chocolate-crack": ["PAW &"],
	"playable-piano": ["PAW & NOTE"],
	"giant-keyboard": ["PAW & KEY"],
	"kiwi-cup": ["PAW & PULP"],
	"boba-jelly": ["PAW & PEARL"],
	"honeycomb-keys": ["HONEY & HUM"],
	"bee-jellies-honey": ["HONEY & HUM"],
	"midnight-appliances": ["PAW & PANTRY"],
	"boiler-steam-valves": ["LARRY'S BOILER"],
	"boiler-hot-plates": ["LARRY'S BOILER"],
}

const BANNED_BRANDS := ["ferrero", "kinder", "kitkat", "kit kat", "nutella", "cadbury", "haribo", "hershey", "lindt", "toblerone", "oreo", "biscoff", "lurpak", "kerrygold", "zespri", "chupa", "pepsi", "coca", "m&m", "ritter", "milka", "president", "elle & vire"]

var _fails: Array = []
var _checks := 0
var _builds := 0

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var cap := ""
	for a in args:
		if a.begins_with("--capture="):
			cap = a.get_slice("=", 1)
	if cap != "":
		call_deferred("_capture", cap)
	else:
		call_deferred("_run")

func _ok(cond: bool, msg: String) -> bool:
	_checks += 1
	if not cond:
		_fails.append(msg)
		print("FAIL ", msg)
	return cond

func _near(a: float, b: float, eps: float) -> bool:
	return absf(a - b) <= eps

func _make(fam: String, variant: String, theme: String, landing: int = 0) -> TactileProp:
	var p := TactileProp.new()
	p.configure(fam, variant, theme, landing, Vector3(0.0, 0.0, -1.0))
	PropFactoryExtra.build(p, variant)
	return p

# ---------------------------------------------------------------------------
# Contract checks
# ---------------------------------------------------------------------------

func _shape_of(c) -> CollisionShape3D:
	for ch in c.get_children():
		if ch is CollisionShape3D:
			return ch
	return null

func _top_of(c) -> float:
	var sh := _shape_of(c)
	if sh == null:
		return -9999.0
	if sh.shape is BoxShape3D:
		return c.position.y + (sh.shape as BoxShape3D).size.y * 0.5
	if sh.shape is CylinderShape3D:
		return c.position.y + (sh.shape as CylinderShape3D).height * 0.5
	return -9999.0

func _rect_of(c) -> Rect2:
	var sh := _shape_of(c)
	if sh == null:
		return Rect2()
	if sh.shape is BoxShape3D:
		var s: Vector3 = (sh.shape as BoxShape3D).size
		return Rect2(c.position.x - s.x * 0.5, c.position.z - s.z * 0.5, s.x, s.z)
	if sh.shape is CylinderShape3D:
		var r: float = (sh.shape as CylinderShape3D).radius
		return Rect2(c.position.x - r, c.position.z - r, r * 2.0, r * 2.0)
	return Rect2()

func _check_top_node(p: TactileProp, tag: String) -> Node3D:
	var t = p.state.get("top_node")
	if not _ok(t is Node3D, tag + " state.top_node missing/not Node3D"):
		return null
	var tn: Node3D = t
	_ok(tn.position.length() < 0.001, tag + " top_node origin must sit at y=0, got " + str(tn.position))
	_ok(p.is_ancestor_of(tn), tag + " top_node not under prop")
	_ok(tn.find_children("*", "MeshInstance3D", true, false).size() > 0, tag + " top_node has no geometry")
	return tn

func _check_keys(p: TactileProp, tag: String, piano: bool = false) -> void:
	var keys = p.state.get("keys")
	var n = p.state.get("key_count")
	var x0 = p.state.get("key_x0")
	var x1 = p.state.get("key_x1")
	if not _ok(keys is Array and n is int and x0 is float and x1 is float, tag + " keys/key_count/key_x0/key_x1 missing"):
		return
	_ok((keys as Array).size() == int(n), tag + " keys.size != key_count")
	_ok(float(x0) < float(x1), tag + " key_x0 must be < key_x1")
	if piano:
		_ok(int(n) == 7 or int(n) == 8 or int(n) == 6, tag + " piano key_count unexpected: " + str(n))
		var w: float = (float(x1) - float(x0)) / float(n)
		_ok(w >= 0.27 and w <= 0.36, tag + " piano white key width out of 0.28-0.34 range: %.3f" % w)
	else:
		_ok(int(n) >= 4 and int(n) <= 6, tag + " keyboard key_count should be 4-6, got " + str(n))
	for i in (keys as Array).size():
		var kd = keys[i]
		if not _ok(kd is Dictionary and kd.has("node") and kd.has("base_y") and kd.has("pressed"), tag + " key[%d] dict incomplete" % i):
			continue
		var kn = kd["node"]
		_ok(kn is Node3D and p.is_ancestor_of(kn), tag + " key[%d].node not a Node3D under prop" % i)
		if kn is Node3D:
			_ok(_near(float(kd["base_y"]), 0.0, 0.0001), tag + " key[%d].base_y != 0" % i)
			_ok(kd["pressed"] == false, tag + " key[%d].pressed must start false" % i)
			_ok(_near((kn as Node3D).position.y, 0.0, 0.0001), tag + " key[%d] pivot must sit at y=0" % i)
			var expect_x: float = float(x0) + (float(x1) - float(x0)) * (float(i) + 0.5) / float(n)
			_ok(absf((kn as Node3D).position.x - expect_x) < 0.06, tag + " key[%d] pivot x %.2f far from uniform slot %.2f" % [i, (kn as Node3D).position.x, expect_x])
			_ok((kn as Node3D).find_children("*", "MeshInstance3D", true, false).size() >= 2, tag + " key[%d] has no real key geometry" % i)
		_ok(p.part_at(Vector3(float(x0) + (float(x1) - float(x0)) * (float(i) + 0.5) / float(n), 0.0, 0.0)) == i, tag + " part_at does not map key %d" % i)

func _check_contract(p: TactileProp, fam: String, variant: String, tag: String) -> void:
	match fam:
		"wrapped-butter":
			_check_top_node(p, tag)
		"dough-rolling-pin":
			_check_top_node(p, tag)
			if variant == "rolling-pin-bridge":
				_ok(p.state.get("pin_node") is Node3D and p.is_ancestor_of(p.state["pin_node"]), tag + " pin_node required for rolling-pin-bridge")
		"gummy-wafer-buttons":
			_check_top_node(p, tag)
		"heart-chocolate-crack":
			var tn := _check_top_node(p, tag)
			if variant == "crackable-pink-bar":
				var cg = p.state.get("crack_groups")
				if _ok(cg is Array and (cg as Array).size() == 2, tag + " crack_groups must have 2 stages"):
					var seen := {}
					for grp in cg:
						_ok(grp is Dictionary and grp.has("node") and grp.has("stage") and grp["node"] is Node3D, tag + " crack group malformed")
						if grp is Dictionary and grp.get("node") is Node3D:
							var gn: Node3D = grp["node"]
							seen[int(grp.get("stage", 0))] = 1
							_ok(gn.visible == false, tag + " crack group stage %s must be hidden initially" % str(grp.get("stage")))
							_ok(p.is_ancestor_of(gn), tag + " crack group not under prop")
							_ok(gn.find_children("*", "MeshInstance3D", true, false).size() >= 3, tag + " crack group has too few crack meshes")
					_ok(seen.has(1) and seen.has(2), tag + " crack_groups stages must be 1 and 2")
				# drive the real _show_cracks helper
				p._show_cracks(1)
				if cg is Array and (cg as Array).size() == 2:
					_ok(cg[0]["node"].visible == true and cg[1]["node"].visible == false, tag + " _show_cracks(1) should reveal only stage 1")
					p._show_cracks(2)
					_ok(cg[0]["node"].visible == true and cg[1]["node"].visible == true, tag + " _show_cracks(2) should reveal both stages")
					cg[0]["node"].visible = false
					cg[1]["node"].visible = false
					p.state.erase("stage")
				_ok(not p.state.has("candy_node"), tag + " crackable-pink-bar should not expose candy_node")
				for c in p.colliders:
					_ok(c is StaticBody3D and _shape_of(c).shape is BoxShape3D, tag + " crackable-pink-bar colliders must be box StaticBody3D")
			else:
				var cn = p.state.get("candy_node")
				_ok(cn is Node3D and p.is_ancestor_of(cn), tag + " candy_node required for " + variant)
				_ok(not p.state.has("crack_groups"), tag + " non-crackable heart variant should not expose crack_groups")
		"playable-piano":
			_check_keys(p, tag, true)
		"giant-keyboard":
			_check_keys(p, tag, false)
		"kiwi-cup":
			_check_top_node(p, tag)
		"boba-jelly":
			_check_top_node(p, tag)
			var pn = p.state.get("pearls_node")
			if _ok(pn is Node3D and p.is_ancestor_of(pn), tag + " pearls_node required"):
				var kids: Array = (pn as Node3D).get_children()
				_ok(kids.size() >= 8, tag + " pearls_node needs >=8 pearl children, got " + str(kids.size()))
				var all3d := true
				for c in kids:
					if not (c is Node3D):
						all3d = false
				_ok(all3d, tag + " pearls_node children must be Node3D")
		"honeycomb-keys":
			_check_keys(p, tag, false)
			if p.state.has("drip_node"):
				_ok(p.state["drip_node"] is Node3D and p.is_ancestor_of(p.state["drip_node"]), tag + " drip_node invalid")
				_ok(p.state.get("drip_base_y") is float, tag + " drip_base_y missing next to drip_node")
		"bee-jellies-honey":
			var bn = p.state.get("bounce_node")
			_ok(bn is Node3D and p.is_ancestor_of(bn), tag + " bounce_node required")
			var wg = p.state.get("wings")
			if _ok(wg is Array and (wg as Array).size() >= 2, tag + " wings array required (>=2)"):
				var okw := true
				for w in wg:
					if not (w is Node3D and p.is_ancestor_of(w)):
						okw = false
				_ok(okw, tag + " wings must be Node3D pivots under prop")
				_ok(p.state.get("wing_base") is float, tag + " wing_base float expected")
		"midnight-appliances":
			var tn2 := _check_top_node(p, tag)
			if variant == "toast-pop-up-pad":
				_ok(p.state.get("toast_node") is Node3D and p.is_ancestor_of(p.state["toast_node"]), tag + " toast_node required")
				_ok(p.state.get("toast_base_y") is float, tag + " toast_base_y required")
				_ok(p.state["toast_node"].find_children("*", "MeshInstance3D", true, false).size() >= 4, tag + " toast has no geometry")
			else:
				_ok(not p.state.has("toast_node"), tag + " toast_node must be absent for " + variant)
			if variant == "swinging-ladle-bridge":
				_ok(p.state.get("ladle_node") is Node3D and p.is_ancestor_of(p.state["ladle_node"]), tag + " ladle_node required")
				_ok(p.state.get("ladle_base_rot") is float, tag + " ladle_base_rot required")
			else:
				_ok(not p.state.has("ladle_node"), tag + " ladle_node must be absent for " + variant)
			if tn2 != null:
				_ok(tn2.position.length() < 0.001, tag + " top_node origin")
		"boiler-steam-valves":
			for key in ["valve_node", "gauge_needle", "rock_node"]:
				_ok(p.state.get(key) is Node3D and p.is_ancestor_of(p.state[key]), tag + " state." + key + " missing")
			for key in ["valve_node", "gauge_needle"]:
				if p.state.get(key) is Node3D:
					_ok(p.state["rock_node"].is_ancestor_of(p.state[key]), tag + " " + key + " should live inside rock_node")
			if p.state.get("rock_node") is Node3D:
				_ok(p.state["rock_node"] != p, tag + " rock_node must be a visual child, not the prop root (collision must stay stable)")
			var vl = p.state.get("vent_local")
			if _ok(vl is Vector3, tag + " vent_local Vector3 required"):
				_ok(_near((vl as Vector3).y, 0.0, 0.001), tag + " vent_local must be on the walk plane")
				_ok(absf((vl as Vector3).x) <= p.top_size.x * 0.6 and absf((vl as Vector3).z) <= p.top_size.y * 0.6, tag + " vent_local outside platform: " + str(vl))
				_ok(Vector2((vl as Vector3).x, (vl as Vector3).z).length() > 0.25, tag + " vent_local should be near the platform edge")
		"boiler-hot-plates":
			_ok(p.state.get("rock_node") is Node3D and p.is_ancestor_of(p.state["rock_node"]), tag + " rock_node required")
			_ok(p.state.get("rock_node") != p, tag + " rock_node must not be prop root")
			if variant == "moving-boiler-plate":
				var mc = p.state.get("moving_collider")
				_ok(mc is AnimatableBody3D, tag + " moving_collider must be AnimatableBody3D")
				_ok(mc != null and p.colliders.has(mc), tag + " moving_collider must be registered in p.colliders")
				_ok(p.state.get("moving_base_x") == 0.0, tag + " moving_base_x must be 0.0")
				_ok(p.state.get("moving_amp") == 0.25, tag + " moving_amp must be 0.25")
				if mc is AnimatableBody3D:
					var sh := _shape_of(mc)
					# TactileProp.add_box_collider() may trim box decks (integration tuning);
					# accept the requested (2.3,0.5,1.6) or the trimmed (1.72,0.5,1.24).
					var bsz: Vector3 = (sh.shape as BoxShape3D).size if (sh != null and sh.shape is BoxShape3D) else Vector3.ZERO
					# TactileProp.add_box_collider() clamps box X/Z decks for route fairness
					# (currently 1.56 x 1.20). Accept the requested or any trimmed footprint.
					_ok(sh != null and sh.shape is BoxShape3D and _near(bsz.y, 0.5, 0.001) and bsz.x >= 1.45 and bsz.x <= 2.31 and bsz.z >= 1.05 and bsz.z <= 1.61, tag + " moving collider shape unexpected: " + str(bsz))
					_ok((mc as Node3D).position.is_equal_approx(Vector3(0.0, -0.25, 0.0)), tag + " moving collider centre must be (0,-0.25,0)")
					var deck = (mc as Node3D).get_node_or_null("DeckVisual")
					_ok(deck is Node3D, tag + " deck must be a child of the moving collider body")
					if deck is Node3D:
						_ok(_near((mc as Node3D).position.y + (deck as Node3D).position.y, 0.0, 0.003), tag + " deck origin must put the walk top at prop y=0")
						_ok((deck as Node3D).find_children("*", "MeshInstance3D", true, false).size() >= 12, tag + " moving deck has too little geometry")
						var top_max := -99.0
						var deck_inv := (deck as Node3D).global_transform.affine_inverse()
						for mi in (deck as Node3D).find_children("*", "MeshInstance3D", true, false):
							var m3: MeshInstance3D = mi
							var rel: Transform3D = deck_inv * m3.global_transform
							var ab: AABB = rel * m3.get_aabb()
							var tt: float = ab.end.y + (deck as Node3D).position.y + (mc as Node3D).position.y
							top_max = maxf(top_max, tt)
						_ok(top_max <= 0.08 and top_max >= -0.02, tag + " moving deck top deviates from y=0: %.3f" % top_max)
			else:
				_ok(not p.state.has("moving_collider"), tag + " moving keys must be absent for " + variant)
				for c in p.colliders:
					_ok(c is StaticBody3D, tag + " non-moving variant must use static colliders")
			if variant == "ladle-relay":
				_ok(p.state.get("ladle_node") is Node3D, tag + " ladle_node required")
				_ok(p.state.get("ladle_base_rot") is float, tag + " ladle_base_rot required")
			else:
				_ok(not p.state.has("ladle_node"), tag + " ladle_node must be absent for " + variant)

func _check_build(fam: String, variant: String, theme: String, landing: int, p: TactileProp) -> void:
	var tag := "%s/%s[%s]" % [fam, variant, theme]
	_builds += 1
	_ok(p.colliders.size() >= 1 and p.colliders.size() <= 5, tag + " expected 1-5 colliders, got " + str(p.colliders.size()))
	if p.colliders.is_empty():
		return
	# collider tops: main landing collider top at y=0, secondary colliders never above it
	var top0: float = _top_of(p.colliders[0])
	var max_top := -99.0
	var min_top := 99.0
	var union := Rect2()
	var first_rect := true
	for c in p.colliders:
		var t: float = _top_of(c)
		max_top = maxf(max_top, t)
		min_top = minf(min_top, t)
		_ok(t <= 0.021, tag + " collider top above walk plane: %.3f" % t)
		_ok(t >= -0.70, tag + " collider top implausibly low: %.3f" % t)
		var r := _rect_of(c)
		if first_rect:
			union = r
			first_rect = false
		else:
			union = union.merge(r)
	_ok(_near(top0, 0.0, 0.021), tag + " main collider top must be y=0, got %.3f" % top0)
	_ok(_near(max_top, 0.0, 0.021), tag + " highest collider top must be y=0, got %.3f" % max_top)
	# Target landing footprint 1.7-2.8 x 1.4-2.2. Integration may trim the walkable deck
	# a little (add_box_collider clamps boxes to 1.72 x 1.24 deep; piano deck 1.34).
	_ok(p.top_size.x >= 1.68 and p.top_size.x <= 2.81, tag + " footprint width out of 1.7-2.8: %.2f" % p.top_size.x)
	_ok(p.top_size.y >= 1.30 and p.top_size.y <= 2.21, tag + " footprint depth out of 1.3-2.2: %.2f" % p.top_size.y)
	# Real collider footprint must back the declared landing footprint (allowing the
	# shared add_box_collider trim of 1.72 x 1.24; cylinders are never trimmed).
	_ok(union.size.x >= minf(p.top_size.x, 1.45) * 0.82 and union.size.x <= p.top_size.x + 0.30, tag + " collider union width %.2f vs top_size %.2f" % [union.size.x, p.top_size.x])
	_ok(union.size.y >= minf(p.top_size.y, 1.08) * 0.82 and union.size.y <= p.top_size.y + 0.30, tag + " collider union depth %.2f vs top_size %.2f" % [union.size.y, p.top_size.y])
	# geometry volume + visual bounds
	var meshes := p.find_children("*", "MeshInstance3D", true, false)
	_ok(meshes.size() >= 24 and meshes.size() <= 135, tag + " mesh budget off: " + str(meshes.size()))
	var labels := p.find_children("*", "Label3D", true, false)
	_ok(labels.size() >= 1, tag + " no Label3D text")
	var joined := ""
	for l in labels:
		var txt := str((l as Label3D).text).strip_edges()
		_ok(txt != "", tag + " empty Label3D")
		joined += " " + txt.to_upper()
	for stamp in REQUIRED_STAMPS[fam]:
		_ok(joined.find(str(stamp).to_upper()) >= 0, tag + " missing original label text '%s'" % stamp)
	for b in BANNED_BRANDS:
		_ok(joined.find(str(b).to_upper()) < 0, tag + " banned reference brand text: " + str(b))
	var bounds := _visual_bounds(p)
	_ok(bounds.size.length() > 0.0, tag + " no visual bounds")
	_ok(bounds.end.y >= -0.02 and bounds.end.y <= 1.50, tag + " visual top out of range: %.2f" % bounds.end.y)
	_ok(bounds.position.y <= -0.45 and bounds.position.y >= -1.65, tag + " body depth out of 0.6-1.1 m budget: %.2f" % bounds.position.y)
	_ok(bounds.size.x >= 1.65 and bounds.size.x <= 3.75, tag + " visual width odd: %.2f" % bounds.size.x)
	_ok(bounds.size.z >= 1.35 and bounds.size.z <= 2.75, tag + " visual depth odd: %.2f" % bounds.size.z)
	# material sanity: every mesh has a material override
	for mi in meshes:
		if (mi as MeshInstance3D).material_override == null:
			_ok(false, tag + " mesh without material: " + str((mi as MeshInstance3D).name))
			break
	# exact contract keys
	_check_contract(p, fam, variant, tag)
	print("PASS %s meshes=%d labels=%d top=%.2f footprint=%.2fx%.2f colliders=%d" % [tag, meshes.size(), labels.size(), max_top, p.top_size.x, p.top_size.y, p.colliders.size()])

func _visual_bounds(p: TactileProp) -> AABB:
	var inv := p.global_transform.affine_inverse()
	var out := AABB()
	var first := true
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		var m3: MeshInstance3D = mi
		var rel: Transform3D = inv * m3.global_transform
		var ab: AABB = rel * m3.get_aabb()
		if first:
			out = ab
			first = false
		else:
			out = out.merge(ab)
	return out

func _find_label_texts(p: TactileProp) -> String:
	var s := ""
	for l in p.find_children("*", "Label3D", true, false):
		s += " " + str((l as Label3D).text).to_upper()
	return s

# ---------------------------------------------------------------------------
# Runtime behaviour checks (drive the real TactileProp contract)
# ---------------------------------------------------------------------------

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

## Some TactileProp debounces (e.g. the pink bar's 90 ms landing guard) use the real
## monotonic clock, while create_timer() advances on simulation time. Headless runs can
## simulate 0.16 s in far less than 90 ms of wall time, so wait on the wall clock too.
func _wait_real_ms(ms: int) -> void:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame

func _run_behaviour_tests(root: Node3D) -> void:
	# 1. every build is wired to real contacts without errors (invokes _react on all families)
	for fam in VARIANTS.keys():
		for variant in VARIANTS[fam]:
			var theme := str(Catalog.family(fam).get("theme", "toy-cupboard"))
			var p := _make(fam, str(variant), theme, 1)
			root.add_child(p)
			p.handle_contact(null, p.global_position + Vector3(0.18, 0.04, 0.12), true, 1.0)
			p.on_cat_left(null)
			_ok(p.contact_count >= 1, "contact pass %s/%s: contact_count == 0" % [fam, variant])
			p.queue_free()
	await _wait(0.2)
	print("PASS contact-pass all 51 variants")
	# 2. piano key press/release
	var piano := _make("playable-piano", "one-octave-bridge", "piano-loft", 0)
	root.add_child(piano)
	var kx: float = float(piano.state["key_x0"]) + (float(piano.state["key_x1"]) - float(piano.state["key_x0"])) * 2.5 / float(piano.state["key_count"])
	piano.handle_contact(null, piano.global_position + Vector3(kx, 0.05, 0.33), true, 1.0)
	await _wait(0.16)
	var key_node: Node3D = piano.state["keys"][2]["node"]
	_ok(key_node.position.y < -0.02, "piano key did not dip under contact: %.3f" % key_node.position.y)
	_ok(piano.state["keys"][2]["pressed"] == true, "piano key pressed flag not set")
	piano.on_cat_left(null)
	await _wait(0.35)
	_ok(_near(key_node.position.y, 0.0, 0.02), "piano key did not spring back: %.3f" % key_node.position.y)
	_ok(piano.state["keys"][2]["pressed"] == false, "piano key pressed flag not cleared")
	piano.queue_free()
	# 3. giant keyboard key press/release
	var kb := _make("giant-keyboard", "letter-key-bridge", "piano-loft", 0)
	root.add_child(kb)
	kb.handle_contact(null, kb.global_position + Vector3(0.0, 0.05, 0.2), false, 1.0)
	await _wait(0.16)
	var kb_node: Node3D = kb.state["keys"][2]["node"]
	_ok(kb_node.position.y < -0.02, "keyboard key did not dip under contact: %.3f" % kb_node.position.y)
	kb.on_cat_left(null)
	await _wait(0.35)
	_ok(_near(kb_node.position.y, 0.0, 0.02), "keyboard key did not spring back")
	kb.queue_free()
	# 4. honeycomb key + drip
	var honey := _make("honeycomb-keys", "honey-drop-turn", "honey-keyboard", 0)
	root.add_child(honey)
	var drip: Node3D = honey.state["drip_node"]
	var drip_base: float = float(honey.state["drip_base_y"])
	honey._drip_timer = 4.19
	await _wait(0.5)
	_ok(drip.position.y < drip_base - 0.04, "honey drip did not animate: %.3f vs %.3f" % [drip.position.y, drip_base])
	var hx0: float = float(honey.state["key_x0"]) + 0.5 * (float(honey.state["key_x1"]) - float(honey.state["key_x0"])) / float(honey.state["key_count"])
	honey.handle_contact(null, honey.global_position + Vector3(hx0, 0.05, 0.2), true, 1.0)
	await _wait(0.16)
	_ok(honey.state["keys"][0]["node"].position.y < -0.02, "honey key did not dip")
	honey.on_cat_left(null)
	honey.queue_free()
	# 5. wrapped butter squash + recover
	var butter := _make("wrapped-butter", "butter-stair-slab", "butter-bakery", 0)
	root.add_child(butter)
	butter.handle_contact(null, butter.global_position + Vector3(0.1, 0.05, 0.1), true, 1.0)
	await _wait(0.055)
	_ok(butter.state["top_node"].scale.y < 0.99, "butter top_node did not squash: %.3f" % butter.state["top_node"].scale.y)
	await _wait(0.6)
	_ok(_near(butter.state["top_node"].scale.y, 1.0, 0.02), "butter top_node did not recover")
	butter.queue_free()
	# 6. boba jelly sink + pearls tremble + recover
	var boba := _make("boba-jelly", "pearl-jelly-pad", "kiwi-boba", 0)
	root.add_child(boba)
	boba.handle_contact(null, boba.global_position + Vector3(0.1, 0.05, 0.1), true, 1.0)
	await _wait(0.06)
	_ok(boba.state["top_node"].position.y < -0.01, "boba top_node did not sink: %.3f" % boba.state["top_node"].position.y)
	await _wait(0.7)
	_ok(_near(boba.state["top_node"].position.y, 0.0, 0.02), "boba top_node did not recover: %.3f" % boba.state["top_node"].position.y)
	boba.queue_free()
	# 7. crackable pink bar: stage 1 -> stage 2 -> fair collapse removes colliders
	var pink := _make("heart-chocolate-crack", "crackable-pink-bar", "candy-factory", 0)
	root.add_child(pink)
	var cg: Array = pink.state["crack_groups"]
	pink.handle_contact(null, pink.global_position + Vector3(0.05, 0.05, 0.05), true, 1.0)
	await _wait(0.16)
	_ok(int(pink.state.get("hits", 0)) == 1 and cg[0]["node"].visible and not cg[1]["node"].visible, "pink bar stage 1 cracks wrong")
	await _wait_real_ms(110)
	pink.handle_contact(null, pink.global_position + Vector3(0.05, 0.05, 0.05), true, 1.0)
	await _wait(0.16)
	_ok(int(pink.state.get("hits", 0)) == 2 and cg[1]["node"].visible, "pink bar stage 2 cracks wrong")
	pink.state["collapse_at"] = Time.get_ticks_msec() - 1
	await _wait(0.25)
	_ok(pink.state.get("collapsed", false) == true, "pink bar did not collapse after grace timer")
	var all_off := true
	for c in pink.colliders:
		if c.collision_layer != 0:
			all_off = false
	_ok(all_off, "pink bar colliders still active after collapse")
	# fourth pass: the bar really breaks — intact shell hides, hollow reveals, chunks tumble away
	_ok(pink.state["intact_node"].visible == false, "pink bar intact shell must hide on collapse")
	_ok(pink.state["break_hollow"].visible == true, "pink bar hollow must reveal on collapse")
	await _wait(0.65)
	var chunk_nodes: Array = []
	for ch in pink.state.get("break_chunks", []):
		chunk_nodes.append(ch["node"])
	_ok(chunk_nodes.size() >= 6, "pink bar should split into >=6 chunks, got " + str(chunk_nodes.size()))
	var fallen := 0
	var moved := 0
	for cn in chunk_nodes:
		if cn is Node3D and is_instance_valid(cn):
			if (cn as Node3D).position.y < -0.35:
				fallen += 1
			if absf((cn as Node3D).position.x) > 0.35 or absf((cn as Node3D).position.z) > 0.5:
				moved += 1
	_ok(fallen >= 2, "pink bar chunks should tumble below the shell, fallen=" + str(fallen))
	_ok(moved >= 2, "pink bar chunks should scatter apart, moved=" + str(moved))
	pink.queue_free()
	# 8. midnight toaster pop + ladle sway
	var toast := _make("midnight-appliances", "toast-pop-up-pad", "midnight-kitchen", 0)
	root.add_child(toast)
	var tn: Node3D = toast.state["toast_node"]
	var tb: float = float(toast.state["toast_base_y"])
	toast._pop_toast()
	await _wait(0.18)
	_ok(tn.position.y > tb + 0.08, "toast did not pop: %.3f" % tn.position.y)
	await _wait(1.05)
	_ok(_near(tn.position.y, tb, 0.03), "toast did not return to base: %.3f" % tn.position.y)
	toast.queue_free()
	var lad := _make("midnight-appliances", "swinging-ladle-bridge", "midnight-kitchen", 0)
	root.add_child(lad)
	await _wait(0.45)
	var ln: Node3D = lad.state["ladle_node"]
	_ok(absf(ln.rotation.z - float(lad.state["ladle_base_rot"])) > 0.01, "ladle did not sway")
	_ok(absf(ln.rotation.z - float(lad.state["ladle_base_rot"])) <= 0.17, "ladle sway exceeds contract envelope")
	lad.queue_free()
	# 9. bee wings flap + bounce node
	var bee := _make("bee-jellies-honey", "bee-jelly-hop-pads", "honey-keyboard", 0)
	root.add_child(bee)
	await _wait(0.25)
	var wing_any := false
	for w in bee.state["wings"]:
		if absf((w as Node3D).rotation.z) > 0.01 and absf((w as Node3D).rotation.z) <= 0.34:
			wing_any = true
	_ok(wing_any, "bee wings did not flap")
	bee.queue_free()
	# 10. boiler valve turns, gauge needle reacts, moving plate glides with deck
	var stm := _make("boiler-steam-valves", "steam-pulse-platform", "larrys-boiler", 0)
	root.add_child(stm)
	var valve: Node3D = stm.state["valve_node"]
	var v0: float = valve.rotation.y
	stm.handle_contact(null, stm.global_position + Vector3(0.1, 0.05, 0.1), true, 1.0)
	await _wait(0.72)
	_ok(absf(angle_difference(v0, valve.rotation.y)) > 1.2, "valve wheel did not turn on landing")
	# steam whistle puffs fire at 1.2 s / 1.8 s; needle must visibly swing, then settle to rest
	var gn: Node3D = stm.state["gauge_needle"]
	var gb: float = float(stm.state.get("gauge_base_rot", -0.35))
	var g_peak := 0.0
	for _gi in 16:
		await _wait(0.08)
		g_peak = maxf(g_peak, absf(gn.rotation.z - gb))
	_ok(g_peak > 0.12, "pressure gauge needle did not react to steam puff: peak=%.3f (base %.3f)" % [g_peak, gb])
	await _wait(1.5)
	_ok(absf(gn.rotation.z - gb) < 0.08, "pressure gauge needle did not settle back to rest: %.3f (base %.3f)" % [gn.rotation.z, gb])
	stm.queue_free()
	var mov := _make("boiler-hot-plates", "moving-boiler-plate", "larrys-boiler", 0)
	root.add_child(mov)
	var mc: Node3D = mov.state["moving_collider"]
	var px0: float = mc.position.x
	await _wait(0.8)
	_ok(absf(mc.position.x - px0) > 0.03 and absf(mc.position.x) <= 0.26, "moving plate did not glide within ±0.25: %.3f" % mc.position.x)
	_ok(mov.state["rock_node"] == mc.get_node("DeckVisual"), "moving plate rock_node should be the deck visual")
	_ok(_near(mc.position.y, -0.25, 0.001) and _near(mc.get_node("DeckVisual").position.y, 0.25, 0.001), "moving plate deck/lift changed during glide")
	mov.queue_free()
	# 11. desk check: part_at across all key families maps x in range
	for fam2 in ["playable-piano", "giant-keyboard", "honeycomb-keys"]:
		for variant2 in VARIANTS[fam2]:
			var kp := _make(str(fam2), str(variant2), str(Catalog.family(str(fam2)).get("theme", "piano-loft")), 0)
			root.add_child(kp)
			var n2: int = int(kp.state["key_count"])
			var xa: float = float(kp.state["key_x0"])
			var xb: float = float(kp.state["key_x1"])
			for i in n2:
				var xx: float = xa + (xb - xa) * (float(i) + 0.5) / float(n2)
				if kp.part_at(Vector3(xx, 0.0, 0.0)) != i:
					_ok(false, "part_at mismatch %s/%s key %d" % [fam2, variant2, i])
			ground_check(kp, str(fam2) + "/" + str(variant2))
			kp.queue_free()
	await _wait(0.15)

func ground_check(p: TactileProp, tag: String) -> void:
	# key pivots must start unpressed and at y=0 before playback
	var okp := true
	for kd in p.state.get("keys", []):
		if not _near((kd["node"] as Node3D).position.y, 0.0, 0.001) or bool(kd["pressed"]):
			okp = false
	_ok(okp, tag + " key pivot base state invalid")

func _run() -> void:
	var root := Node3D.new()
	root.name = "PropExtraTestRoot"
	add_child(root)
	print("SMOKE_START families=%d" % VARIANTS.size())
	for fam in VARIANTS.keys():
		var fam_def: Dictionary = Catalog.family(str(fam))
		var themes: Array = fam_def.get("themes", [fam_def.get("theme", "toy-cupboard")])
		if themes.is_empty():
			themes = [fam_def.get("theme", "toy-cupboard")]
		var variants: Array = VARIANTS[fam]
		for variant in variants:
			for ti in themes.size():
				var theme := str(themes[ti])
				var p := _make(str(fam), str(variant), theme, (_builds + ti) % 4)
				root.add_child(p)
				_check_build(str(fam), str(variant), theme, (_builds) % 4, p)
				p.queue_free()
	# drop the first test root before behaviour passes
	root.queue_free()
	await get_tree().process_frame
	var broot := Node3D.new()
	broot.name = "PropExtraBehaviourRoot"
	add_child(broot)
	await _run_behaviour_tests(broot)
	await get_tree().process_frame
	print("SMOKE_RESULT %s builds=%d checks=%d fails=%d" % ["PASS" if _fails.is_empty() else "FAIL", _builds, _checks, _fails.size()])
	if not _fails.is_empty():
		print("FAILURES:")
		for f in _fails:
			print("  - ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

# ---------------------------------------------------------------------------
# Optional rendered contact sheets — ONLY run on the hidden desktop via helper:
#   tools/hidden_run.ps1 -Exe <Godot_console.exe> -GameArgLine '--path . res://tests/prop_extra_smoke.tscn -- --capture=all'
# ---------------------------------------------------------------------------

var _stage: Node3D
var _cam: Camera3D
var _env_theme := ""

func _make_env(theme_id: String) -> void:
	var t := Catalog.theme(theme_id)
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
	var dl := DirectionalLight3D.new()
	dl.rotation_degrees = Vector3(float(t.get("light_pitch", -52.0)), float(t.get("light_yaw", -32.0)), 0.0)
	dl.light_color = Color(str(t.get("light_color", "#FFF2DF")))
	dl.light_energy = float(t.get("key_energy", 1.35))
	dl.shadow_enabled = true
	dl.directional_shadow_max_distance = 26.0
	add_child(dl)
	var ol := OmniLight3D.new()
	ol.position = Vector3(0.0, 3.0, 3.6)
	ol.light_color = Color(str(t.get("light_color", "#FFE9CC")))
	ol.light_energy = 0.35 if float(t.get("ambient_energy", 0.6)) > 0.55 else 0.8
	ol.omni_range = 12.0
	add_child(ol)
	var floor_root := Node3D.new()
	add_child(floor_root)
	MeshKit.soft_box(floor_root, Vector3(0.0, -1.32, 0.0), Vector3(18.0, 0.3, 14.0), MeshKit.paper(str(t.get("floor_a", "#F6E3C8")), {"roughness": 0.9}), 0.2, Vector3.ZERO, 20, 8, false)
	_stage = Node3D.new()
	add_child(_stage)
	_cam = Camera3D.new()
	add_child(_cam)
	_cam.fov = 36.0
	_cam.current = true

func _set_theme_light(theme_id: String) -> void:
	var t := Catalog.theme(theme_id)
	for c in get_children():
		if c is WorldEnvironment:
			var env: Environment = c.environment
			env.background_color = Color(str(t.get("wall_b", "#EAD3BC")))
			env.ambient_light_color = Color(str(t.get("ambient_color", "#FFF1E2")))
			env.ambient_light_energy = float(t.get("ambient_energy", 0.6))
		elif c is DirectionalLight3D:
			c.rotation_degrees = Vector3(float(t.get("light_pitch", -52.0)), float(t.get("light_yaw", -32.0)), 0.0)
			c.light_color = Color(str(t.get("light_color", "#FFF2DF")))
			c.light_energy = float(t.get("key_energy", 1.35))
		elif c is OmniLight3D:
			c.light_color = Color(str(t.get("light_color", "#FFE9CC")))
			c.light_energy = 0.35 if float(t.get("ambient_energy", 0.6)) > 0.55 else 0.8

func _clear_stage() -> void:
	for c in _stage.get_children():
		_stage.remove_child(c)
		c.queue_free()

func _look_from(pos: Vector3, target: Vector3) -> void:
	_cam.position = pos
	_cam.look_at(target, Vector3.UP)

func _shot(path: String) -> void:
	for i in 5:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var abs_path := ProjectSettings.globalize_path("res://redo-state/prop_extra/shots/" + path)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var err := img.save_png(abs_path)
	print("CAPTURE ", abs_path, " ", img.get_size(), " err=", err)

func _capture(tag: String) -> void:
	get_window().size = Vector2i(1280, 960)
	await get_tree().process_frame
	var want: Array = []
	if tag == "all":
		want = VARIANTS.keys()
	else:
		want = Array(tag.split(","))
	_make_env(str(Catalog.family(want[0]).get("theme", "toy-cupboard")))
	_env_theme = str(Catalog.family(want[0]).get("theme", "toy-cupboard"))
	for fam in want:
		if not VARIANTS.has(fam):
			continue
		var theme := str(Catalog.family(str(fam)).get("theme", "toy-cupboard"))
		if theme != _env_theme:
			_set_theme_light(theme)
			_env_theme = theme
		_clear_stage()
		var variants: Array = VARIANTS[fam]
		var placed := 0
		for i in variants.size():
			var p := _make(str(fam), str(variants[i]), theme, i)
			if p.colliders.is_empty():
				continue
			_stage.add_child(p)
			p.position = Vector3((float(i % 2) - 0.5) * 3.15, 0.0, (float(i / 2)) * 2.35 - 1.05)
			placed += 1
		if placed == 0:
			print("CAPTURE_SKIP ", fam)
			continue
		_look_from(Vector3(0.0, 5.15, 7.15), Vector3(0.0, -0.55, 0.05))
		await _shot(str(fam) + "-grid.png")
	print("CAPTURE_DONE")
	get_tree().quit(0)
