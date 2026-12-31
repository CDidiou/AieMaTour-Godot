extends Node
# Transport VP1.0 : handshake, identification, reprise. Ne connaît pas les règles du jeu.

signal status_changed(message: String)
signal authenticated(profile: Dictionary)
signal connection_failed(message: String) # définitif : plus de reprise
signal connection_lost() # une reprise est tentée
signal connection_resumed()
signal message_received(message: Dictionary)

const PROTOCOL_VERSION := "2.0"
const CONTRACT_PATH := "res://contracts/constantes.json"
const RESUME_WINDOW := 60.0 # secondes, comme le serveur
const RETRY_DELAY := 2.0
const ATTEMPT_TIMEOUT := 5.0 # par adresse, avant d'essayer la suivante
# Fermetures sans reprise : message ou version refusés, jeton refusé, session reprise ailleurs.
const FINAL_CLOSE_CODES := [1002, 1008, 4001]
# Champs du payload que le client lit sans repli, et leur type.
const REQUIRED := {
	"welcome": {"version_acceptee": TYPE_BOOL},
	"connecte": {"profil": TYPE_DICTIONARY, "jeton_reprise": TYPE_STRING},
	"salons": {"salons": TYPE_ARRAY},
	"salon": {"salon": TYPE_DICTIONARY},
	"debut_partie": {"camp": TYPE_STRING, "catalogue": TYPE_ARRAY, "portee_tour": TYPE_FLOAT},
	"snapshot": {"soldats": TYPE_ARRAY, "tours": TYPE_ARRAY, "tirs": TYPE_ARRAY,
			"energie": TYPE_FLOAT, "energie_max": TYPE_FLOAT},
	"action_result": {"status": TYPE_STRING},
	"game_event": {"event_type": TYPE_STRING, "data": TYPE_DICTIONARY},
}
const PING_DELAY := 2.0
const SILENCE_MAX := 7.0 # sans même un « pong », la liaison est morte

var socket := WebSocketPeer.new()
var access_code := "" # demandé aux invités venant d'Internet ; vide sinon
var contract_warning := ""
var server_version := "" # annoncée par « welcome »
var min_server_version := "" # imposée par le serveur de joueurs ; vide : aucune
var expect_traffic := false # vrai pendant une partie : ping et détection du silence

var _url := ""
var _urls: Array = [] # adresses pas encore essayées
var _ticket := "" # sert une fois ; la reprise utilise le jeton
var _connecting := false # tant que « welcome » n'est pas arrivé
var _attempt_left := 0.0
var _active := false
var _closing := false
var _hello_sent := false
var _authenticated := false
var _token := ""
var _resuming := false
var _resume_left := 0.0
var _retry_left := 0.0
var _silence := 0.0
var _ping_left := 0.0
var _last_seq := 0


# La version se règle à un seul endroit : project.godot, application/config/version.
static func client_version() -> String:
	return "godot-" + str(ProjectSettings.get_setting("application/config/version", "inconnue"))


# Seuls les trois nombres « majeure.mineure.correctif » comptent. Une version
# illisible est tenue pour trop ancienne.
static func is_older(version: String, minimum: String) -> bool:
	if minimum == "":
		return false
	var pattern := RegEx.create_from_string("^([0-9]{1,4})\\.([0-9]{1,4})\\.([0-9]{1,4})")
	var found := pattern.search(version)
	if found == null:
		return true
	var required := minimum.split(".")
	for i in 3:
		var have := found.get_string(i + 1).to_int()
		var need := required[i].to_int() if i < required.size() else 0
		if have != need:
			return have < need
	return false


# Essaie les adresses dans l'ordre ; le ticket vient du serveur de joueurs.
func connect_to_server(urls: Array, ticket: String) -> void:
	_urls = urls.duplicate()
	_ticket = ticket
	_token = ""
	_resuming = false
	contract_warning = ""
	_try_next_address()


func _try_next_address() -> void:
	while not _urls.is_empty():
		_url = _urls.pop_front()
		status_changed.emit("Connexion à " + _url)
		if _open_socket():
			_connecting = true
			_attempt_left = ATTEMPT_TIMEOUT
			return
	_fail("Serveur de jeu injoignable")


func send(type: String, payload: Dictionary = {}, partie_id := "") -> void:
	if socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return

	var message := {
		"version_protocole": PROTOCOL_VERSION,
		"type": type,
		"payload": payload
	}
	if partie_id != "":
		message["partie_id"] = partie_id

	var error := socket.send_text(JSON.stringify(message))
	if error != OK:
		push_warning("Erreur d'envoi : " + str(error))


func disconnect_from_server() -> void:
	_connecting = false
	_urls = []
	_ticket = ""
	_token = ""
	_resuming = false
	_authenticated = false
	expect_traffic = false
	# Les messages déjà envoyés partent avant la fermeture : on continue à poll().
	_closing = true
	socket.close()


func _open_socket() -> bool:
	socket = WebSocketPeer.new()
	_hello_sent = false
	_authenticated = false
	_closing = false
	_silence = 0.0
	_last_seq = 0 # le serveur recommence à 1 sur chaque connexion
	_active = socket.connect_to_url(_url) == OK
	return _active


