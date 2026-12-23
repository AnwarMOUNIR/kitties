class_name CatParts
extends RefCounted
## Per-cat original add-on parts + skeleton morph table for the shared legacy Meshy body
## (owner playtest 2, item 6). The body mesh is shared; identity comes from:
##  - a per-cat bone-morph table (head shape/scale, torso girth, limb thickness, overall size);
##  - original procedural parts attached rigidly to legacy bones: 7 tail silhouettes
##    (ringed / plume / stub / tuft / crook / wispy / cord / cup), chest ruffs, cheek fluff,
##    ear tufts, big round ear shells, retro visor + vent cheeks.
## All coordinates below are in the legacy GLB's model space at rest (cat is 0.70 m tall,
## +Y up, -Z front, +Z back, +X cat's right). The wrapper (KittenBody) scales model space
## by 1.1714 to the 0.82 m shared envelope. Add-ons are pure visual nodes: no physics.

const BONE_REST := {
	"Root": Vector3(0.0, 0.12, 0.0),
	"Hind1": Vector3(0.09, 0.158, 0.0),
	"Hind-1": Vector3(-0.09, 0.158, 0.0),
	"Spine": Vector3(0.0, 0.24, 0.0),
	"Fore1": Vector3(0.145, 0.39, 0.0),
	"Fore-1": Vector3(-0.145, 0.39, 0.0),
	"Paw1": Vector3(0.158936, 0.326511, 0.0),
	"Paw-1": Vector3(-0.158936, 0.326511, 0.0),
	"Head": Vector3(0.0, 0.46, 0.0),
	"Tail": Vector3(0.0, 0.205, 0.105),
}

const SLEEK_IDS := ["ombre", "citron", "button"]

## Per-cat silhouette table. `head`: local head-bone shape scale; `spine`: torso girth (x, y, z);
## `arm`/`leg`/`paw`: uniform limb scale; `root`: whole-cat size (body_scale trait).
static func morph_for(cat_def: Dictionary) -> Dictionary:
	var id := str(cat_def.get("id", "tigrou"))
	var coat: Dictionary = cat_def.get("coat", {})
	var hs := float(cat_def.get("head_scale", 1.0))
	var bs := float(cat_def.get("body_scale", 1.0))
	var stocky := bool(coat.get("stocky", false))
	var sleek := id in SLEEK_IDS
	var hshape := Vector3.ONE
	match id:
		"mochi": hshape = Vector3(1.10, 0.99, 1.05)       # round mochi head, chubby cheeks
		"flocon": hshape = Vector3(0.99, 0.98, 1.00)
		"button": hshape = Vector3(0.97, 1.02, 0.97)      # sleek, narrow tuxedo head
		"citron": hshape = Vector3(0.98, 1.04, 0.98)      # tall slim sunny face
		"ombre": hshape = Vector3(0.97, 1.05, 0.97)       # narrow tall charcoal face
		"miette": hshape = Vector3(1.03, 1.00, 1.03)      # soft round longhair
		"pistache": hshape = Vector3(1.08, 0.99, 1.05)    # wide calico cheeks (distinct silhouette, no add-on tail)
		"msemen-kitty": hshape = Vector3(1.04, 0.97, 1.02) # flat wide "folded pastry" head
		"couscous-cat": hshape = Vector3(1.05, 0.99, 1.02)
		"microwave-kitty": hshape = Vector3(1.02, 1.00, 1.03) # boxy
		"boba-cat": hshape = Vector3(1.07, 1.00, 1.05)    # round taro bun head
		"companion": hshape = Vector3(1.05, 1.02, 1.00)   # big-headed pocket pal
	var spine := Vector3.ONE
	var arm := 1.0
	var leg := 1.0
	var paw := 1.0
	if stocky:
		spine = Vector3(1.11, 0.965, 1.10)
		arm = 1.13
		leg = 1.13
		paw = 1.12
	elif sleek:
		spine = Vector3(0.93, 1.025, 0.95)
		arm = 0.92
		leg = 0.92
		paw = 0.94
	elif id == "flocon":
		spine = Vector3(0.97, 1.0, 0.98)
		arm = 0.96
		leg = 0.97
	if id == "miette":
		spine = Vector3(1.02, 0.98, 1.03)
	if id == "pistache":
		spine *= Vector3(1.03, 0.98, 1.02)
	if id == "msemen-kitty":
		spine *= Vector3(1.03, 0.98, 1.0)
		paw = 1.16
	return {
		"root": bs,
		"head": Vector3(hs * hshape.x, hs * hshape.y, hs * hshape.z),
		"head_shape_mean": (hshape.x + hshape.y + hshape.z) / 3.0,
		"spine": spine,
		"arm": arm,
		"leg": leg,
		"paw": paw,
	}

