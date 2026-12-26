class_name CatBuilder
extends RefCounted
## Builds the original chibi plush-toy cats from authored coat/silhouette data.
## Shared collision envelope & rig; identity comes from proportions within the
## envelope, painted markings, ear/tail/tuft shapes, eyes and accessories.
## Target: upright chibi kitten, head ~45-50% of height, bean body, stubby limbs,
## small rounded-triangle ears, short thick tail, big glossy eyes, cream muzzle.

const EYE_Z := -0.181
const BODY_Y := 0.20
const HEAD_Y := 0.625
const HEAD_Z := -0.01

## OWNER DIRECTION 2026-12-16: the preserved legacy Meshy kitten is now the shared 3D body;
## cats differ by their 2D skin (assets/skins/<id>.png) on that body. Boiler Cat keeps its
## special procedural antagonist rig, and the original procedural body remains available as
## fallback (`opts.procedural = true` or if the legacy GLB is unavailable).
static func build(cat_def: Dictionary, opts: Dictionary = {}) -> CatRig:
	var id := str(cat_def.get("id", "tigrou"))
	var custom_glb := str(cat_def.get("custom_glb", ""))
	if custom_glb != "" and ResourceLoader.exists(custom_glb):
		return _build_custom_glb(cat_def, custom_glb, opts)
	if bool(opts.get("procedural", false)) or not ResourceLoader.exists(KittenBody.GLB_PATH):
		return _build_procedural(cat_def, opts)
	return _build_legacy(cat_def, opts)

static func _build_custom_glb(cat_def: Dictionary, glb_path: String, opts: Dictionary = {}) -> CatRig:
	var id := str(cat_def.get("id", "banana-cat"))
	var rig := CatRig.new()
	rig.name = "CatRig_" + id
	rig.cat_def = cat_def
	rig.cat_id = id
	rig.preview_mode = bool(opts.get("preview", false))
	var visual := Node3D.new()
	visual.name = "Visual"
	rig.add_child(visual)
	rig.visual = visual
	var parts: Dictionary = {}
	for side in [-1, 1]:
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0 else "LegR"
		leg.position = Vector3(0.145 * side, 0.27, 0.02)
		visual.add_child(leg)
		parts["leg_l" if side < 0 else "leg_r"] = leg
	var bp := Node3D.new()
	bp.name = "BodyPivot"
	bp.position = Vector3(0, BODY_Y, 0)
	visual.add_child(bp)
	parts["body_pivot"] = bp
	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0 else "ArmR"
		arm.position = Vector3(0.205 * side, 0.28, -0.055)
		bp.add_child(arm)
		parts["arm_l" if side < 0 else "arm_r"] = arm
	var tail := Node3D.new()
	tail.name = "TailPivot"
	tail.position = Vector3(0.0, 0.115, 0.175)
	bp.add_child(tail)
	parts["tail_pivot"] = tail
	var hp := Node3D.new()
	hp.name = "HeadPivot"
	hp.position = Vector3(0, HEAD_Y - BODY_Y, HEAD_Z)
	bp.add_child(hp)
	parts["head_pivot"] = hp
	for nm in ["ear_l", "ear_r", "eye_l", "eye_r", "mouth_closed", "mouth_open"]:
		var n := Node3D.new()
		n.name = nm
		hp.add_child(n)
		parts[nm] = n
	var ps := load(glb_path) as PackedScene
	if ps != null:
		var inst := ps.instantiate() as Node3D
		if inst != null:
			inst.name = "CustomCatMesh"
			inst.position = Vector3(0, -BODY_Y, 0)
			inst.rotation.y = PI
			for ch in inst.find_children("*", "MeshInstance3D", true, false):
				var mi := ch as MeshInstance3D
				if mi != null and mi.mesh != null:
					for si in mi.mesh.get_surface_count():
						var src_m := mi.mesh.surface_get_material(si)
						var is_eye := (src_m != null and "Eye" in src_m.resource_name) or (si == 1)
						var vm := StandardMaterial3D.new()
						vm.vertex_color_use_as_albedo = true
						vm.metallic = 0.0
						if is_eye:
							vm.roughness = 0.05
							vm.metallic_specular = 0.65
							vm.clearcoat_enabled = true
							vm.clearcoat = 1.0
							vm.clearcoat_roughness = 0.04
						else:
							vm.roughness = 0.80
							vm.metallic_specular = 0.08
							vm.rim_enabled = false
						mi.set_surface_override_material(si, vm)
			bp.add_child(inst)
	rig.cosmetic_slots = {}
	rig.bind(parts)
	rig.visual_height = 0.82
	return rig

static func _build_legacy(cat_def: Dictionary, opts: Dictionary = {}) -> CatRig:
	var id := str(cat_def.get("id", "tigrou"))
	var rig := CatRig.new()
	rig.name = "CatRig_" + id
	rig.cat_def = cat_def
	rig.cat_id = id
	rig.preview_mode = bool(opts.get("preview", false))
	rig.is_companion = id == "companion"
	rig.is_antagonist = id == "boiler-cat"
	var visual := Node3D.new()
	visual.name = "Visual"
	rig.add_child(visual)
	rig.visual = visual
	var cache: Dictionary = {}
	var parts: Dictionary = {}
	# Structural pivots keep the exact names / rest transforms of the procedural rig so the
	# CatRig animation state machine, emote mapping, cosmetic slots and cosmetic_smoke
	# fingerprints keep working; only the legacy body mesh is visible under Visual.
	for side in [-1, 1]:
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0 else "LegR"
		leg.position = Vector3(0.145 * side, 0.27, 0.02)
		visual.add_child(leg)
		parts["leg_l" if side < 0 else "leg_r"] = leg
	var bp := Node3D.new()
	bp.name = "BodyPivot"
	bp.position = Vector3(0, BODY_Y, 0)
	visual.add_child(bp)
	parts["body_pivot"] = bp
	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0 else "ArmR"
		arm.position = Vector3(0.205 * side, 0.28, -0.055)
		arm.rotation = Vector3(-0.34, 0.0, 0.22 * side)
		bp.add_child(arm)
		parts["arm_l" if side < 0 else "arm_r"] = arm
	var tail := Node3D.new()
	tail.name = "TailPivot"
	tail.position = Vector3(0.0, 0.115, 0.175)
	bp.add_child(tail)
	parts["tail_pivot"] = tail
	var hp := Node3D.new()
	hp.name = "HeadPivot"
	hp.position = Vector3(0, HEAD_Y - BODY_Y, HEAD_Z)
	bp.add_child(hp)
	parts["head_pivot"] = hp
	var hs := float(cat_def.get("head_scale", 1.0))
	for nm in ["ear_l", "ear_r", "eye_l", "eye_r", "mouth_closed", "mouth_open"]:
		var n := Node3D.new()
		n.name = nm
		hp.add_child(n)
		if nm.begins_with("ear_"):
			var sgn := -1.0 if nm == "ear_l" else 1.0
			n.position = Vector3(0.158 * hs * sgn, 0.145, 0.02)
			n.rotation = Vector3(0.08, 0.10 * sgn, 0.25 * sgn)
		elif nm.begins_with("eye_"):
			var sgn2 := -1.0 if nm == "eye_l" else 1.0
			n.position = Vector3(0.105 * hs * sgn2, 0.042, EYE_Z)
		elif nm == "mouth_open":
			n.position = Vector3(0, -0.033, -0.247)
			n.visible = false
		parts[nm] = n
	# shared legacy body: 1 skinned mesh, 10-bone skeleton, 18 clips, per-cat 2D skin,
	# per-cat skeleton morph + original add-on parts (CatParts), and six cosmetic anchors
	# that follow the legacy skeleton itself (owner playtest 2: wardrobe fit on all cats).
	var body := KittenBody.new()
	body.name = "LegacyBody"
	visual.add_child(body)
	if not body.setup(cat_def, not bool(opts.get("no_addons", false))):
		rig.free()
		return _build_procedural(cat_def, opts)
	rig.legacy_body = body
	rig.cosmetic_slots = body.cosmetic_slots
	# Microwave Kitty's mint display visor + vent cheeks are built on the legacy head anchor
	# in CatParts (legacy-sized); the procedural visor path stays only for the fallback rig.
	var coat: Dictionary = cat_def.get("coat", {})
	if bool(coat.get("visor", false)):
		parts["eye_l"] = null
		parts["eye_r"] = null
	rig.bind(parts)
	rig.eye_style = str(coat.get("eye_style", "round"))
	rig.visual_height = 0.875 * hs * 0.5 + 0.44
	var equipped = opts.get("equipped", null)
	if equipped is Dictionary:
		CosmeticBuilder.apply(rig, equipped)
	return rig

