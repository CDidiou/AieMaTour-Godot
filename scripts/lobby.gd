extends Control
# Scène principale. D'abord s'identifier (compte ou invité), puis le menu du jeu ;
# « Jouer » mène au choix du serveur, puis au solo ou au duel.
# Écrans du formulaire : accueil, identification, inscription, menu, gestion du
# compte, et choix du serveur (« compte » ou « invite »). Une session enregistrée
# mène directement au menu.

const GameView := preload("res://scripts/game/game_view.gd")
const DuelRoom := preload("res://scripts/duel_room.gd")
const ModeChoice := preload("res://scripts/mode_choice.gd")
const ServerList := preload("res://scripts/server_list.gd")
const PlayersClient := preload("res://scripts/network/players_client.gd")
const ThemeStore := preload("res://scripts/theme_store.gd")
const Settings := preload("res://scripts/settings.gd")
const Catalog := preload("res://scripts/catalog.gd")
const ThemeSync := preload("res://scripts/network/theme_sync.gd")
const PortraitSync := preload("res://scripts/network/portrait_sync.gd")
const SelfieScreen := preload("res://scripts/selfie_screen.gd")
const PREFS_PATH := "user://client.cfg"
const WEB_EXIT := "/" # version web : page quittée vers l'accueil du site
const DIFFICULTIES := ["decouverte", "facile", "normal", "difficile", "expert"]
const DIFFICULTY_LABELS := ["Découverte", "Facile", "Normal", "Difficile", "Expert"]
const LIST_DELAY := 2.0 # secondes entre deux demandes de la liste des salons

@onready var api_client = $ApiClient
@onready var statut: Label = $MenuPrincipal/Statut
@onready var menu: Control = $MenuPrincipal
@onready var players_input: LineEdit = $MenuPrincipal/CentreFormulaire/Formulaire/ServeurJoueurs
@onready var play_button: Button = $MenuPrincipal/CentreBoutons/Boutons/BoutonConnexion
@onready var guest_button: Button = $MenuPrincipal/CentreBoutons/Boutons/BoutonInvite
@onready var logout_button: Button = $MenuPrincipal/CentreBoutons/Boutons/BoutonDeconnexion

var game: GameView
var room: DuelRoom
var choice: ModeChoice
var servers: ServerList
var players: PlayersClient
var theme_sync: ThemeSync
var portrait_sync: PortraitSync
var _fun_available := false # le serveur de jeu propose le Mode amusant
var _instance_id := "" # serveur de jeu choisi : le thème est retenu pour lui
var _theme_changed := false # le terrain est à reconstruire, hors partie
var _spectators := 0 # à redire à un terrain reconstruit
var _players_url := "" # serveur de joueurs dont vient la liste affichée
var _wants_to_play := false # « Jouer » touché : le ticket suit la liste
var code_input: LineEdit
var login_input: LineEdit
var password_input: LineEdit
var new_password_input: LineEdit
var confirm_input: LineEdit
var pseudo_input: LineEdit
var email_input: LineEdit
var invitation_input: LineEdit
var birth_input: LineEdit
var register_button: Button # identification : vers l'inscription
var manage_button: Button # compte : vers la gestion
var email_button: Button # gestion : enregistre ou retire l'adresse
var selfie_button: Button # gestion : « Mon selfie »
var cards_button: Button
var settings_button: Button
var quit_button: Button
var _page: Control # réglages ou catalogue, par-dessus le menu
var _footer: Array[Label] = [] # version, et thème refusé : accueil et menu
var _account_name: Label
var _rows := {} # champ du formulaire -> son libellé
var _screen := "accueil" # ou "identification", "inscription", "menu", "gestion", "invite", "compte"
var _session := "" # session du compte ; jamais le mot de passe
var _pseudo := ""
var _account_url := "" # serveur de joueurs qui a ouvert la session
var _mode := "" # "solo", "duel" ou "spectacle" ; vide sur le formulaire et l'écran du choix
var _watched_id := "" # salon regardé
var _watched_closed := false # le serveur nous en a déjà sortis
var _my_id := ""
var _partie_id := ""
var _starting := false # solo : salon demandé, partie pas encore commencée
var _action_count := 0
var _list_timer := 0.0
var _my_name := ""
var _account_statistics: Label # duels du compte, sur l'écran « Mon compte »
var _opponent_name := ""


