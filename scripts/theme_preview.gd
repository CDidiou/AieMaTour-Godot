extends Control
# Aperçu du thème appliqué : les six personnages sur une bande du terrain.

const Assets := preload("res://scripts/game/assets.gd")
const Board := preload("res://scripts/game/board.gd")
const ThemeStore := preload("res://scripts/theme_store.gd")
const SIZE := Vector2(300, 72) # fixe : étiré, il ne montrerait plus que la rivière


func _init() -> void:
	custom_minimum_size = SIZE
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	clip_contents = true
	resized.connect(queue_redraw)


func _draw() -> void:
	var terrain := Assets.terrain()
	if terrain != null: # la bande du milieu, sans la déformer
		var source := terrain.get_size()
		var band := minf(source.y, source.x * size.y / maxf(size.x, 1.0))
		draw_texture_rect_region(terrain, Rect2(Vector2.ZERO, size),
				Rect2(0, (source.y - band) / 2.0, source.x, band))
	else:
		draw_rect(Rect2(Vector2.ZERO, size), ThemeStore.color("game.terrain.terrain", Color8(90, 160, 80)))
	var characters := Assets.characters()
	var names: Array = Assets.table().get("personnages", {}).keys()
	var step := size.x / maxi(names.size(), 1)
	var side := minf(step, size.y) - 4.0
	for index in names.size():
		var center := Vector2(step * (index + 0.5), size.y / 2.0)
		if characters.has(names[index]):
			draw_texture_rect(characters[names[index]],
					Rect2(center - Vector2(side, side) / 2.0, Vector2(side, side)), false)
		else:
			draw_circle(center, side / 3.0, Board.COLORS.get(names[index], Color.GRAY))