static func _build_procedural(cat_def: Dictionary, opts: Dictionary = {}) -> CatRig:
	var rig := CatRig.new()
	rig.name = "CatRig_" + str(cat_def.get("id", "cat"))
	rig.cat_def = cat_def
	rig.cat_id = str(cat_def.get("id", "tigrou"))
	rig.preview_mode = bool(opts.get("preview", false))
	rig.is_companion = rig.cat_id == "companion"
	rig.is_antagonist = rig.cat_id == "boiler-cat"
	var visual := Node3D.new()
	visual.name = "Visual"
	rig.add_child(visual)
	rig.visual = visual
	var coat: Dictionary = cat_def.get("coat", {})
	var cache: Dictionary = {}
	cache["_fur_cfg"] = CatFur.config(cat_def)
	var parts: Dictionary = {}

	# --- legs (grounded under the body pivot) ---
	for side in [-1, 1]:
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0 else "LegR"
		leg.position = Vector3(0.145 * side, 0.27, 0.02)
		visual.add_child(leg)
		_build_leg(leg, side, coat, cache, cat_def)
		if side < 0:
			parts["leg_l"] = leg
		else:
			parts["leg_r"] = leg

	# --- body pivot ---
	var bp := Node3D.new()
	bp.name = "BodyPivot"
	bp.position = Vector3(0, BODY_Y, 0)
	visual.add_child(bp)
	parts["body_pivot"] = bp
	_build_body(bp, coat, cache, cat_def, rig)

	# --- arms under body pivot ---
	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0 else "ArmR"
		arm.position = Vector3(0.205 * side, 0.28, -0.055)
		arm.rotation = Vector3(-0.34, 0.0, 0.22 * side)
		bp.add_child(arm)
		_build_arm(arm, side, coat, cache, cat_def)
		if side < 0:
			parts["arm_l"] = arm
		else:
			parts["arm_r"] = arm

	# --- tail under body pivot ---
	var tail := Node3D.new()
	tail.name = "TailPivot"
	tail.position = Vector3(0.0, 0.115, 0.175)
	bp.add_child(tail)
	parts["tail_pivot"] = tail
	_build_tail(tail, coat, cache, cat_def)

	# --- head pivot ---
	var hp := Node3D.new()
	hp.name = "HeadPivot"
	hp.position = Vector3(0, HEAD_Y - BODY_Y, HEAD_Z)
	bp.add_child(hp)
	parts["head_pivot"] = hp
	_build_head(hp, coat, cache, cat_def, parts, rig)

	# --- cosmetic slots ---
	var slot_head := Node3D.new(); slot_head.name = "CosmeticHead"; hp.add_child(slot_head)
	var slot_eyes := Node3D.new(); slot_eyes.name = "CosmeticEyes"; hp.add_child(slot_eyes)
	var slot_body := Node3D.new(); slot_body.name = "CosmeticBody"; bp.add_child(slot_body)
	var slot_back := Node3D.new(); slot_back.name = "CosmeticBack"; bp.add_child(slot_back)
	var slot_paw_l := Node3D.new(); slot_paw_l.name = "CosmeticPawL"; parts["arm_l"].add_child(slot_paw_l)
	var slot_paw_r := Node3D.new(); slot_paw_r.name = "CosmeticPawR"; parts["arm_r"].add_child(slot_paw_r)
	rig.cosmetic_slots = {"head": slot_head, "eyes": slot_eyes, "body": slot_body, "back": slot_back, "paws_l": slot_paw_l, "paws_r": slot_paw_r}

	if rig.is_antagonist:
		_add_boiler_details(rig, bp, hp, cache)

	CatFur.finish(rig)
	rig.bind(parts)
	rig.eye_style = str(coat.get("eye_style", "round"))
	rig.visual_height = 0.875 * float(cat_def.get("head_scale", 1.0)) * 0.5 + 0.44
	# Apply equipped cosmetics if requested.
	var equipped = opts.get("equipped", null)
	if equipped is Dictionary:
		CosmeticBuilder.apply(rig, equipped)
	return rig

static func _m(cache: Dictionary, key: String, color, kind: String = "fur", extra: Dictionary = {}) -> Material:
	var k: String = key + ":" + (color.to_html() if color is Color else str(color))
	if cache.has(k) and kind not in ["fur", "cream"]:
		return cache[k]
	var c: Color = color if color is Color else Color(str(color))
	if kind == "fur" or kind == "cream":
		var cfg: Dictionary = cache.get("_fur_cfg", {})
		var fm := CatFur.make_material(c, cfg, kind == "fur", kind)
		cache[k] = fm
		return fm
	if cache.has(k):
		return cache[k]
	var m: StandardMaterial3D
	match kind:
		"eye":
			m = MeshKit.mat(c, {"roughness": 0.08, "specular": 0.9, "clearcoat": 0.9, "clearcoat_roughness": 0.05, "rim": 0.1})
		"lid":
			m = MeshKit.mat(c, {"roughness": 0.46, "specular": 0.32, "rim": 0.14})
		"nose":
			m = MeshKit.mat(c, {"roughness": 0.36, "specular": 0.6, "rim": 0.15})
		"glow":
			m = MeshKit.mat(c, {"emission": c, "emission_energy": float(extra.get("energy", 2.0)), "roughness": 0.4, "unshaded": true})
		"metal":
			m = MeshKit.mat(c, {"roughness": 0.34, "metallic": 0.72, "specular": 0.8, "rim": 0.28})
		"cloth":
			m = MeshKit.mat(c, {"roughness": 0.92, "specular": 0.2, "rim": 0.25, "rim_tint": 0.5})
		_:
			m = MeshKit.mat(c, extra)
	cache[k] = m
	return m

static func _c(coat: Dictionary, key: String, fallback: String = "#C97A45") -> Color:
	return Color(str(coat.get(key, fallback)))

# ---------------------------------------------------------------------------
# Legs / arms / tail
# ---------------------------------------------------------------------------

static func _build_leg(leg: Node3D, side: int, coat: Dictionary, cache: Dictionary, cat_def: Dictionary) -> void:
	var base := _c(coat, "base")
	var cream := _c(coat, "cream", "#F9E8CE")
	var stripe := _c(coat, "stripe", "#5A2D1C")
	var pat := str(coat.get("pattern", "tabby"))
	var m_base := _m(cache, "leg_base", base, "fur")
	var m_sock := _m(cache, "leg_sock", cream, "cream")
	var stocky := bool(coat.get("stocky", false))
	var w := 1.08 if stocky else 1.0
	# haunch
	MeshKit.sphere(leg, Vector3(0, -0.022, 0.028), Vector3(0.132 * w, 0.158, 0.146), m_base)
	# lower leg (sock for most cats)
	var lower_col := base
	var use_sock := bool(coat.get("socks", true))
	if pat in ["tuxedo", "bicolor", "points", "calico"] or use_sock:
		lower_col = cream
	if pat == "retro":
		lower_col = _c(coat, "stripe", "#4B5262")
	var m_lower := _m(cache, "leg_lower_" + lower_col.to_html(), lower_col, "cream" if lower_col == cream else "fur")
	MeshKit.sphere(leg, Vector3(0, -0.135, -0.015), Vector3(0.098 * w, 0.104, 0.108), m_lower)
	# paw
	var m_paw := _m(cache, "paw", cream, "cream")
	if bool(coat.get("square_paws", false)):
		MeshKit.soft_box(leg, Vector3(0, -0.202, -0.068), Vector3(0.19, 0.112, 0.245), m_paw, 0.40, Vector3.ZERO, 18, 10)
	else:
		MeshKit.sphere(leg, Vector3(0, -0.203, -0.068), Vector3(0.106, 0.067, 0.132), m_paw)
	# believable toes + toe beans (hind): three soft toe bumps and rosy beans
	var m_bean := _m(cache, "bean", _c(coat, "nose", "#EA8D8C").darkened(0.06), "nose")
	for tx in [-0.054, 0.0, 0.054]:
		MeshKit.sphere(leg, Vector3(tx, -0.198, -0.166), Vector3(0.040, 0.038, 0.046), m_paw, Vector3(-0.16, 0, 0), true, 18)
	MeshKit.sphere(leg, Vector3(0.0, -0.190, -0.186), Vector3(0.024, 0.018, 0.020), m_bean, Vector3(-0.2, 0, 0), false, 16)
	for tx in [-0.045, 0.045]:
		MeshKit.sphere(leg, Vector3(tx, -0.194, -0.178), Vector3(0.015, 0.012, 0.013), m_bean, Vector3(-0.2, 0, 0), false, 14)

