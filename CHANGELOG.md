# Changelog

All notable releases and rebuild milestones of Kitten Tower. Player-facing detail for the current
release lives in [`RELEASE_NOTES.md`](RELEASE_NOTES.md). Old rebuild evidence/logs are not tracked;
this is the human-readable history.

## Unreleased — default meow swap (2026-12-31)

- **Default cat voice changed (owner feedback):** the original default `meow-01` "chirp" was retired.
  Default cat **Tigrou** and companion **Pouf** now use the existing polite single **`mew`**
  (`meow-04`), which already matches Tigrou's displayed meow type ("mew"); Button's voice is unchanged
  (it also uses `meow-04`). `audio/meows/meow-01.wav` (+ `.import`) removed; the meow bank is now 12
  files (`meow-02` … `meow-13`, with `meow-13` the optional Boiler Cat bonus). Runtime default/fallback
  in `content/catalog.gd::cat_meow_index` is now 4; a new `systems_smoke` block verifies every cat maps
  to an existing meow, Tigrou/Pouf use the replacement, and `meow-01` is gone.
- **Audio metadata regenerated from the actual files** via `python tools/build_audio.py --verify-only`:
  `audio/audio_manifest.json`, `assets_src/audio/{audio_spec,mix_plan}.json`, `assets_src/audio/README.md`,
  `docs/AUDIO_REPORT.md` and the evidence boards now describe the 255-cue bank (12 meows; 11 regular +
  optional Boiler Cat). Mechanical audio verification: **28/28 PASS** (owner listening still pending).

## Unreleased — onboarding & repo maintenance (2026-12-30)

- **Fresh collaborator invitation for koda41518** — the 2026-12-23 write/push invite expired before
  use; a fresh write (push) invitation was sent 2026-12-30 19:10 UTC and **accepted** the same day —
  write access is active and onboarding issue #1 is assigned to koda. The repo is public, `main`
  remains unprotected (no branch protection/rulesets), so koda can push directly to `main`, manage
  issues/PRs and publish releases. (GitHub still rejects `admin` for an outside collaborator on a
  personal repo; write is the maximum available.)
