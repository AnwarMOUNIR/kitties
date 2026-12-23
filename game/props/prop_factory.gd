class_name PropFactory
extends RefCounted
## Builds every giant interactive prop from original procedural geometry + authored
## materials. Local convention: top walk surface is at y = 0; bodies extend downward;
## collision matches the visible support. Front (+Z) faces the chase camera.

const RAINBOW := ["#E64B45", "#F28A3C", "#F4C63C", "#57B84C", "#35B6B0", "#3F7FE0", "#7E4FD1", "#E55AA0"]

static func build(family_id: String, variant_id: String, theme_id: String, landing_index: int, heading: Vector3) -> TactileProp:
	var prop := TactileProp.new()
	prop.configure(family_id, variant_id, theme_id, landing_index, heading)
	match family_id:
		"crayon-stair": _build_crayon(prop, variant_id)
		"pop-it-panel": _build_popit(prop, variant_id)
		"wooden-close-shell": _build_shell(prop, variant_id)
		"rainbow-xylophone": _build_xylophone(prop, variant_id)
		"rainbow-discs-planks": _build_discs(prop, variant_id)
		_:
			# Remaining 13 families live in their own forge file; fall back only if a
			# builder is genuinely unavailable (never ship an empty prop).
			PropFactoryExtra.build(prop, variant_id)
			if prop.colliders.is_empty():
				_build_fallback(prop, variant_id)
	# Second-pass honesty rule: a visible landing deck must be landable across its
	# whole authored footprint (no centre hole between decorative round colliders).
	_ensure_deck_support(prop)
	return prop

## Some hand-built variants back the landing with only a few round bun colliders
## (e.g. bee-jelly-hop-pads: four cylinders around an open centre) even though the
## visible platform is one full deck. If no top-reaching collider covers the deck
## centre, add a thin full-width support slab whose top is exactly y=0 so every
## landing inside the visible deck is safe.
static func _ensure_deck_support(p: TactileProp) -> void:
	if p.colliders.is_empty():
		return
	var centre := Vector2(0.0, 0.02)
	var covered := false
	for c in p.colliders:
		if c == null or not is_instance_valid(c):
			continue
		var cs: CollisionShape3D = null
		for ch in c.get_children():
			if ch is CollisionShape3D:
				cs = ch
				break
		if cs == null:
			continue
		var local := Vector2(c.position.x + cs.position.x, c.position.z + cs.position.z)
		if cs.shape is BoxShape3D:
			var sz: Vector3 = (cs.shape as BoxShape3D).size
			var top: float = c.position.y + cs.position.y + sz.y * 0.5
			if top > -0.05 and absf(centre.x - local.x) <= sz.x * 0.5 and absf(centre.y - local.y) <= sz.z * 0.5:
				covered = true
		elif cs.shape is CylinderShape3D:
			var cyl := cs.shape as CylinderShape3D
			var top2: float = c.position.y + cs.position.y + cyl.height * 0.5
			if top2 > -0.05 and (centre - local).length() <= cyl.radius:
				covered = true
		if covered:
			break
	if covered:
		return
	var tw: float = minf(p.top_size.x, 2.45)
	var td: float = minf(p.top_size.y, 1.62)
	var old_top := p.top_size
	p.add_box_collider(Vector3(tw, 0.22, td), Vector3(0.0, -0.11, 0.0))
	p.top_size = old_top
	p.state["deck_support_added"] = true

static func _c(hex: String) -> Color:
	return Color(hex)

static func _theme(prop: TactileProp) -> Dictionary:
	return Catalog.theme(prop.theme_id)

static func _accent(prop: TactileProp, i: int = 0) -> Color:
	var t := _theme(prop)
	var arr := [t.get("accent", "#D94A3B"), t.get("accent2", "#7CC242"), t.get("blue", "#3E7FD1"), t.get("violet", "#7B53C9")]
	return Color(str(arr[i % arr.size()]))

# ===========================================================================
# 1 · Crayon Stair — wrapped giant wax crayons with original PAW & WAX sleeves
# ===========================================================================