static func _build_arm(arm: Node3D, side: int, coat: Dictionary, cache: Dictionary, cat_def: Dictionary) -> void:
	var base := _c(coat, "base")
	var cream := _c(coat, "cream", "#F9E8CE")
	var pat := str(coat.get("pattern", "tabby"))
	var m_base := _m(cache, "arm_base", base, "fur")
	var m_paw := _m(cache, "paw", cream, "cream")
	# upper arm capsule hanging down from shoulder
	MeshKit.capsule(arm, Vector3(0, -0.065, 0), 0.062, 0.17, m_base)
	# lower sleeve + paw
	var sleeve_col := base
	if pat in ["tuxedo", "bicolor", "points", "calico"]:
		sleeve_col = cream
	if pat == "retro":
		sleeve_col = _c(coat, "stripe", "#4B5262")
	var m_sleeve := _m(cache, "sleeve_" + sleeve_col.to_html(), sleeve_col, "cream" if sleeve_col == cream else "fur")
	MeshKit.sphere(arm, Vector3(0, -0.135, -0.012), Vector3(0.062, 0.062, 0.066), m_sleeve)
	if bool(coat.get("square_paws", false)):
		MeshKit.soft_box(arm, Vector3(0, -0.175, -0.028), Vector3(0.13, 0.10, 0.13), m_paw, 0.42, Vector3.ZERO, 14, 8)
	else:
		MeshKit.sphere(arm, Vector3(0, -0.171, -0.028), Vector3(0.067, 0.062, 0.071), m_paw)
	# little front toes + beans so reaching/waving paws read as paws, not blobs
	var m_bean := _m(cache, "bean", _c(coat, "nose", "#EA8D8C").darkened(0.06), "nose")
	for tx in [-0.035, 0.0, 0.035]:
		MeshKit.sphere(arm, Vector3(tx, -0.191, -0.073), Vector3(0.026, 0.025, 0.030), m_paw, Vector3(-0.2, 0, 0), true, 18)
	MeshKit.sphere(arm, Vector3(0.0, -0.198, -0.084), Vector3(0.018, 0.014, 0.015), m_bean, Vector3(-0.25, 0, 0), false, 14)
	for tx in [-0.030, 0.030]:
		MeshKit.sphere(arm, Vector3(tx, -0.196, -0.080), Vector3(0.011, 0.009, 0.010), m_bean, Vector3(-0.25, 0, 0), false, 12)

static func _build_tail(tail: Node3D, coat: Dictionary, cache: Dictionary, cat_def: Dictionary) -> void:
	var base := _c(coat, "base")
	var stripe := _c(coat, "stripe", "#5A2D1C")
	var cream := _c(coat, "cream", "#F9E8CE")
	var pat := str(coat.get("pattern", "tabby"))
	var tail_type := str(coat.get("tail_type", "ringed"))
	var m_base := _m(cache, "tail_base", base, "fur")
	var m_st := _m(cache, "tail_stripe", stripe, "fur")
	var m_cream := _m(cache, "tail_cream", cream, "cream")
	var m_points := _m(cache, "tail_points", stripe if pat == "points" else base, "fur")
	match tail_type:
		"stub":
			# compact upright plush bob: short curled plume rising behind the rump (reads from rear)
			var spts := [Vector3(0.0, 0.020, 0.062), Vector3(0.004, 0.074, 0.112), Vector3(0.018, 0.134, 0.140), Vector3(0.042, 0.190, 0.142), Vector3(0.072, 0.236, 0.124)]
			var srads := [0.076, 0.086, 0.083, 0.071, 0.053]
			for i in 4:
				MeshKit.sphere(tail, spts[i], Vector3(srads[i], srads[i] * 1.04, srads[i]), m_base)
			MeshKit.sphere(tail, spts[4], Vector3(srads[4], srads[4] * 1.05, srads[4]), m_cream)
		"ringed":
			# smooth plush tail curling up to the right; ring bands + cream tip are painted by CatFur
			var pts := [Vector3(0.0, 0.023, 0.060), Vector3(0.038, 0.067, 0.110), Vector3(0.078, 0.111, 0.148), Vector3(0.124, 0.151, 0.174), Vector3(0.173, 0.186, 0.181), Vector3(0.221, 0.209, 0.172), Vector3(0.265, 0.226, 0.150), Vector3(0.300, 0.238, 0.119), Vector3(0.324, 0.246, 0.090)]
			var rads := [0.081, 0.080, 0.077, 0.072, 0.068, 0.064, 0.059, 0.054, 0.049]
			for i in 8:
				MeshKit.sphere(tail, pts[i], Vector3(rads[i], rads[i], rads[i]), m_base)
			MeshKit.sphere(tail, pts[8], Vector3(rads[8] * 1.04, rads[8] * 1.04, rads[8] * 1.04), m_cream)
			# feathery cream plume tip continuing the tail curve
			for k in 2:
				var tmi := MeshInstance3D.new()
				tmi.mesh = CatFur.tuft_mesh(0.088 - 0.026 * k, 0.032 - 0.005 * k, 0.40, 8, 10)
				tmi.material_override = m_cream
				tmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				tail.add_child(tmi)
				tmi.position = pts[8] + Vector3(-0.010 * k, -0.006 * k, 0.008 * k)
				tmi.rotation = Vector3(-1.18 - 0.10 * k, 0.0, -0.60 - 0.32 * k)
		"plume":
			var c1 := m_points if pat == "points" else m_base
			var c2 := m_cream if pat == "points" else m_cream
			var pts2 := [Vector3(0, 0.03, 0.075), Vector3(0.0, 0.10, 0.125), Vector3(0.015, 0.18, 0.145), Vector3(0.03, 0.25, 0.125), Vector3(0.04, 0.305, 0.085)]
			var rads2 := [0.095, 0.112, 0.105, 0.09, 0.068]
			for i in pts2.size():
				MeshKit.sphere(tail, pts2[i], Vector3(rads2[i], rads2[i] * 1.06, rads2[i]), c1 if i < 3 else c2)
			MeshKit.sphere(tail, Vector3(0.055, 0.33, 0.055), Vector3(0.05, 0.06, 0.05), c2)
		"tuft":
			MeshKit.sphere(tail, Vector3(0, 0.03, 0.06), Vector3(0.07, 0.07, 0.07), m_base)
			MeshKit.sphere(tail, Vector3(0.01, 0.09, 0.105), Vector3(0.062, 0.065, 0.062), m_base)
			MeshKit.sphere(tail, Vector3(0.02, 0.15, 0.13), Vector3(0.052, 0.055, 0.052), m_base)
			MeshKit.sphere(tail, Vector3(0.03, 0.215, 0.13), Vector3(0.088, 0.092, 0.085), m_cream)
		"crook":
			var cols3 := [m_base, m_st, m_st, m_base, m_cream]
			var pts3 := [Vector3(0, 0.03, 0.06), Vector3(0.06, 0.09, 0.105), Vector3(0.14, 0.135, 0.11), Vector3(0.21, 0.125, 0.075), Vector3(0.265, 0.075, 0.035)]
			var rads3 := [0.072, 0.065, 0.058, 0.05, 0.042]
			for i in pts3.size():
				MeshKit.sphere(tail, pts3[i], Vector3(rads3[i], rads3[i], rads3[i]), cols3[i])
		"cup":
			MeshKit.cylinder(tail, Vector3(0, 0.075, 0.085), 0.082, 0.15, m_cream, Vector3.ZERO, 0.093, 20)
			MeshKit.torus(tail, Vector3(0, 0.148, 0.085), 0.078, 0.104, m_base, Vector3.ZERO)
			var m_pearl := _m(cache, "pearl_dark", _c(coat, "stripe", "#3B2748"), "eye")
			for p in [Vector3(-0.035, 0.145, 0.06), Vector3(0.03, 0.15, 0.05), Vector3(0.0, 0.155, 0.10), Vector3(0.055, 0.14, 0.095)]:
				MeshKit.sphere(tail, p, Vector3(0.032, 0.032, 0.032), m_pearl)
			MeshKit.cylinder(tail, Vector3(0.035, 0.23, 0.07), 0.017, 0.18, m_st, Vector3(0.18, 0, -0.22), 0.017, 12)
		"cord":
			var m_cord := _m(cache, "cord", _c(coat, "stripe", "#3A3A44"), "fur")
			var pts4 := [Vector3(0, 0.03, 0.055), Vector3(0.035, 0.095, 0.10), Vector3(0.085, 0.15, 0.125), Vector3(0.14, 0.195, 0.12), Vector3(0.185, 0.235, 0.095)]
			var rads4 := [0.036, 0.032, 0.028, 0.026, 0.026]
			for i in pts4.size():
				MeshKit.sphere(tail, pts4[i], Vector3(rads4[i], rads4[i], rads4[i]), m_cord)
			MeshKit.soft_box(tail, Vector3(0.225, 0.255, 0.078), Vector3(0.075, 0.062, 0.062), m_cord, 0.4)
			var m_prong := _m(cache, "prong", Color("#F2D9A8"), "metal")
			MeshKit.cylinder(tail, Vector3(0.265, 0.275, 0.06), 0.010, 0.055, m_prong, Vector3(0, 0, PI * 0.5 + 0.2), 0.010, 8)
			MeshKit.cylinder(tail, Vector3(0.265, 0.25, 0.06), 0.010, 0.055, m_prong, Vector3(0, 0, PI * 0.5 + 0.2), 0.010, 8)
		"wispy":
			var m_violet := _m(cache, "wisp_violet", Color("#7A5FA0"), "fur")
			var pts5 := [Vector3(0, 0.025, 0.06), Vector3(0.03, 0.085, 0.115), Vector3(0.07, 0.14, 0.15), Vector3(0.115, 0.185, 0.16), Vector3(0.16, 0.215, 0.145)]
			var rads5 := [0.062, 0.054, 0.046, 0.038, 0.03]
			for i in pts5.size():
				MeshKit.sphere(tail, pts5[i], Vector3(rads5[i], rads5[i], rads5[i]), m_violet if i % 2 == 0 else m_base)
		_:
			MeshKit.sphere(tail, Vector3(0, 0.03, 0.07), Vector3(0.08, 0.08, 0.08), m_base)

