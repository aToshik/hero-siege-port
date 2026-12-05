extends Node2D
## Симуляция забега на одного игрока и отрисовка примитивами.
## Все числа баланса берутся из res://config/*.json.

# --- Геометрия арены (мировые координаты 1280×720) ---
const LH := Vector2(170, 300)          # Маяк
const LH_R := 46.0
const ISLAND_R := 165.0
const BRIDGE := Rect2(290, 205, 950, 190)  # мост: x 290..1240, y 205..395 (низ экрана под кнопки)
const NEST_POS := Vector2(1185, 300)
const SPAWN_X := 1130.0
const AGGRO_R := 210.0

const AbilitiesScript = preload("res://scripts/abilities.gd")

var hud  # ссылка на HUD (ставит main.gd)
var hero_key := "signal"  # какой Смотритель (heroes.json → heroes)

# --- Конфиги ---
var C_tl: Dictionary
var C_en: Dictionary
var C_wv: Dictionary
var C_hero: Dictionary
var C_lens: Dictionary
var C_lh: Dictionary
var C_heroes: Dictionary

# --- Состояние забега ---
var state := "play"   # play / win / lose
var end_reason := ""
var time := 0.0
var tier := 1
var wave_n := 0
var next_wave_at := 0.0
var spawn_timer := 0.0
var herald_timer := 0.0
var storm := false
var kills := 0
var light_dmg_by_kind := {}  # статистика: кто сколько выбил света
var hero_dmg_by_kind := {}   # статистика: кто сколько снял здоровья герою

var light := 0.0
var light_max := 0.0

var enemies: Array = []   # твари; союзные мороки тоже здесь, с ally = true
var zones: Array = []     # зоны умений: {type, pos, r, t, …}; стенка: type = "wall", hp, x
var nest := {}
var fx: Array = []        # визуальные эффекты: линии выстрелов, кольца
var texts: Array = []     # всплывающие числа

# --- Герой ---
var hero_pos := LH + Vector2(90, 0)
var hero_dir := Vector2.RIGHT
var hero_hp := 0.0
var hero_dead := 0.0      # >0: время до возрождения
var stats := {"power": 0, "agility": 0, "radiance": 0}
var level := 1
var xp := 0
var gold := 0
var attack_cd_left := 0.0
var recall_cd_left := 0.0
var hero_shield := 0.0    # щит поглощает урон
var hero_shield_t := 0.0
var deaths := 0
var d := {}               # производные статы героя
var abil                  # abilities.gd: умения выбранного Смотрителя

var font: Font

class Unit:
	var kind := "melee"
	var pos := Vector2.ZERO
	var hp := 1.0
	var max_hp := 1.0
	var reduction := 0.0
	var damage := 1.0
	var range := 30.0
	var attack_cd := 1.0
	var cd_left := 0.0
	var speed := 60.0
	var size := 12.0
	var gold := 0
	var xp := 0
	var tier := 1
	var hit_t := 0.0
	var aggro := false
	# состояния от умений
	var stun_t := 0.0
	var slow_t := 0.0
	var slow_amt := 0.0
	var mark_t := 0.0      # метка: +mark_amt к получаемому урону
	var mark_amt := 0.0
	var burn_t := 0.0
	var burn_dps := 0.0
	var taunt_t := 0.0     # провокация: бьёт только героя
	var raise_t := 0.0     # стоит в Мороке: при смерти может встать за нас
	var ally := false      # союзный морок
	var ally_t := 0.0


