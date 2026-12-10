extends Control
## Интерфейс под тач: плавающий стик слева, кнопки справа, верхняя панель.
## Все кнопки свои (не Button), чтобы работал мультитач: стик + кнопка одновременно.

var game
var main

var joy_vector := Vector2.ZERO
var joy_index := -1
var joy_base := Vector2.ZERO
var joy_knob := Vector2.ZERO
const JOY_R := 80.0

var auto_attack := true    # авто-атака своего героя; кнопку атаки пользователь попросил убрать (2026-12-06), T на клавиатуре
var attack_index := -1     # палец на кнопке атаки
var attack_t := 0.0
var attack_t0 := 0
var attack_toggled := false
var bound_game = null
const HOLD_AUTO := 0.6     # столько секунд держать, чтобы переключить авто-атаку

var shop_hint_done := false   # подсказка «Лавка рядом» уже была в этом забеге
var shop_open := false   # окно «Улучшить» (открывается от бара с золотом)
var shop_rect := Rect2()
var shop_tab := "stats"  # stats / items
var item_sel := ""       # выбранная вещь в лавке
var slot_sel := -1       # выбранный слот героя (продажа)
## Витрина лавки на низких экранах (iPhone mini) не влезает: листается по рядам ступеней
## пальцем, колесом или стрелками, карточка с «Купить» всегда целиком внизу.
var shop_scroll := 0
var shop_list_rect := Rect2()
var shop_drag := {}
var shop_row_h := 88.0   # высота ряда витрины (плитка + цена), считается от высоты окна
var banner := ""
var banner_t := 0.0
var cover_t := 0.0         # заглушка загрузки при спуске в подземелье, с
var was_dungeon := false
var cover_tex: Texture2D
var speed_steps := [1.0, 2.0, 4.0]
var speed_i := 0
var menu_open := false   # меню: скорость, звук, во весь экран, заново/выйти; в одиночной игре ставит паузу
var menu_rect := Rect2()
var confirm_id := ""     # пункт меню, ждущий подтверждения («restart» / «home»)

var font: Font
var buttons := []   # [{id, rect|circle}]


var portraits := {}   # ключ героя -> SubViewport с живым портретом

var portrait_frame := -1

## budgeted: не больше одного нового портрета за кадр (на выборе героя их 12, все сразу — рывок и обрыв музыки);
## пока портрета нет, вызывающий рисует заглушку.
func get_portrait(key: String, budgeted := false) -> Texture2D:
	if not portraits.has(key):
		if budgeted:
			var f := Engine.get_process_frames()
			if f == portrait_frame:
				return null
			portrait_frame = f
		var vp := SubViewport.new()
		vp.set_script(load("res://scripts/portrait.gd"))
		add_child(vp)
		vp.setup(key)
		portraits[key] = vp
	return portraits[key].get_texture()


func _ready() -> void:
	font = ThemeDB.fallback_font
	if ResourceLoader.exists("res://assets/ui/font.ttf"):
		font = load("res://assets/ui/font.ttf")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # мелкие иконки без «лесенки»
	# превью: -- --help-card (открыть подсказку), --shop (окно улучшения), --insets=л,п,в,н (вырезы экрана)
	for a in OS.get_cmdline_user_args():
		if a == "--skills-card":
			help_open = true
			help_page = "skills"
		elif a == "--help-card":
			help_open = true
		elif a.begins_with("--aim="):
			# превью прицела: --aim=N,dx,dy — палец зажал умение N и увёл на dx,dy (ед. HUD)
			var v := a.substr(6).split(",")
			preview_aim = [int(v[0]), Vector2(float(v[1]), float(v[2]))]
		elif a.begins_with("--fx-tip="):
			fx_preview = a.substr(9)   # превью подсказки эффекта: --fx-tip=b:avatar / shield / dark / +more
		elif a == "--shop":
			shop_open = true
		elif a == "--game-menu":
			menu_open = true
		elif a.begins_with("--shop="):
			shop_open = true
			shop_tab = "items"
			item_sel = a.substr(7)
		elif a.begins_with("--shop-slot="):
			shop_open = true
			shop_tab = "items"
			slot_sel = int(a.substr(12))
		elif a == "--confirm-home":
			menu_open = true
			confirm_id = "home"
		elif a == "--auto-attack":
			auto_attack = true
		elif a.begins_with("--insets="):
			var v := a.substr(9).split(",")
			fake_ins = {"l": float(v[0]), "r": float(v[1]), "t": float(v[2]), "b": float(v[3])}


func show_banner(msg: String) -> void:
	banner = msg
	banner_t = 3.0


func _process(delta: float) -> void:
	Prof.begin("hud.p")
	_process_p(delta)
	Prof.end("hud.p")


func _process_p(delta: float) -> void:
	uk = calc_uk()
	size = get_viewport_rect().size / uk
	if attack_index >= 0:
		attack_t = (Time.get_ticks_msec() - attack_t0) / 1000.0   # реальное время, без учёта x2/x4
		if not attack_toggled and attack_t >= HOLD_AUTO:
			attack_toggled = true
			toggle_auto_attack()
	if game != null and bound_game != game:
		# новый забег: режим атаки из прошлого выбора игрока
		bound_game = game
		game.set_auto_attack(auto_attack)
		shop_hint_done = false
	# первый раз за забег у лавки — подсказка, как открыть витрину
	if game != null and game.state == "play" and not shop_hint_done and game.at_shop() and game.hero_dead <= 0.0:
		shop_hint_done = true
		if not shop_open:
			show_banner("Лавка рядом: тап по золоту → «Предметы»")
	if not preview_aim.is_empty() and game != null and game.state == "play":
		for b in buttons:
			if b.id == "ab%d" % preview_aim[0] and b.has("c"):
				skill_aim = {"i": -99, "ab": preview_aim[0], "p0": b.c, "p": b.c + preview_aim[1], "moved": true}
	if not skill_hold.is_empty() and Time.get_ticks_msec() - int(skill_hold.t) > 550:
		skill_hold = {}
		if game != null and game.state == "play" and not help_open:
			skill_aim = {}
			open_skills()
	ins_t -= delta
	if ins_t <= 0.0:
		ins_t = 1.0
		update_insets()
		hide_sound_button()
	banner_t -= delta / max(Engine.time_scale, 0.001)
	if game != null:
		if game.dungeon and not was_dungeon:
			cover_t = 2.2
			if cover_tex == null:
				cover_tex = load("res://assets/ui/keyart.jpg")
		was_dungeon = game.dungeon
	cover_t -= delta / max(Engine.time_scale, 0.001)
	# на телефоне интерфейс перерисовываем через кадр (15 раз в секунду), кроме моментов,
	# когда игрок касается экрана или целится: это самая дорогая часть скриптов кадра
	redraw_odd = not redraw_odd
	if main == null or not main.mobile or input_dirty or not skill_aim.is_empty() or redraw_odd:
		queue_redraw()
	input_dirty = false


# ================= Ввод =================

var redraw_odd := false
var input_dirty := false

func _input(event: InputEvent) -> void:
	input_dirty = true
	if (event is InputEventScreenTouch or event is InputEventScreenDrag) and uk != 1.0:
		event = event.duplicate()
		event.position /= uk
	if event is InputEventMouseButton and event.pressed and shop_open and shop_list_rect.has_point(event.position / uk):
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			shop_scroll -= 1
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			shop_scroll += 1
	if event is InputEventScreenTouch and not event.pressed and skill_aim.get("i", -1) == event.index:
		skill_hold = {}
		release_aim()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenDrag and skill_aim.get("i", -1) == event.index:
		skill_aim.p = event.position
		if not skill_aim.moved and event.position.distance_to(skill_aim.p0) > AIM_DEAD:
			skill_aim.moved = true
			skill_hold = {}   # повёл пальцем — это прицел, а не описание
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		if not event.pressed and skill_hold.get("i", -1) == event.index:
			skill_hold = {}
		if not event.pressed and shop_drag.get("i", -1) == event.index:
			shop_drag = {}
		if event.pressed and shop_open and shop_list_rect.has_point(event.position):
			shop_drag = {"i": event.index, "y": event.position.y, "s": shop_scroll}
		if event.pressed:
			var id = hit(event.position)
			if fx_sel != "" and not (id is String and id.begins_with("fx:")):
				fx_sel = ""   # тап мимо иконок закрывает подсказку эффекта и работает как обычно
			if id == "attack" and attack_index == -1 and game != null and game.state == "play" and not main.picking and not help_open:
				# атака: держим, пока палец на кнопке; долгое нажатие переключает авто-атаку
				attack_index = event.index
				attack_t = 0.0
				attack_t0 = Time.get_ticks_msec()
				attack_toggled = false
				game.set_attack(true)
				get_viewport().set_input_as_handled()
				return
			if id is String and (id in ["ab0", "ab1", "ab2", "passive"]):
				skill_hold = {"i": event.index, "t": Time.get_ticks_msec()}
			if id is String and id in ["ab0", "ab1", "ab2"] and skill_aim.is_empty() and can_aim(int(id.substr(2))):
				# изученное умение: ждём — тап, прицел или долгое нажатие (описания)
				skill_aim = {"i": event.index, "ab": int(id.substr(2)), "p0": event.position, "p": event.position, "moved": false}
				get_viewport().set_input_as_handled()
				return
			if id != null:
				press(id)
				get_viewport().set_input_as_handled()
				return
			# тап мимо окна улучшения закрывает его и дальше работает как обычно (стик)
			if shop_open and not shop_rect.has_point(event.position):
				shop_open = false
			if menu_open and not menu_rect.has_point(event.position):
				press("menu")   # тап мимо меню закрывает его
				get_viewport().set_input_as_handled()
				return
			if joy_index == -1 and not help_open and event.position.x < size.x * 0.5 and event.position.y > ins.t / uk + 120:
				joy_index = event.index
				joy_base = event.position
				joy_knob = event.position
				joy_vector = Vector2.ZERO
		elif event.index == attack_index:
			release_attack()
			get_viewport().set_input_as_handled()
		elif event.index == joy_index:
			joy_index = -1
			joy_vector = Vector2.ZERO
	elif event is InputEventScreenDrag and event.index == shop_drag.get("i", -1):
		shop_scroll = int(shop_drag.s) - int(round((event.position.y - float(shop_drag.y)) / shop_row_h))
	elif event is InputEventScreenDrag and event.index == joy_index:
		var off: Vector2 = event.position - joy_base
		if off.length() > JOY_R:
			# стик «едет» за пальцем
			joy_base += off - off.normalized() * JOY_R
			off = event.position - joy_base
		joy_knob = joy_base + off
		joy_vector = off / JOY_R
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_Q: key_down(0, KEY_Q)
			KEY_E: key_down(1, KEY_E)
			KEY_SPACE: key_down(2, KEY_SPACE)
			KEY_F: press("shop")
			KEY_R: press("recall")
			KEY_1: press("buy_power")
			KEY_2: press("buy_agility")
			KEY_3: press("buy_radiance")
			KEY_P: press("menu")
			KEY_T: toggle_auto_attack()
			KEY_ESCAPE: press("menu")
			KEY_H: press("help")
	elif event is InputEventKey and not event.pressed and not key_aim.is_empty() and event.keycode == int(key_aim.key):
		var k: Dictionary = key_aim
		key_aim = {}
		var off = key_offset(int(k.ab))
		if off == null:
			game.cast(int(k.ab))
		else:
			game.cast(int(k.ab), off)


# ================= Прицел умений =================

## Можно ли целиться этим умением (изучено, идёт бой). Иначе кнопка работает по нажатию, как раньше.
func can_aim(i: int) -> bool:
	if game == null or game.state != "play" or main.picking or help_open:
		return false
	var acts: Array = game.abil.active_list()
	return i < acts.size() and game.abil.rank(acts[i]) > 0


func aim_ability(i: int):
	var acts: Array = game.abil.active_list()
	return acts[i] if i < acts.size() else null


## Направление на земле по направлению на экране (у камеры наклон, поэтому через проекцию).
func world_dir(v: Vector2) -> Vector2:
	var w = main.world
	if w == null or w.cam == null or v.length() < 0.001:
		return Vector2.ZERO
	var hs: Vector2 = w.screen_pos(game.hero_pos, 0.0)
	var g1 = w.ground_at(hs + v.normalized() * 120.0)
	if g1 == null:
		return Vector2.ZERO
	return (g1 - game.hero_pos).normalized()


## Смещение от героя до точки прицела (px мира) при перетаскивании; null — прицела нет.
func aim_offset():
	if skill_aim.is_empty() or not skill_aim.moved:
		return null
	var a = aim_ability(int(skill_aim.ab))
	if a == null or game.abil.aim_kind(a) == "":
		return null
	var v: Vector2 = ((skill_aim.p - skill_aim.p0) / AIM_R).limit_length(1.0)
	var d := world_dir(v)
	if d == Vector2.ZERO:
		return null
	var r: float = game.abil.aim_range(a)
	return d * r if game.abil.aim_kind(a) == "dir" else d * r * v.length()


## ПК: клавиша зажата — показываем прицел к курсору, отпустили — каст.
func key_down(i: int, key: int) -> void:
	if can_aim(i) and key_aim.is_empty() and skill_aim.is_empty():
		key_aim = {"ab": i, "key": key}
	else:
		press("ab%d" % i)


## Смещение до курсора мыши для клавиш (null — авто: нет прицела у умения или курсор не над землёй).
func key_offset(i: int):
	var a = aim_ability(i)
	if a == null or game.abil.aim_kind(a) == "" or main.world == null:
		return null
	var gp = main.world.ground_at(get_viewport().get_mouse_position())
	if gp == null:
		return null
	var off: Vector2 = gp - game.hero_pos
	var r: float = game.abil.aim_range(a)
	return off.normalized() * r if game.abil.aim_kind(a) == "dir" else off.limit_length(r)


func over_cancel() -> bool:
	return not skill_aim.is_empty() and skill_aim.moved and skill_aim.p.distance_to(cancel_c) <= CANCEL_R + 6


func release_aim() -> void:
	var sa: Dictionary = skill_aim
	var cancel := over_cancel()
	var off = aim_offset()
	skill_aim = {}
	if cancel:
		return
	if not sa.moved:
		tap_ability(int(sa.ab))   # быстрый тап — авто-прицел, как раньше
	elif off == null:
		game.cast(int(sa.ab))      # умение без прицела (вокруг себя): каст по отпусканию
	else:
		game.cast(int(sa.ab), off)


## Что рисовать на земле (overlay.gd): {kind, a, off, cancel} или пусто.
func aim_preview() -> Dictionary:
	if game == null or game.state != "play":
		skill_aim = {}
		key_aim = {}
		return {}
	var ab := -1
	var off = null
	if not skill_aim.is_empty() and skill_aim.moved:
		ab = int(skill_aim.ab)
		off = aim_offset()
	elif not key_aim.is_empty():
		ab = int(key_aim.ab)
		off = key_offset(ab)
	if ab < 0:
		return {}
	var a = aim_ability(ab)
	if a == null:
		return {}
	return {"a": a, "kind": game.abil.aim_kind(a), "off": off, "cancel": over_cancel(),
		"ready": game.abil.is_ready(a)}


## Палец на умении: кольцо хода и «ручка» под пальцем, над дугой — кнопка «Отмена».
func draw_aim_stick() -> void:
	if skill_aim.is_empty() or not skill_aim.moved:
		return
	var p0: Vector2 = skill_aim.p0
	var off: Vector2 = (skill_aim.p - p0).limit_length(AIM_R)
	var cancel := over_cancel()
	draw_circle(p0, AIM_R, Color(0.1, 0.08, 0.13, 0.3))
	draw_arc(p0, AIM_R, 0, TAU, 48, Color(GOLD, 0.5), 2, true)
	draw_circle(p0 + off, 30, Color(1.0, 0.35, 0.3, 0.5) if cancel else Color(GOLD, 0.55))
	draw_arc(p0 + off, 30, 0, TAU, 32, GOLD_HI, 2, true)
	# «Отмена»: увести палец сюда и отпустить
	var cc := cancel_c
	draw_circle(cc + Vector2(0, 3), CANCEL_R + 3, Color(0, 0, 0, 0.4))
	draw_circle(cc, CANCEL_R, Color(0.75, 0.18, 0.15, 0.95) if cancel else Color(0.22, 0.12, 0.14, 0.85))
	draw_arc(cc, CANCEL_R, 0, TAU, 40, Color(1, 0.6, 0.55) if cancel else Color(0.9, 0.45, 0.4, 0.8), 3, true)
	var k := CANCEL_R * 0.32
	draw_line(cc + Vector2(-k, -k), cc + Vector2(k, k), INK, 4, true)
	draw_line(cc + Vector2(-k, k), cc + Vector2(k, -k), INK, 4, true)
	draw_style_box(sbox(Color(0.05, 0.03, 0.08, 0.8), Color(0.9, 0.45, 0.4, 0.6), 1, 10), Rect2(cc + Vector2(-38, CANCEL_R + 6), Vector2(76, 22)))
	text_c(cc + Vector2(0, CANCEL_R + 22), "Отмена", 14, INK)


## Тап по умению: не изучено, но есть очко — изучить; иначе применить.
func tap_ability(i: int) -> void:
	var acts: Array = game.abil.active_list()
	if i < acts.size():
		var a: Dictionary = acts[i]
		if game.abil.rank(a) == 0 and game.abil.can_learn(a):
			game.learn(game.abil.list.find(a))
			return
		if game.abil.rank(a) == 0:
			show_banner("%s (с %d ур.): %s" % [a.name, game.abil.req_level(a, 1), a.get("desc", "")])
			return
	game.cast(i)


func hit(p: Vector2):
	# с конца: что нарисовано позже, то сверху (окно улучшения над служебными кнопками)
	for i in range(buttons.size() - 1, -1, -1):
		var b: Dictionary = buttons[i]
		if b.has("c"):
			if p.distance_to(b.c) <= b.r + 8:
				return b.id
		elif b.rect.grow(6).has_point(p):
			return b.id
	return null


