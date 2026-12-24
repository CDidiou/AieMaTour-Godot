extends Control
# Dessin du terrain et interpolation des snapshots. Aucune communication réseau.

signal terrain_clicked(position_terrain: Vector2)

const Assets := preload("res://scripts/game/assets.gd")
const CONTRACT_PATH := "res://contracts/constantes.json"
const DELAY_TICKS := 2.0
const MAX_DRIFT := 3.0
const MAX_GAP := 4
const EFFECT_TIME := 2.5
const EFFECT_SIZE := 40.0
const EFFECT_MARGIN := 36.0
const EFFECT_TRAVEL := 150.0
const EFFECT_SPACING := 64.0
const EFFECT_OPAQUE := 0.6 # part de la durée avant de s'estomper
const EFFECT_FALLBACKS := {"😂": "RIRE", "😡": "GRR"}
const COLORS := {
	"Golem": Color8(140, 140, 150),
	"Ninja": Color8(60, 60, 80),
	"Archer": Color8(60, 170, 90),
	"Dragon": Color8(240, 140, 40),
	"Pirate": Color8(150, 90, 50),
	"Mage": Color8(150, 80, 200),
}
const MINE := Color8(60, 130, 255)
const ENEMY := Color8(230, 70, 70)

var camp := "A"
var tower_range := 0.0
var show_zone := false

var _width := 432.0
var _height := 576.0
var _river_min := 280.0
var _river_max := 296.0
var _zones := {"A": [288.0, 576.0], "B": [0.0, 288.0]}
var _tick_rate := 20.0
var _snapshots: Array = [] # [tick, snapshot]
var _time := 0.0
var _characters := {}
var _tower: Texture2D
var _terrain: Texture2D
var _reactions := {}
var _effects: Array[Dictionary] = []
var _effect_count := 0


func _ready() -> void:
	# Un toucher arrive dans _gui_input sous forme de clic : un seul chemin pour les deux.
	Input.emulate_mouse_from_touch = true
	_characters = Assets.characters()
	_tower = Assets.tower()
	_terrain = Assets.terrain()
	_reactions = Assets.reactions()
	var data = JSON.parse_string(FileAccess.get_file_as_string(CONTRACT_PATH))
	if data is Dictionary:
		var terrain: Dictionary = data["terrain"]
		_width = terrain["largeur"]
		_height = terrain["hauteur"]
		_river_min = terrain["riviere"]["y_min"]
		_river_max = terrain["riviere"]["y_max"]
		for side in data["camps"]:
			_zones[side] = data["camps"][side]["zone_de_pose_y"]
		_tick_rate = data["simulation"]["frequence_hz"]


func clear() -> void:
	_snapshots.clear()
	_effects.clear()
	_time = 0.0
	queue_redraw()


func add_snapshot(tick: int, snapshot: Dictionary) -> void:
	if not _snapshots.is_empty():
		var last: int = _snapshots[-1][0]
		if tick < last or tick - last > MAX_GAP:
			_snapshots.clear()
		elif tick == last:
			_snapshots.pop_back()
	if _snapshots.is_empty():
		_time = tick
	_snapshots.append([tick, snapshot])
	if _snapshots.size() > 32:
		_snapshots.pop_front()


# Plusieurs effets peuvent coexister ; la colonne évite qu'ils se superposent.
func add_reaction(emoji: String, mine: bool) -> void:
	if not _reactions.has(emoji):
		return
	_effects.append({"emoji": emoji, "mine": mine, "age": 0.0, "column": _effect_count % 3})
	_effect_count += 1
	queue_redraw()


func _age_effects(delta: float) -> void:
	if _effects.is_empty():
		return
	for effect in _effects:
		effect["age"] += delta
	_effects = _effects.filter(func(effect): return effect["age"] < EFFECT_TIME)
	queue_redraw()


func _process(delta: float) -> void:
	_age_effects(delta)
	if _snapshots.is_empty():
		return
	var latest: float = _snapshots[-1][0]
	var drift := (latest - DELAY_TICKS) - _time
	if absf(drift) > MAX_DRIFT:
		_time = maxf(latest - DELAY_TICKS, float(_snapshots[0][0]))
	else:
		var speed := 1.0 + clampf(drift * 0.1, -0.1, 0.1)
		_time = minf(_time + delta * _tick_rate * speed, latest) # pas d'extrapolation
	queue_redraw()


# -- Repères ---------------------------------------------------------------

func _scale_factor() -> float:
	return minf(size.x / _width, size.y / _height)


func _origin() -> Vector2:
	return (size - Vector2(_width, _height) * _scale_factor()) / 2.0


# Rotation de 180° pour le camp B ; elle est sa propre réciproque.
func _turn(p: Vector2) -> Vector2:
	return Vector2(_width, _height) - p if camp == "B" else p


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = (event.position - _origin()) / _scale_factor()
		if Rect2(0, 0, _width, _height).has_point(p):
			terrain_clicked.emit(_turn(p))


func in_deployment_zone(p: Vector2) -> bool:
	return p.y > _zones[camp][0] and p.y < _zones[camp][1]


# -- Dessin ----------------------------------------------------------------

