extends Control
# Une connexion, puis le choix solo ou duel : salon, partie, revanche.

const GameView := preload("res://scripts/game/game_view.gd")
const DuelRoom := preload("res://scripts/duel_room.gd")
const ModeChoice := preload("res://scripts/mode_choice.gd")
const ServerList := preload("res://scripts/server_list.gd")
const PlayersClient := preload("res://scripts/network/players_client.gd")
const ThemeStore := preload("res://scripts/theme_store.gd")
const PREFS_PATH := "user://client.cfg"
const DIFFICULTIES := ["decouverte", "facile", "normal", "difficile", "expert"]
const DIFFICULTY_LABELS := ["Découverte", "Facile", "Normal", "Difficile", "Expert"]
const LIST_DELAY := 2.0 # secondes entre deux demandes de la liste des salons

@onready var api_client = $ApiClient
@onready var statut: Label = $MenuPrincipal/Statut
@onready var menu: Control = $MenuPrincipal
@onready var players_input: LineEdit = $MenuPrincipal/CentreFormulaire/Formulaire/ServeurJoueurs
@onready var play_button: Button = $MenuPrincipal/CentreBoutons/Boutons/BoutonConnexion

var game: GameView
var room: DuelRoom
var choice: ModeChoice
var servers: ServerList
var players: PlayersClient
var _players_url := "" # serveur de joueurs dont vient la liste affichée
var _wants_to_play := false # « Jouer » touché : le ticket suit la liste
var code_input: LineEdit
var _mode := "" # "solo", "duel" ou "spectacle" ; vide sur le formulaire et l'écran du choix
var _watched_id := "" # salon regardé
var _watched_closed := false # le serveur nous en a déjà sortis
var _my_id := ""
var _partie_id := ""
var _starting := false # solo : salon demandé, partie pas encore commencée
var _action_count := 0
var _list_timer := 0.0
var _my_name := ""
var _opponent_name := ""


func _ready() -> void:
	ThemeStore.apply(get_window())
	ThemeStore.apply_title($MenuPrincipal/Titre)
	game = GameView.new()
	game.hide()
	add_child(game)
	game.deploy_requested.connect(_on_deploy_requested)
	game.abandon_requested.connect(func(): api_client.send("abandonner", {}, _partie_id))
	game.replay_requested.connect(_on_replay_requested)
	game.leave_requested.connect(_on_leave_requested)
	game.reaction_requested.connect(func(emoji: String):
		api_client.send("reaction", {"reaction": emoji}, _partie_id))

	choice = ModeChoice.new()
	choice.hide()
	add_child(choice)
	choice.solo_requested.connect(_on_solo_requested)
	choice.duel_requested.connect(_on_duel_requested)
	choice.disconnect_requested.connect(_on_bouton_retour_pressed)
	choice.difficulty.item_selected.connect(func(_index: int): _save_difficulty())

	room = DuelRoom.new()
	room.hide()
	add_child(room)
	room.create_requested.connect(func(): api_client.send("creer_salon", {"mode": "duel"}))
	room.join_requested.connect(func(id: String): api_client.send("rejoindre_salon", {"salon_id": id}))
	room.watch_requested.connect(_watch)
	room.ready_requested.connect(func(): api_client.send("pret"))
	room.leave_salon_requested.connect(_on_leave_salon_requested)
	room.back_requested.connect(func(): _back_to_choice())

	api_client.status_changed.connect(_on_status_changed)
	api_client.authenticated.connect(_on_authenticated)
	api_client.connection_failed.connect(_on_connection_failed)
	api_client.connection_lost.connect(_on_connection_lost)
	api_client.connection_resumed.connect(_on_connection_resumed)
	api_client.message_received.connect(_on_message)

	var code_label := Label.new()
	code_label.text = "Code"
	code_input = LineEdit.new()
	code_input.custom_minimum_size = Vector2(220, 44)
	code_input.max_length = 128
	code_input.secret = true
	code_input.placeholder_text = "par Internet seulement"
	players_input.get_parent().add_child(code_label)
	players_input.get_parent().add_child(code_input)
	players_input.text_changed.connect(func(_text: String): _forget_servers())

	players = PlayersClient.new()
	add_child(players)
	players.servers_received.connect(_on_servers_received)
	players.ticket_received.connect(_on_ticket_received)
	players.failed.connect(_on_players_failed)

	servers = ServerList.new()
	menu.add_child(servers)
	menu.move_child(servers, $MenuPrincipal/CentreFormulaire.get_index() + 1)
	servers.refresh_requested.connect(_refresh_servers)

	for label in DIFFICULTY_LABELS:
		choice.difficulty.add_item(label)
	_load_prefs()
	_refresh_servers()
	# Le bouton « retour » d'Android ne doit pas fermer l'application en pleine partie.
	get_tree().quit_on_go_back = false


