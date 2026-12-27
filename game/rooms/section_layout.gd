class_name SectionLayout
extends RefCounted
## Endless tower route layout (fourth pass): ONE continuous perimeter ring per
## logical section, hugging the room's edges with turns at the corners.
## Route order: start pad (front-left) -> left lane (-Z) -> back-left corner ->
## back lane (+X) -> back-right corner -> right lane (+Z) -> front-right corner ->
## front lane (-X) -> boundary pad at front-left (= next section's start pad).
## All decks are yaw-aligned to the lane they sit on; bigger landings per section
## (props scaled 1.20-1.32x visual+collider, pads 1.20x) packed by a SAT-validated
## ring planner (redo-state/endless/ring_planner.py) with >= 0.10 m edge gaps.
## Vertical: START_TOP_Y + RISE*(i+1), RISE 0.50, band height BAND_H 6.5 m.

const ROOM_BOUNDS := AABB(Vector3(-5.5, 0.0, -7.0), Vector3(11.0, 11.5, 13.9))
const START_TOP_Y := 0.55
const STEP_RISE := 0.50
const BAND_H := 6.50
const STEPS_PER_SECTION := 13
const MID_IDX := 6
const MID_PAD_SCALE := 1.20
const PAD_SCALE := 1.20
const START_SIZE := Vector2(2.36 * 1.20, 1.66 * 1.20)
const EXIT_SIZE := Vector2(2.82 * 1.20, 2.02 * 1.20)
const MID_SIZE := Vector2(2.96 * 1.20, 2.16 * 1.20)
const MID_SIZE_PLAIN := Vector2(2.66 * 1.20, 1.92 * 1.20)

