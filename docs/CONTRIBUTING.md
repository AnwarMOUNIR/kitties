# Contributing to Kitten Tower

Welcome aboard. This page is the short, practical "how we work" contract. If you're new, read
[`ONBOARDING.md`](ONBOARDING.md) first.

## Access & trust

- **Repo:** [`AnwarMOUNIR/kitties`](https://github.com/AnwarMOUNIR/kitties) — **public** since
  2026-12-26, so anyone can clone, browse and download releases.
- **Your access:** `koda41518` was invited as a collaborator with **write (push)** access on
  2026-12-23; that invitation expired before it was used, so it was **re-sent on 2026-12-30 19:10 UTC
  and accepted — write access is active** (confirmed in the repo's collaborator list, and issue #1 is
  assigned to you). You can push directly to `main`, create/delete branches, manage issues/PRs and
  publish releases. GitHub personal repositories don't allow granting admin to an outside
  collaborator; repo settings stay with Anwar. **Nothing about contributing is restricted**: no
  branch protection, no reviews, no CI gates.
- **Personal hub:** [`KODA_START_HERE.md`](KODA_START_HERE.md) — current state (v0.1.2), what changed
  since the first invite, Mac setup, first v0.1.2 real-Mac checklist, links.
- **`main` is unprotected.** No required reviews, no required status checks, no force-push
  restriction, no linear-history rule. Push directly to `main` for normal work. If you prefer a
  feature branch or a PR for a bigger change, that's welcome but entirely your call — nobody will
  block you on process.
- **Owner:** Anwar Mounir — GitHub **@AnwarMOUNIR**. Vague questions, priorities, credentials and
  legal/licensing decisions go to Anwar. Day-to-day technical decisions are yours to make and
  explain in the commit/issue.

## The loop

```bash
git pull --rebase origin main        # start from latest main (or `git pull` if you prefer merge)
# ... edit ...
python3 tools/dev.py test            # fast suites (~1-2 min) — also --full for world/props/lounges
# ... optional: python3 tools/dev.py run  /  python3 tools/dev.py build ...
git status                           # only intended files; never secrets or ignored archives
git add <files>
git commit -m "Short, clear description of what changed and why"
git push origin main                 # direct push is allowed
```

- **Commit often, in small coherent units.** A commit should build/run on its own when possible.
- **Commit messages:** a concise imperative subject (e.g. `Fix respawn toast on mid pads`, `Add
  honeycomb key contact sound`) and a body explaining *why* if it isn't obvious. Reference an issue
  if there is one. No special prefix/bot format required.
- **Fix-forward or revert freely.** `git revert <sha>` is always acceptable on `main`; you don't need
  permission to undo your own (or a broken) change. Avoid rewriting shared history (force-push) unless
  the team agrees — simply because it surprises others, not because it's blocked.
- **Branch/PR optional:** `git switch -c my-change`, push the branch, open a PR on GitHub if you'd
  like a review or a place to discuss. Merge it yourself when ready (squash/merge/rebase — any).
- **Before pushing:** `python3 tools/dev.py test`; use `--full` when touching the tower world,
  route/layout, props/tactile, cats/rig, lounges or save/economy; use `build` + run the exported exe
  when touching export presets/project settings. If a test is already broken before your change,
  say so in the commit and don't make it worse.
- **After pushing:** check GitHub Actions is not part of the required flow (there is no blocking CI);
  a quick `git log -1 --stat`/page refresh is enough. If something looks wrong in the push, push a
  fix commit.

## What we expect (and what we don't)

**Do**
- Keep the game **playable at all times** on `main`; a half-finished experiment can live on a branch
  or behind a non-default flag.
- Keep the product **clean**: no debug overlays, QA hooks, placeholders or test data in normal game
  views. QA flags are CLI-only (`-- --qa-…`).
- **Use the existing systems** (Catalog for content, Save helpers for persistence, Loc for strings,
  UIKit tokens/components for UI, the shared cat rig/CatBuilder for cats, PropFactory/TactileProp for
  props). If you need a new pattern, add it and document it.
- **Add or update a test** for behaviour changes; update tests, docs and comments together when a
  requirement actually changes. Explain any changed expectation in the commit body.
- **Keep both EN and FR strings** in sync for any new copy.
- **Respect provenance:** no old prototype files (`_legacy/`), no reference clips/boards
  (`inspirations/`, `redo-kit/`), no third-party assets without a clear license. See
  [`ASSET_PROVENANCE.md`](ASSET_PROVENANCE.md).
- **Keep secrets out of Git:** `.env`, tokens, certificates, signing keys, store credentials,
  `export_credentials.cfg`, `steam_appid.txt`. If you ever commit one by accident, tell Anwar
  immediately so it can be rotated and purged.
- **Don't commit generated/bulky local-only folders:** `dist/`, `builds/`, `.godot/`, `redo-state/`,
  `_legacy/`, `inspirations/`, `redo-kit/`, engine binaries. `.gitignore` covers them; `git status`
  should show only real source/doc changes.
- **Write things down:** a short note in the appropriate `docs/` file beats a long Slack/issue
  thread later.

**Don't**
- Weaken a test, audit or rubric just to make it pass. Fix the cause. If the requirement genuinely
  changed, update the test + docs and say so.
- Change the Godot version, physics engine (Jolt), renderer (Forward+), or add engine extensions/C#
  without discussing with Anwar first — the product is pinned to Godot 4.7.2 for reproducible
  Windows/macOS builds.
- Modify the preserved legacy cat body `assets/cats/kitten_body.glb`, the shared downy-fur rig
  (`assets/cats/kitten_recolored.glb`) or per-cat skins without reading
  [`ASSET_PROVENANCE.md`](ASSET_PROVENANCE.md) first; don't add extra per-cat bodies/tails (the one
  special case is Banana Cat's `banana_cat.glb` + `no_cosmetics` rule — keep it).
- Break PCK hygiene (loosening export exclude filters so tests/tools/references/archive leak into a
  build). Run `audit_pck.py` if you touch presets.
- Play games with ownership or pay-to-win stats — cosmetics are cosmetic and prices are fixed.
- Sit blocked in silence. Ask early; a 2-minute question beats a 2-hour dead end.

## Releases & versioning

- You can publish GitHub Releases (write access). Follow
  [`BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md) — for a Mac release, run
  `python3 tools/macos_package_native.py`; the website "Draft a new release" flow or `gh release
  create` both work.
- Attach only the public artifacts listed there. Never upload `dist/macos/KittenTower.zip` (unsigned
  staging), `dist/clean-install/`, archives, or credentials.
- Bump version strings consistently (`project.godot` `config/version`, `content/catalog.gd`,
  `export_presets.cfg`, release/audit scripts read it dynamically), run full tests + a real
  launch/smoke, and publish checksums generated from the final files. Tag format:
  `vMAJOR.MINOR.PATCH` (current: `v0.1.2`).
- **Be honest in release notes and docs:** note what was tested on which OS, known limitations,
  unsigned/notarization status, and anything you couldn't verify. The current
  [`RELEASE_NOTES.md`](../RELEASE_NOTES.md) + `BUILD_AND_RELEASE.md §7` are the model.

## Communication

- **GitHub Issues:** best for bugs, ideas, tasks and "I'm stuck". Include what you ran, expected vs
  actual, exact error/log snippet, OS + Godot version, and whether deleting `.godot/` changes it.
- **Onboarding / access:** [issue #1 — Welcome koda41518](https://github.com/AnwarMOUNIR/kitties/issues/1)
  is your onboarding thread (assigned to you); comment there with your first-day Mac test results (sw_vers, uname -m,
  what worked/failed). Start with [`KODA_START_HERE.md`](KODA_START_HERE.md).
- **Urgent/blocking:** ping **@AnwarMOUNIR** directly on GitHub (or whatever channel you already
  use with him). Don't wait on an issue if something prevents you from working.
- **Status:** short updates are appreciated — what you're on, what's blocked, what's next.
- **Review culture:** reviews are help, not gatekeeping. If you want a second pair of eyes on a PR,
  ask; if nobody's around, ship when tests and a real playthrough are green and leave a clear note.

## Mac-specific notes for our current developer

- You are the first **Mac-based** developer and the first real-Mac runtime tester. See
  [`KODA_START_HERE.md`](KODA_START_HERE.md) and the Mac checklist in
  [`ONBOARDING.md`](ONBOARDING.md#youre-on-macos--youre-also-our-first-real-mac-tester-).
- `tools/macos_package_native.py` is your native build/sign/DMG/pkg helper; it needs its first Mac
  run. It reads the current version dynamically (v0.1.2 now). If it needs a tweak, commit the fix
  (that's real contribution!).
- You can run and test the game on your machine directly — remember to report whether the published
  **v0.1.2** Mac artifacts launch. Owner still approves final Windows/gameplay feel.
- Windows-only tooling (NSIS installer, `package_release.ps1`, clean-install harness) is optional
  for you; ask before cutting a Windows installer from a Mac.

## License

By contributing you agree your contributions can be used, modified and distributed by the project
owner as part of Kitten Tower (see [`LICENSE.md`](../LICENSE.md)); you retain credit. Third-party
components follow their own licenses in [`THIRD_PARTY_NOTICES.txt`](../THIRD_PARTY_NOTICES.txt).

Thanks for helping — now go give the cat a nicer tower. 🐾
