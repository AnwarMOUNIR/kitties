# Kitten clean rig — easy-animation cat source

This folder is the editable Blender source for the shared kitten rig shipped as
`assets/cats/kitten_clean.glb`. It is derived from the owner-approved preserved legacy
Meshy kitten: **same mesh geometry, UVs, fur material and all skins**, re-rigged and
re-exported so future animations are straightforward to author. The untouched legacy
reference remains `assets/cats/kitten_body.glb` (checkpoint/hash protected).

Files:
- `kitten_clean.blend` — Blender 5.2 scene: `KittenRig` armature + `KittenBody` skinned mesh,
  materials/images, 19 actions (18 legacy clips + `scuba`). No studio objects needed.
- `tools/` — copy of the authoring/build/rendering scripts so the source can be rebuilt and
  reviewed independently:
  - `build_clean_final.py` — builds the rig from the legacy GLB (adds Shin/Foot/Tail2/3, keeps the
    smooth legacy weights), authors the *previous* scuba, saves blend + exports GLB, renders.
  - **`scuba4_pose.py`** — the current fourth-pass `scuba` choreography (pose math + stretch + nose
    tracking + gesture arm). Imported by the bake/render/lab scripts; edit this to tune Scuba.
  - **`bake_scuba4.py`** — replaces ONLY the `scuba` Action in `kitten_clean.blend` with
    `scuba4_pose.pose_scuba`, saves the blend, backs up the previous GLB/blend under
    `redo-state/cat3/backup_pre_scuba4/`, exports the GLB and verifies the GLB JSON.
  - `scuba4_lab.py`, `render_scuba4_final.py`, `compose_v4.py`, `verify_glb_scuba4.py` — pose lab,
    final proof renders, board composition, fresh-Blender GLB re-import check.
  - `catpose.py`, `render_utils.py`, `montage.py`, `inspect_glb.py` — shared pose/IK helpers,
    studio render setup, contact-sheet helper, GLB JSON reader.

## Rig

Core chain (unchanged names/rest layout so existing clips & cosmetics anchors keep working):

```
Root
├─ Spine
│  ├─ Head
│  ├─ Fore1 ─ Paw1        (cat's +X arm = viewer's left from the front; shoulder & paw)
│  └─ Fore-1 ─ Paw-1      (cat's −X arm = viewer's right)
├─ Hind1 ─ Shin1 ─ Foot1  (cat's +X leg; knee/ankle joints)
├─ Hind-1 ─ Shin-1 ─ Foot-1
└─ Tail ─ Tail2 ─ Tail3   (3-bone tail chain)
```

- 16 deform bones. The whole approved fur mesh keeps its **smooth, gap-free legacy skinning**
  (cutting it into rigid pieces tore fur-card seams, so that was rejected). Weights are unchanged
  since the shipped clean build: legacy smooth weights, redistributed along height onto
  Shin/Foot and along length onto Tail2/3. Legs/tail children inherit their parent when not keyed.
- Front view is Blender +Y (camera at +Y looking toward −Y); rest height 0.70 m (runtime scales
  1.1714 to the 0.82 m collision envelope). +X is the cat's left (viewer's left from the front).
- Rig display: use pose mode; all bones use quaternion rotation. `Root` moves the whole cat;
  `Spine` is the torso pivot; `Head` pivots at the neck (z≈0.46); `Fore*/Paw*` are short arm
  chains (rest shoulder at (±0.145, 0, 0.39), total arm bone length 0.13 m); `Hind*` are hips
  (z≈0.158), `Shin*` knees, `Foot*` ankles; `Tail` root + `Tail2/3` wag chain.

## Adding / changing animations

1. Open `kitten_clean.blend` in Blender 5.2. Armature = `KittenRig`, mesh = `KittenBody`.
2. Create a new Action on `KittenRig` (Action Editor → New, or duplicate one). Author with normal
   pose-mode keyframes, or script it like `tools/bake_scuba4.py` + `scuba4_pose.py` (FK world-delta
   rotations, two-bone arm posing, local Y stretch). Key rotation/location/scale on all pose bones
   at every frame (or at least frame 0 and the end) so clips never inherit stale pose.