func press(id: String) -> void:
	if main.picking:
		return
	if game.state != "play":
		if id == "restart":
			if main.coop:
				main.coop_again()
			else:
				main.start()
		elif id == "end_home":
			main.go_home()
		return
	if id == "fullscreen":
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.lmToggleFullscreen && window.lmToggleFullscreen()", true)
		return
	if id.begins_with("fx:"):
		var e := id.substr(3)
		fx_sel = "" if fx_sel == e else e
		fx_sel_ms = Time.get_ticks_msec()
		return
	if id == "help":
		help_page = "grow"
		help_open = not help_open
		menu_open = false
		apply_time()
		return
	if help_open:
		return
	if id.begins_with("it_"):
		# повторный тап по выбранной вещи снимает выбор (и подсветку сборки)
		item_sel = "" if item_sel == id.substr(3) and slot_sel < 0 else id.substr(3)
		slot_sel = -1
		return
	if id.begins_with("cat_"):
		shop_cat = id.substr(4)
		shop_scroll = 0
		return
	if id.begins_with("slot_"):
		slot_sel = int(id.substr(5))
		item_sel = ""
		shop_open = true
		shop_tab = "items"
		return
	match id:
		"ab0": tap_ability(0)
		"ab1": tap_ability(1)
		"ab2": tap_ability(2)
		"learn0": game.learn(0)
		"learn1": game.learn(1)
		"learn2": game.learn(2)
		"learn3": game.learn(3)
		"passive":
			for pa in game.abil.list:
				if pa.slot == "passive":
					if game.abil.rank(pa) == 0 and game.abil.can_learn(pa):
						game.learn(game.abil.list.find(pa))
					else:
						show_banner("%s: %s" % [pa.name, pa.get("desc", "")])
		"recall": game.recall()
		"key": game.key_use(game.local_slot)
		"shop":
			shop_open = not shop_open
			menu_open = false
			apply_time()
		"shop_close": shop_open = false
		"shop_up": shop_scroll -= 1
		"shop_down": shop_scroll += 1
		"tab_stats": shop_tab = "stats"
		"tab_items": shop_tab = "items"
		"inv":
			shop_open = true
			shop_tab = "items"
			menu_open = false
			apply_time()
		"item_buy":
			if item_sel != "":
				if game.item_block(item_sel) == game.SHOP_FAR:
					show_banner(game.SHOP_FAR)
				game.buy_item(item_sel)
		"item_sell":
			if slot_sel >= 0:
				if game.sell_block(slot_sel) != "":
					show_banner(game.sell_block(slot_sel))
				else:
					game.sell_item(slot_sel)
					slot_sel = -1
		"repair_0", "repair_1":
			var rb: String = game.repair_block(int(id.substr(7)))
			if rb != "":
				show_banner(rb)
			else:
				game.repair_lighthouse(int(id.substr(7)))
		"buy_power", "buy_agility", "buy_radiance":
			if not game.at_shop():
				show_banner(game.SHOP_FAR)
			else:
				game.facet(id.substr(4))
		"menu":
			menu_open = not menu_open
			confirm_id = ""
			shop_open = false
			apply_time()
		"menu_panel": pass
		"pause":
			if main.coop and main.session.is_host:
				game.paused = not game.paused
				menu_open = false
		"room_code":
			main.lobby.share_link()
			show_banner("Код комнаты %s: друг вводит его в «Войти по коду»" % main.session.code())
		"speed_1", "speed_2", "speed_4":
			if not main.coop:
				speed_i = {"speed_1": 0, "speed_2": 1, "speed_4": 2}[id]
		"sound":
			menu_open = false
			apply_time()
			open_sound()
		"shake_toggle":
			Settings.set_shake(not Settings.shake)
		"menu_help":
			menu_open = false
			help_page = "grow"
			help_open = true
			apply_time()
		"menu_skills":
			menu_open = false
			open_skills()
		"fullscreen_m":
			menu_open = false
			apply_time()
			if OS.has_feature("web"):
				JavaScriptBridge.eval("window.lmToggleFullscreen && window.lmToggleFullscreen()", true)
		"restart", "home":
			confirm_id = id
		"confirm_no":
			confirm_id = ""
		"restart_yes":
			confirm_id = ""
			menu_open = false
			apply_time()
			main.start()
		"home_yes":
			confirm_id = ""
			menu_open = false
			help_open = false
			main.go_home()


func open_skills() -> void:
	help_page = "skills"
	help_open = true
	menu_open = false
	shop_open = false
	release_attack()
	apply_time()


func release_attack() -> void:
	attack_index = -1
	if game != null:
		game.set_attack(false)


func toggle_auto_attack() -> void:
	auto_attack = not auto_attack
	if game != null:
		game.set_auto_attack(auto_attack)
	show_banner("Авто-атака включена" if auto_attack else "Авто-атака выключена (T — включить)")


## Время в одиночной игре: стоит, пока открыто меню или подсказка. В коопе время общее и не трогается.
func apply_time() -> void:
	if main.coop or game == null:
		return
	Engine.time_scale = 0.0 if (menu_open or help_open) else speed_steps[speed_i]


## Настройки звука живут в audio.gd (если он есть): открываем его окно.
func has_sound() -> bool:
	var au = main.get("audio")
	return au != null and is_instance_valid(au) and "panel_open" in au


## Кнопка-динамик из audio.gd не нужна: звук открывается из меню.
func hide_sound_button() -> void:
	var au = main.get("audio")
	if au != null and is_instance_valid(au) and "show_button" in au and au.show_button:
		au.show_button = false
		au.queue_redraw()


func open_sound() -> void:
	if has_sound():
		main.audio.panel_open = true
		main.audio.queue_redraw()


# ================= Отрисовка =================
# Стиль: тёмные резные панели с золотой каймой, как в классических RTS, но свои формы и цвета.

const GOLD := Color(0.86, 0.69, 0.36)
const GOLD_HI := Color(1.0, 0.88, 0.55)
const PANEL := Color(0.1, 0.08, 0.13, 0.9)
const PANEL_HI := Color(0.2, 0.15, 0.24, 0.95)
const INK := Color(0.96, 0.92, 0.84)
const MIST := Color(0.72, 0.42, 1.0)

var sb_cache := {}

static func q8(c: Color) -> Color:
	return Color(snappedf(c.r, 1.0 / 32.0), snappedf(c.g, 1.0 / 32.0), snappedf(c.b, 1.0 / 32.0), snappedf(c.a, 1.0 / 32.0))

func sbox(bg: Color, border: Color, bw: int, radius: int, shadow := 0, draw_center := true) -> StyleBoxFlat:
	# цвета округляем: мигающие кнопки и плавные полоски иначе плодили новый StyleBox каждый кадр
	# (за 5 минут — десятки тысяч объектов, на iPhone это память до вылета)
	bg = q8(bg)
	border = q8(border)
	var key := [bg, border, bw, radius, shadow, draw_center]
	if not sb_cache.has(key):
		if sb_cache.size() > 600:
			sb_cache.clear()
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.draw_center = draw_center
		sb.border_color = border
		sb.set_border_width_all(bw)
		sb.set_corner_radius_all(radius)
		if shadow > 0:
			sb.shadow_color = Color(0, 0, 0, 0.45)
			sb.shadow_size = shadow
		sb.anti_aliasing = true
		sb_cache[key] = sb
	return sb_cache[key]


## Новый вид HUD (dev): стекло и тонкая латунь, золото только у важного.
func v2() -> bool:
	return main.is_dev


func panel(r: Rect2, radius := 10, border := GOLD, bg := PANEL, bw := 2) -> void:
	if v2():
		var a: float = bg.a
		draw_style_box(sbox(Color(bg.r * 0.8, bg.g * 0.9, bg.b * 1.2, min(a, 0.72)), Color(border, 0.55 if bw <= 2 else 0.95), 1 if bw <= 2 else 2, radius, 4), r)
		return
	draw_style_box(sbox(bg, border, bw, radius, 6), r)
	# внутренний тонкий кант
	draw_style_box(sbox(Color.TRANSPARENT, Color(border, 0.25), 1, max(radius - 3, 0), 0, false), r.grow(-4))


## Подземелье: вместо полоски Маяка — босс рядом (имя, HP, режим) или подсказка про костры.
## Этаж 5: полоска демона, режим (невидим / виден / ярость), счёт жаровней и своё оглушение.
func draw_arena_bar(hp_r: Rect2, R: float, T: float) -> void:
	var gold_x := R - 58 - 300.0
	var lw: float = min(440.0, gold_x - 12 - (hp_r.end.x + 16))
	var lr := Rect2(clamp(get_viewport_rect().size.x / uk / 2 - lw / 2, hp_r.end.x + 16, gold_x - 12 - lw), T, lw, 70)
	var bs: int = game.arena_bs
	var inv: bool = (bs & 2) != 0
	var rage: bool = (bs & 4) != 0
	panel(lr, 14, Color(0.95, 0.4, 0.3) if rage else (GOLD_HI if inv else GOLD))
	var boss = game.dun_boss_near(game.local_hero().pos) if game.local_hero() else null
	text_c(Vector2(lr.get_center().x, T + 24), "Владыка Бездны", 19, GOLD_HI)
	var frac := 1.0
	if boss != null:
		frac = boss.hp / max(boss.max_hp, 1.0)
	gem_bar(Rect2(lr.position.x + 14, T + 34, lw - 28, 16), frac, Color(0.85, 0.25, 0.2) if rage else Color(0.8, 0.3, 0.25))
	var lit := 0
	for b in game.arena_braz:
		if b.lit:
			lit += 1
	var mode := "НЕВИДИМ И НЕУЯЗВИМ · жаровни %d/4: зажгите две напротив" % lit if inv else ("ВИДЕН · бейте!" if not rage else "ЯРОСТЬ · ВИДЕН")
	var me = game.local_hero()
	if me != null and me.stun_t > 0.0:
		mode = "ОГЛУШЁН"
	elif me != null and me.slow_t > 0.0:
		mode = "ЗАМЕДЛЕН"
	text_c(Vector2(lr.get_center().x, T + 66), mode, 13, Color(1.0, 0.9, 0.5) if inv else Color(1.0, 0.55, 0.4))


## Полоска яда / обморожения / замка склепа этажей 2–4 под названием этажа (данные модуля abyss_floors.gd).
func _abyss_meter(lr: Rect2, T: float) -> void:
	var info: Dictionary = game.abyss_run.hud_info(game.local_slot)
	if info.is_empty():
		return
	var r := Rect2(lr.position.x + 14, T + 76, lr.size.x - 28, 14)
	match String(info.kind):
		"poison":
			var f: float = clampf(float(info.frac), 0.0, 1.0)
			var low: bool = float(info.secs) < 30.0
			gem_bar(r, f, Color(0.9, 0.3, 0.2) if low else Color(0.45, 0.85, 0.3))
			text_c(Vector2(lr.get_center().x, T + 102), ("Яд: %d с, найдите источник" % int(info.secs)) if float(info.secs) > 0.0 else "Яд убивает! Источник!", 13, Color(0.7, 1.0, 0.5))
		"frost":
			var Sz := get_viewport_rect().size / uk
			var fr: float = clampf(float(info.frac), 0.0, 1.0)
			if info.frozen:
				draw_rect(Rect2(Vector2.ZERO, Sz), Color(0.55, 0.8, 1.0, 0.28))
			for k in 4:   # иней по краям экрана: слои от края внутрь, гуще по мере обморожения
				var th: float = (10.0 + 26.0 * k) * (0.4 + fr)
				var al: float = (0.5 if info.frozen else 0.55 * fr) / (1.0 + k)
				draw_rect(Rect2(0, 0, Sz.x, th), Color(0.75, 0.9, 1.0, al * 0.5))
				draw_rect(Rect2(0, Sz.y - th, Sz.x, th), Color(0.75, 0.9, 1.0, al * 0.5))
				draw_rect(Rect2(0, 0, th, Sz.y), Color(0.75, 0.9, 1.0, al * 0.5))
				draw_rect(Rect2(Sz.x - th, 0, th, Sz.y), Color(0.75, 0.9, 1.0, al * 0.5))
			gem_bar(r, clampf(float(info.frac), 0.0, 1.0), Color(0.45, 0.75, 1.0))
			text_c(Vector2(lr.get_center().x, T + 102), "Заморожен! Нужен союзник рядом" if info.frozen else "Обморожение: держитесь вместе и у огня", 13, Color(0.75, 0.9, 1.0))
		"vampire":
			text_c(Vector2(lr.get_center().x, T + 90), "Склеп открыт" if info.open else "Склеп закрыт: рычаги", 13, Color(1.0, 0.8, 0.5))


func draw_boss_bar(hp_r: Rect2, R: float, T: float) -> void:
	var gold_x := R - 58 - 300.0
	var lw: float = min(440.0, gold_x - 12 - (hp_r.end.x + 16))
	var lr := Rect2(clamp(get_viewport_rect().size.x / uk / 2 - lw / 2, hp_r.end.x + 16, gold_x - 12 - lw), T, lw, 70)
	var me = game.local_hero()
	var boss = game.dun_boss_near(me.pos) if me else null
	var inv: bool = (game.dun_bs & 1) != 0
	var rage: bool = (game.dun_bs & 2) != 0
	panel(lr, 14, Color(0.95, 0.4, 0.3) if rage else (GOLD_HI if inv else GOLD))
	if game.abyss_floor > 0:   # Спуск в Бездну: название этажа вместо счёта боссов подземелья; имя босса — из настроек этажа
		var ab: Dictionary = game.abyss_run.cfg
		_abyss_meter(lr, T)
		if boss == null:
			text_c(Vector2(lr.get_center().x, T + 40), "Бездна · этаж %d: %s" % [game.abyss_floor, String(ab.get("name", ""))], 17, INK)
			return
		var bname := String(ab.get("key_boss", {}).get("name", "Хозяин этажа"))
		text_c(Vector2(lr.get_center().x, T + 24), bname, 19, GOLD_HI)
		gem_bar(Rect2(lr.position.x + 14, T + 34, lw - 28, 16), boss.hp / max(boss.max_hp, 1.0), Color(0.8, 0.3, 0.25))
		text_c(Vector2(lr.get_center().x, T + 47), "%d%%" % int(ceil(100.0 * boss.hp / max(boss.max_hp, 1.0))) if game.net_role == "guest" else "%d / %d" % [int(boss.hp), int(boss.max_hp)], 12, INK)
		return
	if boss == null:
		var rooms: int = game.dun_cleared
		var msg := "Подземелье · боссов повержено %d из %d" % [rooms, game.DUN_ROOMS]
		if rooms >= game.DUN_ROOMS:
			msg = "Все боссы повержены: к порталу!"
		text_c(Vector2(lr.get_center().x, T + 40), msg, 17, INK)
		return
	var room: int = clampi(int((boss.pos.x - game.DUN_X0) / game.DUN_PERIOD), 0, game.DUN_ROOMS - 1)
	var nm: String = String(game.C_dun.rooms[room].boss.name)
	var rs: String = String(game.C_dun.rooms[room].boss.get("resist", ""))
	if rs != "":
		nm += " · стойкий к %s" % String(game.C_dun.elem_names.get(rs, rs))
	text_c(Vector2(lr.get_center().x, T + 24), nm, 19, GOLD_HI)
	var col := Color(0.85, 0.25, 0.2) if rage else (Color(0.95, 0.85, 0.4) if inv else Color(0.8, 0.3, 0.25))
	gem_bar(Rect2(lr.position.x + 14, T + 34, lw - 28, 16), boss.hp / max(boss.max_hp, 1.0), col)
	var hp_txt: String = "%d / %d" % [int(boss.hp), int(boss.max_hp)]
	if game.net_role == "guest":  # у гостя HP из снимка 0..255, не настоящие числа
		hp_txt = "%d%%" % int(ceil(100.0 * boss.hp / max(boss.max_hp, 1.0)))
	text_c(Vector2(lr.get_center().x, T + 47), hp_txt, 12, INK)
	var mode := ""
	if (game.dun_bs & 4) != 0:
		mode = "ЯРОСТЬ · ДЫМ: −5% здоровья/с, лечение выкл."
	elif inv:
		mode = "НЕУЯЗВИМ"
	elif rage:
		mode = "В ЯРОСТИ"
	if mode != "":
		text_c(Vector2(lr.get_center().x, T + 66), mode, 14, Color(1.0, 0.9, 0.5) if inv else Color(1.0, 0.5, 0.4))


func gem_bar(r: Rect2, v: float, col: Color, back := Color(0.05, 0.04, 0.07)) -> void:
	draw_style_box(sbox(back, Color(GOLD, 0.35 if v2() else 0.8), 1 if v2() else 2, int(r.size.y / 2)), r)
	var w: float = (r.size.x - 6) * clamp(v, 0.0, 1.0)
	if w > 2:
		draw_style_box(sbox(col, col, 0, int((r.size.y - 6) / 2)), Rect2(r.position + Vector2(3, 3), Vector2(w, r.size.y - 6)))
		draw_style_box(sbox(Color(1, 1, 1, 0.22), Color(1, 1, 1, 0.22), 0, int((r.size.y - 6) / 4)), Rect2(r.position + Vector2(5, 4), Vector2(max(w - 4, 0), (r.size.y - 6) * 0.35)))


## Отступы от краёв: базовые + вырезы и закругления экрана (safe area из CSS env()).
const EDGE := 28.0       # от левого/правого края
const EDGE_B := 22.0     # от нижнего края
const EDGE_T := 12.0     # от верхнего края
var ins := {"l": 0.0, "r": 0.0, "t": 0.0, "b": 0.0}
var ins_t := 0.0
var fs_supported := false
var help_open := false
var help_page := "grow"   # grow — «Как растёт герой», skills — описания умений
var skill_hold := {}      # палец на умении: держать 0,55 с без движения — открыть описания
## Прицел умения как в MOBA: зажал кнопку и тянешь — на земле индикатор (линия, конус, круг),
## отпустил — каст туда; быстрый тап — авто-прицел; отпустил над «Отмена» — ничего.
## {"i": палец, "ab": 0..2, "p0": где нажал, "p": где палец, "moved": bool}
var skill_aim := {}
var cancel_c := Vector2.ZERO
var preview_aim := []
var key_aim := {}          # ПК: клавиша умения зажата — тот же индикатор к курсору, каст по отпусканию
const AIM_DEAD := 16.0     # сдвиг пальца (ед. HUD), после которого включается прицел
const AIM_R := 120.0       # ход пальца до края дальности
const CANCEL_R := 42.0

const STAT_COL := {"power": Color(0.95, 0.45, 0.35), "agility": Color(0.45, 0.9, 0.5), "radiance": Color(0.55, 0.75, 1.0), "all": Color(1.0, 0.88, 0.55)}


var fake_ins := {}
var fx_sel := ""        # открытая подсказка эффекта (id) или "+more"
var fx_preview := ""    # превью: --fx-tip=id
var fx_sel_ms := 0      # когда открыли: сама закрывается через FX_TIP_MS
var fx_max := {}        # id эффекта -> полная длительность (для кольца-таймера)
var fx_last := {}       # id -> прошлый остаток (новый каст — длительность заново)
var fx_icons := {}      # id -> центр иконки (подсказка встаёт под ней)
var fx_hidden: Array = []  # не влезли в ряд: в подсказке «+N»
const FX_CELL := 44.0
const FX_R := 18.0
const FX_TIP_MS := 6000
var cd_prev := {}       # прошлый остаток кулдауна по кнопке: ловим момент готовности
var ready_flash := {}   # кнопка -> мс, когда умение стало готово (вспышка)
## Масштаб всего HUD: на телефоне кнопки крупнее (по плейтесту «всё очень мелкое»). HUD рисуется
## в своих координатах S = экран / uk, ввод переводится в них же в _input.
var uk := 1.0
var css_short := 0.0    # короткая сторона экрана в CSS px (≈ 1/160 дюйма), из браузера или по dpi
## Масштаб по физическому размеру: кнопка умения ≈ UI_TARGET/короткая сторона… → ≈ 62 CSS px ≈ 10 мм,
## атака ≈ 13 мм, на любом телефоне одинаково. Маленький Android крупнее, большой телефон и планшет мельче.
const UI_TARGET := 430.0


func calc_uk() -> float:
	if main == null:
		return 1.0
	if main.ui_scale > 0.0:
		return main.ui_scale
	var cs: float = main.css_h_arg if main.css_h_arg > 0.0 else css_short
	if not main.mobile or cs <= 0.0:
		return 1.0
	var k: float = clamp(UI_TARGET / cs, 0.8, 1.2)
	# на узких экранах (16:9) ширина HUD не меньше 1150, иначе панели наезжают друг на друга
	return min(k, max(get_viewport_rect().size.x / 1150.0, 0.8))

func update_insets() -> void:
	if OS.has_feature("web"):
		css_short = float(JavaScriptBridge.eval("Math.min(innerWidth, innerHeight)", true))
	else:
		var ws0 := DisplayServer.window_get_size()
		css_short = min(ws0.x, ws0.y) * 160.0 / max(float(DisplayServer.screen_get_dpi()), 1.0)
	if not fake_ins.is_empty():
		ins = fake_ins
		return
	if not OS.has_feature("web"):
		var sa := DisplayServer.get_display_safe_area()
		var ws := DisplayServer.window_get_size()
		if sa.size.x <= 0 or ws.x <= 0:
			return
		var k0: float = get_viewport_rect().size.x / float(ws.x)
		ins = {"l": sa.position.x * k0, "t": sa.position.y * k0, "r": max(0.0, ws.x - sa.end.x) * k0, "b": max(0.0, ws.y - sa.end.y) * k0}
		return
	var js := "window.lmInsets ? window.lmInsets() : \"\""
	var r = JavaScriptBridge.eval(js, true)
	if r == null:
		return
	var v := String(r).split(",")
	if v.size() < 6:
		return
	var k: float = get_viewport_rect().size.x / max(float(v[4]), 1.0)
	ins = {"l": float(v[0]) * k, "r": float(v[1]) * k, "t": float(v[2]) * k, "b": float(v[3]) * k}
	fs_supported = v[5] == "1"


