# Architecture — how Kitten Tower works

A 15-minute mental model of the whole game. Read this after
[`ONBOARDING.md`](ONBOARDING.md); keep it open while exploring the code. File paths are relative to
the repository root.

**Stack in one paragraph:** Godot **4.7.2** (standard, GDScript), Forward+ renderer, Jolt physics,
60 Hz physics. The project starts at `core/boot.tscn` → `core/app.gd`, which loads
`ui/app_shell.gd`. `AppShell` owns one live 3D world layer (`MenuStage`, `GameplayWorld`, or
`LoungeWorld`) plus the UI/HUD. Eight autoloads hold the domain state and optional standalone
Windows updater. Content is data-driven from `content/catalog.gd`. The game is procedural 3D:
level geometry is built in GDScript at runtime from authored primitives/materials, while the cats
use the shared downy-fur kitten GLB (`kitten_recolored.glb`) plus a custom 3D-painted GLB for
Banana Cat (`banana_cat.glb`). There is no server-side account, no telemetry and no internet
requirement for play.

---

## 1. Boot & top-level structure

```
project.godot  (main scene = res://core/boot.tscn)
└─ App (core/app.gd)
   ├─ coop_server feature?  → server/server_entry.tscn (Linux headless server build only)
   ├─ --qa-golden / --qa-ui / --qa-loop / --qa-evidence? → tests/* runner (QA hooks)
   └─ normally → AppShell (ui/app_shell.gd)
        ├─ world_root : Node3D        ← the current 3D world (one at a time)
        │    ├─ MenuStage             ← live Home diorama / Cat Select studio
        │    ├─ GameplayWorld         ← the streaming endless climb (one per run)
        │    └─ LoungeWorld           ← one of the four walkable lounges
        ├─ UILayer (CanvasLayer)
        │    ├─ ui_root : Control
        │    │    ├─ screen_root      ← current 2D screen (Home, Cat Select, Wardrobe, Settings, …)
        │    │    └─ overlay          ← emote wheel / photo mode / etc.
        │    └─ HUD (ui/hud.gd)       ← in-game HUD, pause, controls card, loops, emotes, photos
        └─ fade_rect                  ← short UI fade only; never a level load
```

- **No loading screen exists.** Boot goes straight to Home. Entering gameplay builds the tower
  world in the background while the menu is still on screen; there is no prebuild/swap/teleport
  between sections (that was removed in the fourth pass).
- `core/app.gd` routes only by command-line user args (`-- --qa-…`). Product runs use the normal
  `AppShell` path.
- `ui/app_shell.gd` maps screen ids to screen scripts in `SCREEN_SCRIPTS`:
  `home`, `cat-select`, `wardrobe`, `settings`, `credits`, `lounges`, `rooms`, `error-retry`.
  Gameplay and lounges are world modes, not 2D screens.

### Autoloads (registered in `project.godot [autoload]`, in order)

| Autoload | File | Responsibility |
|---|---|---|
| `InputSetup` | `core/input_setup.gd` | Registers all InputMap actions in code (keyboard+mouse & controller), device detection and prompt labels. |
| `Catalog` | `content/catalog.gd` | **Single source of truth** for cats, props, themes, sections, lounges, costumes, trails, offers, emotes, economy. |
| `Loc` | `core/loc.gd` | EN/FR localisation tables; every product-facing string goes through `Loc.t("key")`. |
| `Settings` | `core/settings.gd` | Audio buses/volumes/mute, language, camera sensitivity/invert, comfort/accessibility, text scale, fullscreen, quality; atomic `user://settings.cfg` + backup. |
| `Save` | `core/save_store.gd` | Profile schema v1 (`Save.data`): coins, owned/equipped cats/costumes/trails, unlocks, checkpoints, loop progress, treats/claims; atomic writes + backup + recovery; batched/deferred writes (`begin_batch`/`end_batch`/`schedule_save`/`flush_pending`). |
| `AudioDir` | `core/audio.gd` | Runtime audio director: buses, music crossfades, ambience loops, pooled one-shots, contact library, meows, emotes, UI cues, round-robin variation. |
| `Game` | `core/game.gd` | Application/domain state & signals: current screen, run state (`mode`, `section_index`, checkpoints, rewards), lounge state, coins, contact log, toast/request signals. UI and 3D worlds call into it; `AppShell` binds as `Game.app`. |
| `AutoUpdater` | `core/auto_updater.gd` | Standalone Windows-only GitHub Releases updater: checks `releases/latest` at launch (silent no-op offline/editor/macOS/Linux), downloads newer Windows ZIP/PCK and relaunches cleanly. |