func _draw() -> void:
	var factor := _scale_factor()
	draw_set_transform(_origin(), 0.0, Vector2(factor, factor))
	if _terrain != null:
		if camp == "B":
			draw_set_transform(_origin() + Vector2(_width, _height) * factor, PI, Vector2(factor, factor))
		draw_texture_rect(_terrain, Rect2(0, 0, _width, _height), false)
		draw_set_transform(_origin(), 0.0, Vector2(factor, factor))
	else:
		draw_rect(Rect2(0, 0, _width, _height), Color8(90, 160, 80))
		draw_rect(Rect2(0, _river_min, _width, _river_max - _river_min), Color8(70, 150, 210))
	if show_zone:
		# Ma zone est toujours en bas de l'écran.
		draw_rect(Rect2(0, _height / 2, _width, _height / 2), Color(1, 1, 1, 0.12))

	if _snapshots.is_empty():
		return

	# Les deux snapshots qui encadrent l'instant affiché.
	var before: Array = _snapshots[0]
	var after: Array = _snapshots[0]
	for entry in _snapshots:
		after = entry
		if entry[0] >= _time:
			break
		before = entry
	var alpha := 1.0
	if after[0] > before[0]:
		alpha = clampf((_time - before[0]) / (after[0] - before[0]), 0.0, 1.0)
	var state: Dictionary = after[1]

	for tower in state.get("tours", []):
		var center := _turn(Vector2(tower["x"], tower["y"]))
		var radius: float = tower["rayon"]
		var color := _side_color(tower["camp"])
		if tower["vivant"]:
			_draw_range(center, Color(color, 0.08))
		else:
			color = Color8(80, 80, 80)
		if _tower != null:
			draw_arc(center, radius + 4, 0, TAU, 48, color, 3)
			_draw_image(_tower, center, radius * 2 + 8, Color.WHITE if tower["vivant"] else Color(0.4, 0.4, 0.4))
		else:
			draw_rect(Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2), color)
		if tower["vivant"]:
			_life_bar(center + Vector2(0, radius + 5), radius * 2, tower, color)

	var previous := {}
	for soldier in before[1].get("soldats", []):
		previous[int(soldier["id"])] = Vector2(soldier["x"], soldier["y"])

	for soldier in state.get("soldats", []):
		var position_now := Vector2(soldier["x"], soldier["y"])
		var id := int(soldier["id"])
		if previous.has(id):
			position_now = previous[id].lerp(position_now, alpha)
		var center := _turn(position_now)
		var radius: float = soldier["rayon"]
		var side := _side_color(soldier["camp"])
		draw_circle(center, radius + 3, side)
		if _characters.has(soldier["nom"]):
			_draw_image(_characters[soldier["nom"]], center, radius * 2 + 4)
			draw_arc(center, radius + 4, 0, TAU, 32, side, 3)
		else:
			draw_circle(center, radius, COLORS.get(soldier["nom"], Color.WHITE))
			draw_string(get_theme_default_font(), center + Vector2(-8, 6), str(soldier["nom"]).left(1),
					HORIZONTAL_ALIGNMENT_CENTER, 16, 16, Color.WHITE)
		_life_bar(center + Vector2(0, -radius - 10), 34, soldier, side)

	for shot in state.get("tirs", []):
		var start := Vector2(shot["depart"][0], shot["depart"][1])
		var end := Vector2(shot["arrivee"][0], shot["arrivee"][1])
		draw_line(_turn(start), _turn(end), _side_color(shot["camp"]), 3)

	_draw_effects()


# La portée des tours ne déborde pas du terrain.
func _draw_range(center: Vector2, color: Color) -> void:
	var circle := PackedVector2Array()
	for i in 48:
		circle.append(center + Vector2.from_angle(TAU * i / 48) * tower_range)
	var terrain := PackedVector2Array([Vector2.ZERO, Vector2(_width, 0), Vector2(_width, _height), Vector2(0, _height)])
	for polygon in Geometry2D.intersect_polygons(circle, terrain):
		draw_colored_polygon(polygon, color)


# Image centrée, inscrite dans un carré de `side` sans être déformée.
func _draw_image(texture: Texture2D, center: Vector2, side: float, tint := Color.WHITE) -> void:
	var image_size := texture.get_size()
	var drawn := image_size * (side / maxf(image_size.x, image_size.y))
	draw_texture_rect(texture, Rect2(center - drawn / 2, drawn), false, tint)


# Mon emoji monte depuis le bas, celui de l'adversaire descend depuis le haut.
# Repère de l'écran : aucune rotation, chaque joueur voit son propre point de vue.
func _draw_effects() -> void:
	for effect in _effects:
		var progress: float = effect["age"] / EFFECT_TIME
		var distance := EFFECT_TRAVEL * (1.0 - pow(1.0 - progress, 2)) # ralentit
		var center := Vector2(_width / 2 + (effect["column"] - 1) * EFFECT_SPACING,
				_height - EFFECT_MARGIN - distance if effect["mine"] else EFFECT_MARGIN + distance)
		var opacity := 1.0
		if progress > EFFECT_OPAQUE:
			opacity = 1.0 - (progress - EFFECT_OPAQUE) / (1.0 - EFFECT_OPAQUE)
		var texture: Texture2D = _reactions[effect["emoji"]]
		if texture != null:
			_draw_image(texture, center, EFFECT_SIZE, Color(1, 1, 1, opacity))
		else:
			draw_string(get_theme_default_font(), center - Vector2(30, -8),
					EFFECT_FALLBACKS.get(effect["emoji"], "?"), HORIZONTAL_ALIGNMENT_CENTER,
					60, 22, Color(1, 1, 1, opacity))


func _side_color(side: String) -> Color:
	return MINE if side == camp else ENEMY


func _life_bar(top_center: Vector2, width: float, entity: Dictionary, color: Color) -> void:
	var origin := top_center - Vector2(width / 2, 0)
	var ratio := clampf(float(entity["pv"]) / float(entity["pv_max"]), 0.0, 1.0)
	draw_rect(Rect2(origin, Vector2(width, 5)), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(origin, Vector2(width * ratio, 5)), color)
