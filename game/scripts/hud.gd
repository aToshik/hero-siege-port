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


var portraits := {}   # ключ героя -> SubViewport с живым портретом

func get_portrait(key: String) -> Texture2D:
	if not portraits.has(key):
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
			KEY_Q: press("ab0")
			KEY_E: press("ab1")
			KEY_SPACE: press("ab2")
			KEY_F: press("facet")
			KEY_R: press("recall")
			KEY_1: press("stat_power")
			KEY_2: press("stat_agility")
			KEY_3: press("stat_radiance")
			KEY_4: press("stat_all")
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
	if main.picking:
		if id.begins_with("pick_"):
			main.pick(id.substr(5))
		return
	if game.state != "play":
		if id == "restart":
			if main.coop:
				main.coop_again()
			else:
				main.start()
		return
	if main.coop and id in ["speed", "pause"]:
		return  # в коопе время общее
	match id:
		"ab0": game.cast(0)
		"ab1": game.cast(1)
		"ab2": game.cast(2)
		"recall": game.recall()
		"facet": game.facet(stat_sel)
		"stat_power": stat_sel = "power"
		"stat_agility": stat_sel = "agility"
		"stat_radiance": stat_sel = "radiance"
		"stat_all": stat_sel = "all"
		"speed":
			speed_i = (speed_i + 1) % speed_steps.size()
			if not paused:
				Engine.time_scale = speed_steps[speed_i]
		"pause":
			paused = not paused
			Engine.time_scale = 0.0 if paused else speed_steps[speed_i]
		"restart":
			if main.coop:
				main.session.leave()
			else:
				main.start()


# ================= Отрисовка =================
# Стиль: тёмные резные панели с золотой каймой, как в классических RTS, но свои формы и цвета.

const GOLD := Color(0.86, 0.69, 0.36)
const GOLD_HI := Color(1.0, 0.88, 0.55)
const PANEL := Color(0.1, 0.08, 0.13, 0.9)
const PANEL_HI := Color(0.2, 0.15, 0.24, 0.95)
const INK := Color(0.96, 0.92, 0.84)
const MIST := Color(0.72, 0.42, 1.0)

var sb_cache := {}
func sbox(bg: Color, border: Color, bw: int, radius: int, shadow := 0, draw_center := true) -> StyleBoxFlat:
	var key := [bg, border, bw, radius, shadow, draw_center]
	if not sb_cache.has(key):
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


func panel(r: Rect2, radius := 10, border := GOLD, bg := PANEL, bw := 2) -> void:
	draw_style_box(sbox(bg, border, bw, radius, 6), r)
	# внутренний тонкий кант
	draw_style_box(sbox(Color.TRANSPARENT, Color(border, 0.25), 1, max(radius - 3, 0), 0, false), r.grow(-4))


func gem_bar(r: Rect2, v: float, col: Color, back := Color(0.05, 0.04, 0.07)) -> void:
	draw_style_box(sbox(back, Color(GOLD, 0.8), 2, int(r.size.y / 2)), r)
	var w: float = (r.size.x - 6) * clamp(v, 0.0, 1.0)
	if w > 2:
		draw_style_box(sbox(col, col, 0, int((r.size.y - 6) / 2)), Rect2(r.position + Vector2(3, 3), Vector2(w, r.size.y - 6)))
		draw_style_box(sbox(Color(1, 1, 1, 0.22), Color(1, 1, 1, 0.22), 0, int((r.size.y - 6) / 4)), Rect2(r.position + Vector2(5, 4), Vector2(max(w - 4, 0), (r.size.y - 6) * 0.35)))


