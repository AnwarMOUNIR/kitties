extends Node
## Kitten Tower content catalog — single source of truth for cats, props, themes,
## authored sections, lounges, costumes, treats, trails, audio ids and UI copy data.
## Runtime code reads this; evidence generation reads this too.

const VERSION := "0.1.2"
const SAVE_SCHEMA := 1
const CAT_HEIGHT := 0.82
const THEME_ORDER := ["toy-cupboard", "butter-bakery", "piano-loft", "kiwi-boba", "honey-keyboard", "candy-factory", "midnight-kitchen", "larrys-boiler"]
const LOUNGE_ORDER := ["warm-laundry", "rooftop-cafe", "aquarium", "piano-den"]
const EMOTE_IDS := ["wave", "spin", "sit", "clap", "keys", "pose", "stretch", "bow", "cheer", "groom", "sleepy", "meow"]
const EMOTE_KEYS := {
	"wave": "emote.wave", "spin": "emote.spin", "sit": "emote.sit", "clap": "emote.clap",
	"keys": "emote.keys", "pose": "emote.pose", "stretch": "emote.stretch", "bow": "emote.bow",
	"cheer": "emote.cheer", "groom": "emote.groom", "sleepy": "emote.sleepy", "meow": "emote.meow",
}
const TRAIL_ORDER := ["sparkle", "hearts", "flour", "bubbles", "honey", "steam"]
const TREAT_ORDER := ["plain-biscuit", "salmon-snack", "milk-drop", "butter-cookie", "kiwi-tart", "honey-bun", "boba-pudding"]
const PLATTER_ORDER := ["picnic-platter", "feast-platter"]

var CATS: Array = []
var CAT_BY_ID: Dictionary = {}
var PROP_FAMILIES: Array = []
var FAMILY_BY_ID: Dictionary = {}
var THEMES: Array = []
var THEME_BY_ID: Dictionary = {}
var SECTIONS: Array = []
var SECTION_BY_ID: Dictionary = {}
var LOUNGES: Array = []
var LOUNGE_BY_ID: Dictionary = {}
var COSTUME_SETS: Array = []
var COSTUME_PIECES: Array = []
var PIECE_BY_ID: Dictionary = {}
var SET_BY_ID: Dictionary = {}
var OFFERS: Array = []
var OFFER_BY_ID: Dictionary = {}
var TREATS: Array = []
var PLATTERS: Array = []
var TRAILS: Array = []
var TRAIL_BY_ID: Dictionary = {}

func _ready() -> void:
	_build_cats()
	_build_props()
	_build_themes()
	_build_sections()
	_build_lounges()
	_build_cosmetics()
	_build_economy()
	_build_catalog_hashes()

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func theme(id: String) -> Dictionary:
	return THEME_BY_ID.get(id, {})

func cat(id: String) -> Dictionary:
	return CAT_BY_ID.get(id, {})

func family(id: String) -> Dictionary:
	return FAMILY_BY_ID.get(id, {})

func section(id: String) -> Dictionary:
	return SECTION_BY_ID.get(id, {})

func lounge(id: String) -> Dictionary:
	return LOUNGE_BY_ID.get(id, {})

func section_index_by_id(id: String) -> int:
	for i in SECTIONS.size():
		if SECTIONS[i]["id"] == id:
			return i
	return 0

func theme_sections(theme_id: String) -> Array:
	var out: Array = []
	for s in SECTIONS:
		if s["theme"] == theme_id:
			out.append(s)
	return out

func all_playable_cats() -> Array:
	return CATS.filter(func(c): return c["kind"] in ["original", "bonus"])

func cat_meow_index(id: String) -> int:
	var c := cat(id)
	if c.is_empty():
		# Default voice = existing polite "mew" (meow-04); meow-01 chirp was retired 2026-12-31.
		return 4
	return int(c.get("meow_index", 4))

func meet_cat_for_unlock() -> String:
	return "mochi"

func section_lounge(section_idx: int) -> String:
	if section_idx < 0 or section_idx >= SECTIONS.size():
		return ""
	return str(SECTIONS[section_idx].get("lounge", ""))

func lounge_for_section(section_idx: int) -> String:
	# Optional lounge door on every second corner (even section indices).
	if section_idx % 2 == 1:
		return ""
	return LOUNGE_ORDER[(section_idx / 2) % LOUNGE_ORDER.size()]

func total_sections() -> int:
	return SECTIONS.size()

func next_section_index(idx: int) -> int:
	return (idx + 1) % SECTIONS.size()

func is_finale_section(idx: int) -> bool:
	return idx == SECTIONS.size() - 1

# ---------------------------------------------------------------------------
# Cats — 8 original + 4 bonus originals + companion + antagonist
# Coat fields are interpreted by game/cats/cat_builder.gd; markings are authored
# shapes (not noise) so every cat reads from front, 3/4 and the chase rear view.
# ---------------------------------------------------------------------------

