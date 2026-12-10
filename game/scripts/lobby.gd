extends Control
## Главное меню, выбор Смотрителя и лобби кооператива. Рисуется своими кнопками в стиле HUD,
## чтобы одинаково работало пальцем и мышью.
## Экраны: menu — арт с четырьмя героями и кнопки; pick — выбор героя (общий для соло и коопа):
## слева сетка портретов, справа крупная карточка с живой моделью, статами и умениями, внизу
## «Подтвердить выбор»; join — ввод кода; lobby — слоты комнаты.
## Масштаб и отступы от вырезов берём у HUD (uk, ins), поэтому на телефоне всё того же размера, что в бою.
## Превью: -- --menu, --pick [--pick-hero=smith], --menu --fake-room [--pick-coop] (лобби с тремя игроками без сети).

const SessionScript = preload("res://scripts/net/session.gd")
const HeroStage = preload("res://scripts/hero_stage.gd")
const HudScriptRef = preload("res://scripts/hud.gd")

var main
var session
var screen := "menu"      # menu / pick / join / lobby
var save_coop := false  # в коопе входить с сохранённым героем только по явному «да»
var saved := {}         # dev: запись RunSave для кнопки «Продолжить»
var pick_mode := "solo"   # solo — подтверждение начинает забег; coop — выбор в слот комнаты и «готов»
var pick_key := ""        # кто сейчас открыт в карточке (ещё не подтверждён)
var auto_pick_done := false   # в комнате выбор героя открывается сам один раз
var typed := ""
var buttons := []
var font: Font
var note := ""            # строка подсказки внизу (ошибка, «ссылка скопирована»)
var note_t := 0.0
var k := 1.0              # масштаб интерфейса (как у HUD)
var keyart: Texture2D
var stage: SubViewport    # живая модель героя для карточки
var icons := {}
var fake_code := ""

const VERSION_TAG := "__VERSION__"   # workflow подставляет номер из game/VERSION
const LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ"
const GOLD := Color(0.86, 0.69, 0.36)
const GOLD_HI := Color(1.0, 0.88, 0.55)
const PANEL := Color(0.1, 0.08, 0.13, 0.92)
const PANEL_HI := Color(0.2, 0.15, 0.24, 0.96)
const INK := Color(0.96, 0.92, 0.84)
const DIM := Color(0.96, 0.92, 0.84, 0.55)
const OK_C := Color(0.5, 0.9, 0.55)
const SLOT_COLS := [Color(0.95, 0.8, 0.35), Color(0.45, 0.75, 1.0), Color(0.55, 0.9, 0.5), Color(0.95, 0.5, 0.65)]
const STAT_NAME := {"power": "Сила", "agility": "Ловкость", "radiance": "Магия"}
const STAT_COL := {"power": Color(0.95, 0.45, 0.35), "agility": Color(0.45, 0.9, 0.5), "radiance": Color(0.55, 0.75, 1.0)}
const SLOT_NAME := {"q": "Умение", "w": "Умение", "passive": "Пассивка", "ult": "Ульта"}
const EDGE := 28.0
const EDGE_T := 14.0
const EDGE_B := 18.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a == "--confirm-exit":
			confirm_exit = true
		if a.begins_with("--note="):   # превью плашки: -- --menu --note=текст
			show_note(a.substr(7), 60.0)
		elif a.begins_with("--pick-hero="):
			pick_key = a.substr(12)
	font = ThemeDB.fallback_font
	if ResourceLoader.exists("res://assets/ui/font.ttf"):
		font = load("res://assets/ui/font.ttf")
	if ResourceLoader.exists("res://assets/ui/keyart.jpg"):
		keyart = load("res://assets/ui/keyart.jpg")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	session.changed.connect(queue_redraw)
	stage = SubViewport.new()
	stage.set_script(HeroStage)
	add_child(stage)
	if "--fake-room" in args:
		fake_lobby()


## Превью лобби без релея: три игрока, я во втором слоте.
func fake_lobby() -> void:
	session.status = "open"
	session.my_slot = 1
	session.slots = [{"hero": "smith", "ready": true, "online": true}, {"hero": "weaver", "ready": false, "online": true},
		{"hero": "signal", "ready": true, "online": true}, {}]
	fake_code = "KMRX"
	auto_pick_done = true
	screen = "lobby"
	if "--pick-coop" in OS.get_cmdline_user_args():
		open_pick("coop")


func show_note(s: String, secs := 4.0) -> void:
	note = s
	note_t = secs


## Открыть выбор героя: соло — из меню, кооп — из комнаты.
func open_pick(mode: String) -> void:
	pick_mode = mode
	var cur := ""
	if mode == "coop" and session.my_slot >= 0:
		cur = String(session.slots[session.my_slot].get("hero", ""))
	elif main:
		cur = main.hero_key
	var list := hero_list()
	if pick_key == "" or not (pick_key in list):
		pick_key = cur if cur in list else (list[0] if list.size() > 0 else "signal")
	screen = "pick"


func confirm_pick() -> void:
	if pick_mode == "coop":
		session.pick(pick_key)
		if not session.is_host:
			session.set_ready(true)
		screen = "lobby"
	else:
		main.pick(pick_key)
		main.show_lobby(false)
		screen = "menu"