static func _build_crayon(p: TactileProp, variant_id: String) -> void:
	var waxes := ["#7E4FD1", "#E04B4B", "#4FAE4C", "#F4C63C", "#F28A3C", "#3F7FE0", "#A64FC9", "#35B6B0"]
	var wax := _c(waxes[(p.landing_index * 2 + 1) % waxes.size()])
	var wax2 := _c(waxes[(p.landing_index * 2 + 4) % waxes.size()])
	var paper := wax.lerp(Color("#FFF3DC"), 0.56)
	var dark := Color("#3A2620")
	var cream := Color("#FFF3DC")
	var m_wax := MeshKit.paper(wax, {"roughness": 0.34, "specular": 0.6, "clearcoat": 0.45, "clearcoat_roughness": 0.3, "rim": 0.28})
	var m_wax2 := MeshKit.paper(wax2, {"roughness": 0.36, "specular": 0.6, "clearcoat": 0.4, "rim": 0.28})
	var m_paper := MeshKit.paper(paper, {"roughness": 0.86, "specular": 0.22})
	var m_dark := MeshKit.paper(dark, {"roughness": 0.7, "specular": 0.3})
	var m_brass := MeshKit.mat(Color("#E8BC62"), {"roughness": 0.28, "metallic": 0.75, "specular": 0.8})
	var group := Node3D.new()
	group.name = "CrayonGroup"
	p.add_child(group)
	p.state["body_node"] = group
	p.state["wax_color"] = wax
	p.state["chip_color"] = cream

	match variant_id:
		"crayon-seesaw-log":
			# long crayon along Z with conical tip toward the camera, on a wooden fulcrum
			var barrel := MeshKit.soft_box(group, Vector3(0, -0.36, -0.05), Vector3(1.82, 0.72, 2.5), m_wax, 0.5, Vector3.ZERO, 28, 14)
			# conical wax tip at +Z (camera side)
			var tip := MeshKit.cone(group, Vector3(0, -0.36, 1.56), 0.38, 0.055, 0.62, m_wax, Vector3(PI * 0.5, 0, 0), 28)
			tip.scale = Vector3(0.88, 1.0, 0.98)
			# paper sleeve
			MeshKit.soft_box(group, Vector3(0, -0.36, -0.06), Vector3(1.9, 0.77, 1.2), m_paper, 0.5, Vector3.ZERO, 28, 14)
			# dark double bands
			for bx in [-0.52, -0.36, 0.36, 0.52]:
				MeshKit.soft_box(group, Vector3(bx, -0.36, -0.06), Vector3(0.075, 0.775, 1.24), m_dark, 0.42, Vector3.ZERO, 16, 8, false)
			# flat top label + side label
			MeshKit.label_panel(group, Vector3(0, 0.012, -0.06), Vector2(0.98, 0.42), cream, "PAW & WAX", dark, 0.2, Vector3(-PI * 0.5, 0, 0), "wax crayon · soft melt", Color("#8A5A50"))
			MeshKit.label(group, "PAW & WAX", Vector3(0, 0.24, 1.07), 0.2, dark, Vector3(0, 0, 0), 0, cream, true, true)
			# fulcrum
			MeshKit.cylinder(group, Vector3(0, -0.92, -0.1), 0.28, 0.34, MeshKit.painted_wood(Color("#C58C58"), {"roughness": 0.55}), Vector3(0, 0, PI * 0.5), 0.28, 24)
			MeshKit.soft_box(group, Vector3(0, -1.11, -0.1), Vector3(0.7, 0.12, 0.9), MeshKit.painted_wood(Color("#A66A3E"), {"roughness": 0.6}), 0.35, Vector3.ZERO, 16, 8)
			p.add_box_collider(Vector3(1.62, 0.72, 2.15), Vector3(0, -0.36, -0.05))
			p.top_size = Vector2(1.62, 2.15)
		"crayon-cluster-crossing":
			# bundle of three crayons lying side by side across the path
			var xs := [-0.76, 0.0, 0.76]
			var cols := [wax, wax2, _c(waxes[(p.landing_index * 2 + 3) % waxes.size()])]
			for i in 3:
				var c: Color = cols[i]
				var m := MeshKit.paper(c, {"roughness": 0.36, "specular": 0.6, "clearcoat": 0.4, "rim": 0.28})
				var bx: float = xs[i]
				MeshKit.soft_box(group, Vector3(bx, -0.34, 0.0), Vector3(0.68, 0.68, 2.0), m, 0.58, Vector3.ZERO, 22, 12)
				# tip at +Z
				var tp := MeshKit.cone(group, Vector3(bx, -0.34, 1.32), 0.32, 0.045, 0.55, m, Vector3(PI * 0.5, 0, 0), 22)
				tp.scale = Vector3(1.0, 1.0, 0.98)
				# sleeve
				MeshKit.soft_box(group, Vector3(bx, -0.34, -0.25), Vector3(0.71, 0.72, 0.9), m_paper if i != 1 else MeshKit.paper(cream, {"roughness": 0.86}), 0.58, Vector3.ZERO, 20, 10)
				for bz in [-0.52, -0.36]:
					MeshKit.soft_box(group, Vector3(bx, -0.34, bz), Vector3(0.72, 0.722, 0.075), m_dark, 0.4, Vector3.ZERO, 12, 6, false)
			# paper tie band across the bundle
			MeshKit.soft_box(group, Vector3(0, 0.015, 0.34), Vector3(2.16, 0.07, 0.24), m_paper, 0.4, Vector3.ZERO, 20, 8, false)
			MeshKit.soft_box(group, Vector3(0, -0.02, 0.34), Vector3(2.18, 0.14, 0.28), m_paper, 0.45, Vector3.ZERO, 20, 8)
			MeshKit.label_panel(group, Vector3(0, 0.06, 0.34), Vector2(1.1, 0.34), cream, "PAW & WAX", dark, 0.19, Vector3(-PI * 0.5, 0, 0), "trio · rainbow wax", Color("#8A5A50"))
			p.add_box_collider(Vector3(2.16, 0.68, 1.92), Vector3(0, -0.34, 0.0))
			p.top_size = Vector2(2.16, 1.92)
		"upright-crayon-forest":
			# two wide lying crayons as the landing + two upright crayons at the back corners
			MeshKit.soft_box(group, Vector3(0, -0.31, 0.28), Vector3(2.5, 0.62, 0.9), m_wax, 0.56, Vector3.ZERO, 24, 12)
			MeshKit.soft_box(group, Vector3(0, -0.31, -0.34), Vector3(2.2, 0.62, 0.8), m_wax2, 0.56, Vector3.ZERO, 24, 12)
			for s in [-1, 1]:
				var tp2 := MeshKit.cone(group, Vector3(1.44 * s, -0.31, 0.28), 0.32, 0.05, 0.6, m_wax, Vector3(0, 0, -PI * 0.5 * s), 24)
				tp2.scale = Vector3(1.0, 1.0, 0.82)
			MeshKit.soft_box(group, Vector3(0, -0.31, 0.28), Vector3(1.15, 0.68, 0.94), m_paper, 0.56, Vector3.ZERO, 20, 10)
			for bx2 in [-0.62, -0.48, 0.48, 0.62]:
				MeshKit.soft_box(group, Vector3(bx2, -0.31, 0.28), Vector3(0.07, 0.69, 0.96), m_dark, 0.4, Vector3.ZERO, 12, 6, false)
			MeshKit.label_panel(group, Vector3(0, 0.035, 0.28), Vector2(0.9, 0.36), cream, "PAW & WAX", dark, 0.18, Vector3(-PI * 0.5, 0, 0), "wax crayon", Color("#8A5A50"))
			# upright crayon forest at back corners
			for s2 in [-1, 1]:
				var ux: float = 1.62 * float(s2)
				var uz := -0.68
				var cc := _c(waxes[(p.landing_index * 2 + (2 if s2 > 0 else 5)) % waxes.size()])
				var mu := MeshKit.paper(cc, {"roughness": 0.36, "specular": 0.6, "clearcoat": 0.4, "rim": 0.28})
				MeshKit.cylinder(group, Vector3(ux, 0.28, uz), 0.27, 1.5, mu, Vector3.ZERO, 0.27, 22)
				MeshKit.cylinder(group, Vector3(ux, 1.24, uz), 0.27, 0.26, mu, Vector3.ZERO, 0.06, 22)
				MeshKit.cylinder(group, Vector3(ux, 0.62, uz), 0.282, 0.72, m_paper, Vector3.ZERO, 0.282, 22)
				for by in [0.34, 0.9]:
					MeshKit.torus(group, Vector3(ux, by, uz), 0.265, 0.3, m_dark, Vector3.ZERO, false)
				MeshKit.label(group, "PAW & WAX", Vector3(ux, 0.62, uz + 0.288), 0.11, dark, Vector3.ZERO, 0, paper, true, true)
			p.add_box_collider(Vector3(2.36, 0.64, 1.6), Vector3(0, -0.32, 0.0))
			p.top_size = Vector2(2.36, 1.6)
		_:
			# crayon-stair: one giant horizontal crayon across the path, tips left & right
			MeshKit.soft_box(group, Vector3(0, -0.36, 0), Vector3(2.8, 0.72, 1.52), m_wax, 0.56, Vector3.ZERO, 28, 14)
			for s in [-1, 1]:
				var tip3 := MeshKit.cone(group, Vector3(1.72 * s, -0.36, 0), 0.38, 0.06, 0.64, m_wax, Vector3(0, 0, -PI * 0.5 * s), 26)
				tip3.scale = Vector3(1.0, 1.0, 0.78)
			# paper sleeve across the middle
			MeshKit.soft_box(group, Vector3(0, -0.36, 0), Vector3(1.36, 0.77, 1.58), m_paper, 0.56, Vector3.ZERO, 26, 14)
			# dark double bands
			for bx3 in [-0.78, -0.62, 0.62, 0.78]:
				MeshKit.soft_box(group, Vector3(bx3, -0.36, 0), Vector3(0.082, 0.775, 1.60), m_dark, 0.44, Vector3.ZERO, 16, 8, false)
			# sleeve end caps (folded paper zig-zag hint)
			for s in [-1, 1]:
				for k in 3:
					MeshKit.soft_box(group, Vector3((0.68 + 0.015 * k) * s, -0.36, -0.44 + 0.44 * k), Vector3(0.07, 0.73, 0.3), MeshKit.paper(paper.darkened(0.05), {"roughness": 0.86, "specular": 0.22}), 0.4, Vector3(0, 0, 0.10 * s), 12, 6, false)
			# original printed sleeve on camera-facing side and top
			MeshKit.label(group, "PAW & WAX", Vector3(0, -0.34, 0.805), 0.25, dark, Vector3.ZERO, 0, paper, true, true)
			MeshKit.label(group, "wax crayon · soft melt", Vector3(0, -0.53, 0.805), 0.13, Color("#7A4A40"), Vector3.ZERO, 0, paper, false, true)
			MeshKit.label_panel(group, Vector3(0, 0.012, 0.42), Vector2(1.12, 0.36), cream, "PAW & WAX", dark, 0.2, Vector3(-PI * 0.5, 0, 0), "wax crayon", Color("#8A5A50"))
			# little star-crack lacquer decal on the left barrel (original motif)
			MeshKit.star_crack(group, Vector3(1.18, -0.36, 0.78), 0.16, m_dark, Vector3(0, 0, 0), 6, 3 + (p.landing_index % 4))
			p.add_box_collider(Vector3(2.56, 0.72, 1.44), Vector3(0, -0.36, 0))
			p.top_size = Vector2(2.56, 1.44)

