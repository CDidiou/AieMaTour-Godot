extends SceneTree
# Compte : connexion, session conservée d'un lancement à l'autre, partie sous le
# pseudo du compte, puis déconnexion. Demande un « aiematour-serveur » sur
# 127.0.0.1:8765 et un « aiematour-joueurs » sur 127.0.0.1:8780 avec le compte
# « alice » (pseudo « Alice »).

const LobbyScene := preload("res://scenes/lobby/Lobby.tscn")
const PlayersClient := preload("res://scripts/network/players_client.gd")
const PASSWORD := "mot-de-passe-de-test"
const NEW_PASSWORD := "un-nouveau-mot-de-passe"
const INVITATION := "code-de-test" # défini par run_integration.py
const TIMEOUT_MS := 15000

var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_safe_addresses()
	_check_versions()
	var lobby = await _open()
	_check(lobby._screen == "accueil" and lobby.guest_button.visible, "premier écran absent")

	# Adresse publique en clair : refusée avant tout envoi.
	lobby.players_input.text = "joueurs.example.org"
	lobby.play_button.pressed.emit()
	_check(lobby._screen == "accueil" and "https" in lobby.statut.text, "compte en clair accepté")

	lobby.players_input.text = "127.0.0.1"
	lobby.play_button.pressed.emit()
	_check(lobby._screen == "identification", "identification absente")
	lobby.login_input.text = "alice"
	lobby.password_input.text = "un-autre-mot-de-passe"
	lobby.play_button.pressed.emit()
	await _wait("refus du mot de passe", func(): return "incorrect" in lobby.statut.text)
	lobby.password_input.text = PASSWORD
	lobby.play_button.pressed.emit()
	await _wait("compte ouvert", func(): return lobby._screen == "menu")
	_check_menu(lobby, true)
	_check(lobby._account_name.text == "Alice", "pseudo du compte absent")
	await _wait("statistiques du compte", func(): return lobby._account_statistics.text.begins_with("0 gagnés"))
	_check(lobby.password_input.text == "", "mot de passe resté à l'écran")
	var saved := FileAccess.get_file_as_string(lobby.PREFS_PATH)
	_check(lobby._session in saved and not PASSWORD in saved, "préférences inattendues")
	var session: String = lobby._session
	await _close(lobby)

	# Nouveau lancement : pas d'identification.
	lobby = await _open()
	_check(lobby._screen == "menu" and lobby._session == session, "session non conservée")
	lobby.play_button.pressed.emit()
	_check(lobby._screen == "compte", "choix du serveur absent")
	lobby.play_button.pressed.emit()
	await _wait("connexion au serveur de jeu", func(): return lobby.choice.visible)
	_check(lobby.get_meta("pseudo", "") == "Alice", "pseudo différent de celui du compte")
	await _wait("statistiques au choix du mode", func(): return lobby.choice._statistics.visible)
	await _close(lobby)

	# Un serveur de jeu plus ancien que le minimum n'est pas utilisé.
	lobby = await _open()
	lobby.players.ticket_received.disconnect(lobby._on_ticket_received)
	lobby.players.ticket_received.connect(func(ticket: String, addresses: Array, minimum: String):
		_check(minimum != "", "minimum du serveur de jeu absent du ticket")
		lobby._on_ticket_received(ticket, addresses, "99.0.0"))
	lobby.play_button.pressed.emit()
	lobby.play_button.pressed.emit()
	await _wait("serveur de jeu trop ancien", func(): return "doit être mis à jour" in lobby.statut.text)
	_check(not lobby.choice.visible and lobby.menu.visible, "serveur trop ancien utilisé")
	await _close(lobby)

	lobby = await _open()
	lobby.logout_button.pressed.emit()
	_check(lobby._screen == "accueil" and lobby._session == "", "toujours connecté")
	_check(not lobby.choice._statistics.visible, "statistiques gardées après la déconnexion")
	await create_timer(0.5).timeout # le serveur ferme la session
	await _close(lobby)

	# La session fermée est refusée, même si un appareil l'a gardée.
	var prefs := ConfigFile.new()
	prefs.load("user://client.cfg")
	prefs.set_value("compte", "session", session)
	prefs.set_value("compte", "adresse", "http://127.0.0.1:8780")
	prefs.save("user://client.cfg")
	lobby = await _open()
	await _wait("session refusée", func(): return lobby._screen == "accueil")
	_check("reconnectez-vous" in lobby.statut.text and lobby._session == "", "session gardée")

	await _close(lobby)
	await _guest_menu()
	await _register_and_manage()

	if not _failed:
		print("[compte] SUCCÈS")
		quit(0)