func _ready() -> void:
	ThemeStore.apply(get_window())
	ThemeStore.apply_title($MenuPrincipal/Titre)
	_create_game()

	choice = ModeChoice.new()
	choice.hide()
	add_child(choice)
	choice.solo_requested.connect(_on_solo_requested)
	choice.duel_requested.connect(_on_duel_requested)
	choice.disconnect_requested.connect(_leave_to_main)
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

	_rows[players_input] = players_input.get_parent().get_node("LibelleServeurJoueurs")
	code_input = _add_field("Code", "par Internet seulement", 128, true)
	login_input = _add_field("Identifiant", "", 64, false)
	password_input = _add_field("Mot de passe", "", 128, true)
	new_password_input = _add_field("Nouveau", "8 caractères au moins", 128, true)
	confirm_input = _add_field("Confirmation", "le même", 128, true)
	pseudo_input = _add_field("Pseudo", "affiché en jeu", 32, false)
	email_input = _add_field("E-mail", "facultatif", 254, false)
	email_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	birth_input = _add_field("Naissance", "JJ/MM/AAAA", 10, false)
	birth_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	invitation_input = _add_field("Invitation", "code reçu", 64, false)
	register_button = _add_button("Créer un compte", func(): _show_screen("inscription"))
	manage_button = _add_button("Mon compte", func(): _show_screen("gestion"))
	email_button = _add_button("Enregistrer l'e-mail", _save_email)
	selfie_button = _add_button("Mon selfie", _open_selfie)
	cards_button = _add_button("Cartes", func(): _open_page(Catalog.new()))
	settings_button = _add_button("Réglages", func(): _open_page(Settings.new()))
	quit_button = _add_button("Quitter", _quit)
	# Ordre du menu : Jouer, Cartes, Réglages, Mon compte, Se déconnecter, Quitter.
	var buttons := play_button.get_parent()
	var wanted: Array[Button] = [play_button, guest_button, register_button, email_button,
			cards_button, settings_button, manage_button, logout_button]
	for index in wanted.size():
		buttons.move_child(wanted[index], index)
	_add_footer()
	_account_name = Label.new()
	_add_row("Connecté", _account_name)
	_account_statistics = Label.new()
	_account_statistics.custom_minimum_size = Vector2(220, 0)
	_account_statistics.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_add_row("Duels", _account_statistics)
	login_input.text_submitted.connect(func(_text: String): password_input.grab_focus())
	password_input.text_submitted.connect(func(_text: String): _log_in())
	confirm_input.text_submitted.connect(func(_text: String): _on_bouton_connexion_pressed())
	players_input.text_changed.connect(func(_text: String): _forget_servers())

	players = PlayersClient.new()
	add_child(players)
	players.servers_received.connect(_on_servers_received)
	players.ticket_received.connect(_on_ticket_received)
	players.failed.connect(_on_players_failed)
	players.logged_in.connect(_on_logged_in)
	players.session_refused.connect(_on_session_refused)
	players.statistics_received.connect(_on_statistics_received)
	players.email_received.connect(_on_email_received)
	players.password_changed.connect(_on_password_changed)
	players.email_changed.connect(_on_email_changed)

	theme_sync = ThemeSync.new()
	add_child(theme_sync)
	theme_sync.listed.connect(_on_themes_listed)
	theme_sync.applied.connect(_on_theme_applied)
	theme_sync.failed.connect(func(message: String): _set_theme_state(true, message, true))
	for picker in [choice.picker, room.picker]:
		picker.theme_selected.connect(_on_theme_selected)
		picker.retry_requested.connect(_start_themes)
		picker.fun_toggled.connect(_on_fun_toggled)
	portrait_sync = PortraitSync.new()
	add_child(portrait_sync)
	portrait_sync.loaded.connect(_on_portraits_loaded)

	servers = ServerList.new()
	menu.add_child(servers)
	menu.move_child(servers, $MenuPrincipal/CentreFormulaire.get_index() + 1)
	servers.refresh_requested.connect(func():
		_refresh_servers()
		_refresh_statistics())

	for label in DIFFICULTY_LABELS:
		choice.difficulty.add_item(label)
	_load_prefs()
	_show_screen("menu" if _session != "" else "accueil")
	# Le bouton « retour » d'Android ne doit pas fermer l'application en pleine partie.
	get_tree().quit_on_go_back = false