# ===========================================================================
# 2 · Pop-It Panel — 21 bubbles, rainbow columns, soft silicone, persistent press
# ===========================================================================

static func _build_popit(p: TactileProp, variant_id: String) -> void:
	var cols := 7
	var rows := 3
	var w := 2.42
	var d := 1.58
	var arch_bridge := variant_id == "pop-it-bridge"
	var arch_wheel := variant_id == "pop-it-wheel-arch"
	if arch_wheel:
		cols = 5
		rows = 3
		w = 2.05
		d = 1.58
	elif arch_bridge:
		w = 2.5
		d = 1.72
	var t := _theme(p)
	var cream := Color("#FFF8EC")
	var m_frame := MeshKit.paper(cream, {"roughness": 0.58, "specular": 0.4, "rim": 0.22})
	var m_seam := MeshKit.paper(Color("#FFFFFA"), {"roughness": 0.72, "specular": 0.3})
	var m_base := MeshKit.paper(_c(RAINBOW[5]).lerp(cream, 0.28), {"roughness": 0.64, "specular": 0.35})
	var group := Node3D.new()
	group.name = "PopItGroup"
	p.add_child(group)
	# thick soft frame & base slab
	MeshKit.soft_box(group, Vector3(0, -0.24, 0), Vector3(w + 0.1, 0.44, d + 0.1), m_base, 0.55, Vector3.ZERO, 28, 12)
	# rainbow strips under bubbles
	var pad_x0 := -w * 0.5 + 0.17
	var pad_x1 := w * 0.5 - 0.17
	var pad_z0 := -d * 0.5 + 0.17
	var pad_z1 := d * 0.5 - 0.17
	var col_w := (pad_x1 - pad_x0) / float(cols)
	var row_d := (pad_z1 - pad_z0) / float(rows)
	var palette := []
	for i in cols:
		palette.append(_c(RAINBOW[int(round(float(i) * 7.0 / float(max(1, cols - 1))))]))
	var strip_mats: Array = []
	for i in cols:
		var c: Color = palette[i]
		var m_strip := MeshKit.paper(c.lerp(cream, 0.12), {"roughness": 0.62, "specular": 0.38, "rim": 0.2})
		strip_mats.append(m_strip)
		var cx := pad_x0 + col_w * (float(i) + 0.5)
		MeshKit.soft_box(group, Vector3(cx, -0.035, (pad_z0 + pad_z1) * 0.5), Vector3(col_w - 0.025, 0.09, pad_z1 - pad_z0 + 0.05), m_strip, 0.45, Vector3.ZERO, 14, 6)
	# white seams between columns
	for i in range(cols + 1):
		var sx := pad_x0 + col_w * float(i)
		MeshKit.soft_box(group, Vector3(sx, -0.008, (pad_z0 + pad_z1) * 0.5), Vector3(0.036, 0.045, pad_z1 - pad_z0 + 0.08), m_seam, 0.5, Vector3.ZERO, 10, 4, false)
	# rim frame (cream rounded rails)
	MeshKit.soft_box(group, Vector3(0, -0.02, d * 0.5 - 0.055), Vector3(w + 0.06, 0.14, 0.16), m_frame, 0.52, Vector3.ZERO, 24, 10)
	MeshKit.soft_box(group, Vector3(0, -0.02, -d * 0.5 + 0.055), Vector3(w + 0.06, 0.14, 0.16), m_frame, 0.52, Vector3.ZERO, 24, 10)
	for s in [-1, 1]:
		MeshKit.soft_box(group, Vector3((w * 0.5 - 0.055) * s, -0.02, 0), Vector3(0.16, 0.14, d - 0.12), m_frame, 0.52, Vector3.ZERO, 20, 8)
	# corner handles / ears of the frame
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			MeshKit.sphere(group, Vector3((w * 0.5) * sx, -0.085, (d * 0.5) * sz), Vector3(0.19, 0.19, 0.19), m_frame, Vector3.ZERO, false, 16)
	# 21 real pop-it bubbles: each is a domed silicone button inside a soft socket ring.
	# Pressing flips the dome IN to a concave crater (visible ring + sunk bowl) and a
	# second footfall pops it back OUT — nothing ever scales away to nothing.
	var bubbles: Array = []
	var bub_rx := col_w * 0.43
	var bub_rz := row_d * 0.42
	for r in rows:
		for c_i in cols:
			var idx := r * cols + c_i
			var bx := pad_x0 + col_w * (float(c_i) + 0.5)
			var bz := pad_z0 + row_d * (float(r) + 0.5)
			var c2: Color = palette[c_i]
			var bub := _popit_bubble(group, idx, bx, bz, bub_rx, bub_rz, c2, cream)
			bubbles.append({"node": bub, "pressed": false, "x": bx, "z": bz, "col": c_i, "row": r,
				"dome": bub.get_node("DomeOut"), "dent": bub.get_node("DentIn"), "rim": bub.get_node("SocketRing")})
	p.state["bubbles"] = bubbles
	p.state["group_node"] = group
	p.state["cols"] = cols
	p.state["rows"] = rows
	p.state["panel_x0"] = pad_x0
	p.state["panel_x1"] = pad_x1
	p.state["panel_z0"] = pad_z0
	p.state["panel_z1"] = pad_z1
	# decorative arch / handle variants
	if arch_bridge:
		for s in [-1, 1]:
			for k in 2:
				var post_x: float = (w * 0.5 + 0.1) * float(s)
				var post_z := -0.38 + 0.76 * k
				MeshKit.soft_box(p, Vector3(post_x, 0.18, post_z), Vector3(0.14, 0.5, 0.14), m_frame, 0.5, Vector3.ZERO, 14, 6)
			MeshKit.torus(p, Vector3((w * 0.5 + 0.1) * s, 0.45, 0), 0.3, 0.42, MeshKit.paper(_c(RAINBOW[3 if s < 0 else 0]), {"roughness": 0.5, "specular": 0.4}), Vector3(0, 0, PI * 0.5), true)
	elif arch_wheel:
		for s in [-1, 1]:
			MeshKit.torus(p, Vector3((w * 0.5 + 0.12) * s, 0.3, 0), 0.26, 0.38, MeshKit.paper(_c(RAINBOW[r_arch(s, p)]), {"roughness": 0.5, "specular": 0.4}), Vector3(0, 0, PI * 0.5), true)
	# collider: stable flat frame under bubbles; top at y=0
	p.add_box_collider(Vector3(w, 0.46, d), Vector3(0, -0.23, 0))
	p.top_size = Vector2(w, d)

