extends Control
# Salons du duel : liste, puis attente de l'adversaire. Le parent parle au serveur.

const ThemeStore := preload("res://scripts/theme_store.gd")
const ThemePicker := preload("res://scripts/theme_picker.gd")
const UNRANKED_TEXT := "Un invité joue : ce duel ne compte pas dans les statistiques."

signal create_requested()
signal join_requested(salon_id: String)
signal watch_requested(salon_id: String)
signal ready_requested()
signal leave_salon_requested()
signal back_requested()

var salon_id := "" # vide tant qu'on est sur la liste
var picker: ThemePicker # dans le salon d'un joueur : le thème peut encore changer
var _ready_sent := false # « Prêt » touché : le thème est figé pour la partie

var _title: Label
var _message: Label
var _content: VBoxContainer
var _main: Button
var _back: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var background := ColorRect.new()
	background.color = Color(0.09, 0.141, 0.227)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	column.add_theme_constant_override("separation", 16)
	add_child(column)

	_title = _label(36)
	ThemeStore.apply_title(_title)
	column.add_child(_title)
	_message = _label(20)
	column.add_child(_message)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	scroll.add_child(body)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 12)
	body.add_child(_content)
	picker = ThemePicker.new()
	picker.hide()
	picker.state_changed.connect(_update_ready)
	body.add_child(picker)

	_main = _button("")
	_main.pressed.connect(_on_main_pressed)
	column.add_child(_main)
	_back = _button("")
	_back.pressed.connect(go_back)
	column.add_child(_back)


func show_list(salons: Array) -> void:
	salon_id = ""
	picker.hide()
	picker.locked = false
	_ready_sent = false
	_title.text = "Salons"
	_main.text = "Créer un salon"
	_main.disabled = false
	_main.visible = true
	_back.text = "Retour"
	_clear()

	for salon in salons:
		if salon.get("mode") != "duel" or salon["participants"].is_empty():
			continue
		var entry: Button
		if salon["participants"].size() < 2:
			# Le code d'abord : c'est le pseudo qui est abrégé s'il est trop long.
			entry = _button("Rejoindre %s : %s" % [salon["salon_id"], salon["participants"][0]["pseudo"]])
			entry.pressed.connect(func(): join_requested.emit(salon["salon_id"]))
		else:
			entry = _button("Regarder %s - %s" % [salon["participants"][0]["pseudo"],
					salon["participants"][1]["pseudo"]])
			entry.pressed.connect(func(): watch_requested.emit(salon["salon_id"]))
		entry.clip_text = true
		entry.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_content.add_child(entry)

	if _content.get_child_count() == 0:
		var empty := _label(20)
		empty.text = "Aucun salon ouvert.\nCréez-en un, ou attendez celui de l'autre joueur."
		_content.add_child(empty)


func show_salon(salon: Dictionary, my_id: String) -> void:
	if salon_id != salon["salon_id"]:
		_message.text = ""
	salon_id = salon["salon_id"]
	_title.text = "Salon " + salon_id
	_back.text = "Quitter le salon"
	_main.text = "Prêt"
	_main.visible = true
	_clear()

	var me_ready := false
	for participant in salon["participants"]:
		var mine: bool = participant["joueur_id"] == my_id
		if mine:
			me_ready = participant["pret"]
		var line := _label(24)
		line.text = "%s%s : %s" % [participant["pseudo"], " (vous)" if mine else "",
				"prêt" if participant["pret"] else "pas prêt"]
		_content.add_child(line)

	var alone: bool = salon["participants"].size() < 2
	if alone:
		var waiting := _label(20)
		waiting.text = "En attente d'un second joueur…"
		_content.add_child(waiting)
	_add_ranking_notice(salon)
	_add_spectators(salon)
	_ready_sent = me_ready
	picker.show()
	_update_ready()


# « Prêt » attend le thème choisi ; une fois prêt, la partie peut commencer à tout
# moment : le thème ne change plus.
func _update_ready() -> void:
	picker.locked = _ready_sent
	if salon_id != "" and picker.visible:
		_main.disabled = _ready_sent or picker.pending


# Salon regardé, entre deux parties : rien à faire qu'attendre ou partir.
func show_watched(salon: Dictionary) -> void:
	salon_id = salon["salon_id"]
	_title.text = "Salon " + salon_id
	_back.text = "Quitter le salon"
	_main.visible = false
	picker.hide()
	_clear()

	for participant in salon["participants"]:
		var line := _label(24)
		line.text = "%s : %s" % [participant["pseudo"], "prêt" if participant["pret"] else "pas prêt"]
		_content.add_child(line)
	var waiting := _label(20)
	waiting.text = "Vous regardez : en attente de la partie…"
	_content.add_child(waiting)
	_add_ranking_notice(salon)
	_add_spectators(salon)


# Dit avant le début : un duel ne compte qu'entre deux comptes.
func _add_ranking_notice(salon: Dictionary) -> void:
	if salon.get("mode") != "duel" \
			or salon["participants"].all(func(p): return p.get("compte", false)):
		return
	var line := _label(18)
	line.text = UNRANKED_TEXT
	_content.add_child(line)


func _add_spectators(salon: Dictionary) -> void:
	var count := int(salon.get("spectateurs", 0))
	if count == 0:
		return
	var line := _label(20)
	line.text = "Spectateurs : %d" % count
	_content.add_child(line)


func show_message(text: String) -> void:
	_message.text = text


func go_back() -> void:
	_message.text = ""
	if salon_id == "":
		back_requested.emit()
	else:
		leave_salon_requested.emit()


func _on_main_pressed() -> void:
	_main.disabled = true
	_message.text = ""
	if salon_id == "":
		create_requested.emit()
	else:
		_ready_sent = true
		_update_ready()
		ready_requested.emit()


func _clear() -> void:
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()


func _label(font_size: int) -> Label:
	var label := Label.new()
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
