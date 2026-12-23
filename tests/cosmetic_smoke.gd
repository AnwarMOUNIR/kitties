extends Node
## Kitten Tower · cosmetics smoke test + contact-sheet harness (task-4).
##
## Logic test (headless, no window):
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tests/cosmetic_smoke.tscn
##   - all 12 playable cats x all 12 costume sets (full sets equipped);
##   - all 26 pieces individually on all 12 playable cats;
##   - full 5-slot mixed loads (head+eyes+body+back+paws) on every cat;
##   - clear / re-apply / set swap / invalid id / wrong-slot validation;
##   - slot ownership + parent contract, mesh budget (<= 30 per piece), face/eye
##     clearance (no opaque cosmetic geometry inside the eye window), eye-piece
##     translucent lens coverage, cosmetic envelope, zero physics changes.
##   Writes redo-state/cosmetics/cosmetic_smoke_result.json + cosmetic_smoke.log.
##
## Contact sheets (NEVER run windowed on the user's desktop — use the hidden desktop):
##   powershell -NoProfile -ExecutionPolicy Bypass -File tools/hidden_run.ps1 \
##     -Exe "C:\Users\Anwar\Documents\kitties\Godot_v4.7.2-stable_win64_console.exe" \
##     -GameArgLine '--path . res://tests/cosmetic_smoke.tscn -- --capture --out=redo-state/cosmetics' \
##     -Log redo-state/cosmetics/capture.log -ErrLog redo-state/cosmetics/capture.err
##   Captures sets-<cat>.png (12 sets front+back) for tigrou, mochi, miette and
##   pieces-1.png / pieces-2.png (individual pieces, front+back) on tigrou.

const OUT_DIR := "res://redo-state/cosmetics"
const EXPECTED_CATS: Array[String] = [
	"tigrou", "mochi", "flocon", "button", "citron", "ombre", "miette", "pistache",
	"msemen-kitty", "couscous-cat", "microwave-kitty", "boba-cat",
]
const EXPECTED_SETS := {
	"chicken-cozy": ["chicken-hood", "chicken-feet"],
	"banana-peel": ["banana-bonnet", "banana-peel"],
	"shark-snack": ["shark-hood", "shark-fin"],
	"strawberry-sweet": ["berry-cap", "berry-cape"],
	"frog-raincoat": ["frog-hood", "frog-coat"],
	"office-cat": ["office-specs", "office-tie"],
	"coin-merchant": ["merchant-hat", "merchant-pack"],
	"cardboard-box": ["box-hat", "box-shell"],
	"toast-frame": ["toast-crown", "toast-pack"],
	"piano-player": ["piano-bow", "piano-mittens"],
	"boba-shop": ["boba-cap", "boba-sparkle-eyes", "boba-cup-pack"],
	"astronaut": ["astro-helmet", "astro-visor", "astro-pack"],
}
const EXPECTED_PIECES: Array[String] = [
	"chicken-hood", "chicken-feet", "banana-bonnet", "banana-peel", "shark-hood", "shark-fin",
	"berry-cap", "berry-cape", "frog-hood", "frog-coat", "office-specs", "office-tie",
	"merchant-hat", "merchant-pack", "box-hat", "box-shell", "toast-crown", "toast-pack",
	"piano-bow", "piano-mittens", "boba-cap", "boba-sparkle-eyes", "boba-cup-pack",
	"astro-helmet", "astro-visor", "astro-pack",
]
const LOGICAL_TO_SLOT_NODES := {
	"head": ["head"], "eyes": ["eyes"], "body": ["body"], "back": ["back"], "paws": ["paws_l", "paws_r"],
}
const PIECE_MESH_BUDGET := 30
# Canonical cosmetic envelope (rig-local metres). Cat collision capsule is r=0.26 h=0.82;
# cosmetics may overhang by at most ~0.14 m laterally, ~0.18 m rear, ~0.16 m front and
# ~0.28 m above the collision top (chunky hats) — never more, and never any physics change.
const ENVELOPE := {
	"x_min": -0.40, "x_max": 0.40,
	"y_min": 0.02, "y_max": 1.10,
	"z_min": -0.43, "z_max": 0.44,
}
# Eye keep-out window (head-local): the visible core of each eye, in front of the eye centre.
const EYE_X := 0.105
const EYE_Y := 0.042
const EYE_Z := -0.181
const EYE_KEEPOUT_RX := 0.055
const EYE_KEEPOUT_RY := 0.058
const EYE_KEEPOUT_Z := -0.198

var _log_lines: Array[String] = []
var _fails: Array[String] = []
var _checks := 0
var _out_abs := ""
var _capture := false
var _cap_out := "redo-state/cosmetics"
var _cap_cats := "tigrou,mochi,miette"
var _cap_sheet := "all"
var _cap_files: Array[String] = []
var _pieces_only := false
var _preflight := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--capture" or a.begins_with("--capture="):
			_capture = true
			if a.begins_with("--capture="):
				_cap_out = a.get_slice("=", 1)
		elif a.begins_with("--out="):
			_cap_out = a.get_slice("=", 1)
		elif a.begins_with("--cats="):
			_cap_cats = a.get_slice("=", 1)
		elif a.begins_with("--sheet="):
			_cap_sheet = a.get_slice("=", 1)
		elif a == "--pieces-only":
			_pieces_only = true
		elif a == "--preflight":
			_preflight = true
	_out_abs = ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(_out_abs)
	if _capture:
		call_deferred("_run_capture")
	elif _preflight:
		call_deferred("_run_preflight")
	elif _pieces_only:
		call_deferred("_run_pieces_only")
	else:
		call_deferred("_run_logic")

## Fast parse/catalog preflight (no rig builds): `-- --preflight`.
func _run_preflight() -> void:
	_test_catalog_contract()
	var passed := _fails.is_empty()
	print("COSMETIC_PREFLIGHT_RESULT %s checks=%d failures=%d (script parsed, 12 sets / 26 pieces catalog contract ok)" % ["PASS" if passed else "FAIL", _checks, _fails.size()])
	get_tree().quit(0 if passed else 1)

## Reduced post-legacy sweep: all 26 pieces on all 12 cats through the real bone-follow
## anchors (slot contract, calibration, face clearance, eye lenses, envelope, zero physics,
## piece mesh budget) without the 504-build add-on matrix: `-- --pieces-only`.
func _run_pieces_only() -> void:
	var t0 := Time.get_ticks_msec()
	_test_catalog_contract()
	var cats := Catalog.all_playable_cats()
	var baselines: Dictionary = {}
	for cd in cats:
		var br := _smoke_build(cd, {})
		baselines[str(cd["id"])] = _rig_fingerprint(br)
		br.free()
	var counts: Dictionary = {}
	var builds := 0
	for cd in cats:
		var cid := str(cd["id"])
		for pid in EXPECTED_PIECES:
			var piece: Dictionary = Catalog.PIECE_BY_ID[pid]
			var equipped := {"head": "", "eyes": "", "body": "", "back": "", "paws": ""}
			equipped[str(piece["slot"])] = pid
			var rig := _smoke_build(cd, {"equipped": equipped})
			builds += 1
			var n := _validate_build(rig, cid, "piece:" + pid, equipped, baselines[cid], counts, true)
			if str(piece["slot"]) == "paws":
				_check(_piece_mesh_total(rig, "paws") == n, "paw mirror mismatch %s/%s" % [cid, pid])
			rig.free()
	var passed := _fails.is_empty()
	_log("COSMETIC_PIECES_ONLY_RESULT %s checks=%d failures=%d builds=%d cats=%d pieces=%d elapsed_ms=%d" % ["PASS" if passed else "FAIL", _checks, _fails.size(), builds, cats.size(), EXPECTED_PIECES.size(), Time.get_ticks_msec() - t0])
	for f in _fails:
		_log("FAIL: " + f)
	var out := {"pass": passed, "mode": "pieces-only (all 26 pieces x 12 cats, bone-follow anchors)", "checks": _checks, "failures": _fails, "builds": builds, "failures_count": _fails.size()}
	_write_json("cosmetic_pieces_only_result.json", out)
	get_tree().quit(0 if passed else 1)