# ---------------------------------------------------------------------------
# Body & coat markings
# ---------------------------------------------------------------------------

static func _build_body(bp: Node3D, coat: Dictionary, cache: Dictionary, cat_def: Dictionary, rig: CatRig) -> void:
	var base := _c(coat, "base")
	var stripe := _c(coat, "stripe", "#5A2D1C")
	var cream := _c(coat, "cream", "#F9E8CE")
	var pat := str(coat.get("pattern", "tabby"))
	var m_base := _m(cache, "body_base", base, "fur")
	var m_st := _m(cache, "stripe", stripe, "fur")
	var m_cream := _m(cache, "cream", cream, "cream")
	var stocky := bool(coat.get("stocky", false))
	var bw := 1.07 if stocky else 1.0
	# main bean body (broad rump, narrower shoulders, no waist)
	MeshKit.sphere(bp, Vector3(0, 0.14, 0.01), Vector3(0.228 * bw, 0.25, 0.195 * bw), m_base)
	# haunches
	for side in [-1, 1]:
		MeshKit.sphere(bp, Vector3(0.146 * side * bw, 0.064, 0.046), Vector3(0.162 * bw, 0.186, 0.166), m_base)
	# narrower chest/shoulder mass
	MeshKit.sphere(bp, Vector3(0, 0.277, -0.035), Vector3(0.183 * bw, 0.150, 0.160), m_base)

	# --- pattern-specific body overlays ---
	match pat:
		"tabby":
			pass
		"bicolor":
			# grey body, white belly + lower rump peek + chest bib
			MeshKit.sphere(bp, Vector3(0, 0.055, -0.09), Vector3(0.165, 0.105, 0.13), m_cream)
			MeshKit.sphere(bp, Vector3(0, 0.03, 0.10), Vector3(0.135, 0.085, 0.10), m_cream)
		"tuxedo":
			MeshKit.sphere(bp, Vector3(0, 0.27, -0.105), Vector3(0.15, 0.16, 0.105), m_cream)
			MeshKit.sphere(bp, Vector3(0, 0.12, -0.13), Vector3(0.13, 0.13, 0.085), m_cream)
		"points":
			# white body; grey-blue back saddle accent? Keep white with snow spots.
			pass
		"calico":
			# big soft patches as authored shapes
			var patch_dark := Color("#4B342C")
			var patch_orange := Color("#D97A3F")
			for patch in coat.get("patches", []):
				var part := str(patch.get("part", ""))
				var pc := Color(str(patch.get("color", "#D97A3F")))
				var pm := _m(cache, "patch_" + pc.to_html(), pc, "fur")
				match part:
					"back_left":
						MeshKit.sphere(bp, Vector3(-0.105, 0.235, 0.115), Vector3(0.135, 0.155, 0.115), pm)
					"haunch_right":
						MeshKit.sphere(bp, Vector3(0.155, 0.085, 0.035), Vector3(0.13, 0.14, 0.135), pm)
			# a small orange shoulder patch, white body remains
			MeshKit.sphere(bp, Vector3(0.13, 0.31, 0.04), Vector3(0.09, 0.085, 0.085), _m(cache, "patch_org", patch_orange, "fur"))
		"speckle":
			pass
		"retro":
			# charcoal back panel & belly band, silver sides
			var char := _c(coat, "stripe", "#4B5262")
			var m_char := _m(cache, "retro_char", char, "fur")
			MeshKit.sphere(bp, Vector3(0, 0.17, 0.12), Vector3(0.19, 0.20, 0.11), m_char)
			MeshKit.sphere(bp, Vector3(0, 0.07, -0.09), Vector3(0.15, 0.10, 0.11), _m(cache, "retro_belly", _c(coat, "belly", "#8E98A6"), "fur"))
		"solid":
			pass

	# --- bib / chest cream ---
	# (tabby bib is painted smoothly by CatFur's rest-space field; other patterns keep plush patches)
	if bool(coat.get("bib", false)) and pat not in ["calico", "tabby"]:
		MeshKit.sphere(bp, Vector3(0, 0.26, -0.135), Vector3(0.125, 0.13, 0.08), m_cream)
		if pat == "tabby" or pat == "speckle":
			MeshKit.sphere(bp, Vector3(0, 0.125, -0.15), Vector3(0.12, 0.11, 0.075), m_cream)

	# NOTE: dorsal stripe, curved flank bands and rump bands are painted as smooth rest-space
	# fields by CatFur (no bead rows / floating pills): see CatFur body_marks().

	# --- spots (snow / grain / sesame / pearl) ---
	var spots_kind := str(coat.get("spots", ""))
	if spots_kind == "snow":
		var m_snow := _m(cache, "snow", Color("#B7D6F2"), "fur")
		for p in [Vector3(-0.11, 0.27, 0.14), Vector3(0.13, 0.20, 0.115), Vector3(-0.06, 0.13, 0.17), Vector3(0.08, 0.33, 0.06), Vector3(-0.15, 0.10, 0.06)]:
			_star_spot(bp, p, 0.05, m_snow)
	elif spots_kind == "grain":
		var m_grain := _m(cache, "grain", _c(coat, "stripe", "#C99B55"), "fur")
		var m_grain2 := _m(cache, "grain2", Color("#F8E9C6"), "cream")
		for p in [Vector3(-0.12, 0.28, 0.10), Vector3(0.04, 0.21, 0.17), Vector3(0.15, 0.14, 0.10), Vector3(-0.06, 0.11, 0.16), Vector3(0.09, 0.31, 0.06), Vector3(-0.16, 0.14, 0.04), Vector3(0.02, 0.05, 0.17)]:
			MeshKit.sphere(bp, p, Vector3(0.022, 0.014, 0.022), m_grain)
			MeshKit.sphere(bp, p + Vector3(0.025, 0.012, 0.01), Vector3(0.016, 0.012, 0.016), m_grain2)
	elif spots_kind == "sesame":
		var m_ses := _m(cache, "sesame", Color("#F9EAC8"), "cream")
		for p in [Vector3(-0.12, 0.28, 0.11), Vector3(0.08, 0.24, 0.15), Vector3(0.15, 0.15, 0.09), Vector3(-0.05, 0.13, 0.17), Vector3(0.03, 0.34, 0.05), Vector3(-0.16, 0.19, 0.05)]:
			MeshKit.sphere(bp, p, Vector3(0.025, 0.016, 0.025), m_ses)
	elif spots_kind == "pearl":
		var m_pearl := _m(cache, "pearl_body", _c(coat, "stripe", "#3B2748"), "eye")
		for p in [Vector3(-0.13, 0.29, 0.09), Vector3(0.02, 0.25, 0.155), Vector3(0.15, 0.18, 0.09), Vector3(-0.06, 0.17, 0.17), Vector3(0.11, 0.08, 0.13), Vector3(-0.17, 0.12, 0.03), Vector3(0.07, 0.34, 0.04)]:
			MeshKit.sphere(bp, p, Vector3(0.036, 0.034, 0.032), m_pearl)
	elif pat == "calico":
		pass

	# --- chest ruff / fluff ---
	if bool(coat.get("ruff", false)):
		var m_r := m_cream if pat != "points" else m_cream
		MeshKit.sphere(bp, Vector3(0, 0.315, -0.17), Vector3(0.105, 0.085, 0.07), m_cream)
		MeshKit.sphere(bp, Vector3(-0.08, 0.29, -0.155), Vector3(0.07, 0.07, 0.06), m_cream)
		MeshKit.sphere(bp, Vector3(0.08, 0.29, -0.155), Vector3(0.07, 0.07, 0.06), m_cream)
		MeshKit.sphere(bp, Vector3(0, 0.235, -0.185), Vector3(0.065, 0.085, 0.05), m_cream)

	# --- soft belly shading blob (warm, no hard seam) ---
	if pat in ["solid", "speckle"] and not bool(coat.get("bib", false)):
		MeshKit.sphere(bp, Vector3(0, 0.08, -0.145), Vector3(0.12, 0.10, 0.065), m_cream)

	# --- plush chest / neck ruff fluff (soft tapered fur leaves) ---
	_add_chest_fluff(bp, coat, cache)

