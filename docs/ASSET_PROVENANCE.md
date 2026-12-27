# Asset provenance & licensing

Short version: **everything in the game is original work made for Kitten Tower, except the
owner-approved shared cat body (his own earlier model) and third-party engines/fonts listed in
`THIRD_PARTY_NOTICES.txt`.** Nothing from the old prototype (`_legacy/`) or the private visual
references (`inspirations/`, `redo-kit/reference/`) belongs in the runtime, builds or this
repository.

## What is original

- **Code** — all GDScript (`core/`, `game/`, `ui/`, `content/`, `server/`), Python/PowerShell
  tooling, Godot scenes/config in this repo. © 2026 Anwar Mounir / Kitten Tower (see `LICENSE.md`).
- **Procedural 3D art** — every prop/model/room/tower band/menu stage/cat add-on is built at
  runtime from code in `game/` (`prop_factory*.gd`, `mesh_kit.gd`, `tower_shaft.gd`, `room_shell.gd`,
  `lounge_world.gd`, `menu_stage.gd`, `cat_parts.gd`, etc.). There are no imported level scenes,
  no third-party 3D model packs and no texture packs.
- **2D art / UI** — UI is drawn in code from our tokens/components (`ui/ui_kit.gd`, `icons.gd`);
  the app icon (`assets/icons/icon.svg`, generated `icon.icns`) and screenshots are ours. Cat skins
  (`assets/skins/*.png`) and fur/texture maps in `assets/` were painted/generated for this project
  (generators in `tools/gen_*.py`; editable sources under `assets_src/`).
- **Audio** — every OGG in `audio/` was synthesised for Kitten Tower by our audio generator
  (`tools/build_audio.py` + specs in `assets_src/audio/audio_spec.json`, `mix_plan.json`); no
  sample libraries, recordings or copyrighted music. `docs/AUDIO_REPORT.md` has the full inventory.
- **Story / names / copy** — original, written for this project (EN + FR in `core/loc.gd`).

## The one reused asset: the shared cat body (owner override)

The owner explicitly directed that his **own pre-redo Meshy kitten model** be preserved as the
shared body for the cast, rather than replacing it. Under that scoped exception:

- `assets/cats/kitten_body.glb` (+ `kitten_body_Image_*.jpg`) is the **untouched preserved legacy
  body**. Its SHA-256 is `9fa229fbf5f8ae4ffe101a1418cef40b72c3aa19b8f9431630c3bc25d45c927b`. **Do
  not replace or modify it.**
- `assets/cats/kitten_recolored.glb` (`v0.1.0+` active shared rig) and `assets/cats/kitten_clean.glb`
  (fourth-pass rig) derive from the owner's kitten source (`assets_src/kitten_recolor/kitten_recolored.blend`
  and `assets_src/cat3/kitten_clean.blend`) with all 19 lowercase game clips and uniform 0.82 m
  proportions.
- `assets/cats/banana_cat.glb` (`v0.1.1+`) is the special Banana Cat variant generated in-house by
  crease-locked 3D vertex painting (`assets_src/kitten_recolor/paint_banana_cat.py`).
- `assets/skins/*.png` are 14 hand-painted downy-fur 2D skins (`assets_src/kitten_recolor/paint_all_cast_skins.py`)
  covering the 12 standard playable cats, Pouf the companion, and Boiler Cat.
- Everything else — Banana Cat's suit painting, animations, cosmetics, props, rooms, audio, UI and
  code — is original work created for Kitten Tower.

The editable Blender source for the clean rig/Scuba is `assets_src/cat3/kitten_clean.blend` with
instructions in `assets_src/cat3/README.md`. No other file may be imported from `_legacy/`.

## Third-party components

See [`THIRD_PARTY_NOTICES.txt`](../THIRD_PARTY_NOTICES.txt) for full texts/notices. Summary:

| Component | Use | License / notes |
|---|---|---|
| **Godot Engine 4.7.2** (+ official export templates, Jolt Physics, MoltenVK/other platform libs) | Engine/runtime, Windows & macOS exports | MIT (Jolt: MIT; bundled libs per Godot notices). Export templates are build-time tools, not committed. |
| **Fredoka**, **Nunito** | UI & in-game typefaces (`assets/fonts/`) | SIL Open Font License 1.1 |
| **meshoptimizer / gltfpack** | Build-time GLB optimisation (not shipped as a library) | MIT |
| **Blender 5.2** | Authoring source rig/Scuba renders (source only) | GPL — tool only, not linked into the game |
| **rcodesign / apple-codesign 0.29.0** | Build-time ad-hoc macOS code signing (Windows release host) | MPL-2.0 — build tool, not shipped |
| **embala 0.17.1** | Build-time native flat macOS `.pkg` writer (Windows release host) | MIT — build tool, not shipped |
| **NSIS 3.13** | Build-time Windows installer compiler | zlib/libpng license — build tool, not shipped |
| **Python / Pillow** | Build/art helper scripts | PSF / HPND — tooling only |

- **Build tools are not bundled in the game.** `tools/engine/` is git-ignored; Windows cross-build
  helpers (rcodesign/embala) lived under the maintainer's git-ignored `redo-state/macos/tools/`
  and are not in the repository. Mac-native packaging uses Apple's own `codesign`/`pkgbuild`/
  `hdiutil` instead.
- **Steamworks SDK is not included or configured.** No AppID, depot or credentials are in the repo.
- The Mac app is ad-hoc signed, **not notarized**; see `BUILD_AND_RELEASE.md`.

## Rules for contributors

1. **Don't import** anything from `_legacy/`, `inspirations/`, `redo-kit/reference/` or the wider
   internet (models, textures, music, sound packs, fonts) without a clear license and Anwar's OK.
   New assets should be original or properly licensed and added to `THIRD_PARTY_NOTICES.txt`.
2. **Don't commit** the reference/archives: they are git-ignored on purpose. Never weaken export
   exclude filters or reference-leak audits; never upload them to Releases.
3. **Don't touch the frozen body** (`kitten_body.glb`). Changing the shared clean rig requires
   working from `assets_src/cat3` and re-running `legacy_cat_smoke` + cosmetic checks.
4. **Keep provenance honest** when you replace or add assets: say where it came from in the commit
   and update the applicable README/notices. Don't claim "original" for borrowed work.
5. Screenshots in `docs/images/` are captures from our own game; safe to refresh/use in docs.
   They are not shipped inside the game build.

## A note on how the rebuild was made

The 1.0.0 rebuild was done in a short, intense sprint with heavy **AI assistance under the owner's
direction** (coding/art/audio agents, automated captures and audits). You may notice that in the
dense procedural code style, the detailed `docs/OPERATIONS.md`/`CHANGELOG.md` history and the
`redo-state/` audit logs on the maintainer's machine. That's normal here. You are not expected to
work like an AI or preserve every artifact — you own the next chapter. The current code, headless
tests and the docs in this folder are the source of truth; simplify or refactor where it helps,
as long as the product stays playable and the tests stay meaningful. If you find leftover oddities
(dead fallback paths, verbose historical comments, inconsistent naming), feel free to clean them up
in focused commits — and ask Anwar if you're unsure whether something is load-bearing.
