extends Control
# Écran de partie : terrain, énergie, personnages, fin de partie.
# Il émet des intentions ; c'est le parent qui parle au serveur.

signal deploy_requested(personnage: String, position_terrain: Vector2)
signal abandon_requested()
signal replay_requested()
signal leave_requested()
signal reaction_requested(emoji: String)

const Board := preload("res://scripts/game/board.gd")
const Assets := preload("res://scripts/game/assets.gd")
const ThemeStore := preload("res://scripts/theme_store.gd")
const REACTION_DELAY := 1.0 # le serveur n'en relaie qu'une par seconde
# Texte de repli si une image manque : la police ne dessine pas forcément les emoji.
const FALLBACKS := {"😂": "RIRE", "😡": "GRR"}
const REASONS := {
	"energie_insuffisante": "Pas assez d'énergie",
	"position_invalide": "Hors de la zone de pose",
	"personnage_inconnu": "Personnage inconnu",
	"partie_terminee": "La partie est terminée",
	"partie_suspendue": "Partie suspendue",
}

const DEFAULT_CHARACTER := "Golem" # sélectionné au début de chaque partie

var _board: Board
var _layout: BoxContainer
var _energy_label: Label
var _energy_bar: ProgressBar
var _message: Label
var _cards: GridContainer
var _buttons := {} # nom -> Button
var _costs := {}
var _selected := ""
var _energy := 0.0
var _playing := false
var _since_snapshot := 0.0
var _waiting := false
var _end_panel: Control
var _end_title: Label
var _replay: Button
var _confirm: ConfirmationDialog
var reactions_enabled := false # duel seulement : en solo, rien n'est transmis
var spectator := false # partie regardée : aucune commande

var _quit: Button
var _menu: Button
var _spectators: Label
var _top_energy: VBoxContainer # spectateur : énergie du camp du haut
var _top_energy_label: Label
var _top_energy_bar: ProgressBar
var _names := ["", ""] # joueur du bas, joueur du haut

var _reaction_row: HBoxContainer
var _reaction_buttons: Array[Button] = []
var _reaction_images := {}
var _reaction_left := 0.0

var _text_color: Color
var _text_size := 16
var _opponent_label: Label
var _player_label: Label
var _range_button: Button
var _traits: Label
var _catalog := {} # nom -> personnage de debut_partie
var _compact := false # paysage de faible hauteur
var _music: AudioStreamPlayer
var _jingle: AudioStreamPlayer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_text_color = ThemeStore.color("game.hud.texte", Color.WHITE)
	_text_size = ThemeStore.number("game.hud.taille_police", 16)
	_music = AudioStreamPlayer.new()
	add_child(_music)
	_jingle = AudioStreamPlayer.new()
	add_child(_jingle)
	visibility_changed.connect(func():
		if not visible:
			_music.stop()
			_jingle.stop())

	var background := ColorRect.new()
	background.color = ThemeStore.color("game.hud.surface", Color(0.09, 0.141, 0.227))
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	# Adversaire en haut, joueur en bas, la partie au milieu.
	var screen := VBoxContainer.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	add_child(screen)

	var top := HBoxContainer.new()
	screen.add_child(top)
	_opponent_label = _identity_label()
	top.add_child(_opponent_label)
	_range_button = Button.new()
	_range_button.text = "Portée"
	_range_button.toggle_mode = true
	_range_button.button_pressed = false
	_range_button.custom_minimum_size = Vector2(90, 44)
	_range_button.focus_mode = Control.FOCUS_NONE
	_range_button.toggled.connect(func(shown: bool):
		_board.show_range = shown
		_board.queue_redraw())
	top.add_child(_range_button)
	_quit = Button.new()
	_quit.text = "Abandonner"
	_quit.custom_minimum_size = Vector2(0, 44)
	_quit.focus_mode = Control.FOCUS_NONE
	_quit.pressed.connect(func():
		if spectator:
			leave_requested.emit()
		else:
			_confirm.popup_centered())
	top.add_child(_quit)

	_layout = BoxContainer.new()
	_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.add_child(_layout)

	_board = Board.new()
	_board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_board.terrain_clicked.connect(_on_terrain_clicked)
	_layout.add_child(_board)

	var panel := VBoxContainer.new()
	panel.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.custom_minimum_size = Vector2(320, 0)
	_layout.add_child(panel)

	_spectators = Label.new()
	_spectators.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(_spectators)
	_spectators.hide()
	panel.add_child(_spectators)

	_message = Label.new()
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.custom_minimum_size = Vector2(0, 28)
	_style_label(_message)
	panel.add_child(_message)

	_top_energy = VBoxContainer.new()
	_top_energy.hide()
	panel.add_child(_top_energy)
	_top_energy_label = Label.new()
	_style_label(_top_energy_label)
	_top_energy.add_child(_top_energy_label)
	_top_energy_bar = _new_energy_bar()
	_top_energy.add_child(_top_energy_bar)

	_energy_label = Label.new()
	_style_label(_energy_label)
	panel.add_child(_energy_label)
	_energy_bar = _new_energy_bar()
	panel.add_child(_energy_bar)

	_cards = GridContainer.new()
	_cards.add_theme_constant_override("h_separation", 6)
	panel.add_child(_cards)
	_traits = Label.new()
	_traits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_traits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_traits.custom_minimum_size = Vector2(0, 24)
	_style_label(_traits)
	panel.add_child(_traits)

	_reaction_images = Assets.reactions()
	var bottom := HBoxContainer.new()
	bottom.custom_minimum_size = Vector2(0, 48)
	screen.add_child(bottom)
	_player_label = _identity_label()
	bottom.add_child(_player_label)
	_reaction_row = HBoxContainer.new()
	bottom.add_child(_reaction_row)
	for emoji in _reaction_images:
		var reaction := Button.new()
		reaction.custom_minimum_size = Vector2(72, 48)
		reaction.focus_mode = Control.FOCUS_NONE
		if _reaction_images[emoji] != null:
			reaction.icon = _reaction_images[emoji]
			reaction.expand_icon = true
			reaction.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		else:
			reaction.text = FALLBACKS.get(emoji, emoji)
		reaction.pressed.connect(_send_reaction.bind(emoji))
		_reaction_row.add_child(reaction)
		_reaction_buttons.append(reaction)

	_confirm = ConfirmationDialog.new()
	_confirm.dialog_text = "Abandonner la partie ?"
	_confirm.ok_button_text = "Abandonner"
	_confirm.cancel_button_text = "Continuer"
	_confirm.confirmed.connect(func(): abandon_requested.emit())
	add_child(_confirm)

	_build_end_panel()
	resized.connect(_adapt)
	_adapt()


