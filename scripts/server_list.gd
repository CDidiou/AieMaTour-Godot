extends VBoxContainer
# Serveurs de jeu proposés par le serveur de joueurs, sous le formulaire.
# Toucher une ligne choisit le serveur ; « Actualiser » redemande la liste.

signal refresh_requested()

var selected_id := "" # instance choisie ; mémorisée d'une fois à l'autre
var _servers: Array = []
var _title: Label
var _list: VBoxContainer
var _refresh: Button


func _init() -> void:
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	custom_minimum_size = Vector2(320, 0)
	add_theme_constant_override("separation", 8)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 112) # deux lignes, puis défilement
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	_refresh = Button.new()
	_refresh.text = "Actualiser"
	_refresh.custom_minimum_size = Vector2(0, 48)
	add_child(_refresh)
	_refresh.pressed.connect(func(): refresh_requested.emit())


# Vide la liste (nouvelle demande, ou autre serveur de joueurs saisi).
func clear(title := "") -> void:
	_servers = []
	_fill()
	_title.text = title


func show_servers(servers: Array) -> void:
	_servers = servers
	# Un seul serveur : rien à choisir.
	if servers.size() == 1:
		selected_id = servers[0]["instance_id"]
	_fill()
	_title.text = "Serveurs de jeu" if not servers.is_empty() else "Aucun serveur de jeu disponible"


# Le serveur choisi s'il est dans la liste, sinon un dictionnaire vide.
func selected() -> Dictionary:
	for server in _servers:
		if server["instance_id"] == selected_id:
			return server
	return {}


func _fill() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	var group := ButtonGroup.new()
	for server in _servers:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 52)
		button.clip_text = true
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = server["instance_id"] == selected_id
		button.text = server["nom"]
		if server.get("code_invite_requis", false):
			button.text += " — code demandé par Internet"
		button.pressed.connect(func(): selected_id = server["instance_id"])
		_list.add_child(button)
