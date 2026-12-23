class_name MeshKit
extends RefCounted
## Shared procedural 3D toolkit for the redo: chunky rounded toy meshes, materials,
## text labels, decals and helpers. Everything is original geometry generated at runtime.

const DISPLAY_FONT := "res://assets/fonts/Fredoka.ttf"
const BODY_FONT := "res://assets/fonts/Nunito.ttf"
static var _font_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}

static func display_font() -> Font:
	if not _font_cache.has(DISPLAY_FONT):
		_font_cache[DISPLAY_FONT] = load(DISPLAY_FONT)
	return _font_cache[DISPLAY_FONT]

static func body_font() -> Font:
	if not _font_cache.has(BODY_FONT):
		_font_cache[BODY_FONT] = load(BODY_FONT)
	return _font_cache[BODY_FONT]

static func clear(node: Node) -> void:
	if node == null:
		return
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

# ---------------------------------------------------------------------------
# Materials
# ---------------------------------------------------------------------------

static func mat(color, opts: Dictionary = {}) -> StandardMaterial3D:
	var c: Color = color if color is Color else Color(str(color))
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = float(opts.get("roughness", 0.62))
	m.metallic = float(opts.get("metallic", 0.0))
	m.metallic_specular = float(opts.get("specular", 0.5))
	if opts.has("rim"):
		m.rim_enabled = true
		m.rim = float(opts["rim"])
		m.rim_tint = float(opts.get("rim_tint", 0.35))
	if opts.has("emission"):
		m.emission_enabled = true
		m.emission = opts["emission"] if opts["emission"] is Color else Color(str(opts["emission"]))
		m.emission_energy_multiplier = float(opts.get("emission_energy", 1.0))
	if opts.has("clearcoat"):
		m.clearcoat_enabled = true
		m.clearcoat = float(opts["clearcoat"])
		m.clearcoat_roughness = float(opts.get("clearcoat_roughness", 0.2))
	if opts.get("transparent", false):
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = float(opts.get("alpha", 0.82))
	if opts.get("unshaded", false):
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if opts.get("double_sided", false):
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if opts.get("no_shadow", false):
		m.disable_receive_shadows = true
	if opts.has("texture"):
		m.albedo_texture = opts["texture"]
	if opts.has("subsurf"):
		m.set("subsurf_scatter_enabled", true)
		m.set("subsurf_scatter_strength", float(opts["subsurf"]))
	if opts.has("uv_scale"):
		m.uv1_scale = opts["uv_scale"]
	return m

static func painted_wood(color, opts: Dictionary = {}) -> StandardMaterial3D:
	var o := {"roughness": 0.5, "specular": 0.45, "rim": 0.18, "rim_tint": 0.5}
	o.merge(opts, true)
	return mat(color, o)

static func glossy(color, opts: Dictionary = {}) -> StandardMaterial3D:
	var o := {"roughness": 0.2, "specular": 0.65, "clearcoat": 0.55, "clearcoat_roughness": 0.15, "rim": 0.22, "rim_tint": 0.45}
	o.merge(opts, true)
	return mat(color, o)

static func paper(color, opts: Dictionary = {}) -> StandardMaterial3D:
	var o := {"roughness": 0.82, "specular": 0.28, "rim": 0.12, "rim_tint": 0.6}
	o.merge(opts, true)
	return mat(color, o)

# ---------------------------------------------------------------------------
# Node helpers
# ---------------------------------------------------------------------------

