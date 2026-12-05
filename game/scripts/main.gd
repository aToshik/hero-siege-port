extends Node2D
## Корневая сцена: симуляция (game.gd), 3D-мир (world3d.gd), полоски над головами и интерфейс.
## Отладка: --flat в аргументах пользователя показывает старую плоскую схему.
## Превью: -- --shot=путь.png [--shot-at=секунды] [--shot-scale=скорость] снимает кадр и выходит.

const GameScript = preload("res://scripts/game.gd")
const HudScript = preload("res://scripts/hud.gd")
const WorldScript = preload("res://scripts/world3d.gd")
const OverlayScript = preload("res://scripts/overlay.gd")
const LobbyScript = preload("res://scripts/lobby.gd")
const SessionScript = preload("res://scripts/net/session.gd")

var game
var hud
var world
var overlay
var hero_key := "signal"

var shot_path := ""
var shot_at := 8.0
var shot_scale := 1.0
var flat := false
var bench := false
var perf := false   # счётчик FPS: ?perf в адресе страницы или клавиша F3
var off: PackedStringArray = []
var bench_t := 0.0
var bench_frames := 0
var force_pick := false
var preview_pos := Vector2.ZERO
var picking := false   # экран выбора героя
var picked_once := false
var session          # кооп-сессия (net/session.gd), живёт дольше одного забега
var lobby            # меню и лобби (lobby.gd)
var lobby_layer: CanvasLayer
var relay_arg := ""
var room_arg := ""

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
		elif a.begins_with("--off="):
			off = a.substr(6).split(",")
		elif a == "--bench":
			bench = true
			Prof.on = true
		elif a == "--pick":
			force_pick = true
		elif a == "--flat":
			flat = true
		elif a.begins_with("--relay="):
			relay_arg = a.substr(8)
		elif a.begins_with("--room="):
			room_arg = a.substr(7)
	if OS.has_feature("web"):
		perf = bool(JavaScriptBridge.eval("location.search.indexOf('perf') >= 0", true))
	perf = perf or bench
	read_url_params()
	session = SessionScript.new()
	add_child(session)
	session.left.connect(_on_session_left)
	lobby_layer = CanvasLayer.new()
	lobby_layer.layer = 5
	add_child(lobby_layer)
	lobby = Control.new()
	lobby.set_script(LobbyScript)
	lobby.main = self
	lobby.session = session
	lobby_layer.add_child(lobby)
	start()
	show_lobby(picking and shot_path == "")
	if room_arg != "":
		session.join(relay_url(), room_arg)
		lobby.screen = "lobby"


## ?room=KMRX и ?relay=... из адреса страницы (веб).
func read_url_params() -> void:
	if not OS.has_feature("web"):
		return
	var q := String(JavaScriptBridge.eval("location.search", true))
	for part in q.trim_prefix("?").split("&", false):
		var kv := part.split("=", true, 1)
		if kv.size() == 2:
			var v := kv[1].uri_decode()
			if kv[0] == "room":
				room_arg = v
			elif kv[0] == "relay":
				relay_arg = v


func relay_url() -> String:
	if relay_arg != "":
		return relay_arg
	return String(Cfg.load_json("net").get("relay", "ws://127.0.0.1:8787"))


## Меню → «Играть одному»: старый экран выбора героя.
func solo_pick() -> void:
	show_lobby(false)


func show_lobby(v: bool) -> void:
	lobby.visible = v
	if hud:
		hud.visible = not v
	if v and lobby_layer:
		move_child(lobby_layer, -1)


func _on_session_left(_reason: String) -> void:
	# Связь закончилась: показываем причину в лобби, забег не трогаем, если он одиночный
	show_lobby(true)
	if lobby.screen != "lobby":
		lobby.screen = "menu"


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
		world.off = off
		add_child(world)
	var layer := CanvasLayer.new()
	add_child(layer)
	if world:
		overlay = Control.new()
		overlay.set_script(OverlayScript)
		overlay.game = game
		overlay.world = world
		overlay.main = self
		layer.add_child(overlay)
	hud = Control.new()
	hud.set_script(HudScript)
	layer.add_child(hud)
	hud.game = game
	hud.main = self
	game.hud = hud
	if preview_pos != Vector2.ZERO:
		game.hero_pos = preview_pos


# --- Качество 3D: держим не больше ~1 Мп в 3D и снижаем, если кадров мало ---
var q_scale := 1.0
var q_cap := 1.0
var q_t := 0.0
var q_frames := 0

func update_quality(delta: float) -> void:
	var vp := get_viewport()
	var px: Vector2 = vp.get_visible_rect().size
	var real: Vector2 = Vector2(DisplayServer.window_get_size())
	var pixels: float = max(real.x * real.y, 1.0)
	q_cap = clamp(sqrt(1000000.0 / pixels), 0.6, 1.0)
	q_frames += 1
	q_t += delta / max(Engine.time_scale, 0.01)
	if q_t >= 2.0:
		var fps := q_frames / q_t
		if fps < 40.0 and q_scale > 0.6:
			q_scale = max(q_scale - 0.1, 0.6)
		elif fps > 57.0 and q_scale < 1.0:
			q_scale = min(q_scale + 0.05, 1.0)
		q_t = 0.0
		q_frames = 0
	var target: float = min(q_scale, q_cap)
	if abs(vp.scaling_3d_scale - target) > 0.01:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = target


func _process(_delta: float) -> void:
	if not flat and Engine.time_scale > 0.0:
		update_quality(_delta)
	if bench and game:
		bench_frames += 1
		if Time.get_ticks_msec() / 1000.0 - bench_t > 3.0:
			var rs := RenderingServer
			var line := ""
			for k in Prof.acc.keys():
				line += "%s=%.2fms " % [k, Prof.acc[k] / 1000.0 / max(bench_frames, 1)]
			Prof.acc.clear()
			var anims := 0
			for n in get_tree().root.find_children("*", "AnimationPlayer", true, false):
				if n.is_playing(): anims += 1
			print("PROF frame: process=%.2fms physics=%.2fms anims=%d nodes=%d | %s" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, anims, Performance.get_monitor(Performance.OBJECT_NODE_COUNT), line])
			print("BENCH t=%.0f fps=%.1f draws=%d objects=%d prims=%d enemies=%d" % [game.time, bench_frames / 3.0, rs.get_rendering_info(rs.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), rs.get_rendering_info(rs.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME), rs.get_rendering_info(rs.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), game.enemies.size()])
			bench_t = Time.get_ticks_msec() / 1000.0
			bench_frames = 0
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


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_F3:
		perf = not perf