func _exit_tree() -> void:
	get_tree().quit_on_go_back = true
	DisplayServer.screen_set_keep_on(false)


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if _page != null: # catalogue ou réglages
		_close_page()
	elif game.visible:
		game.go_back()
	elif room.visible:
		room.go_back()
	elif choice.visible: # on quitte le serveur de jeu
		_leave_to_main()
	elif _screen in ["accueil", "menu"]:
		_quit()
	else:
		_on_bouton_retour_pressed()


# Dans un navigateur il n'y a rien à fermer : on revient au site qui héberge le jeu.
func _quit() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.location.assign(%s)" % JSON.stringify(WEB_EXIT))
	else:
		get_tree().quit()


func _process(delta: float) -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		_keep_field_visible()
	if not (room.visible and room.salon_id == ""):
		return
	_list_timer -= delta
	if _list_timer <= 0.0:
		_request_list()


# Le clavier du téléphone cache le bas de l'écran : le formulaire remonte assez
# pour que le champ en cours de saisie reste visible.
func _keep_field_visible() -> void:
	var shift := 0.0
	var field := get_viewport().gui_get_focus_owner()
	var keyboard := DisplayServer.virtual_keyboard_get_height() # pixels de l'écran
	if keyboard > 0 and field is LineEdit and menu.is_ancestor_of(field):
		var height := get_viewport_rect().size.y
		var visible_height := height - keyboard * height / DisplayServer.window_get_size().y
		var bottom: float = field.get_global_rect().end.y - menu.position.y
		shift = maxf(0.0, bottom + 12.0 - visible_height)
	menu.offset_top = -shift
	menu.offset_bottom = -shift


func _create_game() -> void:
	game = GameView.new()
	game.hide()
	add_child(game)
	game.deploy_requested.connect(_on_deploy_requested)
	game.abandon_requested.connect(func(): api_client.send("abandonner", {}, _partie_id))
	game.replay_requested.connect(_on_replay_requested)
	game.leave_requested.connect(_on_leave_requested)
	game.reaction_requested.connect(func(emoji: String):
		api_client.send("reaction", {"reaction": emoji}, _partie_id))


func _add_footer() -> void:
	var version := Label.new()
	version.name = "Version"
	version.text = "Version " + api_client.client_version().trim_prefix("godot-")
	_footer.append(version)
	if ThemeStore.load_error != "": # sinon un thème refusé ne se voit qu'aux dessins de repli
		var error := Label.new()
		error.text = ThemeStore.load_error
		error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		error.custom_minimum_size = Vector2(300, 0)
		error.add_theme_color_override("font_color", Color8(255, 115, 115))
		_footer.append(error)
	for label in _footer:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		menu.add_child(label)


func _open_page(page: Control) -> void:
	_page = page
	_page.closed.connect(_close_page)
	add_child(_page)


# Les réglages ont pu changer la difficulté.
func _close_page() -> void:
	if _page == null:
		return
	_page.queue_free()
	_page = null
	_load_difficulty()


# Dès que le serveur de jeu est choisi : sa liste de thèmes, puis celui retenu.
func _start_themes() -> void:
	var wanted := _theme_preference()
	ThemeStore.select_classic() # jamais le thème d'un autre serveur
	_refresh_theme()
	_show_themes([[ThemeStore.DEFAULT_NAME, "Classique"]], ThemeStore.DEFAULT_NAME)
	_set_theme_state(true,
			"" if wanted in ["", ThemeStore.DEFAULT_NAME] else "Chargement du thème…")
	theme_sync.start(_players_url, _instance_id, players.session)


