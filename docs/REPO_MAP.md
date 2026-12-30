# Repository map — every folder, file and rule

A guided map of what is in the repo, what is deliberately **not** in the repo, and where to find
things. For the "how it fits together" narrative see [`ARCHITECTURE.md`](ARCHITECTURE.md).

## Top level at a glance

```
kitties/
├─ project.godot            Godot 4.7.2 project settings: boot scene, eight autoloads, window, Jolt, renderer, ETC2
├─ export_presets.cfg       Windows Portable / Steam Windows / Linux Desktop / Linux Server / macOS Universal presets + exclude rules
├─ README.md                Project overview, quick start, downloads, doc index (start here)
├─ LICENSE.md               Proprietary project license; third-party pointers
├─ RELEASE_NOTES.md         Current v0.1.2 player/dev release notes (features, Mac/Linux sections, honest limits)
├─ CHANGELOG.md             Version/rebuild history at a glance
├─ THIRD_PARTY_NOTICES.txt  Engine/font/tool licenses (ships with game)
├─ CONTRIBUTING.md          Short pointer to docs/CONTRIBUTING.md (or see docs)
├─ .gitignore/.gitattributes/.editorconfig
├─ .github/ISSUE_TEMPLATE/   Bug-report / idea templates + link to onboarding issue #1
├─ docs/                    Onboarding, architecture, development, testing, release, design, provenance
├─ core/                    Autoloads & boot: app, game, save, settings, audio, input, loc
├─ game/                    Gameplay & 3D code (tower, rooms, props, cats, player, lounges, stage, coop, steam)
├─ ui/                      Screens, HUD, overlays, UI kit, icons
├─ content/                 catalog.gd — single source of truth for content/economy
├─ server/                  Authoritative co-op room server, protocol docs
├─ assets/                  Shipped art: cats/GLBs/skins/icons/fonts/textures (tracked; ~50 MB)
├─ audio/                   Shipped OGG music/ambience/SFX/contacts/meows/emotes/trails/UI (tracked; ~16 MB)
├─ assets_src/              Editable source art & specs: cat3 Blender rig, audio specs (tracked; ~9.5 MB)
├─ tests/                   Headless suites, QA/capture harnesses, probes (tracked; see tests/README.md)
├─ tools/                   dev.py, export/release/audit scripts, asset generators, Mac helpers (tracked; see tools/README.md)
└─ builds/                  (git-ignored) local builds, test logs, isolated test profile, native Mac release output
```

## Tracked vs local-only

**Committed** (`git ls-files`): the runtime project (`core/`, `game/`, `ui/`, `content/`, `server/`),
shipped assets/audio, their `.import`/`.uid` Godot metadata, `assets_src/` editable sources,
`tests/`, active `tools/`, `docs/`, root docs/config. `.import` and `.uid` are tracked on purpose:
standard Godot practice; a fresh clone imports deterministically (`python3 tools/dev.py import`).
`.godot/` (the import cache) is **not** tracked.

**Git-ignored — local only, never needed in a clone:**

| Folder | What it is on the maintainer/build machine |
|---|---|
| `_legacy/` | The old pre-redo prototype archive (~2.9 GB). History only; never import from it. |
| `inspirations/` | Private reference reels/boards used for art direction (~39 MB). Never ships or gets published. |
| `redo-kit/` | Historical rebuild kit: reference boards, AI redo skill, audits (~1.3 GB). Not needed for development. |
| `redo-state/` | Rebuild evidence, screenshots, logs, audits, press-kit source, old notes (~2.9 GB). Historical record; tests may write scratch logs here. |
| `dist/` | Release artifacts & clean-install test roots on the build machine (~2 GB). Published via GitHub Releases, not Git. |
| `builds/` | Your local dev outputs: `dev.py` builds, test logs (`builds/test-logs/`), isolated profile (`builds/.dev-profile/`), Mac native release output (`builds/mac/release/`). |
| `tools/engine/` | Local Godot 4.7.2 binaries (git-ignored engine; download from godotengine.org). |
| `.godot/` | Godot import cache, always regenerated. |
| `*.log`, `*.tmp`, `*.blend1`, `__pycache__/`, `*.pyc` | Scratch/backups. |
| `.env`, `export_credentials.cfg`, `*.p12`, `*.pem`, keys, certificates | Local secrets/signing; **never commit**. |

A fresh clone contains none of these folders except `builds/` when you create a build/test log.
The docs marked "historical" (`docs/OPERATIONS.md`, `CHANGELOG.md` history, `redo-state/`) are
optional background from the rebuild; the curated guides above them are current.

