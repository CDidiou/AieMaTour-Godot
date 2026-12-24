extends RefCounted
# Thèmes embarqués : resources/themes/<nom>.json. Les chemins d'un thème sont
# relatifs à resources/. Une valeur absente ou fautive laisse le repli du code.

const ROOT := "res://resources/"
const THEMES_DIR := "res://resources/themes/"
const DEFAULT_NAME := "classic"
const PREFS_PATH := "user://client.cfg"
const REQUIRED_IMAGES := ["golem", "ninja", "archer", "dragon", "pirate", "mage"]

static var _data := {}
static var _name := ""
static var _loaded := false
static var load_error := "" # motif du dernier échec au démarrage, à montrer à l'écran


static func current_name() -> String:
	_ensure()
	return _name


static func available() -> PackedStringArray:
	var names := PackedStringArray()
	for file in ResourceLoader.list_directory(THEMES_DIR):
		if file.ends_with(".json"):
			names.append(file.get_basename())
	names.sort()
	return names


static func label(theme_name: String) -> String:
	var data := _read(theme_name)
	var nom = data.get("nom")
	return str(nom.get("valeur", theme_name)) if nom is Dictionary else theme_name


# Charge le thème ; en cas d'échec, rend le motif et garde le thème en place.
static func select(theme_name: String) -> String:
	var data := _read(theme_name)
	var error := _check(data)
	if error != "":
		push_warning("Thème %s refusé : %s" % [theme_name, error])
		return error
	_data = data
	_name = theme_name
	_loaded = true
	return ""


static func color(path: String, fallback: Color) -> Color:
	var value = _value(path)
	if value is String and value.length() == 7 and Color.html_is_valid(value):
		return Color.html(value)
	return fallback


static func number(path: String, fallback: int) -> int:
	var value = _value(path)
	return int(value) if value is float or value is int else fallback


static func texture(key: String) -> Texture2D:
	return _resource("images", key) as Texture2D


static func font(key: String) -> Font:
	return _resource("polices", key) as Font


static func sound(key: String) -> AudioStream:
	return _resource("sons", key) as AudioStream


# Police de texte du thème sur toute l'application (fenêtres de dialogue comprises).
static func apply(window: Window) -> void:
	var normal := font("normale")
	if normal == null:
		window.theme = null
		return
	var ui := Theme.new()
	ui.default_font = normal
	window.theme = ui


static func apply_title(control: Control) -> void:
	var title := font("titre")
	if title == null:
		control.remove_theme_font_override("font")
	else:
		control.add_theme_font_override("font", title)


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	var wanted := str(prefs.get_value("affichage", "theme", DEFAULT_NAME))
	var error := select(wanted)
	if error != "":
		load_error = "Thème « %s » non chargé : %s" % [wanted, error]
		if wanted != DEFAULT_NAME:
			error = select(DEFAULT_NAME)
			if error != "":
				load_error += "\nThème « %s » non chargé : %s" % [DEFAULT_NAME, error]


static func _value(path: String):
	_ensure()
	var node = _data
	for key in path.split("."):
		if not node is Dictionary:
			return null
		node = node.get(key)
	return node


static func _resource(category: String, key: String) -> Resource:
	var relative = _value(category + "." + key)
	if not (relative is String and _safe(relative)) or not ResourceLoader.exists(ROOT + relative):
		return null
	return load(ROOT + relative)


static func _read(theme_name: String) -> Dictionary:
	var valid := RegEx.create_from_string("^[a-zA-Z0-9_-]+$")
	var path := THEMES_DIR + theme_name + ".json"
	if valid.search(theme_name) == null or not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


static func _safe(relative: String) -> bool:
	if relative.is_empty() or relative.contains("\\") or relative.contains(":"):
		return false
	for segment in relative.split("/"):
		if segment in ["", ".", ".."]:
			return false
	return true


static func _why(relative: String) -> String:
	return "non importée par Godot" if FileAccess.file_exists(ROOT + relative) else "absente"


# Mêmes exigences que le chargeur Python : sections présentes, chemins internes,
# six images de personnages. Les autres fichiers absents sont de simples avertissements.
static func _check(data: Dictionary) -> String:
	if data.is_empty():
		return "fichier .json absent ou invalide dans " + THEMES_DIR
	for section in ["nom", "game", "images"]:
		if not data.get(section) is Dictionary:
			return "section « %s » manquante" % section
	for category in ["images", "polices", "sons"]:
		var files = data.get(category, {})
		if not files is Dictionary:
			return "section « %s » invalide" % category
		for key in files:
			var relative = files[key]
			if not (relative is String and _safe(relative)):
				return "chemin interdit : %s.%s" % [category, key]
			var found := ResourceLoader.exists(ROOT + relative)
			if category == "images" and key in REQUIRED_IMAGES and not found:
				return "image de personnage %s : %s" % [_why(relative), ROOT + relative]
			if not found:
				push_warning("Ressource %s : %s (%s)" % [_why(relative), key, relative])
	for key in REQUIRED_IMAGES:
		if not data["images"].has(key):
			return "image de personnage non déclarée : " + key
	return ""
