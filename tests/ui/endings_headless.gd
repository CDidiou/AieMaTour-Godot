extends SceneTree
# Teste le branchement réel Lobby -> GameView pour les trois fins de partie.

const LobbyScene := preload("res://scenes/lobby/Lobby.tscn")

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var lobby = LobbyScene.instantiate()
	root.add_child(lobby)
	await process_frame

	lobby._partie_id = "test-victory"
	lobby.api_client.expect_traffic = true
	lobby._on_finished({"egalite": false, "vainqueur": "A", "raison": "tours_detruites"})
	assert(lobby.game._end_title.text == "VICTOIRE !", "Titre victoire incorrect")
	assert(lobby._partie_id == "", "partie_id non vidé après victoire")
	assert(not lobby.api_client.expect_traffic, "Le suivi réseau doit s'arrêter après victoire")

	lobby._partie_id = "test-defeat"
	lobby._on_finished({"egalite": false, "vainqueur": "B", "raison": "tours_detruites"})
	assert(lobby.game._end_title.text == "DÉFAITE", "Titre défaite incorrect")
	assert(lobby._partie_id == "", "partie_id non vidé après défaite")

	lobby._partie_id = "test-draw"
	lobby._on_finished({"egalite": true, "vainqueur": null, "raison": "tours_detruites"})
	assert(lobby.game._end_title.text == "ÉGALITÉ", "Titre égalité incorrect")
	assert(lobby._partie_id == "", "partie_id non vidé après égalité")
	assert(not lobby.api_client.expect_traffic, "Le suivi réseau doit s'arrêter après égalité")

	print("[ui-endings] SUCCÈS : victoire, défaite, égalité et nettoyage de partie_id")
	quit(0)