`Game` is the hub: `AppShell`, HUD and worlds subscribe to its signals (`screen_changed`,
`run_started`, `section_changed`, `section_cleared`, `loop_completed`, `coins_changed`,
`toast_requested`, `contact_event`, `lounge_entered/returned`, `save_recovered`, …). Keep it
authoritative for domain state, not for rendering.

---

## 2. Screen & world flow

```
Home ──► Cat Select ──► (Start Run) ──► GameplayWorld (endless climb)
 │  ├──► Wardrobe (online: from Home / Cat Select / Lounge mirror)
 │  ├──► Lounges list ──► lounge world (walk, treats, mirror→Wardrobe, photo, seats)
 │  ├──► Co-op Rooms (local loopback rooms; same run content with pals)
 │  ├──► Settings / Credits
 │  └──► Pause (in run) ──► Resume / How to play / Restart from checkpoint / Exit to Home
 └── error-retry screen for recoverable errors
```

- **Menu worlds** (`game/stage/menu_stage.gd`): live 3D Home toy-cupboard diorama with the
  equipped cat + pal, and the studio pedestal for Cat Select / Wardrobe preview. It is a real
  lit scene with camera drift, not a static picture.
- **`GameplayWorld`** (`game/tower/gameplay_world.gd`): one instance per run; see §3.
- **`LoungeWorld`** (`game/social/lounge_world.gd`): real physics rooms with furniture colliders,
  stations, prompts and a smooth third-person camera. Entered from the Lounges screen or via the
  mid-pad lounge door during a climb (`lounge_requested` signal). Each lounge has 5 stations:
  treats, photo, mirror→wardrobe, music, seat. `ui/lounge_overlay.gd` handles the HUD/treat modal.
- **Pause/emote/photo** live in `ui/hud.gd` + `ui/app_shell.gd`: modals pause the tree except
  `PROCESS_MODE_ALWAYS` UI; the cat/world freeze; cursor is restored. Emote wheel sends
  `Game.emote_requested` / `GameplayWorld`'s target. Photo mode captures the viewport PNG to
  `user://photos`.
- **Screen construction:** screens extend `Control` and are built in code (no `.tscn` layouts);
  `AppShell._add_screen` instantiates the script, adds it under `screen_root`, and wires callbacks.
  Most visual tokens/components come from `ui/ui_kit.gd` (see [`DESIGN.md`](DESIGN.md)).

---

## 3. The endless climb (`game/tower/gameplay_world.gd`)

This is the heart of the game. One `GameplayWorld` per run; the cat never changes world/scene
between sections or loops.

### Constants & concepts

- `STEPS = 13`: each logical section has **13 landings** = start pad (slot 0) + 11 prop landings
  (slots 1–5, 7–11) + one **mid pad** at slot 6 (a safe pad: lounge on even sections, plain on
  odd). The boundary/exit pad is the final prop landing (slot 11) — touching it is the next
  section's start.
- `BAND_H = 6.5 m`: height of one themed tower band/section; `STEP_RISE = 0.50 m` between landings;
  start top at `y = 0.55`.
- `SPAWN_AHEAD = 6`: landings ahead of the cat that exist in the scene (~2–6 live ahead, never the
  whole tower). `CLEANUP_EVERY = 12` frames: old props/pads/coins/bands below the lava are freed.
- Lava tracks the cat with `LAVA_TRACK_GAP = 4.4 m` (never lags further behind) and rises at
  `CHASE_RISE = 0.26 m/s` (finale slightly faster). Falling below the lava/`KILL_Y` respawns at the
  last checkpoint in the same world.
- `section_idx` = logical section 0–31; `section_ordinal` = absolute count since run start (grows
  across loops); `_cur_seq`/`_cp_seq`/`_front_seq`/`_scope_lo` = route sequence bookkeeping.
  Route sequence = `section_ordinal * STEPS + slot`.
- Signals: `section_advanced(prev_idx, next_idx, theme_id, wrapped)` (AppShell listens for ambience
  crossfade/transition guard), `lounge_requested`, `emote_wheel_requested`, `prompt_changed`,
  `respawned(pad, reason)`, `chase_warning_changed`, `contact_logged`, `photo_requested`,
  `toast_requested`. (`exit_reached` is legacy and never emitted in product.)

