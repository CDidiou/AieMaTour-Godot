extends SceneTree
# Connexion en « wss:// » à travers le proxy : refus sans code, puis partie solo.
# Demande un serveur protégé derrière Caddy. Variables d'environnement :
# AIEMATOUR_URL (wss://…) et AIEMATOUR_CODE.

const LobbyScene := preload("res://scenes/lobby/Lobby.tscn")
const Lobby := preload("res://scripts/lobby.gd")
const TIMEOUT_MS := 30000

var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check(Lobby.server_url("192.168.1.20", "8765") == "ws://192.168.1.20:8765", "adresse locale")
	_check(Lobby.server_url("wss://jeu.example.org", "8765") == "wss://jeu.example.org", "adresse wss")
	_check(Lobby.server_url("https://jeu.example.org", "8765") == "", "schéma refusé")
	_check(Lobby.server_url("wss://", "8765") == "", "adresse vide")

	var lobby = LobbyScene.instantiate()
	root.add_child(lobby)
	await process_frame
	lobby.pseudo_input.text = "Internet"
	lobby.address_input.text = OS.get_environment("AIEMATOUR_URL")
	lobby.code_input.text = ""
	lobby._on_bouton_connexion_pressed()
	await _wait("refus sans code", func(): return "refusé" in lobby.statut.text)

	lobby.code_input.text = OS.get_environment("AIEMATOUR_CODE")
	lobby._on_bouton_connexion_pressed()
	await _wait("connexion", func(): return lobby.choice.visible)
	if not _failed:
		lobby._on_solo_requested()
		await _wait("partie", func(): return lobby.game.visible)
		print("partie démarrée")
		var cut := [false, false]
		lobby.api_client.connection_lost.connect(func(): cut[0] = true)
		lobby.api_client.connection_resumed.connect(func(): cut[1] = true)
		# Le script de test coupe puis relance le proxy pendant cette attente.
		if OS.get_environment("AIEMATOUR_COUPURE") != "":
			await _wait("coupure", func(): return cut[0])
			await _wait("reprise", func(): return cut[1])
			print("coupure puis reprise")
	print("ÉCHEC" if _failed else "SUCCÈS : wss, code d'accès et partie")
	quit(1 if _failed else 0)


func _wait(what: String, condition: Callable) -> void:
	var start := Time.get_ticks_msec()
	while not _failed and not condition.call():
		if Time.get_ticks_msec() - start > TIMEOUT_MS:
			_check(false, "délai dépassé : " + what)
			return
		await process_frame


func _check(condition: bool, what: String) -> void:
	if not condition:
		_failed = true
		printerr("ÉCHEC : ", what)
