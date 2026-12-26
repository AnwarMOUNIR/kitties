class_name CosmeticBuilder
extends RefCounted
## Attaches original costume pieces to a CatRig's cosmetic slots. 12 sets / 26 pieces.
##
## Contract:
##   CosmeticBuilder.apply(rig, equipped)
##   equipped = {"head": id|"", "eyes": ..., "body": ..., "back": ..., "paws": ...}
##   - clears all six slot nodes first (MeshKit.clear) so unequip / set swaps / re-apply
##     are idempotent and never leave residue;
##   - builds only equipped ids that exist in Catalog.PIECE_BY_ID and whose catalog slot
##     matches the logical slot key;
##   - "paws" is mirrored onto both front paw slots (paws_l + paws_r);
##   - purely visual: no physics nodes, no changes to the rig, collision envelope untouched.
##
## Local coordinate frames (all positions below are in the slot's local space):
##   head  (child of HeadPivot): origin at head centre. Head ellipsoid ~0.232*hs x 0.198 x
##         0.212; FRONT = -Z; ears at (+-0.158*hs, 0.145, 0.02); eyes at (+-0.105*hs, 0.042,
##         -0.181); top of skull y=0.198. Head pieces are caps/hoods that sit on the crown and
##         stay above the brow (y >= ~0.11 at the front) so the cat's face/eyes stay visible.
##   eyes  (child of HeadPivot): same frame as head; rings/lenses sit in front of the eyes.
##   body  (child of BodyPivot): body centre ~(0, 0.14, 0.01), shoulders y~0.275, belly -Z,
##         back +Z, arm pivots (+-0.205, 0.28, -0.055).
##   back  (child of BodyPivot): upper back around y 0.25..0.42, z 0.22..0.35 (rear +Z).
##   paws  (child of each ArmPivot): arm hangs down; paw at ~(0, -0.17, -0.03).
##
## Everything is authored from MeshKit primitives; materials derive from the Catalog set accent.

const LOGICAL_SLOTS: Array[String] = ["head", "eyes", "body", "back", "paws"]
const SLOT_NODES := {
	"head": ["head"],
	"eyes": ["eyes"],
	"body": ["body"],
	"back": ["back"],
	"paws": ["paws_l", "paws_r"],
}
const PIECE_MESH_BUDGET := 30

# ===========================================================================
# Public entry point
# ===========================================================================

static func apply(rig: CatRig, equipped: Dictionary) -> void:
	if rig == null:
		return
	if bool(rig.cat_def.get("no_cosmetics", false)):
		return
	var slots: Dictionary = rig.cosmetic_slots
	if slots.is_empty():
		return
	# 1. Clear every cosmetic slot (unequip, set change, re-apply all land here).
	for slot_name in slots.keys():
		var slot_node := slots[slot_name] as Node3D
		if slot_node == null:
			continue
		MeshKit.clear(slot_node)
		slot_node.set_meta("piece_id", "")
	# 2. Build the equipped, catalog-valid piece for each logical slot.
	var cache: Dictionary = {}
	var hs := 1.0
	# Legacy-skeleton rigs: the head/eye/body/paw anchor transforms already carry the cat's
	# calibrated legacy fit AND its skeleton morph scale, so pieces are built at unit hs.
	# (Procedural rigs keep the catalog head_scale multiplier.)
	if rig.cat_def is Dictionary and rig.legacy_body == null:
		hs = float(rig.cat_def.get("head_scale", 1.0))
	hs = clampf(hs, 0.85, 1.15)
	for logical in LOGICAL_SLOTS:
		var raw: Variant = equipped.get(logical, "")
		var pid := str(raw) if raw != null else ""
		if pid == "":
			continue
		var piece: Variant = Catalog.PIECE_BY_ID.get(pid, null)
		if not (piece is Dictionary):
			continue
		if str(piece.get("slot", "")) != logical:
			continue
		var targets: Array = SLOT_NODES[logical]
		for i in targets.size():
			var slot_name2: String = targets[i]
			var node := slots.get(slot_name2, null) as Node3D
			if node == null:
				continue
			var side := 0
			if logical == "paws":
				side = -1 if slot_name2 == "paws_l" else 1
			_build_piece(rig, piece, node, cache, hs, side)

static func _build_piece(rig: CatRig, piece: Dictionary, slot_node: Node3D, cache: Dictionary, hs: float, side: int) -> void:
	var pid := str(piece.get("id", ""))
	var set_info: Variant = Catalog.SET_BY_ID.get(str(piece.get("set", "")), {})
	var accent_hex := "#FFD45C"
	if set_info is Dictionary and set_info.has("accent"):
		accent_hex = str(set_info["accent"])
	var root := Node3D.new()
	root.name = "Piece_" + pid
	slot_node.add_child(root)
	root.set_meta("piece_id", pid)
	root.set_meta("logical_slot", str(piece.get("slot", "")))
	slot_node.set_meta("piece_id", pid)
	var c := {
		"rig": rig, "id": pid, "accent": _col(accent_hex), "hs": hs,
		"side": side, "cache": cache, "root": root,
	}
	match pid:
		# --- head ---
		"chicken-hood": _chicken_hood(c)
		"banana-bonnet": _banana_bonnet(c)
		"shark-hood": _shark_hood(c)
		"berry-cap": _berry_cap(c)
		"frog-hood": _frog_hood(c)
		"merchant-hat": _merchant_hat(c)
		"box-hat": _box_hat(c)
		"toast-crown": _toast_crown(c)
		"piano-bow": _piano_bow(c)
		"boba-cap": _boba_cap(c)
		"astro-helmet": _astro_helmet(c)
		# --- eyes ---
		"office-specs": _office_specs(c)
		"boba-sparkle-eyes": _boba_sparkle_eyes(c)
		"astro-visor": _astro_visor(c)
		# --- body ---
		"office-tie": _office_tie(c)
		"berry-cape": _berry_cape(c)
		"frog-coat": _frog_coat(c)
		"box-shell": _box_shell(c)
		"piano-bowtie": _piano_bowtie(c)
		# --- back ---
		"chicken-wings": _chicken_wings(c)
		"banana-peel": _banana_peel(c)
		"shark-fin": _shark_fin(c)
		"merchant-pack": _merchant_pack(c)
		"toast-pack": _toast_pack(c)
		"boba-cup-pack": _boba_cup_pack(c)
		"astro-pack": _astro_pack(c)
		# --- paws ---
		"chicken-feet": _chicken_feet(c)
		"piano-mittens": _piano_mittens(c)
		_:
			pass

# ===========================================================================
# Shared helpers
# ===========================================================================

static func _col(hex: String) -> Color:
	return Color(hex)

static func _m(cache: Dictionary, color: Color, kind: String = "cloth") -> StandardMaterial3D:
	var key := kind + ":" + color.to_html()
	if cache.has(key):
		return cache[key]
	var m: StandardMaterial3D
	match kind:
		"cloth":
			m = MeshKit.mat(color, {"roughness": 0.88, "specular": 0.22, "rim": 0.28, "rim_tint": 0.5})
		"felt":
			m = MeshKit.mat(color, {"roughness": 0.95, "specular": 0.16, "rim": 0.34, "rim_tint": 0.55})
		"gloss":
			m = MeshKit.glossy(color, {"rim": 0.22, "rim_tint": 0.5})
		"paper":
			m = MeshKit.paper(color, {"roughness": 0.86, "specular": 0.22})
		"cardboard":
			m = MeshKit.mat(color, {"roughness": 0.9, "specular": 0.18, "rim": 0.12, "rim_tint": 0.6})
		"metal":
			m = MeshKit.mat(color, {"roughness": 0.3, "metallic": 0.78, "specular": 0.85, "rim": 0.26})
		"gold":
			m = MeshKit.mat(color, {"roughness": 0.24, "metallic": 0.82, "specular": 0.9, "rim": 0.28, "emission": color.darkened(0.5), "emission_energy": 0.22})
		"glow":
			m = MeshKit.mat(color, {"emission": color, "emission_energy": 1.3, "roughness": 0.4, "unshaded": true})
		"eye":
			m = MeshKit.mat(color, {"roughness": 0.07, "specular": 0.9, "clearcoat": 0.9, "clearcoat_roughness": 0.05})
		"pearl":
			m = MeshKit.mat(color, {"roughness": 0.1, "specular": 0.95, "clearcoat": 1.0, "clearcoat_roughness": 0.04, "rim": 0.3, "rim_tint": 0.6})
		"glass":
			m = MeshKit.mat(color, {"transparent": true, "alpha": 0.13, "roughness": 0.04, "specular": 0.95, "clearcoat": 1.0, "clearcoat_roughness": 0.03, "rim": 0.45, "rim_tint": 0.7})
		"lens":
			m = MeshKit.mat(color, {"transparent": true, "alpha": 0.24, "roughness": 0.08, "specular": 0.85, "clearcoat": 0.9, "clearcoat_roughness": 0.06, "rim": 0.35, "rim_tint": 0.6})
		"mintglass":
			m = MeshKit.mat(color, {"transparent": true, "alpha": 0.30, "roughness": 0.06, "specular": 0.9, "clearcoat": 1.0, "clearcoat_roughness": 0.04, "emission": color, "emission_energy": 0.35})
		"cupglass":
			m = MeshKit.mat(color, {"transparent": true, "alpha": 0.34, "roughness": 0.07, "specular": 0.9, "clearcoat": 1.0, "clearcoat_roughness": 0.05})
		_:
			m = MeshKit.mat(color, {"roughness": 0.7, "specular": 0.35})
	cache[key] = m
	return m

static func _ell(p: Node3D, pos: Vector3, radii: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, shadow: bool = true, segs: int = 24) -> MeshInstance3D:
	return MeshKit.sphere(p, pos, radii, mat, rot, shadow, segs)

static func _box(p: Node3D, pos: Vector3, size: Vector3, mat: Material, soft: float = 0.45, rot: Vector3 = Vector3.ZERO, radial: int = 20, rings: int = 10, shadow: bool = true) -> MeshInstance3D:
	return MeshKit.soft_box(p, pos, size, mat, soft, rot, radial, rings, shadow)

