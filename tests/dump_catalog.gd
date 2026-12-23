extends Node
## Dumps runtime catalog data to redo-state/catalog_dump.json for evidence/docs tooling.

func _ready() -> void:
	var dump := {
		"version": Catalog.VERSION,
		"cats": Catalog.CATS,
		"prop_families": Catalog.PROP_FAMILIES,
		"themes": Catalog.THEMES,
		"sections": Catalog.SECTIONS,
		"lounges": Catalog.LOUNGES,
		"costume_sets": Catalog.COSTUME_SETS,
		"costume_pieces": Catalog.COSTUME_PIECES,
		"offers": Catalog.OFFERS,
		"treats": Catalog.TREATS,
		"platters": Catalog.PLATTERS,
		"trails": Catalog.TRAILS,
		"emotes": Catalog.EMOTE_IDS,
	}
	var f := FileAccess.open("res://redo-state/catalog_dump.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(dump, "\t"))
	f.close()
	print("CATALOG_DUMP cats=", Catalog.CATS.size(), " families=", Catalog.PROP_FAMILIES.size(), " sections=", Catalog.SECTIONS.size(), " lounges=", Catalog.LOUNGES.size(), " sets=", Catalog.COSTUME_SETS.size(), " pieces=", Catalog.COSTUME_PIECES.size(), " offers=", Catalog.OFFERS.size())
	get_tree().quit(0)
