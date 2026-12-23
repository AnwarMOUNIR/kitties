class_name PropFactoryExtra
extends RefCounted
## Original procedural builders for the 13 remaining interactive prop families.
## Every family is a giant toy object authored for the chase camera:
##   * top walk surface at local y = 0, bodies extend downward (0.6-1.1 m),
##   * +Z faces the camera, characters and labels are original,
##   * colliders are real Box/Cylinder shapes whose tops match the visible deck,
##   * state keys are the exact contract read by TactileProp (keys, top_node,
##     crack_groups, pearls_node, wings, valve_node, moving_collider, ...).
## The lead wires `PropFactory.build()` to `PropFactoryExtra.build(p, variant)`.

const FAMILIES := [
	"wrapped-butter", "dough-rolling-pin", "gummy-wafer-buttons", "heart-chocolate-crack",
	"playable-piano", "giant-keyboard", "kiwi-cup", "boba-jelly", "honeycomb-keys",
	"bee-jellies-honey", "midnight-appliances", "boiler-steam-valves", "boiler-hot-plates",
]

static func build(p: TactileProp, variant_id: String) -> void:
	match p.family_id:
		"wrapped-butter": _wrapped_butter(p, variant_id)
		"dough-rolling-pin": _dough_rolling_pin(p, variant_id)
		"gummy-wafer-buttons": _gummy_wafer_buttons(p, variant_id)
		"heart-chocolate-crack": _heart_chocolate_crack(p, variant_id)
		"playable-piano": _playable_piano(p, variant_id)
		"giant-keyboard": _giant_keyboard(p, variant_id)
		"kiwi-cup": _kiwi_cup(p, variant_id)
		"boba-jelly": _boba_jelly(p, variant_id)
		"honeycomb-keys": _honeycomb_keys(p, variant_id)
		"bee-jellies-honey": _bee_jellies_honey(p, variant_id)
		"midnight-appliances": _midnight_appliances(p, variant_id)
		"boiler-steam-valves": _boiler_steam_valves(p, variant_id)
		"boiler-hot-plates": _boiler_hot_plates(p, variant_id)
		_:
			pass

# ===========================================================================
# Shared helpers — palette, nodes, materials, geometry
# ===========================================================================

static func _c(hex: String) -> Color:
	return Color(hex)

static func _theme_tokens(p: TactileProp) -> Dictionary:
	# Small local copy of the theme accents so builders stay self-contained.
	match p.theme_id:
		"butter-bakery":
			return {"accent": "#E84578", "accent2": "#FFD35C", "blue": "#3E7FD1", "violet": "#9B5BA8", "cream": "#FFF3DD", "dark": "#6A2A3A"}
		"piano-loft":
			return {"accent": "#35FF74", "accent2": "#FFFFFF", "blue": "#1C4FD0", "violet": "#0E1F63", "cream": "#F2F6FF", "dark": "#102572"}
		"kiwi-boba":
			return {"accent": "#7FBF4A", "accent2": "#A573D8", "blue": "#3FB7A8", "violet": "#A573D8", "cream": "#FFF7E3", "dark": "#3E3648"}
		"honey-keyboard":
			return {"accent": "#F8EF3F", "accent2": "#E3A22E", "blue": "#E3A22E", "violet": "#4F2712", "cream": "#FFF0C4", "dark": "#4F2712"}
		"candy-factory":
			return {"accent": "#D81F35", "accent2": "#9FF0D8", "blue": "#9FF0D8", "violet": "#9B6BE0", "cream": "#FFF4E8", "dark": "#3A1418"}
		"midnight-kitchen":
			return {"accent": "#FFB45C", "accent2": "#7FD8C4", "blue": "#7FD8C4", "violet": "#5C4C86", "cream": "#FFE7C2", "dark": "#17142B"}
		"larrys-boiler":
			return {"accent": "#FFD23F", "accent2": "#FF6A3A", "blue": "#5C6470", "violet": "#FF8A2A", "cream": "#FFE1B0", "dark": "#140A2B"}
		_:
			return {"accent": "#D94A3B", "accent2": "#7CC242", "blue": "#3E7FD1", "violet": "#7B53C9", "cream": "#FFF6E4", "dark": "#4A2A22"}

static func _accent(p: TactileProp, i: int = 0) -> Color:
	var t := _theme_tokens(p)
	var arr := [t.get("accent", "#D94A3B"), t.get("accent2", "#7CC242"), t.get("blue", "#3E7FD1"), t.get("violet", "#7B53C9")]
	return _c(str(arr[i % arr.size()]))