static func _ring_y(p: Node3D, pos: Vector3, inner: float, outer: float, mat: Material, scale: Vector3 = Vector3.ONE, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshKit.torus(p, pos, inner, outer, mat, rot)
	mi.scale = scale
	return mi

static func _ring_z(p: Node3D, pos: Vector3, inner: float, outer: float, mat: Material, roll: float = 0.0) -> MeshInstance3D:
	return MeshKit.torus(p, pos, inner, outer, mat, Vector3(PI * 0.5, 0.0, roll))

static func _stick(p: Node3D, a: Vector3, b: Vector3, radius: float, mat: Material, shadow: bool = true) -> MeshInstance3D:
	var d := b - a
	var mid := (a + b) * 0.5
	var mi := MeshKit.capsule(p, mid, radius, d.length() + radius * 2.0, mat, Vector3.ZERO, shadow)
	if d.length() > 0.0001:
		var up := Vector3.UP
		var dir := d.normalized()
		if absf(dir.dot(up)) > 0.999:
			if dir.y < 0.0:
				mi.rotation = Vector3(PI, 0.0, 0.0)
		else:
			var axis := up.cross(dir).normalized()
			var ang := acos(clampf(up.dot(dir), -1.0, 1.0))
			mi.transform = Transform3D(Basis(axis, ang), mid)
	return mi

static func _star_pts(outer: float, inner_ratio: float = 0.46, points: int = 5) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in points * 2:
		var a := PI * 0.5 + TAU * float(i) / float(points * 2)
		var r := outer if i % 2 == 0 else outer * inner_ratio
		pts.append(Vector2(cos(a), sin(a)) * r)
	return pts

static func _star(p: Node3D, pos: Vector3, size: float, mat: Material, roll: float = 0.0, inner_ratio: float = 0.46, thickness: float = 0.0) -> MeshInstance3D:
	var t := thickness if thickness > 0.0 else maxf(0.012, size * 0.28)
	return MeshKit.extrude(p, pos, _star_pts(size, inner_ratio), t, mat, Vector3(-PI * 0.5, 0.0, roll))

static func _ell_front_z(x: float, y: float, cx: float, cy: float, cz: float, rx: float, ry: float, rz: float) -> float:
	var dx := (x - cx) / maxf(0.0001, rx)
	var dy := (y - cy) / maxf(0.0001, ry)
	var k := 1.0 - dx * dx - dy * dy
	return cz - rz * sqrt(maxf(0.0, k))

static func _hood_cap(p: Node3D, mat: Material, hs: float, rx: float = 0.258, ry: float = 0.152, rz: float = 0.245, cy: float = 0.188, cz: float = 0.018) -> MeshInstance3D:
	return MeshKit.sphere(p, Vector3(0.0, cy, cz), Vector3(rx * hs, ry, rz), mat)

static func _hood_band(p: Node3D, mat: Material, hs: float, y: float = 0.142, inner: float = 0.232, outer: float = 0.282, z_scale: float = 0.95) -> MeshInstance3D:
	var mi := MeshKit.torus(p, Vector3(0.0, y, 0.018), inner, outer, mat)
	mi.scale = Vector3(hs, 1.0, z_scale)
	return mi

static func _toast(p: Node3D, base: Vector3, w: float, h: float, d: float, rot: Vector3, m_crust: Material, m_bread: Material, m_butter: Material = null, butter: bool = false) -> Node3D:
	var pivot := Node3D.new()
	p.add_child(pivot)
	pivot.position = base
	pivot.rotation = rot
	MeshKit.soft_box(pivot, Vector3(0.0, h * 0.46, 0.0), Vector3(w, h * 0.82, d), m_crust, 0.62, Vector3.ZERO, 20, 10)
	MeshKit.sphere(pivot, Vector3(0.0, h * 0.80, 0.0), Vector3(w * 0.50, h * 0.27, d * 0.52), m_crust)
	MeshKit.soft_box(pivot, Vector3(0.0, h * 0.46, 0.0), Vector3(w * 0.78, h * 0.64, d * 1.16), m_bread, 0.55, Vector3.ZERO, 20, 10)
	MeshKit.sphere(pivot, Vector3(0.0, h * 0.77, 0.0), Vector3(w * 0.38, h * 0.21, d * 0.66), m_bread)
	if butter and m_butter != null:
		MeshKit.soft_box(pivot, Vector3(0.0, h * 0.60, -d * 0.62), Vector3(w * 0.38, h * 0.22, d * 0.42), m_butter, 0.45, Vector3(0.1, 0.0, 0.0), 14, 6)
		MeshKit.sphere(pivot, Vector3(w * 0.05, h * 0.47, -d * 0.68), Vector3(w * 0.10, h * 0.10, d * 0.18), m_butter)
	return pivot

# ===========================================================================
# HEAD PIECES — sit on the crown, leave the face/eyes clear. FRONT = -Z.
# ===========================================================================

static func _chicken_hood(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_yel := _m(cache, accent, "cloth")
	var m_cream := _m(cache, _col("#FFF3D0"), "cloth")
	var m_orange := _m(cache, _col("#F5A623"), "gloss")
	var m_deep := _m(cache, _col("#E0861A"), "gloss")
	var m_red := _m(cache, _col("#E8503F"), "cloth")
	var m_bead := _m(cache, _col("#2C2118"), "eye")
	var m_glint := _m(cache, _col("#FFFFFF"), "glow")
	_hood_cap(root, m_yel, hs)
	_hood_band(root, m_cream, hs)
	# red comb: three rounded bumps on the crown
	_ell(root, Vector3(-0.075 * hs, 0.318, 0.030), Vector3(0.040, 0.052, 0.050), m_red)
	_ell(root, Vector3(0.0, 0.338, 0.024), Vector3(0.050, 0.062, 0.056), m_red)
	_ell(root, Vector3(0.075 * hs, 0.318, 0.030), Vector3(0.040, 0.052, 0.050), m_red)
	# orange beak on the brow (upper + lower mandible)
	MeshKit.cone(root, Vector3(0.0, 0.205, -0.272), 0.072, 0.014, 0.112, m_orange, Vector3(-PI * 0.5, 0.0, 0.0), 18)
	MeshKit.cone(root, Vector3(0.0, 0.170, -0.262), 0.050, 0.010, 0.082, m_deep, Vector3(-PI * 0.5 - 0.26, 0.0, 0.0), 16)
	_ell(root, Vector3(0.0, 0.156, -0.232), Vector3(0.026, 0.030, 0.020), m_red)
	# chick bead eyes + glints on the yellow cap
	for s in [-1.0, 1.0]:
		var ex: float = 0.098 * hs * s
		var ez := _ell_front_z(ex, 0.262, 0.0, 0.188, 0.018, 0.258 * hs, 0.152, 0.245)
		_ell(root, Vector3(ex, 0.262, ez - 0.008), Vector3(0.026, 0.029, 0.022), m_bead, Vector3.ZERO, true, 16)
		_ell(root, Vector3(ex - 0.010 * s, 0.272, ez - 0.027), Vector3(0.008, 0.009, 0.006), m_glint, Vector3.ZERO, false, 10)
	# little wings on the sides
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.248 * hs * s, 0.180, 0.085), Vector3(0.048, 0.088, 0.078), m_yel, Vector3(0.08, 0.0, -0.35 * s))
		_ell(root, Vector3(0.272 * hs * s, 0.148, 0.100), Vector3(0.034, 0.055, 0.050), m_cream, Vector3(0.08, 0.0, -0.42 * s))

static func _banana_bonnet(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_yel := _m(cache, accent, "cloth")
	var m_pale := _m(cache, _col("#FFF2A8"), "cloth")
	var m_brown := _m(cache, _col("#7A4B24"), "gloss")
	var m_dark := _m(cache, _col("#55351C"), "gloss")
	var m_stem := _m(cache, _col("#7E9640"), "gloss")
	_hood_cap(root, m_yel, hs, 0.256, 0.150, 0.243)
	_hood_band(root, m_pale, hs)
	# curved banana lying across the crown
	for i in 7:
		var t := float(i) / 6.0
		var bx := lerpf(-0.238, 0.238, t) * hs
		var by := 0.296 + 0.070 * sin(t * PI)
		_ell(root, Vector3(bx, by, 0.022), Vector3(0.067, 0.060, 0.070), m_yel)
	# pale underside ridge on the front of the crescent
	for i in 4:
		var t := (float(i) + 1.0) / 5.0
		var bx := lerpf(-0.238, 0.238, t) * hs
		var by := 0.286 + 0.070 * sin(t * PI)
		_ell(root, Vector3(bx, by, -0.026), Vector3(0.040, 0.022, 0.040), m_pale)
	# freckles
	_ell(root, Vector3(-0.12 * hs, 0.355, -0.022), Vector3(0.012, 0.008, 0.012), m_brown, Vector3.ZERO, false, 12)
	_ell(root, Vector3(0.02 * hs, 0.376, -0.018), Vector3(0.010, 0.007, 0.010), m_brown, Vector3.ZERO, false, 12)
	_ell(root, Vector3(0.15 * hs, 0.348, -0.024), Vector3(0.011, 0.008, 0.011), m_brown, Vector3.ZERO, false, 12)
	# ends: dark blossom tip + brown-green stem
	_ell(root, Vector3(-0.292 * hs, 0.298, 0.022), Vector3(0.028, 0.026, 0.030), m_dark)
	MeshKit.cylinder(root, Vector3(0.292 * hs, 0.345, 0.022), 0.026, 0.095, m_stem, Vector3(0.0, 0.0, -0.50), 0.020, 14)
	_ell(root, Vector3(0.314 * hs, 0.392, 0.022), Vector3(0.022, 0.020, 0.022), m_dark)
	# peel flaps behind the cheeks
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.238 * hs * s, 0.160, 0.105), Vector3(0.040, 0.090, 0.070), m_yel, Vector3(0.10, 0.0, -0.30 * s))

