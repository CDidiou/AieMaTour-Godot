extends Control
# Réglages : thème et difficulté du solo, enregistrés dans les préférences.

signal closed()

const ThemeStore := preload("res://scripts/theme_store.gd")
const Lobby := preload("res://scripts/lobby.gd")

var _title: Label
var _themes: OptionButton
var _difficulty: OptionButton
var _message: Label
var _names := PackedStringArray()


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

	_title = _label("Réglages", 36)
	column.add_child(_title)

	column.add_child(_label("Thème", 20))
	_themes = _option()
	_names = ThemeStore.available()
	for theme_name in _names:
		_themes.add_item(ThemeStore.label(theme_name))
	_themes.select(maxi(_names.find(ThemeStore.current_name()), 0))
	_themes.disabled = _names.size() <= 1
	column.add_child(_themes)
	if _themes.disabled:
		column.add_child(_label("Un seul thème est installé.", 16))

	column.add_child(_label("Difficulté du solo", 20))
	_difficulty = _option()
	for text in Lobby.DIFFICULTY_LABELS:
		_difficulty.add_item(text)
	var prefs := ConfigFile.new()
	prefs.load(ThemeStore.PREFS_PATH)
	_difficulty.select(clampi(prefs.get_value("connexion", "difficulte", 2), 0, Lobby.DIFFICULTIES.size() - 1))
	column.add_child(_difficulty)

	_message = _label("", 18)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_message)

	var save := _button("Enregistrer")
	save.pressed.connect(_save)
	column.add_child(save)
	var back := _button("Retour")
	back.pressed.connect(func(): closed.emit())
	column.add_child(back)
	ThemeStore.apply_title(_title)


func _save() -> void:
	var theme_name := _names[_themes.selected] if _themes.selected >= 0 else ThemeStore.current_name()
	var error := ThemeStore.select(theme_name)
	if error != "":
		_message.text = "Thème refusé : " + error
		return
	var prefs := ConfigFile.new()
	prefs.load(ThemeStore.PREFS_PATH)
	prefs.set_value("affichage", "theme", theme_name)
	prefs.set_value("connexion", "difficulte", _difficulty.selected)
	if prefs.save(ThemeStore.PREFS_PATH) != OK:
		_message.text = "Enregistrement impossible"
		return
	ThemeStore.load_error = ""
	ThemeStore.apply(get_window())
	ThemeStore.apply_title(_title)
	_message.text = "Préférences enregistrées"


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _option() -> OptionButton:
	var option := OptionButton.new()
	option.custom_minimum_size = Vector2(0, 52)
	option.alignment = HORIZONTAL_ALIGNMENT_CENTER
	return option


func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 60)
	button.add_theme_font_size_override("font_size", 24)
	return button