### Route layout (`game/rooms/section_layout.gd`)

Each section's 13 landings are placed around the **perimeter** of the 11 × 14 m room in a clockwise
ring: start front-left → left lane → back-left corner → back row → back-right corner → right lane →
front-right corner → front lane → boundary pad. `RING_PLANS` (per-section authored plans, validated
by the generators/checks) gives scale/yaw/positions; `landing_spec(section, slot_idx)` returns the
landing spec (pad/prop, position, yaw, scale, sequence). Footprints come from `FOOTPRINTS` (per
family/variant, scaled ~1.10–1.32×) and pads are scaled ~1.20×. Overlaps/gaps and room bounds were
SAT-validated when the plans were generated; **if you change `RING_PLANS` or footprint sizes, keep
0 overlaps, gaps ≥ ~0.06 m and bounds inside `ROOM_BOUNDS`**. Start-pad scales/moves per section so
the opening chase camera is not wall-clamped.

`SectionLayout.build(section)` produces the list of landing dicts used by the world and by tests.
Landings are ordered by sequence; the world spawns them incrementally.

### Streaming loop

On `build()` the world sets up the player, camera, lava, the tower shaft (`TowerShaft`, see below),
spawns the start pad + initial horizon, and connects input. Each physics/process frame:

1. Track cat progress → spawn next landing(s) until `_front_seq` reaches `_cur_seq + SPAWN_AHEAD`
   (one prop build typically per frame; bands are spawned on their own frame to spread cost).
2. When the cat lands on the boundary/exit pad, **book-keep the logical advance in the same world**:
   `Game.set_section(next_idx)`, `section_ordinal += 1`, theme visuals (`TowerShaft.set_theme` +
   palette crossfade), save checkpoint with batched/deferred writes, emit `section_advanced`.
   The next section's start pad is the same physical boundary pad (one band higher).
3. Lava rises/tracks; cleanup frees nodes/bands below it (`freed_events`); checkpoints keep needed
   nodes alive.
4. Contact/landing logic routes paw contact to the prop's `TactileProp` handler (see §4) and logs
   contact events to `Game.log_contact`.
5. Respawn (lava/fall or `R`/debug path): reset player to the active checkpoint in the same world,
   rebuild/reset affected props, brief HUD message (`_request_respawn(reason)`).

`GameplayWorld` also owns **coins** on landings (collected via proximity/landing, `Game.add_run_coins`),
loop bonus (`Game.loop_bonus`, silent bank at wrap), chase warning, lounge prompt/door (mid pad),
respawn grace, and the camera bounds.

### Tower shaft backdrop (`game/rooms/tower_shaft.gd`)

A persistent `WorldEnvironment`, shadowed directional sun and a cat-follow fill light, plus one
**band** per live section ordinal: checker walls (world-space `checker.gdshader`), open top, floor
rim/ledges without colliders, baseboard/rail/crown/wainscot, glow bead string, and theme-specific
motifs for all 8 themes (crayons/stars/lanterns, butter medallions/croissants/rolling pins, piano
keys/notes, kiwi/boba/lavender, honeycomb/bees, candy hearts/lollipops, moon/pots, boiler
portholes/pipes/gauges/vents). `add_band(ordinal, section_idx, theme_id, height)` / `remove_band` /
`set_theme(theme_id, instant)` / `update_fill(cat_pos)`. First band shader compile is the most
expensive bit (~90 ms); later bands ~9–14 ms. The old enclosed `room_shell.gd` is still present for
menu/lounge/studio use and fallbacks, not used for the climb bands.

### Performance facts worth knowing

- Boundary frames: ~8 ms avg / 14 ms max in the 33-section bot run; overall ~2 ms avg. The exit save
  is wrapped in `Save.begin_batch()` / `end_batch(false)` + deferred writes, and `Save.flush_pending()`
  is called on pause/home/exit, so no disk stall on the boundary.
- **Residual hitch:** building a new prop on its spawn frame can cost ~40–60 ms typical, up to
  ~156 ms worst case on the reference laptop (`spawn frames avg 48 ms / max 156 ms`). Spawns are
  spread one per frame and never coincide with the boundary, but occasional micro-stutter can be
  felt. The real fix would be off-thread/pooled prop construction; keep this in mind before adding
  heavy per-landing geometry. `SPAWN_AHEAD` gives breathing room — don't reduce it carelessly.
