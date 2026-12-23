extends Node
## Bakes legacy kitten UV-space region maps (model-space rest position, rest normal, dominant
## bone id) so tools/gen_cat_skins.py can paint pattern masks (tuxedo bib/socks, points mask,
## calico patches, speckles, retina) directly on the 2D atlas with 3D knowledge. Headless only.

const SIZE := 1024
const OUT_DIR := "res://redo-state/cats2/"

func _ready() -> void:
	await get_tree().process_frame
	var ps := load(KittenBody.GLB_PATH) as PackedScene
	var inst := ps.instantiate() as Node3D
	add_child(inst)
	var sk := inst.find_child("Skeleton3D", true, false) as Skeleton3D
	var mi := inst.find_child("KittenBody", true, false) as MeshInstance3D
	var arrays := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var nv := verts.size()
	var per := int(bones.size() / maxi(1, nv))
	if per <= 0:
		per = 4
	# dominant bone per vertex
	var dom := PackedInt32Array()
	dom.resize(nv)
	for vi in nv:
		var best := -1
		var bw := -1.0
		for k in per:
			var w := float(weights[vi * per + k])
			if w > bw:
				bw = w
				best = int(bones[vi * per + k])
		dom[vi] = best
	var wp := SIZE
	var hp := SIZE
	var pos_buf := PackedByteArray()
	var nrm_buf := PackedByteArray()
	var bone_buf := PackedByteArray()
	var cov_buf := PackedByteArray()
	pos_buf.resize(wp * hp * 4)
	nrm_buf.resize(wp * hp * 4)
	bone_buf.resize(wp * hp * 4)
	cov_buf.resize(wp * hp * 4)
	# encode position in model local: x [-0.25,0.25] -> 0..1, y [0,0.7] -> 0..1, z [-0.3,0.3] -> 0..1
	var ntri := idx.size() / 3
	for ti in ntri:
		var i0 := idx[ti * 3]
		var i1 := idx[ti * 3 + 1]
		var i2 := idx[ti * 3 + 2]
		var a := Vector2(uvs[i0].x * float(wp), uvs[i0].y * float(hp))
		var b := Vector2(uvs[i1].x * float(wp), uvs[i1].y * float(hp))
		var c := Vector2(uvs[i2].x * float(wp), uvs[i2].y * float(hp))
		var minx := maxi(0, int(floor(minf(a.x, minf(b.x, c.x)))))
		var maxx := mini(wp - 1, int(ceil(maxf(a.x, maxf(b.x, c.x)))))
		var miny := maxi(0, int(floor(minf(a.y, minf(b.y, c.y)))))
		var maxy := mini(hp - 1, int(ceil(maxf(a.y, maxf(b.y, c.y)))))
		if maxx < minx or maxy < miny:
			continue
		var den := (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
		if absf(den) < 1e-9:
			continue
		var inv := 1.0 / den
		for py in range(miny, maxy + 1):
			for px in range(minx, maxx + 1):
				var p := Vector2(float(px) + 0.5, float(py) + 0.5)
				var w0 := ((b.y - c.y) * (p.x - c.x) + (c.x - b.x) * (p.y - c.y)) * inv
				var w1 := ((c.y - a.y) * (p.x - c.x) + (a.x - c.x) * (p.y - c.y)) * inv
				var w2 := 1.0 - w0 - w1
				if w0 < -0.001 or w1 < -0.001 or w2 < -0.001:
					continue
				w0 = maxf(w0, 0.0); w1 = maxf(w1, 0.0); w2 = maxf(w2, 0.0)
				var s := w0 + w1 + w2
				if s <= 0.0:
					continue
				w0 /= s; w1 /= s; w2 /= s
				var pos := verts[i0] * w0 + verts[i1] * w1 + verts[i2] * w2
				var nrm := (norms[i0] * w0 + norms[i1] * w1 + norms[i2] * w2).normalized()
				# dominant bone by interpolated weight (unless all three agree)
				var dv := [dom[i0], dom[i1], dom[i2]]
				var dw := [w0, w1, w2]
				var bv: int = dv[0]
				if dv[0] == dv[1] and dv[1] == dv[2]:
					bv = dv[0]
				else:
					# per-bone summed barycentric weight over the 3 corners
					var acc: Dictionary = {}
					for k in 3:
						acc[dv[k]] = float(acc.get(dv[k], 0.0)) + float(dw[k])
					var bestw := -1.0
					for bkey in acc.keys():
						if float(acc[bkey]) > bestw:
							bestw = float(acc[bkey])
							bv = int(bkey)
				var off := (py * wp + px) * 4
				var ex := clampf((pos.x + 0.25) / 0.50, 0.0, 1.0)
				var ey := clampf(pos.y / 0.70, 0.0, 1.0)
				var ez := clampf((pos.z + 0.30) / 0.60, 0.0, 1.0)
				pos_buf[off] = int(ex * 255.0 + 0.5)
				pos_buf[off + 1] = int(ey * 255.0 + 0.5)
				pos_buf[off + 2] = int(ez * 255.0 + 0.5)
				pos_buf[off + 3] = 255
				var nx := clampf(nrm.x * 0.5 + 0.5, 0.0, 1.0)
				var ny := clampf(nrm.y * 0.5 + 0.5, 0.0, 1.0)
				var nz := clampf(nrm.z * 0.5 + 0.5, 0.0, 1.0)
				nrm_buf[off] = int(nx * 255.0 + 0.5)
				nrm_buf[off + 1] = int(ny * 255.0 + 0.5)
				nrm_buf[off + 2] = int(nz * 255.0 + 0.5)
				nrm_buf[off + 3] = 255
				bone_buf[off] = int(bv) * 25
				bone_buf[off + 1] = 0
				bone_buf[off + 2] = 0
				bone_buf[off + 3] = 255
				cov_buf[off] = 255
				cov_buf[off + 1] = 255
				cov_buf[off + 2] = 255
				cov_buf[off + 3] = 255
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var pim := Image.create_from_data(wp, hp, false, Image.FORMAT_RGBA8, pos_buf)
	pim.save_png(ProjectSettings.globalize_path(OUT_DIR).path_join("uv_pos.png"))
	var nim := Image.create_from_data(wp, hp, false, Image.FORMAT_RGBA8, nrm_buf)
	nim.save_png(ProjectSettings.globalize_path(OUT_DIR).path_join("uv_nrm.png"))
	var bim := Image.create_from_data(wp, hp, false, Image.FORMAT_RGBA8, bone_buf)
	bim.save_png(ProjectSettings.globalize_path(OUT_DIR).path_join("uv_bone.png"))
	var cim := Image.create_from_data(wp, hp, false, Image.FORMAT_RGBA8, cov_buf)
	cim.save_png(ProjectSettings.globalize_path(OUT_DIR).path_join("uv_cov.png"))
	print("UVBAKE_DONE triangles=", ntri, " bones=", sk.get_bone_count())
	get_tree().quit(0)