## Source folders in detail

### `core/` — autoloads & app plumbing

| File | Role |
|---|---|
| `boot.tscn` / `app.gd` | Main scene → boot. Dispatches QA modes, coop-server feature, or `AppShell`. |
| `game.gd` | Domain state + signals (screen, run, section, checkpoints, coins, lounge, toasts, contacts), lifecycle helpers. |
| `save_store.gd` | Profile schema/atomic save/backup/recovery; batching (`begin_batch`, `end_batch`, `schedule_save`, `flush_pending`); save helpers. |
| `settings.gd` | Audio/camera/accessibility/language/fullscreen/quality settings persisted in `user://settings.cfg`. |
| `audio.gd` | `AudioDir`: buses (`Music, SFX, Contact, Ambience, Voice, UI`), music/ambience, pools, contact library, meows/emotes/UI cues. |
| `input_setup.gd` | InputMap actions, key/gamepad bindings, device detection & prompt labels. |
| `loc.gd` | EN/FR string tables and `Loc.t()`. |
| `auto_updater.gd` | `AutoUpdater`: standalone Windows GitHub Releases self-updater (silent no-op offline/editor/macOS/Linux). |

### `game/`

| Path | Role |
|---|---|
| `tower/gameplay_world.gd` | **The endless climb engine**: streams the ring sections, boundary advancement in the same world, lava/chase, checkpoints/respawn, coins, loop bonus, lounge door, camera, shaft setup. Start here to understand gameplay. |
| `rooms/section_layout.gd` | Ring route plans, footprints/pad sizes, landing specs (13 per section) + SAT-validated plans. |
| `rooms/tower_shaft.gd` | Streaming themed tower bands (walls/motifs/env/sun/fill) for the climb. |
| `rooms/safe_pad.gd` | Porcelain safe pads/checkpoint plaque/ring build. |
| `rooms/room_shell.gd` | Enclosed checker-room builder used by menus/lounges/studio/fallback. |
| `props/prop_factory.gd` | Builders for 5 base prop families (incl. pop-it bubble sub-assembly). |
| `props/prop_factory_extra.gd` | Builders for 13 extra prop families (total 18). |
| `props/tactile_prop.gd` | Per-prop behaviour: contact, pop-it invert, breakables, squish, wobble, audio, respawn reset. |
| `cats/kitten_body.gd` | Loads the shared clean-rig GLB, skins, animation playback, morphs, bone-follow anchors. |
| `cats/cat_builder.gd` | Builds a cat: shared body + CatParts + fur + cosmetics; procedural fallback path. |
| `cats/cat_parts.gd` | Per-cat original add-on geometry/morphs on shared-body anchors. |
| `cats/cat_rig.gd` | `CatRig` node: animation state machine/emotes, cosmetic slots, procedural fallback rig. |
| `cats/cat_fur.gd`, `cosmetic_builder.gd` | Fur/marking material finish; 12 costume sets/26 pieces/6 trails on slots. |
| `cats/kitten_body.glb` (assets) | Shared runtime model; source/rebuild is `assets_src/cat3/`. |
| `player/player_controller.gd` | `CharacterBody3D` controller on Jolt: camera-relative movement, jump/coyote/buffer, sprint/crouch, footsteps, auto-control hooks. |
| `player/chase_camera.gd` | Third-person chase camera (distance/pitch/FOV/look/mouse/collision+bounds/V recenter). |
| `stage/menu_stage.gd` | Live 3D Home diorama & Cat Select/Wardrobe preview studio. |
| `social/lounge_world.gd` | Four walkable lounges: geometry, collisions, stations (treats/photo/mirror/music/seat), camera, prompts. |
| `coop/coop_client.gd`, `coop_protocol.gd` | Local loopback co-op client adapter + protocol constants/validators. |
| `steam/steam_bridge.gd` | Config-gated stub (fail-closed, no SDK). |
| `mesh_kit.gd` | Shared procedural mesh/material/label toolkit for props, rooms, cats. |

### `ui/` — screens, HUD, kit

`app_shell.gd` (worlds, routing, layers, pause/emote/photo, QA smoke) · `home_screen.gd` ·
`cat_select_screen.gd` · `wardrobe_screen.gd` · `settings_screen.gd` · `lounges_screen.gd` ·
`rooms_screen.gd` · `credits_screen.gd` · `error_screen.gd` · `hud.gd` (HUD + modals) ·
`lounge_overlay.gd` (lounge HUD/treats) · `ui_kit.gd` (design tokens + component builders) ·
`icons.gd` (vector icons) · `kit_slider.gd` (accessible slider).

