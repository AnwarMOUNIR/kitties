# Kitten Tower — Release Notes

**Version 0.1.2** · Windows 10/11 (64-bit) · macOS (Universal 2: Apple Silicon + Intel) · Linux Desktop & Server (x86_64) · English / Français

Kitten Tower is a cozy, toy-sized climbing game: guide a tiny chibi cat across giant
household treasures, land softly on tactile props, collect coins, and outrun the rising
lava through eight themed corners of one endless tower. Take a break in four walkable
third-person lounges, dress your cat from twelve original costume sets, and keep
climbing — the tower never loads you out.

## What's new in v0.1.0 – v0.1.2

- **Multi-platform downloads (`v0.1.2`):** Kitten Tower now ships ready-to-run release packages for
  **Windows 10/11 x64** (`Setup.exe` installer + portable `.zip`), **macOS Universal 2** (`.pkg`
  installer + signed `.zip` for Apple Silicon & Intel), **Linux Desktop x86_64** playable client
  (`.zip` with executable `0755` permissions), and **Linux Headless Co-op Server** (`.zip`), with
  `SHA256SUMS.txt` and `BUILD_INFO.json`. Also rebalances back-lane platform spacing on the wider
  tower ring (fixing oversized back-lane jumps in Section 2+) and hardens the Windows GitHub
  Releases auto-updater so it strictly selects Windows packages on multi-platform releases.
- **Special playable Banana Cat (`v0.1.1`):** unlock **Banana Cat** (500 coins) — a special
  banana-suited kitten painted with crease-locked 3D vertex colors and glossy wet eyes. Banana Cat
  refuses to wear any other costumes (`Special cat · cannot wear costumes`), bringing the full cast
  to **15 cats** (13 playable + Pouf + Boiler Cat).
- **Refreshed downy-fur kitten model & 14 hand-painted coats (`v0.1.0`):** all 14 standard cats now
  use the clean, unstretched `kitten_recolored.glb` rig at uniform 0.82 m scale with freshly painted
  downy-fur textures, fur-matched eyelids, glossy dark obsidian-espresso eyes, and all 19 animation
  clips (including the 2.4 s Scuba dance).
- **Wardrobe & cosmetic polish (`v0.1.0`):** added fluffy **Chicken Wings** (Chicken Cozy set) and
  **Keynote Bow Tie** (Piano Player set); removed bulky front/shoulder straps from backpacks and the
  Cardboard Box shell; refined the Office Tie fit; added active-tab highlighting and **Try On /
  Equip → Remove** one-click toggles.
- **Tower, lounge & Home UI polish (`v0.1.0`):** removed pass-through perimeter wall ledges in the
  tower shaft so platforms sit ~0.42 m closer to the walls; streamlined Home to a single **Start
  Climb / Continue Climb** primary button; tidied Piano Den wall decor and music station shortcuts;
  added a lightweight **GitHub Releases auto-updater** for Windows standalone builds.

## Platform downloads & installation

### Windows 10/11 (64-bit)
- **Installer:** `KittenTower-0.1.2-Setup.exe` — per-user NSIS installer (EN/FR), Start Menu
  shortcut, clean uninstaller. Saves in `%APPDATA%\Godot\app_userdata\Kitten Tower` are preserved across upgrades
  and uninstall. Unsigned (Windows SmartScreen may ask for confirmation once: *More info → Run anyway*).
- **Portable ZIP:** `KittenTower-0.1.2-windows.zip` — unzip anywhere and run `KittenTower.exe`.
- **Auto-updates:** standalone Windows builds check GitHub Releases on launch (silent no-op if
  offline) and automatically download and restart when a newer release is published.

### macOS Universal 2 (Apple Silicon macOS 11+ & Intel macOS 10.15+)
- **Recommended `.pkg` installer:** `KittenTower-0.1.2-macOS-universal.pkg` — installs
  `KittenTower.app` into `/Applications`, clears the download quarantine flag, and re-applies a
  local ad-hoc signature in its postinstall script. Because the package is not notarized with a paid
  Apple Developer ID, approve Gatekeeper once on first open (**Control-click → Open**, or **System
  Settings → Privacy & Security → Open Anyway**, or
  `sudo installer -pkg KittenTower-0.1.2-macOS-universal.pkg -target /`).
- **Fallback `.zip`:** `KittenTower-0.1.2-macOS-universal.zip` — contains the ad-hoc signed
  `KittenTower.app`, `Install KittenTower.command` (`0755`), and `READ-ME-Mac.txt`.
- **macOS saves:** `~/Library/Application Support/Godot/app_userdata/Kitten Tower/`.

### Linux Desktop & Headless Server (x86_64)
- **Linux Desktop player:** `KittenTower-0.1.2-linux-x86_64.zip` — unzip and launch
  `./KittenTower.x86_64` (executable `0755` permissions are embedded in the ZIP; requires 64-bit
  Linux with a Vulkan-capable GPU driver under X11 or Wayland). Saves live in
  `~/.local/share/godot/app_userdata/Kitten Tower/`.
