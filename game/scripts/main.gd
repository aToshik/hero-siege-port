extends Node2D
## Корневая сцена: мир, камера, интерфейс.

const GameScript = preload("res://scripts/game.gd")
const HudScript = preload("res://scripts/hud.gd")

var game
var hud

func _ready() -> void:
	start()

func start() -> void:
	if game:
		game.queue_free()
	if hud:
		hud.get_parent().queue_free()
	Engine.time_scale = 1.0
	game = Node2D.new()
	game.set_script(GameScript)
	add_child(game)
	var cam := Camera2D.new()
	cam.position = Vector2(640, 360)
	game.add_child(cam)
	cam.make_current()
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Control.new()
	hud.set_script(HudScript)
	layer.add_child(hud)
	hud.game = game
	hud.main = self
	game.hud = hud