func show_reaction(emoji: String) -> void:
	_board.add_reaction(emoji, false)


func _send_reaction(emoji: String) -> void:
	if not _playing or _reaction_left > 0.0:
		return
	_reaction_left = REACTION_DELAY
	for button in _reaction_buttons:
		button.disabled = true
	_board.add_reaction(emoji, true) # le serveur ne la renvoie qu'à l'adversaire
	reaction_requested.emit(emoji)


func _update_reactions(delta: float) -> void:
	if _reaction_left > 0.0:
		_reaction_left -= delta
		if _reaction_left <= 0.0:
			for button in _reaction_buttons:
				button.disabled = false


func _build_end_panel() -> void:
	_end_panel = CenterContainer.new()
	_end_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_panel.hide()
	add_child(_end_panel)

	var box := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.141, 0.227)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(20)
	box.add_theme_stylebox_override("panel", style)
	_end_panel.add_child(box)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	box.add_child(column)

	_end_title = Label.new()
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_title.add_theme_font_size_override("font_size", 36)
	column.add_child(_end_title)

	_replay = Button.new()
	_replay.text = "Rejouer"
	_replay.custom_minimum_size = Vector2(280, 60)
	_replay.pressed.connect(func():
		_replay.disabled = true
		replay_requested.emit())
	column.add_child(_replay)

	_menu = Button.new()
	_menu.text = "Menu"
	_menu.custom_minimum_size = Vector2(280, 60)
	_menu.pressed.connect(func(): leave_requested.emit())
	column.add_child(_menu)


func _new_energy_bar() -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	bar.step = 0.01
	var fill := StyleBoxFlat.new()
	fill.bg_color = ThemeStore.color("game.hud.energie", Color8(200, 70, 210))
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


# Panneau sous le terrain en portrait, à droite en paysage.
func _adapt() -> void:
	_layout.vertical = size.y >= size.x
	# Une seule ligne de cartes sous le terrain ; deux dans le panneau étroit du paysage.
	_cards.columns = 6 if _layout.vertical else 3
	_compact = not _layout.vertical and size.y < 500
	_traits.visible = not _compact and not spectator
	for button in _buttons.values():
		_fit_card(button)


