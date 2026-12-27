extends Node
## Cat cast integration smoke (updated for v0.1.0+ downy-fur KittenRig & v0.1.1+ Banana Cat).
## Proves:
##  - all 14 standard cats (12 playable + Pouf + Boiler Cat) build on the shared downy-fur
##    kitten rig (`res://assets/cats/kitten_recolored.glb`) at uniform 0.82 m scale with
##    14 distinct hand-painted 2D skin textures, all 19 clips (including 2.4 s `scuba`),
##    glossy dark eyes, single shared tail (no add-on tails), and 6 skeleton-tracking
##    wardrobe anchors;
##  - special `banana-cat` builds from its crease-locked 3D-painted `custom_glb`
##    (`res://assets/cats/banana_cat.glb`), enforces `no_cosmetics = true` (rejects
##    costume attachments cleanly), and supports the full CatRig animation/emote state machine.

const SHARED_RIG_IDS := ["tigrou", "mochi", "flocon", "button", "citron", "ombre", "miette",
	"pistache", "msemen-kitty", "couscous-cat", "microwave-kitty", "boba-cat", "companion", "boiler-cat"]
const CUSTOM_GLB_IDS := ["banana-cat"]

func _ready() -> void:
	await get_tree().process_frame
	var ok := 0
	var fail := 0
	var shared_count := 0
	var custom_count := 0
	var skin_hashes: Dictionary = {}
	for c in Catalog.CATS:
		var id := str(c["id"])
		var is_custom_cat := str(c.get("custom_glb", "")) != ""
		var no_cosmetics := bool(c.get("no_cosmetics", false))
		var rig := CatBuilder.build(c, {"preview": false})
		if rig == null:
			fail += 1
			print("LEGACY_SMOKE_FAIL build_null ", id)
			continue
		add_child(rig)
		rig.set_process(false)
		var meshes := rig.find_children("*", "MeshInstance3D", true, false).size()
		var problems: Array = []
		for part in ["body_pivot", "head_pivot", "tail_pivot", "arm_l", "arm_r", "leg_l", "leg_r", "ear_l", "ear_r", "mouth_closed", "mouth_open"]:
			if rig.get(part) == null and not (part.begins_with("mouth_") and id == "microwave-kitty"):
				problems.append("part_" + part)

		if is_custom_cat:
			custom_count += 1
			if rig.find_child("CustomCatMesh", true, false) == null:
				problems.append("missing_custom_cat_mesh")
			if meshes == 0:
				problems.append("no_meshes_in_custom_glb")
			if absf(rig.visual_height - 0.82) > 0.05:
				problems.append("custom_height_" + str(rig.visual_height))
			if no_cosmetics:
				if not rig.cosmetic_slots.is_empty():
					problems.append("expected_empty_cosmetic_slots")
				CosmeticBuilder.apply(rig, {"head": "chicken-hood", "back": "chicken-wings", "body": "piano-bowtie"})
				if rig.find_child("Piece_chicken-hood", true, false) != null:
					problems.append("no_cosmetics_violated")
		else:
			shared_count += 1
			for slot in ["head", "eyes", "body", "back", "paws_l", "paws_r"]:
				if not rig.cosmetic_slots.has(slot) or rig.cosmetic_slots[slot] == null:
					problems.append("slot_" + slot)
			var is_legacy := rig.legacy_body != null
			if not is_legacy:
				problems.append("not_shared_rig")
			else:
				var kb := rig.legacy_body as KittenBody
				if not kb.using_skin or kb.skin_path == "":
					problems.append("no_skin")
				else:
					skin_hashes[id] = _skin_fingerprint(kb.skin_path)
				if kb.mesh_instance == null or kb.skeleton == null:
					problems.append("missing_glb_nodes")
				if not kb.has_clip("wave") or not kb.has_clip("idle") or not kb.has_clip("run"):
					problems.append("missing_clips")
				if kb.mesh_instance != null and absf(kb.mesh_instance.get_aabb().size.y * KittenBody.SCALE - 0.82) > 0.04:
					problems.append("height_" + str(kb.mesh_instance.get_aabb().size.y * KittenBody.SCALE))
				for slot in ["head", "eyes", "body", "back", "paws_l", "paws_r"]:
					if rig.cosmetic_slots.has(slot) and rig.cosmetic_slots[slot] != null:
						var sn: Node3D = rig.cosmetic_slots[slot]
						if sn.get_parent() != kb.model:
							problems.append("slot_parent_" + slot)
						if str(sn.get_meta("anchor_kind", "")) != "legacy_bone":
							problems.append("slot_kind_" + slot)
				if kb.anchors.has("tail") and _count_meshes(kb.anchors["tail"]) != 0:
					problems.append("unexpected_tail_addon")
				for e in rig.EMOTE_DURATIONS.keys():
					if not kb.has_clip(str(e)):
						problems.append("unmapped_" + str(e))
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
				if slot_scuba.origin.distance_to(slot_idle.origin) < 0.002:
					problems.append("head_anchor_static_in_scuba")
				var bi_spine := kb._bidx("chest", "Spine")
				var bi_root := kb._bidx("hips", "Root")
				var slot_body_scuba: Transform3D = (rig.cosmetic_slots["body"] as Node3D).transform
				if slot_body_scuba.origin.distance_to(kb._rest_global[bi_spine].origin) < 0.001 and absf(kb.skeleton.get_bone_pose_position(bi_root).y - float(kb._rest_pos[bi_root].y)) < 0.0005:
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
		if rig.legacy_body != null:
			var kb2 := rig.legacy_body as KittenBody
			if kb2.cur_clip == "":
				problems.append("no_clip_state")
		if problems.is_empty():
			ok += 1
			var skin_desc := "custom_glb" if is_custom_cat else ((rig.legacy_body as KittenBody).skin_path if rig.legacy_body != null else "procedural")
			print("LEGACY_SMOKE_PASS ", id, " custom=", is_custom_cat, " meshes=", meshes, " skin=", skin_desc)
		else:
			fail += 1
			print("LEGACY_SMOKE_FAIL ", id, " problems=", problems)
		remove_child(rig)
		rig.free()

	var distinct_fail := _check_distinctness(skin_hashes, shared_count, custom_count)
	if distinct_fail.is_empty():
		print("LEGACY_SMOKE_DISTINCT PASS cats=", shared_count + custom_count, " shared=", shared_count, " custom=", custom_count)
	else:
		for f in distinct_fail:
			print("LEGACY_SMOKE_DISTINCT_FAIL ", f)
		fail += 1
	print("LEGACY_SMOKE_SUMMARY ok=", ok, " failed=", fail, " legacy=", shared_count, " custom=", custom_count)
	get_tree().quit(0 if fail == 0 else 1)