func _draw() -> void:
	Prof.begin("hud.draw")
	tq.clear()
	_draw_p()
	flush_text()
	Prof.end("hud.draw")


func _draw_p() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(uk, uk))
	var S := get_viewport_rect().size / uk
	buttons.clear()
	if game == null:
		return
	if S.x < S.y:
		draw_rect(Rect2(Vector2.ZERO, S), Color(0, 0, 0, 0.85))
		text_c(S / 2, "Поверните телефон горизонтально", 34, Color.WHITE)
		return
	var L: float = ins.l / uk + EDGE
	var R: float = S.x - ins.r / uk - EDGE
	var T: float = ins.t / uk + EDGE_T
	var B: float = S.y - ins.b / uk - EDGE_B

	# --- Слева сверху: Смотритель (тап — подсказка по прокачке) ---
	var hp_r := Rect2(L, T, 300 if v2() else 350, 88 if v2() else 100)
	panel(hp_r, 14)
	buttons.append({"id": "help", "rect": hp_r})
	var pc := hp_r.position + Vector2(46, 44 if v2() else 48)
	draw_circle(pc, 38, Color(0.05, 0.04, 0.07))
	draw_circle(pc, 34, Color(0.22, 0.32, 0.3) if main.hero_key == "signal" else Color(0.35, 0.22, 0.16))
	portrait(pc, main.hero_key)
	draw_arc(pc, 38, 0, TAU, 48, GOLD, 3, true)
	# уровень в медальоне
	draw_circle(pc + Vector2(26, 26), 15, Color(0.12, 0.09, 0.15))
	draw_arc(pc + Vector2(26, 26), 15, 0, TAU, 32, GOLD_HI, 2, true)
	text_c(pc + Vector2(26, 33), str(game.level), 18, GOLD_HI)
	var x0 := hp_r.position.x + 94
	var rt_only := v2()
	var bw_: float = 190.0 if rt_only else 214.0
	# строка имени: справа счётчик возрождений/крестов, имя ужимается, чтобы не наезжать на него
	var nm := String(game.C_hero.get("name", "Смотритель"))
	var rt := ""
	var rt_col := INK
	if game.respawn_limited():
		var fl: int = game.free_respawns_left()
		var cr: int = max(0, int(game.d.get("revive", 0)) - game.revives_used)
		rt = "Возр. %d · Крест %d" % [fl, cr]
		if fl <= 0 and cr <= 0:
			rt_col = Color(1.0, 0.45, 0.4)
	var rt_w: float = font.get_string_size(rt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x if rt != "" else 0.0
	var nm_max: float = 214.0 - rt_w - (10.0 if rt != "" else 0.0)
	var nm_fs := 20
	while nm_fs > 12 and font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, nm_fs).x > nm_max:
		nm_fs -= 1
	if rt_only:
		fit_text(Vector2(x0, T + 21), nm, 16, GOLD_HI, 150.0)
		if rt != "":
			text(Vector2(x0, T + 80), rt, 13, rt_col)
	else:
		text(Vector2(x0, T + 26), nm, nm_fs, GOLD_HI)
		if rt != "":
			text(Vector2(x0 + 214.0 - rt_w, T + 26), rt, 13, rt_col)
	var hp_v: float = 0.0 if game.hero_dead > 0 else game.hero_hp / game.d.max_hp
	gem_bar(Rect2(x0, T + (30 if rt_only else 34), bw_, 26 if rt_only else 20), hp_v, Color(0.3, 0.85, 0.35))
	var hp_txt := ("пал · нужен крест" if game.hero_dead > 9000 else "пал · %d с" % int(ceil(game.hero_dead))) if game.hero_dead > 0 else "%d / %d" % [int(game.hero_hp), int(game.d.max_hp)]
	text_c(Vector2(x0 + bw_ / 2, T + (50 if rt_only else 50)), hp_txt, 16 if rt_only else 14, INK)
	var xp_v: float = float(game.xp) / max(game.xp_needed(), 1)
	gem_bar(Rect2(x0, T + (62 if rt_only else 58), bw_, 8 if rt_only else 10), xp_v, Color(0.55, 0.75, 1.0))
	var main_stat := String(game.C_hero.get("main_stat", "power"))
	var sx := x0
	for st in ([] if rt_only else ["power", "agility", "radiance"]):
		sx += stat_pill(Vector2(sx, T + 74), st, int(game.eff_stats()[st]), st == main_stat) + 6
	# значок «?» — подсказка, что сюда можно нажать
	var qc := Vector2(hp_r.end.x - 20, T + 16) if rt_only else Vector2(hp_r.end.x - 4, T + 4)
	draw_circle(qc, 13, Color(0.12, 0.09, 0.15))
	draw_arc(qc, 13, 0, TAU, 32, GOLD_HI, 2, true)
	text_c(qc + Vector2(0, 6), "?", 17, GOLD_HI)

	# --- Вещи героя под панелью (тап — лавка) ---
	var nsl := int(game.C_items.slots)
	for i in nsl:
		var sr := Rect2(L + i * 44, T + (96 if v2() else 108), 40, 40)
		buttons.append({"id": "inv", "rect": sr})
		item_tile(sr, game.items[i] if i < game.items.size() else "", false)
	if game.amber > 0:
		icon_tex("amber", Vector2(L + nsl * 44 + 14, T + (116 if v2() else 128)), 24, Color(1.0, 0.65, 0.2))
		text(Vector2(L + nsl * 44 + 28, T + (123 if v2() else 135)), str(game.amber), 18, Color(1.0, 0.75, 0.35))
	# Баффы и дебафы своего героя: иконки в ряд справа от вещей, тап — подсказка
	var me = game.local_hero()
	var fx_x: float = L + nsl * 44 + (74 if game.amber > 0 else 10)
	fx_x = draw_effects(me, fx_x, T + (96 if v2() else 108), R - (420.0 if me and me.dark >= 1.0 else 60.0))
	# Тьма своего героя: видна, только когда копится (вне света Маяка)
	if me and me.dark >= 1.0:
		var dx: float = fx_x
		var lvl: int = game.dark_level(me)
		var dt: Dictionary = game.dark_tier(me)
		var tip := "Тьма · вернись в свет"
		if dt.has("strike_pct"):
			tip = "тени бьют, умения −%d%%" % int(round((1.0 - float(dt.get("spell_mult", 1.0))) * 100))
		elif lvl > 0:
			tip = "урон по тебе +%d%%" % int(round(float(dt.get("dmg_taken", 0.0)) * 100))
		# плашка по ширине подписи: текст не вылезает за рамку
		var tw: float = font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var dr := Rect2(dx, T + 110, max(170.0, 34.0 + tw + 14.0), 40)
		panel(dr, 10, MIST)
		draw_circle(dr.position + Vector2(17, 20), 10, Color(0.75, 0.6, 1.0))
		draw_circle(dr.position + Vector2(22, 16), 9, Color(0.05, 0.03, 0.09))
		gem_bar(Rect2(dr.position.x + 34, T + 116, dr.size.x - 46, 12), me.dark / 100.0, Color(0.55, 0.3, 0.95))
		text(Vector2(dr.position.x + 34, T + 143), tip, 13, Color(0.85, 0.78, 1.0) if lvl < 3 else Color(1.0, 0.6, 0.85))

	# --- Союзники: имя-портрет и полоска здоровья, видны всем (Светоносице особенно нужны) ---
	var ay: float = T + (144.0 if v2() else 156.0)
	for oh in game.heroes:
		if oh == me:
			continue
		var amx: float = max(float(oh.d.get("max_hp", 1.0)) if oh.d is Dictionary else 1.0, 1.0)
		var av: float = 0.0 if oh.dead > 0.0 else clampf(oh.hp / amx, 0.0, 1.0)
		var ar := Rect2(L, ay, 236, 36)
		panel(ar, 10)
		var ac := ar.position + Vector2(20, 18)
		draw_circle(ac, 16, Color(0.05, 0.04, 0.07))
		portrait(ac, String(oh.key), 0.45)
		draw_arc(ac, 16, 0, TAU, 28, GOLD, 2, true)
		gem_bar(Rect2(L + 44, ay + 8, 184, 20), av, Color(0.3, 0.85, 0.35) if av > 0.35 else Color(0.9, 0.35, 0.3))
		text_c(Vector2(L + 136, ay + 24), "пал · %d с" % int(ceil(oh.dead)) if oh.dead > 0.0 else "%d / %d" % [int(oh.hp), int(amx)], 13, INK)
		ay += 42

	# --- Центр: в подземелье босс (имя, HP, режим), иначе Свет Маяка ---
	if game.arena_on:
		draw_arena_bar(hp_r, R, T)
	elif game.dungeon:
		draw_boss_bar(hp_r, R, T)
	else:
		var ratio: float = clamp(game.light / game.light_max, 0, 1)
		# между панелью героя и баром золота (на узких экранах бар сжимается)
		var gold_x := R - 58 - 300.0
		var lw: float = min(380.0, gold_x - 12 - (hp_r.end.x + 16))
		var lim: float = gold_x - 12
		if v2() and shop_open and shop_tab != "items":
			lim = min(lim, R - 540 - 12)
			lw = min(lw, lim - (hp_r.end.x + 16))
		var lr := Rect2(clamp(S.x / 2 - lw / 2, hp_r.end.x + 16, lim - lw), T, lw, 70)
		panel(lr, 35 if v2() else 14, MIST if game.storm else GOLD, PANEL, 3 if v2() else 2)
		lighthouse_icon(Vector2(lr.position.x + 30, T + 34), ratio)
		gem_bar(Rect2(lr.position.x + 56, T + 12, lw - 72, 22), ratio, Color(1.0, 0.8, 0.35) if not game.storm else Color(0.85, 0.45, 1.0))
		text_c(Vector2(lr.position.x + 56 + (lw - 72) / 2, T + 29), "%d" % int(game.light), 18 if v2() else 15, Color(0.15, 0.08, 0.02) if ratio > 0.5 else INK)
		var to_wave: float = game.next_wave_at - game.time
		var sub := "%s · угроза %d · волна %d через %s" % [game.fmt_time(game.time), game.tier, game.wave_n + 1, game.fmt_time(ceil(to_wave))]
		if game.storm:
			sub = "ШТОРМ · погасите гнездо до %s" % game.fmt_time(game.C_tl.storm_deadline)
		var wme = game.local_hero()
		var wb: int = wme.slot if wme else 0
		if game.wing_open[wb]:
			# крыло открыто: цель — костёр в конце тёмного пути
			if game.fire[wb] >= 1.0:
				sub = "Костёр горит · ждём остальных"
			elif game.shadow_state[wb] == 1:
				sub = "Тень · победи её, и костёр загорится"
			else:
				sub = "Тёмный путь · зажги костёр в конце" if not game.torch_lit[wb] else "Факел горит · дальше костёр"
		text_c(Vector2(lr.position.x + 56 + (lw - 72) / 2, T + 58), sub, 18 if v2() else 16, MIST.lightened(0.4) if game.storm else INK)
		# Тень своего крыла: полоса здоровья под Маяком; щит во тьме — серая рамка, на свету — яркая
		for su in game.enemies:
			if su.kind == "shadow" and su.bridge == wb:
				var exposed: bool = game.shadow_exposed(su)
				var srr := Rect2(lr.position.x, T + 76, lw, 34)
				panel(srr, 10, MIST if exposed else Color(0.4, 0.38, 0.45))
				text(Vector2(srr.position.x + 12, T + 99), "Тень", 16, MIST.lightened(0.3))
				gem_bar(Rect2(srr.position.x + 60, T + 85, lw - 72, 16), su.hp / max(su.max_hp, 1.0), Color(0.6, 0.25, 0.95) if exposed else Color(0.35, 0.3, 0.45))
				if not exposed:
					text_c(Vector2(srr.position.x + 60 + (lw - 72) / 2, T + 98), "щит · нужен свет", 12, INK)
				break

	# --- Справа сверху: золото и служебные кнопки ---
	var top_w := 300.0 if (not v2() or can_upgrade() or shop_open) else 180.0
	var mb := Rect2(R - 50, T, 50, 46)
	var gr := Rect2(mb.position.x - 8 - top_w, T, top_w, 46)
	draw_gold_bar(gr)
	# одна кнопка меню вместо скорости, паузы и «Заново»
	buttons.append({"id": "menu", "rect": mb})
	panel(mb, 12, GOLD_HI if menu_open else GOLD, PANEL_HI if menu_open else PANEL, 2)
	for k in 3:
		var ly := mb.position.y + 15 + k * 8
		draw_line(Vector2(mb.position.x + 14, ly), Vector2(mb.end.x - 14, ly), INK, 3, true)
	if not main.coop and speed_i > 0:
		# напоминание, что включена перемотка
		var sr := Rect2(gr.position.x - 52, T + 8, 44, 30)
		draw_style_box(sbox(Color(0.45, 0.33, 0.12, 0.95), GOLD_HI, 1, 15), sr)
		text_c(sr.get_center() + Vector2(0, 6), "x%d" % int(speed_steps[speed_i]), 16, INK)

	# --- Стик ---
	if joy_index >= 0:
		draw_circle(joy_base, JOY_R, Color(0.1, 0.08, 0.13, 0.35))
		draw_arc(joy_base, JOY_R, 0, TAU, 48, Color(GOLD, 0.6), 3, true)
		draw_circle(joy_knob, 34, Color(GOLD, 0.45))
		draw_arc(joy_knob, 34, 0, TAU, 32, GOLD_HI, 2, true)
	else:
		var hb := Vector2(L + 130, B - 120)
		draw_arc(hb, JOY_R, 0, TAU, 48, Color(GOLD, 0.25), 2, true)
		draw_circle(hb, 30, Color(GOLD, 0.12))

	# --- Раскладка как в мобильных MOBA: ульта в углу, умения дугой вокруг неё,
	# ряд действий внизу левее дуги: «К Маяку» и пассивка (над рядом свободно для «+»).
	# Очки навыков: на умении, которое можно изучить или поднять, горит «+» (тап по нему тратит очко).
	var C := Vector2(R - 70, B - 76)
	atk_c = C
	# кнопки атаки нет (авто-атака всегда): в углу ульта, умения дугой вокруг неё
	var ab_l = game.abil
	var acts: Array = ab_l.active_list()
	var spots := [[C + arc_pt(160, 180), 52.0], [C + arc_pt(165, 115), 52.0], [C, 56.0]]
	for i in min(acts.size(), 3):
		var ab: Dictionary = acts[i]
		var li: int = ab_l.list.find(ab)
		var rk: int = ab_l.rank(ab)
		var can: bool = ab_l.can_learn(ab)
		var locked: int = 0 if rk > 0 or can else ab_l.req_level(ab, 1)
		if i == 2:
			ult_ring(spots[i][0], spots[i][1], rk > 0)
		ability("ab%d" % i, spots[i][0], spots[i][1], ab.name, ab_l.cd_left.get(ab.id, 0.0), ab_l.cooldown(ab), String(ab.get("icon", ab.type)), locked, rk, ab_l.max_rank(ab), "learn%d" % li if can else "")
	for li in ab_l.list.size():
		var pa: Dictionary = ab_l.list[li]
		if pa.slot != "passive":
			continue
		var prk: int = ab_l.rank(pa)
		var pcan: bool = ab_l.can_learn(pa)
		ability("passive", Vector2(spots[0][0].x - 118, B - 46), 32.0, pa.name, 0.0, 0.0, String(pa.get("icon", pa.type)), 0 if prk > 0 or pcan else ab_l.req_level(pa, 1), prk, ab_l.max_rank(pa), "learn%d" % li if pcan else "", true)
	# ряд действий
	# «К Маяку» — внизу по центру (просьба пользователя 2026-12-09: слева сверху под панелью будут бары союзников), кулдаун как у умений
	if not game.dungeon:
		ability("recall", Vector2(S.x / 2.0, B - 62), 38, "К Маяку", game.recall_cd_left, float(game.C_hero.recall_cooldown), "recall", 0, 1)
	draw_key_button(S, B)
	for lb in learn_badges:
		learn_badge(lb[0], lb[1], lb[2])
	learn_badges.clear()
	if ab_l.points > 0 and ab_l.any_learnable():
		if v2():
			var pr3 := Rect2(C + Vector2(-292, -318), Vector2(128, 36))
			panel(pr3, 18, GOLD_HI, PANEL, 3)
			text_c(pr3.get_center() + Vector2(0, 6), "+%d очков" % ab_l.points, 18, GOLD_HI)
		else:
			text_c(C + Vector2(-150, -300), "Очки навыков: %d" % ab_l.points, 18, GOLD_HI)
	cancel_c = C + Vector2(10, -270)
	draw_aim_stick()

	# --- Подсказка эффекта (тап по иконке баффа) ---
	flush_text()   # слой поверх: надписи нижнего слоя не должны лечь сверху
	draw_effect_tip(me, S)

	# --- Меню под кнопкой ---
	flush_text()   # слой поверх: надписи нижнего слоя не должны лечь сверху
	if menu_open and game.state == "play" and not main.picking:
		draw_menu(Rect2(R - 300, T + 54, 300, B - T - 54))
	else:
		menu_open = false

	# --- Окно «Улучшить» под баром с золотом ---
	flush_text()   # слой поверх: надписи нижнего слоя не должны лечь сверху
	if shop_open and game.state == "play" and not main.picking:
		if shop_tab == "items":
			var sw: float = min(R - L + EDGE * 0.5, 1060.0)
			draw_shop(Rect2(R - sw, T + 54, sw, min(640.0, B - T - 54 + EDGE_B * 0.5)), main_stat)
		else:
			draw_shop(Rect2(R - 540, T + 54, 540, 482), main_stat)
	else:
		shop_open = false
		# при повторном заходе в лавку выбор вещи снят
		item_sel = ""
		slot_sel = -1
		shop_cat = "rec"
		shop_scroll = 0

	# --- Баннер ---
	flush_text()   # слой поверх: надписи нижнего слоя не должны лечь сверху
	if banner_t > 0:
		var a: float = clamp(banner_t, 0, 1)
		var bw := font.get_string_size(banner, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 80
		var br := Rect2(S.x / 2 - bw / 2, T + 160, bw, 44)
		panel(br, 22, Color(GOLD, a), Color(0.1, 0.06, 0.14, 0.85 * a))
		text_c(Vector2(S.x / 2, T + 189), banner, 22, Color(INK, a))

	if not game.dungeon:   # герой в своём портале: понятно, что всё верно, ждём остальных
		var me2 = game.local_hero()
		if me2 and me2.dead <= 0.0 and game.has_key(me2) and me2.pos.distance_to(game.portal_pos(me2.slot)) < game.PORTAL_R:
			var pcn: Array = game.portal_counts()
			var pm: String = "Портал откроется… " if pcn[0] >= pcn[1] else "Ты в портале · ждём остальных: %d из %d" % [pcn[0], pcn[1]]
			var pw: float = font.get_string_size(pm, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 60
			var pr2 := Rect2(S.x / 2 - pw / 2, T + 214, pw, 40)
			panel(pr2, 20, GOLD_HI, Color(0.1, 0.06, 0.14, 0.88))
			text_c(Vector2(S.x / 2, T + 241), pm, 20, GOLD_HI)

	if cover_t > 0:
		var ca: float = clamp(cover_t / 0.7, 0.0, 1.0)
		draw_rect(Rect2(Vector2.ZERO, S), Color(0.03, 0.02, 0.06, ca))
		if cover_tex:
			draw_texture_rect(cover_tex, Rect2(Vector2.ZERO, S), false, Color(1, 1, 1, 0.35 * ca))
		flush_text()
		text_c(Vector2(S.x / 2, S.y / 2), "Спуск во тьму…", 28, Color(INK, ca))
		flush_text()

	if game.paused and game.state == "play":
		var pr := Rect2(S.x / 2 - 150, T + 100, 300, 44)
		panel(pr, 22, GOLD_HI, Color(0.1, 0.06, 0.14, 0.9))
		text_c(Vector2(S.x / 2, T + 129), "Пауза: хост остановил игру" if main.coop and not main.session.is_host else "Пауза", 20, INK)

	# --- Выбор героя: экран в lobby.gd (общий для соло и коопа) ---
	if main.picking:
		return

	# --- Подсказка по прокачке ---
	flush_text()   # слой поверх: надписи нижнего слоя не должны лечь сверху
	if help_open:
		if help_page == "skills":
			draw_skills(S)
		else:
			draw_help(S, main_stat)
		return

	# --- Конец забега ---
	flush_text()   # слой поверх: надписи нижнего слоя не должны лечь сверху
	if game.state != "play" and not game.end_stats.is_empty():
		draw_end_awards(S)
	elif game.state != "play":
		draw_rect(Rect2(Vector2.ZERO, S), Color(0.04, 0.02, 0.07, 0.72))
		var win: bool = game.state == "win"
		var er := Rect2(S.x / 2 - 300, S.y / 2 - 140, 600, 290)
		panel(er, 18, GOLD if win else MIST)
		text_c(Vector2(S.x / 2, S.y / 2 - 70), "ПОБЕДА" if win else "МАЯК ПОГАС", 52, GOLD_HI if win else MIST.lightened(0.3))
		text_c(Vector2(S.x / 2, S.y / 2 - 22), game.end_reason, 22, INK)
		text_c(Vector2(S.x / 2, S.y / 2 + 14), "Время %s   Убийств %d   Уровень %d" % [game.fmt_time(game.time), game.kills, game.level], 18, Color(0.8, 0.78, 0.88))
		big_btn("restart", Rect2(S.x / 2 - 250, S.y / 2 + 50, 240, 60), "В лобби" if main.coop else "Ещё раз", true)
		big_btn("end_home", Rect2(S.x / 2 + 10, S.y / 2 + 50, 240, 60), "На главную", false)


## Номинации: [заголовок, кто, подколка]. Соло — личные строки про одного героя.
func end_awards(es: Array, win: bool) -> Array:
	var out := []
	if es.size() == 1:
		var e: Dictionary = es[0]
		out.append(["Твари", "убито %d" % e.kills, "Мог бы и больше, но и так неплохо." if e.kills > 0 else "Ни одной. Они, кажется, обиделись."])
		if e.boss > 0:
			out.append(["Вожаки и боссы", "урона %d" % e.boss, "Вожаки передают, что им было больно. Немного."])
		out.append(["Принято урона", str(e.taken), "Спина у Смотрителя крепкая, броня — как получится."])
		out.append(["Смерти", "%d раз" % e.deaths if e.deaths > 0 else "ни одной", "Маяк плакал, но ждал." if e.deaths > 0 else "Бессмертный. Или просто осторожный."])
		out.append(["Ремонт Маяка", "вернул %d света" % e.repair if e.repair > 0 else "не чинил", "Маяк сказал спасибо." if e.repair > 0 else "Маяк гаснет — это же художественно."])
		out.append(["Вещи", "%d из %d слотов" % [e.items, e.slots], "Полный комплект, как в лавке мечты." if e.items >= e.slots else "Слоты пустуют: золото берегли или забыли?"])
		out.append(["Вложился в статы", "линз: %d" % e.lenses, "Вкладывался в себя, как положено." if e.lenses > 0 else "Статы? Не, не слышал."])
		return out
	var best := func(key: String) -> int:
		var bi := -1
		var bv := 0
		for i in es.size():
			if int(es[i][key]) > bv:
				bv = int(es[i][key])
				bi = i
		return bi
	var nm := func(i: int) -> String: return String(es[i].name)
	var i: int = best.call("boss")
	if i >= 0:
		out.append(["Гроза вожаков", nm.call(i), "Боссы обижены. Лично."])
	i = best.call("kills")
	if i >= 0:
		out.append(["Истребитель тварей", "%s · %d" % [nm.call(i), es[i].kills], "Остальные, наверное, любовались пейзажем."])
	i = best.call("taken")
	if i >= 0:
		out.append(["Живая мишень", nm.call(i), "Принял урон за всю команду."])
	i = best.call("deaths")
	if i >= 0:
		out.append(["Чаще всех падал", "%s · %d раз" % [nm.call(i), es[i].deaths], "Возрождаться — тоже искусство."])
	else:
		out.append(["Никто не умер", "вся команда", "Подозрительно. Мы проверим."])
	i = best.call("repair")
	if i >= 0:
		out.append(["Хранитель огня", nm.call(i), "Пока остальные дрались, этот чинил."])
	else:
		out.append(["Ремонт Маяка", "никто", "Чинить Маяк — не царское дело."])
	i = best.call("lenses")
	if i >= 0:
		out.append(["Вложился в статы", "%s · линз %d" % [nm.call(i), es[i].lenses], "Инвестиции в себя окупаются. Иногда."])
	var full := []
	for e in es:
		if e.items >= e.slots:
			full.append(String(e.name))
	if not full.is_empty():
		out.append(["Барахольщик", ", ".join(full), "Все шесть слотов забиты. Карманы трещат."])
	return out


## Перенос строки по ширине (по словам).
func end_wrap(s: String, fs: int, w: float) -> Array:
	var out := []
	var cur := ""
	for wd in s.split(" "):
		var t: String = wd if cur == "" else cur + " " + wd
		if cur != "" and font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			out.append(cur)
			cur = wd
		else:
			cur = t
	if cur != "":
		out.append(cur)
	return out


func draw_end_awards(S: Vector2) -> void:
	var win: bool = game.state == "win"
	draw_rect(Rect2(Vector2.ZERO, S), Color(0.04, 0.02, 0.07, 0.82))
	var W: float = min(S.x - 24, 820.0)
	var list := end_awards(game.end_stats, win)
	var cols: int = 1 if W < 560 else 2
	var cw := (W - 40) / cols
	var tw := cw - 10 - 24   # ширина текста в карточке
	var head := end_wrap(game.end_reason + " · время " + game.fmt_time(game.time), 18, W - 40)
	var avail: float = S.y - 16 - 66 - head.size() * 22 - 84
	# карточки: [значение строками, подколка строками, высота]
	var cards := []
	for it in list:
		var vl := end_wrap(String(it[1]), 22, tw)
		var ql := end_wrap(String(it[2]), 16, tw)
		cards.append([it, vl, ql, 30.0 + vl.size() * 26.0 + ql.size() * 20.0 + 18.0])
	var per_col: int = int(ceil(float(cards.size()) / cols))
	var colh := func(c: int) -> float:
		var t := 0.0
		for k in range(c * per_col, min(cards.size(), (c + 1) * per_col)):
			t += float(cards[k][3]) + 6.0
		return t
	while cards.size() > cols and max(colh.call(0), colh.call(1) if cols > 1 else 0.0) > avail:
		cards.pop_back()
		per_col = int(ceil(float(cards.size()) / cols))
	var bodyh: float = max(colh.call(0), colh.call(1) if cols > 1 else 0.0)
	var H: float = 66 + head.size() * 22 + bodyh + 84
	var r := Rect2((S.x - W) / 2, (S.y - H) / 2, W, H)
	panel(r, 18, GOLD if win else MIST)
	text_c(Vector2(S.x / 2, r.position.y + 46), "ПОБЕДА" if win else "МАЯК ПОГАС", 38, GOLD_HI if win else MIST.lightened(0.3))
	for i in head.size():
		text_c(Vector2(S.x / 2, r.position.y + 72 + i * 22), head[i], 18, INK)
	var top := r.position.y + 66 + head.size() * 22
	var ys := [top, top]
	for k in cards.size():
		var c: int = k / per_col if cols > 1 else 0
		var row := Rect2(r.position.x + 20 + c * cw, ys[c], cw - 10, float(cards[k][3]))
		ys[c] += row.size.y + 6.0
		draw_rect(row, Color(1, 1, 1, 0.06))
		var y := row.position.y + 22
		var x := row.position.x + 12
		text(Vector2(x, y), String(cards[k][0][0]), 19, GOLD_HI)
		y += 10
		for ln in cards[k][1]:
			y += 26
			text(Vector2(x, y - 2), ln, 22, INK)
		for ln in cards[k][2]:
			y += 20
			text(Vector2(x, y - 4), ln, 16, Color(0.8, 0.78, 0.88))
	var by := r.end.y - 72
	big_btn("restart", Rect2(S.x / 2 - 250, by, 240, 60), "В лобби" if main.coop else "Ещё раз", true)
	big_btn("end_home", Rect2(S.x / 2 + 10, by, 240, 60), "На главную", false)


# ================= Баффы и дебафы у рамки героя =================

const FX_KIND_COL := {"buff": Color(0.5, 0.92, 0.5), "debuff": Color(1.0, 0.42, 0.62), "aura": Color(0.86, 0.69, 0.36)}

## Ряд иконок эффектов с x0 вправо, не дальше x_max. Возвращает x, где ряд кончился.
func draw_effects(h, x0: float, y: float, x_max: float) -> float:
	fx_icons.clear()
	fx_hidden.clear()
	if h == null or game.state != "play":
		fx_max.clear()
		return x0
	var list: Array = game.hero_effects(h)
	var seen := {}
	for e in list:
		var id: String = e[0]
		var t: float = e[1]
		seen[id] = true
		# полная длительность: самое большое время с появления; заново, если эффект обновили
		if t > 0.0 and (not fx_max.has(id) or t > float(fx_last.get(id, 0.0)) + 0.3):
			fx_max[id] = t
		fx_last[id] = t
	for k in fx_max.keys():
		if not seen.has(k):
			fx_max.erase(k)
			fx_last.erase(k)
	var fit: int = max(1, int((x_max - x0) / FX_CELL))
	if list.size() > fit:
		fit -= 1   # место под «+N»
	var x := x0
	for i in list.size():
		var e: Array = list[i]
		if i >= fit:
			fx_hidden.append(e)
			continue
		var c := Vector2(x + FX_CELL / 2 - 2, y + 20)
		fx_icon(h, String(e[0]), float(e[1]), c)
		x += FX_CELL
	if not fx_hidden.is_empty():
		var c := Vector2(x + FX_CELL / 2 - 2, y + 20)
		draw_circle(c, FX_R, Color(0.1, 0.08, 0.13, 0.92))
		draw_arc(c, FX_R, 0, TAU, 32, GOLD, 2, true)
		text_c(c + Vector2(0, 6), "+%d" % fx_hidden.size(), 16, INK)
		buttons.append({"id": "fx:+more", "c": c, "r": FX_R + 4})
		fx_icons["+more"] = c
		x += FX_CELL
	if fx_preview != "" and fx_icons.has(fx_preview):
		fx_sel = fx_preview
		fx_sel_ms = Time.get_ticks_msec()
	if fx_sel != "" and (not fx_icons.has(fx_sel) or Time.get_ticks_msec() - fx_sel_ms > FX_TIP_MS):
		fx_sel = ""   # эффект кончился или подсказка висит долго
	return x + (6.0 if x > x0 else 0.0)


func fx_icon(h, id: String, t: float, c: Vector2) -> void:
	var info: Dictionary = game.effect_info(h, id)
	var kc: Color = FX_KIND_COL.get(info.kind, GOLD)
	var sel := fx_sel == id
	draw_circle(c, FX_R + 2, Color(0.04, 0.03, 0.06, 0.95))
	draw_circle(c, FX_R, Color(0.2, 0.08, 0.14, 0.95) if info.kind == "debuff" else Color(0.12, 0.1, 0.16, 0.95))
	if String(info.icon).begins_with("it_"):
		item_icon(String(info.icon), c, FX_R * 1.9, Color.WHITE)   # аура от вещи — её иконка
	elif not icon_tex(String(info.icon), c, FX_R * 1.3, info.col):
		draw_circle(c, FX_R * 0.35, info.col)
	if t > 0.0:
		# кольцо-таймер: тает по часовой стрелке; последние 3 с мигает
		var full: float = max(float(fx_max.get(id, t)), t)
		var k: float = clamp(t / full, 0.0, 1.0)
		draw_arc(c, FX_R, 0, TAU, 32, Color(kc, 0.25), 3, true)
		var a := 1.0 if t > 3.0 else 0.55 + 0.45 * absf(sin(Time.get_ticks_msec() / 160.0))
		draw_arc(c, FX_R, -PI / 2, -PI / 2 + TAU * k, 32, Color(kc, a), 3.5, true)
		# секунды в уголке
		var bc := c + Vector2(FX_R * 0.72, FX_R * 0.72)
		draw_circle(bc, 9, Color(0.05, 0.04, 0.07, 0.95))
		text_c(bc + Vector2(0, 4.5), str(int(ceil(t))), 12, INK)
	else:
		draw_arc(c, FX_R, 0, TAU, 32, kc, 2.5 if info.kind != "aura" else 1.5, true)
	if sel:
		draw_arc(c, FX_R + 4, 0, TAU, 32, GOLD_HI, 2, true)
	buttons.append({"id": "fx:" + id, "c": c, "r": FX_R + 4})
	fx_icons[id] = c


## Подсказка под иконкой: что делает эффект и сколько ещё продлится.
func draw_effect_tip(h, S: Vector2) -> void:
	if fx_sel == "" or h == null or not fx_icons.has(fx_sel):
		return
	var c: Vector2 = fx_icons[fx_sel]
	var W := 330.0
	var rows: Array = []   # [текст, размер, цвет]
	if fx_sel == "+more":
		rows.append(["Ещё эффекты", 18, GOLD_HI])
		for e in fx_hidden:
			var inf: Dictionary = game.effect_info(h, String(e[0]))
			rows.append([String(inf.name) + ("  · %s с" % int(ceil(e[1])) if e[1] > 0.0 else ""), 15, FX_KIND_COL.get(inf.kind, INK)])
	else:
		var t := -1.0
		for e in game.hero_effects(h):
			if e[0] == fx_sel:
				t = e[1]
		var info: Dictionary = game.effect_info(h, fx_sel)
		var kc: Color = FX_KIND_COL.get(info.kind, GOLD)
		rows.append([String(info.name), 19, info.col.lerp(INK, 0.25)])
		rows.append([{"buff": "Бафф", "debuff": "Дебафф", "aura": "Аура"}[info.kind], 13, kc])
		for ln in info.lines:
			for w in wrap_lines(String(ln), 15, W - 28, 3):
				rows.append([w, 15, INK])
		if t > 0.0:
			rows.append(["Осталось: %s с" % game._num(snappedf(t, 0.1) if t < 10.0 else ceil(t)), 16, GOLD_HI])
		elif String(info.until) != "":
			for w in wrap_lines(String(info.until), 14, W - 28, 2):
				rows.append([w, 14, Color(0.8, 0.78, 0.88)])
	var hgt := 16.0
	for r in rows:
		hgt += float(r[1]) + 7.0
	var x: float = clamp(c.x - 30.0, 8.0, S.x - W - 8.0)
	var tr := Rect2(x, c.y + FX_R + 10, W, hgt)
	# хвостик к иконке
	draw_colored_polygon(PackedVector2Array([Vector2(c.x - 9, tr.position.y + 1), Vector2(c.x + 9, tr.position.y + 1), Vector2(c.x, tr.position.y - 9)]), GOLD)
	panel(tr, 12, FX_KIND_COL.get(game.effect_info(h, fx_sel).kind, GOLD) if fx_sel != "+more" else GOLD, Color(0.08, 0.06, 0.11, 0.96))
	buttons.append({"id": "fx:" + fx_sel, "rect": tr})   # тап по подсказке закрывает её
	var yy := tr.position.y + 8
	for r in rows:
		yy += float(r[1]) + 7.0
		text(Vector2(x + 14, yy - 4), String(r[0]), int(r[1]), r[2])


## Меню: в одиночной игре «Продолжить» и скорость, дальше звук, экран, подсказка, «Заново»/«Выйти».
func draw_menu(r: Rect2) -> void:
	var items := []
	if main.coop and main.session.code() != "":
		items.append(["room_code", main.session.code()])   # код комнаты: позвать друга или вернуться после вылета
	if main.coop and main.session.is_host:
		items.append(["pause", "Продолжить игру" if game.paused else "Пауза для всех"])
	if not main.coop:
		items.append(["resume", "Продолжить"])
		items.append(["speed", ""])
	if has_sound():
		items.append(["sound", "Звук"])
	if fs_supported:
		items.append(["fullscreen_m", "Во весь экран"])
	items.append(["shake_toggle", "Тряска экрана: " + ("вкл" if Settings.shake else "выкл")])
	items.append(["menu_skills", "Умения героя"])
	items.append(["menu_help", "Как растёт герой"])
	if not main.coop:
		items.append(["restart", "Начать заново"])
	items.append(["home", "Выйти на главную"])
	# на низком экране (iPhone mini) меню в две колонки, чтобы кнопки не мельчали
	var cols := 1
	if r.size.y > 0.0 and 56.0 + items.size() * 62.0 + 32.0 > r.size.y:
		cols = 2
	var per := ceili(items.size() / float(cols))
	var cw := 300.0
	r.position.x = r.end.x - cw * cols
	r.size.x = cw * cols
	var h := 56.0 + per * 62.0 + 6.0
	if confirm_id != "":
		h += 26.0
	r.size.y = h
	menu_rect = r
	buttons.append({"id": "menu_panel", "rect": r})
	panel(r, 16, GOLD_HI, Color(0.08, 0.1, 0.17, 0.95) if v2() else Color(0.11, 0.085, 0.15, 0.97), 3)
	var tx := r.end.x - 25
	draw_colored_polygon(PackedVector2Array([Vector2(tx - 11, r.position.y + 1), Vector2(tx, r.position.y - 10), Vector2(tx + 11, r.position.y + 1)]), GOLD_HI)
	text(r.position + Vector2(20, 38), "Пауза" if not main.coop else "Меню", 22, GOLD_HI)
	if main.coop:
		fit_text(r.position + Vector2(110, 37), "пауза" if game.paused else "игра идёт", 14, Color(INK, 0.5), 160)
	var y := r.position.y + 56
	for ii in items.size():
		var it: Array = items[ii]
		var cx := r.position.x + cw * (ii / per)
		if ii % per == 0:
			y = r.position.y + 56
		if confirm_id == it[0]:
			fit_text(Vector2(cx + 16, y + 16), "Прогресс забега пропадёт" if not main.coop else "Вы покинете комнату", 15, Color(1.0, 0.75, 0.7), cw - 32)
			y += 26
		var br := Rect2(cx + 12, y, cw - 24, 54)
		match it[0]:
			"resume":
				buttons.append({"id": "menu", "rect": br})
				panel(br, 12, GOLD_HI, Color(0.55, 0.38, 0.12, 0.97), 2)
				text_c(br.get_center() + Vector2(0, 7), it[1], 20, INK)
			"speed":
				text(Vector2(br.position.x + 6, br.get_center().y + 6), "Скорость", 17, Color(INK, 0.8))
				for k in 3:
					var sb := Rect2(br.end.x - 3 * 56 + k * 56, br.position.y + 4, 50, 46)
					var on: bool = speed_i == k
					buttons.append({"id": "speed_%d" % int(speed_steps[k]), "rect": sb})
					panel(sb, 10, GOLD_HI if on else Color(GOLD, 0.4), Color(0.45, 0.33, 0.12, 0.95) if on else PANEL, 2)
					text_c(sb.get_center() + Vector2(0, 6), "x%d" % int(speed_steps[k]), 17, INK if on else Color(INK, 0.7))
			"room_code":
				buttons.append({"id": "room_code", "rect": br})
				panel(br, 12, GOLD_HI, Color(0.2, 0.15, 0.26, 0.97), 2)
				text(Vector2(br.position.x + 14, br.get_center().y + 6), "Комната", 16, Color(INK, 0.7))
				text(Vector2(br.position.x + 96, br.get_center().y + 10), it[1], 28, GOLD_HI)
				var sw := font.get_string_size("Позвать", HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
				text(Vector2(br.end.x - 14 - sw, br.get_center().y + 6), "Позвать", 16, INK)
			"restart", "home":
				if confirm_id == it[0]:
					# подтверждение: прогресс забега пропадёт
					var hw := (br.size.x - 8) / 2
					var yes := Rect2(br.position, Vector2(hw, br.size.y))
					var no := Rect2(br.position + Vector2(hw + 8, 0), Vector2(hw, br.size.y))
					buttons.append({"id": it[0] + "_yes", "rect": yes})
					buttons.append({"id": "confirm_no", "rect": no})
					panel(yes, 12, Color(1.0, 0.55, 0.5), Color(0.5, 0.16, 0.14, 0.97), 2)
					text_c(yes.get_center() + Vector2(0, 7), "Да, выйти" if it[0] == "home" else "Да, заново", 17, INK)
					panel(no, 12, Color(GOLD, 0.45), PANEL, 2)
					text_c(no.get_center() + Vector2(0, 7), "Отмена", 17, INK)
				else:
					buttons.append({"id": it[0], "rect": br})
					panel(br, 12, Color(0.9, 0.45, 0.4, 0.7), PANEL, 2)
					text_c(br.get_center() + Vector2(0, 7), it[1], 18, Color(1.0, 0.75, 0.7))
			_:
				buttons.append({"id": it[0], "rect": br})
				var danger := false
				panel(br, 12, Color(0.9, 0.45, 0.4, 0.7) if danger else Color(GOLD, 0.45), PANEL, 2)
				text_c(br.get_center() + Vector2(0, 7), it[1], 18, Color(1.0, 0.75, 0.7) if danger else INK)
		y += 62


## Цена следующей линзы (растёт с каждой купленной).
func lens_price(st: String) -> int:
	return game.lens_price(st)


func can_upgrade() -> bool:
	for st in ["power", "agility", "radiance"]:
		if int(game.gold) >= lens_price(st):
			return true
	return false


## Бар с золотом — кнопка окна улучшения. Хватает на линзу — справа светится «Улучшить».
func draw_gold_bar(gr: Rect2) -> void:
	buttons.append({"id": "shop", "rect": gr})
	var ready := can_upgrade()
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() / 250.0)
	panel(gr, 12, GOLD_HI if (ready or shop_open) else GOLD, PANEL_HI if shop_open else PANEL, 3 if ready else 2)
	coin(Vector2(gr.position.x + 26, gr.position.y + 23))
	text(Vector2(gr.position.x + 48, gr.position.y + 32), "%d" % game.gold, 24, GOLD_HI)
	var pr := Rect2(gr.end.x - 136, gr.position.y + 7, 128, 32)
	if ready:
		draw_style_box(sbox(Color(0.2, 0.42, 0.18, 0.95), Color(0.6, 1.0, 0.55, 0.6 + 0.4 * pulse), 2, 16), pr)
		icon_tex("upgrade", pr.position + Vector2(18, 16), 22, Color(0.75, 1.0, 0.65))
		text(pr.position + Vector2(34, 22), "Улучшить", 16, INK)
		draw_circle(Vector2(pr.end.x - 2, pr.position.y + 2), 5 + 1.5 * pulse, Color(0.6, 1.0, 0.5))
	elif not v2():
		draw_style_box(sbox(Color(0, 0, 0, 0.25), Color(GOLD, 0.35), 1, 16), pr)
		icon_tex("upgrade", pr.position + Vector2(18, 16), 22, Color(INK, 0.45))
		text(pr.position + Vector2(34, 22), "Улучшить", 16, Color(INK, 0.45))


## Окно лавки: «Статы» (линзы) и «Предметы» (витрина, карточка вещи, подсветка сборки).
const TIER_COL := {"base": Color(0.78, 0.74, 0.66), "craft": Color(0.45, 0.82, 1.0), "master": Color(0.78, 0.52, 1.0), "relic": Color(1.0, 0.62, 0.2), "abyss": Color(0.35, 0.9, 0.7), "deep": Color(0.95, 0.3, 0.45)}
const PART_COL := Color(0.45, 0.95, 0.55)    # подсветка: из чего собирается
const INTO_COL := Color(1.0, 0.72, 0.3)      # подсветка: во что входит
const SHOP_BG := Color(0.075, 0.06, 0.1, 0.985)

func draw_shop(r: Rect2, main_stat: String) -> void:
	shop_rect = r
	buttons.append({"id": "shop_panel", "rect": r})   # тап внутри окна не уходит в стик
	shop_frame(r)
	# хвостик к бару с золотом
	var tx := r.end.x - 72
	draw_colored_polygon(PackedVector2Array([Vector2(tx - 11, r.position.y + 1), Vector2(tx, r.position.y - 10), Vector2(tx + 11, r.position.y + 1)]), GOLD_HI)
	# вкладки: Статы (линзы) и Предметы (лавка)
	var tabs := [["tab_stats", "stats", "Статы"], ["tab_items", "items", "Предметы"]]
	for ti in tabs.size():
		var tr := Rect2(r.position.x + 16 + ti * 176, r.position.y + 12, 168, 44)
		var on: bool = shop_tab == tabs[ti][1]
		buttons.append({"id": tabs[ti][0], "rect": tr})
		draw_style_box(sbox(Color(0.42, 0.3, 0.12, 0.95) if on else Color(1, 1, 1, 0.04), GOLD_HI if on else Color(GOLD, 0.3), 2, 12), tr)
		if ti == 0:
			icon_tex("upgrade", tr.position + Vector2(26, 22), 24, GOLD_HI if on else Color(INK, 0.5))
		else:
			item_icon("cutlass", tr.position + Vector2(26, 22), 32, Color.WHITE if on else Color(1, 1, 1, 0.55))
		text(tr.position + Vector2(48, 29), tabs[ti][2], 19, INK if on else Color(INK, 0.6))
	# справа в шапке: янтарь (на вкладке вещей) и закрыть
	if shop_tab == "items":
		amber_badge(Vector2(r.end.x - 170, r.position.y + 34), game.amber)
	var cb := Rect2(r.end.x - 54, r.position.y + 12, 44, 44)
	buttons.append({"id": "shop_close", "rect": cb})
	draw_circle(cb.get_center(), 18, Color(0, 0, 0, 0.4))
	draw_arc(cb.get_center(), 18, 0, TAU, 32, Color(GOLD, 0.45), 1.5, true)
	draw_line(cb.get_center() + Vector2(-7, -7), cb.get_center() + Vector2(7, 7), INK, 2.5, true)
	draw_line(cb.get_center() + Vector2(7, -7), cb.get_center() + Vector2(-7, 7), INK, 2.5, true)
	# линия под шапкой
	draw_line(Vector2(r.position.x + 14, r.position.y + 66), Vector2(r.end.x - 14, r.position.y + 66), Color(GOLD, 0.22), 1.5, true)
	if shop_tab == "items":
		draw_items(r)
		return
	var y := r.position.y + 76
	for st in ["power", "agility", "radiance"]:
		shop_row(Rect2(r.position.x + 12, y, r.size.x - 24, 92), st, st == main_stat)
		y += 100
	# ремонт Маяка
	var rr := Rect2(r.position.x + 12, y + 2, r.size.x - 24, 66)
	draw_style_box(sbox(Color(1, 1, 1, 0.04), Color(GOLD, 0.25), 2, 12), rr)
	text(Vector2(rr.position.x + 16, rr.position.y + 28), "Ремонт Маяка", 20, GOLD_HI)
	text(Vector2(rr.position.x + 16, rr.position.y + 52), "Свет %d / %d" % [int(game.light), int(game.light_max)], 15, Color(INK, 0.7))
	for ri in game.REPAIRS.size():
		var rp: Array = game.REPAIRS[ri]
		var rbn := Rect2(rr.end.x - 292 + ri * 146, rr.position.y + 8, 138, 50)
		var rok: bool = game.repair_block(ri) == ""
		buttons.append({"id": "repair_%d" % ri, "rect": rbn})
		panel(rbn, 12, GOLD_HI if rok else Color(GOLD, 0.3), Color(0.55, 0.38, 0.12, 0.97) if rok else Color(0, 0, 0, 0.3), 2)
		text_c(Vector2(rbn.get_center().x, rbn.position.y + 22), "+%d света" % int(rp[0]), 16, INK if rok else Color(INK, 0.5))
		text_c(Vector2(rbn.get_center().x, rbn.position.y + 42), "%d зол." % int(rp[1]), 14, GOLD_HI if game.gold >= int(rp[1]) else Color(1.0, 0.6, 0.5, 0.8))
	if v2() and not game.at_shop():
		text_c(Vector2(r.get_center().x, r.end.y - 14), "Серые кнопки: подойдите к лавке на площади", 14, Color(1.0, 0.6, 0.5, 0.95))
	else:
		text_c(Vector2(r.get_center().x, r.end.y - 14), "Линза: +%d к стату (основному +%d) · каждая следующая дороже · куплено %d" % [int(game.C_lens.amount), int(game.C_lens.amount_main), int(game.H.lenses)], 13, Color(INK, 0.55))


## Рамка окна: тёмная плита, золотой кант, уголки-ромбы, лёгкий тёплый свет сверху.
func shop_frame(r: Rect2) -> void:
	draw_style_box(sbox(Color(0.06, 0.08, 0.14, 0.95) if v2() else SHOP_BG, Color(GOLD, 0.7) if v2() else GOLD, 2, 16, 10), r)
	draw_style_box(sbox(Color(1.0, 0.75, 0.4, 0.05), Color.TRANSPARENT, 0, 14), Rect2(r.position + Vector2(3, 3), Vector2(r.size.x - 6, 62)))
	draw_style_box(sbox(Color.TRANSPARENT, Color(GOLD, 0.18), 1, 12, 0, false), r.grow(-5))
	for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		var k := 7.0
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -k), c + Vector2(k, 0), c + Vector2(0, k), c + Vector2(-k, 0)]), GOLD_HI)
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -3), c + Vector2(3, 0), c + Vector2(0, 3), c + Vector2(-3, 0)]), Color(0.3, 0.2, 0.08))


