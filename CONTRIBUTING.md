# Contributing

Short version: **`main` is unprotected and you can push directly to it** — no required reviews or
CI gates. You've been invited as a **write (push) collaborator** on the private repo
[`AnwarMOUNIR/kitties`](https://github.com/AnwarMOUNIR/kitties) — accept the GitHub invite sent to
**`koda41518`** and you can push to `main`, manage issues/PRs and publish releases.

- New here? Read **[`docs/ONBOARDING.md`](docs/ONBOARDING.md)** (macOS-first setup) and
  [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md). Then say hi and post your first Mac test results
  on the onboarding issue: **https://github.com/AnwarMOUNIR/kitties/issues/1**.
- Full workflow, expectations, release rules and communication: **[`docs/CONTRIBUTING.md`](docs/CONTRIBUTING.md)**.
- Before pushing: `python3 tools/dev.py test` (`--full` if you touched world/props/lounges/cats;
  `build` + run the export if you touched export settings).
- Don't commit secrets, `.env`, signing keys, `dist/`, `builds/`, `redo-state/`, `_legacy/`,
  `inspirations/`, `redo-kit/`, Godot binaries, or the frozen cat body
  (`assets/cats/kitten_body.glb`). See [`docs/REPO_MAP.md`](docs/REPO_MAP.md).
- Build/release: [`docs/BUILD_AND_RELEASE.md`](docs/BUILD_AND_RELEASE.md). On your Mac:
  `python3 tools/macos_package_native.py` for a signed app + DMG/pkg/zip (first native run is yours!).
- Please report your first Mac run/test results on the onboarding issue — you're our first real-Mac
  runtime check. 🐾