func _ready() -> void:
	font = ThemeDB.fallback_font
	C_tl = Cfg.load_json("run_timeline")
	C_en = Cfg.load_json("enemies")
	C_wv = Cfg.load_json("waves")
	C_hero = Cfg.load_json("hero")
	C_heroes = Cfg.load_json("heroes")
	# Смотритель: общие числа + поправки выбранного героя
	if not C_heroes.heroes.has(hero_key):
		hero_key = C_heroes.order[0]
	var hv: Dictionary = C_heroes.heroes[hero_key]
	for k in hv.keys():
		C_hero[k] = hv[k]
	abil = AbilitiesScript.new()
	abil.setup(self, C_hero.get("abilities", []))
	C_lens = Cfg.load_json("lenses")
	C_lh = Cfg.load_json("lighthouse")

	light_max = float(C_lh.light)
	light = light_max
	for k in stats.keys():
		stats[k] = int(C_hero.start[k])
	gold = int(C_lens.get("start_gold", 0))
	recalc()
	hero_hp = d.max_hp
	next_wave_at = float(C_tl.big_wave_first_at)
	spawn_timer = 1.5
	herald_timer = float(C_tl.herald_interval)
	nest = {"pos": NEST_POS, "hp": float(C_en.nest.hp), "max_hp": float(C_en.nest.hp),
		"reduction": float(C_en.nest.reduction), "size": float(C_en.nest.size), "hit_t": 0.0}


# ================= Производные статы =================

func recalc() -> void:
	var h := C_hero
	var main_v: float = stats[h.main_stat]
	var old_max: float = d.get("max_hp", 0.0)
	d.max_hp = h.base_hp + stats.power * h.hp_per_power
	d.damage = h.base_damage + main_v * h.damage_per_main
	var as_mult: float = min(1.0 + stats.agility * h.attack_speed_per_agility, h.attack_speed_cap)
	d.attack_cd = h.base_attack_cd / as_mult
	d.armor = float(h.get("base_armor", 0.0)) + stats.agility * h.armor_per_agility
	d.regen = float(h.regen)
	# Сияние: сила умений и перезарядка (не быстрее, чем на cdr_cap)
	d.spell_amp = 1.0 + stats.radiance * float(h.spell_amp_per_radiance)
	d.cd_mult = max(1.0 / (1.0 + stats.radiance * float(h.cdr_per_radiance)), 1.0 - float(h.cdr_cap))
	if abil:
		var au = abil.passive("aura")
		if au != null:
			d.armor += float(abil.val(au, "armor"))
			d.regen += float(abil.val(au, "regen"))
	if old_max > 0.0 and hero_dead <= 0.0:
		hero_hp = min(hero_hp + max(0.0, d.max_hp - old_max), d.max_hp)


func armor_reduction(a: float) -> float:
	return 0.06 * a / (1.0 + 0.06 * a)


# ================= Цикл =================

func _process(delta: float) -> void:
	if state == "play":
		step(delta)
	update_fx(delta)
	if visible:
		queue_redraw()


func step(delta: float) -> void:
	time += delta
	# Тир угрозы по таймлайну
	var t := 0
	for at in C_tl.threat_tier_times:
		if time >= float(at):
			t += 1
	if t != tier:
		tier = t
		announce("Угроза растёт: тир %d" % tier)

	# Поток тварей
	spawn_timer -= delta
	if spawn_timer <= 0.0:
		spawn_timer = spawn_interval()
		spawn_stream()

	# Вестник Мглы
	if tier >= int(C_tl.herald_from_tier):
		herald_timer -= delta
		if herald_timer <= 0.0:
			herald_timer = float(C_tl.herald_interval)
			spawn_herald()

	# Большие волны
	if time >= next_wave_at:
		next_wave_at += float(C_tl.big_wave_interval)
		wave_n += 1
		spawn_wave(wave_n)

	# Шторм
	if not storm and time >= float(C_tl.storm_start):
		storm = true
		announce("ШТОРМ! Гнездо уязвимо. Погасите его до %s" % fmt_time(C_tl.storm_deadline))
	if storm:
		light -= float(C_tl.storm_drain_per_sec) * delta
		if time >= float(C_tl.storm_deadline) and nest.hp > 0:
			finish("lose", "Шторм поглотил Маяк: гнездо не погашено вовремя")
	light = min(light + float(C_lh.get("regen", 0)) * delta, light_max)

	update_hero(delta)
	update_enemies(delta)

	if light <= 0.0:
		light = 0.0
		finish("lose", "Свет Маяка погас")


