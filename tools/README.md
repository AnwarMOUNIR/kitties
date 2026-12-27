# `tools/` — scripts & helpers

Everything here is developer/build/audit tooling. **None of it is shipped inside the game** —
`export_presets.cfg` excludes `tools/*`. Use `python3` on macOS/Linux, `python`/`py -3` on Windows.

If you only want to run, test and build the game, you only need **`tools/dev.py`** (and, on a Mac,
**`tools/macos_package_native.py`** for signed app/DMG/pkg). Everything else supports art pipelines,
release packaging and audits.

## Everyday

| Script | Platform | What it does |
|---|---|---|
| `dev.py` | Win/mac/Linux | Developer helper: `doctor`, `import`, `run`, `editor`, `test [--full]`, `build [--preset]`, `list`. Finds Godot automatically; isolates test profiles; see `docs/DEVELOPMENT.md`. |
| `macos_package_native.py` | **macOS only** | Native build→sign→package: exports, renames bundle, patches Info.plist, `codesign` ad-hoc sign+verify, builds zip + DMG (`hdiutil`) + pkg (`pkgbuild`) under `builds/mac/release/`. **First run on a Mac still pending** — see `docs/BUILD_AND_RELEASE.md §2`. |
| `hidden_run.ps1` | Windows | Runs a Godot exe on the hidden desktop with logs (`-Exe`, `-GameArgLine`, `-Log`, `-ErrLog`, `-TimeoutSec`). Used for Windows GUI captures/clean-install without disturbing the user's desktop. Not needed on Mac. |

## Build / export / package

| Script | Platform | What it does |
|---|---|---|
| `export_release.ps1` | Windows (PowerShell) | Exports Windows Portable, Steam Windows, Linux Desktop and Linux Server into `dist/` with preflight checks; `-OutputRoot`, `-LogDir`, `-Presets`, `-SkipLinuxClient`, `-SkipServer`, `-Godot`. |
| `package_release.ps1` | Windows | Full release pipeline: export → BUILD_INFO → Windows zip → Linux Desktop zip (`0755`) → Linux server zip (`0755`) → NSIS installer → Steam gate → SHA256SUMS → release audit. `-IncludeMacOS` opt-in lane; see `docs/BUILD_AND_RELEASE.md §3`. |
| `installer.nsi` | Windows (NSIS 3.13) | NSIS installer script (used by `package_release.ps1`). |
| `clean_install.ps1` | Windows | Real install/uninstall/upgrade + `--qa-smoke` clean-install regression harness (49 checks on 1.0.0). |
| `export_macos.ps1` | Windows host (PowerShell) | Windows cross-export of the macOS Universal preset + structural/PCK audit (`-VerifyOnly` re-audits). Part of the 1.0.0 Windows-built release lane. |
| `package_macos.ps1` | Windows host | Finalizes signed macOS artifacts into manifest/BUILD_INFO/release audit (Windows lane; Mac devs use `macos_package_native.py` instead). |
| `mac_fetch_template.py` | Any (Windows/mac/Linux) | Range-downloads only `templates/macos.zip` from the official Godot 4.7.2 export-templates TPZ into `%APPDATA%/Godot/export_templates/4.7.2.stable/` (saves fetching 1.28 GB). Useful if `macos.zip` is missing. |
| `mac_make_icns.py` | Any (needs rendered PNGs) | Builds `assets/icons/icon.icns` from the icon PNGs (icon master is `assets/icons/icon.svg`; PNGs rendered in `redo-state/macos/icon` by the icon script). |
| `mac_stage_app.py` | Windows host | Windows-lane staging: extract export zip → rename to `KittenTower.app` → patch Info.plist → rcodesign ad-hoc sign → `print-signature-info` check. Requires rcodesign under `redo-state/macos/tools/` (not tracked). Mac devs use `macos_package_native.py` (Apple codesign) instead. |
| `mac_make_zip.py` | Windows host | Builds the Windows-lane signed zip fallback with Unix modes + install command + README. Mac devs get zip from `macos_package_native.py`. |
| `mac_verify_pkg.py` | Windows host | Parses the embala flat pkg (XAR, PackageInfo, odc-cpio payload) and verifies modes/hashes/scripts against the signed stage app (30 checks). |
| `mac_support/` | — | `READ-ME-Mac.txt`, `Install KittenTower.command`, `pkg_scripts/{preinstall,postinstall}` used by both Mac-native and Windows-lane packaging. |

