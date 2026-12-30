# Building & releasing Kitten Tower

This page covers exporting for each platform, signing/installers, and publishing a GitHub Release.
For day-to-day "just run it" work, stay in [`DEVELOPMENT.md`](DEVELOPMENT.md).

**Current release:** `v0.1.2` — published on the repository's GitHub **Releases** page with:
Windows installer + portable ZIP, macOS Universal `.pkg` + signed `.zip`, Linux Desktop x86_64
player ZIP, Linux headless server ZIP, `SHA256SUMS.txt`, `BUILD_INFO.json`, and release notes. The
built artifacts are **never committed** (`dist/` and `builds/` are git-ignored) — GitHub Releases is
the distribution channel.

---

## 1. Export presets (in `export_presets.cfg`)

| Preset name | Platform | Typical output | Notes |
|---|---|---|---|
| `Windows Portable` | Windows Desktop x86_64 | `KittenTower.exe` + `KittenTower.pck` | Player client. Unsigned (SmartScreen may warn). Includes `AutoUpdater`. |
| `Steam Windows` | Windows Desktop x86_64 | `steam/KittenTower.exe` + `.pck` | Same game, `steam_target` feature. **Steam is not configured**; package scripts fail closed without owner-supplied AppID/depot/SDK. No Steamworks integration ships. |
| `Linux Desktop` | Linux x86_64 | `linux/KittenTower.x86_64` + `.pck` | Player client (Vulkan Forward+). Packaged with Unix `0755` permissions into `KittenTower-<ver>-linux-x86_64.zip`. |
| `Linux Server` | Linux x86_64 | `linux-server/KittenTowerServer.x86_64` + `.pck` | Headless co-op room server only (`server_entry.tscn`, `coop_server` feature). |
| `macOS Universal` | macOS (Universal 2: arm64 + x86_64) | `KittenTower.zip` / `KittenTower.app` | Universal app, bundle id `com.kittentower.game`, version `0.1.2`, `icon.icns`. Godot's raw export is **unsigned**; see §2 for signing/packaging. |

All presets exclude the same local-only things from the PCK (`tests/*`, `tools/*`, docs, archives,
`assets_src/*`, references, server code in client builds, etc.). **Never loosen these exclude
filters** — the PCK audit (`tools/audit_pck.py`, `audit_release.py`) checks that no legacy/reference
art, tests, tools or server code leak into a player build. `project.godot` keeps
`rendering/textures/vram_compression/import_etc2_astc=true` because Godot 4.7.2 requires ETC2/ASTC
import for arm64/universal macOS export; `import_s3tc_bptc=true` covers Windows/Linux.

---

## 2. macOS (Mac-based developers — native path)

You have everything a Mac needs: **Godot 4.7.2**, Xcode Command Line Tools (`codesign`, `ditto`,
`hdiutil`, `pkgbuild`, `pkgutil`), Python 3.

### 2.1 Run and test from source first

```bash
python3 tools/dev.py doctor
python3 tools/dev.py import
python3 tools/dev.py test --full
python3 tools/dev.py run
```