static func r_arch(s: int, _p: TactileProp) -> int:
	return 6 if s < 0 else 4

# ---------------------------------------------------------------------------
# Pop-it bubble sub-assembly (dome OUT + concave dimple IN + permanent socket ring)
# ---------------------------------------------------------------------------

## Concave crater surface for a popped-in bubble: rim at rim_y, dipping to centre_y.
## Top-facing normals so the dimple catches the key light from the chase camera.
static func _popit_dimple_mesh(rx: float, rz: float, rim_y: float, centre_y: float, rings_n: int = 9, segs_n: int = 36) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows: Array = []
	for i in range(rings_n + 1):
		var t := float(i) / float(rings_n)
		var ang := t * PI * 0.5
		var rr := sin(ang)
		var yy := centre_y + (rim_y - centre_y) * (1.0 - cos(ang))
		var dydt := (rim_y - centre_y) * (PI * 0.5) * sin(ang)
		var row: Array = []
		for j in range(segs_n + 1):
			var a := TAU * float(j) / float(segs_n)
			var px := cos(a) * rx * rr
			var pz := sin(a) * rz * rr
			# tangent along t and the angular tangent; normal = Ta x Tt keeps +Y up
			var ta := Vector3(-sin(a) * rx * rr, 0.0, cos(a) * rz * rr)
			var tt := Vector3(cos(a) * rx * cos(ang), dydt, sin(a) * rz * cos(ang))
			var nrm := ta.cross(tt)
			if nrm.length_squared() < 0.0000001 or nrm.y < 0.0:
				nrm = Vector3(0.0, 1.0, 0.0) if rr < 0.02 else -ta.cross(tt)
			row.append({"p": Vector3(px, yy, pz), "n": nrm.normalized()})
		rows.append(row)
	# triangle fan from centre ring (t=0) to the rim ring
	for i in range(rings_n):
		for j in range(segs_n):
			var p00: Dictionary = rows[i][j]
			var p01: Dictionary = rows[i][j + 1]
			var p10: Dictionary = rows[i + 1][j]
			var p11: Dictionary = rows[i + 1][j + 1]
			_popit_tri(st, p00, p10, p11)
			if i > 0:
				_popit_tri(st, p00, p11, p01)
	return st.commit()

static func _popit_tri(st: SurfaceTool, a: Dictionary, b: Dictionary, c: Dictionary) -> void:
	# (x,z) projection must be counter-clockwise (positive area) to face up in MeshKit's convention.
	var pa: Vector3 = a["p"]
	var pb: Vector3 = b["p"]
	var pc: Vector3 = c["p"]
	if (pb.x - pa.x) * (pc.z - pa.z) - (pb.z - pa.z) * (pc.x - pa.x) < 0.0:
		var tmp: Dictionary = b
		b = c
		c = tmp
	for q in [a, b, c]:
		st.set_normal(q["n"])
		st.set_uv(Vector2(q["p"].x, q["p"].z))
		st.add_vertex(q["p"])

static func _popit_bubble(parent: Node3D, idx: int, bx: float, bz: float, rx: float, rz: float, c2: Color, cream: Color) -> Node3D:
	var bub := Node3D.new()
	bub.name = "Bubble_%02d" % idx
	parent.add_child(bub)
	bub.position = Vector3(bx, 0.0, bz)
	var m_ring := MeshKit.paper(c2.lerp(cream, 0.34), {"roughness": 0.5, "specular": 0.42, "rim": 0.28})
	var m_ring_hi := MeshKit.glossy(c2.lerp(cream, 0.58), {"roughness": 0.32, "specular": 0.5})
	var m_bub := MeshKit.glossy(c2.lerp(cream, 0.12), {"roughness": 0.34, "specular": 0.55, "clearcoat": 0.35, "rim": 0.3, "rim_tint": 0.6})
	var m_inner := MeshKit.glossy(c2.darkened(0.14), {"roughness": 0.42, "specular": 0.42, "rim": 0.25, "rim_tint": 0.5})
	var m_deep := MeshKit.paper(c2.darkened(0.42), {"roughness": 0.72})
	# Permanent socket ring (always visible, never scales away): raised silicone lip.
	var ring := MeshKit.torus(bub, Vector3(0.0, 0.016, 0.0), 0.82, 1.0, m_ring, Vector3.ZERO, false)
	ring.name = "SocketRing"
	ring.scale = Vector3(rx * 1.0, 0.38, rz * 1.0)
	ring.set_meta("base_scale", ring.scale)
	# ---- OUT state: glossy dome button ----
	var dome := Node3D.new()
	dome.name = "DomeOut"
	bub.add_child(dome)
	dome.position = Vector3(0.0, 0.012, 0.0)
	MeshKit.sphere(dome, Vector3.ZERO, Vector3(rx * 0.90, 0.084, rz * 0.90), m_bub, Vector3.ZERO, true, 24)
	MeshKit.sphere(dome, Vector3(-rx * 0.28, 0.058, -rz * 0.30), Vector3(rx * 0.26, 0.016, rz * 0.20), MeshKit.mat(c2.lerp(Color("#FFFFFF"), 0.8), {"roughness": 0.2, "specular": 0.6}), Vector3(0.0, 0.0, 0.35), false, 12)
	MeshKit.torus(dome, Vector3(0.0, -0.028, 0.0), 0.70, 0.86, m_ring_hi, Vector3.ZERO, false).scale = Vector3(rx * 0.95, 0.35, rz * 0.95)
	# ---- IN state: concave dimple with lip crease + deep centre ----
	var dent := Node3D.new()
	dent.name = "DentIn"
	bub.add_child(dent)
	dent.visible = false
	var bowl := MeshKit.mesh_instance(dent, _popit_dimple_mesh(rx * 0.86, rz * 0.86, 0.040, -0.004, 9, 36), m_inner, Vector3.ZERO, Vector3.ZERO, Vector3.ONE, false)
	bowl.name = "DimpleBowl"
	var crease := MeshKit.torus(dent, Vector3(0.0, 0.012, 0.0), 0.40, 0.60, m_ring_hi, Vector3.ZERO, false)
	crease.name = "DimpleCrease"
	crease.scale = Vector3(rx * 0.86, 0.12, rz * 0.86)
	MeshKit.sphere(dent, Vector3(0.0, 0.002, 0.0), Vector3(rx * 0.30, 0.014, rz * 0.30), m_deep, Vector3.ZERO, false, 16)
	return bub