static func _add_chest_fluff(bp: Node3D, coat: Dictionary, cache: Dictionary) -> void:
	var pat := str(coat.get("pattern", "tabby"))
	if not (bool(coat.get("ruff", false)) or bool(coat.get("bib", false))):
		return
	var cream := _c(coat, "cream", "#F9E8CE")
	var m_fl := _m(cache, "ruff_fluff_" + cream.to_html(), cream, "fur")
	var big := bool(coat.get("ruff", false))
	# rounded scalloped plush ruff lobes hugging the chest (soft, never spiky)
	if big:
		MeshKit.sphere(bp, Vector3(0, 0.318, -0.150), Vector3(0.090, 0.074, 0.062), m_fl, Vector3.ZERO, true, 22)
		for side in [-1, 1]:
			MeshKit.sphere(bp, Vector3(0.088 * side, 0.300, -0.124), Vector3(0.068, 0.068, 0.056), m_fl, Vector3(0, 0, 0.25 * side), true, 20)
			MeshKit.sphere(bp, Vector3(0.130 * side, 0.266, -0.102), Vector3(0.060, 0.064, 0.054), m_fl, Vector3(0, 0, 0.45 * side), true, 20)
		MeshKit.sphere(bp, Vector3(0, 0.256, -0.160), Vector3(0.066, 0.074, 0.050), m_fl, Vector3.ZERO, true, 22)
		for side in [-1, 1]:
			MeshKit.sphere(bp, Vector3(0.044 * side, 0.226, -0.156), Vector3(0.050, 0.058, 0.044), m_fl, Vector3(0, 0, 0.2 * side), true, 20)
	else:
		MeshKit.sphere(bp, Vector3(0, 0.312, -0.156), Vector3(0.074, 0.058, 0.050), m_fl, Vector3.ZERO, true, 22)
		for side in [-1, 1]:
			MeshKit.sphere(bp, Vector3(0.062 * side, 0.292, -0.136), Vector3(0.054, 0.050, 0.044), m_fl, Vector3(0, 0, 0.28 * side), true, 20)
		MeshKit.sphere(bp, Vector3(0, 0.252, -0.158), Vector3(0.056, 0.056, 0.042), m_fl, Vector3.ZERO, true, 20)

# ---------------------------------------------------------------------------
# Head & face
# ---------------------------------------------------------------------------

