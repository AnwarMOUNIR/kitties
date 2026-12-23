# Kitten Tower co-op room protocol v1

Authoritative 1–4 player private co-op rooms for Kitten Tower, built only on
Godot 4.7.2's native `ENetMultiplayerPeer` + reliable RPCs. No external
services, no hidden test issuers, no secrets or credentials.

| Piece | Path | Ships in |
|---|---|---|
| Shared protocol constants + pure validation | `game/coop/coop_protocol.gd` | client + server |
| Client adapter (shipping game-side class) | `game/coop/coop_client.gd` | client + server tests |
| Authoritative room rules (no network) | `server/coop_authority.gd` | Linux server only |
| Server node (`CoopNet`), ENet bind, RPCs, tick | `server/coop_server.gd` | Linux server only |
| Dev/staging launcher (`--script`) | `server/run_coop_server.gd` | source only |
| Exported Linux server entry scene (root node `CoopNet`) | `server/server_entry.tscn` | Linux server only |
| Loopback test (4 real clients vs real server) | `tests/coop_room_test.gd` | source only |

Client presets (`Windows Portable`, `Steam Windows`) exclude `server/*`; the
`Linux Server` preset sets `custom_features="coop_server"` and includes
`server/*` + `game/coop/*`. `core/app.gd` switches to
`res://server/server_entry.tscn` when `OS.has_feature("coop_server")` is true.

## 1. Transport and RPC layout

- Transport: `ENetMultiplayerPeer`, ENet reliable RPCs on the default channel.
  All messages are small `Dictionary` payloads (validated server-side; request
  size cap 1024 JSON chars / 12 keys).
- RPC node: named **`CoopNet`**, path relative to the `MultiplayerAPI` root.
  - Server: `/root/CoopNet` (default API root `/root`); root node of
    `server/server_entry.tscn` or added by `server/run_coop_server.gd`.
  - Game client: add the adapter as a **direct child of `SceneTree.root`** named
    `CoopNet` (`CoopClient.install(get_tree(), ...)` does this) so the RPC path
    is `CoopNet` on both ends.
- Server endpoint:
  - client → server: `coop_request(kind, payload)` — `@rpc("any_peer",
    "call_remote", "reliable")`; sender identity is always
    `multiplayer.get_remote_sender_id()`, never a payload field.
  - server → client: `coop_event(kind, payload)` — `@rpc("authority",
    "call_remote", "reliable")`; clients only accept events from the server.
- Protocol version: `PROTOCOL_VERSION = 1`. `create`, `join` and `resume` must
  include `"protocol": 1`; mismatch → error `protocol_mismatch`. Any request may
  include it; if present it must match.
- Request kinds: `ping`, `create`, `join`, `resume`, `leave`, `close`, `sync`,
  `progress`, `claim`, `release`. Unknown kinds / keys / wrong types are
  rejected (`unknown_request`, `invalid_request`).
- The server is authoritative for seats, host, state, claims and timers.
  Clients only send intents and render canonical room snapshots.

## 2. Room codes and loopback staging ports

- A room code is exactly **six uppercase hexadecimal characters**
  (`^[0-9A-F]{6}$`). Input is trimmed + uppercased; anything else is
  `invalid_code`. Valid-but-absent codes return `room_not_found`.
- **Hub mode (default, production-style):** one server binds `--port`
  (default `28700`) and hosts up to `--max-rooms` (default 32) rooms, each with
  its own code generated server-side from `Crypto.generate_random_bytes(3)`.
  Code collisions are retried; clients never choose codes in hub mode.
- **Loopback shard mode (local staging):** `--room-code <6 HEX>` binds one
  forced-code room on a deterministic loopback port derived from the code:

  ```
  port = 28700 + (int(code, 16) mod 1000)     # range 28700..29699
  ```

  `coop_protocol.gd::port_for_code()` implements the mapping; the client uses
  `connect_loopback(code)` to connect to `127.0.0.1:<mapped port>` and passes
  the code to `create_room(code)` / `join_room(code)`. A different code on that
  shard is rejected (`room_not_found`). This lets local staging run one server
  process per room, isolated by construction, without a directory service.