static func _shark_hood(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_blue := _m(cache, accent, "cloth")
	var m_deep := _m(cache, _col("#4E79A3"), "cloth")
	var m_belly := _m(cache, _col("#EAF3FA"), "cloth")
	var m_white := _m(cache, _col("#FFFDF2"), "gloss")
	var m_dark := _m(cache, _col("#22313F"), "eye")
	var m_glint := _m(cache, _col("#FFFFFF"), "glow")
	_hood_cap(root, m_blue, hs, 0.260, 0.152, 0.248)
	_hood_band(root, m_belly, hs)
	# shark snout above the brow
	_ell(root, Vector3(0.0, 0.215, -0.235), Vector3(0.178 * hs, 0.086, 0.118), m_blue)
	_ell(root, Vector3(0.0, 0.190, -0.242), Vector3(0.155 * hs, 0.050, 0.102), m_belly)
	# upper teeth row along the snout front edge
	var tx := [-0.128, -0.078, -0.027, 0.027, 0.078, 0.128]
	for i in tx.size():
		var x: float = tx[i] * hs
		var zz := -0.298 - 0.030 * (1.0 - pow(absf(tx[i]) / 0.14, 2.0))
		MeshKit.cone(root, Vector3(x, 0.160, zz), 0.028, 0.004, 0.064, m_white, Vector3(PI, 0.0, 0.0), 10)
	# shark bead eyes + glowing glints + bold brows
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.118 * hs * s, 0.288, -0.248), Vector3(0.026, 0.028, 0.024), m_dark, Vector3.ZERO, true, 16)
		_ell(root, Vector3((0.118 - 0.010) * hs * s, 0.298, -0.270), Vector3(0.009, 0.010, 0.007), m_glint, Vector3.ZERO, false, 10)
		_box(root, Vector3(0.112 * hs * s, 0.318, -0.238), Vector3(0.070, 0.018, 0.032), m_deep, 0.5, Vector3(0.0, 0.0, 0.30 * s), 12, 6)
	# gill slits behind the cheeks
	for s in [-1.0, 1.0]:
		for k in 2:
			_box(root, Vector3(0.252 * hs * s, 0.205 - k * 0.034, 0.045 + k * 0.030), Vector3(0.018, 0.050, 0.018), m_deep, 0.5, Vector3(0.0, 0.0, 0.15 * s), 10, 5, false)
	# small dorsal fin on the crown
	var fin := MeshKit.cone(root, Vector3(0.0, 0.360, 0.085), 0.078, 0.008, 0.155, m_deep, Vector3(-0.48, 0.0, 0.0), 14)
	fin.scale = Vector3(0.40, 1.0, 1.0)

static func _berry_cap(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_red := _m(cache, accent, "cloth")
	var m_deep := _m(cache, _col("#D94156"), "cloth")
	var m_seed := _m(cache, _col("#FFE18A"), "gloss")
	var m_leaf := _m(cache, _col("#5FAE4E"), "cloth")
	var m_leaf2 := _m(cache, _col("#3F8A3C"), "cloth")
	var m_stem := _m(cache, _col("#7A5A32"), "cloth")
	var rx := 0.256 * hs
	var ry := 0.153
	var rz := 0.244
	var cy := 0.190
	var cz := 0.020
	_hood_cap(root, m_red, hs, 0.256, 0.153, 0.244, cy, cz)
	_hood_band(root, m_deep, hs)
	# yellow seeds pressed into the strawberry cap
	var seeds := [
		Vector2(0.0, 0.285), Vector2(-0.07, 0.300), Vector2(0.07, 0.300),
		Vector2(-0.135, 0.265), Vector2(0.135, 0.265), Vector2(-0.192, 0.205), Vector2(0.192, 0.205),
		Vector2(-0.085, 0.222), Vector2(0.085, 0.222), Vector2(0.0, 0.232),
	]
	for sp in seeds:
		var sx: float = sp.x * hs
		var sy: float = sp.y
		var sz := _ell_front_z(sx, sy, 0.0, cy, cz, rx, ry, rz) - 0.004
		_ell(root, Vector3(sx, sy, sz), Vector3(0.012, 0.018, 0.008), m_seed, Vector3(0.0, 0.0, 0.35 * signf(sp.x)), true, 10)
	# green calyx star on top + stem
	MeshKit.extrude(root, Vector3(0.0, 0.345, 0.020), _star_pts(0.150, 0.42, 5), 0.032, m_leaf)
	_ell(root, Vector3(0.0, 0.355, 0.020), Vector3(0.055, 0.028, 0.055), m_leaf2)
	MeshKit.cylinder(root, Vector3(0.012, 0.392, 0.022), 0.024, 0.085, m_stem, Vector3(0.08, 0.0, -0.22), 0.034, 14)
	_ell(root, Vector3(0.030, 0.432, 0.026), Vector3(0.034, 0.024, 0.032), m_stem)
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.120 * hs * s, 0.352, 0.045), Vector3(0.078, 0.022, 0.045), m_leaf, Vector3(0.15, 0.0, -0.50 * s))

static func _frog_hood(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_green := _m(cache, accent, "cloth")
	var m_light := _m(cache, _col("#B8E89A"), "cloth")
	var m_dark := _m(cache, _col("#3F7A3A"), "cloth")
	var m_white := _m(cache, _col("#FFFDF3"), "eye")
	var m_black := _m(cache, _col("#1E2A1A"), "eye")
	var m_glint := _m(cache, _col("#FFFFFF"), "glow")
	_hood_cap(root, m_green, hs, 0.258, 0.152, 0.245)
	_hood_band(root, m_light, hs)
	# two big bulging frog eyes on top
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.125 * hs * s, 0.322, -0.020), Vector3(0.088, 0.088, 0.082), m_green)
		_ell(root, Vector3(0.125 * hs * s, 0.338, -0.078), Vector3(0.060, 0.062, 0.052), m_white)
		_ell(root, Vector3(0.125 * hs * s, 0.342, -0.120), Vector3(0.030, 0.034, 0.024), m_black, Vector3.ZERO, true, 16)
		_ell(root, Vector3((0.125 - 0.012) * hs * s, 0.356, -0.138), Vector3(0.011, 0.012, 0.008), m_glint, Vector3.ZERO, false, 10)
		var sx: float = 0.192 * hs * s
		var sz := _ell_front_z(sx, 0.218, 0.0, 0.188, 0.018, 0.258 * hs, 0.152, 0.245) - 0.003
		_ell(root, Vector3(sx, 0.218, sz), Vector3(0.036, 0.028, 0.018), m_dark, Vector3.ZERO, false, 14)
	# wide frog smile on the brow
	MeshKit.arc(root, Vector3(0.0, 0.248, -0.214), 0.102, 0.132, 0.036, m_dark, PI * 1.18, PI * 1.82, 16)
	# nostrils
	for s in [-1.0, 1.0]:
		var nx: float = 0.034 * hs * s
		var nz := _ell_front_z(nx, 0.282, 0.0, 0.188, 0.018, 0.258 * hs, 0.152, 0.245) - 0.006
		_ell(root, Vector3(nx, 0.282, nz), Vector3(0.012, 0.014, 0.010), m_dark, Vector3.ZERO, false, 10)

static func _merchant_hat(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var m_plum := _m(cache, _col("#7B3F58"), "cloth")
	var m_plum_d := _m(cache, _col("#5A2B40"), "cloth")
	var m_gold := _m(cache, _col("#E8B45A"), "gold")
	var m_gold_d := _m(cache, _col("#C18B4A"), "gold")
	var m_cream := _m(cache, _col("#FFF0CC"), "cloth")
	var m_teal := _m(cache, _col("#4E8F8A"), "cloth")
	# tall soft merchant crown
	_ell(root, Vector3(0.0, 0.250, 0.020), Vector3(0.205 * hs, 0.132, 0.190), m_plum)
	# rolled brim + gold piping
	_ring_y(root, Vector3(0.0, 0.185, 0.020), 0.170, 0.295, m_plum_d, Vector3(hs, 1.0, 0.92), Vector3(-0.07, 0.0, 0.0))
	_ring_y(root, Vector3(0.0, 0.188, 0.020), 0.282, 0.312, m_gold, Vector3(hs, 1.0, 0.92), Vector3(-0.07, 0.0, 0.0))
	# gold hat band
	_ring_y(root, Vector3(0.0, 0.218, 0.020), 0.186, 0.222, m_gold, Vector3(hs, 1.0, 0.93))
	# big coin emblem on the front of the crown
	var cy := 0.282
	var cz := _ell_front_z(0.0, cy, 0.0, 0.250, 0.020, 0.205 * hs, 0.132, 0.190)
	MeshKit.cylinder(root, Vector3(0.0, cy, cz - 0.012), 0.060, 0.030, m_gold, Vector3(PI * 0.5, 0.0, 0.0), -1.0, 28)
	_ring_z(root, Vector3(0.0, cy, cz - 0.029), 0.040, 0.052, m_gold_d)
	_star(root, Vector3(0.0, cy, cz - 0.034), 0.030, m_cream, 0.0, 0.46, 0.012)
	# two small coins dangling from the brim (front-left)
	for k in 2:
		var ang := -0.72 - k * 0.28
		var cxx := sin(ang) * 0.245 * hs
		var czz := 0.020 - cos(ang) * 0.245 * 0.92
		MeshKit.cylinder(root, Vector3(cxx, 0.150, czz), 0.034, 0.022, m_gold, Vector3(PI * 0.5, -ang, 0.0), -1.0, 20)
		_ring_z(root, Vector3(cxx, 0.150, czz - 0.014), 0.018, 0.026, m_gold_d, -ang)
	# jaunty feather on the right
	var feather := [
		[Vector3(0.155 * hs, 0.335, 0.020), Vector3(0.034, 0.075, 0.020), -0.52],
		[Vector3(0.190 * hs, 0.372, 0.020), Vector3(0.032, 0.066, 0.018), -0.70],
		[Vector3(0.220 * hs, 0.402, 0.020), Vector3(0.024, 0.050, 0.016), -0.86],
	]
	for f in feather:
		_ell(root, f[0], f[1], m_cream, Vector3(0.0, 0.0, f[2]))
	_ell(root, Vector3(0.236 * hs, 0.428, 0.020), Vector3(0.022, 0.028, 0.014), m_teal, Vector3(0.0, 0.0, -0.90))
	_ell(root, Vector3(0.150 * hs, 0.318, -0.030), Vector3(0.026, 0.024, 0.022), m_gold, Vector3.ZERO, true, 14)

static func _box_hat(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var hw := 0.265 * hs
	var m_cb := _m(cache, accent, "cardboard")
	var m_cb_l := _m(cache, accent.lightened(0.14), "cardboard")
	var m_cb_d := _m(cache, accent.darkened(0.30), "cardboard")
	var m_tape := _m(cache, _col("#F0D8A6"), "paper")
	var m_cream := _m(cache, _col("#FFF3DC"), "paper")
	var m_ink := _m(cache, _col("#5B3E24"), "paper")
	var m_red := _m(cache, _col("#D8583F"), "paper")
	# shell panels: top, back, left, right
	_box(root, Vector3(0.0, 0.300, 0.020), Vector3(hw * 2.0 + 0.026, 0.026, 0.450), m_cb, 0.22, Vector3.ZERO, 18, 8)
	_box(root, Vector3(0.0, 0.060, 0.245), Vector3(hw * 2.0, 0.480, 0.026), m_cb, 0.22, Vector3.ZERO, 18, 8)
	for s in [-1.0, 1.0]:
		_box(root, Vector3(hw * s, 0.060, 0.020), Vector3(0.026, 0.480, 0.450), m_cb, 0.22, Vector3.ZERO, 18, 8)
	# front face frame with two eye holes (holes span x 0.028..0.171*hs, y -0.05..0.145)
	var fz := -0.192
	_box(root, Vector3(0.0, 0.2225, fz), Vector3(hw * 2.0, 0.155, 0.026), m_cb, 0.22, Vector3.ZERO, 18, 8)
	_box(root, Vector3(0.0, -0.115, fz), Vector3(hw * 2.0, 0.130, 0.026), m_cb, 0.22, Vector3.ZERO, 18, 8)
	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.218 * hs * s, 0.0475, fz), Vector3(0.094, 0.195, 0.026), m_cb, 0.22, Vector3.ZERO, 18, 8)
	_box(root, Vector3(0.0, 0.0475, fz), Vector3(0.056, 0.195, 0.026), m_cb, 0.22, Vector3.ZERO, 18, 8)
	# open top flaps
	_box(root, Vector3(0.0, 0.332, 0.245), Vector3(hw * 1.9, 0.022, 0.135), m_cb_l, 0.22, Vector3(0.62, 0.0, 0.0), 16, 8)
	_box(root, Vector3(0.310 * hs, 0.315, 0.035), Vector3(0.120, 0.022, 0.350), m_cb_l, 0.22, Vector3(0.0, 0.0, -0.55), 16, 8)
	# packing tape
	_box(root, Vector3(0.0, 0.317, 0.020), Vector3(0.086, 0.008, 0.446), m_tape, 0.25, Vector3.ZERO, 12, 5, false)
	_box(root, Vector3(0.0, 0.2225, fz - 0.016), Vector3(0.086, 0.150, 0.008), m_tape, 0.25, Vector3.ZERO, 12, 5, false)
	_box(root, Vector3(0.0, 0.240, 0.261), Vector3(0.086, 0.330, 0.008), m_tape, 0.25, Vector3.ZERO, 12, 5, false)
	# front shipping label + "PAW POST"
	_box(root, Vector3(-0.085 * hs, 0.228, fz - 0.017), Vector3(0.200, 0.088, 0.010), m_cream, 0.4, Vector3.ZERO, 14, 6, false)
	MeshKit.label(root, "PAW POST", Vector3(-0.085 * hs, 0.230, fz - 0.024), 0.046, _col("#5B3E24"), Vector3(0.0, PI, 0.0), 0, _col("#FFF3DC"), true, true)
	# barcode on the front top bar
	var bar_x := [0.068, 0.086, 0.100, 0.118, 0.136, 0.158, 0.176]
	var bar_w := [0.008, 0.014, 0.006, 0.012, 0.006, 0.014, 0.008]
	for i in bar_x.size():
		_box(root, Vector3(bar_x[i] * hs, 0.228, fz - 0.017), Vector3(bar_w[i], 0.070, 0.008), m_ink, 0.25, Vector3.ZERO, 8, 4, false)
	# rear shipping marks (read from the chase camera)
	_box(root, Vector3(0.0, 0.215, 0.262), Vector3(0.330, 0.140, 0.012), m_cream, 0.4, Vector3.ZERO, 14, 6, false)
	MeshKit.label(root, "FRAGILE", Vector3(0.0, 0.238, 0.271), 0.074, _col("#D8583F"), Vector3.ZERO, 0, _col("#FFF3DC"), true, true)
	MeshKit.label(root, "PAW POST", Vector3(0.0, 0.192, 0.271), 0.038, _col("#5B3E24"), Vector3.ZERO, 0, _col("#FFF3DC"), true, true)
	for i in 4:
		_box(root, Vector3(-0.125 + i * 0.022, 0.095, 0.263), Vector3(0.010 if i % 2 == 0 else 0.006, 0.060, 0.008), m_ink, 0.25, Vector3.ZERO, 8, 4, false)
	MeshKit.label(root, "THIS WAY UP", Vector3(0.085, 0.100, 0.271), 0.030, _col("#5B3E24"), Vector3.ZERO, 0, _col("#D8AE78"), false, true)

