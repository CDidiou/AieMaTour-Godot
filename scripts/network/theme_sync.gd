extends Node
# Thèmes d'un serveur de jeu, demandés au serveur de joueurs : liste, manifeste,
# fichiers absents du cache, puis application. Hors d'atteinte, ce qui est déjà en
# cache reste utilisable.

signal listed(themes: Array, default_id: String) # {id, nom, publication} ; sans le classique
signal applied(theme_id: String)
signal failed(message: String)

const ApiClient := preload("res://scripts/network/api_client.gd")
const ThemeStore := preload("res://scripts/theme_store.gd")
const ThemeCache := preload("res://scripts/theme_cache.gd")
const TIMEOUT := 15.0 # secondes par demande
const LIST_MAX := 65536 # octets
const FILE_MAX := 4194304

var _url := ""
var _instance := ""
var _session := ""
var _themes: Array = []
var _generation := 0 # un nouveau choix rend caduques les demandes en cours


func start(base_url: String, instance_id: String, session: String) -> void:
	cancel()
	_url = base_url
	_instance = instance_id
	_session = session
	_themes = []
	var generation := _generation
	var cache_name := "liste_" + instance_id
	var data := {}
	if _is_id(instance_id, "^[a-z0-9-]{3,32}$"):
		var response := await _fetch("/v1/instances/%s/themes" % instance_id, LIST_MAX)
		if generation != _generation:
			return
		data = _json(response)
		if data.get("themes") is Array:
			ThemeCache.save_json(cache_name, data)
		else:
			data = ThemeCache.load_json(cache_name)
	for entry in data.get("themes", []):
		if entry is Dictionary and entry.get("nom") is String and entry.get("publication") is float \
				and _is_id(str(entry.get("id")), "^[a-z0-9_-]{1,32}$"):
			_themes.append(entry)
	var default_id: Variant = data.get("defaut")
	listed.emit(_themes, default_id if default_id is String else "")


func apply(theme_id: String) -> void:
	_stop_requests()
	var generation := _generation
	if theme_id == ThemeStore.DEFAULT_NAME:
		ThemeStore.select_classic()
		applied.emit(theme_id)
		return
	var found := _themes.filter(func(t): return t["id"] == theme_id)
	if found.is_empty():
		failed.emit("Thème « %s » indisponible sur ce serveur" % theme_id)
		return
	var publication := int(found[0]["publication"])
	var cache_name := "manifeste_%s_%s_%d" % [_instance, theme_id, publication]
	var manifest := ThemeCache.load_json(cache_name) # immuable
	if manifest.is_empty():
		var response := await _fetch("/v1/instances/%s/themes/%s/%d" % [_instance, theme_id, publication], LIST_MAX)
		if generation != _generation:
			return
		manifest = _json(response)
		if not manifest.get("ressources") is Array:
			failed.emit("Thème non téléchargé : serveur de joueurs injoignable ou refus")
			return
	for entry in manifest.get("ressources", []):
		if not entry is Dictionary or not ThemeCache.is_sha256(str(entry.get("sha256"))):
			failed.emit("Thème défectueux : manifeste incorrect")
			return
		if not ThemeCache.read(entry).is_empty():
			continue
		var size := int(entry.get("taille", 0))
		if size <= 0 or size > FILE_MAX:
			failed.emit("Thème défectueux : fichier trop gros")
			return
		var response := await _fetch("/v1/fichiers/" + entry["sha256"], size)
		if generation != _generation:
			return
		if response.is_empty():
			failed.emit("Thème non téléchargé : serveur de joueurs injoignable ou refus")
			return
		if not ThemeCache.store(entry, response[0]):
			failed.emit("Thème défectueux : " + str(entry.get("id")))
			return
	var error := ThemeStore.select_downloaded(manifest, ThemeCache.read)
	if error != "":
		failed.emit("Thème défectueux : " + error)
		return
	ThemeCache.save_json(cache_name, manifest)
	applied.emit(theme_id)


# Abandonne les demandes en cours : aucun signal ne suivra.
func cancel() -> void:
	_stop_requests()


func _stop_requests() -> void:
	_generation += 1
	for child in get_children():
		remove_child(child)
		child.queue_free()


# [corps] si la réponse est « 200 », sinon [].
func _fetch(path: String, limit: int) -> Array:
	var request := HTTPRequest.new()
	request.timeout = TIMEOUT
	request.max_redirects = 0
	request.body_size_limit = limit
	add_child(request)
	var headers := PackedStringArray(["X-AieMaTour-Version: " + ApiClient.client_version()])
	if _session != "":
		headers.append("Authorization: Bearer " + _session)
	if request.request(_url + path, headers) != OK:
		request.queue_free()
		await get_tree().process_frame
		return []
	var response: Array = await request.request_completed
	request.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
		return []
	return [response[3]]


static func _json(response: Array) -> Dictionary:
	if response.is_empty():
		return {}
	var data: Variant = JSON.parse_string(response[0].get_string_from_utf8())
	return data if data is Dictionary else {}


static func _is_id(text: String, pattern: String) -> bool:
	return RegEx.create_from_string(pattern).search(text) != null