func _process(_delta: float) -> void:
	size = get_viewport_rect().size
	note_t -= _real_dt()   # в меню time_scale = 0, поэтому реальное время
	k = main.hud.uk if main and main.hud else 1.0
	# В комнате сначала выбираем героя (как в одиночной игре), потом ждём остальных
	if visible and screen == "lobby" and not auto_pick_done and session.status == "open" and session.my_slot >= 0 and not session.in_game:
		auto_pick_done = true
		open_pick("coop")
	if screen == "menu":
		auto_pick_done = false
	if stage:
		var on: bool = visible and screen == "pick"
		if on != (stage.render_target_update_mode == SubViewport.UPDATE_ALWAYS):
			stage.set_active(on)
	queue_redraw()


var _last_ms := 0
func _real_dt() -> float:
	var now := Time.get_ticks_msec()
	var dt := 0.0 if _last_ms == 0 else (now - _last_ms) / 1000.0
	_last_ms = now
	return dt


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var p = null
	if event is InputEventScreenTouch and event.pressed:
		p = event.position / k
	if p != null:
		var id = hit(p)
		if id != null:
			press(id)
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		if screen == "join":
			var ch := char(event.unicode).to_upper()
			if LETTERS.contains(ch) and ch != "":
				press("k_" + ch)
			elif event.keycode == KEY_BACKSPACE:
				press("erase")
			elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
				press("join_go")
		elif screen == "pick":
			var list := hero_list()
			var i := list.find(pick_key)
			if event.keycode in [KEY_DOWN, KEY_RIGHT, KEY_S, KEY_D]:
				pick_key = list[(i + 1) % list.size()]
			elif event.keycode in [KEY_UP, KEY_LEFT, KEY_W, KEY_A]:
				pick_key = list[(i - 1 + list.size()) % list.size()]
			elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER or event.keycode == KEY_SPACE:
				press("confirm")
			elif event.keycode == KEY_ESCAPE:
				press("pick_back")


func hit(p: Vector2):
	for i in range(buttons.size() - 1, -1, -1):
		if buttons[i].rect.grow(4).has_point(p):
			return buttons[i].id
	return null


func press(id: String) -> void:
	match id:
		"solo":
			open_pick("solo")
		"continue":
			main.continue_run()
		"save_coop":
			save_coop = not save_coop
		"quit":
			confirm_exit = true
		"exit_cancel":
			confirm_exit = false
		"exit_yes":
			do_quit()
		"exit_panel":
			pass
		"create":
			session.host(main.relay_url(), main.hero_key)
			screen = "lobby"
		"join":
			screen = "join"
			typed = ""
		"back":
			if session.active():
				session.leave()
			screen = "menu"
		"pick_back":
			screen = "lobby" if pick_mode == "coop" else "menu"
		"confirm":
			confirm_pick()
		"change_hero":
			open_pick("coop")
		"erase":
			typed = typed.substr(0, max(typed.length() - 1, 0))
		"join_go":
			if typed.length() == 4:
				session.join(main.relay_url(), typed)
				screen = "lobby"
		"invite":
			share_link()
		"ready":
			session.set_ready(not session.slots[session.my_slot].get("ready", false))
		"start":
			session.start()
		_:
			if id.begins_with("k_") and typed.length() < 4:
				typed += id.substr(2)
			elif id.begins_with("hero_"):
				pick_key = id.substr(5)
	queue_redraw()


func room_code() -> String:
	var c: String = session.code()
	return c if c != "" else fake_code


## Ссылка-приглашение: системное «Поделиться» на телефоне, иначе копия в буфер.
func invite_link() -> String:
	var base := "https://atoshik.github.io/hero-siege-port/"
	if OS.has_feature("web"):
		base = String(JavaScriptBridge.eval("location.origin + location.pathname", true))
	return "%s?room=%s" % [base, room_code()]


func share_link() -> void:
	var link := invite_link()
	if OS.has_feature("web"):
		var js := "(function(){var u=%s; if (navigator.share) { navigator.share({title:'Beacon Hero Siege', text:'Встань со мной на мост. Код комнаты %s', url:u}).catch(function(){}); return 'share'; } return 'copy';})()" % [JSON.stringify(link), room_code()]
		var how = JavaScriptBridge.eval(js, true)
		if how == "share":
			return
	DisplayServer.clipboard_set(link)
	show_note("Ссылка скопирована: " + link)


# ================= Данные героев =================

## Смотрители в порядке heroes.json → order (только playable).
func hero_list() -> Array:
	var tbl: Dictionary = SessionScript.hero_table()
	var order: Array = Cfg.load_json("heroes").get("order", []) if FileAccess.file_exists("res://config/heroes.json") else []
	var out := []
	for key in order:
		if tbl.has(key) and SessionScript.hero_open(tbl[key]):
			out.append(key)
	for key in SessionScript.playable_heroes():
		if not (key in out):
			out.append(key)
	return out


func hero_data(key: String) -> Dictionary:
	return SessionScript.hero_table().get(key, {})


func hero_name(key: String) -> String:
	return String(hero_data(key).get("name", key))


# ================= Отрисовка =================

func _draw() -> void:
	buttons.clear()
	var full := size
	draw_background(full)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(k, k))
	var S := full / k
	var ins: Dictionary = main.hud.ins if main and main.hud else {"l": 0.0, "r": 0.0, "t": 0.0, "b": 0.0}
	var box := Rect2(Vector2(ins.l / k + EDGE, ins.t / k + EDGE_T), Vector2.ZERO)
	box.end = Vector2(S.x - ins.r / k - EDGE, S.y - ins.b / k - EDGE_B)
	match screen:
		"menu": draw_menu(S, box)
		"pick": draw_pick(S, box)
		"join": draw_join(S)
		"lobby": draw_lobby(S, box)
	if note_t > 0 and note != "":
		# подсказка внизу: плашка, чтобы причину выхода было видно
		var al: float = clamp(note_t, 0, 1)
		var w: float = font.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 60
		var nr := Rect2(S.x / 2 - w / 2, box.end.y - 120, w, 46)
		panel(nr, 23, Color(GOLD, al), Color(0.1, 0.06, 0.14, 0.9 * al))
		text_c(Vector2(S.x / 2, nr.position.y + 30), note, 20, Color(INK, al))