func spawn_interval() -> float:
	var D := float(C_tl.difficulty)
	return max(float(C_tl.spawn_interval_base) - float(C_tl.spawn_interval_step) * (D - 1.0), float(C_tl.spawn_interval_min))


func finish(s: String, reason: String) -> void:
	if state != "play":
		return
	state = s
	end_reason = reason
	Engine.time_scale = 1.0


# ================= Спавн =================

func rand_spawn_pos() -> Vector2:
	return Vector2(SPAWN_X + randf_range(-20, 30), randf_range(BRIDGE.position.y + 25, BRIDGE.end.y - 25))


func spawn_stream() -> void:
	var tdata: Dictionary = C_en.tiers[clamp(tier, 1, C_en.tiers.size()) - 1]
	for g in C_tl.spawn_groups:
		var kd: Dictionary = C_en.kinds[g.kind]
		for i in int(g.count) * int(C_tl.active_bridges):
			var u := Unit.new()
			u.kind = g.kind
			u.tier = tier
			u.max_hp = tdata.hp * kd.hp_mult
			u.hp = u.max_hp
			u.reduction = tdata.reduction
			u.damage = tdata.damage * kd.damage_mult
			u.range = kd.range
			u.attack_cd = kd.attack_cd
			u.speed = kd.speed * randf_range(0.9, 1.1)
			u.size = kd.size
			u.gold = int(tdata.gold)
			u.xp = int(tdata.xp)
			u.pos = rand_spawn_pos() + Vector2(i * 14, 0)
			enemies.append(u)


func spawn_herald() -> void:
	var h: Dictionary = C_en.herald
	var stat: float = tier * float(C_tl.difficulty) * 50.0
	var u := Unit.new()
	u.kind = "herald"
	u.tier = tier
	u.max_hp = h.hp_base + stat * h.hp_per_stat
	u.hp = u.max_hp
	u.reduction = h.reduction
	u.damage = h.dmg_base + stat * h.dmg_per_stat
	u.range = h.range
	u.attack_cd = h.attack_cd
	u.speed = h.speed
	u.size = h.size
	u.gold = int(h.gold_per_tier * tier)
	u.xp = int(h.xp_per_tier * tier)
	u.pos = rand_spawn_pos()
	enemies.append(u)
	announce("Вестник Мглы на мосту")


func spawn_wave(n: int) -> void:
	var w := C_wv
	var hp: float = min(w.hp_base + w.hp_per_wave * (n - 1), w.hp_cap)
	var dmg: float = w.dmg_coef * pow(n, w.dmg_exp) * w.dmg_scale
	var g: int = int(min(w.gold_per_wave * (n + 1), w.gold_cap))
	var count: int = (int(w.count_base) + int(ceil(n / 2.0))) * int(C_tl.active_bridges)
	for i in count:
		var u := Unit.new()
		u.kind = "wave"
		u.tier = n
		u.max_hp = hp
		u.hp = hp
		u.reduction = w.reduction
		u.damage = dmg
		u.range = w.range
		u.attack_cd = w.attack_cd
		u.speed = w.speed
		u.size = w.size
		u.gold = g
		u.xp = int(w.xp)
		u.pos = rand_spawn_pos() + Vector2(40 + (i % 3) * 30, 0)
		enemies.append(u)
	announce("Большая волна %d: %d тварей" % [n, count])


# ================= Герой =================

