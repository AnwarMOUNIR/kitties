extends Node
## Legacy-body integration smoke (owner direction 2026-12-16; playtest-2 + playtest-3 passes).
## Proves: every cat (including Boiler Cat) builds on the shared kitten rig with a per-cat
## pattern-aware 2D skin; every emote/locomotion clip maps to a clip; Scuba plays cleanly;
## the six wardrobe anchors follow the skeleton; no cat carries an add-on tail (third pass
## removed the custom tails so every cat has the single shared tail); and the cast is not a
## set of recolours — per-cat morphs, ruffs, cheek fluff, ear extras/visor and silhouette
## metrics differ across the 12 playable cats + companion + Boiler Cat.

const LEGACY_IDS := ["tigrou", "mochi", "flocon", "button", "citron", "ombre", "miette",
	"pistache", "msemen-kitty", "couscous-cat", "microwave-kitty", "boba-cat", "companion", "boiler-cat"]

func _ready() -> void:
	await get_tree().process_frame
	var ok := 0
	var fail := 0
	var legacy_count := 0
	var geos: Dictionary = {}
	for c in Catalog.CATS:
		var id := str(c["id"])
		var rig := CatBuilder.build(c, {"preview": false})
		if rig == null:
			fail += 1
			print("LEGACY_SMOKE_FAIL build_null ", id)
			continue
		add_child(rig)
		rig.set_process(false)
		var meshes := rig.find_children("*", "MeshInstance3D", true, false).size()
		var problems: Array = []
		for slot in ["head", "eyes", "body", "back", "paws_l", "paws_r"]:
			if not rig.cosmetic_slots.has(slot) or rig.cosmetic_slots[slot] == null:
				problems.append("slot_" + slot)
		for part in ["body_pivot", "head_pivot", "tail_pivot", "arm_l", "arm_r", "leg_l", "leg_r", "ear_l", "ear_r", "mouth_closed", "mouth_open"]:
			if rig.get(part) == null and not (part.begins_with("mouth_") and id == "microwave-kitty"):
				problems.append("part_" + part)
		var is_legacy := rig.legacy_body != null
		legacy_count += 1
		if not is_legacy:
			problems.append("not_legacy")
		else:
			var kb := rig.legacy_body as KittenBody
			if not kb.using_skin:
				problems.append("no_skin")
			if kb.mesh_instance == null or kb.skeleton == null:
				problems.append("missing_glb_nodes")
			if not kb.has_clip("wave") or not kb.has_clip("idle") or not kb.has_clip("run"):
				problems.append("missing_clips")
			if absf(kb.mesh_instance.get_aabb().size.y * KittenBody.SCALE - 0.82) > 0.02:
				problems.append("height_" + str(kb.mesh_instance.get_aabb().size.y * KittenBody.SCALE))
			# ---- wardrobe anchors follow the legacy skeleton itself ----
			for slot in ["head", "eyes", "body", "back", "paws_l", "paws_r"]:
				var sn: Node3D = rig.cosmetic_slots[slot]
				if sn.get_parent() != kb.model:
					problems.append("slot_parent_" + slot)
				if str(sn.get_meta("anchor_kind", "")) != "legacy_bone":
					problems.append("slot_kind_" + slot)
			# ---- per-cat morph + add-on parts actually exist ----
			var addons := _geometry_metrics(rig, kb, c)
			geos[id] = addons
			# Third pass: custom add-on tails removed — single shared body tail only.
			if int(addons["tail_meshes"]) != 0 or int(addons["tail_verts"]) != 0:
				problems.append("unexpected_tail_addon_%d" % int(addons["tail_verts"]))
			var has_ruff_trait := bool((c.get("coat", {}) as Dictionary).get("ruff", false))
			if has_ruff_trait and int(addons["ruff_meshes"]) == 0:
				problems.append("missing_ruff")
			if not has_ruff_trait and int(addons["ruff_meshes"]) != 0:
				problems.append("unexpected_ruff")
			if float(addons["head_scale_applied"]) < 0.9 or float(addons["head_scale_applied"]) > 1.25:
				problems.append("head_morph_range_" + str(addons["head_scale_applied"]))
			# ---- every CatRig emote must map to a clip (incl. scuba) ----
			for e in rig.EMOTE_DURATIONS.keys():
				if not kb.has_clip(str(e)):
					problems.append("unmapped_" + str(e))
			# ---- scuba: accepted, posed, loop kept, anchors track bones ----
			var slot_idle: Transform3D = (rig.cosmetic_slots["head"] as Node3D).transform
			if not rig.play_emote("scuba", true):
				problems.append("scuba_rejected")
			if not kb._clips.has("scuba") or float(kb._clip_len.get("scuba", 0.0)) < 2.0:
				problems.append("scuba_clip_missing_in_glb")
			rig.set_process(true)
			for k in 10:
				rig._process(0.08)
			if kb.cur_clip != "scuba":
				problems.append("scuba_clip_" + kb.cur_clip)
			if rig.current_emote() != "scuba":
				problems.append("scuba_emote_not_running")
			var slot_scuba: Transform3D = (rig.cosmetic_slots["head"] as Node3D).transform
			if slot_scuba.origin.distance_to(slot_idle.origin) < 0.004:
				problems.append("head_anchor_static_in_scuba")
			var slot_body_scuba: Transform3D = (rig.cosmetic_slots["body"] as Node3D).transform
			if slot_body_scuba.origin.distance_to(kb._rest_global[int(kb._bones["Spine"])].origin) < 0.001 and absf(kb.skeleton.get_bone_pose_position(int(kb._bones["Root"])).y - float(kb._rest_pos[int(kb._bones["Root"])].y)) < 0.0005:
				problems.append("scuba_no_body_motion")
			rig.cancel_emote()
			rig.set_process(false)
			kb.set_pose("idle", 0.0)
		# ---- animation burst: emotes, signature, meow, locomotion, jump/land/crouch ----
		rig.set_process(true)
		for eid in rig.EMOTE_DURATIONS.keys():
			if not rig.play_emote(str(eid), false):
				problems.append("emote_reject_" + str(eid))
			for k in 8:
				rig._process(0.05)
		rig.play_signature()
		for k in 8:
			rig._process(0.05)
		rig.play_meow()
		for k in 12:
			rig._process(0.05)
		rig.set_motion(4.2, true, 0.0, false)
		for k in 14:
			rig._process(0.05)
		rig.set_motion(0.0, false, 5.0, false)
		rig.jump()
		for k in 8:
			rig._process(0.05)
		rig.land(1.0)
		for k in 8:
			rig._process(0.05)
		rig.set_motion(0.0, true, 0.0, true)
		for k in 8:
			rig._process(0.05)
		rig.clear_emote()
		rig.set_motion(0.0, true, 0.0, false)
		for k in 4:
			rig._process(0.05)
		if is_legacy:
			var kb2 := rig.legacy_body as KittenBody
			if kb2.cur_clip == "":
				problems.append("no_clip_state")
		if problems.is_empty():
			ok += 1
			print("LEGACY_SMOKE_PASS ", id, " legacy=", is_legacy, " meshes=", meshes, " skin=", (rig.legacy_body as KittenBody).skin_path if is_legacy else "procedural")
		else:
			fail += 1
			print("LEGACY_SMOKE_FAIL ", id, " problems=", problems)
		remove_child(rig)
		rig.free()
	# ---- cast-level distinctness assertions ------------------------------------------
	var distinct_fail := _check_distinctness(geos)
	print("LEGACY_SMOKE_GEO ", JSON.stringify(geos))
	if distinct_fail.is_empty():
		print("LEGACY_SMOKE_DISTINCT PASS cats=", geos.size())
	else:
		for f in distinct_fail:
			print("LEGACY_SMOKE_DISTINCT_FAIL ", f)
		fail += 1
	print("LEGACY_SMOKE_SUMMARY ok=", ok, " failed=", fail, " legacy=", legacy_count, " geo=", geos.size())
	get_tree().quit(0 if fail == 0 else 1)

