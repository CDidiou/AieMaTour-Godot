
extends Control

const Lobby := preload("res://scripts/lobby.gd")
const Settings := preload("res://scripts/settings.gd")
const ThemeStore := preload("res://scripts/theme_store.gd")

@onready var settings_button: Button = $MenuPrincipal/CentreBoutons/ListeBoutons/BoutonReglages

var _settings: Control

func _ready() -> void:
	print("AieMaTour V4 - Menu principal chargé")
	settings_button.disabled = false
	settings_button.pressed.connect(_open_settings)
	_apply_theme()


func _apply_theme() -> void:
	ThemeStore.apply(get_window())
	ThemeStore.apply_title($MenuPrincipal/Titre)


func _open_settings() -> void:
	_settings = Settings.new()
	_settings.closed.connect(_close_settings)
	add_child(_settings)
	# Le bouton « retour » d'Android ferme les réglages, pas l'application.
	get_tree().quit_on_go_back = false


func _close_settings() -> void:
	if _settings == null:
		return
	_settings.queue_free()
	_settings = null
	get_tree().quit_on_go_back = true
	_apply_theme()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_close_settings()

func _on_bouton_quitter_pressed() -> void:
	get_tree().quit()


func _on_bouton_jouer_pressed() -> void:
	_open_lobby("solo")


func _on_bouton_duel_pressed() -> void:
	_open_lobby("duel")


func _open_lobby(mode: String) -> void:
	Lobby.mode = mode
	get_tree().change_scene_to_file("res://scenes/lobby/Lobby.tscn")