# ===========================================================================
# Logic test
# ===========================================================================

func _check(cond: bool, msg: String) -> bool:
	_checks += 1
	if not cond:
		_fails.append(msg)
	return cond

func _log(msg: String) -> void:
	_log_lines.append(msg)
	print(msg)

func _now_iso() -> String:
	return Time.get_datetime_string_from_system(true) + "Z"

func _run_logic() -> void:
	var t_start := Time.get_ticks_msec()
	_log("COSMETIC_SMOKE_START %s godot=%s display=%s" % [_now_iso(), str(Engine.get_version_info().get("string", "")), DisplayServer.get_name()])
	_test_catalog_contract()
	var cats := Catalog.all_playable_cats()
	var cat_ids: Array = []
	for cd in cats:
		cat_ids.append(str(cd["id"]))
	_check(cat_ids == Array(EXPECTED_CATS), "playable cats mismatch: %s" % str(cat_ids))

	# Per-cat baseline snapshot (unequipped) — used to prove cosmetics don't touch the rig.
	var baselines: Dictionary = {}
	for cd in cats:
		var cid := str(cd["id"])
		var base_rig := _smoke_build(cd, {})
		baselines[cid] = _rig_fingerprint(base_rig)
		base_rig.free()

	var piece_mesh_counts: Dictionary = {}
	var paw_piece_totals: Dictionary = {}
	var piece_builds: Dictionary = {}
	for pid in EXPECTED_PIECES:
		piece_mesh_counts[pid] = {"min": 9999, "max": 0}
		piece_builds[pid] = 0
	var env_min := Vector3(9999, 9999, 9999)
	var env_max := Vector3(-9999, -9999, -9999)
	var build_count := 0
	var t_sets0 := Time.get_ticks_msec()

	# ---- A. 12 cats x 12 sets (full sets) ---------------------------------
	for cd in cats:
		var cid := str(cd["id"])
		for s in Catalog.COSTUME_SETS:
			var sid := str(s["id"])
			var equipped := _equip_set(s)
			var rig := _smoke_build(cd, {"equipped": equipped})
			build_count += 1
			_validate_build(rig, cid, "set:" + sid, equipped, baselines[cid], piece_mesh_counts, true)
			var ext := _envelope_extents(rig)
			env_min = Vector3(minf(env_min.x, ext[0].x), minf(env_min.y, ext[0].y), minf(env_min.z, ext[0].z))
			env_max = Vector3(maxf(env_max.x, ext[1].x), maxf(env_max.y, ext[1].y), maxf(env_max.z, ext[1].z))
			rig.free()
	_log("SETS_MATRIX cats=%d sets=%d builds=%d elapsed_ms=%d" % [cats.size(), Catalog.COSTUME_SETS.size(), build_count, Time.get_ticks_msec() - t_sets0])

	# ---- B. all 26 pieces individually on all 12 cats ---------------------
	var t_ind0 := Time.get_ticks_msec()
	for cd in cats:
		var cid := str(cd["id"])
		for pid in EXPECTED_PIECES:
			var piece: Dictionary = Catalog.PIECE_BY_ID[pid]
			var equipped := {"head": "", "eyes": "", "body": "", "back": "", "paws": ""}
			equipped[str(piece["slot"])] = pid
			var rig := _smoke_build(cd, {"equipped": equipped})
			build_count += 1
			piece_builds[pid] = int(piece_builds[pid]) + 1
			var n_meshes := _validate_build(rig, cid, "piece:" + pid, equipped, baselines[cid], piece_mesh_counts, true)
			if str(piece["slot"]) == "paws":
				paw_piece_totals[pid] = n_meshes
			var ext2 := _envelope_extents(rig)
			env_min = Vector3(minf(env_min.x, ext2[0].x), minf(env_min.y, ext2[0].y), minf(env_min.z, ext2[0].z))
			env_max = Vector3(maxf(env_max.x, ext2[1].x), maxf(env_max.y, ext2[1].y), maxf(env_max.z, ext2[1].z))
			if pid.begins_with("chicken-") or pid.begins_with("piano-"):
				# paws are mirrored: both paw slots carry the piece
				_check(_piece_mesh_total(rig, str(piece["slot"])) == n_meshes, "paw mesh total mismatch for %s on %s" % [pid, cid])
			rig.free()
	_log("INDIVIDUAL_MATRIX pieces=%d cats=%d builds=%d elapsed_ms=%d" % [EXPECTED_PIECES.size(), cats.size(), cats.size() * EXPECTED_PIECES.size(), Time.get_ticks_msec() - t_ind0])

	# ---- C. full 5-slot mixed loads on every cat --------------------------
	var mixed_loads: Array[Dictionary] = [
		{"head": "box-hat", "eyes": "office-specs", "body": "box-shell", "back": "boba-cup-pack", "paws": "chicken-feet"},
		{"head": "astro-helmet", "eyes": "astro-visor", "body": "berry-cape", "back": "astro-pack", "paws": "piano-mittens"},
		{"head": "frog-hood", "eyes": "boba-sparkle-eyes", "body": "frog-coat", "back": "banana-peel", "paws": "chicken-feet"},
		{"head": "chicken-hood", "eyes": "astro-visor", "body": "office-tie", "back": "toast-pack", "paws": "piano-mittens"},
	]
	for cd in cats:
		var cid := str(cd["id"])
		for mi in mixed_loads.size():
			var rig := _smoke_build(cd, {"equipped": mixed_loads[mi]})
			build_count += 1
			_validate_build(rig, cid, "mixed:%d" % mi, mixed_loads[mi], baselines[cid], piece_mesh_counts, true)
			rig.free()
	_log("MIXED_LOADS cats=%d combos=%d builds=%d elapsed_ms=%d" % [cats.size(), mixed_loads.size(), cats.size() * mixed_loads.size(), Time.get_ticks_msec() - t_sets0])

	# ---- D. clear / re-apply / swap / validation on a live rig ------------
	_test_clear_reapply(cats)
	await get_tree().process_frame
	await get_tree().process_frame

	# ---- E. mesh budget + coverage summary --------------------------------
	var over_budget: Array = []
	for pid in EXPECTED_PIECES:
		var lo := int(piece_mesh_counts[pid]["min"])
		var hi := int(piece_mesh_counts[pid]["max"])
		if hi > PIECE_MESH_BUDGET or lo < 1:
			over_budget.append("%s(min=%d,max=%d)" % [pid, lo, hi])
	_check(over_budget.is_empty(), "mesh budget violations (<=%d): %s" % [PIECE_MESH_BUDGET, str(over_budget)])
	for pid in EXPECTED_PIECES:
		_check(int(piece_builds[pid]) == EXPECTED_CATS.size(), "piece %s built %d times, expected %d" % [pid, int(piece_builds[pid]), EXPECTED_CATS.size()])

	# ---- F. envelope ------------------------------------------------------
	_check(env_min.x >= float(ENVELOPE["x_min"]) - 0.0005, "envelope x_min exceeded: %.3f < %.3f" % [env_min.x, ENVELOPE["x_min"]])
	_check(env_max.x <= float(ENVELOPE["x_max"]) + 0.0005, "envelope x_max exceeded: %.3f > %.3f" % [env_max.x, ENVELOPE["x_max"]])
	_check(env_min.y >= float(ENVELOPE["y_min"]) - 0.0005, "envelope y_min exceeded: %.3f < %.3f" % [env_min.y, ENVELOPE["y_min"]])
	_check(env_max.y <= float(ENVELOPE["y_max"]) + 0.0005, "envelope y_max exceeded: %.3f > %.3f" % [env_max.y, ENVELOPE["y_max"]])
	_check(env_min.z >= float(ENVELOPE["z_min"]) - 0.0005, "envelope z_min exceeded: %.3f < %.3f" % [env_min.z, ENVELOPE["z_min"]])
	_check(env_max.z <= float(ENVELOPE["z_max"]) + 0.0005, "envelope z_max exceeded: %.3f > %.3f" % [env_max.z, ENVELOPE["z_max"]])
	_log("ENVELOPE observed min=(%.3f, %.3f, %.3f) max=(%.3f, %.3f, %.3f) allowed=%s" % [env_min.x, env_min.y, env_min.z, env_max.x, env_max.y, env_max.z, JSON.stringify(ENVELOPE)])

	# ---- G. report --------------------------------------------------------
	var elapsed := Time.get_ticks_msec() - t_start
	var passed := _fails.is_empty()
	_log("COSMETIC_SMOKE_RESULT %s checks=%d failures=%d builds=%d elapsed_ms=%d" % ["PASS" if passed else "FAIL", _checks, _fails.size(), build_count, elapsed])
	for f in _fails:
		_log("FAIL: " + f)
	var result := {
		"test": "cosmetic_smoke",
		"generated_at": _now_iso(),
		"godot": str(Engine.get_version_info().get("string", "")),
		"display_driver": DisplayServer.get_name(),
		"pass": passed,
		"checks": _checks,
		"failures": _fails,
		"cats_tested": EXPECTED_CATS,
		"sets_tested": EXPECTED_SETS,
		"pieces_covered": EXPECTED_PIECES,
		"piece_builds": piece_builds,
		"piece_mesh_counts": piece_mesh_counts,
		"paw_piece_totals_both_paws": paw_piece_totals,
		"mesh_budget_per_piece": PIECE_MESH_BUDGET,
		"mesh_count_note": "piece_mesh_counts is per slot node; paw pieces (chicken-feet, piano-mittens) are mirrored onto both front paws and total 20 and 22 meshes (see paw_piece_totals_both_paws).",
		"builds": build_count,
		"envelope_allowed": ENVELOPE,
		"envelope_observed_min": [env_min.x, env_min.y, env_min.z],
		"envelope_observed_max": [env_max.x, env_max.y, env_max.z],
		"elapsed_ms": elapsed,
		"logic_test_command": "Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tests/cosmetic_smoke.tscn",
	}
	_write_json("cosmetic_smoke_result.json", result)
	_write_text("cosmetic_smoke.log", "\n".join(_log_lines) + "\n")
	get_tree().quit(0 if passed else 1)