func _exit_tree() -> void:
	get_tree().quit_on_go_back = true
	DisplayServer.screen_set_keep_on(false)


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if game.visible:
		game.go_back()
	elif room.visible:
		room.go_back()
	else: # choix ou formulaire : on se déconnecte
		_on_bouton_retour_pressed()


func _process(delta: float) -> void:
	if not (room.visible and room.salon_id == ""):
		return
	_list_timer -= delta
	if _list_timer <= 0.0:
		_request_list()


func _request_list() -> void:
	_list_timer = LIST_DELAY
	api_client.send("lister_salons", {"avec_regardables": true})


func _watch(salon_id: String) -> void:
	_mode = "spectacle"
	_watched_id = salon_id
	_watched_closed = false
	_partie_id = ""
	room.salon_id = salon_id # la liste n'est plus rafraîchie
	room.show_message("")
	api_client.send("regarder_salon", {"salon_id": salon_id})


# Retour à la liste des salons, depuis un salon regardé.
func _stop_watching(message := "") -> void:
	if not _watched_closed:
		api_client.send("quitter_salon")
	_mode = "duel"
	_watched_id = ""
	_partie_id = ""
	api_client.expect_traffic = false
	DisplayServer.screen_set_keep_on(false)
	room.show_message(message)
	room.show_list([])
	_show_only(room)
	_request_list()


# La liste affichée ne vaut plus rien pour une autre adresse.
func _forget_servers() -> void:
	players.cancel()
	_players_url = ""
	_wants_to_play = false
	play_button.disabled = false
	servers.clear()


func _refresh_servers() -> void:
	var url := PlayersClient.normalize(players_input.text)
	_forget_servers()
	if url == "":
		servers.clear("Saisissez l'adresse du serveur de joueurs")
		return
	_players_url = url
	servers.clear("Recherche des serveurs de jeu…")
	players.list_servers(url)


func _on_bouton_connexion_pressed() -> void:
	var url := PlayersClient.normalize(players_input.text)
	if url == "":
		statut.text = "Adresse du serveur de joueurs invalide"
		return

	_save_prefs()
	if url != _players_url or servers.selected().is_empty():
		# Pas encore de liste, ou rien de choisi : on la (re)demande d'abord.
		_refresh_servers()
		_wants_to_play = true
		play_button.disabled = true
		statut.text = "Recherche des serveurs de jeu…"
		return
	_ask_ticket()


func _ask_ticket() -> void:
	_wants_to_play = false
	play_button.disabled = true
	_save_prefs()
	statut.text = "Demande d'un ticket…"
	players.request_ticket(_players_url, servers.selected()["instance_id"])


func _on_servers_received(list: Array) -> void:
	servers.show_servers(list)
	if not _wants_to_play:
		return
	_wants_to_play = false
	if not servers.selected().is_empty():
		_ask_ticket()
		return
	play_button.disabled = false
	statut.text = "Choisissez un serveur de jeu" if not list.is_empty() \
			else "Aucun serveur de jeu disponible"


func _on_ticket_received(ticket: String, addresses: Array) -> void:
	api_client.access_code = code_input.text.strip_edges()
	api_client.connect_to_server(addresses, ticket)


func _on_players_failed(message: String) -> void:
	_wants_to_play = false
	play_button.disabled = false
	statut.text = message
	if servers.selected().is_empty():
		_players_url = ""
		servers.clear()


func _on_bouton_retour_pressed() -> void:
	players.cancel()
	api_client.disconnect_from_server()
	get_tree().change_scene_to_file("res://scenes/Main.tscn")


func _on_status_changed(message: String) -> void:
	statut.text = message


func _on_authenticated(profile: Dictionary) -> void:
	_my_id = profile.get("joueur_id", "")
	choice.show_versions(api_client.client_version().trim_prefix("godot-"), api_client.server_version)
	var welcome := "Vous jouez sous le nom " + str(profile.get("pseudo", "?"))
	_back_to_choice(api_client.contract_warning if api_client.contract_warning != "" else welcome)


func _on_solo_requested() -> void:
	_mode = "solo"
	_starting = true
	choice.set_busy(true)
	choice.show_message("Préparation de la partie…")
	api_client.send("creer_salon", {
		"mode": "solo",
		"difficulte": DIFFICULTIES[choice.difficulty.selected],
	})


func _on_duel_requested() -> void:
	_mode = "duel"
	_opponent_name = ""
	room.show_message(api_client.contract_warning)
	room.show_list([])
	_show_only(room)
	_request_list()


