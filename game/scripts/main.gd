extends Node2D
## Корневая сцена: симуляция (game.gd), 3D-мир (world3d.gd), полоски над головами и интерфейс.
## Отладка: --flat в аргументах пользователя показывает старую плоскую схему.
## Превью: -- --shot=путь.png [--shot-at=секунды] [--shot-scale=скорость] [--level=N] снимает кадр и выходит.

const StatsScript = preload("res://scripts/stats.gd")
const GameScript = preload("res://scripts/game.gd")
const HudScript = preload("res://scripts/hud.gd")
const WorldScript = preload("res://scripts/world3d.gd")
const OverlayScript = preload("res://scripts/overlay.gd")
const LobbyScript = preload("res://scripts/lobby.gd")
const AudioScript = preload("res://scripts/audio.gd")
const SessionScript = preload("res://scripts/net/session.gd")
const SnapshotScript = preload("res://scripts/net/snapshot.gd")

var game
var stats = StatsScript.new()
var hud
var world
var overlay
var hero_key := "signal"

var shot_path := ""
var shot_at := 8.0
var end_preview := ""   # --end=win|lose: сразу показать экран итогов с тестовыми числами
var shot_scale := 1.0
var rec_n := 0           # превью: --rec=N — с момента --shot-at снять N кадров подряд (shot_path без .png + _000.png)
var rec_i := 0
var flat := false
var bench := false
var autocast := false
var autocast_from := 0.0  # превью эффектов: --autocast-from=T — умения не раньше T секунд (чтобы попали в запись)
var fx_preview := ""     # превью эффекта умения без боя: --fx=id[,id…] (по очереди, каждые 1,3 с)
var fx_t := 0.0
var fx_i := 0
var cd_cap := 0.0         # превью эффектов: --cd-cap=S — перезарядка умений не дольше S секунд
var preview_gold := -1    # превью: --gold=N, --items=a,b,c (лавка)
var preview_items: Array = []
var preview_level := 0     # превью: --level=N поднимает героя до N (очки навыков не тратятся)
var ui_scale := 0.0     # масштаб HUD; 0 = авто (от физического размера экрана), -- --ui-scale=N для превью
var css_h_arg := 0.0    # превью: -- --css-h=390 — короткая сторона экрана телефона в CSS px
var mobile := false     # телефон/планшет: 30 кадров, меньше пикселей в 3D, один слой Мглы
var fps_arg := 0        # ?fps=60 в адресе или -- --fps=60: свой потолок кадров (0 = по умолчанию)   # превью: герой сам жмёт умения
var is_dev := false   # dev-версия (адрес .../dev/ или ?dev): тестовые ссылки ?new, ?dungeon, ?wing работают только здесь
var perf := false   # счётчик FPS: ?perf в адресе страницы или клавиша F3
var off: PackedStringArray = []
var bench_t := 0.0
var bench_frames := 0
var force_pick := false
var preview_pos := Vector2.ZERO
var traps_arg := false   # -- --traps: подземелье с рядом ловушек (превью)
var dungeon_arg := -1   # -- --dungeon=N: сразу в подземелье у коридора комнаты N (0..3), предыдущие боссы убиты
var arena_arg := false   # -- --arena / ?arena (только dev): сразу на арену демона Бездны
var abyss_arg := 0      # -- --abyss=N / ?abyss=N (только dev): сразу на этаж N Бездны (1..5)
var wing_arg := false   # ?wing в адресе / -- --wing: гнёзда сразу погашены, проверка финала в крыле
var preview_buffs := false  # превью: --buffs — набор баффов и дебафов у рамки героя (--dark=N держит Тьму)
var preview_dark := -1.0
var preview_hp := -1.0  # превью: --hero-hp=0.3 — доля здоровья героя на старте (видно лечение у Маяка)
var picking := false   # экран выбора героя
var picked_once := false
var session          # кооп-сессия (net/session.gd), живёт дольше одного забега
var lobby            # меню и лобби (lobby.gd)
var lobby_layer: CanvasLayer
var audio            # звук и настройки громкости (audio.gd)
var relay_arg := ""
var room_arg := ""
var resume_save := {}     # dev: запись RunSave, с которой продолжаем забег (соло или вход в комнату)
var coop := false         # идёт кооп-забег (хост или гость)
var coop_players := []    # [{slot, key}]
var coop_local := 0
var bot_players := []
var cam_dist := 19.0     # tools/sim.gd: несколько героев без сети
var snap                  # net/snapshot.gd
var snap_t := 0.0
var keyart_path := ""     # отрисовать ключевой арт (scripts/keyart.gd) и выйти: -- --keyart=out.png
var keyart_heroes: Array = []
var menu_live := false   # dev: за меню живая 3D-сцена (keyart.gd, live)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.substr(7)
		elif a.begins_with("--shot-at="):
			shot_at = float(a.substr(10))
		elif a.begins_with("--rec="):
			rec_n = int(a.substr(6))
		elif a.begins_with("--shot-scale="):
			shot_scale = float(a.substr(13))
		elif a.begins_with("--hero="):
			hero_key = a.substr(7)
		elif a.begins_with("--hero-pos="):
			var xy := a.substr(11).split(",")
			preview_pos = Vector2(float(xy[0]), float(xy[1]))
		elif a == "--buffs":
			preview_buffs = true
		elif a.begins_with("--dark="):
			preview_dark = float(a.substr(7))
		elif a.begins_with("--hero-hp="):
			preview_hp = float(a.substr(10))
		elif a.begins_with("--off="):
			off = a.substr(6).split(",")
		elif a.begins_with("--ui-scale="):
			ui_scale = float(a.get_slice("=", 1))
		elif a.begins_with("--css-h="):
			css_h_arg = float(a.get_slice("=", 1))
			mobile = true
		elif a == "--new":
			SessionScript.secret_on = true
		elif a == "--mobile":
			mobile = true
		elif a.begins_with("--fps="):
			fps_arg = int(a.substr(6))
		elif a == "--autocast":
			autocast = true
		elif a.begins_with("--autocast-from="):
			autocast = true
			autocast_from = float(a.substr(16))
		elif a.begins_with("--fx="):
			fx_preview = a.substr(5)
		elif a.begins_with("--cd-cap="):
			cd_cap = float(a.substr(9))
		elif a == "--arena":
			arena_arg = true
		elif a == "--wing":
			wing_arg = true
		elif a == "--traps":
			traps_arg = true
		elif a.begins_with("--abyss="):
			abyss_arg = int(a.substr(8))
		elif a.begins_with("--dungeon="):
			dungeon_arg = int(a.substr(10))
		elif a.begins_with("--level="):
			preview_level = int(a.substr(8))
		elif a.begins_with("--gold="):
			preview_gold = int(a.substr(7))
		elif a.begins_with("--items="):
			preview_items = Array(a.substr(8).split(","))
		elif a == "--bench":
			bench = true
			Prof.on = true
		elif a.begins_with("--end="):
			end_preview = a.substr(6)
		elif a == "--pick":
			force_pick = true
		elif a == "--flat":
			flat = true
		elif a.begins_with("--cam-dist="):
			cam_dist = float(a.substr(11))
		elif a.begins_with("--players=") and bot_players.is_empty():
			var ks := a.substr(10).split(",")
			for i in min(ks.size(), 4):
				bot_players.append({"slot": i, "key": ks[i]})
		elif a.begins_with("--relay="):
			relay_arg = a.substr(8)
		elif a.begins_with("--room="):
			room_arg = a.substr(7)
		elif a.begins_with("--keyart="):
			keyart_path = a.substr(9)
			picked_once = true
		elif a.begins_with("--keyart-heroes="):
			keyart_heroes = Array(a.substr(16).split(","))
	if OS.has_feature("web"):
		perf = bool(JavaScriptBridge.eval("location.search.indexOf('perf') >= 0", true))
		is_dev = bool(JavaScriptBridge.eval("/\\/dev(\\/|$)/.test(location.pathname) || /[?&]dev\\b/.test(location.search) || location.hostname === 'localhost'", true))
	if not OS.has_feature("web") and "--dev" in OS.get_cmdline_user_args():
		is_dev = true   # превью на ПК: новые экраны (меню, выбор героя, лавка)
	HeroLook.on = not ("--classic-heroes" in OS.get_cmdline_user_args())
	if OS.has_feature("web") and is_dev:
		wing_arg = bool(JavaScriptBridge.eval("/[?&]wing\\b/.test(location.search)", true))
		if bool(JavaScriptBridge.eval("/[?&]new\\b/.test(location.search)", true)):
			SessionScript.secret_on = true   # ?new=1 (только dev): открыть секретных героев (Светоносица, Минёр)
		arena_arg = bool(JavaScriptBridge.eval("/[?&]arena\\b/.test(location.search)", true))
		# ?dungeon=N (0..3, только dev): сразу в подземелье у коридора комнаты N, для теста
		dungeon_arg = int(JavaScriptBridge.eval("(location.search.match(/[?&]dungeon=(\\d)/) || [0, -1])[1]", true))
	if OS.has_feature("web") and is_dev:
		abyss_arg = int(JavaScriptBridge.eval("(location.search.match(/[?&]abyss=(\\d)/) || [0, 0])[1]", true))
	if OS.has_feature("web") and is_dev:   # ?level=N и ?gold=N (только dev): старт на нужном уровне и с золотом для тестов
		preview_level = int(JavaScriptBridge.eval("(location.search.match(/[?&]level=(\\d+)/) || [0, 0])[1]", true))
		preview_gold = int(JavaScriptBridge.eval("(location.search.match(/[?&]gold=(\\d+)/) || [0, -1])[1]", true))
	if abyss_arg > 0:
		dungeon_arg = 0
	if dungeon_arg >= 0 or arena_arg:   # тест подземелья: герой 20 уровня и золото на лавку
		if preview_level == 0:
			preview_level = 20
		if preview_gold < 0:
			preview_gold = 3000
	perf = perf or bench or is_dev   # в dev счётчик FPS виден всегда
	detect_mobile()
	read_url_params()
	session = SessionScript.new()
	add_child(session)
	session.left.connect(_on_session_left)
	session.game_started.connect(_on_coop_start)
	session.remote_input.connect(func(slot, mv, seq): if coop and game: game.set_input(slot, mv, seq))
	session.remote_action.connect(func(slot, a, arg): if coop and game: game.act(slot, a, arg))
	session.snapshot.connect(func(data): if coop and game and snap: snap.apply(game, data))
	session.save_point.connect(func(e): RunSave.store(e))   # гость: хост просит записать героя
	session.banner.connect(func(t): if hud: hud.show_banner(t))
	session.changed.connect(_on_session_changed)
	lobby_layer = CanvasLayer.new()
	lobby_layer.layer = 5
	add_child(lobby_layer)
	lobby = Control.new()
	lobby.set_script(LobbyScript)
	lobby.main = self
	lobby.session = session
	lobby_layer.add_child(lobby)
	var audio_layer := CanvasLayer.new()
	audio_layer.layer = 50
	add_child(audio_layer)
	audio = Control.new()
	audio.set_script(AudioScript)
	audio.main = self
	audio_layer.add_child(audio)
	start()
	if keyart_path != "":
		var ka := Node.new()
		ka.set_script(load("res://scripts/keyart.gd"))
		ka.main = self
		ka.out = keyart_path
		if not keyart_heroes.is_empty():
			ka.keys = keyart_heroes
		add_child(ka)
		lobby.visible = false
		return
	show_lobby((picking and shot_path == "") or "--menu" in OS.get_cmdline_user_args() or force_pick)
	if picking and shot_path == "" and not bench and not coop:
		# живое меню — настоящая сцена вместо статичной картинки
		menu_live = true
		var ml := Node.new()
		ml.set_script(load("res://scripts/keyart.gd"))
		ml.main = self
		ml.live = true
		add_child(ml)
	if force_pick:
		lobby.open_pick("solo")
	if room_arg != "":
		session.join(relay_url(), room_arg)
		lobby.screen = "lobby"