func _test_catalog_contract() -> void:
	_check(Catalog.COSTUME_SETS.size() == 12, "expected 12 costume sets, got %d" % Catalog.COSTUME_SETS.size())
	_check(Catalog.COSTUME_PIECES.size() == 26, "expected 26 costume pieces, got %d" % Catalog.COSTUME_PIECES.size())
	var got_sets: Array = []
	var got_pieces: Array = []
	var bad_slots: Array = []
	for s in Catalog.COSTUME_SETS:
		got_sets.append(str(s["id"]))
		var want: Array = EXPECTED_SETS.get(str(s["id"]), [])
		if Array(s["pieces"]) != want:
			_fails.append("set %s pieces mismatch: %s vs %s" % [str(s["id"]), str(s["pieces"]), str(want)])
		_checks += 1
	for p in Catalog.COSTUME_PIECES:
		got_pieces.append(str(p["id"]))
		if not (str(p["slot"]) in LOGICAL_TO_SLOT_NODES.keys()):
			bad_slots.append(str(p["id"]))
	_check(got_sets == EXPECTED_SETS.keys(), "costume set ids mismatch: %s" % str(got_sets))
	_check(got_pieces == Array(EXPECTED_PIECES), "costume piece ids mismatch: %s" % str(got_pieces))
	_check(bad_slots.is_empty(), "pieces with invalid catalog slot: %s" % str(bad_slots))
	# Every piece belongs to a set that lists it.
	for p in Catalog.COSTUME_PIECES:
		var sid := str(p["set"])
		_check(EXPECTED_SETS.has(sid) and (EXPECTED_SETS[sid] as Array).has(str(p["id"])), "piece %s not listed in its set %s" % [str(p["id"]), sid])
		_checks += 1
	_log("CATALOG sets=%d pieces=%d ok" % [got_sets.size(), got_pieces.size()])

func _equip_set(s: Dictionary) -> Dictionary:
	var eq := {"head": "", "eyes": "", "body": "", "back": "", "paws": ""}
	for pid in s["pieces"]:
		var piece: Dictionary = Catalog.PIECE_BY_ID[str(pid)]
		eq[str(piece["slot"])] = str(pid)
	return eq

func _slot_transforms(rig: CatRig) -> Dictionary:
	var out := {}
	for sn in rig.cosmetic_slots.keys():
		out[str(sn)] = (rig.cosmetic_slots[sn] as Node3D).transform
	return out

func _rig_fingerprint(rig: CatRig) -> Dictionary:
	return {
		"head_pivot_pos": rig.head_pivot.position,
		"body_pivot_pos": rig.body_pivot.position,
		"arm_l_pos": rig.arm_l.position,
		"arm_l_rot": rig.arm_l.rotation,
		"arm_r_pos": rig.arm_r.position,
		"arm_r_rot": rig.arm_r.rotation,
		"visual_scale": rig.visual.scale,
		"child_count": rig.get_child_count(),
		"body_pivot_children": rig.body_pivot.get_child_count(),
		"head_pivot_children": rig.head_pivot.get_child_count(),
		"arm_l_children": rig.arm_l.get_child_count(),
		"arm_r_children": rig.arm_r.get_child_count(),
		"slot_transforms": _slot_transforms(rig),
		"physics_nodes": _count_physics(rig),
	}

func _count_physics(node: Node) -> int:
	var n := 0
	if node is CollisionObject3D or node is CollisionShape3D or node is Area3D or node is PhysicsBody3D:
		n += 1
	for c in node.get_children():
		n += _count_physics(c)
	return n

