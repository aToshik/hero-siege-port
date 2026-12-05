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
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # мелкие иконки без «лесенки»
	# превью: -- --help-card (открыть подсказку), --insets=л,п,в,н (вырезы экрана)
	for a in OS.get_cmdline_user_args():
		if a == "--help-card":
			help_open = true
		elif a.begins_with("--insets="):
			var v := a.substr(9).split(",")
			fake_ins = {"l": float(v[0]), "r": float(v[1]), "t": float(v[2]), "b": float(v[3])}


func show_banner(msg: String) -> void:
	banner = msg
	banner_t = 3.0


var sel_hero := ""

func _process(delta: float) -> void:
	size = get_viewport_rect().size
	# новый герой — по умолчанию выбран его основной стат
	if game != null and sel_hero != main.hero_key:
		sel_hero = main.hero_key
		stat_sel = String(game.C_hero.get("main_stat", "power"))
	ins_t -= delta
	if ins_t <= 0.0:
		ins_t = 1.0
		update_insets()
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
			if joy_index == -1 and not help_open and event.position.x < size.x * 0.5 and event.position.y > ins.t + 120:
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
			KEY_P: press("pause")
			KEY_H: press("help")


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
	if id == "fullscreen":
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.lmToggleFullscreen && window.lmToggleFullscreen()", true)
		return
	if id == "help":
		help_open = not help_open
		# в одиночной игре подсказка ставит паузу, в коопе время общее
		if not main.coop:
			if help_open and not paused:
				help_paused = true
				Engine.time_scale = 0.0
			elif not help_open and help_paused:
				help_paused = false
				Engine.time_scale = speed_steps[speed_i]
		return
	if help_open:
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


## Отступы от краёв: базовые + вырезы и закругления экрана (safe area из CSS env()).
const EDGE := 28.0       # от левого/правого края
const EDGE_B := 22.0     # от нижнего края
const EDGE_T := 12.0     # от верхнего края
var ins := {"l": 0.0, "r": 0.0, "t": 0.0, "b": 0.0}
var ins_t := 0.0
var fs_supported := false
var help_open := false
var help_paused := false

const STAT_COL := {"power": Color(0.95, 0.45, 0.35), "agility": Color(0.45, 0.9, 0.5), "radiance": Color(0.55, 0.75, 1.0), "all": Color(1.0, 0.88, 0.55)}


var fake_ins := {}