# Noms vus par un spectateur : le camp A est en bas de l'écran.
func set_watched_players(bottom: String, top: String) -> void:
	_names = [bottom, top]
	_player_label.text = "En bas : " + bottom
	_opponent_label.text = "En haut : " + top


func watched_name(side: String) -> String:
	return _names[0 if side == "A" else 1]


func set_spectators(count: int) -> void:
	_spectators.text = "Spectateurs : %d" % count
	_spectators.visible = count > 0


func set_players(me: String, opponent: String) -> void:
	_player_label.text = "Joueur : " + me
	_opponent_label.text = "Adversaire : " + (opponent if opponent != "" else "?")


func start(debut_partie: Dictionary) -> void:
	_board.clear()
	_board.camp = debut_partie["camp"]
	_board.tower_range = debut_partie["portee_tour"]
	_board.show_zone = false
	_selected = ""
	_energy = 0.0
	_playing = true
	_since_snapshot = 0.0
	_waiting = false
	spectator = debut_partie.get("spectateur", false)
	_reaction_row.visible = reactions_enabled and not spectator
	_quit.text = "Quitter" if spectator else "Abandonner"
	_menu.text = "Salons" if spectator else "Menu"
	_replay.visible = not spectator
	_top_energy.visible = spectator
	_cards.visible = not spectator
	_traits.visible = not spectator and not _compact
	show_message("Vous regardez ce duel" if spectator
			else "Touchez votre moitié pour poser un personnage")
	_play_music()
	_end_panel.hide()
	_confirm.hide()

	for child in _cards.get_children():
		child.queue_free()
	_buttons.clear()
	_costs.clear()
	_catalog.clear()
	_traits.text = ""

	var images := Assets.characters()
	# Un spectateur n'a pas de cartes : rien à poser.
	for character in ([] if spectator else debut_partie["catalogue"]):
		var character_name: String = character["nom"]
		_catalog[character_name] = character
		var button := _card(_buttons.size() + 1, character, images.get(character_name))
		_cards.add_child(button)
		_buttons[character_name] = button
		_costs[character_name] = character["cout"]

	if _buttons.has(DEFAULT_CHARACTER):
		_buttons[DEFAULT_CHARACTER].set_pressed_no_signal(true)
		_select(DEFAULT_CHARACTER)


# Carte : nom, portrait, touche et coût, sur la couleur du personnage.
func _card(number: int, character: Dictionary, image: Texture2D) -> Button:
	var character_name: String = character["nom"]
	var button := Button.new()
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var color: Color = Board.COLORS.get(character_name, Color.GRAY)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = color
		style.set_corner_radius_all(6)
		if state.ends_with("pressed"):
			style.set_border_width_all(4)
			style.border_color = ThemeStore.color("game.selection", Color8(255, 230, 0))
		button.add_theme_stylebox_override(state, style)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(box)
	var title := _card_label(character_name)
	box.add_child(title)
	var portrait := TextureRect.new()
	portrait.texture = image
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(portrait)
	var cost := _card_label("")
	box.add_child(cost)
	button.set_meta("title", title)
	button.set_meta("cost", cost)
	button.set_meta("number", number)
	button.set_meta("value", str(snappedf(character["cout"], 0.1)).trim_suffix(".0"))
	button.resized.connect(_fit_card.bind(button))
	_fit_card(button)
	button.pressed.connect(_select.bind(character_name))
	return button


# Carte étroite : sans le numéro de touche. Peu de hauteur : sans le nom.
func _fit_card(button: Button) -> void:
	button.custom_minimum_size = Vector2(0, 62 if _compact else 92)
	button.get_meta("title").visible = not _compact
	var text := "Coût %s" % button.get_meta("value")
	if button.size.x >= 68:
		text = "%d - %s" % [button.get_meta("number"), text]
	button.get_meta("cost").text = text


func _card_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", _text_color)
	label.add_theme_font_size_override("font_size", maxi(_text_size - 4, 10))
	return label


func _identity_label() -> Label:
	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_style_label(label)
	return label


# PC : P montre ou masque la portée, 1 à 6 choisissent un personnage.
func _unhandled_key_input(event: InputEvent) -> void:
	if not (visible and _playing and event.pressed and not event.echo):
		return
	if event.keycode == KEY_P:
		_range_button.button_pressed = not _range_button.button_pressed
	elif event.keycode >= KEY_1 and event.keycode <= KEY_6:
		var index: int = event.keycode - KEY_1
		if index < _buttons.size():
			var character_name: String = _buttons.keys()[index]
			_buttons[character_name].button_pressed = not _buttons[character_name].button_pressed
			_select(character_name)