func _build_cats() -> void:
	CATS = [
		{
			"id": "tigrou", "name": "Tigrou", "kind": "original", "meow": "mew", "meow_index": 4,
			"subtitle": "The Crayon Curious", "subtitle_fr": "Le curieux des crayons",
			"personality": "Gentle, inquisitive, always first to touch the wax.",
			"personality_fr": "Doux, curieux, toujours le premier à toucher la cire.",
			"signature_prop": "crayon-stair", "price": 0, "unlock": "starter", "accent": "#D9773F",
			"idle_emote": "wave", "body_scale": 1.0, "head_scale": 1.0,
			"coat": {
				"base": "#B36B3B", "stripe": "#3F2114", "cream": "#F4E2C8", "belly": "#F4E2C8",
				"nose": "#D9877F", "inner_ear": "#E9A693", "eye": "#C8933F", "eye2": "#C8933F",
				"pattern": "tabby", "dorsal": true, "flank_bands": true, "tail_rings": true,
				"forehead_m": true, "cheek_bars": true, "bib": true, "socks": true,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": false, "spots": "",
				"patches": [], "forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "ringed", "ears": "round", "ear_size": 1.0, "cheek_fluff": 0.45,
				"ruff": false, "stocky": false, "square_paws": false, "eye_size": 1.0, "eye_style": "round",
			},
		},
		{
			"id": "mochi", "name": "Mochi", "kind": "original", "meow": "chirp", "meow_index": 2,
			"subtitle": "The Bubble Hugger", "subtitle_fr": "L'amoureux des bulles",
			"personality": "Soft-spoken, round as a rice cake, pops bubbles paw by paw.",
			"personality_fr": "Discret, rond comme un mochi, il éclate les bulles patte par patte.",
			"signature_prop": "pop-it-panel", "price": 250, "unlock": "tutorial", "accent": "#7E93B8",
			"idle_emote": "wave", "body_scale": 1.02, "head_scale": 1.04,
			"coat": {
				"base": "#7B8CA4", "stripe": "#58677D", "cream": "#FBF5EC", "belly": "#FBF5EC",
				"nose": "#EE9AA5", "inner_ear": "#F4BFC5", "eye": "#6C8DB8", "eye2": "#6C8DB8",
				"pattern": "bicolor", "dorsal": false, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": true, "socks": true,
				"eye_patch": "left", "eye_patch_color": "#5F6E84", "blaze": true, "mask": true, "freckles": false, "spots": "",
				"patches": [], "forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "stub", "ears": "round", "ear_size": 0.95, "cheek_fluff": 0.8,
				"ruff": true, "stocky": true, "square_paws": false, "eye_size": 1.08, "eye_style": "round",
			},
		},
		{
			"id": "flocon", "name": "Flocon", "kind": "original", "meow": "squeak", "meow_index": 3,
			"subtitle": "The Snowy Snuggler", "subtitle_fr": "Le câlin des neiges",
			"personality": "Cozy snow kitten with a plush plume and a taste for kiwi.",
			"personality_fr": "Minou des neiges câlin, à la queue en panache et au goût pour le kiwi.",
			"signature_prop": "kiwi-cup", "price": 350, "unlock": "coins", "accent": "#9CC8E8",
			"idle_emote": "sleepy", "body_scale": 0.98, "head_scale": 1.0,
			"coat": {
				"base": "#F8FAFD", "stripe": "#B8D0E8", "cream": "#FFFFFF", "belly": "#FFFFFF",
				"nose": "#F0A6B2", "inner_ear": "#F6C6CE", "eye": "#5C8FC4", "eye2": "#5C8FC4",
				"pattern": "points", "dorsal": false, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": true, "socks": true,
				"eye_patch": "", "blaze": false, "mask": true, "freckles": false, "spots": "snow",
				"patches": [], "forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "plume", "ears": "round", "ear_size": 0.96, "cheek_fluff": 0.9,
				"ruff": true, "stocky": false, "square_paws": false, "eye_size": 1.04, "eye_style": "round",
			},
		},
		{
			"id": "button", "name": "Button", "kind": "original", "meow": "purr", "meow_index": 4,
			"subtitle": "The Polite Pianist", "subtitle_fr": "Le pianiste poli",
			"personality": "Tuxedo-perfect, taps out tunes one careful key at a time.",
			"personality_fr": "Impeccable en smoking, il joue ses airs touche par touche.",
			"signature_prop": "playable-piano", "price": 400, "unlock": "coins", "accent": "#59617A",
			"idle_emote": "bow", "body_scale": 0.98, "head_scale": 0.98,
			"coat": {
				"base": "#252733", "stripe": "#3C3F50", "cream": "#FBF7EF", "belly": "#FBF7EF",
				"nose": "#E9A0A0", "inner_ear": "#E9B8BE", "eye": "#5EA36D", "eye2": "#5EA36D",
				"pattern": "tuxedo", "dorsal": false, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": true, "socks": true,
				"eye_patch": "", "blaze": true, "mask": false, "freckles": false, "spots": "",
				"patches": [], "forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "stub", "ears": "upright", "ear_size": 1.02, "cheek_fluff": 0.3,
				"ruff": false, "stocky": false, "square_paws": false, "eye_size": 1.0, "eye_style": "round",
			},
		},
		{
			"id": "citron", "name": "Citron", "kind": "original", "meow": "happy", "meow_index": 5,
			"subtitle": "The Sunny Side-Hopper", "subtitle_fr": "Le sautilleur du soleil",
			"personality": "Ginger spark, freckled cheeks, bounces sideways for joy.",
			"personality_fr": "Étincelle gingembre aux joues tachetées, il sautille de côté par plaisir.",
			"signature_prop": "gummy-wafer-buttons", "price": 300, "unlock": "coins", "accent": "#F2A33C",
			"idle_emote": "cheer", "body_scale": 0.96, "head_scale": 1.02,
			"coat": {
				"base": "#F0A244", "stripe": "#B85F1E", "cream": "#FFF0D2", "belly": "#FFF0D2",
				"nose": "#EA8D7C", "inner_ear": "#F6BFA0", "eye": "#86A03C", "eye2": "#86A03C",
				"pattern": "tabby", "dorsal": true, "flank_bands": true, "tail_rings": true,
				"forehead_m": true, "cheek_bars": true, "bib": true, "socks": true,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": true, "spots": "",
				"patches": [], "forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "tuft", "ears": "tuft", "ear_size": 1.04, "cheek_fluff": 0.5,
				"ruff": false, "stocky": false, "square_paws": false, "eye_size": 1.02, "eye_style": "round",
			},
		},
		{
			"id": "ombre", "name": "Ombre", "kind": "original", "meow": "yowl", "meow_index": 6,
			"subtitle": "The Midnight Sweet Tooth", "subtitle_fr": "Le gourmand de minuit",
			"personality": "Spooky-cute charcoal kitten, gold eyes, tiny fang, never skips dessert.",
			"personality_fr": "Chaton charbon mignon-frimousse, yeux d'or, petite croc, jamais sans dessert.",
			"signature_prop": "heart-chocolate-crack", "price": 500, "unlock": "coins", "accent": "#7B5AA0",
			"idle_emote": "pose", "body_scale": 0.97, "head_scale": 1.05,
			"coat": {
				"base": "#3A3346", "stripe": "#6A5588", "cream": "#F2E4DA", "belly": "#5A4A6E",
				"nose": "#E3A0B0", "inner_ear": "#7D6694", "eye": "#F3C04B", "eye2": "#F3C04B",
				"pattern": "solid", "dorsal": true, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": false, "socks": true,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": false, "spots": "",
				"patches": [], "forehead_square": false, "fang": true, "visor": false, "vent_cheeks": false,
				"tail_type": "wispy", "ears": "round", "ear_size": 1.06, "cheek_fluff": 0.62,
				"ruff": false, "stocky": false, "square_paws": false, "eye_size": 1.12, "eye_style": "wide",
			},
		},
		{
			"id": "miette", "name": "Miette", "kind": "original", "meow": "trill", "meow_index": 7,
			"subtitle": "The Butter Belle", "subtitle_fr": "La belle au beurre",
			"personality": "Cream longhair who preens, crinkles wrappers and loves a flaky crust.",
			"personality_fr": "Longue fourrure crème qui se lisse, froisse les emballages et adore le feuilleté.",
			"signature_prop": "wrapped-butter", "price": 350, "unlock": "coins", "accent": "#EBC8A2",
			"idle_emote": "groom", "body_scale": 1.0, "head_scale": 1.0,
			"coat": {
				"base": "#F4E2C8", "stripe": "#E8B49A", "cream": "#FFF8EA", "belly": "#FFF8EA",
				"nose": "#EE9BA6", "inner_ear": "#F6C4B0", "eye": "#7D9BC2", "eye2": "#7D9BC2",
				"pattern": "solid", "dorsal": false, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": true, "socks": true,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": false, "spots": "",
				"patches": [], "forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "plume", "ears": "round", "ear_size": 0.94, "cheek_fluff": 1.0,
				"ruff": true, "stocky": false, "square_paws": false, "eye_size": 1.04, "eye_style": "round",
			},
		},
		{
			"id": "pistache", "name": "Pistache", "kind": "original", "meow": "cluck", "meow_index": 8,
			"subtitle": "The Calico Tornado", "subtitle_fr": "Le tourbillon calico",
			"personality": "Patchwork calico with mismatched ears, a crook tail and zero patience for lids.",
			"personality_fr": "Calico en patchwork, oreilles dépareillées, queue tordue et zéro patience pour les couvercles.",
			"signature_prop": "wooden-close-shell", "price": 450, "unlock": "coins", "accent": "#E77C55",
			"idle_emote": "spin", "body_scale": 1.06, "head_scale": 1.0,
			"coat": {
				"base": "#F8F2E9", "stripe": "#D97A3F", "cream": "#FFFBF4", "belly": "#FFFBF4",
				"nose": "#EE9AA5", "inner_ear": "#F4BFC5", "eye": "#6E9A45", "eye2": "#B98A2E",
				"pattern": "calico", "dorsal": false, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": true, "socks": true,
				"eye_patch": "left", "eye_patch_color": "#D97A3F", "blaze": true, "mask": false, "freckles": false, "spots": "",
				"patches": [
					{"part": "back_left", "color": "#4B342C"},
					{"part": "haunch_right", "color": "#D97A3F"},
					{"part": "ear_l", "color": "#D97A3F"},
					{"part": "ear_r", "color": "#4B342C"},
				],
				"forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "crook", "ears": "round", "ear_size": 1.0, "cheek_fluff": 0.55,
				"ruff": false, "stocky": true, "square_paws": false, "eye_size": 1.04, "eye_style": "round",
			},
		},
		{
			"id": "msemen-kitty", "name": "Msemen Kitty", "kind": "bonus", "meow": "grumble", "meow_index": 9,
			"subtitle": "The Flaky Fold", "subtitle_fr": "Le feuilleté plié",
			"personality": "Golden layered pastry tabby with toasted edges, sesame freckles and square paws.",
			"personality_fr": "Tabby feuilleté doré, bords grillés, taches de sésame et pattes carrées.",
			"signature_prop": "dough-rolling-pin", "price": 550, "unlock": "coins", "accent": "#D8A657",
			"idle_emote": "stretch", "body_scale": 1.04, "head_scale": 0.98,
			"coat": {
				"base": "#D9A154", "stripe": "#9A5E25", "cream": "#F9E8BF", "belly": "#F9E8BF",
				"nose": "#D88A78", "inner_ear": "#EAC28E", "eye": "#C99846", "eye2": "#C99846",
				"pattern": "tabby", "dorsal": true, "flank_bands": true, "tail_rings": true,
				"forehead_m": false, "cheek_bars": true, "bib": true, "socks": true,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": true, "spots": "sesame",
				"patches": [], "forehead_square": true, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "ringed", "ears": "round", "ear_size": 0.94, "cheek_fluff": 0.55,
				"ruff": false, "stocky": true, "square_paws": true, "eye_size": 1.0, "eye_style": "round",
			},
		},
		{
			"id": "couscous-cat", "name": "Couscous Cat", "kind": "bonus", "meow": "gurgle", "meow_index": 10,
			"subtitle": "The Golden Grain", "subtitle_fr": "Le grain doré",
			"personality": "Sandy semolina coat with grain speckles, big round ears and a tufty tail.",
			"personality_fr": "Pelage semoule sablée aux grains mouchetés, grandes oreilles rondes et queue en touffe.",
			"signature_prop": "honeycomb-keys", "price": 550, "unlock": "coins", "accent": "#E9C36A",
			"idle_emote": "cheer", "body_scale": 1.0, "head_scale": 1.02,
			"coat": {
				"base": "#E8C98C", "stripe": "#C99B55", "cream": "#FFF6E2", "belly": "#FFF6E2",
				"nose": "#E7A08E", "inner_ear": "#F2CEAA", "eye": "#8A9A3A", "eye2": "#8A9A3A",
				"pattern": "speckle", "dorsal": false, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": true, "socks": true,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": true, "spots": "grain",
				"patches": [], "forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "tuft", "ears": "big_round", "ear_size": 1.12, "cheek_fluff": 0.72,
				"ruff": true, "stocky": false, "square_paws": false, "eye_size": 1.06, "eye_style": "round",
			},
		},
		{
			"id": "microwave-kitty", "name": "Microwave Kitty", "kind": "bonus", "meow": "beep", "meow_index": 11,
			"subtitle": "The Retro Warm-Up", "subtitle_fr": "Le réchauffeur rétro",
			"personality": "Retro silver-and-charcoal oddity with a mint display visor, vent cheeks and a cord tail.",
			"personality_fr": "Curiosité rétro argent et charbon, visière menthe, joues à ailettes et queue en cordon.",
			"signature_prop": "midnight-appliances", "price": 600, "unlock": "coins", "accent": "#A9B4C2",
			"idle_emote": "pose", "body_scale": 1.02, "head_scale": 1.0,
			"coat": {
				"base": "#B9C2CC", "stripe": "#4B5262", "cream": "#E8EDF2", "belly": "#8E98A6",
				"nose": "#9BA5B2", "inner_ear": "#77808F", "eye": "#8BF0D0", "eye2": "#8BF0D0",
				"pattern": "retro", "dorsal": false, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": false, "socks": true,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": false, "spots": "",
				"patches": [], "forehead_square": false, "fang": false, "visor": true, "vent_cheeks": true,
				"tail_type": "cord", "ears": "upright", "ear_size": 0.96, "cheek_fluff": 0.3,
				"ruff": false, "stocky": true, "square_paws": false, "eye_size": 1.0, "eye_style": "display",
			},
		},
		{
			"id": "boba-cat", "name": "Boba Cat", "kind": "bonus", "meow": "hum", "meow_index": 12,
			"subtitle": "The Sleepy Pearl", "subtitle_fr": "La perle somnolente",
			"personality": "Taro-lavender dreamer dotted with dark pearls, a cup tail and sleepy eyes.",
			"personality_fr": "Rêveur taro-lavande constellé de perles sombres, queue en tasse et yeux mi-clos.",
			"signature_prop": "boba-jelly", "price": 550, "unlock": "coins", "accent": "#B48ADF",
			"idle_emote": "sleepy", "body_scale": 1.03, "head_scale": 1.02,
			"coat": {
				"base": "#B58BD9", "stripe": "#3B2748", "cream": "#F8EADB", "belly": "#F8EADB",
				"nose": "#E9A0B0", "inner_ear": "#DDBCF0", "eye": "#9C7FD6", "eye2": "#9C7FD6",
				"pattern": "solid", "dorsal": false, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": true, "socks": true,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": false, "spots": "pearl",
				"patches": [], "forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "cup", "ears": "round", "ear_size": 1.0, "cheek_fluff": 0.68,
				"ruff": false, "stocky": true, "square_paws": false, "eye_size": 1.0, "eye_style": "sleepy",
			},
		},
		{
			"id": "banana-cat", "name": "Banana Cat", "kind": "bonus", "meow": "chirp", "meow_index": 3,
			"subtitle": "The Unpeelable Legend", "subtitle_fr": "La légende inépluchable",
			"personality": "A special banana-suited kitten. Refuses to wear any other costumes.",
			"personality_fr": "Un chaton spécial en costume de banane. Refuse de porter tout autre déguisement.",
			"signature_prop": "soft-pop-tiles", "price": 500, "unlock": "coins", "accent": "#FFE047",
			"idle_emote": "spin", "body_scale": 1.0, "head_scale": 1.0,
			"no_cosmetics": true,
			"custom_glb": "res://assets/cats/banana_cat.glb",
			"coat": {
				"base": "#FFE047", "stripe": "#D9A826", "cream": "#FFF7D6", "belly": "#FFF7D6",
				"nose": "#F29EA6", "inner_ear": "#F7C5CC", "eye": "#2B1E18", "eye2": "#2B1E18",
				"pattern": "solid", "dorsal": false, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": false, "socks": false,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": false, "spots": "",
				"patches": [], "forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "plump", "ears": "round", "ear_size": 1.0, "cheek_fluff": 0.5,
				"ruff": false, "stocky": true, "square_paws": false, "eye_size": 1.0, "eye_style": "round",
			},
		},
		{
			"id": "companion", "name": "Pouf", "kind": "companion", "meow": "mew", "meow_index": 4,
			"subtitle": "Your Tiny Shadow", "subtitle_fr": "Votre petite ombre",
			"personality": "A pocket-sized cream-and-peach pal who follows you around the tower and lounges. Can wear any owned cat's look.",
			"personality_fr": "Un minuscule compagnon crème et pêche qui vous suit dans la tour et les salons. Peut prendre l'apparence de n'importe quel chat possédé.",
			"signature_prop": "", "price": 0, "unlock": "starter", "accent": "#F4C9A8",
			"idle_emote": "wave", "body_scale": 0.9, "head_scale": 1.06,
			"coat": {
				"base": "#F4D8BC", "stripe": "#E8B49A", "cream": "#FFF7EA", "belly": "#FFF7EA",
				"nose": "#EE9BA6", "inner_ear": "#F6C4B0", "eye": "#6E5B4A", "eye2": "#6E5B4A",
				"pattern": "solid", "dorsal": false, "flank_bands": false, "tail_rings": false,
				"forehead_m": false, "cheek_bars": false, "bib": true, "socks": true,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": false, "spots": "",
				"patches": [], "forehead_square": false, "fang": false, "visor": false, "vent_cheeks": false,
				"tail_type": "plume", "ears": "round", "ear_size": 0.96, "cheek_fluff": 0.72,
				"ruff": true, "stocky": false, "square_paws": false, "eye_size": 1.12, "eye_style": "round",
			},
		},
		{
			"id": "boiler-cat", "name": "Boiler Cat", "kind": "antagonist", "meow": "yowl", "meow_index": 6,
			"subtitle": "The Furnace Fussbudget", "subtitle_fr": "Le grincheux du fourneau",
			"personality": "Sooty charcoal-and-copper tabby who guards the boiler door, keeps the furnace puffing and grumbles at every climb.",
			"personality_fr": "Chat tabby charbon et cuivre, gardien de la porte de la chaudière : il fait ronfler le fourneau et bougonne à chaque ascension.",
			"signature_prop": "boiler-steam-valves", "price": 0, "unlock": "antagonist", "accent": "#D2493B",
			"idle_emote": "pose", "body_scale": 1.03, "head_scale": 1.0,
			"coat": {
				"base": "#2F2B34", "stripe": "#CF6A34", "cream": "#F4E5CF", "belly": "#5B4742",
				"nose": "#DA9382", "inner_ear": "#9E6B59", "eye": "#FF9A3C", "eye2": "#FF9A3C",
				"pattern": "tabby", "dorsal": true, "flank_bands": true, "tail_rings": true,
				"forehead_m": true, "cheek_bars": true, "bib": true, "socks": true,
				"eye_patch": "", "blaze": false, "mask": false, "freckles": false, "spots": "",
				"patches": [], "forehead_square": false, "fang": true, "visor": false, "vent_cheeks": false,
				"tail_type": "crook", "ears": "round", "ear_size": 1.0, "cheek_fluff": 0.28,
				"ruff": false, "stocky": true, "square_paws": false, "eye_size": 1.0, "eye_style": "wide",
			},
		},
	]
	CAT_BY_ID.clear()
	for c in CATS:
		CAT_BY_ID[c["id"]] = c

