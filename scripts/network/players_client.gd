extends Node
# Serveur de joueurs : sessions de compte, annuaire des serveurs de jeu et tickets.
# API : contrat/api.yaml du dépôt AieMaTour-Players.

signal servers_received(servers: Array) # {instance_id, nom, adresses, code_invite_requis…}
signal ticket_received(ticket: String, addresses: Array, min_server_version: String)
signal logged_in(session: String, pseudo: String)
signal session_refused() # la session présentée ne vaut plus rien
signal statistics_received(statistics: Dictionary) # duels du compte
signal email_received(email: String) # vide : aucune adresse
signal password_changed()
signal email_changed(email: String)
signal failed(message: String)

const ApiClient := preload("res://scripts/network/api_client.gd")
const DEFAULT_PORT := 8780
const TIMEOUT := 8.0 # secondes
const PASSWORD_MIN := 8 # caractères

var session := "" # présentée avec les demandes ; vide pour un invité
var _http: HTTPRequest
var _goodbye: HTTPRequest # fermeture de session : n'est pas abandonnée avec le reste
var _profile: HTTPRequest # profil du compte : n'interrompt pas les autres demandes
var _asked := "" # « serveurs », « ticket », « session », « mot de passe » ou « e-mail »
var _email := "" # adresse en cours d'envoi


func _init() -> void:
	_http = HTTPRequest.new()
	_http.timeout = TIMEOUT
	_http.max_redirects = 0 # ne pas suivre ailleurs avec un mot de passe ou une session
	add_child(_http)
	_goodbye = HTTPRequest.new()
	_goodbye.timeout = TIMEOUT
	_goodbye.max_redirects = 0
	add_child(_goodbye)
	_http.request_completed.connect(_on_completed)
	_profile = HTTPRequest.new()
	_profile.timeout = TIMEOUT
	_profile.max_redirects = 0
	add_child(_profile)
	_profile.request_completed.connect(_on_profile_completed)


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


