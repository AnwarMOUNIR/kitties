"""Pose helpers for the cat3 clean rig (armature-space FK, two-bone arm IK, paw placement).

Coordinate convention (Blender, rest): Z up, +Y = cat's face/front, +X = cat's left (viewer's left
when looking at the front of the cat). Units = metres, model height 0.70 m.
All "delta" rotations are about the armature rest axes and are applied in the parent's current
frame (standard FK): Blender matrix_basis = R_rest^-1 @ D @ R_rest.
"""
import bpy, math
from mathutils import Vector, Matrix, Quaternion

X = Vector((1, 0, 0))
Y = Vector((0, 1, 0))
Z = Vector((0, 0, 1))


def rot(axis, angle):
    return Quaternion(Vector(axis).normalized(), angle)


def qmul(*qs):
    out = Quaternion()
    for q in qs:
        out = out @ q
    return out


def reset_pose(arm):
    for pb in arm.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.scale = (1, 1, 1)
    bpy.context.view_layer.update()


def _update():
    bpy.context.view_layer.update()


def rest_rot(arm, bone):
    return arm.data.bones[bone].matrix_local.to_quaternion()


def rest_head(arm, bone):
    return arm.data.bones[bone].head_local.copy()


def rest_tail(arm, bone):
    return arm.data.bones[bone].tail_local.copy()


def natural_head(arm, bone):
    """Armature-space head position of `bone` given the current pose of its parents (bone itself
    not yet modified / reset)."""
    _update()
    return arm.pose.bones[bone].matrix.translation.copy()


def set_delta(arm, bone, D, offset=None, scale=None):
    """Set bone global orientation = D @ rest orientation, pivoting at its (posed-parent) head
    plus optional armature-space offset. `D` may be a Quaternion or None."""
    pb = arm.pose.bones[bone]
    R = rest_rot(arm, bone)
    P = natural_head(arm, bone)
    if offset is not None:
        P = P + Vector(offset)
    Q = R if D is None else (D @ R)
    m = Matrix.Translation(P) @ Q.to_matrix().to_4x4()
    if scale is not None:
        # local scale in bone space: M = T @ R @ S_local  (only supports uniform/simple scale)
        S = Matrix.Diagonal((scale if isinstance(scale, (tuple, list)) else (scale, scale, scale))).to_4x4()
        m = m @ S
    pb.matrix = m
    _update()
    return P


def aim_bone(arm, bone, direction, head_pos=None, twist=0.0):
    """Point the bone's +Y axis (head->tail) along armature-space `direction`, with the head at
    head_pos (default: natural posed head). Keeps rest roll (plus optional twist about dir)."""
    pb = arm.pose.bones[bone]
    R = rest_rot(arm, bone)
    rest_dir = (R @ Y).normalized()
    d = Vector(direction).normalized()
    Q = rest_dir.rotation_difference(d)
    if abs(twist) > 1e-9:
        Q = Quaternion(d, twist) @ Q
    P = natural_head(arm, bone) if head_pos is None else Vector(head_pos)
    pb.matrix = Matrix.Translation(P) @ (Q @ R).to_matrix().to_4x4()
    _update()
    return P + d * arm.data.bones[bone].length


def two_bone_ik(S, W, L1, L2, pole):
    """Return (elbow_pos, dir1, dir2) for a 2-bone chain from S to wrist W with pole hint."""
    v = W - S
    d = max(1e-5, min(v.length, L1 + L2 - 1e-4))
    dn = v.normalized()
    cosA = max(-1.0, min(1.0, (L1 * L1 + d * d - L2 * L2) / (2.0 * L1 * d)))
    A = math.acos(cosA)
    p = Vector(pole) - dn * Vector(pole).dot(dn)
    if p.length < 1e-5:
        p = Vector((0, 0, 1)) - dn * dn.z
    p.normalize()
    d1 = dn * math.cos(A) + p * math.sin(A)
    E = S + d1 * L1
    d2 = (S + dn * d - E).normalized()
    return E, d1, d2


def place_paw(arm, upper, lower, paw_center_rest, target, shoulder_shift=(0, 0, 0),
              pole=(-1, 0.2, -0.6), twist=0.0, max_reach=0.119, fix_shoulder=True):
    """Two-bone IK placement of the rigid paw cluster centred (at rest) at `paw_center_rest`.
    - arm root = natural posed head of `upper` + shoulder_shift; if the target is out of reach the
      root slides toward it so the hand still reaches (the root sits inside the torso silhouette).
    - paw orientation follows the lower bone direction plus optional twist about it.
    Returns dict with reached paw centre and shoulder position."""
    _update()
    R_u = rest_rot(arm, upper)
    R_l = rest_rot(arm, lower)
    u_dir = (R_u @ Y).normalized()
    l_dir = (R_l @ Y).normalized()
    L1 = arm.data.bones[upper].length
    L2 = arm.data.bones[lower].length
    head_u_rest = rest_head(arm, upper)
    head_l_rest = rest_head(arm, lower)
    tail_l_rest = rest_tail(arm, lower)
    C0 = Vector(paw_center_rest)
    S = natural_head(arm, upper) + Vector(shoulder_shift)
    T = Vector(target)
    if fix_shoulder:
        v = T - S
        if v.length > max_reach:
            S = T - v.normalized() * max_reach
    v_rest_center = C0 - head_l_rest
    Q2 = Quaternion()
    E = S
    d1 = u_dir
    d2 = l_dir
    Wt = T
    for _ in range(12):
        # current target for the paw bone tail so that the paw cluster centre lands on T
        Wt = T - Q2 @ (C0 - tail_l_rest)
        E, d1, d2 = two_bone_ik(S, Wt, L1, L2, pole)
        Q2 = l_dir.rotation_difference(d2)
        if abs(twist) > 1e-9:
            Q2 = Quaternion(d2, twist) @ Q2
    Q1 = u_dir.rotation_difference(d1)
    pb_u = arm.pose.bones[upper]
    pb_l = arm.pose.bones[lower]
    pb_u.matrix = Matrix.Translation(S) @ (Q1 @ R_u).to_matrix().to_4x4()
    _update()
    pb_l.matrix = Matrix.Translation(E) @ (Q2 @ R_l).to_matrix().to_4x4()
    _update()
    reach = (T - S).length
    paw_actual = E + Q2 @ (C0 - head_l_rest)
    return {"S": S, "E": E, "paw": paw_actual, "reach": reach, "miss": (paw_actual - T).length}


def pose_head_point(arm, bone, rest_point):
    """Where a rest-space point rigidly attached to `bone` ends up in the current pose."""
    pb = arm.pose.bones[bone]
    R = rest_rot(arm, bone)
    h = rest_head(arm, bone)
    return pb.matrix.translation + (pb.matrix.to_quaternion() @ R.inverted()) @ (Vector(rest_point) - h)