3. 30 fps. Loop clips: first and last frame identical, e.g. `scuba` frames 0–72 = 2.4 s.
   Names are the contract: existing runtime ids `idle, walk, run, jump, crouch, sit, meow, wave,
   spin, clap, keys, pose, invite, stretch, bow, cheer, groom, sleepy` plus `scuba`.
4. Export with the settings in `bake_scuba4.py` (`export_animation_mode='ACTIONS'`, all actions
   embedded, `export_force_sampling=True`, `export_optimize_animation_size=False`,
   `export_anim_slide_to_zero=True`, `export_rest_position_armature=True`) to
   `assets/cats/kitten_clean.glb`. In Godot run `--headless --path . --import`, then the game's
   legacy smoke / captures.
5. Runtime: `KittenBody._read_clips()` reads every animation in the GLB by name. `CatRig.sync()`
   maps locomotion/emotes to clip names; `play_emote(name, true)` accepts longer-known ids plus
   `scuba`. To add a brand-new emote id in game, add it to the Catalog/CatRig emote map and an
   Action of the same name in the GLB. No C#/shader changes needed.
6. Cosmetic/wardrobe anchors (`Head`/`Spine`/`Paw1`/`Paw-1` bones, calibrated offsets in
   `KittenBody`) and `CatParts` add-ons (ruffs, cheek fluff, ear shells/tufts, retro visor) follow
   the same bones automatically. Add-on tails were removed by owner request: every cat has ONE
   tail (the legacy short nub, now on the 3-bone chain).

## `scuba` Action (fourth pass — current, 2.4 s loop, 30 fps, frames 0–72)

Owner feedback on the previous pass: the cat was not holding its nose and the gesture hand was
"in the air instead of in the front … the cat doesn't stretch? so its hands can't really turn
naturally." The current `scuba` (see `scuba4_pose.py`) fixes both reads:

- **Nose paw (+X arm, Fore1/Paw1):** the arm is posed so its paw cluster sits cupped over the
  **pink nose** in rest space (cloud centre ≈ (−0.004, 0.257, 0.510); top 1.5 cm above nose
  centre, i.e. ~1 cm below the eye whites at rest, 2–7 cm in front of the muzzle), then **carried
  with the posed nose every frame** (`nose_cur = Head-pose(NOSE_FRONT)`), so it stays physically
  pressed on the nose through the bounce, nod and tilt. A small extra press (−3 mm in Y/Z on the
  dip) presses it in on the beat. `Head` nod ≈ 0.105–0.135 rad, roll ≈ −0.065 rad, no yaw at rest;
  both eyes stay fully visible (diagnostic: 0 paw vertices in front of either eye window at all
  six strip phases).
- **Gesture arm (−X arm, Fore-1/Paw-1):** shoulder root is carried by the Spine pose and shifted
  forward/inward so the **elbow sits low/forward in front of the ribs** (≈ (−0.09, 0.25, 0.36));
  the forearm rises **in front of the chest/heart**, palm to camera; the paw stays entirely in
  front of the torso (cloud y 0.234–0.335, z 0.337–0.464, x ctr −0.115 ↔ −0.033 over the loop) and
  sweeps modestly side-to-side (outer = right half of the chest, inner = centre chest below the
  nose paw; ≥ ~2 cm clear of the nose paw at all times), with a ±0.35 rad wrist twist flick and a
  slight forward/lift arc at mid-sweep. It is never up beside the head or out in the air.