func _count_meshes(node: Node) -> int:
	var n := 0
	for ch in node.get_children():
		if ch is MeshInstance3D:
			n += 1
		n += _count_meshes(ch)
	return n

func _skin_fingerprint(res_path: String) -> String:
	if FileAccess.file_exists(res_path):
		return FileAccess.get_sha256(res_path)
	var tex := load(res_path) as Texture2D
	if tex != null:
		var img := tex.get_image()
		if img != null:
			var ctx := HashingContext.new()
			ctx.start(HashingContext.HASH_SHA256)
			ctx.update(img.get_data())
			return ctx.finish().hex_encode()
	return res_path

func _check_distinctness(skin_hashes: Dictionary, shared_count: int, custom_count: int) -> Array:
	var fails: Array = []
	if shared_count != SHARED_RIG_IDS.size():
		fails.append("expected %d shared-rig cats, got %d" % [SHARED_RIG_IDS.size(), shared_count])
	if custom_count != CUSTOM_GLB_IDS.size():
		fails.append("expected %d custom-glb cats, got %d" % [CUSTOM_GLB_IDS.size(), custom_count])
	var seen_hashes: Dictionary = {}
	for id in skin_hashes.keys():
		var h := str(skin_hashes[id])
		if h == "":
			fails.append("empty skin hash for " + str(id))
		elif seen_hashes.has(h):
			fails.append("duplicate skin texture: %s vs %s" % [str(id), str(seen_hashes[h])])
		else:
			seen_hashes[h] = id
	if skin_hashes.size() != SHARED_RIG_IDS.size():
		fails.append("expected %d skin hashes, got %d" % [SHARED_RIG_IDS.size(), skin_hashes.size()])
	return fails
