extends Control
# Catalogue des six personnages : portrait, statistiques, forces et faiblesses.
# Données de contracts/catalogue.json ; portraits du thème courant.

signal closed()

const ThemeStore := preload("res://scripts/theme_store.gd")
const Assets := preload("res://scripts/game/assets.gd")
const CATALOG_PATH := "res://contracts/catalogue.json"
const STATS := [["PV", "pv"], ["ATK", "attaque"], ["VIT", "vitesse"], ["POR", "portee"], ["NRJ", "cout"]]
const BACKGROUND := Color8(28, 30, 42)
const PANEL := Color8(44, 47, 66)
const BORDER := Color8(70, 140, 230)
const DIM := Color8(150, 154, 175)
const STRONG := Color8(70, 180, 110)
const WEAK := Color8(210, 70, 70)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var background := ColorRect.new()
	background.color = BACKGROUND
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	column.add_theme_constant_override("separation", 12)
	add_child(column)

	var title := _label("Les personnages", 32)
	column.add_child(title)
	ThemeStore.apply_title(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(grid)

	# Deux colonnes sur un écran étroit.
	var fit := func(): grid.columns = 3 if size.x >= 460 else 2
	resized.connect(fit)
	fit.call()

	var data = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if data is Array:
		var images := Assets.characters()
		for character in data:
			grid.add_child(_card(character, images.get(character["nom"])))
	else:
		column.add_child(_label("Catalogue introuvable : " + CATALOG_PATH, 16))

	var close := Button.new()
	close.text = "Fermer"
	close.custom_minimum_size = Vector2(0, 56)
	close.add_theme_font_size_override("font_size", 24)
	close.pressed.connect(func(): closed.emit())
	column.add_child(close)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.pressed and event.keycode == KEY_ESCAPE:
		closed.emit()


func _card(character: Dictionary, image: Texture2D) -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_PASS # laisse défiler au doigt
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.border_color = BORDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_child(box)

	if image != null:
		var portrait := TextureRect.new()
		portrait.texture = image
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.custom_minimum_size = Vector2(0, 76)
		box.add_child(portrait)
	else:
		var swatch := ColorRect.new() # image absente : couleur du personnage
		var rgb: Array = character["couleur"]
		swatch.color = Color8(int(rgb[0]), int(rgb[1]), int(rgb[2]))
		swatch.custom_minimum_size = Vector2(60, 60)
		swatch.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(swatch)

	box.add_child(_label(str(character["nom"]).to_upper(), 18))
	for stat in STATS:
		var row := HBoxContainer.new()
		var key := _label(stat[0], 15, DIM)
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(key)
		row.add_child(_label(str(int(character[stat[1]])), 15))
		box.add_child(row)
	box.add_child(_label("Fort : " + character["fort_contre"], 14, STRONG))
	box.add_child(_label("Faible : " + character["faible_contre"], 14, WEAK))
	return panel


func _label(text: String, font_size: int, color := Color.WHITE) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