# ---------------------------------------------------------------------------
# Prop families — 18 interactive families, 36+ variants
# ---------------------------------------------------------------------------

func _build_props() -> void:
	PROP_FAMILIES = [
		{
			"id": "wrapped-butter", "name": "Wrapped Butter Slab", "theme": "butter-bakery", "themes": ["butter-bakery"],
			"variants": ["butter-stair-slab", "cracked-butter-island", "wrapper-bridge-wedge", "butter-tower-stack"],
			"interaction": "Paper crinkle on every pawstep; brittle crust flakes chip off and persist on the top; butter core yields 3 cm and recovers. Safe walkable top.",
			"sound": "paper crinkle, brittle crust flake, soft pat",
			"events": {"step": "crinkle", "land": "flake", "extra": "pat"},
			"signature_cats": ["miette"],
		},
		{
			"id": "dough-rolling-pin", "name": "Dough & Rolling Pin", "theme": "butter-bakery", "themes": ["butter-bakery"],
			"variants": ["croissant-switchback", "rolling-pin-bridge", "proofing-dough-pads"],
			"interaction": "Flaky croissant crumbs and a flour puff on landing; soft dough pads squish and recover; rolling-pin wood knock plus a slow roller creak. Safe support.",
			"sound": "flaky crumble, dough squish, rolling-pin wood knock and creak",
			"events": {"step": "crumble", "land": "crumble", "extra": "dough", "wood": "wood"},
			"signature_cats": ["msemen-kitty"],
		},
		{
			"id": "gummy-wafer-buttons", "name": "Gummy, Wafer & Candy Buttons", "theme": "candy-factory", "themes": ["candy-factory"],
			"variants": ["gummy-bounce-pad", "wafer-collapse-relay", "candy-button-belt", "sprinkle-raft"],
			"interaction": "Gummy pads squish and spring back with a gentle boing; wafer slabs crack locally with crisp crumbs; candy buttons pop and click; the belt's sprinkles travel predictably. No forced launches.",
			"sound": "gummy squish/boing, wafer crisp crack, candy button pop",
			"events": {"step": "squish", "land": "wafer", "extra": "click"},
			"signature_cats": ["citron"],
		},
		{
			"id": "heart-chocolate-crack", "name": "Heart Chocolate Box & Cracked Pink Bar", "theme": "candy-factory", "themes": ["candy-factory", "midnight-kitchen"],
			"variants": ["heart-box-landing-pad", "crackable-pink-bar", "chocolate-bonbon-stair", "foil-tray"],
			"interaction": "Foil rustle and candy clink on the heart box; pink bar shows hairline cracks, widens with a warning creak and fair 3 s grace before support drops; crumbles persist. Heart pad is always a safe landing.",
			"sound": "foil rustle, chocolate snap, hairline crackle, low warning creak",
			"events": {"step": "foil", "land": "snap", "extra": "creak", "warn": "warn"},
			"signature_cats": ["ombre"],
		},
		{
			"id": "playable-piano", "name": "Playable Piano", "theme": "piano-loft", "themes": ["piano-loft"],
			"variants": ["one-octave-bridge", "two-octave-climb", "black-key-crossing", "turnaround-pad"],
			"interaction": "Each white/black key is real support that depresses under the paw and springs back on departure, playing an original note. Walking registers notes (not only landings); polyphony capped.",
			"sound": "felt thump, clean original piano note per key, key release click",
			"events": {"step": "click", "note": "note", "release": "click"},
			"signature_cats": ["button"],
		},
		{
			"id": "giant-keyboard", "name": "Giant Computer Keyboard", "theme": "piano-loft", "themes": ["piano-loft", "honey-keyboard", "toy-cupboard"],
			"variants": ["letter-key-bridge", "full-keyboard-bed", "spacebar-enter-step", "arrow-key-stairs"],
			"interaction": "Chunky PBT keycaps dip with a soft click and spring back; each key has an original letter legend and a distinct click pitch; spacebar/Enter respond across their full extent. Real key supports, case walk is distinct.",
			"sound": "keycap click, soft release, low case thock",
			"events": {"step": "click", "note": "note", "release": "click"},
			"signature_cats": [],
		},
		{
			"id": "rainbow-xylophone", "name": "Rainbow Xylophone", "theme": "toy-cupboard", "themes": ["toy-cupboard", "piano-loft"],
			"variants": ["xylophone-bridge", "xylophone-stair", "split-high-low-scales", "rainbow-arch"],
			"interaction": "Individual rainbow bars depress under real feet and play an original warm mallet note on entry, releasing on departure; frame thunks on edges. Gaps in the frame are real or bridged; full-instrument read.",
			"sound": "warm mallet bar note per pitch, wooden frame thunk, pegs rattle",
			"events": {"step": "thunk", "note": "bar", "release": "thunk"},
			"signature_cats": [],
		},
		{
			"id": "crayon-stair", "name": "Crayon Stair", "theme": "toy-cupboard", "themes": ["toy-cupboard"],
			"variants": ["crayon-stair", "crayon-seesaw-log", "crayon-cluster-crossing", "upright-crayon-forest"],
			"interaction": "Paper sleeve rustles, brittle wax crust chips off under paws and persists, waxy core indents and recovers. Conical tips, double bands and original PAW & WAX sleeve print read instantly.",
			"sound": "paper sleeve crinkle, brittle wax chip, waxy soft thud",
			"events": {"step": "crinkle", "land": "chip", "extra": "wax"},
			"signature_cats": ["tigrou"],
		},
		{
			"id": "pop-it-panel", "name": "Pop-It Panel", "theme": "toy-cupboard", "themes": ["toy-cupboard"],
			"variants": ["pop-it-stair-panel", "pop-it-bridge", "pop-it-wheel-arch"],
			"interaction": "21 rainbow silicone bubbles across 7 columns; stepping or landing inverts each bubble with a soft silicone pop and it stays pressed for the loaded section. Frame/strip is the stable support; no hidden fill.",
			"sound": "soft silicone pop/thock per bubble, tiny spring-back tick",
			"events": {"pop": "pop", "step": "pop"},
			"signature_cats": ["mochi"],
		},
		{
			"id": "wooden-close-shell", "name": "Wooden Close-Shell", "theme": "toy-cupboard", "themes": ["toy-cupboard"],
			"variants": ["closing-shell-pad", "stacked-double-shell", "shell-and-disc-path"],
			"interaction": "Two shallow scalloped rainbow-wood halves with a brass hinge; landing on the shallow upper lid creaks and settles it closed, carrying the cat; stays closed while loaded; approaching the underside cannot close it.",
			"sound": "hollow wood knock, hinge creak, soft closing knock",
			"events": {"step": "knock", "land": "creak", "close": "close"},
			"signature_cats": ["pistache"],
		},
		{
			"id": "rainbow-discs-planks", "name": "Rainbow Wood Discs & Planks", "theme": "toy-cupboard", "themes": ["toy-cupboard"],
			"variants": ["disc-stack", "round-disc-crossing", "rainbow-plank-stair", "half-disc-turn"],
			"interaction": "Thick painted discs and rounded planks with concentric ring grain; landing gives a hollow wood thunk and a subtle rock/wobble visual while collision stays stable; rims contrast for edge reading.",
			"sound": "deep hollow wood thunk, subtle wobble creak, painted rim knock",
			"events": {"step": "thunk", "land": "thunk", "extra": "knock"},
			"signature_cats": [],
		},
		{
			"id": "kiwi-cup", "name": "Kiwi Cup & Slice", "theme": "kiwi-boba", "themes": ["kiwi-boba"],
			"variants": ["kiwi-cup", "kiwi-wedge-ramp", "kiwi-slice-raft", "kiwi-skin-step"],
			"interaction": "Halved kiwi cups with green flesh, pale core, black seed rings and fuzzy brown skin; soft flesh dimples, seeds rattle and skin crust cracks locally while collision stays safe. Glass edge clinks.",
			"sound": "soft flesh squish, seed rattle, wet glass clink, skin crust crackle",
			"events": {"step": "flesh", "land": "seeds", "extra": "glass"},
			"signature_cats": ["flocon"],
		},
		{
			"id": "boba-jelly", "name": "Boba Jelly & Pearls", "theme": "kiwi-boba", "themes": ["kiwi-boba"],
			"variants": ["pearl-jelly-pad", "boba-cup", "pearl-pool-bridge", "sparkling-jelly-steps"],
			"interaction": "Clear lavender gel pads with translucent dark pearls; feet sink ~4 cm visually while speed and tuning are unchanged; pearls tremble then settle, gel boings, sparkles respect reduced effects.",
			"sound": "gel boing/squelch, soft pearl clinks, sparkle shimmer",
			"events": {"step": "boing", "land": "clink", "extra": "sparkle"},
			"signature_cats": ["boba-cat"],
		},
		{
			"id": "honeycomb-keys", "name": "Honeycomb Keys", "theme": "honey-keyboard", "themes": ["honey-keyboard"],
			"variants": ["honey-key-stair", "comb-tunnel", "honey-letter-bridge", "honey-drop-turn"],
			"interaction": "Amber comb-textured keycaps with cream original glyphs, honey-gloss rims and hex comb cells; each key depresses and returns with a sticky-sweet tap and warm note; slow honey drip is cosmetic; zero movement penalty.",
			"sound": "sticky-sweet key tap, warm marimba/bell note, honey drip",
			"events": {"step": "tap", "note": "note", "extra": "drip"},
			"signature_cats": ["couscous-cat"],
		},
		{
			"id": "bee-jellies-honey", "name": "Bee Jellies & Honey Dipper", "theme": "honey-keyboard", "themes": ["honey-keyboard"],
			"variants": ["bee-jelly-hop-pads", "honey-dipper-bridge", "comb-ramp", "bee-parade-ledge"],
			"interaction": "Round striped bee jellies with white wings wobble and squish with a soft buzz; honey dipper bridge knocks like wood; gentle spring only (no unfair launches); wings and bees honor reduced effects.",
			"sound": "soft bee buzz, jelly squish, honey-dipper wood knock",
			"events": {"step": "buzz", "land": "squish", "extra": "wood"},
			"signature_cats": [],
		},
		{
			"id": "midnight-appliances", "name": "Midnight Kitchen Appliances", "theme": "midnight-kitchen", "themes": ["midnight-kitchen"],
			"variants": ["toast-pop-up-pad", "chopping-board-raft", "swinging-ladle-bridge", "counter-turn"],
			"interaction": "Retro toaster pops toast with a spring and bell; wide chopping board clacks under paws; ladle creaks and sways predictably; timer dings and warm counter rims keep the dark room readable. Periodic motion is telegraphed.",
			"sound": "toaster spring + bell, wood clack, ladle creak, timer ding",
			"events": {"step": "clack", "land": "spring", "extra": "bell", "ding": "ding"},
			"signature_cats": ["microwave-kitty"],
		},
		{
			"id": "boiler-steam-valves", "name": "Boiler Steam & Valves", "theme": "larrys-boiler", "themes": ["larrys-boiler"],
			"variants": ["steam-pulse-platform", "valve-wheel-turn", "boiler-ledge", "furnace-grate"],
			"interaction": "Riveted steel ledges, brass valve wheels, pressure gauges and steam vents; landing clanks and turns the wheel; steam pulses on a telegraphed gauge-warned cycle with fair grace and never on the safe centre. Lava stays lower and readable.",
			"sound": "steam hiss, metal clank, pressure whistle, valve creak",
			"events": {"step": "clank", "land": "clank", "extra": "hiss", "warn": "whistle"},
			"signature_cats": ["boiler-cat"],
		},
		{
			"id": "boiler-hot-plates", "name": "Boiler Moving Plates & Ladle Relays", "theme": "larrys-boiler", "themes": ["larrys-boiler"],
			"variants": ["moving-boiler-plate", "staggered-heat-plate-path", "ladle-relay", "final-boiler-door-step"],
			"interaction": "Riveted plates glide on rails with a predictable clank and chain creak; heat plates glow ember-orange and telegraph their cycle; ladle relay swings along a fixed arc; finale step opens the looping boiler door with safe exit.",
			"sound": "mechanical clank, chain creak, heat shimmer, finale steam whoosh",
			"events": {"step": "clank", "land": "chain", "extra": "steam"},
			"signature_cats": [],
		},
	]
	FAMILY_BY_ID.clear()
	for f in PROP_FAMILIES:
		FAMILY_BY_ID[f["id"]] = f

