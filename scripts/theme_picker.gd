extends VBoxContainer
# Choix du thème d'un serveur de jeu, avec son aperçu : sur l'écran Solo / Duel et
# dans le salon. Le parent télécharge et applique.

signal theme_selected(theme_id: String)
signal retry_requested()
signal state_changed()

const ThemePreview := preload("res://scripts/theme_preview.gd")

var themes: OptionButton
var message: Label
var retry: Button
var preview: ThemePreview
var pending := false # le thème choisi n'est pas prêt : pas de partie
var locked := false: # le joueur s'est déclaré prêt
	set(value):
		locked = value
		themes.disabled = value


func _init() -> void:
	add_theme_constant_override("separation", 12)
	var title := _label("Thème", 20)
	add_child(title)
	themes = OptionButton.new()
	themes.custom_minimum_size = Vector2(0, 52)
	themes.alignment = HORIZONTAL_ALIGNMENT_CENTER
	themes.item_selected.connect(func(index: int): theme_selected.emit(themes.get_item_metadata(index)))
	add_child(themes)
	preview = ThemePreview.new()
	add_child(preview)
	message = _label("", 16)
	message.hide()
	add_child(message)
	retry = Button.new()
	retry.text = "Réessayer"
	retry.custom_minimum_size = Vector2(0, 60)
	retry.add_theme_font_size_override("font_size", 24)
	retry.hide()
	retry.pressed.connect(func(): retry_requested.emit())
	add_child(retry)


# Liste proposée : [[identifiant, nom], …], classique compris.
func show_themes(entries: Array, selected: String) -> void:
	themes.clear()
	for entry in entries:
		themes.add_item(entry[1])
		themes.set_item_metadata(themes.item_count - 1, entry[0])
	select(selected)


func select(theme_id: String) -> void:
	for index in themes.item_count:
		if themes.get_item_metadata(index) == theme_id:
			themes.select(index)


# Pendant un chargement ou après un échec, l'aperçu montrerait un autre thème.
func set_state(is_pending: bool, text := "", can_retry := false) -> void:
	pending = is_pending
	message.text = text
	message.visible = text != ""
	retry.visible = can_retry
	preview.visible = not is_pending
	preview.queue_redraw()
	state_changed.emit()


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	return label
