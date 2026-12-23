"""Fourth-pass Scuba choreography for the clean smooth-weighted kitten rig.

2.4 s seamless loop @30fps (frames 0..72, p = frame/72).
  * +X paw (viewer's left): held physically ON the nose. The paw cluster is calibrated in rest
    space, then carried with the posed nose (Head bone) every frame, so it stays pressed on the
    nose/muzzle through the bounce, nod and tilt while both eyes stay clear above it.
  * -X arm (viewer's right): elbow bent, hand raised IN FRONT of the chin/chest and sweeping
    side-to-side in front of the body (outer = beside the right cheek in front, inner = in front
    of the chin), with a wrist twist flick and a slight forward arc at mid-sweep.
  * Body: two soft bounces (dip + sway), hips splay open/close with knee+ankle bends, tail wags
    down the 3-bone chain.
Arm reach uses smooth stretch along Fore*/Paw* local Y (plush stretchy arms); shoulders stay
on the torso (the smooth legacy weights keep the armpit attached, no gaps/tears).
"""
import math
import bpy
from mathutils import Vector, Quaternion
import catpose as cp

# --- rest landmarks (Blender Z-up, +Y front) from the UV->3D bake + texture measurement ----------
NOSE_FRONT = Vector((-0.003, 0.228, 0.534))   # nose surface, front
EYE_L = Vector((-0.043, 0.194, 0.575))        # -X eye centre (viewer's right)
EYE_R = Vector((0.043, 0.194, 0.575))         # +X eye centre (viewer's left)
EYE_RX = 0.021
EYE_RZ = 0.019

# --- nose arm (+X, Fore1/Paw1): calibrated in REST space -------------------------------------
# rest-pose cloud (Paw1-weighted verts): ctr (0.004, 0.257, 0.504), x[-.018,.042], y[.196,.293],
# z[.450,.543]  -> sits on the nose (rest nose 0.228, 0.534) with the top 1 cm above nose centre.
# rest cloud: ctr (-0.004, 0.257, 0.510), x[-.026,.034], y[.190,.299], z[.456,.549] -> the paw
# cupped over the nose (rest nose -0.003, 0.228, 0.534): top 1.5 cm above nose centre, 7 mm below
# the eye whites at rest, 2-7 cm in front of the muzzle.
N_SHIFT = (-0.116, 0.108, 0.026)
N_D1 = (-0.08, 0.90, 0.43)
N_D2 = (-0.80, 0.06, 0.60)
N_S1 = 1.48
N_S2 = 1.28
N_TWIST = 0.0

# --- gesture arm (-X, Fore-1/Paw-1): parameters at OUTER (wave=-1) and INNER (wave=+1) extremes -
# Elbow low/forward in front of the ribs (E ~ (-0.09, 0.25, 0.355)); forearm rises IN FRONT of the
# chest/heart; paw cluster stays in front (y 0.24..0.34) at chest height (z 0.36..0.46) and sweeps
# modestly side-to-side (ctr x -0.11 <-> -0.05; all of the paw remains in front of the torso).
G_OUT = dict(shift=(0.050, 0.168, -0.006), d1=(0.10, 0.94, -0.30), d2=(0.40, 0.40, 0.86))
G_IN = dict(shift=(0.070, 0.160, 0.020), d1=(0.10, 0.94, -0.24), d2=(-0.32, 0.42, 0.86))
G_S1 = 1.42
G_S2 = 1.38
G_TWIST = 0.35          # wrist twist flick (rad) * wave

# --- body -----------------------------------------------------------------------------------
BODY = dict(
    dip=0.028, root_roll=0.038, root_yaw=0.020,
    splay0=0.10, splay=0.17, knee0=0.06, knee=0.17,
    lean_roll=0.048, lean_x=0.025, lean_dip=0.030, twist=0.030,
    h_roll=-0.065, h_roll_sw=0.028, nod=0.105, nod_dip=0.030, h_yaw=0.0, h_yaw_sw=0.015,
    t1=0.34, t2=0.26, t3=0.30, tup=0.20, tup_b=0.10,
)


