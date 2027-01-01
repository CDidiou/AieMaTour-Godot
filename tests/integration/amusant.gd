extends SceneTree
# Mode amusant : case grisée ou proposée, portraits téléchargés, appliqués partout,
# retenus par serveur, effacés de l'appareil une fois retirés. Demande un
# « aiematour-serveur » sur 127.0.0.1:8765 et un « aiematour-joueurs » sur
# 127.0.0.1:8780 qui propose le mode et a publié des portraits sans « mage ».

const LobbyScene := preload("res://scenes/lobby/Lobby.tscn")
const ThemeStore := preload("res://scripts/theme_store.gd")
const TIMEOUT_MS := 15000
const FOLDER := "user://portraits/tests/"

var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var lobby = await _connect()
	var picker = lobby.choice.picker
	await _wait("mode proposé", func(): return not picker.fun.disabled and not picker.pending)
	_check(not picker.fun.button_pressed, "mode coché sans l'avoir demandé")
	_check(not DirAccess.dir_exists_absolute(FOLDER), "portraits téléchargés sans le mode")
	_check(not _is_portrait("golem"), "image du thème attendue")

	picker.fun.button_pressed = true
	_check(lobby.choice._solo.disabled, "partie possible pendant le téléchargement")
	await _wait("portraits", func(): return not picker.pending)
	_check(_is_portrait("golem"), "portrait non appliqué")
	_check(not _is_portrait("mage"), "sans portrait : image du thème")
	_check(DirAccess.get_files_at(FOLDER).size() == 5, "cinq fichiers attendus")
	_check(lobby.room.picker.fun.button_pressed, "salon en désaccord")

	lobby.choice._solo.pressed.emit()
	await _wait("partie en mode amusant", func(): return lobby.game.visible and lobby.game._playing)
	var golem: Texture2D = lobby.game._board._characters["Golem"]
	_check(golem == ThemeStore.texture("golem") and _is_portrait("golem"), "terrain sans portrait")
	lobby.game.abandon_requested.emit()
	await _wait("fin de partie", func(): return not lobby.game._playing)
	lobby.game.leave_requested.emit()
	await _close(lobby)

	# Nouveau passage : le choix est retenu, puis le cache suffit hors ligne.
	lobby = await _connect()
	picker = lobby.choice.picker
	await _wait("choix retenu", func(): return picker.fun.button_pressed and not picker.pending)
	_check(_is_portrait("golem"), "portrait absent au retour")
	lobby._players_url = "http://127.0.0.1:1"
	lobby._start_portraits()
	await _wait("hors ligne", func(): return not picker.pending)
	_check(_is_portrait("golem"), "cache non réutilisé")

	# Un fichier qui n'est plus publié est effacé à la synchronisation.
	var stray := FileAccess.open(FOLDER + "a".repeat(64), FileAccess.WRITE)
	stray.store_string("ancien visage")
	stray.close()
	lobby._players_url = "http://127.0.0.1:8780"
	lobby._start_portraits()
	await _wait("synchronisation", func(): return not picker.pending)
	_check(not FileAccess.file_exists(FOLDER + "a".repeat(64)), "ancien portrait gardé")

	picker.fun.button_pressed = false
	_check(not _is_portrait("golem"), "portrait resté après décochage")
	await _close(lobby)

	if not _failed:
		print("[amusant] SUCCÈS")
		quit(0)


func _is_portrait(key: String) -> bool:
	return ThemeStore._portraits.has(key) and ThemeStore.texture(key) == ThemeStore._portraits[key]


func _connect():
	var lobby = LobbyScene.instantiate()
	root.add_child(lobby)
	await process_frame
	lobby.players_input.text = "127.0.0.1"
	lobby.guest_button.pressed.emit()
	lobby.play_button.pressed.emit()
	lobby.play_button.pressed.emit()
	await _wait("connexion d'un invité", func(): return lobby.choice.visible)
	return lobby


func _close(lobby) -> void:
	lobby.choice.disconnect_requested.emit()
	await create_timer(0.3).timeout
	lobby.queue_free()
	await process_frame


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
		push_error("[amusant] " + what)
		quit(1)