## Арт «по cover»: заполняет экран без полос, лишнее обрезается по краям.
## В меню арт яркий, на остальных экранах притушен, чтобы читался текст.
func draw_background(full: Vector2) -> void:
	if keyart == null or (main and main.menu_live and main.world):
		if screen != "menu" or keyart == null:
			draw_rect(Rect2(Vector2.ZERO, full), Color(0.04, 0.02, 0.07, 0.72 if screen == "menu" else 0.8))
		if screen == "menu":
			vignette(full)
		if screen == "menu" and keyart != null:
			grad_h(Rect2(full.x * 0.55, 0, full.x * 0.45, full.y), Color(0.03, 0.02, 0.06, 0.0), Color(0.03, 0.02, 0.06, 0.8))
			grad_h(Rect2(0, 0, full.x * 0.55, full.y * 0.4), Color(0.03, 0.02, 0.06, 0.55), Color(0.03, 0.02, 0.06, 0.0))
		return
	if false:
		draw_rect(Rect2(Vector2.ZERO, full), Color(0.04, 0.02, 0.07, 0.72))
		return
	var ts := keyart.get_size()
	var sc: float = max(full.x / ts.x, full.y / ts.y)
	var sz := ts * sc
	# на широких телефонах арт режется сверху и снизу: снизу больше (ноги), чтобы лица были выше кнопок
	draw_texture_rect(keyart, Rect2(Vector2((full.x - sz.x) / 2, (full.y - sz.y) * 0.3), sz), false)
	if screen == "menu":
		# справа темнее под колонку кнопок, слева сверху под название; герои и Маяк открыты
		grad_h(Rect2(full.x * 0.55, 0, full.x * 0.45, full.y), Color(0.03, 0.02, 0.06, 0.0), Color(0.03, 0.02, 0.06, 0.8))
		grad_h(Rect2(0, 0, full.x * 0.55, full.y * 0.4), Color(0.03, 0.02, 0.06, 0.55), Color(0.03, 0.02, 0.06, 0.0))
	else:
		draw_rect(Rect2(Vector2.ZERO, full), Color(0.04, 0.02, 0.07, 0.8))


## Виньетка: тёмные края и низ, чтобы взгляд шёл к Маяку и кнопкам
func vignette(full: Vector2) -> void:
	var d := Color(0.02, 0.0, 0.05)
	grad_v(Rect2(0, 0, full.x, full.y * 0.22), Color(d, 0.85), Color(d, 0.0))
	grad_v(Rect2(0, full.y * 0.62, full.x, full.y * 0.38), Color(d, 0.0), Color(d, 0.9))
	grad_h(Rect2(0, 0, full.x * 0.12, full.y), Color(d, 0.6), Color(d, 0.0))
	grad_h(Rect2(full.x * 0.82, 0, full.x * 0.18, full.y), Color(d, 0.0), Color(d, 0.45))


func grad_v(r: Rect2, top: Color, bottom: Color) -> void:
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([top, top, bottom, bottom]))


func grad_h(r: Rect2, left: Color, right: Color) -> void:
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([left, right, right, left]))


var confirm_exit := false