- Server logs mask codes (`****AB`) and never print tokens; the ready file
  contains only mode/port/bind/pid/timestamp. No full room code appears in
  server logs.

## 3. Seats, host, reconnect

- Max 4 seats per room (`MAX_PLAYERS = 4`). Each member gets a stable
  `player_id` (`p` + 8 hex), a slot `0..3` (lowest free), profile fields
  (`display_name` ≤ 20 chars, `cat_id`, `cosmetic_id` from `[a-z0-9-]` ids) and
  a private `resume_token` (128-bit random hex, returned only to that player in
  `welcome`, never included in room snapshots, broadcasts or logs).
- **Host:** the earliest-joined *connected* member (`host_player_id`); the
  snapshot marks each player with `is_host`. The host may `close` the room. A
  non-host `close` returns `not_host`.
- **Leave (`leave`):** removes the seat, releases its claims, promotes the next
  connected member if the host left, broadcasts the room; the leaver receives
  `left`. Leaving the last seat deletes the room.
- **Disconnect:** ENet `peer_disconnected` marks the seat disconnected
  (`connected=false`, `peer_id=0`), releases its claims immediately, migrates
  host duties immediately, and keeps the seat for `--reconnect-grace-ms`
  (default 30000; `0` removes the seat immediately). The room stays alive while
  at least one member exists; the ticker removes seats whose grace elapsed and
  deletes empty rooms.
- **Reconnect (`resume`):** a new transport connection sends
  `{protocol, code, player_id, resume_token}`. The token is compared in
  constant time; success re-binds the new peer to the same seat, rotates the
  token, recomputes host, returns `welcome` with `resumed=true` and broadcasts
  the room. Failure: `resume_denied` (bad seat/token or seat currently
  connected), `resume_expired`, `room_not_found`, `invalid_code`.
  The adapter supports explicit `disconnect_service(true)` + `resume_session()`
  and automatic reconnect with backoff after an unexpected transport drop.
- **Close (`close`):** host-only; removes the room, clears all mappings and sends
  `room_closed` (`reason: "host_closed"`) to every connected member. Peers stay
  connected and may create/join another room.
- **Host migration:** on host leave, host disconnect, grace expiry or resume of
  an earlier-joined member, `host_player_id` is recomputed as the earliest
  joined connected seat (or `""` when nobody is connected). The new host can
  `close` immediately.
- **Create/join errors:** `already_in_room`, `rooms_full`, `room_unavailable`,
  `room_not_found`, `room_full`, `invalid_code`, `invalid_profile`,
  `protocol_mismatch`, `not_in_room`.
- **Profile validation:** `display_name` is trimmed, control characters
  stripped, 1–20 chars; `cat_id` / `cosmetic_id` match `^[a-z0-9][a-z0-9-]{0,23}$`
  (`cosmetic_id` may be empty). Invalid → `invalid_profile`.

## 4. Room snapshot

Canonical `room` dictionary (sent in `welcome.room` and all `room` events):

```jsonc
{
  "code": "A1B2C3",
  "protocol": 1,
  "revision": 7,                     // increments on every applied change
  "max_players": 4,
  "host_player_id": "p1a2b3c4d",
  "state": {                         // shared climb state
    "section": 2,                    // 0..63, monotonic
    "checkpoint": 2,                 // 0..255, monotonic
    "coins": 35,                     // 0..99999
    "treats": ["cookie", "milk", "tart"]   // unique ids, max 32
  },
  "claims": {                        // active exclusive claims only
    "piano": {"player_id": "p1a2b3c4d", "expires_in_ms": 4210}
  },
  "players": [                       // sorted by slot
    {"player_id": "p1a2b3c4d", "slot": 0, "display_name": "Miette",
     "cat_id": "miette", "cosmetic_id": "hat-ribbon",
     "connected": true, "is_host": true}
  ]
}
```