func _validate_build(rig: CatRig, cid: String, label: String, equipped: Dictionary, baseline: Dictionary, piece_mesh_counts: Dictionary, deep: bool) -> int:
	var tag := "%s/%s" % [cid, label]
	# (1) slot map + parents + one piece root per equipped slot
	var slots: Dictionary = rig.cosmetic_slots
	_check(slots.size() == 6, "%s: expected 6 cosmetic slots, got %d" % [tag, slots.size()])
	var parent_ok := true
	if rig.legacy_body != null:
		# Playtest-2 contract: on legacy-skeleton cats the six slots are bone-follow anchors
		# parented to the shared legacy model (head, eyes, body/back, paw L/R).
		var kb := rig.legacy_body as KittenBody
		for nn in ["head", "eyes", "body", "back", "paws_l", "paws_r"]:
			parent_ok = parent_ok and slots.has(nn) and slots[nn].get_parent() == kb.model
		_check(parent_ok, "%s: legacy cosmetic anchors are not parented to the legacy skeleton model" % tag)
	else:
		if slots.has("head"): parent_ok = parent_ok and slots["head"].get_parent() == rig.head_pivot
		if slots.has("eyes"): parent_ok = parent_ok and slots["eyes"].get_parent() == rig.head_pivot
		if slots.has("body"): parent_ok = parent_ok and slots["body"].get_parent() == rig.body_pivot
		if slots.has("back"): parent_ok = parent_ok and slots["back"].get_parent() == rig.body_pivot
		if slots.has("paws_l"): parent_ok = parent_ok and slots["paws_l"].get_parent() == rig.arm_l
		if slots.has("paws_r"): parent_ok = parent_ok and slots["paws_r"].get_parent() == rig.arm_r
		_check(parent_ok, "%s: cosmetic slot parent contract broken" % tag)
	var total_piece_meshes := 0
	# Expected occupant of every slot node, after catalog + slot validation.
	var expected_slots: Dictionary = {"head": "", "eyes": "", "body": "", "back": "", "paws_l": "", "paws_r": ""}
	for logical in ["head", "eyes", "body", "back", "paws"]:
		var pid_w := str(equipped.get(logical, ""))
		if pid_w == "":
			continue
		var piece_w: Dictionary = Catalog.PIECE_BY_ID.get(pid_w, {})
		if piece_w.is_empty() or str(piece_w.get("slot", "")) != logical:
			continue
		for nn_w in LOGICAL_TO_SLOT_NODES[logical]:
			expected_slots[nn_w] = pid_w
	for nn in expected_slots.keys():
		var sn: Node3D = slots.get(nn, null)
		if sn == null:
			_check(false, "%s: missing slot node %s" % [tag, str(nn)])
			continue
		var want := str(expected_slots[nn])
		if want == "":
			_check(sn.get_child_count() == 0 and str(sn.get_meta("piece_id", "")) == "", "%s: slot %s should be empty but has %d children (meta=%s)" % [tag, str(nn), sn.get_child_count(), str(sn.get_meta("piece_id", ""))])
			continue
		_check(str(sn.get_meta("piece_id", "")) == want, "%s: slot %s meta piece_id=%s expected %s" % [tag, str(nn), str(sn.get_meta("piece_id", "")), want])
		_check(sn.get_child_count() == 1, "%s: slot %s should hold exactly 1 piece root, got %d" % [tag, str(nn), sn.get_child_count()])
		if sn.get_child_count() >= 1:
			var root := sn.get_child(0) as Node3D
			_check(root != null and root.name == ("Piece_" + want), "%s: slot %s child root name mismatch (%s)" % [tag, str(nn), str(sn.get_child(0).name)])
			if root != null:
				_check(str(root.get_meta("piece_id", "")) == want, "%s: piece root meta mismatch" % tag)
				var mc := _count_meshes(root)
				total_piece_meshes += mc
				_check(mc > 0, "%s: piece %s has no meshes in %s" % [tag, want, str(nn)])
				if piece_mesh_counts.has(want):
					piece_mesh_counts[want]["min"] = mini(int(piece_mesh_counts[want]["min"]), mc)
					piece_mesh_counts[want]["max"] = maxi(int(piece_mesh_counts[want]["max"]), mc)
	# (2) rig untouched: cosmetic-only
	var fp := _rig_fingerprint(rig)
	_check(fp["head_pivot_pos"] == baseline["head_pivot_pos"], "%s: head_pivot moved by cosmetics" % tag)
	_check(fp["body_pivot_pos"] == baseline["body_pivot_pos"], "%s: body_pivot moved by cosmetics" % tag)
	_check(fp["arm_l_pos"] == baseline["arm_l_pos"] and fp["arm_l_rot"] == baseline["arm_l_rot"], "%s: arm_l changed by cosmetics" % tag)
	_check(fp["arm_r_pos"] == baseline["arm_r_pos"] and fp["arm_r_rot"] == baseline["arm_r_rot"], "%s: arm_r changed by cosmetics" % tag)
	_check(fp["visual_scale"] == baseline["visual_scale"], "%s: visual scale changed by cosmetics" % tag)
	_check(int(fp["physics_nodes"]) == 0 and int(baseline["physics_nodes"]) == 0, "%s: cosmetics added physics nodes" % tag)
	_check(int(fp["child_count"]) == int(baseline["child_count"]), "%s: top-level rig children changed" % tag)
	_check(int(fp["body_pivot_children"]) == int(baseline["body_pivot_children"]) and int(fp["head_pivot_children"]) == int(baseline["head_pivot_children"]), "%s: pivots gained non-slot children" % tag)
	_check(int(fp["arm_l_children"]) == int(baseline["arm_l_children"]) and int(fp["arm_r_children"]) == int(baseline["arm_r_children"]), "%s: arm pivots gained non-slot children" % tag)
	_check(fp["slot_transforms"] == baseline["slot_transforms"], "%s: cosmetics moved the skeleton-follow anchors" % tag)
	# (2b) legacy calibration: head/eye anchors sit on the actual legacy head; paw anchors on
	# the legacy forelimb region (calibrated against the GLB weight regions, not old pivots).
	if rig.legacy_body != null:
		var kb2 := rig.legacy_body as KittenBody
		var hm := kb2.landmark_model("head")
		_check((slots["head"] as Node3D).position.distance_to(hm) < 0.03, "%s: head anchor off legacy head (%.3f vs %.3f)" % [tag, (slots["head"] as Node3D).position.distance_to(hm), 0.03])
		var pr := (slots["paws_r"] as Node3D).position
		var pl := (slots["paws_l"] as Node3D).position
		_check(pr.x > 0.08 and pr.x < 0.28 and pr.y > 0.28 and pr.y < 0.60 and pr.z > -0.25 and pr.z < 0.15, "%s: right paw anchor outside legacy paw region %s" % [tag, str(pr)])
		_check(pl.x < -0.08 and pl.x > -0.28 and pl.y > 0.28 and pl.y < 0.60, "%s: left paw anchor outside legacy paw region %s" % [tag, str(pl)])
		var bp3 := (slots["body"] as Node3D).position
		_check(absf(bp3.x) < 0.05 and bp3.y > 0.12 and bp3.y < 0.34 and bp3.z > -0.20 and bp3.z < 0.0, "%s: body anchor outside legacy torso %s" % [tag, str(bp3)])
	if not deep:
		return total_piece_meshes
	# (3) face/eye clearance: no opaque cosmetic geometry inside either eye window
	var viol := _face_clearance_violations(rig)
	for v in viol:
		_fails.append("%s: %s" % [tag, str(v)])
	_checks += viol.size() if not viol.is_empty() else 1
	# (4) eye pieces must carry translucent lenses over both eyes
	if str(equipped.get("eyes", "")) != "":
		_check(_eye_lenses_cover(rig), "%s: eyes piece %s has no translucent lens covering both eyes" % [tag, str(equipped.get("eyes", ""))])
	# (5) envelope
	var ext := _envelope_extents(rig)
	var ok_env: bool = ext[0].x >= float(ENVELOPE["x_min"]) - 0.0005 and ext[1].x <= float(ENVELOPE["x_max"]) + 0.0005 \
		and ext[0].y >= float(ENVELOPE["y_min"]) - 0.0005 and ext[1].y <= float(ENVELOPE["y_max"]) + 0.0005 \
		and ext[0].z >= float(ENVELOPE["z_min"]) - 0.0005 and ext[1].z <= float(ENVELOPE["z_max"]) + 0.0005
	_check(ok_env, "%s: cosmetic envelope exceeded min=%s max=%s" % [tag, str(ext[0]), str(ext[1])])
	return total_piece_meshes