## Collect rest-pose geometry metrics (rig-local, visible add-ons + morph values).
func _geometry_metrics(rig: CatRig, kb: KittenBody, c: Dictionary) -> Dictionary:
	var coat: Dictionary = c.get("coat", {})
	var head_bone := int(kb._bones["Head"])
	var spine_bone := int(kb._bones["Spine"])
	var hs := kb.skeleton.get_bone_pose_scale(head_bone)
	var ss := kb.skeleton.get_bone_pose_scale(spine_bone)
	# add-on meshes = everything under the three part anchors
	var head_box := _anchor_mesh_box(kb.anchors["head_extra"], rig)
	var ruff_box := _anchor_mesh_box(kb.anchors["spine_extra"], rig)
	var tail_n := _count_meshes(kb.anchors["tail"])
	var head_n := _count_meshes(kb.anchors["head_extra"])
	var ruff_n := _count_meshes(kb.anchors["spine_extra"])
	var tail_verts := _count_verts(kb.anchors["tail"])
	return {
		"tail_type": str(coat.get("tail_type", "")),
		"pattern": str(coat.get("pattern", "")),
		"head_w": snappedf((hs.x * float(kb.morph.get("root", 1.0)) + ss.x * float(kb.morph.get("root", 1.0))) * 0.5, 0.001),
		"head_scale_applied": snappedf(hs.x / maxf(0.001, float(kb.morph.get("head_shape_mean", 1.0)) * float(c.get("head_scale", 1.0))), 0.001),
		"torso_w": snappedf(ss.x, 0.001),
		"torso_d": snappedf(ss.z, 0.001),
		"overall": snappedf(float(kb.morph.get("root", 1.0)), 0.001),
		"head_extra_dx": snappedf(head_box.size.x, 0.001),
		"ruff_dx": snappedf(ruff_box.size.x, 0.001),
		"ruff_meshes": ruff_n,
		"head_meshes": head_n,
		"tail_meshes": tail_n,
		"tail_verts": tail_verts,
	}

