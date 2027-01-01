extends RefCounted
# Cache des thèmes : fichiers rangés sous leur empreinte, listes et manifestes en
# JSON. Un fichier n'y est lu qu'après vérification de sa taille et de son SHA-256.

const ROOT := "user://themes/"
const FILES := "user://themes/fichiers/"


static func sha256(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()


static func is_sha256(text: String) -> bool:
	return RegEx.create_from_string("^[0-9a-f]{64}$").search(text) != null


# Octets de l'entrée de manifeste, ou vide si absent ou altéré.
static func read(entry: Dictionary) -> PackedByteArray:
	var hash := str(entry.get("sha256"))
	if not is_sha256(hash) or not FileAccess.file_exists(FILES + hash):
		return PackedByteArray()
	var bytes := FileAccess.get_file_as_bytes(FILES + hash)
	if bytes.size() != int(entry.get("taille", -1)) or sha256(bytes) != hash:
		return PackedByteArray()
	return bytes


# Faux si le contenu n'est pas celui annoncé. Écrit à côté puis renomme : un
# fichier incomplet n'est jamais visible sous son empreinte.
static func store(entry: Dictionary, bytes: PackedByteArray) -> bool:
	var hash := str(entry.get("sha256"))
	if not is_sha256(hash) or bytes.size() != int(entry.get("taille", -1)) or sha256(bytes) != hash:
		return false
	DirAccess.make_dir_recursive_absolute(FILES)
	var file := FileAccess.open(FILES + hash + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	return DirAccess.rename_absolute(FILES + hash + ".tmp", FILES + hash) == OK


# « name » est composé par le client à partir d'identifiants déjà vérifiés.
static func save_json(name: String, data: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ROOT)
	var file := FileAccess.open(ROOT + name + ".json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data))


static func load_json(name: String) -> Dictionary:
	if not FileAccess.file_exists(ROOT + name + ".json"):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROOT + name + ".json"))
	return data if data is Dictionary else {}