static func _group(parent: Node, nm: String, pos: Vector3 = Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	parent.add_child(n)
	n.position = pos
	return n

## Creates the squashable top-surfaces group with its origin at the walk plane (y = 0).
static func _top_group(p: TactileProp) -> Node3D:
	var n := Node3D.new()
	n.name = "TopSurfaces"
	p.add_child(n)
	n.position = Vector3.ZERO
	p.state["top_node"] = n
	return n

static func _poly_area(pts: PackedVector2Array) -> float:
	var a := 0.0
	for i in pts.size():
		var q := pts[(i + 1) % pts.size()]
		a += pts[i].x * q.y - q.x * pts[i].y
	return a * 0.5

## MeshKit.heart_points() is clockwise in X/Z and points its tip toward -Z. This
## variant flips Z so the tip faces the camera (+Z, upright heart from the chase
## view) and the winding matches MeshKit's other extrude rings (front faces up).
static func _heart_xz(width: float, segments: int = 40) -> PackedVector2Array:
	var src := MeshKit.heart_points(width, segments)
	var out := PackedVector2Array()
	for i in src.size():
		out.append(Vector2(src[i].x, -src[i].y))
	return out

## One jagged half of a heart (side = -1 left / +1 right) for breakable chocolate hearts.
static func _heart_half_xz(width: float, side: float, segments: int = 36) -> PackedVector2Array:
	var full := _heart_xz(width, segments)
	var pts := PackedVector2Array()
	for i in full.size():
		if full[i].x * side >= -0.0001:
			pts.append(full[i])
	var zmin := 99.0
	var zmax := -99.0
	for q in pts:
		zmin = minf(zmin, q.y)
		zmax = maxf(zmax, q.y)
	var n := 7
	for k in range(1, n):
		var t := float(k) / float(n)
		pts.append(Vector2(side * (0.035 if k % 2 == 0 else -0.03), lerpf(zmax, zmin, t)))
	return _ccw(pts)

static func _ngon_points(radius: float, sides: int = 6, rot: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in sides:
		var a := rot + TAU * float(i) / float(sides)
		pts.append(Vector2(cos(a), sin(a)) * radius)
	return pts

static func _ccw(pts: PackedVector2Array) -> PackedVector2Array:
	if _poly_area(pts) < 0.0:
		var rev := PackedVector2Array()
		for i in range(pts.size() - 1, -1, -1):
			rev.append(pts[i])
		return rev
	return pts

static func _rivet(parent: Node3D, pos: Vector3, r: float, mat: Material, axis: String = "z", lift: float = 0.0) -> void:
	# Small domed rivet head. axis = direction the dome points.
	var rad := Vector3(r, r, r)
	if axis == "top":
		rad = Vector3(r, r * 0.6, r)
		MeshKit.sphere(parent, pos + Vector3(0.0, lift, 0.0), rad, mat, Vector3.ZERO, false, 12)
	elif axis == "z":
		rad = Vector3(r, r, r * 0.55)
		MeshKit.sphere(parent, pos + Vector3(0.0, 0.0, lift), rad, mat, Vector3.ZERO, false, 12)
	else:
		rad = Vector3(r * 0.55, r, r)
		MeshKit.sphere(parent, pos + Vector3(lift, 0.0, 0.0), rad, mat, Vector3.ZERO, false, 12)

static func _rivet_row(parent: Node3D, a: Vector3, b: Vector3, count: int, r: float, mat: Material, axis: String = "z") -> void:
	for i in count:
		var t := float(i) / float(maxi(1, count - 1))
		_rivet(parent, a.lerp(b, t), r, mat, axis)

static func _rivet_circle(parent: Node3D, center: Vector3, radius: float, count: int, r: float, mat: Material, axis: String = "top", start: float = 0.0) -> void:
	for i in count:
		var a := start + TAU * float(i) / float(count)
		_rivet(parent, center + Vector3(cos(a) * radius, 0.0, sin(a) * radius), r, mat, axis)

## Rounded rectangular rim made of four soft rails sitting on a key top (top at top_y).
static func _rim_frame(parent: Node3D, center: Vector3, w: float, d: float, bar: float, mat: Material, top_y: float = 0.01) -> void:
	var cy := top_y - bar * 0.5
	MeshKit.soft_box(parent, Vector3(center.x, cy, center.z + d * 0.5 - bar * 0.5), Vector3(w, bar, bar), mat, 0.55, Vector3.ZERO, 16, 8, false)
	MeshKit.soft_box(parent, Vector3(center.x, cy, center.z - d * 0.5 + bar * 0.5), Vector3(w, bar, bar), mat, 0.55, Vector3.ZERO, 16, 8, false)
	MeshKit.soft_box(parent, Vector3(center.x + w * 0.5 - bar * 0.5, cy, center.z), Vector3(bar, bar, d - bar * 1.2), mat, 0.55, Vector3.ZERO, 16, 8, false)
	MeshKit.soft_box(parent, Vector3(center.x - w * 0.5 + bar * 0.5, cy, center.z), Vector3(bar, bar, d - bar * 1.2), mat, 0.55, Vector3.ZERO, 16, 8, false)

## Horizontal honeycomb cell: raised rim prism with a recessed darker core.
static func _hex_cell(parent: Node3D, center: Vector3, radius: float, rim_mat: Material, core_mat: Material, top_y: float = 0.008) -> void:
	MeshKit.extrude(parent, Vector3(center.x, top_y - 0.015, center.z), _ngon_points(radius, 6), 0.030, rim_mat, Vector3.ZERO, false)
	MeshKit.extrude(parent, Vector3(center.x, top_y - 0.027, center.z), _ngon_points(radius * 0.64, 6), 0.020, core_mat, Vector3.ZERO, false)

## Vertical honeycomb cell on a +Z-facing wall (pos = cell center on the wall plane).
static func _hex_cell_front(parent: Node3D, pos: Vector3, radius: float, rim_mat: Material, core_mat: Material) -> void:
	MeshKit.extrude(parent, pos + Vector3(0.0, 0.0, 0.012), _ngon_points(radius, 6), 0.060, rim_mat, Vector3(PI * 0.5, 0.0, 0.0), false)
	MeshKit.extrude(parent, pos + Vector3(0.0, 0.0, 0.028), _ngon_points(radius * 0.66, 6), 0.024, core_mat, Vector3(PI * 0.5, 0.0, 0.0), false)

## Yellow/black hazard bar facing +Z (front edge trim).
static func _hazard_bar(parent: Node3D, center: Vector3, length: float, height: float, mat_y: Material, mat_d: Material, thickness: float = 0.06) -> void:
	MeshKit.soft_box(parent, center, Vector3(length, height, thickness), mat_y, 0.28, Vector3.ZERO, 20, 8, false)
	var n := int(maxf(2.0, round(length / 0.20)))
	for i in n:
		var px := -length * 0.5 + 0.11 + (length - 0.22) * float(i) / float(maxi(1, n - 1))
		MeshKit.soft_box(parent, center + Vector3(px, 0.0, thickness * 0.5 + 0.006), Vector3(0.068, height * 0.86, 0.02), mat_d, 0.45, Vector3(0.0, 0.0, 0.55), 8, 4, false)

## Yellow/black hazard strip lying flat along X on a top edge (top at y_top).
static func _hazard_top_strip(parent: Node3D, center: Vector3, length: float, depth: float, mat_y: Material, mat_d: Material, top_y: float = 0.03) -> void:
	MeshKit.soft_box(parent, Vector3(center.x, top_y - 0.015, center.z), Vector3(length, 0.03, depth), mat_y, 0.3, Vector3.ZERO, 20, 8, false)
	var n := int(maxf(2.0, round(length / 0.17)))
	for i in n:
		var px := -length * 0.5 + 0.09 + (length - 0.18) * float(i) / float(maxi(1, n - 1))
		MeshKit.soft_box(parent, Vector3(center.x + px, top_y + 0.004, center.z), Vector3(0.06, 0.026, depth * 0.86), mat_d, 0.4, Vector3(0.0, 0.7, 0.0), 8, 4, false)

## Vertical cream/coloured plaque with an original label on the +Z face.
static func _front_plaque(parent: Node3D, pos: Vector3, text: String, text_size: float, text_color: Color, plaque_color: Color, plaque_size: Vector2, sub: String = "", sub_color: Color = Color("#8A5A50"), outline_color: Color = Color.WHITE) -> void:
	if plaque_size.x > 0.0:
		MeshKit.soft_box(parent, pos, Vector3(plaque_size.x, plaque_size.y, 0.07), MeshKit.paper(plaque_color, {"roughness": 0.78, "specular": 0.3}), 0.42, Vector3.ZERO, 22, 8, false)
		# thin trim bar top & bottom for a printed-tin read
		var trim := MeshKit.mat(plaque_color.darkened(0.22), {"roughness": 0.6})
		MeshKit.soft_box(parent, pos + Vector3(0.0, plaque_size.y * 0.5 - 0.018, 0.032), Vector3(plaque_size.x * 0.9, 0.035, 0.02), trim, 0.4, Vector3.ZERO, 14, 6, false)
		MeshKit.soft_box(parent, pos + Vector3(0.0, -plaque_size.y * 0.5 + 0.018, 0.032), Vector3(plaque_size.x * 0.9, 0.035, 0.02), trim, 0.4, Vector3.ZERO, 14, 6, false)
	var ty := 0.055 if sub != "" else 0.0
	MeshKit.label(parent, text, pos + Vector3(0.0, ty, 0.05), text_size, text_color, Vector3.ZERO, 0, outline_color, true, true)
	if sub != "":
		MeshKit.label(parent, sub, pos + Vector3(0.0, -plaque_size.y * 0.27, 0.05), text_size * 0.5, sub_color, Vector3.ZERO, 0, outline_color, false, true)

## Label panel lying flat on a top surface (reads upright from the chase camera).
static func _top_panel(parent: Node3D, pos: Vector3, size: Vector2, panel_color: Color, text: String, text_color: Color, text_size: float, sub: String = "", sub_color: Color = Color("#8A5A50")) -> Node3D:
	# Dark ink on a cream panel washes out at gameplay distance under bloom; flip those
	# to a saturated printed band with cream lettering, matching the front plaques.
	var pc := panel_color
	var tc := text_color
	var sc := sub_color
	if panel_color.get_luminance() > 0.68 and text_color.get_luminance() < 0.52:
		pc = text_color.lerp(panel_color, 0.12)
		tc = panel_color.lerp(Color("#FFFFFF"), 0.35)
		sc = tc.lerp(pc, 0.22)
	return MeshKit.label_panel(parent, pos, size, pc, text, tc, text_size, Vector3.ZERO, sub, sc)

static func _crumbs(parent: Node3D, half_x: float, half_z: float, count: int, seed_v: int, cols: Array, y: float = 0.014, z_off: float = 0.0, s_min: float = 0.04, s_max: float = 0.075) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 7919 + 31
	var mats: Array = []
	for c in cols:
		mats.append(MeshKit.paper(c, {"roughness": 0.9, "specular": 0.22}))
	for i in count:
		var s := rng.randf_range(s_min, s_max)
		var px := rng.randf_range(-half_x, half_x)
		var pz := rng.randf_range(-half_z, half_z) + z_off
		MeshKit.soft_box(parent, Vector3(px, y + s * 0.2, pz), Vector3(s * 1.35, s * 0.62, s), mats[i % mats.size()], 0.52, Vector3(rng.randf_range(-0.35, 0.35), rng.randf_range(0.0, TAU), rng.randf_range(-0.35, 0.35)), 10, 5, false)

## Deterministic jagged crack polyline in XZ starting at `origin` heading along `angle`.
static func _jagged_ray(origin: Vector2, angle: float, length: float, steps: int, amp: float, rng: RandomNumberGenerator) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(origin)
	var dir := Vector2(cos(angle), sin(angle))
	var nrm := Vector2(-dir.y, dir.x)
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var off := 0.0
		if i < steps:
			off = rng.randf_range(-amp, amp) * (0.4 + t)
		pts.append(origin + dir * (length * t) + nrm * off)
	return pts

## Thick flat crack line (top faces up) from an XZ polyline.
static func _crack_strip(parent: Node3D, pts: PackedVector2Array, width: float, mat: Material, y: float = 0.012, thickness: float = 0.022, taper: bool = true) -> void:
	var left: Array = []
	var right: Array = []
	for i in pts.size():
		var p0: Vector2 = pts[maxi(i - 1, 0)]
		var p1: Vector2 = pts[mini(i + 1, pts.size() - 1)]
		var dir := p1 - p0
		if dir.length_squared() < 0.000001:
			dir = Vector2.RIGHT
		dir = dir.normalized()
		var nrm := Vector2(-dir.y, dir.x)
		var w := width * 0.5
		var k := 1.0
		if taper and (i == 0 or i == pts.size() - 1):
			k = 0.32
		left.append(pts[i] + nrm * w * k)
		right.append(pts[i] - nrm * w * k)
	var poly := PackedVector2Array()
	for q in left:
		poly.append(q)
	for i in range(right.size() - 1, -1, -1):
		poly.append(right[i])
	poly = _ccw(poly)
	MeshKit.extrude(parent, Vector3(0.0, y, 0.0), poly, thickness, mat, Vector3.ZERO, false)

## Flat four-point sparkle glint.
static func _star_glint(parent: Node3D, pos: Vector3, r: float, mat: Material, yaw: float = 0.0, thickness: float = 0.016) -> void:
	var pts := MeshKit.star_points(4, r, r * 0.26, 0.0)
	if yaw != 0.0:
		var rot := PackedVector2Array()
		for q in pts:
			rot.append(Vector2(q.x * cos(yaw) - q.y * sin(yaw), q.x * sin(yaw) + q.y * cos(yaw)))
		pts = rot
	pts = _ccw(pts)
	MeshKit.extrude(parent, Vector3(pos.x, pos.y, pos.z), pts, thickness, mat, Vector3.ZERO, false)

## Flat arrow glyph (top view). dir: "up" (-Z), "down" (+Z), "left", "right".
static func _arrow_mesh(parent: Node3D, pos: Vector3, dir: String, s: float, mat: Material, thickness: float = 0.03, top_pad: float = 0.0) -> void:
	var base: Array[Vector2] = [
		Vector2(-0.17, 0.44), Vector2(0.17, 0.44), Vector2(0.17, 0.0), Vector2(0.48, 0.0),
		Vector2(0.0, -0.52), Vector2(-0.48, 0.0), Vector2(-0.17, 0.0),
	]
	var pts := PackedVector2Array()
	for q in base:
		var v: Vector2 = q * s
		match dir:
			"up": pts.append(v)
			"down": pts.append(Vector2(-v.x, -v.y))
			"left": pts.append(Vector2(v.y, -v.x))
			_: pts.append(Vector2(-v.y, v.x))
	pts = _ccw(pts)
	MeshKit.extrude(parent, Vector3(pos.x, pos.y + top_pad + thickness * 0.5, pos.z), pts, thickness, mat, Vector3.ZERO, false)

# ===========================================================================
# 1 · Wrapped Butter — "MELLOW / 4 OZ / SALTED" paper-wrapped cold butter slabs
# ===========================================================================

static func _butter_mats() -> Dictionary:
	return {
		"pink": MeshKit.paper("#F28FB4", {"roughness": 0.82, "specular": 0.28, "rim": 0.15}),
		"rose": MeshKit.paper("#E84578", {"roughness": 0.8, "specular": 0.3, "rim": 0.15}),
		"pink_l": MeshKit.paper("#FFB7CF", {"roughness": 0.86, "specular": 0.24}),
		"cream": MeshKit.paper("#FFF3DD", {"roughness": 0.88, "specular": 0.22}),
		"dark": MeshKit.paper("#6A2A3A", {"roughness": 0.72, "specular": 0.3}),
		"butter": MeshKit.mat("#FFE59A", {"roughness": 0.52, "specular": 0.42, "rim": 0.35, "rim_tint": 0.6}),
		"butter_l": MeshKit.mat("#FFF0BF", {"roughness": 0.5, "specular": 0.45, "rim": 0.3}),
		"crust": MeshKit.paper("#F2CF8E", {"roughness": 0.92, "specular": 0.18}),
		"crust_l": MeshKit.paper("#FBE2AE", {"roughness": 0.9, "specular": 0.2}),
		"crumb": MeshKit.paper("#C98B4A", {"roughness": 0.9}),
		"foil": MeshKit.mat("#F5CE74", {"roughness": 0.26, "metallic": 0.72, "specular": 0.82}),
	}

## Loose crust shards resting on a butter top. They look like part of the crumbly crust
## and genuinely break off / tumble away when the cat lands (TactileProp drives them).
static func _add_crust_chips(top: Node3D, p: TactileProp, m: Dictionary, spec: Array) -> void:
	var arr: Array = []
	for i in spec.size():
		var sp: Array = spec[i]
		var pos: Vector3 = sp[0]
		var s: float = sp[1]
		var yaw: float = sp[2]
		var chip := _group(top, "CrustChip_%d" % i)
		chip.position = pos
		chip.rotation = Vector3(0.06 * float(i - 1), yaw, 0.10 * float(i % 2 * 2 - 1))
		var pts := _ccw(MeshKit.star_points(5, s, s * 0.66, 0.32))
		MeshKit.extrude(chip, Vector3.ZERO, pts, 0.085, m["crust"] if i % 2 == 0 else m["crust_l"], Vector3.ZERO, true)
		MeshKit.extrude(chip, Vector3(0.0, -0.052, 0.0), _ccw(MeshKit.star_points(5, s * 0.80, s * 0.46, 0.28)), 0.03, m["butter"], Vector3.ZERO, false)
		for k in 3:
			var a := TAU * float(k) / 3.0 + 0.55 * float(i)
			MeshKit.sphere(chip, Vector3(cos(a) * s * 0.42, 0.055, sin(a) * s * 0.42), Vector3(s * 0.19, s * 0.13, s * 0.19), m["crumb"] if k == 0 else m["crust_l"], Vector3.ZERO, false, 10)
		arr.append({"node": chip, "broken": false})
	p.state["loose_chunks"] = arr

static func _butter_fold_end(parent: Node3D, x: float, zc: float, depth: float, h: float, yc: float, mat: Material, mat_alt: Material, s: float) -> void:
	# Pleated wrapper end: fan of soft fold lobes wrapping the end of the slab.
	for k in 4:
		var pz := zc - depth * 0.36 + depth * 0.24 * float(k)
		var tilt := (0.16 if k % 2 == 0 else -0.13) * s
		MeshKit.soft_box(parent, Vector3(x + 0.045 * s * (1.0 if k % 2 == 0 else 0.4), yc, pz), Vector3(0.20, h * 0.82, depth * 0.27), mat if k % 2 == 0 else mat_alt, 0.5, Vector3(0.0, 0.0, tilt), 16, 8)
	# little top corner fold-back flap
	MeshKit.soft_box(parent, Vector3(x - 0.08 * s, yc + h * 0.34, zc - depth * 0.36), Vector3(0.36, 0.08, depth * 0.32), mat_alt, 0.5, Vector3(0.0, 0.0, 0.2 * s), 14, 6)

static func _wrapped_butter(p: TactileProp, variant_id: String) -> void:
	var m := _butter_mats()
	var body := _group(p, "ButterBody")
	var top := _top_group(p)
	var z0 := -0.03
	match variant_id:
		"cracked-butter-island":
			# Rounded broken slab: two crust plates parted by a butter-core crack, pleated ends.
			var rr := MeshKit.rounded_rect_points(2.26, 1.76, 0.64, 8)
			MeshKit.extrude(body, Vector3(0.0, -0.40, 0.0), MeshKit.rounded_rect_points(2.32, 1.82, 0.66, 8), 0.42, m["pink"], Vector3.ZERO, true)
			MeshKit.extrude(body, Vector3(0.0, -0.17, 0.0), MeshKit.rounded_rect_points(2.24, 1.74, 0.62, 8), 0.14, m["butter"], Vector3.ZERO, true)
			# cream printed band wrapping the middle
			MeshKit.extrude(body, Vector3(0.0, -0.40, 0.0), MeshKit.rounded_rect_points(0.94, 1.86, 0.42, 8), 0.36, m["cream"], Vector3.ZERO, true)
			for bx in [-0.47, 0.47]:
				MeshKit.extrude(body, Vector3(bx, -0.40, 0.0), MeshKit.rounded_rect_points(0.065, 1.88, 0.028, 4), 0.38, m["dark"], Vector3.ZERO, false)
			# folded ends
			_butter_fold_end(body, -1.20, 0.0, 1.44, 0.52, -0.40, m["pink"], m["pink_l"], -1.0)
			_butter_fold_end(body, 1.20, 0.0, 1.44, 0.52, -0.40, m["pink"], m["pink_l"], 1.0)
			# crust top: one large plate, broken visually by a butter seam
			MeshKit.extrude(top, Vector3(0.0, -0.055, 0.0), MeshKit.rounded_rect_points(2.14, 1.64, 0.56, 8), 0.11, m["crust"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(-0.30, -0.028, 0.02), MeshKit.rounded_rect_points(1.26, 1.28, 0.44, 8), 0.05, m["crust_l"], Vector3.ZERO, false)
			# dark crack seam + butter chunks peeking
			var seam := PackedVector2Array([Vector2(-1.02, 0.28), Vector2(-0.74, 0.20), Vector2(-0.52, 0.32), Vector2(-0.26, 0.14), Vector2(0.02, 0.26), Vector2(0.30, 0.10), Vector2(0.58, 0.22), Vector2(0.82, 0.06), Vector2(1.04, 0.14)])
			_crack_strip(top, seam, 0.15, MeshKit.paper("#8A3A4A", {"roughness": 0.86}), 0.010, 0.02, false)
			for k in 5:
				var t := float(k) / 4.0
				var q: Vector2 = seam[1 + k * 1] if k < 4 else seam[6]
				MeshKit.soft_box(top, Vector3(q.x, 0.012, q.y + 0.01), Vector3(0.20, 0.055, 0.16), m["butter"], 0.55, Vector3(0.0, 0.5 * float(k), 0.15), 12, 6, false)
			MeshKit.soft_box(top, Vector3(0.86, 0.022, 0.56), Vector3(0.42, 0.07, 0.34), m["butter"], 0.5, Vector3(0.1, 0.5, -0.1), 16, 8)
			# crumbly cookie fragments + flakes
			_crumbs(top, 0.92, 0.66, 10, p.landing_index + 11, ["#B97A3E", "#8A5527", "#F0D49A"], 0.016, 0.0, 0.04, 0.075)
			_top_panel(top, Vector3(-0.46, 0.022, 0.40), Vector2(0.76, 0.32), _c("#FFF3DD"), "MELLOW", _c("#6A2A3A"), 0.155, "4 OZ · SALTED", _c("#8A5A50"))
			MeshKit.label(top, "MELLOW", Vector3(0.54, 0.03, 0.62), 0.24, _c("#6A2A3A"), Vector3(-PI * 0.5, 0.0, -0.18), 0, _c("#FFF3DD"), true, true)
			# wrapper front text on the cream band
			MeshKit.label(body, "MELLOW", Vector3(0.0, -0.29, 0.905), 0.25, _c("#6A2A3A"), Vector3.ZERO, 0, _c("#FFF3DD"), true, true)
			MeshKit.label(body, "4 OZ · SALTED", Vector3(0.0, -0.45, 0.905), 0.115, _c("#7A3A4A"), Vector3.ZERO, 0, _c("#FFF3DD"), false, true)
			# back edge butter curl
			MeshKit.torus(body, Vector3(-0.78, -0.05, -0.70), 0.10, 0.17, m["butter"], Vector3(PI * 0.5, 0.0, 0.0), false)
			_add_crust_chips(top, p, m, [[Vector3(-0.68, 0.026, -0.44), 0.17, 0.4], [Vector3(0.80, 0.028, 0.22), 0.14, -0.5], [Vector3(0.34, 0.028, -0.54), 0.115, 1.1]])
			p.add_box_collider(Vector3(2.22, 0.68, 1.72), Vector3(0.0, -0.34, 0.0))
			p.top_size = Vector2(2.22, 1.72)
		"wrapper-bridge-wedge":
			# Paper-wrapped butter bridge deck over a butter-keel arch and folded wrapper piers.
			MeshKit.soft_box(body, Vector3(0.0, -0.21, 0.0), Vector3(2.52, 0.40, 1.56), m["pink"], 0.34, Vector3.ZERO, 26, 12)
			# cream printed band + dark double bands around the deck
			MeshKit.soft_box(body, Vector3(0.0, -0.20, 0.0), Vector3(1.04, 0.44, 1.60), m["cream"], 0.34, Vector3.ZERO, 24, 10)
			for bx in [-0.57, -0.475, 0.475, 0.57]:
				MeshKit.soft_box(body, Vector3(bx, -0.20, 0.0), Vector3(0.055, 0.452, 1.615), m["dark"], 0.42, Vector3.ZERO, 14, 8, false)
			# arch keel under the deck (pale butter arch)
			MeshKit.arc(body, Vector3(0.0, -0.96, 0.0), 0.50, 0.80, 1.20, m["butter"], 0.0, PI, 26)
			MeshKit.arc(body, Vector3(0.0, -0.94, 0.0), 0.42, 0.52, 1.28, m["butter_l"], 0.0, PI, 26, Vector3.ZERO, false)
			# wrapper piers at both ends
			for s in [-1.0, 1.0]:
				MeshKit.soft_box(body, Vector3(1.02 * s, -0.66, 0.0), Vector3(0.40, 0.50, 1.30), m["rose"] if s > 0.0 else m["pink"], 0.42, Vector3.ZERO, 18, 10)
				MeshKit.soft_box(body, Vector3(1.06 * s, -0.50, 0.0), Vector3(0.34, 0.12, 1.34), m["cream"], 0.45, Vector3.ZERO, 16, 8, false)
				_butter_fold_end(body, 1.27 * s, 0.0, 1.38, 0.42, -0.22, m["pink"], m["pink_l"], s)
			# butter wedge ramp peeking out at the front under the arch
			MeshKit.soft_box(body, Vector3(0.0, -0.40, 0.92), Vector3(1.28, 0.18, 0.62), m["butter"], 0.42, Vector3(0.52, 0.0, 0.0), 20, 10)
			MeshKit.soft_box(body, Vector3(0.0, -0.34, 0.88), Vector3(0.88, 0.10, 0.34), m["butter_l"], 0.5, Vector3(0.52, 0.0, 0.0), 16, 8, false)
			# crust top with crumbs and a butter curl
			MeshKit.soft_box(top, Vector3(0.0, -0.05, 0.0), Vector3(2.36, 0.10, 1.42), m["crust"], 0.42, Vector3.ZERO, 26, 10)
			MeshKit.soft_box(top, Vector3(-0.08, -0.022, 0.0), Vector3(1.74, 0.045, 1.12), m["crust_l"], 0.48, Vector3.ZERO, 22, 8, false)
			_crumbs(top, 0.98, 0.58, 11, p.landing_index + 23, ["#B97A3E", "#8A5527", "#F0D49A"], 0.014, 0.0, 0.04, 0.078)
			_top_panel(top, Vector3(0.0, 0.02, 0.30), Vector2(0.92, 0.36), _c("#FFF3DD"), "MELLOW", _c("#6A2A3A"), 0.18, "4 OZ · SALTED", _c("#8A5A50"))
			MeshKit.torus(top, Vector3(-0.82, 0.03, 0.34), 0.10, 0.18, m["butter"], Vector3(0.2, 0.5, 0.0), false)
			MeshKit.label(body, "MELLOW", Vector3(0.0, -0.17, 0.80), 0.22, _c("#6A2A3A"), Vector3.ZERO, 0, _c("#FFF3DD"), true, true)
			MeshKit.label(body, "4 OZ · SALTED", Vector3(0.0, -0.30, 0.80), 0.10, _c("#7A3A4A"), Vector3.ZERO, 0, _c("#FFF3DD"), false, true)
			MeshKit.label(body, "PAW & WAX", Vector3(0.0, -0.66, 0.655), 0.12, _c("#FFF3DD"), Vector3.ZERO, 0, _c("#6A2A3A"), true, true)
			_add_crust_chips(top, p, m, [[Vector3(-0.82, 0.026, 0.34), 0.16, 0.3], [Vector3(0.80, 0.026, -0.26), 0.14, -0.7], [Vector3(0.36, 0.026, 0.52), 0.115, 1.0]])
			p.add_box_collider(Vector3(2.46, 0.40, 1.54), Vector3(0.0, -0.20, 0.0))
			p.top_size = Vector2(2.46, 1.54)
		"butter-tower-stack":
			# Two stacked wrapped slabs with a crumbly lower ledge and a crust-crown top.
			var lw := 2.48
			var ld := 1.78
			var lh := 0.50
			# lower slab (top at y = -0.48)
			MeshKit.soft_box(body, Vector3(0.0, -0.75, 0.0), Vector3(lw, lh, ld), m["pink"], 0.34, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(body, Vector3(0.0, -0.74, 0.0), Vector3(1.08, lh + 0.03, ld + 0.04), m["cream"], 0.34, Vector3.ZERO, 24, 10)
			for bx in [-0.59, -0.49, 0.49, 0.59]:
				MeshKit.soft_box(body, Vector3(bx, -0.74, 0.0), Vector3(0.055, lh + 0.04, ld + 0.05), m["dark"], 0.42, Vector3.ZERO, 14, 8, false)
			_butter_fold_end(body, -1.27, 0.0, 1.52, 0.44, -0.75, m["pink"], m["pink_l"], -1.0)
			_butter_fold_end(body, 1.27, 0.0, 1.52, 0.44, -0.75, m["pink"], m["pink_l"], 1.0)
			# lower ledge crust (visible ring around the upper slab)
			MeshKit.soft_box(body, Vector3(0.0, -0.505, 0.0), Vector3(lw - 0.10, 0.07, ld - 0.10), m["crust"], 0.4, Vector3.ZERO, 26, 10)
			MeshKit.label(body, "4 OZ", Vector3(0.0, -0.74, 0.915), 0.20, _c("#6A2A3A"), Vector3.ZERO, 0, _c("#FFF3DD"), true, true)
			MeshKit.label(body, "SALTED", Vector3(-0.62, -0.88, 0.885), 0.10, _c("#7A3A4A"), Vector3(0.0, 0.0, 0.0), 0, _c("#FFF3DD"), false, true)
			_crumbs(body, 1.04, 0.70, 8, p.landing_index + 37, ["#B97A3E", "#8A5527", "#F0D49A"], -0.462, 0.0, 0.035, 0.06)
			# upper slab (top at y = 0)
			MeshKit.soft_box(body, Vector3(0.0, -0.26, -0.02), Vector3(2.10, 0.52, 1.50), m["rose"], 0.34, Vector3.ZERO, 26, 12)
			MeshKit.soft_box(body, Vector3(0.0, -0.25, -0.02), Vector3(0.96, 0.55, 1.54), m["cream"], 0.34, Vector3.ZERO, 22, 10)
			for bx in [-0.52, -0.43, 0.43, 0.52]:
				MeshKit.soft_box(body, Vector3(bx, -0.25, -0.02), Vector3(0.05, 0.56, 1.55), m["dark"], 0.42, Vector3.ZERO, 14, 8, false)
			_butter_fold_end(body, -1.08, -0.02, 1.30, 0.42, -0.26, m["rose"], m["pink_l"], -1.0)
			_butter_fold_end(body, 1.08, -0.02, 1.30, 0.42, -0.26, m["rose"], m["pink_l"], 1.0)
			# butter core peeking at the upper front edge
			MeshKit.soft_box(body, Vector3(0.0, -0.13, 0.735), Vector3(1.02, 0.20, 0.12), m["butter"], 0.5, Vector3.ZERO, 16, 8)
			# top crust + crumbs + label
			MeshKit.soft_box(top, Vector3(0.0, -0.05, -0.02), Vector3(1.96, 0.10, 1.36), m["crust"], 0.42, Vector3.ZERO, 24, 10)
			MeshKit.soft_box(top, Vector3(-0.04, -0.022, -0.02), Vector3(1.50, 0.045, 1.06), m["crust_l"], 0.48, Vector3.ZERO, 20, 8, false)
			_crumbs(top, 0.82, 0.54, 9, p.landing_index + 41, ["#B97A3E", "#8A5527", "#F0D49A"], 0.014, -0.02, 0.04, 0.07)
			_top_panel(top, Vector3(0.04, 0.019, 0.28), Vector2(0.86, 0.33), _c("#FFF3DD"), "MELLOW", _c("#6A2A3A"), 0.16, "4 OZ · SALTED", _c("#8A5A50"))
			# butter pat crown at the back-left corner of the top
			MeshKit.soft_box(top, Vector3(-0.72, 0.03, -0.48), Vector3(0.34, 0.10, 0.28), m["butter"], 0.38, Vector3(0.0, 0.35, 0.0), 16, 8)
			MeshKit.torus(top, Vector3(-0.72, 0.085, -0.48), 0.07, 0.12, m["butter_l"], Vector3(0.0, 0.35, 0.0), false)
			MeshKit.label(body, "MELLOW", Vector3(0.0, -0.22, 0.775), 0.22, _c("#6A2A3A"), Vector3.ZERO, 0, _c("#FFF3DD"), true, true)
			MeshKit.label(body, "4 OZ · SALTED", Vector3(0.0, -0.36, 0.775), 0.10, _c("#7A3A4A"), Vector3.ZERO, 0, _c("#FFF3DD"), false, true)
			_add_crust_chips(top, p, m, [[Vector3(-0.58, 0.03, 0.46), 0.14, 0.5], [Vector3(0.70, 0.03, -0.34), 0.15, -0.4], [Vector3(0.32, 0.03, -0.56), 0.11, 1.2]])
			p.add_box_collider(Vector3(2.16, 0.52, 1.54), Vector3(0.0, -0.26, -0.02))
			p.add_box_collider(Vector3(2.46, 0.50, 1.76), Vector3(0.0, -0.74, 0.0), 0, false, {"secondary": true})
			p.top_size = Vector2(2.46, 1.76)
		_:
			# butter-stair-slab: main wrapped slab + a lower front butter step (stair read)
			MeshKit.soft_box(body, Vector3(0.0, -0.37, z0), Vector3(2.30, 0.70, 1.46), m["pink"], 0.34, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(body, Vector3(0.0, -0.36, z0), Vector3(1.02, 0.73, 1.50), m["cream"], 0.34, Vector3.ZERO, 24, 10)
			for bx in [-0.57, -0.465, 0.465, 0.57]:
				MeshKit.soft_box(body, Vector3(bx, -0.36, z0), Vector3(0.058, 0.735, 1.515), m["dark"], 0.42, Vector3.ZERO, 14, 8, false)
			_butter_fold_end(body, -1.185, z0, 1.30, 0.54, -0.37, m["pink"], m["pink_l"], -1.0)
			_butter_fold_end(body, 1.185, z0, 1.30, 0.54, -0.37, m["pink"], m["pink_l"], 1.0)
			# pale butter core peeking under the paper at the front edge
			MeshKit.soft_box(body, Vector3(0.0, -0.075, 0.70), Vector3(1.38, 0.12, 0.14), m["butter"], 0.5, Vector3.ZERO, 18, 8)
			MeshKit.soft_box(body, Vector3(0.0, -0.19, 0.705), Vector3(1.10, 0.14, 0.10), m["butter_l"], 0.5, Vector3.ZERO, 16, 8, false)
			# lower front butter step (secondary collider top at -0.26)
			var step_top := -0.26
			MeshKit.soft_box(body, Vector3(0.0, -0.48, 0.94), Vector3(2.12, 0.44, 0.44), m["rose"], 0.36, Vector3.ZERO, 24, 10)
			MeshKit.soft_box(body, Vector3(0.0, -0.47, 0.94), Vector3(0.74, 0.46, 0.46), m["cream"], 0.36, Vector3.ZERO, 18, 8, false)
			for s in [-1.0, 1.0]:
				MeshKit.soft_box(body, Vector3(1.08 * s, -0.48, 0.94), Vector3(0.14, 0.36, 0.36), m["pink_l"], 0.5, Vector3(0.0, 0.0, 0.16 * s), 14, 6)
			MeshKit.soft_box(top, Vector3(0.0, step_top - 0.04, 0.94), Vector3(1.94, 0.08, 0.34), m["crust"], 0.46, Vector3.ZERO, 20, 8)
			MeshKit.soft_box(top, Vector3(-0.10, step_top - 0.012, 0.94), Vector3(0.92, 0.035, 0.22), m["crust_l"], 0.5, Vector3.ZERO, 16, 6, false)
			# main crust top, crumbs, label
			MeshKit.soft_box(top, Vector3(0.0, -0.05, z0), Vector3(2.16, 0.10, 1.34), m["crust"], 0.42, Vector3.ZERO, 26, 10)
			MeshKit.soft_box(top, Vector3(-0.05, -0.022, z0), Vector3(1.76, 0.045, 1.08), m["crust_l"], 0.48, Vector3.ZERO, 22, 8, false)
			_crumbs(top, 0.90, 0.54, 11, p.landing_index + 53, ["#B97A3E", "#8A5527", "#F0D49A"], 0.014, z0, 0.04, 0.078)
			_top_panel(top, Vector3(-0.36, 0.02, z0 + 0.28), Vector2(0.86, 0.34), _c("#FFF3DD"), "MELLOW", _c("#6A2A3A"), 0.17, "4 OZ · SALTED", _c("#8A5A50"))
			# butter curl + cookie crumbs on the right of the top
			MeshKit.torus(top, Vector3(0.72, 0.035, z0 - 0.34), 0.09, 0.16, m["butter"], Vector3(0.4, 0.7, 0.0), false)
			MeshKit.soft_box(top, Vector3(0.66, 0.016, z0 + 0.34), Vector3(0.30, 0.05, 0.24), MeshKit.paper("#C98B4A", {"roughness": 0.88}), 0.55, Vector3(0.0, 0.3, 0.0), 12, 6, false)
			_crumbs(top, 0.82, 0.12, 4, p.landing_index + 57, ["#B97A3E", "#F0D49A"], 0.012, step_top + 0.10, 0.032, 0.055)
			MeshKit.label(body, "MELLOW", Vector3(0.0, -0.11, 0.752), 0.23, _c("#6A2A3A"), Vector3.ZERO, 0, _c("#FFF3DD"), true, true)
			MeshKit.label(body, "4 OZ · SALTED", Vector3(0.0, -0.22, 0.752), 0.10, _c("#7A3A4A"), Vector3.ZERO, 0, _c("#FFF3DD"), false, true)
			MeshKit.label(body, "PAW & WAX", Vector3(0.0, -0.42, 1.165), 0.13, _c("#FFF3DD"), Vector3.ZERO, 0, _c("#6A2A3A"), true, true)
			_add_crust_chips(top, p, m, [[Vector3(-0.82, 0.026, -0.40), 0.16, 0.35], [Vector3(0.82, 0.026, 0.20), 0.14, -0.55], [Vector3(0.30, 0.03, -0.52), 0.115, 1.1]])
			p.add_box_collider(Vector3(2.36, 0.72, 1.50), Vector3(0.0, -0.36, z0))
			p.add_box_collider(Vector3(2.12, 0.44, 0.44), Vector3(0.0, -0.48, 0.94), 0, false, {"secondary": true})
			p.top_size = Vector2(2.36, 1.94)

# ===========================================================================
# 2 · Dough & Rolling Pin — croissants, proofing pads, wooden rolling-pin bridge
# ===========================================================================

static func _dough_mats() -> Dictionary:
	return {
		"wood": MeshKit.painted_wood("#C58C58", {"roughness": 0.58, "specular": 0.36}),
		"wood_d": MeshKit.painted_wood("#8A5A3A", {"roughness": 0.62, "specular": 0.32}),
		"wood_l": MeshKit.painted_wood("#E0AE74", {"roughness": 0.54, "specular": 0.38}),
		"dough": MeshKit.mat("#F8E8C6", {"roughness": 0.68, "specular": 0.36, "rim": 0.24, "rim_tint": 0.6}),
		"dough_l": MeshKit.mat("#FFF3D8", {"roughness": 0.64, "specular": 0.4, "rim": 0.24}),
		"dough_d": MeshKit.mat("#ECD5A6", {"roughness": 0.72, "specular": 0.32}),
		"gold": MeshKit.painted_wood("#D9963F", {"roughness": 0.5, "specular": 0.42, "clearcoat": 0.2}),
		"gold_d": MeshKit.painted_wood("#B47532", {"roughness": 0.54, "specular": 0.38}),
		"gold_l": MeshKit.painted_wood("#F2CC86", {"roughness": 0.46, "specular": 0.46}),
		"flour": MeshKit.paper("#FFFCF2", {"roughness": 0.95, "specular": 0.15}),
		"crumb": MeshKit.paper("#C98B4A", {"roughness": 0.9}),
		"jam": MeshKit.glossy("#C63F5A", {"roughness": 0.18}),
		"dark": MeshKit.paper("#5A3324", {"roughness": 0.76}),
	}

static func _flour_patch(parent: Node3D, pos: Vector3, rx: float, rz: float, mat: Material, y: float = 0.0) -> void:
	MeshKit.soft_box(parent, Vector3(pos.x, y, pos.z), Vector3(rx * 2.0, 0.024, rz * 2.0), mat, 0.75, Vector3(0.0, 0.5 * float(pos.x), 0.0), 16, 6, false)

static func _dough_rolling_pin(p: TactileProp, variant_id: String) -> void:
	var m := _dough_mats()
	var body := _group(p, "DoughBody")
	var top := _top_group(p)
	match variant_id:
		"rolling-pin-bridge":
			# Floured wooden board + rolled dough sheet as the deck, giant rolling pin across the front lip.
			MeshKit.soft_box(body, Vector3(0.0, -0.34, 0.0), Vector3(2.50, 0.68, 1.72), m["wood"], 0.32, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(body, Vector3(0.0, -0.285, 0.0), Vector3(2.56, 0.07, 1.78), m["wood_d"], 0.4, Vector3.ZERO, 28, 8, false)
			MeshKit.soft_box(body, Vector3(0.0, -0.30, 0.0), Vector3(2.40, 0.08, 1.66), m["wood_l"], 0.38, Vector3.ZERO, 26, 8)
			# rolled dough sheet on top of the board (top at y ~ 0)
			MeshKit.soft_box(top, Vector3(0.0, -0.03, 0.02), Vector3(2.00, 0.09, 1.22), m["dough"], 0.5, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(top, Vector3(0.0, -0.008, 0.02), Vector3(1.84, 0.04, 1.08), m["dough_l"], 0.5, Vector3.ZERO, 24, 10, false)
			# rolling ridges in the dough + flour dust
			for i in 4:
				MeshKit.soft_box(top, Vector3(-0.66 + 0.44 * float(i), -0.004, 0.02), Vector3(0.13, 0.022, 1.06), m["dough_d"], 0.55, Vector3.ZERO, 14, 6, false)
			for i in 5:
				_flour_patch(top, Vector3(-0.78 + 0.39 * float(i), 0.0, -0.42 + 0.17 * float(i % 3)), 0.19, 0.13, m["flour"], 0.012)
			MeshKit.paw(top, Vector3(0.46, 0.016, 0.30), 0.40, m["flour"], Vector3(0.0, 0.3, 0.0))
			_crumbs(top, 0.86, 0.50, 8, p.landing_index + 61, ["#F8E8C6", "#E7C994", "#FFFCF2"], 0.014, 0.0, 0.035, 0.06)
			MeshKit.label(top, "PAW & CRUMB", Vector3(-0.52, 0.02, 0.32), 0.14, _c("#8A5A3A"), Vector3(-PI * 0.5, 0.0, 0.0), 0, _c("#FFF3D8"), true, true)
			# giant wooden rolling pin along the front lip (pin_node for wood knock audio)
			var pin := _group(p, "RollingPin", Vector3(0.0, -0.10, 0.93))
			p.state["pin_node"] = pin
			MeshKit.cylinder(pin, Vector3.ZERO, 0.205, 1.64, m["wood_l"], Vector3(0.0, 0.0, PI * 0.5), 0.205, 28)
			MeshKit.cylinder(pin, Vector3(0.0, 0.0, 0.0), 0.215, 0.62, m["wood"], Vector3(0.0, 0.0, PI * 0.5), 0.215, 28)
			for sx in [-1.0, 1.0]:
				MeshKit.cylinder(pin, Vector3(0.96 * sx, 0.0, 0.0), 0.085, 0.42, m["wood_d"], Vector3(0.0, 0.0, PI * 0.5), 0.085, 18)
				MeshKit.sphere(pin, Vector3(1.20 * sx, 0.0, 0.0), Vector3(0.13, 0.13, 0.13), m["wood"], Vector3.ZERO, true, 18)
				MeshKit.torus(pin, Vector3(0.76 * sx, 0.0, 0.0), 0.20, 0.235, m["wood_d"], Vector3(0.0, 0.0, PI * 0.5), false)
			for i in 4:
				_flour_patch(pin, Vector3(-0.5 + 0.34 * float(i), 0.20, 0.02), 0.14, 0.10, m["flour"], 0.0)
			# flour bag & dough ball dressing at back corners
			MeshKit.soft_box(body, Vector3(-1.08, -0.28, 0.86), Vector3(0.36, 0.36, 0.34), m["dough"], 0.62, Vector3(0.0, 0.3, 0.2), 18, 10)
			MeshKit.sphere(body, Vector3(1.06, -0.16, -0.76), Vector3(0.24, 0.2, 0.24), m["dough_l"], Vector3.ZERO, true, 18)
			# front board plaque
			_front_plaque(body, Vector3(0.0, -0.34, 0.865), "PAW & CRUMB", 0.20, _c("#FFF3D8"), _c("#8A5A3A"), Vector2(1.10, 0.30), "flour · fold · roll", _c("#FFE2C2"))
			p.add_box_collider(Vector3(2.44, 0.68, 1.64), Vector3(0.0, -0.34, 0.0))
			p.top_size = Vector2(2.44, 1.64)
		"proofing-dough-pads":
			# Floured board with three plump proofing dough pads, a linen cloth and a little dough ball.
			MeshKit.soft_box(body, Vector3(0.0, -0.375, 0.0), Vector3(2.42, 0.66, 1.74), m["wood"], 0.32, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(body, Vector3(0.0, -0.045, 0.0), Vector3(2.26, 0.06, 1.58), m["wood_l"], 0.42, Vector3.ZERO, 26, 8)
			# linen cloth under the pads with wavy front edge
			MeshKit.soft_box(body, Vector3(0.0, -0.02, 0.02), Vector3(2.16, 0.06, 1.44), MeshKit.paper("#FFF7E6", {"roughness": 0.92, "specular": 0.18}), 0.42, Vector3.ZERO, 24, 8)
			for i in 7:
				MeshKit.sphere(body, Vector3(-0.90 + 0.30 * float(i), -0.03, 0.73), Vector3(0.17, 0.075, 0.10), MeshKit.paper("#FFF7E6", {"roughness": 0.92}), Vector3.ZERO, false, 14)
			# three plump dough pads, each top at y = 0
			var pads := [
				Vector3(-0.66, -0.23, 0.30), Vector3(0.66, -0.23, 0.30), Vector3(0.0, -0.23, -0.38),
			]
			for i in pads.size():
				var pc: Vector3 = pads[i]
				var pr := Vector3(0.46, 0.235, 0.44) if i < 2 else Vector3(0.52, 0.235, 0.42)
				MeshKit.sphere(top, pc, pr, m["dough"], Vector3.ZERO, true, 26)
				# lighter proofed top + dimple + flour dust
				MeshKit.sphere(top, pc + Vector3(0.0, 0.055, 0.0), Vector3(pr.x * 0.72, 0.165, pr.z * 0.72), m["dough_l"], Vector3.ZERO, false, 22)
				MeshKit.soft_box(top, pc + Vector3(0.0, 0.218, 0.0), Vector3(0.26, 0.035, 0.24), m["dough_d"], 0.7, Vector3.ZERO, 16, 6, false)
				MeshKit.soft_box(top, pc + Vector3(0.20 * (1.0 if i % 2 == 0 else -1.0), 0.205, 0.16), Vector3(0.14, 0.028, 0.30), m["dough_d"], 0.65, Vector3(0.0, 0.7, 0.0), 12, 5, false)
				_flour_patch(top, Vector3(pc.x - 0.16, 0.0, pc.z - 0.12), 0.20, 0.13, m["flour"], 0.208)
				_flour_patch(top, Vector3(pc.x + 0.10, 0.0, pc.z + 0.14), 0.13, 0.10, m["flour"], 0.206)
			# extra little dough ball + flour pile + whisk of flour at back/edges
			MeshKit.sphere(body, Vector3(1.02, -0.02, -0.66), Vector3(0.20, 0.17, 0.20), m["dough_l"], Vector3.ZERO, true, 18)
			MeshKit.sphere(body, Vector3(1.08, -0.035, -0.70), Vector3(0.10, 0.035, 0.10), m["dough_d"], Vector3.ZERO, false, 14)
			MeshKit.sphere(top, Vector3(-0.98, 0.0, -0.58), Vector3(0.24, 0.11, 0.22), m["flour"], Vector3.ZERO, false, 18)
			for i in 6:
				MeshKit.sphere(top, Vector3(-0.86 + 0.31 * float(i) + 0.06 * sin(float(i)), 0.01, 0.03 + 0.1 * cos(float(i) * 1.7)), Vector3(0.10, 0.02, 0.08), m["flour"], Vector3(0.0, float(i), 0.0), false, 12)
			_crumbs(top, 0.92, 0.62, 10, p.landing_index + 71, ["#F8E8C6", "#E7C994", "#FFE2A8"], 0.012, 0.0, 0.032, 0.055)
			_top_panel(top, Vector3(0.56, 0.016, -0.62), Vector2(0.74, 0.28), _c("#FFF3D8"), "PAW & CRUMB", _c("#6A3A22"), 0.13, "proofing pads", _c("#8A5A3A"))
			_front_plaque(body, Vector3(0.0, -0.36, 0.878), "PAW & CRUMB", 0.21, _c("#FFF3D8"), _c("#8A5A3A"), Vector2(1.12, 0.32), "flour · rise · bake", _c("#FFE2C2"))
			# wooden rolling pin tucked under the front lip as a decor rail
			MeshKit.cylinder(body, Vector3(0.0, -0.49, 0.89), 0.15, 1.5, m["wood_l"], Vector3(0.0, 0.0, PI * 0.5), 0.15, 22)
			for sx in [-1.0, 1.0]:
				MeshKit.cylinder(body, Vector3(0.94 * sx, -0.49, 0.89), 0.065, 0.34, m["wood_d"], Vector3(0.0, 0.0, PI * 0.5), 0.065, 14)
				MeshKit.sphere(body, Vector3(1.13 * sx, -0.49, 0.89), Vector3(0.10, 0.10, 0.10), m["wood"], Vector3.ZERO, true, 14)
			p.add_box_collider(Vector3(2.40, 0.70, 1.68), Vector3(0.0, -0.35, 0.0))
			p.top_size = Vector2(2.40, 1.68)
		_:
			# croissant-switchback: plump segmented croissant on a flour-dusted board, second roll behind.
			MeshKit.soft_box(body, Vector3(0.0, -0.365, 0.0), Vector3(2.44, 0.66, 1.72), m["wood"], 0.32, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(body, Vector3(0.0, -0.035, 0.0), Vector3(2.28, 0.06, 1.56), m["wood_l"], 0.42, Vector3.ZERO, 26, 8)
			MeshKit.soft_box(body, Vector3(0.0, -0.30, 0.0), Vector3(2.52, 0.09, 1.80), m["wood_d"], 0.4, Vector3.ZERO, 28, 8, false)
			# flour dusting on the board
			for i in 6:
				_flour_patch(top, Vector3(-0.92 + 0.37 * float(i), 0.0, -0.52 + 0.2 * float(i % 3)), 0.21, 0.13, m["flour"], -0.028)
			# main croissant crescent: 7 plump segments arcing toward the camera
			var lobes := [
				Vector3(-0.90, -0.24, 0.26), Vector3(-0.64, -0.26, 0.12), Vector3(-0.34, -0.275, 0.0),
				Vector3(0.0, -0.285, -0.06), Vector3(0.34, -0.275, 0.0), Vector3(0.64, -0.26, 0.12), Vector3(0.90, -0.24, 0.26),
			]
			for i in lobes.size():
				var lc: Vector3 = lobes[i]
				var big := 1.0 - absf(float(i) - 3.0) / 5.0
				var sx := 0.27 + 0.16 * big
				var sy := 0.20 + 0.085 * big
				var sz := 0.30 + 0.17 * big
				MeshKit.sphere(top, lc + Vector3(0.0, -0.03, 0.0), Vector3(sx, sy, sz), m["gold_d"], Vector3(0.0, 0.35 * (lc.x / 0.90), 0.0), true, 22)
				MeshKit.sphere(top, lc + Vector3(0.0, 0.0, 0.02), Vector3(sx * 0.88, sy * 0.86, sz * 0.9), m["gold"], Vector3(0.0, 0.35 * (lc.x / 0.90), 0.0), true, 22)
				# lighter flaky ridge along the crown of each segment (segmented read)
				MeshKit.soft_box(top, lc + Vector3(0.0, sy * 0.83, 0.05), Vector3(sx * 0.66, 0.065, sz * 0.64), m["gold_l"], 0.62, Vector3(0.0, 0.35 * (lc.x / 0.90), 0.0), 16, 6, false)
				if i < lobes.size() - 1:
					var nxt: Vector3 = lobes[i + 1]
					var mid := (lc + nxt) * 0.5
					MeshKit.soft_box(top, mid + Vector3(0.0, -0.015, 0.0), Vector3(0.10, 0.13, 0.46), m["gold_d"], 0.55, Vector3(0.0, 0.35 * (lc.x / 0.90), 0.0), 14, 6, false)
			# flaky crumbs, sugar/butter pearls, jam ramekin and second roll behind
			_crumbs(top, 0.94, 0.50, 12, p.landing_index + 83, ["#E7B25E", "#C98B4A", "#FFE2A8"], 0.012, 0.24, 0.035, 0.07)
			MeshKit.sphere(top, Vector3(-0.46, -0.01, -0.56), Vector3(0.25, 0.12, 0.20), m["dough"], Vector3.ZERO, true, 18)
			MeshKit.sphere(top, Vector3(0.48, -0.015, -0.58), Vector3(0.27, 0.12, 0.21), m["dough_l"], Vector3.ZERO, true, 18)
			MeshKit.cylinder(top, Vector3(0.94, 0.035, -0.48), 0.16, 0.10, m["wood_d"], Vector3.ZERO, 0.16, 20)
			MeshKit.cylinder(top, Vector3(0.94, 0.082, -0.48), 0.13, 0.03, m["jam"], Vector3.ZERO, 0.13, 20, false)
			MeshKit.sphere(top, Vector3(0.92, 0.10, -0.47), Vector3(0.055, 0.035, 0.055), m["jam"], Vector3.ZERO, false, 12)
			_top_panel(top, Vector3(-0.62, 0.02, -0.46), Vector2(0.72, 0.27), _c("#FFF3D8"), "PAW & CRUMB", _c("#6A3A22"), 0.13, "butter croissant", _c("#8A5A3A"))
			_front_plaque(body, Vector3(0.0, -0.36, 0.868), "PAW & CRUMB", 0.21, _c("#FFF3D8"), _c("#8A5A3A"), Vector2(1.10, 0.31), "flaky · folded · baked", _c("#FFE2C2"))
			p.add_box_collider(Vector3(2.42, 0.66, 1.64), Vector3(0.0, -0.33, 0.0))
			p.top_size = Vector2(2.42, 1.64)

# ===========================================================================
# 3 · Gummy, Wafer & Candy Buttons
# ===========================================================================

static func _candy_mats() -> Dictionary:
	return {
		"cream": MeshKit.paper("#FFF4E8", {"roughness": 0.86, "specular": 0.24}),
		"pink": MeshKit.paper("#FF8FB0", {"roughness": 0.82, "specular": 0.28}),
		"rose": MeshKit.paper("#E84578", {"roughness": 0.8, "specular": 0.3}),
		"dark": MeshKit.paper("#3A1418", {"roughness": 0.74}),
		"wafer": MeshKit.paper("#EAD0A0", {"roughness": 0.92, "specular": 0.18}),
		"wafer_l": MeshKit.paper("#F9E6BE", {"roughness": 0.9, "specular": 0.2}),
		"wafer_d": MeshKit.paper("#C79E62", {"roughness": 0.92, "specular": 0.18}),
		"filling": MeshKit.paper("#FFF3DC", {"roughness": 0.88}),
		"cookie": MeshKit.paper("#D9A467", {"roughness": 0.9}),
		"cookie_d": MeshKit.paper("#B47C44", {"roughness": 0.9}),
		"icing": MeshKit.glossy("#FFE6EE", {"roughness": 0.34, "specular": 0.5, "clearcoat": 0.35}),
		"icing_p": MeshKit.glossy("#FFB7CF", {"roughness": 0.32, "specular": 0.5, "clearcoat": 0.35}),
		"gum_amber": MeshKit.glossy("#FFB347", {"roughness": 0.16, "transparent": true, "alpha": 0.93, "clearcoat": 0.8}),
		"gum_berry": MeshKit.glossy("#FF5C86", {"roughness": 0.16, "transparent": true, "alpha": 0.92, "clearcoat": 0.8}),
		"gum_lime": MeshKit.glossy("#8FE06A", {"roughness": 0.16, "transparent": true, "alpha": 0.92, "clearcoat": 0.8}),
		"gel": MeshKit.glossy("#FF9E78", {"roughness": 0.14, "transparent": true, "alpha": 0.84, "clearcoat": 0.85}),
		"gel_l": MeshKit.glossy("#FFC6A8", {"roughness": 0.12, "transparent": true, "alpha": 0.62, "clearcoat": 0.9}),
		"sugar": MeshKit.mat("#FFFFFF", {"roughness": 0.5, "specular": 0.6}),
		"belt": MeshKit.glossy("#3F2E58", {"roughness": 0.4, "specular": 0.45}),
		"belt_l": MeshKit.glossy("#6A548C", {"roughness": 0.42, "specular": 0.42}),
		"yellow": MeshKit.paper("#FFD23F", {"roughness": 0.56}),
		"ink": MeshKit.paper("#2A2430", {"roughness": 0.68}),
		"mint": MeshKit.glossy("#6EE7C8", {"roughness": 0.2, "clearcoat": 0.6}),
		"violet": MeshKit.glossy("#B78AF5", {"roughness": 0.2, "clearcoat": 0.6}),
		"orange": MeshKit.glossy("#FF9A4A", {"roughness": 0.2, "clearcoat": 0.6}),
		"red": MeshKit.glossy("#F2505E", {"roughness": 0.2, "clearcoat": 0.6}),
		"blue": MeshKit.glossy("#6FB6F2", {"roughness": 0.2, "clearcoat": 0.6}),
	}

static func _gummy_wafer_buttons(p: TactileProp, variant_id: String) -> void:
	var m := _candy_mats()
	var body := _group(p, "CandyBody")
	match variant_id:
		"wafer-collapse-relay":
			# Crisp 2x3 wafer grid on a cream tray, built as 6 breakable blocks over three
			# column colliders. TactileProp relay: landing cracks the column under the cat
			# (it stays as a sagging island) while the other columns genuinely shatter and
			# tumble off; leaving collapses the last island behind the cat.
			var top := _top_group(p)
			MeshKit.soft_box(body, Vector3(0.0, -0.46, 0.0), Vector3(2.42, 0.26, 1.80), m["rose"], 0.38, Vector3.ZERO, 26, 10)
			MeshKit.soft_box(body, Vector3(0.0, -0.33, 0.0), Vector3(2.34, 0.12, 1.72), m["filling"], 0.4, Vector3.ZERO, 24, 8)
			MeshKit.soft_box(body, Vector3(0.0, -0.26, 0.0), Vector3(2.26, 0.07, 1.64), m["wafer_d"], 0.34, Vector3.ZERO, 24, 8)
			_front_plaque(body, Vector3(0.0, -0.44, 0.925), "PAW & POP", 0.20, _c("#FFF4E8"), _c("#8A3A4A"), Vector2(1.10, 0.30), "crisp wafer relay", _c("#FFE2C8"))
			var chunk_root := _group(p, "WaferDebris")
			chunk_root.position = Vector3.ZERO
			var w_blocks: Array = []
			var w_cracks: Array = []
			var w_holes: Array = []
			for r in 2:
				for c in 3:
					var idx := r * 3 + c
					var bx := -0.76 + 0.76 * float(c)
					var bz := -0.34 + 0.68 * float(r)
					var vary := idx % 3
					var blk := _group(top, "WaferBlock_%d" % idx)
					blk.position = Vector3(bx, 0.0, bz)
					MeshKit.soft_box(blk, Vector3(0.0, -0.105, 0.0), Vector3(0.70, 0.21, 0.55), m["wafer"], 0.32, Vector3.ZERO, 22, 10)
					MeshKit.soft_box(blk, Vector3(0.0, -0.012, 0.0), Vector3(0.62, 0.036, 0.47), m["wafer_l"], 0.42, Vector3.ZERO, 20, 8, false)
					for dy in [-1.0, 1.0]:
						for dx in [-1.0, 1.0]:
							MeshKit.soft_box(blk, Vector3(dx * 0.15, 0.008, dy * 0.115), Vector3(0.115, 0.036, 0.115), m["wafer_d"] if vary != 1 else m["wafer_l"], 0.5, Vector3(0.0, PI * 0.25, 0.0), 10, 5, false)
					var rng := RandomNumberGenerator.new()
					rng.seed = 100 + r * 7 + c
					_crack_strip(blk, _jagged_ray(Vector2(-0.26, 0.10), 0.35 + 0.1 * float(c), 0.46, 4, 0.05, rng), 0.03, m["dark"], 0.03, 0.016, true)
					# hidden collapse cracks revealed when the column fails / sags under the cat
					var ck := _group(blk, "CollapseCracks")
					ck.position = Vector3.ZERO
					ck.visible = false
					for k in 3:
						var ang := 0.4 + 2.1 * float(k) + 0.25 * float(idx % 3)
						_crack_strip(ck, _jagged_ray(Vector2(-0.05 + 0.12 * float(k - 1), 0.04), ang, 0.34 + 0.08 * float(k), 4, 0.075, rng), 0.07, m["dark"], 0.034, 0.018, true)
					_crumbs(blk, 0.28, 0.20, 2, p.landing_index + 91 + idx, ["#EAD0A0", "#C79E62", "#F9E6BE"], 0.018, 0.0, 0.03, 0.05)
					w_blocks.append({"node": blk, "col": c, "row": r, "cx": bx, "cz": bz, "broken": false})
					w_cracks.append(ck)
			# printed label rides on the front-left block so it tumbles with that chunk
			_top_panel(w_blocks[3]["node"], Vector3(0.06, 0.026, 0.0), Vector2(0.62, 0.24), _c("#FFF4E8"), "PAW & POP", _c("#3A1418"), 0.105, "crisp wafer", _c("#8A3A4A"))
			# dark collapse holes (shown when a column breaks) + one collider per column
			var w_bodies: Array = []
			for c2 in 3:
				var hx := -0.76 + 0.76 * float(c2)
				var hole := _group(p, "WaferHole_%d" % c2)
				hole.position = Vector3.ZERO
				hole.visible = false
				MeshKit.soft_box(hole, Vector3(hx, -0.176, 0.0), Vector3(0.72, 0.045, 1.58), m["ink"], 0.42, Vector3.ZERO, 20, 6, false)
				MeshKit.soft_box(hole, Vector3(hx, -0.115, -0.46), Vector3(0.70, 0.13, 0.18), m["wafer_d"], 0.5, Vector3.ZERO, 16, 6, false)
				MeshKit.sphere(hole, Vector3(hx + 0.18, -0.135, 0.42), Vector3(0.12, 0.07, 0.10), m["filling"], Vector3(0.0, 0.5, 0.3), false, 12)
				MeshKit.sphere(hole, Vector3(hx - 0.16, -0.14, 0.10), Vector3(0.10, 0.06, 0.09), m["rose"], Vector3.ZERO, false, 12)
				w_holes.append(hole)
				var cb := p.add_box_collider(Vector3(0.75, 0.58, 1.66), Vector3(hx, -0.29, 0.0), 0, false, {"secondary": true})
				w_bodies.append(cb)
			p.state["wafer_blocks"] = w_blocks
			p.state["wafer_cracks"] = w_cracks
			p.state["wafer_col_bodies"] = w_bodies
			p.state["wafer_col_holes"] = w_holes
			p.state["wafer_col_broken"] = [false, false, false]
			p.state["wafer_chunk_root"] = chunk_root
			p.state["wafer_hits"] = 0
			p.state["wafer_relay"] = {}
			p.state["wafer_done"] = false
			p.top_size = Vector2(2.40, 1.72)
		"candy-button-belt":
			# Conveyor belt with slats, rollers, hazard rails and six oversized glossy candy buttons.
			var top := _top_group(p)
			MeshKit.soft_box(body, Vector3(0.0, -0.50, 0.0), Vector3(2.32, 0.24, 1.66), m["belt"], 0.36, Vector3.ZERO, 24, 10)
			for s in [-1.0, 1.0]:
				MeshKit.cylinder(body, Vector3(1.22 * s, -0.29, 0.0), 0.19, 1.58, m["belt_l"], Vector3(PI * 0.5, 0.0, 0.0), 0.19, 22)
				MeshKit.cylinder(body, Vector3(1.26 * s, -0.29, 0.0), 0.09, 0.10, m["yellow"], Vector3(PI * 0.5, 0.0, 0.0), 0.09, 16)
				MeshKit.soft_box(body, Vector3(1.24 * s, -0.11, 0.0), Vector3(0.10, 0.16, 1.72), m["yellow"], 0.4, Vector3.ZERO, 16, 8)
				for i in 5:
					MeshKit.soft_box(body, Vector3(1.24 * s + 0.056 * s, -0.105, -0.66 + 0.33 * float(i)), Vector3(0.025, 0.17, 0.12), m["ink"], 0.4, Vector3(0.0, 0.0, 0.5 * s), 8, 4, false)
			# belt top + slats
			MeshKit.soft_box(top, Vector3(0.0, -0.085, 0.0), Vector3(2.42, 0.17, 1.58), m["belt"], 0.36, Vector3.ZERO, 26, 10)
			for i in 7:
				MeshKit.soft_box(top, Vector3(-0.96 + 0.32 * float(i), -0.004, 0.0), Vector3(0.07, 0.028, 1.46), m["belt_l"], 0.5, Vector3.ZERO, 12, 5, false)
			var bcols := [m["pink"], m["yellow"], m["mint"], m["orange"], m["violet"], m["red"]]
			var bi := 0
			for r in 2:
				for c in 3:
					var bx := -0.70 + 0.70 * float(c)
					var bz := -0.38 + 0.76 * float(r)
					MeshKit.cylinder(top, Vector3(bx, -0.01, bz), 0.30, 0.05, m["cream"], Vector3.ZERO, 0.30, 24, false)
					MeshKit.sphere(top, Vector3(bx, -0.062, bz), Vector3(0.265, 0.085, 0.265), bcols[bi % bcols.size()], Vector3.ZERO, true, 22)
					MeshKit.sphere(top, Vector3(bx - 0.09, -0.02, bz + 0.09), Vector3(0.05, 0.025, 0.05), m["sugar"], Vector3.ZERO, false, 10)
					bi += 1
			for i in 10:
				MeshKit.sphere(top, Vector3(-0.98 + 0.22 * float(i), -0.002, -0.72 + 0.045 * float(i % 3)), Vector3(0.035, 0.022, 0.035), m["sugar"], Vector3.ZERO, false, 8)
			_front_plaque(body, Vector3(0.0, -0.48, 0.845), "PAW & POP", 0.20, _c("#FFF4E8"), _c("#8A3A4A"), Vector2(1.04, 0.28), "candy button belt", _c("#FFE2C8"))
			MeshKit.label(top, "PAW & POP", Vector3(0.0, 0.024, 0.70), 0.13, _c("#FFF4E8"), Vector3(-PI * 0.5, 0.0, 0.0), 0, _c("#4A2748"), true, true)
			p.add_box_collider(Vector3(2.42, 0.60, 1.62), Vector3(0.0, -0.30, 0.0))
			p.top_size = Vector2(2.42, 1.62)
		"sprinkle-raft":
			# Frosted cookie raft: two wafer planks, icing top, sprinkles and a little wafer sail.
			var top := _top_group(p)
			for s in [-1.0, 1.0]:
				MeshKit.soft_box(body, Vector3(0.58 * s, -0.47, 0.0), Vector3(0.94, 0.30, 1.62), m["cookie"], 0.4, Vector3.ZERO, 24, 10)
				MeshKit.soft_box(body, Vector3(0.58 * s, -0.50, 0.0), Vector3(0.98, 0.07, 1.66), m["filling"], 0.45, Vector3.ZERO, 22, 8, false)
			MeshKit.soft_box(body, Vector3(0.0, -0.24, 0.0), Vector3(2.40, 0.16, 1.70), m["cookie_d"], 0.36, Vector3.ZERO, 26, 8)
			MeshKit.soft_box(top, Vector3(0.0, -0.14, 0.0), Vector3(2.36, 0.28, 1.64), m["icing"], 0.44, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(top, Vector3(0.0, -0.035, 0.02), Vector3(2.10, 0.07, 1.38), m["icing_p"], 0.55, Vector3.ZERO, 24, 8, false)
			# piped icing scallops along the front rim
			for i in 9:
				MeshKit.sphere(top, Vector3(-1.0 + 0.25 * float(i), -0.02, 0.80), Vector3(0.15, 0.10, 0.11), m["icing"], Vector3.ZERO, true, 16)
			# sprinkles
			var rng := RandomNumberGenerator.new()
			rng.seed = 4300 + p.landing_index * 13
			var spcols := ["#FF5C86", "#FFD23F", "#6EE7C8", "#B78AF5", "#6FB6F2", "#FFF4E8"]
			for i in 26:
				var sx := rng.randf_range(-0.98, 0.98)
				var sz := rng.randf_range(-0.64, 0.62)
				var mcol: Material = MeshKit.glossy(spcols[i % spcols.size()], {"roughness": 0.3, "clearcoat": 0.4})
				MeshKit.soft_box(top, Vector3(sx, 0.022, sz), Vector3(0.15, 0.045, 0.052), mcol, 0.5, Vector3(0.0, rng.randf_range(0.0, TAU), rng.randf_range(-0.2, 0.2)), 10, 5, false)
			for i in 3:
				MeshKit.torus(top, Vector3(-0.48 + 0.48 * float(i), 0.0, -0.36 + 0.12 * float(i % 2)), 0.11, 0.17, m["icing"], Vector3(0.0, 0.0, 0.0), false)
			# wafer sail at the back-right (outside the walk collider)
			MeshKit.cylinder(body, Vector3(0.30, 0.28, -0.84), 0.045, 0.86, m["cookie"], Vector3.ZERO, 0.045, 14)
			MeshKit.soft_box(body, Vector3(0.69, 0.38, -0.84), Vector3(0.72, 0.52, 0.07), m["wafer_l"], 0.3, Vector3(0.0, 0.0, -0.06), 18, 8)
			MeshKit.soft_box(body, Vector3(0.69, 0.30, -0.80), Vector3(0.72, 0.14, 0.03), m["rose"], 0.35, Vector3(0.0, 0.0, -0.06), 14, 5, false)
			MeshKit.label(body, "PAW & POP", Vector3(0.69, 0.47, -0.80), 0.13, _c("#6A2A3A"), Vector3(0.0, 0.0, -0.06), 0, _c("#FFF4E8"), true, true)
			MeshKit.paw(body, Vector3(0.69, 0.36, -0.80), 0.25, m["rose"], Vector3(0.0, 0.0, -0.06))
			# cherry + mint leaf at the back-left
			MeshKit.sphere(body, Vector3(-0.92, 0.02, -0.86), Vector3(0.15, 0.15, 0.15), m["red"], Vector3.ZERO, true, 18)
			MeshKit.cylinder(body, Vector3(-0.90, 0.17, -0.86), 0.018, 0.16, m["cookie_d"], Vector3(0.0, 0.0, 0.4), 0.018, 8)
			MeshKit.sphere(body, Vector3(-0.76, 0.10, -0.86), Vector3(0.16, 0.035, 0.09), m["gum_lime"], Vector3(0.0, 0.4, 0.3), false, 12)
			_crumbs(top, 0.90, 0.58, 7, p.landing_index + 99, ["#FFF4E8", "#FFD23F", "#FFB7CF"], 0.012, 0.0, 0.028, 0.05)
			_top_panel(top, Vector3(0.66, 0.024, 0.50), Vector2(0.68, 0.24), _c("#FFF4E8"), "PAW & POP", _c("#3A1418"), 0.11, "sprinkle raft", _c("#8A3A4A"))
			_front_plaque(body, Vector3(0.0, -0.43, 0.905), "PAW & POP", 0.20, _c("#FFF4E8"), _c("#8A3A4A"), Vector2(1.06, 0.29), "vanilla · sprinkles", _c("#FFE2C8"))
			p.add_box_collider(Vector3(2.38, 0.62, 1.54), Vector3(0.0, -0.31, 0.0))
			p.top_size = Vector2(2.38, 1.54)
		_:
			# gummy-bounce-pad: translucent gummy slab with three glossy fruit domes, sugar beads and a gummy bear.
			var top := _top_group(p)
			MeshKit.extrude(body, Vector3(0.0, -0.43, 0.0), _ccw(MeshKit.rounded_rect_points(2.34, 1.76, 0.58, 8)), 0.42, m["gel"], Vector3.ZERO, true)
			MeshKit.extrude(body, Vector3(0.0, -0.20, 0.0), _ccw(MeshKit.rounded_rect_points(2.36, 1.78, 0.60, 8)), 0.10, m["gel_l"], Vector3.ZERO, false)
			MeshKit.extrude(top, Vector3(0.0, -0.09, 0.0), _ccw(MeshKit.rounded_rect_points(2.28, 1.70, 0.54, 8)), 0.18, m["gel_l"], Vector3.ZERO, true)
			# three glossy gummy domes
			var domes := [[-0.70, 0.06, m["gum_amber"], 0.40], [0.02, -0.10, m["gum_berry"], 0.44], [0.72, 0.06, m["gum_lime"], 0.40]]
			for dm in domes:
				var dx: float = dm[0]
				var dz: float = dm[1]
				var dm_mat: Material = dm[2]
				var dr: float = dm[3]
				MeshKit.sphere(top, Vector3(dx, -0.10, dz), Vector3(dr, 0.115, dr * 1.08), dm_mat, Vector3.ZERO, true, 24)
				MeshKit.sphere(top, Vector3(dx - dr * 0.3, 0.0, dz - dr * 0.25), Vector3(dr * 0.24, 0.035, dr * 0.18), m["sugar"], Vector3.ZERO, false, 12)
			# sugar beads around the rim
			for i in 18:
				var a := TAU * float(i) / 18.0 + 0.12
				MeshKit.sphere(top, Vector3(cos(a) * 1.07, -0.015, sin(a) * 0.77), Vector3(0.045, 0.036, 0.045), m["sugar"], Vector3.ZERO, false, 10)
			# tiny gummy bear sitting on the top-left corner
			var bear := _group(top, "GummyBear", Vector3(-0.68, 0.012, 0.48))
			MeshKit.sphere(bear, Vector3(0.0, 0.115, 0.0), Vector3(0.13, 0.14, 0.10), m["gum_amber"], Vector3.ZERO, false, 18)
			MeshKit.sphere(bear, Vector3(0.0, 0.25, 0.0), Vector3(0.105, 0.095, 0.09), m["gum_amber"], Vector3.ZERO, false, 18)
			for sx in [-1.0, 1.0]:
				MeshKit.sphere(bear, Vector3(0.075 * sx, 0.32, 0.0), Vector3(0.045, 0.045, 0.035), m["gum_amber"], Vector3.ZERO, false, 12)
				MeshKit.sphere(bear, Vector3(0.10 * sx, 0.155, 0.06), Vector3(0.045, 0.075, 0.055), m["gum_amber"], Vector3.ZERO, false, 12)
			_top_panel(top, Vector3(0.48, 0.022, 0.56), Vector2(0.66, 0.25), _c("#FFF4E8"), "PAW & POP", _c("#3A1418"), 0.115, "gummy bounce", _c("#8A3A4A"))
			_front_plaque(body, Vector3(0.0, -0.42, 0.905), "PAW & POP", 0.20, _c("#FFF4E8"), _c("#8A3A4A"), Vector2(1.06, 0.29), "sugar fruit gummy", _c("#FFE2C8"))
			p.add_box_collider(Vector3(2.34, 0.62, 1.74), Vector3(0.0, -0.31, 0.0))
			p.top_size = Vector2(2.34, 1.74)

# ===========================================================================
# 4 · Heart Chocolate Box & Cracked Pink Bar
# ===========================================================================

static func _choc_mats() -> Dictionary:
	return {
		"red": MeshKit.glossy("#D81F35", {"roughness": 0.22, "clearcoat": 0.6}),
		"red_d": MeshKit.glossy("#A81228", {"roughness": 0.28, "clearcoat": 0.5}),
		"choc": MeshKit.glossy("#4A2220", {"roughness": 0.16, "clearcoat": 0.7}),
		"milk": MeshKit.glossy("#8A5236", {"roughness": 0.18, "clearcoat": 0.65}),
		"pink_choc": MeshKit.glossy("#FF9BB5", {"roughness": 0.18, "clearcoat": 0.6}),
		"white_choc": MeshKit.glossy("#FFF0D8", {"roughness": 0.2, "clearcoat": 0.55}),
		"foil": MeshKit.mat("#F2C45A", {"roughness": 0.28, "metallic": 0.72, "specular": 0.82}),
		"foil_pink": MeshKit.mat("#FF9AB8", {"roughness": 0.3, "metallic": 0.5, "specular": 0.78}),
		"pink": MeshKit.paper("#F24B7E", {"roughness": 0.62, "specular": 0.38, "rim": 0.14}),
		"pink_l": MeshKit.paper("#FF7DA3", {"roughness": 0.66, "specular": 0.34, "rim": 0.14}),
		"blush": MeshKit.paper("#FFD9E0", {"roughness": 0.72, "specular": 0.3}),
		"dark": MeshKit.paper("#3A1418", {"roughness": 0.86}),
		"cream": MeshKit.paper("#FFF4E8", {"roughness": 0.84, "specular": 0.24}),
	}

static func _choc_heart(parent: Node3D, pos: Vector3, w: float, thick: float, mat: Material, top_y: float) -> void:
	MeshKit.extrude(parent, Vector3(pos.x, top_y - thick * 0.5, pos.z), _heart_xz(w), thick, mat, Vector3.ZERO, true)

static func _heart_chocolate_crack(p: TactileProp, variant_id: String) -> void:
	var m := _choc_mats()
	var body := _group(p, "ChocBody")
	match variant_id:
		"crackable-pink-bar":
			# Hot-pink pillow bar that REALLY breaks: hairline cracks -> wide fissure -> splits into
			# jagged pink chunks that tumble away, revealing a dark hollow shell (TactileProp drives it).
			var top := _top_group(p)
			MeshKit.soft_box(top, Vector3(0.0, -0.31, 0.0), Vector3(2.30, 0.58, 1.62), m["pink"], 0.55, Vector3.ZERO, 28, 14)
			MeshKit.soft_box(top, Vector3(0.0, -0.07, 0.0), Vector3(2.12, 0.14, 1.44), m["pink_l"], 0.6, Vector3.ZERO, 28, 12)
			for s in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(1.06 * s, -0.32, 0.0), Vector3(0.30, 0.46, 1.48), m["pink"], 0.62, Vector3.ZERO, 20, 10)
			# heart cut-outs with cream filling
			for hs in [[0.60, 0.26, 0.62], [-0.64, 0.30, 0.40]]:
				var hx: float = hs[0]
				var hz: float = hs[1]
				var hw: float = hs[2]
				MeshKit.extrude(top, Vector3(hx, 0.008, hz), _heart_xz(hw), 0.026, m["dark"], Vector3.ZERO, false)
				MeshKit.extrude(top, Vector3(hx, 0.018, hz), _heart_xz(hw * 0.74), 0.028, m["blush"], Vector3.ZERO, false)
				MeshKit.extrude(top, Vector3(hx, 0.032, hz), _heart_xz(hw * 0.4), 0.03, m["red"], Vector3.ZERO, false)
			# crack groups: stage 1 hairline rays, stage 2 wider + longer
			var g1 := _group(top, "CrackStage1")
			var g2 := _group(top, "CrackStage2")
			g1.position = Vector3.ZERO
			g2.position = Vector3.ZERO
			var rng := RandomNumberGenerator.new()
			rng.seed = 7301 + p.landing_index * 11
			var angles := [0.18, 1.15, 2.05, 3.32, 4.20, 5.45]
			for k in angles.size():
				var ang: float = angles[k] + rng.randf_range(-0.12, 0.12)
				_crack_strip(g1, _jagged_ray(Vector2(0.0, 0.02), ang, 0.56 + 0.14 * float(k % 3), 5, 0.085, rng), 0.036, m["dark"], 0.011, 0.02, true)
				_crack_strip(g2, _jagged_ray(Vector2(0.0, 0.02), ang, 0.92 + 0.12 * float(k % 2), 6, 0.12, rng), 0.095, m["dark"], 0.011, 0.022, true)
			for k in 3:
				var ang2 := 0.72 + 1.05 * float(k)
				_crack_strip(g2, _jagged_ray(Vector2(0.0, 0.02), ang2, 0.52, 4, 0.09, rng), 0.06, m["dark"], 0.012, 0.02, true)
			g1.visible = false
			g2.visible = false
			p.state["crack_groups"] = [{"node": g1, "stage": 1}, {"node": g2, "stage": 2}]
			# little pink chips at the edges
			_crumbs(top, 0.86, 0.56, 8, p.landing_index + 103, ["#F24B7E", "#FF7DA3", "#FFD9E0"], 0.012, 0.0, 0.03, 0.055)
			_front_plaque(top, Vector3(0.0, -0.23, 0.845), "PAW & POP", 0.20, _c("#FFF4E8"), _c("#A81228"), Vector2(0.92, 0.26), "snap & share", _c("#FFD9E0"))
			p.state["intact_node"] = top
			# ---- break pieces: two torn halves + five shards (hidden until collapse) ----
			var chunk_root := _group(p, "BreakChunks")
			chunk_root.position = Vector3.ZERO
			chunk_root.visible = false
			p.state["chunk_root"] = chunk_root
			var break_chunks: Array = []
			var left_poly := PackedVector2Array([
				Vector2(-1.13, -0.80), Vector2(-1.16, -0.34), Vector2(-1.14, 0.12), Vector2(-1.12, 0.62),
				Vector2(-1.06, 0.80), Vector2(0.04, 0.80), Vector2(-0.10, 0.60), Vector2(0.08, 0.40),
				Vector2(-0.08, 0.20), Vector2(0.11, 0.03), Vector2(-0.06, -0.20), Vector2(0.09, -0.42),
				Vector2(-0.09, -0.62), Vector2(0.02, -0.80)])
			for side in [-1.0, 1.0]:
				var poly := PackedVector2Array()
				if side < 0.0:
					poly = left_poly
				else:
					for i in range(left_poly.size() - 1, -1, -1):
						poly.append(Vector2(-left_poly[i].x, left_poly[i].y))
				poly = _ccw(poly)
				var half := _group(chunk_root, "Half_L" if side < 0.0 else "Half_R")
				MeshKit.extrude(half, Vector3(0.0, -0.30, 0.0), poly, 0.54, m["pink"], Vector3.ZERO, true)
				var top_poly := PackedVector2Array()
				for q in poly:
					top_poly.append(Vector2(q.x * 0.94 + side * 0.035, q.y * 0.94))
				MeshKit.extrude(half, Vector3(0.0, -0.076, 0.0), _ccw(top_poly), 0.13, m["pink_l"], Vector3.ZERO, true)
				# heart cut-outs ride on their half
				var hx := 0.60 if side > 0.0 else -0.64
				var hz := 0.26 if side > 0.0 else 0.30
				var hw := 0.62 if side > 0.0 else 0.40
				MeshKit.extrude(half, Vector3(hx, 0.008, hz), _heart_xz(hw), 0.026, m["dark"], Vector3.ZERO, false)
				MeshKit.extrude(half, Vector3(hx, 0.018, hz), _heart_xz(hw * 0.74), 0.028, m["blush"], Vector3.ZERO, false)
				MeshKit.extrude(half, Vector3(hx, 0.032, hz), _heart_xz(hw * 0.4), 0.03, m["red"], Vector3.ZERO, false)
				# torn inner edge: dark crumbly facets + crumbs
				for k in 6:
					var zz := -0.66 + 0.264 * float(k)
					var xo := (0.06 if k % 2 == 0 else -0.08)
					MeshKit.soft_box(half, Vector3(xo, 0.002, zz), Vector3(0.13, 0.055, 0.20), m["red_d"], 0.55, Vector3(0.0, 0.2 * float(k), 0.1), 10, 5, false)
					if k % 2 == 0:
						MeshKit.sphere(half, Vector3(xo - 0.06 * side, 0.03, zz + 0.08), Vector3(0.07, 0.05, 0.06), m["blush"], Vector3.ZERO, false, 10)
				break_chunks.append({"node": half, "vel": Vector3(-1.10 * side, 0.58, 0.22 * side), "spin": Vector3(0.42 * side, -0.35 * side, -1.05 * side), "delay": 0.0 if side < 0.0 else 0.035, "dur": 1.15, "fall": 3.2})
			var shard_specs := [
				[Vector3(-0.22, 0.035, 0.46), Vector3(-1.25, 1.15, 0.85), Vector3(2.6, 1.2, -3.1), 0.0],
				[Vector3(0.36, 0.04, -0.46), Vector3(0.95, 1.35, -0.75), Vector3(-2.2, 1.8, 2.8), 0.03],
				[Vector3(0.60, 0.035, 0.18), Vector3(0.75, 1.05, 1.15), Vector3(1.9, -1.4, 3.3), 0.06],
				[Vector3(-0.56, 0.035, -0.22), Vector3(-0.85, 1.25, -0.65), Vector3(-2.5, 0.9, -2.4), 0.09],
				[Vector3(0.02, 0.04, 0.06), Vector3(0.18, 1.55, 0.55), Vector3(2.9, 2.1, 2.2), 0.0],
			]
			for si in shard_specs.size():
				var sp: Array = shard_specs[si]
				var sh := _group(chunk_root, "Shard_%d" % si)
				var spts := _ccw(MeshKit.star_points(5, 0.15 + 0.035 * float(si % 3), 0.07, 0.28))
				MeshKit.extrude(sh, sp[0], spts, 0.10, m["pink_l"] if si % 2 == 0 else m["pink"], Vector3.ZERO, true)
				MeshKit.extrude(sh, Vector3(sp[0].x, sp[0].y - 0.055, sp[0].z), _ccw(MeshKit.star_points(5, 0.10 + 0.02 * float(si % 2), 0.05, 0.2)), 0.04, m["red_d"], Vector3.ZERO, false)
				break_chunks.append({"node": sh, "vel": sp[1], "spin": sp[2], "delay": sp[3], "dur": 0.95, "fall": 3.0})
			p.state["break_chunks"] = break_chunks
			# ---- hollow shell revealed when the halves fall away ----
			var hollow := _group(p, "BreakHollow")
			hollow.position = Vector3.ZERO
			hollow.visible = false
			MeshKit.soft_box(hollow, Vector3(0.0, -0.30, 0.0), Vector3(2.10, 0.46, 1.42), m["red_d"], 0.42, Vector3.ZERO, 24, 10)
			MeshKit.soft_box(hollow, Vector3(0.0, -0.135, 0.0), Vector3(1.92, 0.12, 1.26), m["dark"], 0.4, Vector3.ZERO, 24, 8)
			for i in 9:
				var a := TAU * float(i) / 9.0 + 0.2
				MeshKit.soft_box(hollow, Vector3(cos(a) * 0.86, -0.075, sin(a) * 0.58), Vector3(0.26, 0.10, 0.16), m["pink"] if i % 2 == 0 else m["blush"], 0.55, Vector3(0.0, -a, 0.3 + 0.2 * float(i % 3)), 12, 6, false)
			MeshKit.sphere(hollow, Vector3(-0.36, -0.10, 0.10), Vector3(0.26, 0.13, 0.22), m["blush"], Vector3.ZERO, false, 16)
			MeshKit.sphere(hollow, Vector3(0.34, -0.11, -0.08), Vector3(0.30, 0.12, 0.24), m["pink_l"], Vector3.ZERO, false, 16)
			p.state["break_hollow"] = hollow
			p.add_box_collider(Vector3(2.30, 0.56, 1.62), Vector3(0.0, -0.28, 0.0))
			p.top_size = Vector2(2.30, 1.62)
		"heart-box-landing-pad":
			# Heart-shaped red-rim box with satin floor, glossy heart chocolates and gold foil trim.
			var top := _top_group(p)
			MeshKit.extrude(body, Vector3(0.0, -0.36, 0.0), _heart_xz(2.40), 0.50, m["red"], Vector3.ZERO, true)
			MeshKit.extrude(body, Vector3(0.0, -0.58, 0.0), _heart_xz(2.44), 0.10, m["foil"], Vector3.ZERO, false)
			# foil ruffles at the base corners
			for i in 9:
				var a := lerpf(-0.85, 0.85, float(i) / 8.0)
				MeshKit.sphere(body, Vector3(sin(a) * 1.12, -0.58, 0.20 + cos(a) * 0.90), Vector3(0.16, 0.10, 0.13), m["foil"] if i % 2 == 0 else m["foil_pink"], Vector3(0.0, a, 0.2), true, 14)
			# raised red rim, gold trim ring, satin floor (top at y = 0)
			MeshKit.extrude(top, Vector3(0.0, -0.03, 0.0), _heart_xz(2.36), 0.15, m["red"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.005, 0.0), _heart_xz(2.15), 0.03, m["foil"], Vector3.ZERO, false)
			MeshKit.extrude(top, Vector3(0.0, -0.05, 0.0), _heart_xz(2.04), 0.10, m["blush"], Vector3.ZERO, true)
			var candy := _group(top, "Candies")
			p.state["candy_node"] = candy
			# ring of glossy heart chocolates around the front/side lobes
			var ch_cols := [m["choc"], m["milk"], m["pink_choc"], m["white_choc"], m["choc"], m["milk"], m["pink_choc"], m["white_choc"]]
			var spots := [[-0.70, 0.42], [-0.36, 0.64], [0.0, 0.72], [0.36, 0.64], [0.70, 0.42], [-0.64, -0.10], [0.64, -0.10]]
			for i in spots.size():
				if i == 1:
					continue  # replaced by the two-half snap heart below
				var sp: Array = spots[i]
				var hx: float = sp[0]
				var hz: float = sp[1]
				_choc_heart(candy, Vector3(hx, 0.0, hz), 0.36, 0.10, ch_cols[i], 0.115)
				MeshKit.soft_box(candy, Vector3(hx + 0.02, 0.125, hz), Vector3(0.17, 0.026, 0.045), m["white_choc"] if i % 2 == 0 else m["pink_choc"], 0.5, Vector3(0.0, 0.6 * float(i), 0.0), 10, 5, false)
			# centre medallion heart (walk centre)
			_choc_heart(candy, Vector3(0.0, 0.0, 0.10), 0.78, 0.14, m["pink_choc"], 0.145)
			_choc_heart(candy, Vector3(0.0, 0.0, 0.10), 0.50, 0.05, m["white_choc"], 0.185)
			MeshKit.sphere(candy, Vector3(0.0, 0.205, 0.10), Vector3(0.09, 0.05, 0.09), m["red"], Vector3.ZERO, true, 14)
			# milk-chocolate heart at the front-left rim: two halves that SNAP apart and tumble off
			var snap := _group(top, "SnapHeart")
			snap.position = Vector3(-0.36, 0.065, 0.64)
			var snap_halves: Array = []
			for sgn in [-1.0, 1.0]:
				var half := _group(snap, "SnapHalf_L" if sgn < 0.0 else "SnapHalf_R")
				MeshKit.extrude(half, Vector3.ZERO, _heart_half_xz(0.42, sgn), 0.10, m["milk"], Vector3.ZERO, true)
				MeshKit.soft_box(half, Vector3(0.10 * sgn, 0.056, 0.05), Vector3(0.13, 0.024, 0.05), m["white_choc"], 0.5, Vector3.ZERO, 10, 4, false)
				MeshKit.sphere(half, Vector3(-0.02 * sgn, 0.055, -0.13), Vector3(0.035, 0.02, 0.035), m["pink_choc"], Vector3.ZERO, false, 10)
				snap_halves.append({"node": half, "broken": false, "vel": Vector3(0.66 * sgn, 0.52, 0.44), "spin": Vector3(0.95, 0.45 * sgn, 2.0 * sgn)})
			p.state["snap_chunks"] = snap_halves
			# printed belly band + label on the satin
			_top_panel(top, Vector3(0.0, 0.02, -0.50), Vector2(0.88, 0.30), _c("#FFF4E8"), "PAW & COCOA", _c("#3A1418"), 0.135, "hearts · 4 OZ", _c("#8A3A4A"))
			MeshKit.label(top, "SALTED", Vector3(0.0, 0.03, -0.72), 0.11, _c("#FFF4E8"), Vector3(-PI * 0.5, 0.0, 0.0), 0, _c("#A81228"), true, true)
			_front_plaque(body, Vector3(0.0, -0.34, 1.045), "PAW & COCOA", 0.20, _c("#FFF4E8"), _c("#A81228"), Vector2(1.04, 0.28), "heart box · 4 OZ", _c("#FFD9E0"))
			_crumbs(top, 0.56, 0.36, 6, p.landing_index + 107, ["#FFD9E0", "#FFF0D8", "#F2C45A"], 0.018, 0.05, 0.028, 0.048)
			p.add_cylinder_collider(0.72, 0.62, Vector3(0.0, -0.31, -0.28))
			p.add_cylinder_collider(0.60, 0.62, Vector3(-0.56, -0.31, 0.42), 0, {"secondary": true})
			p.add_cylinder_collider(0.60, 0.62, Vector3(0.56, -0.31, 0.42), 0, {"secondary": true})
			p.add_cylinder_collider(0.42, 0.62, Vector3(0.0, -0.31, -0.68), 0, {"secondary": true})
			p.top_size = Vector2(2.35, 2.12)
		"chocolate-bonbon-stair":
			# Giant glossy chocolate bonbon with two foil-wrapped step truffles at the front corners.
			var top := _top_group(p)
			var candy := _group(top, "Bonbons")
			p.state["candy_node"] = candy
			MeshKit.cylinder(body, Vector3(0.0, -0.80, -0.02), 1.10, 0.12, m["foil"], Vector3.ZERO, 1.10, 30)
			MeshKit.cylinder(body, Vector3(0.0, -0.90, -0.02), 0.98, 0.12, m["choc"], Vector3.ZERO, 0.98, 28)
			for i in 12:
				var a := TAU * float(i) / 12.0
				MeshKit.sphere(body, Vector3(cos(a) * 1.0, -0.74, -0.02 + sin(a) * 1.0), Vector3(0.14, 0.16, 0.11), m["foil"] if i % 2 == 0 else m["foil_pink"], Vector3(0.0, -a, 0.0), true, 12)
			# main bonbon body + cap
			MeshKit.cylinder(candy, Vector3(0.0, -0.43, -0.08), 0.95, 0.62, m["choc"], Vector3.ZERO, 0.95, 32)
			for i in 14:
				var a2 := TAU * float(i) / 14.0
				MeshKit.soft_box(candy, Vector3(cos(a2) * 0.94, -0.46, -0.08 + sin(a2) * 0.94), Vector3(0.13, 0.46, 0.15), m["milk"], 0.6, Vector3(0.0, -a2, 0.0), 14, 6, false)
			# step truffles (left top -0.22, right top -0.36)
			MeshKit.cylinder(candy, Vector3(-0.94, -0.39, 0.60), 0.35, 0.34, m["milk"], Vector3.ZERO, 0.35, 24)
			MeshKit.cylinder(candy, Vector3(0.94, -0.47, 0.60), 0.35, 0.22, m["choc"], Vector3.ZERO, 0.35, 24)
			MeshKit.torus(candy, Vector3(-0.94, -0.32, 0.60), 0.30, 0.38, m["foil"], Vector3.ZERO, false)
			MeshKit.torus(candy, Vector3(0.94, -0.46, 0.60), 0.30, 0.38, m["foil_pink"], Vector3.ZERO, false)
			# top caps + heart drizzle + sprinkles (the squashable top group)
			MeshKit.cylinder(top, Vector3(0.0, -0.03, -0.08), 0.90, 0.07, m["choc"], Vector3.ZERO, 0.90, 32)
			_choc_heart(top, Vector3(0.0, 0.0, -0.08), 0.56, 0.04, m["pink_choc"], 0.035)
			_choc_heart(top, Vector3(0.0, 0.0, -0.08), 0.34, 0.03, m["white_choc"], 0.062)
			for i in 7:
				var a3 := TAU * float(i) / 7.0 + 0.3
				MeshKit.soft_box(top, Vector3(cos(a3) * 0.60, 0.016, -0.08 + sin(a3) * 0.60), Vector3(0.12, 0.03, 0.045), m["foil"], 0.5, Vector3(0.0, -a3, 0.0), 10, 4, false)
			MeshKit.cylinder(top, Vector3(-0.94, -0.25, 0.60), 0.33, 0.06, m["choc"], Vector3.ZERO, 0.33, 22)
			MeshKit.cylinder(top, Vector3(0.94, -0.38, 0.60), 0.33, 0.05, m["milk"], Vector3.ZERO, 0.33, 22)
			MeshKit.sphere(top, Vector3(-0.94, -0.20, 0.60), Vector3(0.08, 0.05, 0.08), m["pink_choc"], Vector3.ZERO, false, 12)
			MeshKit.sphere(top, Vector3(0.94, -0.33, 0.60), Vector3(0.08, 0.05, 0.08), m["foil"], Vector3.ZERO, false, 12)
			# printed paper band around the main bonbon front
			MeshKit.soft_box(body, Vector3(0.0, -0.47, 0.86), Vector3(0.96, 0.26, 0.10), m["cream"], 0.4, Vector3(0.0, 0.0, 0.0), 22, 8, false)
			MeshKit.label(body, "PAW & COCOA", Vector3(0.0, -0.43, 0.925), 0.17, _c("#3A1418"), Vector3.ZERO, 0, _c("#FFF4E8"), true, true)
			MeshKit.label(body, "assorted · 4 OZ", Vector3(0.0, -0.545, 0.925), 0.085, _c("#8A3A4A"), Vector3.ZERO, 0, _c("#FFF4E8"), false, true)
			_crumbs(top, 0.62, 0.5, 7, p.landing_index + 109, ["#8A5236", "#4A2220", "#FFD9E0"], 0.03, -0.08, 0.028, 0.05)
			p.add_cylinder_collider(0.95, 0.82, Vector3(0.0, -0.41, -0.08))
			p.add_cylinder_collider(0.34, 0.34, Vector3(-0.94, -0.39, 0.60), 0, {"secondary": true})
			p.add_cylinder_collider(0.34, 0.22, Vector3(0.94, -0.47, 0.60), 0, {"secondary": true})
			p.top_size = Vector2(2.60, 2.00)
		_:
			# foil-tray: gold/rose crimped foil tray filled with twelve heart chocolates.
			var top := _top_group(p)
			MeshKit.extrude(body, Vector3(0.0, -0.34, 0.0), _ccw(MeshKit.rounded_rect_points(2.50, 1.82, 0.50, 8)), 0.46, m["foil"], Vector3.ZERO, true)
			MeshKit.extrude(body, Vector3(0.0, -0.50, 0.0), _ccw(MeshKit.rounded_rect_points(2.56, 1.88, 0.52, 8)), 0.10, m["foil_pink"], Vector3.ZERO, false)
			# crimped foil ruffles around the rim
			for i in 6:
				var fx := -1.0 + 0.40 * float(i)
				for sz in [-1.0, 1.0]:
					MeshKit.sphere(body, Vector3(fx, -0.035, 0.90 * sz), Vector3(0.17, 0.09, 0.10), m["foil"] if i % 2 == 0 else m["foil_pink"], Vector3(0.0, 0.0, 0.25 * (1.0 if i % 2 == 0 else -1.0)), true, 12)
			for i in 4:
				var fz := -0.55 + 0.37 * float(i)
				for sx in [-1.0, 1.0]:
					MeshKit.sphere(body, Vector3(1.24 * sx, -0.035, fz), Vector3(0.10, 0.09, 0.16), m["foil_pink"] if i % 2 == 0 else m["foil"], Vector3(0.0, 0.0, 0.2 * sx), true, 12)
			# rose-gold rim + satin floor (top at y = 0)
			MeshKit.extrude(top, Vector3(0.0, -0.055, 0.0), _ccw(MeshKit.rounded_rect_points(2.46, 1.78, 0.46, 8)), 0.13, m["foil"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.06, 0.0), _ccw(MeshKit.rounded_rect_points(2.22, 1.54, 0.34, 8)), 0.14, m["blush"], Vector3.ZERO, true)
			var candy := _group(top, "Candies")
			p.state["candy_node"] = candy
			var hcols := [m["choc"], m["milk"], m["pink_choc"], m["white_choc"]]
			var hi := 0
			for r in 3:
				for c in 4:
					var hx := -0.72 + 0.48 * float(c)
					var hz := -0.46 + 0.44 * float(r)
					_choc_heart(candy, Vector3(hx, 0.0, hz), 0.34, 0.07, hcols[hi % 4], 0.075)
					if hi % 2 == 0:
						MeshKit.soft_box(candy, Vector3(hx + 0.01, 0.082, hz), Vector3(0.16, 0.024, 0.04), m["white_choc"] if hi % 4 == 0 else m["pink_choc"], 0.5, Vector3(0.0, 0.7 * float(hi), 0.0), 10, 4, false)
					else:
						MeshKit.sphere(candy, Vector3(hx, 0.075, hz + 0.12), Vector3(0.055, 0.03, 0.055), m["foil"], Vector3.ZERO, false, 10)
					hi += 1
			# gold foil star + crumb sparkles
			_star_glint(top, Vector3(-1.02, 0.012, 0.70), 0.14, m["foil"])
			_star_glint(top, Vector3(1.02, 0.012, -0.68), 0.10, m["foil_pink"])
			_top_panel(top, Vector3(0.0, 0.02, 0.65), Vector2(0.80, 0.24), _c("#FFF4E8"), "PAW & COCOA", _c("#3A1418"), 0.115, "hearts · 4 OZ", _c("#8A3A4A"))
			_front_plaque(body, Vector3(0.0, -0.28, 0.925), "PAW & COCOA", 0.20, _c("#FFF4E8"), _c("#A81228"), Vector2(1.02, 0.28), "foil tray · hearts", _c("#FFD9E0"))
			p.add_box_collider(Vector3(2.36, 0.54, 1.66), Vector3(0.0, -0.27, 0.0))
			p.top_size = Vector2(2.36, 1.66)

# ===========================================================================
# 5 · Playable Piano — real white keys that depress, raised navy black keys
# ===========================================================================

static func _piano_mats() -> Dictionary:
	return {
		"navy": MeshKit.glossy("#16256B", {"roughness": 0.24, "clearcoat": 0.55, "specular": 0.6}),
		"navy_d": MeshKit.painted_wood("#0E1B4E", {"roughness": 0.44, "specular": 0.4}),
		"navy_l": MeshKit.glossy("#2A3FA5", {"roughness": 0.2, "clearcoat": 0.6}),
		"white": MeshKit.glossy("#FFFDF6", {"roughness": 0.22, "specular": 0.55, "clearcoat": 0.45, "clearcoat_roughness": 0.2}),
		"ivory": MeshKit.glossy("#FFF8E8", {"roughness": 0.28, "specular": 0.5}),
		"brass": MeshKit.mat("#F0CE7A", {"roughness": 0.26, "metallic": 0.75, "specular": 0.85}),
		"cream": MeshKit.paper("#FFF3DC", {"roughness": 0.82}),
		"dark": MeshKit.paper("#0B1438", {"roughness": 0.7}),
		"mint": MeshKit.mat("#35FF74", {"roughness": 0.3, "emission": Color("#35FF74"), "emission_energy": 1.2}),
		"ink": Color("#101C4A"),
	}

static func _piano_white_key(parent: Node3D, idx: int, cx: float, cz: float, w: float, depth: float, letter: String, m: Dictionary) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "Key_%02d" % idx
	parent.add_child(pivot)
	pivot.position = Vector3(cx, 0.0, cz)
	var wk := w - 0.022
	MeshKit.soft_box(pivot, Vector3(0.0, -0.11, 0.0), Vector3(wk, 0.20, depth), m["white"], 0.26, Vector3.ZERO, 22, 10)
	MeshKit.soft_box(pivot, Vector3(0.0, -0.028, 0.0), Vector3(wk - 0.05, 0.056, depth - 0.10), m["ivory"], 0.36, Vector3.ZERO, 20, 8, false)
	MeshKit.soft_box(pivot, Vector3(0.0, -0.075, depth * 0.5 - 0.04), Vector3(wk - 0.01, 0.15, 0.13), m["white"], 0.56, Vector3.ZERO, 16, 8, false)
	MeshKit.label(pivot, letter, Vector3(0.0, 0.012, depth * 0.5 - 0.28), 0.22, m["ink"], Vector3(-PI * 0.5, 0.0, 0.0), 0, Color("#FFFDF6"), true, true)
	MeshKit.label(pivot, letter, Vector3(0.0, -0.085, depth * 0.5 + 0.012), 0.16, m["ink"], Vector3.ZERO, 0, Color("#FFFDF6"), true, true)
	return pivot

static func _piano_black_key(parent: Node3D, cx: float, cz: float, w: float, depth: float, m: Dictionary, top_y: float = 0.125, inlay: bool = false) -> void:
	MeshKit.soft_box(parent, Vector3(cx, top_y * 0.5 - 0.02, cz), Vector3(w, top_y + 0.04, depth), m["navy"], 0.3, Vector3.ZERO, 20, 10)
	MeshKit.soft_box(parent, Vector3(cx, top_y - 0.01, cz), Vector3(w - 0.05, 0.04, depth - 0.07), m["navy_l"], 0.36, Vector3.ZERO, 18, 8, false)
	if inlay:
		MeshKit.soft_box(parent, Vector3(cx, top_y + 0.012, cz), Vector3(w * 0.3, 0.02, depth * 0.55), m["mint"], 0.4, Vector3.ZERO, 12, 5, false)

static func _piano_case(body: Node3D, key_span: float, kz0: float, kz1: float, m: Dictionary, opts: Dictionary = {}) -> void:
	var cz := (kz0 + kz1) * 0.5
	var depth := kz1 - kz0
	var bed_depth := depth + 0.60
	var bed_cz := cz - 0.10
	MeshKit.soft_box(body, Vector3(0.0, -0.115, cz), Vector3(key_span + 0.08, 0.11, depth + 0.06), m["dark"], 0.3, Vector3.ZERO, 24, 8, false)
	MeshKit.soft_box(body, Vector3(0.0, -0.36, bed_cz), Vector3(key_span + 0.46, 0.44, bed_depth), m["navy_d"], 0.36, Vector3.ZERO, 28, 12)
	MeshKit.soft_box(body, Vector3(0.0, -0.25, kz1 + 0.07), Vector3(key_span + 0.46, 0.30, 0.18), m["navy"], 0.36, Vector3.ZERO, 24, 10)
	MeshKit.soft_box(body, Vector3(0.0, -0.75, bed_cz), Vector3(key_span + 0.30, 0.34, bed_depth - 0.16), m["navy_d"], 0.4, Vector3.ZERO, 26, 10)
	for s in [-1.0, 1.0]:
		MeshKit.soft_box(body, Vector3((key_span * 0.5 + 0.08) * s, -0.96, kz1 - 0.14), Vector3(0.20, 0.24, 0.22), m["navy_d"], 0.36, Vector3.ZERO, 16, 8)
		MeshKit.sphere(body, Vector3((key_span * 0.5 + 0.08) * s, -1.075, kz1 - 0.14), Vector3(0.09, 0.06, 0.09), m["brass"], Vector3.ZERO, false, 14)
	for s2 in [-1.0, 1.0]:
		MeshKit.soft_box(body, Vector3((key_span * 0.5 + 0.15) * s2, -0.20, cz - 0.12), Vector3(0.22, 0.54, depth + 0.56), m["navy"], 0.4, Vector3.ZERO, 22, 10)
		MeshKit.soft_box(body, Vector3((key_span * 0.5 + 0.15) * s2, 0.07, cz + 0.02), Vector3(0.24, 0.05, depth + 0.10), m["brass"], 0.42, Vector3.ZERO, 16, 6, false)
	var with_back: bool = bool(opts.get("back", true))
	if with_back:
		MeshKit.soft_box(body, Vector3(0.0, -0.30, kz0 - 0.26), Vector3(key_span + 0.44, 0.56, 0.44), m["navy"], 0.38, Vector3.ZERO, 26, 10)
	if bool(opts.get("fallboard", true)):
		MeshKit.soft_box(body, Vector3(0.0, 0.22, kz0 - 0.50), Vector3(key_span + 0.34, 0.50, 0.16), m["navy"], 0.34, Vector3.ZERO, 26, 10)
		MeshKit.soft_box(body, Vector3(0.0, 0.485, kz0 - 0.50), Vector3(key_span + 0.36, 0.05, 0.20), m["brass"], 0.42, Vector3.ZERO, 18, 8, false)
		MeshKit.paw(body, Vector3(0.0, 0.28, kz0 - 0.41), 0.36, m["brass"], Vector3(PI * 0.5, 0.0, 0.0))
		for s3 in [-1.0, 1.0]:
			MeshKit.cylinder(body, Vector3((key_span * 0.5 + 0.04) * s3, 0.27, kz0 - 0.41), 0.05, 0.07, m["brass"], Vector3(PI * 0.5, 0.0, 0.0), 0.05, 14)

static func _playable_piano(p: TactileProp, variant_id: String) -> void:
	var m := _piano_mats()
	var body := _group(p, "PianoBody")
	var keys_root := _group(p, "Keys")
	var keys: Array = []
	var n := 7
	var span := 2.24
	var depth := 1.42
	var kz0 := -0.37
	var kz1 := kz0 + depth
	var variant_sub := "one octave bridge"
	var title_cols := [m["choc"] if false else Color("#FFF3DC")]
	var letter_sets := {
		"one-octave-bridge": ["C", "D", "E", "F", "G", "A", "B"],
		"two-octave-climb": ["C", "D", "E", "F", "G", "A", "B", "C"],
		"black-key-crossing": ["C", "D", "E", "F", "G", "A"],
		"turnaround-pad": ["C", "D", "E", "F", "G", "A", "B"],
	}
	if not letter_sets.has(variant_id):
		variant_id = "one-octave-bridge"
	var letters: Array = letter_sets[variant_id]
	n = letters.size()
	if variant_id == "two-octave-climb":
		span = 2.56
		variant_sub = "two octave climb"
	elif variant_id == "black-key-crossing":
		span = 2.00
		variant_sub = "black key crossing"
	elif variant_id == "turnaround-pad":
		span = 2.24
		variant_sub = "turnaround pad"
	var key_span: float = span
	p.state["key_count"] = n
	p.state["key_x0"] = -key_span * 0.5
	p.state["key_x1"] = key_span * 0.5
	var step := span / float(n)
	for i in n:
		var cx := -span * 0.5 + step * (float(i) + 0.5)
		var piv := _piano_white_key(keys_root, i, cx, kz0 + depth * 0.5, step, depth, str(letters[i]), m)
		keys.append({"node": piv, "base_y": 0.0, "pressed": false})
	p.state["keys"] = keys
	var blk_cz := kz0 - 0.24
	if variant_id == "turnaround-pad":
		# padded piano-bench turnaround landing behind the keys, with a tufted ring medallion
		var pad := _group(p, "TurnPad")
		MeshKit.soft_box(pad, Vector3(0.0, -0.10, kz0 - 0.28), Vector3(key_span + 0.10, 0.20, 0.46), m["cream"], 0.45, Vector3.ZERO, 26, 10)
		MeshKit.soft_box(pad, Vector3(0.0, -0.012, kz0 - 0.28), Vector3(key_span - 0.10, 0.05, 0.34), m["ivory"], 0.6, Vector3.ZERO, 24, 8, false)
		MeshKit.torus(pad, Vector3(0.0, 0.008, kz0 - 0.28), 0.10, 0.14, m["brass"], Vector3.ZERO, false)
		for tx in [-0.82, -0.42, 0.42, 0.82]:
			MeshKit.sphere(pad, Vector3(tx, 0.012, kz0 - 0.28), Vector3(0.045, 0.03, 0.045), m["brass"], Vector3.ZERO, false, 12)
		MeshKit.label(pad, "TURN", Vector3(0.0, 0.018, kz0 - 0.28), 0.17, m["ink"], Vector3(-PI * 0.5, 0.0, 0.0), 0, Color("#FFF3DC"), true, true)
		MeshKit.arc(pad, Vector3(0.0, 0.02, kz0 - 0.28), 0.20, 0.26, 0.03, m["brass"], 0.5, 2.6, 18, Vector3(-PI * 0.5, 0.0, 0.0), false)
		# bare back rail + fallboard behind the pad
		MeshKit.soft_box(body, Vector3(0.0, -0.30, kz0 - 0.53), Vector3(key_span + 0.44, 0.60, 0.18), m["navy"], 0.38, Vector3.ZERO, 26, 10)
		MeshKit.soft_box(body, Vector3(0.0, 0.22, kz0 - 0.68), Vector3(key_span + 0.34, 0.56, 0.16), m["navy"], 0.34, Vector3.ZERO, 26, 10)
		MeshKit.soft_box(body, Vector3(0.0, 0.51, kz0 - 0.68), Vector3(key_span + 0.36, 0.05, 0.20), m["brass"], 0.42, Vector3.ZERO, 18, 8, false)
		MeshKit.paw(body, Vector3(0.0, 0.27, kz0 - 0.59), 0.36, m["brass"], Vector3(PI * 0.5, 0.0, 0.0))
		MeshKit.soft_box(body, Vector3(0.0, -0.52, kz0 - 0.28), Vector3(key_span + 0.46, 0.38, 0.62), m["navy_d"], 0.4, Vector3.ZERO, 24, 10)
		# front apron, legs and plinth shared by all pianos
		_piano_case(body, key_span, kz0, kz1, m, {"back": false, "fallboard": false})
		_front_plaque(body, Vector3(0.0, -0.25, kz1 + 0.18), "PAW & NOTE", 0.17, _c("#FFF3DC"), _c("#22327F"), Vector2(0.94, 0.25), variant_sub, _c("#C9D4FF"))
		# Deck is centred on the route target with generous back clearance; the visual
		# keys extend further forward than the walkable pad.
		p.add_box_collider(Vector3(key_span + 0.10, 0.40, 1.34), Vector3(0.0, -0.20, 0.0))
		p.top_size = Vector2(key_span + 0.10, 1.34)
	else:
		_piano_case(body, key_span, kz0, kz1, m)
		_front_plaque(body, Vector3(0.0, -0.25, kz1 + 0.18), "PAW & NOTE", 0.17, _c("#FFF3DC"), _c("#22327F"), Vector2(0.94, 0.25), variant_sub, _c("#C9D4FF"))
		# black keys: 5 in the classic piano pattern, all behind the walk lane
		var pairs := [[0, 1], [1, 2], [3, 4], [4, 5], [5, 6]]
		if variant_id == "black-key-crossing":
			pairs = [[0, 1], [1, 2], [2, 3], [3, 4], [4, 5]]
		for pr in pairs:
			var i0: int = pr[0]
			var i1: int = pr[1]
			var bx := -span * 0.5 + step * (float(i0) + 1.0)
			var bw := 0.18 if variant_id != "black-key-crossing" else 0.24
			var bd := 0.40 if variant_id == "black-key-crossing" else 0.36
			_piano_black_key(body, bx, blk_cz, bw, bd, m, 0.125, variant_id == "black-key-crossing")
		if variant_id == "black-key-crossing":
			MeshKit.soft_box(body, Vector3(0.0, 0.022, kz0 - 0.075), Vector3(key_span - 0.10, 0.035, 0.075), m["mint"], 0.4, Vector3.ZERO, 18, 6, false)
			for s4 in [-1.0, 1.0]:
				MeshKit.soft_box(body, Vector3((key_span * 0.5 + 0.04) * s4, 0.05, kz0 - 0.25), Vector3(0.10, 0.16, 0.50), m["brass"], 0.42, Vector3.ZERO, 16, 8)
		if variant_id == "two-octave-climb":
			# a raised second mini tier + tall lid so the prop reads as a climb
			MeshKit.soft_box(body, Vector3(0.0, 0.62, kz0 - 0.56), Vector3(key_span + 0.36, 0.14, 0.30), m["navy"], 0.34, Vector3.ZERO, 26, 8)
			for i in 8:
				MeshKit.soft_box(body, Vector3(-1.08 + 0.31 * float(i), 0.72, kz0 - 0.54), Vector3(0.25, 0.09, 0.19), m["ivory"], 0.26, Vector3.ZERO, 16, 6)
			for i in 5:
				MeshKit.soft_box(body, Vector3(-0.77 + 0.385 * float(i), 0.78, kz0 - 0.60), Vector3(0.15, 0.09, 0.11), m["navy_l"], 0.3, Vector3.ZERO, 12, 5)
			MeshKit.soft_box(body, Vector3(0.0, 0.96, kz0 - 0.66), Vector3(key_span + 0.32, 0.52, 0.10), m["navy"], 0.36, Vector3.ZERO, 26, 10)
			MeshKit.soft_box(body, Vector3(0.0, 1.23, kz0 - 0.66), Vector3(key_span + 0.34, 0.05, 0.14), m["brass"], 0.42, Vector3.ZERO, 18, 6, false)
			MeshKit.label(body, "PAW & NOTE", Vector3(0.0, 0.98, kz0 - 0.595), 0.21, _c("#FFF3DC"), Vector3.ZERO, 0, _c("#22327F"), true, true)
		# Centred deck: the cat lands on the middle of the piano, not near a back rim.
		p.add_box_collider(Vector3(key_span + 0.10, 0.40, 1.34), Vector3(0.0, -0.20, 0.0))
		p.top_size = Vector2(key_span + 0.10, 1.34)

# ===========================================================================
# 6 · Giant Computer Keyboard — chunky PBT keycaps, beveled case, letter legends
# ===========================================================================

static func _kb_palette(p: TactileProp) -> Dictionary:
	match p.theme_id:
		"piano-loft":
			return {"case": Color("#16256B"), "case2": Color("#0E1B52"), "deck": Color("#253A8E"), "trim": Color("#9FF0D8"), "accent": Color("#35FF74"), "legend_dark": Color("#16256B"), "legend_light": Color("#FFF6E4"), "keys": [Color("#FF7A8A"), Color("#FFF4E0"), Color("#9FF0D8"), Color("#FFD66B"), Color("#8FB8FF"), Color("#FF9AB5")]}
		"honey-keyboard":
			return {"case": Color("#6B3A16"), "case2": Color("#4F2712"), "deck": Color("#8A4E1E"), "trim": Color("#FFE08A"), "accent": Color("#F8EF3F"), "legend_dark": Color("#4F2712"), "legend_light": Color("#FFF0C4"), "keys": [Color("#FFD66B"), Color("#FFF0C4"), Color("#F2A43C"), Color("#FFE9A8"), Color("#E3A22E"), Color("#FFD66B")]}
		_:
			return {"case": Color("#FFF0D8"), "case2": Color("#E8C9A0"), "deck": Color("#F6DFC0"), "trim": Color("#DD4B36"), "accent": Color("#3B73D6"), "legend_dark": Color("#3A2218"), "legend_light": Color("#FFF8EC"), "keys": [Color("#DD4B36"), Color("#FFD35C"), Color("#6FBF45"), Color("#3B73D6"), Color("#FF9AB5"), Color("#7B4FC9")]}

static func _kb_icon(parent: Node3D, icon: String, pos: Vector3, mat: Material) -> void:
	match icon:
		"space":
			MeshKit.soft_box(parent, Vector3(pos.x, pos.y + 0.018, pos.z), Vector3(0.44, 0.032, 0.075), mat, 0.5, Vector3.ZERO, 16, 6, false)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(parent, Vector3(pos.x + 0.15 * sx, pos.y + 0.018, pos.z + 0.055), Vector3(0.06, 0.032, 0.07), mat, 0.5, Vector3.ZERO, 10, 4, false)
		"enter":
			MeshKit.soft_box(parent, Vector3(pos.x + 0.08, pos.y + 0.018, pos.z + 0.0), Vector3(0.06, 0.032, 0.24), mat, 0.5, Vector3.ZERO, 10, 4, false)
			MeshKit.soft_box(parent, Vector3(pos.x - 0.01, pos.y + 0.018, pos.z - 0.10), Vector3(0.26, 0.032, 0.06), mat, 0.5, Vector3.ZERO, 10, 4, false)
			_arrow_mesh(parent, Vector3(pos.x - 0.14, pos.y, pos.z - 0.02), "left", 0.20, mat, 0.032)
		"left":
			_arrow_mesh(parent, Vector3(pos.x, pos.y, pos.z), "left", 0.36, mat, 0.034)
		"right":
			_arrow_mesh(parent, Vector3(pos.x, pos.y, pos.z), "right", 0.36, mat, 0.034)
		"up":
			_arrow_mesh(parent, Vector3(pos.x, pos.y, pos.z), "up", 0.36, mat, 0.034)
		"down":
			_arrow_mesh(parent, Vector3(pos.x, pos.y, pos.z), "down", 0.36, mat, 0.034)

static func _kb_m(pal: Dictionary, key: String) -> Material:
	if key == "case" or key == "case2":
		return MeshKit.painted_wood(pal[key], {"roughness": 0.4, "specular": 0.42})
	if key == "case2":
		return MeshKit.paper(pal[key], {"roughness": 0.6})
	return MeshKit.glossy(pal[key], {"roughness": 0.3, "specular": 0.5, "clearcoat": 0.3})

static func _kb_cm(col: Color) -> Material:
	return MeshKit.glossy(col, {"roughness": 0.3, "specular": 0.52, "clearcoat": 0.3})

static func _kb_keycap(keys_root: Node3D, idx: int, cx: float, cz: float, w: float, d: float, col: Color, legend: String, legend_col: Color, icon: String) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "Key_%02d" % idx
	keys_root.add_child(pivot)
	pivot.position = Vector3(cx, 0.0, cz)
	var m_body := MeshKit.glossy(col.lerp(Color("#FFFFFF"), 0.05), {"roughness": 0.24, "specular": 0.6, "clearcoat": 0.4})
	var m_skirt := MeshKit.paper(col.darkened(0.26), {"roughness": 0.55, "specular": 0.35})
	var m_dish := MeshKit.glossy(col.lerp(Color("#FFF6E6"), 0.34), {"roughness": 0.3, "specular": 0.55})
	# dark base skirt, beveled cap body, recessed top dish (all tops sit at local y = 0)
	MeshKit.soft_box(pivot, Vector3(0.0, -0.25, 0.0), Vector3(w, 0.16, d), m_skirt, 0.28, Vector3.ZERO, 22, 10)
	MeshKit.soft_box(pivot, Vector3(0.0, -0.10, 0.0), Vector3(w - 0.025, 0.20, d - 0.025), m_body, 0.24, Vector3.ZERO, 24, 12)
	MeshKit.soft_box(pivot, Vector3(0.0, -0.022, 0.0), Vector3(w - 0.12, 0.044, d - 0.14), m_dish, 0.5, Vector3.ZERO, 22, 8, false)
	var m_leg := MeshKit.mat(legend_col, {"roughness": 0.42, "specular": 0.4})
	if icon == "":
		MeshKit.label(pivot, legend, Vector3(0.0, 0.012, d * 0.08), 0.27, legend_col, Vector3(-PI * 0.5, 0.0, 0.0), 0, legend_col.lerp(Color("#FFFFFF"), 0.25), true, true)
	else:
		_kb_icon(pivot, icon, Vector3(0.0, 0.0, d * 0.02), m_leg)
		MeshKit.label(pivot, legend, Vector3(0.0, 0.012, d * 0.31), 0.125, legend_col, Vector3(-PI * 0.5, 0.0, 0.0), 0, legend_col.lerp(Color("#FFFFFF"), 0.25), true, true)
	MeshKit.label(pivot, legend, Vector3(0.0, -0.085, d * 0.5 + 0.004), 0.115, legend_col, Vector3.ZERO, 0, legend_col.lerp(Color("#FFFFFF"), 0.25), true, true)
	# small bright front-edge LED notch
	MeshKit.soft_box(pivot, Vector3(0.0, -0.235, d * 0.5 + 0.004), Vector3(w * 0.3, 0.028, 0.028), m_leg, 0.5, Vector3.ZERO, 10, 4, false)
	return pivot

static func _kb_case(body: Node3D, w_total: float, d_total: float, cz: float, pal: Dictionary, sub: String) -> void:
	var front_z := cz + d_total * 0.5
	MeshKit.soft_box(body, Vector3(0.0, -0.56, cz), Vector3(w_total, 0.50, d_total), _kb_m(pal, "case"), 0.34, Vector3.ZERO, 28, 12)
	MeshKit.soft_box(body, Vector3(0.0, -0.315, cz), Vector3(w_total - 0.14, 0.06, d_total - 0.14), _kb_m(pal, "deck"), 0.42, Vector3.ZERO, 26, 8, false)
	MeshKit.soft_box(body, Vector3(0.0, -0.305, front_z - 0.035), Vector3(w_total - 0.20, 0.09, 0.15), _kb_m(pal, "trim"), 0.44, Vector3.ZERO, 22, 8)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MeshKit.sphere(body, Vector3((w_total * 0.5 - 0.22) * sx, -0.82, cz + (d_total * 0.5 - 0.20) * sz), Vector3(0.11, 0.07, 0.11), MeshKit.paper("#2A2438", {"roughness": 0.8}), Vector3.ZERO, false, 12)
	# status LEDs
	for i in 3:
		MeshKit.sphere(body, Vector3(w_total * 0.5 - 0.32 - 0.12 * float(i), -0.505, front_z + 0.012), Vector3(0.028, 0.028, 0.018), MeshKit.mat(pal["accent"], {"emission": pal["accent"], "emission_energy": 1.6, "roughness": 0.3}) if i == 0 else MeshKit.paper("#2A2438", {"roughness": 0.6}), Vector3.ZERO, false, 10)
	_front_plaque(body, Vector3(0.0, -0.56, front_z + 0.038), "PAW & KEY", 0.19, pal["legend_light"], pal["case2"], Vector2(1.06, 0.27), sub, pal["trim"])

static func _giant_keyboard(p: TactileProp, variant_id: String) -> void:
	var pal := _kb_palette(p)
	var body := _group(p, "KeyboardBody")
	var keys_root := _group(p, "Keys")
	var keys: Array = []
	var span := 2.30
	var depth := 1.40
	var cz := 0.04
	var w_total := 2.64
	var d_total := 1.80
	var sub := "letter key bridge"
	var entries: Array = [["A", "", 0], ["S", "", 1], ["D", "", 2], ["F", "", 3], ["G", "", 4]]
	if variant_id == "full-keyboard-bed":
		entries = [["A", "", 0], ["S", "", 1], ["D", "", 2], ["F", "", 3], ["G", "", 4], ["H", "", 5]]
		span = 2.44
		depth = 1.50
		cz = 0.06
		w_total = 2.78
		d_total = 1.96
		sub = "full keyboard bed"
	elif variant_id == "spacebar-enter-step":
		entries = [["SPACE", "space", 1], ["ENTER", "enter", 3], ["A", "", 0], ["S", "", 2]]
		span = 2.44
		depth = 1.50
		cz = 0.04
		w_total = 2.76
		d_total = 1.94
		sub = "spacebar & enter step"
	elif variant_id == "arrow-key-stairs":
		entries = [["LEFT", "left", 0], ["UP", "up", 1], ["DOWN", "down", 2], ["RIGHT", "right", 3]]
		span = 2.24
		depth = 1.42
		cz = 0.02
		w_total = 2.60
		d_total = 1.86
		sub = "arrow key stairs"
	else:
		variant_id = "letter-key-bridge"
	_kb_case(body, w_total, d_total, cz, pal, sub)
	var n := entries.size()
	var step := span / float(n)
	var kw := step - 0.034
	for i in n:
		var e: Array = entries[i]
		var col: Color = pal["keys"][int(e[2]) % pal["keys"].size()]
		var leg_col: Color = pal["legend_dark"] if col.get_luminance() > 0.62 else pal["legend_light"]
		var cx := -span * 0.5 + step * (float(i) + 0.5)
		var piv := _kb_keycap(keys_root, i, cx, cz, kw, depth, col, str(e[0]), leg_col, str(e[1]))
		keys.append({"node": piv, "base_y": 0.0, "pressed": false})
	p.state["keys"] = keys
	p.state["key_count"] = n
	p.state["key_x0"] = -span * 0.5
	p.state["key_x1"] = span * 0.5
	# variant-specific case dressing (all outside the walk collider)
	if variant_id == "letter-key-bridge":
		# little bridge arch on the front apron + mint/ accent feet
		MeshKit.arc(body, Vector3(0.0, -0.80, cz + d_total * 0.5 + 0.04), 0.34, 0.46, 0.10, _kb_m(pal, "trim"), 0.0, PI, 22)
		for sx in [-1.0, 1.0]:
			MeshKit.soft_box(body, Vector3((span * 0.5 + 0.02) * sx, -0.16, cz + 0.35), Vector3(0.10, 0.26, 0.60), _kb_m(pal, "trim"), 0.45, Vector3.ZERO, 16, 8)
	elif variant_id == "full-keyboard-bed":
		# function row + numpad cluster on the back deck
		for i in 8:
			var fx := -1.06 + 0.29 * float(i)
			MeshKit.soft_box(body, Vector3(fx, -0.235, -0.84), Vector3(0.22, 0.10, 0.17), _kb_cm(pal["keys"][(i + 3) % pal["keys"].size()]), 0.3, Vector3.ZERO, 16, 6)
		for r in 3:
			for c in 3:
				MeshKit.soft_box(body, Vector3(0.86 + 0.20 * float(c), -0.235 - 0.0, -0.70 - 0.19 * float(r)), Vector3(0.15, 0.10, 0.15), _kb_cm(pal["keys"][(r * 3 + c) % pal["keys"].size()]), 0.3, Vector3.ZERO, 14, 6)
		MeshKit.soft_box(body, Vector3(0.0, -0.26, cz + d_total * 0.5 - 0.01), Vector3(w_total - 0.34, 0.14, 0.20), _kb_m(pal, "trim"), 0.6, Vector3.ZERO, 22, 8)
	elif variant_id == "spacebar-enter-step":
		# raised step blocks on both sides + arrow cluster at the back
		for sx in [-1.0, 1.0]:
			MeshKit.soft_box(body, Vector3((w_total * 0.5 + 0.05) * sx, -0.42, cz + 0.22), Vector3(0.28, 0.34, 0.90), _kb_m(pal, "case2"), 0.38, Vector3.ZERO, 18, 8)
			MeshKit.soft_box(body, Vector3((w_total * 0.5 + 0.05) * sx, -0.22, cz - 0.26), Vector3(0.22, 0.20, 0.42), _kb_m(pal, "deck"), 0.38, Vector3.ZERO, 16, 8)
		for i in 4:
			_kb_icon(body, ["left", "up", "down", "right"][i], Vector3(-0.42 + 0.28 * float(i), -0.225, -0.88), MeshKit.mat(pal["trim"], {"roughness": 0.45}))
			MeshKit.soft_box(body, Vector3(-0.42 + 0.28 * float(i), -0.265, -0.88), Vector3(0.21, 0.08, 0.16), _kb_m(pal, "case2"), 0.32, Vector3.ZERO, 12, 5)
	elif variant_id == "arrow-key-stairs":
		# four stair risers climbing behind the arrow keys
		for i in 4:
			var st_h := 0.18 + 0.14 * float(i)
			MeshKit.soft_box(body, Vector3(-0.84 + 0.56 * float(i), -0.24 + st_h * 0.5, -0.86), Vector3(0.52, st_h, 0.24), _kb_cm(pal["keys"][i % pal["keys"].size()]), 0.3, Vector3.ZERO, 18, 8)
			MeshKit.soft_box(body, Vector3(-0.84 + 0.56 * float(i), -0.24 + st_h + 0.015, -0.86), Vector3(0.42, 0.035, 0.18), _kb_m(pal, "trim"), 0.4, Vector3.ZERO, 14, 5, false)
		MeshKit.label(body, "PAW & KEY", Vector3(0.0, -0.09, -0.73), 0.13, pal["legend_light"], Vector3(0.0, 0.0, 0.0), 0, pal["case2"], true, true)
	p.add_box_collider(Vector3(span, 0.34, depth), Vector3(0.0, -0.17, cz))
	p.top_size = Vector2(span, depth)

# ===========================================================================
# 7 · Kiwi Cup & Slice — green flesh, pale core, seed ring, fuzzy brown skin
# ===========================================================================

static func _kiwi_mats() -> Dictionary:
	return {
		"flesh": MeshKit.mat("#86C94E", {"roughness": 0.42, "specular": 0.5, "rim": 0.28, "rim_tint": 0.5}),
		"flesh_l": MeshKit.mat("#B7E37A", {"roughness": 0.4, "specular": 0.5}),
		"flesh_d": MeshKit.mat("#5FA63A", {"roughness": 0.5, "specular": 0.4}),
		"core": MeshKit.mat("#F6F4D8", {"roughness": 0.6, "specular": 0.32}),
		"core_s": MeshKit.mat("#E4E4B8", {"roughness": 0.65}),
		"seed": MeshKit.glossy("#2E2A20", {"roughness": 0.3}),
		"skin": MeshKit.paper("#9A6B3A", {"roughness": 0.94, "specular": 0.16}),
		"skin_l": MeshKit.paper("#B98A55", {"roughness": 0.92, "specular": 0.18}),
		"skin_d": MeshKit.paper("#7A4E27", {"roughness": 0.94}),
		"glass": MeshKit.glossy("#DDF3EE", {"roughness": 0.08, "transparent": true, "alpha": 0.32, "clearcoat": 0.9}),
		"glass_l": MeshKit.glossy("#FFFFFF", {"roughness": 0.06, "transparent": true, "alpha": 0.42, "clearcoat": 0.9}),
		"cream": MeshKit.paper("#FFF7E3", {"roughness": 0.84}),
		"dark": MeshKit.paper("#3E3648", {"roughness": 0.74}),
		"teal": MeshKit.glossy("#3FB7A8", {"roughness": 0.26}),
		"leaf": MeshKit.paper("#5DAA3C", {"roughness": 0.6}),
		"wood": MeshKit.painted_wood("#D9B07A", {"roughness": 0.55, "specular": 0.36}),
	}

static func _kiwi_face(parent: Node3D, center: Vector3, r: float, m: Dictionary, ring_r: float, top_y: float, seed_n: int) -> void:
	for i in 8:
		var a := TAU * float(i) / 8.0 + 0.22
		MeshKit.soft_box(parent, center + Vector3(cos(a) * r * 0.36, top_y - 0.014, sin(a) * r * 0.36), Vector3(r * 0.62, 0.024, r * 0.16), m["core"], 0.6, Vector3(0.0, -a, 0.0), 12, 4, false)
	for i in 12:
		var a2 := TAU * float(i) / 12.0 + 0.1
		MeshKit.soft_box(parent, center + Vector3(cos(a2) * r * 0.76, top_y - 0.012, sin(a2) * r * 0.76), Vector3(r * 0.22, 0.018, r * 0.05), m["flesh_d"] if i % 2 == 0 else m["flesh_l"], 0.6, Vector3(0.0, -a2, 0.0), 10, 4, false)
	MeshKit.cylinder(parent, center + Vector3(0.0, top_y - 0.032, 0.0), r * 0.26, 0.06, m["core"], Vector3.ZERO, r * 0.26, 24, false)
	MeshKit.cylinder(parent, center + Vector3(0.0, top_y - 0.006, 0.0), r * 0.14, 0.03, m["core_s"], Vector3.ZERO, r * 0.14, 20, false)
	for i in seed_n:
		var a3 := TAU * float(i) / float(seed_n) + 0.07
		var rr := r * ring_r * (0.94 + 0.12 * float(i % 2))
		MeshKit.soft_box(parent, center + Vector3(cos(a3) * rr, top_y - 0.004, sin(a3) * rr), Vector3(r * 0.14, 0.03, r * 0.075), m["seed"], 0.55, Vector3(0.0, -a3, 0.0), 10, 4, false)

static func _kiwi_fuzz(parent: Node3D, rx: float, rz: float, y: float, count: int, m: Dictionary) -> void:
	for i in count:
		var a := TAU * float(i) / float(count) + 0.1
		MeshKit.soft_box(parent, Vector3(cos(a) * rx, y, sin(a) * rz), Vector3(0.11, 0.04, 0.04), m["skin_l"] if i % 2 == 0 else m["skin_d"], 0.6, Vector3(0.0, -a + PI * 0.5, 0.0), 8, 4, false)

static func _kiwi_cup(p: TactileProp, variant_id: String) -> void:
	var m := _kiwi_mats()
	var body := _group(p, "KiwiBody")
	var top := _top_group(p)
	match variant_id:
		"kiwi-wedge-ramp":
			# D-shaped kiwi wedge: green flesh deck, fuzzy skin rim, front ramp + back flag.
			MeshKit.extrude(body, Vector3(0.0, -0.19, -0.04), _ccw(MeshKit.rounded_rect_points(2.46, 1.56, 0.52, 8)), 0.26, m["skin"], Vector3.ZERO, true)
			MeshKit.soft_box(body, Vector3(0.0, -0.45, -0.04), Vector3(2.26, 0.40, 1.34), m["skin_d"], 0.42, Vector3.ZERO, 24, 10)
			MeshKit.soft_box(body, Vector3(0.0, -0.36, 0.98), Vector3(1.42, 0.15, 0.60), m["flesh_l"], 0.44, Vector3(0.52, 0.0, 0.0), 20, 10)
			MeshKit.soft_box(body, Vector3(0.0, -0.31, 0.98), Vector3(1.46, 0.16, 0.16), m["skin_l"], 0.5, Vector3(0.52, 0.0, 0.0), 18, 8, false)
			MeshKit.extrude(top, Vector3(0.0, -0.065, -0.04), _ccw(MeshKit.rounded_rect_points(2.48, 1.58, 0.54, 8)), 0.11, m["skin_l"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.065, -0.04), _ccw(MeshKit.rounded_rect_points(2.24, 1.34, 0.42, 8)), 0.12, m["flesh"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.026, -0.04), _ccw(MeshKit.rounded_rect_points(2.04, 1.14, 0.34, 8)), 0.05, m["flesh_l"], Vector3.ZERO, false)
			_kiwi_face(top, Vector3(0.0, 0.0, 0.04), 0.62, m, 0.62, 0.0, 16)
			_kiwi_fuzz(body, 1.22, 0.78, -0.16, 16, m)
			# small leaning kiwi slice + flag at the back edge
			MeshKit.cylinder(body, Vector3(0.84, 0.10, -0.80), 0.30, 0.08, m["skin"], Vector3(1.25, 0.0, 0.0), 0.30, 24)
			MeshKit.cylinder(body, Vector3(0.84, 0.105, -0.795), 0.245, 0.09, m["flesh_l"], Vector3(1.25, 0.0, 0.0), 0.245, 24)
			for i in 6:
				var a4 := TAU * float(i) / 6.0 + 0.2
				MeshKit.sphere(body, Vector3(0.84 + cos(a4) * 0.15, 0.16 + sin(a4) * 0.02, -0.80 + sin(a4) * 0.10), Vector3(0.028, 0.018, 0.04), m["seed"], Vector3.ZERO, false, 8)
			MeshKit.cylinder(body, Vector3(-0.84, 0.20, -0.80), 0.022, 0.52, m["wood"], Vector3.ZERO, 0.022, 8)
			MeshKit.soft_box(body, Vector3(-0.62, 0.40, -0.80), Vector3(0.40, 0.24, 0.035), m["cream"], 0.42, Vector3.ZERO, 16, 6, false)
			MeshKit.label(body, "PAW & PULP", Vector3(-0.62, 0.41, -0.775), 0.085, _c("#3E3648"), Vector3.ZERO, 0, _c("#FFF7E3"), true, true)
			_top_panel(top, Vector3(-0.42, 0.022, 0.50), Vector2(0.62, 0.21), _c("#FFF7E3"), "PAW & PULP", _c("#3E3648"), 0.12, "kiwi wedge", _c("#6A8A3A"))
			p.add_box_collider(Vector3(2.36, 0.62, 1.52), Vector3(0.0, -0.31, -0.04))
			p.top_size = Vector2(2.36, 1.52)
		"kiwi-slice-raft":
			# Three thick kiwi slices on a wooden serving board, glistening with juice drops.
			MeshKit.extrude(body, Vector3(0.0, -0.28, 0.0), _ccw(MeshKit.rounded_rect_points(2.74, 1.66, 0.42, 8)), 0.22, m["wood"], Vector3.ZERO, true)
			MeshKit.soft_box(body, Vector3(0.0, -0.50, 0.0), Vector3(2.56, 0.30, 1.46), m["skin_d"], 0.42, Vector3.ZERO, 24, 10)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(body, Vector3(0.98 * sx, -0.72, 0.0), Vector3(0.24, 0.16, 1.10), m["wood"], 0.44, Vector3.ZERO, 16, 8)
			# centre slice (top 0) + two side slices (top -0.02)
			var slices := [[0.0, 0.06, 0.62, 0.0], [-0.84, 0.0, 0.55, -0.02], [0.84, 0.0, 0.55, -0.02]]
			for sl in slices:
				var sx2: float = sl[0]
				var sz2: float = sl[1]
				var sr: float = sl[2]
				var stp: float = sl[3]
				MeshKit.cylinder(top, Vector3(sx2, stp - 0.25, sz2), sr, 0.46, m["skin"], Vector3.ZERO, sr, 30)
				MeshKit.cylinder(top, Vector3(sx2, stp - 0.075, sz2), sr - 0.045, 0.07, m["flesh"], Vector3.ZERO, sr - 0.045, 30, false)
				MeshKit.cylinder(top, Vector3(sx2, stp - 0.03, sz2), sr - 0.11, 0.06, m["flesh_l"], Vector3.ZERO, sr - 0.11, 30, false)
				MeshKit.torus(top, Vector3(sx2, stp - 0.03, sz2), sr - 0.10, sr + 0.005, m["skin_l"], Vector3.ZERO, false)
				_kiwi_face(top, Vector3(sx2, 0.0, sz2), sr * 0.86, m, 0.64, stp, 12)
			for i in 4:
				MeshKit.sphere(top, Vector3(-0.66 + 0.44 * float(i), 0.02, 0.66 - 0.06 * float(i % 2)), Vector3(0.075, 0.055, 0.075), m["glass_l"], Vector3.ZERO, false, 12)
			MeshKit.sphere(body, Vector3(-0.98, -0.12, -0.62), Vector3(0.15, 0.035, 0.09), m["leaf"], Vector3(0.0, 0.4, 0.2), false, 12)
			_front_plaque(body, Vector3(0.0, -0.30, 0.865), "PAW & PULP", 0.19, _c("#FFF7E3"), _c("#5D7A2E"), Vector2(1.04, 0.27), "kiwi slice raft", _c("#FFF0C4"))
			_top_panel(top, Vector3(0.0, 0.022, -0.62), Vector2(0.72, 0.22), _c("#FFF7E3"), "PAW & PULP", _c("#3E3648"), 0.12, "three slices · fresh", _c("#6A8A3A"))
			p.add_cylinder_collider(0.62, 0.52, Vector3(0.0, -0.26, 0.06))
			p.add_cylinder_collider(0.55, 0.48, Vector3(-0.84, -0.26, 0.0), 0, {"secondary": true})
			p.add_cylinder_collider(0.55, 0.48, Vector3(0.84, -0.26, 0.0), 0, {"secondary": true})
			p.top_size = Vector2(2.78, 1.62)
		"kiwi-skin-step":
			# Big fuzzy-skin step block with flesh landing inset, tufts and a kiwi slice step at the front.
			MeshKit.soft_box(body, Vector3(0.0, -0.40, 0.0), Vector3(2.30, 0.76, 1.74), m["skin"], 0.42, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(body, Vector3(0.0, -0.80, 0.0), Vector3(2.20, 0.14, 1.64), m["cream"], 0.42, Vector3.ZERO, 24, 8)
			MeshKit.extrude(top, Vector3(0.0, -0.08, 0.0), _ccw(MeshKit.rounded_rect_points(2.34, 1.80, 0.52, 8)), 0.14, m["skin_l"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.07, 0.0), _ccw(MeshKit.rounded_rect_points(2.06, 1.52, 0.42, 8)), 0.14, m["flesh"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.026, 0.0), _ccw(MeshKit.rounded_rect_points(1.88, 1.34, 0.36, 8)), 0.052, m["flesh_l"], Vector3.ZERO, false)
			_kiwi_face(top, Vector3(0.0, 0.0, 0.0), 0.60, m, 0.62, 0.0, 14)
			_kiwi_fuzz(top, 1.10, 0.84, 0.006, 22, m)
			_kiwi_fuzz(body, 1.16, 0.88, -0.30, 16, m)
			# front slice step (secondary collider top -0.24)
			MeshKit.cylinder(body, Vector3(0.72, -0.43, 1.00), 0.42, 0.38, m["skin"], Vector3.ZERO, 0.42, 28)
			MeshKit.cylinder(body, Vector3(0.72, -0.270, 1.00), 0.37, 0.07, m["flesh_l"], Vector3.ZERO, 0.37, 28, false)
			for i in 7:
				var a5 := TAU * float(i) / 7.0 + 0.2
				MeshKit.soft_box(body, Vector3(0.72 + cos(a5) * 0.25, -0.232, 1.00 + sin(a5) * 0.25), Vector3(0.075, 0.03, 0.042), m["seed"], 0.55, Vector3(0.0, -a5, 0.0), 8, 4, false)
			MeshKit.cylinder(body, Vector3(0.72, -0.228, 1.00), 0.09, 0.04, m["core"], Vector3.ZERO, 0.09, 16, false)
			_top_panel(top, Vector3(-0.50, 0.022, 0.52), Vector2(0.62, 0.21), _c("#FFF7E3"), "PAW & PULP", _c("#3E3648"), 0.12, "kiwi skin step", _c("#6A8A3A"))
			_front_plaque(body, Vector3(0.0, -0.40, 0.905), "PAW & PULP", 0.20, _c("#FFF7E3"), _c("#5D7A2E"), Vector2(1.04, 0.28), "fuzzy · skin · fresh", _c("#FFF0C4"))
			p.add_box_collider(Vector3(2.32, 0.62, 1.54), Vector3(0.0, -0.31, 0.0))
			p.add_cylinder_collider(0.40, 0.36, Vector3(0.72, -0.42, 1.00), 0, {"secondary": true})
			p.top_size = Vector2(2.36, 1.90)
		_:
			# kiwi-cup: giant halved kiwi (flesh top at 0) perched in a clear glass tumbler.
			MeshKit.cylinder(body, Vector3(0.0, -0.80, 0.0), 0.90, 0.40, m["cream"], Vector3.ZERO, 0.98, 30)
			MeshKit.cylinder(body, Vector3(0.0, -0.80, 0.0), 0.94, 0.44, m["glass"], Vector3.ZERO, 1.00, 34)
			MeshKit.torus(body, Vector3(0.0, -0.585, 0.0), 0.93, 1.02, m["glass_l"], Vector3.ZERO, false)
			for hx in [-0.62, 0.55]:
				MeshKit.soft_box(body, Vector3(hx, -0.79, 0.72), Vector3(0.10, 0.30, 0.04), m["glass_l"], 0.5, Vector3(0.0, 0.4 * signf(hx), 0.0), 10, 4, false)
			# fuzzy skin barrel + rim (top at -0.01 so the green flesh disc at y=0 stays visible)
			MeshKit.cylinder(body, Vector3(0.0, -0.31, 0.0), 1.04, 0.60, m["skin"], Vector3.ZERO, 1.04, 36)
			_kiwi_fuzz(body, 1.05, 1.05, -0.14, 20, m)
			_kiwi_fuzz(body, 1.04, 1.04, -0.42, 16, m)
			MeshKit.torus(top, Vector3(0.0, -0.005, 0.0), 0.93, 1.05, m["skin_l"], Vector3.ZERO, true)
			MeshKit.cylinder(body, Vector3(0.0, -0.06, 0.0), 0.97, 0.08, m["flesh"], Vector3.ZERO, 0.97, 34)
			MeshKit.cylinder(top, Vector3(0.0, -0.0225, 0.0), 0.90, 0.045, m["flesh_l"], Vector3.ZERO, 0.90, 34, false)
			_kiwi_face(top, Vector3(0.0, 0.0, 0.0), 0.78, m, 0.62, 0.0, 20)
			# printed cup band
			MeshKit.soft_box(body, Vector3(0.0, -0.80, 0.965), Vector3(0.96, 0.25, 0.05), m["cream"], 0.4, Vector3.ZERO, 20, 8, false)
			MeshKit.label(body, "PAW & PULP", Vector3(0.0, -0.76, 0.996), 0.17, _c("#3E3648"), Vector3.ZERO, 0, _c("#FFF7E3"), true, true)
			MeshKit.label(body, "kiwi · glass", Vector3(0.0, -0.87, 0.996), 0.085, _c("#6A8A3A"), Vector3.ZERO, 0, _c("#FFF7E3"), false, true)
			_top_panel(top, Vector3(0.0, 0.022, 0.62), Vector2(0.66, 0.22), _c("#FFF7E3"), "PAW & PULP", _c("#3E3648"), 0.12, "kiwi cup", _c("#6A8A3A"))
			p.add_cylinder_collider(0.97, 0.98, Vector3(0.0, -0.49, 0.0))
			p.top_size = Vector2(2.02, 2.02)

# ===========================================================================
# 8 · Boba Jelly & Pearls — translucent lavender gel pads, dark trembling pearls
# ===========================================================================

static func _boba_mats() -> Dictionary:
	return {
		"gel": MeshKit.glossy("#C7A6F5", {"roughness": 0.14, "transparent": true, "alpha": 0.64, "clearcoat": 0.85}),
		"gel_l": MeshKit.glossy("#E4D4FF", {"roughness": 0.1, "transparent": true, "alpha": 0.5, "clearcoat": 0.9}),
		"gel_solid": MeshKit.glossy("#A98BE8", {"roughness": 0.28, "clearcoat": 0.5}),
		"gel_deep": MeshKit.glossy("#8B6AD6", {"roughness": 0.3, "clearcoat": 0.45}),
		"pearl": MeshKit.glossy("#33202B", {"roughness": 0.12, "transparent": true, "alpha": 0.95, "clearcoat": 0.9}),
		"pearl_hl": MeshKit.mat("#9A7A8A", {"roughness": 0.2, "specular": 0.7}),
		"cream": MeshKit.paper("#FFF7E3", {"roughness": 0.84}),
		"lav": MeshKit.paper("#CDB8F2", {"roughness": 0.8}),
		"sparkle": MeshKit.mat("#FFF4C2", {"emission": Color("#FFF4C2"), "emission_energy": 1.8, "unshaded": true, "roughness": 0.3}),
		"sparkle_p": MeshKit.mat("#FFC6F2", {"emission": Color("#FFC6F2"), "emission_energy": 1.8, "unshaded": true, "roughness": 0.3}),
		"teal": MeshKit.glossy("#3FB7A8", {"roughness": 0.24}),
		"dark": MeshKit.paper("#3E3648", {"roughness": 0.74}),
		"bubble": MeshKit.glossy("#FFFFFF", {"roughness": 0.08, "transparent": true, "alpha": 0.45, "clearcoat": 0.9}),
	}

static func _pearl_node(parent: Node3D, pos: Vector3, r: float, m: Dictionary) -> Node3D:
	var n := Node3D.new()
	n.name = "Pearl"
	parent.add_child(n)
	n.position = pos
	MeshKit.sphere(n, Vector3.ZERO, Vector3(r, r * 0.92, r), m["pearl"], Vector3.ZERO, true, 18)
	MeshKit.sphere(n, Vector3(-r * 0.3, r * 0.42, r * 0.36), Vector3(r * 0.24, r * 0.15, r * 0.18), m["pearl_hl"], Vector3.ZERO, false, 10)
	return n

static func _bubble(parent: Node3D, pos: Vector3, r: float, m: Dictionary) -> void:
	MeshKit.sphere(parent, pos, Vector3(r, r * 0.86, r), m["bubble"], Vector3.ZERO, false, 12)

static func _boba_jelly(p: TactileProp, variant_id: String) -> void:
	var m := _boba_mats()
	var body := _group(p, "BobaBody")
	var top := _top_group(p)
	var pearls := _group(top, "Pearls")
	p.state["pearls_node"] = pearls
	match variant_id:
		"boba-cup":
			# Giant clear boba cup: lavender jelly surface, pearl ring, striped straw and cream band.
			MeshKit.cylinder(body, Vector3(0.0, -0.89, 0.0), 1.02, 0.07, m["cream"], Vector3.ZERO, 1.02, 30)
			MeshKit.cylinder(body, Vector3(0.0, -0.86, 0.0), 0.86, 0.12, m["gel_deep"], Vector3.ZERO, 0.90, 28)
			MeshKit.cylinder(body, Vector3(0.0, -0.50, 0.0), 0.88, 0.72, m["gel"], Vector3.ZERO, 1.00, 34)
			MeshKit.cylinder(body, Vector3(0.0, -0.42, 0.0), 0.86, 0.60, m["gel_solid"], Vector3.ZERO, 0.90, 30)
			MeshKit.torus(body, Vector3(0.0, -0.585, 0.0), 0.91, 1.02, m["gel_l"], Vector3.ZERO, false)
			# jelly surface disc at top = 0
			MeshKit.cylinder(top, Vector3(0.0, -0.08, 0.0), 0.94, 0.16, m["gel_l"], Vector3.ZERO, 0.94, 34, false)
			MeshKit.torus(top, Vector3(0.0, 0.002, 0.0), 0.93, 1.03, m["cream"], Vector3.ZERO, false)
			# striped straw leaning out at the back-right
			var straw := _group(body, "Straw", Vector3(0.58, 0.0, -0.46))
			straw.rotation = Vector3(0.28, 0.0, -0.26)
			MeshKit.cylinder(straw, Vector3(0.0, 0.52, 0.0), 0.085, 1.10, m["teal"], Vector3.ZERO, 0.085, 20)
			for i in 3:
				MeshKit.cylinder(straw, Vector3(0.0, 0.22 + 0.31 * float(i), 0.0), 0.094, 0.12, m["cream"], Vector3.ZERO, 0.094, 20, false)
			# cup band + label
			MeshKit.soft_box(body, Vector3(0.0, -0.46, 0.95), Vector3(0.70, 0.26, 0.05), m["cream"], 0.4, Vector3.ZERO, 20, 8, false)
			for s in [-1.0, 1.0]:
				MeshKit.soft_box(body, Vector3(0.50 * s, -0.46, 0.80), Vector3(0.46, 0.26, 0.05), m["cream"], 0.42, Vector3(0.0, 0.58 * s, 0.0), 18, 8, false)
			MeshKit.label(body, "PAW & PEARL", Vector3(0.0, -0.42, 0.982), 0.16, _c("#3E3648"), Vector3.ZERO, 0, _c("#FFF7E3"), true, true)
			MeshKit.label(body, "boba · jelly", Vector3(0.0, -0.535, 0.982), 0.08, _c("#7A5AA8"), Vector3.ZERO, 0, _c("#FFF7E3"), false, true)
			# pearls: ring near the surface + a few deep inside the gel
			var pring := [0.15, 0.55, 0.95, 1.4, 1.85, 2.35, 2.85, 3.35, 3.9, 4.5, 5.1, 5.65]
			for i in pring.size():
				var a := float(pring[i])
				var rr := 0.60 + 0.15 * float(i % 2)
				_pearl_node(pearls, Vector3(cos(a) * rr, -0.07 - 0.03 * float(i % 3), sin(a) * rr), 0.145 + 0.04 * float(i % 2), m)
			for i in 3:
				var a2 := 0.8 + 1.9 * float(i)
				_pearl_node(pearls, Vector3(cos(a2) * 0.42, -0.30, sin(a2) * 0.42), 0.13, m)
			for i in 5:
				_bubble(top, Vector3(-0.50 + 0.25 * float(i), -0.10, 0.32 - 0.14 * float(i % 2)), 0.04, m)
			_star_glint(top, Vector3(-0.48, 0.012, 0.36), 0.13, m["sparkle"])
			_star_glint(top, Vector3(0.38, 0.012, 0.48), 0.10, m["sparkle_p"])
			_star_glint(top, Vector3(0.22, 0.012, -0.52), 0.09, m["sparkle"])
			p.add_cylinder_collider(0.95, 0.90, Vector3(0.0, -0.45, 0.0))
			p.top_size = Vector2(2.04, 2.04)
		"pearl-pool-bridge":
			# Lavender gel bridge deck spanning a cream arch, with two mochi piers and a pearl stepping row.
			MeshKit.arc(body, Vector3(0.0, -0.96, 0.0), 0.46, 0.72, 1.05, m["cream"], 0.0, PI, 26)
			MeshKit.arc(body, Vector3(0.0, -0.94, 0.0), 0.33, 0.40, 1.12, m["lav"], 0.0, PI, 26, Vector3.ZERO, false)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(body, Vector3(1.04 * sx, -0.36, 0.0), Vector3(0.48, 0.62, 1.50), m["cream"], 0.44, Vector3.ZERO, 24, 10)
				MeshKit.soft_box(body, Vector3(1.04 * sx, -0.16, 0.0), Vector3(0.52, 0.10, 1.54), m["lav"], 0.46, Vector3.ZERO, 22, 8)
				MeshKit.soft_box(body, Vector3(1.04 * sx, -0.79, 0.0), Vector3(0.66, 0.14, 1.60), m["gel_deep"], 0.42, Vector3.ZERO, 20, 8)
			MeshKit.extrude(body, Vector3(0.0, -0.30, 0.0), _ccw(MeshKit.rounded_rect_points(2.34, 1.36, 0.40, 8)), 0.22, m["gel_solid"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.10, 0.0), _ccw(MeshKit.rounded_rect_points(2.52, 1.54, 0.46, 8)), 0.20, m["gel"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.028, 0.0), _ccw(MeshKit.rounded_rect_points(2.34, 1.36, 0.38, 8)), 0.056, m["gel_l"], Vector3.ZERO, false)
			MeshKit.torus(top, Vector3(0.0, 0.004, 0.0), 0.36, 0.41, m["gel_l"], Vector3.ZERO, false)
			MeshKit.torus(top, Vector3(0.0, 0.004, 0.0), 0.68, 0.73, m["gel_l"], Vector3.ZERO, false)
			for i in 5:
				_pearl_node(pearls, Vector3(-0.56 + 0.28 * float(i), -0.085 - 0.02 * float(i % 2), 0.10), 0.17 + 0.02 * float(i % 2), m)
			for i in 2:
				_pearl_node(pearls, Vector3(-0.86 + 0.08 * float(i), -0.09, 0.42 - 0.14 * float(i)), 0.16, m)
				_pearl_node(pearls, Vector3(0.86 - 0.08 * float(i), -0.09, 0.44 - 0.14 * float(i)), 0.17, m)
				_pearl_node(pearls, Vector3(-0.80 + 0.08 * float(i), -0.09, -0.40 + 0.14 * float(i)), 0.15, m)
				_pearl_node(pearls, Vector3(0.78 - 0.06 * float(i), -0.09, -0.42 + 0.16 * float(i)), 0.16, m)
			_pearl_node(pearls, Vector3(0.0, -0.07, -0.46), 0.17, m)
			for i in 6:
				_bubble(top, Vector3(-0.74 + 0.30 * float(i), -0.10, 0.36 - 0.20 * float(i % 3)), 0.045, m)
			for i in 5:
				_star_glint(top, Vector3(-0.82 + 0.42 * float(i), 0.014, 0.50 - 0.28 * float(i % 2)), 0.11 + 0.03 * float(i % 2), m["sparkle"] if i % 2 == 0 else m["sparkle_p"])
			_top_panel(top, Vector3(0.0, 0.022, -0.50), Vector2(0.80, 0.23), _c("#FFF7E3"), "PAW & PEARL", _c("#3E3648"), 0.13, "pearl pool bridge", _c("#7A5AA8"))
			_front_plaque(body, Vector3(0.0, -0.56, 0.64), "PAW & PEARL", 0.19, _c("#FFF7E3"), _c("#7A5AA8"), Vector2(0.96, 0.25), "boba · bridge", _c("#E4D4FF"))
			p.add_box_collider(Vector3(2.56, 0.70, 1.58), Vector3(0.0, -0.35, 0.0))
			p.top_size = Vector2(2.56, 1.58)
		"sparkling-jelly-steps":
			# Two-tier translucent jelly stair with lots of sparkles and pearl clusters.
			MeshKit.extrude(body, Vector3(0.0, -0.33, -0.33), _ccw(MeshKit.rounded_rect_points(2.24, 1.0, 0.34, 8)), 0.34, m["gel_solid"], Vector3.ZERO, true)
			MeshKit.extrude(body, Vector3(0.0, -0.43, 0.53), _ccw(MeshKit.rounded_rect_points(1.88, 0.46, 0.2, 8)), 0.28, m["gel_solid"], Vector3.ZERO, true)
			MeshKit.extrude(body, Vector3(0.0, -0.64, 0.0), _ccw(MeshKit.rounded_rect_points(2.42, 1.76, 0.44, 8)), 0.14, m["cream"], Vector3.ZERO, true)
			for sx in [-1.0, 1.0]:
				MeshKit.sphere(body, Vector3(1.0 * sx, -0.73, 0.62 * sx), Vector3(0.12, 0.08, 0.12), m["gel_deep"], Vector3.ZERO, false, 12)
			MeshKit.extrude(top, Vector3(0.0, -0.08, -0.33), _ccw(MeshKit.rounded_rect_points(2.34, 1.12, 0.36, 8)), 0.16, m["gel"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.31, 0.53), _ccw(MeshKit.rounded_rect_points(1.98, 0.56, 0.24, 8)), 0.14, m["gel"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.025, -0.33), _ccw(MeshKit.rounded_rect_points(2.16, 0.94, 0.3, 8)), 0.05, m["gel_l"], Vector3.ZERO, false)
			MeshKit.extrude(top, Vector3(0.0, -0.2625, 0.53), _ccw(MeshKit.rounded_rect_points(1.82, 0.42, 0.18, 8)), 0.045, m["gel_l"], Vector3.ZERO, false)
			MeshKit.torus(top, Vector3(0.0, 0.004, -0.33), 0.30, 0.35, m["gel_l"], Vector3.ZERO, false)
			var pp := [[-0.74, -0.08, -0.60], [-0.42, -0.10, -0.76], [0.60, -0.09, -0.68], [0.84, -0.10, -0.44], [-0.86, -0.09, 0.06], [0.32, -0.11, 0.04], [0.0, -0.10, -0.30], [-0.62, -0.34, 0.56], [0.05, -0.36, 0.52], [0.58, -0.33, 0.60], [-0.16, -0.12, -0.58], [0.46, -0.10, -0.16], [-0.56, -0.11, -0.22]]
			for i in pp.size():
				var q: Array = pp[i]
				_pearl_node(pearls, Vector3(q[0], q[1], q[2]), 0.15 + 0.035 * float(i % 3), m)
			for i in 8:
				_bubble(top, Vector3(-0.86 + 0.24 * float(i), -0.09, -0.26 + 0.22 * float(i % 3) - 0.1), 0.04, m)
			for i in 7:
				_star_glint(top, Vector3(-0.86 + 0.29 * float(i), 0.014, -0.62 + 0.30 * float(i % 3)), 0.10 + 0.04 * float(i % 2), m["sparkle"] if i % 2 == 0 else m["sparkle_p"])
			for i in 4:
				_star_glint(top, Vector3(-0.62 + 0.42 * float(i), -0.224, 0.52 + 0.05 * float(i % 2)), 0.10, m["sparkle_p"] if i % 2 == 0 else m["sparkle"])
			_top_panel(top, Vector3(0.56, 0.022, 0.0), Vector2(0.62, 0.22), _c("#FFF7E3"), "PAW & PEARL", _c("#3E3648"), 0.105, "jelly steps", _c("#7A5AA8"))
			_front_plaque(body, Vector3(0.0, -0.39, 0.865), "PAW & PEARL", 0.19, _c("#FFF7E3"), _c("#7A5AA8"), Vector2(0.92, 0.24), "sparkling jelly steps", _c("#E4D4FF"))
			p.add_box_collider(Vector3(2.34, 0.56, 1.12), Vector3(0.0, -0.28, -0.33))
			p.add_box_collider(Vector3(1.96, 0.34, 0.56), Vector3(0.0, -0.41, 0.53), 0, false, {"secondary": true})
			p.top_size = Vector2(2.34, 1.72)
		_:
			# pearl-jelly-pad: clear lavender gel pad with pearls, bubbles, ripples and sparkles.
			MeshKit.extrude(body, Vector3(0.0, -0.56, 0.0), _ccw(MeshKit.rounded_rect_points(2.44, 1.82, 0.55, 8)), 0.22, m["cream"], Vector3.ZERO, true)
			MeshKit.extrude(body, Vector3(0.0, -0.32, 0.0), _ccw(MeshKit.rounded_rect_points(2.30, 1.68, 0.50, 8)), 0.40, m["gel_solid"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.08, 0.0), _ccw(MeshKit.rounded_rect_points(2.26, 1.64, 0.46, 8)), 0.16, m["gel"], Vector3.ZERO, true)
			MeshKit.extrude(top, Vector3(0.0, -0.024, 0.0), _ccw(MeshKit.rounded_rect_points(2.08, 1.46, 0.40, 8)), 0.048, m["gel_l"], Vector3.ZERO, false)
			MeshKit.torus(top, Vector3(0.0, 0.004, 0.02), 0.42, 0.46, m["gel_l"], Vector3.ZERO, false)
			MeshKit.torus(top, Vector3(0.0, 0.004, 0.02), 0.72, 0.76, m["gel_l"], Vector3.ZERO, false)
			var plist := [[-0.68, -0.11, 0.34], [-0.38, -0.13, 0.52], [0.04, -0.12, 0.42], [0.50, -0.13, 0.46], [0.82, -0.12, 0.22], [-0.78, -0.12, -0.10], [-0.34, -0.14, -0.20], [0.14, -0.12, -0.28], [0.56, -0.13, -0.22], [0.86, -0.12, -0.42], [-0.50, -0.16, -0.52], [0.16, -0.16, -0.56], [0.52, -0.15, 0.06]]
			for i in plist.size():
				var q2: Array = plist[i]
				_pearl_node(pearls, Vector3(q2[0], q2[1], q2[2]), 0.145 + 0.04 * float(i % 3), m)
			for i in 8:
				_bubble(top, Vector3(-0.82 + 0.23 * float(i), -0.11, -0.46 + 0.20 * float(i % 4)), 0.04 + 0.012 * float(i % 2), m)
			var sp := [[-0.86, 0.52], [-0.56, -0.58], [0.94, 0.54], [0.30, -0.62], [-0.06, 0.62], [0.74, -0.06]]
			for i in sp.size():
				var s2: Array = sp[i]
				_star_glint(top, Vector3(s2[0], 0.014, s2[1]), 0.11 + 0.04 * float(i % 2), m["sparkle"] if i % 2 == 0 else m["sparkle_p"])
			_top_panel(top, Vector3(0.56, 0.022, 0.58), Vector2(0.64, 0.22), _c("#FFF7E3"), "PAW & PEARL", _c("#3E3648"), 0.105, "lavender gel", _c("#7A5AA8"))
			_front_plaque(body, Vector3(0.0, -0.48, 0.935), "PAW & PEARL", 0.20, _c("#FFF7E3"), _c("#7A5AA8"), Vector2(1.04, 0.27), "boba · jelly pad", _c("#E4D4FF"))
			p.add_box_collider(Vector3(2.36, 0.62, 1.74), Vector3(0.0, -0.31, 0.0))
			p.top_size = Vector2(2.36, 1.74)

# ===========================================================================
# 9 · Honeycomb Keys — amber honey keys with cream letters, hex cells, drips
# ===========================================================================

static func _honey_mats() -> Dictionary:
	return {
		"honey": MeshKit.glossy("#F2A52E", {"roughness": 0.16, "clearcoat": 0.72, "specular": 0.6}),
		"honey_l": MeshKit.glossy("#FFC64D", {"roughness": 0.16, "clearcoat": 0.7}),
		"amber": MeshKit.paper("#E3A22E", {"roughness": 0.62, "specular": 0.32}),
		"amber_d": MeshKit.painted_wood("#8A4E1E", {"roughness": 0.55}),
		"comb": MeshKit.paper("#4F2712", {"roughness": 0.8}),
		"comb_l": MeshKit.paper("#8A4A16", {"roughness": 0.78}),
		"rim": MeshKit.glossy("#FFD66B", {"roughness": 0.18, "clearcoat": 0.7}),
		"cream": MeshKit.paper("#FFF0C4", {"roughness": 0.74, "specular": 0.3}),
		"dark": MeshKit.paper("#4F2712", {"roughness": 0.74}),
		"glow": MeshKit.mat("#FFE066", {"emission": Color("#FFE066"), "emission_energy": 1.5, "roughness": 0.4}),
	}

static func _honey_key(keys_root: Node3D, idx: int, cx: float, cz: float, w: float, d: float, legend: String, m: Dictionary, top_y: float = 0.0) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "Key_%02d" % idx
	keys_root.add_child(pivot)
	pivot.position = Vector3(cx, top_y, cz)
	MeshKit.soft_box(pivot, Vector3(0.0, -0.17, 0.0), Vector3(w - 0.01, 0.28, d - 0.01), m["amber_d"], 0.28, Vector3.ZERO, 22, 10)
	MeshKit.soft_box(pivot, Vector3(0.0, -0.10, 0.0), Vector3(w - 0.04, 0.20, d - 0.04), m["honey"], 0.26, Vector3.ZERO, 24, 12)
	_rim_frame(pivot, Vector3(0.0, 0.0, 0.0), w - 0.10, d - 0.10, 0.058, m["rim"], 0.012)
	MeshKit.soft_box(pivot, Vector3(0.0, -0.02, 0.0), Vector3(w - 0.28, 0.04, d - 0.28), m["honey_l"], 0.46, Vector3.ZERO, 22, 8, false)
	var hx := w * 0.5 - 0.17
	var hz := d * 0.5 - 0.20
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_hex_cell(pivot, Vector3(sx * hx, 0.0, d * 0.10 + sz * hz), 0.085, m["rim"], m["comb_l"], 0.008)
	MeshKit.label(pivot, legend, Vector3(0.0, 0.012, d * 0.10), 0.28, Color("#FFF0C4"), Vector3(-PI * 0.5, 0.0, 0.0), 0, Color("#7A3A12"), true, true)
	MeshKit.label(pivot, legend, Vector3(0.0, -0.10, d * 0.5 + 0.008), 0.15, Color("#FFF0C4"), Vector3.ZERO, 0, Color("#7A3A12"), true, true)
	MeshKit.soft_box(pivot, Vector3(0.0, -0.235, d * 0.5 - 0.002), Vector3(w * 0.62, 0.032, 0.028), m["glow"], 0.5, Vector3.ZERO, 10, 4, false)
	return pivot

static func _honey_comb_front(parent: Node3D, xs: Array, y: float, z: float, m: Dictionary, r: float = 0.12) -> void:
	var m_rim: Material = m.get("rim", m.get("honey_l", m.get("comb")))
	var m_core: Material = m.get("comb", m.get("comb_d", m_rim))
	for x in xs:
		_hex_cell_front(parent, Vector3(float(x), y, z), r, m_rim, m_core)

static func _honey_drop(parent: Node3D, pos: Vector3, r: float, m: Dictionary) -> Node3D:
	var n := _group(parent, "HoneyDrop", pos)
	MeshKit.sphere(n, Vector3(0.0, -r * 1.1, 0.0), Vector3(r, r * 1.12, r), m["honey_l"], Vector3.ZERO, true, 18)
	MeshKit.cylinder(n, Vector3(0.0, -r * 0.2, 0.0), r * 0.95, r * 1.5, m["honey_l"], Vector3.ZERO, r * 0.35, 18)
	return n

static func _honeycomb_keys(p: TactileProp, variant_id: String) -> void:
	var m := _honey_mats()
	var body := _group(p, "HoneyBody")
	var keys_root := _group(p, "Keys")
	var keys: Array = []
	var entries: Array = ["A", "S", "D", "F"]
	var span := 2.20
	var depth := 1.28
	var cz := 0.08
	var sub := "honey key stair"
	if variant_id == "comb-tunnel":
		entries = ["A", "S", "D", "F"]
		span = 2.24
		depth = 1.36
		cz = 0.04
		sub = "comb tunnel"
	elif variant_id == "honey-letter-bridge":
		entries = ["H", "O", "N", "E", "Y"]
		span = 2.32
		depth = 1.36
		cz = 0.04
		sub = "honey letter bridge"
	elif variant_id == "honey-drop-turn":
		entries = ["T", "U", "R", "N"]
		span = 2.32
		depth = 1.36
		cz = 0.02
		sub = "honey drop turn"
	else:
		variant_id = "honey-key-stair"
	var n := entries.size()
	var step := span / float(n)
	for i in n:
		var cx := -span * 0.5 + step * (float(i) + 0.5)
		var kz := cz
		if variant_id == "honey-key-stair":
			kz = cz + (-0.22 + 0.14 * float(i))
		var piv := _honey_key(keys_root, i, cx, kz, step - 0.03, depth, str(entries[i]), m)
		keys.append({"node": piv, "base_y": 0.0, "pressed": false})
	p.state["keys"] = keys
	p.state["key_count"] = n
	p.state["key_x0"] = -span * 0.5
	p.state["key_x1"] = span * 0.5
	match variant_id:
		"comb-tunnel":
			# Two hex-comb towers + a back lintel portal with a hanging honey drop.
			MeshKit.soft_box(body, Vector3(0.0, -0.50, cz), Vector3(2.34, 0.40, 1.52), m["amber_d"], 0.34, Vector3.ZERO, 26, 10)
			MeshKit.soft_box(body, Vector3(0.0, -0.74, cz), Vector3(2.2, 0.12, 1.36), m["comb"], 0.4, Vector3.ZERO, 22, 8)
			_honey_comb_front(body, [-0.9, -0.62, -0.34, 0.34, 0.62, 0.9], -0.50, 0.80, m, 0.12)
			for s in [-1.0, 1.0]:
				for k in 3:
					for zz in [-0.48, 0.02, 0.52]:
						MeshKit.extrude(body, Vector3(1.34 * s, -0.62 + 0.30 * float(k), cz + zz - 0.04), _ngon_points(0.225, 6), 0.34, m["honey_l"] if (k + int(zz * 10.0)) % 2 == 0 else m["amber"], Vector3.ZERO, true)
				MeshKit.extrude(body, Vector3(1.34 * s, 0.34, cz), _ngon_points(0.26, 6), 0.40, m["honey"], Vector3.ZERO, true)
			MeshKit.soft_box(body, Vector3(0.0, 0.52, -0.80), Vector3(2.94, 0.28, 0.30), m["amber"], 0.34, Vector3.ZERO, 26, 10)
			_honey_comb_front(body, [-1.08, -0.74, 0.74, 1.08], 0.52, -0.645, m, 0.105)
			MeshKit.label(body, "HONEY & HUM", Vector3(0.0, 0.53, -0.638), 0.16, Color("#FFF0C4"), Vector3.ZERO, 0, Color("#4F2712"), true, true)
			MeshKit.cylinder(body, Vector3(0.36, 0.42, -0.64), 0.035, 0.12, m["amber_d"], Vector3.ZERO, 0.035, 10)
			var drip := _honey_drop(body, Vector3(0.36, 0.30, -0.62), 0.105, m)
			p.state["drip_node"] = drip
			p.state["drip_base_y"] = 0.30
			p.add_box_collider(Vector3(2.28, 0.50, 1.44), Vector3(0.0, -0.25, cz))
			p.top_size = Vector2(2.28, 1.44)
		"honey-letter-bridge":
			# Arched honeycomb bridge: comb deck, arch keel, piers, hanging drips; keys spell HONEY.
			MeshKit.soft_box(body, Vector3(0.0, -0.43, cz), Vector3(2.40, 0.30, 1.48), m["amber_d"], 0.34, Vector3.ZERO, 26, 10)
			MeshKit.arc(body, Vector3(0.0, -0.94, cz), 0.42, 0.68, 1.15, m["amber"], 0.0, PI, 26)
			MeshKit.arc(body, Vector3(0.0, -0.92, cz), 0.32, 0.39, 1.22, m["honey_l"], 0.0, PI, 26, Vector3.ZERO, false)
			for s2 in [-1.0, 1.0]:
				MeshKit.soft_box(body, Vector3(1.22 * s2, -0.56, cz), Vector3(0.28, 0.62, 1.32), m["amber"], 0.4, Vector3.ZERO, 20, 8)
				_hex_cell_front(body, Vector3(1.22 * s2, -0.58, 0.70), 0.13, m["rim"], m["comb"])
			MeshKit.soft_box(body, Vector3(0.0, -0.90, cz), Vector3(2.74, 0.12, 1.36), m["comb"], 0.4, Vector3.ZERO, 22, 8)
			_honey_comb_front(body, [-0.95, -0.65, -0.35, 0.35, 0.65, 0.95], -0.43, 0.79, m, 0.105)
			_front_plaque(body, Vector3(0.0, -0.64, 0.66), "HONEY & HUM", 0.18, _c("#FFF0C4"), _c("#8A4E1E"), Vector2(0.94, 0.24), "honey letter bridge", _c("#FFE08A"))
			for dxs in [-0.56, 0.04, 0.64]:
				_honey_drop(body, Vector3(dxs, -0.04, 0.84), 0.085 if dxs > -0.5 and dxs < 0.5 else 0.07, m)
			var drip2 := _honey_drop(body, Vector3(0.04, -0.06, 0.86), 0.09, m)
			p.state["drip_node"] = drip2
			p.state["drip_base_y"] = -0.06
			MeshKit.soft_box(body, Vector3(0.0, 0.015, -0.74), Vector3(1.1, 0.06, 0.22), m["honey"], 0.4, Vector3.ZERO, 16, 6)
			_top_panel(_group(p, "TopLabel", Vector3.ZERO), Vector3(0.0, 0.055, -0.74), Vector2(0.86, 0.22), _c("#FFF0C4"), "HONEY & HUM", _c("#4F2712"), 0.115, "letter bridge", _c("#8A4A16"))
			p.add_box_collider(Vector3(2.34, 0.50, 1.44), Vector3(0.0, -0.25, cz))
			p.top_size = Vector2(2.34, 1.44)
		"honey-drop-turn":
			# Rounded honey-comb patty with a big honey dome at the back, a TURN ring and hanging drips.
			MeshKit.extrude(body, Vector3(0.0, -0.48, 0.02), _ccw(MeshKit.rounded_rect_points(2.64, 2.02, 0.72, 8)), 0.34, m["amber"], Vector3.ZERO, true)
			MeshKit.extrude(body, Vector3(0.0, -0.23, 0.02), _ccw(MeshKit.rounded_rect_points(2.52, 1.90, 0.66, 8)), 0.16, m["honey_l"], Vector3.ZERO, true)
			MeshKit.extrude(body, Vector3(0.0, -0.08, 0.02), _ccw(MeshKit.rounded_rect_points(2.40, 1.78, 0.60, 8)), 0.14, m["amber_d"], Vector3.ZERO, true)
			for s3 in [-1.0, 1.0]:
				for zz2 in [-0.46, 0.04, 0.54]:
					_hex_cell(body, Vector3(1.30 * s3, -0.006, zz2), 0.095, m["rim"], m["comb_l"], 0.008)
			_honey_comb_front(body, [-0.96, -0.66, -0.36, 0.36, 0.66, 0.96], -0.44, 1.04, m, 0.105)
			MeshKit.label(body, "HONEY & HUM", Vector3(0.0, -0.44, 1.055), 0.15, Color("#FFF0C4"), Vector3.ZERO, 0, Color("#4F2712"), true, true)
			# big glossy honey drop dome at the back
			MeshKit.sphere(body, Vector3(0.0, 0.10, -0.86), Vector3(0.42, 0.36, 0.34), m["honey_l"], Vector3.ZERO, true, 26)
			MeshKit.cylinder(body, Vector3(0.0, 0.46, -0.86), 0.17, 0.28, m["honey_l"], Vector3.ZERO, 0.035, 20)
			MeshKit.sphere(body, Vector3(-0.12, 0.20, -0.62), Vector3(0.07, 0.05, 0.04), m["cream"], Vector3.ZERO, false, 10)
			_honey_drop(body, Vector3(0.46, -0.10, 0.90), 0.085, m)
			_honey_drop(body, Vector3(-0.56, -0.10, 0.88), 0.075, m)
			var drip3 := _honey_drop(body, Vector3(-0.04, -0.10, 0.92), 0.09, m)
			p.state["drip_node"] = drip3
			p.state["drip_base_y"] = -0.10
			MeshKit.torus(body, Vector3(0.0, -0.006, 0.88), 0.19, 0.245, m["honey_l"], Vector3.ZERO, false)
			MeshKit.label(body, "TURN", Vector3(0.0, 0.006, 0.88), 0.14, _c("#5A2E10"), Vector3(-PI * 0.5, 0.0, 0.0), 0, _c("#FFE08A"), true, true)
			p.add_box_collider(Vector3(2.36, 0.52, 1.50), Vector3(0.0, -0.26, 0.02))
			p.top_size = Vector2(2.36, 1.50)
		_:
			# honey-key-stair: four staggered honey keys on a comb base with a stepped comb block at the left.
			MeshKit.soft_box(body, Vector3(0.0, -0.50, cz), Vector3(2.32, 0.40, 1.82), m["amber_d"], 0.34, Vector3.ZERO, 26, 10)
			MeshKit.soft_box(body, Vector3(0.0, -0.74, cz), Vector3(2.16, 0.12, 1.66), m["comb"], 0.4, Vector3.ZERO, 22, 8)
			_honey_comb_front(body, [-0.90, -0.62, 0.62, 0.90], -0.50, 1.0, m, 0.12)
			_front_plaque(body, Vector3(0.0, -0.50, 1.015), "HONEY & HUM", 0.17, _c("#FFF0C4"), _c("#8A4E1E"), Vector2(0.90, 0.24), "honey key stair", _c("#FFE08A"))
			for k in 3:
				var bh := 0.30 + 0.16 * float(k)
				MeshKit.soft_box(body, Vector3(-1.34, -0.56 + 0.16 * float(k) + bh * 0.5, cz - 0.52 + 0.48 * float(k)), Vector3(0.32, bh, 0.42), m["amber"] if k % 2 == 0 else m["honey_l"], 0.36, Vector3.ZERO, 18, 8)
				MeshKit.soft_box(body, Vector3(-1.34, -0.56 + 0.16 * float(k) + bh + 0.01, cz - 0.52 + 0.48 * float(k)), Vector3(0.26, 0.03, 0.34), m["rim"], 0.44, Vector3.ZERO, 14, 5, false)
			var drip4 := _honey_drop(body, Vector3(-0.60, -0.13, 1.02), 0.09, m)
			p.state["drip_node"] = drip4
			p.state["drip_base_y"] = -0.13
			p.add_box_collider(Vector3(2.28, 0.50, 1.78), Vector3(0.0, -0.25, 0.08))
			p.top_size = Vector2(2.28, 1.78)

# ===========================================================================
# 10 · Bee Jellies & Honey — striped bee-jelly buns, wings, dipper bridge, comb
# ===========================================================================

static func _bee_mats() -> Dictionary:
	return {
		"yellow": MeshKit.glossy("#FFD23F", {"roughness": 0.3, "clearcoat": 0.35}),
		"yellow_l": MeshKit.mat("#FFE27A", {"roughness": 0.4, "specular": 0.45}),
		"black": MeshKit.glossy("#3B2A12", {"roughness": 0.3, "clearcoat": 0.35}),
		"wing": MeshKit.glossy("#FFFFFF", {"roughness": 0.16, "transparent": true, "alpha": 0.55, "double_sided": true, "clearcoat": 0.6}),
		"eye": MeshKit.glossy("#241A10", {"roughness": 0.1}),
		"blush": MeshKit.paper("#FF8FA3", {"roughness": 0.7}),
		"honey": MeshKit.glossy("#F3A91E", {"roughness": 0.14, "clearcoat": 0.8}),
		"honey_l": MeshKit.glossy("#FFC64D", {"roughness": 0.14, "clearcoat": 0.8}),
		"comb": MeshKit.paper("#E3A22E", {"roughness": 0.62, "specular": 0.3}),
		"comb_d": MeshKit.paper("#8A4A16", {"roughness": 0.7}),
		"wood": MeshKit.painted_wood("#D9974B", {"roughness": 0.55, "specular": 0.36}),
		"wood_d": MeshKit.painted_wood("#9A5F2B", {"roughness": 0.58, "specular": 0.34}),
		"wood_l": MeshKit.painted_wood("#F0BE72", {"roughness": 0.52, "specular": 0.4}),
		"cream": MeshKit.paper("#FFF0C4", {"roughness": 0.82}),
		"ink": MeshKit.paper("#4F2712", {"roughness": 0.74}),
		"glow": MeshKit.mat("#FFE066", {"emission": Color("#FFE066"), "emission_energy": 1.4, "roughness": 0.4}),
		"leaf": MeshKit.paper("#5DAA3C", {"roughness": 0.6}),
		"coral": MeshKit.paper("#F26A86", {"roughness": 0.76}),
		"mint": MeshKit.paper("#7FD8C4", {"roughness": 0.76}),
	}

static func _bee_jelly(parent: Node3D, cx: float, cz: float, r: float, top_y: float, wings: Array, m: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "BeeJelly"
	parent.add_child(root)
	root.position = Vector3(cx, top_y, cz)
	var h := r * 1.22
	var segs := [[0.18, "yellow"], [0.17, "black"], [0.22, "yellow"], [0.21, "black"], [0.22, "yellow_l"]]
	var yy := 0.0
	for i in segs.size():
		var sh: float = h * float(segs[i][0])
		var mat: Material = m[str(segs[i][1])]
		var shrink := 1.0 if i < 2 else (0.94 if i < 4 else 0.82)
		MeshKit.soft_box(root, Vector3(0.0, yy - sh * 0.5, 0.0), Vector3(2.0 * r * shrink, sh * 1.06, 2.0 * r * 0.92 * shrink), mat, 0.66, Vector3.ZERO, 24, 10)
		yy -= sh
	MeshKit.torus(root, Vector3(0.0, -0.018, 0.0), r * 0.62, r * 0.72, m["honey_l"], Vector3.ZERO, false)
	for sx in [-1.0, 1.0]:
		MeshKit.sphere(root, Vector3(r * 0.34 * sx, -h * 0.34, r * 0.84), Vector3(r * 0.095, r * 0.115, r * 0.055), m["eye"], Vector3.ZERO, false, 12)
		MeshKit.sphere(root, Vector3(r * 0.32 * sx, -h * 0.34 + r * 0.045, r * 0.885), Vector3(r * 0.028, r * 0.028, r * 0.02), m["wing"], Vector3.ZERO, false, 8)
		MeshKit.sphere(root, Vector3(r * 0.56 * sx, -h * 0.48, r * 0.68), Vector3(r * 0.11, r * 0.07, r * 0.04), m["blush"], Vector3.ZERO, false, 10)
	MeshKit.arc(root, Vector3(0.0, -h * 0.42, r * 0.88), r * 0.10, r * 0.145, r * 0.05, m["eye"], PI + 0.25, TAU - 0.25, 12, Vector3.ZERO, false)
	for sx2 in [-1.0, 1.0]:
		MeshKit.cylinder(root, Vector3(r * 0.28 * sx2, 0.16, -r * 0.22), 0.018, 0.26, m["black"], Vector3(0.3, 0.0, -0.3 * sx2), 0.012, 8, false)
		MeshKit.sphere(root, Vector3(r * 0.40 * sx2, 0.30, -r * 0.26), Vector3(r * 0.11, r * 0.11, r * 0.11), m["yellow"], Vector3.ZERO, false, 10)
	for sx3 in [-1.0, 1.0]:
		var wp := Node3D.new()
		wp.name = "Wing"
		root.add_child(wp)
		wp.position = Vector3(r * 0.42 * sx3, 0.04, -r * 0.30)
		MeshKit.soft_box(wp, Vector3(r * 0.58 * sx3, 0.02, -r * 0.10), Vector3(r * 0.95, 0.035, r * 0.62), m["wing"], 0.8, Vector3(0.0, 0.25 * sx3, 0.0), 20, 8, false)
		MeshKit.soft_box(wp, Vector3(r * 0.44 * sx3, 0.05, r * 0.22), Vector3(r * 0.62, 0.03, r * 0.42), m["wing"], 0.8, Vector3(0.0, -0.3 * sx3, 0.0), 18, 8, false)
		wings.append(wp)
	return root

static func _bee_jellies_honey(p: TactileProp, variant_id: String) -> void:
	var m := _bee_mats()
	var bounce := _group(p, "BeeBounce")
	p.state["bounce_node"] = bounce
	p.state["wing_base"] = 0.0
	var wings: Array = []
	p.state["wings"] = wings
	match variant_id:
		"honey-dipper-bridge":
			# Grooved wooden honey-dipper bridge deck with honey glaze, arch keel and two perched bee jellies.
			MeshKit.soft_box(bounce, Vector3(0.0, -0.15, 0.0), Vector3(2.40, 0.26, 1.56), m["wood"], 0.36, Vector3.ZERO, 28, 10)
			MeshKit.soft_box(bounce, Vector3(0.0, -0.055, 0.0), Vector3(2.30, 0.068, 1.46), m["wood_l"], 0.42, Vector3.ZERO, 26, 8)
			for i in 5:
				MeshKit.soft_box(bounce, Vector3(-0.48 + 0.24 * float(i), 0.0, 0.0), Vector3(0.09, 0.06, 1.36), m["wood_d"], 0.56, Vector3.ZERO, 16, 6, false)
			for i in 4:
				MeshKit.soft_box(bounce, Vector3(-0.36 + 0.24 * float(i), -0.008, 0.0), Vector3(0.11, 0.04, 1.30), m["honey"], 0.55, Vector3.ZERO, 16, 6, false)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(bounce, Vector3(1.23 * sx, 0.0, 0.0), Vector3(0.10, 0.10, 1.58), m["wood_l"], 0.44, Vector3.ZERO, 18, 8)
				MeshKit.cylinder(bounce, Vector3(1.38 * sx, -0.14, 0.0), 0.13, 0.34, m["wood"], Vector3(0.0, 0.0, PI * 0.5), 0.13, 18)
				MeshKit.sphere(bounce, Vector3(1.58 * sx, -0.14, 0.0), Vector3(0.16, 0.16, 0.16), m["wood_d"], Vector3.ZERO, true, 18)
			MeshKit.arc(bounce, Vector3(0.0, -0.94, 0.0), 0.42, 0.66, 1.0, m["wood_d"], 0.0, PI, 24)
			for sx2 in [-1.0, 1.0]:
				MeshKit.soft_box(bounce, Vector3(0.92 * sx2, -0.88, 0.0), Vector3(0.50, 0.16, 1.20), m["wood_d"], 0.44, Vector3.ZERO, 18, 8)
				MeshKit.soft_box(bounce, Vector3(0.93 * sx2, -0.52, 0.0), Vector3(0.34, 0.42, 1.12), m["wood"], 0.42, Vector3.ZERO, 18, 8)
			# honey puddles and drips
			for ds in [-0.52, 0.04, 0.58]:
				MeshKit.sphere(bounce, Vector3(ds, -0.12, 0.80), Vector3(0.11, 0.13, 0.11), m["honey_l"], Vector3.ZERO, true, 16)
				MeshKit.cylinder(bounce, Vector3(ds, -0.02, 0.80), 0.09, 0.20, m["honey_l"], Vector3.ZERO, 0.04, 14)
			MeshKit.sphere(bounce, Vector3(-0.72, 0.004, -0.42), Vector3(0.26, 0.03, 0.20), m["honey"], Vector3.ZERO, false, 18)
			MeshKit.sphere(bounce, Vector3(0.66, 0.004, 0.40), Vector3(0.22, 0.028, 0.17), m["honey"], Vector3.ZERO, false, 18)
			# hex comb back rail
			MeshKit.soft_box(bounce, Vector3(0.0, -0.10, -0.86), Vector3(2.0, 0.26, 0.18), m["comb"], 0.36, Vector3.ZERO, 22, 8)
			_honey_comb_front(bounce, [-0.72, -0.36, 0.36, 0.72], -0.10, -0.765, m, 0.10)
			_bee_jelly(bounce, -0.98, -0.56, 0.21, 0.30, wings, m)
			_bee_jelly(bounce, 0.98, -0.56, 0.21, 0.30, wings, m)
			_front_plaque(bounce, Vector3(0.0, -0.22, 0.82), "HONEY & HUM", 0.18, _c("#FFF0C4"), _c("#8A4E1E"), Vector2(1.02, 0.25), "honey dipper bridge", _c("#FFE08A"))
			_top_panel(bounce, Vector3(0.0, 0.02, -0.56), Vector2(0.80, 0.22), _c("#FFF0C4"), "HONEY & HUM", _c("#4F2712"), 0.115, "dipper bridge", _c("#8A4A16"))
			p.add_box_collider(Vector3(2.40, 0.56, 1.56), Vector3(0.0, -0.28, 0.0))
			p.top_size = Vector2(2.40, 1.56)
		"comb-ramp":
			# Honeycomb ramp slab with 18 hex cells, a lower comb step and two bees on the back wall.
			MeshKit.extrude(bounce, Vector3(0.0, -0.17, 0.0), _ccw(MeshKit.rounded_rect_points(2.36, 1.56, 0.42, 8)), 0.34, m["comb"], Vector3.ZERO, true)
			MeshKit.extrude(bounce, Vector3(0.0, -0.44, 0.93), _ccw(MeshKit.rounded_rect_points(2.20, 0.38, 0.16, 6)), 0.32, m["comb_d"], Vector3.ZERO, true)
			for r in 3:
				for c in 6:
					_hex_cell(bounce, Vector3(-0.92 + 0.368 * float(c), 0.0, -0.48 + 0.48 * float(r)), 0.16, m["honey_l"], m["comb_d"], 0.008)
			for c2 in 5:
				_hex_cell(bounce, Vector3(-0.72 + 0.36 * float(c2), -0.28, 0.93), 0.125, m["honey_l"], m["comb_d"], -0.272)
			MeshKit.soft_box(bounce, Vector3(0.0, -0.30, 0.0), Vector3(2.20, 0.16, 1.40), m["comb_d"], 0.4, Vector3.ZERO, 24, 8)
			# honey puddles + stream
			for pd in [[0.48, 0.36], [-0.58, -0.30], [0.62, -0.44]]:
				MeshKit.sphere(bounce, Vector3(float(pd[0]), 0.0, float(pd[1])), Vector3(0.36, 0.055, 0.25), m["honey"], Vector3.ZERO, false, 20)
			MeshKit.soft_box(bounce, Vector3(0.48, -0.24, 0.96), Vector3(0.20, 0.20, 0.24), m["honey"], 0.6, Vector3.ZERO, 16, 8)
			MeshKit.sphere(bounce, Vector3(0.48, -0.36, 1.10), Vector3(0.11, 0.12, 0.10), m["honey_l"], Vector3.ZERO, true, 16)
			# back comb wall with 4 hexes + label
			MeshKit.soft_box(bounce, Vector3(0.0, 0.14, -0.94), Vector3(2.72, 0.34, 0.22), m["comb"], 0.34, Vector3.ZERO, 26, 10)
			_honey_comb_front(bounce, [-1.0, -0.68, 0.68, 1.0], 0.14, -0.82, m, 0.105)
			MeshKit.label(bounce, "HONEY & HUM", Vector3(0.0, 0.15, -0.818), 0.155, Color("#FFF0C4"), Vector3.ZERO, 0, Color("#4F2712"), true, true)
			_bee_jelly(bounce, -0.96, -0.94, 0.23, 0.60, wings, m)
			_bee_jelly(bounce, 0.96, -0.94, 0.23, 0.60, wings, m)
			_front_plaque(bounce, Vector3(0.0, -0.44, 1.16), "HONEY & HUM", 0.18, _c("#FFF0C4"), _c("#8A4E1E"), Vector2(1.00, 0.24), "honeycomb ramp", _c("#FFE08A"))
			p.add_box_collider(Vector3(2.40, 0.62, 1.56), Vector3(0.0, -0.31, -0.06))
			p.add_box_collider(Vector3(2.20, 0.32, 0.38), Vector3(0.0, -0.44, 0.93), 0, false, {"secondary": true})
			p.top_size = Vector2(2.42, 1.86)
		"bee-parade-ledge":
			# Wide honeycombed parade ledge, back shelf with three bee jellies, bunting and honey drips.
			MeshKit.soft_box(bounce, Vector3(0.0, -0.16, 0.0), Vector3(2.56, 0.32, 1.48), m["wood"], 0.34, Vector3.ZERO, 28, 10)
			MeshKit.extrude(bounce, Vector3(0.0, -0.03, 0.0), _ccw(MeshKit.rounded_rect_points(2.36, 1.28, 0.34, 8)), 0.06, m["wood_l"], Vector3.ZERO, true)
			for gz in [-0.58, 0.58]:
				for c3 in 5:
					_hex_cell(bounce, Vector3(-0.88 + 0.44 * float(c3), 0.0, gz), 0.105, m["honey_l"], m["comb_d"], 0.006)
			for hj in [-0.70, -0.26, 0.24, 0.68]:
				MeshKit.sphere(bounce, Vector3(hj, 0.002, 0.02 + 0.10 * signf(hj)), Vector3(0.26, 0.03, 0.17), m["honey"], Vector3.ZERO, false, 18)
			MeshKit.soft_box(bounce, Vector3(0.0, -0.42, 0.80), Vector3(2.56, 0.44, 0.16), m["comb"], 0.34, Vector3.ZERO, 24, 8)
			_honey_comb_front(bounce, [-0.96, -0.68, 0.68, 0.96], -0.42, 0.885, m, 0.105)
			_front_plaque(bounce, Vector3(0.0, -0.42, 0.90), "HONEY & HUM", 0.18, _c("#FFF0C4"), _c("#8A4E1E"), Vector2(0.92, 0.24), "bee parade ledge", _c("#FFE08A"))
			for sx3 in [-1.0, 1.0]:
				MeshKit.soft_box(bounce, Vector3(0.62 * sx3, -0.80, 0.42), Vector3(0.40, 0.14, 0.70), m["wood_d"], 0.42, Vector3.ZERO, 18, 8)
			# back shelf for the three bee jellies
			MeshKit.soft_box(bounce, Vector3(0.0, 0.11, -0.94), Vector3(2.62, 0.22, 0.44), m["comb_d"], 0.36, Vector3.ZERO, 26, 8)
			MeshKit.extrude(bounce, Vector3(0.0, 0.215, -0.94), _ccw(MeshKit.rounded_rect_points(2.58, 0.40, 0.13, 6)), 0.05, m["honey_l"], Vector3.ZERO, true)
			_bee_jelly(bounce, -0.82, -0.94, 0.30, 0.635, wings, m)
			_bee_jelly(bounce, 0.0, -0.94, 0.34, 0.635, wings, m)
			_bee_jelly(bounce, 0.82, -0.94, 0.30, 0.635, wings, m)
			# bunting posts + string + flags + banner
			for sx4 in [-1.0, 1.0]:
				MeshKit.cylinder(bounce, Vector3(1.24 * sx4, 0.52, -0.98), 0.045, 0.96, m["wood_d"], Vector3.ZERO, 0.045, 12)
				MeshKit.sphere(bounce, Vector3(1.24 * sx4, 1.0, -0.98), Vector3(0.075, 0.075, 0.075), m["honey"], Vector3.ZERO, false, 12)
			MeshKit.cylinder(bounce, Vector3(0.0, 0.92, -0.98), 0.018, 2.48, m["ink"], Vector3(0.0, 0.0, PI * 0.5), 0.018, 10)
			var fcols := [m["coral"], m["mint"], m["honey_l"], m["cream"], m["coral"], m["mint"]]
			for fi in 6:
				MeshKit.soft_box(bounce, Vector3(-0.95 + 0.38 * float(fi), 0.80, -0.975), Vector3(0.20, 0.20, 0.035), fcols[fi], 0.42, Vector3(0.0, 0.0, PI * 0.25), 14, 6, false)
			_front_plaque(bounce, Vector3(0.0, 0.83, -0.94), "BEE PARADE", 0.13, _c("#4F2712"), _c("#FFF0C4"), Vector2(0.78, 0.20))
			for dx2 in [-0.84, -0.30, 0.42, 0.88]:
				MeshKit.sphere(bounce, Vector3(dx2, -0.18, 0.86), Vector3(0.085, 0.11, 0.085), m["honey_l"], Vector3.ZERO, true, 14)
				MeshKit.cylinder(bounce, Vector3(dx2, -0.08, 0.86), 0.07, 0.16, m["honey_l"], Vector3.ZERO, 0.03, 12)
			p.add_box_collider(Vector3(2.46, 0.62, 1.46), Vector3(0.0, -0.31, 0.0))
			p.top_size = Vector2(2.46, 1.46)
		_:
			# bee-jelly-hop-pads: four striped bee-jelly buns in a 2x2 hop-pad cluster on honeycomb.
			MeshKit.extrude(bounce, Vector3(0.0, -0.79, 0.0), _ccw(MeshKit.rounded_rect_points(2.56, 2.02, 0.60, 8)), 0.16, m["comb_d"], Vector3.ZERO, true)
			MeshKit.extrude(bounce, Vector3(0.0, -0.70, 0.0), _ccw(MeshKit.rounded_rect_points(2.48, 1.94, 0.56, 8)), 0.08, m["comb"], Vector3.ZERO, true)
			_honey_comb_front(bounce, [-1.02, -0.72, 0.72, 1.02], -0.76, 0.99, m, 0.095)
			_front_plaque(bounce, Vector3(0.0, -0.75, 1.01), "HONEY & HUM", 0.17, _c("#FFF0C4"), _c("#8A4E1E"), Vector2(0.96, 0.22), "bee jelly hop pads", _c("#FFE08A"))
			_bee_jelly(bounce, -0.62, 0.42, 0.45, 0.0, wings, m)
			_bee_jelly(bounce, 0.62, 0.42, 0.46, 0.0, wings, m)
			_bee_jelly(bounce, -0.62, -0.42, 0.46, 0.0, wings, m)
			_bee_jelly(bounce, 0.62, -0.42, 0.45, 0.0, wings, m)
			MeshKit.sphere(bounce, Vector3(0.0, 0.008, 0.0), Vector3(0.24, 0.035, 0.20), m["honey_l"], Vector3.ZERO, false, 16)
			MeshKit.sphere(bounce, Vector3(0.0, -0.006, 0.86), Vector3(0.28, 0.04, 0.08), m["honey_l"], Vector3.ZERO, false, 14)
			p.add_cylinder_collider(0.46, 0.66, Vector3(-0.62, -0.33, 0.42))
			p.add_cylinder_collider(0.46, 0.66, Vector3(0.62, -0.33, 0.42), 0, {"secondary": true})
			p.add_cylinder_collider(0.46, 0.66, Vector3(-0.62, -0.33, -0.42), 0, {"secondary": true})
			p.add_cylinder_collider(0.45, 0.66, Vector3(0.62, -0.33, -0.42), 0, {"secondary": true})
			p.top_size = Vector2(2.16, 1.76)

# ===========================================================================
# 11 · Midnight Kitchen Appliances — toaster, chopping board, ladle bowl, counter
# ===========================================================================

static func _mid_mats() -> Dictionary:
	return {
		"navy": MeshKit.painted_wood("#2A2448", {"roughness": 0.48, "specular": 0.42}),
		"navy_l": MeshKit.glossy("#3C3568", {"roughness": 0.28, "clearcoat": 0.45}),
		"plum": MeshKit.paper("#5C4C86", {"roughness": 0.62}),
		"copper": MeshKit.mat("#F08A4B", {"roughness": 0.28, "metallic": 0.72, "specular": 0.82}),
		"copper_d": MeshKit.mat("#B85E30", {"roughness": 0.34, "metallic": 0.65}),
		"copper_l": MeshKit.mat("#FFB45C", {"roughness": 0.26, "metallic": 0.65}),
		"cream": MeshKit.paper("#FFE7C2", {"roughness": 0.78, "specular": 0.3}),
		"mint": MeshKit.glossy("#7FD8C4", {"roughness": 0.26}),
		"dark": MeshKit.paper("#17142B", {"roughness": 0.7}),
		"wood": MeshKit.painted_wood("#C58C58", {"roughness": 0.55, "specular": 0.36}),
		"wood_d": MeshKit.painted_wood("#8A5A3A", {"roughness": 0.6, "specular": 0.32}),
		"wood_l": MeshKit.painted_wood("#E0AE74", {"roughness": 0.52, "specular": 0.38}),
		"bread": MeshKit.paper("#F5D9A0", {"roughness": 0.86}),
		"crumb": MeshKit.paper("#E4B36A", {"roughness": 0.9}),
		"crust": MeshKit.paper("#B8742E", {"roughness": 0.84}),
		"butter": MeshKit.glossy("#FFE08A", {"roughness": 0.36}),
		"broth": MeshKit.glossy("#FFD9A0", {"roughness": 0.2, "clearcoat": 0.5}),
		"glow": MeshKit.mat("#FFB45C", {"emission": Color("#FFB45C"), "emission_energy": 1.7, "roughness": 0.4}),
		"steam": MeshKit.mat("#FFF4E6", {"roughness": 0.95, "transparent": true, "alpha": 0.34, "double_sided": true}),
		"steel": MeshKit.mat("#A9B4C2", {"roughness": 0.34, "metallic": 0.7}),
		"tomato": MeshKit.glossy("#E8453C", {"roughness": 0.24}),
		"peas": MeshKit.glossy("#7FC24A", {"roughness": 0.34}),
		"carrot": MeshKit.glossy("#FF9A3C", {"roughness": 0.36}),
		"ink": Color("#17142B"),
	}

static func _steam_wisps(parent: Node3D, pos: Vector3, m: Dictionary, big: bool = false) -> void:
	for i in 3:
		MeshKit.sphere(parent, pos + Vector3(0.05 * float(i) - 0.05, 0.10 + 0.13 * float(i), 0.03 * float(i % 2)), Vector3(0.11 + 0.035 * float(i), 0.15 + 0.04 * float(i), 0.10 + 0.03 * float(i)), m["steam"], Vector3.ZERO, false, 14)

static func _midnight_appliances(p: TactileProp, variant_id: String) -> void:
	var m := _mid_mats()
	var body := _group(p, "KitchenBody")
	var top := _top_group(p)
	match variant_id:
		"chopping-board-raft":
			# Thick butcher-block chopping board raft with juice groove, handle hole and knife/tomatoes.
			MeshKit.soft_box(body, Vector3(0.0, -0.19, 0.0), Vector3(2.46, 0.34, 1.70), m["wood"], 0.32, Vector3.ZERO, 28, 10)
			for i in 5:
				MeshKit.soft_box(top, Vector3(-0.90 + 0.45 * float(i), -0.025, 0.0), Vector3(0.46, 0.05, 1.56), m["wood_l"] if i % 2 == 0 else m["wood"], 0.34, Vector3.ZERO, 24, 8)
			for sz in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(0.0, 0.0, 0.70 * sz), Vector3(1.94, 0.03, 0.035), m["wood_d"], 0.5, Vector3.ZERO, 14, 5, false)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(1.02 * sx, 0.0, 0.0), Vector3(0.035, 0.03, 1.40), m["wood_d"], 0.5, Vector3.ZERO, 14, 5, false)
			# handle hole + grip
			MeshKit.cylinder(top, Vector3(-0.82, 0.012, 0.56), 0.105, 0.03, m["dark"], Vector3.ZERO, 0.105, 20, false)
			MeshKit.torus(top, Vector3(-0.82, 0.012, 0.56), 0.10, 0.15, m["wood_l"], Vector3.ZERO, false)
			# runner skids + copper straps
			for sz2 in [-1.0, 1.0]:
				MeshKit.soft_box(body, Vector3(0.0, -0.47, 0.48 * sz2), Vector3(2.05, 0.22, 0.26), m["wood_d"], 0.42, Vector3.ZERO, 22, 8)
				for sx2 in [-1.0, 1.0]:
					MeshKit.soft_box(body, Vector3(0.86 * sx2, -0.44, 0.48 * sz2), Vector3(0.12, 0.25, 0.29), m["copper"], 0.42, Vector3.ZERO, 14, 6)
			for sx3 in [-1.0, 1.0]:
				MeshKit.soft_box(body, Vector3(1.10 * sx3, -0.34, 0.0), Vector3(0.16, 0.20, 1.50), m["copper_d"], 0.42, Vector3.ZERO, 18, 8)
			# cleaver + tomatoes + herb at the back edge (outside walk collider)
			MeshKit.soft_box(body, Vector3(-0.52, 0.025, -0.82), Vector3(0.64, 0.04, 0.24), m["steel"], 0.32, Vector3.ZERO, 20, 6)
			MeshKit.soft_box(body, Vector3(-0.08, 0.035, -0.82), Vector3(0.32, 0.08, 0.11), m["wood_d"], 0.44, Vector3.ZERO, 16, 6)
			for sx4 in [-0.28, 0.20]:
				MeshKit.sphere(body, Vector3(0.78 + 0.12 * sx4, 0.085, -0.82 + 0.06 * sx4), Vector3(0.125, 0.115, 0.125), m["tomato"], Vector3.ZERO, true, 18)
			MeshKit.sphere(body, Vector3(0.74, 0.15, -0.82), Vector3(0.09, 0.03, 0.07), m["peas"], Vector3(0.0, 0.4, 0.2), false, 12)
			for i in 3:
				MeshKit.soft_box(body, Vector3(0.36 + 0.08 * float(i), 0.035, -0.83), Vector3(0.06, 0.035, 0.20), m["peas"], 0.5, Vector3(0.0, 0.5 * float(i), 0.0), 8, 4, false)
			_top_panel(top, Vector3(0.44, 0.024, 0.42), Vector2(0.80, 0.24), _c("#FFE7C2"), "PAW & PANTRY", _c("#17142B"), 0.12, "chopping board", _c("#7A4A2A"))
			_front_plaque(body, Vector3(0.0, -0.30, 0.90), "PAW & PANTRY", 0.20, _c("#FFE7C2"), _c("#2A2448"), Vector2(1.10, 0.28), "butcher block raft", _c("#FFB45C"))
			p.add_box_collider(Vector3(2.42, 0.52, 1.52), Vector3(0.0, -0.26, 0.0))
			p.top_size = Vector2(2.42, 1.52)
		"swinging-ladle-bridge":
			# Copper soup-bowl bridge: broth deck with floating veg, rim, timer dial and a swinging ladle on a post.
			var tr := MeshKit.torus(top, Vector3(0.0, -0.01, 0.0), 0.74, 0.92, m["copper"], Vector3.ZERO, true)
			tr.scale = Vector3(1.32, 1.0, 0.92)
			MeshKit.soft_box(top, Vector3(0.0, -0.07, 0.0), Vector3(2.28, 0.14, 1.52), m["broth"], 0.7, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(top, Vector3(0.0, -0.02, 0.0), Vector3(2.04, 0.05, 1.30), MeshKit.glossy("#FFE7BE", {"roughness": 0.18}), 0.75, Vector3.ZERO, 26, 8, false)
			for i in 4:
				var qx := -0.64 + 0.42 * float(i)
				MeshKit.soft_box(top, Vector3(qx, 0.022, -0.32 + 0.24 * float(i % 2)), Vector3(0.13, 0.06, 0.13), m["carrot"], 0.5, Vector3(0.0, 0.5 * float(i), 0.0), 12, 5, false)
			for i in 6:
				MeshKit.sphere(top, Vector3(-0.74 + 0.29 * float(i), 0.028, 0.36 - 0.20 * float(i % 3)), Vector3(0.058, 0.052, 0.058), m["peas"], Vector3.ZERO, false, 12)
			for i in 3:
				MeshKit.sphere(top, Vector3(0.42 - 0.34 * float(i), 0.024, -0.50 + 0.14 * float(i)), Vector3(0.085, 0.06, 0.085), MeshKit.glossy("#33202B", {"roughness": 0.14}), Vector3.ZERO, false, 14)
			for i in 2:
				MeshKit.soft_box(top, Vector3(-0.30 + 0.56 * float(i), 0.024, 0.26 + 0.2 * float(i)), Vector3(0.15, 0.06, 0.15), m["cream"], 0.5, Vector3(0.0, 0.4 * float(i), 0.0), 12, 5, false)
			# bowl underside, pedestal, feet
			MeshKit.soft_box(body, Vector3(0.0, -0.32, 0.0), Vector3(2.16, 0.36, 1.44), m["copper_d"], 0.55, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(body, Vector3(0.0, -0.66, 0.0), Vector3(1.50, 0.28, 1.0), m["navy"], 0.42, Vector3.ZERO, 22, 8)
			MeshKit.soft_box(body, Vector3(0.0, -0.84, 0.0), Vector3(1.94, 0.14, 1.22), m["copper"], 0.42, Vector3.ZERO, 22, 8)
			# timer dial on the bowl front
			MeshKit.cylinder(body, Vector3(0.56, -0.34, 0.72), 0.16, 0.08, m["copper"], Vector3(PI * 0.5, 0.0, 0.0), 0.16, 20)
			MeshKit.cylinder(body, Vector3(0.56, -0.34, 0.775), 0.125, 0.03, m["cream"], Vector3(PI * 0.5, 0.0, 0.0), 0.125, 20, false)
			MeshKit.soft_box(body, Vector3(0.56, -0.31, 0.80), Vector3(0.03, 0.09, 0.02), m["dark"], 0.4, Vector3(0.0, 0.0, 0.5), 8, 4, false)
			# ladle post + swinging ladle (state handles the pendulum motion)
			MeshKit.cylinder(body, Vector3(-1.08, -0.16, -0.84), 0.07, 1.28, m["copper"], Vector3.ZERO, 0.07, 16)
			MeshKit.soft_box(body, Vector3(-1.08, -0.80, -0.84), Vector3(0.36, 0.14, 0.36), m["copper_d"], 0.42, Vector3.ZERO, 18, 8)
			MeshKit.soft_box(body, Vector3(-1.02, 0.46, -0.84), Vector3(0.30, 0.07, 0.07), m["copper_l"], 0.44, Vector3.ZERO, 14, 6)
			var ln := _group(body, "Ladle", Vector3(-0.96, 0.46, -0.82))
			p.state["ladle_node"] = ln
			p.state["ladle_base_rot"] = -0.12
			MeshKit.soft_box(ln, Vector3(0.25, -0.275, 0.0), Vector3(0.74, 0.075, 0.075), m["copper"], 0.5, Vector3(0.0, 0.0, -0.83), 14, 6)
			MeshKit.sphere(ln, Vector3(0.52, -0.60, 0.0), Vector3(0.23, 0.14, 0.20), m["copper_l"], Vector3.ZERO, true, 20)
			MeshKit.sphere(ln, Vector3(0.52, -0.56, 0.0), Vector3(0.17, 0.045, 0.145), m["broth"], Vector3.ZERO, false, 16)
			MeshKit.sphere(ln, Vector3(0.0, 0.0, 0.0), Vector3(0.085, 0.085, 0.085), m["copper_d"], Vector3.ZERO, false, 14)
			_steam_wisps(body, Vector3(0.1, 0.02, -0.62), m)
			_steam_wisps(body, Vector3(-0.46, 0.02, -0.56), m)
			_front_plaque(body, Vector3(0.0, -0.34, 0.77), "PAW & PANTRY", 0.19, _c("#FFE7C2"), _c("#2A2448"), Vector2(1.02, 0.26), "swinging ladle bridge", _c("#FFB45C"))
			_top_panel(top, Vector3(-0.56, 0.022, 0.54), Vector2(0.60, 0.20), _c("#FFE7C2"), "MELLOW SOUP", _c("#17142B"), 0.095, "ladle bridge", _c("#8A5A3A"))
			p.add_box_collider(Vector3(2.42, 0.66, 1.56), Vector3(0.0, -0.33, 0.0))
			p.top_size = Vector2(2.42, 1.56)
		"counter-turn":
			# Deep midnight counter corner: glossy top, copper bullnose rim, glow strips, dials and kettle.
			MeshKit.soft_box(top, Vector3(0.0, -0.08, 0.0), Vector3(2.50, 0.16, 1.74), m["navy_l"], 0.42, Vector3.ZERO, 30, 12)
			for sz in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(0.0, 0.0, 0.89 * sz), Vector3(2.62, 0.10, 0.14), m["copper"], 0.44, Vector3.ZERO, 24, 8)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(1.27 * sx, 0.0, 0.0), Vector3(0.14, 0.10, 1.68), m["copper"], 0.44, Vector3.ZERO, 24, 8)
			MeshKit.torus(top, Vector3(0.0, 0.006, 0.10), 0.38, 0.44, m["copper"], Vector3.ZERO, false)
			MeshKit.paw(top, Vector3(0.0, 0.012, 0.10), 0.46, m["copper"])
			MeshKit.soft_box(top, Vector3(0.0, 0.014, 0.78), Vector3(2.12, 0.028, 0.05), m["glow"], 0.5, Vector3.ZERO, 16, 5, false)
			for sx2 in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(1.19 * sx2, 0.014, -0.10), Vector3(0.05, 0.028, 1.10), m["glow"], 0.5, Vector3.ZERO, 16, 5, false)
			for rx in [-0.86, 0.86]:
				for rz in [-0.48, 0.48]:
					_rivet(top, Vector3(rx, 0.0, rz), 0.05, m["copper_l"], "top")
			# cabinet body + panels + handles
			MeshKit.soft_box(body, Vector3(0.0, -0.42, 0.0), Vector3(2.40, 0.66, 1.62), m["navy"], 0.38, Vector3.ZERO, 28, 12)
			for px in [-0.58, 0.58]:
				MeshKit.soft_box(body, Vector3(px, -0.42, 0.82), Vector3(0.94, 0.42, 0.05), m["plum"], 0.42, Vector3.ZERO, 22, 8, false)
				MeshKit.cylinder(body, Vector3(px, -0.23, 0.86), 0.034, 0.42, m["copper"], Vector3(0.0, 0.0, PI * 0.5), 0.034, 14)
			MeshKit.soft_box(body, Vector3(0.0, -0.82, 0.0), Vector3(2.30, 0.14, 1.50), m["dark"], 0.4, Vector3.ZERO, 24, 8)
			for sx3 in [-1.0, 1.0]:
				for sz3 in [-1.0, 1.0]:
					MeshKit.sphere(body, Vector3(1.02 * sx3, -0.90, 0.64 * sz3), Vector3(0.10, 0.07, 0.10), m["copper"], Vector3.ZERO, false, 12)
			# mint display + timer dial on the front
			MeshKit.soft_box(body, Vector3(-0.58, -0.42, 0.855), Vector3(0.54, 0.24, 0.045), m["dark"], 0.42, Vector3.ZERO, 20, 8, false)
			MeshKit.label(body, "00:60", Vector3(-0.58, -0.42, 0.887), 0.155, Color("#7FD8C4"), Vector3.ZERO, 0, Color("#17142B"), true, true)
			MeshKit.cylinder(body, Vector3(0.58, -0.42, 0.85), 0.165, 0.07, m["copper"], Vector3(PI * 0.5, 0.0, 0.0), 0.165, 20)
			MeshKit.cylinder(body, Vector3(0.58, -0.42, 0.90), 0.125, 0.03, m["cream"], Vector3(PI * 0.5, 0.0, 0.0), 0.125, 20, false)
			MeshKit.soft_box(body, Vector3(0.58, -0.39, 0.925), Vector3(0.03, 0.09, 0.02), m["dark"], 0.4, Vector3(0.0, 0.0, -0.6), 8, 4, false)
			# backsplash + copper kettle + mint mug at the back edge
			MeshKit.soft_box(top, Vector3(0.0, 0.12, -0.86), Vector3(2.56, 0.24, 0.12), m["copper"], 0.42, Vector3.ZERO, 24, 8)
			MeshKit.soft_box(top, Vector3(0.0, 0.10, -0.84), Vector3(2.46, 0.18, 0.10), m["navy"], 0.4, Vector3.ZERO, 22, 8, false)
			MeshKit.sphere(top, Vector3(-0.86, 0.24, -0.84), Vector3(0.24, 0.22, 0.24), m["copper"], Vector3.ZERO, true, 22)
			MeshKit.cylinder(top, Vector3(-0.62, 0.28, -0.84), 0.055, 0.26, m["copper"], Vector3(0.0, 0.0, -0.9), 0.03, 14)
			MeshKit.torus(top, Vector3(-0.86, 0.46, -0.84), 0.15, 0.21, m["copper_d"], Vector3(PI * 0.5, 0.0, 0.0), false)
			MeshKit.sphere(top, Vector3(-0.86, 0.49, -0.84), Vector3(0.05, 0.04, 0.05), m["cream"], Vector3.ZERO, false, 12)
			MeshKit.cylinder(top, Vector3(0.86, 0.13, -0.84), 0.115, 0.26, m["mint"], Vector3.ZERO, 0.115, 20)
			MeshKit.torus(top, Vector3(0.98, 0.13, -0.84), 0.06, 0.10, m["mint"], Vector3(0.0, 0.0, PI * 0.5), false)
			_top_panel(top, Vector3(-0.62, 0.022, 0.50), Vector2(0.66, 0.22), _c("#FFE7C2"), "PAW & PANTRY", _c("#17142B"), 0.10, "counter turn", _c("#7A4A2A"))
			_front_plaque(body, Vector3(0.0, -0.72, 0.84), "PAW & PANTRY", 0.16, _c("#FFE7C2"), _c("#5C4C86"), Vector2(0.90, 0.21), "midnight counter", _c("#FFB45C"))
			p.add_box_collider(Vector3(2.48, 0.86, 1.64), Vector3(0.0, -0.43, 0.0))
			p.top_size = Vector2(2.48, 1.64)
		_:
			# toast-pop-up-pad: retro enamel toaster with copper trim, dials, lever and two pop-up toast slices.
			MeshKit.soft_box(body, Vector3(0.0, -0.44, 0.0), Vector3(2.26, 0.72, 1.42), m["navy"], 0.42, Vector3.ZERO, 28, 12)
			MeshKit.soft_box(body, Vector3(0.0, -0.11, 0.0), Vector3(2.31, 0.11, 1.46), m["copper"], 0.42, Vector3.ZERO, 26, 8)
			MeshKit.soft_box(body, Vector3(0.0, -0.84, 0.0), Vector3(2.20, 0.10, 1.38), m["copper_d"], 0.42, Vector3.ZERO, 24, 8)
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					MeshKit.sphere(body, Vector3(0.96 * sx, -0.90, 0.58 * sz), Vector3(0.10, 0.07, 0.10), m["copper"], Vector3.ZERO, false, 12)
			MeshKit.soft_box(body, Vector3(1.15, -0.46, 0.34), Vector3(0.07, 0.42, 0.12), m["dark"], 0.44, Vector3.ZERO, 14, 6)
			MeshKit.soft_box(body, Vector3(1.20, -0.48, 0.34), Vector3(0.12, 0.14, 0.20), m["copper_l"], 0.46, Vector3.ZERO, 16, 6)
			MeshKit.cylinder(body, Vector3(0.74, -0.50, 0.72), 0.135, 0.07, m["copper"], Vector3(PI * 0.5, 0.0, 0.0), 0.135, 20)
			MeshKit.cylinder(body, Vector3(0.74, -0.50, 0.765), 0.10, 0.03, m["cream"], Vector3(PI * 0.5, 0.0, 0.0), 0.10, 20, false)
			_front_plaque(body, Vector3(-0.34, -0.52, 0.745), "PAW & PANTRY", 0.18, _c("#FFE7C2"), _c("#2A2448"), Vector2(0.96, 0.25), "toast club · 2 slice", _c("#FFB45C"))
			# cream enamel top rim, dark deck, slots
			for sz2 in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(0.0, -0.05, 0.68 * sz2), Vector3(2.36, 0.10, 0.14), m["cream"], 0.42, Vector3.ZERO, 24, 8)
			for sx2 in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(1.11 * sx2, -0.05, 0.0), Vector3(0.14, 0.10, 1.36), m["cream"], 0.42, Vector3.ZERO, 24, 8)
			MeshKit.soft_box(top, Vector3(0.0, -0.058, 0.0), Vector3(2.08, 0.08, 1.22), m["dark"], 0.4, Vector3.ZERO, 24, 8, false)
			# toast slices (toast_node is what TactileProp pops on landing)
			var toast := _group(top, "Toast")
			p.state["toast_node"] = toast
			p.state["toast_base_y"] = 0.0
			for sx4 in [-0.52, 0.52]:
				MeshKit.extrude(toast, Vector3(sx4, -0.105, 0.0), _ccw(MeshKit.rounded_rect_points(0.80, 1.00, 0.22, 8)), 0.18, m["crust"], Vector3.ZERO, true)
				MeshKit.extrude(toast, Vector3(sx4, -0.025, 0.0), _ccw(MeshKit.rounded_rect_points(0.68, 0.88, 0.16, 8)), 0.06, m["bread"], Vector3.ZERO, true)
				MeshKit.soft_box(toast, Vector3(sx4, 0.008, 0.02), Vector3(0.52, 0.03, 0.68), m["crumb"], 0.55, Vector3.ZERO, 18, 6, false)
				MeshKit.soft_box(toast, Vector3(sx4 + 0.02, 0.03, -0.06), Vector3(0.22, 0.035, 0.22), m["butter"], 0.5, Vector3.ZERO, 14, 6, false)
			_top_panel(top, Vector3(0.0, -0.012, 0.555), Vector2(0.92, 0.20), _c("#FFE7C2"), "TOAST CLUB", _c("#17142B"), 0.105, "pop-up · 2 slice", _c("#7A4A2A"))
			p.add_box_collider(Vector3(2.34, 0.72, 1.46), Vector3(0.0, -0.36, 0.0))
			p.top_size = Vector2(2.34, 1.46)

# ===========================================================================
# 12 · Boiler Steam & Valves — riveted steel, brass valves, gauges, vents
# ===========================================================================

static func _boiler_mats() -> Dictionary:
	return {
		"steel": MeshKit.mat("#6A7282", {"roughness": 0.38, "metallic": 0.75, "specular": 0.75}),
		"steel_l": MeshKit.mat("#A7B0BE", {"roughness": 0.32, "metallic": 0.7, "specular": 0.7}),
		"steel_d": MeshKit.mat("#3E4456", {"roughness": 0.5, "metallic": 0.6}),
		"iron": MeshKit.mat("#2F3142", {"roughness": 0.55, "metallic": 0.55}),
		"iron_l": MeshKit.mat("#464A60", {"roughness": 0.5, "metallic": 0.5}),
		"brass": MeshKit.mat("#E8B24A", {"roughness": 0.28, "metallic": 0.8, "specular": 0.85}),
		"brass_l": MeshKit.mat("#FFD77A", {"roughness": 0.24, "metallic": 0.75}),
		"yellow": MeshKit.paper("#FFD23F", {"roughness": 0.6}),
		"ink": MeshKit.paper("#2A2430", {"roughness": 0.7}),
		"ember": MeshKit.mat("#FF7A36", {"emission": Color("#FF6A3A"), "emission_energy": 1.9, "roughness": 0.4}),
		"ember_d": MeshKit.mat("#D94A22", {"emission": Color("#FF6A3A"), "emission_energy": 1.2, "roughness": 0.5}),
		"glow": MeshKit.mat("#FFB04A", {"emission": Color("#FF8A2A"), "emission_energy": 1.5, "roughness": 0.4}),
		"face": MeshKit.paper("#FFF0D4", {"roughness": 0.5}),
		"needle": MeshKit.mat("#E8452E", {"roughness": 0.4, "emission": Color("#E8452E"), "emission_energy": 0.8}),
		"cream": MeshKit.paper("#FFE1B0", {"roughness": 0.76}),
		"steam": MeshKit.mat("#FFF4E6", {"roughness": 0.95, "transparent": true, "alpha": 0.34, "double_sided": true}),
		"copper": MeshKit.mat("#C96A3A", {"roughness": 0.3, "metallic": 0.72}),
		"broth": MeshKit.glossy("#FFD9A0", {"roughness": 0.2}),
	}

static func _boiler_gauge(parent: Node3D, pos: Vector3, radius: float, m: Dictionary) -> Node3D:
	MeshKit.cylinder(parent, pos + Vector3(0.0, 0.0, -0.035), radius, 0.10, m["brass"], Vector3(PI * 0.5, 0.0, 0.0), radius, 24)
	MeshKit.cylinder(parent, pos + Vector3(0.0, 0.0, 0.022), radius * 0.84, 0.03, m["face"], Vector3(PI * 0.5, 0.0, 0.0), radius * 0.84, 24, false)
	MeshKit.torus(parent, pos + Vector3(0.0, 0.0, 0.04), radius * 0.82, radius * 0.96, m["brass_l"], Vector3(PI * 0.5, 0.0, 0.0), false)
	for i in 7:
		var a := -2.1 + 0.7 * float(i)
		MeshKit.soft_box(parent, pos + Vector3(sin(a) * radius * 0.62, cos(a) * radius * 0.62, 0.046), Vector3(radius * 0.07, radius * 0.17, 0.016), m["ink"], 0.4, Vector3(0.0, 0.0, -a), 8, 4, false)
	var needle := Node3D.new()
	needle.name = "GaugeNeedle"
	parent.add_child(needle)
	needle.position = pos + Vector3(0.0, 0.0, 0.058)
	needle.rotation.z = -0.35
	MeshKit.soft_box(needle, Vector3(0.0, radius * 0.36, 0.0), Vector3(radius * 0.09, radius * 0.76, 0.02), m["needle"], 0.45, Vector3.ZERO, 8, 4, false)
	MeshKit.sphere(needle, Vector3.ZERO, Vector3(radius * 0.13, radius * 0.13, 0.03), m["brass_l"], Vector3.ZERO, false, 12)
	return needle

static func _boiler_valve(parent: Node3D, pos: Vector3, radius: float, m: Dictionary) -> Node3D:
	var v := Node3D.new()
	v.name = "ValveWheel"
	parent.add_child(v)
	v.position = pos
	MeshKit.torus(v, Vector3.ZERO, radius - 0.085, radius, m["brass"], Vector3.ZERO, true)
	for i in 5:
		MeshKit.soft_box(v, Vector3.ZERO, Vector3(radius * 1.72, 0.05, 0.07), m["brass_l"], 0.45, Vector3(0.0, PI * float(i) / 5.0, 0.0), 12, 5, false)
	MeshKit.cylinder(v, Vector3(0.0, 0.02, 0.0), 0.085, 0.2, m["brass_l"], Vector3.ZERO, 0.075, 16)
	MeshKit.sphere(v, Vector3(0.0, 0.13, 0.0), Vector3(0.07, 0.05, 0.07), m["brass"], Vector3.ZERO, false, 12)
	for i in 4:
		var a := TAU * float(i) / 4.0 + 0.4
		MeshKit.sphere(v, Vector3(cos(a) * (radius - 0.04), 0.03, sin(a) * (radius - 0.04)), Vector3(0.04, 0.035, 0.04), m["brass_l"], Vector3.ZERO, false, 10)
	return v

static func _boiler_vent(parent: Node3D, pos: Vector3, m: Dictionary) -> void:
	MeshKit.torus(parent, pos + Vector3(0.0, 0.012, 0.0), 0.10, 0.17, m["brass"], Vector3.ZERO, false)
	MeshKit.cylinder(parent, pos + Vector3(0.0, 0.008, 0.0), 0.095, 0.03, m["ink"], Vector3.ZERO, 0.095, 18, false)
	for i in 3:
		MeshKit.sphere(parent, pos + Vector3(0.04 * float(i) - 0.04, 0.12 + 0.11 * float(i), 0.02 * float(i)), Vector3(0.085 + 0.03 * float(i), 0.12 + 0.035 * float(i), 0.08 + 0.025 * float(i)), m["steam"], Vector3.ZERO, false, 12)

static func _boiler_glow_strip(parent: Node3D, pos: Vector3, size: Vector3, m: Dictionary) -> void:
	MeshKit.soft_box(parent, pos, size, m["glow"], 0.42, Vector3.ZERO, 16, 6, false)

static func _boiler_steam_valves(p: TactileProp, variant_id: String) -> void:
	var m := _boiler_mats()
	var rock := _group(p, "BoilerRock")
	var top := _group(rock, "BoilerTop")
	p.state["rock_node"] = rock
	p.state["top_node"] = top
	var vent_local := Vector3(-0.76, 0.0, 0.46)
	var needle: Node3D
	match variant_id:
		"valve-wheel-turn":
			# Square riveted platform dominated by a giant horizontal brass valve wheel on a pipe.
			MeshKit.soft_box(rock, Vector3(0.0, -0.33, 0.0), Vector3(2.36, 0.66, 1.62), m["steel_d"], 0.32, Vector3.ZERO, 28, 12)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(0.58 * sx, -0.03, 0.0), Vector3(1.10, 0.06, 1.46), m["steel_l"], 0.3, Vector3.ZERO, 24, 8)
			MeshKit.soft_box(top, Vector3(0.0, -0.045, 0.0), Vector3(0.035, 0.05, 1.46), m["iron"], 0.4, Vector3.ZERO, 12, 5, false)
			_hazard_top_strip(top, Vector3(0.0, 0.0, 0.72), 2.16, 0.11, m["yellow"], m["ink"], 0.03)
			for sz in [-1.0, 1.0]:
				MeshKit.soft_box(rock, Vector3(0.0, -0.12, 0.825 * sz), Vector3(2.28, 0.22, 0.10), m["steel"], 0.34, Vector3.ZERO, 20, 8)
			_rivet_row(rock, Vector3(-1.02, -0.11, 0.835), Vector3(1.02, -0.11, 0.835), 9, 0.04, m["steel_l"])
			_rivet_row(rock, Vector3(-1.02, -0.56, 0.835), Vector3(1.02, -0.56, 0.835), 9, 0.04, m["steel_l"])
			for rx in [-0.96, 0.96]:
				for rz in [-0.64, 0.64]:
					_rivet(top, Vector3(rx, 0.0, rz), 0.045, m["brass_l"], "top")
			_boiler_glow_strip(rock, Vector3(0.0, -0.02, 0.835), Vector3(2.0, 0.045, 0.04), m)
			# valve wheel on a pipe at the back (animates with rotation.y)
			MeshKit.cylinder(rock, Vector3(0.35, -0.32, -0.88), 0.10, 0.72, m["brass"], Vector3.ZERO, 0.10, 18)
			MeshKit.cylinder(rock, Vector3(0.35, 0.03, -0.88), 0.19, 0.07, m["brass_l"], Vector3.ZERO, 0.19, 22)
			MeshKit.soft_box(rock, Vector3(0.35, -0.50, -0.83), Vector3(0.46, 0.10, 0.26), m["brass"], 0.42, Vector3.ZERO, 18, 8)
			p.state["valve_node"] = _boiler_valve(rock, Vector3(0.35, 0.36, -0.88), 0.44, m)
			# gauge on the front-left face
			needle = _boiler_gauge(rock, Vector3(-0.58, -0.30, 0.845), 0.25, m)
			MeshKit.cylinder(rock, Vector3(-0.58, -0.02, 0.85), 0.05, 0.16, m["brass"], Vector3.ZERO, 0.05, 14)
			_front_plaque(rock, Vector3(0.52, -0.33, 0.84), "LARRY'S BOILER", 0.155, _c("#FFE1B0"), _c("#2A2A3E"), Vector2(0.86, 0.24), "valve 03 · turn it", _c("#FFD23F"))
			_boiler_vent(top, vent_local, m)
			# warm corner bolts + side pipes
			for sx2 in [-1.0, 1.0]:
				MeshKit.cylinder(rock, Vector3(1.19 * sx2, -0.42, 0.0), 0.09, 1.30, m["copper"], Vector3(PI * 0.5, 0.0, 0.0), 0.09, 16)
				MeshKit.soft_box(rock, Vector3(1.19 * sx2, -0.42, 0.0), Vector3(0.14, 0.10, 1.48), m["brass"], 0.42, Vector3.ZERO, 18, 6, false)
			p.add_box_collider(Vector3(2.34, 0.66, 1.62), Vector3(0.0, -0.33, 0.0))
			p.top_size = Vector2(2.34, 1.62)
		"boiler-ledge":
			# Riveted horizontal boiler tank with a flat steel ledge, furnace door glow and valve/gauge pair.
			MeshKit.cylinder(rock, Vector3(0.0, -0.505, -0.04), 0.50, 2.28, m["steel"], Vector3(0.0, 0.0, PI * 0.5), 0.50, 32)
			for sx in [-1.0, 1.0]:
				MeshKit.cylinder(rock, Vector3(1.16 * sx, -0.46, -0.04), 0.54, 0.11, m["brass"], Vector3(0.0, 0.0, PI * 0.5), 0.54, 28)
				MeshKit.soft_box(rock, Vector3(0.82 * sx, -0.94, -0.02), Vector3(0.52, 0.14, 0.96), m["iron"], 0.42, Vector3.ZERO, 22, 8)
			for rx2 in [-0.82, -0.41, 0.0, 0.41, 0.82]:
				_rivet(rock, Vector3(rx2, -0.62, 0.445), 0.045, m["steel_l"], "z")
				_rivet(rock, Vector3(rx2, -0.28, 0.43), 0.045, m["steel_l"], "z")
			MeshKit.soft_box(top, Vector3(0.0, -0.08, 0.0), Vector3(2.44, 0.16, 1.52), m["steel_l"], 0.3, Vector3.ZERO, 26, 10)
			for sx2 in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(0.56 * sx2, -0.025, 0.0), Vector3(1.10, 0.05, 1.36), m["steel"], 0.34, Vector3.ZERO, 22, 8)
			MeshKit.soft_box(top, Vector3(0.0, -0.03, 0.0), Vector3(0.035, 0.05, 1.36), m["iron"], 0.4, Vector3.ZERO, 12, 5, false)
			_hazard_top_strip(top, Vector3(0.0, 0.0, 0.68), 2.20, 0.10, m["yellow"], m["ink"], 0.03)
			_boiler_glow_strip(rock, Vector3(0.0, -0.105, 0.755), Vector3(2.14, 0.045, 0.04), m)
			for rx3 in [-0.98, 0.98]:
				for rz2 in [-0.60, 0.60]:
					_rivet(top, Vector3(rx3, 0.0, rz2), 0.045, m["brass_l"], "top")
			# furnace door glow on the boiler front
			MeshKit.soft_box(rock, Vector3(0.0, -0.54, 0.455), Vector3(0.86, 0.36, 0.08), m["iron"], 0.36, Vector3.ZERO, 22, 8)
			for i in 3:
				MeshKit.soft_box(rock, Vector3(0.0, -0.44 - 0.09 * float(i), 0.50), Vector3(0.62, 0.045, 0.05), m["ember"], 0.45, Vector3.ZERO, 14, 5, false)
			for sx3 in [-1.0, 1.0]:
				MeshKit.soft_box(rock, Vector3(0.42 * sx3, -0.54, 0.49), Vector3(0.07, 0.38, 0.09), m["brass"], 0.42, Vector3.ZERO, 14, 6)
			# valve at back-left, gauge at front-right
			MeshKit.cylinder(rock, Vector3(-0.86, 0.02, -0.72), 0.085, 0.34, m["brass"], Vector3.ZERO, 0.085, 16)
			MeshKit.cylinder(rock, Vector3(-0.86, 0.03, -0.72), 0.18, 0.07, m["brass_l"], Vector3.ZERO, 0.18, 20)
			p.state["valve_node"] = _boiler_valve(rock, Vector3(-0.86, 0.30, -0.72), 0.32, m)
			needle = _boiler_gauge(rock, Vector3(0.78, -0.36, 0.49), 0.21, m)
			_front_plaque(rock, Vector3(0.0, -0.38, 0.50), "LARRY'S BOILER", 0.14, _c("#FFE1B0"), _c("#2A2A3E"), Vector2(0.72, 0.20), "ledge 02", _c("#FFD23F"))
			_boiler_vent(top, vent_local, m)
			_top_panel(top, Vector3(0.20, 0.022, 0.34), Vector2(0.86, 0.24), _c("#FFE1B0"), "LARRY'S BOILER", _c("#2A2A3E"), 0.125, "boiler ledge", _c("#7A5A2A"))
			p.add_box_collider(Vector3(2.46, 0.72, 1.56), Vector3(0.0, -0.36, 0.0))
			p.top_size = Vector2(2.46, 1.56)
		"furnace-grate":
			# Cast-iron furnace grate: glowing ember bed under steel bars, hazard edge, gauge and valve.
			MeshKit.soft_box(rock, Vector3(0.0, -0.12, 0.0), Vector3(2.36, 0.22, 1.68), m["iron"], 0.34, Vector3.ZERO, 26, 8)
			MeshKit.soft_box(rock, Vector3(0.0, -0.115, 0.0), Vector3(2.10, 0.10, 1.42), m["ember_d"], 0.42, Vector3.ZERO, 22, 6, false)
			MeshKit.soft_box(rock, Vector3(0.0, -0.53, 0.0), Vector3(2.28, 0.42, 1.58), m["iron_l"], 0.36, Vector3.ZERO, 26, 10)
			MeshKit.soft_box(rock, Vector3(0.0, -0.78, 0.0), Vector3(2.30, 0.10, 1.60), m["iron"], 0.4, Vector3.ZERO, 22, 8)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(rock, Vector3(0.96 * sx, -0.86, 0.44), Vector3(0.36, 0.14, 0.62), m["steel_d"], 0.42, Vector3.ZERO, 18, 6)
			for i in 8:
				var gx := -0.98 + 0.28 * float(i)
				MeshKit.soft_box(top, Vector3(gx, -0.06, 0.0), Vector3(0.18, 0.12, 1.46), m["steel_l"], 0.32, Vector3.ZERO, 20, 8)
				MeshKit.soft_box(top, Vector3(gx, -0.068, 0.0), Vector3(0.14, 0.06, 1.38), m["steel"], 0.45, Vector3.ZERO, 16, 5, false)
			for i in 7:
				MeshKit.soft_box(top, Vector3(-0.84 + 0.28 * float(i), -0.07, 0.0), Vector3(0.085, 0.035, 1.34), m["ember"], 0.45, Vector3.ZERO, 10, 4, false)
			_hazard_top_strip(top, Vector3(0.0, 0.0, 0.80), 2.26, 0.10, m["yellow"], m["ink"], 0.045)
			for sx2 in [-1.0, 1.0]:
				MeshKit.soft_box(top, Vector3(1.14 * sx2, 0.01, 0.0), Vector3(0.08, 0.05, 1.50), m["steel"], 0.42, Vector3.ZERO, 18, 6)
				MeshKit.soft_box(rock, Vector3(1.155 * sx2, -0.02, 0.80), Vector3(0.06, 0.07, 0.10), m["glow"], 0.45, Vector3.ZERO, 12, 4, false)
			for i in 4:
				var frx := -0.78 + 0.52 * float(i)
				MeshKit.soft_box(rock, Vector3(frx, -0.42, 0.80), Vector3(0.16, 0.22, 0.05), m["ember"], 0.45, Vector3.ZERO, 14, 5, false)
				MeshKit.soft_box(rock, Vector3(frx, -0.42, 0.815), Vector3(0.035, 0.26, 0.035), m["iron"], 0.45, Vector3.ZERO, 10, 4, false)
			# valve at back-left corner, gauge on the front-right
			MeshKit.cylinder(rock, Vector3(-0.82, 0.02, -0.72), 0.08, 0.32, m["brass"], Vector3.ZERO, 0.08, 16)
			MeshKit.cylinder(rock, Vector3(-0.82, 0.03, -0.72), 0.17, 0.07, m["brass_l"], Vector3.ZERO, 0.17, 20)
			p.state["valve_node"] = _boiler_valve(rock, Vector3(-0.82, 0.30, -0.72), 0.30, m)
			needle = _boiler_gauge(rock, Vector3(0.86, -0.42, 0.805), 0.19, m)
			_front_plaque(rock, Vector3(-0.10, -0.38, 0.805), "LARRY'S BOILER", 0.14, _c("#FFE1B0"), _c("#2A2A3E"), Vector2(1.10, 0.22), "grate 07 · mind the heat", _c("#FFD23F"))
			_boiler_vent(top, vent_local, m)
			p.add_box_collider(Vector3(2.34, 0.66, 1.62), Vector3(0.0, -0.33, 0.0))
			p.top_size = Vector2(2.34, 1.62)
		_:
			# steam-pulse-platform: round riveted steel island with glowing rim, valve, gauge and vent.
			MeshKit.cylinder(rock, Vector3(0.0, -0.66, 0.0), 1.10, 0.14, m["iron"], Vector3.ZERO, 1.10, 36)
			MeshKit.cylinder(rock, Vector3(0.0, -0.36, 0.0), 1.06, 0.60, m["steel"], Vector3.ZERO, 1.06, 36)
			MeshKit.cylinder(rock, Vector3(0.0, -0.44, 0.0), 1.075, 0.13, m["yellow"], Vector3.ZERO, 1.075, 36)
			for i in 8:
				var a := -1.15 + 0.33 * float(i)
				MeshKit.soft_box(rock, Vector3(sin(a) * 1.075, -0.44, cos(a) * 1.075), Vector3(0.09, 0.135, 0.025), m["ink"], 0.45, Vector3(0.0, a, 0.0), 8, 4, false)
			MeshKit.cylinder(top, Vector3(0.0, -0.16, 0.0), 1.04, 0.30, m["steel_l"], Vector3.ZERO, 1.04, 36)
			MeshKit.cylinder(top, Vector3(0.0, -0.025, 0.0), 0.90, 0.05, m["steel"], Vector3.ZERO, 0.90, 36, false)
			MeshKit.torus(top, Vector3(0.0, 0.0, 0.0), 0.80, 0.88, m["glow"], Vector3.ZERO, false)
			for i in 12:
				var a2 := TAU * float(i) / 12.0 + 0.13
				_rivet(top, Vector3(cos(a2) * 0.955, 0.0, sin(a2) * 0.955), 0.045, m["brass_l"], "top")
				_rivet(rock, Vector3(cos(a2) * 1.065, -0.24, sin(a2) * 1.065), 0.04, m["steel_l"], "z")
			MeshKit.cylinder(top, Vector3(0.0, 0.02, 0.0), 0.16, 0.05, m["brass"], Vector3.ZERO, 0.16, 20)
			MeshKit.paw(top, Vector3(-0.44, 0.012, 0.28), 0.34, m["steel_d"], Vector3(0.0, 0.3, 0.0))
			# valve at back-left + gauge at back-right on pipes
			MeshKit.cylinder(rock, Vector3(-0.62, -0.24, -0.90), 0.085, 1.02, m["brass"], Vector3.ZERO, 0.085, 16)
			MeshKit.soft_box(rock, Vector3(-0.62, -0.44, -0.84), Vector3(0.16, 0.10, 0.30), m["brass"], 0.42, Vector3.ZERO, 16, 6)
			p.state["valve_node"] = _boiler_valve(rock, Vector3(-0.62, 0.30, -0.90), 0.26, m)
			MeshKit.cylinder(rock, Vector3(0.66, -0.22, -0.88), 0.07, 0.86, m["brass"], Vector3.ZERO, 0.07, 14)
			MeshKit.soft_box(rock, Vector3(0.66, -0.06, -0.80), Vector3(0.12, 0.08, 0.26), m["brass"], 0.42, Vector3.ZERO, 14, 6)
			needle = _boiler_gauge(rock, Vector3(0.66, 0.18, -0.78), 0.20, m)
			_boiler_vent(top, vent_local, m)
			_front_plaque(rock, Vector3(0.0, -0.44, 1.075), "LARRY'S BOILER", 0.15, _c("#FFE1B0"), _c("#2A2A3E"), Vector2(0.96, 0.25), "steam · 40 PSI", _c("#FFD23F"))
			_top_panel(top, Vector3(0.0, 0.022, 0.44), Vector2(0.84, 0.23), _c("#FFE1B0"), "LARRY'S BOILER", _c("#2A2A3E"), 0.12, "steam pulse platform", _c("#7A5A2A"))
			p.add_cylinder_collider(1.0, 0.66, Vector3(0.0, -0.33, 0.0))
			p.top_size = Vector2(2.06, 2.06)
	p.state["gauge_needle"] = needle
	p.state["vent_local"] = vent_local

# ===========================================================================
# 13 · Boiler Hot Plates — moving plate, staggered heat plates, ladle relay, finale
# ===========================================================================

static func _boiler_hot_plates(p: TactileProp, variant_id: String) -> void:
	var m := _boiler_mats()
	var rock := _group(p, "PlateRock")
	p.state["rock_node"] = rock
	match variant_id:
		"moving-boiler-plate":
			# Animatable main landing; visuals live inside the collider body so deck glides with it.
			var body: PhysicsBody3D = p.add_box_collider(Vector3(2.3, 0.5, 1.6), Vector3(0.0, -0.25, 0.0), 0, true)
			p.state["moving_collider"] = body
			p.state["moving_base_x"] = 0.0
			p.state["moving_amp"] = 0.25
			# static rails under the gliding plate
			var rails := _group(p, "Rails")
			for sz in [-1.0, 1.0]:
				MeshKit.soft_box(rails, Vector3(0.0, -0.56, 0.52 * sz), Vector3(2.96, 0.12, 0.14), m["steel_d"], 0.36, Vector3.ZERO, 22, 8)
				MeshKit.soft_box(rails, Vector3(0.0, -0.555, 0.52 * sz), Vector3(2.90, 0.035, 0.07), m["brass"], 0.45, Vector3.ZERO, 18, 5, false)
				for ex in [-1.46, 1.46]:
					MeshKit.soft_box(rails, Vector3(ex, -0.50, 0.52 * sz), Vector3(0.14, 0.24, 0.24), m["yellow"], 0.4, Vector3.ZERO, 14, 6)
			for tx in [-1.1, -0.37, 0.37, 1.1]:
				MeshKit.soft_box(rails, Vector3(tx, -0.68, 0.0), Vector3(0.18, 0.10, 1.36), m["iron"], 0.4, Vector3.ZERO, 18, 6)
			# visual deck: child of collider body, lifted 0.25 so its top sits at prop y = 0
			var deck := Node3D.new()
			deck.name = "DeckVisual"
			body.add_child(deck)
			deck.position = Vector3(0.0, 0.25, 0.0)
			p.state["rock_node"] = deck
			MeshKit.soft_box(deck, Vector3(0.0, -0.08, 0.0), Vector3(2.24, 0.16, 1.54), m["steel_l"], 0.32, Vector3.ZERO, 28, 10)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(deck, Vector3(0.54 * sx, -0.02, 0.0), Vector3(1.02, 0.06, 1.36), m["steel"], 0.34, Vector3.ZERO, 22, 8)
			MeshKit.soft_box(deck, Vector3(0.0, -0.032, 0.0), Vector3(0.035, 0.05, 1.36), m["iron"], 0.4, Vector3.ZERO, 12, 5, false)
			_hazard_top_strip(deck, Vector3(0.0, 0.0, 0.68), 2.18, 0.10, m["yellow"], m["ink"], 0.03)
			_hazard_top_strip(deck, Vector3(0.0, 0.0, -0.68), 2.18, 0.10, m["yellow"], m["ink"], 0.03)
			for rx in [-0.94, -0.48, 0.48, 0.94]:
				for rz in [-0.50, 0.50]:
					_rivet(deck, Vector3(rx, 0.0, rz), 0.045, m["brass_l"], "top")
			_boiler_glow_strip(deck, Vector3(0.0, -0.04, 0.78), Vector3(1.9, 0.04, 0.05), m)
			_boiler_glow_strip(deck, Vector3(0.0, -0.04, -0.78), Vector3(1.9, 0.04, 0.05), m)
			for sx2 in [-1.0, 1.0]:
				_boiler_glow_strip(deck, Vector3(1.13 * sx2, -0.04, 0.0), Vector3(0.04, 0.05, 1.18), m)
				MeshKit.cylinder(deck, Vector3(0.78 * sx2, -0.44, 0.50), 0.10, 0.10, m["iron"], Vector3(PI * 0.5, 0.0, 0.0), 0.10, 16)
				MeshKit.cylinder(deck, Vector3(0.78 * sx2, -0.44, -0.50), 0.10, 0.10, m["iron"], Vector3(PI * 0.5, 0.0, 0.0), 0.10, 16)
			MeshKit.cylinder(deck, Vector3(0.0, 0.02, 0.0), 0.17, 0.05, m["brass"], Vector3.ZERO, 0.17, 20)
			MeshKit.torus(deck, Vector3(0.0, 0.012, 0.0), 0.24, 0.29, m["brass_l"], Vector3.ZERO, false)
			_arrow_mesh(deck, Vector3(-0.62, 0.004, 0.34), "left", 0.26, m["glow"], 0.03)
			_arrow_mesh(deck, Vector3(0.62, 0.004, 0.34), "right", 0.26, m["glow"], 0.03)
			for i in 4:
				MeshKit.soft_box(deck, Vector3(-0.78 + 0.52 * float(i), -0.42, 0.0), Vector3(0.14, 0.14, 1.34), m["steel_d"], 0.42, Vector3.ZERO, 18, 6)
			_front_plaque(deck, Vector3(0.0, -0.29, 0.795), "LARRY'S BOILER", 0.13, _c("#FFE1B0"), _c("#2A2A3E"), Vector2(1.06, 0.22), "plate 01 · gliding", _c("#FFD23F"))
			p.top_size = Vector2(2.3, 1.6)
		"staggered-heat-plate-path":
			# Wide riveted main plate over lava plus two staggered ember-orange heat plates in front.
			MeshKit.soft_box(rock, Vector3(0.0, -0.10, -0.38), Vector3(2.38, 0.20, 1.04), m["steel_l"], 0.3, Vector3.ZERO, 28, 10)
			MeshKit.soft_box(rock, Vector3(0.0, -0.022, -0.38), Vector3(1.10, 0.055, 0.92), m["steel"], 0.36, Vector3.ZERO, 22, 8)
			_hazard_top_strip(rock, Vector3(0.0, 0.0, -0.84), 2.20, 0.09, m["yellow"], m["ink"], 0.03)
			for sx in [-1.0, 1.0]:
				_boiler_glow_strip(rock, Vector3(1.15 * sx, -0.02, -0.38), Vector3(0.04, 0.05, 0.90), m)
				for i in 2:
					MeshKit.soft_box(rock, Vector3(1.03 * sx, 0.0, -0.72 + 0.68 * float(i)), Vector3(0.07, 0.06, 0.12), m["yellow"], 0.4, Vector3.ZERO, 12, 5, false)
			_boiler_glow_strip(rock, Vector3(0.0, -0.035, 0.125), Vector3(2.0, 0.045, 0.05), m)
			for rx in [-0.94, -0.60, 0.60, 0.94]:
				for rz in [-0.70, -0.10]:
					_rivet(rock, Vector3(rx, 0.0, rz), 0.045, m["brass_l"], "top")
			MeshKit.cylinder(rock, Vector3(0.0, 0.02, -0.52), 0.15, 0.05, m["brass"], Vector3.ZERO, 0.15, 20)
			# main plate label
			_top_panel(rock, Vector3(-0.42, 0.022, -0.34), Vector2(0.60, 0.22), _c("#FFE1B0"), "LARRY'S BOILER", _c("#2A2A3E"), 0.088, "heat path", _c("#7A5A2A"))
			# staggered heat steps: left top -0.20, right top -0.36
			for i in 2:
				var side := -1.0 if i == 0 else 1.0
				var stp := -0.20 if i == 0 else -0.36
				var shh := 0.34 if i == 0 else 0.20
				var hx := 0.60 * side
				MeshKit.soft_box(rock, Vector3(hx, stp - shh * 0.5, 0.52), Vector3(1.08, shh, 0.54), m["steel"], 0.32, Vector3.ZERO, 24, 8)
				MeshKit.soft_box(rock, Vector3(hx, stp + 0.008, 0.52), Vector3(0.82, 0.035, 0.34), m["ember"], 0.46, Vector3.ZERO, 20, 6, false)
				for gx in [-0.33, 0.33]:
					MeshKit.soft_box(rock, Vector3(hx + gx, stp + 0.02, 0.52), Vector3(0.045, 0.04, 0.42), m["iron"], 0.45, Vector3.ZERO, 10, 4, false)
				MeshKit.soft_box(rock, Vector3(hx, stp + 0.008, 0.79), Vector3(0.92, 0.05, 0.025), m["yellow"], 0.45, Vector3.ZERO, 14, 5, false)
				for k in 4:
					MeshKit.soft_box(rock, Vector3(hx - 0.33 + 0.22 * float(k), stp + 0.03, 0.80), Vector3(0.07, 0.05, 0.02), m["ink"], 0.45, Vector3(0.0, 0.0, 0.55), 8, 4, false)
				MeshKit.soft_box(rock, Vector3(hx - 0.44, stp - 0.06, 0.52), Vector3(0.08, shh + 0.06, 0.52), m["steel_d"], 0.42, Vector3.ZERO, 14, 6)
			for bz in [-0.72, 0.28]:
				MeshKit.soft_box(rock, Vector3(0.0, -0.68, bz), Vector3(2.16, 0.14, 0.16), m["iron"], 0.4, Vector3.ZERO, 22, 6)
			for sx2 in [-1.0, 1.0]:
				MeshKit.soft_box(rock, Vector3(1.06 * sx2, -0.68, -0.22), Vector3(0.16, 0.14, 0.94), m["steel_d"], 0.42, Vector3.ZERO, 18, 6)
			MeshKit.soft_box(rock, Vector3(0.0, -0.54, 0.48), Vector3(2.0, 0.06, 0.34), m["ember_d"], 0.42, Vector3.ZERO, 20, 5, false)
			# shimmer strips over the heat plates
			var shim := MeshKit.mat("#FFB060", {"transparent": true, "alpha": 0.32, "emission": Color("#FF8A2A"), "emission_energy": 1.0, "roughness": 0.6})
			for i in 5:
				MeshKit.soft_box(rock, Vector3(-0.86 + 0.42 * float(i), -0.05 + 0.07 * float(i % 2), 0.52), Vector3(0.42, 0.025, 0.14), shim, 0.7, Vector3(0.0, 0.3 * float(i), 0.0), 12, 5, false)
			p.add_box_collider(Vector3(2.34, 0.58, 1.00), Vector3(0.0, -0.29, -0.38))
			p.add_box_collider(Vector3(1.06, 0.34, 0.54), Vector3(-0.60, -0.37, 0.52), 0, false, {"secondary": true})
			p.add_box_collider(Vector3(1.06, 0.20, 0.54), Vector3(0.60, -0.46, 0.52), 0, false, {"secondary": true})
			p.top_size = Vector2(2.40, 1.70)
		"ladle-relay":
			# Riveted relay plate with ember ring, gear hub, chain trim and a big swinging copper ladle on a gantry.
			MeshKit.soft_box(rock, Vector3(0.0, -0.10, -0.02), Vector3(2.34, 0.20, 1.56), m["steel_l"], 0.32, Vector3.ZERO, 28, 10)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(rock, Vector3(0.57 * sx, -0.025, -0.02), Vector3(1.06, 0.05, 1.38), m["steel"], 0.36, Vector3.ZERO, 22, 8)
			_hazard_top_strip(rock, Vector3(0.0, 0.0, 0.68), 2.16, 0.09, m["yellow"], m["ink"], 0.03)
			_hazard_top_strip(rock, Vector3(0.0, 0.0, -0.68), 2.16, 0.09, m["yellow"], m["ink"], 0.03)
			MeshKit.torus(rock, Vector3(0.0, 0.006, -0.02), 0.42, 0.52, m["ember"], Vector3.ZERO, false)
			MeshKit.cylinder(rock, Vector3(0.0, 0.02, -0.02), 0.24, 0.06, m["brass"], Vector3.ZERO, 0.24, 24)
			for i in 6:
				var a := TAU * float(i) / 6.0
				MeshKit.soft_box(rock, Vector3(cos(a) * 0.30, 0.035, -0.02 + sin(a) * 0.30), Vector3(0.10, 0.05, 0.10), m["brass_l"], 0.45, Vector3(0.0, -a, 0.0), 10, 4, false)
			for rx in [-0.96, 0.96]:
				for rz in [-0.62, 0.58]:
					_rivet(rock, Vector3(rx, 0.0, rz), 0.045, m["brass_l"], "top")
			_boiler_glow_strip(rock, Vector3(0.0, -0.03, 0.78), Vector3(1.9, 0.045, 0.05), m)
			MeshKit.soft_box(rock, Vector3(0.0, -0.56, -0.02), Vector3(2.20, 0.42, 1.40), m["iron_l"], 0.36, Vector3.ZERO, 24, 8)
			for bz2 in [-0.60, 0.56]:
				MeshKit.soft_box(rock, Vector3(0.0, -0.84, bz2), Vector3(2.1, 0.14, 0.18), m["iron"], 0.42, Vector3.ZERO, 22, 6)
			for i in 7:
				var cx := -0.84 + 0.28 * float(i)
				MeshKit.torus(rock, Vector3(cx, -0.07, 0.80), 0.05, 0.078, m["brass"], Vector3(PI * 0.5 if i % 2 == 0 else 0.0, 0.0, 0.0), false)
			# gantry post + arm + swinging ladle
			MeshKit.cylinder(rock, Vector3(0.94, -0.10, -0.86), 0.07, 1.28, m["steel"], Vector3.ZERO, 0.07, 16)
			MeshKit.soft_box(rock, Vector3(0.94, -0.82, -0.86), Vector3(0.28, 0.14, 0.28), m["iron"], 0.42, Vector3.ZERO, 16, 6)
			MeshKit.soft_box(rock, Vector3(1.03, 0.56, -0.86), Vector3(0.46, 0.08, 0.10), m["brass"], 0.44, Vector3.ZERO, 16, 6)
			for i in 3:
				MeshKit.torus(rock, Vector3(1.12 + 0.03 * float(i), 0.46 - 0.07 * float(i), -0.86), 0.045, 0.07, m["brass_l"], Vector3(0.0, 0.0, PI * 0.5), false)
			var ln := _group(rock, "LadleRelay", Vector3(1.16, 0.46, -0.84))
			p.state["ladle_node"] = ln
			p.state["ladle_base_rot"] = 0.10
			MeshKit.soft_box(ln, Vector3(0.22, -0.26, 0.0), Vector3(0.68, 0.07, 0.07), m["copper"], 0.5, Vector3(0.0, 0.0, -0.82), 14, 6)
			MeshKit.sphere(ln, Vector3(0.48, -0.56, 0.0), Vector3(0.24, 0.14, 0.21), m["copper"], Vector3.ZERO, true, 20)
			MeshKit.sphere(ln, Vector3(0.48, -0.52, 0.0), Vector3(0.17, 0.045, 0.145), m["broth"], Vector3.ZERO, false, 16)
			MeshKit.sphere(ln, Vector3(0.0, 0.0, 0.0), Vector3(0.08, 0.08, 0.08), m["brass_l"], Vector3.ZERO, false, 14)
			_steam_wisps(rock, Vector3(0.62, 0.06, -0.74), m)
			_top_panel(rock, Vector3(-0.58, 0.022, -0.48), Vector2(0.66, 0.21), _c("#FFE1B0"), "LARRY'S BOILER", _c("#2A2A3E"), 0.084, "ladle relay", _c("#7A5A2A"))
			_front_plaque(rock, Vector3(0.0, -0.36, 0.79), "LARRY'S BOILER", 0.14, _c("#FFE1B0"), _c("#2A2A3E"), Vector2(1.02, 0.24), "ladle relay · 04", _c("#FFD23F"))
			p.add_box_collider(Vector3(2.34, 0.62, 1.56), Vector3(0.0, -0.31, -0.02))
			p.top_size = Vector2(2.34, 1.56)
		_:
			# final-boiler-door-step: furnace finale step with glowing chevrons and an arch furnace door behind.
			MeshKit.soft_box(rock, Vector3(0.0, -0.11, -0.02), Vector3(2.42, 0.22, 1.62), m["steel_l"], 0.32, Vector3.ZERO, 28, 10)
			for sx in [-1.0, 1.0]:
				MeshKit.soft_box(rock, Vector3(0.56 * sx, -0.025, -0.02), Vector3(1.08, 0.05, 1.42), m["steel"], 0.36, Vector3.ZERO, 22, 8)
			MeshKit.soft_box(rock, Vector3(0.0, -0.03, -0.02), Vector3(0.035, 0.05, 1.42), m["iron"], 0.4, Vector3.ZERO, 12, 5, false)
			_hazard_top_strip(rock, Vector3(0.0, 0.0, 0.70), 2.20, 0.10, m["yellow"], m["ink"], 0.03)
			for rx in [-0.96, 0.96]:
				for rz in [-0.62, 0.60]:
					_rivet(rock, Vector3(rx, 0.0, rz), 0.045, m["brass_l"], "top")
			_boiler_glow_strip(rock, Vector3(0.0, -0.035, 0.78), Vector3(2.0, 0.045, 0.05), m)
			_arrow_mesh(rock, Vector3(0.0, 0.006, 0.12), "up", 0.36, m["glow"], 0.03)
			_arrow_mesh(rock, Vector3(0.0, 0.006, -0.22), "up", 0.36, m["glow"], 0.03)
			_top_panel(rock, Vector3(0.0, 0.022, 0.42), Vector2(0.86, 0.23), _c("#FFE1B0"), "LARRY'S BOILER", _c("#2A2A3E"), 0.11, "final step", _c("#7A5A2A"))
			# furnace body + glowing slats + plaque
			MeshKit.soft_box(rock, Vector3(0.0, -0.48, -0.02), Vector3(2.40, 0.56, 1.68), m["iron_l"], 0.36, Vector3.ZERO, 28, 10)
			MeshKit.soft_box(rock, Vector3(0.0, -0.81, -0.02), Vector3(2.34, 0.12, 1.62), m["iron"], 0.4, Vector3.ZERO, 24, 8)
			for i in 5:
				MeshKit.soft_box(rock, Vector3(-0.56 + 0.28 * float(i), -0.62, 0.83), Vector3(0.10, 0.14, 0.04), m["ember"], 0.45, Vector3.ZERO, 12, 4, false)
			_hazard_bar(rock, Vector3(0.0, -0.74, 0.85), 2.12, 0.11, m["yellow"], m["ink"], 0.06)
			_front_plaque(rock, Vector3(0.0, -0.40, 0.86), "LARRY'S BOILER", 0.155, _c("#FFE1B0"), _c("#2A2A3E"), Vector2(1.08, 0.24), "final boiler door", _c("#FFD23F"))
			# arch door at the back
			MeshKit.soft_box(rock, Vector3(0.0, 0.52, -0.94), Vector3(2.10, 1.10, 0.18), m["iron"], 0.36, Vector3.ZERO, 28, 10)
			MeshKit.arc(rock, Vector3(0.0, 0.03, -0.83), 0.50, 0.70, 0.16, m["brass"], 0.0, PI, 26)
			MeshKit.arc(rock, Vector3(0.0, 0.03, -0.82), 0.42, 0.47, 0.18, m["brass_l"], 0.0, PI, 26, Vector3.ZERO, false)
			MeshKit.soft_box(rock, Vector3(0.0, 0.30, -0.84), Vector3(0.92, 0.52, 0.06), m["ember"], 0.45, Vector3.ZERO, 22, 6, false)
			for bx in [-0.24, 0.0, 0.24]:
				MeshKit.soft_box(rock, Vector3(bx, 0.30, -0.805), Vector3(0.055, 0.52, 0.03), m["ink"], 0.45, Vector3.ZERO, 10, 4, false)
			for sx2 in [-1.0, 1.0]:
				MeshKit.cylinder(rock, Vector3(0.76 * sx2, 0.30, -0.80), 0.06, 0.12, m["brass"], Vector3(PI * 0.5, 0.0, 0.0), 0.06, 14)
			MeshKit.cylinder(rock, Vector3(0.76, 0.14, -0.80), 0.07, 0.24, m["brass"], Vector3.ZERO, 0.07, 14)
			MeshKit.cylinder(rock, Vector3(0.76, 0.48, -0.80), 0.07, 0.24, m["brass"], Vector3.ZERO, 0.07, 14)
			MeshKit.soft_box(rock, Vector3(0.0, 0.80, -0.83), Vector3(0.28, 0.16, 0.10), m["brass_l"], 0.42, Vector3.ZERO, 16, 6)
			_front_plaque(rock, Vector3(0.0, 0.94, -0.82), "THE LAST DOOR", 0.105, _c("#17142B"), _c("#FFE1B0"), Vector2(0.86, 0.17))
			for sx3 in [-1.0, 1.0]:
				MeshKit.soft_box(rock, Vector3(1.06 * sx3, 0.50, -0.86), Vector3(0.10, 0.96, 0.14), m["steel"], 0.42, Vector3.ZERO, 18, 6)
				MeshKit.sphere(rock, Vector3(1.06 * sx3, 1.02, -0.86), Vector3(0.10, 0.10, 0.10), m["brass"], Vector3.ZERO, false, 14)
			_steam_wisps(rock, Vector3(-0.54, 0.74, -0.70), m)
			_steam_wisps(rock, Vector3(0.60, 0.74, -0.70), m)
			p.add_box_collider(Vector3(2.44, 0.74, 1.64), Vector3(0.0, -0.37, -0.02))
			p.top_size = Vector2(2.44, 1.64)