Snapshots never contain `resume_token`, peer ids, IPs or server paths.

Client-adapter convenience: snapshots delivered to the game by
`coop_client.gd` (`get_room()`, `room_joined`, `room_updated`, `session_resumed`)
additionally carry `"you": <local player_id>` so UI can highlight the local
seat (e.g. `ui/rooms_screen.gd`'s "(You)" label); the server payload itself is
identical for every member and has no `you` field. Offline rooms include it too.

## 5. Shared climb state (`progress`)

Any connected member may report progress; the server merges it under these
rules (all fields optional, applied atomically after validating the whole
request):

| Field | Type | Rule | Error |
|---|---|---|---|
| `section` | int | `0..63`; at most `current + 1` per report; never decreases (a stale lower value is a no-op) | `progress_out_of_range` |
| `checkpoint` | int | `0..255`; at most `current + 1` per report; never decreases | `progress_out_of_range` |
| `coins_delta` | int | `0..25` per report; `coins + delta ≤ 99999` | `coins_out_of_range` |
| `treat` | string | `^[a-z0-9][a-z0-9-]{0,23}$`; unique in `treats`; max 32 | `invalid_treat`, `treat_already_taken`, `treat_limit` |

Unknown keys, wrong types/non-int numbers → `invalid_request`. A changed state
increments `revision` and broadcasts the room snapshot to every connected
member (`reason: "state"`). An unchanged report (e.g. stale section) sends the
snapshot only to the sender (`reason: "noop"`) and does not bump `revision`.
`sync` returns the current snapshot to the sender (`reason: "sync"`).

## 6. Prop / piano contention (`claim`, `release`)

Exclusive claims model "one cat interacts at a time" for any prop or piano
key:

- Prop id pattern: `^[a-z0-9][a-z0-9-]{0,31}(:[a-z0-9-]{1,20})?$`, e.g.
  `wrapped-butter`, `playable-piano`, `piano`, `piano:key-c4`. Distinct ids
  (e.g. different piano keys) are independent claims.
- `claim {prop, ttl_ms?}`: `ttl_ms` omitted/0 → server default
  (`--claim-ttl-ms`, 5000); positive values clamp to `[100, --max-claim-ttl-ms]`
  (10000); negative/non-int → `invalid_request`. Invalid prop id →
  `claim_result {ok:false, error:"invalid_prop"}`.
  - Unclaimed or expired → granted: `claim_result {ok:true, prop, holder:
    <player_id>, renewed:false, expires_in_ms}`; room snapshot broadcast
    (`reason:"claims"`).
  - Held by the same player → renewed (`renewed:true`, expiry extended).
  - Held by another player → denied: `claim_result {ok:false, error:
    "claim_conflict", holder:<holder player_id>, expires_in_ms}`.
- `release {prop}`: holder releases → `claim_result {ok:true, released:true}` +
  room broadcast; not held → `ok:true, released:false` (idempotent); held by
  another → `ok:false, error:"not_holder", holder`; malformed prop →
  `invalid_prop`. Non-members → error `not_in_room`.
- Expiry: claims carry a server-clock deadline (`expires_at_ms`); the server
  ticker (every 50 ms) sweeps expired claims and broadcasts the updated room.
  `claims` in snapshots expose only `player_id` + remaining `expires_in_ms`.
- Disconnect / leave immediately releases that player's claims so a dropped cat
  cannot keep the piano locked. Offline solo sessions implement the same rules
  locally (with local expiry sweep).
- `claim_result` is the claimant's direct outcome; the room snapshot (`room`
  event / `room_updated`) follows and is the canonical claim table for all
  clients (including the claimant).

## 7. Server → client events

