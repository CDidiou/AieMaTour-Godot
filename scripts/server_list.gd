extends VBoxContainer
# Serveurs trouvés sur le réseau local, sous le formulaire de connexion.
# Toucher une ligne remplit l'adresse et le port ; la saisie reste possible.

signal server_chosen(server: Dictionary)
signal single_server_found(server: Dictionary) # un seul serveur à la fin d'une recherche

const Discovery := preload("res://scripts/network/discovery.gd")
const ApiClient := preload("res://scripts/network/api_client.gd")

var discovery: Discovery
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
	discovery = Discovery.new()
	add_child(discovery)
	_refresh.pressed.connect(search)
	discovery.updated.connect(_show)
	discovery.finished.connect(_on_finished)


func search() -> void:
	_show([])
	_title.text = "Recherche d'un serveur…"
	_refresh.disabled = true
	discovery.search()


func stop() -> void:
	discovery.stop()
	_refresh.disabled = false


func _show(servers: Array) -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	servers.sort_custom(func(a, b): return a["nom"] + a["adresse"] < b["nom"] + b["adresse"])
	for server in servers:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 52)
		button.clip_text = true
		button.text = "%s — %s:%d" % [server["nom"], server["adresse"], server["port"]]
		if server["version"] != ApiClient.PROTOCOL_VERSION:
			button.text = "%s — version incompatible" % server["nom"]
			button.disabled = true
		button.pressed.connect(func(): server_chosen.emit(server))
		_list.add_child(button)


func _on_finished(servers: Array) -> void:
	_show(servers)
	_refresh.disabled = false
	if servers.is_empty():
		_title.text = "Aucun serveur trouvé : saisissez son adresse"
		return
	_title.text = "Serveurs sur le réseau local"
	if servers.size() == 1 and servers[0]["version"] == ApiClient.PROTOCOL_VERSION:
		single_server_found.emit(servers[0])