# ---------------------------------------------------------------------------
# Themes — 8 complete room kits (tokens sampled/reconciled from references)
# ---------------------------------------------------------------------------

func _build_themes() -> void:
	THEMES = [
		{
			"id": "toy-cupboard", "name": "Toy Cupboard", "name_fr": "Le Placard à Jouets",
			"subtitle": "Crayons, pop-its and rainbow wood", "subtitle_fr": "Crayons, bulles et bois arc-en-ciel",
			"wall_a": "#F6D6A4", "wall_b": "#EFBF8A", "floor_a": "#FBE8CA", "floor_b": "#F6DAB2",
			"trim": "#FFEDCC", "ceiling": "#FBE7C6", "glow": "#FFF3C4",
			"accent": "#DD4B36", "accent2": "#6FBF45", "blue": "#3B73D6", "violet": "#7B4FC9",
			"cream": "#FFF4DF", "dark": "#44261E", "steel": "#C9A878",
			"light_color": "#FFF3E2", "ambient_color": "#FFE7C6", "ambient_energy": 0.42, "key_energy": 1.02,
			"fog": "#F7DDB6", "sky": "#BFD9FF", "light_pitch": -52.0, "light_yaw": -32.0,
			"ref": "clip01 4.5 crayons / clip01 21.0 wood blocks / clip04 4.5 xylophone, 34.5 discs",
		},
		{
			"id": "butter-bakery", "name": "Butter Bakery", "name_fr": "La Boulangerie au Beurre",
			"subtitle": "Pink wrappers and flaky butter stairs", "subtitle_fr": "Emballages roses et escaliers de beurre feuilleté",
			"wall_a": "#F4A9C2", "wall_b": "#E26993", "floor_a": "#F8D2DD", "floor_b": "#EF9DB8",
			"trim": "#FFF0DC", "ceiling": "#FBE3EA", "glow": "#FFE3EC",
			"accent": "#E84578", "accent2": "#FFD35C", "blue": "#3B688E", "violet": "#C26A9C",
			"cream": "#FFF3DD", "dark": "#6A2A3A", "steel": "#E8C6C9",
			"light_color": "#FFF0E2", "ambient_color": "#FFE1E8", "ambient_energy": 0.7, "key_energy": 1.32,
			"fog": "#F8CBD8", "sky": "#FFE1EA", "light_pitch": -50.0, "light_yaw": -28.0,
			"ref": "clip03 4.0-11.0 pink butter / 92.5 pale butter stairs",
		},
		{
			"id": "piano-loft", "name": "Piano Loft", "name_fr": "Le Grenier Piano",
			"subtitle": "Cobalt keys and a neon green pad", "subtitle_fr": "Touches cobalt et tapis vert néon",
			"wall_a": "#2F6FE8", "wall_b": "#1C4FD0", "floor_a": "#7FAAFB", "floor_b": "#4E82ED",
			"trim": "#DCE8FF", "ceiling": "#2449B8", "glow": "#35FF74",
			"accent": "#35FF74", "accent2": "#FFFFFF", "blue": "#102572", "violet": "#6E8FFF",
			"cream": "#F2F6FF", "dark": "#102572", "steel": "#B8C8F4",
			"light_color": "#EAF2FF", "ambient_color": "#B9D2FF", "ambient_energy": 0.74, "key_energy": 1.42,
			"fog": "#2E64D8", "sky": "#6E9CFF", "light_pitch": -50.0, "light_yaw": -34.0,
			"ref": "clip02 6.5 blue playable piano / 15.0 neon safe pad",
		},
		{
			"id": "kiwi-boba", "name": "Kiwi & Boba", "name_fr": "Kiwi & Boba",
			"subtitle": "Mint flesh, lavender jelly and dark pearls", "subtitle_fr": "Chair de menthe, gelée lavande et perles sombres",
			"wall_a": "#BFE4CD", "wall_b": "#8FC9B2", "floor_a": "#EAF5E8", "floor_b": "#C9E8D8",
			"trim": "#F4E7FB", "ceiling": "#EAD9F6", "glow": "#D9C4FA",
			"accent": "#7FBF4A", "accent2": "#A573D8", "blue": "#3FB7A8", "violet": "#9469C9",
			"cream": "#FFF7E3", "dark": "#3E3648", "steel": "#D9D2E8",
			"light_color": "#F4FFF2", "ambient_color": "#E3F8E8", "ambient_energy": 0.7, "key_energy": 1.32,
			"fog": "#CBE9D8", "sky": "#8FD8CE", "light_pitch": -50.0, "light_yaw": -30.0,
			"ref": "clip03 54.5 kiwi cups / clip03 42.5 purple cake + boba",
		},
		{
			"id": "honey-keyboard", "name": "Honey Keyboard", "name_fr": "Le Clavier au Miel",
			"subtitle": "Amber comb keys, a honey dome and busy bees", "subtitle_fr": "Touches alvéolées ambrées, dôme de miel et abeilles affairées",
			"wall_a": "#EEAA58", "wall_b": "#D98A37", "floor_a": "#F6C987", "floor_b": "#E8A95B",
			"trim": "#FFE8A8", "ceiling": "#F7D88E", "glow": "#F8EF3F",
			"accent": "#F8EF3F", "accent2": "#E3A22E", "blue": "#8B5A26", "violet": "#6D3A18",
			"cream": "#FFF0C4", "dark": "#4F2712", "steel": "#D9A14A",
			"light_color": "#FFF3D2", "ambient_color": "#FFE4B4", "ambient_energy": 0.68, "key_energy": 1.34,
			"fog": "#F2C178", "sky": "#FFE0A0", "light_pitch": -50.0, "light_yaw": -30.0,
			"ref": "clip03 68.5 honeycomb keys / 74.5 golden dome / 84.0 hive + bees",
		},
		{
			"id": "candy-factory", "name": "Candy Factory", "name_fr": "La Fabrique de Bonbons",
			"subtitle": "Gummy bounce, wafer snaps and a heart-box blush", "subtitle_fr": "Rebonds gommeux, gaufrettes croustillantes et boîte de cœurs",
			"wall_a": "#F26A86", "wall_b": "#D94366", "floor_a": "#FFE0E6", "floor_b": "#F7B8C7",
			"trim": "#A8F0DC", "ceiling": "#FFD9E0", "glow": "#9FF0D8",
			"accent": "#D81F35", "accent2": "#6B2A2F", "blue": "#3FA7C9", "violet": "#B56FD8",
			"cream": "#FFF4E8", "dark": "#3A1418", "steel": "#E5C6CB",
			"light_color": "#FFF0F0", "ambient_color": "#FFE0E8", "ambient_energy": 0.7, "key_energy": 1.3,
			"fog": "#F7A8B8", "sky": "#FFD0DA", "light_pitch": -49.0, "light_yaw": -27.0,
			"ref": "clip04 43.5 heart chocolate box + 47.5 cracked pink bar / clip03 42.5 boba",
		},
		{
			"id": "midnight-kitchen", "name": "Midnight Kitchen", "name_fr": "La Cuisine de Minuit",
			"subtitle": "Plum shadows, copper rims and a late-night toast", "subtitle_fr": "Ombres prune, reflets cuivrés et pain grillé de minuit",
			"wall_a": "#3D3563", "wall_b": "#2E284E", "floor_a": "#5C4C86", "floor_b": "#463A70",
			"trim": "#F08A4B", "ceiling": "#241F40", "glow": "#FFB45C",
			"accent": "#FFB45C", "accent2": "#FFE7C2", "blue": "#7FD8C4", "violet": "#8C6CC9",
			"cream": "#FFE7C2", "dark": "#17142B", "steel": "#7E7A94",
			"light_color": "#FFE6CC", "ambient_color": "#8E84C8", "ambient_energy": 0.52, "key_energy": 1.2,
			"fog": "#2C2748", "sky": "#3B3460", "light_pitch": -48.0, "light_yaw": -30.0,
			"ref": "design-set from clip01 54-64 dark chocolate discs + clip03 26-32 coconut counter + yt3",
		},
		{
			"id": "larrys-boiler", "name": "Larry's Boiler", "name_fr": "La Chaudière de Larry",
			"subtitle": "Violet steel, ember orange and a looping furnace door", "subtitle_fr": "Acier violet, orange braise et porte de fourneau en boucle",
			"wall_a": "#4A2291", "wall_b": "#371670", "floor_a": "#3C1C76", "floor_b": "#2A1157",
			"trim": "#FF8A2A", "ceiling": "#1C0A3D", "glow": "#FFD23F",
			"accent": "#FFD23F", "accent2": "#FF6A3A", "blue": "#7FD8C4", "violet": "#8F5BE8",
			"cream": "#FFE1B0", "dark": "#140A2B", "steel": "#6C7484",
			"light_color": "#FFE2C4", "ambient_color": "#9C7CE0", "ambient_energy": 0.46, "key_energy": 1.16,
			"fog": "#29124F", "sky": "#3C1A78", "light_pitch": -46.0, "light_yaw": -30.0,
			"ref": "yt3 5-235 violet + amber boiler grammar / yt2 500-595 dark red hazard / clip01 51 dark key band",
		},
	]
	THEME_BY_ID.clear()
	for t in THEMES:
		THEME_BY_ID[t["id"]] = t

