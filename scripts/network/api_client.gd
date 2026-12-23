extends Node
# Transport VP1.0 : handshake, identification, reprise. Ne connaît pas les règles du jeu.

signal status_changed(message: String)
signal authenticated(profile: Dictionary)
signal connection_failed(message: String) # définitif : plus de reprise
signal connection_lost() # une reprise est tentée
signal connection_resumed()
signal message_received(message: Dictionary)

const PROTOCOL_VERSION := "1.0"
const CLIENT_VERSION := "godot-0.1"
const CONTRACT_PATH := "res://contracts/constantes.json"
const RESUME_WINDOW := 60.0 # secondes, comme le serveur
const RETRY_DELAY := 2.0
const SILENCE_MAX := 5.0 # en partie, le serveur parle 20 fois par seconde

var socket := WebSocketPeer.new()
var pseudo := "Alice"
var contract_warning := ""
var expect_traffic := false # vrai pendant une partie : active la détection du silence

var _url := ""
var _active := false
var _closing := false
var _hello_sent := false
var _authenticated := false
var _token := ""
var _resuming := false
var _resume_left := 0.0
var _retry_left := 0.0
var _silence := 0.0


func connect_to_server(url: String, player_name: String) -> void:
	pseudo = player_name
	_url = url
	_token = ""
	_resuming = false
	contract_warning = ""
	status_changed.emit("Connexion à " + url)
	if not _open_socket():
		_fail("Adresse invalide : " + url)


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

	socket.poll()
	var state := socket.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN:
		if not _hello_sent:
			_hello_sent = true
			send("hello", {"version_client": CLIENT_VERSION})

		# Au retour d'arrière-plan, plusieurs secondes de messages arrivent d'un coup.
		if socket.get_available_packet_count() > 0:
			_silence = 0.0
		elif expect_traffic:
			_silence += delta

		while _active and socket.get_available_packet_count() > 0:
			_handle_message(socket.get_packet().get_string_from_utf8())

		if _silence > SILENCE_MAX:
			_lost()

	elif state == WebSocketPeer.STATE_CLOSED:
		_active = false
		if _closing:
			return
		# 1008 : jeton refusé ; 4001 : session reprise par une autre connexion.
		var code := socket.get_close_code()
		if code == 1008 or code == 4001:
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
	_token = ""
	expect_traffic = false
	socket.close()
	connection_failed.emit(message)


func _handle_message(raw_message: String) -> void:
	var message = JSON.parse_string(raw_message)

	if not message is Dictionary:
		_fail("Message JSON invalide")
		return

	var type: String = message.get("type", "")
	var payload: Dictionary = message.get("payload", {})

	if type == "welcome":
		_handle_welcome(payload)
	elif type == "connecte":
		_handle_connecte(payload)
	elif type == "error" or (type == "refus" and not _authenticated):
		_fail("Réponse serveur : " + str(payload.get("message", payload.get("code", "?"))))
	else:
		message_received.emit(message)


func _handle_welcome(payload: Dictionary) -> void:
	if not payload.get("version_acceptee", false):
		_fail("Version du protocole refusée")
		return

	if int(payload.get("version_contrat", -1)) != _get_local_contract_version():
		contract_warning = "ATTENTION : versions de contrat différentes"
		status_changed.emit(contract_warning)

	var identity := {"pseudo": pseudo}
	if _token != "":
		identity["jeton_reprise"] = _token
	send("connexion", identity)


func _handle_connecte(payload: Dictionary) -> void:
	_token = payload.get("jeton_reprise", "") # renouvelé à chaque reprise
	_authenticated = true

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