static func _toast_crown(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var m_crust := _m(cache, _col("#B9742F"), "cloth")
	var m_gold := _m(cache, _col("#D99A4E"), "cloth")
	var m_bread := _m(cache, _col("#F6D98F"), "cloth")
	var m_butter := _m(cache, _col("#FFDD55"), "gloss")
	# toast-crust circlet resting on the crown
	_ring_y(root, Vector3(0.0, 0.160, 0.020), 0.172, 0.236, m_crust, Vector3(hs, 1.0, 0.95), Vector3(-0.07, 0.0, 0.0))
	_ring_y(root, Vector3(0.0, 0.178, 0.020), 0.226, 0.252, m_gold, Vector3(hs, 1.0, 0.95), Vector3(-0.07, 0.0, 0.0))
	# three upright toast slices — a regal toast crown
	_toast(root, Vector3(0.0, 0.165, 0.020), 0.170, 0.240, 0.062, Vector3.ZERO, m_crust, m_bread, m_butter, true)
	_toast(root, Vector3(-0.145 * hs, 0.160, 0.028), 0.138, 0.190, 0.056, Vector3(0.0, 0.38, 0.28), m_crust, m_bread, m_butter, true)
	_toast(root, Vector3(0.145 * hs, 0.160, 0.028), 0.138, 0.190, 0.056, Vector3(0.0, -0.38, -0.28), m_crust, m_bread, m_butter, true)
	# crumbs on the circlet
	for p in [Vector3(-0.185, 0.158, -0.095), Vector3(0.190, 0.158, -0.080), Vector3(-0.050, 0.150, -0.200)]:
		_ell(root, Vector3(p.x * hs, p.y, p.z), Vector3(0.022, 0.016, 0.020), m_gold, Vector3.ZERO, true, 12)

static func _piano_bow(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_navy := _m(cache, accent, "gloss")
	var m_deep := _m(cache, _col("#1B2A5C"), "gloss")
	var m_cream := _m(cache, _col("#FFF8EC"), "cloth")
	var m_black := _m(cache, _col("#1A1D2A"), "gloss")
	var m_neon := _m(cache, _col("#4EE88A"), "gloss")
	var m_gold := _m(cache, _col("#F2C14E"), "gold")
	# wide brim with neon piping
	var brim := MeshKit.cylinder(root, Vector3(0.0, 0.245, 0.020), 0.290, 0.036, m_navy, Vector3.ZERO, 0.305, 36)
	brim.scale = Vector3(hs, 1.0, 0.92)
	_ring_y(root, Vector3(0.0, 0.245, 0.020), 0.276, 0.312, m_neon, Vector3(hs, 1.0, 0.92))
	# top hat crown
	var crown := MeshKit.cylinder(root, Vector3(0.0, 0.345, 0.020), 0.200, 0.190, m_navy, Vector3.ZERO, 0.186, 36)
	crown.scale = Vector3(hs, 1.0, 0.93)
	var top := MeshKit.cylinder(root, Vector3(0.0, 0.446, 0.020), 0.188, 0.024, m_deep, Vector3.ZERO, 0.170, 36)
	top.scale = Vector3(hs, 1.0, 0.93)
	_ring_y(root, Vector3(0.0, 0.445, 0.020), 0.170, 0.193, m_neon, Vector3(hs, 1.0, 0.93))
	# piano keyboard band
	var band := MeshKit.cylinder(root, Vector3(0.0, 0.302, 0.020), 0.207, 0.092, m_cream, Vector3.ZERO, 0.204, 36)
	band.scale = Vector3(hs, 1.0, 0.94)
	_ring_y(root, Vector3(0.0, 0.254, 0.020), 0.194, 0.214, m_neon, Vector3(hs, 1.0, 0.94))
	for k in 5:
		var ang := -0.62 + 0.31 * float(k)
		var kx := sin(ang) * 0.211 * hs
		var kz := 0.020 - cos(ang) * 0.211 * 0.94
		_box(root, Vector3(kx, 0.318, kz), Vector3(0.038, 0.054, 0.020), m_black, 0.35, Vector3(0.0, -ang, 0.0), 12, 6)
	# neon bow at the front-left of the band
	var bowc := Vector3(0.110 * hs, 0.306, -0.192)
	for s in [-1.0, 1.0]:
		_ell(root, bowc + Vector3(0.058 * s, 0.0, 0.0), Vector3(0.060, 0.040, 0.026), m_neon, Vector3(0.0, 0.0, -0.32 * s))
		_box(root, bowc + Vector3(0.045 * s, -0.075, 0.0), Vector3(0.030, 0.095, 0.018), m_neon, 0.4, Vector3(0.0, 0.0, 0.22 * s), 12, 6, false)
	_ell(root, bowc, Vector3(0.030, 0.032, 0.030), m_gold, Vector3.ZERO, true, 14)

static func _boba_cap(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_taro := _m(cache, accent, "gloss")
	var m_light := _m(cache, _col("#E4D0F5"), "gloss")
	var m_cream := _m(cache, _col("#FFF3E2"), "cloth")
	var m_pink := _m(cache, _col("#F3A6C3"), "gloss")
	var m_pearl := _m(cache, _col("#3A2830"), "pearl")
	var m_ink := _m(cache, _col("#4A335C"), "paper")
	# cup lid disc + rolled rims
	var disc := MeshKit.cylinder(root, Vector3(0.0, 0.180, 0.020), 0.255, 0.050, m_taro, Vector3.ZERO, 0.272, 36)
	disc.scale = Vector3(hs, 1.0, 0.93)
	_ring_y(root, Vector3(0.0, 0.198, 0.020), 0.245, 0.286, m_cream, Vector3(hs, 1.0, 0.93))
	_ring_y(root, Vector3(0.0, 0.164, 0.020), 0.238, 0.258, m_pink, Vector3(hs, 1.0, 0.93))
	# sealed dome lid
	_ell(root, Vector3(0.0, 0.200, 0.020), Vector3(0.245 * hs, 0.160, 0.225), m_light)
	# boba pearls dotting the dome
	var pearl_xy := [Vector2(0.0, 0.252), Vector2(-0.115, 0.255), Vector2(0.115, 0.255), Vector2(-0.188, 0.278), Vector2(0.188, 0.278), Vector2(-0.055, 0.322), Vector2(0.075, 0.326)]
	for pp in pearl_xy:
		var px: float = pp.x * hs
		var py: float = pp.y
		var pz := _ell_front_z(px, py, 0.0, 0.200, 0.020, 0.245 * hs, 0.160, 0.225) - 0.010
		_ell(root, Vector3(px, py, pz), Vector3(0.036, 0.036, 0.034), m_pearl, Vector3.ZERO, true, 18)
	# bendy straw with cream bands
	var straw_rot := Vector3(0.10, 0.0, -0.32)
	MeshKit.cylinder(root, Vector3(0.070, 0.372, 0.020), 0.030, 0.115, m_pink, straw_rot, 0.030, 16)
	MeshKit.cylinder(root, Vector3(0.118, 0.418, 0.026), 0.030, 0.070, m_pink, Vector3(0.10, 0.0, -1.25), 0.030, 16)
	MeshKit.cylinder(root, Vector3(0.059, 0.339, 0.020), 0.033, 0.016, m_cream, straw_rot, 0.033, 16, false)
	MeshKit.cylinder(root, Vector3(0.081, 0.405, 0.020), 0.033, 0.016, m_cream, straw_rot, 0.033, 16, false)
	# BOBA plaque on the front of the lid
	_box(root, Vector3(0.0, 0.168, -0.246), Vector3(0.175, 0.062, 0.020), m_cream, 0.4, Vector3.ZERO, 14, 6, false)
	MeshKit.label(root, "BOBA", Vector3(0.0, 0.168, -0.258), 0.058, _col("#4A335C"), Vector3(0.0, PI, 0.0), 0, _col("#FFF3E2"), true, true)

static func _astro_helmet(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var m_white := _m(cache, _col("#F7FAFF"), "gloss")
	var m_blue := _m(cache, _col("#3E63B8"), "gloss")
	var m_glass := _m(cache, _col("#BFE6FF"), "glass")
	var m_hi := _m(cache, _col("#FFFFFF"), "glow")
	var m_mint := _m(cache, _col("#9FF0D8"), "glow")
	var m_metal := _m(cache, _col("#A9B4C2"), "metal")
	# clear bubble helmet (face stays visible through the glass)
	_ell(root, Vector3(0.0, 0.030, 0.0), Vector3(0.318, 0.290, 0.315), m_glass, Vector3.ZERO, false, 32)
	# curved glass highlights
	_box(root, Vector3(-0.130, 0.170, -0.250), Vector3(0.090, 0.022, 0.016), m_hi, 0.6, Vector3(0.0, 0.0, 0.70), 12, 6, false)
	_box(root, Vector3(-0.160, 0.115, -0.242), Vector3(0.052, 0.016, 0.014), m_hi, 0.6, Vector3(0.0, 0.0, 0.70), 12, 6, false)
	# white collar + blue neck ring
	_ring_y(root, Vector3(0.0, -0.200, 0.0), 0.175, 0.275, m_white, Vector3(1.0, 1.0, 0.94))
	_ring_y(root, Vector3(0.0, -0.238, 0.0), 0.190, 0.252, m_blue, Vector3(1.0, 1.0, 0.95))
	# white structural rib around the back half
	_ring_z(root, Vector3(0.0, 0.030, 0.100), 0.303, 0.336, m_white)
	# comm pods with mint lights
	for s in [-1.0, 1.0]:
		MeshKit.cylinder(root, Vector3(0.306 * s, 0.030, 0.0), 0.080, 0.052, m_white, Vector3(0.0, 0.0, PI * 0.5), -1.0, 24)
		MeshKit.cylinder(root, Vector3(0.336 * s, 0.030, 0.0), 0.054, 0.026, m_blue, Vector3(0.0, 0.0, PI * 0.5), -1.0, 20)
		_ell(root, Vector3(0.352 * s, 0.030, 0.0), Vector3(0.018, 0.018, 0.018), m_mint, Vector3.ZERO, false, 12)
	# antenna with mint star bulb
	MeshKit.cylinder(root, Vector3(0.115, 0.352, 0.030), 0.012, 0.110, m_metal, Vector3(0.0, 0.0, -0.30), 0.010, 12)
	_ell(root, Vector3(0.148, 0.410, 0.030), Vector3(0.030, 0.030, 0.030), m_mint, Vector3.ZERO, false, 16)
	_star(root, Vector3(0.148, 0.410, 0.062), 0.042, m_mint, 0.0, 0.48, 0.012)

# ===========================================================================
# EYE PIECES — frames / translucent lenses in front of the eyes. FRONT = -Z.
# Opaque frame geometry stays outside the eye opening; lenses are translucent.
# ===========================================================================

static func _office_specs(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var m_frame := _m(cache, _col("#2F3B57"), "gloss")
	var m_lens := _m(cache, _col("#CFE6FF"), "lens")
	var m_gold := _m(cache, _col("#E8B85A"), "gold")
	for s in [-1.0, 1.0]:
		var ex: float = 0.105 * hs * s
		_ring_z(root, Vector3(ex, 0.042, -0.238), 0.066, 0.102, m_frame)
		_ell(root, Vector3(ex, 0.042, -0.242), Vector3(0.069, 0.069, 0.011), m_lens, Vector3.ZERO, false)
		# gold hinge dot on the outer rim
		_ell(root, Vector3(ex + 0.092 * s, 0.058, -0.238), Vector3(0.016, 0.016, 0.014), m_gold, Vector3.ZERO, true, 10)
		# temple arm sweeping back to the ear side
		_stick(root, Vector3(ex + 0.090 * s, 0.058, -0.226), Vector3(0.227 * hs * s, 0.110, -0.035), 0.012, m_frame)
	# keyhole bridge between the rims, above the nose
	_box(root, Vector3(0.0, 0.096, -0.238), Vector3(0.132, 0.020, 0.026), m_frame, 0.5, Vector3.ZERO, 16, 6)

static func _boba_sparkle_eyes(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var m_frame := _m(cache, _col("#4E3566"), "gloss")
	var m_pearl := _m(cache, _col("#3A2830"), "pearl")
	var m_lens := _m(cache, _col("#E6D4FF"), "lens")
	var m_star := _m(cache, _col("#FFE18A"), "glow")
	for s in [-1.0, 1.0]:
		var ex: float = 0.105 * hs * s
		_ring_z(root, Vector3(ex, 0.042, -0.238), 0.068, 0.094, m_frame)
		_ell(root, Vector3(ex, 0.042, -0.242), Vector3(0.070, 0.070, 0.011), m_lens, Vector3.ZERO, false)
		# ring of little boba pearls around each lens
		for k in 7:
			var a := TAU * float(k) / 7.0 + 0.25
			_ell(root, Vector3(ex + cos(a) * 0.098, 0.042 + sin(a) * 0.098, -0.245), Vector3(0.021, 0.021, 0.020), m_pearl, Vector3.ZERO, true, 14)
		_stick(root, Vector3(ex + 0.090 * s, 0.058, -0.226), Vector3(0.227 * hs * s, 0.110, -0.035), 0.012, m_frame)
		_ell(root, Vector3(0.232 * hs * s, 0.116, -0.028), Vector3(0.022, 0.022, 0.020), m_pearl, Vector3.ZERO, true, 12)
		# sparkle stars at the outer corners
		_star(root, Vector3((0.105 * hs + 0.150) * s, 0.142, -0.238), 0.040, m_star, 0.2 * s, 0.46, 0.012)
		_star(root, Vector3((0.105 * hs + 0.160) * s, 0.072, -0.228), 0.024, m_star, 0.0, 0.46, 0.010)
	_box(root, Vector3(0.0, 0.098, -0.238), Vector3(0.132, 0.020, 0.026), m_frame, 0.5, Vector3.ZERO, 16, 6)
	_star(root, Vector3(0.0, 0.132, -0.236), 0.034, m_star, 0.0, 0.46, 0.012)

static func _astro_visor(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var m_mint := _m(cache, _col("#A8F5E0"), "mintglass")
	var m_white := _m(cache, _col("#F7FAFF"), "gloss")
	var m_blue := _m(cache, _col("#3E63B8"), "gloss")
	var m_star := _m(cache, _col("#FFF0A8"), "glow")
	# wraparound headband above the brow
	_ring_y(root, Vector3(0.0, 0.120, 0.018), 0.188, 0.226, m_white, Vector3(hs, 1.0, 0.94))
	_ring_y(root, Vector3(0.0, 0.120, 0.018), 0.222, 0.236, m_blue, Vector3(hs, 1.0, 0.94))
	# translucent mint star lenses
	for s in [-1.0, 1.0]:
		var ex: float = 0.106 * hs * s
		_box(root, Vector3(ex, 0.046, -0.238), Vector3(0.160, 0.104, 0.018), m_mint, 0.6, Vector3(0.0, -0.28 * s, 0.0), 20, 10, false)
		_ell(root, Vector3((0.106 * hs + 0.092) * s, 0.050, -0.204), Vector3(0.030, 0.042, 0.034), m_white, Vector3(0.0, -0.35 * s, 0.0), true, 16)
		# stars sparkle at the top / outer edges so the eye opening stays clear
		_star(root, Vector3((0.106 * hs + 0.085) * s, 0.124, -0.232), 0.032, m_star, 0.2 * s, 0.46, 0.012)
		_star(root, Vector3((0.106 * hs + 0.092) * s, 0.040, -0.214), 0.024, m_star, 0.0, 0.46, 0.010)
	# nose bridge + crown star
	_box(root, Vector3(0.0, 0.098, -0.238), Vector3(0.124, 0.020, 0.026), m_white, 0.5, Vector3.ZERO, 16, 6)
	_star(root, Vector3(0.0, 0.128, -0.234), 0.034, m_star, 0.0, 0.46, 0.012)

# ===========================================================================
# BODY PIECES — body pivot local: belly FRONT = -Z, back +Z, shoulders y~0.28.
# ===========================================================================

static func _office_tie(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var m_red := _m(cache, _col("#D8453E"), "cloth")
	var m_red_d := _m(cache, _col("#B5302E"), "cloth")
	var m_white := _m(cache, _col("#FFF7EA"), "cloth")
	var m_gold := _m(cache, _col("#E8B85A"), "gold")
	# crisp white collar points under the chin
	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.058 * s, 0.300, -0.180), Vector3(0.115, 0.040, 0.030), m_white, 0.42, Vector3(0.14, 0.0, 0.55 * s), 16, 8)
	# red knot
	_box(root, Vector3(0.0, 0.270, -0.194), Vector3(0.068, 0.056, 0.044), m_red, 0.55, Vector3(0.12, 0.0, 0.0), 16, 8)
	# tie blade: flat polygon extruded, tilted to follow the chest slope cleanly
	var blade := PackedVector2Array([
		Vector2(-0.032, 0.056), Vector2(0.032, 0.056), Vector2(0.050, -0.070),
		Vector2(0.0, -0.126), Vector2(-0.050, -0.070),
	])
	MeshKit.extrude(root, Vector3(0.0, 0.205, -0.205), blade, 0.032, m_red, Vector3(-PI * 0.5 + 0.14, 0.0, 0.0))
	# darker tip accent + cream stripe + gold clip
	_box(root, Vector3(0.0, 0.114, -0.218), Vector3(0.070, 0.030, 0.030), m_red_d, 0.5, Vector3(0.14, 0.0, 0.0), 14, 6, false)
	_box(root, Vector3(0.0, 0.168, -0.220), Vector3(0.070, 0.016, 0.010), m_white, 0.5, Vector3(0.14, 0.0, 0.14), 12, 5, false)
	_box(root, Vector3(0.032, 0.238, -0.212), Vector3(0.040, 0.014, 0.018), m_gold, 0.5, Vector3(0.14, 0.0, 0.20), 12, 5, false)

static func _berry_cape(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_red := _m(cache, accent, "cloth")
	var m_deep := _m(cache, _col("#D94156"), "cloth")
	var m_trim := _m(cache, _col("#FFE1D6"), "cloth")
	var m_leaf := _m(cache, _col("#5FAE4E"), "cloth")
	var m_leaf2 := _m(cache, _col("#3F8A3C"), "cloth")
	var m_seed := _m(cache, _col("#FFE18A"), "gloss")
	# red capelet mantle over the shoulders
	_ring_y(root, Vector3(0.0, 0.285, -0.020), 0.165, 0.255, m_red, Vector3(hs, 1.0, 0.90), Vector3(-0.06, 0.0, 0.0))
	# green strawberry-leaf collar
	var leaf_angles := [-1.25, -0.72, -0.22, 0.22, 0.72, 1.25, PI]
	for a in leaf_angles:
		var lx := sin(a) * 0.165 * hs
		var lz := -0.020 - cos(a) * 0.185
		_ell(root, Vector3(lx, 0.326, lz), Vector3(0.080, 0.022, 0.044), m_leaf, Vector3(0.0, -a, -0.32 * signf(sin(a)) if absf(sin(a)) > 0.05 else 0.0))
	_ell(root, Vector3(0.0, 0.338, -0.020), Vector3(0.075, 0.026, 0.070), m_leaf2)
	# split red cape wings leaving a tail gap in the middle
	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.140 * s, 0.165, 0.205), Vector3(0.200, 0.335, 0.055), m_red, 0.55, Vector3(-0.12, -0.18 * s, -0.15 * s), 20, 10)
		_box(root, Vector3(0.158 * s, 0.010, 0.213), Vector3(0.200, 0.026, 0.060), m_trim, 0.5, Vector3(-0.12, -0.18 * s, -0.30 * s), 14, 6, false)
		# yellow seeds stitched on the cape back
		for sp in [Vector2(0.125, 0.245), Vector2(0.180, 0.155), Vector2(0.135, 0.075)]:
			_ell(root, Vector3(sp.x * s, sp.y, 0.243), Vector3(0.013, 0.019, 0.007), m_seed, Vector3(0.0, 0.0, 0.25 * s), false, 10)
	# short center back panel (top only) so the tail can emerge below
	_box(root, Vector3(0.0, 0.288, 0.186), Vector3(0.300, 0.125, 0.052), m_deep, 0.55, Vector3(-0.25, 0.0, 0.0), 18, 8)

static func _frog_coat(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_green := _m(cache, accent, "gloss")
	var m_dark := _m(cache, _col("#57A84F"), "gloss")
	var m_light := _m(cache, _col("#D7F2B4"), "cloth")
	var m_yel := _m(cache, _col("#F4E45C"), "gloss")
	var m_seam := _m(cache, _col("#3F7A3A"), "cloth")
	# raincoat torso shell
	_ell(root, Vector3(0.0, 0.165, 0.012), Vector3(0.250, 0.225, 0.215), m_green)
	# flared hem
	_ring_y(root, Vector3(0.0, 0.038, 0.012), 0.190, 0.252, m_dark, Vector3(1.0, 1.0, 0.87))
	# front placket (two soft panels following the belly curve)
	_box(root, Vector3(0.0, 0.238, -0.194), Vector3(0.065, 0.130, 0.034), m_light, 0.42, Vector3(-0.30, 0.0, 0.0), 14, 6)
	_box(root, Vector3(0.0, 0.118, -0.207), Vector3(0.065, 0.150, 0.034), m_light, 0.42, Vector3(0.06, 0.0, 0.0), 14, 6)
	# three chunky yellow buttons + highlight dots
	for b in [Vector3(0.0, 0.248, -0.213), Vector3(0.0, 0.172, -0.227), Vector3(0.0, 0.098, -0.228)]:
		_ell(root, b, Vector3(0.032, 0.032, 0.018), m_yel, Vector3.ZERO, true, 16)
		_ell(root, b + Vector3(-0.008, 0.008, -0.016), Vector3(0.008, 0.008, 0.005), m_light, Vector3.ZERO, false, 8)
	# yellow collar + folded points
	_ring_y(root, Vector3(0.0, 0.326, -0.030), 0.156, 0.202, m_yel, Vector3(1.0, 1.0, 0.90), Vector3(-0.05, 0.0, 0.0))
	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.062 * s, 0.304, -0.204), Vector3(0.085, 0.055, 0.034), m_yel, 0.5, Vector3(-0.42, 0.0, 0.36 * s), 14, 6)
		# pockets with flaps
		_box(root, Vector3(0.118 * s, 0.100, -0.176), Vector3(0.092, 0.084, 0.030), m_dark, 0.42, Vector3(0.0, -0.42 * s, 0.0), 14, 6)
		_box(root, Vector3(0.118 * s, 0.136, -0.186), Vector3(0.100, 0.026, 0.032), m_light, 0.45, Vector3(0.0, -0.42 * s, 0.0), 14, 6)
	# back seam + rain-drop badge
	_box(root, Vector3(0.0, 0.170, 0.224), Vector3(0.030, 0.240, 0.020), m_seam, 0.5, Vector3(0.05, 0.0, 0.0), 12, 6, false)
	_ell(root, Vector3(0.0, 0.278, 0.196), Vector3(0.050, 0.042, 0.020), m_yel, Vector3(0.35, 0.0, 0.0), false, 16)

static func _box_shell(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var hs: float = c["hs"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_cb := _m(cache, accent, "cardboard")
	var m_cb_l := _m(cache, accent.lightened(0.14), "cardboard")
	var m_tape := _m(cache, _col("#F0D8A6"), "paper")
	var m_cream := _m(cache, _col("#FFF3DC"), "paper")
	var m_ink := _m(cache, _col("#5B3E24"), "paper")
	var m_red := _m(cache, _col("#D5583F"), "paper")
	var m_strap := _m(cache, _col("#8A5A32"), "cloth")
	# back + rear side walls (open at the front for the arms/belly)
	_box(root, Vector3(0.0, 0.210, 0.238), Vector3(0.560 * hs, 0.420, 0.028), m_cb, 0.22, Vector3.ZERO, 18, 8)
	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.278 * hs * s, 0.200, 0.153), Vector3(0.028, 0.400, 0.200), m_cb, 0.22, Vector3.ZERO, 18, 8)
	# open top flaps around the shoulders
	_box(root, Vector3(0.0, 0.438, 0.288), Vector3(0.540 * hs, 0.024, 0.125), m_cb_l, 0.22, Vector3(0.55, 0.0, 0.0), 16, 8)
	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.318 * hs * s, 0.438, 0.170), Vector3(0.115, 0.024, 0.210), m_cb_l, 0.22, Vector3(0.0, 0.0, -0.55 * s), 16, 8)
	# front waist band & front PAW POST strip removed for clean belly fit
	# straps removed for clean fit on the kitten body
	# tape down the back + over the top
	_box(root, Vector3(0.0, 0.215, 0.256), Vector3(0.086, 0.400, 0.008), m_tape, 0.25, Vector3.ZERO, 12, 5, false)
	# rear label + barcode + stamp (read from the chase camera)
	_box(root, Vector3(0.0, 0.235, 0.263), Vector3(0.320, 0.140, 0.012), m_cream, 0.4, Vector3.ZERO, 14, 6, false)
	MeshKit.label(root, "FRAGILE", Vector3(0.0, 0.256, 0.272), 0.074, _col("#D5583F"), Vector3.ZERO, 0, _col("#FFF3DC"), true, true)
	MeshKit.label(root, "PAW POST", Vector3(0.0, 0.210, 0.272), 0.038, _col("#5B3E24"), Vector3.ZERO, 0, _col("#FFF3DC"), true, true)
	for i in 4:
		_box(root, Vector3(-0.125 + i * 0.022, 0.120, 0.264), Vector3(0.010 if i % 2 == 0 else 0.006, 0.060, 0.008), m_ink, 0.25, Vector3.ZERO, 8, 4, false)
	MeshKit.label(root, "THIS WAY UP", Vector3(0.085, 0.122, 0.272), 0.030, _col("#5B3E24"), Vector3.ZERO, 0, _col("#D8AE78"), false, true)
	# front shipping strip removed
	# corner bolts for a constructed cardboard read
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.270 * hs * s, 0.405, 0.255), Vector3(0.016, 0.016, 0.010), m_red, Vector3.ZERO, false, 10)