func _theme_preference() -> String:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	return str(prefs.get_value("themes", _instance_id, ""))


func _on_themes_listed(list: Array, default_id: String) -> void:
	var wanted := _theme_preference()
	if wanted == "":
		wanted = default_id if default_id != "" else ThemeStore.DEFAULT_NAME
	var entries := [[ThemeStore.DEFAULT_NAME, "Classique"]]
	for entry in list:
		entries.append([entry["id"], entry["nom"]])
	if not entries.any(func(e): return e[0] == wanted): # retiré, ou liste inaccessible
		entries.append([wanted, wanted])
	_show_themes(entries, wanted)
	_load_theme(wanted)


func _on_theme_selected(theme_id: String) -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	prefs.set_value("themes", _instance_id, theme_id)
	prefs.save(PREFS_PATH)
	for picker in [choice.picker, room.picker]:
		picker.select(theme_id)
	_load_theme(theme_id)


# Les deux écrans où l'on choisit montrent la même chose.
func _show_themes(entries: Array, selected: String) -> void:
	for picker in [choice.picker, room.picker]:
		picker.show_themes(entries, selected)


func _set_theme_state(pending: bool, message := "", can_retry := false) -> void:
	for picker in [choice.picker, room.picker]:
		picker.set_state(pending, message, can_retry)


func _load_theme(theme_id: String) -> void:
	_set_theme_state(true,
			"" if theme_id == ThemeStore.DEFAULT_NAME else "Chargement du thème…")
	theme_sync.apply(theme_id)


func _on_theme_applied(_theme_id: String) -> void:
	_refresh_theme()
	_set_theme_state(false)


# Dès que le serveur de jeu est choisi : propose-t-il le Mode amusant ?
func _start_portraits() -> void:
	ThemeStore.set_portraits({}) # jamais les portraits d'un autre serveur
	_fun_available = false
	var wanted := _fun_preference()
	_set_fun(false, wanted, wanted)
	portrait_sync.begin(_players_url, _instance_id, players.session, wanted)


func _fun_preference() -> bool:
	if players.session == "": # invité
		return false
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	return prefs.get_value("amusant", _instance_id, false) == true


func _on_fun_toggled(enabled: bool) -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	prefs.set_value("amusant", _instance_id, enabled)
	prefs.save(PREFS_PATH)
	if enabled:
		_set_fun(_fun_available, true, true)
		portrait_sync.download()
		return
	portrait_sync.cancel()
	ThemeStore.set_portraits({})
	_refresh_theme()
	_set_fun(_fun_available, false)


func _on_portraits_loaded(available: bool, images: Dictionary, message: String) -> void:
	_fun_available = available
	if players.session == "":
		message = "Mode amusant : réservé aux comptes"
	var enabled := available and _fun_preference()
	ThemeStore.set_portraits(images if enabled else {})
	_refresh_theme()
	_set_fun(available, enabled, false, message if enabled or players.session == "" else "")


func _set_fun(available: bool, checked: bool, pending := false, message := "") -> void:
	for picker in [choice.picker, room.picker]:
		picker.set_fun(available, checked, pending, message)


# Couleurs, polices et images sont lues à la construction des écrans. Une partie
# affichée garde les siennes jusqu'au retour au choix.
func _refresh_theme() -> void:
	ThemeStore.apply(get_window())
	for title in [$MenuPrincipal/Titre, choice.title, room._title]:
		ThemeStore.apply_title(title)
	_theme_changed = true
	_rebuild_game()


func _rebuild_game() -> void:
	if not _theme_changed or game.visible:
		return
	_theme_changed = false
	var index := game.get_index()
	remove_child(game)
	game.queue_free()
	_create_game()
	game.set_spectators(_spectators)
	move_child(game, index)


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


func _add_field(label: String, placeholder: String, max_length: int, secret: bool) -> LineEdit:
	var input := LineEdit.new()
	input.custom_minimum_size = Vector2(220, 44)
	input.max_length = max_length
	input.secret = secret
	input.placeholder_text = placeholder
	_add_row(label, input)
	return input