func draw_menu(S: Vector2, box: Rect2) -> void:
	# Название слева сверху, над небом арта; кнопки справа внизу, герои и Маяк остаются открыты
	var tp := box.position + Vector2(6, 62)
	draw_logo(tp)
	if not VERSION_TAG.begins_with("__"):
		var vs: String = VERSION_TAG + (" dev" if main and main.is_dev else "")
		var vw: float = font.get_string_size(vs, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string(font, Vector2(box.position.x + 6, S.y - 10), vs, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(INK, 0.45))
	var gap := 22.0 if (main and main.menu_live) else 12.0
	var w: float = clamp(box.size.x * 0.3, 300.0, 380.0)
	var x: float = box.end.x - w
	var h1 := 88.0 if (main and main.menu_live) else 78.0
	var h2 := 62.0 if (main and main.menu_live) else 54.0
	var y: float = box.end.y - 8 - h1 - gap - h2 - gap - 40.0
	# главная кнопка с «играть»
	var pr := Rect2(x, y, w, h1)
	big_btn("solo", pr, "Играть одному")
	if main:
		if screen == "menu" and saved.is_empty():
			saved = RunSave.load_entry()
		if not saved.is_empty():
			var sr := Rect2(x, y - 50 - gap, w, 50)
			var fl := int(saved.get("floor", 0))
			big_btn2("continue", sr, "Продолжить: %s, ур. %d" % [("этаж %d" % fl) if fl > 0 else "забег", int(saved.hero.level)])
			var tr := Rect2(x, sr.position.y - 34 - 6, w, 34)
			buttons.append({"id": "save_coop", "rect": tr})
			text_c(tr.get_center() + Vector2(0, 6), "В комнату с сохранением: " + ("да" if save_coop else "нет"), 16, DIM)
		if main.session:
			main.session.my_save = saved if (save_coop and not saved.is_empty()) else {}
	draw_colored_polygon(PackedVector2Array([pr.position + Vector2(26, h1 / 2 - 14), pr.position + Vector2(26, h1 / 2 + 14), pr.position + Vector2(50, h1 / 2)]), GOLD_HI)
	# вторая строка: комната и вход рядом
	var hw := (w - gap) / 2
	var r2 := Rect2(x, y + h1 + gap, hw, h2)
	big_btn2("create", r2, "Создать комнату")
	big_btn2("join", Rect2(x + hw + gap, r2.position.y, hw, h2), "Войти по коду")
	# выход — тихая кнопка под ними
	var er := Rect2(x, r2.end.y + gap, w, 52 if (main and main.menu_live) else 40)
	buttons.append({"id": "quit", "rect": er})
	panel(er, 10, Color(GOLD, 0.35), Color(0, 0, 0, 0.35), 2)
	text_c(er.get_center() + Vector2(0, 6), "Выход", 18, DIM)
	if confirm_exit:
		var ov := Rect2(box.position - Vector2(40, 40), box.size + Vector2(80, 80))
		buttons.append({"id": "exit_cancel", "rect": ov})   # тап мимо — остаться
		draw_rect(ov, Color(0, 0, 0, 0.55))
		var dr := Rect2(S.x / 2 - 210, S.y / 2 - 96, 420, 192)
		buttons.append({"id": "exit_panel", "rect": dr})
		panel(dr, 16, GOLD_HI, Color(0.09, 0.07, 0.12, 0.98), 3)
		text_c(Vector2(dr.get_center().x, dr.position.y + 54), "Выйти из игры?", 28, GOLD_HI)
		text_c(Vector2(dr.get_center().x, dr.position.y + 86), "Забег не сохраняется", 16, DIM)
		big_btn2("exit_cancel", Rect2(dr.position.x + 20, dr.end.y - 78, 180, 56), "Остаться")
		big_btn("exit_yes", Rect2(dr.end.x - 200, dr.end.y - 78, 180, 56), "Выйти")


func draw_logo(tp: Vector2) -> void:
	# Герб: золотое кольцо, тёмный диск, полосатый Маяк с горящим фонарём и лучами
	var c := Vector2(tp.x + 44, tp.y - 8)
	var R := 40.0
	draw_circle(c, R + 6, Color(1.0, 0.8, 0.4, 0.16))
	draw_circle(c, R, Color(0.1, 0.06, 0.18))
	draw_circle(c, R - 5, Color(0.2, 0.1, 0.3))
	draw_arc(c, R, 0, TAU, 40, GOLD_HI, 3.0, true)
	draw_arc(c, R - 6, 0, TAU, 40, Color(GOLD, 0.5), 1.5, true)
	for sgn in [-1.0, 1.0]:
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -14), c + Vector2(sgn * 34, -26), c + Vector2(sgn * 34, -4)]), Color(1.0, 0.9, 0.55, 0.35))
	draw_colored_polygon(PackedVector2Array([c + Vector2(-13, 30), c + Vector2(13, 30), c + Vector2(7, -10), c + Vector2(-7, -10)]), Color(0.96, 0.92, 0.85))
	for i in 3:
		var y0 := 24.0 - i * 12.0
		draw_colored_polygon(PackedVector2Array([c + Vector2(-11.5 + i * 1.6, y0), c + Vector2(11.5 - i * 1.6, y0), c + Vector2(10.3 - i * 1.6, y0 - 6), c + Vector2(-10.3 + i * 1.6, y0 - 6)]), Color(0.82, 0.2, 0.18))
	draw_rect(Rect2(c + Vector2(-9, -16), Vector2(18, 7)), Color(1.0, 0.92, 0.5))
	draw_colored_polygon(PackedVector2Array([c + Vector2(-11, -16), c + Vector2(0, -28), c + Vector2(11, -16)]), Color(0.82, 0.2, 0.18))
	draw_rect(Rect2(c + Vector2(-17, 30), Vector2(34, 5)), Color(0.3, 0.2, 0.3))
	var x0 := tp.x + 104
	draw_string(font, Vector2(x0 + 2, tp.y + 4), "BEACON", HORIZONTAL_ALIGNMENT_LEFT, -1, 64, Color(0, 0, 0, 0.7))
	draw_string_outline(font, Vector2(x0, tp.y), "BEACON", HORIZONTAL_ALIGNMENT_LEFT, -1, 64, 6, Color(0.25, 0.1, 0.02, 0.9))
	draw_string(font, Vector2(x0, tp.y), "BEACON", HORIZONTAL_ALIGNMENT_LEFT, -1, 64, GOLD_HI)
	var bw: float = font.get_string_size("BEACON", HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x
	text(Vector2(x0 + 4, tp.y + 36), "HERO SIEGE", 30, Color(0.9, 0.35, 0.3))
	draw_line(Vector2(x0, tp.y + 48), Vector2(x0 + bw, tp.y + 48), Color(GOLD, 0.8), 2, true)
	text(Vector2(tp.x + 4, tp.y + 92), "Удержите свет вместе. Тьма идёт.", 20, INK)


func do_quit() -> void:
	if OS.has_feature("web"):
		# вкладку скриптом закрыть можно не всегда: если не вышло — пустая страница
		JavaScriptBridge.eval("window.close(); setTimeout(function(){ location.href = 'about:blank'; }, 200);")
	else:
		get_tree().quit()


# ---------------- Выбор Смотрителя ----------------

func draw_pick(S: Vector2, box: Rect2) -> void:
	var list := hero_list()
	if list.is_empty():
		return
	if not (pick_key in list):
		pick_key = list[0]
	# Шапка: назад, заголовок, в коопе — код комнаты
	small_btn("pick_back", Rect2(box.position, Vector2(124, 46)), "Назад", false)
	text_c(Vector2(S.x / 2, box.position.y + 34), "Выбери Смотрителя", 30, GOLD_HI)
	if pick_mode == "coop":
		var cs := "Комната " + room_code()
		text(Vector2(box.end.x - font.get_string_size(cs, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x, box.position.y + 30), cs, 18, DIM)
	var top: float = box.position.y + 60
	var avail_h: float = box.end.y - top
	# Сетка героев: 2 колонки, плитка «портрет + имя»
	var rows: int = int(ceil(list.size() / 2.0))
	var gy := 8.0
	var th: float = clamp((avail_h - (rows - 1) * gy) / rows, 52.0, 96.0)
	var tw: float = clamp(box.size.x * 0.15, 150.0, 196.0)
	var others := {}   # герой -> цвета товарищей, которые его взяли
	if pick_mode == "coop":
		for i in session.slots.size():
			var sl: Dictionary = session.slots[i]
			if i != session.my_slot and not sl.is_empty():
				var hk := String(sl.get("hero", ""))
				if not others.has(hk):
					others[hk] = []
				others[hk].append(SLOT_COLS[i])
	for i in list.size():
		var key: String = list[i]
		var r := Rect2(box.position.x + (i % 2) * (tw + 8), top + (i / 2) * (th + gy), tw, th)
		var sel: bool = key == pick_key
		buttons.append({"id": "hero_" + key, "rect": r})
		panel(r, 12, GOLD_HI if sel else Color(GOLD, 0.45), Color(0.42, 0.3, 0.12, 0.96) if sel else PANEL, 3 if sel else 2)
		var pr: float = th * 0.32
		var c := r.position + Vector2(pr + 8, th / 2)
		draw_circle(c, pr + 3, Color(0.05, 0.04, 0.07))
		portrait(c, key, pr / 34.0)
		draw_arc(c, pr + 3, 0, TAU, 40, GOLD_HI if sel else Color(GOLD, 0.6), 2, true)
		# имя (мельче, если длинное) и роль под ним
		var tx: float = c.x + pr + 9
		var aw: float = r.end.x - tx - 6
		var nm := hero_name(key)
		var lines := wrap_lines(nm, 15, aw, 2)
		var fs := 15
		for ln in lines:
			while fs > 11 and font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > aw:
				fs -= 1
		var role := String(hero_data(key).get("role", ""))
		var show_role: bool = th >= 70 and lines.size() == 1
		var ly: float = r.position.y + th / 2 + 5 - (lines.size() - 1) * 9 - (8.0 if show_role else 0.0)
		for j in lines.size():
			text(Vector2(tx, ly + j * 18), lines[j], fs, INK if sel else Color(INK, 0.88))
		if show_role:
			var rs := 12
			while rs > 10 and font.get_string_size(role, HORIZONTAL_ALIGNMENT_LEFT, -1, rs).x > aw:
				rs -= 1
			text(Vector2(tx, ly + 18), role, rs, Color(INK, 0.5))
		var dots: Array = others.get(key, [])
		for j in dots.size():
			draw_circle(Vector2(r.end.x - 10 - j * 13, r.position.y + 10), 5, dots[j])
	# Карточка выбранного героя
	var cx: float = box.position.x + 2 * tw + 24
	draw_hero_card(Rect2(cx, top, box.end.x - cx, avail_h), pick_key)


func draw_hero_card(r: Rect2, key: String) -> void:
	var hd := hero_data(key)
	panel(r, 18, GOLD, Color(0.09, 0.07, 0.12, 0.94), 3)
	var pad := 18.0
	# Живая модель в полный рост слева
	var sh: float = r.size.y - pad * 2
	var sw: float = min(sh * 0.62, r.size.x * 0.34)
	var sr := Rect2(r.position + Vector2(pad, pad), Vector2(sw, sh))
	draw_style_box(sbox(Color(0.16, 0.11, 0.22, 1.0), Color(GOLD, 0.35), 2, 14), sr)
	# тёплое пятно света под ногами (как у Маяка)
	var feet := sr.position + Vector2(sw / 2, sh - min(sw / (320.0 / 520.0), sh) * 0.2)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(k, k * 0.35))
	feet.y /= 0.35
	draw_circle(feet, sw * 0.36, Color(1.0, 0.75, 0.4, 0.1))
	draw_circle(feet, sw * 0.22, Color(1.0, 0.75, 0.4, 0.12))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(k, k))
	stage.show_hero(key)
	var tex := stage.get_texture()
	var asp := 320.0 / 520.0
	var dw: float = min(sw, sh * asp)
	draw_texture_rect(tex, Rect2(sr.position + Vector2((sw - dw) / 2, sh - dw / asp), Vector2(dw, dw / asp)), false)
	# Справа: имя, роль, основной стат, описание, статы, умения
	var x: float = sr.end.x + 22
	var w: float = r.end.x - x - pad
	var y: float = r.position.y + pad + 34
	text(Vector2(x, y), hero_name(key), 36, GOLD_HI)
	y += 14
	var main_st := String(hd.get("main_stat", "power"))
	var cx := x
	cx += chip(Vector2(cx, y), String(hd.get("role", "")), INK, Color(1, 1, 1, 0.08)) + 8
	cx += chip(Vector2(cx, y), "Основной стат: " + STAT_NAME.get(main_st, main_st), STAT_COL.get(main_st, INK), Color(STAT_COL.get(main_st, INK), 0.16), "stat_" + main_st) + 8
	y += 40
	var blurb := String(hd.get("blurb", "")).replace("\n", " ")
	var bi := blurb.find("·")
	if bi >= 0:
		blurb = blurb.substr(bi + 1).strip_edges()
		blurb = blurb.substr(0, 1).to_upper() + blurb.substr(1)
	for ln in wrap_lines(blurb, 17, w, 2):
		y += 22
		text(Vector2(x, y), ln, 17, INK)
	# Статы на старте и рост за уровень
	y += 14
	var st: Dictionary = hd.get("start", {})
	var pl: Dictionary = hd.get("per_level", {})
	var labels := []
	for s in ["power", "agility", "radiance"]:
		labels.append("%s %d  +%d/ур" % [STAT_NAME[s], int(st.get(s, 0)), int(pl.get(s, 0))])
	var cfs := 15
	while cfs > 12 and chips_w(labels, cfs) > w:
		cfs -= 1
	if chips_w(labels, cfs) > w:   # совсем узко: без прироста за уровень
		for i in 3:
			labels[i] = String(labels[i]).get_slice("  ", 0)
	# полоски статов: старт и рост за уровень
	var bw2: float = min(w, 420.0)
	for s in ["power", "agility", "radiance"]:
		var col: Color = STAT_COL[s]
		var main_s: bool = s == main_st
		icon("stat_" + s, Vector2(x + 11, y + 8), 20, col)
		text(Vector2(x + 28, y + 14), STAT_NAME[s], 14, col if main_s else DIM)
		var bx := x + 106
		var bwid: float = bw2 - 106 - 96
		draw_style_box(sbox(Color(1, 1, 1, 0.07), Color.TRANSPARENT, 0, 4), Rect2(bx, y + 2, bwid, 12))
		var fr: float = clamp(float(st.get(s, 0)) / 60.0, 0.04, 1.0)
		draw_style_box(sbox(Color(col, 0.85 if main_s else 0.5), Color.TRANSPARENT, 0, 4), Rect2(bx, y + 2, bwid * fr, 12))
		text(Vector2(bx + bwid + 10, y + 14), "%d  +%d/ур" % [int(st.get(s, 0)), int(pl.get(s, 0))], 14, INK if main_s else DIM)
		y += 22
	y += 10
	# Умения
	var abil: Array = hd.get("abilities", [])
	var ul: Dictionary = hd.get("unlock_levels", {"q": 1, "w": 1, "passive": 4, "ult": 10})
	var btn_h := 58.0
	var rows_h: float = r.end.y - pad - btn_h - 12 - y
	var rh: float = clamp(rows_h / max(abil.size(), 1), 40.0, 62.0)
	var dfs: int = 14 if rh >= 50 else 13
	for a in abil:
		var c := Vector2(x + 22, y + rh / 2)
		var ult: bool = a.get("slot", "") == "ult"
		draw_circle(c, 22, Color(0.05, 0.04, 0.07))
		draw_circle(c, 20, Color(0.32, 0.18, 0.1) if ult else Color(0.18, 0.15, 0.24))
		draw_arc(c, 21, 0, TAU, 32, GOLD_HI if ult else Color(GOLD, 0.7), 2, true)
		icon(String(a.get("icon", "")), c, 28, INK)
		var slot := String(a.get("slot", "q"))
		var lvl := int(ul.get(slot, 1))
		var tag: String = SLOT_NAME.get(slot, "") + (" · с %d ур." % lvl if lvl > 1 else "")
		var nm := String(a.get("name", ""))
		text(Vector2(x + 54, y + 20), nm, 18, GOLD_HI if ult else INK)
		var nw := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		text(Vector2(x + 54 + nw + 10, y + 20), tag, 13, DIM)
		var dl := wrap_lines(nbsp(String(a.get("desc", ""))), dfs, w - 56, 2 if rh >= 50 else 1)
		for j in dl.size():
			text(Vector2(x + 54, y + 20 + 18 + j * (dfs + 3)), dl[j], dfs, Color(INK, 0.75))
		y += rh
	# Подтверждение
	var bw: float = min(340.0, w)
	var label := "Подтвердить выбор"
	if pick_mode == "solo":
		label = "Встать на мост"
	big_btn("confirm", Rect2(r.end.x - pad - bw, r.end.y - pad - btn_h, bw, btn_h), label)


