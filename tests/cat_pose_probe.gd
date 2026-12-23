extends Node
## Determines Skeleton3D pose composition (rest * pose vs pose * rest, pos additive) for
## the Scuba pose layer and manual anchor sync.

func _ready() -> void:
	await get_tree().process_frame
	var ps := load(KittenBody.GLB_PATH) as PackedScene
	var inst := ps.instantiate() as Node3D
	add_child(inst)
	var sk := inst.find_child("Skeleton3D", true, false) as Skeleton3D
	await get_tree().process_frame
	var fi := sk.find_bone("Fore1")
	var pi := sk.find_bone("Paw1")
	var si := sk.find_bone("Spine")
	var methods := []
	for m in ClassDB.class_get_method_list("Skeleton3D"):
		if str(m["name"]).contains("global") or str(m["name"]).contains("update") or str(m["name"]).contains("advance"):
			methods.append(str(m["name"]))
	print("METHODS ", methods)
	sk.reset_bone_poses()
	await get_tree().process_frame
	var g0 := sk.get_bone_global_pose(pi)
	var r_f := sk.get_bone_rest(fi)
	var r_p := sk.get_bone_rest(pi)
	print("REST paw=", g0.origin, " fore=", sk.get_bone_global_pose(fi).origin)
	var q := Quaternion(Vector3(0, 0, 1), 0.6)
	sk.set_bone_pose_rotation(fi, q)
	await get_tree().process_frame
	var g1 := sk.get_bone_global_pose(fi)
	var g1p := sk.get_bone_global_pose(pi)
	print("AFTER FRAME Fore1 rot=", g1.basis.get_rotation_quaternion(), " paw=", g1p.origin)
	# candidate: local = rest * pose where pose basis = q
	var candA := r_f * Transform3D(Basis(q), Vector3.ZERO)
	var candB := Transform3D(Basis(q), Vector3.ZERO) * r_f
	print("candA fore basis=", candA.basis.get_rotation_quaternion(), " candB=", candB.basis.get_rotation_quaternion())
	# Does set_bone_pose_rotation replace rest rotation? Try pose rotation of REST-1 for world delta test
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(fi, Quaternion(Vector3(0, 0, 1), 0.0))
	await get_tree().process_frame
	print("reset again paw=", sk.get_bone_global_pose(pi).origin)
	# apply world-delta using Rrest^T axis directly as pose rotation
	var rrest := g0.basis.orthonormalized()
	sk.set_bone_pose_rotation(fi, Quaternion(rrest.transposed() * Vector3(1, 0, 0), 0.8))
	await get_tree().process_frame
	print("worldX via pose=Quat(Rrest^T X,0.8): paw=", sk.get_bone_global_pose(pi).origin, " fore rot=", sk.get_bone_global_pose(fi).basis.get_rotation_quaternion())
	# alternative: pose = rest_local^-1 * delta * rest_local
	sk.reset_bone_poses()
	var rl := r_f.basis.get_rotation_quaternion()
	sk.set_bone_pose_rotation(fi, rl.inverse() * Quaternion(rrest.transposed() * Vector3(1, 0, 0), 0.8) * rl)
	await get_tree().process_frame
	print("worldX via rest-conjugate: paw=", sk.get_bone_global_pose(pi).origin, " fore rot=", sk.get_bone_global_pose(fi).basis.get_rotation_quaternion())
	# root position offset test
	sk.reset_bone_poses()
	var r0 := sk.get_bone_pose_position(0)
	sk.set_bone_pose_position(0, r0 + Vector3(0, -0.03, 0))
	await get_tree().process_frame
	print("root pose pos = rest-0.03 -> head=", sk.get_bone_global_pose(sk.find_bone("Head")).origin)
	# time-dependent: set pose, read immediately without frame
	sk.reset_bone_poses()
	await get_tree().process_frame
	sk.set_bone_pose_rotation(fi, q)
	print("IMMEDIATE after set: fore=", sk.get_bone_global_pose(fi).origin, " paw=", sk.get_bone_global_pose(pi).origin)
	get_tree().quit(0)