func update_hero(delta: float) -> void:
	attack_cd_left -= delta
	recall_cd_left -= delta
	abil.tick(delta)
	hero_shield_t -= delta
	if hero_shield_t <= 0.0:
		hero_shield = 0.0
	if hero_dead > 0.0:
		hero_dead -= delta
		if hero_dead <= 0.0:
			hero_dead = 0.0
			hero_pos = LH + Vector2(90, 0)
			hero_hp = d.max_hp
		return

	# Движение: стик + клавиатура
	var mv: Vector2 = hud.joy_vector if hud else Vector2.ZERO
	var kb := Vector2(
		float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)),
		float(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)))
	if kb != Vector2.ZERO:
		mv = kb.normalized()
	if mv.length() > 0.05:
		hero_dir = mv.normalized()
		hero_pos = clamp_walk(hero_pos + mv * float(C_hero.speed) * delta, 16.0)

	# Регенерация; в свете Маяка и у Колокола лечит сильнее
	var zm: Array = abil.hero_zone_mods()
	var regen: float = d.regen + d.max_hp * zm[1]
	if hero_pos.distance_to(LH) < ISLAND_R:
		regen += d.max_hp * float(C_hero.light_regen_pct)
	hero_hp = min(hero_hp + regen * delta, d.max_hp)

	# Автоатака ближайшей цели
	if attack_cd_left <= 0.0:
		var target = nearest_target(float(C_hero.attack_range))
		if target != null:
			attack_cd_left = d.attack_cd / (1.0 + zm[0])
			var tp: Vector2 = target.pos if target is Unit else target["pos"]
			fx.append({"type": "shot", "a": hero_pos, "b": tp, "t": 0.12, "max": 0.12, "col": Color(0.95, 0.95, 0.8)})
			var dmg: float = abil.on_attack(target, d.damage)
			# Ближний бой: размашистый удар задевает соседей цели (cleave в hero/heroes.json)
			var cl: Dictionary = C_hero.get("cleave", {})
			if cl.size() > 0 and target is Unit:
				for o in enemies.duplicate():
					if o != target and not o.ally and o.pos.distance_to(tp) <= float(cl.radius) + o.size:
						damage_target(o, dmg * float(cl.pct))
			damage_target(target, dmg)


func nearest_target(r: float):
	var best = null
	var best_d := INF
	for u in enemies:
		if u.ally:
			continue
		var dist: float = hero_pos.distance_to(u.pos) - u.size
		if dist <= r and dist < best_d:
			best_d = dist
			best = u
	if best == null and storm and nest.hp > 0:
		if hero_pos.distance_to(nest.pos) - nest.size <= r:
			best = nest
	return best


## Урон по твари или гнезду. Метка и «Крупная дичь» усиливают любой урон команды.
func damage_target(target, amount: float, _tick := false) -> void:
	amount *= abil.hunter_mult(target)
	if target is Unit:
		if target.ally or target.hp <= 0.0:
			return
		if target.mark_t > 0.0:
			amount *= 1.0 + target.mark_amt
		var dealt: float = amount * (1.0 - target.reduction)
		target.hp -= dealt
		target.hit_t = 0.12
		target.aggro = true
		if target.hp <= 0.0:
			kill(target)
	else:
		var dealt2: float = amount * (1.0 - nest.reduction)
		nest.hp -= dealt2
		nest.hit_t = 0.12
		if nest.hp <= 0.0:
			nest.hp = 0.0
			announce("Гнездо погашено!")
			finish("win", "Гнездо Мглы погашено, Маяк выстоял")


func kill(u: Unit) -> void:
	if not enemies.has(u):
		return
	enemies.erase(u)
	abil.on_kill(u)
	kills += 1
	gold += u.gold
	add_text(u.pos, "+%d" % u.gold, Color(1, 0.85, 0.3))
	gain_xp(u.xp)


func gain_xp(amount: int) -> void:
	if level >= int(C_hero.max_level):
		return
	xp += amount
	while xp >= xp_needed() and level < int(C_hero.max_level):
		xp -= xp_needed()
		level += 1
		for k in stats.keys():
			stats[k] += int(C_hero.per_level[k])
		recalc()
		hero_hp = min(hero_hp + d.max_hp * 0.25, d.max_hp)
		add_text(hero_pos + Vector2(0, -30), "Уровень %d!" % level, Color(0.6, 0.9, 1))


func xp_needed() -> int:
	return int(C_hero.xp_per_level) * level


