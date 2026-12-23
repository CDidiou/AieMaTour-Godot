extends SceneTree
# Vérification headless de la présentation des fins de partie dans GameView.

const GameView := preload("res://scripts/game/game_view.gd")

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := GameView.new()
	root.add_child(game)
	await process_frame
	game.finish("VICTOIRE !", false)
	assert(not game._playing, "Le jeu doit être arrêté après une victoire")
	assert(game._end_title.text == "VICTOIRE !", "Titre victoire incorrect")
	assert(game._replay.disabled, "Le rejeu doit attendre le retour au salon")
	game.allow_replay()
	assert(not game._replay.disabled, "Le rejeu doit être réactivé après retour salon")
	game.finish("DÉFAITE", false)
	assert(game._end_title.text == "DÉFAITE", "Titre défaite incorrect")
	game.finish("ÉGALITÉ", false)
	assert(game._end_title.text == "ÉGALITÉ", "Titre égalité incorrect")
	print("[ui-endings] SUCCÈS : victoire, défaite, égalité et activation du rejeu")
	quit(0)
