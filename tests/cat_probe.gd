extends Node
## Diagnostic probe for the shared legacy cat mesh: skeleton rest/global, weight-region
## bounds, height slices and UV coverage. Headless only; used to author per-cat morphs,
## procedural add-ons and cosmetic anchors. Not part of the product loop.

func _ready() -> void:
	await get_tree().process_frame
	var ps := load(KittenBody.GLB_PATH) as PackedScene
	var inst := ps.instantiate() as Node3D
	add_child(inst)
	var sk := inst.find_child("Skeleton3D", true, false) as Skeleton3D
	var mi := inst.find_child("KittenBody", true, false) as MeshInstance3D
	print("MESH aabb=", mi.get_aabb(), " surfaces=", mi.mesh.get_surface_count(), " mesh_class=", mi.mesh.get_class())
	# skeleton rest local + global
	var glob: Array = []
	for i in sk.get_bone_count():
		var r := sk.get_bone_rest(i)
		glob.append(r)
	print("BONES ", sk.get_bone_count())
	for i in sk.get_bone_count():
		var rest := sk.get_bone_rest(i)
		print("BONE ", i, " ", sk.get_bone_name(i), " parent=", sk.get_bone_parent(i),
			" rest.origin=", rest.origin, " rest.basis=", rest.basis, " local_gl=", rest)
	# compute global rest by accumulating
	for i in sk.get_bone_count():
		var p := sk.get_bone_parent(i)
		var g: Transform3D = sk.get_bone_rest(i)
		if p >= 0:
			g = (sk.get_bone_rest(p) as Transform3D) * g
		print("BONE_GLOBAL ", sk.get_bone_name(i), " origin=", g.origin, " scale=", g.basis.get_scale(), " rot_euler=", g.basis.get_euler())
	# mesh arrays
	var arrays := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
	print("ARRAYS verts=", verts.size(), " uvs=", uvs.size(), " idx=", idx.size(), " bones=", bones.size(), " weights=", weights.size())
	# UV bounds
	var ulo := Vector2(9, 9); var uhi := Vector2(-9, -9)
	for uv in uvs:
		ulo = Vector2(minf(ulo.x, uv.x), minf(ulo.y, uv.y))
		uhi = Vector2(maxf(uhi.x, uv.x), maxf(uhi.y, uv.y))
	print("UV_BOUNDS ", ulo, " ", uhi)
	# weight dominant bone bboxes
	var nb := sk.get_bone_count()
	var lo: Array = []; var hi: Array = []; var cnt: Array = []; var means: Array = []
	for i in nb:
		lo.append(Vector3(9, 9, 9)); hi.append(Vector3(-9, -9, -9)); cnt.append(0); means.append(Vector3.ZERO)
	var per_bone_set: Array = []
	for i in nb:
		per_bone_set.append({})
	if bones.size() > 0:
		var per: int = int(bones.size() / verts.size())
		if per <= 0:
			per = 4
		for vi in verts.size():
			var best := -1; var bestw := -1.0
			for k in per:
				var b := int(bones[vi * per + k])
				var w := float(weights[vi * per + k])
				if w > bestw:
					bestw = w; best = b
			if best >= 0:
				cnt[best] += 1
				lo[best] = Vector3(minf(lo[best].x, verts[vi].x), minf(lo[best].y, verts[vi].y), minf(lo[best].z, verts[vi].z))
				hi[best] = Vector3(maxf(hi[best].x, verts[vi].x), maxf(hi[best].y, verts[vi].y), maxf(hi[best].z, verts[vi].z))
				means[best] += verts[vi]
	for i in nb:
		if cnt[i] > 0:
			print("REGION ", sk.get_bone_name(i), " n=", cnt[i], " lo=", lo[i], " hi=", hi[i], " mean=", (means[i] as Vector3) / float(cnt[i]))
	# height slices: x/z extents + dominant bone
	for s in 28:
		var y0 := 0.70 * float(s) / 28.0
		var y1 := 0.70 * float(s + 1) / 28.0
		var slo := Vector3(9, 0, 9); var shi := Vector3(-9, 0, -9); var n := 0
		for v in verts:
			if v.y >= y0 and v.y < y1:
				n += 1
				slo.x = minf(slo.x, v.x); slo.z = minf(slo.z, v.z)
				shi.x = maxf(shi.x, v.x); shi.z = maxf(shi.z, v.z)
		if n > 0:
			print("SLICE y=%.3f..%.3f n=%d x=[%.3f,%.3f] z=[%.3f,%.3f]" % [y0, y1, n, slo.x, shi.x, slo.z, shi.z])
	# rest pose globals after reset
	sk.reset_bone_poses()
	for i in nb:
		var gp := sk.get_bone_global_pose(i)
		print("POSE_GLOBAL ", sk.get_bone_name(i), " origin=", gp.origin, " scale=", gp.basis.get_scale(), " euler=", gp.basis.get_euler())
	# animation tracks: list which bones pos/rot/scl animated per clip (first clip)
	var ap := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for cn in ["idle", "wave", "run", "sit", "cheer", "crouch"]:
		var an := ap.get_animation(cn)
		var desc := []
		for ti in an.get_track_count():
			desc.append(str(an.track_get_path(ti)).get_slice(":", 1) + ":" + str(an.track_get_type(ti)))
		print("CLIP_TRACKS ", cn, " len=", an.length, " ", desc)
	get_tree().quit(0)
