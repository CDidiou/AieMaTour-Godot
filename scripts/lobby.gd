extends Control
# Solo et duel : formulaire de connexion, salon, partie, revanche.

const GameView := preload("res://scripts/game/game_view.gd")
const DuelRoom := preload("res://scripts/duel_room.gd")
const ThemeStore := preload("res://scripts/theme_store.gd")
const PREFS_PATH := "user://client.cfg"
const DIFFICULTIES := ["decouverte", "facile", "normal", "difficile", "expert"]
const DIFFICULTY_LABELS := ["Découverte", "Facile", "Normal", "Difficile", "Expert"]
const LIST_DELAY := 2.0 # secondes entre deux demandes de la liste des salons

static var mode := "solo" # choisi par le menu principal : "solo" ou "duel"

@onready var api_client = $ApiClient
@onready var statut: Label = $MenuPrincipal/Statut
@onready var menu: Control = $MenuPrincipal
@onready var pseudo_input: LineEdit = $MenuPrincipal/CentreFormulaire/Formulaire/Pseudo
@onready var address_input: LineEdit = $MenuPrincipal/CentreFormulaire/Formulaire/Adresse
@onready var port_input: LineEdit = $MenuPrincipal/CentreFormulaire/Formulaire/Port
@onready var difficulty_input: OptionButton = $MenuPrincipal/CentreFormulaire/Formulaire/Difficulte
@onready var play_button: Button = $MenuPrincipal/CentreBoutons/Boutons/BoutonConnexion

var game: GameView
var room: DuelRoom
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
	game.reactions_enabled = mode == "duel"

	room = DuelRoom.new()
	room.hide()
	add_child(room)
	room.create_requested.connect(func(): api_client.send("creer_salon", {"mode": "duel"}))
	room.join_requested.connect(func(id: String): api_client.send("rejoindre_salon", {"salon_id": id}))
	room.ready_requested.connect(func(): api_client.send("pret"))
	room.leave_salon_requested.connect(_on_leave_salon_requested)
	room.back_requested.connect(_on_leave_requested)

	api_client.status_changed.connect(_on_status_changed)
	api_client.authenticated.connect(_on_authenticated)
	api_client.connection_failed.connect(_on_connection_failed)
	api_client.connection_lost.connect(func(): _notify("Connexion perdue, reprise en cours…"))
	api_client.connection_resumed.connect(_on_connection_resumed)
	api_client.message_received.connect(_on_message)

	for label in DIFFICULTY_LABELS:
		difficulty_input.add_item(label)
	if mode == "duel":
		$MenuPrincipal/Titre.text = "Duel"
		difficulty_input.hide()
		$MenuPrincipal/CentreFormulaire/Formulaire/LibelleDifficulte.hide()
		play_button.text = "Se connecter"
	_load_prefs()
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
	else:
		_on_bouton_retour_pressed()


func _process(delta: float) -> void:
	if not (room.visible and room.salon_id == ""):
		return
	_list_timer -= delta
	if _list_timer <= 0.0:
		_request_list()


func _request_list() -> void:
	_list_timer = LIST_DELAY
	api_client.send("lister_salons")


func _on_bouton_connexion_pressed() -> void:
	var player := pseudo_input.text.strip_edges()
	var address := address_input.text.strip_edges()
	var port := port_input.text.strip_edges()

	if player == "" or address == "" or not port.is_valid_int() or int(port) < 1 or int(port) > 65535:
		statut.text = "Pseudo, adresse ou port invalide"
		return

	_save_prefs()
	play_button.disabled = true
	_starting = mode == "solo"
	api_client.connect_to_server("ws://%s:%s" % [address, port], player)


func _on_bouton_retour_pressed() -> void:
	api_client.disconnect_from_server()
	get_tree().change_scene_to_file("res://scenes/Main.tscn")


func _on_status_changed(message: String) -> void:
	statut.text = message


func _on_authenticated(profile: Dictionary) -> void:
	_my_id = profile.get("joueur_id", "")
	if mode == "solo":
		api_client.send("creer_salon", {
			"mode": "solo",
			"difficulte": DIFFICULTIES[difficulty_input.selected],
		})
		return
	menu.hide()
	room.show_message(api_client.contract_warning)
	room.show_list([])
	room.show()
	_request_list()