static func _build_head(hp: Node3D, coat: Dictionary, cache: Dictionary, cat_def: Dictionary, parts: Dictionary, rig: CatRig) -> void:
	var base := _c(coat, "base")
	var stripe := _c(coat, "stripe", "#5A2D1C")
	var cream := _c(coat, "cream", "#F9E8CE")
	var nose := _c(coat, "nose", "#EA8D8C")
	var inner := _c(coat, "inner_ear", "#F3B5A6")
	var eye_col := _c(coat, "eye", "#4C2B17")
	var eye2_col := _c(coat, "eye2", str(coat.get("eye", "#4C2B17")))
	var pat := str(coat.get("pattern", "tabby"))
	var head_scale := float(cat_def.get("head_scale", 1.0))
	var m_base := _m(cache, "head_base", base, "fur")
	var m_st := _m(cache, "stripe", stripe, "fur")
	var m_cream := _m(cache, "cream", cream, "cream")
	var hs := head_scale
	# main head + wide cheeks
	MeshKit.sphere(hp, Vector3(0, 0, 0), Vector3(0.232 * hs, 0.198, 0.212), m_base)
	for side in [-1, 1]:
		MeshKit.sphere(hp, Vector3(0.166 * side * hs, -0.060, -0.034), Vector3(0.134 * hs, 0.112, 0.122), m_base)
	# points mask cap
	if pat == "points":
		var m_pts := _m(cache, "points_mask", stripe, "fur")
		MeshKit.sphere(hp, Vector3(0, 0.108, 0.025), Vector3(0.218 * hs, 0.118, 0.19), m_pts)
		MeshKit.sphere(hp, Vector3(0, 0.075, -0.105), Vector3(0.125, 0.075, 0.10), m_pts)
	# lower-face cream mask for bicolor/tuxedo/calico/blaze
	if pat in ["bicolor", "tuxedo", "calico"]:
		for side in [-1, 1]:
			MeshKit.sphere(hp, Vector3(0.092 * side * hs, -0.064, -0.15), Vector3(0.112 * hs, 0.082, 0.088), m_cream)
	if bool(coat.get("blaze", false)):
		var m_bl := _m(cache, "blaze", Color("#FFFBF2") if pat != "tabby" else cream, "cream")
		MeshKit.sphere(hp, Vector3(0, 0.072, -0.152), Vector3(0.062 * hs, 0.115, 0.076), m_bl, Vector3(-0.32, 0, 0))
		MeshKit.sphere(hp, Vector3(0, 0.148, -0.105), Vector3(0.05 * hs, 0.062, 0.062), m_bl, Vector3(-0.52, 0, 0))

	# muzzle / cheeks (cream)
	MeshKit.sphere(hp, Vector3(0, -0.048, -0.177), Vector3(0.092, 0.066, 0.067), m_cream)
	for side in [-1, 1]:
		MeshKit.sphere(hp, Vector3(0.060 * side, -0.064, -0.164), Vector3(0.067, 0.050, 0.058), m_cream)
	# tiny chin
	MeshKit.sphere(hp, Vector3(0, -0.096, -0.142), Vector3(0.050, 0.034, 0.044), m_cream)

	# --- markings (forehead "M", cheek bars, head dorsal cap are painted by CatFur) ---
	if bool(coat.get("forehead_square", false)):
		var m_toast := _m(cache, "toast", Color("#8B4E1F"), "fur")
		MeshKit.soft_box(hp, Vector3(0, 0.142, -0.148), Vector3(0.125, 0.028, 0.105), m_toast, 0.45, Vector3(-0.62, 0, 0), 16, 8)
		MeshKit.soft_box(hp, Vector3(0, 0.15, -0.158), Vector3(0.084, 0.02, 0.068), _m(cache, "toast_in", Color("#C5843C"), "fur"), 0.45, Vector3(-0.62, 0, 0), 14, 8)
		MeshKit.soft_box(hp, Vector3(0, 0.155, -0.164), Vector3(0.04, 0.016, 0.034), m_base, 0.45, Vector3(-0.62, 0, 0), 12, 6)
	# eye patch
	var ep := str(coat.get("eye_patch", ""))
	if ep != "":
		var epc := Color(str(coat.get("eye_patch_color", str(coat.get("stripe", "#5F6E84")))))
		var m_ep := _m(cache, "eyepatch", epc, "fur")
		var ex := -0.108 if ep == "right" else 0.108
		MeshKit.sphere(hp, Vector3(ex * hs, 0.05, -0.128), Vector3(0.098, 0.094, 0.084), m_ep, Vector3(0, 0, 0))
	# snow / pearl / grain head spots
	if str(coat.get("spots", "")) == "snow":
		_star_spot(hp, Vector3(-0.14, 0.15, -0.02), 0.042, _m(cache, "snow", Color("#B7D6F2"), "fur"))
	elif str(coat.get("spots", "")) == "pearl":
		var m_p := _m(cache, "pearl_body", _c(coat, "stripe", "#3B2748"), "eye")
		MeshKit.sphere(hp, Vector3(-0.17, 0.115, 0.06), Vector3(0.034, 0.03, 0.032), m_p)
		MeshKit.sphere(hp, Vector3(0.18, 0.06, 0.075), Vector3(0.028, 0.026, 0.028), m_p)

	# --- ears ---
	var ear_shape := str(coat.get("ears", "round"))
	var ear_size := float(coat.get("ear_size", 1.0))
	var ear_l := Node3D.new(); ear_l.name = "EarL"; ear_l.position = Vector3(-0.158 * hs, 0.145, 0.02); hp.add_child(ear_l)
	var ear_r := Node3D.new(); ear_r.name = "EarR"; ear_r.position = Vector3(0.158 * hs, 0.145, 0.02); hp.add_child(ear_r)
	ear_l.rotation = Vector3(0.08, 0.10, 0.25)
	ear_r.rotation = Vector3(0.08, -0.10, -0.25)
	parts["ear_l"] = ear_l
	parts["ear_r"] = ear_r
	_build_ear(ear_l, -1, coat, cache, ear_shape, ear_size, pat, cat_def)
	_build_ear(ear_r, 1, coat, cache, ear_shape, ear_size, pat, cat_def)

	# --- cheek fluff / tufts ---
	var fluff := float(coat.get("cheek_fluff", 0.4))
	if fluff > 0.26:
		# soft rounded plush cheek fluff lobes (no thorns): fuller for longhair cats
		var fl_col := cream.lerp(base, 0.36) if pat in ["tabby", "speckle", "bicolor", "tuxedo"] else cream.lerp(base, 0.24)
		var m_fl := _m(cache, "cheek_fluff_" + fl_col.to_html(), fl_col, "fur")
		var long_hair := fluff >= 0.85
		for side in [-1, 1]:
			MeshKit.sphere(hp, Vector3(0.242 * side * hs, -0.060, -0.022), Vector3(0.050 + 0.020 * fluff, 0.048 + 0.018 * fluff, 0.060 + 0.016 * fluff), m_fl, Vector3(0.0, 0.0, 0.22 * side), true, 22)
			if fluff >= 0.62:
				MeshKit.sphere(hp, Vector3(0.232 * side * hs, -0.108, -0.026), Vector3(0.044 + 0.016 * fluff, 0.042 + 0.014 * fluff, 0.052 + 0.012 * fluff), m_fl, Vector3(0.0, 0.0, 0.38 * side), true, 20)
			if long_hair:
				MeshKit.sphere(hp, Vector3(0.214 * side * hs, -0.028, -0.042), Vector3(0.052 + 0.016 * fluff, 0.050 + 0.015 * fluff, 0.062), m_fl, Vector3(0.0, 0.0, 0.10 * side), true, 20)

	# --- eyes ---
	if bool(coat.get("visor", false)):
		_build_visor(hp, coat, cache)
		parts["eye_l"] = null
		parts["eye_r"] = null
	else:
		var style := str(coat.get("eye_style", "round"))
		var eye_size := float(coat.get("eye_size", 1.0))
		var el := Node3D.new(); el.name = "EyeL"; el.position = Vector3(-0.105 * hs, 0.042, EYE_Z); hp.add_child(el)
		var er := Node3D.new(); er.name = "EyeR"; er.position = Vector3(0.105 * hs, 0.042, EYE_Z); hp.add_child(er)
		_build_eye(el, eye_col, style, eye_size, cache, parts)
		_build_eye(er, eye2_col, style, eye_size, cache, parts)
		parts["eye_l"] = el
		parts["eye_r"] = er
		# subtle brow ribbons conforming to the head ellipsoid (CatFur.ribbon_on_ellipsoid)
		var brow_col := cream.lerp(base, 0.42)
		var m_brow := _m(cache, "brow_" + brow_col.to_html(), brow_col, "cream")
		var brow_path := [Vector2(2.88, 0.585), Vector2(2.71, 0.645), Vector2(2.53, 0.662), Vector2(2.36, 0.628)]
		for side in [-1, 1]:
			var path2: Array = []
			for p2 in brow_path:
				path2.append(Vector2(p2.x * side, p2.y))
			CatFur.ribbon_on_ellipsoid(hp, Vector3.ZERO, Vector3(0.232 * hs, 0.198, 0.212), path2, 0.027, m_brow, 0.0034)
	# vent cheeks (Microwave Kitty)
	if bool(coat.get("vent_cheeks", false)):
		var m_vent := _m(cache, "vent", Color("#3B4050"), "metal")
		for side in [-1, 1]:
			for k in 3:
				MeshKit.soft_box(hp, Vector3(0.20 * side, -0.012 - k * 0.034, -0.072), Vector3(0.018, 0.013, 0.065), m_vent, 0.45, Vector3(0, 0.28 * side, 0.1 * side), 10, 4, false)

	# --- nose, mouth, whiskers ---
	_build_nose_mouth(hp, coat, cache, parts)
	# freckles
	if bool(coat.get("freckles", false)):
		var m_fr := _m(cache, "freckle", stripe.darkened(0.12), "fur")
		for side in [-1, 1]:
			for k in 3:
				MeshKit.sphere(hp, Vector3((0.108 + k * 0.022) * side, -0.018 - (k % 2) * 0.018, -0.185 + k * 0.014), Vector3(0.011, 0.009, 0.01), m_fr, Vector3.ZERO, false, 12)
	# fang
	if bool(coat.get("fang", false)):
		var m_fang := _m(cache, "fang", Color("#FFFDF8"), "cream")
		MeshKit.cone(hp, Vector3(0.034, -0.079, -0.238), 0.018, 0.002, 0.045, m_fang, Vector3(0.2, 0, 0.15), 10, false)

static func _build_ear(ear: Node3D, side: int, coat: Dictionary, cache: Dictionary, shape: String, size: float, pat: String, cat_def: Dictionary) -> void:
	var base := _c(coat, "base")
	var stripe := _c(coat, "stripe", "#5A2D1C")
	var inner := _c(coat, "inner_ear", "#F3B5A6")
	var col := base
	if pat == "points":
		col = stripe
	if pat == "retro":
		col = _c(coat, "stripe", "#4B5262")
	for patch in coat.get("patches", []):
		var part := str(patch.get("part", ""))
		if (part == "ear_l" and side < 0) or (part == "ear_r" and side > 0):
			col = Color(str(patch.get("color", "#D97A3F")))
	var m_ear := _m(cache, "ear_" + col.to_html(), col, "fur")
	var m_in := _m(cache, "ear_inner", inner, "cream")
	# soft rounded-triangle pillow ears with a thick plush rim and domed front/back
	var w := 0.200
	var h := 0.168
	var depth := 0.054
	var pointy := 0.0
	match shape:
		"upright":
			w = 0.158; h = 0.186; depth = 0.046; pointy = 0.28
		"tuft":
			w = 0.186; h = 0.162; depth = 0.052; pointy = 0.06
		"big_round":
			w = 0.240; h = 0.152; depth = 0.058; pointy = 0.0
		"angular":
			w = 0.158; h = 0.218; depth = 0.042; pointy = 0.86
		_:
			w = 0.200; h = 0.168; depth = 0.054; pointy = 0.0
	w *= size
	h *= size
	depth *= size
	var base_y := -0.040
	var outer_mi := MeshInstance3D.new()
	outer_mi.mesh = CatFur.ear_mesh(w, h, depth, 16, 26, pointy)
	outer_mi.material_override = m_ear
	ear.add_child(outer_mi)
	outer_mi.position = Vector3(0, base_y, 0)
	# inner ear: slightly smaller soft pad sitting proud on the front (-Z) face
	var inner_mi := MeshInstance3D.new()
	inner_mi.mesh = CatFur.ear_mesh(w * 0.620, h * 0.680, depth * 0.32, 12, 22, pointy * 0.5)
	inner_mi.material_override = m_in
	inner_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ear.add_child(inner_mi)
	inner_mi.position = Vector3(0, base_y + h * 0.028, -depth * 0.76)
	# ear-rim + inner-ear fluff: soft tapered cream wisps (longer on fluffy/longhair cats)
	var fluff := float(coat.get("cheek_fluff", 0.4))
	var m_fl := _m(cache, "ear_fluff", _c(coat, "cream", "#F9E8CE").lerp(inner, 0.35), "cream")
	var fl_len := (0.042 + 0.034 * clampf(fluff, 0.0, 1.0)) * size
	if shape in ["big_round", "tuft"]:
		fl_len *= 1.14
	for k in 2:
		var fl_mi := MeshInstance3D.new()
		fl_mi.mesh = CatFur.tuft_mesh(fl_len * (1.0 - 0.18 * k), 0.019 * size, 0.32, 8, 9)
		fl_mi.material_override = m_fl
		fl_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ear.add_child(fl_mi)
		fl_mi.position = Vector3((0.016 - 0.032 * k) * size, base_y + h * 0.115, -depth * 0.86)
		fl_mi.rotation = Vector3(-0.22 - 0.08 * k, 0.0, (0.32 - 0.56 * k) * side)
	# fluffy tip tuft for tufted / lynx-like ears (Citron, and longhair extras)
	if shape == "tuft":
		for k in 2:
			var tip_mi := MeshInstance3D.new()
			tip_mi.mesh = CatFur.tuft_mesh((0.052 - 0.014 * k) * size, 0.020 * size, 0.50, 8, 9)
			tip_mi.material_override = m_fl
			tip_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ear.add_child(tip_mi)
			tip_mi.position = Vector3((0.006 - 0.016 * k) * size, base_y + h * (0.965 - 0.2 * k), -0.004 * size)
			tip_mi.rotation = Vector3(-0.30 + 0.15 * k, 0.0, (0.16 - 0.46 * k) * side)
	if pat == "retro":
		var m_metal := _m(cache, "ear_metal", _c(coat, "cream", "#E8EDF2"), "metal")
		MeshKit.torus(ear, Vector3(0, 0.050 * size, 0.012), 0.058 * size, 0.074 * size, m_metal, Vector3(PI * 0.5, 0, 0), false)