- **Stretch:** both arms use smooth local-Y stretch on the arm bones — Fore 1.42× / Paw 1.38×
  (gesture) and Fore 1.48× / Paw 1.28× (nose paw) — plus a modest shoulder-root shift (~0.16 m
  forward, inside/at the chest front). The smooth legacy skinning turns this into a plush stretch
  from the torso into the arm; the shoulder stays attached (no gaps/tears in renders). The bone
  lengths in the rest rig are unchanged (stretch exists only as pose scale inside the clip).
- **Body:** two soft bounces per loop (`Root` dip −0.028 m at open), hips splay open 0.10→0.27 rad
  with knee (Shin) and ankle (Foot) bends, torso sway/lean, head nod/roll sway; tail wags down the
  3-bone chain (`Tail` 0.34, `Tail2` 0.26, `Tail3` 0.30 rad, 2 wags per loop).
- **Loop:** all terms are periodic in p = frame/72; frame 72 pose == frame 0 exactly (seam = 0.0,
  verified on evaluated geometry after GLB round-trip). Strip frames 6/18/30/42/54/66
  (t = 0.2/0.6/1.0/1.4/1.8/2.2 s) alternate the gesture hand inner/outer on the beat.

### Limits / notes

- The legacy arms are very short (0.13 m total bone length vs ~0.30 m shoulder→nose); the reach is
  achieved by the stretch above plus the shoulder-root shift. In extreme poses the forearm/paw
  reads as a stretched plush limb (a soft "long paw" look), not a human arm with an elbow crease.
  Shoulder shift stays within/at the chest front so the armpit never detaches.
- The nose paw does not rotate with the head; it follows the nose position (translation) and only
  ±0.02 rad of head roll/yaw remains, so the cup stays aligned in practice. If you add large head
  turns to Scuba, also apply the head rotation delta to the nose-arm directions.
- The two gesture/nose arms are independent FK chains positioned in armature space: the nose arm
  is driven by the nose landmark, the gesture arm by the Spine-carried shoulder + hand targets.
  Check `scuba4_lab.py` diagnostics (paw cloud bboxes + eye-occlusion counts) after edits.
- No add-on tails; ears are rigid with the Head bone. If ear animation is wanted later, add
  `Ear1/Ear-1` children of `Head` and re-weight the top ear clumps (see `redo-state/cat3/
  weights_map.json` from the earlier island analysis).
- Fresh-Blender GLB re-import (`verify_glb_scuba4.py`): 19 actions (scuba 0–72 = 2.4 s, 73 keys;
  legacy 0–30 = 1.0 s), 16 joints, 31,052 verts / 54,150 tris, UVMap, material + 3 embedded 2048²
  JPEG textures, pose at frame 18 identical to the .blend stats. Godot import/smoke/captures are
  run by the lead after the GLB is written.

## Rebuild & proof

- **Rebuild Scuba only (normal):**
  `blender.exe -b --factory-startup --python tools/cat3/bake_scuba4.py`
  → backs up the previous GLB/blend to `redo-state/cat3/backup_pre_scuba4/`, rewrites `scuba` in
  `assets_src/cat3/kitten_clean.blend`, exports `assets/cats/kitten_clean.glb`, verifies GLB JSON.
- **Full rebuild from the legacy GLB:** run `tools/build_clean_final.py` (rig/weights/18 legacy
  actions + old scuba), then `tools/bake_scuba4.py` (replaces scuba with the v4 choreography).
  Copies of both live in `assets_src/cat3/tools/`.
- **Proof renders:** `tools/render_scuba4_final.py` + `tools/compose_v4.py` write `redo-state/cat3/v4_*`:
  rest front/34/side/back, 6-frame front & 3/4 Scuba strips, hero 3/4-front shots, face close-ups
  at inner/outer, before/after board (old in-engine strip vs v4), legacy-clip spot-check sheet.
  `tools/verify_glb_scuba4.py` re-imports the GLB in a fresh Blender and compares frame-18
  evaluated mesh stats against `redo-state/cat3/v4_metrics.json`.
- Evidence summary: `redo-state/cat3/SCUBA_V4.md`.
