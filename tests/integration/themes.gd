extends SceneTree
# Thèmes : liste du serveur de jeu, téléchargement, cache, choix retenu par serveur,
# repli sur le classique. Demande un « aiematour-serveur » sur 127.0.0.1:8765 et un
# « aiematour-joueurs » sur 127.0.0.1:8780 qui a publié « medieval » pour lui.

const LobbyScene := preload("res://scenes/lobby/Lobby.tscn")
const ThemeStore := preload("res://scripts/theme_store.gd")
const ThemeCache := preload("res://scripts/theme_cache.gd")
const TIMEOUT_MS := 15000
const UNREACHABLE := "http://127.0.0.1:1"

var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var lobby = await _connect()
	await _wait("liste des thèmes", func(): return lobby.choice.picker.themes.item_count == 2 and _ready_to_play(lobby))
	_check(ThemeStore.current_name() == "classic", "classique attendu au premier passage")
	_check(not FileAccess.file_exists("res://resources/themes/medieval.json"), "medieval encore embarqué")

	_choose(lobby, "medieval")
	_check(not _ready_to_play(lobby), "partie possible pendant le téléchargement")
	await _wait("thème téléchargé", func(): return ThemeStore.current_name() == "medieval" and _ready_to_play(lobby))
	var golem: Texture2D = ThemeStore.texture("golem")
	_check(golem.resource_path == "" and golem.get_width() == 256, "image non chargée depuis le cache")
	_check(ThemeStore.texture("tour") != null, "tour du classique absente")

	lobby.choice._solo.pressed.emit()
	await _wait("partie avec le thème", func(): return lobby.game.visible and lobby.game._playing)
	lobby.game.abandon_requested.emit()
	await _wait("fin de partie", func(): return not lobby.game._playing)
	lobby.game.leave_requested.emit()
	await _close(lobby)

	# Nouveau passage : le choix est retenu ; un fichier altéré est repris.
	var entry := _cached_golem()
	var file := FileAccess.open(ThemeCache.FILES + entry["sha256"], FileAccess.WRITE)
	file.store_string("altéré")
	file.close()
	lobby = await _connect()
	await _wait("choix retenu", func(): return ThemeStore.current_name() == "medieval" and _ready_to_play(lobby))
	_check(not ThemeCache.read(entry).is_empty(), "fichier altéré non repris")
	_check(lobby._theme_preference() == "medieval", "préférence absente")

	# Un autre serveur de jeu garde son propre choix.
	var instance: String = lobby._instance_id
	lobby._instance_id = "autre"
	_check(lobby._theme_preference() == "", "choix partagé entre serveurs")
	lobby._instance_id = instance

	# Serveur de joueurs hors d'atteinte : le cache suffit.
	lobby._players_url = UNREACHABLE
	lobby._start_themes()
	await _wait("cache hors ligne", func(): return ThemeStore.current_name() == "medieval" and _ready_to_play(lobby))

	# Cache incomplet et hors d'atteinte : signalé, sans bascule silencieuse.
	DirAccess.remove_absolute(ThemeCache.FILES + entry["sha256"])
	lobby._start_themes()
	await _wait("échec signalé", func(): return lobby.choice.picker.retry.visible)
	_check(not _ready_to_play(lobby), "partie possible sans le thème choisi")
	_check("Thème" in lobby.choice.picker.message.text, "message absent")
	_choose(lobby, "classic")
	await _wait("retour au classique", func(): return _ready_to_play(lobby))
	_check(ThemeStore.current_name() == "classic" and not lobby.choice.picker.retry.visible, "classique non appliqué")
	await _close(lobby)

	await _check_salon()

	if not _failed:
		print("[themes] SUCCÈS")
		quit(0)


# Dans le salon : changer de thème tant qu'on n'est pas prêt, jamais après.
func _check_salon() -> void:
	var lobby = await _connect()
	await _wait("thèmes", func(): return lobby.choice.picker.themes.item_count == 2 and _ready_to_play(lobby))
	var picker = lobby.room.picker
	lobby.choice._duel.pressed.emit()
	await process_frame
	_check(not picker.visible, "choix du thème sur la liste des salons")
	lobby.room._main.pressed.emit() # « Créer un salon »
	await _wait("salon créé", func(): return picker.is_visible_in_tree() and not lobby.room._main.disabled)
	_check(picker.themes.item_count == 2, "thèmes absents du salon")

	_choose_in(picker, "classic")
	await _wait("classique dans le salon", func(): return ThemeStore.current_name() == "classic")
	_check(lobby.choice.picker.themes.get_selected_metadata() == "classic", "écrans en désaccord")
	_choose_in(picker, "medieval")
	_check(lobby.room._main.disabled and not picker.preview.visible, "prêt pendant le téléchargement")
	await _wait("thème dans le salon", func(): return not lobby.room._main.disabled)
	_check(ThemeStore.current_name() == "medieval", "thème non appliqué dans le salon")
	_check(picker.preview.visible, "aperçu absent")
	_check(lobby._theme_preference() == "medieval", "choix du salon non retenu")

	lobby.room._main.pressed.emit() # « Prêt »
	_check(picker.themes.disabled and lobby.room._main.disabled, "thème modifiable après « Prêt »")
	await create_timer(0.5).timeout # la réponse du serveur ne le libère pas
	_check(picker.themes.disabled and lobby.room._main.disabled, "thème libéré par le serveur")
	lobby.room.go_back() # quitter le salon
	await _wait("liste des salons", func(): return lobby.room.salon_id == "")
	_check(not picker.visible and not picker.locked, "choix resté figé")
	await _close(lobby)


func _choose_in(picker, theme_id: String) -> void:
	for index in picker.themes.item_count:
		if picker.themes.get_item_metadata(index) == theme_id:
			picker.themes.select(index)
			picker.themes.item_selected.emit(index)
			return
	_check(false, "thème absent de la liste : " + theme_id)


func _connect():
	var lobby = LobbyScene.instantiate()
	root.add_child(lobby)
	await process_frame
	lobby.players_input.text = "127.0.0.1"
	lobby.guest_button.pressed.emit()
	lobby.play_button.pressed.emit() # menu : « Jouer »
	lobby.play_button.pressed.emit() # choix du serveur
	await _wait("connexion d'un invité", func(): return lobby.choice.visible)
	return lobby


func _close(lobby) -> void:
	lobby.choice.disconnect_requested.emit()
	await create_timer(0.3).timeout
	lobby.queue_free()
	await process_frame


func _choose(lobby, theme_id: String) -> void:
	_choose_in(lobby.choice.picker, theme_id)


func _ready_to_play(lobby) -> bool:
	return not lobby.choice._solo.disabled and not lobby.choice._duel.disabled


func _cached_golem() -> Dictionary:
	var manifest := ThemeCache.load_json("manifeste_tests_medieval_1")
	for entry in manifest.get("ressources", []):
		if entry["id"] == "images.golem":
			return entry
	_check(false, "manifeste absent du cache")
	return {}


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
		push_error("[themes] " + what)
		quit(1)