func hero_take_damage(amount: float) -> void:
	if hero_dead > 0.0:
		return
	if abil.hero_zone_mods()[2]:
		return  # Наковальня: урон не проходит
	var dealt := amount * (1.0 - armor_reduction(d.armor))
	if hero_shield > 0.0:
		var ab: float = min(hero_shield, dealt)
		hero_shield -= ab
		dealt -= ab
	hero_hp -= dealt
	if hero_hp <= 0.0:
		hero_hp = 0.0
		deaths += 1
		hero_dead = float(C_hero.respawn_base) + float(C_hero.respawn_per_level) * level
		announce("Смотритель пал. Возрождение у Маяка через %d с" % int(ceil(hero_dead)))


# --- Действия игрока (вызывает HUD) ---

## Умение по кнопке: 0, 1 — активные, 2 — ульта (см. abilities.gd).
func cast(i: int) -> bool:
	return abil.cast(i)


## Поднять павшую тварь союзным мороком на dur секунд.
func raise_thrall(src: Unit, dur: float) -> void:
	var u := Unit.new()
	u.kind = src.kind
	u.tier = src.tier
	u.max_hp = src.max_hp * 0.6
	u.hp = u.max_hp
	u.damage = src.damage
	u.range = src.range
	u.attack_cd = src.attack_cd
	u.speed = src.speed
	u.size = src.size
	u.pos = src.pos
	u.ally = true
	u.ally_t = dur
	enemies.append(u)
	fx.append({"type": "ring", "p": u.pos, "r": 30, "t": 0.4, "max": 0.4, "col": Color(0.6, 0.75, 1.0)})


func recall() -> void:
	if state != "play" or hero_dead > 0.0 or recall_cd_left > 0.0:
		return
	recall_cd_left = float(C_hero.recall_cooldown)
	fx.append({"type": "ring", "p": hero_pos, "r": 40, "t": 0.3, "max": 0.3, "col": Color(0.6, 0.8, 1)})
	hero_pos = LH + Vector2(90, 0)
	fx.append({"type": "ring", "p": hero_pos, "r": 40, "t": 0.3, "max": 0.3, "col": Color(0.6, 0.8, 1)})


## Сколько стата даст «Огранить» сейчас: [прирост, потрачено].
## stat = "all": только тройные линзы (+N ко всем трём).
func facet_preview(stat: String) -> Array:
	var g := gold
	var gain := 0
	for l in C_lens.lenses:
		if bool(l.get("all", false)) != (stat == "all"):
			continue
		var price: int = int(l.price_radiance) if stat == "radiance" else int(l.price)
		var n := g / price
		gain += n * int(l.amount)
		g -= n * price
	return [gain, gold - g]


func facet(stat: String) -> void:
	if state != "play":
		return
	var p := facet_preview(stat)
	if p[0] <= 0:
		var price := 0
		for l in C_lens.lenses:
			if bool(l.get("all", false)) == (stat == "all"):
				price = int(l.price_radiance) if stat == "radiance" else int(l.price)
		announce("Нужно %d золота на малую линзу" % price)
		return
	if stat == "all":
		for k in stats.keys():
			stats[k] += p[0]
	else:
		stats[stat] += p[0]
	gold -= p[1]
	recalc()
	add_text(hero_pos + Vector2(0, -34), "+%d %s" % [p[0], stat_name(stat)], Color(0.7, 1, 0.7))
	fx.append({"type": "ring", "p": LH, "r": 90, "t": 0.5, "max": 0.5, "col": Color(1, 1, 0.8)})


static func stat_name(s: String) -> String:
	return {"power": "Мощь", "agility": "Сноровка", "radiance": "Сияние", "all": "ко всем"}[s]


# ================= Твари =================

