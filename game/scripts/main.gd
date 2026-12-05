extends Node2D
## Корневая сцена: симуляция (game.gd), 3D-мир (world3d.gd), полоски над головами и интерфейс.
## Отладка: --flat в аргументах пользователя показывает старую плоскую схему.
## Превью: -- --shot=путь.png [--shot-at=секунды] [--shot-scale=скорость] снимает кадр и выходит.

const GameScript = preload("res://scripts/game.gd")
const HudScript = preload("res://scripts/hud.gd")
const WorldScript = preload("res://scripts/world3d.gd")
const OverlayScript = preload("res://scripts/overlay.gd")

var game
var hud
var world
var overlay
var hero_key := "signal"

var shot_path := ""
var shot_at := 8.0
var shot_scale := 1.0
var flat := false
var force_pick := false
var preview_pos := Vector2.ZERO
var picking := false   # экран выбора героя
var picked_once := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.substr(7)
		elif a.begins_with("--shot-at="):
			shot_at = float(a.substr(10))
		elif a.begins_with("--shot-scale="):
			shot_scale = float(a.substr(13))
		elif a.begins_with("--hero="):
			hero_key = a.substr(7)
		elif a.begins_with("--hero-pos="):
			var xy := a.substr(11).split(",")
			preview_pos = Vector2(float(xy[0]), float(xy[1]))
		elif a == "--pick":
			force_pick = true
		elif a == "--flat":
			flat = true
	start()


func start(hk := "") -> void:
	if hk != "":
		hero_key = hk
	for n in [game, world]:
		if n:
			n.queue_free()
	if hud:
		hud.get_parent().queue_free()
	Engine.time_scale = shot_scale if shot_path != "" else 1.0
	picking = (shot_path == "" or force_pick) and not picked_once
	if picking:
		Engine.time_scale = 0.0
	game = Node2D.new()
	game.set_script(GameScript)
	game.hero_key = hero_key
	add_child(game)
	game.visible = flat
	if flat:
		var cam := Camera2D.new()
		cam.position = Vector2(640, 360)
		game.add_child(cam)
		cam.make_current()
	else:
		world = Node3D.new()
		world.set_script(WorldScript)
		world.game = game
		world.hero_key = hero_key
		add_child(world)
	var layer := CanvasLayer.new()
	add_child(layer)
	if world:
		overlay = Control.new()
		overlay.set_script(OverlayScript)
		overlay.game = game
		overlay.world = world
		layer.add_child(overlay)
	hud = Control.new()
	hud.set_script(HudScript)
	layer.add_child(hud)
	hud.game = game
	hud.main = self
	game.hud = hud
	if preview_pos != Vector2.ZERO:
		game.hero_pos = preview_pos


func _process(_delta: float) -> void:
	if shot_path != "" and game and (game.time >= shot_at or (picking and Time.get_ticks_msec() > shot_at * 1000.0)):
		var p := shot_path
		shot_path = ""
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(p)
		print("shot saved ", p)
		get_tree().quit()


func pick(hk: String) -> void:
	picked_once = true
	start(hk)