# ---------------------------------------------------------------------------
# Authored sections — 8 themes × 4 layouts (pattern 0 switchback, 1 islands,
# 2 bridge-run, 3 spiral). Each section lists its exact landing family sequence.
# ---------------------------------------------------------------------------

func _build_sections() -> void:
	var routes: Dictionary = {
		"toy-cupboard": [
			["crayon-stair", "pop-it-panel", "wooden-close-shell", "rainbow-xylophone", "rainbow-discs-planks", "crayon-stair", "pop-it-panel", "wooden-close-shell", "rainbow-discs-planks", "rainbow-xylophone", "crayon-stair", "rainbow-discs-planks"],
			["rainbow-discs-planks", "crayon-stair", "pop-it-panel", "wooden-close-shell", "rainbow-xylophone", "giant-keyboard", "crayon-stair", "rainbow-discs-planks", "pop-it-panel", "wooden-close-shell", "rainbow-xylophone"],
			["crayon-stair", "rainbow-xylophone", "giant-keyboard", "wooden-close-shell", "pop-it-panel", "rainbow-xylophone", "rainbow-discs-planks", "crayon-stair", "wooden-close-shell", "rainbow-xylophone", "rainbow-discs-planks"],
			["pop-it-panel", "rainbow-xylophone", "crayon-stair", "wooden-close-shell", "rainbow-discs-planks", "giant-keyboard", "pop-it-panel", "crayon-stair", "rainbow-xylophone", "wooden-close-shell", "rainbow-discs-planks"],
		],
		"butter-bakery": [
			["wrapped-butter", "dough-rolling-pin", "wrapped-butter", "wrapped-butter", "dough-rolling-pin", "wrapped-butter", "dough-rolling-pin", "wrapped-butter", "wrapped-butter", "dough-rolling-pin", "wrapped-butter"],
			["dough-rolling-pin", "wrapped-butter", "wrapped-butter", "dough-rolling-pin", "wrapped-butter", "wrapped-butter", "dough-rolling-pin", "wrapped-butter", "dough-rolling-pin", "wrapped-butter", "wrapped-butter"],
			["wrapped-butter", "wrapped-butter", "dough-rolling-pin", "wrapped-butter", "dough-rolling-pin", "wrapped-butter", "wrapped-butter", "dough-rolling-pin", "wrapped-butter", "dough-rolling-pin", "wrapped-butter"],
			["wrapped-butter", "dough-rolling-pin", "wrapped-butter", "wrapped-butter", "dough-rolling-pin", "wrapped-butter", "wrapped-butter", "dough-rolling-pin", "wrapped-butter", "dough-rolling-pin", "wrapped-butter"],
		],
		"piano-loft": [
			["playable-piano", "giant-keyboard", "playable-piano", "rainbow-xylophone", "playable-piano", "giant-keyboard", "playable-piano", "rainbow-xylophone", "playable-piano", "giant-keyboard", "playable-piano"],
			["giant-keyboard", "playable-piano", "playable-piano", "rainbow-xylophone", "giant-keyboard", "playable-piano", "playable-piano", "giant-keyboard", "rainbow-xylophone", "playable-piano", "playable-piano"],
			["playable-piano", "playable-piano", "giant-keyboard", "playable-piano", "rainbow-xylophone", "playable-piano", "giant-keyboard", "playable-piano", "rainbow-xylophone", "giant-keyboard", "playable-piano"],
			["playable-piano", "rainbow-xylophone", "giant-keyboard", "playable-piano", "playable-piano", "giant-keyboard", "rainbow-xylophone", "playable-piano", "giant-keyboard", "playable-piano", "playable-piano"],
		],
		"kiwi-boba": [
			["kiwi-cup", "boba-jelly", "kiwi-cup", "kiwi-cup", "boba-jelly", "kiwi-cup", "boba-jelly", "kiwi-cup", "kiwi-cup", "boba-jelly", "kiwi-cup"],
			["boba-jelly", "kiwi-cup", "boba-jelly", "boba-jelly", "kiwi-cup", "boba-jelly", "boba-jelly", "kiwi-cup", "boba-jelly", "kiwi-cup", "boba-jelly"],
			["kiwi-cup", "kiwi-cup", "boba-jelly", "kiwi-cup", "boba-jelly", "kiwi-cup", "boba-jelly", "kiwi-cup", "kiwi-cup", "boba-jelly", "kiwi-cup"],
			["boba-jelly", "kiwi-cup", "kiwi-cup", "boba-jelly", "kiwi-cup", "boba-jelly", "kiwi-cup", "boba-jelly", "kiwi-cup", "boba-jelly", "kiwi-cup"],
		],
		"honey-keyboard": [
			["honeycomb-keys", "bee-jellies-honey", "honeycomb-keys", "giant-keyboard", "honeycomb-keys", "bee-jellies-honey", "honeycomb-keys", "giant-keyboard", "honeycomb-keys", "bee-jellies-honey", "honeycomb-keys"],
			["bee-jellies-honey", "honeycomb-keys", "honeycomb-keys", "giant-keyboard", "bee-jellies-honey", "honeycomb-keys", "bee-jellies-honey", "honeycomb-keys", "giant-keyboard", "honeycomb-keys", "bee-jellies-honey"],
			["honeycomb-keys", "honeycomb-keys", "giant-keyboard", "honeycomb-keys", "bee-jellies-honey", "honeycomb-keys", "honeycomb-keys", "bee-jellies-honey", "giant-keyboard", "honeycomb-keys", "bee-jellies-honey"],
			["honeycomb-keys", "bee-jellies-honey", "honeycomb-keys", "honeycomb-keys", "giant-keyboard", "bee-jellies-honey", "honeycomb-keys", "bee-jellies-honey", "honeycomb-keys", "giant-keyboard", "honeycomb-keys"],
		],
		"candy-factory": [
			["gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons"],
			["heart-chocolate-crack", "gummy-wafer-buttons", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons"],
			["gummy-wafer-buttons", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons"],
			["gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "gummy-wafer-buttons", "heart-chocolate-crack", "gummy-wafer-buttons", "gummy-wafer-buttons", "heart-chocolate-crack"],
		],
		"midnight-kitchen": [
			["midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances"],
			["heart-chocolate-crack", "midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "midnight-appliances"],
			["midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "swinging-ladle", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances"],
			["midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances"],
		],
		"larrys-boiler": [
			["boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves"],
			["boiler-hot-plates", "boiler-steam-valves", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-hot-plates"],
			["boiler-steam-valves", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves"],
			["boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves", "boiler-hot-plates", "boiler-steam-valves"],
		],
	}
	# Fix an accidental placeholder key in midnight route with a real family id.
	routes["midnight-kitchen"][2] = ["midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances", "midnight-appliances", "heart-chocolate-crack", "midnight-appliances"]

	var names_en := {
		"toy-cupboard": ["Crayon Whisper", "Toy-Box Hop", "Xylophone Skip", "Pop-It Playroom"],
		"butter-bakery": ["Mellow Butter Stair", "Croissant Switchback", "Rolling Pin Run", "Crumble Corner"],
		"piano-loft": ["Blue Key Prelude", "Black-Key Bridge", "Octave Climb", "Neon Green Encore"],
		"kiwi-boba": ["Kiwi Cup Kickoff", "Pearl Jelly Bounce", "Seed Ring Saunter", "Boba Twilight"],
		"honey-keyboard": ["Honeykey Hop", "Bee-Jelly Bop", "Comb Tunnel", "Golden Drizzle"],
		"candy-factory": ["Gummy Bounce", "Wafer Relay", "Candy Button Belt", "Heart Box Finale"],
		"midnight-kitchen": ["Toast Pop-Up", "Chopping Board Drift", "Midnight Counter", "Copper Warm-Up"],
		"larrys-boiler": ["Steam Valve Stair", "Moving Plates", "Boiler Bridge", "Boiler Cat's Last Loop"],
	}
	var names_fr := {
		"toy-cupboard": ["Murmure de crayon", "Saut du coffre à jouets", "Xylophone sauté", "Salle des bulles"],
		"butter-bakery": ["Escalier de beurre doux", "Lacet des croissants", "Course au rouleau", "Coin miettes"],
		"piano-loft": ["Prélude touches bleues", "Pont des touches noires", "Montée d'octave", "Rappel vert néon"],
		"kiwi-boba": ["Départ tasse de kiwi", "Rebond perles de gelée", "Promenade couronne de graines", "Crépuscule boba"],
		"honey-keyboard": ["Saut clavier miel", "Bal des abeilles", "Tunnel alvéolé", "Petite pluie dorée"],
		"candy-factory": ["Rebond gommeux", "Relais gaufrette", "Tapis de bonbons", "Finale boîte de cœurs"],
		"midnight-kitchen": ["Pain grillé qui saute", "Dérive planche à découper", "Comptoir de minuit", "Réchauffement cuivré"],
		"larrys-boiler": ["Escalier soupapes", "Plaques mouvantes", "Pont de chaudière", "Dernière boucle du chat chaudière"],
	}
	var lounge_for := {"warm-laundry": "warm-laundry", "rooftop-cafe": "rooftop-cafe", "aquarium": "aquarium", "piano-den": "piano-den"}
	SECTIONS.clear()
	SECTION_BY_ID.clear()
	var idx := 0
	for tid in THEME_ORDER:
		for s_i in 4:
			var pattern := s_i
			if tid == "toy-cupboard":
				if s_i == 0:
					pattern = 1
				elif s_i == 1:
					pattern = 0
			var landings: Array = routes[tid][s_i]
			var sec_id := "%s-%02d" % [tid, s_i + 1]
			var lounge_id := ""
			if idx % 2 == 0:
				lounge_id = LOUNGE_ORDER[(idx / 2) % LOUNGE_ORDER.size()]
				lounge_for[lounge_id] = lounge_id
			var sec := {
				"id": sec_id,
				"index": idx,
				"theme": tid,
				"theme_index": THEME_ORDER.find(tid),
				"layout_index": s_i,
				"pattern": pattern,
				"pattern_name": ["switchback", "turnpike", "bridge-run", "spiral"][pattern],
				"name": names_en[tid][s_i],
				"name_fr": names_fr[tid][s_i],
				"landings": landings,
				"jumps": landings.size() + 1,
				"lounge": lounge_id,
				"finale": idx == 31,
				"coins": 3 + (1 if idx % 4 == 0 else 0),
			}
			SECTIONS.append(sec)
			SECTION_BY_ID[sec_id] = sec
			idx += 1

# ---------------------------------------------------------------------------
# Lounges — 4 cozy social rooms
# ---------------------------------------------------------------------------

func _build_lounges() -> void:
	LOUNGES = [
		{
			"id": "warm-laundry", "name": "Warm Laundry", "name_fr": "La Buanderie Douce",
			"subtitle": "Towel stacks, warm drums and softly hanging socks", "subtitle_fr": "Piles de serviettes, tambours tièdes et chaussettes suspendues",
			"music": "lounge-warm-laundry", "accent": "#F0A7B8", "wall_a": "#F6C6D2", "wall_b": "#EAA0B4",
			"floor_a": "#FCE6E6", "floor_b": "#F3C9CF", "trim": "#FFF3E4", "ceiling": "#FFF1E8",
			"ambient": "Warm, powdery, safe", "seats": 4,
		},
		{
			"id": "rooftop-cafe", "name": "Rooftop Café", "name_fr": "Le Café sur le Toit",
			"subtitle": "A sunset checker terrace, pastries and string lights", "subtitle_fr": "Terrasse à damier au coucher du soleil, viennoiseries et guirlandes",
			"music": "lounge-rooftop-cafe", "accent": "#FFB25C", "wall_a": "#F6C08C", "wall_b": "#E59A68",
			"floor_a": "#FBE3BE", "floor_b": "#EEC894", "trim": "#FFF0D6", "ceiling": "#FFD8B4",
			"ambient": "Golden, breezy, café chatter-free", "seats": 4,
		},
		{
			"id": "aquarium", "name": "Aquarium", "name_fr": "L'Aquarium",
			"subtitle": "Soft teal glow, fish windows and bubble lamps", "subtitle_fr": "Lueur turquoise, fenêtres à poissons et lampes à bulles",
			"music": "lounge-aquarium", "accent": "#5CC9D6", "wall_a": "#5B9FB8", "wall_b": "#3E7F9C",
			"floor_a": "#A8D6DE", "floor_b": "#74B6C6", "trim": "#E3F6F4", "ceiling": "#3A7794",
			"ambient": "Deep, slow, bubbly", "seats": 4,
		},
		{
			"id": "piano-den", "name": "Piano Den", "name_fr": "Le Salon Piano",
			"subtitle": "Warm wood, velvet cushions and a playable group piano", "subtitle_fr": "Bois chaud, coussins de velours et piano jouable pour tous",
			"music": "lounge-piano-den", "accent": "#D8A25C", "wall_a": "#8E5A48", "wall_b": "#704238",
			"floor_a": "#B87C5A", "floor_b": "#986248", "trim": "#F6D9B4", "ceiling": "#5A342E",
			"ambient": "Intimate, woody, late-night", "seats": 4,
		},
	]
	LOUNGE_BY_ID.clear()
	for l in LOUNGES:
		LOUNGE_BY_ID[l["id"]] = l

# ---------------------------------------------------------------------------
# Cosmetics — 12 sets / 26 independently equippable pieces across 5 slots
# ---------------------------------------------------------------------------

func _build_cosmetics() -> void:
	COSTUME_SETS = [
		{"id": "chicken-cozy", "name": "Chicken Cozy", "name_fr": "Poussin Câlin", "price": 180, "accent": "#FFD45C", "pieces": ["chicken-hood", "chicken-wings"]},
		{"id": "banana-peel", "name": "Banana Bonnet", "name_fr": "Bonnet Banane", "price": 180, "accent": "#FFE066", "pieces": ["banana-bonnet", "banana-peel"]},
		{"id": "shark-snack", "name": "Shark Snack", "name_fr": "Requin Gourmand", "price": 200, "accent": "#7EA8CE", "pieces": ["shark-hood", "shark-fin"]},
		{"id": "strawberry-sweet", "name": "Strawberry Sweet", "name_fr": "Fraise Sucrée", "price": 200, "accent": "#F2606E", "pieces": ["berry-cap", "berry-cape"]},
		{"id": "frog-raincoat", "name": "Frog Raincoat", "name_fr": "Imperméable Grenouille", "price": 220, "accent": "#7CC96B", "pieces": ["frog-hood", "frog-coat"]},
		{"id": "office-cat", "name": "Office Cat", "name_fr": "Chat de Bureau", "price": 190, "accent": "#7E8CA8", "pieces": ["office-specs", "office-tie"]},
		{"id": "coin-merchant", "name": "Coin Merchant", "name_fr": "Marchand de Pièces", "price": 240, "accent": "#C18B4A", "pieces": ["merchant-hat", "merchant-pack"]},
		{"id": "cardboard-box", "name": "Cardboard Box", "name_fr": "Boîte en Carton", "price": 150, "accent": "#D8AE78", "pieces": ["box-hat", "box-shell"]},
		{"id": "toast-frame", "name": "Toast Frame", "name_fr": "Cadre Pain Grillé", "price": 170, "accent": "#F2C77A", "pieces": ["toast-crown", "toast-pack"]},
		{"id": "piano-player", "name": "Piano Player", "name_fr": "Pianiste", "price": 200, "accent": "#3E5AA8", "pieces": ["piano-bow", "piano-bowtie"]},
		{"id": "boba-shop", "name": "Boba Shop", "name_fr": "Boutique Boba", "price": 220, "accent": "#B48ADF", "pieces": ["boba-cap", "boba-sparkle-eyes", "boba-cup-pack"]},
		{"id": "astronaut", "name": "Astronaut", "name_fr": "Astronaute", "price": 300, "accent": "#9FC6F2", "pieces": ["astro-helmet", "astro-visor", "astro-pack"]},
	]
	var piece_defs := [
		{"id": "chicken-hood", "name": "Chicken Hood", "name_fr": "Capuche Poussin", "set": "chicken-cozy", "slot": "head", "price": 100},
		{"id": "chicken-wings", "name": "Chicken Wings", "name_fr": "Ailes de Poussin", "set": "chicken-cozy", "slot": "back", "price": 90},
		{"id": "banana-bonnet", "name": "Banana Bonnet", "name_fr": "Bonnet Banane", "set": "banana-peel", "slot": "head", "price": 100},
		{"id": "banana-peel", "name": "Banana Peel Cape", "name_fr": "Cape Pelure", "set": "banana-peel", "slot": "back", "price": 90},
		{"id": "shark-hood", "name": "Shark Hood", "name_fr": "Capuche Requin", "set": "shark-snack", "slot": "head", "price": 110},
		{"id": "shark-fin", "name": "Shark Fin", "name_fr": "Aileron Requin", "set": "shark-snack", "slot": "back", "price": 100},
		{"id": "berry-cap", "name": "Strawberry Cap", "name_fr": "Chapeau Fraise", "set": "strawberry-sweet", "slot": "head", "price": 110},
		{"id": "berry-cape", "name": "Berry Cape", "name_fr": "Cape Fraise", "set": "strawberry-sweet", "slot": "body", "price": 100},
		{"id": "frog-hood", "name": "Frog Hood", "name_fr": "Capuche Grenouille", "set": "frog-raincoat", "slot": "head", "price": 120},
		{"id": "frog-coat", "name": "Frog Raincoat", "name_fr": "Imperméable Grenouille", "set": "frog-raincoat", "slot": "body", "price": 110},
		{"id": "office-specs", "name": "Round Specs", "name_fr": "Lunettes Rondes", "set": "office-cat", "slot": "eyes", "price": 100},
		{"id": "office-tie", "name": "Red Tie", "name_fr": "Cravate Rouge", "set": "office-cat", "slot": "body", "price": 100},
		{"id": "merchant-hat", "name": "Merchant Hat", "name_fr": "Chapeau Marchand", "set": "coin-merchant", "slot": "head", "price": 130},
		{"id": "merchant-pack", "name": "Coin Satchel", "name_fr": "Sacoche à Pièces", "set": "coin-merchant", "slot": "back", "price": 120},
		{"id": "box-hat", "name": "Box Hat", "name_fr": "Chapeau Boîte", "set": "cardboard-box", "slot": "head", "price": 80},
		{"id": "box-shell", "name": "Box Body", "name_fr": "Corps en Boîte", "set": "cardboard-box", "slot": "body", "price": 80},
		{"id": "toast-crown", "name": "Toast Crown", "name_fr": "Couronne Pain Grillé", "set": "toast-frame", "slot": "head", "price": 90},
		{"id": "toast-pack", "name": "Toast Pack", "name_fr": "Sac Pain Grillé", "set": "toast-frame", "slot": "back", "price": 90},
		{"id": "piano-bow", "name": "Piano Top Hat", "name_fr": "Haut-de-forme Piano", "set": "piano-player", "slot": "head", "price": 110},
		{"id": "piano-bowtie", "name": "Keynote Bow Tie", "name_fr": "Nœud Papillon Piano", "set": "piano-player", "slot": "body", "price": 100},
		{"id": "boba-cap", "name": "Boba Cup Cap", "name_fr": "Casquette Boba", "set": "boba-shop", "slot": "head", "price": 120},
		{"id": "boba-sparkle-eyes", "name": "Pearl Glasses", "name_fr": "Lunettes Perles", "set": "boba-shop", "slot": "eyes", "price": 100},
		{"id": "boba-cup-pack", "name": "Boba Cup Pack", "name_fr": "Sac Tasse Boba", "set": "boba-shop", "slot": "back", "price": 110},
		{"id": "astro-helmet", "name": "Astro Helmet", "name_fr": "Casque Astro", "set": "astronaut", "slot": "head", "price": 140},
		{"id": "astro-visor", "name": "Starlight Visor", "name_fr": "Visière Étoilée", "set": "astronaut", "slot": "eyes", "price": 120},
		{"id": "astro-pack", "name": "Astro Pack", "name_fr": "Sac Astro", "set": "astronaut", "slot": "back", "price": 130},
	]
	COSTUME_PIECES = piece_defs
	PIECE_BY_ID.clear()
	for p in COSTUME_PIECES:
		PIECE_BY_ID[p["id"]] = p
	SET_BY_ID.clear()
	for s in COSTUME_SETS:
		SET_BY_ID[s["id"]] = s

# ---------------------------------------------------------------------------
# Economy — treats, platters, trails, offers (all fixed price, zero power)
# ---------------------------------------------------------------------------

func _build_economy() -> void:
	TREATS = [
		{"id": "plain-biscuit", "name": "Plain Biscuit", "name_fr": "Biscuit Nature", "price": 0, "kind": "free", "icon": "biscuit", "accent": "#E8C68C", "blurb": "A tiny crunchy welcome treat.", "blurb_fr": "Un petit biscuit de bienvenue."},
		{"id": "salmon-snack", "name": "Salmon Snack", "name_fr": "Friandise Saumon", "price": 10, "kind": "coin", "icon": "fish", "accent": "#F58E82", "blurb": "Flaky and a little fancy.", "blurb_fr": "Feuilleté et un peu chic."},
		{"id": "milk-drop", "name": "Milk Drop", "name_fr": "Goutte de Lait", "price": 12, "kind": "coin", "icon": "drop", "accent": "#BFDDF5", "blurb": "Cold, creamy, gone in one lick.", "blurb_fr": "Froid, crémeux, disparu en un coup de langue."},
		{"id": "butter-cookie", "name": "Butter Cookie", "name_fr": "Sablé au Beurre", "price": 15, "kind": "coin", "icon": "cookie", "accent": "#F2CF8C", "blurb": "Crumble approved by Miette.", "blurb_fr": "Miette approuve les miettes."},
		{"id": "kiwi-tart", "name": "Kiwi Tart", "name_fr": "Tarte au Kiwi", "price": 18, "kind": "coin", "icon": "kiwi", "accent": "#9CCB74", "blurb": "Green, glossy, seed-ringed.", "blurb_fr": "Vert, brillant, couronné de graines."},
		{"id": "honey-bun", "name": "Honey Bun", "name_fr": "Brioche au Miel", "price": 22, "kind": "coin", "icon": "honey", "accent": "#F0BE5A", "blurb": "Sticky paws, happy heart.", "blurb_fr": "Pattes collantes, cœur content."},
		{"id": "boba-pudding", "name": "Boba Pudding", "name_fr": "Pudding Boba", "price": 25, "kind": "coin", "icon": "boba", "accent": "#C6A0E6", "blurb": "Wobbles when you look at it.", "blurb_fr": "Il tremble quand on le regarde."},
	]
	PLATTERS = [
		{"id": "picnic-platter", "name": "Picnic Platter", "name_fr": "Plateau Pique-Nique", "price": 35, "kind": "platter", "icon": "platter", "accent": "#F2B8C4", "blurb": "Shares a treat with every pal in the lounge; your wallet pays once.", "blurb_fr": "Partage une friandise avec tous les amis du salon ; vous payez une seule fois."},
		{"id": "feast-platter", "name": "Feast Platter", "name_fr": "Plateau Festin", "price": 35, "kind": "platter", "icon": "platter", "accent": "#F4C66A", "blurb": "A bigger shared spread for a full room of cats.", "blurb_fr": "Un plus grand festin à partager pour une pièce pleine de chats."},
	]
	TRAILS = [
		{"id": "sparkle", "name": "Sparkle Paws", "name_fr": "Patouilles Étincelantes", "price": 0, "accent": "#FFD66B", "blurb": "Tiny warm sparkles fade behind each step.", "blurb_fr": "De minuscules étincelles chaudes s'effacent derrière chaque pas."},
		{"id": "hearts", "name": "Heart Puffs", "name_fr": "Petits Cœurs", "price": 90, "accent": "#F47C9A", "blurb": "Soft little hearts drift up as you trot.", "blurb_fr": "De tendres petits cœurs s'élèvent sur votre passage."},
		{"id": "flour", "name": "Flour Puff", "name_fr": "Nuage de Farine", "price": 90, "accent": "#FFF3E0", "blurb": "A bakery dusting follows your paws.", "blurb_fr": "Une fine farine boulangère suit vos pattes."},
		{"id": "bubbles", "name": "Bubble Pop", "name_fr": "Bulles Savonneuses", "price": 100, "accent": "#9FE3F2", "blurb": "Small soap bubbles blink and pop behind you.", "blurb_fr": "De petites bulles clignent et éclatent derrière vous."},
		{"id": "honey", "name": "Honey Drip", "name_fr": "Gouttes de Miel", "price": 100, "accent": "#F6C64A", "blurb": "Golden drops glint and fade on the floor.", "blurb_fr": "Des gouttes dorées brillent et s'effacent au sol."},
		{"id": "steam", "name": "Steam Wisp", "name_fr": "Brume Tiède", "price": 110, "accent": "#C9D3E8", "blurb": "Cozy little curls of steam trail your steps.", "blurb_fr": "De petites volutes tièdes suivent vos pas."},
	]
	TRAIL_BY_ID.clear()
	for t in TRAILS:
		TRAIL_BY_ID[t["id"]] = t

	OFFERS = []
	OFFER_BY_ID.clear()
	# Cat offers (all non-starter, non-tutorial playable cats; antagonist/companion excluded)
	for c in CATS:
		if c["kind"] in ["original", "bonus"] and c["unlock"] == "coins":
			var o := {"id": "cat:" + c["id"], "kind": "cat", "ref": c["id"], "name": c["name"], "name_fr": c["name"], "price": int(c["price"]), "accent": c["accent"], "slot": "", "set": "", "desc": c["subtitle"], "desc_fr": c["subtitle_fr"]}
			OFFERS.append(o)
			OFFER_BY_ID[o["id"]] = o
	# Cosmetic pieces
	for p in COSTUME_PIECES:
		var o2 := {"id": "piece:" + p["id"], "kind": "piece", "ref": p["id"], "name": p["name"], "name_fr": p["name_fr"], "price": int(p["price"]), "accent": SET_BY_ID[p["set"]]["accent"], "slot": p["slot"], "set": p["set"], "desc": "", "desc_fr": ""}
		OFFERS.append(o2)
		OFFER_BY_ID[o2["id"]] = o2
	# Set bundles (fixed price; fully-owned purchases rejected; owned pieces deduped)
	for s in COSTUME_SETS:
		var o3 := {"id": "set:" + s["id"], "kind": "set", "ref": s["id"], "name": s["name"] + " Set", "name_fr": "Ensemble " + s["name_fr"], "price": int(s["price"]), "accent": s["accent"], "slot": "bundle", "set": s["id"], "desc": "2–3 piece set · fixed bundle price", "desc_fr": "Ensemble de 2–3 pièces · prix fixe"}
		OFFERS.append(o3)
		OFFER_BY_ID[o3["id"]] = o3
	# Trails
	for t in TRAILS:
		if t["price"] > 0:
			var o4 := {"id": "trail:" + t["id"], "kind": "trail", "ref": t["id"], "name": t["name"], "name_fr": t["name_fr"], "price": int(t["price"]), "accent": t["accent"], "slot": "trail", "set": "", "desc": t["blurb"], "desc_fr": t["blurb_fr"]}
			OFFERS.append(o4)
			OFFER_BY_ID[o4["id"]] = o4
	# Treats & platters (consumable, offered in lounge; listed as fixed offers for economy audit)
	for t in TREATS:
		if t["price"] > 0:
			OFFERS.append({"id": "treat:" + t["id"], "kind": "treat", "ref": t["id"], "name": t["name"], "name_fr": t["name_fr"], "price": int(t["price"]), "accent": t["accent"], "slot": "treat", "set": "", "desc": t["blurb"], "desc_fr": t["blurb_fr"]})
			OFFER_BY_ID["treat:" + t["id"]] = OFFERS[-1]
	for p in PLATTERS:
		OFFERS.append({"id": "platter:" + p["id"], "kind": "platter", "ref": p["id"], "name": p["name"], "name_fr": p["name_fr"], "price": int(p["price"]), "accent": p["accent"], "slot": "platter", "set": "", "desc": p["blurb"], "desc_fr": p["blurb_fr"]})
		OFFER_BY_ID["platter:" + p["id"]] = OFFERS[-1]

func _build_catalog_hashes() -> void:
	pass

# ---------------------------------------------------------------------------
# Convenience for evidence / audit / UI
# ---------------------------------------------------------------------------

func all_offer_count() -> int:
	return OFFERS.size()

func starter_owned_cats() -> Array:
	return ["tigrou"]

func starter_owned_pieces() -> Array:
	return []

func starter_owned_trails() -> Array:
	return ["sparkle"]

func price_of_cat(id: String) -> int:
	var c := cat(id)
	if c.is_empty() or not c.has("price"):
		return 0
	return int(c["price"])

func default_equipped() -> Dictionary:
	return {"cat": "tigrou", "head": "", "eyes": "", "body": "", "back": "", "paws": "", "trail": "sparkle"}

func all_prop_variant_count() -> int:
	var n := 0
	for f in PROP_FAMILIES:
		n += (f["variants"] as Array).size()
	return n