# ===========================================================================
# 3 · Wooden Close-Shell — shallow scalloped rainbow-wood halves + brass hinge
# ===========================================================================

static func _build_shell(p: TactileProp, variant_id: String) -> void:
	var t := _theme(p)
	var lid_cols := ["#E5775A", "#F2A65A", "#7CC242", "#4FA8D8", "#9B6BE0"]
	var lid_col := _c(lid_cols[(p.landing_index + 1) % lid_cols.size()])
	var cream := Color("#FFF4E0")
	var brass := Color("#E8BC62")
	var dark := Color("#3A2620")
	var group := Node3D.new()
	group.name = "ShellGroup"
	p.add_child(group)
	p.state["group_node"] = group
	p.state["dust_color"] = cream
	# --- bottom half (fixed) ---
	var bottom := Node3D.new()
	bottom.name = "ShellBottom"
	group.add_child(bottom)
	p.state["bottom_node"] = bottom
	p.state["bottom_base_y"] = 0.0
	var stack := variant_id == "stacked-double-shell"
	var by_top := -0.56
	var m_bot := MeshKit.painted_wood(lid_col.darkened(0.14), {"roughness": 0.48, "specular": 0.42})
	MeshKit.soft_box(bottom, Vector3(0, by_top - 0.17, 0), Vector3(2.16, 0.34, 1.48), m_bot, 0.52, Vector3.ZERO, 26, 12)
	MeshKit.soft_box(bottom, Vector3(0, by_top - 0.02, 0), Vector3(1.82, 0.12, 1.12), MeshKit.painted_wood(cream, {"roughness": 0.55}), 0.5, Vector3.ZERO, 22, 8)
	# inner hollow shadow + tiny golden star toy waiting inside
	MeshKit.soft_box(bottom, Vector3(0, by_top + 0.015, 0), Vector3(1.6, 0.06, 0.95), MeshKit.mat(Color("#3A2630"), {"roughness": 0.85}), 0.45, Vector3.ZERO, 20, 8, false)
	MeshKit.extrude(bottom, Vector3(0, by_top + 0.075, 0.02), MeshKit.star_points(5, 0.22, 0.1, 0.1), 0.07, MeshKit.mat(Color("#FFD45C"), {"emission": Color("#FFD45C"), "emission_energy": 0.9, "roughness": 0.24, "metallic": 0.3}), Vector3.ZERO, false)
	# scalloped lobes around the bottom rim
	for i in 5:
		var lx := -0.86 + 0.43 * float(i)
		MeshKit.sphere(bottom, Vector3(lx, by_top - 0.05, 0.68), Vector3(0.27, 0.15, 0.22), MeshKit.painted_wood(_c(lid_cols[i]), {"roughness": 0.5}), Vector3.ZERO, true, 16)
	for s in [-1, 1]:
		for k in 2:
			MeshKit.sphere(bottom, Vector3(1.05 * s, by_top - 0.05, -0.33 + 0.55 * float(k)), Vector3(0.2, 0.14, 0.25), MeshKit.painted_wood(_c(lid_cols[(2 + k + (2 if s > 0 else 0)) % 5]), {"roughness": 0.5}), Vector3.ZERO, true, 16)
	if stack:
		# an extra giant closed shell beneath as a pedestal (stacked double shell)
		MeshKit.soft_box(group, Vector3(0, -1.1, 0), Vector3(2.52, 0.44, 1.74), MeshKit.painted_wood(_c(lid_cols[2]), {"roughness": 0.5}), 0.52, Vector3.ZERO, 28, 14)
		for i in 5:
			MeshKit.sphere(group, Vector3(-0.98 + 0.49 * float(i), -0.9, 0.82), Vector3(0.28, 0.16, 0.24), MeshKit.painted_wood(_c(lid_cols[(i + 3) % 5]), {"roughness": 0.5}), Vector3.ZERO, true, 16)
		MeshKit.torus(group, Vector3(0, -0.93, 0.0), 0.42, 0.56, MeshKit.mat(brass, {"roughness": 0.28, "metallic": 0.78}), Vector3(PI * 0.5, 0, 0), true)
	# --- upper lid (walkable, closes on landing) ---
	var lid_mover := Node3D.new()
	lid_mover.name = "ShellLid"
	group.add_child(lid_mover)
	p.state["lid_node"] = lid_mover
	p.state["lid_base_y"] = 0.0
	var lw := 2.34 if variant_id != "shell-and-disc-path" else 2.1
	var ld := 1.58
	# top slab: rounded wooden lid with lighter inset top face
	MeshKit.soft_box(lid_mover, Vector3(0, -0.135, 0), Vector3(lw, 0.27, ld), MeshKit.painted_wood(lid_col, {"roughness": 0.46, "specular": 0.46}), 0.55, Vector3.ZERO, 28, 14)
	# lighter inset top face (generous clear landing)
	MeshKit.soft_box(lid_mover, Vector3(0, -0.016, 0.03), Vector3(lw - 0.44, 0.07, ld - 0.42), MeshKit.painted_wood(lid_col.lerp(cream, 0.55), {"roughness": 0.5, "specular": 0.42}), 0.5, Vector3.ZERO, 26, 10)
	# painted ring / grain arcs on top
	var m_grain := MeshKit.painted_wood(lid_col.darkened(0.16), {"roughness": 0.55})
	MeshKit.torus(lid_mover, Vector3(0, 0.019, 0.03), 0.46, 0.5, m_grain, Vector3.ZERO, false)
	MeshKit.torus(lid_mover, Vector3(0, 0.019, 0.03), 0.72, 0.75, m_grain, Vector3.ZERO, false)
	# scalloped lobes around top lid rim (rainbow wood)
	for i in 5:
		var x5 := -0.9 + 0.45 * float(i)
		MeshKit.sphere(lid_mover, Vector3(x5, -0.16, 0.73), Vector3(0.29, 0.17, 0.24), MeshKit.painted_wood(_c(lid_cols[(i + 2) % 5]), {"roughness": 0.48}), Vector3.ZERO, true, 16)
	for s in [-1, 1]:
		for k in 2:
			MeshKit.sphere(lid_mover, Vector3((lw * 0.5 - 0.06) * s, -0.16, -0.34 + 0.56 * float(k)), Vector3(0.22, 0.16, 0.26), MeshKit.painted_wood(_c(lid_cols[(k + (1 if s > 0 else 3)) % 5]), {"roughness": 0.48}), Vector3.ZERO, true, 16)
	# brass hinge at the back edge (+Z is camera side; hinge at -Z / far side, visible on close)
	for s in [-1, 1]:
		MeshKit.cylinder(lid_mover, Vector3(0.56 * s, -0.10, -ld * 0.5 - 0.02), 0.064, 0.36, MeshKit.mat(brass, {"roughness": 0.26, "metallic": 0.8, "specular": 0.8}), Vector3(0, 0, PI * 0.5), 0.064, 16)
	MeshKit.cylinder(lid_mover, Vector3(0, -0.10, -ld * 0.5 - 0.02), 0.036, 0.72, MeshKit.mat(Color("#C9943E"), {"roughness": 0.3, "metallic": 0.8}), Vector3(0, 0, PI * 0.5), 0.036, 12)
	# small brass latch on front edge
	MeshKit.soft_box(lid_mover, Vector3(0, -0.17, ld * 0.5 + 0.02), Vector3(0.24, 0.16, 0.08), MeshKit.mat(brass, {"roughness": 0.26, "metallic": 0.8}), 0.42, Vector3.ZERO, 14, 8)
	# star-crack lacquer decal near a corner (original motif)
	MeshKit.star_crack(lid_mover, Vector3(-0.78, 0.008, 0.42), 0.15, MeshKit.mat(lid_col.darkened(0.35), {"roughness": 0.6}), Vector3.ZERO, 6, 2 + (p.landing_index % 3))
	if variant_id == "shell-and-disc-path":
		# a wooden disc step tucked at the side of the shell
		var dc := MeshKit.painted_wood(_c(lid_cols[(p.landing_index + 3) % 5]), {"roughness": 0.5})
		MeshKit.cylinder(group, Vector3(-1.38, -0.13, 0.08), 0.56, 0.28, dc, Vector3.ZERO, 0.56, 28)
		MeshKit.torus(group, Vector3(-1.38, 0.012, 0.08), 0.36, 0.4, MeshKit.painted_wood(cream, {"roughness": 0.55}), Vector3.ZERO, false)
		MeshKit.torus(group, Vector3(-1.38, -0.1, 0.08), 0.53, 0.57, m_grain, Vector3.ZERO, false)
	# collider: top lid; moves with the visual lid when it closes
	var lid_body := p.add_box_collider(Vector3(lw - 0.12, 0.27, ld - 0.1), Vector3(0, -0.135, 0), 0, false, {"main_top": true})
	p.state["lid_collider"] = lid_body
	p.state["lid_collider_base"] = lid_body.position
	# (collider is direct child of prop, not lid_mover, so we tween it explicitly)
	p.state["closed"] = false
	p.top_size = Vector2(lw - 0.12, ld - 0.1)