static func _build_eye(eye: Node3D, iris_col: Color, style: String, eye_size: float, cache: Dictionary, _parts: Dictionary) -> void:
	var s := eye_size
	# --- natural, soulful eye: slightly smaller than the old googly orb, warm dark lid rim,
	# radial-gradient iris dome (amber/hazel/green/blue from coat), soft vertical pupil,
	# one big key catchlight + small secondary + tiny sparkle, subtle upper-lid arc. ---
	var lid_dark := iris_col.darkened(0.72).lerp(Color("#3B2417"), 0.62)
	var m_rim := _m(cache, "eye_rim_" + lid_dark.to_html(), lid_dark, "lid")
	var m_lid := _m(cache, "eye_lid_line", Color("#2B1810"), "lid")
	var m_iris := CatFur.make_iris_material(iris_col, style)
	# warm dark socket / lid rim (soft, not a black-ringed googly outline)
	MeshKit.sphere(eye, Vector3.ZERO, Vector3(0.0540 * s, 0.0608 * s, 0.0330 * s), m_rim, Vector3.ZERO, false, 28)
	# iris dome with radial gradient + vertical soft pupil
	var dome := MeshInstance3D.new()
	dome.mesh = CatFur.dome_mesh(32, 11)
	dome.material_override = m_iris
	eye.add_child(dome)
	dome.position = Vector3(0, -0.0005, -0.0065)
	dome.scale = Vector3(0.0496 * s, 0.0562 * s, 0.0412 * s)
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# glossy catchlights: large soft key above-right + small secondary + tiny sparkle
	var m_hi := MeshKit.mat(Color("#FFFFFF"), {"roughness": 0.16, "specular": 0.8, "emission": Color("#FFF8EA"), "emission_energy": 0.55, "unshaded": true})
	var m_hi2 := MeshKit.mat(Color("#FFF4DE"), {"roughness": 0.25, "unshaded": true, "emission": Color("#FFEFD4"), "emission_energy": 0.35})
	MeshKit.sphere(eye, Vector3(0.0155 * s, 0.0210 * s, -0.0450 * s), Vector3(0.0086 * s, 0.0098 * s, 0.0032 * s), m_hi, Vector3(0, 0, -0.35), false, 16)
	MeshKit.sphere(eye, Vector3(-0.0165 * s, -0.0180 * s, -0.0446 * s), Vector3(0.0044 * s, 0.0048 * s, 0.0024 * s), m_hi2, Vector3.ZERO, false, 12)
	MeshKit.sphere(eye, Vector3(0.0055 * s, -0.0270 * s, -0.0452 * s), Vector3(0.0022 * s, 0.0022 * s, 0.0014 * s), m_hi2, Vector3.ZERO, false, 10)
	# subtle upper-lid arc along the top front of the rim (gentle, soulful expression)
	var lid_pts: Array = []
	for k in 9:
		var phi := lerpf(-0.98, 0.98, float(k) / 8.0)
		var lx := 0.0495 * sin(phi)
		var ly := 0.0230 + 0.0320 * cos(phi) + 0.0050 * (lx / 0.0495)
		var q := 1.0 - pow(lx / 0.0562, 2.0) - pow(ly / 0.0642, 2.0)
		var lz := -0.0340 * sqrt(maxf(0.04, q)) - 0.0044
		lid_pts.append(Vector3(lx * s, ly * s, lz * s))
	var lid_mi := MeshInstance3D.new()
	lid_mi.mesh = CatFur.curve_tube_mesh(lid_pts, 0.0026 * s, 0.0017 * s, 6)
	lid_mi.material_override = m_lid
	lid_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	eye.add_child(lid_mi)
	# tiny outer-corner lash flick
	var lash_pts := [Vector3(0.051 * s, 0.030 * s, -0.024 * s), Vector3(0.059 * s, 0.039 * s, -0.020 * s), Vector3(0.066 * s, 0.047 * s, -0.014 * s)]
	var lash_mi := MeshInstance3D.new()
	lash_mi.mesh = CatFur.curve_tube_mesh(lash_pts, 0.0019 * s, 0.0005 * s, 5)
	lash_mi.material_override = m_lid
	lash_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	eye.add_child(lash_mi)
	if style == "sleepy":
		eye.scale = Vector3(1.0, 0.74, 1.0)
	elif style == "wide":
		eye.scale = Vector3(1.04, 1.06, 1.0)

static func _build_visor(hp: Node3D, coat: Dictionary, cache: Dictionary) -> void:
	var m_screen := _m(cache, "visor_screen", Color("#2B2E3A"), "metal")
	var m_mint := _m(cache, "visor_mint", Color("#8BF0D0"), "glow", {"energy": 2.4})
	MeshKit.soft_box(hp, Vector3(0, 0.042, -0.176), Vector3(0.34, 0.155, 0.11), m_screen, 0.42, Vector3.ZERO, 24, 12)
	# glowing mint display eyes (rounded bars)
	for side in [-1, 1]:
		MeshKit.soft_box(hp, Vector3(0.083 * side, 0.052, -0.234), Vector3(0.092, 0.05, 0.022), m_mint, 0.55, Vector3(0, 0, 0.08 * side), 14, 6, false)
		MeshKit.soft_box(hp, Vector3(0.083 * side, 0.022, -0.234), Vector3(0.064, 0.016, 0.018), m_mint, 0.55, Vector3.ZERO, 12, 4, false)
	MeshKit.soft_box(hp, Vector3(0, -0.012, -0.232), Vector3(0.07, 0.018, 0.02), m_mint, 0.55, Vector3.ZERO, 12, 4, false)
	# little antenna bulb on head
	MeshKit.cylinder(hp, Vector3(0.10, 0.225, 0.0), 0.008, 0.075, _m(cache, "visor_metal", Color("#8E98A6"), "metal"), Vector3(0, 0, -0.25), 0.008, 10)
	MeshKit.sphere(hp, Vector3(0.118, 0.265, 0.0), Vector3(0.027, 0.027, 0.027), _m(cache, "visor_bulb", Color("#8BF0D0"), "glow", {"energy": 2.6}), Vector3.ZERO, false)