## Authored landing footprints (visible top deck w x d, unscaled) per family/variant.
## tests/feel_smoke + ring planner validate these against built PropFactory.top_size.
const FOOTPRINTS := {
	"bee-jellies-honey/bee-jelly-hop-pads": Vector2(2.16, 1.76), "bee-jellies-honey/bee-parade-ledge": Vector2(2.46, 1.46),
	"bee-jellies-honey/comb-ramp": Vector2(2.42, 1.86), "bee-jellies-honey/honey-dipper-bridge": Vector2(2.40, 1.56),
	"boba-jelly/boba-cup": Vector2(2.04, 2.04), "boba-jelly/pearl-jelly-pad": Vector2(2.36, 1.74),
	"boba-jelly/pearl-pool-bridge": Vector2(2.56, 1.58), "boba-jelly/sparkling-jelly-steps": Vector2(2.34, 1.72),
	"boiler-hot-plates/final-boiler-door-step": Vector2(2.44, 1.64), "boiler-hot-plates/ladle-relay": Vector2(2.34, 1.56),
	"boiler-hot-plates/moving-boiler-plate": Vector2(2.30, 1.60), "boiler-hot-plates/staggered-heat-plate-path": Vector2(2.40, 1.70),
	"boiler-steam-valves/boiler-ledge": Vector2(2.46, 1.56), "boiler-steam-valves/furnace-grate": Vector2(2.34, 1.62),
	"boiler-steam-valves/steam-pulse-platform": Vector2(2.06, 2.06), "boiler-steam-valves/valve-wheel-turn": Vector2(2.34, 1.62),
	"crayon-stair/crayon-cluster-crossing": Vector2(2.16, 1.92), "crayon-stair/crayon-seesaw-log": Vector2(1.62, 2.15),
	"crayon-stair/crayon-stair": Vector2(2.56, 1.44), "crayon-stair/upright-crayon-forest": Vector2(2.36, 1.60),
	"dough-rolling-pin/croissant-switchback": Vector2(2.42, 1.64), "dough-rolling-pin/proofing-dough-pads": Vector2(2.40, 1.68),
	"dough-rolling-pin/rolling-pin-bridge": Vector2(2.44, 1.64), "giant-keyboard/arrow-key-stairs": Vector2(2.24, 1.42),
	"giant-keyboard/full-keyboard-bed": Vector2(2.44, 1.50), "giant-keyboard/letter-key-bridge": Vector2(2.30, 1.40),
	"giant-keyboard/spacebar-enter-step": Vector2(2.44, 1.50), "gummy-wafer-buttons/candy-button-belt": Vector2(2.42, 1.62),
	"gummy-wafer-buttons/gummy-bounce-pad": Vector2(2.34, 1.74), "gummy-wafer-buttons/sprinkle-raft": Vector2(2.38, 1.54),
	"gummy-wafer-buttons/wafer-collapse-relay": Vector2(2.40, 1.72), "heart-chocolate-crack/chocolate-bonbon-stair": Vector2(2.60, 2.00),
	"heart-chocolate-crack/crackable-pink-bar": Vector2(2.30, 1.62), "heart-chocolate-crack/foil-tray": Vector2(2.36, 1.66),
	"heart-chocolate-crack/heart-box-landing-pad": Vector2(2.35, 2.12), "honeycomb-keys/comb-tunnel": Vector2(2.28, 1.44),
	"honeycomb-keys/honey-drop-turn": Vector2(2.36, 1.50), "honeycomb-keys/honey-key-stair": Vector2(2.28, 1.78),
	"honeycomb-keys/honey-letter-bridge": Vector2(2.34, 1.44), "kiwi-cup/kiwi-cup": Vector2(2.02, 2.02),
	"kiwi-cup/kiwi-skin-step": Vector2(2.36, 1.90), "kiwi-cup/kiwi-slice-raft": Vector2(2.78, 1.62),
	"kiwi-cup/kiwi-wedge-ramp": Vector2(2.36, 1.52), "midnight-appliances/chopping-board-raft": Vector2(2.42, 1.52),
	"midnight-appliances/counter-turn": Vector2(2.48, 1.64), "midnight-appliances/swinging-ladle-bridge": Vector2(2.42, 1.56),
	"midnight-appliances/toast-pop-up-pad": Vector2(2.34, 1.46), "playable-piano/black-key-crossing": Vector2(2.10, 1.34),
	"playable-piano/one-octave-bridge": Vector2(2.34, 1.34), "playable-piano/turnaround-pad": Vector2(2.34, 1.34),
	"playable-piano/two-octave-climb": Vector2(2.66, 1.34), "pop-it-panel/pop-it-bridge": Vector2(2.50, 1.72),
	"pop-it-panel/pop-it-stair-panel": Vector2(2.42, 1.58), "pop-it-panel/pop-it-wheel-arch": Vector2(2.05, 1.58),
	"rainbow-discs-planks/disc-stack": Vector2(2.00, 2.00), "rainbow-discs-planks/half-disc-turn": Vector2(2.06, 2.06),
	"rainbow-discs-planks/rainbow-plank-stair": Vector2(2.34, 1.66), "rainbow-discs-planks/round-disc-crossing": Vector2(2.06, 2.06),
	"rainbow-xylophone/rainbow-arch": Vector2(2.20, 1.62), "rainbow-xylophone/split-high-low-scales": Vector2(2.20, 1.62),
	"rainbow-xylophone/xylophone-bridge": Vector2(2.20, 1.62), "rainbow-xylophone/xylophone-stair": Vector2(2.00, 1.62),
	"wooden-close-shell/closing-shell-pad": Vector2(2.22, 1.48), "wooden-close-shell/shell-and-disc-path": Vector2(1.98, 1.48),
	"wooden-close-shell/stacked-double-shell": Vector2(2.22, 1.48), "wrapped-butter/butter-stair-slab": Vector2(2.36, 1.94),
	"wrapped-butter/butter-tower-stack": Vector2(2.46, 1.76), "wrapped-butter/cracked-butter-island": Vector2(2.22, 1.72),
	"wrapped-butter/wrapper-bridge-wedge": Vector2(2.46, 1.54),
}

