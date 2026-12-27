# `tests/` — test suites, QA hooks & probes

Tests are original project code and are tracked. They are **excluded from every game export**
(`export_presets.cfg` → `tests/*`). Run the curated suites with `tools/dev.py test`; see
[`docs/TESTING.md`](../docs/TESTING.md) for what each proves, how to run them, timings, adding
tests and what isn't covered. Logs go to `builds/test-logs/`; test scratch output may be written
under `redo-state/...` (git-ignored).

Each runnable script normally has a tiny `.tscn` wrapper (`SceneTree`/`Node` scene) unless it is a
`SceneTree` script launched directly (`--script`) or an app-level runner selected with `-- --qa-*`.

## Curated headless suites (`python3 tools/dev.py test`)

| Suite | Files | Kind |
|---|---|---|
| `pass4_smoke` | `pass4_smoke.gd/.tscn` | Fast — boot, single streamed world, same-node section advance & wrap, quiet HUD, respawn, Save batching. Marker `PASS4_SMOKE_PASS`. |
| `controls` | `controls_checkpoint_test.gd/.tscn` | Fast — camera look/recenter, camera-relative movement, safe-pad checkpoints/respawn/reload. `CONTROLS_CHECKPOINT_PASS`. |
| `legacy_cat` | `legacy_cat_smoke.gd/.tscn` | Fast — 15 cats (14 shared downy-fur rig + special Banana Cat), distinct skins, `no_cosmetics`, Scuba clip, anchors. |
| `systems` | `systems_smoke.gd/.tscn` | Fast — save/recovery, economy, equip/buy, settings persistence, EN/FR parity, InputMap, Steam stub. |
| `prop_extra` | `prop_extra_smoke.gd/.tscn` | Fast — builds all extra prop variants/themes, colliders/footprints/labels/state keys/contact behaviours (63 builds, 4265 checks). |
| `ui_aux` | `ui_aux_smoke.gd/.tscn` | Fast — Settings, Credits, Error/Retry, Lounges screens, controls, persistence, contrast/reflow (318 checks). |
| `tactile` (`--full`) | `tactile_toggle_collapse_test.gd/.tscn` | Full (~70 s) — pop-it toggles, breakables, squish/rigid contract (316 checks). |
| `route` (`--full`) | `route_test.gd/.tscn` | Full (~60 s) — real-input bot climbs 33 sections on one world, frame stats, live-node/cleanup checks. |
| `lounge_walk` (`--full`) | `lounge_walk_test.gd/.tscn` | Full — walkable lounges physics/stations/camera/overlay tests. |

`tools/dev.py` holds the authoritative suite list (scene, markers, args) — add new curated tests
there too.

## Optional / manual harnesses

| Files | Use |
|---|---|
| `golden_runner.gd` | App-level `-- --qa-golden --out <dir> --tag golden --mode chase` → golden start/landing screenshots, `golden-contacts.json` bot drives + camera measurements. Needs a window. |
| `ui_capture_runner.gd` | App-level `-- --qa-ui --out <dir>` → 25 UI screen captures (no loading screen). Needs a window. |
| `loop_runner.gd` | App-level `-- --qa-loop` → scripted Home→climb→pause→lounge→wrap→Home session; frames for the walkthrough video. Needs a window; long. |
| `evidence_runner.gd` | App-level `-- --qa-evidence --only themes,catscenes,emotes,lounges --out <dir>` → theme starts, cat in-game/signature scenes, emotes, lounges. Windowed; writes under ignored output. |
| `endless_capture.gd/.tscn` | Start/edge/corner/mid-pad/boundary/theme/wrap screenshots from the real bot+shaft. Windowed. |
| `tactile_capture.gd/.tscn` | Close-up tactile before/during/after strips (pop-it, pink bar, wafers, heart, squish strips). Windowed. |
| `tower_shaft_preview.gd/.tscn` | Quick visual band preview. Windowed. |
| `perf_runner.gd/.tscn` | 6 s fps measurement on the start scene (vsync off, 1080p), writes `redo-state/evidence/perf/perf.json`. Windowed. |
| `save_bench.gd/.tscn` | Save-path micro-benchmark. |
| `cosmetic_smoke.gd/.tscn` | 504-build cosmetics matrix (heavy; not re-run on final 1.0.0 tree — see TESTING). |
| `lounge_capture_runner.gd/.tscn` | Lounge screenshots/evidence. Windowed. |
| `cat_beauty_runner.gd/.tscn`, `cat_capture2.gd/.tscn`, `cat_clips_probe.gd/.tscn`, `cat_pose_probe.gd/.tscn`, `cat_probe.gd/.tscn`, `cat_uvbake.gd/.tscn` | Cat rig/beauty/clips/pose probes & captures from the rig rebuild; historical/diagnostic. |
| `controls_window_probe.gd/.tscn`, `feel_probe.gd/.tscn`, `dump_catalog.gd/.tscn` | Small diagnostics (mouse-capture probe, feel probe, catalog dump). |
| `coop_room_test.gd`, `coop_rooms_ui_test.gd` | Scripts driven by `tools/coop_test.py` / `tools/coop_rooms_ui_test.py` (real server + 4 clients loopback). |

Capture/QA runners are **not** product code; they are excluded from exports and selected only by
CLI flags in `core/app.gd`/`AppShell`. When moving files, keep the matching `--qa-*` routing and
`tools/dev.py` suite paths in sync.