## Телефон греется не от сложной сцены, а от того, что считает и рисует её 60 раз в секунду.
## На мобилке держим 30 кадров; на паузе, в меню и после конца забега — 20.
func detect_mobile() -> void:
	if OS.has_feature("web"):
		mobile = mobile or bool(JavaScriptBridge.eval("/Android|iPhone|iPad|iPod|Mobi/i.test(navigator.userAgent) || (navigator.maxTouchPoints > 1 && matchMedia('(pointer: coarse)').matches)", true))
		var f := int(JavaScriptBridge.eval("(new URLSearchParams(location.search)).get('fps') || 0", true))
		if f > 0:
			fps_arg = f
	else:
		mobile = mobile or OS.has_feature("mobile")


var web_idle := false   # для тихого обновления страницы: в меню/паузе можно перезагрузить


func target_fps() -> int:
	var idle: bool = picking or (lobby != null and lobby.visible) or game == null or game.state != "play" \
		or (Engine.time_scale == 0.0 and not coop)
	if idle:
		return 20
	if fps_arg > 0:
		return fps_arg
	return 30 if mobile else 60   # и на ноутбуках с экраном 120–144 Гц не больше 60


func update_fps() -> void:
	var f := target_fps()
	if OS.has_feature("web"):
		var idle_now: bool = f == 20
		if idle_now != web_idle:
			web_idle = idle_now
			JavaScriptBridge.eval("window.lmIdle = %s" % ("true" if idle_now else "false"))
	if Engine.max_fps != f:
		Engine.max_fps = f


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


