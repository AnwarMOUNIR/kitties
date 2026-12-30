# Contributing

Short version: **`main` is unprotected and you can push directly to it** — no required reviews or CI
gates. The repo is now **public**; koda41518's collaborator invitation (write/push) was **re-sent on
2026-12-30** after the first one expired — accept it and you can push to `main`, manage issues/PRs
and publish releases. Until you accept, you can still clone and read everything (public repo), just
not push.

- **Starting out?** Read **[`docs/KODA_START_HERE.md`](docs/KODA_START_HERE.md)** — the personal hub
  for koda41518: access, what changed in v0.1.0–v0.1.2, Mac setup, first v0.1.2 real-Mac checklist,
  workflow and links. Then [`docs/ONBOARDING.md`](docs/ONBOARDING.md) (macOS-first setup) and
  [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).
- **Onboarding thread:** [issue #1 — Welcome koda41518](https://github.com/AnwarMOUNIR/kitties/issues/1).
  Post your first Mac run/test results there.
- **Full workflow, expectations, release rules and communication:** **[`docs/CONTRIBUTING.md`](docs/CONTRIBUTING.md)**.
- **Before pushing:** `python3 tools/dev.py test` (`--full` if you touched world/props/lounges/cats;
  `build` + run the export if you touched export settings). Current release: **v0.1.2** (multi-platform
  Windows / macOS Universal / Linux Desktop / Linux server).
- **Don't commit** secrets, `.env`, signing keys, `dist/`, `builds/`, `redo-state/`, `_legacy/`,
  `inspirations/`, `redo-kit/`, engine binaries, or the preserved `assets/cats/kitten_body.glb`.
  See [`docs/REPO_MAP.md`](docs/REPO_MAP.md) / [`docs/ASSET_PROVENANCE.md`](docs/ASSET_PROVENANCE.md).
- **Build/release:** [`docs/BUILD_AND_RELEASE.md`](docs/BUILD_AND_RELEASE.md). On your Mac:
  `python3 tools/dev.py build` → `builds/mac/KittenTower.zip`; `python3 tools/macos_package_native.py`
  → native ad-hoc-signed app + DMG/pkg/zip under `builds/mac/release/` (first native run is yours!).
- **You're our first real-Mac runtime check:** the v0.1.2 macOS release is cross-built on Windows and
  not yet verified at runtime on a Mac. That's the most valuable first task — checklist in
  [`docs/KODA_START_HERE.md`](docs/KODA_START_HERE.md#3-first-mission-real-mac-verification-of-v012)
  and issue #1. 🐾