- Live node budget in the 33-section run: max 13 props, 3 pads, 3 coins, 3 bands, 9 world children.
- `perf_runner` (`tests/perf_runner.gd`) measures render performance on the start scene; it does
  not capture spawn hitches.

---

## 4. Props, contact & tactile behaviour

- **`game/props/prop_factory.gd`** builds the 5 "base" families (pop-it panel/wheel? see
  `catalog.families`), and **`prop_factory_extra.gd`** builds the 13 extra families — 18 families
  and 51 variants total. Builders are procedural: rounded primitives, soft-box/superellipse shapes,
  materials, labels/decals, real `StaticBody3D` colliders whose top is at local `y=0` (the landing
  surface). Each prop has a stable *state key* consumed by `TactileProp`, a footprint, collision
  bodies for each breakable piece/column, contact points, and labels.
- **`game/props/tactile_prop.gd`** is the base class for every giant prop. It owns:
  - landings vs steps (stronger dip on landing), entry/exit weight, and **soft squish** (sustained
    dent + side bulge on soft families; rigid controls stay at 0);
  - **pop-it** bubbles: each bubble has DomeOut + DentIn geometry + a permanent socket ring; contact
    toggles dome→concave dimple and next footfall pops it back out (never scales the bubble away);
  - **breakables**: pink chocolate bar (crack stages 1–2 → warning ≈1.9 s → split ≈3.1 s into two
    halves + five tumbling shards; hollow/filling revealed; colliders off, fair grace ≈3.1 s),
    wafer relay (6 blocks / 3 column colliders; landed column turns into an island, other columns
    shatter/fall, last island collapses on leaving), heart-box snap-heart (two halves), butter
    crust chips;
  - wobble/FX-only props, contact audio queue, respawn reset, `part_at(world_pos)` mapping.
- Do **not** change collider tops away from `y=0` for landings: the player capsule/feet and the
  bot rely on real static colliders at the visual top. Soft props keep honest static colliders while
  the visual root compresses/bulges visually.
- **Adding a prop variant** touches: `content/catalog.gd` (`_build_props`: family/variant metadata,
  footprints, label, state key), the appropriate factory function (`prop_factory*.gd`), optionally
  `TactileProp` behaviour for the new family, `section_layout.gd` `FOOTPRINTS` if the size differs,
  `tests/prop_extra_smoke.gd` if it's in the extra families, and tests. Check the builders for a
  close existing variant to copy. Run `prop_extra` (or `prop_extra_smoke.tscn`) to validate
  colliders/labels/behaviours.
- Named behaviours: look for `popit`, `pink bar`/`crackable`, `wafer relay`, `snap-heart`,
  `butter crust`, `squish`, `soft` in `tactile_prop.gd` and `prop_factory_extra.gd`. Test contract in
  `tests/tactile_toggle_collapse_test.gd` (316 assertions).

---

## 5. Cats, rig & animation

- **Shared downy-fur body (`v0.1.0+`):** `assets/cats/kitten_recolored.glb` is the active shared
  rig (`KittenRig` armature, uniform 0.8283× scale to 0.82 m with zero body morphing/stretching,
  matte plush fur shading, fur-matched `Eyelids`, glossy obsidian-espresso `Eyes`, and **19
  lowercase actions** including 2.4 s `scuba`). `assets/cats/kitten_body.glb` (sha256 `9fa229fb…`)
  remains untouched in the repository for provenance/audit checks; do not modify it.
- **Special Banana Cat (`v0.1.1+`):** `assets/cats/banana_cat.glb` (`custom_glb` in `Catalog`,
  `no_cosmetics: true`) is a crease-locked 3D vertex-color painted banana-suited kitten built via
  `CatBuilder._build_custom_glb()` (`assets_src/kitten_recolor/paint_banana_cat.py`).
- `game/cats/kitten_body.gd` wraps loading the shared GLB, skin material swapping, animation
  playback, and bone-follow cosmetics anchors. `legacy_cat_smoke.tscn` protects invariants: all 14
  standard cats build on the shared rig with 14 distinct hand-painted skins and 6 skeleton-tracking
  anchors + `scuba`, and `banana-cat` builds from its custom GLB and enforces `no_cosmetics` (15
  cats total).