func add_snapshot(tick: int, snapshot: Dictionary) -> void:
	_board.add_snapshot(tick, snapshot)
	_since_snapshot = 0.0
	if _waiting:
		_waiting = false
		show_message("")
	_energy = snapshot["energie"]
	_energy_bar.max_value = snapshot["energie_max"]
	_energy_bar.value = _energy
	_energy_label.text = "Énergie : %d / %d" % [int(_energy), int(snapshot["energie_max"])]
	if spectator:
		_energy_label.text = "%s : %d / %d" % [_names[0], int(_energy), int(snapshot["energie_max"])]
		_top_energy_bar.max_value = snapshot["energie_max_adverse"]
		_top_energy_bar.value = snapshot["energie_adverse"]
		_top_energy_label.text = "%s : %d / %d" % [_names[1],
				int(snapshot["energie_adverse"]), int(snapshot["energie_max_adverse"])]
	for character_name in _buttons:
		var affordable: bool = _energy >= _costs[character_name]
		_buttons[character_name].modulate = Color.WHITE if affordable else Color(1, 1, 1, 0.45)


# Le serveur suspend la partie quand un joueur décroche : plus aucun snapshot.
func _process(delta: float) -> void:
	_update_reactions(delta)
	if not (visible and _playing):
		return
	_since_snapshot += delta
	if _since_snapshot > 1.5 and not _waiting:
		_waiting = true
		show_message("Partie suspendue, en attente du serveur ou d'un joueur…" if spectator
				else "Partie suspendue, en attente du serveur ou de l'adversaire…")


func camp() -> String:
	return _board.camp


func disallow_replay() -> void:
	_replay.disabled = true


# Bouton « retour » d'Android.
func go_back() -> void:
	if _playing and not spectator:
		_confirm.popup_centered()
	else:
		leave_requested.emit()


# outcome : "victoire", "defaite", "egalite", ou vide si le résultat n'est pas connu.
func finish(title: String, can_replay := true, outcome := "") -> void:
	_playing = false
	_music.stop()
	_end_title.remove_theme_color_override("font_color")
	if outcome != "":
		_end_title.add_theme_color_override("font_color",
				ThemeStore.color("game.resultats." + outcome, Color.WHITE))
	if outcome in ["victoire", "defaite"]:
		_jingle.stream = ThemeStore.sound(outcome)
		if _jingle.stream != null:
			_jingle.play()
	ThemeStore.apply_title(_end_title)
	_board.show_zone = false
	_confirm.hide()
	_end_title.text = title
	_replay.disabled = not can_replay
	_end_panel.show()


func allow_replay() -> void:
	_replay.disabled = false


func show_message(text: String) -> void:
	_message.add_theme_color_override("font_color", _text_color)
	_message.text = text


# Le serveur a accepté la pose ; le personnage n'apparaît qu'avec le snapshot suivant.
func show_accepted() -> void:
	show_message("Placé.")
	_message.add_theme_color_override("font_color",
			ThemeStore.color("game.resultats.victoire", Color8(100, 235, 130)))


func show_refusal(reason: String) -> void:
	show_message(REASONS.get(reason, reason))
	_message.add_theme_color_override("font_color",
			ThemeStore.color("game.resultats.defaite", Color8(255, 115, 115)))


func _style_label(label: Label) -> void:
	label.add_theme_color_override("font_color", _text_color)
	label.add_theme_font_size_override("font_size", _text_size)


func _play_music() -> void:
	var stream := ThemeStore.sound("musique_jeu")
	if stream == null:
		return
	if stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
		stream.loop = true
	_music.stream = stream
	_music.play()


func _select(character_name: String) -> void:
	_selected = character_name if _buttons[character_name].button_pressed else ""
	for other in _buttons:
		_buttons[other].set_pressed_no_signal(other == _selected)
	_board.show_zone = _selected != ""
	_traits.text = "" if _selected == "" else "%s : fort contre %s, faible contre %s" % [
			_selected, _catalog[_selected]["fort_contre"], _catalog[_selected]["faible_contre"]]


func _on_terrain_clicked(position_terrain: Vector2) -> void:
	if spectator or not _playing:
		return
	if _selected == "":
		show_message("Choisissez d'abord un personnage")
	elif not _board.in_deployment_zone(position_terrain):
		show_refusal("position_invalide")
	else:
		show_message("")
		deploy_requested.emit(_selected, position_terrain)