- **Onboarding refresh for the public v0.1.x beta** — added [`docs/KODA_START_HERE.md`](docs/KODA_START_HERE.md)
  (personal hub: access, current state, what changed since 23 Dec, v0.1.2 Mac verification checklist,
  workflow, links); refreshed `README.md`, `CONTRIBUTING.md`, `docs/ONBOARDING.md`,
  `docs/CONTRIBUTING.md`, `docs/BUILD_AND_RELEASE.md`, `docs/TESTING.md`, `docs/REPO_MAP.md`,
  `docs/README.md` and the issue templates for the public repo and v0.1.2 state; updated the
  welcome issue (#1).

## v0.1.2 — current release (2026-12-27)

- **Full multi-platform GitHub Release support** — ships **Windows 10/11 x64** (`Setup.exe` NSIS
  installer + portable `.zip`), **macOS Universal 2** (`KittenTower-0.1.2-macOS-universal.pkg`
  installer + ad-hoc signed `.zip` fallback for Apple Silicon & Intel), **Linux Desktop x86_64**
  playable client (`KittenTower-0.1.2-linux-x86_64.zip` with Unix `0755` permissions preserved),
  and **Linux Headless Co-op Server** (`KittenTower-0.1.2-linux-server.zip`, `0755`), alongside
  `SHA256SUMS.txt` and `BUILD_INFO.json`.
- **Auto-updater platform filter fix (`core/auto_updater.gd`)** — hardened release asset matching so
  standalone Windows builds strictly pick Windows/portable archives and never select macOS, Linux
  or server `.zip` assets on multi-platform releases.
- **Wider-ring back-lane jump balance (`game/rooms/section_layout.gd`)** — rebalanced `[3, 1, 3, 2]`
  sections (Sections 2, 4, 6, 12, 14, 18, 20, 22, 24, 26) to `[2, 2, 3, 2]` for `v0.1.0`'s `+0.42 m`
  expanded tower ring so back-lane gaps stay `0.39–0.77 m` (down from `2.03–2.11 m`) with 0 SAT
  overlaps across all 32 sections.
- **Release & repo hygiene** — added the `Linux Desktop` preset and synced `macOS Universal` version
  strings in `export_presets.cfg`; switched macOS/release packaging and structural audit scripts in
  `tools/` to read `config/version` dynamically from `project.godot`; updated `tests/legacy_cat_smoke.gd`
  for the 15-cat cast (`ok=15 failed=0`); refreshed `README.md`, `RELEASE_NOTES.md`, and `docs/*`.

## v0.1.1 (2026-12-26)

- **Special playable Banana Cat (`banana-cat`)** — unlockable for 500 coins (brings the cast to 15
  cats / 13 playable). Built from a custom crease-locked 3D vertex-painted model
  (`assets/cats/banana_cat.glb`, authored via `assets_src/kitten_recolor/paint_banana_cat.py`) with
  MenuStage-calibrated matte plush shading and glossy clearcoat eyes.
- **Special no-cosmetics rule (`no_cosmetics: true`)** — Banana Cat refuses to wear other costumes;
  `CosmeticBuilder` skips attachment and `WardrobeScreen` displays a `Special cat · cannot wear costumes`
  badge while hiding Try On / Equip buttons on Banana Cat.

## v0.1.0 — first public beta release (2026-12-26)

- **New downy-fur kitten rig & 14 hand-painted cast skins** — switched the shared rig to
  `assets/cats/kitten_recolored.glb` (`KittenRig`, uniform 0.82 m scale with zero body stretching or
  morph distortion, all 19 lowercase animation clips, matte plush fur shading without grayscale
  normal-map artifacts, fur-matched eyelids, and glossy obsidian-espresso eyes) paired with 14
  freshly painted downy-fur skins (`assets/skins/*.png`, source tools in `assets_src/kitten_recolor/`).
- **Wardrobe & cosmetic upgrades** — recalibrated bone-follow cosmetic anchors to `kitten_recolored.glb`;
  replaced Chicken Booties with fluffy **Chicken Wings** (`chicken-wings`, back slot) in Chicken Cozy
  and Key Mittens with **Keynote Bow Tie** (`piano-bowtie`, body slot) in Piano Player (bundle price
  200); removed front/shoulder straps on backpacks and Cardboard Box shell for a cleaner plush fit
  and refined Office Tie chest slope; added active-tab highlighting and **Try On / Equip → Remove**
  toggles in `WardrobeScreen`.
- **Tower, lounge & UI polish** — removed pass-through perimeter wall ledges in `tower_shaft.gd` and
  expanded `section_layout.gd` platform rings ~0.42 m closer to the tower walls; streamlined Home to
  a single **Start Climb / Continue Climb** primary CTA; cleaned up Piano Den wall squares and
  scoped `G`/`J` lounge music keys to the music station prompt; updated Pause → Home button styling.
- **GitHub Releases auto-updater (`core/auto_updater.gd`)** — standalone Windows builds check
  `AnwarMOUNIR/kitties/releases/latest` on launch (fail-silent offline) and self-update + restart
  when a newer release is published.

## Pre-beta rebuild baseline (`v1.0.0` local tag, 2026-12-16 – 2026-12-23)

- **macOS Universal 2 lane added (2026-12-21)** — `KittenTower.app` for Apple Silicon (macOS 11+)
  and Intel (macOS 10.15+), flat `.pkg` installer + ad-hoc signed `.zip` fallback, custom `icon.icns`,
  `tools/dev.py`, `tools/macos_package_native.py`, and structural/PCK audits.
- **Fourth playtest response (2026-12-17)** —
  - *Continuous, loading-free climb:* single streamed `GameplayWorld`; landings/bands spawn ahead
    and free below the lava; boundary pad advances the section on the same world+player; Save writes
    batched/deferred (~8 ms avg / 14 ms max boundary frame); loading screen retired.
  - *Perimeter tower route & bigger landings:* clockwise edge-hugging ring route, props 1.10–1.32×,
    pads 1.20×, opening camera unclamped, streamed themed `tower_shaft.gd` bands.
  - *Real tactile props:* pop-its invert to concave dimples and pop back; pink bar, wafer relay,
    snap-heart, butter crusts crack/split/tumble; soft butter/dough/gummy/boba/bee/kiwi/honey/
    heart-box squish under weight.
  - *Scuba v9:* nose paw on pink nose, free arm waving in front of chest/face, both eyes clear.
- **Third pass (2026-12-16)** — quiet HUD; unified Boiler Cat; clean Blender-animatable rig; full
  menu/wardrobe/settings/lounge/co-op product loop; Windows installer/zip and Linux server release.
- **Second pass & initial rebuild (2026-12-16)** — fresh procedural 3D product replacing the old
  prototype: 8 themes × 4 sections, 18 prop families, 4 walkable lounges, UI design system, 256-cue
  synthesised audio bank, save/economy, EN/FR localization, co-op room server, and headless test suites.

## Versioning

- `MAJOR.MINOR.PATCH`; released as GitHub tags `vX.Y.Z` with binaries on GitHub Releases (`0.1.x`
  public beta series).
- For a new release, follow the version bump checklist in
  [`docs/BUILD_AND_RELEASE.md`](docs/BUILD_AND_RELEASE.md#5-publishing-a-release-github-releases).

## Historical notes

The detailed rebuild log (gates, iteration rubrics, art direction, playtest responses, audit
outputs, per-pass evidence) lives in `docs/OPERATIONS.md` and in the maintainer's git-ignored
`redo-state/` folder (`NOTES.md`, `PLAYTEST-*-RESULTS.md`, `MACOS_RELEASE.md`, `redo.json`,
`audit-final.log`). Those are historical/audit records, not part of a fresh clone.