## Меню → «Играть одному»: экран выбора героя (lobby.gd, тот же, что в комнате).
func solo_pick() -> void:
	show_lobby(true)
	lobby.open_pick("solo")


## «Выйти на главную» из меню или с экрана конца забега: покинуть комнату (кооп), новый фон, главное меню.
func go_home() -> void:
	if coop or session.net != null:
		session.leave()   # гость уходит, хост закрывает комнату для всех
	coop = false
	picked_once = false
	start()
	show_lobby(true)
	lobby.screen = "menu"


func show_lobby(v: bool) -> void:
	lobby.visible = v
	if hud:
		hud.visible = not v
	if v and lobby_layer:
		move_child(lobby_layer, -1)


func _on_session_left(reason: String) -> void:
	# Гость потерял комнату не по своей воле (хост вышел, связь оборвалась): сразу на главную с причиной
	if not session.is_host and reason != "left":
		coop = false
		picked_once = false
		start()
		show_lobby(true)
		lobby.screen = "menu"
		lobby.show_note({"full": "Комната заполнена", "host_left": "Хост закрыл комнату"}.get(reason, "Хост закрыл комнату или пропала связь"), 6.0)
		return
	# Связь закончилась: показываем причину в лобби, забег не трогаем, если он одиночный
	show_lobby(true)
	if lobby.screen != "lobby":
		lobby.screen = "menu"
	if coop:
		coop = false
		if game:
			game.state = "lose" if game.state == "play" else game.state
			game.net_role = "solo"