| `kind` | Payload | Meaning |
|---|---|---|
| `welcome` | `{ok, protocol, code, player_id, resume_token, resumed, room}` | create/join/resume accepted; token is private to this client |
| `room` | `{room, reason}` | canonical snapshot; reason ∈ `member_joined`, `member_left`, `member_disconnected`, `resumed`, `state`, `claims`, `sync`, `noop`, `tick`, `member_removed` |
| `claim_result` | `{ok, prop, error?, holder?, renewed?, released?, expires_in_ms?}` | outcome of `claim`/`release` |
| `error` | `{ok:false, request, error}` | request rejected (also `rate_limited`, `request_too_large`) |
| `pong` | `{t, server_ms}` | reply to `ping {t}` |
| `left` | `{ok:true, code, reason:"left"}` | leave accepted |
| `room_closed` | `{ok:true, code, reason:"host_closed"}` | host closed the room |

## 8. Rate limits, validation, security model

- Per-peer sliding window: max 120 requests / 10 s and max 40 claim+release /
  10 s (`--` configurable in code constants). Excess → `error rate_limited`.
  Rate state is reset when the peer disconnects.
- Envelope: request must be a Dictionary, size ≤ 1024 JSON chars, ≤ 12 keys,
  keys limited to the kind's allow-list plus optional `protocol`; wrong types
  rejected; `progress` validates all fields before mutating.
- Malformed/oversized payloads are rejected before dispatch; server prints no
  payload dumps.
- **Security model (honest):** Lobby-style private rooms, not tournament-grade
  security. Room codes are access codes (six hex = 16.7M possibilities; they
  are not authentication). ENet traffic is not TLS-encrypted here; there are no
  accounts, passwords, purchases, chat or UGC. `resume_token` is a per-seat
  128-bit capability rotated on every resume and never broadcast. The server
  never trusts client-supplied identity, host status, coins or claims; clients
  cannot mutate another seat's progress beyond the validated shared-state rules.
- **Deployment:** default bind is `127.0.0.1` for staging. Exposing a port
  publicly (`--bind 0.0.0.0`) and hosting a production service are owner-only
  decisions; no production domain/credentials exist in this repository.
- **Offline fallback:** the client adapter always supports a local solo session
  (`start_offline()`), and when `enable_offline_fallback=true` it falls back to
  a clearly labelled offline room (`room.offline == true`, `room.code ==
  "OFFLINE"`) if the service is unreachable, the initial connection times out,
  or reconnect attempts are exhausted. Offline sessions use the same protocol
  validation rules locally and never pretend to be online. With fallback
  disabled the adapter reports state `unavailable` + `server_error(
  "service_unavailable")`; invalid codes / full rooms / bad resumes from a
  reachable server do **not** silently fall back — the caller gets the error.

## 9. Client adapter API (`game/coop/coop_client.gd`)

Install once in the game shell:

```gdscript
const CoopClient := preload("res://game/coop/coop_client.gd")
var coop = CoopClient.install(get_tree(), "Miette", "miette", "hat-ribbon")  # node name "CoopNet", child of /root
```

Config: `display_name`, `cat_id`, `cosmetic_id`, `enable_offline_fallback`
(default true), `auto_reconnect` (default true), `reconnect_attempts` (8),
`reconnect_delay_s` (0.5), `connect_timeout_s` (4.0).

Signals: `connection_state_changed(state)`, `room_joined(room)`,
`room_updated(room)`, `session_resumed(room)`, `room_left(reason)`,
`claim_result(result)`, `server_error(code, request)`,
`offline_started(reason)`, `reconnecting(attempt, max_attempts)`,
`pong_received(payload)`.

States: `idle`, `connecting`, `connected` (transport up, not in a room),
`in_room`, `reconnecting`, `offline`, `unavailable`, `disconnected`.

