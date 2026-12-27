# Development guide — commands, recipes & conventions

Everything here is for day-to-day work. For the "what is this thing?" overview read
[`ARCHITECTURE.md`](ARCHITECTURE.md) first; for a step-by-step first setup read
[`ONBOARDING.md`](ONBOARDING.md).

Commands use `python3` (macOS/Linux). On Windows use `python` or `py -3`.

---

## 1. Your toolbox: `tools/dev.py`

A tiny, stdlib-only helper so you don't have to remember Godot CLI flags. It is **not** a build
system or a wrapper you must use — the equivalent raw Godot commands are listed below.

```bash
python3 tools/dev.py --help
python3 tools/dev.py doctor                 # engine, project files, export templates, macOS tools
python3 tools/dev.py import                 # (re)import assets → .godot/ cache
python3 tools/dev.py run                    # play from source
python3 tools/dev.py run -- --qa-smoke      # play the built-in smoke path (auto-quits)
python3 tools/dev.py editor                 # open the Godot editor
python3 tools/dev.py list                   # list headless test suites
python3 tools/dev.py test                   # fast suites (~1-2 min)
python3 tools/dev.py test --full            # + tactile, route, lounges
python3 tools/dev.py test pass4_smoke       # one/more named suites
python3 tools/dev.py test --verbose         # echo full Godot output
python3 tools/dev.py build                  # macOS→builds/mac/KittenTower.zip; Windows→builds/windows/KittenTower.exe
python3 tools/dev.py build --preset "Windows Portable" --out builds/win/KittenTower.exe
python3 tools/dev.py build --preset "Linux Desktop"     # → builds/linux/KittenTower.x86_64 + .pck
python3 tools/dev.py build --preset "Linux Server"      # → builds/linux-server/KittenTowerServer.x86_64 + .pck
```

- **Engine discovery:** `--godot <path>` → `GODOT_BIN`/`GODOT` → `tools/engine/` → repo root →
  `PATH` → `/Applications/Godot.app/Contents/MacOS/Godot`. macOS auto-detects the normal install.
- **Raw equivalents** (when you want Godot directly; `$GODOT` = path to the engine binary, on
  Windows use the `_console.exe` for headless/export):
  ```bash
  "$GODOT" --headless --path . --import
  "$GODOT" --path .                                          # play
  "$GODOT" --editor --path .                                 # editor
  "$GODOT" --headless --audio-driver Dummy --path . res://tests/pass4_smoke.tscn
  "$GODOT" --headless --path . --export-release "macOS Universal" builds/mac/KittenTower.zip
  ```
- **Isolated test profile:** `dev.py test` points Godot's user data at `builds/.dev-profile/` so
  saves/settings changes in tests never touch your real profile. Raw headless runs (`--qa-*`,
  capture runners) write real saves unless you isolate them. On Windows override `APPDATA` &
  `LOCALAPPDATA`, on macOS `HOME`, on Linux the `XDG_*` dirs (as `tools/dev.py` does).
- Tests use `--headless --fixed-fps 60 --audio-driver Dummy`: no window, deterministic timestep
  for the bots, no sound played. The runner logs to `builds/test-logs/<suite>.log` and prints a
  summary; exit code 0 only if every marker and exit code passed.

### Building while developing