static func _col(coat: Dictionary, key: String, fallback: String = "#C97A45") -> Color:
	var raw: Variant = coat.get(key, fallback)
	if raw is Color:
		return raw
	return Color(str(raw))

static func _mat(_cfg: Dictionary, color: Color, kind: String = "fur") -> Material:
	# Soft plush StandardMaterial (cheap to build: the cosmetic smoke builds ~500 rigs, and
	# the procedural fur shader added ~3 min of per-mesh material duplication in tests).
	if kind == "cream":
		return MeshKit.mat(color, {"roughness": 0.92, "specular": 0.18, "rim": 0.34, "rim_tint": 0.55})
	return MeshKit.mat(color, {"roughness": 0.86, "specular": 0.22, "rim": 0.30, "rim_tint": 0.55})

static func _ell(p: Node3D, pos: Vector3, radii: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, segs: int = 20, shadow: bool = true) -> MeshInstance3D:
	return MeshKit.sphere(p, pos, radii, mat, rot, shadow, segs)

static func _leaf(p: Node3D, pos: Vector3, direction: Vector3, length: float, width: float, mat: Material, bend: float = 0.28, cols: int = 10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = CatFur.tuft_mesh(length, width, bend, 9, cols)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var ydir := direction.normalized()
	var ref := Vector3(0, 0, 1) if absf(ydir.z) < 0.85 else Vector3(1, 0, 0)
	var xdir := ydir.cross(ref).normalized()
	var zdir := xdir.cross(ydir).normalized()
	mi.transform = Transform3D(Basis(xdir, ydir, zdir), pos)
	p.add_child(mi)
	return mi

## Smooth plush chain: subdivides the control polyline and overlaps ellipsoids so tails read
## as continuous furry tubes rather than bead rows.
static func _chain(parent: Node3D, pts: Array, rads: Array, mats: Array, sub: int = 2, segs: int = 20, squash: Vector3 = Vector3.ONE) -> void:
	var n := pts.size()
	for i in n - 1:
		for k in sub:
			var f := float(k) / float(sub)
			var p: Vector3 = (pts[i] as Vector3).lerp(pts[i + 1] as Vector3, f)
			var r: float = lerpf(float(rads[i]), float(rads[i + 1]), f)
			_ell(parent, p, Vector3(r, r, r) * squash, mats[i], Vector3.ZERO, segs)
	_ell(parent, pts[n - 1] as Vector3, Vector3.ONE * float(rads[n - 1]) * squash, mats[n - 1], Vector3.ZERO, segs)

# ===========================================================================
# Public: build all add-ons under the three part anchors. Returns bone anchors.
# ===========================================================================
static func build_extra_anchors(model: Node3D) -> Dictionary:
	var out := {}
	for key in ["tail", "head_extra", "spine_extra"]:
		var n := Node3D.new()
		n.name = "PartAnchor_" + key
		model.add_child(n)
		out[key] = n
	return out

static func build_addons(model: Node3D, cat_def: Dictionary, anchors: Dictionary) -> void:
	var id := str(cat_def.get("id", "tigrou"))
	var coat: Dictionary = cat_def.get("coat", {})
	var cfg: Dictionary = CatFur.config(cat_def)
	# Third pass (owner): no custom add-on tails — every cat keeps the single legacy
	# body tail only (the added tails read as a second tail and were removed).
	var fluff := float(coat.get("cheek_fluff", 0.4))
	_build_cheek_fluff(anchors["head_extra"], cat_def, coat, cfg, fluff)
	_build_ear_extras(anchors["head_extra"], cat_def, coat, cfg, fluff)
	if bool(coat.get("ruff", false)):
		_build_ruff(anchors["spine_extra"], cat_def, coat, cfg, id)
	if bool(coat.get("visor", false)):
		_build_retro(anchors["head_extra"], coat, cfg)

# ===========================================================================
# Tails — one recognisable silhouette per catalog tail_type
# ===========================================================================
static func _build_tail(parent: Node3D, cat_def: Dictionary, coat: Dictionary, cfg: Dictionary) -> void:
	var ttype := str(coat.get("tail_type", "ringed"))
	var base := _col(coat, "base")
	var stripe := _col(coat, "stripe", "#5A2D1C")
	var cream := _col(coat, "cream", "#F9E8CE")
	var pat := str(coat.get("pattern", "tabby"))
	var m_base := _mat(cfg, base)
	var m_stripe := _mat(cfg, stripe)
	var m_cream := _mat(cfg, cream, "cream")
	var stocky := bool(coat.get("stocky", false))
	var g := 1.07 if stocky else 1.0
	match ttype:
		"stub":
			# plush pom-pom bob curling up behind the rump — Mochi's round bob, Button's neat stub
			var pts := [Vector3(0, 0.225, 0.105), Vector3(0.0, 0.258, 0.16), Vector3(0.004, 0.30, 0.195), Vector3(0.012, 0.345, 0.21), Vector3(0.03, 0.385, 0.205)]
			var rads := [0.056 * g, 0.070 * g, 0.076 * g, 0.068 * g, 0.046 * g]
			_chain(parent, pts, rads, [m_base, m_base, m_base, m_base, m_cream], 2, 20)
			_leaf(parent, Vector3(0.03, 0.375, 0.20), Vector3(0.25, 0.9, 0.25), 0.075, 0.034, m_cream)
			_leaf(parent, Vector3(0.01, 0.37, 0.22), Vector3(-0.25, 0.85, 0.35), 0.065, 0.03, m_cream)
		"plume":
			# big fluffy longhair plume sweeping up the back and curling at the tip
			var pts := [Vector3(0, 0.222, 0.10), Vector3(0.0, 0.255, 0.165), Vector3(0.008, 0.30, 0.225), Vector3(0.022, 0.355, 0.267), Vector3(0.042, 0.41, 0.288), Vector3(0.066, 0.465, 0.29), Vector3(0.092, 0.512, 0.272), Vector3(0.118, 0.55, 0.245)]
			var rads := [0.052, 0.072, 0.088 * g, 0.095 * g, 0.092 * g, 0.082 * g, 0.066 * g, 0.046 * g]
			var mats: Array = []
			for i in pts.size():
				if pat == "points":
					mats.append(m_cream if i >= 5 else m_stripe)
				elif pat == "solid" and str(cat_def.get("id", "")) == "companion":
					mats.append(m_cream if i >= 4 else m_base)
				else:
					mats.append(m_cream if i >= 4 else m_base)
			_chain(parent, pts, rads, mats, 2, 22, Vector3(1.03, 1.0, 1.02))
			# feathery plume leaves fanning from the tip
			var tip := Vector3(0.11, 0.53, 0.255)
			var dirs := [Vector3(0.25, 0.92, 0.15), Vector3(-0.12, 0.96, 0.2), Vector3(0.48, 0.72, 0.28), Vector3(0.05, 0.8, 0.55), Vector3(-0.3, 0.74, 0.35)]
			for i in dirs.size():
				_leaf(parent, tip + Vector3(0.0, 0.01 * i, 0.0), dirs[i], 0.10 - 0.012 * i, 0.038 - 0.003 * i, m_cream if i < 3 else (m_stripe if pat == "points" else m_base))
		"tuft":
			# medium tail ending in a big round tuft (Citron, Couscous)
			var pts := [Vector3(0, 0.222, 0.10), Vector3(0.012, 0.252, 0.152), Vector3(0.034, 0.29, 0.198), Vector3(0.058, 0.332, 0.232)]
			var rads := [0.048, 0.047, 0.043, 0.039]
			_chain(parent, pts, rads, [m_base, m_stripe if pat == "tabby" else m_base, m_base, m_base], 2, 18)
			var tc := Vector3(0.082, 0.385, 0.248)
			_ell(parent, tc, Vector3(0.078, 0.088, 0.070) * g, m_cream, Vector3(0, 0, -0.25), 22)
			var dirs2 := [Vector3(0.15, 0.95, 0.25), Vector3(-0.35, 0.85, 0.35), Vector3(0.55, 0.72, 0.3), Vector3(0.05, 0.7, 0.65), Vector3(0.4, 0.6, -0.15)]
			for i in dirs2.size():
				_leaf(parent, tc + Vector3(0.01 * i, 0.035, 0.0), dirs2[i], 0.095 - 0.008 * i, 0.036 - 0.003 * i, m_cream)
		"crook":
			# calico kinked tail: out to the side, then a sharp crook upward
			var dark := Color("#4B342C")
			for pt in coat.get("patches", []):
				if str(pt.get("color", "")) != "" and str(pt.get("part", "")) != "ear_l" and str(pt.get("part", "")) != "ear_r":
					dark = Color(str(pt["color"]))
					break
			var m_dark := _mat(cfg, dark)
			var m_orange := _mat(cfg, stripe)
			var pts := [Vector3(0, 0.222, 0.10), Vector3(0.032, 0.243, 0.153), Vector3(0.082, 0.268, 0.203), Vector3(0.146, 0.288, 0.238), Vector3(0.21, 0.302, 0.25), Vector3(0.268, 0.314, 0.238), Vector3(0.308, 0.356, 0.218), Vector3(0.306, 0.415, 0.198), Vector3(0.288, 0.462, 0.186)]
			var rads := [0.05, 0.05, 0.048, 0.046, 0.042, 0.038, 0.033, 0.028, 0.024]
			var mats := [m_cream, m_cream, m_orange, m_orange, m_orange, m_dark, m_dark, m_orange, m_cream]
			_chain(parent, pts, rads, mats, 2, 18)
			_leaf(parent, pts[8], Vector3(0.2, 0.9, 0.15), 0.07, 0.03, m_cream)
		"wispy":
			# Ombre's long thin wavy wisp tail with violet ghost-tip strands
			var violet := Color("#6A5588")
			var m_violet := _mat(cfg, violet)
			var pts := [Vector3(0, 0.222, 0.10), Vector3(0.02, 0.25, 0.15), Vector3(0.05, 0.283, 0.205), Vector3(0.095, 0.312, 0.255), Vector3(0.15, 0.328, 0.296), Vector3(0.21, 0.324, 0.322), Vector3(0.266, 0.30, 0.337), Vector3(0.312, 0.266, 0.346)]
			var rads := [0.044, 0.039, 0.034, 0.029, 0.024, 0.019, 0.015, 0.011]
			var wm: Array = []
			for i in pts.size():
				wm.append(m_violet if i % 2 == 1 else m_base)
			_chain(parent, pts, rads, wm, 2, 18)
			_leaf(parent, pts[7], Vector3(0.55, -0.3, 0.45), 0.085, 0.028, m_violet)
			_leaf(parent, pts[7], Vector3(0.7, 0.1, 0.45), 0.07, 0.022, m_base)
			_leaf(parent, pts[6], Vector3(0.25, 0.5, 0.55), 0.06, 0.02, m_violet)
		"cord":
			match_cord(parent, coat, cfg)
		"cup":
			_build_cup_tail(parent, coat, cfg)
		_:
			# ringed (Tigrou, Msemen Kitty): classic striped plush tail curling up-right
			var pts := [Vector3(0, 0.222, 0.10), Vector3(0.014, 0.238, 0.155), Vector3(0.044, 0.262, 0.207), Vector3(0.086, 0.296, 0.247), Vector3(0.136, 0.33, 0.272), Vector3(0.19, 0.366, 0.283), Vector3(0.242, 0.402, 0.278), Vector3(0.288, 0.438, 0.258)]
			var rads := [0.048, 0.052, 0.052, 0.05, 0.047, 0.043, 0.038, 0.031]
			var rm: Array = []
			for i in pts.size():
				rads[i] = float(rads[i]) * g
				rm.append(m_stripe if i in [2, 4, 6] else (m_cream if i == 7 else m_base))
			_chain(parent, pts, rads, rm, 2, 20)
			_leaf(parent, pts[7], Vector3(0.45, 0.8, 0.15), 0.085, 0.034, m_cream)
			_leaf(parent, pts[7], Vector3(0.25, 0.75, 0.45), 0.07, 0.028, m_cream)

static func match_cord(parent: Node3D, coat: Dictionary, cfg: Dictionary) -> void:
	# Microwave Kitty's electric cord tail with a chunky plug
	var dark := Color("#3B4050")
	var m_cord := _mat(cfg, dark)
	var m_metal := _mat(cfg, Color("#AEB7C4"), "fur")
	var m_brass := _mat(cfg, Color("#E2C27A"), "fur")
	var pts := [Vector3(0, 0.222, 0.10), Vector3(0.012, 0.20, 0.155), Vector3(0.042, 0.18, 0.21), Vector3(0.092, 0.178, 0.256), Vector3(0.152, 0.195, 0.283), Vector3(0.222, 0.225, 0.286), Vector3(0.29, 0.252, 0.266), Vector3(0.342, 0.264, 0.236)]
	var mi := MeshInstance3D.new()
	mi.mesh = CatFur.curve_tube_mesh(pts, 0.021, 0.018, 8)
	mi.material_override = m_cord
	parent.add_child(mi)
	# moulded strain relief at the rump
	_ell(parent, Vector3(0, 0.218, 0.115), Vector3(0.04, 0.04, 0.04), m_cord, Vector3.ZERO, 14)
	# plug body + two brass prongs
	_ell(parent, Vector3(0.375, 0.267, 0.218), Vector3(0.052, 0.044, 0.038), m_metal, Vector3(0, 0, -0.15), 18)
	_ell(parent, Vector3(0.326, 0.262, 0.235), Vector3(0.03, 0.034, 0.03), m_cord, Vector3.ZERO, 14)
	for zz in [0.203, 0.233]:
		var pr := MeshKit.cylinder(parent, Vector3(0.438, 0.271, zz), 0.009, 0.05, m_brass, Vector3(0, 0, -PI * 0.5), 0.007, 10, false)
		pr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _build_cup_tail(parent: Node3D, coat: Dictionary, cfg: Dictionary) -> void:
	# Boba Cat's bubble-tea cup tail: cup, dome lid, straw, tapioca pearls
	var base := _col(coat, "base")
	var stripe := _col(coat, "stripe", "#3B2748")
	var cream := _col(coat, "cream", "#F8EADB")
	var m_base := _mat(cfg, base)
	var m_dark := _mat(cfg, stripe)
	var m_cream := _mat(cfg, cream, "cream")
	var m_gloss := CatFur.make_material(cream.lerp(Color.WHITE, 0.25), cfg, false, "cream")
	# tail stalk from the rump up into the cup base
	var pts := [Vector3(0, 0.222, 0.10), Vector3(0.0, 0.248, 0.145), Vector3(0.0, 0.275, 0.175)]
	var rads := [0.048, 0.044, 0.04]
	for i in pts.size():
		_ell(parent, pts[i], Vector3(rads[i], rads[i], rads[i]), m_base, Vector3.ZERO, 18)
	# tapered cup body
	MeshKit.cylinder(parent, Vector3(0, 0.322, 0.205), 0.056, 0.115, m_gloss, Vector3.ZERO, 0.072, 24)
	# glossy rim + dome lid
	MeshKit.torus(parent, Vector3(0, 0.381, 0.205), 0.066, 0.08, m_cream, Vector3.ZERO)
	_ell(parent, Vector3(0, 0.388, 0.205), Vector3(0.068, 0.024, 0.068), m_base, Vector3.ZERO, 20)
	# fat straw angled up-right
	var straw := MeshKit.cylinder(parent, Vector3(0.036, 0.452, 0.182), 0.013, 0.16, m_base, Vector3(0.22, 0.0, -0.32), 0.013, 12, false)
	straw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	MeshKit.torus(parent, Vector3(0.068, 0.497, 0.168), 0.010, 0.017, m_dark, Vector3(0.22, 0.0, -0.32))
	# pearls clustered at the bottom, visible through the cup front
	for p in [Vector3(-0.03, 0.285, 0.235), Vector3(0.02, 0.283, 0.242), Vector3(0.048, 0.292, 0.228), Vector3(-0.045, 0.30, 0.222), Vector3(0.0, 0.302, 0.245), Vector3(0.03, 0.312, 0.24)]:
		_ell(parent, p, Vector3(0.017, 0.017, 0.017), m_dark, Vector3.ZERO, 12, false)

# ===========================================================================
# Ruffs, cheek fluff, ear extras, retro visor
# ===========================================================================
static func _build_ruff(parent: Node3D, cat_def: Dictionary, coat: Dictionary, cfg: Dictionary, id: String) -> void:
	var cream := _col(coat, "cream", "#F9E8CE")
	var base := _col(coat, "base")
	var m_cream := _mat(cfg, cream, "cream")
	var m_soft := _mat(cfg, cream.lerp(base, 0.25), "fur")
	var big := id in ["miette", "flocon"]
	var cy := 0.432
	var rx := 0.128
	var rz := 0.105
	var cz := -0.078
	var n := 12 if big else 10
	for layer in 2:
		var y := cy - 0.028 * float(layer)
		var sc := 1.0 if layer == 0 else 0.92
		for i in n:
			var a := TAU * float(i) / float(n) + (0.12 if layer == 1 else 0.0)
			var px := sin(a) * rx * sc
			var pz := cz - cos(a) * rz * sc
			var front := cos(a) * 0.5 + 0.5
			var rr := Vector3(0.053, 0.064, 0.052) * (1.0 + 0.11 * front) * (1.08 if big else 1.0)
			var rot := Vector3(-0.25 * cos(a), 0.0, 0.45 * sin(a))
			_ell(parent, Vector3(px, y - 0.012 * front, pz), rr, m_cream if layer == 0 else m_soft, rot, 18)
	# cascading chest bib fluff leaves at the front (longhair cats get more)
	var front_n := 5 if big else 3
	for k in front_n:
		var t := float(k) / float(maxi(1, front_n - 1))
		var x := (t - 0.5) * (0.20 if big else 0.13)
		var y2 := 0.405 - 0.03 * absf(t - 0.5) * 2.0
		_leaf(parent, Vector3(x, y2, -0.175 - 0.015 * (1.0 - absf(t - 0.5) * 2.0)), Vector3(x * 1.8, -0.86, -0.35), (0.12 if big else 0.085) - 0.02 * absf(t - 0.5) * 2.0, 0.042, m_cream, 0.22)
	if big:
		for s in [-1, 1]:
			_leaf(parent, Vector3(0.115 * s, 0.455, -0.10), Vector3(0.55 * s, 0.35, -0.55), 0.085, 0.034, m_soft)
			_leaf(parent, Vector3(0.15 * s, 0.42, -0.06), Vector3(0.8 * s, -0.25, -0.3), 0.075, 0.034, m_cream)

static func _build_cheek_fluff(parent: Node3D, cat_def: Dictionary, coat: Dictionary, cfg: Dictionary, fluff: float) -> void:
	if fluff < 0.52:
		return
	var cream := _col(coat, "cream", "#F9E8CE")
	var base := _col(coat, "base")
	var pat := str(coat.get("pattern", "tabby"))
	var fl_col := cream.lerp(base, 0.32) if pat in ["tabby", "speckle", "bicolor", "tuxedo", "retro"] else cream.lerp(base, 0.22)
	var m_fl := _mat(cfg, fl_col, "fur")
	var strength := clampf((fluff - 0.50) / 0.50, 0.1, 1.0)
	for side in [-1, 1]:
		# small soft cheek puffs hugging the face sides (kept behind the eye line)
		_ell(parent, Vector3(0.123 * side, 0.528, -0.060), Vector3(0.024 + 0.020 * strength, 0.032 + 0.022 * strength, 0.030 + 0.016 * strength), m_fl, Vector3(0, 0, -0.28 * side), 18)
		_ell(parent, Vector3(0.117 * side, 0.497, -0.058), Vector3(0.021 + 0.017 * strength, 0.027 + 0.019 * strength, 0.026 + 0.014 * strength), m_fl, Vector3(0, 0, -0.44 * side), 18)
		if fluff >= 0.72:
			_ell(parent, Vector3(0.112 * side, 0.558, -0.060), Vector3(0.022 + 0.014 * strength, 0.030 + 0.016 * strength, 0.026 + 0.013 * strength), m_fl, Vector3(0, 0, -0.10 * side), 18)
		# hanging "mutton chop" fur leaves for the longhair cats
		if fluff >= 0.78:
			_leaf(parent, Vector3(0.128 * side, 0.525, -0.068), Vector3(0.42 * side, -0.82, -0.15), 0.085 + 0.03 * (fluff - 0.78) / 0.22, 0.038, m_fl, 0.25)
			_leaf(parent, Vector3(0.116 * side, 0.508, -0.056), Vector3(0.22 * side, -0.9, 0.12), 0.07, 0.032, m_fl, 0.2)
			_leaf(parent, Vector3(0.130 * side, 0.548, -0.056), Vector3(0.62 * side, -0.35, -0.2), 0.06, 0.03, m_fl, 0.22)
		elif fluff >= 0.60:
			_leaf(parent, Vector3(0.124 * side, 0.516, -0.062), Vector3(0.5 * side, -0.72, -0.2), 0.05, 0.026, m_fl, 0.25)

static func _build_ear_extras(parent: Node3D, cat_def: Dictionary, coat: Dictionary, cfg: Dictionary, fluff: float) -> void:
	var id := str(cat_def.get("id", "tigrou"))
	var ears := str(coat.get("ears", "round"))
	var base := _col(coat, "base")
	var cream := _col(coat, "cream", "#F9E8CE")
	var stripe := _col(coat, "stripe", "#5A2D1C")
	var m_cream := _mat(cfg, cream, "cream")
	var m_base := _mat(cfg, base)
	var m_stripe := _mat(cfg, stripe)
	if ears == "big_round" or id == "couscous-cat":
		# Couscous Cat: big round outer ear shells layered over the shared ears + tufts
		var inner := _col(coat, "inner_ear", "#F2CEAA")
		var m_inner := _mat(cfg, inner, "fur")
		for side in [-1, 1]:
			_ell(parent, Vector3(0.124 * side, 0.648, -0.082), Vector3(0.062, 0.082, 0.04), m_base, Vector3(-0.12, 0.0, -0.24 * side), 20)
			_ell(parent, Vector3(0.127 * side, 0.652, -0.11), Vector3(0.038, 0.054, 0.022), m_inner, Vector3(-0.12, 0.0, -0.24 * side), 18)
			_leaf(parent, Vector3(0.124 * side, 0.705, -0.078), Vector3(0.36 * side, 0.9, 0.1), 0.046, 0.024, m_base, 0.24)
			_leaf(parent, Vector3(0.112 * side, 0.70, -0.07), Vector3(-0.12 * side, 0.94, -0.12), 0.038, 0.02, m_base, 0.24)
	elif ears == "tuft" or id == "citron":
		# Citron: short lynx-like ear-tip tufts (subtle, coat-coloured — not white horns)
		for side in [-1, 1]:
			_leaf(parent, Vector3(0.116 * side, 0.684, -0.078), Vector3(0.32 * side, 0.9, 0.08), 0.062, 0.024, m_base if side > 0 else m_stripe, 0.25)
			_leaf(parent, Vector3(0.118 * side, 0.682, -0.084), Vector3(0.08 * side, 0.95, -0.14), 0.048, 0.02, m_stripe if side > 0 else m_base, 0.25)
			_leaf(parent, Vector3(0.130 * side, 0.672, -0.07), Vector3(0.58 * side, 0.74, 0.1), 0.042, 0.02, m_base, 0.25)
	elif fluff >= 0.85 and ears != "upright":
		# soft longhair ear wisps for Miette / Flocon (short & soft, tucked against the ear edge)
		for side in [-1, 1]:
			_leaf(parent, Vector3(0.118 * side, 0.682, -0.08), Vector3(0.42 * side, 0.86, 0.04), 0.040, 0.022, m_cream, 0.3)
			_leaf(parent, Vector3(0.106 * side, 0.674, -0.078), Vector3(0.02 * side, 0.93, -0.14), 0.034, 0.018, m_cream, 0.3)

static func _build_retro(parent: Node3D, coat: Dictionary, cfg: Dictionary) -> void:
	# Microwave Kitty: mint display visor sized for the shared legacy head + vent cheek slats
	var m_screen := MeshKit.mat(Color("#2B2E3A"), {"roughness": 0.38, "metallic": 0.45, "specular": 0.6, "rim": 0.3})
	var m_mint := MeshKit.mat(Color("#8BF0D0"), {"emission": Color("#8BF0D0"), "emission_energy": 1.9, "roughness": 0.35, "unshaded": true})
	var m_metal := MeshKit.mat(Color("#9AA5B4"), {"roughness": 0.3, "metallic": 0.72, "specular": 0.8})
	var m_vent := MeshKit.mat(Color("#3B4050"), {"roughness": 0.45, "metallic": 0.5, "specular": 0.5})
	# rounded visor screen shell hugging the face above the muzzle
	MeshKit.soft_box(parent, Vector3(0.0, 0.576, -0.214), Vector3(0.212, 0.088, 0.062), m_screen, 0.42, Vector3(-0.06, 0.0, 0.0), 24, 12)
	# glowing mint display eyes (two rounded bars + tiny status dash)
	for s in [-1.0, 1.0]:
		MeshKit.soft_box(parent, Vector3(0.045 * s, 0.584, -0.252), Vector3(0.056, 0.028, 0.014), m_mint, 0.52, Vector3(0, 0, 0.06 * s), 14, 6, false)
		MeshKit.soft_box(parent, Vector3(0.045 * s, 0.558, -0.252), Vector3(0.038, 0.01, 0.012), m_mint, 0.52, Vector3.ZERO, 12, 4, false)
	MeshKit.soft_box(parent, Vector3(0.0, 0.548, -0.251), Vector3(0.042, 0.011, 0.012), m_mint, 0.52, Vector3.ZERO, 12, 4, false)
	# side antenna + mint bulb
	MeshKit.cylinder(parent, Vector3(0.066, 0.70, -0.06), 0.007, 0.075, m_metal, Vector3(0.0, 0.0, -0.22), 0.007, 10, false)
	_ell(parent, Vector3(0.083, 0.772, -0.056), Vector3(0.022, 0.022, 0.022), m_mint, Vector3.ZERO, 14, false)
	# vent cheek slats (3 per side) below the visor
	for s in [-1.0, 1.0]:
		for k in 3:
			MeshKit.soft_box(parent, Vector3(0.116 * s, 0.535 - k * 0.022, -0.088), Vector3(0.024, 0.011, 0.062), m_vent, 0.45, Vector3(0.0, 0.32 * s, 0.12 * s), 10, 4, false)