func _draw() -> void:
	var S := get_viewport_rect().size
	buttons.clear()
	if game == null:
		return
	if S.x < S.y:
		draw_rect(Rect2(Vector2.ZERO, S), Color(0, 0, 0, 0.85))
		text_c(S / 2, "Поверните телефон горизонтально", 34, Color.WHITE)
		return

	# --- Слева сверху: Смотритель ---
	var hp_r := Rect2(12, 10, 330, 92)
	panel(hp_r, 14)
	var pc := Vector2(56, 56)
	draw_circle(pc, 38, Color(0.05, 0.04, 0.07))
	draw_circle(pc, 34, Color(0.22, 0.32, 0.3) if main.hero_key == "signal" else Color(0.35, 0.22, 0.16))
	portrait(pc, main.hero_key)
	draw_arc(pc, 38, 0, TAU, 48, GOLD, 3, true)
	# уровень в медальоне
	draw_circle(pc + Vector2(26, 26), 15, Color(0.12, 0.09, 0.15))
	draw_arc(pc + Vector2(26, 26), 15, 0, TAU, 32, GOLD_HI, 2, true)
	text_c(pc + Vector2(26, 33), str(game.level), 18, GOLD_HI)
	text(Vector2(104, 34), String(game.C_hero.get("name", "Смотритель")), 20, GOLD_HI)
	var hp_v: float = 0.0 if game.hero_dead > 0 else game.hero_hp / game.d.max_hp
	gem_bar(Rect2(104, 42, 226, 20), hp_v, Color(0.3, 0.85, 0.35))
	var hp_txt := "пал · %d с" % int(ceil(game.hero_dead)) if game.hero_dead > 0 else "%d / %d" % [int(game.hero_hp), int(game.d.max_hp)]
	text_c(Vector2(217, 58), hp_txt, 14, INK)
	var xp_v: float = float(game.xp) / max(game.xp_needed(), 1)
	gem_bar(Rect2(104, 66, 226, 10), xp_v, Color(0.55, 0.75, 1.0))
	stat_pill(Vector2(104, 80), "М", game.stats.power, Color(0.95, 0.45, 0.35))
	stat_pill(Vector2(180, 80), "С", game.stats.agility, Color(0.45, 0.9, 0.5))
	stat_pill(Vector2(256, 80), "Си", game.stats.radiance, Color(0.55, 0.75, 1.0))

	# --- Центр: Свет Маяка ---
	var ratio: float = clamp(game.light / game.light_max, 0, 1)
	var lw := 380.0
	var lr := Rect2(S.x / 2 - lw / 2, 10, lw, 70)
	panel(lr, 14, MIST if game.storm else GOLD)
	lighthouse_icon(Vector2(lr.position.x + 30, 44), ratio)
	gem_bar(Rect2(lr.position.x + 56, 22, lw - 72, 22), ratio, Color(1.0, 0.8, 0.35) if not game.storm else Color(0.85, 0.45, 1.0))
	text_c(Vector2(lr.position.x + 56 + (lw - 72) / 2, 39), "%d" % int(game.light), 15, Color(0.15, 0.08, 0.02) if ratio > 0.5 else INK)
	var to_wave: float = game.next_wave_at - game.time
	var sub := "%s · угроза %d · волна %d через %s" % [game.fmt_time(game.time), game.tier, game.wave_n + 1, game.fmt_time(ceil(to_wave))]
	if game.storm:
		sub = "ШТОРМ · погасите гнездо до %s" % game.fmt_time(game.C_tl.storm_deadline)
	text_c(Vector2(lr.position.x + 56 + (lw - 72) / 2, 68), sub, 16, MIST.lightened(0.4) if game.storm else INK)

	# --- Справа сверху: золото и служебные кнопки ---
	var gr := Rect2(S.x - 262, 10, 250, 44)
	panel(gr, 12)
	coin(Vector2(gr.position.x + 26, gr.position.y + 22))
	text(Vector2(gr.position.x + 48, gr.position.y + 31), "%d" % game.gold, 24, GOLD_HI)
	if main.coop:
		small_btn("restart", Rect2(S.x - 96, 60, 84, 34), "Выйти", false)
	else:
		small_btn("speed", Rect2(S.x - 262, 60, 70, 34), "x%d" % int(speed_steps[speed_i]), false)
		small_btn("pause", Rect2(S.x - 186, 60, 84, 34), "Пауза" if not paused else "Дальше", paused)
		small_btn("restart", Rect2(S.x - 96, 60, 84, 34), "Заново", false)

	# --- Стик ---
	if joy_index >= 0:
		draw_circle(joy_base, JOY_R, Color(0.1, 0.08, 0.13, 0.35))
		draw_arc(joy_base, JOY_R, 0, TAU, 48, Color(GOLD, 0.6), 3, true)
		draw_circle(joy_knob, 34, Color(GOLD, 0.45))
		draw_arc(joy_knob, 34, 0, TAU, 32, GOLD_HI, 2, true)
	else:
		var hb := Vector2(150, S.y - 150)
		draw_arc(hb, JOY_R, 0, TAU, 48, Color(GOLD, 0.25), 2, true)
		draw_circle(hb, 30, Color(GOLD, 0.12))

	# --- Правый нижний блок ---
	var bx := S.x - 372
	var by := S.y - 400
	panel(Rect2(bx - 10, by - 10, 360, 128), 14)
	var chips := [["power", "Мощь", Color(0.95, 0.45, 0.35)], ["agility", "Сноровка", Color(0.45, 0.9, 0.5)], ["radiance", "Сияние", Color(0.55, 0.75, 1.0)], ["all", "Все", GOLD_HI]]
	for i in 4:
		var cw := 92.0 if i < 3 else 52.0
		chip("stat_" + chips[i][0], Rect2(bx + i * 96, by, cw, 40), chips[i][1], stat_sel == chips[i][0], chips[i][2])
	var pv: Array = game.facet_preview(stat_sel)
	var ftxt := "Огранить линзу  +%d" % pv[0] if pv[0] > 0 else "Огранить линзу"
	if pv[0] > 0 and stat_sel == "all":
		ftxt = "Огранить  +%d ко всем" % pv[0]
	big_btn("facet", Rect2(bx, by + 48, 340, 58), ftxt, pv[0] > 0)

	# Умения: ульта большая в углу, два активных вокруг неё
	var acts: Array = game.abil.active_list()
	var spots := [[Vector2(S.x - 236, S.y - 70), 42.0], [Vector2(S.x - 160, S.y - 222), 42.0], [Vector2(S.x - 96, S.y - 96), 62.0]]
	for i in min(acts.size(), 3):
		var ab: Dictionary = acts[i]
		var rk: int = game.abil.rank(ab)
		var locked: int = 0 if rk > 0 else int(game.abil.unlock.get(ab.slot, 1))
		ability("ab%d" % i, spots[i][0], spots[i][1], ab.name, game.abil.cd_left.get(ab.id, 0.0), game.abil.cooldown(ab), ab.type, locked, rk, 4 if ab.slot != "ult" else 2)
	ability("recall", Vector2(S.x - 336, S.y - 52), 34, "К Маяку", game.recall_cd_left, float(game.C_hero.recall_cooldown), "recall")

	# --- Баннер ---
	if banner_t > 0:
		var a: float = clamp(banner_t, 0, 1)
		var bw := font.get_string_size(banner, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 80
		var br := Rect2(S.x / 2 - bw / 2, 96, bw, 44)
		panel(br, 22, Color(GOLD, a), Color(0.1, 0.06, 0.14, 0.85 * a))
		text_c(Vector2(S.x / 2, 125), banner, 22, Color(INK, a))

	# --- Выбор героя ---
	if main.picking:
		draw_pick(S)
		return

	# --- Конец забега ---
	if game.state != "play":
		draw_rect(Rect2(Vector2.ZERO, S), Color(0.04, 0.02, 0.07, 0.72))
		var win: bool = game.state == "win"
		var er := Rect2(S.x / 2 - 300, S.y / 2 - 140, 600, 290)
		panel(er, 18, GOLD if win else MIST)
		text_c(Vector2(S.x / 2, S.y / 2 - 70), "ПОБЕДА" if win else "МАЯК ПОГАС", 52, GOLD_HI if win else MIST.lightened(0.3))
		text_c(Vector2(S.x / 2, S.y / 2 - 22), game.end_reason, 22, INK)
		text_c(Vector2(S.x / 2, S.y / 2 + 14), "Время %s   Убийств %d   Уровень %d" % [game.fmt_time(game.time), game.kills, game.level], 18, Color(0.8, 0.78, 0.88))
		big_btn("restart", Rect2(S.x / 2 - 120, S.y / 2 + 50, 240, 60), "В лобби" if main.coop else "Ещё раз", true)


func draw_pick(S: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, S), Color(0.04, 0.02, 0.07, 0.6))
	text_c(Vector2(S.x / 2, max(170.0, S.y / 2 - 190)), "Кто встанет на мост?", 34, GOLD_HI)
	# Карточки из heroes.json: только герои с playable = true (у остальных ещё нет 3D-модели)
	var cards := []
	for k in game.C_heroes.order:
		var hd: Dictionary = game.C_heroes.heroes[k]
		if hd.get("playable", false):
			cards.append([k, hd.name, hd.get("blurb", hd.get("role", ""))])
	var n := cards.size()
	var cols: int = min(n, 3)
	var rows: int = int(ceil(n / 3.0))
	var cw := 395.0
	var ch := 150.0
	var x0 := S.x / 2 - (cols * (cw + 12) - 12) / 2
	var y0: float = max(220.0, S.y / 2 - (rows * (ch + 16) - 16) / 2 + 20)
	var tints := [Color(0.22, 0.32, 0.3), Color(0.35, 0.22, 0.16), Color(0.2, 0.25, 0.38), Color(0.38, 0.32, 0.16), Color(0.3, 0.22, 0.2), Color(0.38, 0.18, 0.12)]
	for i in n:
		var r := Rect2(x0 + (i % 3) * (cw + 12), y0 + (i / 3) * (ch + 16), cw, ch)
		buttons.append({"id": "pick_" + cards[i][0], "rect": r})
		panel(r, 16, GOLD, PANEL_HI, 3)
		var c := r.position + Vector2(72, ch / 2)
		draw_circle(c, 52, Color(0.05, 0.04, 0.07))
		draw_circle(c, 48, tints[i % tints.size()])
		portrait(c, cards[i][0], 1.4)
		draw_arc(c, 52, 0, TAU, 48, GOLD, 3, true)
		text(r.position + Vector2(140, 48), cards[i][1], 24, GOLD_HI)
		var lines: PackedStringArray = cards[i][2].split("\n")
		for k in lines.size():
			text(r.position + Vector2(140, 78 + k * 22), lines[k], 14, INK)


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


