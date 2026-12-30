# Koda — start here 👋

**Updated 2026-12-30** · for `koda41518` (our first Mac-based developer)

This is your personal hub: access, what's new since your first invite, how to get running on your
Mac, what to test first, how to contribute, and where everything lives. The detailed guides are in
[`docs/`](README.md); this page is the shortest path.

> **TL;DR**
> 1. **You're in ✅** — the fresh **write (push)** invitation was sent **2026-12-30 19:10 UTC**
>    after the first one expired, and you accepted it. Collaborator **write** access is active
>    (`koda41518` → write, confirmed on the repo), and [issue #1](https://github.com/AnwarMOUNIR/kitties/issues/1)
>    is assigned to you.
> 2. Clone the now-**public** repo: `git clone https://github.com/AnwarMOUNIR/kitties.git`
> 3. Run `python3 tools/dev.py doctor` → `import` → `run` → `test` on your Mac (details below).
> 4. First mission: **be our first real-Mac runtime test on v0.1.2** and report results on
>    [issue #1](https://github.com/AnwarMOUNIR/kitties/issues/1).
> 5. After accepting the invite you can **push directly to `main`** (unprotected, no required reviews
>    or CI gates) and publish releases. Just `git push origin main`.

---

## 1. Current state (2026-12-30)

| | |
|---|---|
| **Repo** | <https://github.com/AnwarMOUNIR/kitties> — **public** now (was private at your first invite) |
| **Latest release** | [**v0.1.2** — Kitten Tower v0.1.2](https://github.com/AnwarMOUNIR/kitties/releases/tag/v0.1.2), published 2026-12-27 |
| **Default branch** | `main` — **unprotected** (no branch protection, no rulesets, no required CI) |
| **Your access** | **write (push)** collaborator — **active** (fresh invite re-sent 2026-12-30 19:10 UTC after the first expired, then accepted; confirmed in the repo collaborator list) |
| **Engine** | **Godot 4.7.2-stable, standard (non-.NET)** — not 4.6, not 4.8, not C# |
| **Version in `project.godot`** | `0.1.2` |
| **Platforms (v0.1.2)** | Windows 10/11 x64 · macOS Universal 2 (Apple Silicon 11+ / Intel 10.15+) · Linux Desktop x86_64 · Linux headless co-op server |
| **Cast** | 15 cats: 13 playable (8 starters + 4 unlockables + special **Banana Cat**) + Pouf the companion + Boiler Cat |
| **Current onboarding issue** | [issue #1 — Welcome koda41518](https://github.com/AnwarMOUNIR/kitties/issues/1) |

**Access, honestly:** giving you admin on Anwar's personal repository isn't possible on GitHub
(it rejects `permission=admin` for an outside collaborator on a personal repo). **Write (push)** is
the maximum available and is everything you need to work normally: push directly to `main`, create
branches, manage issues/PRs and publish releases. Repo settings stay with Anwar. There are **no
restrictions on `main`** — no reviews, no status checks, no force-push block, no linear-history rule.
You accepted the re-sent invite on 2026-12-30, so write access and issue #1 assignment are active.

**Access check:** after cloning, `git pull --rebase origin main && git push --dry-run origin main`
should print `Everything up-to-date` (not 403). If something looks off, check `gh auth status` /
`git remote -v` (wrong GitHub account is the usual cause) and comment on
[issue #1](https://github.com/AnwarMOUNIR/kitties/issues/1) or ping **@AnwarMOUNIR**.

**Why you were invited / what changed since 23 Dec:** the repo went public, and the game moved from
the local 1.0.0 rebuild baseline to the first public beta line **v0.1.0 → v0.1.2**. You can read the
full story in [`CHANGELOG.md`](../CHANGELOG.md), but the highlights are:

- **v0.1.0** — new downy-fur kitten rig (`assets/cats/kitten_recolored.glb`, uniform 0.82 m, 19
  lowercase clips, matte plush fur, glossy dark eyes) + 14 hand-painted skins; wardrobe upgrades
  (Chicken Wings, Keynote Bow Tie, removed straps, Try On / Equip → Remove toggles); tower/lounge/UI
  polish (removed wall ledges, rings ~0.42 m closer to walls, cleaner Home CTA); GitHub Releases
  auto-updater for standalone Windows builds.
- **v0.1.1** — special **Banana Cat** (500 coins, custom crease-locked 3D vertex-painted suit, refuses
  other costumes via `no_cosmetics`); cast becomes 15 / 13 playable.
- **v0.1.2** — full multi-platform release: **Windows**, **macOS Universal**, **Linux Desktop
  x86_64** and **Linux headless server**; auto-updater platform-filter fix; wider-ring back-lane jump
  rebalance; release/audit scripts read version dynamically; docs refreshed; Linux Desktop preset added.

**Still true / still open:** the macOS and Linux v0.1.2 builds were cross-exported and structurally
audited on the Windows release host — **runtime on real Mac/Linux hardware is still pending teammate
verification** (that's you on the Mac side). The macOS app is ad-hoc signed, **not notarized**
(no Apple Developer ID); Steam is not configured; full `cosmetic_smoke` matrix and human audio /
controller / interactive installer checks remain open manual items. See
[`docs/BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md) §7 and `RELEASE_NOTES.md`.

---

## 2. Get running on your Mac (first 30–45 minutes)

**Prerequisites:** Xcode Command Line Tools (`xcode-select --install` — gives `git`, `python3`,
`codesign`, `ditto`, `hdiutil`, `pkgbuild`), Godot **4.7.2 standard** (not .NET) from
<https://godotengine.org/download/archive/4.7.2-stable/> → put **`Godot.app` in `/Applications`**.
`tools/dev.py` finds it automatically.

```bash
# 1. Clone (public repo; your write access is active — verify with `git push --dry-run origin main`):
git clone https://github.com/AnwarMOUNIR/kitties.git
cd kitties

# 2. Sanity check your Mac + engine + project
python3 tools/dev.py doctor

# 3. First asset import (1–2 min; auto-retries once on Godot's fresh-cache quirk)
python3 tools/dev.py import

# 4. Play from source — boots straight to Home, no loading screens
python3 tools/dev.py run
#    or open the Godot editor: python3 tools/dev.py editor

# 5. Headless tests: fast (~2 min) and full (~6–8 min: tactile, 33-section route bot, lounges)
python3 tools/dev.py test
python3 tools/dev.py test --full

# 6. Export a build (on a Mac this defaults to the macOS Universal preset)
python3 tools/dev.py build          # → builds/mac/KittenTower.zip (unsigned Godot export)
```

- Godot not in `/Applications`? Put it there, or `export GODOT_BIN="/path/to/Godot"`, or pass
  `--godot /path/to/Godot` to `dev.py`.
- Export templates are only needed for building/exporting — **Editor → Manage Export Templates →
  Download and Install** (4.7.2). `python3 tools/dev.py doctor` tells you what's installed.
- Full macOS setup, controls, glossary, snags: [`docs/ONBOARDING.md`](ONBOARDING.md). Expected result
  on the current tree: fast 6/6 suites, full 9/9 (pass4_smoke 28/0, controls 16/0, legacy_cat 15/0,
  systems, prop_extra 63 builds / 4265 checks, ui_aux 318/0, tactile 316/0, route 33/33 with 0 forced
  arrivals, lounge_walk 192/0). On the reference Windows machine a fresh clone passed all of these
  and built + passed `--qa-smoke`; a Mac run is not yet recorded.

---

## 3. First mission: real-Mac verification of v0.1.2

Please try these in order and post the results on [issue #1](https://github.com/AnwarMOUNIR/kitties/issues/1).
Even if you only manage item 1–2, that's the most valuable result — it turns "structurally audited"
into "real-Mac verified".

- [ ] **From source:** `python3 tools/dev.py doctor` OK; `import` completes; `test` (fast) and
      `test --full` pass or fail with details; `run` opens Home and you can climb 2–3 sections.
- [ ] **Gameplay smoke on Mac:** audio plays; mouse look / WASD / Space jump / Ctrl-C crouch / Shift
      sprint / Esc pause / **R** emote wheel / **V** recenter; Settings; Home → Cat Select → wardrobe;
      a lounge door; save + Continue; auto-updater is Windows-only (should not bother Mac).
- [ ] **Published v0.1.2 release:** from <https://github.com/AnwarMOUNIR/kitties/releases/tag/v0.1.2>
      download **`KittenTower-0.1.2-macOS-universal.pkg`** (or the `.zip` fallback) → follow the
      Gatekeeper steps in [`docs/BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md#2-macos-mac-based-developers--native-path):
      expected (ad-hoc signed, not notarized) → System Settings → Privacy & Security → Open Anyway /
      right-click Open. Does it install to `/Applications`, launch, and play? Try `Install
      KittenTower.command` from the zip too.
- [ ] **Native rebuild helper:** `python3 tools/macos_package_native.py` (uses Apple `codesign`,
      `ditto`, `hdiutil`, `pkgbuild`; outputs `KittenTower-0.1.2-macOS-universal.{zip,dmg,pkg}` +
      `SHA256SUMS-macOS.txt` under `builds/mac/release/`). **It has never been run on a Mac** — if it
      trips, paste the error / commit a fix.
- [ ] **Report:** `sw_vers`, `uname -m` (arm64 or x86_64), chip, pass/fail per item, exact error text
      or screenshot, and anything surprising. Use the bug-report template for real bugs.

Important expectation: **don't claim the Mac build is verified until you've actually run it.** Under
`docs/BUILD_AND_RELEASE.md` §7 / `RELEASE_NOTES.md`, macOS runtime is explicitly pending until then.

---

## 4. How we work (the short contract)

- **`main` is unprotected** — push directly. `git pull --rebase` → edit → test → commit → `git push
  origin main`. Feature branches/PRs are welcome if you want them, but not required; merge yourself
  when green. No bot/AI workflow is required; this is a normal Godot/Git repo.
- **Before you push:** `python3 tools/dev.py test` (fast) for everyday changes; `test --full` when
  touching the tower/world, route, props/tactile, cats/rig, cosmetics or lounges; `build` + run the
  exported build if you touched presets/project/export settings. Full rules: [`docs/CONTRIBUTING.md`](CONTRIBUTING.md).
- **Keep `main` playable** at all times. No debug overlays/placeholders/QA UI in product views; QA
  hooks are CLI-only (`-- --qa-…`).
- **Data first:** content counts/prices/names live in `content/catalog.gd`; UI strings EN+FR in
  `core/loc.gd`; persistence through `core/save_store.gd` helpers (don't hand-write saves); 3D props
  via `game/props/` builders; shared cat rig via `game/cats/` (`kitten_recolored.glb`); Banana Cat is
  the special custom GLB with `no_cosmetics` — keep that rule.
- **Don't touch/copy casually:** `assets/cats/kitten_body.glb` (preserved legacy body), the shared
  rig/skins without checking [`docs/ASSET_PROVENANCE.md`](ASSET_PROVENANCE.md), `_legacy/`,
  `inspirations/`, `redo-kit/` (never import or publish them). Don't change Godot version, Jolt,
  Forward+ or add engine extensions/C# without talking to Anwar.
- **Never commit:** `.env`, tokens, keys, certificates, `dist/`, `builds/`, `.godot/`, `redo-state/`,
  `_legacy/`, `inspirations/`, `redo-kit/`, engine binaries. `.gitignore` handles them; check
  `git status` before pushing. Secrets in a commit → tell Anwar immediately.
- **Add/update a test** for behaviour changes; never weaken a test/audit just to make it pass. Update
  docs when you change a rule or workflow. Commit style: concise imperative subject + why in the body.
- **Write things down:** docs live in `docs/`; use GitHub issues (templates included) for bugs/ideas.
  There's no required process — but clear commits/notes make life easy for a two-person team.

**First contribution options:** (a) run and report the Mac checklist above, (b) run
`tools/macos_package_native.py` and fix anything Mac-specific, (c) run `test --full` on Apple Silicon
and report timings/results, (d) pick a small bug you find while playing, or (e) improve a doc you
found confusing and push it. Anything in the repo is fair game; ask if you're unsure whether
something is load-bearing.

---

## 5. Map & links

**Repo layout:** `core/` autoloads (Game, Save, Settings, Audio, Input, Loc, AutoUpdater) ·
`game/` tower/world, rooms, props, cats, player, lounges, menu stage, co-op, steam stub ·
`ui/` screens/HUD/kit · `content/catalog.gd` data · `server/` co-op authority/server · `assets/`
shipped art & audio · `assets_src/` editable sources (new kitten rig in `assets_src/kitten_recolor/`,
clean rig in `assets_src/cat3/`, audio specs) · `tests/` suites/harnesses · `tools/` `dev.py`,
build/release/audit scripts, Mac helper · `docs/` guides · `builds/` & `dist/` local-only.

**Docs worth skimming in this order:**
1. [`docs/ONBOARDING.md`](ONBOARDING.md) — Mac setup, commands, first task, glossary, snags.
2. [`docs/ARCHITECTURE.md`](ARCHITECTURE.md) — 15-minute mental model of every system.
3. [`docs/DEVELOPMENT.md`](DEVELOPMENT.md) — "where do I change X" recipes, debugging, conventions.
4. [`docs/TESTING.md`](TESTING.md) — what the test suites prove, what they don't, adding tests.
5. [`docs/BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md) — exports, Mac native sign/DMG/pkg, release steps, caveats.
6. [`docs/CONTRIBUTING.md`](CONTRIBUTING.md) · [`docs/REPO_MAP.md`](REPO_MAP.md) ·
   [`docs/ASSET_PROVENANCE.md`](ASSET_PROVENANCE.md) · [`CHANGELOG.md`](../CHANGELOG.md).

**Quick links:** [repo](https://github.com/AnwarMOUNIR/kitties) ·
[v0.1.2 release](https://github.com/AnwarMOUNIR/kitties/releases/tag/v0.1.2) ·
[issue #1 (your onboarding thread)](https://github.com/AnwarMOUNIR/kitties/issues/1) ·
[issues](https://github.com/AnwarMOUNIR/kitties/issues) · [new bug report](https://github.com/AnwarMOUNIR/kitties/issues/new?template=bug_report.md) ·
[CHANGELOG](../CHANGELOG.md) · [RELEASE_NOTES](../RELEASE_NOTES.md).

**Who to ask:** **Anwar** — GitHub [@AnwarMOUNIR](https://github.com/AnwarMOUNIR). Comment on issue
#1 for anything onboarding-related; open an issue for bugs/ideas; ping directly if you're blocked.
Welcome aboard — go make the cat climb nicer on a Mac. 🐾
