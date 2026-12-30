# Kitten Tower

A cozy, toy-sized 3D climbing game built with **Godot 4.7.2**. Guide a tiny chibi cat across giant
household toys, land softly on tactile props, collect coins and outrun the rising lava through one
continuous, auto-streaming tower. Take a break in four walkable lounges, dress your cat from twelve
original costume sets, and keep climbing — the tower never loads you out.

<p align="center">
  <img src="docs/images/home.jpg" alt="Kitten Tower home screen — toy-cupboard diorama with a cat on a pop-it" width="820">
</p>

> **New developer? Start here → [`docs/ONBOARDING.md`](docs/ONBOARDING.md).**
> It takes you from a fresh clone to running the game, passing tests and making your first change.
> **koda41518 (Mac-based teammate):** your personal hub is
> **[`docs/KODA_START_HERE.md`](docs/KODA_START_HERE.md)** — active write access (fresh invite
> re-sent & accepted 2026-12-30), what changed in v0.1.0–v0.1.2, first real-Mac checklist and
> [issue #1](https://github.com/AnwarMOUNIR/kitties/issues/1).

## What is in the game?

- **One continuous, loading-free endless climb** — the next landings and themed tower bands stream
  in ahead of the cat while passed ones are freed below the rising lava. There are no level-loading
  screens, fades or waits: the same world and the same cat climb through all 32 authored sections
  and wrap around for another loop.
- **18 giant tactile prop families** across **8 themed tower zones** (Toy Cupboard, Butter Bakery,
  Piano Loft, Kiwi Boba, Honey Keyboard, Candy Factory, Midnight Kitchen, Larry's Boiler):
  pop-its invert into concave dimples and pop back out, soft butter/dough/gummy/boba/kiwi/honey
  squish under the cat's weight, and chocolate bars, wafer relays, snap-hearts and butter crusts
  really crack, split and tumble.
- **15 cats across a hand-painted downy-fur cast** — **13 playable cats** (8 starters + 4
  unlockable + special **Banana Cat**, a crease-locked 3D-painted banana-suited kitten that refuses
  other costumes), plus Pouf the companion and Boiler Cat — built on the refreshed downy-fur kitten
  rig (`kitten_recolored.glb`) with 14 hand-painted coats, glossy dark eyes, 12 emotes and a
  re-authored Scuba dance.
- **Four walkable third-person lounges** (Warm Laundry, Rooftop Café, Aquarium, Piano Den) with
  treats, photo spots, mirrors to the wardrobe and places for pals.
- **Wardrobe & shop** — 12 costume sets / 26 pieces (including **Chicken Wings** & **Keynote Bow
  Tie**, strap-free backpack/box fits, and **Try On / Equip → Remove** toggles), 6 trails,
  permanent unlocks, zero pay-to-win stats.
- **Local co-op rooms** — private six-character loopback rooms for up to four pals on one Mac/PC,
  with a small authoritative Godot ENet server for headless/Linux hosting.
- **Comfort & accessibility** — EN/FR with live language switching, camera sensitivity/invert,
  reduced motion/effects, text scaling, fullscreen, per-bus volumes + mute, keyboard/mouse and
  controller parity, recolour/notification options, built-in controls reference.
- **Complete offline product + optional Windows auto-updater** — checkpoints, save recovery,
  settings, photos, installer and portable builds across Windows, macOS Universal, and Linux. No
  account, telemetry or online dependency for play; standalone Windows builds check GitHub Releases
  on launch and self-update cleanly (fail-silent offline).

<p align="center">
  <img src="docs/images/gameplay.jpg" alt="Gameplay start: the cat on a safe pad, with the perimeter route and tactile props ahead" width="49%">
  <img src="docs/images/cat-select.jpg" alt="Cat Select: live 3D studio cat and roster" width="49%">
</p>

More screenshots: [`docs/images/`](docs/images/) · Tactile mechanisms sheet:
[`tactile-hero.jpg`](docs/images/tactile-hero.jpg) · Scuba animation strip:
[`scuba-strip.jpg`](docs/images/scuba-strip.jpg).

## Quick start (developers)

You need **Godot 4.7.2 (standard build)** and **Python 3.8+** for the helper scripts. No AI tools or
special IDE are required — Git, a terminal and a text editor are enough. The steps below are
macOS-first (our current developer is on a Mac); Windows/Linux differences are noted in
[`docs/ONBOARDING.md`](docs/ONBOARDING.md).

```bash
git clone https://github.com/AnwarMOUNIR/kitties.git
cd kitties

# 1. Install Godot 4.7.2 (standard, not .NET) for macOS Universal and put Godot.app in /Applications.
#    (Windows: put both Godot_v4.7.2-stable_win64*.exe in tools/engine/. Linux: godot on PATH.)
#    Alternatively set GODOT_BIN=/path/to/godot or pass --godot <path>.
python3 tools/dev.py doctor         # verifies engine, project files, export templates & macOS tools
python3 tools/dev.py import         # first import (also happens when opening the editor)
python3 tools/dev.py run            # play the game from source
python3 tools/dev.py editor         # open the project in Godot
python3 tools/dev.py test           # fast headless test suite (~1-2 min, silent, isolated saves)
python3 tools/dev.py test --full    # + tactile, 33-section route bot, walkable lounges
python3 tools/dev.py build          # macOS: signed-ready export → builds/mac/KittenTower.zip
python3 tools/macos_package_native.py   # macOS native: ad-hoc sign + DMG/pkg/zip (first run on Mac!)
# Windows uses `python tools/dev.py build` (defaults to Windows Portable → builds/windows/).
```

**Mac devs:** you are the first real-Mac runtime testers — see the Mac checklist in
[`docs/ONBOARDING.md`](docs/ONBOARDING.md#youre-on-macos--youre-also-our-first-real-mac-tester-)
and the macOS build/signing section of [`docs/BUILD_AND_RELEASE.md`](docs/BUILD_AND_RELEASE.md#macos).

Step-by-step setup, screenshots and a glossary: **[`docs/ONBOARDING.md`](docs/ONBOARDING.md)**.
Day-to-day commands and "how do I change X": **[`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md)**.

## Downloads

Published builds live on the GitHub **Releases** page:
[github.com/AnwarMOUNIR/kitties/releases](https://github.com/AnwarMOUNIR/kitties/releases)

| Platform | File | Notes |
|---|---|---|
| Windows 10/11 (x64) | `KittenTower-0.1.2-Setup.exe` / `KittenTower-0.1.2-windows.zip` | Installer or portable ZIP; unsigned (SmartScreen may warn). Includes built-in GitHub Releases auto-updater. |
| macOS 11+ (Apple Silicon) / 10.15+ (Intel) | `KittenTower-0.1.2-macOS-universal.pkg` (or `…-macOS-universal.zip`) | Universal 2 app; ad-hoc signed, **not notarized** (no paid Apple Developer ID) — Gatekeeper asks once. See [`docs/BUILD_AND_RELEASE.md`](docs/BUILD_AND_RELEASE.md#2-macos-mac-based-developers--native-path). |
| Linux Desktop (x86_64) | `KittenTower-0.1.2-linux-x86_64.zip` | Self-contained 64-bit Linux player client (Vulkan Forward+; `KittenTower.x86_64` shipped `0755`). |
| Linux (headless co-op server) | `KittenTower-0.1.2-linux-server.zip` | Dedicated headless ENet co-op room server (`KittenTowerServer.x86_64` shipped `0755`). |
| Checksums & metadata | `SHA256SUMS.txt` / `BUILD_INFO.json` | SHA-256 manifest and build provenance for every published artifact. |

**macOS & Linux caveat, honestly:** the macOS Universal app and Linux x86_64 builds are
cross-exported and structurally/PCK audited on our Windows release host; runtime on native Mac and
Linux hardware is pending teammate/friend verification. On macOS, first launch after download
requires Gatekeeper approval (Control-click → Open, or System Settings → Privacy & Security → Open
Anyway) because the app is ad-hoc signed and not notarized; the `.pkg` postinstall and the ZIP's
`Install KittenTower.command` handle quarantine removal and local re-signing. On Linux, unzip and
run `./KittenTower.x86_64` (`chmod +x` is already embedded in the ZIP; requires a Vulkan-capable
GPU driver). Likewise, **Steam is not configured** (no AppID/depot credentials supplied — the Steam
preset is config-gated and fail-closed).

## Repository map

```
kitties/
├─ project.godot, export_presets.cfg   Godot project + Windows / Steam / Linux Desktop / Linux Server / macOS presets
├─ core/            Autoloads: app boot, Game state, Save, Settings, Audio director, Input, Loc, AutoUpdater
├─ game/
│  ├─ tower/        gameplay_world.gd — the streaming endless climb
│  ├─ rooms/        section layout/ring route, safe pads, themed tower shaft, room shell
│  ├─ props/        prop builders + tactile behaviours (pop-it, breakables, weight-squish)
│  ├─ cats/         shared downy-fur kitten rig, 15-cat cast builder (incl. Banana Cat), costumes, fur
│  ├─ player/       third-person controller + reference-locked chase camera
│  ├─ social/       walkable lounges       ├─ stage/  live 3D menu stages
│  ├─ coop/         room/client adapter    └─ steam/  config-gated Steam stub
├─ ui/              Home, Cat Select, Wardrobe, Settings, Lounges, Co-op Rooms, HUD, overlays, UI kit
├─ content/         catalog.gd — single source of truth for all content/economy
├─ server/          authoritative Godot ENet co-op room server + protocol docs
├─ assets/          shipped art (cats, skins, icons, fonts, textures) — tracked
├─ audio/           shipped OGG music/SFX/meows/emotes/contact sounds — tracked
├─ assets_src/      editable source art & blender/rig/audio specs (source-only)
├─ tests/           headless suites, capture/evidence runners and QA hooks
├─ tools/           dev.py helper, export/release/audit scripts, asset generators, Mac packaging
├─ docs/            onboarding, architecture, development, testing, release guides + design docs
├─ export_presets.cfg  Packing rules (what never enters a build: tests/tools/archives, etc.)
├─ RELEASE_NOTES.md, THIRD_PARTY_NOTICES.txt, CHANGELOG.md, LICENSE.md, CONTRIBUTING.md
└─ (local only, git-ignored) builds/, redo-state/, dist/, _legacy/, redo-kit/, inspirations/
```

The complete guided tour — every folder, what is tracked vs local-only, and where to find things —
is in [`docs/REPO_MAP.md`](docs/REPO_MAP.md).

## Documentation

| Document | What it answers |
|---|---|
| [`docs/KODA_START_HERE.md`](docs/KODA_START_HERE.md) | **koda41518's personal onboarding hub:** invite/access, v0.1.2 state, first real-Mac checklist, workflow, links. |
| [`docs/ONBOARDING.md`](docs/ONBOARDING.md) | "I just joined. What do I install, and how do I run/test/edit something today?" |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | How the game works: scene flow, streaming world, props, cats, UI, save, audio, co-op, content data. |
| [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md) | Daily commands, coding conventions, recipes for common changes, debugging tips, asset generation. |
| [`docs/TESTING.md`](docs/TESTING.md) | What the test suites cover, how to run them, QA/capture hooks, how to add tests. |
| [`docs/BUILD_AND_RELEASE.md`](docs/BUILD_AND_RELEASE.md) | Exporting each platform, installers, signing caveats, publishing a GitHub release. |
| [`docs/CONTRIBUTING.md`](docs/CONTRIBUTING.md) | Branch/commit workflow (direct pushes to `main` are allowed), what to run before pushing, reviews, releases. |
| [`docs/REPO_MAP.md`](docs/REPO_MAP.md) | Annotated file/folder map, tracked vs local-only folders, tools and tests index. |
| [`docs/ASSET_PROVENANCE.md`](docs/ASSET_PROVENANCE.md) | Where art, audio, cats, fonts and code came from and the licensing rules. |
| [`docs/DESIGN.md`](docs/DESIGN.md) · [`docs/AUDIO_REPORT.md`](docs/AUDIO_REPORT.md) · [`docs/OPERATIONS.md`](docs/OPERATIONS.md) | UI design system · audio inventory · historical release/operations runbook (detailed, long). |
| [`tools/README.md`](tools/README.md) · [`tests/README.md`](tests/README.md) | Script-by-script and test-by-test index. |
| [`RELEASE_NOTES.md`](RELEASE_NOTES.md) · [`CHANGELOG.md`](CHANGELOG.md) | What shipped in `v0.1.2` (`v0.1.0`–`v0.1.2` beta releases) and how the project got here. |

## Working on the project

- **The repo is public.** Cloning and releases need no special access; **pushing** needs the
  collaborator invite accepted (write/push). koda41518's first invitation expired, so it was re-sent
  **2026-12-30** and accepted — write access is active. See [`docs/KODA_START_HERE.md`](docs/KODA_START_HERE.md).
- **`main` is the working branch and is not protected.** Everyone with write access can push to it
  directly and publish releases. Feature branches are welcome if you prefer them, but not required.
- Run `python tools/dev.py test` before you push; `--full` before a release. If you touched art or an
  export, run `python tools/dev.py build` too.
- Keep the project bootable at all times (`project.godot` → `run/main_scene=res://core/boot.tscn`).
- Do not commit local archives (`_legacy/`, `inspirations/`, `redo-kit/`, `redo-state/`, `dist/`,
  `builds/`, `.godot/`), secrets, or large engine binaries — `.gitignore` handles them, but please
  double-check `git status` before pushing. **`.env`, certificates and signing keys must never be
  committed.**
- This is a complete, playable product (`v0.1.2` public beta series) with a rich rebuild history.
  `docs/OPERATIONS.md` and the ignored `redo-state/` folder are the long historical record from the
  initial rebuild; you do not need them to start. The docs above are the curated, current guide for
  developers.

## License

Proprietary — see [`LICENSE.md`](LICENSE.md). Third-party engines/fonts/tools are listed in
[`THIRD_PARTY_NOTICES.txt`](THIRD_PARTY_NOTICES.txt).