## Хост нажал «В бой» (или гость получил старт): строим кооп-забег из слотов лобби.
func _on_coop_start(_seed: int) -> void:
	coop_players = []
	for i in session.slots.size():
		var sl: Dictionary = session.slots[i]
		if not sl.is_empty():
			var cp := {"slot": i, "key": String(sl.hero)}
			if sl.has("save"):
				cp["save"] = sl.save
			coop_players.append(cp)
	coop_local = session.my_slot
	coop = true
	picked_once = true
	hero_key = String(session.slots[coop_local].hero)
	start()
	show_lobby(false)


## Гость: хост вернул всех в лобби. Хост/гость: кто в сети.
func _on_session_changed() -> void:
	if coop and not session.in_game and not session.is_host:
		coop = false
		show_lobby(true)
		lobby.screen = "lobby"
	if coop and game and session.is_host:
		for i in session.slots.size():
			var h = game.hero_by_slot.get(i)
			if h:
				h.online = not session.slots[i].is_empty() and session.slots[i].get("online", true)


## Кнопка «Ещё раз» в кооп-забеге: все возвращаются в лобби той же комнаты.
func coop_again() -> void:
	if session.is_host:
		session.back_to_lobby()
	coop = false
	show_lobby(true)
	lobby.screen = "lobby"