# ===========================================================================
# BACK PIECES — body pivot local; mounted high on the back (+Z) so they read
# from the chase/rear camera, with a split/short hem so tails can emerge.
# ===========================================================================

static func _banana_peel(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_yel := _m(cache, accent, "cloth")
	var m_pale := _m(cache, _col("#FFF2A8"), "cloth")
	var m_brown := _m(cache, _col("#7A4B24"), "gloss")
	var m_dark := _m(cache, _col("#55351C"), "gloss")
	var m_stem := _m(cache, _col("#7E9640"), "gloss")
	# peel collar folding over the shoulders
	_ring_y(root, Vector3(0.0, 0.305, 0.0), 0.160, 0.240, m_yel, Vector3(1.0, 1.0, 0.92), Vector3(-0.05, 0.0, 0.0))
	_ring_y(root, Vector3(0.0, 0.292, 0.0), 0.232, 0.252, m_pale, Vector3(1.0, 1.0, 0.92))
	# two big peel flaps down the back (split in the middle so tails emerge)
	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.125 * s, 0.270, 0.205), Vector3(0.170, 0.190, 0.055), m_yel, 0.55, Vector3(-0.28, 0.15 * s, 0.20 * s), 18, 9)
		_box(root, Vector3(0.180 * s, 0.135, 0.246), Vector3(0.185, 0.195, 0.050), m_yel, 0.55, Vector3(-0.12, 0.20 * s, 0.25 * s), 18, 9)
		# cream inner peel on the back face
		_box(root, Vector3(0.180 * s, 0.135, 0.275), Vector3(0.110, 0.155, 0.022), m_pale, 0.55, Vector3(-0.12, 0.20 * s, 0.25 * s), 16, 8)
		# brown banana tip
		_ell(root, Vector3(0.232 * s, 0.042, 0.272), Vector3(0.042, 0.040, 0.034), m_brown)
		# freckle
		_ell(root, Vector3(0.155 * s, 0.225, 0.243 + 0.0), Vector3(0.012, 0.017, 0.007), m_brown, Vector3(0.0, 0.0, 0.3 * s), false, 10)
	# short top fold + brown-green stem
	_box(root, Vector3(0.0, 0.318, 0.208), Vector3(0.220, 0.120, 0.060), m_yel, 0.55, Vector3(-0.45, 0.0, 0.0), 18, 9)
	MeshKit.cylinder(root, Vector3(0.0, 0.402, 0.218), 0.026, 0.090, m_stem, Vector3(-0.32, 0.0, 0.0), 0.020, 14)
	_ell(root, Vector3(0.0, 0.448, 0.200), Vector3(0.026, 0.022, 0.026), m_dark)