## Связи сборки выбранной вещи: части (вглубь) и во что она входит (вверх по цепочке).
## Ответ: id → "sel" | "part" | "part2" | "into" | "into2".
func build_links(id: String) -> Dictionary:
	var out := {}
	if id == "" or not game.C_items.items.has(id):
		return out
	out[id] = "sel"
	var its: Dictionary = game.C_items.items
	for p in its[id].get("parts", []):
		if not out.has(p):
			out[p] = "part"
		for q in its[p].get("parts", []):
			if not out.has(q):
				out[q] = "part2"
	for k in item_into(id):
		out[k] = "into"
		for k2 in item_into(k):
			if not out.has(k2):
				out[k2] = "into2"
	return out


## Во что вещь входит напрямую (сборки, где она — часть).
func item_into(id: String) -> Array:
	var res := []
	for k in game.C_items.items.keys():
		if game.C_items.items[k].get("parts", []).has(id):
			res.append(k)
	return res


const CAT_TABS := [["rec", "Для героя"], ["atk", "Атака"], ["mag", "Магия"], ["def", "Защита"], ["all", "Все"]]
const CAT_COL := {"rec": Color(1.0, 0.85, 0.45), "atk": Color(0.95, 0.45, 0.35), "mag": Color(0.55, 0.75, 1.0), "def": Color(0.5, 0.88, 0.55), "all": Color(0.85, 0.8, 0.7)}
const CAT_FX := {
	"atk": ["damage", "attack_speed", "crit_chance", "crit_mult", "lifesteal", "onhit", "onhit_pct", "burn", "burn_pct", "power", "agility"],
	"mag": ["radiance", "spell", "cdr", "spell_vamp"],
	"def": ["armor", "hp", "regen", "block", "block_pct", "dodge", "revive", "aura_armor", "aura_regen", "light_regen", "move"],
}
var shop_cat := "rec"   # вкладка витрины: rec / atk / mag / def / all