func _piece_mesh_total(rig: CatRig, logical: String) -> int:
	var n := 0
	for nn in LOGICAL_TO_SLOT_NODES[logical]:
		var sn: Node3D = rig.cosmetic_slots.get(nn, null)
		if sn != null:
			n += _count_meshes(sn)
	return n

func _test_clear_reapply(cats: Array) -> void:
	var cd: Dictionary = cats[0]
	var cid := str(cd["id"])
	# reference fresh builds for comparison
	var boba_eq := _equip_set(Catalog.SET_BY_ID["boba-shop"])
	var astro_eq := _equip_set(Catalog.SET_BY_ID["astronaut"])
	var fresh_boba := _smoke_build(cd, {"equipped": boba_eq})
	var ref_boba_counts := _slot_mesh_counts(fresh_boba)
	var ref_boba_names := _slot_piece_names(fresh_boba)
	fresh_boba.free()
	var fresh_astro := _smoke_build(cd, {"equipped": astro_eq})
	var ref_astro_counts := _slot_mesh_counts(fresh_astro)
	fresh_astro.free()

	var rig := _smoke_build(cd, {"equipped": boba_eq})
	var base_ref := _base_for(cats[0])
	var base_fp := _rig_fingerprint(base_ref)
	base_ref.free()
	_validate_build(rig, cid, "clearref:initial", boba_eq, base_fp, {}, true)
	# clear
	CosmeticBuilder.apply(rig, {})
	_check(_all_slots_empty(rig), "clear: slots not empty after apply({})")
	# clear twice (idempotent)
	CosmeticBuilder.apply(rig, {"head": "", "eyes": "", "body": "", "back": "", "paws": ""})
	_check(_all_slots_empty(rig), "clear: slots not empty after second empty apply")
	# apply boba twice → identical to fresh build, no duplicates
	CosmeticBuilder.apply(rig, boba_eq)
	CosmeticBuilder.apply(rig, boba_eq)
	_check(_slot_mesh_counts(rig) == ref_boba_counts, "reapply: mesh counts differ after double apply (%s vs %s)" % [str(_slot_mesh_counts(rig)), str(ref_boba_counts)])
	_check(_slot_piece_names(rig) == ref_boba_names, "reapply: piece names differ after double apply")
	# swap sets (no residue)
	CosmeticBuilder.apply(rig, astro_eq)
	_check(_slot_mesh_counts(rig) == ref_astro_counts, "swap: astro mesh counts differ from fresh build (%s vs %s)" % [str(_slot_mesh_counts(rig)), str(ref_astro_counts)])
	_check(_all_slots_meta_only(rig, astro_eq), "swap: slot metas wrong after set swap")
	for slot_name in rig.cosmetic_slots.keys():
		for c in rig.cosmetic_slots[slot_name].get_children():
			_check(not str(c.name).contains("boba"), "swap: leftover boba node %s in %s" % [str(c.name), str(slot_name)])
	# swap back
	CosmeticBuilder.apply(rig, boba_eq)
	_check(_slot_mesh_counts(rig) == ref_boba_counts, "swap-back: boba mesh counts differ from fresh")
	# unknown id clears the slot
	var unknown_eq := {"head": "not-a-real-piece", "eyes": "", "body": "", "back": "", "paws": ""}
	CosmeticBuilder.apply(rig, unknown_eq)
	_check(_all_slots_empty(rig), "invalid id: unknown piece id was built instead of ignored")
	# wrong-slot mapping: piece placed under another logical slot must be ignored,
	# while a valid same-dict piece still builds.
	CosmeticBuilder.apply(rig, {"head": "office-tie", "eyes": "chicken-hood", "body": "office-specs", "back": "chicken-hood", "paws": "chicken-hood"})
	_check(_all_slots_empty(rig), "slot validation: pieces built under mismatched logical slots")
	CosmeticBuilder.apply(rig, {"head": "chicken-hood", "paws": "office-tie"})
	_check(rig.cosmetic_slots["head"].get_child_count() == 1 and str(rig.cosmetic_slots["head"].get_meta("piece_id", "")) == "chicken-hood", "slot validation: valid head piece not built alongside invalid paws entry")
	for nn in ["eyes", "body", "back", "paws_l", "paws_r"]:
		_check(rig.cosmetic_slots[nn].get_child_count() == 0, "slot validation: %s should stay empty, has %d children" % [nn, rig.cosmetic_slots[nn].get_child_count()])
	# paw piece goes to BOTH paws
	CosmeticBuilder.apply(rig, {"paws": "piano-mittens"})
	_check(str(rig.cosmetic_slots["paws_l"].get_meta("piece_id", "")) == "piano-mittens" and str(rig.cosmetic_slots["paws_r"].get_meta("piece_id", "")) == "piano-mittens", "paw mirroring: piano-mittens missing from a paw slot")
	_check(_count_meshes(rig.cosmetic_slots["paws_l"]) == _count_meshes(rig.cosmetic_slots["paws_r"]), "paw mirroring: left/right mesh counts differ")
	# missing keys in equipped dict do not crash and clear everything
	CosmeticBuilder.apply(rig, {"head": "chicken-hood"})
	_check(rig.cosmetic_slots["head"].get_child_count() == 1 and rig.cosmetic_slots["paws_l"].get_child_count() == 0, "missing keys: stale paw piece left behind")
	CosmeticBuilder.apply(rig, {})
	_check(_all_slots_empty(rig), "final clear failed")
	rig.free()
	_log("CLEAR_REAPPLY ok (clear x3, double-apply, swap boba<->astro, invalid id, wrong slot, paw mirror, partial dict)")

func _smoke_build(cd: Dictionary, opts: Dictionary = {}) -> CatRig:
	# Logic sweep skips the 30-70 ballast add-on meshes (they are not cosmetic slots; the
	# full legacy_cat_smoke + rendered captures cover them). Keeps the 500-build cosmetic
	# matrix fast enough for CI while every anchor/fit/slot check still runs on the real rig.
	var o := opts.duplicate()
	o["no_addons"] = true
	return CatBuilder.build(cd, o)

func _base_for(cd: Dictionary) -> CatRig:
	return _smoke_build(cd, {})

func _all_slots_empty(rig: CatRig) -> bool:
	for slot_name in rig.cosmetic_slots.keys():
		var sn: Node3D = rig.cosmetic_slots[slot_name]
		if sn.get_child_count() != 0 or str(sn.get_meta("piece_id", "")) != "":
			return false
	return true

func _all_slots_meta_only(rig: CatRig, eq: Dictionary) -> bool:
	for logical in LOGICAL_TO_SLOT_NODES.keys():
		var want := str(eq.get(logical, ""))
		for nn in LOGICAL_TO_SLOT_NODES[logical]:
			if str(rig.cosmetic_slots[nn].get_meta("piece_id", "")) != want:
				return false
	return true

func _slot_mesh_counts(rig: CatRig) -> Dictionary:
	var out := {}
	for sn in rig.cosmetic_slots.keys():
		out[sn] = _count_meshes(rig.cosmetic_slots[sn])
	return out

func _slot_piece_names(rig: CatRig) -> Dictionary:
	var out := {}
	for sn in rig.cosmetic_slots.keys():
		var names: Array = []
		for c in rig.cosmetic_slots[sn].get_children():
			names.append(str(c.name))
		out[sn] = names
	return out

