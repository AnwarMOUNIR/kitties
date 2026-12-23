# Kitten Tower · UI design system

Source: house design system (`~/.dsh/design/DESIGN.template.md`) adapted to a cozy toy-room game, with the game's own art direction from `redo-state/style-lock.md`.

## One sentence

A cozy toy-shop interface for a tiny chibi cat climbing a giant ASMR tower: the 3D toy world is always the hero, the UI is warm cream paper, chunky rounded type and candy-coloured tokens with one obvious primary action per screen.

## Roles

- **Brand / primary:** `rose` `#E8577E` (active, primary buttons, brand mark). Hover `#F06B90`, pressed `#CC4166`.
- **Secondary accent:** `mint` `#3FB9A5` (lounge, success-adjacent, co-op) and `honey` `#F4B942` (coins, rewards, butter).
- **Neutrals (light):** `paper` `#FFF7EC`, `surface` `#FFFDF8`, `surface-alt` `#F8EBDD`, `ink` `#3B2A26`, `ink-soft` `#6E5A52`, `line` `#E7D5C4`.
- **Neutrals (dark / overlays):** `ink` `#231B2E` at 86% scrim for pause/overlays, `ink-2` `#32273F`, `paper-on-dark` `#FFF4E6`.
- **Semantic:** `success` `#2F9D74`, `warning` `#C77A12`, `danger` `#D4463F`, `info` `#3C7BC9`.
- **Themes** each carry their own 3D palette (`content/catalog.gd`); UI chrome stays on the cream/rose system so menus feel like one product across rooms.

## Type

- Display: **Fredoka** (OFL, `assets/fonts/Fredoka.ttf`) — game title, screen titles, big numbers.
- Body/UI: **Nunito** (OFL, `assets/fonts/Nunito.ttf`) — body, buttons, labels, captions.
- Scale (1080p base, scales with `Settings.text_scale`): 12 caption, 14 label, 16 body, 18 lead, 24 h3, 32 h2, 42 h1, 72 display. Body never below 16; buttons 20–24.

## Space, radius, elevation

- Spacing: 2, 4, 8, 12, 16, 24, 32, 40, 48, 64, 80 (8 px rhythm; 2/4 optical only). 1920×1080 layout uses a 12-column, 24 px gutter grid with 56 px outer margins.
- Radii: 8 inputs/tags, 16 buttons/panels, 24 cards, 999 pills. (Playful toy softness without pill-everything.)
- Elevation: paper cards use a soft warm shadow (`#5A3420` at 12–16%, y 6–14 px, blur 20–32) plus a 2 px `#FFEBD7` top highlight; no neon glow in UI.
- Focus: 3 px `#3C7BC9` ring + 2 px cream offset, always visible on keyboard/controller focus; focus never removed.

## Layout rules

- Every screen has one primary action and one obvious way back (`Esc` / `B` / visible Back pill).
- Menus overlay the live 3D diorama; a left or centred cream panel holds content; never cover the cat/prop hero completely.
- In-game HUD: none in normal play. Auto-fading toast for safe pad/coins (max 2.2 s), contextual prompt near interactables (one pill, bottom-centre), minimal Chase warning (shape + colour + text). Never debug text, FPS, or test labels.
- Controller prompts swap glyphs dynamically (`A`, `B`, `X`, `Y`, `LB`, `RB`, `Start`) and keyboard glyphs (`Enter`, `Esc`, `E`, `Q`, `R`).
- Safe area: 48 px margin; 9:16 capture preset must keep cat + next landing clear of UI; menus reflow at 1280×800 / 150% and 1280×720.

## States

Every button: normal, hover, focus-visible, pressed, disabled. Every offer: owned, locked (insufficient coins), previewable, purchased. Lists/async: loading (skeleton/spinner + text), empty (illustration + explanation + action), error (plain cause + Retry), success toast. Reduced motion: shorter fades, no bounce/stagger; reduced effects: no shake, no sparkle bursts, no lava shimmer.

## Distinctive rules (avoid generic AI look)

1. The 3D toy world supplies the decoration; UI uses one cream paper panel, one saturated rose primary button and generous space — no gradient-button grids, no three-column feature cards, no accent bar on every card.
2. Icons are a small hand-drawn vector set (paw, fish, heart, coin, door, music note, camera, controller) in a single stroke style; no emoji as UI icons.
3. Copy is short, warm, specific to the toy world; numbers are real game values only.
4. Dark overlays are ink-aubergine (not pure black) and only for pause/emote/purchase modals; the game's default UI is light cream.