func _add_row(text: String, field: Control) -> void:
	var label := Label.new()
	label.text = text
	players_input.get_parent().add_child(label)
	players_input.get_parent().add_child(field)
	_rows[field] = label


# Bouton propre à certains écrans, placé avant « Retour ».
func _add_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(280, 60)
	button.add_theme_font_size_override("font_size", 28)
	var back: Node = $MenuPrincipal/CentreBoutons/Boutons/BoutonRetour
	back.get_parent().add_child(button)
	back.get_parent().move_child(button, back.get_index())
	button.pressed.connect(action)
	return button


func _show_screen(screen: String, message := "") -> void:
	_screen = screen
	players.session = _session if screen in ["menu", "compte", "gestion"] else ""
	for secret in [password_input, new_password_input, confirm_input]:
		secret.clear()
	email_input.clear()
	play_button.disabled = false
	var shown: Array = {
		"accueil": [players_input],
		"identification": [login_input, password_input],
		"inscription": [login_input, pseudo_input, password_input, confirm_input, email_input,
				birth_input, invitation_input],
		"menu": [_account_name, _account_statistics] if _session != "" else [],
		"invite": [code_input],
		"compte": [],
		"gestion": [password_input, new_password_input, confirm_input, email_input],
	}[screen]
	for field in _rows:
		field.visible = field in shown
		_rows[field].visible = field.visible
	_rows[password_input].text = "Ancien" if screen == "gestion" else "Mot de passe"
	_rows[confirm_input].text = "Confirmation"
	$MenuPrincipal/Titre.text = {"identification": "Connexion", "inscription": "Inscription",
			"gestion": "Mon compte", "invite": "Jouer", "compte": "Jouer"}.get(screen, "AieMaTour")
	play_button.text = {"accueil": "Connexion", "identification": "Se connecter",
			"inscription": "Créer mon compte", "gestion": "Changer le mot de passe"}.get(screen, "Jouer")
	guest_button.visible = screen == "accueil"
	register_button.visible = screen == "identification"
	email_button.visible = screen == "gestion"
	selfie_button.visible = screen == "gestion"
	cards_button.visible = screen == "menu"
	settings_button.visible = screen == "menu"
	manage_button.visible = screen == "menu" and _session != ""
	logout_button.visible = screen == "menu"
	logout_button.text = "Se déconnecter" if _session != "" else "Quitter le mode invité"
	quit_button.visible = screen in ["accueil", "menu"]
	$MenuPrincipal/CentreBoutons/Boutons/BoutonRetour.visible = not quit_button.visible
	for label in _footer:
		label.visible = quit_button.visible
	email_button.disabled = false
	_account_name.text = _pseudo
	servers.visible = screen in ["invite", "compte"]
	if _session != "" and screen in ["menu", "compte"]:
		players_input.text = _account_url
	if servers.visible:
		_refresh_servers()
	else:
		_forget_servers()
	_show_statistics("")
	_refresh_statistics()
	statut.text = message


# Redemandées à chaque retour sur un écran qui les montre : un duel a pu finir.
func _refresh_statistics() -> void:
	if _session != "" and _screen in ["menu", "compte", "gestion"]:
		players.request_statistics(_account_url)


func _on_statistics_received(statistics: Dictionary) -> void:
	_show_statistics("%d gagnés · %d perdus · %d nuls · %d interrompus" % [
			int(statistics["victoires"]), int(statistics["defaites"]),
			int(statistics["egalites"]), int(statistics["interruptions"])])


# Préremplit le champ, sans écraser une saisie commencée.
func _on_email_received(email: String) -> void:
	if _screen == "gestion" and email_input.text == "":
		email_input.text = email


func _show_statistics(text: String) -> void:
	_account_statistics.text = text
	choice.show_statistics("" if text == "" else "Duels : " + text)


# Adresse saisie sur l'accueil ; vide, avec un message, si elle ne convient pas.
func _checked_url(for_account: bool) -> String:
	var url := PlayersClient.normalize(players_input.text)
	if url == "":
		statut.text = "Adresse du serveur de joueurs invalide"
	elif for_account and not PlayersClient.is_safe_for_account(url):
		statut.text = "Par Internet, un compte demande une adresse en https://"
		url = ""
	return url