## Плашка-ярлык; возвращает ширину.
func chip(p: Vector2, s: String, col: Color, bg: Color, ic := "", fs := 15) -> float:
	var tw := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var iw := 22.0 if ic != "" else 0.0
	var r := Rect2(p, Vector2(tw + 24 + iw, 28))
	draw_style_box(sbox(bg, Color(col, 0.5), 1, 14), r)
	if ic != "":
		icon(ic, p + Vector2(12 + 8, 14), 18, col)
	text(p + Vector2(12 + iw, 20), s, fs, col)
	return r.size.x


## Не отрывать «1 с», «8 %» и короткие предлоги от соседнего слова при переносе.
var _nbsp_re: RegEx
func nbsp(s: String) -> String:
	if _nbsp_re == null:
		_nbsp_re = RegEx.create_from_string("(\\d) (с|%|ур\\.)")
	return _nbsp_re.sub(s, "$1\u00a0$2", true)


func chips_w(labels: Array, fs: int) -> float:
	var t := 0.0
	for l in labels:
		t += font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 24 + 22 + 8
	return t - 8


func icon(name: String, c: Vector2, sz: float, col: Color) -> void:
	if not icons.has(name):
		var path := "res://assets/icons/%s.svg" % name
		icons[name] = load(path) if ResourceLoader.exists(path) else null
	var t: Texture2D = icons[name]
	if t:
		draw_texture_rect(t, Rect2(c - Vector2(sz, sz) / 2, Vector2(sz, sz)), false, col)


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
		out = out.slice(0, max_lines)
		out[max_lines - 1] = String(out[max_lines - 1]) + "…"
	return out