func start(hk := "") -> void:
	if hk != "":
		hero_key = hk
	stats.report("quit")   # выход/«Заново» посреди забега (после победы/поражения уже отправлено)
	for n in [game, world]:
		if n:
			n.queue_free()
	if hud:
		hud.get_parent().queue_free()
	Engine.time_scale = shot_scale if shot_path != "" else 1.0
	picking = ((shot_path == "" and not bench) or force_pick) and not picked_once
	if picking:
		Engine.time_scale = 0.0
	game = Node2D.new()
	game.set_script(GameScript)
	game.hero_key = hero_key
	snap = null
	if not bot_players.is_empty():
		game.players = bot_players.duplicate(true)
	if coop:
		Engine.time_scale = 1.0
		game.players = coop_players.duplicate(true)
		game.local_slot = coop_local
		game.net_role = "host" if session.is_host else "guest"
		snap = SnapshotScript.new()
		snap.interval = 1.0 / float(Cfg.load_json("net").get("snapshot_hz", 15))
		snap.interp_delay = float(Cfg.load_json("net").get("interp_delay", 0.1))
		if session.is_host:
			game.announced.connect(session.send_banner)
			if RunSave.valid(session.my_save):
				game.resume_world = session.my_save.get("world", {})
		else:
			game.remote_act = session.send_action
	elif RunSave.valid(resume_save):
		game.players = [{"slot": 0, "key": String(resume_save.hero.key), "save": resume_save.hero}]
		game.resume_floor = int(resume_save.get("floor", 0))
		game.resume_world = resume_save.get("world", {})
	game.checkpoint_saved.connect(func(slot, e): if coop and session.is_host: session.send_save(slot, e))
	resume_save = {}
	add_child(game)
	stats.begin(game, relay_url())
	game.set_meta("stats_ref", stats)
	if audio:
		audio.bind(game)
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
		world.mobile = mobile
		world.cam_dist = cam_dist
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
	if "hud" in off:
		hud.visible = false
	if "overlay" in off and overlay:
		overlay.visible = false
	game.hud = hud
	if abyss_arg > 0 and game.net_role != "guest":
		game.debug_abyss(abyss_arg)
	elif dungeon_arg >= 0 and game.net_role != "guest":
		game.debug_dungeon(dungeon_arg)
	if arena_arg and game.net_role != "guest":
		game.enter_arena()
	if traps_arg and game.net_role != "guest":
		game.debug_traps()
	if ("--abykey" in OS.get_cmdline_user_args() or (is_dev and OS.has_feature("web") and bool(JavaScriptBridge.eval("/[?&]abykey\\b/.test(location.search)", true)))) and game.net_role != "guest":
		game.key_spawn(game.hero_pos + Vector2(110, 0))   # тест ключа Бездны: лежит рядом с героем
	if wing_arg and game.net_role != "guest":
		game.debug_open_wings()
	if preview_pos != Vector2.ZERO:
		game.hero_pos = preview_pos
	if "--love" in OS.get_cmdline_user_args() and game.heroes.size() > 1:   # превью пасхалки: два героя вплотную
		game.heroes[1].pos = game.heroes[0].pos + Vector2(30, 0)
	if preview_hp >= 0.0:
		game.hero_hp = game.d.max_hp * preview_hp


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
	var budget := 700000.0 if mobile else 1000000.0
	var lo := 0.5 if mobile else 0.6
	q_cap = clamp(sqrt(budget / pixels), lo, 1.0)
	q_frames += 1
	q_t += delta / max(Engine.time_scale, 0.01)
	if q_t >= 2.0:
		var fps := q_frames / q_t
		var want: float = Engine.max_fps if Engine.max_fps > 0 else 60.0
		if fps < want * 0.67 and q_scale > lo:
			q_scale = max(q_scale - 0.1, lo)
		elif fps > want * 0.95 and q_scale < 1.0:
			q_scale = min(q_scale + 0.05, 1.0)
		q_t = 0.0
		q_frames = 0
	var target: float = min(q_scale, q_cap)
	if abs(vp.scaling_3d_scale - target) > 0.01:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = target