func _process(delta: float) -> void:
	if _resuming:
		_resume_left -= delta
		if _resume_left <= 0.0:
			_fail("Reprise impossible : délai dépassé")
			return
		if not _active:
			_retry_left -= delta
			if _retry_left <= 0.0:
				_retry_left = RETRY_DELAY
				_open_socket()

	if not _active:
		return

	if _connecting:
		_attempt_left -= delta
		if _attempt_left <= 0.0:
			socket.close()
			_try_next_address()
			return

	socket.poll()
	var state := socket.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN:
		if not _hello_sent:
			_hello_sent = true
			send("hello", {"version_client": client_version()})

		# Au retour d'arrière-plan, plusieurs secondes de messages arrivent d'un coup.
		if socket.get_available_packet_count() > 0:
			_silence = 0.0
		elif expect_traffic:
			_silence += delta

		if expect_traffic:
			_ping_left -= delta
			if _ping_left <= 0.0:
				_ping_left = PING_DELAY
				send("ping", {"horodatage_client": Time.get_ticks_msec() / 1000.0})

		while _active and socket.get_available_packet_count() > 0:
			_handle_message(socket.get_packet().get_string_from_utf8())

		if _silence > SILENCE_MAX:
			_lost()

	elif state == WebSocketPeer.STATE_CLOSED:
		# Des messages peuvent rester à lire : ils passent avant la fermeture.
		while _active and socket.get_available_packet_count() > 0:
			_handle_message(socket.get_packet().get_string_from_utf8())
		if not _active:
			return
		_active = false
		if _closing:
			return
		var code := socket.get_close_code()
		if _connecting and code not in FINAL_CLOSE_CODES:
			_try_next_address()
		elif code in FINAL_CLOSE_CODES:
			_fail("Session fermée par le serveur (%d)" % code)
		elif _token != "":
			_lost()
		else:
			_fail("Serveur injoignable ou connexion fermée")


func _lost() -> void:
	socket.close()
	_active = false
	_authenticated = false
	_silence = 0.0
	if not _resuming:
		_resuming = true
		_resume_left = RESUME_WINDOW
		_retry_left = 0.0
		connection_lost.emit()


func _fail(message: String) -> void:
	_active = false
	_resuming = false
	_connecting = false
	_urls = []
	_token = ""
	expect_traffic = false
	socket.close()
	connection_failed.emit(message)


func _handle_message(raw_message: String) -> void:
	var message = JSON.parse_string(raw_message)
	var problem := _envelope_problem(message)
	if problem != "":
		_fail("Message du serveur invalide : " + problem)
		return

	var seq := int(message["seq"])
	if seq <= _last_seq:
		push_warning("Message ignoré, seq %d déjà dépassé" % seq)
		return
	_last_seq = seq

	var type: String = message["type"]
	var payload: Dictionary = message["payload"]

	if type == "welcome":
		_handle_welcome(payload)
	elif type == "connecte":
		_handle_connecte(payload)
	elif type == "error" or (type == "refus" and not _authenticated):
		_fail("Réponse serveur : " + str(payload.get("message", payload.get("code", "?"))))
	else:
		message_received.emit(message)


# Chaîne vide si le message est exploitable, sinon ce qui ne va pas.
func _envelope_problem(message: Variant) -> String:
	if not message is Dictionary:
		return "JSON illisible"
	var version = message.get("version_protocole")
	if not version is String or version != PROTOCOL_VERSION:
		return "version_protocole"
	var type = message.get("type")
	if not type is String or type == "":
		return "type"
	if not message.get("payload") is Dictionary:
		return "payload"
	if typeof(message.get("seq")) != TYPE_FLOAT:
		return "seq"
	if type in ["debut_partie", "snapshot", "partie_finished"] \
			and not message.get("partie_id") is String:
		return "partie_id"
	if type == "snapshot" and typeof(message.get("tick")) != TYPE_FLOAT:
		return "tick"
	var fields: Dictionary = REQUIRED.get(type, {})
	for field in fields:
		if typeof(message["payload"].get(field)) != fields[field]:
			return "%s.%s" % [type, field]
	return ""


func _handle_welcome(payload: Dictionary) -> void:
	_connecting = false
	_urls = []
	if not payload.get("version_acceptee", false):
		_fail("Version du protocole refusée")
		return

	server_version = str(payload.get("version_serveur", "inconnue"))
	# Avant « connexion » : le ticket n'est pas consommé.
	if is_older(server_version, min_server_version):
		_fail("Ce serveur de jeu doit être mis à jour (version %s, %s au moins)"
				% [server_version, min_server_version])
		return

	# Champ facultatif : un serveur plus ancien ne l'annonce pas, on ne peut alors rien comparer.
	var server_contract = payload.get("version_contrat")
	if server_contract != null and int(server_contract) != _get_local_contract_version():
		contract_warning = "ATTENTION : versions de contrat différentes"
		status_changed.emit(contract_warning)

	if _token != "":
		send("connexion", {"jeton_reprise": _token})
		return
	var identity := {"ticket": _ticket}
	if access_code != "":
		identity["code_acces"] = access_code
	send("connexion", identity)


func _handle_connecte(payload: Dictionary) -> void:
	_token = payload.get("jeton_reprise", "") # renouvelé à chaque reprise
	_authenticated = true
	_ticket = ""

	if _resuming:
		_resuming = false
		connection_resumed.emit()
	else:
		authenticated.emit(payload.get("profil", {}))


func _get_local_contract_version() -> int:
	var data = JSON.parse_string(FileAccess.get_file_as_string(CONTRACT_PATH))

	if not data is Dictionary:
		push_error("Fichier constantes.json absent ou invalide")
		return -1

	return int(data.get("version_contrat", -1))
