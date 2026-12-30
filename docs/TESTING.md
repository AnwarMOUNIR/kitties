# Testing guide

The game has a fast, **headless** test suite you can run at any time with one command. Tests use
real project code, physics (Jolt) and, where it matters, real input actions — they are not mocks.
They run with `--headless --fixed-fps 60 --audio-driver Dummy` in an **isolated user profile**
(`builds/.dev-profile/`), so they don't open windows, don't play sound and never touch your real
saves or settings.

```bash
python3 tools/dev.py test             # fast suites (~1-2 min)
python3 tools/dev.py test --full      # + tactile, endless route, lounges (~3-4 min)
python3 tools/dev.py test route tactile
python3 tools/dev.py test --verbose   # see full Godot output live
```

`tools/dev.py test` prints each suite's verdict and a summary table. Logs are written to
`builds/test-logs/<suite>.log`. Exit code is 0 only if every selected suite passes. (A `PASS*` in
the table means the expected PASS marker was printed but Godot returned non-zero during shutdown —
report it; treat it as a flake to investigate, not a clean pass. The default suites are expected to
return exit 0 cleanly.)

Run the **full** set before pushing changes to world/props/lounges and before any release. On macOS
you are also the first real-Mac runtime check — see the checklist in
[`ONBOARDING.md`](ONBOARDING.md#youre-on-macos--youre-also-our-first-real-mac-tester-).

---

## 1. Fast suites (default `test`)

| Suite | Scene | Covers | Expected marker |
|---|---|---|---|
| `pass4_smoke` | `tests/pass4_smoke.tscn` | Boots straight to Home with no loading; one streamed `GameplayWorld` (no prebuild/swap); real-input bot climbs section 0 → boundary → section 1 on the **same world + same player** with no pause/fade/modal/toast; section 31 → 0 wrap on same nodes with bonus banked silently, no loop modal; respawn stays in same world with one short message; quiet HUD; Save batching present. | `PASS4_SMOKE_PASS checks=28` |
| `controls` | `tests/controls_checkpoint_test.tscn` | Camera look direction, no auto-align fight, V recenter, WASD camera-relative; safe pads are checkpoints; respawn returns to mid pad; reload/continue resumes mid; fresh section starts at checkpoint; single endless mode. | `CONTROLS_CHECKPOINT_PASS checks=16` |
| `legacy_cat` | `tests/legacy_cat_smoke.tscn` | All 15 cats build cleanly (14 standard cats on `kitten_recolored.glb` with 14 distinct painted skins, one tail, 6 bone-tracking wardrobe anchors and 2.4 s Scuba clip; special `banana-cat` on `banana_cat.glb` enforcing `no_cosmetics`). | `LEGACY_SMOKE_SUMMARY ok=15 failed=0` + `LEGACY_SMOKE_DISTINCT PASS cats=15` |
| `systems` | `tests/systems_smoke.tscn` | Save primary/backup recovery; fixed-price economy; buy vs equip separation; zero-power stats; settings persistence; EN/FR key parity; InputMap actions for keyboard + controller; Steam stub fail-closed note. | `SYSTEMS_SMOKE PASS` |
| `prop_extra` | `tests/prop_extra_smoke.tscn` | Builds every variant of the 13 extra prop families across all themes (63 builds): collider tops/footprints/real bodies, state-key contract, label text, visual bounds, contact behaviours, all 51 variants contact pass. | `SMOKE_RESULT PASS builds=63 checks=4265 fails=0` |
| `ui_aux` | `tests/ui_aux_smoke.tscn` | Settings, Credits, Error/Retry and Lounges screens through real controls: sliders/toggles/signals, language rebuilds, reset confirm, retry guard, lounge visit, persistence on disk, EN/FR copy, contrast math and 1280×800 @135% text reflow. Restores caller devices. | `UI_AUX_SMOKE_RESULT=PASS checks=318` |

## 2. Full-only suites (`test --full`)

| Suite | Scene | Covers | Expected marker |
|---|---|---|---|
| `tactile` | `tests/tactile_toggle_collapse_test.tscn` | Pop-it: dome→concave dimple→pop-back toggle, geometry never vanishes, persistence, step vs landing, respawn reset, `part_at` for all 51 bubbles. Pink bar: crack stages → warning grace → split into halves+shards, hollow reveals, colliders off, fair grace ≥2.9 s, uninterrupted. Wafer relay: landed column sags/island, other columns genuinely break/fall with colliders removed, last island collapses after leaving, fair support. Loose chunks: butter crust shards, snap-heart halves. Squish: 10 soft cases sustain dent/bulge and recover, 3 rigid controls untouched. (~70 s) | `TACTILE_TEST_RESULT PASS checks=316 fails=0` |
| `route` | `tests/route_test.tscn` (`-- --count=33`) | The real-input climb bot: one continuous world, walks/hops the perimeter route across **33 sections** (all 32 + wrap + loop start), 0 forced arrivals, 0 respawns, 0 nudges; records jump count, frame timing (boundary/spawn/overall), live node counts/cleanup horizon, start camera framing. (~60 s wall) | `ROUTE_TEST_PASS sections_completed=33/33` |
| `lounge_walk` | `tests/lounge_walk_test.tscn` | All four walkable lounges: real physics walking into every solid without overlap, BFS-validated paths to all five stations and the cat actually walking them, prompts, camera behind/inside bounds, overlay treats (free plain biscuit), close/cursor restore, shortcuts, emote request. | `LOUNGE_WALK_TEST_PASS` |

Run times vary with CPU/load: on the reference Windows laptop the fast set is ~1.5–2 minutes and
the full set roughly 6–8 minutes (`tactile` ~75 s, `route` ~60–130 s, `lounge_walk` ~2–2.5 minutes,
the rest mostly `pass4_smoke`/`legacy_cat`/`prop_extra`). On a fast Mac it should be quicker.
`--timeout` defaults to 300 s per suite.

## 3. Optional suites and QA / capture harnesses (not in `dev.py test`)

These live in `tests/` and `tools/` and are for deeper checks, release evidence or visual review.
They may need an actual window/desktop (not `--headless`), real time, or external tools.

| Tool | How | What it does / notes |
|---|---|---|
| Co-op room loopback | `python3 tools/coop_test.py` / `python3 tools/coop_rooms_ui_test.py` | Spawns the real room server + 4 real clients (ENet loopback), tests create/join/state/claims/shared climb and the Rooms UI. See `docs/OPERATIONS.md` §3.4. Requires Godot; writes logs to `redo-state/coop/` (ignored). |
| Cosmetic matrix | `res://tests/cosmetic_smoke.tscn` | Full 504-build cosmetics matrix. Long, and not re-run on every release; `legacy_cat_smoke` (15 cats incl. Banana Cat + `no_cosmetics`) + the wardrobe fit checks cover the shipped anchors. Run it if you touch cosmetics broadly; budget time. |
| Performance probe | `res://tests/perf_runner.tscn` (windowed, vsync off) | ~6 s measurement on the start scene → `redo-state/evidence/perf/perf.json`; last 1.0.0 reading on the RTX 4060 laptop: avg 324.9 / p95-low 276.9 / 1%-low 240.4 fps. Use it to compare your machine before/after changes. Does not measure prop-spawn hitches. |
| Save bench | `res://tests/save_bench.tscn` | Micro-benchmark of save paths (batched vs direct); useful if touching `core/save_store.gd`. |
| Golden room/camera | `-- --qa-golden --out <dir> --tag golden --mode chase` | `tests/golden_runner.gd` drives the real start + first landings and writes screenshots + `golden-contacts.json` (start/landing camera measurements, bot drive results). Needs a window; `--out` under ignored `redo-state/` by default conventions. |
| UI capture | `-- --qa-ui --out <dir>` | `tests/ui_capture_runner.gd` captures 25 UI screens to PNG (Home, Cat Select, Wardrobe, Settings, Lounges, Rooms, gameplay start/pause/emote/wheel, chase, FR, error, credits; no loading screen exists). Needs a window. |
| Loop walkthrough video | `-- --qa-loop` + ffmpeg | `tests/loop_runner.gd` plays a scripted Home→climb→pause→lounge→wrap→Home session, saves frames; `redo-state/evidence/video/` holds the 1.0.0 recording. Long (~60 s + encode). |
| Endless captures | `res://tests/endless_capture.tscn` | Walk/capture start, corners, mid-pad, boundary frames, wrap (`redo-state/endless/`). Windowed. |
| Tactile captures | `res://tests/tactile_capture.tscn` | Close-up before/during/after strips for pop-it, pink bar, wafers, snap-heart, squish strips (79 shots in 1.0.0). Windowed. |
| Theme / shaft probes | `tests/tower_shaft_preview.tscn`, `tests/evidence_runner.gd` (`-- --qa-evidence --only themes,catscenes,emotes,lounges --out <dir>`) | Visual probes for tower bands and theme/cat/emote captures. |
| Misc probes | `tests/cat_beauty_runner`, `cat_capture2`, `cat_clips_probe`, `cat_pose_probe`, `cat_probe`, `cat_uvbake`, `controls_window_probe`, `dump_catalog`, `feel_probe`, `lounge_capture_runner`, `cat_probes`, `legacy_cat_smoke` variants | Exploration/diagnostic helpers from development. Some are historical; not maintained as product gates. Read the header of a script before relying on it. |

The long historical evidence pack (screens, logs, audit JSON, compressed loop video, release
records) was kept in the maintainer's git-ignored `redo-state/` folder and is **not** needed for
normal development. Public release assets and checksums live on GitHub Releases; a clean clone
starts without any of that history.

**QA hooks are CLI-only.** `core/app.gd` and `AppShell` look for `--qa-*` in `OS.get_cmdline_user_args()`
(always after `--` on the Godot command line). Normal launches never enter those paths; keep it
that way (no QA/debug UI in product).

## 4. Adding a test

1. Create `tests/my_thing_test.gd` (`extends Node` or `extends SceneTree`), with a short header
   comment saying what it proves and the exact run command. Build real systems (autoloads are
   available in a scene; use a `.tscn` for a `Node` script so autoloads exist).
2. Structure it like `tests/pass4_smoke.gd` or `tests/tactile_toggle_collapse_test.gd`: check
   helpers increment counters, collect failures, print a single machine-readable summary line like
   `MY_THING_TEST_RESULT PASS checks=N fails=0`, write any detail log under an ignored path if
   useful, and `get_tree().quit(0 if fails == 0 else 1)`.
3. Make it **headless-safe**: don't await rendered frames/`frame_post_draw` or use screenshots;
   use physics frames/`--fixed-fps 60` for determinism; never rely on wall-clock timings except
   generous timeouts. Use isolated saves (set the profile env; `dev.py test` does it for you) and
   reset anything you change (`Save.reset_profile()` / restore settings).
4. Create `tests/my_thing_test.tscn`:
   ```
   [gd_scene load_steps=2 format=3]
   [ext_resource type="Script" path="res://tests/my_thing_test.gd" id="1"]
   [node name="MyThingTest" type="Node"]
   script = ExtResource("1")
   ```
5. Add it to `SUITES` in `tools/dev.py` (`scene`, `markers`, `what`, optionally `"full": True` and
   `args`). Run `python3 tools/dev.py test my_thing`. Update this table if it becomes part of the
   regular suite.
6. Keep tests deterministic and reasonably fast. If a test needs a window (capture/visual),
   leave it out of `SUITES` and document it in the optional table instead.

**Testing principles here:** prefer asserting real behaviour (a bot actually climbs, a collider
actually turns off, a real Save round-trips) over checking constants; if a requirement changes,
update the test deliberately and say so in the commit — never weaken a test just to get green.

## 5. What the automated suite does NOT prove

- **Visual quality, art direction and feel** — these need eyes on the running game (and the
  owner's taste is the final gate). Use `golden_runner`/captures + actually play.
- **Runtime on macOS / Linux Desktop** — the v0.1.2 Mac and Linux builds were cross-exported and
  structurally audited on a Windows machine; they had not been launched on real Mac/Linux hardware
  at publication. koda41518 (Mac-based) is our first real-Mac runtime tester — see
  [`KODA_START_HERE.md`](KODA_START_HERE.md#3-first-mission-real-mac-verification-of-v012) and the
  onboarding checklist. `dev.py test --full` on a Mac tells us whether the logic suites pass on
  Apple Silicon; `dev.py run` whether rendering/audio/input work. Linux Desktop needs a Vulkan GPU.
- **Real audio output** — tests use Dummy audio; human listening is required for sound changes.
- **Physical controllers, real installer GUI, Gatekeeper behavior, Steam integration** (Steam
  credentials/cert not supplied; stub is fail-closed), **Linux-host execution** of the server PCK.
- **Full cosmetics matrix** (`cosmetic_smoke` 504 builds) after the last rig change — see limits.
- **Long-session soak / leak testing** beyond the 33-section bot run (~342 s simulated) and the
  loop recording (~54 s).

## 6. CI

There is intentionally **no required CI gate** on `main` (it is unprotected so collaborators can
push directly). If you want a pre-push check, run `python3 tools/dev.py test` (and `--full` before
releases) and include the result in your push/PR notes. If we later add a GitHub Actions workflow,
it will be non-blocking and documented here.
