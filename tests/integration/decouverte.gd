extends SceneTree
# Découverte sur la vraie scène : le serveur est trouvé sans saisir d'adresse, puis
# la connexion réussit. Demande un « aiematour-serveur » sur cette machine.

const LobbyScene := preload("res://scenes/lobby/Lobby.tscn")
const Discovery := preload("res://scripts/network/discovery.gd")
const TIMEOUT_MS := 15000

var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var targets := Discovery.targets(PackedStringArray(
			["192.168.1.20", "192.168.1.21", "10.1.2.3", "8.8.8.8", "fe80::1", "127.0.0.1"]))
	_check(targets == PackedStringArray(
			["255.255.255.255", "127.0.0.1", "192.168.1.255", "10.1.2.255"]), "cibles : %s" % targets)

	# Quel que soit l'ordre des réponses, l'adresse du réseau local l'emporte.
	var announce := JSON.stringify({"service": "aiematour", "type": "annonce", "id": "a",
			"nom": "S", "port": 8765, "version_protocole": "1.0"}).to_utf8_buffer()
	for order in [["169.254.1.2", "127.0.0.1", "192.168.1.34"], ["192.168.1.34", "169.254.1.2", "127.0.0.1"]]:
		var discovery := Discovery.new()
		for address in order:
			discovery._add(announce, address)
		_check(discovery._servers["a"]["adresse"] == "192.168.1.34", "adresse retenue : " + str(order))
		discovery.free()
	_check(Discovery.rank("127.0.0.1") > Discovery.rank("169.254.1.2"), "169.254 avant la boucle locale")

	var lobby = LobbyScene.instantiate()
	root.add_child(lobby)
	await process_frame
	await _wait("fin de recherche", func(): return not lobby.servers.discovery.is_searching())
	_check(lobby.servers._list.get_child_count() == 1,
			"%d serveur(s) listé(s)" % lobby.servers._list.get_child_count())
	if not _failed:
		lobby.address_input.text = ""
		lobby.servers._list.get_child(0).pressed.emit()
		_check(lobby.address_input.text != "" and lobby.port_input.text == "8765",
				"adresse non remplie : " + lobby.address_input.text)
		lobby.pseudo_input.text = "Découverte"
		lobby._on_bouton_connexion_pressed()
		await _wait("connexion", func(): return lobby.choice.visible)
	print("ÉCHEC" if _failed else "SUCCÈS : serveur découvert puis connexion")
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
