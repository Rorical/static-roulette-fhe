extends RefCounted
## IDs, keys, claim sources and rarities mirror StaticAchievements.

const ENTRIES := {
	1: {"key": "first_listen", "rarity": "common", "game": true},
	2: {"key": "banished", "rarity": "common", "game": false},
	3: {"key": "by_a_thread", "rarity": "rare", "game": true},
	4: {"key": "static_storm", "rarity": "uncommon", "game": true},
	5: {"key": "long_night", "rarity": "rare", "game": true},
	6: {"key": "steady_hand", "rarity": "uncommon", "game": false},
	7: {"key": "untouchable", "rarity": "epic", "game": false},
	8: {"key": "open_line", "rarity": "common", "game": false},
	9: {"key": "high_wire", "rarity": "epic", "game": true},
	10: {"key": "signal_strength", "rarity": "rare", "game": false},
	11: {"key": "regular", "rarity": "uncommon", "game": false},
}

const INKS := {
	"common": Color("#c19d5c"),
	"uncommon": Color("#84a184"),
	"rare": Color("#86adb8"),
	"epic": Color("#b79bb5"),
}


static func title_key(id: int) -> String:
	return "ACHIEVEMENT_%s_TITLE" % ENTRIES[id].key.to_upper()


static func condition_key(id: int) -> String:
	return "ACHIEVEMENT_%s_CONDITION" % ENTRIES[id].key.to_upper()
