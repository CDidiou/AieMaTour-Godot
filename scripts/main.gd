
extends Control

const Lobby := preload("res://scripts/lobby.gd")

func _ready() -> void:
	print("AieMaTour V4 - Menu principal chargé")

func _on_bouton_quitter_pressed() -> void:
	get_tree().quit()


func _on_bouton_jouer_pressed() -> void:
	_open_lobby("solo")


func _on_bouton_duel_pressed() -> void:
	_open_lobby("duel")


func _open_lobby(mode: String) -> void:
	Lobby.mode = mode
	get_tree().change_scene_to_file("res://scenes/lobby/Lobby.tscn")