func _show_only(screen: Control) -> void:
	for other in [menu, choice, room, game]:
		other.visible = other == screen


# Retour au choix : la liaison au serveur est conservée.
func _back_to_choice(message := "") -> void:
	_mode = ""
	_starting = false
	_partie_id = ""
	api_client.expect_traffic = false
	room.salon_id = ""
	choice.set_busy(false)
	choice.show_message(message)
	_show_only(choice)
	DisplayServer.screen_set_keep_on(false)


func _on_connection_lost() -> void:
	choice.set_busy(true)
	_notify("Connexion perdue, reprise en cours…")


func _on_connection_resumed() -> void:
	choice.set_busy(false)
	_notify("Connexion rétablie")
	if _mode == "spectacle":
		# Se réabonner : le salon a pu changer, ou fermer, pendant la coupure.
		api_client.send("quitter_salon")
		_partie_id = ""
		api_client.send("regarder_salon", {"salon_id": _watched_id})
	elif _partie_id != "":
		api_client.send("resync_request", {}, _partie_id)
	elif choice.visible and _starting:
		# La réponse attendue a pu se perdre : on repart du choix.
		api_client.send("quitter_salon")
		_back_to_choice("Connexion rétablie")


func _notify(text: String) -> void:
	if game.visible:
		game.show_message(text)
	elif room.visible:
		room.show_message(text)
	else:
		choice.show_message(text)


func _on_message(message: Dictionary) -> void:
	var payload: Dictionary = message.get("payload", {})

	match message.get("type", ""):
		"salons":
			if room.visible and room.salon_id == "":
				room.show_list(payload.get("salons", []))
		"salon":
			_on_salon(payload.get("salon", {}))
		"debut_partie":
			# Un « debut_partie » en retard, après avoir cessé de regarder, est ignoré.
			if _mode == "" or payload.get("spectateur", false) != (_mode == "spectacle"):
				return
			_starting = false
			_partie_id = message["partie_id"]
			api_client.expect_traffic = true
			var opponent_name := _opponent_name
			if _mode == "solo":
				opponent_name = "IA (%s)" % DIFFICULTIES[choice.difficulty.selected].to_upper()
			game.reactions_enabled = _mode == "duel"
			if _mode != "spectacle":
				game.set_players(_my_name, opponent_name)
			game.start(payload)
			if api_client.contract_warning != "":
				game.show_message(api_client.contract_warning)
			_show_only(game)
			DisplayServer.screen_set_keep_on(true)
		"snapshot":
			if message.get("partie_id") == _partie_id:
				game.add_snapshot(int(message["tick"]), payload)
		"game_event":
			if payload["event_type"] == "reaction":
				var data: Dictionary = payload["data"]
				game.show_reaction(str(data.get("reaction", "")))
		"action_result":
			if payload.get("status") == "rejected":
				game.show_refusal(payload.get("reason", ""))
			else:
				game.show_accepted()
		"partie_finished":
			if message.get("partie_id") == _partie_id:
				_on_finished(payload)
		"refus":
			var text: String = payload.get("message", payload.get("code", "Refus"))
			if _mode == "spectacle":
				# « pas_dans_un_salon » répond au départ qui précède un réabonnement.
				if payload.get("code") != "pas_dans_un_salon":
					_watched_closed = true
					_stop_watching(text)
			elif payload.get("code") == "serveur_complet":
				api_client.send("quitter_salon") # le salon ne pourrait pas démarrer
				_back_to_choice(text)
			elif game.visible:
				game.show_message(text)
			elif room.visible:
				room.show_message(text)
				room.salon_id = ""
				_request_list()
			else:
				_back_to_choice(text)


func _on_watched_salon(salon: Dictionary) -> void:
	if salon.get("salon_id") != _watched_id:
		return
	var names := ["", ""]
	for participant in salon.get("participants", []):
		names[0 if participant["camp"] == "A" else 1] = participant["pseudo"]
	game.set_spectators(int(salon.get("spectateurs", 0)))
	# Les noms restent ceux de la partie affichée quand un joueur s'en va.
	if names[0] != "" and names[1] != "":
		game.set_watched_players(names[0], names[1])

	var status: String = salon.get("statut", "")
	if status == "ferme":
		_watched_closed = true
		if game.visible:
			game.show_message("Le salon a fermé")
		else:
			_stop_watching("Le salon a fermé")
		return
	if status != "attente":
		return
	if _partie_id != "":
		_partie_id = ""
		api_client.expect_traffic = false
		game.finish("Partie terminée", false)
	if game.visible:
		game.show_message("Un joueur est parti" if "" in names else "En attente de la revanche…")
	else:
		room.show_watched(salon)