# ===========================================================================
# 4 · Rainbow Xylophone — 8 real bars, brass washers, timber trestle, mallets
# ===========================================================================

static func _build_xylophone(p: TactileProp, variant_id: String) -> void:
	var bar_count := 8
	if variant_id == "xylophone-stair":
		bar_count = 6
	var w := 2.42 if bar_count == 8 else 2.3
	var depth := 1.56
	var span := 2.2 if bar_count == 8 else 2.0
	var x0 := -span * 0.5
	var x1 := span * 0.5
	var bar_depth := 1.46
	var group := Node3D.new()
	group.name = "XylophoneGroup"
	p.add_child(group)
	p.state["rock_node"] = group
	var m_wood := MeshKit.painted_wood(Color("#7A4A34"), {"roughness": 0.58, "specular": 0.38})
	var m_wood_d := MeshKit.painted_wood(Color("#5C3526"), {"roughness": 0.6, "specular": 0.35})
	var m_wood_l := MeshKit.painted_wood(Color("#A66A45"), {"roughness": 0.56, "specular": 0.4})
	var m_brass := MeshKit.mat(Color("#F0CE7A"), {"roughness": 0.26, "metallic": 0.75, "specular": 0.85})
	var m_peg := MeshKit.mat(Color("#FFF1CE"), {"roughness": 0.34, "specular": 0.5})
	var rainbow8 := ["#E64B45", "#F28A3C", "#F4C63C", "#57B84C", "#35B6B0", "#3F7FE0", "#7E4FD1", "#E55AA0"]
	# --- timber trestle frame ---
	for zs in [-1, 1]:
		# long rails under the bars
		MeshKit.soft_box(group, Vector3(0, -0.26, zs * 0.63), Vector3(2.56, 0.2, 0.24), m_wood, 0.4, Vector3.ZERO, 22, 10)
		# legs
		for s in [-1, 1]:
			var leg := MeshKit.soft_box(group, Vector3(1.08 * s, -0.64, zs * 0.63), Vector3(0.22, 0.78, 0.24), m_wood_d, 0.36, Vector3(0.1 * zs, 0, -0.07 * s), 18, 10)
			# foot
			MeshKit.soft_box(group, Vector3(1.12 * s, -1.02, zs * 0.63), Vector3(0.42, 0.13, 0.38), m_wood_d, 0.42, Vector3.ZERO, 18, 8)
	# side stretchers
	for s in [-1, 1]:
		MeshKit.soft_box(group, Vector3(1.1 * s, -0.64, 0), Vector3(0.15, 0.16, 1.3), m_wood, 0.4, Vector3.ZERO, 16, 8)
	# cross brace at the back
	MeshKit.soft_box(group, Vector3(0, -0.72, -0.63), Vector3(2.15, 0.12, 0.14), m_wood, 0.4, Vector3.ZERO, 16, 8)
	# top side rails (timber, visible around bars)
	MeshKit.soft_box(group, Vector3(0, -0.08, 0.81), Vector3(2.58, 0.23, 0.17), m_wood, 0.42, Vector3.ZERO, 22, 10)
	MeshKit.soft_box(group, Vector3(0, -0.08, -0.81), Vector3(2.58, 0.23, 0.17), m_wood, 0.42, Vector3.ZERO, 22, 10)
	# rainbow ribbon round the frame front (accent strip)
	var m_ribbon := MeshKit.painted_wood(Color(str(_theme(p).get("accent", "#D94A3B"))), {"roughness": 0.52})
	MeshKit.soft_box(group, Vector3(0, -0.245, 0.78), Vector3(2.3, 0.075, 0.08), m_ribbon, 0.45, Vector3.ZERO, 18, 6, false)
	# --- bars ---
	var bars: Array = []
	var gap := 0.035
	if variant_id == "split-high-low-scales":
		gap = 0.14
	var bar_w := (span - gap * float(bar_count - 1)) / float(bar_count)
	for i in bar_count:
		var c := _c(rainbow8[int(round(float(i) * 7.0 / float(max(1, bar_count - 1))))])
		if variant_id == "split-high-low-scales":
			c = _c(rainbow8[i] if i < 4 else rainbow8[i + 0])
		var px := x0 + bar_w * 0.5 + float(i) * (bar_w + gap)
		var pivot := Node3D.new()
		pivot.name = "Bar_%02d" % i
		pivot.position = Vector3(px, 0.0, 0.0)
		group.add_child(pivot)
		var m_bar := MeshKit.painted_wood(c, {"roughness": 0.4, "specular": 0.56, "clearcoat": 0.4, "clearcoat_roughness": 0.25, "rim": 0.22})
		var m_bar_top := MeshKit.painted_wood(c.lerp(Color("#FFF4E0"), 0.22), {"roughness": 0.36, "specular": 0.6, "clearcoat": 0.45, "clearcoat_roughness": 0.2})
		# bar body (top face at local y=0)
		MeshKit.soft_box(pivot, Vector3(0, -0.095, 0), Vector3(bar_w, 0.19, bar_depth), m_bar, 0.42, Vector3.ZERO, 20, 10)
		# lighter painted top strip for value separation (slightly inset, 4mm proud)
		MeshKit.soft_box(pivot, Vector3(0, 0.002, 0), Vector3(bar_w - 0.06, 0.035, bar_depth - 0.16), m_bar_top, 0.42, Vector3.ZERO, 18, 8, false)
		# wood-grain streaks along the bar
		for g in 3:
			MeshKit.soft_box(pivot, Vector3(-bar_w * 0.22 + bar_w * 0.22 * float(g), 0.013, -0.1 + 0.18 * float(g)), Vector3(0.022, 0.012, bar_depth * 0.62), MeshKit.mat(c.darkened(0.14), {"roughness": 0.55}), 0.5, Vector3.ZERO, 8, 4, false)
		# round bar ends suggestion: cream end caps at bar ends
		for zs in [-1, 1]:
			MeshKit.torus(pivot, Vector3(0, -0.09, (bar_depth * 0.5 - 0.05) * zs), 0.055, 0.085, m_bar_top, Vector3(PI * 0.5, 0, 0), false)
		bars.append({"node": pivot, "base_y": 0.0, "pressed": false, "x": px})
		# brass washer + cream peg at each end, sitting on the timber rails
		for zs in [-1, 1]:
			MeshKit.cylinder(group, Vector3(px, -0.005, 0.78 * zs), 0.062, 0.035, m_brass, Vector3.ZERO, 0.062, 16, false)
			MeshKit.cylinder(group, Vector3(px, 0.045, 0.78 * zs), 0.034, 0.07, m_peg, Vector3.ZERO, 0.028, 14, false)
	# a mallet resting on the front rail (decor)
	if variant_id in ["rainbow-arch", "split-high-low-scales", "xylophone-stair"]:
		var mc := Color("#F6D8A8")
		var head := MeshKit.sphere(group, Vector3(-0.92, 0.12, 0.93), Vector3(0.13, 0.13, 0.13), MeshKit.mat(mc, {"roughness": 0.7}), Vector3.ZERO, true, 16)
		MeshKit.cylinder(group, Vector3(-0.62, 0.075, 0.93), 0.034, 0.62, MeshKit.painted_wood(Color("#C58C58"), {"roughness": 0.55}), Vector3(0, 0, -PI * 0.5), 0.028, 14)
	# little star-crack decal on front rail (original motif)
	MeshKit.star_crack(group, Vector3(1.02, -0.24, 0.875), 0.13, MeshKit.mat(Color("#3A2620"), {"roughness": 0.7}), Vector3(PI * 0.5, 0, 0), 6, 5)
	if variant_id == "rainbow-arch":
		# rainbow ribbon arch at the side edges (outside the landing path)
		for s in [-1, 1]:
			MeshKit.torus(group, Vector3(1.33 * s, 0.1, 0.0), 0.26, 0.36, MeshKit.painted_wood(_c(rainbow8[0 if s < 0 else 4]), {"roughness": 0.48}), Vector3(0, 0, PI * 0.5), true)
	p.state["bars"] = bars
	p.state["bar_count"] = bar_count
	p.state["bar_x0"] = x0
	p.state["bar_x1"] = x1
	p.add_box_collider(Vector3(span, 0.42, 1.62), Vector3(0, -0.21, 0))
	p.top_size = Vector2(span, 1.62)