static func add(parent: Node, node: Node3D, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> Node3D:
	parent.add_child(node)
	node.position = pos
	node.rotation = rot
	node.scale = scl
	return node

static func node(parent: Node, name: String = "Part", pos: Vector3 = Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = name
	parent.add_child(n)
	n.position = pos
	return n

static func mesh_instance(parent: Node, mesh: Mesh, material: Material = null, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE, shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if material != null:
		mi.material_override = material
	parent.add_child(mi)
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

static func sphere(parent: Node, pos: Vector3, radii: Vector3, material, rot: Vector3 = Vector3.ZERO, shadow: bool = true, segs: int = 24) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = 1.0
	m.height = 2.0
	m.radial_segments = segs
	m.rings = max(8, segs / 2)
	return mesh_instance(parent, m, material, pos, rot, radii, shadow)

static func capsule(parent: Node, pos: Vector3, radius: float, height: float, material, rot: Vector3 = Vector3.ZERO, shadow: bool = true) -> MeshInstance3D:
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = height
	m.radial_segments = 20
	m.rings = 8
	return mesh_instance(parent, m, material, pos, rot, Vector3.ONE, shadow)

static func cylinder(parent: Node, pos: Vector3, radius: float, height: float, material, rot: Vector3 = Vector3.ZERO, top_radius: float = -1.0, sides: int = 24, shadow: bool = true) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = radius if top_radius < 0.0 else top_radius
	m.bottom_radius = radius
	m.height = height
	m.radial_segments = sides
	m.rings = 1
	m.cap_top = true
	m.cap_bottom = true
	return mesh_instance(parent, m, material, pos, rot, Vector3.ONE, shadow)

static func cone(parent: Node, pos: Vector3, bottom_radius: float, top_radius: float, height: float, material, rot: Vector3 = Vector3.ZERO, sides: int = 24, shadow: bool = true) -> MeshInstance3D:
	return cylinder(parent, pos, bottom_radius, height, material, rot, top_radius, sides, shadow)

static func torus(parent: Node, pos: Vector3, inner_radius: float, outer_radius: float, material, rot: Vector3 = Vector3.ZERO, shadow: bool = true) -> MeshInstance3D:
	var m := TorusMesh.new()
	m.inner_radius = inner_radius
	m.outer_radius = outer_radius
	m.rings = 32
	m.ring_segments = 12
	return mesh_instance(parent, m, material, pos, rot, Vector3.ONE, shadow)

static func quad(parent: Node, pos: Vector3, size: Vector2, material, rot: Vector3 = Vector3.ZERO, shadow: bool = false) -> MeshInstance3D:
	var m := QuadMesh.new()
	m.size = size
	return mesh_instance(parent, m, material, pos, rot, Vector3.ONE, shadow)

static func soft_box(parent: Node, pos: Vector3, size: Vector3, material, softness: float = 0.42, rot: Vector3 = Vector3.ZERO, radial: int = 24, rings: int = 12, shadow: bool = true) -> MeshInstance3D:
	var mesh := soft_box_mesh(size, softness, radial, rings)
	return mesh_instance(parent, mesh, material, pos, rot, Vector3.ONE, shadow)

static func extrude(parent: Node, pos: Vector3, points: PackedVector2Array, thickness: float, material, rot: Vector3 = Vector3.ZERO, shadow: bool = true) -> MeshInstance3D:
	var mesh := extrude_xz_mesh(points, thickness)
	return mesh_instance(parent, mesh, material, pos, rot, Vector3.ONE, shadow)

## Chunky arch / arc standing in the XY plane with thickness along Z (rainbow arches, handles).
## Angles run CCW from +X; a0=0, a1=PI gives an upper half arch resting on y=0.
static func arc(parent: Node, pos: Vector3, inner_r: float, outer_r: float, thickness: float, material, a0: float = 0.0, a1: float = PI, segments: int = 24, rot: Vector3 = Vector3.ZERO, shadow: bool = true) -> MeshInstance3D:
	var mesh := arc_mesh(inner_r, outer_r, thickness, a0, a1, segments)
	return mesh_instance(parent, mesh, material, pos, rot, Vector3.ONE, shadow)

static func arc_mesh(inner_r: float, outer_r: float, thickness: float, a0: float = 0.0, a1: float = PI, segments: int = 24) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hz := thickness * 0.5
	var n := maxi(3, segments)
	for i in n:
		var a := lerpf(a0, a1, float(i) / float(n))
		var b := lerpf(a0, a1, float(i + 1) / float(n))
		var ca := cos(a); var sa := sin(a)
		var cb := cos(b); var sb := sin(b)
		var ia := Vector3(ca * inner_r, sa * inner_r, 0.0)
		var oa := Vector3(ca * outer_r, sa * outer_r, 0.0)
		var ib := Vector3(cb * inner_r, sb * inner_r, 0.0)
		var ob := Vector3(cb * outer_r, sb * outer_r, 0.0)
		var n_a := Vector3(ca, sa, 0.0)
		var n_b := Vector3(cb, sb, 0.0)
		# front (+Z) and back (-Z)
		_arc_quad(st, ia + Vector3(0, 0, hz), oa + Vector3(0, 0, hz), ob + Vector3(0, 0, hz), ib + Vector3(0, 0, hz), Vector3(0, 0, 1))
		_arc_quad(st, ia - Vector3(0, 0, hz), ib - Vector3(0, 0, hz), ob - Vector3(0, 0, hz), oa - Vector3(0, 0, hz), Vector3(0, 0, -1))
		# outer wall
		_arc_quad(st, oa + Vector3(0, 0, hz), oa - Vector3(0, 0, hz), ob - Vector3(0, 0, hz), ob + Vector3(0, 0, hz), (n_a + n_b).normalized())
		# inner wall
		_arc_quad(st, ia + Vector3(0, 0, hz), ib + Vector3(0, 0, hz), ib - Vector3(0, 0, hz), ia - Vector3(0, 0, hz), -(n_a + n_b).normalized())
		# end caps
		if i == 0:
			_arc_quad(st, ia + Vector3(0, 0, hz), ia - Vector3(0, 0, hz), oa - Vector3(0, 0, hz), oa + Vector3(0, 0, hz), -Vector3(sa, -ca, 0.0))
		if i == n - 1:
			_arc_quad(st, ib - Vector3(0, 0, hz), ib + Vector3(0, 0, hz), ob + Vector3(0, 0, hz), ob - Vector3(0, 0, hz), Vector3(sb, -cb, 0.0))
	return st.commit()

static func _arc_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	# Godot front faces are clockwise viewed from the front; reverse our CCW loops so
	# the supplied outward normal matches the visible face.
	for tri in [[a, c, b], [a, d, c]]:
		for v in tri:
			st.set_normal(n)
			st.set_uv(Vector2(v.x, v.y))
			st.add_vertex(v)

# ---------------------------------------------------------------------------
# Custom mesh generation
# ---------------------------------------------------------------------------

## Superellipsoid rounded box: softness 0.15 = crisp toy block, 1.0 = ellipsoid.
static func soft_box_mesh(size: Vector3, softness: float = 0.42, radial: int = 24, rings: int = 12) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var e := clampf(softness, 0.12, 1.0)
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var cols: int = maxi(8, radial)
	var rows: int = maxi(6, rings)
	for j in range(rows + 1):
		var u := -PI * 0.5 + PI * float(j) / float(rows)
		var cu := cos(u)
		var su := sin(u)
		for i in range(cols + 1):
			var v := -PI + TAU * float(i) / float(cols)
			var cv := cos(v)
			var sv := sin(v)
			var sx := signf(cu) * pow(absf(cu), e) * signf(cv) * pow(absf(cv), e)
			var sy := signf(su) * pow(absf(su), e)
			var sz := signf(cu) * pow(absf(cu), e) * signf(sv) * pow(absf(sv), e)
			st.set_uv(Vector2(float(i) / float(cols), float(j) / float(rows)))
			st.add_vertex(Vector3(sx * hx, sy * hy, sz * hz))
	for j in range(rows):
		for i in range(cols):
			var a := j * (cols + 1) + i
			var b := a + 1
			var c := a + (cols + 1)
			var d := c + 1
			st.add_index(a); st.add_index(b); st.add_index(c)
			st.add_index(b); st.add_index(d); st.add_index(c)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()

## Extrude a 2D polygon given in world X/Z (lying flat), thickness along Y.
static func extrude_xz_mesh(points: PackedVector2Array, thickness: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tris := Geometry2D.triangulate_polygon(points)
	var hy := thickness * 0.5
	var n := points.size()
	# top
	for i in range(0, tris.size(), 3):
		var a: Vector2 = points[tris[i]]
		var b: Vector2 = points[tris[i + 1]]
		var c: Vector2 = points[tris[i + 2]]
		_add_tri(st, Vector3(a.x, hy, a.y), Vector3(b.x, hy, b.y), Vector3(c.x, hy, c.y), Vector3.UP)
	# bottom
	for i in range(0, tris.size(), 3):
		var a2: Vector2 = points[tris[i]]
		var b2: Vector2 = points[tris[i + 1]]
		var c2: Vector2 = points[tris[i + 2]]
		_add_tri(st, Vector3(a2.x, -hy, a2.y), Vector3(c2.x, -hy, c2.y), Vector3(b2.x, -hy, b2.y), Vector3.DOWN)
	# sides
	var centroid := Vector2.ZERO
	for p in points:
		centroid += p
	centroid /= float(max(1, n))
	for i in range(n):
		var p0: Vector2 = points[i]
		var p1: Vector2 = points[(i + 1) % n]
		var mid := (p0 + p1) * 0.5
		var edge := (p1 - p0)
		var out2 := Vector2(edge.y, -edge.x).normalized()
		if out2.dot(mid - centroid) < 0.0:
			out2 = -out2
		var nrm := Vector3(out2.x, 0.0, out2.y)
		var v00 := Vector3(p0.x, -hy, p0.y)
		var v01 := Vector3(p0.x, hy, p0.y)
		var v10 := Vector3(p1.x, -hy, p1.y)
		var v11 := Vector3(p1.x, hy, p1.y)
		_add_tri(st, v00, v10, v11, nrm)
		_add_tri(st, v00, v11, v01, nrm)
	st.generate_tangents()
	return st.commit()

static func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, nrm: Vector3) -> void:
	st.set_normal(nrm)
	st.set_uv(Vector2(a.x, a.z))
	st.add_vertex(a)
	st.set_normal(nrm)
	st.set_uv(Vector2(b.x, b.z))
	st.add_vertex(b)
	st.set_normal(nrm)
	st.set_uv(Vector2(c.x, c.z))
	st.add_vertex(c)

static func circle_points(radius: float, segments: int = 24) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a), sin(a)) * radius)
	return pts