- **Cast:** **13 playable cats** (8 starters + 4 unlockables + special **Banana Cat**, 500 coins),
  Pouf the companion and Boiler Cat — **15 total**. IDs/names/colours/lore/favourites/unlock prices
  live in `content/catalog.gd` (`_build_cats`). Skins for the 14 shared-rig cats are hand-painted
  downy-fur PNGs under `assets/skins/` (source pipeline in `assets_src/kitten_recolor/`).
- **Animation & the procedural fallback:** all 14 shipped cats go through `CatBuilder.build()` →
  the shared `KittenBody` GLB (the `CatRig` node still provides the structural pivots, animation
  state machine/emote mapping, cosmetic slots and interfaces). `cat_rig.gd` also contains the
  **procedural fallback** rig (used only if the shared GLB is missing or `opts.procedural=true`);
  keep both paths compiling if you touch `CatBuilder`. Emote names are in `Catalog.EMOTE_IDS`.
  **Scuba** is authored in Blender source `assets_src/cat3/kitten_clean.blend`; the pose math lives
  in `assets_src/cat3/tools/scuba4_pose.py`, baked by `bake_scuba4.py`; see that folder's README for
  the full Blender 5.2 workflow (headless `blender -b`), verification scripts and the 19-action
  contract. `game/cats/cat_rig.gd` also contains the procedural animation fallback/rig; check which
  path a given cat uses before editing.
- **Cosmetics:** `game/cats/cosmetic_builder.gd` attaches 12 costume sets / 26 pieces / 6 trails to
  `CatRig` cosmetic slots using the bone-follow anchors. Cosmetic data & prices: `Catalog._build_cosmetics`.

---

## 6. Player & camera

- `game/player/player_controller.gd`: `CharacterBody3D` on Jolt; camera-relative movement, coyote
  time (0.12 s), jump buffer (0.13 s), variable-height jump (holding Space/K), sprint, crouch/edge
  guard, capsule r=0.26 / h=0.82, gravity 21, `KILL_Y=-4`. Footsteps every 0.42 m feed audio.
  It supports automated control (`auto_control`/`input_enabled`) used by bots/tests; don't break
  those hooks.
- `game/player/chase_camera.gd` (`ChaseCamera`): reference-locked close third-person camera —
  `DIST=4.25 m`, `ELEV_DEG=38°`, `FOV=58°`, mouse sensitivity 0.003, pitch clamp 14–62°, smooth
  follow 11, look-ahead 0.75, anchor/look height 0.42, V recenter, optional follow smoothing;
  clamped inside room bounds; cat typically 12–16% of frame height (golden start ≈14.8%).
  Camera-relative WASD uses camera yaw. Room bounds are widened a little at the start so the
  opening view is not wall-clamped.
- In lounges the camera uses the same `ChaseCamera` with lounge bounds and collision-aware framing.

---

## 7. UI system

- `ui/ui_kit.gd` — design tokens (`UIKit` colours/radii/type scale) and builders (`label`, `button`,
  `panel`, `icon`, `hbox/vbox`, `spacer`, sliders…). See [`DESIGN.md`](DESIGN.md). **Use these
  helpers/tokens** rather than raw literals in new UI.
- `ui/icons.gd` — original vector icon set drawn with `CanvasItem` primitives.
- `ui/kit_slider.gd` — accessible custom slider (mouse drag/click, keyboard/controller left-right,
  visible focus).
- `ui/hud.gd` — minimal in-game HUD + modal overlays: pause menu, controls reference, emote wheel,
  loop celebration, photo mode/frame, compact lava/chase warning, contextual lounge prompt, brief
  respawn toast. Routine pad/coin/section events are deliberately quiet (no toasts) — preserve that.
- Screens: `home_screen`, `cat_select_screen`, `wardrobe_screen`, `settings_screen`,
  `lounges_screen`, `rooms_screen`, `credits_screen`, `error_screen`.
- **All text** goes through `Loc.t(key)` (`core/loc.gd`); every key has EN + FR. Adding a string =
  add EN and FR entries (same key) — `systems_smoke` checks key parity. Dynamic values use
  `Loc.t("key", {placeholders})` / format helpers as existing code does.
- Layout is responsive across 1920×1080 down to ~1280×800 and text scales (see `ui_aux_smoke`
  reflow checks). UI is built in code; there are no editor `.tscn` screens to forget to update.
- `ui/app_shell.gd` handles focus/mouse transitions: gameplay captures the mouse; menus/overlays
  show the cursor; opening pause/emote/photo releases it.

---

## 8. Save, economy & settings