static func _shark_fin(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_blue := _m(cache, accent, "cloth")
	var m_deep := _m(cache, _col("#4E79A3"), "cloth")
	var m_light := _m(cache, _col("#9CC4E4"), "cloth")
	var m_cream := _m(cache, _col("#EAF3FA"), "gloss")
	# harness band + fin base saddle
	_box(root, Vector3(0.0, 0.300, 0.210), Vector3(0.440, 0.070, 0.038), m_deep, 0.55, Vector3.ZERO, 18, 8)
	_box(root, Vector3(0.0, 0.330, 0.240), Vector3(0.240, 0.150, 0.110), m_blue, 0.6, Vector3(-0.15, 0.0, 0.0), 20, 10)
	# main dorsal fin, leaning back over the tail
	var fin := MeshKit.cone(root, Vector3(0.0, 0.425, 0.262), 0.122, 0.012, 0.250, m_deep, Vector3(-0.58, 0.0, 0.0), 20)
	fin.scale = Vector3(0.30, 1.0, 1.0)
	# lighter stripe on the back face of the fin
	var inner := MeshKit.cone(root, Vector3(0.0, 0.420, 0.305), 0.075, 0.008, 0.185, m_light, Vector3(-0.58, 0.0, 0.0), 18)
	inner.scale = Vector3(0.22, 1.0, 1.0)
	# pectoral side fins peeking over the shoulders
	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.235 * s, 0.350, 0.215), Vector3(0.155, 0.070, 0.100), m_blue, 0.55, Vector3(-0.20, 0.0, 0.55 * s), 16, 8)
		_box(root, Vector3(0.270 * s, 0.328, 0.230), Vector3(0.085, 0.042, 0.070), m_cream, 0.55, Vector3(-0.20, 0.0, 0.55 * s), 14, 6, false)
		_ell(root, Vector3(0.180 * s, 0.300, 0.231), Vector3(0.018, 0.018, 0.012), m_cream, Vector3.ZERO, true, 10)