### `content/`, `server/`, `tests/`, `tools/`, `assets_src/`

- `content/catalog.gd` — all authored content/economy data and lookups (cats, families, themes,
  sections, lounges, costumes, trails, treats/platters, offers, emotes).
- `server/` — `coop_authority.gd` (pure room rules), `coop_server.gd` (`CoopNet` ENet server),
  `run_coop_server.gd` (dev launcher), `server_entry.tscn` (exported Linux server entry),
  `COOP_PROTOCOL.md`.
- `tests/` — see [`tests/README.md`](../tests/README.md), the section below and
  [`TESTING.md`](TESTING.md).
- `tools/` — see [`tools/README.md`](../tools/README.md).
- `assets_src/` — `kitten_recolor/` (Blender source `kitten_recolored.blend` + Python 3D downy-fur
  coat & Banana Cat painting/export scripts), `cat3/` (historical clean rig `kitten_clean.blend` +
  Scuba pose helpers), `audio/` (specs/readme for generated audio).

## Tests index

Fast suites in `dev.py test`: `pass4_smoke`, `controls`, `legacy_cat`, `systems`, `prop_extra`,
`ui_aux`. Full-only: `tactile`, `route`, `lounge_walk`. Other files in `tests/` are optional probes,
capture/QA harnesses and historical runners — `tests/README.md` categorises each. Run tests with
`python3 tools/dev.py test`; details in [`TESTING.md`](TESTING.md).

## Tools index

`tools/dev.py` (daily driver), `tools/macos_package_native.py` (Mac native sign/DMG/pkg),
`export_macos.ps1`, `export_release.ps1`, `package_release.ps1`, `package_macos.ps1`,
`clean_install.ps1`, `audit_*.py`, `mac_*.py`, `installer.nsi`, `gen_*.py`, `build_audio.py`,
`coop*_test.py`, `hidden_run.ps1`, `mac_support/`. Full descriptions and which platform each is for:
[`tools/README.md`](../tools/README.md).

## Docs index

| Doc | Purpose |
|---|---|
| `docs/KODA_START_HERE.md` | koda41518's personal hub: write access active (re-sent & accepted 2026-12-30), current v0.1.2 state, what changed since 23 Dec, first real-Mac checklist, contribution workflow, links. |
| `README.md` (root) | Public project overview, feature summary, quick start, screenshot gallery, download table. |
| `docs/ONBOARDING.md` | Day-one Mac-based setup, first commands, first task, glossary, snags. |
| `docs/ARCHITECTURE.md` | How the game works (boot/autoloads, flow, streaming climb, props/tactile, cats, player/camera, UI, save/economy, audio, coop, catalog, art). |
| `docs/DEVELOPMENT.md` | Daily commands, edit recipes, debugging, conventions, asset pipelines. |
| `docs/TESTING.md` | Suites, coverage, QA hooks, writing tests, what isn't tested. |
| `docs/BUILD_AND_RELEASE.md` | Exports per platform, Mac native build/DMG/pkg/sign, Windows installer pipeline, Linux server, GitHub Releases, version bump checklist, release caveats. |
| `docs/CONTRIBUTING.md` | Access (koda41518), direct-to-main workflow, expectations, releases, communication. |
| `docs/REPO_MAP.md` | This file. |
| `docs/ASSET_PROVENANCE.md` | Origin/licensing of code, cat body, art, audio, fonts, tools. |
| `docs/DESIGN.md` | UI design system/tokens (colours, type, spacing, components, accessibility). |
| `docs/AUDIO_REPORT.md` | Detailed audio inventory/levels/audit (historical + reference). |
| `docs/OPERATIONS.md` | Long historical release/ops runbook from the rebuild (server, installer, clean-install harness, Steam blocker, Mac lane, audits). Optional reference. |
| `docs/images/` | Screenshots used in README (from the built game). |

## A note on the historical audit folders

If you received a copy of Anwar's working folder rather than a fresh clone, you'll see `redo-state/`
(gate evidence, `audit-final.log`, `PLAYTEST-*-RESULTS.md`, `MACOS_RELEASE.md`, etc.),
`redo-kit/skill/kitten-reels-redo/` (the redo process/reference docs and `redo_audit.py`), `_legacy/`
(prototype) and `inspirations/` (private references). **You don't need any of it to develop, test,
build or ship the game**, and none of it should be published or committed. The final rebuild audit
recorded `AUDIT PASS 220 passed / 0 failed / 1 warning` (the warning is the owner-only Steam
credential blocker). If you ever need a past decision, search those files; otherwise ignore them.