Methods: `connect_service(host, port)`, `connect_loopback(code)`,
`connect_and_create(host, port, code := "")`, `connect_and_join(host, port,
code)`, `create_room(code := "")`, `join_room(code)`, `leave_room()`,
`close_room()`, `request_sync()`, `report_progress(section := -1,
checkpoint := -1, coins_delta := 0, treat := "")`, `claim(prop, ttl_ms := 0)`,
`release(prop)`, `ping(t := 0)`, `disconnect_service(keep_resume := true)`,
`resume_session()`, `start_offline(reason := "manual")`,
`simulate_network_drop()` (staging/test helper). Getters: `is_in_room()`,
`is_host()`, `is_offline()`, `is_connected_to_service()`, `get_room()`,
`get_code()`, `get_player_id()`, `get_state()`, `get_claims()`,
`get_state_name()`, `get_last_error()`, `has_resume_session()`, `get_target()`.

Recommended room-screen flow: `connect_and_create(host, port)` or
`connect_and_join(host, port, code)` → wait for `room_joined` or
`server_error`; listen to `room_updated` for the lobby/climb state, `claim` /
`claim_result` for prop interaction, `offline_started` to show the clear
"Playing offline — co-op server unavailable" notice, and `room_left` to return
to the rooms menu. The server host/port are configuration values for the game
shell (local staging default `127.0.0.1:28700`); nothing is hardcoded to a
public endpoint.

## 10. Server CLI (`server/run_coop_server.gd` / exported Linux build)

```
# dev / staging (editor binary)
Godot --headless --path . --script res://server/run_coop_server.gd -- --port 28700

# exported Linux headless build (main scene = server_entry via coop_server feature)
./KittenTowerServer.x86_64 --headless -- --port 28700 --bind 0.0.0.0
```

Options after `--`: `--port <n>` (default 28700), `--bind <ip>` (default
`127.0.0.1`), `--room-code <6 HEX>` (loopback shard mode, binds
`28700 + code%1000`), `--max-rooms <n>` (32), `--claim-ttl-ms <n>` (5000),
`--max-claim-ttl-ms <n>` (10000), `--reconnect-grace-ms <n>` (30000),
`--ready-file <path>` (JSON readiness file for harnesses), `--log-requests`,
`--quiet`. Prints `COOP_SERVER_READY port=<p> bind=<ip> mode=<hub|shard>
protocol=1`; binding failure prints `COOP_SERVER_ERROR ...` and exits 2.

The exported Linux build runs `core/boot.tscn` → `core/app.gd`, which detects
`OS.has_feature("coop_server")` (set by the `Linux Server` preset's
`custom_features="coop_server"`) and switches to `res://server/server_entry.tscn`
(root node `CoopNet`) instead of building the game UI.

## 11. Verification

`tests/coop_room_test.gd` spawns the real server processes and runs 4 real
client adapters (each with its own `SceneMultiplayer` API + root path) over
loopback against them. Current result at project root: **118/118 checks PASS**
(`COOP_TEST PASS checks=118/118 duration_s=7.7`), logs in `redo-state/coop/`:

- `coop_room_test.log`, `coop_room_test_result.json`
- `server-hub.log`, `server-shard.log`, `server-entry.log` (+ `.ready.json`)

Phases: offline fallback + unavailable; hub mode (create/join/invalid
codes/full room/state validation/claims+TTL/2-room isolation/explicit seat
reconnect/auto-reconnect/host migration on leave and disconnect/host-only
close/rate limit); loopback shard mode (code→port mapping, forced-code room,
state/claims, wrong code); exported `server_entry.tscn` main-scene phase.
Forbidden-token, forbidden-path and reference-hash checks for the client and
server PCKs live in `tools/audit_pck.py` / `tools/audit_release.py`; the server
log is also asserted clean of script errors and full room codes.

Known limits: the Linux x86_64 server binary is exported and its PCK/entry
scene/loopback protocol are tested on Windows, but the Linux executable itself
has not been run on a Linux host (no WSL/Linux environment on this build
machine); real public-internet latency, NAT traversal, ENet encryption/TLS and
account identity are out of scope for this local staging layer and are recorded
as owner/deployment decisions.
