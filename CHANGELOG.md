# Changelog

All notable releases and rebuild milestones of Kitten Tower. Player-facing detail for the current
release lives in [`RELEASE_NOTES.md`](RELEASE_NOTES.md). Old rebuild evidence/logs are not tracked;
this is the human-readable history.

## v1.0.0 — current release

- **macOS Universal 2 player build added (2026-12-21)** — `KittenTower.app` for Apple Silicon
  (macOS 11+) and Intel (macOS 10.15+), distributed as a native flat `.pkg` installer and a signed
  `.zip` fallback (plus optional runtime-generated app). Custom `icon.icns`; ad-hoc signed with
  rcodesign on the Windows release host; **not notarized** (no Apple Developer ID) → Gatekeeper
  approval required on first launch. macOS PCK audited (668 entries, 14 skins, owner body hash).
  Runtime on a real Mac remains to be confirmed by the Mac-based developer/owner. Tooling:
  `tools/dev.py`, `tools/macos_package_native.py`, macOS preset, export/audit scripts; Windows/
  Steam/Linux artifacts unchanged.
- **Fourth playtest response (2026-12-17)** —
  - *Continuous, loading-free climb:* replaced the per-section prebuild/swap with one streamed
    `GameplayWorld`; landings/bands spawn ahead and old ones are freed below the lava; the boundary
    pad advances the section on the same world+player; Save writes batched/deferred (boundary frame
    ~8 ms avg/14 ms max, was 61–76 ms); loading screen component removed entirely.
  - *Perimeter tower route & bigger landings:* clockwise edge-hugging ring route (turns at
    sides/corners), props 1.10–1.32×, pads 1.20×, start pad moved inward; opening camera unclamped
    (5.51 cat-heights / 4.52 m / 42.2°); new streamed themed `tower_shaft.gd` bands.
  - *Real tactile props:* pop-its invert to concave dimples and pop back; pink bar, wafer relay,
    snap-heart, butter crusts really crack/split/tumble; soft butter/dough/gummy/boba/bee/kiwi/honey/
    heart-box squish under weight; rigid controls unaffected.
  - *Scuba v9:* nose paw physically on the pink nose, free arm bent and waving in front of the
    chest/face with plush arm stretch, both eyes clear; only the `scuba` action re-authored on the
    clean rig.
  - Tests: route bot 33/33 sections (429 jumps, 0 respawns/nudges); `pass4_smoke` 28/0; controls
    16/0; legacy 14/0; tactile 316/0; prop_extra 63 builds/4265 checks; UI 25 shots; loop video
    1616 frames (~54 s, same-node boundary & wrap); perf idle-start 324.9 fps avg on the reference
    laptop; clean install 49/49; rebuild audit 207/0/1.
- **Third pass (2026-12-16)** — quiet HUD; direct section-to-section without loading wait; unified
  Boiler Cat on the shared clean rig, one tail per cat; clean Blender-animatable rig; first Scuba
  re-author; full menu/wardrobe/settings/lounge/co-op product loop; Windows installer/zip and
  Linux server release; clean install 49/49; audit 207/0/1.
- **Second pass (2026-12-16)** — playtest-2 fixes: 14-cat cast on shared preserved body with
  per-cat parts, 18 prop families, live menu stage, lounges, controls/checkpoints, camera rework.
- **Initial rebuild (2026-12-16)** — fresh product replacing the archived old prototype: new
  procedural 3D art, 8 themes × 4 sections, 12 cats + companion + Boiler, tactile prop framework,
  UI/design system, audio library, save/economy, localization EN/FR, co-op room server, tests and
  evidence pack.

## Versioning

- `MAJOR.MINOR.PATCH`; released as GitHub tags `vX.Y.Z` with binaries on GitHub Releases.
- 1.0.0 = first complete public build (Windows) + first macOS Universal build.
- For a new release, follow the version bump checklist in
  [`docs/BUILD_AND_RELEASE.md`](docs/BUILD_AND_RELEASE.md#5-publishing-a-release-github-releases).

## Historical notes

The detailed rebuild log (gates, iteration rubrics, art direction, playtest responses, audit
outputs, per-pass evidence) lives in `docs/OPERATIONS.md` and in the maintainer's git-ignored
`redo-state/` folder (`NOTES.md`, `PLAYTEST-*-RESULTS.md`, `MACOS_RELEASE.md`, `redo.json`,
`audit-final.log`). Those are historical/audit records, not part of a fresh clone.