func update_insets() -> void:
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
	var S := get_viewport_rect().size
	buttons.clear()
	if game == null:
		return
	if S.x < S.y:
		draw_rect(Rect2(Vector2.ZERO, S), Color(0, 0, 0, 0.85))
		text_c(S / 2, "Поверните телефон горизонтально", 34, Color.WHITE)
		return
	var L: float = ins.l + EDGE
	var R: float = S.x - ins.r - EDGE
	var T: float = ins.t + EDGE_T
	var B: float = S.y - ins.b - EDGE_B

	# --- Слева сверху: Смотритель (тап — подсказка по прокачке) ---
	var hp_r := Rect2(L, T, 350, 100)
	panel(hp_r, 14)
	buttons.append({"id": "help", "rect": hp_r})
	var pc := hp_r.position + Vector2(46, 48)
	draw_circle(pc, 38, Color(0.05, 0.04, 0.07))
	draw_circle(pc, 34, Color(0.22, 0.32, 0.3) if main.hero_key == "signal" else Color(0.35, 0.22, 0.16))
	portrait(pc, main.hero_key)
	draw_arc(pc, 38, 0, TAU, 48, GOLD, 3, true)
	# уровень в медальоне
	draw_circle(pc + Vector2(26, 26), 15, Color(0.12, 0.09, 0.15))
	draw_arc(pc + Vector2(26, 26), 15, 0, TAU, 32, GOLD_HI, 2, true)
	text_c(pc + Vector2(26, 33), str(game.level), 18, GOLD_HI)
	var x0 := hp_r.position.x + 94
	text(Vector2(x0, T + 26), String(game.C_hero.get("name", "Смотритель")), 20, GOLD_HI)
	var hp_v: float = 0.0 if game.hero_dead > 0 else game.hero_hp / game.d.max_hp
	gem_bar(Rect2(x0, T + 34, 214, 20), hp_v, Color(0.3, 0.85, 0.35))
	var hp_txt := "пал · %d с" % int(ceil(game.hero_dead)) if game.hero_dead > 0 else "%d / %d" % [int(game.hero_hp), int(game.d.max_hp)]
	text_c(Vector2(x0 + 107, T + 50), hp_txt, 14, INK)
	var xp_v: float = float(game.xp) / max(game.xp_needed(), 1)
	gem_bar(Rect2(x0, T + 58, 214, 10), xp_v, Color(0.55, 0.75, 1.0))
	var main_stat := String(game.C_hero.get("main_stat", "power"))
	var sx := x0
	for st in ["power", "agility", "radiance"]:
		sx += stat_pill(Vector2(sx, T + 74), st, int(game.stats[st]), st == main_stat) + 6
	# значок «?» — подсказка, что сюда можно нажать
	var qc := Vector2(hp_r.end.x - 4, T + 4)
	draw_circle(qc, 13, Color(0.12, 0.09, 0.15))
	draw_arc(qc, 13, 0, TAU, 32, GOLD_HI, 2, true)
	text_c(qc + Vector2(0, 6), "?", 17, GOLD_HI)

	# --- «К Маяку» сразу справа от панели героя ---
	var rc := Vector2(hp_r.end.x + 54, T + 44)
	ability("recall", rc, 40, "К Маяку", game.recall_cd_left, float(game.C_hero.recall_cooldown), "recall")

	# --- Центр: Свет Маяка (на узком экране сдвигается вправо от «К Маяку») ---
	var ratio: float = clamp(game.light / game.light_max, 0, 1)
	var lw := 380.0
	var lr := Rect2(max(S.x / 2 - lw / 2, rc.x + 56), T, lw, 70)
	panel(lr, 14, MIST if game.storm else GOLD)
	lighthouse_icon(Vector2(lr.position.x + 30, T + 34), ratio)
	gem_bar(Rect2(lr.position.x + 56, T + 12, lw - 72, 22), ratio, Color(1.0, 0.8, 0.35) if not game.storm else Color(0.85, 0.45, 1.0))
	text_c(Vector2(lr.position.x + 56 + (lw - 72) / 2, T + 29), "%d" % int(game.light), 15, Color(0.15, 0.08, 0.02) if ratio > 0.5 else INK)
	var to_wave: float = game.next_wave_at - game.time
	var sub := "%s · угроза %d · волна %d через %s" % [game.fmt_time(game.time), game.tier, game.wave_n + 1, game.fmt_time(ceil(to_wave))]
	if game.storm:
		sub = "ШТОРМ · погасите гнездо до %s" % game.fmt_time(game.C_tl.storm_deadline)
	text_c(Vector2(lr.position.x + 56 + (lw - 72) / 2, T + 58), sub, 16, MIST.lightened(0.4) if game.storm else INK)

	# --- Справа сверху: золото и служебные кнопки ---
	var top_w := 300.0
	var gr := Rect2(R - top_w, T, top_w, 46)
	panel(gr, 12)
	coin(Vector2(gr.position.x + 26, gr.position.y + 23))
	text(Vector2(gr.position.x + 48, gr.position.y + 32), "%d" % game.gold, 24, GOLD_HI)
	var by0 := T + 54
	var bx0 := R
	bx0 -= 96
	if main.coop:
		small_btn("restart", Rect2(bx0, by0, 96, 46), "Выйти", false)
	else:
		small_btn("restart", Rect2(bx0, by0, 96, 46), "Заново", false)
		bx0 -= 104
		small_btn("pause", Rect2(bx0, by0, 96, 46), "Пауза" if not paused else "Дальше", paused)
		bx0 -= 72
		small_btn("speed", Rect2(bx0, by0, 64, 46), "x%d" % int(speed_steps[speed_i]), false)
	if fs_supported:
		bx0 -= 54
		buttons.append({"id": "fullscreen", "rect": Rect2(bx0, by0, 46, 46)})
		panel(Rect2(bx0, by0, 46, 46), 10)
		icon_tex("fullscreen", Vector2(bx0 + 23, by0 + 23), 26, INK)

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

	# --- Умения: ульта большая в углу, два активных вокруг неё ---
	var acts: Array = game.abil.active_list()
	var spots := [[Vector2(R - 272, B - 64), 54.0], [Vector2(R - 216, B - 236), 54.0], [Vector2(R - 80, B - 92), 72.0]]
	for i in min(acts.size(), 3):
		var ab: Dictionary = acts[i]
		var rk: int = game.abil.rank(ab)
		var locked: int = 0 if rk > 0 else int(game.abil.unlock.get(ab.slot, 1))
		ability("ab%d" % i, spots[i][0], spots[i][1], ab.name, game.abil.cd_left.get(ab.id, 0.0), game.abil.cooldown(ab), String(ab.get("icon", ab.type)), locked, rk, 4 if ab.slot != "ult" else 2)

	# --- Улучшить: стат, что он даёт, превью и кнопка ---
	draw_facet(Rect2(R - 420, B - 518, 420, 202), main_stat)

	# --- Баннер ---
	if banner_t > 0:
		var a: float = clamp(banner_t, 0, 1)
		var bw := font.get_string_size(banner, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 80
		var br := Rect2(S.x / 2 - bw / 2, T + 86, bw, 44)
		panel(br, 22, Color(GOLD, a), Color(0.1, 0.06, 0.14, 0.85 * a))
		text_c(Vector2(S.x / 2, T + 115), banner, 22, Color(INK, a))

	# --- Выбор героя ---
	if main.picking:
		draw_pick(S)
		return

	# --- Подсказка по прокачке ---
	if help_open:
		draw_help(S, main_stat)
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


## Блок «Улучшить»: выбор стата (основной героя выбран сразу), что даёт очко, как изменятся числа, кнопка с ценой.
func draw_facet(r: Rect2, main_stat: String) -> void:
	panel(r, 14)
	var x := r.position.x + 10
	var y := r.position.y + 10
	for c in [["power", "Сила"], ["agility", "Ловкость"], ["radiance", "Магия"]]:
		chip("stat_" + c[0], Rect2(x, y, 128, 50), c[1], stat_sel == c[0], STAT_COL[c[0]], c[0], c[0] == main_stat)
		x += 136
	var pv: Array = game.facet_preview(stat_sel)
	var lines := facet_lines(stat_sel, pv[0], main_stat)
	text(Vector2(r.position.x + 16, y + 76), lines[0], 15, Color(INK, 0.8))
	text(Vector2(r.position.x + 16, y + 100), lines[1], 16, Color(0.6, 1.0, 0.62) if pv[0] > 0 else Color(INK, 0.55))
	var ok: bool = pv[0] > 0
	var ftxt := "Улучшить  +%d %s" % [pv[0], stat_gen(stat_sel)] if ok else "Улучшить"
	var cost: int = int(pv[1]) if ok else lens_price(stat_sel)
	var br := Rect2(r.position.x + 10, r.end.y - 72, r.size.x - 20, 62)
	buttons.append({"id": "facet", "rect": br})
	panel(br, 14, GOLD_HI if ok else Color(GOLD, 0.5), Color(0.55, 0.38, 0.12, 0.95) if ok else PANEL, 3)
	var tc := INK if ok else Color(INK, 0.6)
	# цена справа: монета и сколько золота уйдёт; надпись ужимается, чтобы не наехать на цену
	var ct := str(cost)
	var cw := font.get_string_size(ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
	var fs := 22
	while fs > 15 and font.get_string_size(ftxt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > br.size.x - cw - 80:
		fs -= 1
	text(Vector2(br.position.x + 20, br.position.y + 31 + fs * 0.36), ftxt, fs, tc)
	text(Vector2(br.end.x - 18 - cw, br.position.y + 39), ct, 22, GOLD_HI if ok else Color(1.0, 0.55, 0.45))
	coin(Vector2(br.end.x - 36 - cw, br.position.y + 31))


func lens_price(st: String) -> int:
	var price := 0
	for l in game.C_lens.lenses:
		if not bool(l.get("all", false)):
			price = int(l.price_radiance) if st == "radiance" else int(l.price)
	return price


static func stat_gen(s: String) -> String:
	return {"power": "Силы", "agility": "Ловкости", "radiance": "Магии", "all": "ко всем"}[s]


static func num(v: float, digits := 1) -> String:
	var t := String.num(v, digits)
	if t.ends_with(".0"):
		t = t.left(-2)
	return t.replace(".", ",")


## Что даёт очко стата (строка 1) и как изменятся числа после «Улучшить» (строка 2).
func facet_lines(st: String, gain: int, main_stat: String) -> Array:
	var h: Dictionary = game.C_hero
	var desc := ""
	match st:
		"power":
			desc = "За очко: +%s здоровья" % num(float(h.hp_per_power))
		"agility":
			desc = "За очко: +%s%% темпа атаки, +%s брони" % [num(float(h.attack_speed_per_agility) * 100.0), num(float(h.armor_per_agility), 2)]
		"radiance":
			desc = "За очко: +%s%% к умениям, быстрее КД" % num(float(h.spell_amp_per_radiance) * 100.0, 2)
	if st == main_stat:
		desc += " · основной"
	if gain <= 0:
		var price := lens_price(st)
		var tail := " · Магия вдвое дешевле" if st == "radiance" else ""
		return [desc, "Ещё %d золота до первой линзы%s" % [max(price - int(game.gold), 0), tail]]
	var now: Dictionary = game.derived_for(game.stats)
	var st2: Dictionary = game.stats.duplicate()
	st2[st] = int(st2[st]) + gain
	var nx: Dictionary = game.derived_for(st2)
	var parts := []
	if st == main_stat:
		parts.append("Урон %s→%s" % [num(now.damage, 0), num(nx.damage, 0)])
	match st:
		"power":
			parts.append("Здоровье %d→%d" % [int(now.max_hp), int(nx.max_hp)])
		"agility":
			parts.append("Атак/с %s→%s" % [num(1.0 / now.attack_cd, 2), num(1.0 / nx.attack_cd, 2)])
			parts.append("Броня %s→%s" % [num(now.armor), num(nx.armor)])
		"radiance":
			parts.append("Умения +%d→%d%%" % [roundi((now.spell_amp - 1.0) * 100.0), roundi((nx.spell_amp - 1.0) * 100.0)])
			parts.append("КД −%d→%d%%" % [roundi((1.0 - now.cd_mult) * 100.0), roundi((1.0 - nx.cd_mult) * 100.0)])
	return [desc, "   ".join(parts.slice(0, 3))]


## Карточка «Как растёт Смотритель»: что дают статы, какой основной, откуда берутся.
func draw_help(S: Vector2, main_stat: String) -> void:
	draw_rect(Rect2(Vector2.ZERO, S), Color(0.04, 0.02, 0.07, 0.75))
	buttons.clear()
	buttons.append({"id": "help", "rect": Rect2(Vector2.ZERO, S)})
	var h: Dictionary = game.C_hero
	var w := 820.0
	var hh := 470.0
	var r := Rect2(S.x / 2 - w / 2, S.y / 2 - hh / 2, w, hh)
	panel(r, 18, GOLD, PANEL_HI, 3)
	text_c(Vector2(S.x / 2, r.position.y + 44), "Как растёт %s" % String(h.get("name", "Смотритель")), 28, GOLD_HI)
	var dd: Dictionary = game.derived_for(game.stats)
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
	var notes := [
		"Основной стат героя (со звездой) ещё и усиливает автоатаку: +%s урона за каждое очко." % num(float(h.damage_per_main), 2),
		"Статы растут сами с уровнем: +%d Силы, +%d Ловкости, +%d Магии." % [int(pl.power), int(pl.agility), int(pl.radiance)],
		"«Улучшить» тратит всё золото на линзы выбранного стата. Очко Магии вдвое дешевле.",
	]
	for i in notes.size():
		text(Vector2(r.position.x + 32, y + 22 + i * 26), notes[i], 16, Color(INK, 0.9))
	text_c(Vector2(S.x / 2, r.end.y - 16), "Нажмите, чтобы закрыть", 14, Color(INK, 0.5))


func star(c: Vector2, rad: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2 + TAU * i / 10.0
		pts.append(c + Vector2(cos(a), sin(a)) * (rad if i % 2 == 0 else rad * 0.45))
	draw_colored_polygon(pts, col)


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


func small_btn(id: String, r: Rect2, label: String, active: bool) -> void:
	buttons.append({"id": id, "rect": r})
	panel(r, 10, GOLD if not active else GOLD_HI, PANEL if not active else Color(0.45, 0.33, 0.12, 0.95), 2)
	text_c(r.get_center() + Vector2(0, 7), label, 17, INK)


func chip(id: String, r: Rect2, label: String, active: bool, col: Color, st := "", is_main := false) -> void:
	buttons.append({"id": id, "rect": r})
	panel(r, 10, col if active else Color(GOLD, 0.5), Color(col.darkened(0.55), 0.95) if active else PANEL, 3 if active else 2)
	if st != "" and st != "all":
		icon_tex("stat_" + st, Vector2(r.get_center().x, r.position.y + 17), 20, col.lightened(0.2) if active else Color(col, 0.7))
		text_c(Vector2(r.get_center().x, r.end.y - 9), label, 14, INK if active else Color(INK, 0.7))
	else:
		text_c(r.get_center() + Vector2(0, 6), label, 16, INK if active else Color(INK, 0.7))
	if is_main:
		draw_circle(r.position + Vector2(r.size.x - 2, 2), 10, Color(0.12, 0.09, 0.15))
		star(r.position + Vector2(r.size.x - 2, 2), 8, GOLD_HI)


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
		icon_tex(icon, c, r * 1.15, Color(0.6, 0.58, 0.62, 0.5))
		draw_circle(c, r, Color(0, 0, 0, 0.5))
		text_c(c + Vector2(0, 7), "ур. %d" % locked_lvl, 19 if r < 60 else 22, Color(INK, 0.85))
		draw_arc(c, r, 0, TAU, 64, Color(GOLD, 0.35), 3, true)
		text_c(c + Vector2(0, r + 19), label, 15, Color(INK, 0.6))
		return
	if max_rank > 0:
		for k in max_rank:
			var a := PI / 2 + (k - (max_rank - 1) / 2.0) * 0.22
			draw_circle(c + Vector2(cos(a), sin(a)) * (r - 7), 3.5, GOLD_HI if k < rank else Color(0, 0, 0, 0.5))
	# иконка (game-icons.net, см. assets/icons/CREDITS.md); без файла — простой значок
	if not icon_tex(icon, c, r * 1.15, Color(1.0, 0.9, 0.62)):
		ability_icon(c, r, icon, Color(1.0, 0.88, 0.5))
	var ready := cd_left <= 0
	if not ready:
		var frac: float = clamp(cd_left / max(cd, 0.01), 0, 1)
		var pts := PackedVector2Array([c])
		for i in 33:
			var a := -PI / 2 + TAU * frac * i / 32.0
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		if pts.size() > 2:
			draw_colored_polygon(pts, Color(0, 0, 0, 0.6))
		text_c(c + Vector2(0, 11), "%d" % int(ceil(cd_left)), 30, INK)
	draw_arc(c, r, 0, TAU, 64, GOLD_HI if ready else Color(GOLD, 0.5), 4, true)
	if ready:
		draw_arc(c, r + 6, 0, TAU, 64, Color(GOLD_HI, 0.25), 3, true)
	text_c(c + Vector2(0, r + 19), label, 15, INK)


var icon_cache := {}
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


func text(p: Vector2, s: String, fs: int, c: Color) -> void:
	draw_string_outline(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.6 * c.a))
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func text_c(p: Vector2, s: String, fs: int, c: Color) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	text(p - Vector2(w / 2, 0), s, fs, c)