func _process(_delta: float) -> void:
	if hud and "hud" in off:
		hud.visible = false
	update_fps()
	stats.tick(_delta)
	if end_preview != "" and game and game.state == "play" and game.time >= 1.0:
		var fk := [[88, 4200, 9000, 1, 300, 6, 2], [41, 1500, 12000, 4, 0, 6, 0], [60, 0, 5000, 0, 800, 3, 3], [20, 900, 3000, 2, 0, 5, 1]]
		game.finish(end_preview, "Свет Маяка угас" if end_preview == "lose" else "Волны отбиты")
		game.end_stats = []
		for i in game.heroes.size():
			var f: Array = fk[i % 4]
			game.end_stats.append({"slot": i, "key": game.heroes[i].key, "name": String(game.heroes[i].C.get("name", "Смотритель")), "kills": f[0], "boss": f[1], "taken": f[2], "deaths": f[3], "repair": f[4], "items": f[5], "slots": 6, "lenses": f[6], "gold": 0, "level": 10})
	if coop and game and snap:
		if session.is_host:
			snap_t += _delta
			if snap_t >= snap.interval:
				snap_t = fmod(snap_t, snap.interval)
				session.send_snapshot(snap.encode(game))
		else:
			game.read_local_input()
			var lh = game.local_hero()
			if lh:
				var sq: int = session.send_input(lh.mv, _delta)
				if sq >= 0:
					snap.sent_at[sq] = Time.get_ticks_usec() / 1e6
			snap.pred_mv = session.sent_mv()
			snap.tick(game, _delta)
	if preview_level > 0 and game and game.state == "play" and not picking:
		while game.level < preview_level and game.level < int(game.C_hero.max_level):
			game.gain_xp(game.xp_needed() - game.xp)
		preview_level = 0
	if preview_dark >= 0.0 and game and game.state == "play" and not picking:
		game.local_hero().dark = preview_dark
	if preview_buffs and game and game.state == "play" and not picking:
		preview_buffs = false
		var ph = game.local_hero()
		var ab0: Dictionary = ph.abil.list[1]
		for a in ph.abil.list:
			if a.type == "buff":
				ab0 = a   # настоящий бафф героя (Разрывной заряд, Раскалённый доспех)
		ph.abil.buffs[ab0.id] = {"t": 9.0, "a": ab0}
		for a in ph.abil.list:
			if String(a.get("seal", {}).get("kind", "")) in ["overdrive", "rage", "beast", "sky_fury"]:
				ph.abil.buffs["seal"] = {"t": 5.4}
		ph.shield = 220.0
		ph.shield_t = 4.6
		ph.buff_t = 7.5
		ph.buff_haste = 0.6
		ph.buff_speed = 0.15
	if preview_gold >= 0 and game and game.state == "play" and not picking:
		game.gold = preview_gold
		game.amber = preview_gold / 200
		for id in preview_items:
			game.items.append(id)
		game.recalc_all()
		preview_gold = -1
	if autocast and game and game.state == "play" and not picking and game.time >= autocast_from:
		game.abil.auto_learn()
		if cd_cap > 0.0:
			for k in game.abil.cd_left.keys():
				game.abil.cd_left[k] = min(game.abil.cd_left[k], cd_cap)
		for i in 3:
			game.cast(i)
	if fx_preview != "" and game and world and world.spellfx and game.time >= shot_at - 0.5:
		fx_t -= _delta
		if fx_t <= 0.0:
			fx_t = 1.3
			if fx_preview.begins_with("atk:"):   # превью авто-атаки: --fx=atk:smith
				fx_t = 0.5
				world.spellfx.basic_attack(fx_preview.substr(4), game.hero_pos, game.hero_pos + Vector2(230, -40))
				return
			var ids := fx_preview.split(",")
			var hp3: Vector3 = world.to3(game.hero_pos)
			world.spellfx.on_cast(ids[fx_i % ids.size()], hp3, hp3 + Vector3(5, 0, 0), 150.0)
			fx_i += 1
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
			print("MEM t=%.0f ram=%.1fMB objs=%d nodes=%d orphans=%d tex=%.1fMB buf=%.1fMB sb=%d" % [game.time, OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0, hud.sb_cache.size() if hud else -1])
			bench_t = Time.get_ticks_msec() / 1000.0
			bench_frames = 0
	if rec_n > 0 and shot_path != "" and game and game.time >= shot_at:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot_path.get_basename() + "_%03d.png" % rec_i)
		rec_i += 1
		if rec_i >= rec_n:
			get_tree().quit()
		return
	if shot_path != "" and game and (game.time >= shot_at or (picking and Time.get_ticks_msec() > shot_at * 1000.0)):
		var p := shot_path
		shot_path = ""
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(p)
		print("shot saved ", p)
		get_tree().quit()


## dev: «Продолжить забег» из сохранения (соло). В коопе запись уходит в session.my_save до входа в комнату.
func continue_run() -> void:
	var e := RunSave.load_entry()
	if e.is_empty():
		return
	resume_save = e
	picked_once = true
	start(String(e.hero.key))
	show_lobby(false)


func pick(hk: String) -> void:
	picked_once = true
	start(hk)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_F3:
		perf = not perf
