extends Node
## Temporary probe: dump prop footprints / state keys / route assignments.

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	print("PROBE_BEGIN")
	# per family/variant footprint + state keys
	for fam in Catalog.PROP_FAMILIES:
		var fid := str(fam.get("id", ""))
		var variants: Array = fam.get("variants", [])
		for vi in variants.size():
			var p: TactileProp = PropFactory.build(fid, str(variants[vi]), str(fam.get("theme", "toy-cupboard")), 0, Vector3(0, 0, -1))
			var cols := ""
			for c in p.colliders:
				var sh: CollisionShape3D = null
				for ch in c.get_children():
					if ch is CollisionShape3D:
						sh = ch
				if sh != null and sh.shape is BoxShape3D:
					cols += " box%.2fx%.2fx%.2f@(%.2f,%.2f,%.2f)" % [(sh.shape as BoxShape3D).size.x, (sh.shape as BoxShape3D).size.y, (sh.shape as BoxShape3D).size.z, c.position.x, c.position.y, c.position.z]
				elif sh != null and sh.shape is CylinderShape3D:
					cols += " cylr%.2fh%.2f@(%.2f,%.2f,%.2f)" % [(sh.shape as CylinderShape3D).radius, (sh.shape as CylinderShape3D).height, c.position.x, c.position.y, c.position.z]
				if c is AnimatableBody3D:
					cols += "[anim]"
			var keys := []
			for k in p.state.keys():
				if not k.begins_with("_"):
					keys.append(k)
			keys.sort()
			print("PROP|", fid, "|", str(variants[vi]), "| top=", p.top_size.x, "x", p.top_size.y, "| cols=", cols, "| state=", ",".join(keys))
			p.free()
	# per-section route target -> family/variant/footprint
	var theme_props := {}
	for idx in Catalog.total_sections():
		var sec: Dictionary = Catalog.SECTIONS[idx]
		var lay: Dictionary = SectionLayout.build(sec)
		var line := "LAYOUT|%d|%s|pattern=%d|start=(%.2f,%.2f,%.2f)|mid=%d" % [idx, sec["id"], int(sec["pattern"]), lay["start"]["pos"].x, lay["start"]["pos"].y, lay["start"]["pos"].z, int(lay["mid_idx"])]
		for sl in lay["slots"]:
			if sl["type"] == "prop":
				line += "|s%d:%s/%s@(%.2f,%.2f,%.2f)yaw%.0f" % [int(sl["slot"]), sl["family"], sl["variant"], sl["pos"].x, sl["pos"].y, sl["pos"].z, rad_to_deg(float(sl["yaw"]))]
			else:
				line += "|s%d:MID@(%.2f,%.2f,%.2f)yaw%.0f" % [int(sl["slot"]), sl["pos"].x, sl["pos"].y, sl["pos"].z, rad_to_deg(float(sl["yaw"]))]
		line += "|exit=(%.2f,%.2f,%.2f)yaw%.0f" % [lay["exit"]["pos"].x, lay["exit"]["pos"].y, lay["exit"]["pos"].z, rad_to_deg(float(lay["exit"]["yaw"]))]
		print(line)
	# adjacent gaps
	print("PROBE_END")
	get_tree().quit(0)
