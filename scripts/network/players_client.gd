extends Node
# Serveur de joueurs : annuaire des serveurs de jeu et tickets invités.
# API : contrat/api.yaml du dépôt AieMaTour-Players.

signal servers_received(servers: Array) # {instance_id, nom, adresses, code_invite_requis…}
signal ticket_received(ticket: String, addresses: Array)
signal failed(message: String)

const DEFAULT_PORT := 8780
const TIMEOUT := 8.0 # secondes

var _http: HTTPRequest
var _asked := "" # « serveurs » ou « ticket »


func _init() -> void:
	_http = HTTPRequest.new()
	_http.timeout = TIMEOUT
	add_child(_http)
	_http.request_completed.connect(_on_completed)


# « 192.168.1.20 » devient « http://192.168.1.20:8780 » ; une adresse avec son
# schéma est prise telle quelle. Vide si la saisie est invalide.
static func normalize(text: String) -> String:
	var url := text.strip_edges().rstrip("/")
	if url == "" or " " in url:
		return ""
	if "://" in url:
		var scheme := url.get_slice("://", 0).to_lower()
		var rest := url.substr(scheme.length() + 3)
		if scheme not in ["http", "https"] or rest == "":
			return ""
		return scheme + "://" + rest
	if ":" not in url:
		url += ":%d" % DEFAULT_PORT
	return "http://" + url


func list_servers(base_url: String) -> void:
	_request("serveurs", base_url + "/v1/serveurs", HTTPClient.METHOD_GET)


func request_ticket(base_url: String, instance_id: String) -> void:
	_request("ticket", base_url + "/v1/tickets", HTTPClient.METHOD_POST,
			JSON.stringify({"instance_id": instance_id}))


# Abandonne la demande en cours : aucun signal ne suivra.
func cancel() -> void:
	_asked = ""
	_http.cancel_request()


func _request(what: String, url: String, method: HTTPClient.Method, body := "") -> void:
	cancel()
	_asked = what
	var headers := PackedStringArray(["Content-Type: application/json"]) if body != "" \
			else PackedStringArray()
	if _http.request(url, headers, method, body) != OK:
		_asked = ""
		# Différé : l'appelant a fini de se préparer quand l'échec lui parvient.
		failed.emit.call_deferred("Adresse du serveur de joueurs invalide")


func _on_completed(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var asked := _asked
	_asked = ""
	if result != HTTPRequest.RESULT_SUCCESS:
		failed.emit("Serveur de joueurs injoignable")
		return
	var json := JSON.new()
	var data: Variant = null
	if json.parse(body.get_string_from_utf8()) == OK:
		data = json.data
	if not data is Dictionary:
		failed.emit("Réponse du serveur de joueurs illisible (%d)" % status)
	elif status != 200:
		failed.emit(str(data.get("message", "Demande refusée (%d)" % status)))
	elif asked == "serveurs" and data.get("serveurs") is Array:
		servers_received.emit(data["serveurs"].filter(_is_server))
	elif asked == "ticket" and data.get("ticket") is String and _are_addresses(data.get("adresses")):
		ticket_received.emit(data["ticket"], data["adresses"])
	else:
		failed.emit("Réponse du serveur de joueurs inattendue")


static func _is_server(entry: Variant) -> bool:
	return entry is Dictionary and entry.get("instance_id") is String \
			and entry.get("nom") is String and _are_addresses(entry.get("adresses"))


static func _are_addresses(value: Variant) -> bool:
	return value is Array and not value.is_empty() \
			and value.all(func(a): return a is String and (a.begins_with("ws://") or a.begins_with("wss://")))
