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

var stat_sel := "power"
var banner := ""
var banner_t := 0.0
var speed_steps := [1.0, 2.0, 4.0]
var speed_i := 0
var paused := false

var font: Font
var buttons := []   # [{id, rect|circle}]


func _ready() -> void:
	font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_banner(msg: String) -> void:
	banner = msg
	banner_t = 3.0


func _process(delta: float) -> void:
	size = get_viewport_rect().size
	banner_t -= delta / max(Engine.time_scale, 0.001)
	queue_redraw()


# ================= Ввод =================

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			var id = hit(event.position)
			if id != null:
				press(id)
				get_viewport().set_input_as_handled()
				return
			if joy_index == -1 and event.position.x < size.x * 0.5 and event.position.y > 90:
				joy_index = event.index
				joy_base = event.position
				joy_knob = event.position
				joy_vector = Vector2.ZERO
		elif event.index == joy_index:
			joy_index = -1
			joy_vector = Vector2.ZERO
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
			KEY_SPACE: press("flash")
			KEY_F: press("facet")
			KEY_R: press("recall")
			KEY_1: press("stat_power")
			KEY_2: press("stat_agility")
			KEY_3: press("stat_radiance")
			KEY_P: press("pause")


func hit(p: Vector2):
	for b in buttons:
		if b.has("c"):
			if p.distance_to(b.c) <= b.r + 8:
				return b.id
		elif b.rect.grow(6).has_point(p):
			return b.id
	return null


func press(id: String) -> void:
	if game.state != "play":
		if id == "restart":
			main.start()
		return
	match id:
		"flash": game.cast_flash()
		"recall": game.recall()
		"facet": game.facet(stat_sel)
		"stat_power": stat_sel = "power"
		"stat_agility": stat_sel = "agility"
		"stat_radiance": stat_sel = "radiance"
		"speed":
			speed_i = (speed_i + 1) % speed_steps.size()
			if not paused:
				Engine.time_scale = speed_steps[speed_i]
		"pause":
			paused = not paused
			Engine.time_scale = 0.0 if paused else speed_steps[speed_i]
		"restart":
			main.start()


# ================= Отрисовка =================