- `core/save_store.gd` — `Save.data` dictionary, schema v1 (`Catalog.SAVE_SCHEMA`), saved to
  `user://profile.json` with `profile.bak.json` backup and temp-file atomic replace. Includes
  recovery when primary is corrupt/missing. Keys cover profile/economy/ownership/equipped,
  checkpoint (`section`, `mode`, `pad`), loop progress, unlocks, treats/claims, contacts etc.
  See the top of the file for the schema/defaults and helper functions (`Save.add_coins`,
  `Save.set_checkpoint`, `Save.clear_checkpoint`, `Save.begin_batch`, `Save.end_batch`,
  `Save.schedule_save`, `Save.flush_pending`, `Save.start_session`). **Always mutate through
  `Save` helpers / mark dirty; don't write the JSON yourself.** Batch hot-path changes (world
  boundary) and call `flush_pending()` when leaving to menu/pause/quit.
- `core/game.gd` translates gameplay events into Save mutations + signals (coins, checkpoint,
  loop bonus, unlocks). Checkpoints are saved on safe pads/boundaries; `--qa-*` tests may reset
  `Save.reset_profile()` in isolated profiles.
- Economy: 61 store offers (cats/costumes/trails/treats/platters); coins from climb pickups,
  loop bonuses, pads; fixed prices in Catalog; no real-money purchases, no pay-to-win stats.
- `core/settings.gd` — separate `user://settings.cfg` + backup; bus volumes, mute, language,
  camera sens/invert, reduced effects/motion, text scale, fullscreen, quality. Applies to
  `AudioServer` buses and the window on change; persists immediately. Tests restore/modify settings
  in isolated profiles.