func stat_pill(p: Vector2, label: String, v: int, col: Color) -> void:
	draw_circle(p + Vector2(6, 6), 5, col)
	text(p + Vector2(15, 12), "%s %d" % [label, v], 14, INK)


func small_btn(id: String, r: Rect2, label: String, active: bool) -> void:
	buttons.append({"id": id, "rect": r})
	panel(r, 10, GOLD if not active else GOLD_HI, PANEL if not active else Color(0.45, 0.33, 0.12, 0.95), 2)
	text_c(r.get_center() + Vector2(0, 6), label, 16, INK)


func chip(id: String, r: Rect2, label: String, active: bool, col: Color) -> void:
	buttons.append({"id": id, "rect": r})
	panel(r, 10, col if active else Color(GOLD, 0.5), Color(col.darkened(0.55), 0.95) if active else PANEL, 3 if active else 2)
	text_c(r.get_center() + Vector2(0, 6), label, 16, INK if active else Color(INK, 0.7))


func big_btn(id: String, r: Rect2, label: String, active: bool) -> void:
	buttons.append({"id": id, "rect": r})
	panel(r, 14, GOLD_HI if active else Color(GOLD, 0.5), Color(0.55, 0.38, 0.12, 0.95) if active else PANEL, 3)
	text_c(r.get_center() + Vector2(0, 8), label, 22, INK if active else Color(INK, 0.6))


