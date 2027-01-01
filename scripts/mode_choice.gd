extends Control
# Choix après la connexion : solo ou duel. Le parent parle au serveur.

signal solo_requested()
signal duel_requested()
signal disconnect_requested()
signal theme_selected(theme_id: String)
signal theme_retry_requested()

const ThemeStore := preload("res://scripts/theme_store.gd")

var difficulty: OptionButton
var themes: OptionButton # thème de ce serveur de jeu
var title: Label
var theme_message: Label
var retry: Button
var _busy := false
var _theme_pending := false # pas de partie tant que le thème choisi n'est pas prêt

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

	column.add_child(_label("Thème", 20))
	themes = OptionButton.new()
	themes.custom_minimum_size = Vector2(0, 52)
	themes.alignment = HORIZONTAL_ALIGNMENT_CENTER
	themes.item_selected.connect(func(index: int): theme_selected.emit(themes.get_item_metadata(index)))
	column.add_child(themes)
	theme_message = _label("", 16)
	theme_message.hide()
	column.add_child(theme_message)
	retry = _button("Réessayer")
	retry.hide()
	retry.pressed.connect(func(): theme_retry_requested.emit())
	column.add_child(retry)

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


# Liste proposée : [[identifiant, nom], …], classique compris.
func show_themes(entries: Array, selected: String) -> void:
	themes.clear()
	for entry in entries:
		themes.add_item(entry[1])
		themes.set_item_metadata(themes.item_count - 1, entry[0])
		if entry[0] == selected:
			themes.select(themes.item_count - 1)


func set_theme_state(pending: bool, message := "", can_retry := false) -> void:
	_theme_pending = pending
	theme_message.text = message
	theme_message.visible = message != ""
	retry.visible = can_retry
	_update_buttons()


func _update_buttons() -> void:
	_solo.disabled = _busy or _theme_pending
	_duel.disabled = _busy or _theme_pending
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