This is the highest-value thing on a Mac right now: the public **v0.1.2** Mac binaries (and the
Linux Desktop build) were cross-built on Windows and **have not been launched on a real Mac** yet.
Your result (pass/fail per test suite; whether the game boots, renders, plays audio, accepts
mouse/keyboard/pad, pauses, enters a lounge, wraps) is the first real-Mac runtime evidence. Report
`sw_vers`, `uname -m` and exact errors on [issue #1](https://github.com/AnwarMOUNIR/kitties/issues/1);
see also [`KODA_START_HERE.md`](KODA_START_HERE.md#3-first-mission-real-mac-verification-of-v012).

### 2.2 Build and package natively with `tools/macos_package_native.py`

```bash
python3 tools/macos_package_native.py
# options: --godot /path/to/Godot  --zip existing-export.zip  --out-dir builds/mac/release
#          --skip-pkg  --skip-dmg  --skip-zip  --keep-work
```

What it does on the Mac (Apple tools only — no rcodesign/embala needed):

1. `Godot --headless --path . --export-release "macOS Universal" <zip>` (needs macOS export templates).
2. Extracts the app with `ditto`, renames `Kitten Tower.app` → **`KittenTower.app`** and the
   executable + PCK to match, patches `Info.plist` (`CFBundleExecutable=KittenTower`, display name
   "Kitten Tower", bundle id/version/icon, min macOS arm64 11.00 + x86_64 10.15).
3. Ad-hoc signs with Apple's own **`codesign --force --deep --sign - KittenTower.app`** and verifies
   `codesign --verify --deep --strict --verbose=2`. (`lipo -archs` reports arm64 + x86_64.)
4. Produces in `builds/mac/release/` (using the current `config/version` from `project.godot`, e.g. `0.1.2`):
   - `KittenTower-0.1.2-macOS-universal.zip` — signed app + `Install KittenTower.command` +
     `READ-ME-Mac.txt`
   - `KittenTower-0.1.2-macOS-universal.dmg` — signed app + `Applications` symlink +
     install command + README (drag to Applications or run the command)
   - `KittenTower-0.1.2-macOS-universal.pkg` — native component package via `pkgbuild`, installing
     to `/Applications` with our preinstall (quit a running copy) and postinstall (clear quarantine,
     re-sign ad-hoc, touch); unsigned installer package.
   - `SHA256SUMS-macOS.txt`, `mac_native_manifest.json`.

> **Status of this helper:** written for the Mac-based developer, first run expected on a Mac. It
> has **not** been executed on the Windows machine that produces the releases (v0.1.2 at time of
> writing); it reads the current version dynamically. If a step trips (`ditto`/`hdiutil`/`pkgbuild`
> flags, Godot export name, etc.), paste the output in
> [issue #1](https://github.com/AnwarMOUNIR/kitties/issues/1) or commit a fix; it is plain Python and
> easy to adjust. `python3 tools/dev.py build` alone gives you the raw unsigned Godot zip if you
> prefer to inspect/sign manually.

Manual signing of a raw export: unzip `builds/mac/KittenTower.zip` (you'll get `Kitten Tower.app`),
optionally rename as above, then `codesign --force --deep --sign - KittenTower.app` and run it
locally. For a one-off local test you can also leave it ad-hoc signed and clear quarantine.

### 2.3 Gatekeeper, notarization and the honest caveats

- We have **no paid Apple Developer ID** / notarization credentials. The app is **ad-hoc signed**
  (both cross-built and native). On first launch of a downloaded copy, macOS Gatekeeper blocks it:
  **Control-click (right-click) → Open → Open**, or **System Settings → Privacy & Security → Open
  Anyway** (macOS 15 Sequoia+ made the right-click path stricter; System Settings is the reliable
  route), or clear quarantine: `xattr -dr com.apple.quarantine /Applications/KittenTower.app`.
- For the `.pkg`: it is an **unsigned** installer package built with `pkgbuild` (or embala on
  Windows). Gatekeeper will ask for approval similarly; Terminal alternative:
  `sudo installer -pkg KittenTower-0.1.2-macOS-universal.pkg -target /`. Once installed, the
  postinstall script clears quarantine on the app and re-signs it ad-hoc with `codesign`.
- For the `.zip`: extract, then run `Install KittenTower.command` (Control-click → Open if blocked).
  It copies to `/Applications`, clears quarantine, re-signs locally and opens the game.
- To remove the first-launch warning for friends/players, the owner needs an Apple Developer
  Program membership: a **Developer ID Application** certificate to sign the app (hardened runtime +
  entitlements as Godot requires) and **notarytool** + `stapler` to notarize; the installer package
  needs a **Developer ID Installer** cert and `productbuild --sign`/`productsign`. That is an
  owner-only credential decision; nothing in the code blocks it. **Do not claim the current build is
  notarized.**
- Minimum supported macOS: **11 Big Sur on Apple Silicon**, **10.15 Catalina on Intel** (from the
  app's `LSMinimumSystemVersionByArchitecture`); Rosetta is not required (Universal 2).
- The current v0.1.2 release artifacts in `dist/` were produced on Windows with:
  Godot 4.7.2 official macOS template (`macos.zip` from the official export templates TPZ), bundle
  rename + Info.plist patch, **rcodesign 0.29.0** ad-hoc signing of both slices (flags `ADHOC`,
  `_CodeSignature/CodeResources`), and **embala 0.17.1** to write the native flat `.pkg`. The
  `.pkg` payload was verified (13 entries, binary 0755, resources 0644, pre/postinstall scripts
  0755). Tools were build-time only (not shipped). See the historical release report
  `redo-state/MACOS_RELEASE.md` on the maintainer machine if present, and the `scripts` in `tools/`.

---

## 3. Windows (native host or cross-export)

### 3.1 Quick dev build (any OS)

```bash
# Windows host:
python tools/dev.py build                 # builds/windows/KittenTower.exe + .pck
# macOS/Linux host (needs Windows export templates; rcedit may be needed for icon/version resources):
python3 tools/dev.py build --preset "Windows Portable" --out builds/windows/KittenTower.exe
```

Run the produced exe directly. For a distributable installer you need the packaging steps below.

### 3.2 Full Windows release pipeline (PowerShell, Windows host)

The v0.1.2 multi-platform release (and earlier v0.1.x builds) were built with the scripts in `tools/`. They are PowerShell 5.1+ compatible and
write logs into `redo-state/coop/` (ignored). From the repo root:

```powershell
# One-pass: export (Windows/Steam/Linux server) → BUILD_INFO → zips → NSIS installer →
# Steam gate → SHA256SUMS → release audit.  Defaults: -OutputRoot dist -LogDir redo-state/coop
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\package_release.ps1

# Step by step:
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\export_release.ps1
python tools\audit_pck.py --root . --profile client --pck dist\windows\KittenTower.pck
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\clean_install.ps1
```

- `tools/export_release.ps1` — parameters `-OutputRoot`, `-LogDir`, `-Presets`, `-SkipServer`,
  `-Godot`. Preflights engine/project/presets/templates, runs `--export-release "<preset>" "<out>"`,
  strips ANSI, fails on errors/missing artifacts. Locates Godot via `-Godot`, `GODOT_BIN`,
  `tools/engine/`, repo root or `PATH`.
- `tools/package_release.ps1` — steps: exports → `BUILD_INFO.json` + docs copies → Windows portable
  ZIP → Linux server README+ZIP → NSIS installer via `tools/installer.nsi` (needs **NSIS 3.13**;
  cached under `_legacy/.../tools/cache/nsis` on the build machine or pass `-NsisDir <dir>`;
  `-SkipInstaller` skips) → Steam config gate (AppID/DepotID from parameters/env; without them it
  writes `STEAM_BLOCKER.md` and no store metadata, fail-closed) → `SHA256SUMS.txt` → release audit.
  Parameters include `-OutputRoot`, `-LogDir`, `-Version`, `-SkipExport`, `-SkipInstaller`,
  `-SkipServer`, `-SkipAudit`, `-NsisDir`, `-SteamAppId`, `-SteamDepotId`, `-IncludeMacOS` (opt-in
  macOS lane on a Windows host, needs the macOS template + external signing steps), `-Godot`.
- `tools/clean_install.ps1` — real installer `/S /TEST` install into an isolated AppData, launch
  `--qa-smoke` on a hidden desktop with Dummy audio, check screens `home,cat-select,gameplay` and no
  errors/leak, sentinel save preservation, in-place upgrade, uninstall, portable ZIP test. Parameters
  documented in its header. The pre-beta 1.0.0 clean-install run passed **49/49** checks; re-run
  `clean_install.ps1` after any installer/release changes. Local evidence lives in the maintainer's
  `redo-state/coop/clean_install*` (not in a clone).
- These scripts assume a Windows release host (NSIS, Windows exe templates, cached tools). On a
  Mac, use the native macOS path (§2); to produce a Windows installer from macOS you would need
  NSIS for macOS and `makensis` wired to `tools/installer.nsi` — not currently scripted. **Ask
  Anwar/team before cutting a Windows installer from a Mac**; an exported Windows dev build is
  enough for testing Windows-specific behaviour.
- Steam: never upload or embed AppID/depot credentials. `tools/installer.nsi` / `dist/STEAM_BLOCKER.md`
  document the fail-closed gate.

---

## 4. Linux Desktop player & headless server

- **Player client (`Linux Desktop`):** exports `KittenTower.x86_64` + `KittenTower.pck` (Vulkan
  Forward+, Jolt physics, OGG audio; saves under `~/.local/share/godot/app_userdata/Kitten Tower/`).
  `tools/package_release.ps1` bundles it into `KittenTower-<ver>-linux-x86_64.zip` with Unix `0755`
  permissions on `KittenTower.x86_64` plus `LINUX_README.txt`. Manual dev export:
  `python3 tools/dev.py build --preset "Linux Desktop"` → `builds/linux/`.
- **Headless co-op server (`Linux Server`):** exports `KittenTowerServer.x86_64` + PCK. It boots
  into `server/server_entry.tscn` (node `CoopNet`), not the player. `tools/package_release.ps1` →
  `KittenTower-<ver>-linux-server.zip` (`0755` executable + `SERVER_README.txt`).
  Manual export: `python3 tools/dev.py build --preset "Linux Server"` → `builds/linux-server/`.
  Run: `./KittenTowerServer.x86_64 --headless -- --port 28700` (see `server/COOP_PROTOCOL.md`).
  Both Linux builds are PCK-audited on Windows; native Linux host verification is pending.

---

## 5. Publishing a release (GitHub Releases)

You can publish from the GitHub website (no CLI needed) or with `gh` if installed (`brew install gh`
on macOS, then `gh auth login`). Write collaborators can publish releases on `AnwarMOUNIR/kitties`; **do not use
GitHub Releases to attach secrets or internal archives** — only the public build artifacts.

**What goes into a release** (`v0.1.2` — files are produced in `dist/` on the build host):

| Asset | Notes |
|---|---|
| `KittenTower-0.1.2-windows.zip` | Windows portable folder (`exe` + `PCK` + docs). **Upload first** so `AutoUpdater` on older clients finds it first. |
| `KittenTower-0.1.2-Setup.exe` | Windows installer (NSIS), unsigned (SmartScreen warning possible) |
| `KittenTower-0.1.2-macOS-universal.pkg` | macOS installer, installs `KittenTower.app` to `/Applications` |
| `KittenTower-0.1.2-macOS-universal.zip` | signed app + installer command + README (fallback) |
| `KittenTower-0.1.2-linux-x86_64.zip` | Linux x86_64 player client (`0755` executable) |
| `KittenTower-0.1.2-linux-server.zip` | Linux x86_64 headless co-op server (`0755` executable) |
| `SHA256SUMS.txt` | checksums for all of the above + build metadata |
| `BUILD_INFO.json` | build metadata, platform/signing/runtime flags |

(Do **not** upload `dist/macos/KittenTower.zip` — that is the raw unsigned export kept as a build
input; nor `dist/clean-install/`.)

**Via the website:** repo → **Releases → Draft a new release** → choose/create tag `v0.1.2` (target
`main`) → title e.g. `Kitten Tower v0.1.2` → paste the relevant section of `RELEASE_NOTES.md` (or
attach it) → upload the assets above → **Publish release**. GitHub also provides auto source
zip/tarballs.

**Via `gh` (from a machine that has the built files):**

```bash
gh release create v0.1.2 \
  dist/KittenTower-0.1.2-windows.zip dist/KittenTower-0.1.2-Setup.exe \
  dist/KittenTower-0.1.2-macOS-universal.pkg dist/KittenTower-0.1.2-macOS-universal.zip \
  dist/KittenTower-0.1.2-linux-x86_64.zip dist/KittenTower-0.1.2-linux-server.zip \
  dist/SHA256SUMS.txt dist/BUILD_INFO.json \
  --repo AnwarMOUNIR/kitties --target main --title "Kitten Tower v0.1.2" --notes-file RELEASE_NOTES.md
```

- Verify uploads: `gh release view v0.1.2 --repo AnwarMOUNIR/kitties` (assets + sizes) or the
  Releases page. Check GitHub's 2 GB per-asset limit (all our files are ≤ ~117 MB).
- **Tag + version bump checklist for the next release:** update `config/version` in `project.godot`;
  `VERSION`/version strings in `content/catalog.gd`, `export_presets.cfg` (short/bundle version),
  `tools/*` defaults; add a section to `RELEASE_NOTES.md` + `CHANGELOG.md`; run full tests +
  `--qa-smoke` on the exported build; rebuild; regenerate `SHA256SUMS.txt`; publish; then update
  the downloads table in `README.md` and the "Current release" line here.
- **Checksums** must be generated from the final files after the last copy/packaging step
  (lowercase SHA-256, `<hash>  <filename>`); never hand-edit with a stale hash. The v0.1.2
  `SHA256SUMS.txt` has 31 entries (8 public assets plus per-platform build metadata), all verified.
- **Never** publish `_legacy/`, `inspirations/`, `redo-kit/`, `redo-state/`, `.env`, certificates,
  or the Windows/macOS raw staging folder.

---

## 6. Source-art / audio rebuilds

Not needed for ordinary code changes, but for completeness: the cat rig/Scuba source is
`assets_src/cat3/` (Blender 5.2, headless instructions in its README); audio generation lives in
`assets_src/audio/` + `tools/build_audio.py`; skins/textures generators are `tools/gen_*.py`;
macOS icons via `tools/mac_make_icns.py`. Regenerated runtime assets go in `assets/` / `audio/`
(tracked) while build backups/renders stay ignored. Re-run `python3 tools/dev.py import` and the
relevant tests after replacing any shipped asset.

---

## 7. Known release caveats (v0.1.2)

- **macOS runtime on a real Mac is not yet verified in the Windows build env** — it is structurally
  audited (Universal 2 Mach-O, PCK audit, pkg payload/modes/scripts, zip permissions, ad-hoc
  signatures/CodeResources) and the native Mac helper is ready for a Mac-based developer to run;
  the public binaries still need a real-Mac launch/play report. A Mac developer can test from source
  and rebuild natively. Notarization needs an owner Apple Developer ID. See
  [`KODA_START_HERE.md`](KODA_START_HERE.md#3-first-mission-real-mac-verification-of-v012).
- **Linux Desktop / Linux server runtime on real Linux hardware is still pending** — the v0.1.2
  Linux x86_64 player + headless server are PCK-audited and mode-checked on Windows and need a
  native run (Vulkan-capable GPU/driver for the player). Server and Linux ZIPs ship executables
  `0755`.
- **Windows installer is unsigned** (SmartScreen may warn); NSIS default installer icon (the app
  exe/icon is custom); interactive installer and non-`/TEST` uninstall are manual checks. Clean
  install was tested on one Windows host for 1.0.0; re-run the harness for release changes.
  **Auto-updater:** standalone Windows builds check GitHub Releases on launch; the v0.1.2 asset
  filter fix prevents picking macOS/Linux/server assets. Confirm a real cross-version update on a
  Windows machine when testing a new release.
- **Steam is not configured** — no SDK/credentials, no upload; preset is fail-closed.
- **Full cosmetic matrix** (`tests/cosmetic_smoke.tscn`, 504 builds) has not been re-run on every
  release/rig change; current curated gates are `legacy_cat_smoke` (15 cats incl. Banana Cat +
  no-cosmetics rule), `systems`, `prop_extra`, `ui_aux`, `tactile`, `route`, `lounge_walk`, plus the
  wardrobe fit checks. Run `cosmetic_smoke` if you make broad cosmetic changes.
- **Performance numbers** in docs/notes (e.g. 324.9 fps avg on the reference RTX 4060 laptop at
  1080p vsync-off for the 1.0.0 start scene; route boundary 8 ms avg / 14 ms max; prop spawn frames
  avg 48 / max 156 ms) are from the 1.0.0 baseline. v0.1.x changed the rig/cast and expanded the
  route ring; re-measure with `tests/perf_runner.tscn` and `route_test` on current hardware.
- **Steam review, human audio listening, physical controllers, interactive installer, and
  native Linux/Mac execution** are open manual/owner checks; teammate Mac verification is the
  current first priority. Details live in `RELEASE_NOTES.md`.
