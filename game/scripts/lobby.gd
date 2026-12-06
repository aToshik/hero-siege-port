extends Control
## Меню и лобби кооператива: «Играть одному / Создать комнату / Войти по коду»,
## ввод кода буквами на экране (без системной клавиатуры), слоты игроков и выбор Смотрителя.
## Рисуется своими кнопками в стиле HUD, чтобы одинаково работало пальцем и мышью.

const SessionScript = preload("res://scripts/net/session.gd")

var main
var session
var screen := "menu"      # menu / join / lobby
var typed := ""
var buttons := []
var font: Font
var note := ""            # строка подсказки внизу (ошибка, «ссылка скопирована»)
var note_t := 0.0

const LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ"
const GOLD := Color(0.86, 0.69, 0.36)
const GOLD_HI := Color(1.0, 0.88, 0.55)
const PANEL := Color(0.1, 0.08, 0.13, 0.92)
const PANEL_HI := Color(0.2, 0.15, 0.24, 0.96)
const INK := Color(0.96, 0.92, 0.84)
const DIM := Color(0.96, 0.92, 0.84, 0.55)
const OK_C := Color(0.5, 0.9, 0.55)
const SLOT_COLS := [Color(0.95, 0.8, 0.35), Color(0.45, 0.75, 1.0), Color(0.55, 0.9, 0.5), Color(0.95, 0.5, 0.65)]


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--note="):   # превью плашки: -- --menu --note=текст
			show_note(a.substr(7), 60.0)
	font = ThemeDB.fallback_font
	if ResourceLoader.exists("res://assets/ui/font.ttf"):
		font = load("res://assets/ui/font.ttf")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	session.changed.connect(queue_redraw)


func show_note(s: String, secs := 4.0) -> void:
	note = s
	note_t = secs


func _process(_delta: float) -> void:
	size = get_viewport_rect().size
	note_t -= _real_dt()   # в меню time_scale = 0, поэтому реальное время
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
		p = event.position
	if p != null:
		var id = hit(p)
		if id != null:
			press(id)
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and screen == "join":
		var ch := char(event.unicode).to_upper()
		if LETTERS.contains(ch) and ch != "":
			press("k_" + ch)
		elif event.keycode == KEY_BACKSPACE:
			press("erase")
		elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			press("join_go")


func hit(p: Vector2):
	for b in buttons:
		if b.rect.grow(4).has_point(p):
			return b.id
	return null


func press(id: String) -> void:
	match id:
		"solo":
			main.solo_pick()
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
				session.pick(id.substr(5))
	queue_redraw()


## Ссылка-приглашение: системное «Поделиться» на телефоне, иначе копия в буфер.
func invite_link() -> String:
	var base := "https://atoshik.github.io/hero-siege-port/"
	if OS.has_feature("web"):
		base = String(JavaScriptBridge.eval("location.origin + location.pathname", true))
	return "%s?room=%s" % [base, session.code()]


func share_link() -> void:
	var link := invite_link()
	if OS.has_feature("web"):
		var js := "(function(){var u=%s; if (navigator.share) { navigator.share({title:'Последний Маяк', text:'Встань со мной на мост. Код комнаты %s', url:u}).catch(function(){}); return 'share'; } return 'copy';})()" % [JSON.stringify(link), session.code()]
		var how = JavaScriptBridge.eval(js, true)
		if how == "share":
			return
	DisplayServer.clipboard_set(link)
	show_note("Ссылка скопирована: " + link)


# ================= Отрисовка =================

func _draw() -> void:
	buttons.clear()
	var S := size
	draw_rect(Rect2(Vector2.ZERO, S), Color(0.04, 0.02, 0.07, 0.72))
	match screen:
		"menu": draw_menu(S)
		"join": draw_join(S)
		"lobby": draw_lobby(S)
	if note_t > 0 and note != "":
		# подсказка внизу: плашка, чтобы причину выхода было видно
		var al: float = clamp(note_t, 0, 1)
		var w: float = font.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 60
		var nr := Rect2(S.x / 2 - w / 2, S.y - 84, w, 46)
		panel(nr, 23, Color(GOLD, al), Color(0.1, 0.06, 0.14, 0.9 * al))
		text_c(Vector2(S.x / 2, nr.position.y + 30), note, 20, Color(INK, al))


func draw_menu(S: Vector2) -> void:
	text_c(Vector2(S.x / 2, S.y * 0.28), "Последний Маяк", 52, GOLD_HI)
	text_c(Vector2(S.x / 2, S.y * 0.28 + 40), "Удержите свет вместе: до 4 Смотрителей, по мосту на каждого", 18, INK)
	var w := 380.0
	var y := S.y * 0.42
	big_btn("solo", Rect2(S.x / 2 - w / 2, y, w, 64), "Играть одному")
	big_btn("create", Rect2(S.x / 2 - w / 2, y + 84, w, 64), "Создать комнату")
	big_btn("join", Rect2(S.x / 2 - w / 2, y + 168, w, 64), "Войти по коду")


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