# ===========================================================================
# 5 · Rainbow Wood Discs & Planks — thick ring-grain discs, scalloped rims, planks
# ===========================================================================

static func _build_discs(p: TactileProp, variant_id: String) -> void:
	var rainbow := ["#D8483E", "#F08A3C", "#F2C43C", "#6FBF4A", "#3FB6A8", "#4A86DC", "#8C5ED6", "#E56A9A"]
	var col_a := _c(rainbow[(p.landing_index * 2 + 2) % rainbow.size()])
	var col_b := _c(rainbow[(p.landing_index * 2 + 5) % rainbow.size()])
	var cream := Color("#FFF4E0")
	var group := Node3D.new()
	group.name = "DiscsGroup"
	p.add_child(group)
	p.state["rock_node"] = group
	p.state["squash_node"] = group
	match variant_id:
		"rainbow-plank-stair":
			# three broad rounded rainbow planks with pegs + timber bearers
			var cols := [_c(rainbow[0]), _c(rainbow[1]), _c(rainbow[2])]
			if p.landing_index % 2 == 1:
				cols = [_c(rainbow[5]), _c(rainbow[6]), _c(rainbow[7])]
			# bearers below
			for zs in [-1, 1]:
				MeshKit.soft_box(group, Vector3(0, -0.34, zs * 0.52), Vector3(2.42, 0.2, 0.22), MeshKit.painted_wood(Color("#8A5A3A"), {"roughness": 0.58}), 0.4, Vector3.ZERO, 20, 8)
			for i in 3:
				var zc := -0.52 + 0.52 * float(i)
				var c3: Color = cols[i]
				var m3 := MeshKit.painted_wood(c3, {"roughness": 0.44, "specular": 0.5, "clearcoat": 0.25})
				var m3_top := MeshKit.painted_wood(c3.lerp(cream, 0.16), {"roughness": 0.42, "specular": 0.54})
				MeshKit.soft_box(group, Vector3(0, -0.105, zc), Vector3(2.28, 0.21, 0.54), m3, 0.5, Vector3.ZERO, 24, 10)
				MeshKit.soft_box(group, Vector3(0, 0.0, zc), Vector3(2.14, 0.04, 0.42), m3_top, 0.5, Vector3.ZERO, 22, 8, false)
				# grain streaks
				for g in 2:
					MeshKit.soft_box(group, Vector3(-0.42 + 0.84 * float(g), 0.021, zc + 0.13 - 0.26 * float(g)), Vector3(1.6, 0.01, 0.022), MeshKit.mat(c3.darkened(0.16), {"roughness": 0.55}), 0.5, Vector3(0, 0.02 * float(g), 0), 8, 4, false)
				# cream pegs at ends
				for sx in [-1, 1]:
					MeshKit.cylinder(group, Vector3(0.86 * sx, 0.03, zc), 0.06, 0.06, MeshKit.mat(cream, {"roughness": 0.4, "specular": 0.5}), Vector3.ZERO, 0.045, 14, false)
			# side rails
			for sx2 in [-1, 1]:
				MeshKit.soft_box(group, Vector3(1.2 * sx2, -0.14, 0), Vector3(0.18, 0.3, 1.7), MeshKit.painted_wood(Color("#7A4A34"), {"roughness": 0.58}), 0.42, Vector3.ZERO, 18, 8)
			p.add_box_collider(Vector3(2.34, 0.42, 1.66), Vector3(0, -0.21, 0))
			p.top_size = Vector2(2.34, 1.66)
		"round-disc-crossing":
			# one huge ring-grain disc with a rainbow half-disc step and pegs
			_disc_stack(group, Vector3(0, -0.25, 0), 1.12, 0.5, col_a, col_b, cream)
			# painted half-circle on the top face (turn marker)
			var half_pts := PackedVector2Array()
			half_pts.append(Vector2(-0.94, -0.02))
			for i in 17:
				var a := PI + PI * float(i) / 16.0
				half_pts.append(Vector2(cos(a) * 0.94, -0.02 + sin(a) * 0.94))
			MeshKit.extrude(group, Vector3(0, 0.002, 0.0), half_pts, 0.022, MeshKit.painted_wood(col_b.lerp(cream, 0.18), {"roughness": 0.46, "specular": 0.48}), Vector3.ZERO, false)
			for a2 in 5:
				var px := cos(PI + PI * (float(a2) + 0.5) / 5.0) * 0.62
				var pz := -0.02 + sin(PI + PI * (float(a2) + 0.5) / 5.0) * 0.62
				MeshKit.cylinder(group, Vector3(px, 0.03, pz), 0.045, 0.05, MeshKit.mat(cream, {"roughness": 0.4}), Vector3.ZERO, 0.035, 12, false)
			# side half-disc accent
			MeshKit.cylinder(group, Vector3(1.3, -0.28, 0.35), 0.52, 0.42, MeshKit.painted_wood(col_b, {"roughness": 0.48}), Vector3.ZERO, 0.52, 24)
			MeshKit.torus(group, Vector3(1.3, -0.065, 0.35), 0.32, 0.37, MeshKit.painted_wood(cream, {"roughness": 0.55}), Vector3.ZERO, false)
			p.add_cylinder_collider(1.03, 0.5, Vector3(0, -0.25, 0))
			p.top_size = Vector2(2.06, 2.06)
		"half-disc-turn":
			# a full ring-grain disc paired with a painted half-disc inset and a side step
			_disc_stack(group, Vector3(0, -0.25, 0), 1.12, 0.5, col_a, col_b, cream)
			var half2 := PackedVector2Array()
			half2.append(Vector2(0.02, -0.98))
			for i in 17:
				var a3 := -PI * 0.5 + PI * float(i) / 16.0
				half2.append(Vector2(0.02 + cos(a3) * 0.95, -0.98 + sin(a3) * 0.95 + 0.98))
			# simpler half-moon slab on the front half of the top
			for k in 3:
				MeshKit.soft_box(group, Vector3(0, 0.008, 0.2 + 0.22 * float(k)), Vector3(1.4 - 0.3 * float(k), 0.036, 0.2), MeshKit.painted_wood(col_b.lerp(cream, 0.3), {"roughness": 0.46}), 0.5, Vector3.ZERO, 20, 8, false)
			for s in [-1, 1]:
				MeshKit.cylinder(group, Vector3(1.32 * s, -0.3, -0.2), 0.46, 0.42, MeshKit.painted_wood(_c(rainbow[(p.landing_index + (3 if s > 0 else 6)) % rainbow.size()]), {"roughness": 0.48}), Vector3.ZERO, 0.46, 22)
				MeshKit.torus(group, Vector3(1.32 * s, -0.07, -0.2), 0.28, 0.33, MeshKit.painted_wood(cream, {"roughness": 0.55}), Vector3.ZERO, false)
			p.add_cylinder_collider(1.03, 0.5, Vector3(0, -0.25, 0))
			p.top_size = Vector2(2.06, 2.06)
		_:
			# disc-stack: two chunky ring-grain discs stacked, painted paw star on lower rim
			_disc_stack(group, Vector3(0, -0.25, 0), 1.1, 0.5, col_a, col_b, cream)
			MeshKit.cylinder(group, Vector3(0, -0.73, 0), 1.26, 0.46, MeshKit.painted_wood(col_b.darkened(0.08), {"roughness": 0.5, "specular": 0.42}), Vector3.ZERO, 1.26, 36)
			MeshKit.torus(group, Vector3(0, -0.55, 0), 1.16, 1.25, MeshKit.painted_wood(cream.lerp(col_b, 0.2), {"roughness": 0.52}), Vector3.ZERO, true)
			MeshKit.star_crack(group, Vector3(0.64, -0.49, 0.72), 0.2, MeshKit.mat(Color("#3A2620"), {"roughness": 0.72}), Vector3.ZERO, 7, 3 + (p.landing_index % 3))
			p.add_cylinder_collider(1.0, 0.5, Vector3(0, -0.25, 0))
			p.top_size = Vector2(2.0, 2.0)