static func _merchant_pack(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var m_leather := _m(cache, _col("#8A5A32"), "cloth")
	var m_dark := _m(cache, _col("#5E3A22"), "cloth")
	var m_tan := _m(cache, _col("#B9824A"), "cloth")
	var m_gold := _m(cache, _col("#E8B45A"), "gold")
	var m_gold_d := _m(cache, _col("#C18B4A"), "gold")
	var m_cream := _m(cache, _col("#FFF0CC"), "cloth")
	# leather satchel on the upper back
	_box(root, Vector3(0.0, 0.295, 0.265), Vector3(0.280, 0.250, 0.130), m_leather, 0.55, Vector3.ZERO, 20, 10)
	# flap + gold buckle
	_box(root, Vector3(0.0, 0.365, 0.328), Vector3(0.270, 0.125, 0.055), m_tan, 0.55, Vector3(-0.25, 0.0, 0.0), 18, 8)
	_box(root, Vector3(0.0, 0.340, 0.362), Vector3(0.072, 0.062, 0.022), m_gold, 0.4, Vector3(-0.10, 0.0, 0.0), 14, 6)
	_box(root, Vector3(0.0, 0.340, 0.374), Vector3(0.042, 0.032, 0.010), m_dark, 0.4, Vector3.ZERO, 10, 5, false)
	# gold coin medallion on the pouch
	MeshKit.cylinder(root, Vector3(0.0, 0.250, 0.334), 0.052, 0.028, m_gold, Vector3(PI * 0.5, 0.0, 0.0), -1.0, 24)
	_ring_z(root, Vector3(0.0, 0.250, 0.351), 0.030, 0.044, m_gold_d)
	_star(root, Vector3(0.0, 0.250, 0.356), 0.028, m_cream, 0.0, 0.46, 0.012)
	# side coin pouch with spilling coins
	_ell(root, Vector3(0.175, 0.245, 0.305), Vector3(0.058, 0.070, 0.055), m_dark)
	MeshKit.cylinder(root, Vector3(0.190, 0.305, 0.325), 0.040, 0.018, m_gold, Vector3(PI * 0.5 - 0.35, 0.0, 0.25), -1.0, 20)
	MeshKit.cylinder(root, Vector3(0.155, 0.310, 0.305), 0.036, 0.018, m_gold, Vector3(PI * 0.5 + 0.20, 0.0, -0.20), -1.0, 20)
	_ell(root, Vector3(0.205, 0.345, 0.318), Vector3(0.030, 0.030, 0.012), m_gold, Vector3(0.8, 0.2, 0.3), true, 16)
	# straps removed; keep gold studs on pack
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.110 * s, 0.360, 0.355), Vector3(0.014, 0.014, 0.010), m_gold, Vector3.ZERO, true, 10)

static func _toast_pack(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var m_crust := _m(cache, _col("#B9742F"), "cloth")
	var m_bread := _m(cache, _col("#F6D98F"), "cloth")
	var m_butter := _m(cache, _col("#FFDD55"), "gloss")
	var m_strap := _m(cache, _col("#8A5A32"), "cloth")
	var m_cream := _m(cache, _col("#FFF3DC"), "paper")
	var m_dark := _m(cache, _col("#4A2E1A"), "gloss")
	var m_blush := _m(cache, _col("#F2A48C"), "cloth")
	# big toast slice backpack: crust slab + domed top, inset bread face
	_box(root, Vector3(0.0, 0.305, 0.282), Vector3(0.340, 0.330, 0.085), m_crust, 0.62, Vector3.ZERO, 22, 11)
	_ell(root, Vector3(0.0, 0.475, 0.282), Vector3(0.170, 0.067, 0.047), m_crust)
	_box(root, Vector3(0.0, 0.305, 0.292), Vector3(0.268, 0.260, 0.095), m_bread, 0.55, Vector3.ZERO, 22, 11)
	_ell(root, Vector3(0.0, 0.462, 0.292), Vector3(0.118, 0.054, 0.053), m_bread)
	# melty butter pat + drip
	_box(root, Vector3(0.0, 0.402, 0.345), Vector3(0.086, 0.070, 0.022), m_butter, 0.45, Vector3(0.08, 0.0, 0.05), 14, 6)
	_ell(root, Vector3(0.006, 0.364, 0.345), Vector3(0.024, 0.030, 0.018), m_butter, Vector3.ZERO, true, 14)
	# sleepy toast-buddy face
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.062 * s, 0.322, 0.342), Vector3(0.014, 0.019, 0.007), m_dark, Vector3(0.0, 0.0, 0.25 * s), false, 10)
		_ell(root, Vector3(0.102 * s, 0.287, 0.342), Vector3(0.024, 0.014, 0.007), m_blush, Vector3.ZERO, false, 10)
	_ell(root, Vector3(0.0, 0.282, 0.343), Vector3(0.014, 0.009, 0.007), m_dark, Vector3.ZERO, false, 10)
	# little "TOAST" deli label
	_box(root, Vector3(0.0, 0.185, 0.343), Vector3(0.165, 0.058, 0.012), m_cream, 0.4, Vector3.ZERO, 12, 5, false)
	MeshKit.label(root, "TOAST", Vector3(0.0, 0.187, 0.352), 0.046, _col("#8A5A32"), Vector3.ZERO, 0, _col("#FFF3DC"), true, true)
	# golden crumbs (straps removed)
	_ell(root, Vector3(-0.190, 0.205, 0.300), Vector3(0.018, 0.014, 0.014), m_crust, Vector3.ZERO, false, 10)
	_ell(root, Vector3(0.196, 0.155, 0.296), Vector3(0.014, 0.012, 0.012), m_crust, Vector3.ZERO, false, 10)