func ability(id: String, c: Vector2, r: float, label: String, cd_left: float, cd: float, icon: String, locked_lvl := 0, rank := 0, max_rank := 0) -> void:
	buttons.append({"id": id, "c": c, "r": r})
	draw_circle(c + Vector2(0, 4), r + 4, Color(0, 0, 0, 0.4))
	draw_circle(c, r + 4, Color(0.12, 0.09, 0.15))
	draw_circle(c, r, Color(0.18, 0.22, 0.32) if icon == "recall" else Color(0.25, 0.19, 0.3))
	if locked_lvl > 0:
		ability_icon(c, r, icon, Color(0.6, 0.58, 0.62, 0.5))
		draw_circle(c, r, Color(0, 0, 0, 0.5))
		text_c(c + Vector2(0, 7), "ур. %d" % locked_lvl, 17 if r < 50 else 20, Color(INK, 0.8))
		draw_arc(c, r, 0, TAU, 64, Color(GOLD, 0.35), 3, true)
		text_c(c + Vector2(0, r + 18), label, 13, Color(INK, 0.6))
		return
	if max_rank > 0:
		for k in max_rank:
			var a := PI / 2 + (k - (max_rank - 1) / 2.0) * 0.22
			draw_circle(c + Vector2(cos(a), sin(a)) * (r - 7), 3.5, GOLD_HI if k < rank else Color(0, 0, 0, 0.5))
	# иконка
	if icon != "flash" and icon != "recall":
		ability_icon(c, r, icon, Color(1.0, 0.88, 0.5))
	elif icon == "flash":
		for i in 8:
			var a := TAU * i / 8.0
			var d := Vector2(cos(a), sin(a))
			draw_line(c + d * r * 0.18, c + d * r * (0.62 if i % 2 == 0 else 0.45), Color(1.0, 0.88, 0.5), 4, true)
		draw_circle(c, r * 0.2, Color(1.0, 0.95, 0.75))
	else:
		lighthouse_icon(c + Vector2(0, -2), 1.0)
	var ready := cd_left <= 0
	if not ready:
		var frac: float = clamp(cd_left / max(cd, 0.01), 0, 1)
		var pts := PackedVector2Array([c])
		for i in 33:
			var a := -PI / 2 + TAU * frac * i / 32.0
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		if pts.size() > 2:
			draw_colored_polygon(pts, Color(0, 0, 0, 0.6))
		text_c(c + Vector2(0, 9), "%d" % int(ceil(cd_left)), 26, INK)
	draw_arc(c, r, 0, TAU, 64, GOLD_HI if ready else Color(GOLD, 0.5), 4, true)
	if ready:
		draw_arc(c, r + 6, 0, TAU, 64, Color(GOLD_HI, 0.25), 3, true)
	text_c(c + Vector2(0, r + 18), label, 13 if r < 50 else 14, INK)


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


func text(p: Vector2, s: String, fs: int, c: Color) -> void:
	draw_string_outline(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.6 * c.a))
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func text_c(p: Vector2, s: String, fs: int, c: Color) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	text(p - Vector2(w / 2, 0), s, fs, c)
