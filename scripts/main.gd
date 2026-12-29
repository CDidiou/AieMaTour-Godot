
extends Control

const ApiClient := preload("res://scripts/network/api_client.gd")
const Settings := preload("res://scripts/settings.gd")
const Catalog := preload("res://scripts/catalog.gd")
const ThemeStore := preload("res://scripts/theme_store.gd")

@onready var settings_button: Button = $MenuPrincipal/CentreBoutons/ListeBoutons/BoutonReglages

@onready var cards_button: Button = $MenuPrincipal/CentreBoutons/ListeBoutons/BoutonCartes

var _page: Control # réglages ou catalogue, par-dessus le menu

func _ready() -> void:
	print("AieMaTour V4 - Menu principal chargé")
	settings_button.disabled = false
	settings_button.pressed.connect(func(): _open_page(Settings.new()))
	cards_button.disabled = false
	cards_button.pressed.connect(func(): _open_page(Catalog.new()))
	_apply_theme()
	_show_theme_error()
	_show_version()


func _show_version() -> void:
	var label := Label.new()
	label.name = "Version"
	label.text = "Version " + ApiClient.client_version().trim_prefix("godot-")
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	$MenuPrincipal.add_child(label)


# Sans ce message, un thème refusé ne se voit qu'aux dessins de repli.
func _show_theme_error() -> void:
	if ThemeStore.load_error == "":
		return
	var label := Label.new()
	label.text = ThemeStore.load_error
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(300, 0)
	label.add_theme_color_override("font_color", Color8(255, 115, 115))
	$MenuPrincipal.add_child(label)


func _apply_theme() -> void:
	ThemeStore.apply(get_window())
	ThemeStore.apply_title($MenuPrincipal/Titre)


func _open_page(page: Control) -> void:
	_page = page
	_page.closed.connect(_close_page)
	add_child(_page)
	# Le bouton « retour » d'Android ferme la page, pas l'application.
	get_tree().quit_on_go_back = false


func _close_page() -> void:
	if _page == null:
		return
	_page.queue_free()
	_page = null
	get_tree().quit_on_go_back = true
	_apply_theme()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_close_page()

func _on_bouton_quitter_pressed() -> void:
	get_tree().quit()


func _on_bouton_jouer_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/lobby/Lobby.tscn")