static func _boba_cup_pack(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var m_cup := _m(cache, _col("#E4D0F5"), "cupglass")
	var m_tea := _m(cache, _col("#E3C3A0"), "cloth")
	var m_pearl := _m(cache, _col("#3A2830"), "pearl")
	var m_lid := _m(cache, _col("#D7BCF0"), "gloss")
	var m_cream := _m(cache, _col("#FFF3E2"), "cloth")
	var m_pink := _m(cache, _col("#F3A6C3"), "gloss")
	var m_strap := _m(cache, _col("#6E4E96"), "cloth")
	# translucent cup + milk tea fill
	MeshKit.cylinder(root, Vector3(0.0, 0.325, 0.285), 0.098, 0.265, m_cup, Vector3.ZERO, 0.122, 32, false)
	MeshKit.cylinder(root, Vector3(0.0, 0.300, 0.285), 0.085, 0.205, m_tea, Vector3.ZERO, 0.105, 28)
	# pearls clustered at the bottom, peeking through the cup
	for k in 7:
		var a := -0.95 + 0.32 * float(k)
		var r := 0.086
		var py := 0.225 + 0.026 * float(k % 3)
		_ell(root, Vector3(sin(a) * r, py, 0.285 + cos(a) * r), Vector3(0.029, 0.029, 0.028), m_pearl, Vector3.ZERO, true, 16)
	# sealed lid: rim + dome
	MeshKit.cylinder(root, Vector3(0.0, 0.462, 0.285), 0.134, 0.028, m_lid, Vector3.ZERO, 0.136, 28)
	_ell(root, Vector3(0.0, 0.474, 0.285), Vector3(0.116, 0.058, 0.116), m_cream, Vector3.ZERO, true, 24)
	_ring_y(root, Vector3(0.0, 0.455, 0.285), 0.118, 0.145, m_lid)
	# bendy straw
	var srot := Vector3(0.08, 0.0, -0.30)
	MeshKit.cylinder(root, Vector3(0.078, 0.535, 0.295), 0.024, 0.160, m_pink, srot, 0.024, 16)
	MeshKit.cylinder(root, Vector3(0.128, 0.600, 0.302), 0.024, 0.060, m_pink, Vector3(0.08, 0.0, -1.25), 0.024, 16)
	MeshKit.cylinder(root, Vector3(0.071, 0.512, 0.295), 0.027, 0.014, m_cream, srot, 0.027, 16, false)
	# taro stripe band + BOBA label on the back of the cup
	_ring_y(root, Vector3(0.0, 0.286, 0.285), 0.102, 0.114, m_lid)
	_box(root, Vector3(0.0, 0.350, 0.392), Vector3(0.150, 0.076, 0.016), m_cream, 0.42, Vector3(-0.12, 0.0, 0.0), 14, 6, false)
	MeshKit.label(root, "BOBA", Vector3(0.0, 0.351, 0.403), 0.054, _col("#4A335C"), Vector3.ZERO, 0, _col("#FFF3E2"), true, true)
	# straps removed

static func _astro_pack(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_white := _m(cache, _col("#F7FAFF"), "gloss")
	var m_pale := _m(cache, accent, "gloss")
	var m_blue := _m(cache, _col("#3E63B8"), "gloss")
	var m_mint := _m(cache, _col("#9FF0D8"), "glow")
	var m_orange := _m(cache, _col("#FF9A4A"), "gloss")
	var m_gold := _m(cache, _col("#FFE18A"), "glow")
	# main pack body + accent panel + star badge
	_box(root, Vector3(0.0, 0.310, 0.270), Vector3(0.270, 0.270, 0.130), m_white, 0.5, Vector3.ZERO, 22, 11)
	_box(root, Vector3(0.0, 0.310, 0.340), Vector3(0.185, 0.185, 0.020), m_pale, 0.5, Vector3.ZERO, 18, 9)
	_star(root, Vector3(0.0, 0.332, 0.352), 0.070, m_mint, 0.0, 0.46, 0.014)
	_star(root, Vector3(0.062, 0.262, 0.352), 0.032, m_gold, 0.25, 0.46, 0.012)
	# handle arch on top
	MeshKit.arc(root, Vector3(0.0, 0.452, 0.250), 0.040, 0.066, 0.040, m_blue, 0.0, PI, 16)
	# twin thrusters + stabiliser fins
	for s in [-1.0, 1.0]:
		MeshKit.cylinder(root, Vector3(0.135 * s, 0.300, 0.300), 0.065, 0.250, m_white, Vector3.ZERO, 0.065, 24)
		_ell(root, Vector3(0.135 * s, 0.425, 0.300), Vector3(0.065, 0.065, 0.065), m_white)
		MeshKit.cylinder(root, Vector3(0.135 * s, 0.332, 0.300), 0.069, 0.052, m_blue, Vector3.ZERO, 0.069, 24)
		MeshKit.cylinder(root, Vector3(0.135 * s, 0.150, 0.300), 0.050, 0.060, m_orange, Vector3.ZERO, 0.056, 20)
		MeshKit.cone(root, Vector3(0.135 * s, 0.080, 0.300), 0.006, 0.044, 0.090, m_mint, Vector3.ZERO, 16)
		_box(root, Vector3(0.185 * s, 0.360, 0.270), Vector3(0.070, 0.100, 0.085), m_pale, 0.5, Vector3(0.0, 0.0, 0.30 * s), 14, 6)
	# control lights
	_ell(root, Vector3(-0.075, 0.196, 0.338), Vector3(0.014, 0.014, 0.008), m_mint, Vector3.ZERO, false, 10)
	_ell(root, Vector3(-0.040, 0.196, 0.338), Vector3(0.014, 0.014, 0.008), m_orange, Vector3.ZERO, false, 10)
	# straps removed

# ===========================================================================
# PAW PIECES — built in each ArmPivot's local frame; paw at ~(0, -0.17, -0.03).
# Both front paws are built by apply() (one "Piece_<id>" root per paw slot).
# ===========================================================================

static func _chicken_wings(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var m_yel := _m(cache, _col("#FFD45C"), "cloth")
	var m_cream := _m(cache, _col("#FFF3D0"), "cloth")
	var m_gold := _m(cache, _col("#F2B23A"), "cloth")
	# two fluffy chick wings perched cleanly on the back (no straps)
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.145 * s, 0.255, 0.235), Vector3(0.135, 0.088, 0.048), m_yel, Vector3(0.12, -0.35 * s, -0.28 * s), true, 18)
		_ell(root, Vector3(0.185 * s, 0.210, 0.245), Vector3(0.095, 0.060, 0.036), m_cream, Vector3(0.12, -0.38 * s, -0.38 * s), true, 16)
		_ell(root, Vector3(0.110 * s, 0.285, 0.228), Vector3(0.070, 0.050, 0.036), m_gold, Vector3(0.10, -0.25 * s, -0.18 * s), true, 14)

static func _piano_bowtie(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_navy := _m(cache, accent, "gloss")
	var m_cream := _m(cache, _col("#FFF8EC"), "cloth")
	var m_black := _m(cache, _col("#1A1D2A"), "gloss")
	var m_neon := _m(cache, _col("#4EE88A"), "gloss")
	# crisp piano-key bow tie sitting cleanly under the chin/chest
	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.082 * s, 0.268, -0.205), Vector3(0.115, 0.078, 0.030), m_navy, 0.45, Vector3(0.14, 0.16 * s, -0.10 * s), 16, 8)
		_box(root, Vector3(0.082 * s, 0.268, -0.221), Vector3(0.082, 0.044, 0.010), m_cream, 0.35, Vector3(0.14, 0.16 * s, -0.10 * s), 12, 6, false)
		_box(root, Vector3(0.082 * s, 0.278, -0.226), Vector3(0.022, 0.024, 0.010), m_black, 0.30, Vector3(0.14, 0.16 * s, -0.10 * s), 10, 5, false)
	# center knot + neon accent pin
	_box(root, Vector3(0.0, 0.268, -0.214), Vector3(0.052, 0.052, 0.038), m_navy, 0.55, Vector3(0.14, 0.0, 0.0), 14, 6)
	_ell(root, Vector3(0.0, 0.268, -0.236), Vector3(0.014, 0.014, 0.010), m_neon, Vector3.ZERO, true, 12)

static func _chicken_feet(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var m_orange := _m(cache, _col("#F5A623"), "gloss")
	var m_cream := _m(cache, _col("#FFF3D0"), "cloth")
	# orange boot covering the paw + ankle
	_ell(root, Vector3(0.0, -0.176, -0.036), Vector3(0.080, 0.072, 0.090), m_orange)
	_ell(root, Vector3(0.0, -0.122, -0.020), Vector3(0.070, 0.060, 0.072), m_orange)
	# fluffy cream cuff at the wrist
	_ring_y(root, Vector3(0.0, -0.100, -0.016), 0.056, 0.086, m_cream)
	# three chunky toes at the front + little cream claws
	_ell(root, Vector3(0.0, -0.190, -0.126), Vector3(0.036, 0.028, 0.040), m_orange, Vector3.ZERO, true, 16)
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.046 * s, -0.188, -0.112), Vector3(0.033, 0.026, 0.036), m_orange, Vector3.ZERO, true, 16)
		_ell(root, Vector3(0.048 * s, -0.194, -0.145), Vector3(0.014, 0.011, 0.016), m_cream, Vector3.ZERO, false, 10)
	_ell(root, Vector3(0.0, -0.194, -0.164), Vector3(0.015, 0.012, 0.016), m_cream, Vector3.ZERO, false, 10)
	# tiny feather tuft at the heel
	_ell(root, Vector3(0.0, -0.112, 0.040), Vector3(0.040, 0.045, 0.036), m_cream)

static func _piano_mittens(c: Dictionary) -> void:
	var root: Node3D = c["root"]
	var cache: Dictionary = c["cache"]
	var accent: Color = c["accent"]
	var m_cream := _m(cache, _col("#FFF8EC"), "cloth")
	var m_navy := _m(cache, accent, "gloss")
	var m_black := _m(cache, _col("#1A1D2A"), "gloss")
	var m_neon := _m(cache, _col("#4EE88A"), "gloss")
	# soft mitten palm
	_box(root, Vector3(0.0, -0.176, -0.035), Vector3(0.152, 0.128, 0.170), m_cream, 0.75, Vector3.ZERO, 20, 10)
	# navy + neon layered cuff
	_ring_y(root, Vector3(0.0, -0.100, -0.015), 0.056, 0.088, m_navy)
	_ring_y(root, Vector3(0.0, -0.092, -0.015), 0.062, 0.080, m_neon)
	# three mitten finger bumps
	_ell(root, Vector3(0.0, -0.184, -0.122), Vector3(0.032, 0.034, 0.034), m_cream, Vector3.ZERO, true, 16)
	for s in [-1.0, 1.0]:
		_ell(root, Vector3(0.046 * s, -0.184, -0.112), Vector3(0.029, 0.031, 0.032), m_cream, Vector3.ZERO, true, 16)
	# black key block on the back of the hand + white-key divider stripes
	_box(root, Vector3(0.0, -0.138, -0.105), Vector3(0.050, 0.034, 0.080), m_black, 0.35, Vector3(0.45, 0.0, 0.0), 14, 6)
	_box(root, Vector3(0.0, -0.112, -0.030), Vector3(0.006, 0.020, 0.118), m_navy, 0.4, Vector3.ZERO, 10, 4, false)
	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.040 * s, -0.112, -0.030), Vector3(0.006, 0.020, 0.118), m_navy, 0.4, Vector3.ZERO, 10, 4, false)
	# neon-green action button
	_ell(root, Vector3(0.0, -0.142, 0.024), Vector3(0.018, 0.018, 0.014), m_neon, Vector3.ZERO, true, 12)