- Windows/host default: `builds/windows/KittenTower.exe` + `.pck` (preset `Windows Portable`).
- macOS (on a Mac): `builds/mac/KittenTower.zip` — raw **unsigned** Godot export. For a signed
  `.app`, DMG, pkg and zip use `python3 tools/macos_package_native.py` (see
  [`BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md#macos)).
- `Linux Desktop`: Linux x86_64 player client `KittenTower.x86_64` + `.pck`.
- `Linux Server`: headless server binary `KittenTowerServer.x86_64` + `.pck` (not a player build).
- `Steam Windows`: a config-gated depot variant; Steam is **not configured**. Nothing to do here.
- After exporting from the editor/CLI, run the exe directly to test the real packaged game
  (not just `--path .`). `python3 tools/dev.py build` only exports a dev build; installers/release
  packaging are in [`BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md).

---

## 2. Where do I change…? (recipes)

Each recipe lists the main files and what to run. The project is deliberately mostly procedural:
most visual code is GDScript builders, not imported scenes or prefabs.

### A. Camera feel / chase framing

- **Constants:** `game/player/chase_camera.gd` — `DIST` (default 4.25 m), `ELEV_DEG` (38°),
  `FOV_DEG` (58°), `LOOK_HEIGHT`, `LOOK_AHEAD`, `ANCHOR_UP`, `CAMERA_SMOOTH`, `MOUSE_SENS`,
  `PITCH_MIN/MAX`, `room_bounds`, follow logic. `game/tower/gameplay_world.gd` sets the camera
  bounds per section and `camera_measure()` reports the framing.
- **Start-pad placement** affects the opening framing: `game/rooms/section_layout.gd`
  (`RING_PLANS`, `START_SIZE`, `START_TOP_Y`) and `GameplayWorld` start setup. Golden reference
  measurements on 1.0.0: start ≈ 5.51 cat-heights / 4.52 m back / 42.2° down / cat centre 58.3% /
  height 14.8%; landing-1 5.61H / 4.60 m / 44.9° / 58.9% / 14.0%. `--qa-golden`/`golden_runner`
  and `route_test` print measurements.
- **Look/movement coupling:** `game/player/player_controller.gd` uses camera yaw for
  camera-relative movement; input map in `core/input_setup.gd`.
- Run: `python3 tools/dev.py run`, then `python3 tools/dev.py test controls pass4_smoke route`.
  Controls/camera feel tests live in `tests/controls_checkpoint_test.gd`; route/camera stats in
  `tests/route_test.gd` + `game/tower/gameplay_world.gd` instrumentation.

### B. Tower route, landing sizes, checkpoints

- `game/rooms/section_layout.gd` is **the** route file: `ROOM_BOUNDS` (11×14 m footprint),
  `STEPS_PER_SECTION=13`, `FOOTPRINTS` (per family/variant base size), `RING_PLANS` (per-section
  perimeter plans: scale `ps`, start radius/offset, front/back extents, allocation/gaps), pad
  sizes, `landing_spec()` and `build()`. The route runs clockwise around the edges: start
  front-left → left lane → back-left corner → back row → back-right corner → right lane →
  front-right corner → front lane → boundary pad.
- `game/tower/gameplay_world.gd` consumes the spec and streams it. `STEPS`, `SPAWN_AHEAD`,
  `BAND_H`, `LAVA_*`, `CHASE_*`, `_front_seq`/`_cur_seq`/`_cp_seq`, spawn/cleanup, boundary advance
  (`_advance_section`/similar), respawn, loop are there. Read §3 of `ARCHITECTURE.md` first.
- **Invariants when editing layouts:** landings must not overlap or leave gaps too small for the
  cat hop; props/pads stay inside `ROOM_BOUNDS`; pads' top surfaces stay at `y=0` local (start pad
  rests at its own height); the boundary pad maps to the next section's start at one band higher;
  the first landing reachable from the start pad. For a real edit, write a tiny validation script
  (axis-aligned rectangles are what the SAT checks use) or extend `tests/route_test.gd`; the
  real-input bot climbing **33 sections with 0 forced arrivals, 0 respawns, 0 nudges** is the
  acceptance test: `python3 tools/dev.py test route` (~60 s).
- `game/rooms/safe_pad.gd` builds porcelain pads/CHECKPOINT plaque/ring; `tower_shaft.gd` builds
  the themed bands. `game/rooms/room_shell.gd` is the old enclosed-room shell (menus/fallback).
- Capture/inspect: run the game (or `tests/endless_capture.tscn` on a windowed desktop) and look
  at start/edges/corners/mid-pad/boundary/theme transition.

### C. Add or tune a prop (family, variant, tactile behaviour)

1. **Catalog:** `content/catalog.gd` → `_build_props` (or the prop data block) defines families &
   variants: id, display name/label, theme(s), footprint, builder metadata, tactile type, audio
   contact family, state keys. `section` defs reference family/variant strings.
2. **Geometry:** `game/props/prop_factory.gd` (5 base families) or
   `game/props/prop_factory_extra.gd` (13 extra families). Follow an existing sibling; return the
   structure `PropFactory` expects (visual root, `StaticBody3D` colliders at top `y=0`, contact
   points, state keys, optional bubbles/break columns/shards). `game/mesh_kit.gd` has the shared
   chunky primitive/material/label helpers.
3. **Behaviour:** `game/props/tactile_prop.gd` handles contact, pop-it toggles, break stages,
   sustained squish, wobble/FX and audio. Search for the existing pattern (`popit`, `pink`,
   `wafer`, `heart`, `butter`, `squish`) before writing new logic; reuse the state-key contract.
4. **Sizes:** update `FOOTPRINTS` in `game/rooms/section_layout.gd` if the collision footprint
   differs, and `content/catalog.gd` metadata as needed. New family = also `tests/prop_extra_smoke`
   coverage; new contact sound = `AudioDir` contact map + audio spec.
