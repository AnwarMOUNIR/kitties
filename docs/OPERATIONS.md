# Kitten Tower — Operations Runbook

Productization lane: co-op room backend, Windows/Linux packaging, installer,
Steam depot target, release audits and clean-install verification.

Owner: `productization` (task-2). Scope: `server/`, `game/coop/`,
`game/steam/steam_bridge.gd`, `tools/coop_*.py`, `tools/export_*.ps1`,
`tools/package_*.ps1`, `tools/audit_*.py`, `tools/clean_install*.ps1`,
`tools/installer.nsi`, `tests/coop_*.gd`, `export_presets.cfg`,
`docs/OPERATIONS.md`, `redo-state/coop/`, `dist/coop/`.
Owner-directed override (2026-12-16): at the lead's request the archive/audit
policy and wording were updated for the owner-approved legacy Meshy cat body +
skins (`redo-kit/skill/kitten-reels-redo/{scripts/redo_audit.py, SKILL.md,
references/*, templates/*}`) and the owner cat-asset checks in
`tools/audit_pck.py` / `tools/audit_release.py` / `tools/package_release.ps1`.

> **Honest status first.** This file distinguishes what actually ran from what
> is still pending. Do not read "PASS" in a log as covering a build it was not run
> against. Current snapshot: see §1 and §14; the live evidence index is
> `redo-state/coop/status.md`.

---

## 1. Status at a glance (2026-12-16)