func _on_connection_resumed() -> void:
	_notify("Connexion rétablie")
	if _partie_id != "":
		api_client.send("resync_request", {}, _partie_id)


func _notify(text: String) -> void:
	if game.visible:
		game.show_message(text)
	else:
		room.show_message(text)


func _on_message(message: Dictionary) -> void:
	var payload: Dictionary = message.get("payload", {})

	match message.get("type", ""):
		"salons":
			if room.visible and room.salon_id == "":
				room.show_list(payload.get("salons", []))
		"salon":
			_on_salon(payload.get("salon", {}))
		"debut_partie":
			_starting = false
			_partie_id = message["partie_id"]
			api_client.expect_traffic = true
			var opponent_name := _opponent_name
			if mode == "solo":
				opponent_name = "IA (%s)" % DIFFICULTIES[difficulty_input.selected].to_upper()
			game.set_players(_my_name, opponent_name)
			game.start(payload)
			if api_client.contract_warning != "":
				game.show_message(api_client.contract_warning)
			menu.hide()
			room.hide()
			game.show()
			DisplayServer.screen_set_keep_on(true)
		"snapshot":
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
			_on_finished(payload)
		"refus":
			var text: String = payload.get("message", payload.get("code", "Refus"))
			if game.visible:
				game.show_message(text)
			elif room.visible:
				room.show_message(text)
				room.salon_id = ""
				_request_list()
			else:
				_back_to_form(text)


func _on_salon(salon: Dictionary) -> void:
	var me := {}
	var opponent := {}
	for participant in salon.get("participants", []):
		if participant["joueur_id"] == _my_id:
			me = participant
		else:
			opponent = participant
	if not me.is_empty():
		_my_name = me["pseudo"]
	if not opponent.is_empty():
		_opponent_name = opponent["pseudo"]
	# Réponse à « quitter_salon » : je n'y suis plus.
	if me.is_empty() or salon.get("statut") != "attente":
		return

	if _starting and mode == "solo":
		if not me["pret"]:
			api_client.send("pret")
		return

	if _partie_id != "":
		# La partie s'est terminée pendant une coupure.
		_partie_id = ""
		api_client.expect_traffic = false
		game.finish("Partie terminée")

	if mode == "solo":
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
	_partie_id = ""
	api_client.expect_traffic = false
	game.finish(title, false, outcome) # « Rejouer » s'active à la réception du salon


func _on_replay_requested() -> void:
	_starting = mode == "solo"
	if mode == "duel":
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
	api_client.send("quitter_salon")
	room.show_list([])
	_request_list()


func _on_leave_requested() -> void:
	api_client.send("quitter_salon")
	api_client.disconnect_from_server()
	_back_to_form("En attente de connexion")


func _on_connection_failed(message: String) -> void:
	_back_to_form(message)
	push_warning(message)


func _back_to_form(message: String) -> void:
	if _starting:
		api_client.disconnect_from_server()
	_starting = false
	_partie_id = ""
	game.hide()
	room.hide()
	menu.show()
	play_button.disabled = false
	statut.text = message
	DisplayServer.screen_set_keep_on(false)


func _load_prefs() -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH) # absent au premier lancement : valeurs par défaut
	# Sur téléphone, le serveur est sur un PC. Solo et duel n'ont pas le même port par défaut.
	var mobile := OS.has_feature("mobile")
	pseudo_input.text = prefs.get_value("connexion", "pseudo", "Mobile" if mobile else "PC")
	address_input.text = prefs.get_value(mode, "adresse", "" if mobile else "127.0.0.1")
	port_input.text = prefs.get_value(mode, "port", "8765" if mobile or mode == "duel" else "8766")
	difficulty_input.select(clampi(prefs.get_value("connexion", "difficulte", 2), 0, DIFFICULTIES.size() - 1))


func _save_prefs() -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	prefs.set_value("connexion", "pseudo", pseudo_input.text.strip_edges())
	prefs.set_value(mode, "adresse", address_input.text.strip_edges())
	prefs.set_value(mode, "port", port_input.text.strip_edges())
	prefs.set_value("connexion", "difficulte", difficulty_input.selected)
	prefs.save(PREFS_PATH)