func _on_salon(salon: Dictionary) -> void:
	if _mode == "spectacle":
		_on_watched_salon(salon)
		return
	# Mise à jour tardive d'un salon déjà quitté.
	if salon.get("mode") != _mode:
		return
	var me := {}
	var opponent := {}
	for participant in salon.get("participants", []):
		if participant["joueur_id"] == _my_id:
			me = participant
		else:
			opponent = participant
	if not me.is_empty():
		_my_name = me["pseudo"]
		game.set_spectators(int(salon.get("spectateurs", 0)))
	if not opponent.is_empty():
		_opponent_name = opponent["pseudo"]
	# Réponse à « quitter_salon » : je n'y suis plus.
	if me.is_empty() or salon.get("statut") != "attente":
		return

	if _starting and _mode == "solo":
		if not me["pret"]:
			api_client.send("pret")
		return

	if _partie_id != "":
		# La partie s'est terminée pendant une coupure.
		_partie_id = ""
		api_client.expect_traffic = false
		game.finish("Partie terminée")

	if _mode == "solo":
		game.allow_replay()
	elif game.visible:
		if opponent.is_empty():
			game.disallow_replay()
			game.show_message("L'adversaire a quitté le salon")
		else:
			if not me["pret"]:
				game.allow_replay()
			if opponent["pret"]:
				game.show_message(opponent["pseudo"] + " veut rejouer")
	else:
		room.show_salon(salon, _my_id)


func _on_finished(payload: Dictionary) -> void:
	var outcome := "egalite"
	if not payload.get("egalite", false):
		outcome = "victoire" if payload.get("vainqueur") == game.camp() else "defaite"
	var title: String = {"victoire": "VICTOIRE !", "defaite": "DÉFAITE", "egalite": "ÉGALITÉ"}[outcome]
	if game.spectator:
		title = _winner_title(payload)
		outcome = ""
	_partie_id = ""
	api_client.expect_traffic = false
	game.finish(title, false, outcome) # « Rejouer » s'active à la réception du salon


func _winner_title(payload: Dictionary) -> String:
	if payload.get("egalite", false):
		return "ÉGALITÉ"
	return "Victoire de " + game.watched_name(payload.get("vainqueur", "A"))


func _on_replay_requested() -> void:
	_starting = _mode == "solo"
	if _mode == "duel":
		game.show_message("En attente de l'adversaire…")
	api_client.send("pret")


func _on_deploy_requested(personnage: String, position_terrain: Vector2) -> void:
	_action_count += 1
	api_client.send("action", {
		"action_id": "g-%d-%d" % [Time.get_ticks_usec(), _action_count],
		"action_type": "poser_personnage",
		"personnage": personnage,
		"x": position_terrain.x,
		"y": position_terrain.y,
	}, _partie_id)


func _on_leave_salon_requested() -> void:
	if _mode == "spectacle":
		_stop_watching()
		return
	api_client.send("quitter_salon")
	room.show_list([])
	_request_list()


func _on_leave_requested() -> void:
	if _mode == "spectacle":
		_stop_watching()
		return
	api_client.send("quitter_salon")
	_back_to_choice()


func _on_connection_failed(message: String) -> void:
	_back_to_form(message)
	push_warning(message)


func _back_to_form(message: String) -> void:
	_mode = ""
	_starting = false
	_partie_id = ""
	_show_only(menu)
	play_button.disabled = false
	statut.text = message
	DisplayServer.screen_set_keep_on(false)


func _load_prefs() -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH) # absent au premier lancement : valeurs par défaut
	# Sur téléphone, le serveur de joueurs est sur une autre machine.
	var mobile := OS.has_feature("mobile")
	players_input.text = prefs.get_value("joueurs", "adresse",
			"" if mobile else "http://127.0.0.1:%d" % PlayersClient.DEFAULT_PORT)
	code_input.text = prefs.get_value("serveur", "code", "")
	servers.selected_id = prefs.get_value("joueurs", "instance", "")
	choice.difficulty.select(clampi(prefs.get_value("connexion", "difficulte", 2), 0, DIFFICULTIES.size() - 1))


func _save_prefs() -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	prefs.set_value("joueurs", "adresse", players_input.text.strip_edges())
	prefs.set_value("joueurs", "instance", servers.selected_id)
	prefs.set_value("serveur", "code", code_input.text.strip_edges())
	prefs.save(PREFS_PATH)


func _save_difficulty() -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	prefs.set_value("connexion", "difficulte", choice.difficulty.selected)
	prefs.save(PREFS_PATH)
