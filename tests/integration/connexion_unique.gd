extends SceneTree
# Parcours V5 sur la vraie scène : connexion, solo, retour au choix, duel à deux, puis solo,
# sans reconnexion. Demande un « aiematour-serveur » sur 127.0.0.1:8765 et un
# « aiematour-joueurs » sur 127.0.0.1:8780 qui l'annonce.

const LobbyScene := preload("res://scenes/lobby/Lobby.tscn")
const PlayersClient := preload("res://scripts/network/players_client.gd")
const TIMEOUT_MS := 15000

var _failed := false
var _lobbies: Array = []
var _received: Array[String] = [] # derniers messages reçus, montrés en cas d'échec


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_addresses()
	var player = await _connect()
	var other = await _connect()
	if _failed:
		return
	var identity: String = player._my_id

	# Solo, abandon, rejeu, retour au choix.
	await _play_solo(player)
	player.game.abandon_requested.emit()
	await _wait("fin de partie", func(): return not player.game._playing and not player.game._replay.disabled)
	player.game._replay.pressed.emit()
	await _wait("rejeu solo", func(): return player._partie_id != "" and player.game._playing)
	await _end_and_leave(player)

	# Duel : salon créé par l'un, rejoint par l'autre.
	player.choice._duel.pressed.emit()
	other.choice._duel.pressed.emit()
	_check(player.room.visible, "liste des salons absente")
	player.room._main.pressed.emit()
	await _wait("salon créé", func(): return player.room.salon_id != "")
	other.room.join_requested.emit(player.room.salon_id)
	await _wait("salon rejoint", func(): return other.room.salon_id != "")
	player.room._main.pressed.emit()
	other.room._main.pressed.emit()
	await _wait("duel démarré", func(): return player.game._playing and other.game._playing)
	_check(player.game.reactions_enabled, "réactions absentes en duel")
	_check(other.get_meta("pseudo") in player.game._opponent_label.text, "nom de l'adversaire absent")
	player.game.abandon_requested.emit()
	await _wait("fin du duel", func(): return not player.game._playing and not other.game._playing)
	player.game.leave_requested.emit()
	other.game.leave_requested.emit()
	_check(player.choice.visible and other.choice.visible, "pas de retour au choix après le duel")

	# Liste des salons puis « Retour » : on revient au choix.
	player.choice._duel.pressed.emit()
	player.room.go_back()
	_check(player.choice.visible, "« Retour » n'a pas ramené au choix")

	# Salon quitté avant la partie.
	player.choice._duel.pressed.emit()
	player.room._main.pressed.emit()
	await _wait("second salon", func(): return player.room.salon_id != "")
	player.room.go_back()
	await _wait("retour à la liste", func(): return player.room.salon_id == "")
	player.room.go_back()

	# Solo après un duel, sur la même liaison.
	await _play_solo(player)
	_check(not player.game.reactions_enabled, "réactions présentes en solo")
	await _end_and_leave(player)

	# Coupure sur l'écran du choix : la liaison est reprise ou le formulaire revient.
	player.api_client.socket.close()
	await _wait("reprise après coupure", func():
		return (player.choice.visible and not player.choice._solo.disabled
				and player.api_client._authenticated and not player.api_client._resuming
				and player.api_client.socket.get_ready_state() == WebSocketPeer.STATE_OPEN) or player.menu.visible)
	print("[connexion-unique] après coupure : ", "choix" if player.choice.visible else "formulaire")
	if player.choice.visible:
		await _play_solo(player)
		await _end_and_leave(player)
		_check(player._my_id == identity, "identité perdue en route")

	player.choice.disconnect_requested.emit()
	if not _failed:
		print("[connexion-unique] SUCCÈS")
		quit(0)


# Un invité, par le serveur de joueurs ; son pseudo imposé est gardé dans « pseudo ».
func _connect():
	var lobby = LobbyScene.instantiate()
	root.add_child(lobby)
	await process_frame
	lobby.api_client.authenticated.connect(func(profile: Dictionary):
		lobby.set_meta("pseudo", profile["pseudo"]))
	_lobbies.append(lobby)
	lobby.api_client.message_received.connect(_record.bind(_lobbies.size()))
	lobby.players_input.text = "127.0.0.1"
	lobby.guest_button.pressed.emit()
	lobby.play_button.pressed.emit() # menu : « Jouer »
	lobby.play_button.pressed.emit() # choix du serveur
	await _wait("connexion d'un invité", func(): return lobby.choice.visible)
	return lobby


func _check_addresses() -> void:
	_check(PlayersClient.normalize(" 192.168.1.20 ") == "http://192.168.1.20:8780", "adresse seule")
	_check(PlayersClient.normalize("pc:9000") == "http://pc:9000", "adresse avec port")
	_check(PlayersClient.normalize("https://joueurs.example.org/") == "https://joueurs.example.org",
			"adresse https")
	_check(PlayersClient.normalize("ws://pc:8765") == "", "schéma refusé")
	_check(PlayersClient.normalize("") == "", "adresse vide")


func _play_solo(lobby) -> void:
	lobby.choice._solo.pressed.emit()
	await _wait("partie solo", func(): return lobby.game.visible and lobby.game._playing)
	_check("IA" in lobby.game._opponent_label.text, "adversaire solo différent de l'IA")


func _end_and_leave(lobby) -> void:
	lobby.game.abandon_requested.emit()
	await _wait("fin de partie", func(): return not lobby.game._playing)
	lobby.game.leave_requested.emit()
	_check(lobby.choice.visible and not lobby.choice._solo.disabled, "pas de retour au choix")
	await create_timer(0.3).timeout # réponse du serveur à « quitter_salon »
	_check(lobby.choice.visible, "un message tardif a changé d'écran")


func _record(message: Dictionary, player: int) -> void:
	if message.get("type") in ["snapshot", "pong"]:
		return
	var payload: Dictionary = message.get("payload", {})
	var detail := str(payload.get("code", ""))
	if message.get("type") == "salon":
		var salon: Dictionary = payload.get("salon", {})
		detail = "%s %s, %d joueur(s)" % [salon.get("mode"), salon.get("statut"),
				salon.get("participants", []).size()]
	_received.append("%d ms, joueur %d : %s %s" % [Time.get_ticks_msec(), player,
			message.get("type"), detail])
	if _received.size() > 40:
		_received.pop_front()


func _print_state() -> void:
	for index in _lobbies.size():
		var lobby = _lobbies[index]
		print("joueur %d : mode=« %s » starting=%s partie=« %s » choix=%s message=« %s » formulaire=« %s »"
				% [index + 1, lobby._mode, lobby._starting, lobby._partie_id, lobby.choice.visible,
				lobby.choice._message.text, lobby.statut.text])
	print("\n".join(_received))


func _wait(what: String, condition: Callable) -> void:
	var started := Time.get_ticks_msec()
	while not _failed and not condition.call():
		if Time.get_ticks_msec() - started > TIMEOUT_MS:
			_check(false, "délai dépassé : " + what)
			return
		await process_frame


func _check(ok: bool, what: String) -> void:
	if not ok and not _failed:
		_failed = true
		_print_state()
		push_error("[connexion-unique] " + what)
		quit(1)