static func _build_nose_mouth(hp: Node3D, coat: Dictionary, cache: Dictionary, parts: Dictionary) -> void:
	var nose := _c(coat, "nose", "#EA8D8C")
	var m_nose := _m(cache, "nose", nose, "nose")
	var m_dark := _m(cache, "mouth", Color("#3A211B"), "lid")
	var pat := str(coat.get("pattern", "tabby"))
	# nose: small rounded soft-triangle (three blended pads) with a tiny highlight
	MeshKit.sphere(hp, Vector3(0, 0.0065, -0.2485), Vector3(0.0250, 0.0180, 0.0180), m_nose, Vector3.ZERO, true, 24)
	MeshKit.sphere(hp, Vector3(-0.0130, 0.0020, -0.2470), Vector3(0.0145, 0.0125, 0.0145), m_nose, Vector3.ZERO, true, 20)
	MeshKit.sphere(hp, Vector3(0.0130, 0.0020, -0.2470), Vector3(0.0145, 0.0125, 0.0145), m_nose, Vector3.ZERO, true, 20)
	MeshKit.sphere(hp, Vector3(0, -0.0060, -0.2525), Vector3(0.0100, 0.0090, 0.0100), m_nose, Vector3.ZERO, true, 18)
	MeshKit.sphere(hp, Vector3(-0.0060, 0.0120, -0.2645), Vector3(0.0060, 0.0040, 0.0030), _m(cache, "nose_hi", Color("#FFE3DA"), "cream"), Vector3.ZERO, false, 12)
	# closed mouth: gentle W with a short philtrum from the nose
	var mc := Node3D.new(); mc.name = "MouthClosed"; hp.add_child(mc)
	var phil := [Vector3(0, -0.0150, -0.2515), Vector3(0, -0.0210, -0.2505), Vector3(0, -0.0270, -0.2500)]
	var phil_mi := MeshInstance3D.new()
	phil_mi.mesh = CatFur.curve_tube_mesh(phil, 0.0028, 0.0022, 5)
	phil_mi.material_override = m_dark
	phil_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mc.add_child(phil_mi)
	for side in [-1, 1]:
		var wpts := [Vector3(0.0, -0.0265, -0.2500), Vector3(0.011 * side, -0.0320, -0.2492), Vector3(0.023 * side, -0.0328, -0.2462), Vector3(0.033 * side, -0.0275, -0.2425), Vector3(0.039 * side, -0.0220, -0.2385)]
		var wmi := MeshInstance3D.new()
		wmi.mesh = CatFur.curve_tube_mesh(wpts, 0.0031, 0.0013, 5)
		wmi.material_override = m_dark
		wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mc.add_child(wmi)
	parts["mouth_closed"] = mc
	# open mouth for meow / cheer
	var mo := Node3D.new(); mo.name = "MouthOpen"; mo.position = Vector3(0, -0.033, -0.247); hp.add_child(mo)
	var m_inner := _m(cache, "mouth_in", Color("#7A3238"), "fur")
	var m_tongue := _m(cache, "tongue", Color("#F08C9C"), "nose")
	MeshKit.sphere(mo, Vector3.ZERO, Vector3(0.031, 0.032, 0.017), m_inner, Vector3.ZERO, false)
	MeshKit.sphere(mo, Vector3(0, -0.013, -0.008), Vector3(0.021, 0.015, 0.012), m_tongue, Vector3.ZERO, false)
	mo.visible = false
	parts["mouth_open"] = mo
	# delicate whiskers: thin, long, tapered, curved tubes springing from the whisker pads
	var m_wh := MeshKit.mat(Color("#FFF8EC"), {"roughness": 0.40, "specular": 0.45, "rim": 0.3})
	for side in [-1, 1]:
		for k in 3:
			var ry := -0.027 - 0.019 * k
			var wpts2 := [
				Vector3(0.100 * side, ry, -0.1875),
				Vector3(0.150 * side, ry + 0.006, -0.2090),
				Vector3(0.215 * side, ry + 0.013 - 0.008 * k, -0.2060),
				Vector3(0.278 * side, ry + 0.014 - 0.022 * k, -0.1850),
				Vector3(0.328 * side, ry + 0.008 - 0.038 * k, -0.1520),
			]
			var wmi2 := MeshInstance3D.new()
			wmi2.mesh = CatFur.curve_tube_mesh(wpts2, 0.00175 - 0.00010 * k, 0.00050, 6)
			wmi2.material_override = m_wh
			wmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			hp.add_child(wmi2)
		# whisker-pad freckle dots (tiny, soft) for a hand-finished muzzle
		if pat not in ["retro"] and not bool(coat.get("visor", false)):
			var m_dot := _m(cache, "whisker_dot", _c(coat, "stripe", "#5A2D1C").lerp(_c(coat, "nose", "#EA8D8C"), 0.35), "lid")
			for k in 3:
				MeshKit.sphere(hp, Vector3((0.078 + 0.017 * k) * side, -0.038 - (k % 2) * 0.012, -0.2115 + k * 0.0065), Vector3(0.0038, 0.0033, 0.0031), m_dot, Vector3.ZERO, false, 12)

static func _star_spot(parent: Node3D, pos: Vector3, size: float, material: Material) -> void:
	# tiny six-point snowflake spot, shallow
	MeshKit.star_crack(parent, pos, size, material, Vector3.ZERO, 3, 7)

# ---------------------------------------------------------------------------
# Antagonist details: angular big-eared Boiler Cat with furnace gloves,
# brass goggles, red scarf, ember chest grate. Clearly not a chibi clone.
# ---------------------------------------------------------------------------

static func _add_boiler_details(rig: CatRig, bp: Node3D, hp: Node3D, cache: Dictionary) -> void:
	rig.visual.scale = Vector3(1.08, 1.08, 1.08)
	var m_red := _m(cache, "scarf", Color("#C83232"), "cloth")
	var m_red_d := _m(cache, "scarf_dark", Color("#9C2429"), "cloth")
	# red scarf around the neck (body pivot local: world y 0.50 -> local 0.30)
	MeshKit.torus(bp, Vector3(0, 0.305, -0.015), 0.155, 0.255, m_red, Vector3.ZERO)
	MeshKit.soft_box(bp, Vector3(0.13, 0.255, 0.19), Vector3(0.13, 0.22, 0.065), m_red, 0.45, Vector3(0.35, 0, -0.28), 16, 8)
	MeshKit.soft_box(bp, Vector3(0.17, 0.135, 0.22), Vector3(0.115, 0.17, 0.058), m_red_d, 0.45, Vector3(0.45, 0, -0.35), 16, 8)
	# furnace chest grate with ember bars
	var m_iron := _m(cache, "iron", Color("#34323D"), "metal")
	var m_brass := _m(cache, "brass", Color("#D99A4A"), "metal")
	var m_ember := _m(cache, "ember", Color("#FF8A3A"), "glow", {"energy": 2.2})
	MeshKit.soft_box(bp, Vector3(0, 0.155, -0.185), Vector3(0.23, 0.20, 0.09), m_iron, 0.4, Vector3.ZERO, 20, 10)
	for k in 3:
		MeshKit.soft_box(bp, Vector3(0, 0.205 - k * 0.052, -0.232), Vector3(0.16, 0.022, 0.025), m_ember, 0.5, Vector3.ZERO, 12, 4, false)
	for sx in [-1, 1]:
		for sy in [-1, 1]:
			MeshKit.sphere(bp, Vector3(0.092 * sx, 0.155 + 0.082 * sy, -0.23), Vector3(0.014, 0.014, 0.012), m_brass, Vector3.ZERO, false, 10)
	# heavy furnace gloves on both arms
	for arm_name in ["arm_l", "arm_r"]:
		var arm: Node3D = rig.get_node_or_null("Visual/BodyPivot/" + ("ArmL" if arm_name == "arm_l" else "ArmR"))
		if arm:
			var m_glove := _m(cache, "glove", Color("#2E2C36"), "metal")
			MeshKit.soft_box(arm, Vector3(0, -0.155, -0.025), Vector3(0.17, 0.145, 0.17), m_glove, 0.42, Vector3.ZERO, 18, 10)
			MeshKit.torus(arm, Vector3(0, -0.095, -0.015), 0.06, 0.08, m_brass, Vector3.ZERO)
	# brass goggles on forehead
	var strap := _m(cache, "goggle_strap", Color("#3A2A24"), "cloth")
	MeshKit.torus(hp, Vector3(0, 0.12, 0.01), 0.222, 0.245, strap, Vector3(0.28, 0, 0))
	for side in [-1, 1]:
		MeshKit.torus(hp, Vector3(0.092 * side, 0.158, -0.155), 0.048, 0.072, m_brass, Vector3(-0.35, 0.18 * side, 0), 20)
		MeshKit.sphere(hp, Vector3(0.092 * side, 0.158, -0.162), Vector3(0.052, 0.052, 0.025), _m(cache, "goggle_lens", Color("#2B3340"), "eye"), Vector3(-0.35, 0.18 * side, 0))
		MeshKit.sphere(hp, Vector3(0.074 * side, 0.176, -0.19), Vector3(0.012, 0.012, 0.008), _m(cache, "goggle_glint", Color("#FFE6B0"), "glow", {"energy": 1.8}), Vector3.ZERO, false, 10)
	# extra ember brow ridge
	for side in [-1, 1]:
		MeshKit.soft_box(hp, Vector3(0.105 * side, 0.118, -0.178), Vector3(0.12, 0.028, 0.045), _m(cache, "brow_iron", Color("#2E2C36"), "metal"), 0.45, Vector3(-0.3, 0, 0.28 * side), 12, 6)