5. **Verify:** `python3 tools/dev.py test prop_extra tactile systems`; then play a section that
   uses it (`python3 tools/dev.py run`, or `tests/route_test` for reachability). For a real visual
   review run the game and inspect close-up + in-chase view. Breakables must keep colliders honest
   until the break (then off), fair grace for pink bar (~3 s), and soft props must return on leave.
6. `tests/tactile_toggle_collapse_test.gd` is the precise behaviour contract; extend it for new
   mechanisms. `tests/prop_extra_smoke.gd` builds every variant/theme combination and checks
   footprints, colliders, labels, state keys (currently 63 builds / 4265 checks).

### D. Add / edit a cat, skin, costume or emote

- **Cat data:** `content/catalog.gd` cat definitions (`_build_cats` / `CAT_*`): id, display name,
  description, coat colours/pattern, morph/proportions, part flags (ruff/cheeks/ears/visor),
  favourite prop/theme, personality, unlock price/requirement, signature emote, meow index. Keep
  arrays/dictionaries in sync with tests (`legacy_cat_smoke` iterates 14 IDs, `ui_aux_smoke`,
  `systems_smoke`).
- **Skin:** painted PLY/PNG under `assets/skins/<cat-id>.png` (14 including `boiler-cat.png`);
  `tools/gen_cat_skins.py` can regenerate base skins, but hand-edited skins are fine. Default
  material swaps per cat in `game/cats/kitten_body.gd` / `cat_fur.gd`.
- **Distinguishing parts/morphs:** `game/cats/cat_parts.gd` (add-on geometry on anchors: ruffs,
  cheek fluff, ear shells/tufts, visor) + `cat_builder.gd` (structure, `KittenBody` setup, body
  pivot, fallback path). **Every cat shares the single clean-rig GLB and one tail — do not add
  per-cat GLBs or extra tails.** `assets/cats/kitten_body.glb` is frozen; `kitten_clean.glb` is the
  re-rigged shared body; rebuild it only through `assets_src/cat3/` (Blender 5.2 headless; README
  there; `tools/cat3` scripts are in `assets_src/cat3/tools`). After replacing the GLB, reimport
  and run `legacy_cat`, `cat` probes, and `cosmetic_smoke.tscn` if relevant.
- **Costumes/trails:** `cosmetic_builder.gd` attaches pieces to `CatRig` cosmetic slots;
  catalogue sets/pieces/trails/prices in `content/catalog.gd::_build_cosmetics`; UI is
  `ui/wardrobe_screen.gd`. There are 12 sets / 26 pieces / 6 trails and 61 offers; save keys for
  ownership/equipped are handled by `Save`.
- **Animation / emotes:** shared GLB has 19 actions (18 legacy clips + `scuba`). The mapping from
  emote id to clip is in `game/cats/cat_rig.gd` (`EMOTE_DURATIONS`, `SIGNATURE_EMOTE`, emote
  state machine). To add a clip: author/inject an Action into the Blender rig and export
  `kitten_clean.glb` (`assets_src/cat3`), add its name/duration/mapping, add `EMOTE_IDS`/loc label
  if selectable, and update `legacy_cat_smoke` expectations. **Scuba** specifically is `scuba4_pose.py`
  + `bake_scuba4.py` (the mask is intentional: paw on nose, other paw waving in front of chest;
  source comments explain the approach and limits). The procedural fallback rig in `cat_rig.gd` is
  not used by shipped cats when the GLB loads.
- **Verify:** `python3 tools/dev.py test legacy_cat systems ui_aux`, play Cat Select / Wardrobe /
  Home / a run; check UI fit sheet if adding costume pieces.

### E. Themes, bands and atmosphere

- `content/catalog.gd` theme definitions (id, palette, display name, prop assignment, motifs).
  `game/rooms/tower_shaft.gd` renders each theme's band: checker walls (shader), floor rim,
  baseboard/rail/crown/wainscot, glow beads, pastel panels and theme motifs (crayons, butter,
  piano, kiwi/boba, honeycomb/bees, candy, midnight pots/moon, boiler portholes/pipes/gauges).
  `set_theme()` crossfades environment/sun/fill (~0.9 s) at theme changes; bands are added ahead
  and freed below.
- Lighting/mood also touches `core/audio.gd` (ambience/music by theme), `game/rooms/room_shell.gd`
  (menu/lounges), `GameplayWorld._fallback_*` (if shaft missing). Update palette once in Catalog,
  not per-call literals. Test with `python3 tools/dev.py run`/`route`, and check a theme transition
  (boundary from section 3→4 toy→butter, or wrap boiler→toy) for blank frames/no crossfade.
  `tests/tower_shaft_preview.tscn` is a quick visual probe on a windowed desktop.