# ---------------- Код комнаты и лобби ----------------

func draw_join(S: Vector2) -> void:
	text_c(Vector2(S.x / 2, 90), "Код комнаты", 30, GOLD_HI)
	# четыре клетки кода
	for i in 4:
		var r := Rect2(S.x / 2 - 150 + i * 78, 112, 66, 76)
		panel(r, 12, GOLD_HI if i == typed.length() else GOLD, PANEL_HI, 3 if i == typed.length() else 2)
		if i < typed.length():
			text_c(r.get_center() + Vector2(0, 14), typed[i], 40, INK)
	# клавиатура букв 8 × 3
	var kw := 62.0
	var x0 := S.x / 2 - (8 * kw + 7 * 8) / 2
	for i in LETTERS.length():
		var r := Rect2(x0 + (i % 8) * (kw + 8), 214 + (i / 8) * 66, kw, 56)
		small_btn("k_" + LETTERS[i], r, LETTERS[i], false, 24)
	var by := 214 + 3 * 66 + 14
	small_btn("back", Rect2(S.x / 2 - 300, by, 180, 58), "Назад", false)
	small_btn("erase", Rect2(S.x / 2 - 100, by, 180, 58), "Стереть", false)
	big_btn("join_go", Rect2(S.x / 2 + 100, by, 200, 58), "Войти", typed.length() == 4)