func _count_meshes(node: Node) -> int:
	var n := 0
	for c in node.get_children():
		if c is MeshInstance3D:
			n += 1
		n += _count_meshes(c)
	return n

func _all_meshes(node: Node) -> Array:
	var out: Array = []
	for c in node.get_children():
		if c is MeshInstance3D:
			out.append(c)
		out.append_array(_all_meshes(c))
	return out

func _to_ancestor(node: Node3D, ancestor: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != ancestor:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t

func _mesh_vertices(mi: MeshInstance3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	if mi.mesh == null:
		return out
	for surf in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(surf)
		if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			out.append_array(arrays[Mesh.ARRAY_VERTEX])
	return out

func _mesh_tri_indices(mi: MeshInstance3D) -> PackedInt32Array:
	var out := PackedInt32Array()
	if mi.mesh == null:
		return out
	for surf in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(surf)
		if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
			out.append_array(arrays[Mesh.ARRAY_INDEX])
	return out

func _is_translucent(mi: MeshInstance3D) -> bool:
	var m: Variant = mi.material_override
	if m is StandardMaterial3D:
		var sm := m as StandardMaterial3D
		return sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and sm.albedo_color.a < 0.6
	return false

func _mesh_local_aabb(mi: MeshInstance3D) -> AABB:
	var verts := _mesh_vertices(mi)
	if verts.is_empty():
		return AABB(Vector3.ZERO, Vector3.ZERO)
	var lo := verts[0]
	var hi := verts[0]
	for v in verts:
		lo = Vector3(minf(lo.x, v.x), minf(lo.y, v.y), minf(lo.z, v.z))
		hi = Vector3(maxf(hi.x, v.x), maxf(hi.y, v.y), maxf(hi.z, v.z))
	return AABB(lo, hi - lo)

func _legacy_face_clearance(rig: CatRig) -> Array:
	# Legacy-skeleton eye window: uses the real painted eye positions (KittenBody.eye_window_rig,
	# morphed through the Head bone), in rig-local coordinates, and ignores translucent lenses.
	var out: Array = []
	var kb := rig.legacy_body as KittenBody
	if kb == null:
		return out
	var win := kb.eye_window_rig()
	var eyes: Array = win["eyes"]
	var rx := float(win["rx"])
	var ry := float(win["ry"])
	var ez := float(win["z"])
	for slot_key in ["head", "eyes"]:
		var sn: Node3D = rig.cosmetic_slots.get(slot_key, null)
		if sn == null:
			continue
		for mi in _all_meshes(sn):
			if _is_translucent(mi):
				continue
			var xf := _to_ancestor(mi, rig)
			var verts := _mesh_vertices(mi)
			if verts.is_empty():
				continue
			var tv := PackedVector3Array()
			tv.resize(verts.size())
			var lo := Vector3(9999, 9999, 9999)
			var hi := Vector3(-9999, -9999, -9999)
			for i in verts.size():
				var p := xf * verts[i]
				tv[i] = p
				lo = Vector3(minf(lo.x, p.x), minf(lo.y, p.y), minf(lo.z, p.z))
				hi = Vector3(maxf(hi.x, p.x), maxf(hi.y, p.y), maxf(hi.z, p.z))
			var hit_any := false
			for e in eyes:
				if hi.x > e.x - rx and lo.x < e.x + rx and hi.y > e.y - ry and lo.y < e.y + ry and lo.z < ez - 0.024:
					hit_any = true
			if not hit_any:
				continue
			var samples := PackedVector3Array()
			samples.append_array(tv)
			var idx := _mesh_tri_indices(mi)
			if idx.size() >= 3:
				for t in range(0, idx.size() - 2, 3):
					samples.append((tv[idx[t]] + tv[idx[t + 1]] + tv[idx[t + 2]]) / 3.0)
			else:
				for t in range(0, tv.size() - 2, 3):
					samples.append((tv[t] + tv[t + 1] + tv[t + 2]) / 3.0)
			var bad := false
			for p in samples:
				if p.z >= ez - 0.024:
					continue
				for e in eyes:
					var dx: float = (p.x - e.x) / rx
					var dy: float = (p.y - e.y) / ry
					if dx * dx + dy * dy < 1.0:
						bad = true
						break
				if bad:
					break
			if bad:
				out.append("%s mesh '%s' has opaque geometry in the legacy eye window near %s (eye z=%.3f)" % [slot_key, str(mi.name), str(lo), ez])
	return out

func _face_clearance_violations(rig: CatRig) -> Array:
	if rig.legacy_body != null:
		return _legacy_face_clearance(rig)
	var out: Array = []
	var hp := rig.head_pivot
	if hp == null:
		return out
	var hs := float(rig.cat_def.get("head_scale", 1.0)) if rig.cat_def is Dictionary else 1.0
	var eyes := [Vector3(-EYE_X * hs, EYE_Y, EYE_Z), Vector3(EYE_X * hs, EYE_Y, EYE_Z)]
	for slot_key in ["head", "eyes"]:
		var sn: Node3D = rig.cosmetic_slots.get(slot_key, null)
		if sn == null:
			continue
		for mi in _all_meshes(sn):
			if _is_translucent(mi):
				continue
			var xf := _to_ancestor(mi, hp)
			var verts := _mesh_vertices(mi)
			if verts.is_empty():
				continue
			var lo := Vector3(9999, 9999, 9999)
			var hi := Vector3(-9999, -9999, -9999)
			var tv := PackedVector3Array()
			tv.resize(verts.size())
			for i in verts.size():
				var p := xf * verts[i]
				tv[i] = p
				lo = Vector3(minf(lo.x, p.x), minf(lo.y, p.y), minf(lo.z, p.z))
				hi = Vector3(maxf(hi.x, p.x), maxf(hi.y, p.y), maxf(hi.z, p.z))
			# quick reject: AABB must intersect at least one eye window box
			var hit_any := false
			for e in eyes:
				if hi.x > e.x - EYE_KEEPOUT_RX and lo.x < e.x + EYE_KEEPOUT_RX and hi.y > e.y - EYE_KEEPOUT_RY and lo.y < e.y + EYE_KEEPOUT_RY and lo.z < EYE_KEEPOUT_Z:
					hit_any = true
			if not hit_any:
				continue
			# sample all vertices + triangle centroids
			var samples := PackedVector3Array()
			samples.append_array(tv)
			var idx := _mesh_tri_indices(mi)
			if idx.size() >= 3:
				for t in range(0, idx.size() - 2, 3):
					samples.append((tv[idx[t]] + tv[idx[t + 1]] + tv[idx[t + 2]]) / 3.0)
			else:
				for t in range(0, tv.size() - 2, 3):
					samples.append((tv[t] + tv[t + 1] + tv[t + 2]) / 3.0)
			var bad := false
			for p in samples:
				if p.z >= EYE_KEEPOUT_Z:
					continue
				for e in eyes:
					var dx: float = (p.x - e.x) / EYE_KEEPOUT_RX
					var dy: float = (p.y - e.y) / EYE_KEEPOUT_RY
					if dx * dx + dy * dy < 1.0:
						bad = true
						break
				if bad:
					break
			if bad:
				out.append("%s mesh '%s' has opaque geometry in the eye window near %s" % [slot_key, str(mi.name), str(lo)])
	return out

func _eye_lenses_cover(rig: CatRig) -> bool:
	if rig.legacy_body != null:
		var kb := rig.legacy_body as KittenBody
		var snl: Node3D = rig.cosmetic_slots.get("eyes", null)
		if kb == null or snl == null:
			return false
		var winl := kb.eye_window_rig()
		var eyesl: Array = winl["eyes"]
		var ezl := float(winl["z"])
		var coveredl := [false, false]
		for mi in _all_meshes(snl):
			if not _is_translucent(mi):
				continue
			var xfl := _to_ancestor(mi, rig)
			var vertsl := _mesh_vertices(mi)
			if vertsl.is_empty():
				continue
			var lol := Vector3(9999, 9999, 9999)
			var hil := Vector3(-9999, -9999, -9999)
			for v in vertsl:
				var p := xfl * v
				lol = Vector3(minf(lol.x, p.x), minf(lol.y, p.y), minf(lol.z, p.z))
				hil = Vector3(maxf(hil.x, p.x), maxf(hil.y, p.y), maxf(hil.z, p.z))
			for ei in 2:
				var e: Vector3 = eyesl[ei]
				if e.x >= lol.x and e.x <= hil.x and e.y >= lol.y and e.y <= hil.y and lol.z < ezl - 0.018:
					coveredl[ei] = true
		return coveredl[0] and coveredl[1]
	var hp := rig.head_pivot
	var sn: Node3D = rig.cosmetic_slots.get("eyes", null)
	if hp == null or sn == null:
		return false
	var hs := float(rig.cat_def.get("head_scale", 1.0)) if rig.cat_def is Dictionary else 1.0
	var eyes := [Vector3(-EYE_X * hs, EYE_Y, EYE_Z), Vector3(EYE_X * hs, EYE_Y, EYE_Z)]
	var covered := [false, false]
	for mi in _all_meshes(sn):
		if not _is_translucent(mi):
			continue
		var xf := _to_ancestor(mi, hp)
		var verts := _mesh_vertices(mi)
		if verts.is_empty():
			continue
		var lo := Vector3(9999, 9999, 9999)
		var hi := Vector3(-9999, -9999, -9999)
		for v in verts:
			var p := xf * v
			lo = Vector3(minf(lo.x, p.x), minf(lo.y, p.y), minf(lo.z, p.z))
			hi = Vector3(maxf(hi.x, p.x), maxf(hi.y, p.y), maxf(hi.z, p.z))
		for ei in 2:
			var e: Vector3 = eyes[ei]
			if e.x >= lo.x and e.x <= hi.x and e.y >= lo.y and e.y <= hi.y and lo.z < EYE_Z - 0.03:
				covered[ei] = true
	return covered[0] and covered[1]

func _envelope_extents(rig: CatRig) -> Array:
	# Vertex-accurate rig-local extents of all cosmetic meshes.
	var lo := Vector3(9999, 9999, 9999)
	var hi := Vector3(-9999, -9999, -9999)
	for slot_name in rig.cosmetic_slots.keys():
		var sn: Node3D = rig.cosmetic_slots[slot_name]
		for mi in _all_meshes(sn):
			var xf := _to_ancestor(mi, rig)
			for v in _mesh_vertices(mi):
				var p := xf * v
				lo = Vector3(minf(lo.x, p.x), minf(lo.y, p.y), minf(lo.z, p.z))
				hi = Vector3(maxf(hi.x, p.x), maxf(hi.y, p.y), maxf(hi.z, p.z))
	return [lo, hi]

# ===========================================================================
# Contact-sheet capture (windowed on hidden desktop; SubViewport renders)
# ===========================================================================

func _write_text(name: String, text: String) -> void:
	var path := _out_abs.path_join(name)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()

func _write_json(name: String, data: Dictionary) -> void:
	_write_text(name, JSON.stringify(data, "\t") + "\n")

func _run_capture() -> void:
	print("COSMETIC_CAPTURE_START %s display=%s renderer=%s" % [_now_iso(), DisplayServer.get_name(), str(RenderingServer.get_video_adapter_name())])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_cap_out))
	var t0 := Time.get_ticks_msec()
	var cats: Array = []
	for c in _cap_cats.split(",", false):
		cats.append(c.strip_edges())
	if _cap_sheet == "all" or _cap_sheet == "sets":
		for cid in cats:
			await _capture_sets_sheet(str(cid))
	if _cap_sheet == "all" or _cap_sheet == "pieces":
		await _capture_pieces_sheet(0, 13, "pieces-1.png", "pieces 1–13 · catalog order")
		await _capture_pieces_sheet(13, 26, "pieces-2.png", "pieces 14–26 · catalog order")
	print("COSMETIC_CAPTURE_DONE files=%s elapsed_ms=%d" % [JSON.stringify(_cap_files), Time.get_ticks_msec() - t0])
	_write_json("capture_manifest.json", {
		"generated_at": _now_iso(),
		"godot": str(Engine.get_version_info().get("string", "")),
		"renderer": str(RenderingServer.get_video_adapter_name()),
		"files": _cap_files,
		"cats": cats,
		"note": "Rendered on a dedicated hidden Windows desktop via tools/hidden_run.ps1; no visible window.",
	})
	get_tree().quit(0)