> **Fourth-pass FINAL rebuild — 2026-12-17 08:17–08:29 UTC (current `dist\`):**
> after the continuous endless-climb streamed world (no level-finish waits,
> `tower_shaft.gd` perimeter ring), removal of the loading screen entirely
> (`ui/loading_screen.gd` + capture deleted), tactile-prop interaction rewrite,
> Scuba v9 clean rig and rebuilt tests, the tree was frozen again and the full
> pipeline re-ran. **Package PASS** (159.7 s): Windows PCK **55,914,176 B**
> (`bc4fb478…`), Steam PCK **55,914,208 B** (`7c2852b1…`), Linux server
> 73,519,416 B + PCK **55,940,304 B** (`c558308c…`); `KittenTower-1.0.0-windows.zip`
> **92,984,957 B** (`3318bb5d…`), `KittenTower-1.0.0-Setup.exe` **92,900,271 B**
> (`2520e7c6…`), `KittenTower-1.0.0-linux-server.zip` **83,356,830 B**
> (`6f1593de…`); `SHA256SUMS.txt` 19/19 independently verified (`e9a1c650…`).
> `RELEASE_AUDIT PASS` (0 violations / 0 warnings; PCK 667/667/675 entries;
> owner-cat ON, `legacy_match=true`). Updated `RELEASE_NOTES.md` 8,012 B
> (`4a7a5d5e…`, continuous loading-free climb text) and unchanged
> `THIRD_PARTY_NOTICES.txt` 8,118 B (`aa7ad49a…`) are token-clean and bundled
> hash-identically in `windows/`, `steam/`, ZIPs and installer; `icon.svg` is
> packed (`.svg: 1`); no `tools/installer-icon.ico` exists (NSIS default icon).
> **Real clean install PASS 49/49** (`dist\clean-install\20261217-082028\`):
> installed smoke exit 0 in 12.5 s, `QA_SMOKE PASS screens=home,cat-select,
> gameplay`, `qa_smoke.json` `mode:"chase"`, `ok:true`, `errors:[]`,
> `on_floor:true`, `section:0`, `exit_leak_free=true` (shutdown 0); real
> `profile.json` 959 B (`baac3cd9…`) + sentinel preserved across upgrade (1.7 s)
> and uninstall (0.8 s); portable smoke 10.0 s. Co-op rechecks 118/118, 27/27.
> A leftover root `pass3_smoke.gd` was added to the preset exclude filters so it
> cannot be packed. **Open item before final audit:** `redo-state/redo.json`
> `ui.screens` still has the stale `{"id":"loading","capture":"redo-state/
> evidence/ui/canon-loading.png"}` entry (capture deleted; `REQUIRED_UI` already
> updated) → read-only `redo_audit.py` exits 1 with only `[FAIL] screen loading
> - missing loading capture`; remove that entry and it returns 207/0/1. Log:
> `redo-state\coop\redo-audit-precheck-pass4.log`.
>
> The third/second-pass blocks below are retained as history; their artifact
> sizes/hashes are superseded by this fourth-pass run.

> **Third-pass FINAL rebuild — 2026-12-16 22:36–22:47 UTC (current `dist\`,
> supersedes both earlier passes):** after the quiet-HUD, no-loading/instant
> handoff, unified Boiler Cat, one-tail and clean-animatable-rig
> (`assets/cats/kitten_clean.glb` + Scuba) changes, the tree was frozen again
> and the full pipeline re-ran:
> - **Package PASS** (`168 s`): Windows PCK **55,846,424 B**, Steam PCK
>   **55,846,456 B**, Linux server 73,519,416 B + PCK **55,872,568 B**;
>   `KittenTower-1.0.0-windows.zip` **92,918,793 B** (`3a66d093…`),
>   `KittenTower-1.0.0-Setup.exe` **92,830,709 B** (`f3600f13…`, 47.9 s),
>   `KittenTower-1.0.0-linux-server.zip` **83,291,533 B** (`87d07374…`);
>   `SHA256SUMS.txt` 19/19 independently verified (`6e8dcfc7…`). Windows exe
>   `00f3b326…`, PCK `fd1a210e…`; Steam exe `60746d61…`, PCK `c33fbc5b…`;
>   Linux binary `d9f79ab8…`, PCK `ce98b61f…`. `RELEASE_AUDIT PASS` (0
>   violations, 0 warnings); PCK audits 667/667/675 entries, owner-cat ON,
>   `legacy_match=true`. Updated `RELEASE_NOTES.md` (6,609 B, `3d419cb5…`) +
>   `THIRD_PARTY_NOTICES.txt` (8,118 B, `aa7ad49a…`) token-clean and bundled
>   in `windows/`, `steam/`, ZIPs and installer.
> - **Real clean install PASS 49/49** (`dist\clean-install\20261216-223818\`):
>   installed smoke exit 0 in **16.7 s**, `QA_SMOKE PASS
>   screens=home,cat-select,gameplay`, `qa_smoke.json` `mode:"chase"`,
>   `ok:true`, `errors:[]`, `on_floor:true`, `section:0`, Jolt + Forward+,
>   viewport 1920×1080, `exit_leak_free=true` (0 shutdown diagnostics); real
>   `profile.json` 959 B (`5960e2d3…`) + sentinel preserved across
>   upgrade/uninstall; portable smoke 16.0 s; `/TEST` left the pre-existing real
>   profile keys/Start Menu unchanged.
> - Co-op rechecks: `COOP_TEST 118/118`, `COOP_ROOMS_UI_TEST 27/27`. Read-only
>   `redo_audit.py`: **exit 0, 207 passed, 0 failed, 1 warning** (Steam
>   external-blocked), log `redo-state\coop\redo-audit-precheck-pass3.log`.
>   **Audit-tooling note:** `kitten_clean_Image_*` (identical copies of the
>   approved body's embedded textures) and `kitten_clean.glb` are accepted by
>   the owner-override allowlist in `redo_audit.py` as the same approved
>   cat-body reuse; `kitten_body.glb` stays hash-identical (`9fa229fb…`).
>
> The second-pass blockquote and table rows below are retained as history;
> all artifact sizes/hashes in them are superseded by this third-pass run.

> **Second-pass FINAL rebuild — 2026-12-16 20:50–20:54 UTC (current `dist\`):**
> after the single-endless-lava-mode / third-person-controls / safe-pad-
> checkpoint / layout / prop-reaction / cat-cast / lounges changes, the lead
> froze the tree again and productization re-ran the full pipeline. Current
> artifacts supersede the 18:14 UTC first-pass numbers in the table below:
> - **`tools\package_release.ps1`** → all 3 presets export PASS (Windows PCK
>   **40,048,688 B**, Steam PCK **40,048,720 B**, Linux server 73,519,416 B +
>   PCK **40,074,816 B**); `KittenTower-1.0.0-windows.zip` **77,249,643 B**
>   (`87a90c42…`); `KittenTower-1.0.0-Setup.exe` **77,173,068 B**
>   (`057daa3e…`, 33.4 s); `KittenTower-1.0.0-linux-server.zip` **67,623,587 B**
>   (`0cbbfaf3…`); `SHA256SUMS.txt` 19 entries, independently re-verified
>   19/19; `BUILD_INFO.json` + `STEAM_BLOCKER.md`. Windows exe `00f3b326…`,
>   Windows PCK `90aa847a…`; Steam exe `60746d61…`, Steam PCK `9c19ba49…`;
>   Linux binary `d9f79ab8…`, PCK `08b0ff64…`. `RELEASE_AUDIT PASS`
>   (0 violations, 0 warnings; PCK audits 657/657/665 entries; owner-cat
>   requirements ON, `legacy_match=true`); package step 116.1 s.
> - **`tools\clean_install.ps1`** (real build, hidden desktop, no `-BootOnly`):
>   **`CLEAN_INSTALL PASS checks=49/49 qa_smoke_verified=true
>   full_gate_verified=true`** — work root `dist\clean-install\20261216-205154\`.
>   Installed smoke exit 0 in **8.7 s**, `QA_SMOKE PASS
>   screens=home,cat-select,gameplay`; `qa_smoke.json` now reports
>   **`mode:"chase"`** (single endless product mode), `ok:true`, `errors:[]`,
>   Jolt + Forward+, viewport 1920×1080, `section:0`, `on_floor:true`,
>   `cat_pos [-3.0,0.56,2.61]`, `exit_leak_free=true`; real `profile.json`
>   (959 B, SHA-256 `e4314642…`) + sentinel preserved across upgrade/uninstall;
>   portable ZIP smoke exit 0 in 8.2 s. (The real-profile snapshot at run
>   start already had HKCU uninstall/app keys + Start Menu from an earlier real
>   install; `/TEST` left them unchanged before/after.)
> - Co-op rechecks on frozen source: `COOP_TEST 118/118` (7.4 s),
>   `COOP_ROOMS_UI_TEST 27/27` (4.3 s); standalone PCK audits refreshed
>   (`pck-audit-*.log/.json`). Read-only `redo_audit.py` pre-check: **exit 0,
>   207 passed, 0 failed, 1 warning** (Steam external-blocked), log
>   `redo-state\coop\redo-audit-precheck-pass2.log` (lead finalizes
>   `audit-final.log`/`audit.json`).
> - `RELEASE_NOTES.md` (5,447 B) + `THIRD_PARTY_NOTICES.txt` (7,956 B) are
>   token-clean and hash-identical to the copies bundled in `dist\windows\`,
>   `dist\steam\`, both ZIPs and the installer.

| Area | State | Evidence / notes |
|---|---|---|
| Co-op room layer (1–4 seats, codes, host migration, reconnect, isolation, shared state, piano/prop claims, offline fallback, rate limits) | **Implemented + tested PASS** | `COOP_TEST PASS checks=118/118` at project root (`redo-state/coop/coop_room_test.log`, `coop_room_test_result.json`, `server-hub.log`, `server-shard.log`, `server-entry.log`). 4 real clients vs real server processes over loopback. Protocol: `server/COOP_PROTOCOL.md`. |
| Client adapter for the game (`game/coop/coop_client.gd`) | **Implemented, exported in client PCK, loopback-tested** | Ships in client presets inside `game/coop/`. Snapshots delivered to the game include client-side `"you": <local player_id>` for the Rooms UI "(You)" label; server payload unchanged. |
| Rooms screen ↔ real hub (`ui/rooms_screen.gd`, owned by lead/UI) | **PASS 27/27** | `python tools\coop_rooms_ui_test.py` (headless, real hub on 127.0.0.1:28700): create, join by second real client, redraw of code/host/(You)/loopback chip, leave + join via code field, host migration marker, unknown-code error chip, offline fallback (`OFFLINE` + offline chip), clean/masked server log. Logs: `coop_rooms_ui_test.log`, `coop_rooms_ui_test_result.json`, `coop_rooms_ui_runner.log/.json`, `server-rooms-ui.log`. |
| Source `--qa-smoke` preflight | **PASS** (teardown diagnostic since resolved in final build) | `hidden_run.ps1` + isolated `APPDATA`/`LOCALAPPDATA`: exit 0, `QA_SMOKE PASS screens=home,cat-select,gameplay on_floor=true section=0 build=1.0.0`; `user://qa_smoke.json` `ok:true`, `errors:[]`, Jolt/Forward+, 1920×1080 viewport. Earlier source stderr showed a benign exit-time ambience OGG teardown diagnostic (`theme-toy-cupboard.ogg`); the final 18:15 clean-install smoke has **zero shutdown diagnostics** (`exit_leak_free=true`). Logs: `qa-smoke-preflight.log/.err`, `qa-smoke-preflight-verbose.*`. |
| **FINAL release export (`dist\`)**, all 3 presets incl. cat body + skins | **PASS (2026-12-16 18:14 UTC)** | `tools/package_release.ps1` (defaults `-OutputRoot dist -LogDir redo-state\coop`, owner-cat requirements ON): Windows Portable 42,757,292 B PCK; Steam Windows 42,757,324 B PCK; Linux Server 73,519,416 B binary + 42,783,436 B PCK. Logs: `redo-state/coop/export-*.log`, `export_summary.json`. |
| **FINAL** portable ZIP + Linux server ZIP + NSIS installer + SHA-256 manifest | **PASS** | `dist\`: `KittenTower-1.0.0-windows.zip` 79,970,102 B, `KittenTower-1.0.0-linux-server.zip` 70,343,941 B, `KittenTower-1.0.0-Setup.exe` 79,900,169 B, `SHA256SUMS.txt` (19 entries, independently re-verified 19/19), `BUILD_INFO.json` (`owner_override`, notes/notices bundled), `STEAM_BLOCKER.md`; `RELEASE_NOTES.md` + `THIRD_PARTY_NOTICES.txt` (updated with owner-approved cat body) bundled in `windows/`, `steam/`, ZIPs and installer. `redo-state/coop/release_summary.json`. |
| PCK inventory / exclusion / reference-leak audit (final) | **PASS** | `PCK_AUDIT PASS` for Windows (655 entries), Steam (655), Linux server (663); `RELEASE_AUDIT PASS` (0 violations, 0 warnings); `reference_index`: 1,815 reference files / 303,800,612 B hashed, 0 bleed hits; client PCK root only `project.binary`, no `server/*`, contains body `.import` + `.godot/imported/kitten_body.glb-…scn` + 13 skin `.import`/`.ctex`; server PCK has `server/` (7 entries). Logs: `redo-state/coop/pck-audit-*.log/.json`, `release-audit.log/.json`. |
| Owner override (2026-12-16): legacy Meshy cat body + 2D skins | **Shipped in final release + audited PASS** | `assets/cats/kitten_body.glb` (SHA-256 `9fa229fb…`, identical to legacy source), extracted `assets/cats/kitten_body_Image_*` maps and 13 skins under `assets/skins/` in client PCKs; `_legacy/` absent; `release-audit.json` `owner_override`: `legacy_match=true`. `redo_audit.py` archive override logic verified with temp state (valid PASS; bad scope/no override/wrong hash/planted legacy copy all FAIL). `redo-state/redo.json` was still being written by the lead at clean-install time; see §4.1 for the required `archive` block. |
| **Clean-install verification (`tools/clean_install.ps1`)** | **PASS — REAL 1.0.0 build, 49/49 checks** | `CLEAN_INSTALL PASS checks=49/49 qa_smoke_verified=true full_gate_verified=true installer_tested=True portable_tested=True` (2026-12-16 18:15 UTC, hidden desktop via `hidden_run.ps1`, no `-BootOnly`). Installed `/TEST` build: exit 0, hashes match release, no registry/Start-Menu writes; offscreen `--qa-smoke` exit 0 in 13.1 s: `QA_SMOKE PASS screens=home,cat-select,gameplay`, `ok:true`, `errors:[]`, Jolt/Forward+, viewport 1920×1080, `exit_leak_free=true`; real `user://profile.json` (959 B) + sentinel preserved across upgrade and uninstall; owned files removed on uninstall, unrelated file kept; portable ZIP extraction + smoke (8.1 s) PASS; real profile registry/Start-Menu unchanged. Logs: `redo-state/coop/clean_install.log`, `clean_install_result.json`; work root `dist\clean-install\20261216-181540\`. (Mock harness validation logs remain in `redo-state/coop/mock-dryrun/`.) |
| Steam | **EXTERNAL BLOCKED (owner-only inputs)** | Config-gated depot staging + fail-closed stub `game/steam/steam_bridge.gd`; no AppID/DepotID/SDK/credentials in repo; no `steam_appid.txt` or depot VDF generated without them; `dist\coop\stage\STEAM_BLOCKER.md`, `redo-state/coop/steam_status.json`. |
| Linux x64 headless server | **Exported + PCK audited + entry scene tested on Windows; Linux binary NOT executed on a Linux host** | No WSL/Linux environment on this Windows machine. `server/server_entry.tscn` (root `CoopNet`) is booted as main scene in the loopback test's Phase 4 (`entry:` checks); the exported binary's `coop_server` feature hook in `core/app.gd` cannot be executed here. |
| Final release run to `dist\windows`, `dist\steam`, `dist\linux-server`, `dist\*.zip`, `dist\*Setup.exe` | **DONE — PASS** | See rows above; artifacts under `dist\`; evidence under `redo-state\coop\`. Remaining on lead: fill `redo-state/redo.json` release/archive paths + run final `redo_audit.py` (was still missing at 18:16 UTC), attach evidence to G7/G8, and record the `cosmetic_smoke` non-rerun caveat (§13). |
| Code signing / SmartScreen / public co-op hosting / store assets | **Owner-only / out of scope** | No certificate; no production server deployment; Steam metadata owner-held. |

---

## 2. Prerequisites and safety rules

- **OS/tooling:** Windows 10/11 x64, Windows PowerShell 5.1 (`powershell.exe`),
  Python 3.14 (`python`), Godot 4.7.2 console binary at project root
  (`Godot_v4.7.2-stable_win64_console.exe`), NSIS 3.13 cached at
  `_legacy/pre-redo-20261216-1415/tools/cache/nsis/nsis-3.13/makensis.exe`
  (build tool only — never shipped; `package_release.ps1` auto-discovers it or
  accepts `-NsisDir`).
- **Export templates:** `%APPDATA%\Godot\export_templates\4.7.2.stable\`
  (`windows_release_x86_64.exe`, `linux_release.x86_64` etc.). The export
  script fails fast if a required template is missing.
- **Never open a visible game window.** Any GUI run of the game or exported exe
  (QA smoke, clean-install launch, captures) **must** go through
  `tools/hidden_run.ps1`, which creates a separate hidden Windows desktop.
  Headless commands (`--headless …`) are safe to run directly.
  `tools/clean_install.ps1` enforces this (it fails if `hidden_run.ps1` is
  missing; no visible-launch fallback exists).
- **Do not** use the real user profile or real registry shortcuts for tests.
  `clean_install.ps1` always runs NSIS with `/TEST` and points the child exe's
  `APPDATA`/`LOCALAPPDATA` at a fresh fake profile under the work folder.
- **Ports used by the loopback test only:** 28731 (hub), 28759 (shard
  `A1B2C3`), 28742 (entry scene), 28797/28798 (unreachable-service probes).
  Default staging server port is 28700. Shard ports are
  `28700 + (code % 1000)` in `28700..29699`.
- **Secrets:** `.env` and `export_credentials.cfg` sit in `.gitignore` and are
  excluded from every preset/package/audit. Never commit credentials; never
  ship `steam_appid.txt` without the real owner AppID.
- **Build machine paths:** no `C:\Users\Anwar` path may appear in shipped PCK
  bytes or package text (audit rule). Keep internal paths out of runtime JSON
  (e.g. `audio/audio_manifest.json`); put them in `redo-state/` reports instead.

---

## 3. Co-op room service

### 3.1 What ships

| Piece | Path | Included in |
|---|---|---|
| Shared constants + pure validation | `game/coop/coop_protocol.gd` | client + server |
| Client adapter | `game/coop/coop_client.gd` | client + server |
| Authority rules | `server/coop_authority.gd` | Linux server only |
| Server node / RPC / ENet bind / ticker | `server/coop_server.gd` | Linux server only |
| Dev + staging launcher | `server/run_coop_server.gd` | source only |
| Exported server entry scene (root node `CoopNet`) | `server/server_entry.tscn` | Linux server only |
| Protocol document | `server/COOP_PROTOCOL.md` | docs (not in PCK) |
| Loopback test | `tests/coop_room_test.gd` | source only |
| Wrapper / evidence check | `tools/coop_test.py` | source only |
| Rooms-screen integration test (headless, real hub) | `tests/coop_rooms_ui_test.gd` + `tools/coop_rooms_ui_test.py` | source only |

Client presets (`Windows Portable`, `Steam Windows`) exclude `server/*` and
include `game/coop/*`; the `Linux Server` preset sets
`custom_features="coop_server"` and includes `server/*`, `game/coop/*` and the
boot path. `core/app.gd` starts the server instead of the UI when
`OS.has_feature("coop_server")` is true
(`get_tree().change_scene_to_file.call_deferred("res://server/server_entry.tscn")`).

### 3.2 Run the server

Dev/staging (editor binary, headless):

```powershell
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://server/run_coop_server.gd -- --port 28700
```

Loopback shard staging (one forced-code room on `28700 + code%1000`, bind
`127.0.0.1` only):

```powershell
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://server/run_coop_server.gd -- --room-code A1B2C3
```

Exported Linux build (see §10):

```bash
chmod +x KittenTowerServer.x86_64
./KittenTowerServer.x86_64 --headless -- --port 28700 --bind 0.0.0.0 --ready-file /tmp/coop.ready.json
```

Readiness: stdout/log line `COOP_SERVER_READY port=<p> bind=<ip> mode=<hub|shard> protocol=1`;
with `--ready-file <path>` a JSON file is written atomically once listening.
Binding failure prints `COOP_SERVER_ERROR ...` and exits 2. Server options and
the full message/state/claim semantics are in `server/COOP_PROTOCOL.md` §10.

Operational notes:
- Rooms, seats, claims and reconnect state are **in-memory**. Restarting the
  server drops all rooms; clients detect the disconnect and auto-reconnect /
  fall back offline (adapter states `reconnecting`, then `offline` when
  fallback is enabled).
- Default bind is `127.0.0.1`. Public exposure (`--bind 0.0.0.0`), firewalls,
  a production hostname and TLS/account identity are **owner-only deployment
  decisions**; nothing in this repo hardcodes a public endpoint.
- Server logs mask full room codes (`****AB`) and never print resume tokens.
  `--log-requests` adds peer/kind request lines; `--quiet` suppresses routine
  lines.

### 3.3 Wire the client adapter in the game

```gdscript
const CoopClient := preload("res://game/coop/coop_client.gd")
# Once, from the shell/root: node MUST be named "CoopNet" and be a direct child of /root.
var coop = CoopClient.install(get_tree(), display_name, cat_id, cosmetic_id)
coop.enable_offline_fallback = true   # clear offline solo fallback if service unreachable
coop.connect_and_create("127.0.0.1", 28700)           # or connect_and_join(host, port, code)
# Loopback staging shard: coop.connect_loopback(code); coop.create_room(code) / coop.join_room(code)
```

Signals and methods are listed in `server/COOP_PROTOCOL.md` §9. Room-screen
flow: wait for `room_joined` -> render `room_updated` snapshots -> `claim(prop)`
/ `claim_result` for piano/prop contention -> `report_progress(...)` for shared
climb state -> `leave_room()` / `close_room()` (host) -> `room_left`; show
`offline_started` as an explicit "playing offline — co-op server unavailable"
notice (the offline room has `room.offline == true`, `code == "OFFLINE"`).
`server_error(code, request)` carries `invalid_code`, `room_not_found`,
`room_full`, `service_unavailable`, etc.

### 3.4 Test and evidence

```powershell
python tools\coop_test.py
# or directly:
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/coop_room_test.gd -- --log-dir="C:\Users\Anwar\Documents\kitties\redo-state\coop"
```

`tools/coop_test.py` runs the real Godot test, captures its output to
`redo-state/coop/coop_test_runner.log`, and independently verifies: exit 0,
`COOP_TEST PASS`, result JSON `pass:true` with `checks_passed == checks_total`,
all server logs present and clean (`COOP_SERVER_READY`, no `SCRIPT ERROR`/
`ERROR:`), and no recorded failures. Last run: **118/118 checks, 7.5 s**
(`COOP_TEST_RUNNER PASS checks=6/6`, finished 2026-12-16 16:14 UTC;
`coop_room_test_result.json`).

What the test covers (all through real server child processes over loopback):
1. **Offline fallback / unavailable:** unreachable service → local solo room
   (`offline:true`, `OFFLINE`), local progress/claim validation and TTL expiry;
   with fallback disabled → `unavailable` + `service_unavailable`, no offline
   session.
2. **Hub mode (one server, two rooms):** create with six-hex code; join up to 4
   seats; invalid (`ZZZZZZ`, `ABC`, `12345G`), unknown and full-room rejection;
   non-member progress/claim/release/sync/close denial; shared state broadcast
   to all 4 clients (section/checkpoint/coins/treats) plus validation
   (section/checkpoint jump, coin delta cap, negative delta, duplicate treat,
   malformed treat, stale no-op); exclusive piano claims (grant, conflict,
   independent `piano:key-c4`, renew, release, not-holder denial, TTL expiry and
   re-claim, malformed prop); two-room isolation (no cross broadcasts, separate
   state/claims/revision, same prop claimable in each room, member of A cannot
   join B); explicit seat reconnect (`disconnect_service(true)` →
   `resume_session()`, same `player_id`, claims released on drop, state kept,
   live updates resume); automatic reconnect after a transport drop; host
   migration on leave **and** on disconnect (with dropped seat kept in grace);
   host-only close; closed code no longer joins; request-flood rate limiting;
   server log masking and cleanliness.
3. **Loopback shard mode:** `port_for_code("A1B2C3") == 28759`; server started
   with `--room-code A1B2C3` binds the derived loopback port; second client
   joins by code; shared state + piano contention; a different six-hex code is
   rejected; host close; log clean and full shard code never logged.
4. **Exported server entry scene:** `res://server/server_entry.tscn` booted as
   the main scene (`--path . res://server/server_entry.tscn`, root node
   `CoopNet`) — creates/joins/state/contention/close over that entry, log clean.

Known limits: Linux binary not run on Linux (§10); public-internet latency/NAT,
TLS/encryption and account identity are out of scope for this staging layer
(see `server/COOP_PROTOCOL.md` §8); the Rooms screen integration is verified
headless against a live hub (§3.5) but full-shell click-through/controller
navigation belongs to the UI/QA lane.

### 3.5 Rooms-screen integration test (real `ui/rooms_screen.gd` vs real hub)

```powershell
python tools\coop_rooms_ui_test.py
```

The test script runs as a main scene (not `--script`) so project autoloads
(`Loc`, `Save`, `Catalog`, `Settings`, `AudioDir`) exist exactly as in the game;
`tools\coop_rooms_ui_test.py` generates the tiny harness scene under
`dist\coop\harness\rooms_ui_test.tscn` (build artifact, never shipped) and
verifies the output independently. Run it with `APPDATA`/`LOCALAPPDATA` pointed
at a scratch profile if you do not want it to touch your dev `user://` data (it
only instantiates the Rooms screen + a stub app, not the full game shell).

Last result (headless, real hub server on 127.0.0.1:28700):
**`COOP_ROOMS_UI_TEST PASS checks=27/27 duration_s=4.6`** and
**`COOP_ROOMS_UI_RUNNER PASS checks=6/6`**. Logs: `coop_rooms_ui_test.log`,
`coop_rooms_ui_test_result.json`, `coop_rooms_ui_runner.log/.json`,
`server-rooms-ui.log` (+ `.ready.json`).

Covered: RoomsScreen instantiates headless with a stub app; `_create_room()`
creates a real hub room (code, host card "Host"/"(You)", loopback chip drawn);
a second real client joins by code (separate api) and the open screen redraws
with 2 players; `_leave_room()` then entering the code in `code_input` and
calling `_join_room()` re-enters the room, host migrates to the earlier-connected
seat and the UI redraws "Host"/"(You)" correctly; joining unknown six-hex code
`FEDCBA` shows a visible error chip and stays out of the room; with the hub
stopped, `_create_room()` falls back to the offline solo room (`OFFLINE` code,
offline chip, "(You)"/"Host"); hub log clean and full room code never logged.

UI/API note: `ui/rooms_screen.gd` reads `room["you"]` for the "(You)" badge;
`coop_client.gd` injects `"you": <local player_id>` client-side into snapshots
and offline rooms (server snapshots stay identical for every member). No other
UI/API mismatches were found; optional hardening for the UI owner: it may use
`client.get_player_id()` directly, and `_on_error` maps `invalid_code` /
`room_not_found` / `room_full` (server codes) as well as legacy `bad_code`.

---

## 4. Export presets and exclusion policy

`export_presets.cfg` (root, UTF-8 **without BOM** — a BOM makes Godot 4.7.2
silently ignore every preset):

| Preset | Platform | Export path | Purpose | Features |
|---|---|---|---|---|
| `Windows Portable` | Windows Desktop x64 | `dist/windows/KittenTower.exe` (+ `.pck` beside it) | Standalone portable build / ZIP / installer payload | — |
| `Steam Windows` | Windows Desktop x64 | `dist/steam/KittenTower.exe` (+ `.pck`) | Steam depot target folder | `steam_target` |
| `Linux Server` | Linux x64 | `dist/linux-server/KittenTowerServer.x86_64` (+ `.pck`) | Headless authoritative co-op server | `coop_server` |

Other export settings: `script_export_mode=2` (compiled `.gdc`), separate PCK
(`embed_pck=false`, so the PCK can be audited independently), Forward+ project
settings, `debug/export_console_wrapper=0`, no signing
(`codesign/enable=false`), `application/modify_resources=true` with product
name/version metadata (1.0.0.0), Linux texture format `s3tc_bptc=true` (Godot
requires at least one selected even for a server).

**Excluded from all presets:** `.git/*`, `.claude/*`, `.agents/*`,
`inspirations/*`, `redo-kit/*`, `_legacy/*`, `redo-state/*`, `assets_src/*`,
`tests/*`, `tools/*`, `docs/*`, `dist/*`, `builds/*`, `test-results/*`,
`userdata/*`, `logs/*`, `tmp/*`, `*.md`, `*.nsi`, `*.ps1`, `*.py`, `*.log`,
`*.tmp`, `*.blend`, `*.ptex`, `*.mp4`, `*.mov`, `*.webm`, `*.mkv`, `*.avi`,
`*.wmv`, `*.pem`, `*.key`, `*.p12`, `*.pfx`, `*.env`, `export_credentials.cfg`,
`.env`, `steam_appid.txt`, `secrets.json`, `credentials.json`,
`REDO_PROMPT.txt`, `THIRD_PARTY_NOTICES.txt`, `golden-*`, `capture-*`, `*.pyc`,
`__pycache__/*`.

**Client presets additionally exclude `server/*`** (no authoritative server
code, test issuers or protocol authority in the client). The client still
contains `game/coop/coop_protocol.gd`, `game/coop/coop_client.gd` and the
compiled `core/app.gdc` feature-gated server-scene string (the `coop_server`
feature tag never exists in client exports). The Linux Server preset includes
`server/*`, `game/coop/*`, boot/app/autoloads and runtime assets so `core/app.gd`
can load and switch to the server entry.

Runtime top-level entries in a clean client PCK: only `project.binary`; runtime
dirs `assets/`, `audio/`, `content/`, `core/`, `game/`, `ui/`, `.godot/`.
Root captures (`golden-*`, `capture-*`), `.env` and logs are excluded — keep
stray capture artifacts named `golden-*`/`capture-*` or under `redo-state/`;
otherwise the PCK audit will flag unexpected root entries/bytes.

### 4.1 Owner-directed legacy cat body override (2026-12-16)

Owner instruction: use the preserved pre-redo Meshy cat as the shared 3D cat
body and vary cats by 2D skin textures. The lead copied
`_legacy/pre-redo-20261216-1415/assets/kitten.glb` unchanged to
`assets/cats/kitten_body.glb` (8,415,480 B; SHA-256
`9fa229fbf5f8ae4ffe101a1418cef40b72c3aa19b8f9431630c3bc25d45c927b`). Godot's
glTF importer extracts the body's embedded maps beside it as
`assets/cats/kitten_body_Image_{0,1,2}.jpg` (byte-identical to the legacy loose
`kitten_Image_*.jpg`); per-cat 2D skins live under `assets/skins/<cat-id>.png`
(13 skins including companion). `game/cats/kitten_body.gd` swaps the base-colour
map per cat and keeps the body/rig/animations; Boiler Cat remains original.

**Packaging/export behaviour**
- These files live under `assets/` and are **included** in all presets (nothing
  in the exclusion list matches them): `assets/cats/kitten_body.glb` (+
  `.import`), `assets/cats/kitten_body_Image_*.jpg`, `assets/skins/*.png`.
- `_legacy/*` stays **excluded** from every preset. The PCK contains only the
  imported artefacts: `assets/cats/kitten_body.glb.import`,
  `.godot/imported/kitten_body.glb-<md5>.scn`,
  `.godot/imported/kitten_body_Image_*.ctex`, `assets/skins/<id>.png.import`,
  `.godot/imported/<id>.png-<md5>.ctex` — never the `_legacy/` folder, the legacy
  source path or any other legacy file.
- `audit_pck.py --require-owner-cat-assets --require-owner-skins` (default ON
  in `audit_release.py` and `package_release.ps1`) fails a client PCK that lacks
  the body import + imported scene or the skin `.import` + `.ctex` payloads.
  Interim builds may pass `--no-require-owner-cat-assets` /
  `--no-require-owner-skins` (or `package_release.ps1 -NoOwnerCatRequirement`);
  the final release must not.
- `audit_release.py` records an `owner_override` block in `release-audit.json`
  (body/legacy SHA-256 match `legacy_match=true`, required flags, scope).
- Do **not** put repo-internal paths (`_legacy/`, `redo-state/`, `assets_src/`,
  `redo_audit.py`, local user paths) into shipped text files such as
  `BUILD_INFO.json`, `RELEASE_NOTES.md` or `THIRD_PARTY_NOTICES.txt`: the
  loose-file token scan flags them. `BUILD_INFO.json` carries a clean
  `owner_override` note; full paths stay in `redo-state/` (`release-audit.json`,
  `release_summary.json`).

**`redo-state/redo.json` archive block (audit contract):**

```json
"archive": {
  "path": "_legacy/pre-redo-20261216-1415",
  "manifest": "_legacy/pre-redo-20261216-1415/ARCHIVE_MANIFEST.md",
  "reference_preserved": true,
  "runtime_imported_from_legacy": true,
  "owner_override": {
    "approved_by": "owner",
    "recorded_at": "2026-12-16",
    "reason": "Owner directed reuse of the preserved pre-redo Meshy cat as the shared 3D cat body, varied per cat by 2D skin textures; all other legacy runtime assets stay excluded.",
    "scope": ["assets/cats/kitten_body.glb", "assets/cats/kitten_body_Image_*", "assets/skins/"],
    "legacy_sources": ["_legacy/pre-redo-20261216-1415/assets/kitten.glb"],
    "evidence": ["redo-state/NOTES.md"]
  },
  "audit": "redo-state/archive-audit.md"
}
```

**What `redo_audit.py` accepts for `runtime_imported_from_legacy=true`** (the
check is not weakened; it becomes an explicit, evidence-gated scoped exception):
1. `owner_override` (alias `legacy_import_exception`) object with:
   `approved_by` (string naming the owner — must contain "owner"), `reason`
   (≥10 chars), `scope` (non-empty list, every entry limited to
   `assets/cats/kitten_body.glb`, `assets/cats/kitten_body_Image_*` / individual
   files under that prefix, `assets/skins/` or `assets/skins/*`; must cover the
   body **and** skins), `legacy_sources` (non-empty list of existing files
   inside `archive.path`; the shipped body SHA-256 must match one of them), and
   optional `evidence` (paths that must exist).
2. `assets/cats/kitten_body.glb` exists and matches a declared legacy source
   by SHA-256 (unchanged copy).
3. `assets/skins/` contains ≥1 non-sidecar file (the per-cat skins).
4. A SHA-256 scan of legacy runtime dirs (`assets`, `audio`, `content`, `core`,
   `course`, `game`, `movement`, `persistence`, `server`, `ui`) against runtime
   dirs (`assets`, `audio`, `content`, `core`, `game`, `server`, `ui`) finds no
   copied legacy file outside the approved body / embedded body textures /
   skins scope. (`assets/cats/kitten_body_Image_*` is treated as part of the
   body; skins may be original or derived.)

`runtime_imported_from_legacy=false` still takes the original "fresh runtime"
path. Any other value, a missing/partial override, a scope outside the cat
body+skins, a hash mismatch, empty skins, or any other copied legacy file fails
the archive section with a specific message. Old props, rooms, course, UI,
scripts and saves are **not** covered by the override. `redo_audit.py` now needs
`assets/skins/` to be populated and `redo-state/NOTES.md` (or whichever evidence
path you list) to exist before the archive section passes.

---

## 5. Build, package and audit commands

Run from the project root in Windows PowerShell (`powershell.exe`). All scripts
are PowerShell 5.1 compatible and write UTF-8-no-BOM logs.

### 5.1 Staged trial (does not touch `dist\windows`, `dist\steam`, `dist\linux-server`)

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\export_release.ps1 -OutputRoot 'dist\coop\stage' -LogDir 'redo-state\coop'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\package_release.ps1 -SkipExport -OutputRoot 'dist\coop\stage' -LogDir 'redo-state\coop'
```

### 5.2 Final release pipeline

```powershell
# 1) export + package + audit in one pass (defaults: -OutputRoot dist -LogDir redo-state/coop)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\package_release.ps1

# 1b) or step by step:
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\export_release.ps1
python tools\audit_pck.py --root . --profile client --pck "dist\windows\KittenTower.pck" --json-out redo-state\coop\pck-audit-windows.json --log redo-state\coop\pck-audit-windows.log
python tools\audit_pck.py --root . --profile client --pck "dist\steam\KittenTower.pck" --json-out redo-state\coop\pck-audit-steam.json --log redo-state\coop\pck-audit-steam.log
python tools\audit_pck.py --root . --profile server --pck "dist\linux-server\KittenTowerServer.pck" --json-out redo-state\coop\pck-audit-server.json --log redo-state\coop\pck-audit-server.log

# 2) clean-install verification (AFTER real UI + --qa-smoke are in the build)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\clean_install.ps1
```

`tools/package_release.ps1` parameters: `-OutputRoot dist`, `-LogDir redo-state/coop`,
`-Version 1.0.0`, `-SkipExport`, `-SkipInstaller`, `-SkipServer`, `-SkipAudit`,
`-NsisDir <dir>`, `-SteamAppId <id>`, `-SteamDepotId <id>`, `-Godot <path>`.
`tools/export_release.ps1` parameters: `-OutputRoot`, `-LogDir`, `-Presets`
(default all three), `-SkipServer`, `-Godot`.

`export_release.ps1` preflights: engine exists, `project.godot` exists and its
`run/main_scene` file exists on disk (so it refuses to export a non-bootable
tree), presets defined, `export_presets.cfg` has no BOM, templates installed;
then runs `--headless --path <root> --export-release "<preset>" "<explicit
output path>"`, captures ANSI-stripped output to `export-<Preset>.log`, fails on
non-zero exit or any `ERROR:`/`SCRIPT ERROR:` line, and verifies the exe + PCK
exist and are non-empty. Summary: `redo-state/coop/export_summary.json`.

`package_release.ps1` builds, in order:
1. exports (unless `-SkipExport`);
2. `BUILD_INFO.json` (+ copies `RELEASE_NOTES.md` / `THIRD_PARTY_NOTICES.txt`
   from the repo root into `windows/` and `steam/` when present; `windows/` also
   receives `BUILD_INFO.json`, `linux-server/` receives `BUILD_INFO.json`);
3. `KittenTower-<ver>-windows.zip` (contents of `windows/`, root-level files);
4. `linux-server/SERVER_README.txt` + `KittenTower-<ver>-linux-server.zip`;
5. NSIS installer `KittenTower-<ver>-Setup.exe` via `tools/installer.nsi` and
   cached NSIS 3.13 (compile log `redo-state/coop/installer-compile.log`);
6. Steam depot folder `steam/` + config gate (§9);
7. `SHA256SUMS.txt` over `BUILD_INFO.json`, `STEAM_BLOCKER.md` (when present),
   the ZIPs, installer and every file under `windows/`, `steam/`,
   `linux-server/` (relative forward-slash paths, lowercase SHA-256);
8. `tools/audit_release.py` → `redo-state/coop/release-audit.log` + `.json`;
   fails the pipeline if the audit fails;
9. `redo-state/coop/release_summary.json`.

Staged trial output (2026-12-16): `dist\coop\stage\` — Windows exe 109,176,832 B
+ PCK 11,296,904 B; Steam exe + PCK 11,296,936 B; Linux server binary
73,519,416 B + PCK 11,323,032 B; portable ZIP 48,639,657 B; Linux ZIP
39,019,035 B; installer 48,587,971 B (compile 28.4 s); `SHA256SUMS.txt` 15
entries verified; `RELEASE_AUDIT PASS` (PCK audits PASS, 0 violations); Steam
`configured=false` with blocker note; full package step 62.6 s. Logs:
`redo-state/coop/`.

### 5.3 PCK content, exclusion, reference-leak and release audits

`tools/audit_pck.py` parses Godot PCK files directly (PCK v4 layout: directory
at end, offsets relative to `file_base` when flag 2; v2/v3 fallback) and checks
the **actual packed bytes**, not the source tree:

- forbidden prefixes: `inspirations/`, `redo-kit/`, `_legacy/`, `redo-state/`,
  `assets_src/`, `tests/`, `tools/`, `docs/`, `dist/`, `builds/`,
  `test-results/`, `userdata/`, `logs/`, `tmp/`, `.git/`, `.claude/`,
  `.agents/`; **client profile also forbids `server/`**;
- forbidden substrings (`inspirations`, `redo-kit`, `contact_sheet`,
  `reference/`, `clip01..04`, `yt1_`, `yt2_`, `youtube`, `instagram`, …),
  forbidden extensions (`.blend`, `.ptex`, `.md`, `.mp4`, `.py`, `.ps1`,
  `.nsi`, `.pem`, `.key`, `.log`, `.tmp`, …), forbidden basenames
  (`project.godot`, `README.md`, `export_credentials.cfg`, `steam_appid.txt`,
  `secrets.json`, …) and sensitive name fragments;
- PCK directory-MD5 integrity;
- reference-hash bleed: indexes `inspirations/`, `redo-kit/reference/` and
  `redo-kit/skill/kitten-reels-redo/references/boards/` (currently 1,815 files /
  303.8 MB) by MD5 + SHA-256 and fails if any PCK entry matches by content;
- owner override (2026-12-16): with `--require-owner-cat-assets` /
  `--require-owner-skins` (default ON in `audit_release.py` and
  `package_release.ps1`) a client PCK must positively contain the owner-approved
  legacy cat body (`assets/cats/kitten_body.glb*` + its
  `.godot/imported/kitten_body.glb-*` scene) and ≥1 per-cat skin under
  `assets/skins/` with a matching `.godot/imported/<name>-*` payload; `_legacy/`
  itself stays forbidden. Interim flags: `--no-require-owner-cat-assets`,
  `--no-require-owner-skins`, `package_release.ps1 -NoOwnerCatRequirement`; the
  final release must keep the requirement ON;
- raw-byte token scan over the whole PCK: reference paths (`inspirations/`,
  `redo-kit/`, `_legacy/`, `redo-state/`, `assets_src/`, `test-results/`),
  staging-issuer/ticket strings (`KITTEN_STAGING_TICKET`, `KITTEN_STAGING_MODE`),
  `export_credentials.cfg`, `steam_appid.txt`, `BEGIN PRIVATE KEY`, local build
  path `C:\Users\Anwar` / `C:/Users/Anwar`, `youtube.com`, `instagram.com`,
  `clip0*_`, `yt1_`, `yt2_`, `reference_board`, `redo_audit.py`;
- sanity: non-empty, `project.binary` present, only allowlisted root entries
  (`project.binary`, `default_bus_layout.tres`, `icon.svg`, `icon.png`) — any
  other root entry is a violation `unexpected_root_entry`; server profile
  requires `server/` code; client profile forbids `server/` entries; warns on
  unexpected top-level dirs and on the feature-gated client string mentioning
  `res://server/` (no server entries may be present).

`tools/audit_release.py` runs over the output root: required artifacts present,
`BUILD_INFO.json` contract/version, `SHA256SUMS.txt` verification (every listed
file exists and matches; required top-level files listed), all three PCK audits
(client Windows/Steam, server), ZIP member path rules + reference-hash bleed +
raw-token scans, loose package files (hash bleed, forbidden names, token scans),
Linux `SERVER_README.txt` presence, Steam config gate (§9), and local-user-path
warnings in packaging text artifacts. It enforces the owner cat-body/skins
presence in both client PCKs by default and records `owner_override` (body and
legacy source SHA-256, `legacy_match`, scope, required flags) in
`release-audit.json`; it does not verify `redo-state/redo.json` (that is
`redo_audit.py`'s archive section). Exit 0 only when zero violations.
Warnings are printed and preserved in JSON; they are not failures — read them.

**Limits of the audit (honest):** it proves no reference file, path, hash,
issuer/secret string or internal build path is packed verbatim. It cannot prove
that a reference image was never *re-encoded* into an original asset — that
remains a provenance/human review item. It also does not inspect proprietary
engine internals or guarantee the game content is bug-free.

Fix patterns that previously tripped the audit:
- *Raw token `redo-state/` or `assets_src/` inside a packed entry:* a runtime
  JSON (was `audio/audio_manifest.json`) referenced internal build paths. Keep
  internal paths in `redo-state/` reports, not runtime files.
- *Unexpected root captures in PCK:* keep root captures named `golden-*` /
  `capture-*` or place under `redo-state/`; presets exclude those patterns.
- *`export_presets.cfg has a UTF-8 BOM`:* rewrite without BOM (the `write`
  tool/`[IO.File]::WriteAllText(..., UTF8Encoding($false))`), never PS 5.1
  `Set-Content -Encoding UTF8` (adds BOM).
- *Negative `test` results on config:* `export_release.ps1` fails loudly on
  `ERROR:` lines; read `export-<Preset>.log`.

---

## 6. NSIS installer (`tools/installer.nsi`)

Compiled by `package_release.ps1` using `makensis.exe` from the archived NSIS
3.13 cache (never shipped). Output: `KittenTower-<version>-Setup.exe`.

- **Per-user only:** `RequestExecutionLevel user`, default
  `$LOCALAPPDATA\Programs\KittenTower` (overridable on the directory page or
  via `/D=<dir>`); no admin elevation; writes `HKCU` uninstall keys and
  per-user Start Menu shortcuts only in normal mode.
- **Languages:** English + French MUI pages; interactive installs show the MUI
  language dialog (`MUI_LANGDLL_DISPLAY`); silent `/S` defaults to English.
- **Payload:** `KittenTower.exe`, `KittenTower.pck`, `BUILD_INFO.json`, plus
  `RELEASE_NOTES.md` / `THIRD_PARTY_NOTICES.txt` when present at package time
  (`/DINCLUDE_NOTICES`), and `Uninstall.exe`. Optional `/DICON_FILE=<ico>` when
  `tools/installer-icon.ico` exists (checked in only if the lead supplies an
  icon; not present at the time of writing).
- **`/TEST` fixture mode:** installs/uninstalls only the owned files in the
  chosen `/D=` directory; never writes registry keys, never creates or removes
  shortcuts, never touches user data. Used by `clean_install.ps1` so automated
  tests cannot pollute the real profile.
- **Uninstall (`Uninstall.exe`):** removes only the owned app files listed
  above, then `RMDir "$INSTDIR"` (non-recursive: unrelated user files and the
  directory itself survive). **Never touches saves** in
  `%APPDATA%\Godot\app_userdata\<project>`.
- **Silent commands:** install `KittenTower-1.0.0-Setup.exe /S /TEST /D=<abs dir>`
  (`/D=` must be last); uninstall `Uninstall.exe /S /TEST` from the install
  dir. Note NSIS relaunches the uninstaller from `%TEMP%`, so the launcher
  process exits before deletions finish — wait for owned files to disappear
  (the harness polls up to 20 s; normal runs settle in <2 s).
- Normal (non-`/TEST`) uninstall is run from Windows Settings / Start Menu;
  silent equivalent `"$INSTDIR\Uninstall.exe" /S` (writes/removes HKCU keys and
  shortcuts). Not exercised by the automated `/TEST` harness beyond the
  registry/shortcut code path compile.
- Code signing is not configured (no certificate); SmartScreen warning on
  other machines is expected and recorded as an owner/release limit.
- **Build notes:** NSIS 3.13 failed with `SetShellVarContext not valid outside
  Section or Function` when placed at top-level (fixed: set inside `.onInit`,
  sections and `un.onInit`), `VIAddVersionKey /LANG=${LANG_ENGLISH}` is invalid
  (use numeric `1033` / `1036`), and `MUI_PAGE_LANGUAGE` does not exist (use
  `!insertmacro MUI_LANGDLL_DISPLAY` in `.onInit`). `zlib` compression is used
  (fast, ~28 s for the current 109 MB exe + 11 MB PCK; `lzma` solid was 77 s
  and larger memory use).

---

## 7. Save-data preservation and recovery

User data for the real product lives at
`%APPDATA%\Godot\app_userdata\Kitten Tower\` (Godot `user://`; project
`config/name="Kitten Tower"`). Primary save: `user://profile.json`; backup
`user://profile.bak.json`; temp `user://profile.tmp.json` (see
`core/save_store.gd`). `--qa-smoke` writes `user://qa_smoke.json` there too.
The game also writes engine caches under `user://` (`shader_cache/`,
`vulkan/`, `logs/godot.log`) — normal, not saves.

- **Installer / uninstaller never delete or modify `user://`.** `clean_install.ps1`
  seeds a sentinel file under the isolated profile and checks it byte-for-byte
  after first launch, after an in-place upgrade, and after uninstall; if the app
  created a real `user://profile.json` during `--qa-smoke`, its SHA-256 is
  checked at the same three points too (recorded in
  `clean_install_result.json` → `save_preservation`).
- **Isolation:** the clean-install child game process gets
  `APPDATA`/`LOCALAPPDATA` pointed at `<work>\appdata` / `<work>\localappdata`
  (inherit through `hidden_run.ps1` → cmd → game; verified in this harness).
  The real profile's uninstall/app registry keys, Start Menu folder and user
  data directory are snapshotted before/after; `/TEST` runs must leave registry
  and Start Menu unchanged (checked). Do not run clean-install against a real
  user profile.
- **Upgrade:** re-running the installer over the same directory replaces only
  owned files (hashes verified against the staged release); saves, extra user
  files in the install dir, shortcuts and uninstall keys are preserved.
- **Uninstall:** removes owned files only; a leftover user file keeps the
  directory; saves survive; reinstall works.
- **Corrupted/future save recovery (product behavior):** `core/save_store.gd`
  falls back to `profile.bak.json` and archives bad primaries as `.corrupt`
  (fresh profile if both are unreadable). Manual recovery: with the game
  closed, copy `profile.bak.json` over `profile.json` (or restore a backup copy
  of `profile.json`); delete/rename `profile.tmp.json` if a write was interrupted.
  To reset to a fresh profile for testing, move the whole `Kitten Tower` folder
  aside (do not ship saves in releases).
- **Clean-install work folders:** `dist\coop\stage\clean-install\<stamp>\` (or
  `dist\clean-install\<stamp>\` for a final run) contain the fake profile,
  installed copy, extracted portable build and logs — safe to delete after
  reviewing `redo-state/coop/clean_install*.log/.json`. The harness only clears
  the specific `<stamp>` work dir it is about to recreate, and refuses paths
  outside the output root or temp.
- **Stale processes / ports:** if a loopback test or server was interrupted,
  find and stop only the stray process on ports 28700–29699 or the fixture exe
  under the clean-install work dir (`Get-CimInstance Win32_Process` filtered by
  command line; e.g. `Get-NetUDPEndpoint -LocalPort 28731`). Never kill unrelated
  Godot processes. The test kills its own server children on completion.

---

## 8. Clean-install verification harness (`tools/clean_install.ps1`)

### 8.1 What it does

1. Reads version/name from `BUILD_INFO.json` / `project.godot`; locates
   `KittenTower-<ver>-Setup.exe` and `KittenTower-<ver>-windows.zip`.
2. Creates a fresh `<work>` folder (`<OutputRoot>\clean-install\<UTC stamp>` by
   default) with `install/`, `appdata/`, `localappdata/`, `portable*/` and
   snapshots the real HKCU uninstall/app keys, Start Menu folder and real user
   data dir existence.
3. Seeds a sentinel save (`<fake profile>\Godot\app_userdata\Kitten Tower\saves\sentinel-save.json`).
4. **Installer path:** silent `/S /TEST /D=<work>\install` → verifies exit 0,
   installed files, SHA-256 match vs staged release, no registry/Start-Menu
   writes; launches the **installed** `KittenTower.exe` via
   `tools/hidden_run.ps1` (hidden desktop, `--audio-driver Dummy`, isolated
   `APPDATA`/`LOCALAPPDATA`); checks exit 0, engine banner, no
   runtime `SCRIPT ERROR:`/`ERROR:` lines, and — in normal (non-`-BootOnly`) mode —
   `QA_SMOKE PASS`, `user://qa_smoke.json` in the isolated profile with screens
   covering Home + cat select + Play, `ok`/`pass` not false and `errors` empty;
   records the real `user://profile.json` hash if the app wrote one.
   *Exit-teardown diagnostics:* Godot prints `WARNING: N ObjectDB instances were
   leaked at exit` / `ERROR: N resources still in use at exit.` while tearing the
   engine down. `clean_install.ps1` classifies **only** those two shutdown
   patterns as recorded warnings (`smoke.shutdown_diagnostics`,
   `smoke.exit_leak_free` in the JSON/log); any other `ERROR:`/`SCRIPT ERROR:`
   line still fails the check.
5. **Upgrade:** reruns the installer over the same dir → exit 0, exe/PCK hashes
   match, sentinel and real `profile.json` unchanged.
6. **Uninstall:** drops an unrelated `user-kept-file.txt` in the install dir,
   runs `Uninstall.exe /S /TEST`, polls until owned files disappear (NSIS
   relaunches from `%TEMP%`), checks only `user-kept-file.txt` remains, sentinel
   + real save unchanged, TEST mode left registry/Start Menu untouched.
7. **Portable ZIP:** extracts to `<work>\portable`, checks exe hash, launches
   via hidden desktop with a separate isolated profile, verifies exit/boot/QA
   smoke and sentinel preservation.
8. Writes `redo-state/coop/clean_install.log` and
   `redo-state/coop/clean_install_result.json` (`pass`, `mode`,
   `qa_smoke_verified`, `full_gate_verified`, per-check list, smoke screens,
   save-preservation hashes, work root, timestamps).

`-BootOnly` replaces `--qa-smoke` with `--quit-after 180` and records
`mode="boot_only"`, `qa_smoke_verified=false`, `full_gate_verified=false` —
useful for bring-up, **never** a clean-install gate pass. `-PortableOnly` skips
the installer path; `-SmokeArg`, `-SmokeTimeoutSec`, `-InstallerTimeoutSec`,
`-WorkRoot`, `-HiddenRun` are overridable.

### 8.2 Commands

```powershell
# Staged build (current): after real --qa-smoke is available
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\clean_install.ps1 -OutputRoot 'dist\coop\stage' -LogDir 'redo-state\coop'

# Final release build (defaults)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\clean_install.ps1

# Bring-up only (NOT a gate pass): boot check, no --qa-smoke
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\clean_install.ps1 -OutputRoot 'dist\coop\stage' -LogDir 'redo-state\coop' -BootOnly
```

### 8.3 Current status and what the lead must do

- **Harness validated end-to-end on a mock Godot project** (`dist\coop\mockgame`,
  never shipped): full run → `CLEAN_INSTALL PASS checks=47/47
  qa_smoke_verified=true installer_tested=True portable_tested=True`; the mock
  implements the agreed `--qa-smoke` contract, and the run proves the hidden
  desktop launcher, profile isolation, installer `/TEST`, upgrade, uninstall
  settle, portable ZIP, QA marker/JSON parsing and save preservation all work.
  This is tooling validation only — the mock is not the product.
- **FINAL real clean install PASSES — 2026-12-16 18:15 UTC, real 1.0.0 build**
  (`dist\clean-install\20261216-181540`; `redo-state\coop\clean_install.log`,
  `clean_install_result.json`): **`CLEAN_INSTALL PASS checks=49/49
  qa_smoke_verified=true full_gate_verified=true installer_tested=True
  portable_tested=True`**. Installed `/TEST` build: silent install 3.4 s exit 0;
  installed exe/PCK SHA-256 match `dist\windows`; no registry/Start-Menu writes;
  offscreen `--qa-smoke` on the hidden desktop exit 0 in 13.1 s with
  `QA_SMOKE PASS screens=home,cat-select,gameplay`, `user://qa_smoke.json`
  `ok:true`, `errors:[]`, Jolt + Forward+, viewport 1920×1080, **zero shutdown
  diagnostics (`exit_leak_free=true`)**; real `user://profile.json` (959 B) +
  sentinel preserved byte-for-byte across upgrade (2.7 s) and uninstall (1.0 s,
  settle 0.3 s); all owned files removed, unrelated user file kept; portable ZIP
  extraction + smoke (8.1 s) PASS; real registry/Start-Menu unchanged.
  Work root is retained for inspection (`dist\clean-install\20261216-181540\`).
- **Source-level `--qa-smoke` preflight also passed** earlier on the same tree
  (`redo-state/coop/qa-smoke-preflight.log/.err`) — that build showed a benign
  exit-time ambience OGG teardown diagnostic (`theme-toy-cupboard.ogg`); it is
  **not present in the final 18:15 installed/portable smoke** (`exit_leak_free=true`).
- **Rooms screen integration passes** against the real hub (§3.5); re-run on the
  frozen source: `COOP_TEST 118/118` (7.6 s), `COOP_ROOMS_UI_TEST 27/27` (4.3 s).
- **`--qa-smoke` contract (as implemented in `ui/app_shell.gd::_run_qa_smoke`):**
  user args after `--`; boots the real product, visits Home → cat select → Play
  (Chill, section 0), waits for the cat to be on the floor, writes
  `user://qa_smoke.json` with `ok` (bool), `screens` (`["home","cat-select",
  "gameplay"]`), `errors` (list; must be empty), plus `build`, `godot`,
  `physics`, `renderer`, `timestamp`, `cat_pos`, `on_floor`, `section`, `mode`,
  `window`, `viewport`; prints `QA_SMOKE PASS screens=home,cat-select,gameplay
  on_floor=... section=... build=...` and exits 0 (on failure prints
  `QA_SMOKE FAIL errors=...` and exits 1). It runs on the hidden desktop with
  `--audio-driver Dummy` (do NOT pass `--headless` or `--position`); completes
  well under 25 s (harness timeout 60 s). The harness accepts either `ok` or
  `pass`, requires screens covering home + cat-select + gameplay, empty
  `errors`, the `QA_SMOKE PASS` marker, exit 0, and `qa_smoke.json` inside the
  isolated profile. If the field names change again, update the parser in
  `clean_install.ps1` (`Invoke-GameSmoke`).
- **Final run completed (18:14–18:16 UTC):** `tools\package_release.ps1` wrote
  the release artifacts to `dist\` and passed `RELEASE_AUDIT`; then
  `tools\clean_install.ps1` passed 49/49 on that build. Remaining on the lead:
  create/fill `redo-state/redo.json` (release paths + `archive.owner_override`),
  run final `redo_audit.py`, attach `redo-state\coop\` evidence to G7/G8, and
  record the `cosmetic_smoke` non-rerun caveat (§13).

---

## 9. Steam depot target and owner blocker

**Status: `external_blocked` (owner-only inputs missing).** Nothing in the repo
fakes Steam calls, ships test issuers or pretends a depot upload happened.

Produced by the pipeline:
- `dist\steam\` — depot folder with the `Steam Windows` build
  (`KittenTower.exe`, `KittenTower.pck`, `BUILD_INFO.json`, plus release notes /
  notices when present). Exported with `custom_features="steam_target"`.
- `dist\STEAM_BLOCKER.md` (written when unconfigured) — exact missing owner
  inputs and link to the stub contract.
- `redo-state\coop\steam_status.json` — machine-readable status
  (`configured:false`, `external_blocked:true`, `missing_inputs`, file checks).
- `game\steam\steam_bridge.gd` — config-gated, fail-closed stub. Reports
  `configured=true` only when built with `steam_target` **and**
  `KITTEN_STEAM_APP_ID` is a positive integer; `available` is always `false`
  until a real binding replaces the stub; `unlock_achievement`,
  `submit_score`, `open_invite_overlay`, `get_lobby_state` return
  `{ok:false, error:"steam_unavailable"}`. Offline play is unaffected.

Config gate in `package_release.ps1`: pass `-SteamAppId <id>` / env
`STEAM_APP_ID` **and** `-SteamDepotId <id>` / env `STEAM_DEPOT_ID`. Only when
both are valid numeric ids does it write `dist\steam\steam_appid.txt` and
`dist\steam\steam_depot_build.vdf` (SteamPipe `depot_build` referencing the
depot folder) and mark the audit `--steam-configured`; without them it removes
any stale appid/VDF, writes the blocker note, and the release audit enforces
that no appid/VDF is present. Tested unconfigured path passes the audit.

**Owner inputs still required before a real Steam release (all owner-only):**
1. Steamworks partner account; published **AppID** and **DepotID**.
2. A vetted Steamworks binding for Godot 4.7.2 (pinned GodotSteam GDExtension
   or equivalent) with license/provenance recorded — none is installed or
   vendored in this repo.
3. Steamworks SDK redistributables and launch/init contract; `steam_appid.txt`
   only in local dev (never committed; never shipped without the real AppID).
4. Partner depot-upload credentials / `steamcmd` build account (never in repo;
   CI secret storage decided by owner), plus Steam Guard handling.
5. Owner sign-off on Steam feature scope (identity, lobbies/invites,
   achievements, cloud saves) and store metadata/capsules built from real game
   captures.

Upload is intentionally **not** automated: with a real AppID/DepotID, the owner
(or a credential-holding release job) runs `steamcmd +run_app_build` against the
generated VDF. The audit treats a configured appid/VDF as "files present", not
as proof of a successful upload; record the actual upload log separately.

---

## 10. Linux x64 headless server package

`dist\linux-server\` contains:

- `KittenTowerServer.x86_64` — exported Godot 4.7.2 Linux release template with
  embedded project settings; main scene `core/boot.tscn` → `core/app.gd` sees
  `OS.has_feature("coop_server")` (preset `custom_features="coop_server"`) and
  switches to `res://server/server_entry.tscn` (root node `CoopNet`).
- `KittenTowerServer.pck` — server pack: `server/*` (7 entries), `game/coop/*`,
  boot/app/autoloads, runtime assets; excludes tests/tools/docs/references,
  `.env`, captures, packaging scripts (audited with `--profile server`).
- `SERVER_README.txt`, `BUILD_INFO.json`.
- Zipped as `KittenTower-<ver>-linux-server.zip`; SHA-256 in `SHA256SUMS.txt`.

Run: `chmod +x KittenTowerServer.x86_64 && ./KittenTowerServer.x86_64 --headless -- --port 28700 [--bind 0.0.0.0]`
(see `SERVER_README.txt` for options; first boot runs with default loopback bind).

**Verified on this Windows host:** Linux-preset export succeeds; its PCK passes
the server-profile audit (599 entries, `server/` present, no reference/secrets/
internal paths); `server/server_entry.tscn` booted as the main scene serves the
full protocol on loopback (Phase 4 of the loopback test, 7 checks); the
`coop_server` custom feature tag mechanism was verified to reach an exported
Windows build (`OS.has_feature("coop_server") == true` in a scratch export).

**Not verified:** the exported **Linux binary itself** was not executed — this
machine has no Linux runtime or usable WSL distro (only a stopped Docker
Desktop WSL). Before a public server deployment the owner should run the
package on the target Linux x64 host and re-run a loopback client check (the
same protocol test with `--host`/`--port` or the Godot client). Record that as
an owner/deployment verification item.

---

## 11. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Invalid export preset name: <name>` / "presets detected:" empty | `export_presets.cfg` has a UTF-8 BOM (PS 5.1 `Set-Content -Encoding UTF8` adds one) or wrong name | Rewrite file UTF-8 no BOM (`[IO.File]::WriteAllText(..., New-Object System.Text.UTF8Encoding($false))`); preset names must match exactly. |
| `project.godot has no run/main_scene` / `main scene ... missing on disk` | Project not bootable yet | Finish `core/boot.tscn` before exporting; `export_release.ps1` refuses to export a non-bootable tree. |
| `A texture format must be selected to export the project` | Linux preset had all texture formats disabled (Godot requires one) | Keep `texture_format/s3tc_bptc=true` in the Linux Server preset. |
| Export logged `ERROR:` but exit 0 | Engine printed an error during pack | `export_release.ps1` fails on any `ERROR:`/`SCRIPT ERROR:` line; read `export-<Preset>.log`. |
| `PCK_AUDIT FAIL ... forbidden_raw_token` | Runtime JSON/script contains internal path (`assets_src/`, `redo-state/`, local `C:/Users/...`, test issuer) | Move internal paths to `redo-state/` reports; strip from runtime asset (as done for `audio/audio_manifest.json`); re-export. |
| `reference_hash_bleed` | A reference image/video file was copied into the project or package | Remove it; reference media is internal-only; rebuild original assets. |
| `PCK_AUDIT FAIL ... owner_cat_body_missing` / `owner_cat_skins_missing` / `owner_cat_skins_not_imported` | Owner override assets are not in the client PCK, or Godot did not import them (missing `.import`/`.godot/imported` payloads) | Confirm `assets/cats/kitten_body.glb` (with `.glb.import`) and `assets/skins/*.png` (+ `.png.import`) exist and are imported (`--import` or an export run); re-export. Interim builds only: `--no-require-owner-cat-assets` / `--no-require-owner-skins` / `-NoOwnerCatRequirement`. |
| `redo_audit.py` archive fails: `owner-override legacy import`, `owner override scope ...`, `cat body matches legacy source (sha256)`, `skin textures present`, `no other legacy runtime imports` | `runtime_imported_from_legacy=true` without a valid `archive.owner_override`, a scope outside the cat body/skins, a changed/mismatched GLB, empty `assets/skins/`, or another copied legacy file | Use the exact `archive` block in §4.1; keep `assets/cats/kitten_body.glb` unchanged from `_legacy/.../assets/kitten.glb` (SHA-256 `9fa229fb…`); put ≥1 skin under `assets/skins/`; remove any other copied legacy file (audit names runtime == legacy paths). |
| `forbidden_raw_token` on `BUILD_INFO.json` / `RELEASE_NOTES.md` / `THIRD_PARTY_NOTICES.txt` | A shipped text artifact mentions `_legacy/`, `redo-state/`, `redo_audit.py`, `assets_src/`, a local user path or similar | Describe the owner override without repo-internal paths ("preserved pre-redo Meshy cat body, owner-approved"); full paths belong in `redo-state/` reports and `docs/`. |
| Godot warns `Detected another project.godot at res://dist/...` during import | A scratch/mock Godot project was left inside the repo | Keep scratch projects outside the repo or delete them; `dist\coop` currently holds only `stage/` + `harness/` (no `project.godot`). |
| `RELEASE_AUDIT FAIL ... manifest_hash_mismatch` / `artifact_missing` | Package changed after manifest, or a build step was skipped | Re-run `tools\package_release.ps1` (generates manifest then audits); don't hand-edit artifacts after manifest. |
| `steam_unconfigured_but_depot_config_shipped` | Stale `steam_appid.txt`/`steam_depot_build.vdf` in `steam/` | Remove stale files (pipeline does this automatically when unconfigured); never commit them. |
| `This command cannot be run ...` / `SetShellVarContext not valid outside Section` / `MUI_PAGE_LANGUAGE not found` / `VIAddVersionKey /LANG=... not valid` | NSIS script pitfalls (fixed in `tools/installer.nsi`) | Keep `SetShellVarContext current` inside `.onInit`, sections/`un.onInit`; use `MUI_LANGDLL_DISPLAY`; numeric `1033`/`1036`. |
| `NSIS compile failed ... Log:` (empty path in message) | Read the path printed after `Log:` (`redo-state\coop\installer-compile.log`) | Fix script/define path; ensure `makensis.exe` found (`-NsisDir`/`NSIS_DIR`). |
| `Uninstall.exe` still present right after uninstall | NSIS relaunches uninstaller from `%TEMP%`; launcher exits before deletion finishes | Wait/poll (harness polls up to 20 s; settles <2 s). |
| `uninstall: ... leftover=<app files>` | Ran uninstaller without correctly locating `$INSTDIR` (e.g. `_?=` variant) | Use `Uninstall.exe /S /TEST` from the install dir (normal mode: `/S`); harness already does. |
| Clean-install FAIL `QA_SMOKE PASS marker present` / `qa_smoke.json` missing | Game build lacks `--qa-smoke` or it errored | Check `clean_install_result.json` → `smoke` and work root `smoke-installed.stdout.log`; only run full mode once `--qa-smoke` is implemented; use `-BootOnly` for bring-up only. |
| Smoke stderr has `ERROR: N resources still in use at exit` / `WARNING: N ObjectDB instances were leaked at exit` | Exit-teardown diagnostic; current source smoke shows a still-playing ambience stream (`res://audio/ambience/theme-toy-cupboard.ogg`) held at quit | `clean_install.ps1` records these as `smoke.shutdown_diagnostics` warnings (`exit_leak_free=false`), not failures; other ERROR lines still fail. Fix: stop/free audio players (`stream = null`) in `core/audio.gd` `_exit_tree()` or before `get_tree().quit(0)`; rerun to get `exit_leak_free=true`. |
| Rooms UI test `hub server becomes ready on 127.0.0.1:28700` fails | Port 28700 already in use (e.g. a staging server left running) | Stop the process on 28700 (`Get-NetUDPEndpoint -LocalPort 28700`; kill only your own server) and rerun `python tools\coop_rooms_ui_test.py`; see `redo-state/coop/server-rooms-ui.log`. |
| Hidden runner exit `-2000` | `hidden_run.ps1` timeout | Raise `-SmokeTimeoutSec`; inspect stdout log for hangs; never launch GUI directly. |
| `--qa-smoke` wrote to real `%APPDATA%` | Env override not inherited / launched outside harness | Ensure `clean_install.ps1` sets `APPDATA`/`LOCALAPPDATA` and launches via `hidden_run.ps1`; the isolated profile must contain `qa_smoke.json` (checked). |
| Loopback test fails to spawn server / "not ready" | Port in use, Godot exe missing, or root not bootable | Read `redo-state/coop/server-*.log`; free ports 28731/28759/28742; run at project root with `python tools\coop_test.py`. |
| Co-op client connects but no room events | Adapter parented below `/root` or renamed | Install with `CoopClient.install(get_tree(), ...)`; node must be `/root/CoopNet`. |
| `coop_server` feature build shows game UI instead of server | Preset lacks `custom_features="coop_server"` or `core/app.gd` hook removed | Check preset + `core/app.gd` top of `_ready()`; verify `OS.has_feature("coop_server")` in that export. |
| `gate: ...` / permission errors installing to `Program Files` | Installer is per-user by design | Use default per-user dir or `/D=` under the user profile; no admin mode is provided. |

---

## 12. Evidence index (`redo-state/coop/`)

| File | What it is |
|---|---|
| `coop_room_test.log`, `coop_room_test_result.json` | Full PASS/FAIL loopback test log + machine summary (`COOP_TEST PASS checks=118/118`). |
| `coop_test_runner.log`, `coop_test_runner.json` | Wrapper output + independent evidence checks (`tools/coop_test.py`). |
| `server-hub.log`, `server-shard.log`, `server-entry.log` (+ `.ready.json`) | Real server process logs for each test scenario (no script errors; full codes masked). |
| `coop_rooms_ui_test.log`, `coop_rooms_ui_test_result.json`, `coop_rooms_ui_runner.log/.json`, `server-rooms-ui.log` (+ `.ready.json`) | Rooms-screen integration test vs live hub (`27/27` checks; runner `6/6`). |
| `qa-smoke-preflight.log/.err`, `qa-smoke-preflight-verbose.log/.err` | Earlier source-level `--qa-smoke` preflight on the hidden desktop with isolated profile (PASS; the exit-teardown ambience diagnostic seen there is absent from the final installed/portable smoke). |
| `export-Windows-Portable.log`, `export-Steam-Windows.log`, `export-Linux-Server.log`, `export_summary.json` | **Final 18:14 UTC export logs** + artifact sizes/paths. |
| `pck-audit-windows.log/.json`, `pck-audit-steam.log/.json`, `pck-audit-server.log/.json` | Standalone PCK audits of the **final** `dist\` PCKs (Windows 655 / Steam 655 / Linux server 663 entries; owner cat/skin checks PASS). |
| `installer-compile.log` | NSIS 3.13 compile log (final installer 79,900,169 B, 32.6 s). |
| `release-audit.log/.json`, `release_summary.json`, `steam_status.json` | **Final** package audit (`RELEASE_AUDIT PASS`, 0 violations / 0 warnings, manifest 19/19), pipeline summary, Steam config-gate status. |
| `clean_install.log`, `clean_install_result.json` | **Final real-build clean-install evidence** (`CLEAN_INSTALL PASS checks=49/49`, `qa_smoke_verified=true`, `full_gate_verified=true`, hidden desktop, `/TEST` install, upgrade, uninstall, portable ZIP, real `profile.json` + sentinel preservation). Work root: `dist\clean-install\20261216-181540\`. |
| `mock-dryrun/*` | Preserved logs from the mock-project harness validation (`CLEAN_INSTALL PASS checks=47/47` on a mock Godot app; tooling only, not the product). |
| `status.md` | Short live status snapshot for the lead (what ran, what is pending). |

The final run wrote `dist\` root artifacts (see §1) and `dist\clean-install\20261216-181540\`;
the staged-trial artifacts remain under `dist\coop\stage\` (not referenced by the
final manifest; safe to delete after evidence review).

---

## 13. Honest limits and owner-only blockers

- **Product clean install verified on this host:** final 1.0.0 build passed
  `tools\clean_install.ps1` 49/49 on 2026-12-16 18:15 UTC (installed `/TEST`
  build + portable ZIP, real `--qa-smoke`, save preservation across
  upgrade/uninstall, no registry/Start-Menu writes). Scope limits: one Windows
  host (RTX 4060 laptop, hidden desktop, Dummy audio, 1600×900 window /
  1920×1080 viewport), silent `/S /TEST` installer path, unsigned installer;
  not a clean Windows VM, other GPU/DPI/OS-language matrix, or interactive
  install/uninstall click-through.
  **Second-pass final (20:51 UTC, work root `dist\clean-install\20261216-205154`):**
  re-ran on the frozen single-endless-mode build → 49/49 PASS, installed smoke
  8.7 s, QA `mode:"chase"` with `home,cat-select,gameplay`, `exit_leak_free=true`,
  real `profile.json` (959 B, SHA-256 `e4314642…`) preserved across
  upgrade/uninstall, portable smoke 8.2 s. (Real-profile snapshot already held
  HKCU keys/Start Menu from an earlier real install; `/TEST` left them unchanged.)
- **`cosmetic_smoke` not re-run post-legacy (lead caveat):** the full
  `tests/cosmetic_smoke.gd/.tscn` suite (504 legacy GLB builds) was **not**
  re-run to completion after the legacy-body switch. Known evidence instead:
  `tests/legacy_cat_smoke` PASS 14/14 (13 legacy-body + Boiler procedural) and
  cosmetics fit visually reviewed in Wardrobe
  (`redo-state/evidence/ui/wardrobe-preview.png`: Strawberry Cap on legacy cat).
  Do not claim `cosmetic_smoke` pass post-legacy; record it in `known_limits`
  or re-run before making that claim.
- **Exit-teardown ambience diagnostic (resolved in final build):** an earlier
  source build printed `WARNING: 4 ObjectDB instances were leaked at exit` +
  `ERROR: 2 resources still in use at exit.` from `theme-toy-cupboard.ogg`;
  the final 18:15 installed and portable `--qa-smoke` runs have **zero**
  shutdown diagnostics (`exit_leak_free=true`, `shutdown=0`). The harness still
  records such teardown lines as warnings (never silently hides them) and fails
  on any other runtime `ERROR:` / `SCRIPT ERROR:`.
- **Linux server binary not executed on Linux** (no usable Linux runtime here);
  entry scene, PCK and full protocol are tested on Windows. Owner/deploy step.
- **Steam external-blocked:** AppID/DepotID, Steamworks SDK/binding, partner
  credentials and scope sign-off are owner-only. No fake API, no upload claimed.
- **No code signing / installer certificate:** SmartScreen/antivirus warnings on
  other machines are expected; signing identity is owner-provided.
- **Co-op security scope:** private-room access codes, per-seat resume tokens,
  server-authoritative validation and rate limits, but no accounts, no TLS/ENet
  encryption, no anti-cheat guarantees beyond validated shared-state/claim
  rules, no public matchmaking/region service. Public hosting/firewall/TLS are
  owner deployment decisions.
- **Rooms UI coverage:** `ui/rooms_screen.gd` is wired to the adapter and its
  create/join/redraw/host-migration/error/offline flows pass headless against a
  live hub (§3.5). Not covered there: real mouse/controller clicking of buttons,
  the full app-shell transition into a co-op gameplay session (the screen's
  Start button calls `app.start_local_coop(n)`), and "claims/progress drawn in
  the rooms UI" (the screen currently doesn't render claims/state). Those belong
  to UI/QA; report as UI polish, not a protocol blocker.
- **Audit limits:** mechanical PCK/exclusion/hash/token/manifest checks only;
  re-encoded reference media or subjective asset provenance remains a human
  review item. Reference-hash indexing currently covers the 1,815 files under
  `inspirations/`, `redo-kit/reference/` and the reference boards.
- **Owner override scope (2026-12-16):** the only legacy runtime reuse is the
  preserved Meshy cat body (`assets/cats/kitten_body.glb`, checked SHA-256
  identical to its legacy source), its extracted embedded body maps
  (`assets/cats/kitten_body_Image_*`) and per-cat 2D skins (`assets/skins/`).
  `redo_audit.py` fails on any other copied legacy runtime file, but it cannot
  prove that a *new* skin texture was not derived by editing a legacy map — the
  owner directed skin variation, so derived 2D skins are in scope; only the
  listed paths are allowed and `_legacy/` stays out of all exports. The body GLB
  carries the legacy cat's original animations/skeleton/textures by owner
  direction; those are not reference-reel media (reference-hash index covers
  `inspirations/` + `redo-kit/reference/` only).
- **Warnings, not failures:** unexpected client top-level dirs (e.g. a future
  runtime folder) and `res://server/` mention from the feature-gated boot hook
  are warnings; review them when they appear.
- **Installer interactive pages / non-TEST uninstall** are compiled and
  structurally verified, but automated coverage runs silent `/S /TEST` only;
  language-dialog click-through and normal Start-Menu uninstall are manual
  owner checks.
- **`--qa-full-loop`** (Home → select → Play → lounge → wardrobe purchase →
  save/quit/reopen) is not part of this clean-install harness; it is a separate
  QA hook owned by the lead (`docs/QA.md`). Clean-install covers boot/Home/
  select/Play smoke, install/upgrade/uninstall and save preservation.
- **Owner verification checklist:** listen to audio (`docs/AUDIO_REPORT.md`
  human-audition pending); run the installed app interactively on a clean
  Windows user account; sign the installer; verify Linux server on target host;
  supply Steam inputs; approve public co-op hosting.

---

## 14. Remaining steps after the final run (owner: lead)

Productization's second-pass final run is done (2026-12-16 20:50–20:54 UTC;
see the block at the top of §1 — it supersedes the 18:14 first-pass numbers):
**release artifacts are in `dist\`**
(`windows/`, `steam/`, `linux-server/`, `KittenTower-1.0.0-windows.zip`,
`KittenTower-1.0.0-linux-server.zip`, `KittenTower-1.0.0-Setup.exe`,
`SHA256SUMS.txt`, `BUILD_INFO.json`, `STEAM_BLOCKER.md`) and **the real clean
install passed 49/49** (`redo-state\coop\clean_install.log/.json`, work root
`dist\clean-install\20261216-205154\`). Remaining lead-owned work to close:

1. Create/fill `redo-state/redo.json` with the release paths (existing
   `dist\...` files listed above), the §4.1 `archive` block
   (`runtime_imported_from_legacy: true` + `owner_override`; `redo-state/NOTES.md`
   and `redo-state/archive-audit.md` already exist) and current gate evidence.
   Root `AGENTS.md`, `REDO_PROMPT.txt`, `RELEASE_NOTES.md`,
   `THIRD_PARTY_NOTICES.txt`, `redo-state/style-lock.md`,
   `OWNER_DIRECTION_legacy_cat.md` are already updated by the lead.
2. Run `python redo-kit\skill\kitten-reels-redo\scripts\redo_audit.py
   --project-root .` to exit 0; copy the log to `redo-state\audit.json` /
   evidence. The archive section was verified with a temp state (valid override
   PASS; bad scope/no override/wrong hash/planted legacy copy all FAIL) — the
   only expected friction is any missing `redo-state/redo.json` field or
   evidence path outside this lane.
3. Attach to G7/G8: `redo-state\coop\release-audit.log/.json`,
   `release_summary.json`, `pck-audit-*.log/.json`, `clean_install.log/.json`,
   `steam_status.json`; record honest `known_limits`:
   - `cosmetic_smoke` (504 legacy GLB builds) **not re-run** post-legacy; only
     `legacy_cat_smoke` PASS 14/14 + Wardrobe visual review
     (`redo-state/evidence/ui/wardrobe-preview.png`); do not claim
     `cosmetic_smoke` pass post-legacy.
   - Linux server binary exported/PCK-audited/entry-scene tested on Windows,
     **not executed on a Linux host**.
   - Steam `external_blocked` (AppID, DepotID, SDK/binding for 4.7.2, partner
     credentials, scope sign-off); `game/steam/steam_bridge.gd` stub ships.
   - No code signing; SmartScreen expected. Clean install ran on this single
     Windows host with hidden desktop/Dummy audio; interactive installer pages
     and non-`/TEST` uninstall are manual checks. Public co-op hosting/TLS is
     owner-only.
   - `dist\coop\stage\` (earlier trial) is not in the final manifest; optional
     cleanup after evidence review. `dist\clean-install\20261216-181540\` is
     retained for inspection (contains the extracted portable build + fake
     profile/save fixtures).

Quick command reference:

```powershell
python tools\coop_test.py                                                      # co-op loopback evidence
python tools\coop_rooms_ui_test.py                                             # Rooms screen vs live hub (headless)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\export_release.ps1   # export 3 presets (final dist/)
python tools\audit_pck.py --root . --profile client --pck "dist\windows\KittenTower.pck" --require-owner-cat-assets --require-owner-skins   # PCK + owner cat/skin audit
python redo-kit\skill\kitten-reels-redo\scripts\redo_audit.py --project-root .             # full state audit (archive owner-override checks)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\package_release.ps1  # export(optional)+ZIP+installer+Steam gate+manifest+audit
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\clean_install.ps1    # real clean install (needs --qa-smoke)
```

---

## 15. macOS Universal lane (owner request 2026-12-21)

The owner asked for a Mac-compatible build so they can send Mac friends one file
that installs everything. Deliverable from this lane: a Godot-exported macOS
Universal app (arm64 + x86_64) as a staging zip in `dist\macos\`; the lead signs
it externally (rcodesign ad-hoc), builds the `.pkg` (embala) / `.dmg` (pydmg) /
top-level zip and updates release notes/audit/redo.

### 15.1 Preset and prerequisites

- `export_presets.cfg` `[preset.3]` **`macOS Universal`** (`platform="macOS"`,
  `binary_format/architecture="universal"`, `texture_format/s3tc_bptc=true`,
  `texture_format/etc2_astc=true`, `application/bundle_identifier="com.kittentower.game"`,
  `application/short_version="1.0.0"`, `application/version="1.0.0"`,
  `application/icon="res://assets/icons/icon.icns"`,
  `application/min_macos_version_x86_64="10.15"`, `application/min_macos_version_arm64="11.00"`,
  `codesign/codesign=0` (disabled at export — lead signs post-export),
  `notarization/notarization=0`, edit `app_category=Games`, `signature=KTTW`;
  same client exclusion filter as `Windows Portable` incl. `server/*`, tests,
  tools, docs, redo-state, assets_src, references, `_legacy/*`, captures).
- **`project.godot` `[rendering]` change (1 line, required by Godot):**
  `textures/vram_compression/import_etc2_astc=true` (next to existing
  `import_s3tc_bptc=true`). Godot 4.7.2 refuses universal/arm64 macOS export
  without it ("Cannot export for universal or arm64 if ETC2 ASTC texture format
  is disabled"). Existing Windows/Steam/Linux `dist\` artifacts were **not**
  rebuilt after this change; a future `package_release.ps1` re-run will import
  with ETC2/ASTC enabled (record in known limits/decision log).
- Template: `%APPDATA%\Godot\export_templates\4.7.2.stable\macos.zip` (fetched by
  `tools\mac_fetch_template.py`, lead-owned; 123,597,580 B).
- Icon: `assets/icons/icon.icns` (258,452 B, 11 sizes incl. @2x; lead-supplied)
  → matches the bundle `Contents/Resources/icon.icns` byte-for-byte; also repacked
  at `assets/icons/icon.icns` in the PCK after `--import`.

### 15.2 Commands

```powershell
# export + structural/PCK audit (reproducible on Windows; writes dist\macos\KittenTower.zip + logs)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\export_macos.ps1

# re-audit an existing zip (or a lead re-packaged/signed zip) without re-exporting
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\export_macos.ps1 -VerifyOnly
python tools\audit_macos.py --root . --zip dist\macos\KittenTower.zip --extract-pck dist\coop\mac-audit\KittenTower.pck --json-out redo-state\coop\mac-audit.json --log redo-state\coop\mac-audit.log

# optional: include the macOS lane in the main release pipeline (opt-in, additive;
# default package_release.ps1 keeps Windows/Steam/Linux behaviour unchanged)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\package_release.ps1 -IncludeMacOS
```

`tools\export_macos.ps1` preflights engine/preset/icon/template/ETC2 setting,
runs `--headless --import` then `--headless --export-release "macOS Universal"
dist\macos\KittenTower.zip` (Godot writes the `.app` inside a zip on Windows; the
zip preserves the `0755` executable bit, raw `.app` on Windows does not), then
runs `tools\audit_macos.py` + `audit_pck.py --require-owner-cat-assets
--require-owner-skins`, writing `mac-export.log`, `mac-import.log`,
`mac-audit.log/.json`, `pck-audit-macos.log/.json`, `mac-export-summary.json` in
`redo-state\coop\`. `-VerifyOnly` audits without re-exporting (zip hash can change
between exports because of archive timestamps; re-read the hash from
`mac-export-summary.json`). `package_release.ps1 -IncludeMacOS` runs the same
export before the manifest, adds `macos/*` + top-level `*macOS*`/`.pkg`/`.dmg`
files to `SHA256SUMS.txt`, and passes `--include-macos` to `audit_release.py`
(default off; does not rebuild existing artifacts when not re-run).
After the lead signs/renames/packages the exported app (`.pkg` + top-level
`.zip`), `tools\package_macos.ps1` audits both, syncs the root notes into
`windows/`/`steam/`/`macos/`, writes the `BUILD_INFO.macos` block, rebuilds
`SHA256SUMS.txt` (verifying existing Windows/Steam/Linux binary hashes
unchanged) and runs `audit_release.py --include-macos` (§15.5).

**Bundle name:** Godot's macOS exporter derives the app/executable/PCK name from
`project.godot` `application/config/name` (`Kitten Tower`); 4.7.2 has no
macOS product-name override. The exported bundle is therefore
`Kitten Tower.app` / `Contents/MacOS/Kitten Tower` / `Contents/Resources/Kitten
Tower.pck`. To ship `KittenTower.app`, rename all three consistently and patch
`Info.plist` `CFBundleExecutable`/`CFBundleName`/`CFBundleDisplayName`
(Godot's macOS binary finds its PCK by executable basename in
`Contents/Resources/`); the lead does this in the signing/packaging step.

### 15.3 Audit scope (`tools\audit_macos.py`)

Zip integrity + SHA-256; single `.app` bundle; `Info.plist` contract (bundle id
`com.kittentower.game`, 1.0.0, executable match, icon, min macOS versions,
category, high-res); `PkgInfo` / `PrivacyInfo.xcprivacy`; **Universal 2 Mach-O**
(`cafebabe` FAT with x86_64 `0x01000007` + arm64 `0x0100000c`, both valid 64-bit
Mach-O slices); `0755` executable bit preserved in the zip; custom `icon.icns`
matches `assets/icons/icon.icns`; **PCK audit** (client profile + owner-cat
requirements: body `.import`/imported `.scn`, `kitten_clean`, 14 skins,
`_legacy/` absent, root only `project.binary`, 0 forbidden tokens/reference
bleed); owner provenance (`assets/cats/kitten_body.glb` SHA-256 `9fa229fb…` ==
`_legacy/.../assets/kitten.glb`); raw-token scan of non-PCK zip members.
`audit_release.py --include-macos` folds this into the release audit and records
`macos.audited_zip` + `runtime_on_macos: unverified_no_mac_host`.

### 15.4 Current macOS artifacts (2026-12-21 08:44 UTC export)

| Artifact | Bytes | SHA-256 |
|---|---|---|
| `dist\macos\KittenTower.zip` (unsigned staging; lead signs/packages from this) | 115,004,528 | `4894516c3eb35ce8e8026900b02f0e25793cbe15359d4d05623ffb6b562f9f5e` |
| `Kitten Tower.app/Contents/MacOS/Kitten Tower` (in zip, mode 0755; FAT x86_64 87,186,640 B + arm64 82,920,128 B) | 170,132,160 | `—` (universal Mach-O) |
| `Kitten Tower.app/Contents/Resources/Kitten Tower.pck` (in zip; extracted `dist\coop\mac-audit\KittenTower.pck`) | 56,172,768 | `086da9c5df0a91e3187857519a730424da3195a72f0aa02aaeaf4ec376f0194a` |
| `Kitten Tower.app/Contents/Resources/icon.icns` (= `assets/icons/icon.icns`) | 258,452 | `59c86a28…` |

Bundle: `CFBundleIdentifier=com.kittentower.game`, `CFBundleShortVersionString=1.0.0`,
`CFBundleVersion=1.0.0`, `CFBundleExecutable=Kitten Tower`, `CFBundleSignature=KTTW`,
`LSApplicationCategoryType=public.app-category.games`,
`LSMinimumSystemVersionByArchitecture={arm64:"11.00", x86_64:"10.15"}`,
`NSHighResolutionCapable=true`. `MACOS_AUDIT PASS` and `PCK_AUDIT PASS` (668
entries, 56,106,546 B packed, root only `project.binary`, 0 violations/0
warnings; logs `redo-state\coop\mac-audit.*`, `pck-audit-macos.*`,
`mac-export-summary.json`).

**Install/Gatekeeper caveats (for README + release notes):** the exported app is
unsigned and not notarized (codesign disabled at export; lead ad-hoc signs
external with rcodesign — still not an Apple Developer ID/notarized build).
macOS Gatekeeper will warn on first launch; the lead's `.pkg`/installer script
is expected to clear quarantine (`xattr -dr com.apple.quarantine
/Applications/KittenTower.app`) or the user can right-click → Open / run
`xattr -dr com.apple.quarantine /Applications/KittenTower.app`. Built without a
Mac: **runtime on macOS is UNVERIFIED** until the owner/a Mac friend launches
it; the second-pass signature is structural only (rcodesign verification by
lead / `codesign --verify` on a Mac). Record both in `known_limits`.

### 15.5 Final signed macOS artifacts + manifest/BUILD_INFO (2026-12-21, lead-signed)

After the lead ad-hoc signed the renamed app (rcodesign 0.29.0), built the flat
`.pkg` (embala 0.17.1) and the final zip, `tools\package_macos.ps1` finalized the
release metadata **without rebuilding Windows/Steam/Linux binaries**:

| Final artifact (`dist\`) | Bytes | SHA-256 |
|---|---|---|
| `KittenTower-1.0.0-macOS-universal.pkg` (embala flat XAR; install-location `/Applications`; includes ad-hoc-signed `KittenTower.app`, preinstall/pkill, postinstall/xattr+codesign+touch) | 116,614,314 | `64d410710a34a17cbd3b79707e49e15f58713f497c0a6c94eb43c94dad94860f` |
| `KittenTower-1.0.0-macOS-universal.zip` (signed `KittenTower.app` + `Install KittenTower.command` 0755 + `READ-ME-Mac.txt` 0644) | 116,586,342 | `1e878aa1846d7979c2589541adf82445d5804030c8f08d8da397f28e0d38db80` |
| `macos\KittenTower.zip` (unsigned Godot staging reference: `Kitten Tower.app`, custom icon) | 115,004,528 | `4894516c3eb35ce8e8026900b02f0e25793cbe15359d4d05623ffb6b562f9f5e` |

- Signed bundle: `KittenTower.app` (renamed from `Kitten Tower.app`; Info.plist
  `CFBundleExecutable=KittenTower`, `CFBundleName/DisplayName="Kitten Tower"`,
  id/version/icon/minOS intact), executable 0755 (170,104,512 B, Universal 2
  x86_64+arm64, both slices ad-hoc signed, `_CodeSignature/CodeResources`
  present), PCK byte-identical to the audited macOS PCK
  (`086da9c5…`, 56,172,768 B).
- **`tools\audit_macos_pkg.py`** (new) + `redo-state\coop\mac-pkg-audit.log/.json`:
  `MACOS_PKG_AUDIT PASS` — parses XAR TOC (`Bom`, `PackageInfo`, `Distribution`,
  `Payload` gzip-cpio, `Scripts` gzip-cpio): identifier `com.kittentower.game`,
  version `1.0.0`, install-location `/Applications`, hostArchitectures
  `x86_64,arm64`, payload 13 entries / 7 files, modes (binary 0755; plist/pck/
  icon/CodeResources 0644; scripts 0755), hashes match `stage_manifest.json`,
  `CodeResources` parses (3 entries, covers binary+PCK), scripts safe
  (preinstall `pkill -x KittenTower`; postinstall `xattr -dr
  com.apple.quarantine` + `codesign --force --deep --sign -` + `touch`; hashes
  match `artifacts.json`), payload byte-identical to final zip app
  (`payload_matches_zip=True`), PCK audit PASS (668 entries, owner-cat ON).
  Lead log `redo-state/macos/pkg_verify.log` = `PKG_VERIFY PASS checks=30 fails=0`.
- **`tools\audit_macos.py`** on final zip (`mac-audit-final.log/.json`):
  `MACOS_AUDIT PASS` — renamed `KittenTower.app`, Universal 2 slices
  (x86_64 87,175,376 B + arm64 82,908,864 B), 0755 in zip, icon = custom,
  PCK `086da9c5…`, owner body `9fa229fb…` matches legacy source,
  `_CodeSignature/CodeResources` detected; codesign recorded as
  ad-hoc-signed-externally (structural only; rcodesign verify lead/Mac-side).
- **`tools\package_macos.ps1`** (new) — finalization helper: syncs root
  `RELEASE_NOTES.md` (now includes the macOS section, 11,555 B) and
  `THIRD_PARTY_NOTICES.txt` into `dist\windows`, `dist\steam`, `dist\macos`;
  runs both mac audits; writes `macos` block into `dist\BUILD_INFO.json` (+
  windows/steam/linux-server copies: pkg/zip/staging paths+bytes+sha256,
  `signed:"ad-hoc"`, `notarized:false`, `runtime_on_macos:"unverified_no_mac_host"`,
  `min_macos:{arm64:"11.00",x86_64:"10.15"}`, `bundle:"KittenTower.app"`, PCK
  hash, audits PASS); rewrites `dist\SHA256SUMS.txt` (**24 entries**, incl. pkg,
  final zip, staging zip + macos docs); verifies all Windows/Steam/Linux binary
  hashes unchanged; runs `audit_release.py --include-macos`.
- **Final release audit PASS**: `release-audit.log/.json` — 24/24 manifest
  verified, 0 violations, 0 warnings; PCK audits 667/667/675; owner-cat ON;
  `macos.audited_zip` = final zip pass=True; `macos.audited_pkg` = pkg pass=True
  (payload matches zip, ad-hoc, notarized=false, runtime=unverified).
  `mac-release-finalize-summary.json` holds the finalize summary.
- **Note on docs inside older Windows/ZIP/installer payloads:** loose copies
  `dist\windows\RELEASE_NOTES.md`, `dist\steam\RELEASE_NOTES.md`,
  `dist\macos\RELEASE_NOTES.md` carry the macOS section; the already-built
  Windows installer / windows ZIP / server ZIP internally embed the previous
  (fourth-pass) notes because Windows artifacts were intentionally not
  rebuilt. macOS section lives in root + loose copies + `BUILD_INFO.macos`.
- **Install steps (README/packaging):** *One file:* send
  `KittenTower-1.0.0-macOS-universal.pkg`; open it and Install (installs
  `/Applications/KittenTower.app`, clears quarantine and re-applies an ad-hoc
  signature in postinstall). *Zip alternative:* unzip, drag `KittenTower.app`
  to Applications (or run `Install KittenTower.command`); if Gatekeeper blocks
  first launch: right-click → Open, or `xattr -dr com.apple.quarantine
  /Applications/KittenTower.app`; ad-hoc signed = **not Developer ID / not
  notarized**. Minimum macOS: 11.0 Apple Silicon, 10.15 Intel.
- **Unverified:** runtime on macOS has not been executed here (no Mac host) —
  friend/owner launch test pending; rcodesign `verify` 0.29.0 has a known
  ad-hoc CMS bug (lead's `print-signature-info` shows both slices signed);
  `codesign --verify --deep --strict` on a Mac is the final signature check.