## Per-section ring plan: property scale (visual+collider), lane X, front/back row z,
## and lane allocation [left, back, right, front] (corner nodes are fixed extras).
const RING_PLANS := {
	0: {"ps": 1.24, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	1: {"ps": 1.24, "X": 3.864, "zF": 4.550, "zB": -5.304, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	2: {"ps": 1.20, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 3.10, "alloc": [2, 2, 3, 2]},
	3: {"ps": 1.30, "X": 3.864, "zF": 4.550, "zB": -5.304, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	4: {"ps": 1.14, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 3.50, "alloc": [2, 2, 3, 2]},
	5: {"ps": 1.30, "X": 3.861, "zF": 4.550, "zB": -5.301, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	6: {"ps": 1.10, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 3.40, "alloc": [2, 2, 3, 2]},
	7: {"ps": 1.32, "X": 3.836, "zF": 4.550, "zB": -5.276, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	8: {"ps": 1.32, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	9: {"ps": 1.32, "X": 3.704, "zF": 4.550, "zB": -5.144, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	10: {"ps": 1.32, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	11: {"ps": 1.30, "X": 3.731, "zF": 4.550, "zB": -5.171, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	12: {"ps": 1.06, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 3.50, "alloc": [2, 2, 3, 2]},
	13: {"ps": 1.24, "X": 3.864, "zF": 4.550, "zB": -5.304, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	14: {"ps": 1.16, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 3.50, "alloc": [2, 2, 3, 2]},
	15: {"ps": 1.22, "X": 3.764, "zF": 4.550, "zB": -5.204, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	16: {"ps": 1.26, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	17: {"ps": 1.32, "X": 3.863, "zF": 4.550, "zB": -5.303, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	18: {"ps": 1.20, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 3.40, "alloc": [2, 2, 3, 2]},
	19: {"ps": 1.32, "X": 3.836, "zF": 4.550, "zB": -5.276, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	20: {"ps": 1.18, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 3.50, "alloc": [2, 2, 3, 2]},
	21: {"ps": 1.26, "X": 3.822, "zF": 4.550, "zB": -5.262, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	22: {"ps": 1.10, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 3.50, "alloc": [2, 2, 3, 2]},
	23: {"ps": 1.28, "X": 3.796, "zF": 4.550, "zB": -5.236, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	24: {"ps": 1.20, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 3.40, "alloc": [2, 2, 3, 2]},
	25: {"ps": 1.26, "X": 3.822, "zF": 4.550, "zB": -5.262, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	26: {"ps": 1.16, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 3.40, "alloc": [2, 2, 3, 2]},
	27: {"ps": 1.28, "X": 3.864, "zF": 4.550, "zB": -5.304, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	28: {"ps": 1.14, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	29: {"ps": 1.30, "X": 3.861, "zF": 4.550, "zB": -5.301, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	30: {"ps": 1.14, "X": 3.684, "zF": 4.550, "zB": -5.124, "zS": 2.95, "alloc": [2, 2, 3, 2]},
	31: {"ps": 1.28, "X": 3.864, "zF": 4.550, "zB": -5.304, "zS": 2.95, "alloc": [2, 2, 3, 2]},
}

static func footprint_for(family: String, variant: String) -> Vector2:
	return FOOTPRINTS.get(family + "/" + variant, Vector2(2.40, 1.70))

static func plan_scale(section_idx: int) -> float:
	return float(RING_PLANS.get(section_idx, {}).get("ps", 1.0))

static func mid_pad_size(section_idx: int, theme_id: String) -> Vector2:
	var has_lounge := _has_lounge(section_idx)
	return Vector2(MID_SIZE.x, MID_SIZE.y) if has_lounge else Vector2(MID_SIZE_PLAIN.x, MID_SIZE_PLAIN.y)

static func _has_lounge(section_idx: int) -> bool:
	if section_idx >= 0 and section_idx < Catalog.total_sections():
		return str(Catalog.SECTIONS[section_idx].get("lounge", "")) != ""
	# endless ordinal beyond the catalog: lounge on every even logical section
	return section_idx % 2 == 0

static func landing_spec(section: Dictionary, slot_idx: int) -> Dictionary:
	## family/variant/landing_index for a non-mid slot (route-order landings, first 11).
	var landings: Array = section.get("landings", [])
	var li := slot_idx if slot_idx < MID_IDX else slot_idx - 1
	li = clampi(li, 0, landings.size() - 1)
	var fam := str(landings[li])
	var fam_def := Catalog.family(fam)
	var variants: Array = fam_def.get("variants", ["default"])
	return {"family": fam, "variant": str(variants[li % variants.size()]), "landing_index": li}

static func build(section: Dictionary) -> Dictionary:
	var sidx := int(section.get("index", 0))
	if sidx < 0 or sidx >= Catalog.total_sections():
		sidx = posmod(sidx, Catalog.total_sections())
	var plan: Dictionary = RING_PLANS.get(sidx, RING_PLANS[0])
	var P := float(plan["ps"])
	# Perimeter wall ledges were removed, so push the platform ring ~0.42 m closer to the walls.
	var X := minf(4.32, float(plan["X"]) + 0.42)
	var zF := minf(5.15, float(plan["zF"]) + 0.42)
	var zB := maxf(-5.75, float(plan["zB"]) - 0.42)
	var zS := float(plan.get("zS", zF))   # start/boundary pad z (moved inward so the opening camera is unclamped)
	var alloc: Array = plan["alloc"]
	var a := int(alloc[0]); var b := int(alloc[1]); var c := int(alloc[2]); var df := int(alloc[3])
	var sw := START_SIZE.x
	var sd := START_SIZE.y
	var mw := MID_SIZE.x if _has_lounge(sidx) else MID_SIZE_PLAIN.x
	var md := MID_SIZE.y if _has_lounge(sidx) else MID_SIZE_PLAIN.y
	# slot footprints (props scaled; mid pad unscaled by P but by PAD_SCALE)
	var w: Array = []; var d: Array = []
	for i in 12:
		if i == MID_IDX:
			w.append(mw); d.append(md)
		else:
			var sp := landing_spec(section, i)
			var fs := footprint_for(str(sp["family"]), str(sp["variant"]))
			w.append(fs.x * P); d.append(fs.y * P)
	# lane slot order
	var order: Array = []
	for i in a: order.append(i)
	order.append(a)                                  # BL corner
	for i in range(a + 1, a + 1 + b): order.append(i) # back lane
	order.append(a + 1 + b)                          # BR corner
	for i in range(a + 2 + b, a + 2 + b + c): order.append(i) # right lane
	order.append(a + 2 + b + c)                      # FR corner
	for i in range(a + 3 + b + c, a + 3 + b + c + df): order.append(i) # front lane
	# node list: start, 12 ordered slots, exit
	var nodes: Array = []
	nodes.append({"x": -X, "z": zS, "yaw": 0.0, "w": sw, "d": sd, "slot": -1})
	var si := 0
	var YAW_N := 0.0
	var YAW_E := -PI * 0.5
	var YAW_S := PI
	var YAW_W := PI * 0.5
	# LEFT lane (-Z at x=-X) — begins just behind the inward start/boundary pad
	var s0 := zS - sd * 0.5
	var eL: float = zB + float(w[order[a]]) * 0.5
	var extL: float = 0.0
	for k in a: extL += float(d[order[k]])
	var gL: float = ((s0 - eL) - extL) / float(a + 1)
	var z: float = s0 - gL
	for k in a:
		var i: int = int(order[k])
		z -= float(d[i]) * 0.5
		nodes.append({"x": -X, "z": z, "yaw": YAW_N, "w": w[i], "d": d[i], "slot": i})
		z -= float(d[i]) * 0.5 + gL
	# BL corner heading +X
	var bl: int = int(order[a])
	nodes.append({"x": -X, "z": zB, "yaw": YAW_E, "w": w[bl], "d": d[bl], "slot": bl})
	# BACK lane (+X at z=zB)
	var bx0: float = -X + float(d[bl]) * 0.5
	var br: int = int(order[a + 1 + b])
	var bx1: float = X - float(w[br]) * 0.5
	var extB: float = 0.0
	for k in range(a + 1, a + 1 + b): extB += float(d[order[k]])
	var gB: float = ((bx1 - bx0) - extB) / float(b + 1)
	var bx: float = bx0 + gB
	for k in range(a + 1, a + 1 + b):
		var i: int = int(order[k])
		bx += float(d[i]) * 0.5
		nodes.append({"x": bx, "z": zB, "yaw": YAW_E, "w": w[i], "d": d[i], "slot": i})
		bx += float(d[i]) * 0.5 + gB
	# BR corner heading +Z
	nodes.append({"x": X, "z": zB, "yaw": YAW_S, "w": w[br], "d": d[br], "slot": br})
	# RIGHT lane (+Z at x=+X)
	var rz0: float = zB + float(d[br]) * 0.5
	var fr: int = int(order[a + 2 + b + c])
	var rz1: float = zF - float(w[fr]) * 0.5
	var extR: float = 0.0
	for k in range(a + 2 + b, a + 2 + b + c): extR += float(d[order[k]])
	var gR: float = ((rz1 - rz0) - extR) / float(c + 1)
	var rz: float = rz0 + gR
	for k in range(a + 2 + b, a + 2 + b + c):
		var i: int = int(order[k])
		rz += float(d[i]) * 0.5
		nodes.append({"x": X, "z": rz, "yaw": YAW_S, "w": w[i], "d": d[i], "slot": i})
		rz += float(d[i]) * 0.5 + gR
	# FR corner heading -X
	nodes.append({"x": X, "z": zF, "yaw": YAW_W, "w": w[fr], "d": d[fr], "slot": fr})
	# FRONT lane (-X at z=zF)
	var fx0: float = X - float(d[fr]) * 0.5
	var fx1: float = -X + sw * 0.5
	var extF: float = 0.0
	for k in range(a + 3 + b + c, a + 3 + b + c + df): extF += float(d[order[k]])
	var gF: float = ((fx0 - fx1) - extF) / float(df + 1)
	var fx: float = fx0 - gF
	for k in range(a + 3 + b + c, a + 3 + b + c + df):
		var i: int = int(order[k])
		fx -= float(d[i]) * 0.5
		nodes.append({"x": fx, "z": zF, "yaw": YAW_W, "w": w[i], "d": d[i], "slot": i})
		fx -= float(d[i]) * 0.5 + gF
	# boundary pad at front-left (= next section's start pad, one band higher)
	nodes.append({"x": -X, "z": zS, "yaw": 0.0, "w": sw, "d": sd, "slot": -1})
	# --- build entries in route order (slots 0..11) -----------------------------
	var by_slot: Dictionary = {}
	for k in range(1, 13):
		by_slot[int(nodes[k]["slot"])] = nodes[k]
	var slots: Array = []
	for i in 12:
		var nd: Dictionary = by_slot[i]
		var is_mid := i == MID_IDX
		var entry := {"type": "mid" if is_mid else "prop", "pos": Vector3(float(nd["x"]), START_TOP_Y + STEP_RISE * float(i + 1), float(nd["z"])), "slot": i}
		if is_mid:
			entry["landing_index"] = -1
		else:
			var sp := landing_spec(section, i)
			entry["family"] = sp["family"]
			entry["variant"] = sp["variant"]
			entry["landing_index"] = sp["landing_index"]
		var yaw := float(nd["yaw"])
		entry["yaw"] = yaw
		# camera yaw convention: heading h = (-sin(yaw), 0, -cos(yaw))
		var h := Vector3(-sin(yaw), 0.0, -cos(yaw))
		entry["heading"] = h
		entry["cam_yaw"] = atan2(h.x, -h.z)
		entry["forward"] = Vector3(sin(entry["cam_yaw"]), 0, -cos(entry["cam_yaw"]))
		slots.append(entry)
	var start_e := {"type": "start", "pos": Vector3(-X, START_TOP_Y, zS), "heading": Vector3(0, 0, -1)}
	_apply_yaw(start_e)
	var exit_e := {"type": "exit", "pos": Vector3(-X, START_TOP_Y + BAND_H, zS), "heading": Vector3(0, 0, -1)}
	_apply_yaw(exit_e)
	# coins: deterministic spread over prop slots, skipping mid pad (same as before)
	var coin_count := int(section.get("coins", 3))
	var candidates: Array = []
	for i in 12:
		if i != MID_IDX:
			candidates.append(i)
	var coin_slots: Array = []
	if candidates.size() > 0:
		for k in coin_count:
			var idx: int = candidates[int(round(float(k) * float(candidates.size() - 1) / float(max(1, coin_count - 1))))]
			if not coin_slots.has(idx):
				coin_slots.append(idx)
	var coins: Array = []
	for ci in coin_slots:
		coins.append({"pos": slots[ci]["pos"] + Vector3(0, 0.62, 0), "slot": ci})
	return {
		"section_id": str(section.get("id", "")),
		"index": sidx,
		"theme": str(section.get("theme", "toy-cupboard")),
		"pattern": int(section.get("pattern", 0)),
		"pattern_name": str(section.get("pattern_name", "")),
		"start": start_e,
		"slots": slots,
		"mid_idx": MID_IDX,
		"exit": exit_e,
		"coins": coins,
		"lounge": str(section.get("lounge", "")),
		"lounge_door": null,
		"bounds": ROOM_BOUNDS,
		"landing_count": 11,
		"jump_count": STEPS_PER_SECTION,
		"band_h": BAND_H,
		"prop_scale": P,
		"ring": {"X": X, "zF": zF, "zB": zB, "alloc": alloc},
	}

static func _apply_yaw(entry: Dictionary) -> void:
	var h: Vector3 = entry["heading"]
	entry["yaw"] = atan2(-h.x, -h.z)
	entry["cam_yaw"] = atan2(h.x, -h.z)
	entry["forward"] = Vector3(sin(entry["cam_yaw"]), 0, -cos(entry["cam_yaw"]))