> **Untracked build tools:** `tools/engine/` (local Godot), and on the Windows release host
> `redo-state/macos/tools/` (rcodesign 0.29.0, embala 0.17.1, Go/go-apfs attempt) are not in Git
> (too large/ignored). They are only needed to re-run the *Windows* cross-lane for macOS; on a Mac
> the native helper uses Apple's own tools. Release packaging on Windows also expects NSIS cached
> under `_legacy/...` or `-NsisDir`; not in a clone.

## Audits

| Script | What it checks |
|---|---|
| `audit_pck.py` | PCK content audit for a profile (`client`/`server`): root entries, excluded/forbidden paths (tests, tools, references, `_legacy`, `server/*` in client), owner legacy cat-body hash + 14 skins; optional `--json-out` / `--log`. |
| `audit_release.py` | Release folder/audit: SHA manifest, artifacts, PCK audits, zip contents, Steam config gate; `--include-macos` also checks macOS zip/pkg when present. |
| `audit_macos.py` | Structural MACOS audit of a macOS zip: app bundle layout, Info.plist contract, Universal 2 Mach-O slices, zip 0755 modes, custom icon match, PCK audit, owner body hash, reference/token scan; records `runtime_on_macos=unverified_no_mac_host`. `--zip <final signed zip>`. |
| `audit_macos_pkg.py` | Structural audit of an embala flat `.pkg`: XAR members, PackageInfo/Distribution, payload modes/hashes vs stage manifest, CodeResources coverage, scripts, zip cross-check. Windows lane. |

## Asset & content builders

| Script | Purpose |
|---|---|
| `build_audio.py` | Generates the OGG audio bank from `assets_src/audio` specs (music, ambience, SFX, contact, meows, emotes, trails, UI). Large file (~386 KB) because the synthesis specs live in it. |
| `gen_cat_skins.py` | Generates base per-cat skin PNGs (`assets/skins/`) — repaint/replace individual skins freely. |
| `gen_fur_textures.py`, `gen_shared_textures.py` | Generate shared fur/noise/texture maps in `assets/textures/` & `assets/cats/`. |
| `coop_test.py`, `coop_rooms_ui_test.py` | Launch the real co-op room server + 4 real clients (loopback ENet) and exercise the rooms UI; outputs under `redo-state/coop/` (ignored). See `docs/OPERATIONS.md §3.4`. |

## Not here (local-only history)

The rebuild used many one-off helper scripts (gate parents, evidence/press-kit builders, patch and
append notes scripts, `redo_audit.py`, `run_final_audit.py`, etc.). They lived under `tools/` on the
maintainer's machine and were moved to the git-ignored `redo-state/history/tools_scripts/` /
`redo-kit/skill/kitten-reels-redo/` during the 2026-12-23 repo cleanup. **They are not needed for
development, testing, building or releasing.** `docs/OPERATIONS.md` and `redo-state/` retain the
historical output/records.

## Conventions for new tools

- Prefer Python 3 stdlib for cross-platform helpers; PowerShell only for Windows-only release tasks
  (NSIS, exe resource editing, hidden-desktop harness); document platform support in the header.
- Resolve repo root from `__file__` (not the current directory) and never write into tracked source
  directories at runtime — outputs go to `builds/`, `dist/`, or `redo-state/` scratch (all ignored).
- Use `--help`, fail loudly with actionable messages, don't silently skip a failed step.
- Add an entry here when you add a tool.