def _lerp3(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def _norm(v):
    return Vector(v).normalized()


def stretch(arm, bone, sy):
    pb = arm.pose.bones[bone]
    pb.scale = (1.0, sy, 1.0)
    bpy.context.view_layer.update()


def arm_pose(arm, side, S, d1, d2, s1, s2, twist=0.0):
    """Aim upper+lower arm bones from shoulder root S along d1/d2 with Y-stretch s1/s2."""
    upper = "Fore1" if side > 0 else "Fore-1"
    lower = "Paw1" if side > 0 else "Paw-1"
    cp.aim_bone(arm, upper, Vector(d1), head_pos=Vector(S))
    stretch(arm, upper, s1)
    cp.aim_bone(arm, lower, Vector(d2), twist=twist)
    stretch(arm, lower, s2)


def carried_by_spine(arm, rest_point):
    """Armature-space position of a rest point rigidly attached to the current Spine pose."""
    pb = arm.pose.bones["Spine"]
    rest = arm.data.bones["Spine"].matrix_local
    return pb.matrix @ (rest.inverted() @ Vector(rest_point))


def pose_scuba(arm, p):
    """Apply the Scuba pose at normalized loop phase p in [0,1) to `arm`. Returns info dict."""
    p = p % 1.0
    P = BODY
    open_ = 0.5 - 0.5 * math.cos(p * 4.0 * math.pi)      # 2 bounces / loop (0 = tall, 1 = dip)
    sway = math.sin(p * 2.0 * math.pi)                   # 1 sway / loop
    beat = p * 4.0 * math.pi
    wave = math.sin(p * 6.0 * math.pi)                   # 3 wave sweeps / loop
    cp.reset_pose(arm)

    # ---- root bounce + sway --------------------------------------------------------------
    cp.set_delta(arm, "Root", cp.qmul(cp.rot(cp.Y, P["root_roll"] * sway), cp.rot(cp.Z, P["root_yaw"] * sway)),
                 offset=(0.012 * sway, 0.0, -P["dip"] * open_))
    # ---- legs: hips splay open on the dip, knees bend, feet counter to stay flat ----------
    splay = P["splay0"] + P["splay"] * open_
    knee = P["knee0"] + P["knee"] * open_
    for side in (+1, -1):
        hip = "Hind1" if side > 0 else "Hind-1"
        shin = "Shin1" if side > 0 else "Shin-1"
        foot = "Foot1" if side > 0 else "Foot-1"
        sg = 1.0 if side > 0 else -1.0
        cp.set_delta(arm, hip, cp.qmul(cp.rot(cp.Y, -sg * splay), cp.rot(cp.X, -0.06 * open_)))
        cp.set_delta(arm, shin, cp.rot(cp.Y, -sg * knee))
        cp.set_delta(arm, foot, cp.qmul(cp.rot(cp.Y, sg * (splay + knee) * 0.82), cp.rot(cp.X, 0.08 * open_)))
    # ---- torso lean/sway -----------------------------------------------------------------
    cp.set_delta(arm, "Spine", cp.qmul(cp.rot(cp.Y, P["lean_roll"] * sway),
                                       cp.rot(cp.X, P["lean_x"] + P["lean_dip"] * open_),
                                       cp.rot(cp.Z, P["twist"] * sway)))
    # ---- head: small nod + tilt/sway; face stays readable ---------------------------------
    cp.set_delta(arm, "Head", cp.qmul(cp.rot(cp.Y, P["h_roll"] + P["h_roll_sw"] * sway),
                                      cp.rot(cp.X, -(P["nod"] + P["nod_dip"] * open_)),
                                      cp.rot(cp.Z, P["h_yaw"] + P["h_yaw_sw"] * sway)))
    # ---- tail: 3-bone happy wag ------------------------------------------------------------
    cp.set_delta(arm, "Tail", cp.qmul(cp.rot(cp.Y, P["t1"] * math.sin(2 * p * 2 * math.pi + 0.5)),
                                      cp.rot(cp.X, -P["tup"] + P["tup_b"] * math.cos(beat))))
    cp.set_delta(arm, "Tail2", cp.qmul(cp.rot(cp.Y, P["t2"] * math.sin(2 * p * 2 * math.pi + 0.5 - 0.45)), cp.rot(cp.X, -0.10)))
    cp.set_delta(arm, "Tail3", cp.qmul(cp.rot(cp.Y, P["t3"] * math.sin(2 * p * 2 * math.pi + 0.5 - 0.9)), cp.rot(cp.X, -0.12)))

    # ---- nose paw (+X): calibrated rest pose + carried with the posed nose -----------------
    nose_cur = cp.pose_head_point(arm, "Head", NOSE_FRONT)
    nose_delta = nose_cur - NOSE_FRONT
    press = Vector((0.0, -0.003 * open_, -0.003 * open_))   # gentle press into the nose on the dip
    S_n = cp.rest_head(arm, "Fore1") + Vector(N_SHIFT) + nose_delta + press
    arm_pose(arm, +1, S_n, N_D1, N_D2, N_S1, N_S2, N_TWIST)

    # ---- gesture arm (-X): in front of chin/chest, sweeping side-to-side -------------------
    t = 0.5 + 0.5 * wave                       # 0 = outer (viewer's right), 1 = inner (centre)
    shift = _lerp3(G_OUT["shift"], G_IN["shift"], t)
    bow = math.sin(math.pi * t)                # arc forward at mid-sweep
    shift = (shift[0], shift[1] + 0.016 * bow, shift[2] + 0.010 * bow)
    d1 = _norm(_lerp3(G_OUT["d1"], G_IN["d1"], t))
    d2 = _norm(_lerp3(G_OUT["d2"], G_IN["d2"], t))
    S_g = carried_by_spine(arm, cp.rest_head(arm, "Fore-1")) + Vector(shift)
    arm_pose(arm, -1, S_g, d1, d2, G_S1, G_S2, G_TWIST * wave)

    return {"p": p, "open": open_, "sway": sway, "wave": wave, "t": t,
            "nose": nose_cur, "nose_delta": nose_delta}
