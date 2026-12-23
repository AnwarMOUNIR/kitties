# Kitten Tower — Release Notes

**Version 1.0.0** · Windows 10/11 (64-bit) · macOS (Universal 2: Apple Silicon + Intel) · English / Français

Kitten Tower is a cozy, toy-sized climbing game: guide a tiny chibi cat across giant
household treasures, land softly on tactile props, collect coins, and outrun the rising
lava through eight themed corners of one endless tower. Take a break in four walkable
third-person lounges, dress your cat from twelve original costume sets, and keep
climbing — the tower never loads you out.

## New: macOS Universal build (2026-12-21)

The same game now ships as a self-contained **macOS Universal 2 app** (`KittenTower.app`) for
both **Apple Silicon** (macOS 11 Big Sur or newer) and **Intel** (macOS 10.15 Catalina or newer).
It is the same 1.0.0 content/PCK as the Windows build (8 themes, 14 cats, all props, lounges,
co-op loopback rooms, EN/FR) inside Godot 4.7.2's Universal macOS template, with the Kitten Tower
icon and native `.pkg` installer.

- **Send Mac friends `KittenTower-1.0.0-macOS-universal.pkg`** — one file. Double-click, approve
  the unidentified-developer prompt if macOS shows it (Control-click → Open, or System Settings →
  Privacy & Security → Open Anyway; or `sudo installer -pkg KittenTower-1.0.0-macOS-universal.pkg -target /`).
  It installs `KittenTower.app` to `/Applications`, clears the download quarantine flag and
  re-applies a local ad-hoc signature in its postinstall script, then you launch it from Applications.
- **Fallback:** `KittenTower-1.0.0-macOS-universal.zip` contains the signed app, a
  `READ-ME-Mac.txt` and `Install KittenTower.command` (copies to `/Applications`, clears quarantine,
  re-signs locally, opens the game); `Install KittenTower.command` may need Control-click → Open.
- **Signing / Gatekeeper, honestly:** this is an independent self-published game. It is **ad-hoc
  signed** (rcodesign, both Universal slices) but **not signed with a paid Apple Developer ID and
  not notarized by Apple**, so macOS will ask for approval on first launch. Full step-by-step
  instructions are in `READ-ME-Mac.txt` (also bundled in the zip); the usual fix if an app says it
  is damaged is `xattr -dr com.apple.quarantine /Applications/KittenTower.app`. No runtime, no
  libraries, no developer tools need to be installed — the bundle is self-contained.
- **Build & verification:** exported with Godot 4.7.2's official macOS template (`macos.zip` from
  `Godot_v4.7.2-stable_export_templates.tpz`); bundle renamed to `KittenTower.app`, executable and
  PCK renamed to match, Info.plist `CFBundleExecutable=KittenTower`, id `com.kittentower.game`,
  version 1.0.0, Universal Mach-O (arm64 + x86_64), custom `icon.icns`, macOS PCK audited (668
  entries, root only `project.binary`, no legacy/reference/tests/tools, 14 skins, owner cat-body
  hash matched). Structural checks: zip Unix modes (0755 binary/scripts), pkg payload (13 files,
  0755 executable, 0644 resources), PackageInfo `/Applications`, pre/post-install scripts.
  **We have no Mac host in this build environment, so the app could not be launched/played on
  macOS here — runtime on a real Mac is unverified pending the owner or a friend's test.** The
  macOS PCK also packs `assets/icons/icon.icns` once (benign +258 KB).
- **macOS saves:** `~/Library/Application Support/Godot/app_userdata/Kitten Tower/` (profile.json,
  settings.cfg, photos/). Uninstall by dragging `/Applications/KittenTower.app` to the Trash.

## Highlights

- **12 playable original cats** — 8 starters and 4 bonus originals — plus Pouf the companion
  and Boiler Cat. All fourteen share the preserved Meshy kitten base and one clean tail each,
  and are built as distinct characters: different proportions, ruffs, cheek fluff, ear shapes
  and pattern-aware coats (tabby, tuxedo, points, calico, bicolor, speckle, solid, retro),
  each with a favourite prop, personality, meow and idle emote. Boiler Cat is now the same
  sooty charcoal-and-copper kitten rather than a separate design. The title scene stars a
  cleanly re-authored Scuba dance.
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
  hugs the tower's edges and corners with **bigger landing decks**, turning at the sides
  rather than running up the middle. Lava always rises behind you; every porcelain safe pad
  is a real checkpoint (respawn there, saved progress, Continue resumes there). There is no
  loading screen anywhere in the game, no fade, no pause and no level-finish wait — the same
  world and cat keep climbing straight through theme and loop boundaries, and wrapping
  around banks a loop bonus silently. The game boots straight to Home.
- **Quiet play HUD.** Routine pickups, pads, section clears and loop bonuses no longer pop
  toasts at the bottom of the screen; mid pads carry a diegetic CHECKPOINT plaque instead.
  Only a brief respawn note, the compact lava warning and a contextual lounge prompt remain.
- **4 walkable lounges** — Warm Laundry, Rooftop Café, Aquarium and Piano Den — in true
  third-person with mouse/right-stick camera look, solid furniture and stations: a treat
  counter, photo spot, mirror to the wardrobe, music corner and seats for pals.