# « 4/5/1990 » ou « 04051990 » devient « 1990-05-04 » ; vide si la date n'existe pas.
static func parse_birthdate(text: String) -> String:
	var clean := text.strip_edges().replace("-", "/").replace(".", "/").replace(" ", "/")
	if clean.length() == 8 and clean.is_valid_int():
		clean = clean.substr(0, 2) + "/" + clean.substr(2, 2) + "/" + clean.substr(4)
	var parts := clean.split("/")
	if parts.size() != 3 or parts[2].length() != 4 \
			or not Array(parts).all(func(p): return p.is_valid_int()):
		return ""
	var day := parts[0].to_int()
	var month := parts[1].to_int()
	var year := parts[2].to_int()
	var leap := year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)
	var days := [31, 29 if leap else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	if year < 1900 or month < 1 or month > 12 or day < 1 or day > days[month - 1]:
		return ""
	var result := "%04d-%02d-%02d" % [year, month, day]
	return "" if result > Time.get_date_string_from_system() else result


# Mot de passe et session ne passent en clair que sur le réseau local.
static func is_safe_for_account(url: String) -> bool:
	if url.begins_with("https://"):
		return true
	if not url.begins_with("http://"):
		return false
	var authority := url.substr(7).get_slice("/", 0).to_lower()
	if authority == "" or "@" in authority or "?" in authority or "#" in authority:
		return false
	if authority.begins_with("["):
		return authority.begins_with("[::1]")
	var host := authority.get_slice(":", 0)
	if host.ends_with(".local"):
		return true
	if "." not in host: # nom de machine du réseau local, pas un nombre
		return not host.is_valid_int() and not host.begins_with("0x")
	var parts := host.split(".")
	if parts.size() != 4 or not Array(parts).all(func(p): return p.is_valid_int()):
		return false
	var first := parts[0].to_int()
	var second := parts[1].to_int()
	return first == 127 or first == 10 or (first == 192 and second == 168) \
			or (first == 172 and second >= 16 and second <= 31)


func login(base_url: String, identifiant: String, password: String) -> void:
	session = ""
	_request("session", base_url + "/v1/sessions", HTTPClient.METHOD_POST,
			JSON.stringify({"identifiant": identifiant, "mot_de_passe": password}))


# Inscription : la réponse ouvre une session, comme « login ».
func register(base_url: String, identifiant: String, pseudo: String, password: String,
		code: String, email: String, birthdate: String) -> void:
	session = ""
	_request("session", base_url + "/v1/comptes", HTTPClient.METHOD_POST, JSON.stringify({
		"identifiant": identifiant, "pseudo": pseudo, "mot_de_passe": password,
		"code": code, "email": null if email == "" else email,
		"date_naissance": birthdate}))


func change_password(base_url: String, old_password: String, new_password: String) -> void:
	_request("mot de passe", base_url + "/v1/moi/mot-de-passe", HTTPClient.METHOD_PUT,
			JSON.stringify({"ancien": old_password, "nouveau": new_password}))


# Une adresse vide retire celle qui était enregistrée.
func set_email(base_url: String, email: String) -> void:
	_email = email
	_request("e-mail", base_url + "/v1/moi/email", HTTPClient.METHOD_PUT,
			JSON.stringify({"email": null if email == "" else email}))


# Sans attendre la réponse : la session est oubliée ici dans tous les cas.
func logout(base_url: String, closed_session: String) -> void:
	_goodbye.cancel_request()
	_goodbye.request(base_url + "/v1/sessions/courante",
			PackedStringArray(["Authorization: Bearer " + closed_session]), HTTPClient.METHOD_DELETE)


func list_servers(base_url: String) -> void:
	_request("serveurs", base_url + "/v1/serveurs", HTTPClient.METHOD_GET)


func request_ticket(base_url: String, instance_id: String) -> void:
	_request("ticket", base_url + "/v1/tickets", HTTPClient.METHOD_POST,
			JSON.stringify({"instance_id": instance_id}))


# Le serveur de joueurs refuse un client trop ancien.
func _headers_for_request() -> PackedStringArray:
	var headers := PackedStringArray(["X-AieMaTour-Version: " + ApiClient.client_version()])
	if session != "":
		headers.append("Authorization: Bearer " + session)
	return headers


# Statistiques et adresse du compte, demandées au menu. Un échec n'empêche rien,
# mais une session refusée ou un client trop ancien sont signalés.
func request_statistics(base_url: String) -> void:
	_profile.cancel_request()
	if session != "":
		_profile.request(base_url + "/v1/moi", _headers_for_request())


# Abandonne les demandes en cours : aucun signal ne suivra.
func cancel() -> void:
	_asked = ""
	_http.cancel_request()
	_profile.cancel_request()


func _on_profile_completed(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not data is Dictionary:
		return
	if status == 401:
		session_refused.emit()
		return
	if status == 426:
		failed.emit(str(data.get("message", "Mettez le jeu à jour")))
		return
	if status != 200:
		return
	var email: Variant = data.get("email")
	email_received.emit(email if email is String else "")
	if not data.get("statistiques") is Dictionary:
		return
	var statistics: Dictionary = data["statistiques"]
	for key in ["victoires", "defaites", "egalites", "interruptions"]:
		if not (statistics.get(key) is float or statistics.get(key) is int):
			return
	statistics_received.emit(statistics)


func _request(what: String, url: String, method: HTTPClient.Method, body := "") -> void:
	_asked = ""
	_http.cancel_request()
	_asked = what
	var headers := _headers_for_request()
	if body != "":
		headers.append("Content-Type: application/json")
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
	if status == 204 and asked == "mot de passe": # réponses sans contenu
		password_changed.emit()
		return
	if status == 204 and asked == "e-mail":
		email_changed.emit(_email)
		return
	var json := JSON.new()
	var data: Variant = null
	if json.parse(body.get_string_from_utf8()) == OK:
		data = json.data
	if not data is Dictionary:
		failed.emit("Réponse du serveur de joueurs illisible (%d)" % status)
	elif status == 401 and asked != "session" and session != "":
		session_refused.emit()
	elif status != 200:
		failed.emit(str(data.get("message", "Demande refusée (%d)" % status)))
	elif asked == "serveurs" and data.get("serveurs") is Array:
		servers_received.emit(data["serveurs"].filter(_is_server))
	elif asked == "ticket" and data.get("ticket") is String and _are_addresses(data.get("adresses")):
		ticket_received.emit(data["ticket"], data["adresses"], str(data.get("version_min_serveur", "")))
	elif asked == "session" and _is_session(data):
		logged_in.emit(data["session"], data["profil"]["pseudo"])
	else:
		failed.emit("Réponse du serveur de joueurs inattendue")


static func _is_session(data: Dictionary) -> bool:
	var token: Variant = data.get("session")
	var profile: Variant = data.get("profil")
	# La session part ensuite dans un en-tête : ni espace ni saut de ligne.
	return token is String and token != "" and not " " in token and not "\n" in token \
			and not "\r" in token and profile is Dictionary and profile.get("pseudo") is String


static func _is_server(entry: Variant) -> bool:
	return entry is Dictionary and entry.get("instance_id") is String \
			and entry.get("nom") is String and _are_addresses(entry.get("adresses"))


static func _are_addresses(value: Variant) -> bool:
	return value is Array and not value.is_empty() \
			and value.all(func(a): return a is String and (a.begins_with("ws://") or a.begins_with("wss://")))
