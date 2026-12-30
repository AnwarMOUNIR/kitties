# Onboarding — your first day on Kitten Tower

Welcome to the team. This guide is written for a **Mac-based developer** joining the project
(that's our current teammate — the whole flow below is macOS-first). Windows and Linux notes are
included where they differ. It assumes you know Git and a text editor, but **not Godot** and not
this codebase. Follow it top to bottom and you'll be playing, testing, building and changing the
game in under an hour. Most of that time is a couple of downloads.

If you only read one other document after this, read [`ARCHITECTURE.md`](ARCHITECTURE.md).

> ### You're on macOS — you're also our first real-Mac tester 🎉
> The current **v0.1.2** Mac build was cross-exported and structurally audited on a Windows machine;
> it has **not yet been launched on a real Mac**. You can change that on day one:
> 1. Run the game from source (`python3 tools/dev.py run` — Section 3).
> 2. Try the published `KittenTower-0.1.2-macOS-universal.pkg` (or the `.zip`) from the GitHub
>    Releases page: did Gatekeeper let you through, did it install to `/Applications`, does it
>    launch and play? (See [`BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md#macos) for the install steps.)
> 3. Try the native rebuild helper `python3 tools/macos_package_native.py` (exports, ad-hoc signs
>    with Apple `codesign`, builds a DMG/pkg/zip under `builds/mac/release/`).
> Report **macOS version (`sw_vers`), chip (`uname -m`: arm64 or x86_64), and the exact result or
> error text** on the onboarding issue. That single report moves macOS from "structurally verified"
> to "runtime verified". Thank you!
>
> **Koda's personal hub — current access, what changed since 23 Dec, first v0.1.2 checklist, links:**
> [`KODA_START_HERE.md`](KODA_START_HERE.md). (Your first invite was sent 23 Dec and expired; a fresh
> **write/push** invite was sent **2026-12-30 19:10 UTC** — accept it from your GitHub
> notifications/email or <https://github.com/AnwarMOUNIR/kitties/invitations>.)

---

## 0. What you are joining

Kitten Tower is a **finished, playable v0.1.2 public-beta cozy 3D platformer** made in **Godot 4.7.2** (GDScript,
Forward+ renderer, Jolt physics). A tiny cat climbs one endless tower made of giant household toys:
pop-its that invert, butter that squishes under its paws, chocolate that cracks, a rising lava chase,
checkpoints, collectible coins, cats and costumes, four walkable lounges and local co-op rooms.
The product is feature-complete; your job is to help maintain it, fix issues and add improvements.

The repository is **public** now, owned by **Anwar Mounir** (`AnwarMOUNIR` on GitHub), so you can
clone and read everything immediately. To **push**, accept the fresh collaborator invitation
(**write/push**, sent **2026-12-30 19:10 UTC**; the 23 Dec invite expired): after accepting it you
can push directly to `main` (no branch protection, no required reviews), create branches if you
want, and publish releases. (GitHub doesn't allow admin on an outside collaborator of a personal
repo; repo settings stay with Anwar — nothing about contributing is restricted.) See
[`KODA_START_HERE.md`](KODA_START_HERE.md) and [`CONTRIBUTING.md`](CONTRIBUTING.md).

| Item | Value |
|---|---|
| GitHub repo | https://github.com/AnwarMOUNIR/kitties (**public** — clone now; accept the fresh invite to push) |
| Personal start-here | [`KODA_START_HERE.md`](KODA_START_HERE.md) — koda41518's access, current state, v0.1.2 Mac checklist |
| Default branch | `main` (unprotected; direct pushes allowed) |
| Engine | **Godot 4.7.2-stable, standard build (non-.NET)** — not 4.6, not 4.8, not C# |
| Main language | GDScript (tabs, typed where practical); Python 3 / a little PowerShell for tooling |
| Platforms | Players: Windows 10/11 x64 + macOS (Universal 2: Apple Silicon 11+, Intel 10.15+) + Linux Desktop x86_64. Server: Linux headless co-op |
| Release | `v0.1.2` on GitHub Releases |
| Contact | Anwar (`@AnwarMOUNIR`); the onboarding issue you were tagged in; GitHub Issues for bugs/ideas |

> **About the history:** the game was rebuilt from an older prototype. You may see references to
> "redo", "pass 4", "gates" or "evidence" in `CHANGELOG.md`, `docs/OPERATIONS.md` and **git-ignored
> local folders** (`redo-state/`, `redo-kit/`, `_legacy/`, `inspirations/`). That's the historical
> rebuild record from Anwar's machine — **not needed to work on the game**. A fresh clone contains
> only current product source, docs and tools. The local-only folders are intentionally ignored.

---

## 1. Accept your GitHub invitation & clone (macOS)

1. Open your GitHub notifications or email and accept the **fresh** invitation to
   **`AnwarMOUNIR/kitties`** (write/push; sent **2026-12-30 19:10 UTC**; the first one expired). You
   can also use <https://github.com/AnwarMOUNIR/kitties/invitations> while logged in as
   **`koda41518`**. The repo is public, so you can clone before accepting — you just need the
   accepted invite to push. (If the fresh invite has also gone missing, comment on onboarding issue #1
   or ping @AnwarMOUNIR.)
2. Open **Terminal** (Applications → Utilities → Terminal, or iTerm). Install Apple's command-line
   tools if you don't have them yet — they provide `git`, `python3`, `codesign`, `ditto`, `hdiutil`
   and `pkgbuild`:
   ```bash
   xcode-select --install
   ```
3. Set your Git identity and clone:
   ```bash
   git config --global user.name "Your Name"
   git config --global user.email "you@example.com"
   git clone https://github.com/AnwarMOUNIR/kitties.git
   cd kitties
   ```
   Optional: if you prefer SSH, upload an SSH key to GitHub and clone
   `git@github.com:AnwarMOUNIR/kitties.git`. Optional: install GitHub CLI (`brew install gh`, then
   `gh auth login`) for `gh pr`/`gh issue`/`gh release`; it is **not** required — `git` and the
   GitHub website are enough.
4. Confirm push access (this only asks GitHub; it changes nothing):
   ```bash
   git push --dry-run origin main
   ```
   You should see `Everything up-to-date`. If you get a 403, your invite wasn't accepted or Terminal
   is signed in as the wrong GitHub account — tell Anwar.

> If you already have a copy of Anwar's local folder with huge `_legacy/`/`redo-state/` directories:
> don't use it. Clone fresh from GitHub as above; those folders are local-only and git-ignored.

---

## 2. Install Godot 4.7.2 (the only real prerequisite)

Download the **macOS Universal** zip from the official archive:
**https://godotengine.org/download/archive/4.7.2-stable/** → **Godot Engine 4.7.2** (the standard
download, **not** ".NET"). Unzip it and drag **`Godot.app` to `/Applications`**.

That gives you the engine; the binary inside is `/Applications/Godot.app/Contents/MacOS/Godot`.
`tools/dev.py` detects that path automatically. If you keep Godot elsewhere, either:

```bash
export GODOT_BIN="$HOME/Applications/Godot.app/Contents/MacOS/Godot"   # add to ~/.zshrc to persist
# or create a convenient CLI symlink:
sudo ln -s /Applications/Godot.app/Contents/MacOS/Godot /usr/local/bin/godot
```

Check everything:

```bash
python3 tools/dev.py doctor
```

It should print Godot `4.7.2...`, `Project: OK`, the installed export templates, and confirm
`codesign`, `hdiutil`, `pkgbuild`, `productbuild` are present. The engine is ~170 MB and is not
tracked in Git. (If you put a copy in `tools/engine/Godot`, `dev.py` also finds it; that folder is
git-ignored.)

### Export templates (needed only when you build/export)

Playing from source and all headless tests work without export templates. To export:

- Open Godot (`open -a Godot --args --path "$PWD"` or `python3 tools/dev.py editor`).
- **Editor → Manage Export Templates… → Download and Install** (4.7.2), or download
  `Godot_v4.7.2-stable_export_templates.tpz` from the
  [Godot 4.7.2 builds release](https://github.com/godotengine/godot-builds/releases/tag/4.7.2-stable)
  and use "Install from File".
- On macOS templates land in `~/Library/Application Support/Godot/export_templates/4.7.2.stable/`
  (expected files: `macos.zip`, `windows_release_x86_64.exe`, `linux_release.x86_64`, plus debug
  variants). `python3 tools/dev.py doctor` reports what is present.
- To export **Windows** builds from your Mac and have the exe icon/version resources applied, Godot
  uses `rcedit`; Godot can still export without it (it may warn). Native Windows packaging with
  NSIS is documented in [`BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md); macOS builds don't need it.

---

## 3. First run — five commands (macOS)

From the repo root (`cd kitties`):

```bash
python3 tools/dev.py doctor     # sanity check: Godot, project files, templates, macOS tools
python3 tools/dev.py import     # imports assets into Godot's cache (first run: 1-2 min)
python3 tools/dev.py run        # plays the game from source (opens a window)
python3 tools/dev.py test       # fast headless test suite (~1-2 min, no sounds played)
python3 tools/dev.py build      # exports macOS Universal → builds/mac/KittenTower.zip
```

Then open the project in the Godot editor to explore:

```bash
python3 tools/dev.py editor
```

(Windows teammates: use `python tools/dev.py …` instead of `python3`; Linux: `python3`.)

**First-run expectations**

- `import` is quiet for a while, then finishes; the generated `.godot/` cache is git-ignored.
  `dev.py import` retries once automatically: Godot 4.7.2 can crash part-way through the very first
  import on a brand-new cache (seen on Windows with a fresh clone) and then succeed on the second
  pass. If it still fails, see `docs/DEVELOPMENT.md §5` / the snags table below.
- `run` opens a 1600×900 window at Home. Click **Climb the Tower** (or Continue if a save exists).
  On macOS the first launch of Godot itself may ask to accept its downloaded-app prompt; that's
  normal for the editor, not our game.
- `test` runs with `--headless --audio-driver Dummy` so it opens **no windows and plays no sound**;
  it uses an isolated profile under `builds/.dev-profile/` and never touches your real saves.
  Logs land in `builds/test-logs/<suite>.log`; a summary table prints at the end.
- `build` on macOS defaults to the **`macOS Universal`** preset and writes
  `builds/mac/KittenTower.zip` (unsigned Godot zip; see below for native signing/DMG/pkg).
  `python3 tools/dev.py build --preset "Windows Portable"` exports a Windows dev build instead
  (needs Windows export templates; `rcedit` optional).
- You can also press **Play (F5)** inside the Godot editor instead of using `dev.py run`.

### You're on a Mac: signing, packaging, and the real-Mac checklist

Godot's raw macOS export is **unsigned**. For local testing, drag the exported app into a folder and
run `codesign --force --deep --sign - KittenTower.app` (ad-hoc), or let our helper do the whole
release lane natively:

```bash
python3 tools/macos_package_native.py
# → builds/mac/release/KittenTower-<version>-macOS-universal.{zip,dmg,pkg} + SHA256SUMS-macOS.txt
#   (current version: KittenTower-0.1.2-macOS-universal.*)
```

It exports with Godot, renames `Kitten Tower.app` → `KittenTower.app` (and executable/PCK to match),
patches Info.plist, ad-hoc signs with Apple's `codesign --force --deep --sign -`, verifies with
`codesign --verify --deep --strict`, and builds a zip, a drag-install DMG (`Applications` symlink) and
a native `pkgbuild` component installer (with our preinstall/postinstall scripts). **This helper was
written on the Windows machine and has not had its first run on a Mac yet — if it trips on anything,
paste the error in the onboarding issue and we'll fix it together.** For exports you need the macOS
export templates (above).

**Real-Mac test checklist (please do this on day one):**
1. `python3 tools/dev.py run` → does the game boot to Home? Climb 2–3 sections. Does audio play?
   Mouse look, jump, crouch, pause, emote (`R`), settings, lounge door?
2. Download the published **v0.1.2** `KittenTower-0.1.2-macOS-universal.pkg` and/or `.zip` from
   [GitHub Releases](https://github.com/AnwarMOUNIR/kitties/releases/tag/v0.1.2): follow
   [`BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md#macos) Gatekeeper steps. Does it install to
   `/Applications`, launch, and play?
3. `python3 tools/dev.py test --full` → do all headless suites pass on Apple Silicon?
4. (Optional) `python3 tools/macos_package_native.py` → do the DMG/pkg it produces open/install?
5. Report: `sw_vers`, `uname -m`, pass/fail per item, exact error window text if any.

If you only manage part of this, **running from source and playing a few sections is the most
valuable result** — it is the first real-Mac runtime evidence for the project.

---

## 4. Controls (so you can play-test)

| Action | Keys | Controller |
|---|---|---|
| Move (camera-relative) | `W A S D` or arrows | Left stick |
| Jump (hold for higher) | `Space` or `K` | A |
| Crouch / edge guard | `Ctrl` or `C` | B |
| Sprint | `Shift` | L3 |
| Interact / lounge doors | `E` or `F` | X |
| Meow | `Q` | RB |
| Emote wheel | `R` | LB |
| Recenter camera | `V` | R3 |
| Look | Mouse (captured in the climb; on a Mac trackpad it uses mouse motion) | Right stick |
| Pause / back | `Esc` or `P` | Start |
| Photo mode | `F9` | — |

The Pause screen and Settings also show controls. The climb starts on a safe pad at the front-left
of Toy Cupboard; follow the perimeter route clockwise around the edges (left lane → back-left corner
→ back row → right lane → front-right corner → boundary pad, which starts the next section on the
same world). On a laptop trackpad, you may want a mouse for comfortable camera control.

---

## 5. What to read (in order)

| Read | Why |
|---|---|
| This page | Setup + orientation. |
| [`ARCHITECTURE.md`](ARCHITECTURE.md) | The 15-minute mental model of every system and how they connect. |
| [`DEVELOPMENT.md`](DEVELOPMENT.md) | Recipes: where to change camera feel, add a prop/theme/section/cat/UI text, debug, asset generation. |
| [`TESTING.md`](TESTING.md) | What each suite proves and how to add a test. |
| [`REPO_MAP.md`](REPO_MAP.md) | Every folder/file and tracked-vs-ignored rules. |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) + [`BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md) | How we work, how to push, how to ship a Mac or Windows build. |
| [`DESIGN.md`](DESIGN.md) | Visual/UI language and tokens if you touch interface work. |
| `docs/OPERATIONS.md` | Optional deep historical reference (90 KB): release runbook, audits, every past decision. Search it when you need a specific past fact. |

---

## 6. Your first change (suggested 30-minute exercise)

Get a feel for the edit → run → test → push loop with something small and safe. Pick one:

**A. Change a piece of user-facing text.** All English/French copy lives in `core/loc.gd` as key →
EN / FR tables (e.g. `settings.fullscreen`). Change a label, run `python3 tools/dev.py run`, confirm
it updates in both languages (Settings → Language), then run
`python3 tools/dev.py test systems ui_aux` (systems checks EN/FR key parity).

**B. Tune the opening camera or starting pad.** Camera constants are in
`game/player/chase_camera.gd` (distance, pitch, FOV, follow smoothing); the start pad/ring plans are
in `game/rooms/section_layout.gd` (`RING_PLANS`, `START_SIZE`). Run the game and/or
`python3 tools/dev.py test pass4_smoke controls`.

**C. Add a new test for a small behaviour you care about.** Copy the structure of
`tests/pass4_smoke.gd` (a `Node` scene + `.tscn`) or one of the other suites; add it to `SUITES` in
`tools/dev.py`; see [`TESTING.md`](TESTING.md).

**D. Read `game/rooms/section_layout.gd` and `game/tower/gameplay_world.gd`** side by side and trace
how 13 landings per section become a perimeter ring and how the boundary pad advances the section on
the same world. This is the heart of the game and will make everything else click.

Before pushing: `git status` (only intended files), `python3 tools/dev.py test`, commit with a clear
message, `git push origin main`. If you broke something, `git revert` or fix-forward is fine — `main`
is not protected.

> **Ask early.** If you're unsure where something lives or what a behaviour is *supposed* to be, open
> an issue or ping Anwar. There's no silly question; the project has accumulated decisions and these
> docs exist to save you from reverse-engineering them.

---

## 7. Glossary (project-specific words)

| Term | Meaning |
|---|---|
| **Cat / cast** | 13 playable cats (8 starters + 4 unlockable + special Banana Cat) plus Pouf and Boiler Cat (15 total); 14 standard cats use the shared downy-fur kitten rig (`assets/cats/kitten_recolored.glb`) with per-cat hand-painted skins, while Banana Cat uses `assets/cats/banana_cat.glb` (`no_cosmetics`). See `game/cats/`. |
| **Companion / Pouf** | Non-playable cat buddy shown on Home/lounges. |
| **Boiler Cat** | Charcoal-and-copper cat resident of the final zone; shares the same body/rig. |
| **Prop family / variant** | 18 families of giant toys (e.g. `pop-it-panel`, `wrapped-butter`, `crackable-pink-bar`), each with one or more variants (51 total). Builders live in `game/props/`. |
| **Tactile** | Props that visibly react to weight/contact: pop-its (invert/pop back), squishy soft props, real breakables (pink bar, wafer relay, snap-heart, butter crusts), wobble/FX props. |
| **Landing / slot** | One platform the cat jumps to. Each section has 13 slots (`STEPS = 13`): start pad + 11 prop landings + 1 safe pad at slot 6. |
| **Section** | One themed logical stretch of 13 landings (32 authored sections = 8 themes × 4). `content/catalog.gd` is the source of truth. |
| **Band** | The visual tower block (walls, floor rim, lighting, decorations) for one section, streamed by `game/rooms/tower_shaft.gd`. |
| **Ring / perimeter route** | Each section's landings are placed around the edges of the 11×14 m room in a clockwise loop, so the cat turns at the tower edges/corners instead of going up the middle. Defined per section in `section_layout.gd` (`RING_PLANS`). |
| **Safe pad / checkpoint** | Porcelain pad with the paw emblem. Start pad and mid pad (slot 6) are checkpoints; touching one saves progress. |
| **Boundary pad** | Last landing of a section; landing on it advances to the next section's start in the **same world** and with the **same player node**. |
| **Loop / wrap** | After section 31 the route wraps to section 0 with a small coin bonus; no modal, no reset. |
| **Respawn** | Falling into lava/off the route returns the cat to the last checkpoint in the same world (brief message, no reload). |
| **Lounge** | One of four walkable third-person rooms (`game/social/lounge_world.gd`); a mid pad at even sections offers a door. |
| **Station** | An interactable point in a lounge (treats, photo, mirror→wardrobe, music, seat). |
| **Wardrobe / costumes / trails** | 12 costume sets (26 pieces) and 6 trails; try on for free, buy and equip separately; cosmetic only. |
| **Emote** | One of 12 short cat animations selectable from the emote wheel (`R`). |
| **Co-op room** | Local loopback room for up to 4 pals on one machine; code-based create/join on the Co-op Rooms screen. Optional separate Linux/headless server (ENet). No public internet matchmaking. |
| **QA hook** | Command-line flags consumed by `core/app.gd` (`--qa-smoke`, `--qa-ui`, `--qa-loop`, `--qa-golden`, `--qa-evidence`…) used by automated harnesses. Never active in normal play. |
| **Evidence / gate** | Historical rebuild terms (captures/JSON proving a requirement). Not needed for normal development; see `docs/OPERATIONS.md` if curious. |

---

## 8. Common first-day snags (macOS first)

| Symptom | Fix |
|---|---|
| `Godot 4.7.2 was not found` | Put `Godot.app` in `/Applications`, or `export GODOT_BIN="/Applications/Godot.app/Contents/MacOS/Godot"`, or pass `--godot …`. `dev.py doctor` prints the paths it tried. |
| `xcrun: error: invalid active developer path` / `git` asks to install tools | Run `xcode-select --install`, finish the installer, then retry. |
| Terminal says `command not found: python3` | Install Xcode Command Line Tools (`xcode-select --install`) or Python 3 from python.org; then use `python3 tools/dev.py …`. |
| `zsh: permission denied` when running a helper script | Run it with `python3 script.py` or `bash script.sh`; if a downloaded `.command` file isn't executable: `chmod +x <file>`. |
| `export failed` / "export templates not found" | Install 4.7.2 export templates (Section 2). Playing and tests don't need them. |
| Running the built app: *"Kitten Tower can't be opened because Apple cannot check it for malicious software"* | Expected for an ad-hoc signed/not-notarized app. **Right-click → Open**, or **System Settings → Privacy & Security → Open Anyway**. On macOS 15 Sequoia+ the System Settings button is the reliable path. If it says "damaged": `xattr -dr com.apple.quarantine /Applications/KittenTower.app`. The `.pkg` postinstall and `Install KittenTower.command` already try to clear quarantine and re-sign locally. |
| `codesign --force --deep --sign -` fails | Make sure you're signing the `.app` bundle path (not just the binary), and that Xcode Command Line Tools are installed. Try `codesign --force --deep --sign - --timestamp=none KittenTower.app`. |
| `hdiutil: create failed` / resource busy | Make sure no previous `Kitten Tower` volume is mounted (`hdiutil detach "/Volumes/Kitten Tower"`), then retry. |
| `pkgbuild: error: Cannot write package …` | Check the output folder is writable (`builds/mac/release/`) and you are not signing a path that is still open; re-run `python3 tools/macos_package_native.py --skip-dmg` to isolate. |
| Import errors on first open | Run `python3 tools/dev.py import` again; deleting `.godot/` is always safe (it is regenerated). |
| `git push` 403 | The repo is public for cloning, but pushing needs the fresh collaborator invite accepted (write/push, re-sent 2026-12-30), and the right GitHub account (`koda41518`). Check `git remote -v`; `gh auth status` if using gh; accept at <https://github.com/AnwarMOUNIR/kitties/invitations>. |
| `git status` shows tons of files in `redo-state/`, `_legacy/`… | They should be ignored. Make sure you're on the latest `main`; never force-add them. |
| Tests pass but no sound | Expected: test runs use `--audio-driver Dummy` on purpose. Run the game normally to hear audio. |
| Game shows old art after asset change | `python3 tools/dev.py import` to refresh Godot's `.godot/` cache. |
| Windows teammate: `python` not recognised | Use `py -3`, or install Python 3 from python.org with "Add to PATH". |
| Windows teammate: PowerShell scripts blocked | Run them with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\...ps1`; `tools/dev.py` avoids PowerShell for day-to-day work. |

---

## 9. Ground rules (short version)

1. **Keep it playable.** No debug overlays, placeholder text or test modes in normal product views.
2. **Don't weaken tests to make them pass.** Fix the cause; if a requirement genuinely changed, update
   the test and explain why in the commit.
3. **Never commit** `.env` / credentials / signing keys, `dist/`, `builds/`, `_legacy/`, `inspirations/`,
   `redo-kit/`, `redo-state/`, or Godot binaries. See [`REPO_MAP.md`](REPO_MAP.md).
4. **Do not import the old prototype's art or the reference clips.** `_legacy/` and `inspirations/`
   are historical/private material and never part of the game. Only the documented owner-approved
   shared cat body is reused (see [`ASSET_PROVENANCE.md`](ASSET_PROVENANCE.md)).
5. **Tests before push.** `python3 tools/dev.py test` is quick; `--full` before a release; `build`
   if you touched export settings/presets.
6. **Be decent and communicate.** `main` is shared; small clear commits and honest status notes make
   everyone's life easy.

You're ready. Welcome aboard — go make the cat climb nicer. 🐾