func update_enemies(delta: float) -> void:
	var hero_alive := hero_dead <= 0.0
	var wall = null
	for z in zones:
		if z.type == "wall":
			wall = z
	for u in enemies.duplicate():
		if u.hp <= 0.0:
			continue
		u.cd_left -= delta
		u.hit_t -= delta
		u.stun_t -= delta
		u.slow_t -= delta
		u.mark_t -= delta
		u.taunt_t -= delta
		u.raise_t -= delta
		if u.burn_t > 0.0:
			u.burn_t -= delta
			damage_target(u, u.burn_dps * delta, true)
			if u.hp <= 0.0:
				continue
		if u.ally:
			update_ally(u, delta)
			continue
		if u.stun_t > 0.0:
			continue
		var spd: float = u.speed * (1.0 - u.slow_amt if u.slow_t > 0.0 else 1.0)
		if u.slow_t <= 0.0:
			u.slow_amt = 0.0
		# Цель: герой, если рядом, ударил или провоцирует; иначе Маяк
		var reach: float = AGGRO_R * (2.5 if u.taunt_t > 0.0 else 1.8)
		var to_hero: bool = hero_alive and (u.pos.distance_to(hero_pos) < AGGRO_R or (u.aggro and u.pos.distance_to(hero_pos) < reach))
		if not hero_alive:
			u.aggro = false
		var tpos: Vector2 = hero_pos if to_hero else LH
		var trad: float = 16.0 if to_hero else LH_R
		var dist: float = u.pos.distance_to(tpos) - trad - u.size
		# Кованая стенка: тварь по ту сторону упирается в неё, если цель за стенкой
		var at_wall := false
		if wall != null and u.pos.x > wall.x and tpos.x < wall.x:
			at_wall = u.pos.x - u.size - wall.x <= max(u.range, 6.0)
		if at_wall:
			if u.cd_left <= 0.0:
				u.cd_left = u.attack_cd
				wall.hp -= u.damage
				if u.kind == "ranged":
					fx.append({"type": "shot", "a": u.pos, "b": Vector2(wall.x, u.pos.y), "t": 0.15, "max": 0.15, "col": Color(0.8, 0.4, 1)})
		elif dist > u.range:
			var dir: Vector2 = (tpos - u.pos).normalized()
			var old_x: float = u.pos.x
			u.pos = clamp_walk(u.pos + (dir * spd + separation(u) * 60.0) * delta, u.size)
			if wall != null and tpos.x < wall.x and old_x >= wall.x and u.pos.x < wall.x + u.size:
				u.pos.x = wall.x + u.size
		elif u.cd_left <= 0.0:
			u.cd_left = u.attack_cd
			if u.kind == "ranged":
				fx.append({"type": "shot", "a": u.pos, "b": tpos, "t": 0.15, "max": 0.15, "col": Color(0.8, 0.4, 1)})
			if to_hero:
				hero_dmg_by_kind[u.kind] = hero_dmg_by_kind.get(u.kind, 0.0) + u.damage
				hero_take_damage(u.damage)
			else:
				var ld: float = u.damage * float(C_lh.get("damage_taken_mult", 1.0))
				light -= ld
				light_dmg_by_kind[u.kind] = light_dmg_by_kind.get(u.kind, 0.0) + ld
				fx.append({"type": "ring", "p": LH, "r": LH_R + 6, "t": 0.15, "max": 0.15, "col": Color(0.7, 0.3, 1)})


## Лёгкое расталкивание, чтобы не стояли в одной точке.
func separation(u: Unit) -> Vector2:
	var sep := Vector2.ZERO
	for o in enemies:
		if o != u:
			var off: Vector2 = u.pos - o.pos
			var md: float = u.size + o.size
			if off.length_squared() < md * md and off.length_squared() > 0.01:
				sep += off.normalized() * (md - off.length()) / md
	return sep