### F. UI screens, HUD, text, accessibility

- **Strings:** `core/loc.gd`; EN and FR for every key. Use `Loc.t("screen.key")` and add both
  languages. Run `python3 tools/dev.py test systems ui_aux` (parity + UI copy).
- **Components/tokens:** `ui/ui_kit.gd` + [`DESIGN.md`](DESIGN.md). Build screens in code like the
  existing ones; don't hardcode colours/sizes when a token exists. Icons: `ui/icons.gd`.
- **Screens:** `ui/<name>_screen.gd`, wired in `ui/app_shell.gd::SCREEN_SCRIPTS` + `_add_screen` /
  `_show_*`; add a `Loc` title/back labels and focus/mouse handling consistent with siblings.
- **HUD / overlays:** `ui/hud.gd` (pause, controls, emote wheel, loop, photo, warning, prompts,
  brief respawn message) and `ui/lounge_overlay.gd` (lounge HUD/treats modal). Keep quiet-HUD
  philosophy (no routine toasts). Emote/photo/pause transitions go through `AppShell`.
- **Accessibility:** `core/settings.gd` (volumes/mute, camera sens/invert, reduced effects,
  text_scale, language, fullscreen, quality), used by `ui/settings_screen.gd` and applied
  everywhere; custom slider `ui/kit_slider.gd` has keyboard/controller/focus support. Respect
  text scale and reflow at 1280×800; `tests/ui_aux_smoke.gd` covers contrast math/reflow.
- **Visual review:** run the game, navigate the screen in EN and FR at your display size; check
  focus rings, disabled states, empty/error states (e.g. Rooms screen when server unreachable).
  On a Mac Retina display also sanity-check scaling.

### G. Gameplay systems: economy, saves, input, audio, co-op

- **Economy/offers:** `content/catalog.gd` (`TREAT_ORDER`, `PLATTER_ORDER`, costume/trail prices,
  cat unlock prices, `all_offer_count`), `core/save_store.gd` & `core/game.gd` for buy/equip/claim
  validation. `systems_smoke` covers ownership vs equip separation, fixed prices, zero-power stats.
- **Save format:** `core/save_store.gd`; migration = bump `Catalog.SAVE_SCHEMA` and add explicit
  upgrade logic; never silently drop keys. Tests: `systems_smoke` (isolated profile).
- **Input:** `core/input_setup.gd` actions & keyboard/gamepad bindings, prompt labels; mouse look in
  `ChaseCamera`; controller parity is part of acceptance.
- **Audio:** `core/audio.gd` bus/event mapping, source specs in `assets_src/audio`, generator
  `tools/build_audio.py`; runtime OGGs in `audio/`. See `docs/AUDIO_REPORT.md` for inventory.
  Contact sounds are triggered by `TactileProp`/player footstep logic; new prop families should map
  to an existing contact family or add one to both audio & prop metadata.
- **Co-op:** protocol `game/coop/coop_protocol.gd` + `server/COOP_PROTOCOL.md`, authority rules
  `server/coop_authority.gd`, server `server/coop_server.gd` (root child named `CoopNet`),
  client `game/coop/coop_client.gd`, UI `ui/rooms_screen.gd`. Keep loopback-only scope; test script
  `tools/coop_test.py` launches real server/clients (see OPERATIONS §3). Steam stub stays
  fail-closed.

### H. Asset generation & art pipelines

- **Audio:** `python3 tools/build_audio.py` (re-synthesises OGG bank from `assets_src/audio`
  specs; inspect its `--help`/header). Do not hand-replace assets without updating specs/notices.
- **Cat skins/fur/textures:** `tools/gen_cat_skins.py`, `gen_fur_textures.py`,
  `gen_shared_textures.py` (Pillow/numpy if required; see headers).
- **Cat rig & Scuba:** `assets_src/cat3/README.md` — Blender 5.2 headless (`blender -b`), build
  script, bake/verify/render scripts. `*.blend` is the editable source; the shipped runtime file is
  `assets/cats/kitten_clean.glb`; keep `assets/cats/kitten_body.glb` untouched.
- **Icons:** `assets/icons/icon.svg` is the master app icon; `icon.icns` is generated with
  `tools/mac_make_icns.py` (requires the rendered PNG sizes described in the script).
- **UI images/screenshots:** UI is drawn in code; no bitmap skin atlas. `docs/images/` holds
  screenshots for documentation only (safe to refresh).

