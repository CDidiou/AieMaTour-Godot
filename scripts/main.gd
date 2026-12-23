
extends Control

func _ready() -> void:
	print("AieMaTour V4 - Menu principal chargé")

func _on_bouton_quitter_pressed() -> void:
	get_tree().quit()


func _on_bouton_jouer_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/lobby/Lobby.tscn")
