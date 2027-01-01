extends RefCounted
# Thème affiché : le classique, embarqué (resources/themes/classic.json, chemins
# relatifs à resources/), ou un thème téléchargé, chargé depuis le cache d'après
# son manifeste. L'affichage ne sait pas d'où viennent les ressources. Une
# ressource absente d'un thème téléchargé est prise dans le classique ; une valeur
# absente ou fautive laisse le repli du code.

const ROOT := "res://resources/"
const THEMES_DIR := "res://resources/themes/"
const DEFAULT_NAME := "classic"
const PREFS_PATH := "user://client.cfg"
const REQUIRED_IMAGES := ["golem", "ninja", "archer", "dragon", "pirate", "mage"]

static var _data := {} # thème affiché : couleurs et mise en page
static var _classic := {}
static var _downloaded := {} # « images.golem » -> Resource ; vide : classique
static var _name := ""
static var _portraits := {} # Mode amusant : « golem » -> texture, par-dessus le thème
static var _loaded := false
static var load_error := "" # le classique lui-même est fautif : à montrer à l'écran


static func current_name() -> String:
	_ensure()
	return _name


static func select_classic() -> void:
	_ensure()
	_data = _classic
	_downloaded = {}
	_name = DEFAULT_NAME


# Construit toutes les ressources d'un manifeste puis seulement les adopte : au
# moindre échec, rend le motif et garde le thème en place. « read » rend les octets
# vérifiés d'une entrée du manifeste.
static func select_downloaded(manifest: Dictionary, read: Callable) -> String:
	_ensure()
	var data: Variant = manifest.get("donnees")
	var entries: Variant = manifest.get("ressources")
	if not data is Dictionary or not entries is Array:
		return "manifeste incomplet"
	var built := {}
	for entry in entries:
		if not entry is Dictionary:
			return "manifeste incomplet"
		var key := str(entry.get("id"))
		var bytes: PackedByteArray = read.call(entry)
		if bytes.is_empty():
			return "fichier absent ou altéré : " + key
		var resource := _build(key.get_slice(".", 0), str(entry.get("format")), bytes)
		if resource == null:
			return "fichier illisible : " + key
		built[key] = resource
	for key in REQUIRED_IMAGES:
		if not built.has("images." + key):
			return "image de personnage absente : " + key
	_data = data
	_downloaded = built
	_name = str(manifest.get("theme_id"))
	return ""


# Seuls des formats de données connus sont lus : jamais de scène ni de script.
static func _build(category: String, format: String, bytes: PackedByteArray) -> Resource:
	match [category, format]:
		["images", "png"], ["images", "webp"]:
			var image := Image.new()
			var error := image.load_png_from_buffer(bytes) if format == "png" \
					else image.load_webp_from_buffer(bytes)
			if error != OK or image.get_width() > 2048 or image.get_height() > 2048:
				return null
			return ImageTexture.create_from_image(image)
		["polices", "ttf"]:
			var file := FontFile.new()
			file.data = bytes
			return file
		["sons", "wav"]:
			return AudioStreamWAV.load_from_buffer(bytes)
		["sons", "ogg"]:
			return AudioStreamOggVorbis.load_from_buffer(bytes)
	return null


static func color(path: String, fallback: Color) -> Color:
	var value = _value(path)
	if value is String and value.length() == 7 and Color.html_is_valid(value):
		return Color.html(value)
	return fallback


static func number(path: String, fallback: int) -> int:
	var value = _value(path)
	return int(value) if value is float or value is int else fallback


# Les portraits du Mode amusant remplacent les personnages partout, quel que soit le
# thème ; un personnage sans portrait garde l'image du thème.
static func set_portraits(images: Dictionary) -> void:
	_portraits = images


static func texture(key: String) -> Texture2D:
	var portrait: Texture2D = _portraits.get(key)
	return portrait if portrait != null else _resource("images", key) as Texture2D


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
	var data := _read(DEFAULT_NAME)
	var error := _check(data)
	if error != "":
		load_error = "Thème « %s » non chargé : %s" % [DEFAULT_NAME, error]
		data = {}
	_classic = data
	_data = data
	_name = DEFAULT_NAME


static func _value(path: String):
	_ensure()
	var node = _data
	for key in path.split("."):
		if not node is Dictionary:
			return null
		node = node.get(key)
	return node


static func _resource(category: String, key: String) -> Resource:
	_ensure()
	var downloaded: Resource = _downloaded.get(category + "." + key)
	if downloaded != null:
		return downloaded
	var files: Variant = _classic.get(category, {})
	var relative: Variant = files.get(key) if files is Dictionary else null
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