## Союзный морок: идёт к ближайшей твари и бьёт её, через ally_t исчезает.
func update_ally(u: Unit, delta: float) -> void:
	u.ally_t -= delta
	if u.ally_t <= 0.0:
		enemies.erase(u)
		fx.append({"type": "ring", "p": u.pos, "r": 24, "t": 0.3, "max": 0.3, "col": Color(0.6, 0.75, 1.0)})
		return
	var best = null
	var bd := 260.0
	for o in enemies:
		if not o.ally:
			var dd: float = o.pos.distance_to(u.pos) - o.size
			if dd < bd:
				bd = dd
				best = o
	if best == null:
		var home := hero_pos + Vector2(40, 0)
		if u.pos.distance_to(home) > 30:
			u.pos = clamp_walk(u.pos + (home - u.pos).normalized() * u.speed * delta, u.size)
		return
	if bd - u.size > u.range:
		u.pos = clamp_walk(u.pos + ((best.pos - u.pos).normalized() * u.speed + separation(u) * 60.0) * delta, u.size)
	elif u.cd_left <= 0.0:
		u.cd_left = u.attack_cd
		fx.append({"type": "shot", "a": u.pos, "b": best.pos, "t": 0.15, "max": 0.15, "col": Color(0.6, 0.75, 1.0)})
		damage_target(best, u.damage)


func clamp_walk(p: Vector2, r: float) -> Vector2:
	if p.distance_to(LH) <= ISLAND_R - r:
		return p
	var b := BRIDGE.grow(-r)
	if p.x >= BRIDGE.position.x:
		return Vector2(clamp(p.x, b.position.x, b.end.x), clamp(p.y, b.position.y, b.end.y))
	var q := LH + (p - LH).limit_length(ISLAND_R - r)
	return q


# ================= Эффекты и текст =================

func announce(msg: String) -> void:
	if hud:
		hud.show_banner(msg)


func add_text(p: Vector2, s: String, c: Color) -> void:
	texts.append({"p": p, "s": s, "c": c, "t": 0.9})


func update_fx(delta: float) -> void:
	for f in fx.duplicate():
		f.t -= delta
		if f.t <= 0:
			fx.erase(f)
	for tx in texts.duplicate():
		tx.t -= delta
		tx.p.y -= 30 * delta
		if tx.t <= 0:
			texts.erase(tx)


static func fmt_time(sec) -> String:
	var s := int(sec)
	return "%d:%02d" % [s / 60, s % 60]


# ================= Отрисовка =================

