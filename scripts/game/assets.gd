extends RefCounted
# Images du thème courant, rangées sous l'identifiant de contracts/ressources.json.
# Une image absente vaut null : le dessin par défaut est alors utilisé.

const ThemeStore := preload("res://scripts/theme_store.gd")
const CONTRACT_PATH := "res://contracts/ressources.json"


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
		var texture := ThemeStore.texture(names[character_name])
		if texture != null:
			textures[character_name] = texture
	return textures


# Emoji du protocole -> texture (null si l'image manque).
static func reactions() -> Dictionary:
	var textures := {}
	var emojis: Dictionary = table().get("reactions", {})
	for emoji in emojis:
		textures[emoji] = ThemeStore.texture(emojis[emoji])
	return textures


static func tower() -> Texture2D:
	return ThemeStore.texture(str(table().get("tour", "tour")))


# Facultative : sans elle, le terrain est dessiné avec les couleurs du thème.
static func terrain() -> Texture2D:
	return ThemeStore.texture("terrain")
