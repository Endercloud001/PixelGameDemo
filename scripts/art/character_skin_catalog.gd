class_name CharacterSkinCatalog
extends RefCounted

# Apply only to the 96x96 body layer. The weapon is a separate sprite.
const ALTERNATES := {
	"hermo": Color("#c2a1ff"),
	"lina": Color("#ffae86"),
	"gnosis": Color("#85dfff"),
	"lumi": Color("#aff098"),
}


static func available_skins(character: String, owned: Array) -> Array:
	if not ALTERNATES.has(character) or (character != "hermo" and MetaSaveStore.RECRUITS[character] not in owned):
		return []
	return ["default", "alternate"] if 23 in owned else ["default"]


static func apply_skin(body: AnimatedSprite2D, character: String, skin: String) -> bool:
	if not ALTERNATES.has(character) or skin not in ["default", "alternate"]:
		return false
	body.self_modulate = Color.WHITE if skin == "default" else ALTERNATES[character]
	return true