static func _disc_stack(parent: Node3D, center: Vector3, radius: float, height: float, col_a: Color, col_b: Color, cream: Color) -> void:
	# thick painted disc: top face at center.y + height/2 (caller positions so top lands at y=0)
	var top := center.y + height * 0.5
	var m_side := MeshKit.painted_wood(col_a.darkened(0.12), {"roughness": 0.52, "specular": 0.42})
	var m_top := MeshKit.painted_wood(col_a, {"roughness": 0.44, "specular": 0.5, "clearcoat": 0.22})
	MeshKit.cylinder(parent, Vector3(center.x, center.y, center.z), radius, height, m_side, Vector3.ZERO, radius, 36)
	MeshKit.cylinder(parent, Vector3(center.x, top - 0.028, center.z), radius - 0.035, 0.06, m_top, Vector3.ZERO, radius - 0.035, 36)
	# concentric ring-grain arcs (painted wood rings)
	for k in 3:
		var rr := radius * (0.28 + 0.2 * float(k))
		MeshKit.torus(parent, Vector3(center.x, top + 0.004, center.z), rr, rr + 0.045, MeshKit.painted_wood(col_a.darkened(0.14 + 0.04 * float(k)), {"roughness": 0.55}), Vector3.ZERO, false)
	# cream painted rim band
	MeshKit.torus(parent, Vector3(center.x, top - 0.07, center.z), radius - 0.11, radius - 0.02, MeshKit.painted_wood(cream.lerp(col_b, 0.25), {"roughness": 0.52}), Vector3.ZERO, false)
	# small painted center paw medallion (original motif) just off-centre
	MeshKit.paw(parent, Vector3(center.x + radius * 0.34, top + 0.006, center.z - radius * 0.32), radius * 0.3, MeshKit.painted_wood(col_a.darkened(0.3), {"roughness": 0.55}))
	# decorative pegs around the rim
	for i in 8:
		var a := TAU * float(i) / 8.0 + 0.2
		MeshKit.cylinder(parent, Vector3(center.x + cos(a) * (radius - 0.13), top + 0.015, center.z + sin(a) * (radius - 0.13)), 0.035, 0.055, MeshKit.mat(cream, {"roughness": 0.42}), Vector3.ZERO, 0.028, 12, false)

# ===========================================================================
# Fallback (replaced by full family builders in the content-forge phase)
# ===========================================================================

static func _build_fallback(p: TactileProp, _variant_id: String) -> void:
	var t := _theme(p)
	var c := Color(str(t.get("accent", "#D94A3B")))
	MeshKit.soft_box(p, Vector3(0, -0.4, 0), Vector3(2.3, 0.8, 1.6), MeshKit.painted_wood(c, {"roughness": 0.5}), 0.45, Vector3.ZERO, 24, 12)
	p.add_box_collider(Vector3(2.2, 0.8, 1.5), Vector3(0, -0.4, 0))
	p.top_size = Vector2(2.2, 1.5)