- **Clean Blender-animatable cat rig.** The shared kitten has a re-exported rig with extra
  weighted knee/ankle and tail joints, an authored 2.4 s Scuba loop and a documented Blender
  source for adding future animations, while keeping the approved Meshy look and all skins.
  The Scuba loop now stretches the plush arms naturally: one paw physically cups the nose
  while the other arm bends with its paw in front of the chest/face, waving side to side.
- **Wardrobe & Shop** — 12 sets / 26 zero-power cosmetic pieces, 6 trails and bonus cats, all
  bought with coins earned by climbing. Pieces follow each cat's actual head, body and paw
  anchors so hats, packs, capes and booties sit on every cat and travel with its animations.
  Try any item on the live 3D cat before buying; buying and equipping are separate actions,
  and fixed bundle prices only ever grant missing pieces.
- **Original audio** — 256 cues: 6 music beds, 8 theme ambiences, 13 meows, 12 emotes,
  175 contact layers, 35 effects/loops and 7 UI sounds, built in-house.
- **Comfort & accessibility** — reduced effects, reduced motion, text sizing, camera
  sensitivity/invert, full mute and per-bus volume sliders, remappable-feel keyboard and
  controller support, EN/FR throughout.
- **Co-op Rooms** — create or join a private six-hex loopback room (authoritative room
  service included in the server build) and start a local climb with up to three pals.

## Getting started

- **Portable ZIP:** unzip anywhere and run `KittenTower.exe`.
- **Installer:** run the setup, choose a folder, launch from the Start Menu or desktop shortcut.
  Saves live in `%APPDATA%\Kitten Tower` and are preserved on upgrade/uninstall.
- **Controls:** mouse or right stick turns the third-person camera directly (standard
  look — no button to hold; click the view to re-capture after alt-tab, V recenters behind
  the cat). WASD/arrows or left stick moves relative to the camera, Space/A jumps (hold for
  height), Shift/RT sprints, E/X interacts, Q/meow button meows, Tab/emote button opens the
  emote wheel, F9/camera button for photo mode, Esc/Start pauses. In lounges, E/X uses the
  nearby station and Esc/Start leaves. All controls are also listed in the pause menu.

## Known limitations

- **Steam build:** the Steam preset is prepared and has no SDK secrets or AppID configured in
  this package; Steamworks features (achievements/cloud) are not active until the owner
  supplies credentials. The game is fully playable without Steam.
- **Co-op scope:** rooms and shared run state are provided by the included loopback server
  for staging/couch play; public internet matchmaking, NAT traversal and remote live-avatar
  ghosting are not included. Local pals in the climb and lounges run on one machine.
- **Audio:** cue liveness, bus routing and limiter are verified in-engine; the final
  human listening pass belongs to the owner.
- **Photos** are saved as PNGs under `%APPDATA%\Godot\app_userdata\Kitten Tower\photos` (or the
  sandboxed user data folder on portable runs) on Windows, and under
  `~/Library/Application Support/Godot/app_userdata/Kitten Tower/photos` on macOS.
- **Platforms:** Windows 10/11 64-bit player, **macOS Universal 2 player (Apple Silicon macOS 11+ /
  Intel macOS 10.15+)**, and a Linux headless co-op server are built. The Windows installer is
  unsigned (SmartScreen may warn); the macOS app is ad-hoc signed but not Developer-ID signed or
  notarized (Gatekeeper approval needed on first launch, see the macOS section above). The macOS
  build is cross-compiled on Windows and **runtime on a Mac is not yet verified** — structural,
  signature, pkg/zip and PCK audits pass, but launching/playing needs a real-Mac check.
- **Scuba dance:** a stylised chibi interpretation authored on the shared rig (one paw cups
  the nose; the other elbow stays low with the paw waving in front of the chest/face; splayed
  knee bounce, sway, tail wag); the plush arms stretch along the existing chain rather than
  bending like a human elbow. It is not motion-capture.
- **Continuous climb & tactile props:** the climb streams landings one section ahead in the
  same world (no handoff/loading); individual prop-build frames can still cost a brief hitch
  on slower machines (measured up to ~150 ms worst-case spawn frame against ~8–12 ms boundary
  frames in the automated run); soft-prop squish is whole-body compression/lean rather than
  per-paw heightfield; foam/toy and other non-breakable props only wobble/squish as described
  in-game. Loading screens were removed entirely in this pass.

## Cat body provenance

The shared 3D cat design is the owner's own preserved pre-redo Meshy kitten, reused as the
base. The third pass re-exported it as a clean animatable rig (same mesh, UVs, fur material and
one tail; extra knee/tail joints and a new Scuba action) and all 14 cats — including Boiler
Cat, now a charcoal-and-copper kitten — share that base with new original proportions, ruffs,
ear shapes and pattern skins. All other art, props, rooms, audio, UI and code were created
fresh for this release.

## Credits

Design, code, procedural art direction and sound design: original Kitten Tower team.
Engine: Godot 4.7.2 (MIT). Typefaces: Fredoka and Nunito (SIL Open Font License 1.1);
full notices in `THIRD_PARTY_NOTICES.txt`.

Thank you for climbing with us. Be gentle with the wax.
