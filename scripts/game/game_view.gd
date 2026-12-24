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

var _reaction_row: HBoxContainer
var _reaction_buttons: Array[Button] = []
var _reaction_images := {}
var _reaction_left := 0.0

var _text_color: Color
var _text_size := 16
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

	_layout = BoxContainer.new()
	_layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	add_child(_layout)

	_board = Board.new()
	_board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_board.terrain_clicked.connect(_on_terrain_clicked)
	_layout.add_child(_board)

	var panel := VBoxContainer.new()
	panel.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.custom_minimum_size = Vector2(320, 0)
	_layout.add_child(panel)

	_message = Label.new()
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.custom_minimum_size = Vector2(0, 48)
	_style_label(_message)
	panel.add_child(_message)

	_energy_label = Label.new()
	_style_label(_energy_label)
	panel.add_child(_energy_label)
	_energy_bar = ProgressBar.new()
	_energy_bar.show_percentage = false
	_energy_bar.custom_minimum_size = Vector2(0, 14)
	_energy_bar.step = 0.01
	var fill := StyleBoxFlat.new()
	fill.bg_color = ThemeStore.color("game.hud.energie", Color8(200, 70, 210))
	fill.set_corner_radius_all(4)
	_energy_bar.add_theme_stylebox_override("fill", fill)
	panel.add_child(_energy_bar)

	_cards = GridContainer.new()
	_cards.columns = 3
	panel.add_child(_cards)

	_reaction_images = Assets.reactions()
	_reaction_row = HBoxContainer.new()
	panel.add_child(_reaction_row)
	for emoji in _reaction_images:
		var reaction := Button.new()
		reaction.custom_minimum_size = Vector2(0, 52)
		reaction.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if _reaction_images[emoji] != null:
			reaction.icon = _reaction_images[emoji]
			reaction.expand_icon = true
			reaction.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		else:
			reaction.text = FALLBACKS.get(emoji, emoji)
		reaction.pressed.connect(_send_reaction.bind(emoji))
		_reaction_row.add_child(reaction)
		_reaction_buttons.append(reaction)

	var quit := Button.new()
	quit.text = "Abandonner"
	quit.custom_minimum_size = Vector2(0, 44)
	quit.pressed.connect(func(): _confirm.popup_centered())
	panel.add_child(quit)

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

	var menu := Button.new()
	menu.text = "Menu"
	menu.custom_minimum_size = Vector2(280, 60)
	menu.pressed.connect(func(): leave_requested.emit())
	column.add_child(menu)


# Panneau sous le terrain en portrait, à droite en paysage.
func _adapt() -> void:
	_layout.vertical = size.y >= size.x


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
	_reaction_row.visible = reactions_enabled
	show_message("Choisissez un personnage, puis touchez votre moitié")
	_play_music()
	_end_panel.hide()
	_confirm.hide()

	for child in _cards.get_children():
		child.queue_free()
	_buttons.clear()
	_costs.clear()

	var images := Assets.characters()
	for character in debut_partie["catalogue"]:
		var character_name: String = character["nom"]
		var button := Button.new()
		button.toggle_mode = true
		button.text = "%s\n%s" % [character_name, str(snappedf(character["cout"], 0.1)).trim_suffix(".0")]
		button.custom_minimum_size = Vector2(0, 56)
		if images.has(character_name):
			button.icon = images[character_name]
			button.expand_icon = true
			button.add_theme_constant_override("icon_max_width", 40)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", _text_size)
		var chosen := StyleBoxFlat.new()
		chosen.bg_color = Color(1, 1, 1, 0.12)
		chosen.set_border_width_all(4)
		chosen.border_color = ThemeStore.color("game.selection", Color8(255, 230, 0))
		chosen.set_corner_radius_all(6)
		chosen.set_content_margin_all(4)
		button.add_theme_stylebox_override("pressed", chosen)
		button.add_theme_stylebox_override("hover_pressed", chosen)
		button.pressed.connect(_select.bind(character_name))
		_cards.add_child(button)
		_buttons[character_name] = button
		_costs[character_name] = character["cout"]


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
		show_message("Partie suspendue, en attente du serveur ou de l'adversaire…")


func camp() -> String:
	return _board.camp


func disallow_replay() -> void:
	_replay.disabled = true


# Bouton « retour » d'Android.
func go_back() -> void:
	if _playing:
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


func _on_terrain_clicked(position_terrain: Vector2) -> void:
	if not _playing:
		return
	if _selected == "":
		show_message("Choisissez d'abord un personnage")
	elif not _board.in_deployment_zone(position_terrain):
		show_refusal("position_invalide")
	else:
		show_message("")
		deploy_requested.emit(_selected, position_terrain)
