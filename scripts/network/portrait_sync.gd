extends "res://scripts/network/theme_sync.gd"
# Portraits du Mode amusant d'un serveur de jeu. Ils sont gardés à part des thèmes,
# et tout ce qui n'est plus publié est effacé de l'appareil dès que le serveur de
# joueurs le dit. Hors d'atteinte, ce qui est en cache reste utilisable.

# « available » : le serveur de jeu propose le mode. « images » : « golem » ->
# texture, vide si le mode n'est pas demandé.
signal loaded(available: bool, images: Dictionary, message: String)

const DIRECTORY := "user://portraits/"
const PORTRAIT_MAX := 30720
const FAILURE := "Des portraits n'ont pas été téléchargés : décochez puis recochez pour réessayer"

var _composition: Array = []
var _available := false


# Dès que le serveur de jeu est choisi. Rien n'est téléchargé si « wanted » est faux.
func begin(base_url: String, instance_id: String, session: String, wanted: bool) -> void:
	cancel()
	_url = base_url
	_instance = instance_id
	_session = session
	_composition = []
	_available = false
	var generation := _generation
	if session == "": # des visages : jamais pour un invité, même depuis le cache
		forget_all()
		await get_tree().process_frame
		if generation == _generation:
			loaded.emit(false, {}, "")
		return
	var data := {}
	if _is_id(instance_id, "^[a-z0-9-]{3,32}$"):
		var response := await _fetch("/v1/instances/%s/portraits" % instance_id, LIST_MAX)
		if generation != _generation:
			return
		data = _json(response)
		if data.get("portraits") is Array:
			ThemeCache.save_json("portraits_" + instance_id, data)
		else:
			data = ThemeCache.load_json("portraits_" + instance_id)
		_available = data.get("disponible") == true
		for entry in data.get("portraits", []):
			if entry is Dictionary and str(entry.get("personnage")) in ThemeStore.REQUIRED_IMAGES \
					and ThemeCache.is_sha256(str(entry.get("sha256"))):
				_composition.append(entry)
		_purge()
	if wanted:
		download()
	else:
		loaded.emit(_available, {}, "")


# Efface de l'appareil les portraits de tous les serveurs de jeu.
static func forget_all() -> void:
	var directory := DirAccess.open(DIRECTORY)
	if directory == null:
		return
	for folder in directory.get_directories():
		var inner := DirAccess.open(DIRECTORY + folder)
		if inner != null:
			for file_name in inner.get_files():
				inner.remove(file_name)
		directory.remove(folder)


# Les fichiers manquants, puis les textures.
func download() -> void:
	_stop_requests()
	var generation := _generation
	var images := {}
	var message := ""
	for entry in _composition:
		var bytes := _read(entry)
		if bytes.is_empty():
			var size := int(entry.get("taille", 0))
			if size > 0 and size <= PORTRAIT_MAX:
				var response := await _fetch("/v1/instances/%s/portraits/%s" % [_instance, entry["sha256"]], size)
				if generation != _generation:
					return
				if not response.is_empty():
					_store(entry, response[0])
					bytes = _read(entry)
		var image := Image.new()
		if bytes.is_empty() or image.load_webp_from_buffer(bytes) != OK:
			message = FAILURE
			continue
		images[entry["personnage"]] = ImageTexture.create_from_image(image)
	await get_tree().process_frame # toujours après le retour de l'appelant
	if generation == _generation:
		loaded.emit(_available, images, message)


func _folder() -> String:
	return DIRECTORY + _instance + "/"


# Les octets d'un portrait, vérifiés ; vide sinon.
func _read(entry: Dictionary) -> PackedByteArray:
	var path: String = _folder() + str(entry["sha256"])
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != entry["sha256"]:
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)


func _store(entry: Dictionary, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(_folder())
	var path: String = _folder() + str(entry["sha256"])
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return
	file.store_buffer(bytes)
	file.close()
	if FileAccess.get_sha256(path + ".tmp") == entry["sha256"]:
		DirAccess.rename_absolute(path + ".tmp", path)
	else:
		DirAccess.remove_absolute(path + ".tmp")


func _purge() -> void:
	var kept := _composition.map(func(entry): return str(entry["sha256"]))
	var directory := DirAccess.open(_folder())
	if directory == null:
		return
	for file_name in directory.get_files():
		if file_name not in kept:
			directory.remove(file_name)