## К каким вкладкам относится вещь (гибриды — к нескольким).
func item_cats(id: String) -> Array:
	var res := []
	var fx: Dictionary = game.C_items.items[id].get("fx", {})
	for c in ["atk", "mag", "def"]:
		for k in CAT_FX[c]:
			if fx.has(k):
				res.append(c)
				break
	return res


## Подходит ли вещь герою: нет чужого основного стата и есть нужная роль (Сила — атака и защита, Ловкость — атака, Магия — магия и защита).
func item_for_hero(id: String) -> bool:
	var ms := String(game.C_hero.get("main_stat", "power"))
	var fx: Dictionary = game.C_items.items[id].get("fx", {})
	var stats := []
	for k in ["power", "agility", "radiance"]:
		if fx.has(k):
			stats.append(k)
	# герой может задать свои роли и полезные статы (Минёр: мины = умения от Силы, удар рукой не главное)
	var ok_stats: Array = game.C_hero.get("shop_stats", [ms])
	if stats.size() == 1 and not ok_stats.has(stats[0]):
		return false
	var want: Array = game.C_hero.get("shop_cats", {"power": ["atk", "def"], "agility": ["atk"], "radiance": ["mag", "def"]}.get(ms, ["atk", "def"]))
	if game.C_hero.has("shop_cats") and fx.has(ms):
		return true
	for c in item_cats(id):
		if want.has(c):
			return true
	return false


## Вещи вкладки, по ступеням и цене.
func shop_ids(cat: String) -> Array:
	var ids := []
	for id in game.C_items.items.keys():
		if cat == "all" or (cat == "rec" and item_for_hero(id)) or item_cats(id).has(cat):
			ids.append(id)
	var order := {}
	for i in game.C_items.tiers.size():
		order[game.C_items.tiers[i].id] = i
	ids.sort_custom(func(x, y):
		var tx: int = order[game.C_items.items[x].tier]
		var ty: int = order[game.C_items.items[y].tier]
		if tx != ty:
			return tx < ty
		return int(game.C_items.items[x].price) < int(game.C_items.items[y].price))
	return ids


## Вкладка «Предметы» по образцу лавок MOBA: слева вкладки (Для героя / Атака / Магия / Защита),
## по центру крупная сетка и свои 6 слотов внизу, справа дерево сборки выбранной вещи.
func draw_items(r: Rect2) -> void:
	var CI: Dictionary = game.C_items
	var focus := item_sel
	if slot_sel >= 0 and slot_sel < game.items.size():
		focus = game.items[slot_sel]
	var links := build_links(focus)
	var gap := 10.0
	var top := r.position.y + 76
	# --- вкладки слева ---
	var tab_w := 112.0
	var tx0 := r.position.x + 14
	var th: float = clamp((r.end.y - top - 14) / 5.0, 44.0, 58.0)
	for i in CAT_TABS.size():
		var tid: String = CAT_TABS[i][0]
		var tr := Rect2(tx0, top + i * (th + 6), tab_w, th)
		var on := shop_cat == tid
		var cc: Color = CAT_COL[tid]
		buttons.append({"id": "cat_" + tid, "rect": tr})
		draw_style_box(sbox(Color(cc.darkened(0.7), 0.95) if on else Color(1, 1, 1, 0.04), cc if on else Color(cc, 0.25), 2, 10), tr)
		if on:
			draw_rect(Rect2(tr.position.x + 3, tr.position.y + 9, 4, tr.size.y - 18), cc)
		fit_text(Vector2(tr.position.x + 16, tr.get_center().y + 6), String(CAT_TABS[i][1]), 17, INK if on else Color(INK, 0.65), tab_w - 22)
	# --- центр: сетка ---
	var card_w: float = clamp(r.size.x * 0.34, 300.0, 380.0)
	var gx := tx0 + tab_w + 16
	var gw := r.end.x - card_w - 28 - gx
	var slots_h: float = clamp(r.size.y * 0.11, 52.0, 66.0)
	var grid_top := top
	var grid_bot := r.end.y - 16 - slots_h - 14
	var tile: float = clamp((grid_bot - grid_top) / 3.4 - 26.0, 48.0, 76.0)
	var cols := maxi(1, int((gw - 30) / (tile + gap)))
	tile = min(tile, (gw - 30) / cols - gap)
	var row_h := tile + 26.0
	shop_row_h = row_h
	var ids := shop_ids(shop_cat)
	var nrows := int(ceil(ids.size() / float(cols)))
	var rows_fit := maxi(1, int((grid_bot - grid_top) / row_h))
	shop_scroll = clampi(shop_scroll, 0, maxi(0, nrows - rows_fit))
	shop_list_rect = Rect2(gx, grid_top, gw, grid_bot - grid_top) if nrows > rows_fit else Rect2()
	var gridw := cols * (tile + gap) - gap
	var ox := gx + (gw - 30 - gridw) / 2.0
	for ri in rows_fit:
		for ci in cols:
			var idx := (shop_scroll + ri) * cols + ci
			if idx >= ids.size():
				break
			var id: String = ids[idx]
			var tr := Rect2(ox + ci * (tile + gap), grid_top + ri * row_h, tile, tile)
			buttons.append({"id": "it_" + id, "rect": tr})
			var bw: String = game.item_block(id)
			var okb: bool = bw == "" or bw == game.SHOP_FAR
			item_tile(tr, id, item_sel == id, okb, links.get(id, ""), false)
			var it: Dictionary = CI.items[id]
			# прогресс сборки: зелёные точки — сколько частей уже есть
			var parts: Array = it.get("parts", [])
			if parts.size() > 0 and not game.items.has(id):
				var pool: Array = game.items.duplicate()
				for pi in parts.size():
					var have: bool = pool.has(parts[pi])
					if have:
						pool.erase(parts[pi])
					var dc := Vector2(tr.position.x + 10 + pi * 11, tr.end.y - 9)
					draw_circle(dc, 4.5, Color(0, 0, 0, 0.7))
					draw_circle(dc, 3.2, PART_COL if have else Color(1, 1, 1, 0.2))
			if game.items.has(id):
				owned_badge(tr)
				text_c(Vector2(tr.get_center().x, tr.end.y + 18), "есть", 15, PART_COL)
			else:
				var tp: Dictionary = game.item_plan(id)
				var pc: Color = GOLD_HI if okb else Color(0.85, 0.6, 0.55, 0.7)
				text_c(Vector2(tr.get_center().x, tr.end.y + 18), str(int(tp.gold)), 15, pc)
	if ids.is_empty():
		text_c(Vector2(gx + gw / 2, grid_top + 60), "Тут пока ничего", 17, Color(INK, 0.5))
	if nrows > rows_fit:
		var ax := gx + gw - 14
		scroll_arrow("shop_up", Vector2(ax, grid_top + 26), -1, shop_scroll > 0)
		scroll_arrow("shop_down", Vector2(ax, grid_bot - 30), 1, shop_scroll + rows_fit < nrows)
	# --- свои слоты внизу ---
	var sy := r.end.y - 14 - slots_h
	draw_line(Vector2(gx, sy - 7), Vector2(gx + gw, sy - 7), Color(GOLD, 0.2), 1.5, true)
	var nslots := int(CI.slots)
	var sgap := 8.0
	var ss: float = min(slots_h, (gw - 80 - sgap * (nslots - 1)) / nslots)
	for i in nslots:
		var sr := Rect2(gx + 76 + i * (ss + sgap), sy + (slots_h - ss) / 2, ss, ss)
		var has: bool = i < game.items.size()
		if has:
			buttons.append({"id": "slot_%d" % i, "rect": sr})
		item_tile(sr, game.items[i] if has else "", slot_sel == i, true, links.get(game.items[i], "") if has else "")
	fit_text(Vector2(gx, sy + slots_h / 2 + 6), "Ваши", 15, Color(INK, 0.7), 70)
	# --- карточка справа ---
	var cr := Rect2(r.end.x - card_w - 14, top, card_w, r.end.y - top - 14)
	draw_style_box(sbox(Color(1, 1, 1, 0.035), Color(GOLD, 0.25), 1, 12), cr)
	if slot_sel >= 0 and slot_sel < game.items.size():
		var sid: String = game.items[slot_sel]
		var by := item_card(cr, sid)
		var refund := int(game.item_full_price(sid) * float(CI.get("sell_share", 0.5)))
		var swhy: String = game.sell_block(slot_sel)
		var sb := Rect2(cr.position.x + 12, by, cr.size.x - 24, cr.end.y - 12 - by)
		buttons.append({"id": "item_sell", "rect": sb})
		action_button(sb, "Продать", refund, 0, swhy == "", swhy, true)
		return
	if focus == "" or not CI.items.has(focus):
		var c := cr.get_center()
		item_icon("charm", c + Vector2(0, -56), 72, Color(1, 1, 1, 0.35))
		text_c(c + Vector2(0, 8), "Тапните вещь", 19, Color(INK, 0.8))
		text_c(c + Vector2(0, 34), "покажем дерево сборки,", 15, Color(INK, 0.55))
		text_c(c + Vector2(0, 54), "что уже есть и чего не хватает", 15, Color(INK, 0.55))
		if not game.at_shop():
			text_c(c + Vector2(0, 92), "Купить и продать можно", 14, Color(1.0, 0.8, 0.45, 0.85))
			text_c(c + Vector2(0, 110), "у лавки на площади Маяка", 14, Color(1.0, 0.8, 0.45, 0.85))
		return
	var by2 := item_card(cr, focus)
	var pl: Dictionary = game.item_plan(focus)
	var why: String = game.item_block(focus)
	var bb := Rect2(cr.position.x + 12, by2, cr.size.x - 24, cr.end.y - 12 - by2)
	buttons.append({"id": "item_buy", "rect": bb})
	action_button(bb, "Собрать" if pl.use.size() > 0 else "Купить", int(pl.gold), int(pl.amber), why == "", why, false)