func _capture_sets_sheet(cat_id: String) -> void:
	var cat_def: Dictionary = Catalog.cat(cat_id)
	if cat_def.is_empty():
		print("CAPTURE_SKIP unknown cat ", cat_id)
		return
	var cols := 4
	var rows := 3
	var cell_w := 1.95
	var cell_h := 1.8
	var title_h := 0.45
	var world_h := title_h + rows * cell_h
	var world_w := cols * cell_w
	var px_w := 2400
	var px_h := int(round(px_w * world_h / world_w))
	var stage := _make_stage(px_w, px_h, world_w, world_h)
	var vp: SubViewport = stage["vp"]
	var world: Node3D = stage["world"]
	var sets: Array = Catalog.COSTUME_SETS
	for i in sets.size():
		var s: Dictionary = sets[i]
		var col := i % cols
		var row := i / cols
		var cell_cx := -world_w * 0.5 + (float(col) + 0.5) * cell_w
		var cell_top := world_h - title_h - float(row) * cell_h
		var base_y := cell_top - 1.42
		var equipped := _equip_set(s)
		for view_i in 2:
			var front := view_i == 0
			var x := cell_cx + (-0.5 if front else 0.5)
			var rig := CatBuilder.build(cat_def, {"equipped": equipped})
			world.add_child(rig)
			rig.position = Vector3(x, base_y, 0.0)
			rig.rotation.y = PI if front else 0.0
			_add_blob_shadow(world, x, base_y + 0.004, 0.0)
			MeshKit.label(world, "FRONT" if front else "BACK", Vector3(x, base_y - 0.115, 0.55), 0.046, Color("#6B5746"), Vector3.ZERO, 0, Color("#EAD6BC"), true, true)
		_add_shelf(world, cell_cx, base_y - 0.035, 0.0)
		MeshKit.label(world, "%d · %s" % [i + 1, str(s["name"])], Vector3(cell_cx, cell_top - 0.145, 0.6), 0.086, Color("#3E241C"), Vector3.ZERO, 0, Color("#F2E2CA"), true, true)
	MeshKit.label(world, "COSTUME SETS · %s" % str(cat_def["name"]).to_upper(), Vector3(0.0, world_h - title_h * 0.5 - 0.01, 0.8), 0.155, Color("#3E241C"), Vector3.ZERO, 0, Color("#F2E2CA"), true, true)
	MeshKit.label(world, "front & back · 12 sets · 26 original pieces · Kitten Tower", Vector3(0.0, 0.115, 0.8), 0.060, Color("#7A6250"), Vector3.ZERO, 0, Color("#EAD6BC"), false, true)
	for k in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var img: Image = vp.get_texture().get_image()
	var fname := "sets-%s.png" % cat_id
	var path := ProjectSettings.globalize_path(_cap_out).path_join(fname)
	var err := img.save_png(path)
	print("CAPTURE_SHEET %s size=%s err=%s" % [path, str(img.get_size()), str(err)])
	if err == OK:
		_cap_files.append(fname)
	_free_stage(stage)
	await get_tree().process_frame