func _draw() -> void:
	var ratio: float = clamp(light / light_max, 0.0, 1.0)
	# Мгла (фон) и свет Маяка
	draw_rect(Rect2(-800, -600, 2880, 1920), Color(0.10, 0.09, 0.14) if not storm else Color(0.13, 0.07, 0.15))
	var lr := 160.0 + 560.0 * ratio
	for i in 6:
		var k := 1.0 - i / 6.0
		draw_circle(LH, lr * k, Color(1, 0.93, 0.65, 0.035 + 0.015 * i))

	# Остров и мост
	draw_circle(LH, ISLAND_R, Color(0.33, 0.33, 0.36))
	draw_rect(BRIDGE, Color(0.28, 0.27, 0.3))
	var x := BRIDGE.position.x + 30
	while x < BRIDGE.end.x:
		draw_line(Vector2(x, BRIDGE.position.y), Vector2(x, BRIDGE.end.y), Color(0.24, 0.23, 0.26), 2)
		x += 38
	draw_line(BRIDGE.position, Vector2(BRIDGE.end.x, BRIDGE.position.y), Color(0.45, 0.44, 0.48), 3)
	draw_line(Vector2(BRIDGE.position.x, BRIDGE.end.y), BRIDGE.end, Color(0.45, 0.44, 0.48), 3)

	# Гнездо Мглы
	var nc := Color(0.35, 0.15, 0.45)
	if nest.hit_t > 0:
		nc = nc.lightened(0.4)
	if nest.hp > 0:
		draw_circle(nest.pos, nest.size, nc)
		draw_circle(nest.pos, nest.size * 0.5, Color(0.55, 0.25, 0.7))
		if not storm:
			draw_arc(nest.pos, nest.size + 8, 0, TAU, 40, Color(0.7, 0.7, 0.9, 0.6), 3)
		else:
			bar(nest.pos + Vector2(0, -nest.size - 14), 90, nest.hp / nest.max_hp, Color(0.8, 0.4, 1))

	# Маяк
	draw_circle(LH, LH_R, Color(0.75, 0.75, 0.78))
	draw_circle(LH, LH_R * 0.62, Color(0.2, 0.2, 0.22))
	draw_circle(LH, LH_R * 0.55 * max(ratio, 0.08), Color(1, 0.9, 0.5))

	# Твари
	for u in enemies:
		var col := tier_color(u)
		if u.hit_t > 0:
			col = col.lightened(0.5)
		var s: float = u.size
		match u.kind:
			"melee":
				draw_rect(Rect2(u.pos - Vector2(s, s), Vector2(s, s) * 2), col)
			"ranged":
				draw_colored_polygon(PackedVector2Array([u.pos + Vector2(-s, s), u.pos + Vector2(s, s), u.pos + Vector2(0, -s * 1.2)]), col)
			"herald":
				draw_colored_polygon(PackedVector2Array([u.pos + Vector2(0, -s), u.pos + Vector2(s, 0), u.pos + Vector2(0, s), u.pos + Vector2(-s, 0)]), col)
				draw_arc(u.pos, s + 4, 0, TAU, 24, Color(1, 0.4, 0.4), 2)
			"wave":
				draw_rect(Rect2(u.pos - Vector2(s, s), Vector2(s, s) * 2), col)
				draw_rect(Rect2(u.pos - Vector2(s, s), Vector2(s, s) * 2), Color(0, 0, 0, 0.6), false, 3)
		if u.hp < u.max_hp:
			bar(u.pos + Vector2(0, -s - 8), s * 2.2, u.hp / u.max_hp, Color(0.9, 0.3, 0.3))

	# Герой
	if hero_dead <= 0.0:
		draw_arc(hero_pos, float(C_hero.attack_range), 0, TAU, 48, Color(1, 1, 1, 0.06), 2)
		draw_circle(hero_pos, 17, Color(0.55, 0.8, 1))
		draw_line(hero_pos, hero_pos + hero_dir * 24, Color(1, 1, 1), 4)
		bar(hero_pos + Vector2(0, -30), 50, hero_hp / d.max_hp, Color(0.4, 1, 0.5))
	else:
		draw_arc(LH + Vector2(90, 0), 17, 0, TAU, 24, Color(0.55, 0.8, 1, 0.5), 2)

	# Эффекты
	for f in fx:
		var a: float = f.t / f.max
		var c: Color = f.col
		c.a = a
		if f.type == "shot":
			draw_line(f.a, f.b, c, 3)
		elif f.type == "ring":
			draw_arc(f.p, f.r * (1.2 - 0.2 * a), 0, TAU, 48, c, 4)
	for tx in texts:
		var c2: Color = tx.c
		c2.a = clamp(tx.t * 2, 0, 1)
		draw_string(font, tx.p - Vector2(30, 0), tx.s, HORIZONTAL_ALIGNMENT_CENTER, 60, 18, c2)


func tier_color(u: Unit) -> Color:
	match u.kind:
		"herald":
			return Color(0.85, 0.25, 0.3)
		"wave":
			return Color(0.45, 0.2, 0.55)
	var cols := [Color(0.7, 0.55, 0.5), Color(0.75, 0.45, 0.35), Color(0.8, 0.35, 0.3), Color(0.65, 0.25, 0.5), Color(0.5, 0.2, 0.65)]
	return cols[clamp(u.tier - 1, 0, 4)]


func bar(center: Vector2, w: float, v: float, col: Color) -> void:
	var r := Rect2(center - Vector2(w / 2, 3), Vector2(w, 6))
	draw_rect(r, Color(0, 0, 0, 0.6))
	draw_rect(Rect2(r.position, Vector2(w * clamp(v, 0, 1), 6)), col)