func _on_bouton_invite_pressed() -> void:
	if _checked_url(false) == "":
		return
	_save_prefs()
	_show_screen("menu", "Vous jouez en invité")


func _log_in() -> void:
	if _screen != "identification" or play_button.disabled:
		return
	var url := _checked_url(true)
	if url == "":
		return
	var identifiant := login_input.text.strip_edges()
	if identifiant == "" or password_input.text.length() < PlayersClient.PASSWORD_MIN:
		statut.text = "Saisissez l'identifiant et le mot de passe (%d caractères au moins)" \
				% PlayersClient.PASSWORD_MIN
		return
	play_button.disabled = true
	statut.text = "Connexion au compte…"
	_account_url = url
	players.login(url, identifiant, password_input.text)


# Vrai si le nouveau mot de passe convient ; sinon le dit.
func _check_new_password(password: String) -> bool:
	if password.length() < PlayersClient.PASSWORD_MIN:
		statut.text = "Mot de passe : %d caractères au moins" % PlayersClient.PASSWORD_MIN
	elif password != confirm_input.text:
		statut.text = "Les deux saisies du mot de passe diffèrent"
	else:
		return true
	return false


func _register() -> void:
	if play_button.disabled:
		return
	var url := _checked_url(true)
	if url == "":
		return
	var identifiant := login_input.text.strip_edges()
	var pseudo := pseudo_input.text.strip_edges()
	var code := invitation_input.text.strip_edges()
	if identifiant == "" or pseudo == "" or code == "":
		statut.text = "Saisissez l'identifiant, le pseudo et le code d'invitation"
		return
	if not _check_new_password(password_input.text):
		return
	var birthdate := PlayersClient.parse_birthdate(birth_input.text)
	if birthdate == "":
		statut.text = "Date de naissance attendue : JJ/MM/AAAA"
		return
	play_button.disabled = true
	statut.text = "Création du compte…"
	_account_url = url
	players.register(url, identifiant, pseudo, password_input.text, code,
			email_input.text.strip_edges(), birthdate)


func _open_selfie() -> void:
	var page := SelfieScreen.new()
	page.setup(_account_url, _session)
	page.session_refused.connect(func():
		_close_page()
		_on_session_refused())
	page.erased.connect(_forget_portraits)
	_open_page(page)


# Les portraits gardés sur l'appareil, et ceux affichés.
func _forget_portraits() -> void:
	portrait_sync.cancel() # une réponse en vol ne les réécrit pas
	PortraitSync.forget_all()
	ThemeStore.set_portraits({})
	_theme_changed = true
	_rebuild_game()


func _change_password() -> void:
	if play_button.disabled:
		return
	if password_input.text == "":
		statut.text = "Saisissez l'ancien mot de passe"
		return
	if not _check_new_password(new_password_input.text):
		return
	play_button.disabled = true
	email_button.disabled = true # une demande à la fois
	statut.text = "Changement du mot de passe…"
	players.change_password(_account_url, password_input.text, new_password_input.text)


func _on_password_changed() -> void:
	_show_screen("menu", "Mot de passe changé")


func _save_email() -> void:
	play_button.disabled = true
	email_button.disabled = true
	statut.text = "Enregistrement…"
	players.set_email(_account_url, email_input.text.strip_edges())


func _on_email_changed(email: String) -> void:
	play_button.disabled = false
	email_button.disabled = false
	statut.text = "Adresse retirée" if email == "" else "Adresse enregistrée"


func _on_logged_in(session: String, pseudo: String) -> void:
	_session = session
	_pseudo = pseudo
	login_input.clear()
	pseudo_input.clear()
	invitation_input.clear()
	birth_input.clear()
	_save_account()
	_show_screen("menu")


func _on_bouton_deconnexion_pressed() -> void:
	if _session == "": # invité : rien à fermer
		_show_screen("accueil")
		return
	players.logout(_account_url, _session)
	_forget_account()
	_show_screen("accueil", "Vous êtes déconnecté")