## Большая кнопка внизу карточки: «Купить»/«Собрать»/«Продать», цена, причина, если нельзя.
func action_button(bb: Rect2, label: String, g: int, a: int, ok: bool, why: String, sell: bool) -> void:
	var bord := Color(1.0, 0.6, 0.5) if sell else GOLD_HI
	var bg := Color(0.42, 0.14, 0.12, 0.97) if sell else Color(0.55, 0.38, 0.12, 0.97)
	panel(bb, 12, bord if ok else Color(bord, 0.3), bg if ok else Color(0, 0, 0, 0.3), 2)
	var cy := bb.get_center().y
	if not ok and why != "":
		cy -= 9
	text(Vector2(bb.position.x + 18, cy + 7), label, 21, INK if ok else Color(INK, 0.5))
	var pw := font.get_string_size(str(g), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 22 + (font.get_string_size(str(a), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 24 if a > 0 else 0.0)
	price_line(Vector2(bb.end.x - 16 - pw / 2, cy + 6), g, a, ok)
	if not ok and why != "":
		fit_text(Vector2(bb.position.x + 18, cy + 30), why, 13, Color(1.0, 0.6, 0.5, 0.9), bb.size.x - 36)


## Галочка «уже есть» в углу плитки витрины.
func owned_badge(tr: Rect2) -> void:
	var c := Vector2(tr.end.x - 6, tr.position.y + 6)
	draw_circle(c, 9, Color(0.1, 0.3, 0.12))
	draw_arc(c, 9, 0, TAU, 20, PART_COL, 1.5, true)
	draw_polyline(PackedVector2Array([c + Vector2(-4, 0), c + Vector2(-1, 3), c + Vector2(4, -3)]), PART_COL, 2, true)


## Стрелка листания витрины (крупная зона касания).
func scroll_arrow(id: String, c: Vector2, dir: int, on: bool) -> void:
	if on:
		buttons.append({"id": id, "c": c, "r": 22.0})
	draw_circle(c, 20, Color(0, 0, 0, 0.4) if on else Color(0, 0, 0, 0.15))
	draw_arc(c, 20, 0, TAU, 32, Color(GOLD_HI, 0.8) if on else Color(GOLD, 0.2), 2, true)
	var k := 7.0 * dir
	draw_colored_polygon(PackedVector2Array([c + Vector2(-8, -k * 0.5), c + Vector2(8, -k * 0.5), c + Vector2(0, k)]), Color(INK, 0.9) if on else Color(INK, 0.25))


var item_tex := {}

## Иконка вещи: рендер модели KayKit (assets/items/<icon>.png, см. tools/item_icons.gd).
func item_icon(icon: String, c: Vector2, sz: float, mod: Color) -> void:
	icon = icon.trim_prefix("it_")
	if not item_tex.has(icon):
		var path := "res://assets/items/%s.png" % icon
		item_tex[icon] = load(path) if ResourceLoader.exists(path) else null
	var t: Texture2D = item_tex[icon]
	if t != null:
		draw_texture_rect(t, Rect2(c - Vector2(sz, sz) / 2, Vector2(sz, sz)), false, mod)


## Плитка вещи: подложка со свечением цвета ступени, иконка, рамка.
## role — подсветка сборки ("sel", "part", "part2", "into", "into2"), dim — притушить (не в сборке).
func item_tile(tr: Rect2, id: String, sel: bool, affordable := true, role := "", dim := false) -> void:
	var col := Color(GOLD, 0.35)
	if id != "":
		col = TIER_COL.get(String(game.C_items.items[id].tier), GOLD)
	var a := 0.4 if dim else 1.0
	var rad := int(max(6.0, tr.size.x * 0.16))
	draw_style_box(sbox(Color(0.05, 0.035, 0.07, 0.95), Color.TRANSPARENT, 0, rad), tr)
	if id == "":
		draw_style_box(sbox(Color.TRANSPARENT, Color(GOLD, 0.28), 2, rad, 0, false), tr)
		return
	# свечение ступени под иконкой
	var cc := tr.get_center()
	draw_circle(cc + Vector2(0, tr.size.y * 0.08), tr.size.x * 0.4, Color(col, 0.16 * a))
	draw_circle(cc + Vector2(0, tr.size.y * 0.08), tr.size.x * 0.26, Color(col, 0.14 * a))
	var mod := Color(1, 1, 1, a) if affordable else Color(0.5, 0.46, 0.52, 0.7 * a)
	# вещи Бездны: свои старые иконки перекрашены в цвет яруса, с пульсирующим ореолом
	var tn := String(game.C_items.items[id].tier)
	if tn == "abyss" or tn == "deep":
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.004)
		draw_arc(cc, tr.size.x * (0.44 + 0.03 * pulse), 0, TAU, 40, Color(col, (0.25 + 0.25 * pulse) * a), 3.0, true)
		draw_circle(cc, tr.size.x * 0.34, Color(col, 0.12 * a))
		mod = Color(mod.r * lerp(1.0, col.r, 0.45), mod.g * lerp(1.0, col.g, 0.45), mod.b * lerp(1.0, col.b, 0.45), mod.a)
	item_icon(String(game.C_items.items[id].icon), cc, tr.size.x * 0.86, mod)
	# рамка: подсветка сборки сильнее цвета ступени
	var bc := Color(col, 0.75 * a)
	var bw := 2
	match role:
		"sel":
			bc = GOLD_HI
			bw = 3
		"part":
			bc = PART_COL
			bw = 3
		"part2":
			bc = Color(PART_COL, 0.6)
		"into":
			bc = INTO_COL
			bw = 3
		"into2":
			bc = Color(INTO_COL, 0.6)
	if sel:
		bc = GOLD_HI
		bw = 3
	if role != "" or sel:
		draw_style_box(sbox(Color.TRANSPARENT, Color(bc, 0.3), 4, rad + 3, 0, false), tr.grow(3))
	draw_style_box(sbox(Color.TRANSPARENT, bc, bw, rad, 0, false), tr)
	# метка-стрелка: вниз — часть, вверх — во что входит
	if role in ["part", "into"]:
		var m := Vector2(tr.position.x + 9, tr.position.y + 9)
		draw_circle(m, 8, Color(0.06, 0.04, 0.08))
		var up := role == "into"
		var k := -4.0 if up else 4.0
		draw_colored_polygon(PackedVector2Array([m + Vector2(-4, -k * 0.6), m + Vector2(4, -k * 0.6), m + Vector2(0, k)]), bc)


func amber_badge(c: Vector2, n: int) -> void:
	icon_tex("amber", c, 30, Color(1.0, 0.65, 0.2))
	text(c + Vector2(20, 8), "%d" % n, 20, Color(1.0, 0.75, 0.35))
	text(c + Vector2(20 + font.get_string_size("%d" % n, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 6, 7), "янтарь", 13, Color(INK, 0.55))


## Цена: монета и число, при надобности янтарь (по центру от c).
func price_line(c: Vector2, g: int, a: int, ok: bool) -> void:
	var gt := str(g)
	var gw := font.get_string_size(gt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var at := str(a)
	var aw := font.get_string_size(at, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 24 if a > 0 else 0.0
	var x := c.x - (gw + 22 + aw) / 2
	coin_small(Vector2(x + 8, c.y - 6))
	text(Vector2(x + 22, c.y), gt, 16, GOLD_HI if ok else Color(1.0, 0.6, 0.5, 0.8))
	if a > 0:
		icon_tex("amber", Vector2(x + 22 + gw + 14, c.y - 6), 18, Color(1.0, 0.65, 0.2))
		text(Vector2(x + 22 + gw + 24, c.y), at, 16, Color(1.0, 0.75, 0.35))


## Карточка вещи: имя, дерево сборки (части и под-части, уже купленные — с галочкой), эффекты,
## «Входит в». Тап по плитке — перейти к той вещи. Возвращает y, с которого место под кнопку.
func item_card(cr: Rect2, id: String) -> float:
	var its: Dictionary = game.C_items.items
	var it: Dictionary = its[id]
	var tc: Color = TIER_COL.get(String(it.tier), GOLD)
	var x := cr.position.x + 14
	var inner := cr.size.x - 28
	var y := cr.position.y + 12
	var avail := cr.end.y - 84 - y
	var parts: Array = it.get("parts", [])
	var big: float = clamp(avail * 0.2, 48.0, 80.0)
	var tier_name := ""
	for t in game.C_items.tiers:
		if t.id == it.tier:
			tier_name = t.name
	var owned_self: bool = game.items.has(id)
	# дерево: сама вещь сверху, ниже части, ещё ниже под-части
	var pool: Array = game.items.duplicate()
	var cx := cr.get_center().x
	var has_tree := parts.size() > 0
	var small: float = clamp(avail * 0.16, 40.0, 68.0)
	var tiny: float = small * 0.72
	var tree_h := big + 8.0
	if has_tree:
		tree_h += 54.0 + small
		var deep := false
		for p in parts:
			if its[p].get("parts", []).size() > 0:
				deep = true
		if deep and avail > 400:
			tree_h += 22.0 + tiny
	# корень
	var rr := Rect2(x, y, big, big)
	item_tile(rr, id, false, true, "sel")
	if owned_self:
		owned_badge(rr)
	fit_text(Vector2(x + big + 12, y + big / 2 - 2), String(it.name), 19, GOLD_HI, inner - big - 12)
	text(Vector2(x + big + 12, y + big / 2 + 20), tier_name + (" · уже есть" if owned_self else ""), 14, tc)
	var ry := y + big + 28
	if has_tree:
		text_c(Vector2(cx, y + big + 20), "Синтез", 13, Color(INK, 0.55))
	if has_tree:
		var n := parts.size()
		var pw := small + 14.0
		var total := n * pw - 14.0
		var px0 := cx - total / 2.0
		var py := ry + 26.0
		var line_c := Color(GOLD, 0.55)
		draw_line(Vector2(cx, ry), Vector2(cx, ry + 12), line_c, 2)
		draw_line(Vector2(px0 + small / 2, ry + 12), Vector2(px0 + total - small / 2, ry + 12), line_c, 2)
		for i in n:
			var p: String = parts[i]
			var pxl := px0 + i * pw
			draw_line(Vector2(pxl + small / 2, ry + 12), Vector2(pxl + small / 2, py), line_c, 2)
			var pr := Rect2(pxl, py, small, small)
			buttons.append({"id": "it_" + p, "rect": pr})
			item_tile(pr, p, false, true, "part")
			var have: bool = pool.has(p)
			if have:
				pool.erase(p)
				owned_badge(pr)
			var sub: Array = its[p].get("parts", [])
			if sub.size() > 0 and avail > 400 and not have:
				var sy := py + small + 22.0
				var sw2 := tiny + 6.0
				var stot := sub.size() * sw2 - 6.0
				var sx0 := pxl + small / 2 - stot / 2.0
				draw_line(Vector2(pxl + small / 2, py + small), Vector2(pxl + small / 2, py + small + 10), line_c, 2)
				draw_line(Vector2(sx0 + tiny / 2, py + small + 10), Vector2(sx0 + stot - tiny / 2, py + small + 10), line_c, 2)
				var pool2: Array = game.items.duplicate()
				for j in sub.size():
					var sxl := sx0 + j * sw2
					draw_line(Vector2(sxl + tiny / 2, py + small + 10), Vector2(sxl + tiny / 2, sy), line_c, 2)
					var sr := Rect2(sxl, sy, tiny, tiny)
					buttons.append({"id": "it_" + sub[j], "rect": sr})
					item_tile(sr, sub[j], false, true, "part2")
					if pool2.has(sub[j]):
						pool2.erase(sub[j])
						owned_badge(sr)
		y += tree_h + 6
	elif int(it.get("amber", 0)) > 0:
		fit_text(Vector2(x, y + big + 24), "Реликвия: 1 янтарь (даёт Тень и боссы подземелья)", 14, Color(1.0, 0.75, 0.35), inner)
		y += big + 36
	else:
		y += big + 14
	if has_tree:
		pass
	draw_line(Vector2(x, y), Vector2(x + inner, y), Color(GOLD, 0.2), 1.5, true)
	y += 6
	# эффекты
	var fxl := fx_list(it.get("fx", {}))
	var colw := inner / 2.0 if fxl.size() > 3 else inner
	for i in fxl.size():
		var fx_x := x + (colw if fxl.size() > 3 and i % 2 == 1 else 0.0)
		var fyy := y + 20 + 20 * (i / 2 if fxl.size() > 3 else i)
		fit_text(Vector2(fx_x, fyy), fxl[i], 15, Color(0.62, 1.0, 0.62), colw - 6)
	y += 24 + 20 * (int(ceil(fxl.size() / 2.0)) if fxl.size() > 3 else fxl.size())
	if has_tree:
		var pl: Dictionary = game.item_plan(id)
		var note := "Рецепт %d" % int(it.price)
		if pl.use.size() > 0:
			note += " · части уже есть"
		fit_text(Vector2(x, y + 6), note, 13, Color(INK, 0.55), inner)
		y += 22
	# «Входит в»
	var into := item_into(id)
	if into.size() > 0 and cr.end.y - 84 - y >= 36 + 22:
		text(Vector2(x, y + 14), "Входит в", 13, Color(INTO_COL, 0.9))
		var ix := x + 74
		var isz: float = min(40.0, cr.end.y - 84 - y - 8)
		for k in into:
			if ix + isz > x + inner:
				break
			var kr := Rect2(ix, y, isz, isz)
			buttons.append({"id": "it_" + k, "rect": kr})
			item_tile(kr, k, false, true, "into")
			ix += isz + 6
	return cr.end.y - 84


## Эффекты вещи списком строк.
func fx_list(fx: Dictionary) -> Array:
	var s := fx_text(fx)
	if s == "":
		return []
	# крит: «крит 25%» и «×2,5» — одна строка
	return Array(s.replace(", ×", " ×").split(", "))


const FX_NAME := {
	"power": "+%s Силы", "agility": "+%s Ловкости", "radiance": "+%s Магии", "damage": "+%s урона",
	"armor": "+%s брони", "hp": "+%s здоровья", "regen": "+%s реген.", "light_regen": "Маяку +%s света/с",
	"aura_armor": "аура: всем +%s брони", "aura_regen": "аура: всем +%s реген.", "block": "блок %s урона с удара", "onhit": "+%s урона к удару", "burn": "жжёт рядом: %s урона/с",
}

func fx_text(fx: Dictionary) -> String:
	var parts := []
	for k in fx.keys():
		var v: float = float(fx[k])
		if FX_NAME.has(k):
			parts.append(FX_NAME[k] % num(v))
		else:
			match k:
				"attack_speed": parts.append("+%d%% темпа атаки" % roundi(v * 100))
				"spell": parts.append("+%d%% к умениям" % roundi(v * 100))
				"cdr": parts.append("перезарядка −%d%%" % roundi(v * 100))
				"lifesteal": parts.append("вампиризм ударов %d%%" % roundi(v * 100))
				"spell_vamp": parts.append("вампиризм умений %d%%" % roundi(v * 100))
				"crit_chance": parts.append("крит %d%%" % roundi(v * 100))
				"crit_mult": parts.append("×%s" % num(v))
				"dodge": parts.append("уворот %d%%" % roundi(v * 100))
				"move": parts.append("скорость бега +%d%%" % roundi(v * 100))
				"burn_pct": parts.append("жжёт рядом: %s%% здоровья в секунду" % num(v * 100))
				"onhit_pct": parts.append("+%d%% к урону удара" % roundi(v * 100))
				"block_pct": parts.append("блок %d%% урона" % roundi(v * 100))
				"revive": parts.append("раз за забег возрождает на месте")
	return ", ".join(parts)


const STAT_NAME := {"power": "Сила", "agility": "Ловкость", "radiance": "Магия"}

func shop_row(r: Rect2, st: String, is_main: bool) -> void:
	var col: Color = STAT_COL[st]
	draw_style_box(sbox(Color(col.darkened(0.78), 0.95) if is_main else Color(1, 1, 1, 0.04), col if is_main else Color(GOLD, 0.25), 2, 12), r)
	var ic := r.position + Vector2(40, r.size.y / 2)
	draw_circle(ic, 27, Color(col.darkened(0.55), 0.95))
	draw_arc(ic, 27, 0, TAU, 40, Color(col, 0.8), 2, true)
	icon_tex("stat_" + st, ic, 34, col.lightened(0.3))
	var x0 := r.position.x + 80
	var name_s: String = STAT_NAME[st]
	text(Vector2(x0, r.position.y + 28), name_s, 20, col.lightened(0.25))
	var nw := font.get_string_size(name_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	var vs := str(int(game.eff_stats()[st]))
	text(Vector2(x0 + nw + 8, r.position.y + 28), vs, 16, Color(INK, 0.6))
	if is_main:
		var vw := font.get_string_size(vs, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var tag := Rect2(x0 + nw + vw + 18, r.position.y + 11, 98, 22)
		draw_style_box(sbox(Color(0.45, 0.33, 0.12, 0.95), GOLD_HI, 1, 11), tag)
		star(tag.position + Vector2(13, 11), 7, GOLD_HI)
		text(tag.position + Vector2(25, 16), "основной", 13, GOLD_HI)
	var pv: Array = game.facet_preview(st)
	var lines := stat_lines(st, pv[0], is_main)
	var tw := r.size.x - 80 - 152
	fit_text(Vector2(x0, r.position.y + 54), lines[0], 14, Color(INK, 0.75), tw)
	fit_text(Vector2(x0, r.position.y + 77), lines[1], 14, Color(0.62, 1.0, 0.62) if pv[0] > 0 else Color(INK, 0.45), tw)
	# кнопка покупки
	var near: bool = game.at_shop()
	var ok: bool = pv[0] > 0 and near
	var br := Rect2(r.end.x - 142, r.position.y + 12, 130, r.size.y - 24)
	buttons.append({"id": "buy_" + st, "rect": br})
	panel(br, 12, GOLD_HI if ok else Color(GOLD, 0.3), Color(0.55, 0.38, 0.12, 0.97) if ok else Color(0, 0, 0, 0.3), 2)
	var cost: int = int(pv[1])
	if ok:
		text_c(Vector2(br.get_center().x, br.position.y + 31), "+%d" % pv[0], 24, INK)
	elif pv[0] > 0:
		text_c(Vector2(br.get_center().x, br.position.y + 28), "+%d" % pv[0], 20, Color(INK, 0.5))
		if not v2():
			text_c(Vector2(br.get_center().x, br.position.y + 44), "к лавке", 13, Color(1.0, 0.6, 0.5, 0.9))
	else:
		text_c(Vector2(br.get_center().x, br.position.y + 28), "мало золота", 14, Color(INK, 0.5))
	var ct := str(cost)
	var cw := font.get_string_size(ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var cx := br.get_center().x - (cw + 22) / 2
	coin_small(Vector2(cx + 8, br.end.y - 16))
	text(Vector2(cx + 22, br.end.y - 10), ct, 16, GOLD_HI if pv[0] > 0 else Color(1.0, 0.6, 0.5, 0.8))


func coin_small(c: Vector2) -> void:
	draw_circle(c, 8, Color(0.55, 0.38, 0.1))
	draw_circle(c, 6.5, Color(1.0, 0.8, 0.3))


## Текст, ужатый по ширине.
func fit_text(p: Vector2, s: String, fs: int, c: Color, w: float) -> void:
	while fs > 11 and font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
		fs -= 1
	text(p, s, fs, c)


static func num(v: float, digits := 1) -> String:
	var t := String.num(v, digits)
	if t.ends_with(".0"):
		t = t.left(-2)
	return t.replace(".", ",")


## Строка 1: что даёт очко. Строка 2: как изменятся числа (или сколько не хватает).
func stat_lines(st: String, gain: int, is_main: bool) -> Array:
	var h: Dictionary = game.C_hero
	var desc := ""
	match st:
		"power":
			desc = "+%s здоровья за очко" % num(float(h.hp_per_power))
		"agility":
			desc = "+%s%% скорости атаки, +%s брони за очко" % [num(float(h.attack_speed_per_agility) * 100.0), num(float(h.armor_per_agility), 2)]
		"radiance":
			desc = "+%s%% к умениям, быстрее перезарядка" % num(float(h.spell_amp_per_radiance) * 100.0, 2)
	if is_main:
		desc += ", +%s урона" % num(float(h.damage_per_main), 2)
	if gain <= 0:
		return [desc, "Не хватает %d золота" % max(lens_price(st) - int(game.gold), 0)]
	var now: Dictionary = game.derived_for(game.eff_stats())
	var st2: Dictionary = game.eff_stats()
	st2[st] = int(st2[st]) + gain
	var nx: Dictionary = game.derived_for(st2)
	var parts := []
	match st:
		"power":
			parts.append("Здоровье %d → %d" % [int(now.max_hp), int(nx.max_hp)])
		"agility":
			parts.append("Атак в сек. %s → %s" % [num(1.0 / now.attack_cd, 2), num(1.0 / nx.attack_cd, 2)])
		"radiance":
			parts.append("Умения +%d%% → +%d%%" % [roundi((now.spell_amp - 1.0) * 100.0), roundi((nx.spell_amp - 1.0) * 100.0)])
	if is_main:
		parts.append("урон %s → %s" % [num(now.damage, 0), num(nx.damage, 0)])
	elif st == "agility":
		parts.append("броня %s → %s" % [num(now.armor), num(nx.armor)])
	elif st == "radiance":
		parts.append("перезарядка −%d%% → −%d%%" % [roundi((1.0 - now.cd_mult) * 100.0), roundi((1.0 - nx.cd_mult) * 100.0)])
	return [desc, ",  ".join(parts)]


## Карточка «Как растёт Смотритель»: что дают статы, какой основной, откуда берутся.
func draw_help(S: Vector2, main_stat: String) -> void:
	draw_rect(Rect2(Vector2.ZERO, S), Color(0.04, 0.02, 0.07, 0.75))
	buttons.clear()
	buttons.append({"id": "help", "rect": Rect2(Vector2.ZERO, S)})
	var h: Dictionary = game.C_hero
	var w := 820.0
	var hh := 470.0
	var r := Rect2(S.x / 2 - w / 2, S.y / 2 - hh / 2, w, hh)
	panel(r, 18, GOLD, Color(0.08, 0.1, 0.17, 0.94) if v2() else PANEL_HI, 3)
	text_c(Vector2(S.x / 2, r.position.y + 44), "Как растёт %s" % String(h.get("name", "Смотритель")), 28, GOLD_HI)
	var dd: Dictionary = game.derived_for(game.eff_stats())
	var rows := [
		["power", "Сила", "Живучесть: +%s здоровья за очко." % num(float(h.hp_per_power)), "Сейчас: %d здоровья" % int(dd.max_hp)],
		["agility", "Ловкость", "Темп атаки +%s%% и броня +%s за очко." % [num(float(h.attack_speed_per_agility) * 100.0), num(float(h.armor_per_agility), 2)], "Сейчас: %s атак/с, броня %s" % [num(1.0 / dd.attack_cd, 2), num(dd.armor)]],
		["radiance", "Магия", "Сила умений +%s%% за очко, перезарядка быстрее (до ×2)." % num(float(h.spell_amp_per_radiance) * 100.0, 2), "Сейчас: умения +%d%%, КД −%d%%" % [roundi((dd.spell_amp - 1.0) * 100.0), roundi((1.0 - dd.cd_mult) * 100.0)]],
	]
	var y := r.position.y + 76
	for row in rows:
		var isMain: bool = row[0] == main_stat
		var rr := Rect2(r.position.x + 24, y, w - 48, 74)
		panel(rr, 12, STAT_COL[row[0]] if isMain else Color(GOLD, 0.35), Color(STAT_COL[row[0]].darkened(0.7), 0.9) if isMain else PANEL, 3 if isMain else 2)
		draw_circle(rr.position + Vector2(38, 37), 26, Color(STAT_COL[row[0]].darkened(0.5), 0.95))
		icon_tex("stat_" + row[0], rr.position + Vector2(38, 37), 34, STAT_COL[row[0]].lightened(0.3))
		var name_s: String = row[1]
		text(rr.position + Vector2(78, 30), name_s, 22, STAT_COL[row[0]].lightened(0.25))
		if isMain:
			var nw := font.get_string_size(name_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
			var tag := Rect2(rr.position + Vector2(88 + nw, 10), Vector2(200, 26))
			draw_style_box(sbox(Color(0.45, 0.33, 0.12, 0.95), GOLD_HI, 1, 13), tag)
			star(tag.position + Vector2(16, 13), 8, GOLD_HI)
			text(tag.position + Vector2(30, 19), "основной: +%s урона" % num(float(h.damage_per_main), 2), 14, GOLD_HI)
		text(rr.position + Vector2(78, 56), row[2], 16, INK)
		var nwr := font.get_string_size(row[3], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		text(Vector2(rr.end.x - 16 - nwr, rr.position.y + 30), row[3], 14, Color(INK, 0.7))
		y += 82
	var pl: Dictionary = h.per_level
	var plm := float(h.get("per_level_mult", 1.0))
	var notes := [
		"Основной стат героя (со звездой) ещё и усиливает автоатаку: +%s урона за каждое очко." % num(float(h.damage_per_main), 2),
		"Статы растут сами с уровнем: +%s Силы, +%s Ловкости, +%s Магии." % [num(pl.power * plm, 1), num(pl.agility * plm, 1), num(pl.radiance * plm, 1)],
		"За уровень очко навыка: тап по «+» на умении. На 25-м уровне Пробуждение.",
		"Линзы статов дорожают с каждой покупкой: сначала соберите вещи, линзы — когда слоты заняты.",
	]
	for i in notes.size():
		text(Vector2(r.position.x + 32, y + 22 + i * 26), notes[i], 16, Color(INK, 0.9))
	text_c(Vector2(S.x / 2, r.end.y - 16), "Нажмите, чтобы закрыть", 14, Color(INK, 0.5))


## Описания умений: из меню «Умения героя» или долгим нажатием на умение.
func draw_skills(S: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, S), Color(0.04, 0.02, 0.07, 0.75))
	buttons.clear()
	buttons.append({"id": "help", "rect": Rect2(Vector2.ZERO, S)})
	var ab = game.abil
	var lst: Array = ab.active_list()
	for a in ab.list:
		if a.slot == "passive":
			lst.append(a)
	var w: float = min(880.0, S.x - 40)
	var row_h := 116.0 if v2() else 92.0
	var hh: float = 76 + lst.size() * row_h + 30
	var r := Rect2(S.x / 2 - w / 2, max(8.0, S.y / 2 - hh / 2), w, hh)
	panel(r, 18, GOLD, Color(0.08, 0.1, 0.17, 0.94) if v2() else PANEL_HI, 3)
	text_c(Vector2(S.x / 2, r.position.y + 44), "Умения: %s" % String(game.C_hero.get("name", "Смотритель")), 28, GOLD_HI)
	var slot_names := {"q": "1-е", "w": "2-е", "e": "3-е", "ult": "Ульта", "passive": "Пассивка"}
	var y := r.position.y + 70
	for a in lst:
		var rk: int = ab.rank(a)
		var mr: int = ab.max_rank(a)
		var rr := Rect2(r.position.x + 20, y, w - 40, row_h - 8)
		var is_ult: bool = a.slot == "ult"
		panel(rr, 12, Color(0.78, 0.55, 1.0, 0.8) if is_ult else Color(GOLD, 0.35), PANEL, 2)
		if v2():
			skill_row_v2(rr, a, rk, mr, is_ult, ab, slot_names)
			y += row_h
			continue
		var ic := rr.position + Vector2(42, rr.size.y / 2)
		draw_circle(ic, 32, Color(0.25, 0.19, 0.3))
		icon_tex(String(a.get("icon", a.type)), ic, 40, Color(1.0, 0.9, 0.62) if rk > 0 else Color(0.7, 0.68, 0.7, 0.6))
		draw_arc(ic, 32, 0, TAU, 40, Color(0.78, 0.55, 1.0) if is_ult else GOLD, 2, true)
		var x := rr.position.x + 88
		text(Vector2(x, rr.position.y + 28), String(a.name), 20, GOLD_HI)
		var nw := font.get_string_size(String(a.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var tag := "%s · ранг %d/%d" % [slot_names.get(a.slot, ""), rk, mr] if rk > 0 else "%s · с %d ур." % [slot_names.get(a.slot, ""), ab.req_level(a, 1)]
		text(Vector2(x + nw + 12, rr.position.y + 27), tag, 14, Color(INK, 0.6))
		# справа: перезарядка и урон сейчас
		var right := []
		if float(a.get("cd", 0.0)) > 0.0:
			right.append("КД %s с" % num(ab.cooldown(a)))
		if rk > 0 and a.has("dmg"):
			right.append("урон %d" % int(ab.power_of(a)))
		var rt := " · ".join(right)
		var rw := font.get_string_size(rt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		text(Vector2(rr.end.x - 14 - rw, rr.position.y + 27), rt, 15, Color(0.75, 0.85, 1.0))
		var lines := wrap_lines(String(a.get("desc", "")), 16, rr.end.x - 14 - x, 2)
		for li in lines.size():
			fit_text(Vector2(x, rr.position.y + 52 + li * 21), lines[li], 16, INK, rr.end.x - 14 - x)
		y += row_h
	text_c(Vector2(S.x / 2, r.end.y - 12), "Нажмите, чтобы закрыть · долгое нажатие на умение тоже открывает это окно", 14, Color(INK, 0.5))


func sk_val(a: Dictionary, key: String, rk: int):
	var v = a.get(key)
	if v is Array:
		return v[clampi(max(rk, 1) - 1, 0, v.size() - 1)] if v.size() > 0 else 0
	return v


func skill_row_v2(rr: Rect2, a: Dictionary, rk: int, mr: int, is_ult: bool, ab, slot_names: Dictionary) -> void:
	var col := Color(0.78, 0.55, 1.0) if is_ult else GOLD
	var ic := rr.position + Vector2(46, 38)
	draw_circle(ic, 32, Color(0.2, 0.17, 0.28))
	icon_tex(String(a.get("icon", a.type)), ic, 40, Color(1.0, 0.9, 0.62) if rk > 0 else Color(0.7, 0.68, 0.7, 0.6))
	draw_arc(ic, 32, 0, TAU, 40, col, 2, true)
	for k in mr:
		draw_circle(Vector2(ic.x + (k - (mr - 1) / 2.0) * 12, ic.y + 42), 3.5, GOLD_HI if k < rk else Color(0, 0, 0, 0.55))
	var x := rr.position.x + 94
	var xr := rr.end.x - 16
	text(Vector2(x, rr.position.y + 28), String(a.name), 21, GOLD_HI)
	var nw := font.get_string_size(String(a.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
	var tg := String(slot_names.get(a.slot, ""))
	var tgw := font.get_string_size(tg, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 16
	var tr := Rect2(x + nw + 12, rr.position.y + 11, tgw, 22)
	draw_style_box(sbox(Color(col, 0.18), Color(col, 0.6), 1, 11), tr)
	text_c(tr.get_center() + Vector2(0, 5), tg, 13, col.lightened(0.3))
	# справа: когда следующий ранг
	var nxt := ""
	if rk <= 0:
		nxt = "изучить с %d ур." % ab.req_level(a, 1)
	elif rk < mr:
		nxt = "ранг %d с %d ур." % [rk + 1, ab.req_level(a, rk + 1)]
	else:
		nxt = "макс. ранг"
	var nxw := font.get_string_size(nxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	text(Vector2(xr - nxw, rr.position.y + 28), nxt, 14, Color(INK, 0.6) if rk > 0 else GOLD_HI)
	# чипы с цифрами
	var chips := []
	if float(a.get("cd", 0.0)) > 0.0:
		chips.append(["КД %s с" % num(ab.cooldown(a)), Color(0.75, 0.85, 1.0)])
	if a.has("dmg") and a.slot != "passive" or a.has("dmg"):
		var pw: float = ab.power_of(a) if rk > 0 else 0.0
		chips.append(["урон %d" % int(pw) if rk > 0 else "урон с изучением", Color(1.0, 0.65, 0.5)])
	if a.has("chance"):
		chips.append(["шанс %d%%" % int(float(sk_val(a, "chance", rk)) * 100), Color(0.7, 1.0, 0.7)])
	for kv in [["radius", "радиус %d", 1.0, Color(0.8, 0.8, 0.9)], ["range", "дальн. %d", 1.0, Color(0.8, 0.8, 0.9)], ["stun", "оглуш. %s с", 0.0, Color(1.0, 0.9, 0.5)], ["slow", "замедл. %s%%", 100.0, Color(0.6, 0.85, 1.0)], ["taunt", "провокация %s с", 0.0, Color(1.0, 0.8, 0.6)], ["armor", "броня +%d", 1.0, Color(0.8, 0.8, 0.9)], ["haste", "темп +%s%%", 100.0, Color(0.7, 1.0, 0.7)], ["dur", "длит. %s с", 0.0, Color(0.8, 0.8, 0.9)]]:
		if a.has(kv[0]):
			var v = sk_val(a, kv[0], rk)
			var vs: String = (kv[1] % int(v)) if kv[2] == 1.0 else (kv[1] % num(float(v) * (kv[2] if kv[2] > 0.0 else 1.0), 1))
			chips.append([vs, kv[3]])
	var cx := x
	for ch in chips:
		var cw: float = font.get_string_size(ch[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 18
		if cx + cw > xr:
			break
		var cr := Rect2(cx, rr.position.y + 38, cw, 24)
		draw_style_box(sbox(Color(0, 0, 0, 0.3), Color(ch[1], 0.5), 1, 12), cr)
		text_c(cr.get_center() + Vector2(0, 5), ch[0], 14, ch[1])
		cx += cw + 6
	var lines := wrap_lines(String(a.get("desc", "")), 16, xr - x, 2)
	for li in lines.size():
		fit_text(Vector2(x, rr.position.y + 80 + li * 18), lines[li], 15, INK, xr - x)


## Перенос по словам в max_lines строк (последняя ужимается шрифтом через многоточие не нужна: описания короткие).
func wrap_lines(s: String, fs: int, w: float, max_lines: int) -> Array:
	var out := []
	var cur := ""
	for word in s.split(" "):
		var t := word if cur == "" else cur + " " + word
		if font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w and cur != "":
			out.append(cur)
			cur = word
		else:
			cur = t
	if cur != "":
		out.append(cur)
	if out.size() > max_lines:
		var tail := " ".join(out.slice(max_lines - 1))
		out = out.slice(0, max_lines - 1)
		out.append(tail)
	return out


func star(c: Vector2, rad: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2 + TAU * i / 10.0
		pts.append(c + Vector2(cos(a), sin(a)) * (rad if i % 2 == 0 else rad * 0.45))
	draw_colored_polygon(pts, col)


## Портрет: живая модель героя в круге.
func portrait(c: Vector2, key: String, k := 1.0) -> void:
	var r := 34.0 * k
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in 40:
		var a := TAU * i / 40.0
		var d := Vector2(cos(a), sin(a))
		pts.append(c + d * r)
		uvs.append(Vector2(0.5, 0.5) + d * 0.5)
	draw_colored_polygon(pts, Color.WHITE, uvs, get_portrait(key))


## Запасной рисованный портрет (без 3D).
func portrait_flat(c: Vector2, key: String, k := 1.0) -> void:
	if key == "signal":
		# капюшон и ракетница
		draw_colored_polygon(PackedVector2Array([c + Vector2(-20, 22) * k, c + Vector2(-16, -8) * k, c + Vector2(0, -24) * k, c + Vector2(16, -8) * k, c + Vector2(20, 22) * k]), Color(0.18, 0.55, 0.5))
		draw_circle(c + Vector2(0, 2) * k, 11 * k, Color(0.93, 0.76, 0.62))
		draw_circle(c + Vector2(-4, 1) * k, 2 * k, Color(0.1, 0.1, 0.1))
		draw_circle(c + Vector2(4, 1) * k, 2 * k, Color(0.1, 0.1, 0.1))
		draw_circle(c + Vector2(18, -16) * k, 5 * k, Color(1.0, 0.6, 0.2))
		draw_circle(c + Vector2(18, -16) * k, 9 * k, Color(1.0, 0.6, 0.2, 0.3))
	else:
		draw_circle(c + Vector2(0, 2) * k, 13 * k, Color(0.9, 0.7, 0.55))
		draw_colored_polygon(PackedVector2Array([c + Vector2(-15, -4) * k, c + Vector2(0, -18) * k, c + Vector2(15, -4) * k]), Color(0.75, 0.35, 0.2))
		draw_circle(c + Vector2(-5, 2) * k, 2 * k, Color(0.1, 0.1, 0.1))
		draw_circle(c + Vector2(5, 2) * k, 2 * k, Color(0.1, 0.1, 0.1))
		draw_rect(Rect2(c + Vector2(10, -20) * k, Vector2(16, 9) * k), Color(0.6, 0.6, 0.65))
		draw_rect(Rect2(c + Vector2(16, -11) * k, Vector2(4, 22) * k), Color(0.45, 0.3, 0.18))


func lighthouse_icon(c: Vector2, ratio: float) -> void:
	draw_circle(c + Vector2(0, -12), 12, Color(1.0, 0.85, 0.4, 0.25 + 0.5 * ratio))
	draw_colored_polygon(PackedVector2Array([c + Vector2(-8, 18), c + Vector2(-5, -8), c + Vector2(5, -8), c + Vector2(8, 18)]), Color(0.92, 0.88, 0.8))
	draw_rect(Rect2(c + Vector2(-6, 0), Vector2(12, 4)), Color(0.75, 0.2, 0.15))
	draw_rect(Rect2(c + Vector2(-7, 9), Vector2(14, 4)), Color(0.75, 0.2, 0.15))
	draw_rect(Rect2(c + Vector2(-5, -15), Vector2(10, 7)), Color(1.0, 0.85, 0.45).lerp(Color(0.3, 0.3, 0.3), 1.0 - ratio))
	draw_colored_polygon(PackedVector2Array([c + Vector2(-7, -15), c + Vector2(0, -22), c + Vector2(7, -15)]), Color(0.75, 0.2, 0.15))


func coin(c: Vector2) -> void:
	draw_circle(c, 13, Color(0.55, 0.38, 0.1))
	draw_circle(c, 11, Color(1.0, 0.8, 0.3))
	draw_circle(c + Vector2(-3, -3), 4, Color(1, 1, 0.8, 0.7))


## Стат в панели героя: значок, число; основной в золотой рамке со звездой. Возвращает ширину.
func stat_pill(p: Vector2, st: String, v: int, is_main: bool) -> float:
	var t := str(v)
	var w: float = 30.0 + font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + (16.0 if is_main else 0.0)
	var r := Rect2(p, Vector2(w, 22))
	draw_style_box(sbox(Color(0.45, 0.33, 0.12, 0.9) if is_main else Color(0, 0, 0, 0.35), GOLD_HI if is_main else Color(0, 0, 0, 0), 1 if is_main else 0, 11), r)
	icon_tex("stat_" + st, p + Vector2(13, 11), 18, STAT_COL[st])
	text(p + Vector2(25, 16), t, 15, INK)
	if is_main:
		star(Vector2(r.end.x - 10, p.y + 11), 6, GOLD_HI)
	return w


func big_btn(id: String, r: Rect2, label: String, active: bool) -> void:
	buttons.append({"id": id, "rect": r})
	panel(r, 14, GOLD_HI if active else Color(GOLD, 0.5), Color(0.55, 0.38, 0.12, 0.95) if active else PANEL, 3)
	text_c(r.get_center() + Vector2(0, 8), label, 22, INK if active else Color(INK, 0.6))


## Ключ от лестницы Бездны: кнопка внизу по центру (носитель — «Бросить», рядом с ключом на полу — «Поднять») и строка о том, у кого он.
func draw_key_button(S: Vector2, B: float) -> void:
	if not game.key_on:
		return
	var me = game.hero_by_slot.get(game.local_slot)
	var mine: bool = game.is_key_carrier(me)
	var near: bool = me != null and game.key_holder < 0 and me.pos.distance_to(game.key_pos) <= game.KEY_PICK_R
	var who := "лежит на полу"
	if mine:
		who = "у вас: бросьте, чтобы биться"
	elif game.key_holder >= 0:
		who = "несёт игрок %d" % (game.key_holder + 1)
	text_c(Vector2(S.x / 2.0, 150), "Ключ от лестницы: " + who, 17, GOLD_HI)
	if not (mine or near):
		return
	var c := Vector2(S.x / 2.0, B - 62)
	buttons.append({"id": "key", "c": c, "r": 40.0})
	draw_circle(c + Vector2(0, 4), 44.0, Color(0, 0, 0, 0.4))
	draw_circle(c, 42.0, Color(0.12, 0.09, 0.15))
	draw_circle(c, 38.0, Color(0.34, 0.27, 0.1))
	draw_arc(c, 37.0, 0, TAU, 48, Color(GOLD_HI, 0.9), 3, true)
	draw_key_glyph(c, 38.0, Color(1.0, 0.88, 0.4))
	text_c(c + Vector2(0, 57), "Бросить" if mine else "Поднять", 15, INK)


## Значок ключа: кольцо, стержень и два зубца.
func draw_key_glyph(c: Vector2, r: float, col: Color) -> void:
	var ring := c + Vector2(-0.3, -0.3) * r
	draw_arc(ring, r * 0.25, 0, TAU, 24, col, 4.0, true)
	var tip := c + Vector2(0.5, 0.5) * r
	draw_line(ring + Vector2(0.18, 0.18) * r, tip, col, 4.0, true)
	draw_line(c + Vector2(0.3, 0.3) * r, c + Vector2(0.5, 0.1) * r, col, 4.0, true)
	draw_line(c + Vector2(0.45, 0.45) * r, c + Vector2(0.62, 0.28) * r, col, 4.0, true)


func ability(id: String, c: Vector2, r: float, label: String, cd_left: float, cd: float, icon: String, locked_lvl := 0, rank := 0, max_rank := 0, learn_id := "", passive := false) -> void:
	buttons.append({"id": id, "c": c, "r": r})
	if learn_id != "":
		learn_badges.append([learn_id, c, r])
	draw_circle(c + Vector2(0, 4), r + 4, Color(0, 0, 0, 0.4))
	draw_circle(c, r + 4, Color(0.12, 0.09, 0.15))
	var ec := elem_col(icon)
	draw_circle(c, r, Color(0.18, 0.22, 0.32) if icon == "recall" else Color(0.25, 0.19, 0.3))
	if icon != "recall":
		# цветная плашка по стихии героя: мягкий градиент к центру и тонкая рамка
		draw_circle(c, r, Color(ec, 0.55))
		draw_circle(c + Vector2(-r * 0.2, -r * 0.25), r * 0.55, Color(ec.lightened(0.25), 0.3))
		draw_arc(c, r - 1.5, 0, TAU, 48, Color(ec, 0.9), 3, true)
	if locked_lvl > 0:
		icon_tex(icon, c, r * 1.15, Color(0.6, 0.58, 0.62, 0.5))
		draw_circle(c, r, Color(0, 0, 0, 0.5))
		text_c(c + Vector2(0, 7), "ур. %d" % locked_lvl, 19 if r < 60 else 22, Color(INK, 0.85))
		draw_arc(c, r, 0, TAU, 64, Color(GOLD, 0.35), 3, true)
		if not v2():
			text_c(c + Vector2(0, r + 19), label, 15, Color(INK, 0.6))
		return
	if rank == 0:
		# ещё не изучено, но можно: тусклая иконка, «+» горит сверху
		icon_tex(icon, c, r * 1.15, Color(0.75, 0.72, 0.7, 0.55))
		draw_circle(c, r, Color(0, 0, 0, 0.35))
		draw_arc(c, r, 0, TAU, 64, Color(GOLD, 0.5), 3, true)
		if not v2():
			text_c(c + Vector2(0, r + 19), label, 15, Color(INK, 0.75))
		return
	if max_rank > 0:
		for k in max_rank:
			var a := PI / 2 + (k - (max_rank - 1) / 2.0) * 0.22
			draw_circle(c + Vector2(cos(a), sin(a)) * (r - 7), 3.5, GOLD_HI if k < rank else Color(0, 0, 0, 0.5))
	# иконка (game-icons.net, см. assets/icons/CREDITS.md); без файла — простой значок
	if not icon_tex(icon, c, r * 1.15, Color(1.0, 0.9, 0.62)):
		ability_icon(c, r, icon, Color(1.0, 0.88, 0.5))
	var ready := cd_left <= 0
	if passive:
		draw_arc(c, r, 0, TAU, 48, Color(GOLD, 0.7), 3, true)
		if not v2():
			text_c(c + Vector2(0, r + 17), label, 13, Color(INK, 0.85))
		return
	# кулдаун как в мобильных MOBA: тёмный сектор убывает по часовой, по краю бежит светлая стрелка,
	# секунды в центре (последнюю — с десятыми), в момент готовности вспышка и расходящееся кольцо
	var now := Time.get_ticks_msec()
	if float(cd_prev.get(id, 0.0)) > 0.0 and ready:
		ready_flash[id] = now
	cd_prev[id] = cd_left
	if not ready:
		var frac: float = clamp(cd_left / max(cd, 0.01), 0, 1)
		draw_circle(c, r, Color(0, 0, 0, 0.25))
		var a0 := -PI / 2 + TAU * (1.0 - frac)
		var pts := PackedVector2Array([c])
		for i in 33:
			var a := a0 + TAU * frac * i / 32.0
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		draw_colored_polygon(pts, Color(0, 0, 0, 0.55))
		var hand := Vector2.from_angle(a0)
		draw_line(c, c + hand * r, Color(GOLD_HI, 0.85), 3, true)
		draw_arc(c, r, -PI / 2, a0, 48, Color(GOLD_HI, 0.9), 4, true)   # пройденная часть обода
		draw_arc(c, r, a0, -PI / 2 + TAU, 48, Color(GOLD, 0.35), 4, true)
		var t := "%.1f" % cd_left if cd_left < 1.0 else "%d" % int(ceil(cd_left))
		text_c(c + Vector2(1, 13), t, 30, Color(0, 0, 0, 0.7))
		text_c(c + Vector2(0, 11), t, 30, INK)
	else:
		draw_arc(c, r, 0, TAU, 64, GOLD_HI, 4, true)
		draw_arc(c, r + 6, 0, TAU, 64, Color(GOLD_HI, 0.25), 3, true)
	var ft := (now - int(ready_flash.get(id, -100000))) / 1000.0
	if ft < 0.5:
		var k := 1.0 - ft / 0.5
		draw_circle(c, r, Color(1.0, 0.95, 0.75, 0.55 * k * k))
		draw_arc(c, r + 4 + ft * 50, 0, TAU, 64, Color(GOLD_HI, k), 5 * k + 1, true)
	if not v2():
		text_c(c + Vector2(0, r + 19), label, 15, INK)


## Точка на дуге вокруг кнопки атаки: угол в градусах от «влево» (0) по часовой вверх (90 — прямо вверх).
static func arc_pt(rad: float, deg: float) -> Vector2:
	var a := deg_to_rad(deg)
	return Vector2(cos(a), -sin(a)) * rad


## Кнопка атаки: тап/удержание — бить, держать 0,6 с — авто-атака вкл/выкл.
func draw_attack(c: Vector2, r: float) -> void:
	buttons.append({"id": "attack", "c": c, "r": r})
	var held := attack_index >= 0
	draw_circle(c + Vector2(0, 5), r + 6, Color(0, 0, 0, 0.4))
	draw_circle(c, r + 6, Color(0.12, 0.09, 0.15))
	draw_circle(c, r, Color(0.36, 0.2, 0.16) if held else Color(0.27, 0.17, 0.2))
	icon_tex("attack", c, r * 1.1, Color(1.0, 0.92, 0.7) if held else Color(1.0, 0.86, 0.6))
	draw_arc(c, r, 0, TAU, 64, GOLD_HI, 4, true)
	if auto_attack:
		# авто: вращающаяся дуга и подпись
		var t := Time.get_ticks_msec() / 600.0
		draw_arc(c, r + 9, t, t + PI * 0.7, 24, Color(0.6, 1.0, 0.55, 0.9), 4, true)
		draw_arc(c, r + 9, t + PI, t + PI * 1.7, 24, Color(0.6, 1.0, 0.55, 0.9), 4, true)
		var tag := Rect2(c + Vector2(-34, -r - 30), Vector2(68, 24))
		draw_style_box(sbox(Color(0.2, 0.42, 0.18, 0.95), Color(0.6, 1.0, 0.55), 1, 12), tag)
		text_c(tag.get_center() + Vector2(0, 6), "АВТО", 15, INK)
	if held and not attack_toggled:
		# прогресс удержания до переключения
		var f: float = clamp(attack_t / HOLD_AUTO, 0.0, 1.0)
		draw_arc(c, r + 9, -PI / 2, -PI / 2 + TAU * f, 48, Color(GOLD_HI, 0.9), 5, true)


var atk_c := Vector2.ZERO   # центр кнопки атаки: от него «+» выносятся наружу
var learn_badges := []  # [id, центр, радиус] — «+» рисуем поверх всех кнопок умений


## Ульта выделена: фиолетовое сияние и золотая «корона» лучей вокруг кнопки.
func ult_ring(c: Vector2, r: float, learned: bool) -> void:
	var a := 1.0 if learned else 0.55
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 400.0)
	draw_circle(c, r + 14, Color(0.55, 0.3, 0.95, (0.16 + 0.1 * pulse) * a))
	draw_arc(c, r + 9, 0, TAU, 64, Color(0.78, 0.55, 1.0, 0.9 * a), 3, true)
	for k in 12:
		var d := Vector2.from_angle(TAU * k / 12.0 - PI / 2)
		var l := 7.0 if k % 3 == 0 else 4.0
		draw_line(c + d * (r + 11), c + d * (r + 11 + l), Color(GOLD_HI, 0.95 * a), 3 if k % 3 == 0 else 2, true)


## «+» как в Mobile Legends: отдельная круглая кнопка снаружи умения (от кнопки атаки вверх-наружу),
## крупная и с большой зоной касания. Кладётся в конец buttons: hit() идёт с конца, значит «+» важнее умения под ним.
func learn_badge(id: String, c: Vector2, r: float) -> void:
	var br := 21.0
	# у ульты в углу «+» вверх-вправо: слева над ней подпись соседнего умения
	var dir := (c - atk_c).normalized() if c.distance_to(atk_c) > 1.0 else Vector2(0.6, -1.0).normalized()
	dir = (dir + Vector2(0, -0.9)).normalized()
	var p := c + dir * (r + br + 6)
	buttons.append({"id": id, "c": p, "r": br + 13})
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 180.0)
	draw_arc(c, r + 5, 0, TAU, 64, Color(GOLD_HI, 0.35 + 0.4 * pulse), 4, true)
	draw_circle(p + Vector2(0, 3), br + 3, Color(0, 0, 0, 0.45))
	draw_circle(p, br + 4 * pulse, Color(GOLD_HI, 0.25))
	draw_circle(p, br, Color(0.95, 0.74, 0.3))
	draw_arc(p, br, 0, TAU, 32, Color(1, 0.95, 0.8), 2.5, true)
	var w := br * 0.55
	draw_line(p - Vector2(w, 0), p + Vector2(w, 0), Color(0.2, 0.1, 0.05), 5, true)
	draw_line(p - Vector2(0, w), p + Vector2(0, w), Color(0.2, 0.1, 0.05), 5, true)


var icon_cache := {}
## Цвет плашки умения по стихии героя (ключ → иконка умения героя).
const ELEM_COL := {"signal": "f2c14e", "smith": "e0703a", "weaver": "6fb7d6", "bellringer": "d9b44a", "harpooner": "3f8fc4", "ashbearer": "e5532d", "mistblade": "8a6fd1", "houndmaster": "7bb35a", "gunner": "c28a4a", "stormcaller": "5cc8f0", "lightbearer": "ffe9a0", "sapper": "d98a3a"}
var elem_by_icon := {}
func elem_col(icon: String) -> Color:
	if elem_by_icon.is_empty():
		for k in game.C_heroes.heroes:
			for a in game.C_heroes.heroes[k].abilities:
				elem_by_icon[String(a.get("icon", a.type))] = Color.html(ELEM_COL.get(k, "888888"))
	return elem_by_icon.get(icon, Color(0.45, 0.35, 0.55))

## Иконка из assets/icons/<name>.svg (белая, красится цветом). false — файла нет.
func icon_tex(name: String, c: Vector2, sz: float, col: Color) -> bool:
	if not icon_cache.has(name):
		var path := "res://assets/icons/%s.svg" % name
		icon_cache[name] = load(path) if ResourceLoader.exists(path) else null
	var t: Texture2D = icon_cache[name]
	if t == null:
		return false
	draw_texture_rect(t, Rect2(c - Vector2(sz, sz) / 2, Vector2(sz, sz)), false, col)
	return true


## Простые значки по типу умения (пока нет нарисованных иконок).
func ability_icon(c: Vector2, r: float, type: String, col: Color) -> void:
	var w := 4.0 if r > 50 else 3.0
	match type:
		"line":
			draw_line(c + Vector2(-0.5, 0.5) * r, c + Vector2(0.5, -0.5) * r, col, w + 1, true)
			draw_colored_polygon(PackedVector2Array([c + Vector2(0.55, -0.55) * r, c + Vector2(0.2, -0.45) * r, c + Vector2(0.45, -0.2) * r]), col)
		"chain":
			draw_polyline(PackedVector2Array([c + Vector2(-0.55, 0.3) * r, c + Vector2(-0.2, -0.35) * r, c + Vector2(0.1, 0.3) * r, c + Vector2(0.5, -0.35) * r]), col, w, true)
		"nova":
			draw_circle(c, r * 0.16, col)
			draw_arc(c, r * 0.36, 0, TAU, 32, col, w, true)
			draw_arc(c, r * 0.58, 0, TAU, 40, Color(col, 0.6), w, true)
		"cone":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-0.5, 0) * r, c + Vector2(0.5, -0.45) * r, c + Vector2(0.5, 0.45) * r]), Color(col, 0.75))
		"zone":
			draw_circle(c + Vector2(0, 0.1) * r, r * 0.45, Color(col, 0.35))
			draw_arc(c + Vector2(0, 0.1) * r, r * 0.45, 0, TAU, 32, col, w, true)
		"wall":
			for k in 3:
				draw_rect(Rect2(c + Vector2(-0.45 + k * 0.33, -0.45) * r, Vector2(0.24, 0.9) * r), col)
		"hook":
			draw_line(c + Vector2(0.5, -0.5) * r, c + Vector2(-0.1, 0.1) * r, col, w, true)
			draw_arc(c + Vector2(-0.2, 0.15) * r, r * 0.22, 0.2, PI + 0.6, 16, col, w, true)
		"execute":
			draw_line(c + Vector2(-0.45, -0.45) * r, c + Vector2(0.45, 0.45) * r, col, w + 1, true)
			draw_line(c + Vector2(0.45, -0.45) * r, c + Vector2(-0.45, 0.45) * r, col, w + 1, true)
		_:
			draw_circle(c, r * 0.3, col)


## Текст копится и рисуется пачкой (flush_text): сначала все обводки, потом все буквы,
## сгруппировано по размеру шрифта. Раньше каждая надпись чередовала текстуры шрифта
## с плашками, и интерфейс стоил ~160 вызовов отрисовки за кадр — дороже всего 3D.
var tq: Array = []

func text(p: Vector2, s: String, fs: int, c: Color) -> void:
	tq.append([p, s, fs, c])


func flush_text() -> void:
	if tq.is_empty():
		return
	tq.sort_custom(func(a, b): return a[2] < b[2])
	for t in tq:
		draw_string_outline(font, t[0], t[1], HORIZONTAL_ALIGNMENT_LEFT, -1, t[2], 4, Color(0, 0, 0, 0.6 * t[3].a))
	for t in tq:
		draw_string(font, t[0], t[1], HORIZONTAL_ALIGNMENT_LEFT, -1, t[2], t[3])
	tq.clear()


func text_c(p: Vector2, s: String, fs: int, c: Color) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	text(p - Vector2(w / 2, 0), s, fs, c)