func draw_lobby(S: Vector2, box: Rect2) -> void:
	var st: String = session.status
	if st == "connecting" or (st == "open" and session.my_slot < 0):
		text_c(Vector2(S.x / 2, S.y / 2), "Подключаемся…", 28, INK)
		small_btn("back", Rect2(S.x / 2 - 90, S.y / 2 + 40, 180, 54), "Отмена", false)
		return
	if st.begins_with("error"):
		var why := {"no_room": "Комнаты с таким кодом нет", "full": "Комната заполнена", "host_left": "Создатель комнаты вышел", "taken": "Код занят, попробуйте ещё раз", "net": "Нет связи с сервером комнат"}
		text_c(Vector2(S.x / 2, S.y / 2 - 10), why.get(st.substr(6), "Связь прервалась"), 26, INK)
		small_btn("back", Rect2(S.x / 2 - 90, S.y / 2 + 30, 180, 54), "В меню", false)
		return

	# Шапка: код и приглашение
	var ty: float = box.position.y
	small_btn("back", Rect2(box.position, Vector2(124, 46)), "Выйти", false)
	text_c(Vector2(S.x / 2, ty + 18), "Комната", 18, DIM)
	text_c(Vector2(S.x / 2, ty + 62), room_code(), 48, GOLD_HI)
	small_btn("invite", Rect2(box.end.x - 200, ty, 200, 50), "Пригласить", true)

	# Слоты: портрет, имя, кто, готов ли. Свой слот — тап открывает выбор героя
	var n: int = session.player_count()
	var gap := 16.0
	var cw: float = min(250.0, (box.size.x - 3 * gap) / 4.0)
	var x0 := S.x / 2 - (4 * cw + 3 * gap) / 2
	var sy: float = ty + 92
	var ch: float = clamp(box.end.y - sy - 110, 200.0, 360.0)
	for i in 4:
		var r := Rect2(x0 + i * (cw + gap), sy, cw, ch)
		var s: Dictionary = session.slots[i]
		var mine: bool = i == session.my_slot
		panel(r, 16, SLOT_COLS[i] if mine else Color(GOLD, 0.6), PANEL_HI if not s.is_empty() else PANEL, 3 if mine else 2)
		var c := r.position + Vector2(cw / 2, ch * 0.36)
		var pr: float = min(66.0, ch * 0.22)
		if s.is_empty():
			draw_arc(c, pr - 4, 0, TAU, 48, Color(INK, 0.2), 2, true)
			text_c(c + Vector2(0, 10), "+", 34, Color(INK, 0.3))
			text_c(r.position + Vector2(cw / 2, ch * 0.72), "Свободно", 18, DIM)
			text_c(r.position + Vector2(cw / 2, ch * 0.72 + 24), "мост под Мглой", 14, Color(INK, 0.35))
			continue
		if mine:
			buttons.append({"id": "change_hero", "rect": r})
		draw_circle(c, pr + 4, Color(0.05, 0.04, 0.07))
		draw_circle(c, pr, SLOT_COLS[i].darkened(0.6))
		portrait(c, String(s.hero), pr / 34.0)
		draw_arc(c, pr + 4, 0, TAU, 48, SLOT_COLS[i], 3, true)
		var who := "Ты" if mine else ("Хозяин комнаты" if i == 0 else "Игрок %d" % (i + 1))
		var ny: float = c.y + pr + 34
		text_c(Vector2(c.x, ny), hero_name(String(s.hero)), 21, GOLD_HI)
		text_c(Vector2(c.x, ny + 24), who, 15, INK)
		var state := "готов" if s.get("ready", false) else "выбирает"
		if not s.get("online", true):
			state = "нет связи"
		text_c(Vector2(c.x, ny + 46), state, 15, OK_C if s.get("ready", false) else DIM)
		if mine:
			text_c(Vector2(c.x, r.end.y - 12), "тап — сменить героя", 13, Color(INK, 0.45))

	# Низ: мосты и кнопки
	var my: Dictionary = session.slots[session.my_slot] if session.my_slot >= 0 else {}
	var by: float = box.end.y - 62
	text_c(Vector2(S.x / 2, by - 16), "Откроется мостов: %d из 4. Остальные укроет Мгла." % n, 16, DIM)
	var bw := 300.0
	small_btn("change_hero", Rect2(S.x / 2 - bw - 10, by, bw, 62), "Сменить Смотрителя", false, 19)
	if session.is_host:
		var ok: bool = session.can_start()
		big_btn("start", Rect2(S.x / 2 + 10, by, bw, 62), "В бой" if ok else "Ждём готовности", ok)
	else:
		var rd: bool = my.get("ready", false)
		big_btn("ready", Rect2(S.x / 2 + 10, by, bw, 62), "Не готов" if rd else "Готов", not rd)