- **User data locations** (Godot default `user://`):
  - macOS: `~/Library/Application Support/Godot/app_userdata/Kitten Tower/`
  - Windows: `%APPDATA%\Godot\app_userdata\Kitten Tower\`
  - Linux: `~/.local/share/godot/app_userdata/Kitten Tower/`
  - Files: `profile.json` (+ backup), `settings.cfg`, `photos/`, optional debug `contact_log.json`.
  - Tests use a throwaway profile (`builds/.dev-profile/`), never your real saves.

---

## 9. Audio

- `core/audio.gd` (`AudioDir` autoload): bus layout, volumes/mute from Settings, music crossfades,
  ambience loops per theme, pooled one-shots with round-robin variation, UI cues, meows, emotes,
  trail sounds, and the **contact library** (footsteps/pad/prop sounds chosen by contact family &
  variant). OGG assets live in `audio/{music,ambience,sfx,contact,meows,emotes,trails,ui}` (16 MB).
- `assets_src/audio/` contains the generation specs (`audio_spec.json`, `mix_plan.json`, README) and
  `tools/build_audio.py` can rebuild the audio bank (synthesised originals; not sample-copied).
  `docs/AUDIO_REPORT.md` is the long inventory/loudness report.
- Tests run with `--audio-driver Dummy` so no sound plays during headless runs. Human listening is
  still the right way to judge changes; don't alter volumes globally to hide a local problem.

---

## 10. Co-op (local loopback rooms + headless server)

- `server/coop_authority.gd` — pure authoritative room/seat/state/claim rules (no networking),
  unit-testable. `server/coop_server.gd` — Godot ENet server node that must be named **`CoopNet`**
  at `/root` so RPC paths match. `server/run_coop_server.gd` — dev/staging launcher; exported Linux
  server uses `server/server_entry.tscn`. `server/COOP_PROTOCOL.md` documents messages.
- `game/coop/coop_client.gd` — client adapter used by the game (`coop.connect_loopback(code)` etc.);
  `coop_protocol.gd` — shared constants/pure validation.
- Product scope: **local loopback only** — up to 4 pals on one machine, room codes, shared climb
  state/checkpoint/coins/treats. No public matchmaking, NAT traversal, remote live-avatar ghosting
  or online accounts. `ui/rooms_screen.gd` is the create/join UI.
- Run the server locally (use the Godot binary path you set for the editor/engine):
  ```bash
  "$GODOT_BIN" --headless --path . --script res://server/run_coop_server.gd -- --port 28700
  # no GODOT_BIN? on macOS:
  /Applications/Godot.app/Contents/MacOS/Godot --headless --path . --script res://server/run_coop_server.gd -- --port 28700
  ```
  Tests: `python3 tools/coop_test.py` and `python3 tools/coop_rooms_ui_test.py` (see
  `docs/OPERATIONS.md` §3 for env details/log paths).
- `game/steam/steam_bridge.gd` — config-gated stub only. **Steam is not configured** (no AppID /
  depot / SDK; no `steam_appid.txt`). Keep it fail-closed.

---

## 11. Content data (`content/catalog.gd`)

One autoload builds every authored content table and exposes lookups: `Catalog.cat(id)`,
`Catalog.family(id)`, `Catalog.theme(id)`, `Catalog.section(id)`, `Catalog.lounge(id)`,
`Catalog.all_playable_cats()`, `Catalog.total_sections()`, `Catalog.next_section_index(idx)`,
`Catalog.lounge_for_section(idx)`, `Catalog.theme_sections(theme_id)`, plus arrays/constants for
themes, lounges, emotes, trails, treats, platters, costume sets/pieces and store offers, and
`VERSION`/`SAVE_SCHEMA`/`CAT_HEIGHT`. Counts at `0.1.2`: 15 cats (13 playable + Pouf + Boiler Cat),
18 prop families, 32 sections, 4 lounges, 12 costume sets / 26 pieces, 6 trails, 62 offers. **If you
add content, add it here first**; builders and save validation mostly iterate Catalog. `tests/systems_smoke.gd`,
`dump_catalog.tscn` and `legacy_cat_smoke` catch many mismatches.

Authored sections = 8 themes × 4 sections, each with an ordered list of 11 prop family/variant
entries + pattern + theme id + lounge flag. `section_layout.gd` turns that into the ring route.
Themes include the full band palette & motif definitions used by `tower_shaft.gd` and prop
materials.

---

## 12. Art & audio sources

- Shipped runtime assets: `assets/` (cats GLBs + textures, 14 skins PNG, icons/icon.svg +
  icon.icns, fonts Fredoka/Nunito, small procedural textures) and `audio/` — tracked in Git.
- Editable source art lives in `assets_src/` (tracked except backups): `assets_src/cat3/` holds the
  Blender file + `tools/` scripts for the shared kitten rig & Scuba; `assets_src/audio/` holds
  specs; see `README.md` files there. Generated `*.blend1` backups are ignored.
- Runtime geometry for props/rooms/UI icons is procedural in GDScript (`game/mesh_kit.gd`,
  `prop_factory*.gd`, `room_shell.gd`, etc.) — there are no per-room imported scenes to edit.
- See [`ASSET_PROVENANCE.md`](ASSET_PROVENANCE.md) for what is original, the owner-approved shared
  cat exception, and third-party licenses.

---

## 13. Invariants & things that bite

- **Don't bring back loading.** No loading screen, no per-section scene rebuild/teleport. Section
  changes happen in `GameplayWorld` on the same player/world node. The loading screen component was
  removed; audit/tests expect none.
- **One cat body.** All 14 cats use the shared clean rig; don't add per-cat body GLBs or extra tail
  add-ons. Preserve `assets/cats/kitten_body.glb` hash (`9fa229fb…`).
- **Collider top = `y=0`** for landings; static colliders stay honest under squish. Keep fair
  break grace (pink bar ~3.1 s) and wafer support behaviour.
- **Quiet HUD:** routine coins/pads/section clears do not toast. Only respawn note / compact lava
  warning / contextual lounge prompt / loop etc. as designed.
- **No debug UI in product views.** QA hooks are CLI-only (`--qa-*`), never visible in normal play.
- **Camera bounds:** `ChaseCamera` room bounds + start-pad placement are tuned together; if you move
  pads/walls, re-check golden camera measurements (`camera_measure()` in `GameplayWorld`, used by
  `route_test`/`golden_runner`).
- **Don't commit local-only folders**, and don't let tooling write into `res://` at runtime (only
  photos/contact log via `user://`).
- **Saves:** don't change schema keys without migration (`Catalog.SAVE_SCHEMA`); use `Save` helpers.
- **Localisation:** add EN + FR together; `ui_aux_smoke`/`systems_smoke` check parity/contrast.
- **Performance:** avoid heavy work in `_process`/`_physics_process` per frame; procedural builds
  happen at spawn/load. Profile with `tests/perf_runner.tscn` and `route_test` frame stats before
  adding heavy props/subdivisions.

For concrete "where do I edit X" recipes, see [`DEVELOPMENT.md`](DEVELOPMENT.md). For test coverage
and QA hooks, [`TESTING.md`](TESTING.md).