func _count_meshes(node: Node) -> int:
	var n := 0
	for ch in node.get_children():
		if ch is MeshInstance3D:
			n += 1
		n += _count_meshes(ch)
	return n

func _count_verts(node: Node) -> int:
	var n := 0
	for ch in node.get_children():
		if ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			if mi.mesh != null:
				for s in mi.mesh.get_surface_count():
					var arr := mi.mesh.surface_get_arrays(s)
					if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] is PackedVector3Array:
						n += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		n += _count_verts(ch)
	return n

func _to_ancestor(node: Node3D, ancestor: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != ancestor:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t

## Bounding box (rig-local) of all meshes under an anchor. Empty AABB at origin when none.
func _anchor_mesh_box(anchor: Node3D, rig: Node3D) -> AABB:
	var has := false
	var lo := Vector3(9999, 9999, 9999)
	var hi := Vector3(-9999, -9999, -9999)
	for ch in anchor.get_children():
		if ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			if mi.mesh == null:
				continue
			var xf := _to_ancestor(mi, rig)
			for s in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(s)
				if arr.size() <= Mesh.ARRAY_VERTEX or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
					continue
				for v in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array):
					var p := xf * v
					lo = Vector3(minf(lo.x, p.x), minf(lo.y, p.y), minf(lo.z, p.z))
					hi = Vector3(maxf(hi.x, p.x), maxf(hi.y, p.y), maxf(hi.z, p.z))
					has = true
	if not has:
		return AABB(Vector3.ZERO, Vector3.ZERO)
	return AABB(lo, hi - lo)

## Cast distinctness: no pair of cats may match on all silhouette metrics; all ruff-wearing
## cats show their ruff, at least 8 distinct head widths, and every cat differs from nearly
## all others on a physical metric (morph + part geometry; no add-on tails anymore).
func _check_distinctness(geos: Dictionary) -> Array:
	var fails: Array = []
	var ids := geos.keys()
	if ids.size() != LEGACY_IDS.size():
		fails.append("expected %d legacy cats, got %d" % [LEGACY_IDS.size(), ids.size()])
		return fails
	var ruff_count := 0
	var expected_ruffs := 0
	for c in Catalog.CATS:
		if bool((c.get("coat", {}) as Dictionary).get("ruff", false)):
			expected_ruffs += 1
	var head_vals := {}
	for id in ids:
		var g: Dictionary = geos[id]
		if int(g["ruff_meshes"]) > 0:
			ruff_count += 1
		head_vals[snappedf(float(g["head_w"]), 0.01)] = true
	if ruff_count != expected_ruffs:
		fails.append("expected %d ruff cats, got %d" % [expected_ruffs, ruff_count])
	if head_vals.size() < 8:
		fails.append("only %d distinct head width classes: %s" % [head_vals.size(), str(head_vals.keys())])
	# pairwise: every pair must differ on at least ONE metric by > 4% relative (or ruff flag)
	var metric_keys := ["head_w", "torso_w", "torso_d", "overall", "head_extra_dx", "ruff_dx"]
	for i in ids.size():
		var gi: Dictionary = geos[ids[i]]
		var neighbours := 0
		for j in ids.size():
			if i == j:
				continue
			var gj: Dictionary = geos[ids[j]]
			var differs := false
			var max_rel := 0.0
			for k in metric_keys:
				var a := float(gi[k])
				var b := float(gj[k])
				var rel := absf(a - b) / maxf(0.001, maxf(absf(a), absf(b)))
				max_rel = maxf(max_rel, rel)
				if rel > 0.05:
					differs = true
			if not differs and int(gi["ruff_meshes"]) != int(gj["ruff_meshes"]):
				differs = true
			if differs:
				neighbours += 1
		if neighbours < ids.size() - 2:
			fails.append("%s only differs from %d/%d other legacy cats on silhouette metrics" % [str(ids[i]), neighbours, ids.size() - 1])
		# exact signature duplicates are forbidden
		for j in range(i + 1, ids.size()):
			var gj2: Dictionary = geos[ids[j]]
			var same := true
			for k in metric_keys:
				if absf(float(gi[k]) - float(gj2[k])) > 0.002:
					same = false
					break
			if same and int(gi["ruff_meshes"]) == int(gj2["ruff_meshes"]):
				fails.append("silhouette signature collision: %s vs %s" % [str(ids[i]), str(ids[j])])
	return fails