func portrait(c: Vector2, key: String, kk := 1.0) -> void:
	var tex: Texture2D = main.hud.get_portrait(key, true) if main.hud else null
	var r := 34.0 * kk
	if tex == null:
		draw_circle(c, r, Color(0.3, 0.3, 0.35))
		return
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in 40:
		var a := TAU * i / 40.0
		var d := Vector2(cos(a), sin(a))
		pts.append(c + d * r)
		uvs.append(Vector2(0.5, 0.5) + d * 0.5)
	draw_colored_polygon(pts, Color.WHITE, uvs, tex)


# ---- примитивы в стиле HUD ----

var sb_cache := {}

func sbox(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	bg = HudScriptRef.q8(bg)
	border = HudScriptRef.q8(border)
	var key := "s|%d|%s|%s|%d" % [radius, border.to_html(), bg.to_html(), bw]
	if not sb_cache.has(key):
		if sb_cache.size() > 300:
			sb_cache.clear()
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(bw)
		sb.set_corner_radius_all(radius)
		sb_cache[key] = sb
	return sb_cache[key]


func panel(r: Rect2, radius := 10, border := GOLD, bg := PANEL, bw := 2) -> void:
	border = HudScriptRef.q8(border)
	bg = HudScriptRef.q8(bg)
	var key := "%d|%s|%s|%d" % [radius, border.to_html(), bg.to_html(), bw]
	if not sb_cache.has(key):
		if sb_cache.size() > 300:
			sb_cache.clear()
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(bw)
		sb.set_corner_radius_all(radius)
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 4
		sb_cache[key] = sb
	draw_style_box(sb_cache[key], r)


func small_btn(id: String, r: Rect2, label: String, active: bool, fs := 17) -> void:
	buttons.append({"id": id, "rect": r})
	panel(r, 10, GOLD_HI if active else GOLD, Color(0.45, 0.33, 0.12, 0.95) if active else PANEL, 2)
	text_c(r.get_center() + Vector2(0, fs * 0.36), label, fs, INK)


## Главная кнопка экрана — золотая; active = false — тёмная (второстепенная или «ещё нельзя»).
func big_btn(id: String, r: Rect2, label: String, active := true) -> void:
	buttons.append({"id": id, "rect": r})
	if main and main.menu_live and screen == "menu":
		fancy_btn(r, label, 24, active)
		return
	panel(r, 14, GOLD_HI if active else Color(GOLD, 0.7), Color(0.55, 0.38, 0.12, 0.96) if active else Color(0.1, 0.08, 0.13, 0.9), 3)
	text_c(r.get_center() + Vector2(0, 8), label, 22, INK if active else Color(INK, 0.85))


func big_btn2(id: String, r: Rect2, label: String) -> void:
	buttons.append({"id": id, "rect": r})
	if main and main.menu_live and screen == "menu":
		fancy_btn(r, label, 18, false)
		return
	panel(r, 12, Color(GOLD, 0.8), Color(0.1, 0.08, 0.13, 0.9), 2)
	text_c(r.get_center() + Vector2(0, 7), label, 18, INK)


## Кнопка меню: градиент, светлая кромка сверху, золотая рамка и ромбы по бокам
func fancy_btn(r: Rect2, label: String, fs: int, hot: bool) -> void:
	var top := Color(0.72, 0.5, 0.16, 0.97) if hot else Color(0.16, 0.11, 0.2, 0.9)
	var bot := Color(0.38, 0.22, 0.06, 0.97) if hot else Color(0.07, 0.05, 0.1, 0.92)
	grad_v(r, top, bot)
	draw_line(r.position + Vector2(8, 2), Vector2(r.end.x - 8, r.position.y + 2), Color(1, 0.95, 0.75, 0.55 if hot else 0.2), 2)
	draw_rect(r, GOLD_HI if hot else Color(GOLD, 0.65), false, 2.5 if hot else 2.0)
	var cy := r.get_center().y
	for sx in [r.position.x - 1, r.end.x + 1]:
		var c := Vector2(sx, cy)
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -7), c + Vector2(7, 0), c + Vector2(0, 7), c + Vector2(-7, 0)]), GOLD_HI if hot else GOLD)
	text_c(r.get_center() + Vector2(0, fs * 0.36), label, fs, INK)


func text(p: Vector2, s: String, fs: int, c: Color) -> void:
	draw_string_outline(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.6 * c.a))
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func text_c(p: Vector2, s: String, fs: int, c: Color) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	text(p - Vector2(w / 2, 0), s, fs, c)