---

## 3. Debugging

- **Editor:** run the project from the Godot editor (F5) and use the Debugger / Remote scene tree;
  breakpoints in GDScript work when launched from the editor. `python3 tools/dev.py editor`.
- **Logs/prints:** `print()` goes to stdout; the exported console build also prints. `--verbose`
  on Godot gives engine detail. `dev.py test --verbose` echoes suite output live.
- **Reproduce quickly:** most domain logic is testable headless through the test scenes. Add a
  temporary `print` + focused test scene is often faster than clicking through the game. The real
  quest is in `GameplayWorld`; `tests/route_test.gd` is a runnable bot you can adapt.
- **Reset your state:** real saves live in the user-data folder (see ARCHITECTURE §8; delete
  `profile.json`/`settings.cfg` to start fresh). Automated tests use `builds/.dev-profile/`.
- **Frame hitches:** `route_test` records frame times (boundary/spawn/overall), `perf_runner` reports
  average/p95/1%-low render FPS on the start scene. Profile before optimising; a full runtime
  profiler is available in Godot editor's Debugger → Profiler.
- **Visual capture on a windowed machine:** `tests/*_capture*.gd/tscn` build screenshots into
  ignored folders (`redo-state/...`). On Windows maintainers used `tools/hidden_run.ps1` to run
  without disturbing the desktop; on a Mac just run the capture scene with Godot and close it when
  done. These harnesses are optional QA/evidence tools, not part of the product or fast suites.
- **Golden/QA hooks:** `core/app.gd` recognizes `-- --qa-golden`, `--qa-ui`, `--qa-loop`,
  `--qa-evidence` and forwards to `tests/*_runner.gd`; `--qa-smoke` is handled by `AppShell`. Don't
  add QA paths to normal UI.

---

## 4. Coding conventions

- **GDScript style:** tabs for indentation (the editor defaults/GDScript standard), snake_case
  functions/variables, PascalCase classes, `UPPER_SNAKE` constants, leading `##` doc comments on
  scripts and public functions as seen throughout. The project disables several optional warnings
  in `project.godot` (`[debug] gdscript/warnings/...`) but keep code clean/typed where practical.
- **No engine-version drift:** stay on **Godot 4.7.2**; Jolt Physics and Forward+ are fixed choices.
  `project.godot` has `import_etc2_astc=true` (needed for universal/arm64 macOS export) and
  `import_s3tc_bptc=true`; don't remove them.
- **Data first:** content counts/names/prices live in `content/catalog.gd`; builders and UI
  iterate it. Avoid scattering matching magic numbers across files; keep Save schema and UI in sync.
- **Assets:** shipped files in `assets/` & `audio/`; editable sources in `assets_src/`; don't
  commit generated caches, `.blend1`, engine binaries or local archives (see `.gitignore`).
- **Tests:** add/extend a headless suite for behaviour changes; use the real systems rather than
  mocks where the project already has a harness. If you change a documented rule (camera numbers,
  route counts, content counts, key names), update docs + tests together and note it in the commit.
- **Strings:** both EN/FR; no hardcoded product copy in screens; no debug/placeholder text in
  product views. Comments in English.
- **Keep `main` playable:** small commits; run `python3 tools/dev.py test` before pushing (and
  `--full` when touching world/props/lounges). No need to open a PR; see
  [`CONTRIBUTING.md`](CONTRIBUTING.md).
- **Don't touch these casually:** `assets/cats/kitten_body.glb` (frozen), `server/COOP_PROTOCOL.md`
  / protocol constants (client+server compatibility), `export_presets.cfg` exclude lists (leaks:
  tests/tools/reference/archive must never pack), `.env`/credentials (never commit).
- **Docs:** new developer-facing facts belong in the relevant doc in `docs/`, not only in a commit
  message. `docs/OPERATIONS.md` is historical; prefer updating these guides for new conventions.

---

## 5. When something goes wrong

1. Read the actual error from the terminal or `builds/test-logs/<suite>.log`; most Godot script
   errors include a file:line.
2. Re-run `python3 tools/dev.py import` (cache corruption is the most common first-run issue), then
   `doctor`.
3. Check whether a nearby passing test covers the area and run it alone (`test <suite>`).
4. `git diff` / `git status` — what changed since it last worked? Revert one suspect change at a time.
5. Still stuck? Open an issue with: what you ran (exact command), what you expected, what happened
   (full error + OS/Godot version), and whether it reproduces after deleting `.godot/`. Tag Anwar if
   it's blocking.
