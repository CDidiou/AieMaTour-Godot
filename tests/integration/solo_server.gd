extends SceneTree
# Test d'intégration réel : combat Godot -> serveur Python.
# Le Golem se déplace et détruit la tour adverse ; le serveur doit notifier
# victoire normale, puis le client teste retour salon, rejeu et reconnexion.
# Demande « server_fixture.py » (port 8767) et un « aiematour-joueurs » (port 8780).

const ApiClientScript = preload("res://scripts/network/api_client.gd")
const PlayersClientScript = preload("res://scripts/network/players_client.gd")
const PLAYERS_URL := "http://127.0.0.1:8780"
const DEAD_URL := "ws://127.0.0.1:1" # essayée d'abord : le client passe à la suivante
const SERVER_URL := "ws://127.0.0.1:8767"
const TIMEOUT_MS := 30000

var _client: Node
var _done := false
var _exit_code := 1
var _game_count := 0
var _partie_id := ""
var _first_partie_id := ""
var _ready_sent := false
var _replay_sent := false
var _action_sent := false
var _action_accepted := false
var _soldier_seen := false
var _first_finished := false
var _drop_sent := false
var _connection_lost := false
var _connection_resumed := false
var _resync_sent := false
var _last_tick_before_drop := -1


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("[solo-integration] Démarrage du client Godot vers ", SERVER_URL)
	_client = ApiClientScript.new()
	root.add_child(_client)
	_client.authenticated.connect(_on_authenticated)
	_client.message_received.connect(_on_message)
	_client.connection_failed.connect(_on_connection_failed)
	_client.connection_lost.connect(_on_connection_lost)
	_client.connection_resumed.connect(_on_connection_resumed)
	var players: Node = PlayersClientScript.new()
	root.add_child(players)
	players.failed.connect(_fail)
	players.ticket_received.connect(func(ticket: String, _addresses: Array, _minimum: String):
		_client.connect_to_server([DEAD_URL, SERVER_URL], ticket))
	players.request_ticket(PLAYERS_URL, "tests")

	var started := Time.get_ticks_msec()
	while not _done and Time.get_ticks_msec() - started < TIMEOUT_MS:
		await process_frame

	if not _done:
		_fail("Délai dépassé après %d ms" % TIMEOUT_MS)

	if is_instance_valid(_client):
		_client.disconnect_from_server()
	print("[solo-integration] ", "SUCCÈS" if _exit_code == 0 else "ÉCHEC")
	quit(_exit_code)


func _on_authenticated(profile: Dictionary) -> void:
	print("[solo-integration] Authentifié : ", profile.get("pseudo", "?"))
	_client.send("creer_salon", {
		"mode": "solo",
		"difficulte": "decouverte",
	})


func _on_connection_failed(message: String) -> void:
	_fail("Connexion/handshake impossible : " + message)


func _on_connection_lost() -> void:
	_connection_lost = true
	print("[solo-integration] Coupure simulée : reprise attendue")


func _on_connection_resumed() -> void:
	_connection_resumed = true
	print("[solo-integration] Session reprise : demande de resynchronisation")
	_client.send("resync_request", {}, _partie_id)
	_resync_sent = true


func _on_message(message: Dictionary) -> void:
	var message_type := str(message.get("type", ""))
	var payload: Dictionary = message.get("payload", {})

	match message_type:
		"salon":
			var salon: Dictionary = payload.get("salon", {})
			if salon.get("statut") == "attente":
				if _first_finished and not _replay_sent:
					_replay_sent = true
					print("[solo-integration] Retour au salon : demande de rejeu")
					_client.send("pret")
				elif _game_count == 0 and not _ready_sent:
					_ready_sent = true
					print("[solo-integration] Salon créé : prêt")
					_client.send("pret")
		"debut_partie":
			_game_count += 1
			_partie_id = str(message.get("partie_id", ""))
			if _partie_id.is_empty():
				_fail("debut_partie sans partie_id")
				return
			if _game_count == 1:
				_first_partie_id = _partie_id
				print("[solo-integration] Première partie démarrée, camp ", payload.get("camp", "?"))
			elif _game_count == 2:
				if _partie_id == _first_partie_id:
					_fail("Le rejeu a réutilisé le même partie_id")
					return
				print("[solo-integration] Rejeu confirmé : nouvelle partie ", _partie_id)
			else:
				_fail("Nombre inattendu de démarrages de partie")
				return
			_client.expect_traffic = true
		"snapshot":
			if _game_count == 1:
				if not _action_sent and float(payload.get("energie", 0.0)) >= 5.0:
					_action_sent = true
					print("[solo-integration] Snapshot reçu : envoi d'un Golem vers la tour adverse")
					_client.send("action", {
						"action_id": "godot-ci-golem-match-1",
						"action_type": "poser_personnage",
						"personnage": "Golem",
						"x": 216.0,
						"y": 400.0,
					}, _partie_id)
				elif _action_accepted and not _soldier_seen:
					for soldier in payload.get("soldats", []):
						if soldier.get("camp") == "A" and soldier.get("nom") == "Golem":
							_soldier_seen = true
							print("[solo-integration] Golem confirmé dans le snapshot ; combat en cours")
			elif _game_count == 2:
				var tick := int(message.get("tick", -1))
				if not _drop_sent:
					_drop_sent = true
					_last_tick_before_drop = tick
					print("[solo-integration] Rejeu : coupure WebSocket volontaire")
					_client.socket.close()
				elif _resync_sent and _connection_resumed and tick > _last_tick_before_drop:
					print("[solo-integration] Snapshot reçu après reconnexion et resynchronisation, tick ", tick)
					_finish_success()
		"action_result":
			if payload.get("status") == "accepted":
				_action_accepted = true
				print("[solo-integration] action_result accepted")
			else:
				_fail("Pose refusée par le serveur : " + str(payload.get("reason", "raison inconnue")))
		"partie_finished":
			if _game_count != 1 or not _action_accepted or not _soldier_seen:
				_fail("Fin de partie inattendue ou combat non observé")
				return
			if payload.get("raison") != "tours_detruites" or payload.get("vainqueur") != "A" or payload.get("egalite", true):
				_fail("Issue du combat incorrecte : " + str(payload))
				return
			_first_finished = true
			_client.expect_traffic = false
			print("[solo-integration] VICTOIRE NORMALE reçue : tour B détruite, payload ", payload)
		"refus":
			_fail("Refus serveur : " + str(payload.get("code", payload.get("message", "?"))))
		"error":
			_fail("Erreur serveur : " + str(payload.get("code", payload.get("message", "?"))))


func _finish_success() -> void:
	if not _action_accepted or not _soldier_seen or not _first_finished or not _replay_sent or not _connection_lost or not _connection_resumed or not _resync_sent:
		_fail("Un critère de validation manque avant la fin du test")
		return
	_done = true
	_exit_code = 0


func _fail(reason: String) -> void:
	if _done:
		return
	_done = true
	_exit_code = 1
	push_error("[solo-integration] " + reason)
