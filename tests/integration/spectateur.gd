extends SceneTree
# Parcours V6 sur la vraie scène : deux joueurs en duel et un spectateur.
# Demande un « aiematour-serveur » sur 127.0.0.1:8765 et un « aiematour-joueurs »
# sur 127.0.0.1:8780 qui l'annonce.
# Avec « -- --captures=DOSSIER » (affichage requis), enregistre les écrans du spectacle.

const LobbyScene := preload("res://scenes/lobby/Lobby.tscn")
const TIMEOUT_MS := 15000

var _failed := false
var _captures := ""


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--captures="):
			_captures = argument.trim_prefix("--captures=")
	call_deferred("_run")


func _run() -> void:
	var ana = await _connect()
	var bob = await _connect()
	var eve = await _connect()
	if _failed:
		return
	var ana_name: String = ana.get_meta("pseudo")
	var bob_name: String = bob.get_meta("pseudo")
	var watch_label := "Regarder %s - %s" % [ana_name, bob_name]

	ana.choice._duel.pressed.emit()
	bob.choice._duel.pressed.emit()
	ana.room._main.pressed.emit()
	await _wait("salon créé", func(): return ana.room.salon_id != "")
	bob.room.join_requested.emit(ana.room.salon_id)
	await _wait("salon rejoint", func(): return bob.room.salon_id != "")
	_check(_has_line(bob, bob.room.UNRANKED_TEXT), "le duel entre invités n'est pas signalé")

	# Eve trouve le duel dans la liste et le regarde avant qu'il commence.
	eve.choice._duel.pressed.emit()
	await _wait("duel proposé", func(): return _entry(eve, watch_label) != null)
	await _capture(eve, "liste")
	_entry(eve, watch_label).pressed.emit()
	await _wait("salon regardé", func(): return not eve.room._main.visible)
	await _wait("compteur au salon", func(): return _has_line(ana, "Spectateurs : 1"))
	await _capture(eve, "attente")

	ana.room._main.pressed.emit()
	bob.room._main.pressed.emit()
	await _wait("spectacle", func(): return eve.game.visible and eve.game._energy > 0.0)
	_check(eve.game.spectator and not eve.game._cards.visible, "des cartes chez le spectateur")
	_check(not eve.game._reaction_row.visible, "des réactions chez le spectateur")
	_check(ana_name in eve.game._player_label.text and bob_name in eve.game._opponent_label.text, "noms")
	_check(bob_name + " : " in eve.game._top_energy_label.text, "énergie du camp B absente")
	_check(ana.game._spectators.visible and not ana.game.spectator, "compteur absent chez le joueur")

	await _wait("énergie de Bob", func(): return bob.game._energy >= bob.game._costs["Golem"])
	var zone: Array = bob.game._board._zones["B"]
	bob._on_deploy_requested("Golem", Vector2(bob.game._board._width / 2.0, (zone[0] + zone[1]) / 2.0))
	await create_timer(1.0).timeout
	await _capture(eve, "partie")

	# Coupure du spectateur : il se réabonne tout seul.
	var watched: String = eve._partie_id
	eve.api_client.socket.close()
	await _wait("coupure vue", func(): return eve.api_client._resuming)
	await _wait("reprise", func():
		return not eve.api_client._resuming and eve._partie_id == watched and not eve.game._waiting)

	ana.game.abandon_requested.emit()
	await _wait("fin vue", func(): return not eve.game._playing)
	_check(eve.game._end_title.text == "Victoire de " + bob_name, "titre : " + eve.game._end_title.text)
	_check(not eve.game._replay.visible, "« Rejouer » proposé au spectateur")
	await create_timer(0.3).timeout
	await _capture(eve, "fin")

	# Revanche : le spectateur la suit sans rien faire.
	await _wait("rejouer possible", func():
		return not ana.game._replay.disabled and not bob.game._replay.disabled)
	ana.game._replay.pressed.emit()
	bob.game._replay.pressed.emit()
	await _wait("revanche", func(): return eve.game._playing and eve._partie_id != watched)

	eve.game._quit.pressed.emit()
	_check(eve.room.visible and eve._mode == "duel", "« Quitter » ne ramène pas aux salons")
	await _wait("compteur à zéro", func(): return not ana.game._spectators.visible)

	# Retour, puis les deux joueurs partent : le salon ferme sous le spectateur.
	await _wait("duel encore proposé", func(): return _entry(eve, watch_label) != null)
	_entry(eve, watch_label).pressed.emit()
	await _wait("spectacle repris", func(): return eve.game.visible and eve.game._playing)
	ana.game.abandon_requested.emit()
	await _wait("seconde fin", func(): return not eve.game._playing and not ana.game._playing)
	ana.game.leave_requested.emit()
	bob.game.leave_requested.emit()
	await _wait("salon fermé", func(): return eve._watched_closed)
	eve.game.leave_requested.emit()
	_check(eve.room.visible, "pas de retour aux salons après la fermeture")
	await create_timer(0.3).timeout
	_check(eve.room.visible and eve.room.salon_id == "", "un message tardif a changé d'écran")

	if not _failed:
		print("[spectateur] SUCCÈS")
		quit(0)


# Un invité, par le serveur de joueurs ; son pseudo imposé est gardé dans « pseudo ».
func _connect():
	var lobby = LobbyScene.instantiate()
	root.add_child(lobby)
	await process_frame
	lobby.api_client.authenticated.connect(func(profile: Dictionary):
		lobby.set_meta("pseudo", profile["pseudo"]))
	lobby.players_input.text = "127.0.0.1"
	lobby.guest_button.pressed.emit()
	lobby.play_button.pressed.emit() # menu : « Jouer »
	lobby.play_button.pressed.emit() # choix du serveur
	await _wait("connexion d'un invité", func(): return lobby.choice.visible)
	return lobby


func _entry(lobby, text: String) -> Button:
	for child in lobby.room._content.get_children():
		if child is Button and child.text == text:
			return child
	return null


func _has_line(lobby, text: String) -> bool:
	for child in lobby.room._content.get_children():
		if child is Label and child.text == text:
			return true
	return false


func _capture(lobby, name: String) -> void:
	if _captures == "":
		return
	# Les trois écrans sont superposés : seul celui-ci est montré.
	for child in root.get_children():
		if child is Control:
			child.visible = child == lobby
	for i in 3:
		await process_frame
	root.get_texture().get_image().save_png("%s/%s.png" % [_captures, name])
	for child in root.get_children():
		if child is Control:
			child.visible = true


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
		push_error("[spectateur] " + what)
		quit(1)
