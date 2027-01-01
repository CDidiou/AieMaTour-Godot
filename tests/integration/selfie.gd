extends SceneTree
# « Mon selfie » : envoi avec accord, portraits proposés, accord par serveur de jeu,
# représentation vue en partie, puis effacement ; rien de tout cela pour un mineur.
# Trois passages (« -- envoi », « -- accord », « -- effacement »), entre lesquels
# run_integration.py joue l'administrateur. Comptes « zoe » (majeure) et « tom ».

const LobbyScene := preload("res://scenes/lobby/Lobby.tscn")
const ThemeStore := preload("res://scripts/theme_store.gd")
const PlayersClient := preload("res://scripts/network/players_client.gd")
const PASSWORD := "mot-de-passe-de-test"
const TIMEOUT_MS := 15000
const FOLDER := "user://portraits/tests/"

var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var step: String = OS.get_cmdline_user_args()[0]
	if step == "envoi":
		await _send()
	elif step == "accord":
		await _agree()
	else:
		await _erase()
	if not _failed:
		print("[selfie " + step + "] SUCCÈS")
		quit(0)


func _send() -> void:
	_check(PlayersClient.parse_birthdate("4/5/1990") == "1990-05-04", "date refusée")
	_check(PlayersClient.parse_birthdate("29022000") == "2000-02-29", "date sans barres refusée")
	for wrong in ["", "29/02/2001", "1990-05-04", "1/13/1990", "1/1/90", "1/1/2999"]:
		_check(PlayersClient.parse_birthdate(wrong) == "", "date acceptée : " + wrong)

	var lobby = await _open("tom")
	var page = await _selfie_page(lobby)
	_check(page.consent == null and page.choose_button == null, "envoi proposé à un mineur")
	await _log_out(lobby)

	lobby = await _open("zoe")
	page = await _selfie_page(lobby)
	_check(page.choose_button != null and page.choose_button.disabled, "envoi sans accord")
	var photo := Image.create(600, 800, false, Image.FORMAT_RGB8)
	photo.fill(Color(0.7, 0.55, 0.45))
	var bytes := photo.save_jpg_to_buffer()
	await page.send_photo(bytes)
	_check(page.state.get("selfie") == null, "photo partie sans accord")
	page.consent.button_pressed = true
	_check(not page.choose_button.disabled, "envoi bloqué après accord")
	await page.send_photo("pas une image".to_utf8_buffer())
	_check("illisible" in page.message, "refus non affiché : " + page.message)
	await page.send_photo(bytes)
	await _wait("photo gardée", func(): return not page.busy and page.state.get("selfie") is Dictionary)
	_close_selfie(lobby)
	await _close(lobby) # la session reste pour le passage suivant


func _agree() -> void:
	var lobby = await _open("zoe")
	var page = await _selfie_page(lobby)
	var portraits: Array = page.state["portraits"]
	_check(portraits.size() == 1 and portraits[0]["etat"] == "propose", "proposition absente")
	await page.respond("golem", portraits[0]["sha256"], true)
	_check(page.state["portraits"][0]["etat"] == "accepte", "portrait non accepté")
	var server: Dictionary = page.state["serveurs"][0]
	_check(server["instance_id"] == "tests" and not server["autorise"], "accord supposé")
	await page.authorize("tests", true)
	_check(page.state["serveurs"][0]["autorise"], "accord non enregistré")
	_close_selfie(lobby)
	await _close(lobby)


func _erase() -> void:
	var lobby = await _open("zoe")
	var page = await _selfie_page(lobby)
	var mine: String = page.state["portraits"][0]["sha256"]
	_close_selfie(lobby)
	lobby._on_bouton_retour_pressed() # gestion du compte -> menu
	lobby.play_button.pressed.emit()
	lobby.play_button.pressed.emit()
	await _wait("connexion au serveur de jeu", func(): return lobby.choice.visible)
	var picker = lobby.choice.picker
	await _wait("mode proposé", func(): return not picker.fun.disabled and not picker.pending)
	picker.fun.button_pressed = true
	await _wait("portraits", func(): return not picker.pending)
	_check(FileAccess.file_exists(FOLDER + mine), "mon portrait ne représente pas le golem")
	lobby.choice.disconnect_requested.emit()

	page = await _selfie_page(lobby)
	await page.erase()
	_check(page.state.get("selfie") != null, "effacé sans confirmation")
	await page.erase()
	await _wait("effacement", func(): return not page.busy and page.state.get("selfie") == null)
	_check(page.state["portraits"].is_empty() and page.erase_button == null, "restes sur le serveur")
	_check(not DirAccess.dir_exists_absolute(FOLDER), "restes sur l'appareil")
	_check(not ThemeStore._portraits.has("golem"), "portrait encore affiché")
	_close_selfie(lobby)
	await _log_out(lobby)


# Au menu, connecté ; la session d'un passage précédent est reprise.
func _open(account: String):
	var lobby = LobbyScene.instantiate()
	root.add_child(lobby)
	await process_frame
	if lobby._screen == "menu" and lobby._pseudo.to_lower() != account:
		lobby.logout_button.pressed.emit()
		await create_timer(0.5).timeout
	if lobby._screen == "accueil":
		lobby.players_input.text = "127.0.0.1"
		lobby.play_button.pressed.emit()
		lobby.login_input.text = account
		lobby.password_input.text = PASSWORD
		lobby.play_button.pressed.emit()
		await _wait("compte ouvert", func(): return lobby._screen == "menu")
	return lobby


func _selfie_page(lobby):
	lobby.manage_button.pressed.emit()
	_check(lobby.selfie_button.visible, "« Mon selfie » absent")
	lobby.selfie_button.pressed.emit()
	var page = lobby._page
	await _wait("état du selfie", func(): return not page.busy and not page.state.is_empty())
	return page


func _close_selfie(lobby) -> void:
	lobby._page.closed.emit()


func _log_out(lobby) -> void:
	if lobby._page != null:
		_close_selfie(lobby)
	if lobby._screen != "menu":
		lobby._on_bouton_retour_pressed()
	lobby.logout_button.pressed.emit()
	await create_timer(0.5).timeout
	await _close(lobby)


func _close(lobby) -> void:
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
		push_error("[selfie] " + what)
		quit(1)