func _on_session_refused() -> void:
	_forget_account()
	_show_screen("accueil", "Session expirée ou fermée : reconnectez-vous")


func _forget_account() -> void:
	_session = ""
	_pseudo = ""
	_account_url = ""
	_save_account()
	_forget_portraits() # des visages : ils ne restent pas après la déconnexion


func _on_bouton_connexion_pressed() -> void:
	if _screen == "accueil":
		if _checked_url(true) != "":
			_save_prefs()
			_show_screen("identification")
		return
	if _screen == "identification":
		_log_in()
		return
	if _screen == "inscription":
		_register()
		return
	if _screen == "menu":
		_show_screen("compte" if _session != "" else "invite")
		return
	if _screen == "gestion":
		_change_password()
		return

	var url := _checked_url(_screen == "compte")
	if url == "":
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


func _on_ticket_received(ticket: String, addresses: Array, min_server_version: String) -> void:
	api_client.min_server_version = min_server_version
	# Un compte n'a pas besoin de code d'accès.
	api_client.access_code = code_input.text.strip_edges() if _screen == "invite" else ""
	_instance_id = servers.selected_id
	_start_themes()
	_start_portraits()
	api_client.connect_to_server(addresses, ticket)


func _on_players_failed(message: String) -> void:
	_wants_to_play = false
	play_button.disabled = false
	email_button.disabled = false
	statut.text = message
	if servers.selected().is_empty():
		_players_url = ""
		servers.clear()


# Retour du formulaire : à l'écran précédent.
func _on_bouton_retour_pressed() -> void:
	if _screen == "identification":
		_show_screen("accueil")
	elif _screen == "inscription":
		_show_screen("identification")
	elif _screen == "gestion":
		_show_screen("menu")
	elif _screen in ["invite", "compte"]:
		_leave_to_main() # une connexion a pu être commencée


# Quitte le serveur de jeu et revient au menu.
func _leave_to_main() -> void:
	theme_sync.cancel()
	portrait_sync.cancel()
	api_client.disconnect_from_server()
	_mode = ""
	_starting = false
	_partie_id = ""
	api_client.expect_traffic = false
	DisplayServer.screen_set_keep_on(false)
	_show_only(menu)
	_show_screen("menu")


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
	_rebuild_game()
	_refresh_statistics()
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
		_spectators = int(salon.get("spectateurs", 0))
		game.set_spectators(_spectators)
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
	theme_sync.cancel()
	portrait_sync.cancel()
	_mode = ""
	_starting = false
	_partie_id = ""
	_show_only(menu)
	play_button.disabled = false
	statut.text = message
	DisplayServer.screen_set_keep_on(false)


func _load_prefs() -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)

	#var default_url := "http://127.0.0.1:%d" % PlayersClient.DEFAULT_PORT
	var default_url := "https://aiematour.duckdns.org:16880"

	#if OS.has_feature("web"):
	#	default_url = "https://aiematour.duckdns.org:16880"

	#if OS.has_feature("mobile"):
	#	default_url = ""

	players_input.text = prefs.get_value(
		"joueurs", "adresse", default_url
	)

	code_input.text = prefs.get_value("serveur", "code", "")
	servers.selected_id = prefs.get_value("joueurs", "instance", "")
	_load_difficulty()
	_session = str(prefs.get_value("compte", "session", ""))
	_pseudo = str(prefs.get_value("compte", "pseudo", ""))
	_account_url = str(prefs.get_value("compte", "adresse", ""))
	if not PlayersClient.is_safe_for_account(_account_url):
		_session = ""


func _load_difficulty() -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	choice.difficulty.select(clampi(prefs.get_value("connexion", "difficulte", 2), 0, DIFFICULTIES.size() - 1))


# La session et son serveur de joueurs, pour le prochain lancement.
func _save_account() -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	for entry in [["session", _session], ["pseudo", _pseudo], ["adresse", _account_url]]:
		prefs.set_value("compte", entry[0], entry[1])
	prefs.save(PREFS_PATH)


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
