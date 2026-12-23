extends Node
## Dumps legacy clip bone poses at a few phases to author the Scuba dance pose layer.

func _ready() -> void:
	await get_tree().process_frame
	var def: Dictionary = Catalog.cat("tigrou")
	var kb := KittenBody.new()
	add_child(kb)
	kb.setup(def)
	var names := ["Root", "Hind1", "Hind-1", "Spine", "Fore1", "Paw1", "Fore-1", "Paw-1", "Head", "Tail"]
	for cn in ["idle", "wave", "cheer", "clap", "invite", "pose", "sit", "stretch"]:
		for tt in [0.0, 0.25, 0.5, 0.75]:
			kb.set_pose(cn, tt)
			var out := []
			for i in kb.skeleton.get_bone_count():
				var rest_q: Quaternion = kb._rest_rot[i]
				var q: Quaternion = kb.skeleton.get_bone_pose_rotation(i)
				var d: Quaternion = q * rest_q.inverse()
				var e := d.get_euler()
				var p: Vector3 = kb.skeleton.get_bone_pose_position(i) - (kb._rest_pos[i] as Vector3)
				out.append("%s:r(%.0f,%.0f,%.0f)%s" % [names[i], rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z), (" p(%.3f,%.3f,%.3f)" % [p.x, p.y, p.z]) if p.length() > 0.003 else ""])
			print("CLIP ", cn, " t=", tt, " ", " ".join(out))
	get_tree().quit(0)