## Rounded rectangle / stadium in XZ.
static func rounded_rect_points(w: float, d: float, r: float, segs: int = 6) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var hw := w * 0.5
	var hd := d * 0.5
	r = minf(r, minf(hw, hd) - 0.001)
	var corners := [Vector2(hw - r, hd - r), Vector2(-(hw - r), hd - r), Vector2(-(hw - r), -(hd - r)), Vector2(hw - r, -(hd - r))]
	var starts := [0.0, PI * 0.5, PI, PI * 1.5]
	for c in 4:
		for i in range(segs + 1):
			var a: float = starts[c] + (PI * 0.5) * float(i) / float(segs)
			pts.append(corners[c] + Vector2(cos(a), sin(a)) * r)
	return pts

static func star_points(arms: int = 6, outer: float = 1.0, inner: float = 0.42, jagged: float = 0.28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := arms * 2
	for i in n:
		var a := TAU * float(i) / float(n) - PI * 0.5
		var r := outer if i % 2 == 0 else inner
		if i % 2 == 0 and arms >= 5:
			r = outer * (1.0 - jagged * float((i / 2) % 3) * 0.5)
		pts.append(Vector2(cos(a), sin(a)) * r)
	return pts

static func heart_points(width: float, segments: int = 32) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var raw: Array[Vector2] = []
	var min_x := 1e9; var max_x := -1e9; var min_y := 1e9; var max_y := -1e9
	for i in segments:
		var t := TAU * float(i) / float(segments)
		var x := 16.0 * pow(sin(t), 3.0)
		var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
		var v := Vector2(x, y)
		raw.append(v)
		min_x = minf(min_x, x); max_x = maxf(max_x, x)
		min_y = minf(min_y, y); max_y = maxf(max_y, y)
	var sc := width / (max_x - min_x)
	var cx := (min_x + max_x) * 0.5
	var cy := (min_y + max_y) * 0.5
	for v in raw:
		# XZ plane; heart's point toward +Z (front)
		pts.append(Vector2((v.x - cx) * sc, (v.y - cy) * sc))
	return pts

## A many-lobed rounded cutout (cloud/flower) in XZ.
static func lobe_points(width: float, lobes: int = 5, depth: float = 0.6, segments: int = 48) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * float(i) / float(segments)
		var r := 0.5 * width * (0.72 + 0.22 * cos(float(lobes) * a) + 0.06 * sin(float(lobes) * 2.0 * a))
		pts.append(Vector2(cos(a) * r, sin(a) * r * depth * 1.4))
	return pts

## Thick broken crack lines as a flat mesh (in XZ), for star-crack decals / warnings.
static func crack_points(length: float, width: float = 0.06, arms: int = 6, seed: int = 1) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	# Build a jagged star polygon: alternate arm tips and inner valleys.
	var pts := PackedVector2Array()
	var n := arms * 2
	for i in n:
		var a := TAU * float(i) / float(n) + rng.randf_range(-0.08, 0.08)
		var r := length * (0.85 + rng.randf_range(-0.15, 0.15)) if i % 2 == 0 else length * width * 2.2 + rng.randf_range(0.0, width)
		pts.append(Vector2(cos(a), sin(a)) * r)
	return pts

# ---------------------------------------------------------------------------
# Text / labels / decals
# ---------------------------------------------------------------------------

static func label(parent: Node, text: String, pos: Vector3, size: float = 0.34, color: Color = Color("#4A2A22"), rot: Vector3 = Vector3.ZERO, outline: int = 0, outline_color: Color = Color("#FFF6E4"), display: bool = true, bold: bool = true, shadow: bool = false) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = display_font() if display else body_font()
	l.font_size = 64
	l.pixel_size = size / 64.0
	l.modulate = color
	l.outline_size = outline
	l.outline_modulate = outline_color
	l.shaded = false
	l.double_sided = false
	l.no_depth_test = false
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	l.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.render_priority = 1
	if shadow:
		l.outline_size = max(outline, 6)
		l.outline_modulate = Color(0.1, 0.05, 0.03, 0.35)
	parent.add_child(l)
	l.position = pos
	l.rotation = rot
	return l

## Flat paw-print emblem (pad + four toes) lying in XZ.
static func paw(parent: Node, pos: Vector3, size: float, material, rot: Vector3 = Vector3.ZERO) -> Node3D:
	var root := node(parent, "PawEmblem", pos)
	root.rotation = rot
	var s := size
	# main pad
	var pad_pts := PackedVector2Array()
	for i in 20:
		var a := TAU * float(i) / 20.0
		pad_pts.append(Vector2(cos(a) * s * 0.44, sin(a) * s * 0.36 + s * 0.12))
	extrude(root, Vector3.ZERO, pad_pts, 0.035, material)
	# toes
	var toes := [Vector3(-0.43, 0, -0.33), Vector3(-0.16, 0, -0.50), Vector3(0.16, 0, -0.50), Vector3(0.43, 0, -0.33)]
	for t in toes:
		var pts := PackedVector2Array()
		for i in 14:
			var a2 := TAU * float(i) / 14.0
			pts.append(Vector2(cos(a2) * s * 0.17, sin(a2) * s * 0.21))
		extrude(root, Vector3(t.x * s, 0, t.z * s), pts, 0.04, material)
	return root

static func star_crack(parent: Node, pos: Vector3, size: float, material, rot: Vector3 = Vector3.ZERO, arms: int = 7, seed: int = 3) -> Node3D:
	var root := node(parent, "StarCrack", pos)
	root.rotation = rot
	var pts := crack_points(size, 0.085, arms, seed)
	extrude(root, Vector3.ZERO, pts, 0.018, material)
	return root

static func heart_decal(parent: Node, pos: Vector3, size: float, material, rot: Vector3 = Vector3.ZERO, thickness: float = 0.05) -> MeshInstance3D:
	return extrude(parent, pos, heart_points(size), thickness, material, rot)

static func label_panel(parent: Node, pos: Vector3, size: Vector2, panel_color: Color, text: String, text_color: Color, text_size: float = 0.26, rot: Vector3 = Vector3.ZERO, sub: String = "", sub_color: Color = Color("#8A5A50"), border: bool = true) -> Node3D:
	var root := node(parent, "LabelPanel", pos)
	root.rotation = rot
	var pm := paper(panel_color, {"roughness": 0.88, "specular": 0.2})
	soft_box(root, Vector3.ZERO, Vector3(size.x, 0.018, size.y), pm, 0.35, Vector3.ZERO, 16, 6, false)
	if border:
		var bm := mat(panel_color.darkened(0.18), {"roughness": 0.8})
		soft_box(root, Vector3(0, 0.006, 0), Vector3(size.x * 0.92, 0.01, size.y * 0.86), bm, 0.3, Vector3.ZERO, 12, 4, false)
		soft_box(root, Vector3(0, 0.012, 0), Vector3(size.x * 0.86, 0.012, size.y * 0.78), pm, 0.3, Vector3.ZERO, 12, 4, false)
	var l := label(root, text, Vector3(0, 0.03, -size.y * (0.12 if sub != "" else 0.0)), text_size, text_color, Vector3(-PI * 0.5, 0, 0), 0, panel_color, true, true)
	if sub != "":
		label(root, sub, Vector3(0, 0.032, size.y * 0.24), text_size * 0.62, sub_color, Vector3(-PI * 0.5, 0, 0), 0, panel_color, false, true)
	return root
