extends Control
# Choix après la connexion : solo ou duel. Le parent parle au serveur.

signal solo_requested()
signal duel_requested()
signal disconnect_requested()

const ThemeStore := preload("res://scripts/theme_store.gd")
const ThemePicker := preload("res://scripts/theme_picker.gd")

var difficulty: OptionButton
var picker: ThemePicker # thème de ce serveur de jeu
var title: Label
var _busy := false

var _message: Label
var _statistics: Label
var _solo: Button
var _duel: Button
var _versions: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var background := ColorRect.new()
	background.color = Color(0.09, 0.141, 0.227)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var scroll := ScrollContainer.new() # écran bas : la page défile
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(300, 0)
	column.add_theme_constant_override("separation", 16)
	center.add_child(column)

	title = _label("Jouer", 36)
	ThemeStore.apply_title(title)
	column.add_child(title)
	_message = _label("", 20)
	column.add_child(_message)
	_statistics = _label("", 18)
	_statistics.hide()
	column.add_child(_statistics)

	picker = ThemePicker.new()
	picker.state_changed.connect(_update_buttons)
	column.add_child(picker)

	column.add_child(_label("Difficulté du solo", 20))
	difficulty = OptionButton.new()
	difficulty.custom_minimum_size = Vector2(0, 52)
	difficulty.alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(difficulty)

	_solo = _button("Solo")
	_solo.pressed.connect(func(): solo_requested.emit())
	column.add_child(_solo)
	_duel = _button("Duel")
	_duel.pressed.connect(func(): duel_requested.emit())
	column.add_child(_duel)
	var leave := _button("Retour au menu")
	leave.pressed.connect(func(): disconnect_requested.emit())
	column.add_child(leave)
	_versions = _label("", 16)
	column.add_child(_versions)


func show_message(text: String) -> void:
	_message.text = text


# Vide pour un invité : la ligne disparaît.
func show_statistics(text: String) -> void:
	_statistics.text = text
	_statistics.visible = text != ""


func show_versions(client: String, server: String) -> void:
	_versions.text = "Client %s\nServeur %s" % [client, server]


# Pendant une demande au serveur ou une coupure, aucun nouveau choix.
func set_busy(busy: bool) -> void:
	_busy = busy
	_update_buttons()


func _update_buttons() -> void:
	_solo.disabled = _busy or picker.pending # pas de partie sans le thème choisi
	_duel.disabled = _busy or picker.pending
	difficulty.disabled = _busy


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 60)
	button.add_theme_font_size_override("font_size", 24)
	return button