func draw_lobby(S: Vector2) -> void:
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
	text_c(Vector2(S.x / 2, 64), "Комната", 20, DIM)
	text_c(Vector2(S.x / 2, 112), session.code(), 52, GOLD_HI)
	small_btn("invite", Rect2(S.x / 2 + 150, 70, 200, 52), "Пригласить", true)
	small_btn("back", Rect2(28, 24, 130, 48), "Выйти", false)

	# Слоты
	var n: int = session.player_count()
	var cw := 230.0
	var x0 := S.x / 2 - (4 * cw + 3 * 18) / 2
	for i in 4:
		var r := Rect2(x0 + i * (cw + 18), 150, cw, 230)
		var s: Dictionary = session.slots[i]
		var mine: bool = i == session.my_slot
		panel(r, 16, SLOT_COLS[i] if mine else Color(GOLD, 0.6), PANEL_HI if not s.is_empty() else PANEL, 3 if mine else 2)
		var c := r.position + Vector2(cw / 2, 78)
		if s.is_empty():
			draw_arc(c, 46, 0, TAU, 48, Color(INK, 0.2), 2, true)
			text_c(c + Vector2(0, 10), "+", 34, Color(INK, 0.3))
			text_c(r.position + Vector2(cw / 2, 168), "Свободно", 18, DIM)
			text_c(r.position + Vector2(cw / 2, 196), "мост под Мглой", 14, Color(INK, 0.35))
			continue
		draw_circle(c, 50, Color(0.05, 0.04, 0.07))
		draw_circle(c, 46, SLOT_COLS[i].darkened(0.6))
		portrait(c, String(s.hero), 1.3)
		draw_arc(c, 50, 0, TAU, 48, SLOT_COLS[i], 3, true)
		var who := "Ты" if mine else ("Хозяин комнаты" if i == 0 else "Игрок %d" % (i + 1))
		text_c(r.position + Vector2(cw / 2, 158), hero_name(String(s.hero)), 22, GOLD_HI)
		text_c(r.position + Vector2(cw / 2, 184), who, 15, INK)
		var state := "готов" if s.get("ready", false) else "выбирает"
		if not s.get("online", true):
			state = "нет связи"
		text_c(r.position + Vector2(cw / 2, 210), state, 15, OK_C if s.get("ready", false) else DIM)

	# Выбор Смотрителя
	var heroes: Array = SessionScript.playable_heroes()
	var my: Dictionary = session.slots[session.my_slot] if session.my_slot >= 0 else {}
	# больше шести героев — два ряда карточек поменьше
	var per_row: int = heroes.size() if heroes.size() <= 6 else int(ceil(heroes.size() / 2.0))
	var two: bool = per_row < heroes.size()
	var hw: float = 210.0 if not two else min(200.0, (S.x - 40 - (per_row - 1) * 10) / per_row)
	var hh := 64.0 if not two else 52.0
	var dy := 0.0 if not two else 50.0   # на сколько ниже уходит низ экрана
	text_c(Vector2(S.x / 2, 418), "Твой Смотритель", 18, DIM)
	for k in heroes.size():
		var key: String = heroes[k]
		var row := k / per_row
		var in_row: int = min(per_row, heroes.size() - row * per_row)
		var hx: float = S.x / 2 - (in_row * hw + (in_row - 1) * 10) / 2
		var r := Rect2(hx + (k % per_row) * (hw + 10), 432 + row * (hh + 8), hw, hh)
		var sel: bool = my.get("hero", "") == key
		buttons.append({"id": "hero_" + key, "rect": r})
		panel(r, 12, GOLD_HI if sel else Color(GOLD, 0.5), Color(0.45, 0.33, 0.12, 0.95) if sel else PANEL, 3 if sel else 2)
		portrait(r.position + Vector2(hh / 2 + 2, hh / 2), key, 0.75 * hh / 64.0)
		text(r.position + Vector2(hh + 2, hh / 2 + 7), hero_name(key), 17 if not two else 15, INK)

	# Низ: мосты и кнопка
	text_c(Vector2(S.x / 2, 532 + dy), "Откроется мостов: %d из 4. Остальные укроет Мгла." % n, 16, DIM)
	if session.is_host:
		var ok: bool = session.can_start()
		big_btn("start", Rect2(S.x / 2 - 150, 552 + dy, 300, 62), "В бой" if ok else "Ждём готовности", ok)
	else:
		var rd: bool = my.get("ready", false)
		big_btn("ready", Rect2(S.x / 2 - 150, 552 + dy, 300, 62), "Не готов" if rd else "Готов", not rd)


func hero_name(key: String) -> String:
	return String(SessionScript.hero_table().get(key, {}).get("name", key))


func portrait(c: Vector2, key: String, k := 1.0) -> void:
	var tex: Texture2D = main.hud.get_portrait(key) if main.hud else null
	var r := 34.0 * k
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

const HudScriptRef = preload("res://scripts/hud.gd")
var sb_cache := {}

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


func big_btn(id: String, r: Rect2, label: String, active := true) -> void:
	buttons.append({"id": id, "rect": r})
	panel(r, 14, GOLD_HI if active else Color(GOLD, 0.5), Color(0.55, 0.38, 0.12, 0.95) if active else PANEL, 3)
	text_c(r.get_center() + Vector2(0, 8), label, 22, INK if active else Color(INK, 0.6))


func text(p: Vector2, s: String, fs: int, c: Color) -> void:
	draw_string_outline(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.6 * c.a))
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func text_c(p: Vector2, s: String, fs: int, c: Color) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	text(p - Vector2(w / 2, 0), s, fs, c)