# Un nouveau joueur s'inscrit, joue, gère son adresse et son mot de passe.
func _register_and_manage() -> void:
	var lobby = await _open()
	lobby.players_input.text = "127.0.0.1"
	lobby.play_button.pressed.emit()
	lobby.register_button.pressed.emit()
	_check(lobby._screen == "inscription", "inscription absente")
	lobby.login_input.text = "carole"
	lobby.pseudo_input.text = "Carole"
	lobby.password_input.text = PASSWORD
	lobby.confirm_input.text = "autre chose"
	lobby.invitation_input.text = "mauvais-code"
	lobby.play_button.pressed.emit()
	_check("diffèrent" in lobby.statut.text, "confirmation non vérifiée")
	lobby.confirm_input.text = PASSWORD
	lobby.play_button.pressed.emit()
	_check("naissance" in lobby.statut.text, "date de naissance non exigée")
	lobby.birth_input.text = "04/05/1990"
	lobby.play_button.pressed.emit()
	await _wait("code refusé", func(): return "invitation incorrect" in lobby.statut.text)
	lobby.invitation_input.text = INVITATION
	lobby.play_button.pressed.emit()
	await _wait("compte créé", func(): return lobby._screen == "menu")
	_check(lobby._account_name.text == "Carole", "pseudo du nouveau compte absent")
	lobby.play_button.pressed.emit() # menu : « Jouer »
	await _wait("serveurs", func(): return not lobby.servers.selected().is_empty())
	lobby.play_button.pressed.emit()
	await _wait("nouveau compte en jeu", func(): return lobby.choice.visible)
	_check(lobby.get_meta("pseudo", "") == "Carole", "pseudo en jeu différent")
	lobby.choice.disconnect_requested.emit() # « Retour au menu »
	_check(lobby.menu.visible and lobby._screen == "menu", "pas de retour au menu")
	await _close(lobby)

	lobby = await _open()
	lobby.manage_button.pressed.emit()
	_check(lobby._screen == "gestion", "gestion absente")
	lobby.email_input.text = "carole@example.org"
	lobby.email_button.pressed.emit()
	await _wait("adresse enregistrée", func(): return "enregistrée" in lobby.statut.text)
	lobby._on_bouton_retour_pressed()
	lobby.manage_button.pressed.emit()
	await _wait("adresse relue", func(): return lobby.email_input.text == "carole@example.org")

	lobby.password_input.text = "pas-le-bon-mot-de-passe"
	lobby.new_password_input.text = NEW_PASSWORD
	lobby.confirm_input.text = NEW_PASSWORD
	lobby.play_button.pressed.emit()
	await _wait("ancien mot de passe refusé", func(): return "Ancien mot de passe incorrect" in lobby.statut.text)
	_check(lobby._screen == "gestion" and lobby._session != "", "session perdue")
	lobby.password_input.text = PASSWORD
	lobby.play_button.pressed.emit()
	await _wait("mot de passe changé", func(): return lobby._screen == "menu")
	lobby.logout_button.pressed.emit()
	await create_timer(0.5).timeout

	lobby.play_button.pressed.emit()
	lobby.login_input.text = "carole"
	lobby.password_input.text = NEW_PASSWORD
	lobby.play_button.pressed.emit()
	await _wait("nouveau mot de passe", func(): return lobby._screen == "menu")
	await _close(lobby)


# Invité : le menu, ses pages, puis le retour à l'accueil.
func _guest_menu() -> void:
	var lobby = await _open()
	_check(lobby._screen == "accueil" and lobby.quit_button.visible, "accueil après déconnexion")
	lobby.players_input.text = "127.0.0.1"
	lobby.guest_button.pressed.emit()
	_check(lobby._screen == "menu", "menu absent en invité")
	_check_menu(lobby, false)
	for button in [lobby.cards_button, lobby.settings_button]:
		button.pressed.emit()
		_check(lobby._page != null, "page absente : " + button.text)
		lobby._page.closed.emit()
		_check(lobby._page == null and lobby._screen == "menu", "page non fermée : " + button.text)
		await process_frame
	lobby.play_button.pressed.emit()
	_check(lobby._screen == "invite", "choix du serveur invité absent")
	lobby._on_bouton_retour_pressed()
	_check(lobby._screen == "menu", "« Retour » ne ramène pas au menu")
	lobby.logout_button.pressed.emit()
	_check(lobby._screen == "accueil", "pas de retour à l'accueil")
	await _close(lobby)


func _check_menu(lobby, account: bool) -> void:
	_check(lobby.play_button.text == "Jouer" and lobby.cards_button.visible
			and lobby.settings_button.visible and lobby.quit_button.visible, "menu incomplet")
	_check(lobby.manage_button.visible == account, "« Mon compte » mal affiché")


func _open():
	var lobby = LobbyScene.instantiate()
	root.add_child(lobby)
	await process_frame
	lobby.api_client.authenticated.connect(func(profile: Dictionary):
		lobby.set_meta("pseudo", profile["pseudo"]))
	return lobby


func _close(lobby) -> void:
	lobby.api_client.disconnect_from_server()
	lobby.queue_free()
	await process_frame


func _check_safe_addresses() -> void:
	for url in ["https://joueurs.example.org", "http://127.0.0.1:8780", "http://192.168.1.20:8780",
			"http://172.20.0.3", "http://raspberry:8780", "http://pc.local:8780"]:
		_check(PlayersClient.is_safe_for_account(url), "refusée à tort : " + url)
	for url in ["http://joueurs.example.org", "http://8.8.8.8:8780", "http://10.example.org",
			"http://172.32.0.1", "http://192.168.1.2@example.org", "http://134744072", ""]:
		_check(not PlayersClient.is_safe_for_account(url), "acceptée à tort : " + url)


func _check_versions() -> void:
	const ApiClient := preload("res://scripts/network/api_client.gd")
	for pair in [["7.1.0", "7.1.0"], ["7.10.0", "7.2.0"], ["8.0.0", "7.9.9"], ["7.1.0b0", "7.1.0"], ["0.1.0", ""]]:
		_check(not ApiClient.is_older(pair[0], pair[1]), "jugée trop ancienne : " + pair[0])
	for pair in [["7.0.9", "7.1.0"], ["7.0.0b0", "7.1.0"], ["inconnue", "7.1.0"], ["", "7.1.0"]]:
		_check(ApiClient.is_older(pair[0], pair[1]), "jugée assez récente : " + pair[0])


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
		push_error("[compte] " + what)
		quit(1)
