extends RefCounted
# Images embarquées, rangées sous l'identifiant de contracts/ressources.json.
# Une image absente vaut null : le dessin par défaut est alors utilisé.

const CONTRACT_PATH := "res://contracts/ressources.json"
const CHARACTERS_DIR := "res://assets/characters/"
const EMOJIS_DIR := "res://assets/emojis/"
const TERRAIN_PATH := "res://assets/terrain/terrain.png"


static func table() -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(CONTRACT_PATH))
	if not data is Dictionary:
		push_error("Fichier ressources.json absent ou invalide")
		return {}
	return data


# Nom du protocole ("Golem") -> texture, pour les seules images présentes.
static func characters() -> Dictionary:
	var textures := {}
	var names: Dictionary = table().get("personnages", {})
	for character_name in names:
		var texture := _texture(CHARACTERS_DIR + names[character_name] + ".png")
		if texture != null:
			textures[character_name] = texture
	return textures


# Emoji du protocole -> texture (null si l'image manque).
static func reactions() -> Dictionary:
	var textures := {}
	var emojis: Dictionary = table().get("reactions", {})
	for emoji in emojis:
		textures[emoji] = _texture(EMOJIS_DIR + emojis[emoji] + ".png")
	return textures


static func tower() -> Texture2D:
	return _texture(CHARACTERS_DIR + str(table().get("tour", "tour")) + ".png")


static func terrain() -> Texture2D:
	return _texture(TERRAIN_PATH)


static func _texture(path: String) -> Texture2D:
	return load(path) if ResourceLoader.exists(path) else null