func _capture_pieces_sheet(start: int, end: int, fname: String, subtitle: String) -> void:
	var cat_def: Dictionary = Catalog.cat("tigrou")
	var cols := 4
	var rows := 4
	var cell_w := 1.95
	var cell_h := 1.8
	var title_h := 0.45
	var world_h := title_h + rows * cell_h
	var world_w := cols * cell_w
	var px_w := 2400
	var px_h := int(round(px_w * world_h / world_w))
	var stage := _make_stage(px_w, px_h, world_w, world_h)
	var vp: SubViewport = stage["vp"]
	var world: Node3D = stage["world"]
	var piece_ids: Array = EXPECTED_PIECES.slice(start, end)
	for i in piece_ids.size():
		var pid := str(piece_ids[i])
		var piece: Dictionary = Catalog.PIECE_BY_ID[pid]
		var col := i % cols
		var row := i / cols
		var cell_cx := -world_w * 0.5 + (float(col) + 0.5) * cell_w
		var cell_top := world_h - title_h - float(row) * cell_h
		var base_y := cell_top - 1.42
		var equipped := {"head": "", "eyes": "", "body": "", "back": "", "paws": ""}
		equipped[str(piece["slot"])] = pid
		for view_i in 2:
			var front := view_i == 0
			var x := cell_cx + (-0.5 if front else 0.5)
			var rig := CatBuilder.build(cat_def, {"equipped": equipped})
			world.add_child(rig)
			rig.position = Vector3(x, base_y, 0.0)
			rig.rotation.y = PI if front else 0.0
			_add_blob_shadow(world, x, base_y + 0.004, 0.0)
			MeshKit.label(world, "FRONT" if front else "BACK", Vector3(x, base_y - 0.115, 0.55), 0.042, Color("#6B5746"), Vector3.ZERO, 0, Color("#EAD6BC"), true, true)
		_add_shelf(world, cell_cx, base_y - 0.035, 0.0)
		MeshKit.label(world, "%s · %s" % [str(piece["name"]), str(piece["slot"])], Vector3(cell_cx, cell_top - 0.145, 0.6), 0.072, Color("#3E241C"), Vector3.ZERO, 0, Color("#F2E2CA"), true, true)
	# legend cells for the unused spots
	var legend_start := piece_ids.size()
	var legends := [
		"26 pieces · 5 slots",
		"HEAD 11 · EYES 3\nBODY 4 · BACK 6 · PAWS 2",
		"Paw pieces mirror\nonto both front paws",
	]
	for li in legends.size():
		var idx := legend_start + li
		if idx >= cols * rows:
			break
		var col2 := idx % cols
		var row2 := idx / cols
		var cx2 := -world_w * 0.5 + (float(col2) + 0.5) * cell_w
		var top2 := world_h - title_h - float(row2) * cell_h
		MeshKit.label(world, str(legends[li]), Vector3(cx2, top2 - 0.9, 0.4), 0.085, Color("#8A7462"), Vector3.ZERO, 0, Color("#F4E8D6"), false, true)
	MeshKit.label(world, "INDIVIDUAL PIECES · %s" % subtitle.to_upper(), Vector3(0.0, world_h - title_h * 0.5 - 0.01, 0.8), 0.140, Color("#3E241C"), Vector3.ZERO, 0, Color("#F2E2CA"), true, true)
	MeshKit.label(world, "Tigrou · front & back · each piece shown alone on the model · Kitten Tower", Vector3(0.0, 0.115, 0.8), 0.058, Color("#7A6250"), Vector3.ZERO, 0, Color("#EAD6BC"), false, true)
	for k in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var img: Image = vp.get_texture().get_image()
	var path := ProjectSettings.globalize_path(_cap_out).path_join(fname)
	var err := img.save_png(path)
	print("CAPTURE_SHEET %s size=%s err=%s" % [path, str(img.get_size()), str(err)])
	if err == OK:
		_cap_files.append(fname)
	_free_stage(stage)
	await get_tree().process_frame

func _make_stage(px_w: int, px_h: int, world_w: float, world_h: float) -> Dictionary:
	var vp := SubViewport.new()
	vp.name = "CaptureViewport"
	vp.size = Vector2i(px_w, px_h)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	vp.transparent_bg = false
	add_child(vp)
	var world := Node3D.new()
	world.name = "Stage"
	vp.add_child(world)
	# Environment
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#EAD6BC")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#FFF0DF")
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.94
	env.glow_enabled = false
	env.ssao_enabled = true
	env.ssao_radius = 0.5
	env.ssao_intensity = 1.3
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	# Key + fill lights
	var key := DirectionalLight3D.new()
	key.light_color = Color("#FFF2DF")
	key.light_energy = 1.08
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 30.0
	key.shadow_bias = 0.03
	key.directional_shadow_blend_splits = true
	world.add_child(key)
	key.look_at_from_position(Vector3(-4.5, world_h * 0.75 + 3.0, 9.0), Vector3(0.0, world_h * 0.48, 0.0), Vector3.UP)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("#EAF2FF")
	fill.light_energy = 0.20
	fill.shadow_enabled = false
	world.add_child(fill)
	fill.look_at_from_position(Vector3(6.0, world_h * 0.7 + 2.0, 6.0), Vector3(0.0, world_h * 0.45, 0.0), Vector3.UP)
	# Orthographic contact-sheet camera
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = world_h
	cam.near = 0.05
	cam.far = 60.0
	cam.current = true
	world.add_child(cam)
	cam.position = Vector3(0.0, world_h * 0.5, 14.0)
	cam.rotation = Vector3.ZERO
	return {"vp": vp, "world": world, "cam": cam}

func _free_stage(stage: Dictionary) -> void:
	var vp: SubViewport = stage["vp"]
	if vp != null and is_instance_valid(vp):
		vp.queue_free()

func _add_shelf(world: Node3D, x: float, y: float, z: float) -> void:
	var m := MeshKit.mat(Color("#FFF7EA"), {"roughness": 0.55, "specular": 0.35, "rim": 0.2, "rim_tint": 0.5})
	var mi := MeshKit.cylinder(world, Vector3(x, y, z), 0.64, 0.07, m, Vector3.ZERO, 0.66, 40)
	mi.scale = Vector3(1.0, 1.0, 0.62)
	# accent rim
	var m2 := MeshKit.mat(Color("#E7D2BA"), {"roughness": 0.7, "specular": 0.25})
	var rim := MeshKit.torus(world, Vector3(x, y + 0.028, z), 0.60, 0.665, m2)
	rim.scale = Vector3(1.0, 1.0, 0.62)
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _add_blob_shadow(world: Node3D, x: float, y: float, z: float) -> void:
	var m := MeshKit.mat(Color("#3A2618"), {"roughness": 0.9, "transparent": true, "alpha": 0.18})
	var mi := MeshKit.cylinder(world, Vector3(x, y, z + 0.01), 0.245, 0.004, m, Vector3.ZERO, 0.245, 28, false)
	mi.scale = Vector3(1.0, 1.0, 0.82)