- **Linux Headless Co-op Server:** `KittenTower-0.1.2-linux-server.zip` — optional dedicated ENet
  room server (`./KittenTowerServer.x86_64 --headless -- --port 28700`); see `SERVER_README.txt`.

## Highlights

- **13 playable cats (15 total)** — 8 starters, 4 unlockable cats and special **Banana Cat**, plus
  Pouf the companion and Boiler Cat. Fourteen cats share the downy-fur kitten rig with distinct
  hand-painted coats (tabby, tuxedo, points, calico, bicolor, speckle, solid, retro, charcoal-copper)
  and signature personalities/meows/emotes, while Banana Cat sports a custom crease-locked 3D
  banana suit.
- **18 interactive prop families** across 8 themes (Toy Cupboard, Butter Bakery, Piano Loft,
  Kiwi Boba, Honey Keyboard, Candy Factory, Midnight Kitchen, Larry's Boiler) and 32 authored
  sections. Every landing has real contact audio and a tactile reaction: piano keys play;
  pop-it bubbles visibly **invert into concave dimples** and pop back out on the next pawstep;
  the cracked pink chocolate bar, wafer relay, snap-heart chocolate and butter crust really
  **crack, split, tumble and reveal hollows** with fair grace; soft butter, dough, gummy,
  boba/bee jellies and kiwi **squish under the cat's weight** and recover when it leaves;
  steam valves turn, plates slide.
- **One continuous, loading-free endless climb.** The tower streams its next platforms ahead
  of you as you climb and frees passed pads, props and bands below the rising lava; the route
  hugs the tower's edges and corners with **bigger landing decks** closer to the walls. Every
  porcelain safe pad is a real checkpoint. There is no loading screen anywhere in the game — the
  same world and cat keep climbing straight through theme and loop boundaries.
- **Quiet play HUD.** Routine pickups, pads, section clears and loop bonuses never spam bottom
  toasts; mid pads carry a diegetic CHECKPOINT plaque instead.
- **4 walkable lounges** — Warm Laundry, Rooftop Café, Aquarium and Piano Den — in true
  third-person with mouse/right-stick camera look, solid furniture and stations: treat counter,
  photo spot, mirror to the wardrobe, music corner and seats for pals.
- **Wardrobe & Shop** — 12 sets / 26 zero-power cosmetic pieces, 6 trails and unlockable cats, all
  bought with coins earned by climbing. Try any item on the live 3D cat before buying, toggle
  Try On / Equip / Remove cleanly, and buy pieces individually or at fixed bundle prices.
- **Original audio** — 255 synthesised cues across music, theme ambiences, meows, emotes, 175
  contact layers, effects and UI sounds. The default cat meow (Tigrou / companion Pouf) is now the
  polite single **mew** (`meow-04`); the earlier default chirp was retired after owner feedback.
- **Comfort & accessibility** — reduced effects, reduced motion, text sizing, camera
  sensitivity/invert, full mute and per-bus volume sliders, keyboard and controller support, EN/FR.

## Controls

Mouse or right stick turns the third-person camera directly (click view to recapture after alt-tab;
`V` / `R3` recenters behind the cat). `WASD`/arrows or left stick moves relative to the camera,
`Space`/`K` or `A` jumps (hold for height), `Shift` sprints, `Ctrl`/`C` or `B` crouches, `E`/`F` or
`X` interacts, `Q` meows, `R` opens the emote wheel, `F9` opens photo mode, `Esc`/`P` pauses.

## Known limitations

- **Cross-compiled macOS & Linux builds:** Windows 10/11 x64, macOS Universal 2 (arm64 + x86_64),
  Linux Desktop x86_64, and Linux Headless Server x86_64 are all exported from Godot 4.7.2's
  official templates and pass PCK/structural audits on the Windows release host, **but macOS and
  Linux binaries have not yet been runtime-verified on physical Mac/Linux hosts in this build
  environment**. The Windows installer is unsigned (SmartScreen may warn), and the macOS app is
  ad-hoc signed without paid Apple Developer ID notarization (Gatekeeper approval required on first
  launch).
- **Steam build:** the Steam preset is config-gated and fail-closed until owner AppID/depot
  credentials are supplied. The game is 100% playable offline without Steam.
- **Co-op scope:** rooms and shared run state use the included loopback/LAN ENet room service;
  public internet matchmaking, NAT traversal and remote live-avatar ghosting are not included.
- **Continuous climb & tactile props:** individual procedural prop-spawn frames can still cost a
  brief micro-hitch on slower machines while section boundary frames remain ~8–14 ms; soft-prop
  squish is whole-body compression/lean rather than per-paw heightfield.

## Credits

Design, code, 3D cat painting, procedural art direction and sound design: Kitten Tower team.
Engine: Godot 4.7.2 (MIT). Typefaces: Fredoka and Nunito (SIL Open Font License 1.1);
full notices in `THIRD_PARTY_NOTICES.txt`.

Thank you for climbing with us. Be gentle with the wax.
