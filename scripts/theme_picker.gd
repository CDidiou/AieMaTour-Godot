extends VBoxContainer
# Choix du thème d'un serveur de jeu, avec son aperçu : sur l'écran Solo / Duel et
# dans le salon. Le parent télécharge et applique.

signal theme_selected(theme_id: String)
signal retry_requested()
signal fun_toggled(enabled: bool)
signal state_changed()

const ThemePreview := preload("res://scripts/theme_preview.gd")

var themes: OptionButton
var message: Label
var retry: Button
var preview: ThemePreview
var fun: CheckBox # Mode amusant, grisé si le serveur de jeu ne le propose pas
var fun_message: Label
var pending := false # le thème ou les portraits ne sont pas prêts : pas de partie
var locked := false: # le joueur s'est déclaré prêt
	set(value):
		locked = value
		_enable() # sans signal : le salon verrouille en réponse à « state_changed »

var _theme_pending := false
var _fun_pending := false
var _fun_available := false


func _init() -> void:
	add_theme_constant_override("separation", 12)
	var title := _label("Thème", 20)
	add_child(title)
	themes = OptionButton.new()
	themes.custom_minimum_size = Vector2(0, 52)
	themes.alignment = HORIZONTAL_ALIGNMENT_CENTER
	themes.item_selected.connect(func(index: int): theme_selected.emit(themes.get_item_metadata(index)))
	add_child(themes)
	fun = CheckBox.new()
	fun.text = "Mode amusant"
	fun.disabled = true
	fun.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	fun.custom_minimum_size = Vector2(0, 48)
	fun.add_theme_font_size_override("font_size", 22)
	fun.toggled.connect(func(enabled: bool): fun_toggled.emit(enabled))
	add_child(fun)
	fun_message = _label("", 16)
	fun_message.hide()
	add_child(fun_message)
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
	_theme_pending = is_pending
	message.text = text
	message.visible = text != ""
	retry.visible = can_retry
	_update()


func set_fun(available: bool, checked: bool, is_pending := false, text := "") -> void:
	_fun_available = available
	_fun_pending = is_pending
	fun.set_pressed_no_signal(checked)
	fun_message.text = text
	fun_message.visible = text != ""
	_update()


func _update() -> void:
	pending = _theme_pending or _fun_pending
	_enable()
	preview.visible = not pending
	preview.queue_redraw()
	state_changed.emit()


func _enable() -> void:
	themes.disabled = locked
	fun.disabled = locked or not _fun_available


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	return label