func _draw() -> void:
	var S := get_viewport_rect().size
	buttons.clear()
	if game == null:
		return
	if S.x < S.y:
		draw_rect(Rect2(Vector2.ZERO, S), Color(0, 0, 0, 0.85))
		text_c(S / 2, "Поверните телефон горизонтально", 34, Color.WHITE)
		return

	# --- Верхняя панель ---
	draw_rect(Rect2(0, 0, S.x, 84), Color(0, 0, 0, 0.45))
	var to_wave: float = game.next_wave_at - game.time
	text(Vector2(16, 34), "%s   Угроза %d   Волна %d через %s" % [game.fmt_time(game.time), game.tier, game.wave_n + 1, game.fmt_time(ceil(to_wave))], 26, Color.WHITE)
	var hp_txt := "мёртв, %d с" % int(ceil(game.hero_dead)) if game.hero_dead > 0 else "%d/%d" % [int(game.hero_hp), int(game.d.max_hp)]
	text(Vector2(16, 70), "Ур. %d   HP %s   М %d  С %d  Си %d" % [game.level, hp_txt, game.stats.power, game.stats.agility, game.stats.radiance], 22, Color(0.8, 0.9, 1))

	# Свет Маяка
	var lw := 300.0
	var lx := S.x / 2 - 90
	var ratio: float = clamp(game.light / game.light_max, 0, 1)
	draw_rect(Rect2(lx, 16, lw, 20), Color(0.15, 0.15, 0.2))
	draw_rect(Rect2(lx, 16, lw * ratio, 20), Color(1, 0.85, 0.4) if not game.storm else Color(0.9, 0.5, 1))
	var lt := "Свет Маяка %d" % int(game.light)
	if game.storm:
		lt = "ШТОРМ: погасите гнездо до %s" % game.fmt_time(game.C_tl.storm_deadline)
	text_c(Vector2(lx + lw / 2, 62), lt, 20, Color(1, 0.95, 0.8))

	# Золото
	text(Vector2(S.x - 330, 34), "Золото %d" % game.gold, 28, Color(1, 0.85, 0.3))
	# Скорость / пауза / заново
	rect_btn("speed", Rect2(S.x - 330, 46, 80, 32), "x%d" % int(speed_steps[speed_i]), false, 18)
	rect_btn("pause", Rect2(S.x - 240, 46, 100, 32), "Пауза" if not paused else "Дальше", paused, 18)
	rect_btn("restart", Rect2(S.x - 130, 46, 114, 32), "Заново", false, 18)

	# --- Стик ---
	if joy_index >= 0:
		draw_circle(joy_base, JOY_R, Color(1, 1, 1, 0.08))
		draw_arc(joy_base, JOY_R, 0, TAU, 48, Color(1, 1, 1, 0.3), 2)
		draw_circle(joy_knob, 34, Color(1, 1, 1, 0.35))
	else:
		var hb := Vector2(150, S.y - 150)
		draw_arc(hb, JOY_R, 0, TAU, 48, Color(1, 1, 1, 0.15), 2)
		text_c(hb + Vector2(0, 6), "стик", 16, Color(1, 1, 1, 0.3))

	# --- Правый блок: стат, «Огранить», Вспышка, К Маяку ---
	var bx := S.x - 300
	var by := S.y - 300
	var chips := [["power", "Мощь"], ["agility", "Снор."], ["radiance", "Сиян."]]
	for i in 3:
		rect_btn("stat_" + chips[i][0], Rect2(bx + i * 96, by, 88, 44), chips[i][1], stat_sel == chips[i][0], 18)
	var pv: Array = game.facet_preview(stat_sel)
	var ftxt := "Огранить: +%d" % pv[0] if pv[0] > 0 else "Огранить"
	rect_btn("facet", Rect2(bx, by + 52, 280, 56), ftxt, pv[0] > 0, 24)

	var fc := Vector2(S.x - 92, S.y - 92)
	circ_btn("flash", fc, 64, "Вспышка", game.flash_cd_left, game.d.flash_cd)
	circ_btn("recall", Vector2(S.x - 236, S.y - 64), 42, "К Маяку", game.recall_cd_left, float(game.C_hero.recall_cooldown))

	# --- Баннер ---
	if banner_t > 0:
		var a: float = clamp(banner_t, 0, 1)
		draw_rect(Rect2(S.x / 2 - 330, 92, 660, 44), Color(0, 0, 0, 0.55 * a))
		text_c(Vector2(S.x / 2, 122), banner, 22, Color(1, 1, 1, a))

	# --- Конец забега ---
	if game.state != "play":
		draw_rect(Rect2(Vector2.ZERO, S), Color(0, 0, 0, 0.7))
		var win: bool = game.state == "win"
		text_c(Vector2(S.x / 2, S.y / 2 - 70), "ПОБЕДА" if win else "ПОРАЖЕНИЕ", 56, Color(1, 0.9, 0.5) if win else Color(1, 0.5, 0.5))
		text_c(Vector2(S.x / 2, S.y / 2 - 20), game.end_reason, 24, Color.WHITE)
		text_c(Vector2(S.x / 2, S.y / 2 + 16), "Время %s   Убийств %d   Уровень %d" % [game.fmt_time(game.time), game.kills, game.level], 20, Color(0.8, 0.8, 0.9))
		rect_btn("restart", Rect2(S.x / 2 - 110, S.y / 2 + 50, 220, 60), "Ещё раз", true, 26)


func rect_btn(id: String, r: Rect2, label: String, active: bool, fs: int) -> void:
	buttons.append({"id": id, "rect": r})
	draw_rect(r, Color(0.95, 0.8, 0.35, 0.9) if active else Color(0.2, 0.2, 0.26, 0.85))
	draw_rect(r, Color(1, 1, 1, 0.25), false, 2)
	text_c(r.get_center() + Vector2(0, fs * 0.35), label, fs, Color(0.1, 0.1, 0.1) if active else Color.WHITE)


func circ_btn(id: String, c: Vector2, r: float, label: String, cd_left: float, cd: float) -> void:
	buttons.append({"id": id, "c": c, "r": r})
	draw_circle(c, r, Color(0.2, 0.2, 0.26, 0.85))
	if cd_left > 0:
		var frac: float = clamp(cd_left / max(cd, 0.01), 0, 1)
		draw_arc(c, r - 6, -PI / 2, -PI / 2 + TAU * frac, 40, Color(0, 0, 0, 0.7), 12)
		text_c(c + Vector2(0, 8), "%d" % int(ceil(cd_left)), 24, Color(1, 1, 1, 0.8))
	else:
		draw_arc(c, r, 0, TAU, 48, Color(1, 0.9, 0.5), 3)
		text_c(c + Vector2(0, 7), label, 18 if r > 50 else 15, Color.WHITE)


func text(p: Vector2, s: String, fs: int, c: Color) -> void:
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func text_c(p: Vector2, s: String, fs: int, c: Color) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, p - Vector2(w / 2, 0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)
