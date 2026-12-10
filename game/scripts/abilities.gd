extends RefCounted
## Умения Смотрителей: данные из res://config/heroes.json, логика по типу умения.
## Активные: line, chain, nova, cone, zone, wall, hook, execute, bolt, buff, stealth, summon, roar, heavy_shot, barrage, strike, drain.
## Пассивные: crit, bash, frost, frost_aura, aura, hunter, chain_burn, thorns, acid, storm_aura.
## Печать 20-го уровня (ключ seal у умения): добавка к готовому умению, как уникальные умения 20 ур. в X Hero Siege.
## Эффекты для отрисовки идут в game.fx (shot/ring), постоянные зоны лежат в game.zones.

var g  # game.gd
var list: Array = []        # умения героя по порядку слотов (q, w, passive, ult)
var cd_left := {}           # id -> секунды до готовности
var passives := {}          # type -> умение
var unlock := {}            # слот -> уровень открытия
var rank_every := 2
var ult_rank2 := 20
var ranks := {}             # id -> выученный ранг (0 — не изучено)
var points := 0             # свободные очки навыков
var buffs := {}             # id -> {t, haste, speed, armor, dmg_mult, hp_pct, a}: баффы на самом герое
var pending: Array = []     # отложенные срабатывания: {t, a, kind}
var seal_cd := 0.0          # внутренняя перезарядка Печати (Благовест, Кокон)
var beam_s := {}            # Луч рассвета: {t, dir, a, tick}
var drain := {}             # Громоотвод: {t, u, dps, heal, range, fx}
var last_to := Vector2.ZERO # куда пришлось умение (для зрелищного эффекта в world3d/spellfx)
## Ручной прицел игрока (как в MOBA): смещение от героя до точки каста, в px мира.
## null — авто-прицел (быстрый тап, клавиша без мыши, бот). Задаётся только на время cast().
## Новым типам умений: брать направление из aim_dir(), точку — из aim_point(), цель — из aim_unit().
var aim_off = null

const SLOT_ORDER := ["q", "w", "passive", "ult"]


func setup(game, abilities: Array) -> void:
	g = game
	var h: Dictionary = g.C_hero
	var ul: Dictionary = h.get("unlock_levels", {"q": 1, "w": 1, "passive": 4, "ult": 10})
	for s in ul.keys():
		unlock[s] = int(ul[s])
	rank_every = int(h.get("rank_every", 2))
	ult_rank2 = int(h.get("ult_rank2_level", 20))
	list.clear()
	for s in SLOT_ORDER:
		for a in abilities:
			if a.slot == s:
				list.append(a)
				cd_left[a.id] = 0.0
				ranks[a.id] = 0
				if s == "passive":
					passives[a.type] = a


# ================= Ранги и числа =================

func rank(a: Dictionary) -> int:
	return int(ranks.get(a.id, 0))


func max_rank(a: Dictionary) -> int:
	return 2 if a.slot == "ult" else 4


## С какого уровня героя можно взять ранг r (как в оригинале: обычные через уровень, ульта 10 и 20).
func req_level(a: Dictionary, r: int) -> int:
	if a.slot == "ult":
		return int(unlock.get("ult", 10)) if r <= 1 else ult_rank2
	return int(unlock.get(a.slot, 1)) + (r - 1) * rank_every


func can_learn(a: Dictionary) -> bool:
	var r := rank(a)
	return points > 0 and r < max_rank(a) and g.level >= req_level(a, r + 1)


func any_learnable() -> bool:
	for a in list:
		if can_learn(a):
			return true
	return false


## Сколько рангов ещё не взято (очки сверх этого числа герою не даём, а даём статы).
func ranks_left() -> int:
	var n := 0
	for a in list:
		n += max_rank(a) - rank(a)
	return n


## Изучить или поднять умение по индексу в list (q, w, passive, ult).
func learn(i: int) -> bool:
	if i < 0 or i >= list.size():
		return false
	var a: Dictionary = list[i]
	if not can_learn(a):
		return false
	ranks[a.id] = rank(a) + 1
	points -= 1
	return true


## Авто-выбор (бот): ульта, потом то из Q/W, что ниже, потом пассивка.
func auto_learn() -> void:
	while points > 0:
		var best := -1
		var best_score := -INF
		for i in list.size():
			var a: Dictionary = list[i]
			if not can_learn(a):
				continue
			var score := 10.0 - rank(a) * 2.0
			if a.get("auto_first", false) and rank(a) == 0:
				score += 5.0   # бот первым берёт боевое умение хилера
			if a.slot == "ult":
				score += 100.0
			elif a.slot == "passive":
				score -= 3.0
			if score > best_score:
				best_score = score
				best = i
		if best < 0 or not learn(best):
			return


## Значение по рангу: массив [r1, r2, …] или одно число.
func val(a: Dictionary, key: String, def = 0.0):
	if not a.has(key):
		return def
	var v = a[key]
	if v is Array:
		var r: int = max(rank(a), 1)
		return v[min(r, v.size()) - 1]
	return v


## Урон умения: (база по рангу + коэф × стат) × сила умений.
func power_of(a: Dictionary, key := "dmg") -> float:
	var base: float = float(val(a, key, 0.0))
	var stat: float = g.eff_stats().get(a.get("scale", "radiance"), 0)
	var coef_key := "coef" if key in ["dmg", "dps", "hp"] else key + "_coef"
	if key == "dps" and a.has("dps_coef"):
		coef_key = "dps_coef"  # у зоны с ударом и уроном в секунду коэффициенты разные (Вязкая пелена)
	var dk: float = 1.0 if key == "hp" else float(g.dark_tier().get("spell_mult", 1.0))  # Тьма гасит умения
	return (base + float(a.get(coef_key, 0.0)) * stat) * g.d.spell_amp * dk


func cooldown(a: Dictionary) -> float:
	var m: float = g.d.cd_mult
	if a.get("slot", "") == "ult":
		m = max(m, float(g.C_hero.get("ult_cd_floor", 0.75)))  # ульта сокращается не больше чем на 25%
	return float(a.get("cd", 0.0)) * float(g.C_hero.get("ability_cd_mult", 1.0)) * m * g.H.ab_cd


## Печать 20-го уровня открыта (уровень героя ≥ seal_level из hero.json).
func sealed(a: Dictionary) -> bool:
	return a.has("seal") and g.level >= int(g.C_hero.get("seal_level", 20))


## Доля здоровья сверху от баффов (Раскалённый доспех).
func hp_buff() -> float:
	var v := 0.0
	for b in buffs.values():
		v += float(b.get("hp_pct", 0.0))
	return v


func is_ready(a: Dictionary) -> bool:
	return rank(a) > 0 and cd_left.get(a.id, 0.0) <= 0.0


func active_list() -> Array:
	return list.filter(func(a): return a.slot != "passive")


func passive(type: String):
	var a = passives.get(type)
	if a == null or rank(a) == 0:
		return null
	return a


# ================= Цикл =================

func tick(delta: float) -> void:
	for k in cd_left.keys():
		cd_left[k] -= delta
	seal_cd -= delta
	var hp_changed := false
	for k in buffs.keys():
		buffs[k].t -= delta
		if buffs[k].t <= 0.0:
			hp_changed = hp_changed or float(buffs[k].get("hp_pct", 0.0)) > 0.0
			buffs.erase(k)
	if hp_changed:
		g.recalc()
	for pd in pending.duplicate():
		pd.t -= delta
		if pd.t <= 0.0:
			pending.erase(pd)
			if g.hero_dead <= 0.0 and pd.kind == "nova":
				do_nova(pd.a)
	tick_storm(delta)
	tick_beam(delta)
	# Аура холода (Холодная роса): твари рядом медленнее ходят и бьют
	var fa = passive("frost_aura")
	if fa != null and g.hero_dead <= 0.0:
		var R: float = float(fa.get("radius", 140.0))
		for u in foes():
			if u.pos.distance_to(g.hero_pos) <= R + u.size:
				u.slow_t = max(u.slow_t, 0.3)
				u.slow_amt = max(u.slow_amt, float(val(fa, "slow")))
				u.atk_slow = max(u.atk_slow, float(val(fa, "atk_slow")))
	for z in g.zones.duplicate():
		if int(z.get("own", 0)) != g.H.slot:
			continue  # каждую зону ведёт умение её хозяина (в коопе героев несколько)
		z.t -= delta
		z.pulse -= delta
		if z.has("shells"):
			tick_barrage(z, delta)
			continue
		if z.has("strikes"):
			tick_sky_fury(z, delta)
			continue
		if z.has("rays"):
			tick_ascend(z, delta)
			continue
		if z.has("mine"):
			tick_mine(z, delta)
			continue
		if z.has("smoke"):
			tick_smoke(z, delta)
			continue
		if z.type == "wall":
			if z.hp <= 0.0 or z.t <= 0.0:
				g.zones.erase(z)
			continue
		if z.follow:
			z.pos = g.hero_pos
		var r: float = z.r
		for u in g.enemies.duplicate():
			if u.ally or u.hp <= 0.0:
				continue
			if u.pos.distance_to(z.pos) > r + u.size:
				continue
			if z.dps > 0.0:
				g.damage_target(u, z.dps * delta, false)
			if z.slow > 0.0:
				u.slow_t = max(u.slow_t, 0.3)
				u.slow_amt = max(u.slow_amt, z.slow)
			if z.ignite > 0.0:
				ignite(u, z.ignite, z.ignite_dur)
			if z.raise > 0:
				u.raise_t = max(u.raise_t, 0.3)
		if z.dps > 0.0 and g.storm and g.nest.hp > 0 and g.nest.pos.distance_to(z.pos) <= r + g.nest.size:
			g.damage_target(g.nest, z.dps * delta, false)
		if z.light_regen > 0.0 and z.pos.distance_to(g.LH) < g.ISLAND_R + 40:
			g.light = min(g.light + z.light_regen * g.light_regen_mult() * delta, g.light_max)
		if z.pulse <= 0.0:
			z.pulse = 0.6
			if float(z.get("pulse_stun", 0.0)) > 0.0:
				for u in foes():
					if u.pos.distance_to(z.pos) <= r + u.size:
						stun(u, z.pulse_stun)
			g.fx.append({"type": "ring", "p": z.pos, "r": r, "t": 0.45, "max": 0.45, "col": z.col})
		if z.t <= 0.0:
			g.zones.erase(z)


## Бонусы зон и баффов для героя: [ускорение атаки, лечение % в с, неуязвим, броня, множитель урона атак, бонус скорости]
func hero_zone_mods() -> Array:
	var haste := 0.0
	var heal := 0.0
	var inv := false
	var armor := 0.0
	var dmg := 1.0
	var speed := 0.0
	for z in g.zones:
		if z.type == "wall" or z.has("shells") or z.has("strikes") or g.hero_pos.distance_to(z.pos) > z.r:
			continue
		haste = max(haste, z.haste)
		heal = max(heal, z.heal_pct)
		inv = inv or z.invuln
		armor = max(armor, float(z.get("armor", 0.0)))
	for b in buffs.values():
		haste += float(b.get("haste", 0.0))
		armor += float(b.get("armor", 0.0))
		dmg *= float(b.get("dmg_mult", 1.0))
		speed += float(b.get("speed", 0.0))
	return [haste, heal, inv, armor, dmg, speed]


# ================= Пассивки на атаке и смерти =================

## Удар автоатакой: крит, оглушение, мороз. Возвращает итоговый урон.
func on_attack(target, dmg: float) -> float:
	var a = passive("crit")
	if a != null and randf() < float(val(a, "chance")):
		dmg *= float(val(a, "mult", 2.0))
		g.add_text(target_pos(target) + Vector2(0, -24), "%d!" % int(dmg), Color(1, 0.5, 0.3))
	if target is Object:
		a = passive("bash")
		if a != null and randf() < float(val(a, "chance")):
			dmg += power_of(a)
			stun(target, float(a.get("stun", 0.5)))
		a = passive("hunter")
		if a != null and randf() < float(a.get("stun_chance", 0.0)):
			stun(target, float(a.get("stun", 0.6)))
		# Разрывной заряд: атака взрывается вокруг цели
		var cb = buffs.get("charge")
		if cb != null:
			var ca: Dictionary = cb.a
			var cr: float = float(ca.get("radius", 56.0))
			var ex := power_of(ca)
			g.fx.append({"type": "ring", "p": target.pos, "r": cr, "t": 0.25, "max": 0.25, "col": Color(1, 0.55, 0.2)})
			for o in foes():
				if o != target and o.pos.distance_to(target.pos) <= cr + o.size:
					g.damage_target(o, ex)
			dmg += ex
		a = passive("acid")
		if a != null:
			g.H.acid_n += 1
			if g.H.acid_n >= int(a.get("every", 4)):
				g.H.acid_n = 0
				var ar: float = float(a.get("radius", 60.0))
				g.fx.append({"type": "ring", "p": target.pos, "r": ar, "t": 0.5, "max": 0.5, "col": Color(0.55, 0.85, 0.25)})
				for o in foes():
					if o.pos.distance_to(target.pos) <= ar + o.size:
						o.mark_t = max(o.mark_t, float(a.get("mark_dur", 15.0)))
						o.mark_amt = max(o.mark_amt, float(val(a, "mark")))
		a = passive("frost")
		if a != null:
			dmg += power_of(a)
			target.slow_t = max(target.slow_t, float(a.get("slow_dur", 1.5)))
			target.slow_amt = max(target.slow_amt, float(val(a, "slow")))
	return dmg


## Множитель урона героя по цели (Крупная дичь).
func hunter_mult(target) -> float:
	var a = passive("hunter")
	if a == null:
		return 1.0
	if target is Object and not (target.kind in ["wave", "herald"]):
		return 1.0
	return 1.0 + float(val(a, "bonus"))


func on_kill(u) -> void:
	# Морок: тварь, павшая в тумане Ткача, встаёт на нашу сторону
	if u.raise_t > 0.0 and not u.ally:
		for z in g.zones:
			if int(z.get("raise", 0)) > 0 and z.raised < z.raise and u.pos.distance_to(z.pos) <= z.r + u.size:
				z.raised += 1
				g.raise_thrall(u, z.raise_dur)
				break
	# Цепной поджог
	var a = passive("chain_burn")
	if a != null and u.burn_t > 0.0:
		var r: float = a.get("radius", 70.0)
		g.fx.append({"type": "ring", "p": u.pos, "r": r, "t": 0.3, "max": 0.3, "col": Color(1, 0.5, 0.2)})
		var dmg := power_of(a)
		for o in g.enemies.duplicate():
			if o != u and not o.ally and o.pos.distance_to(u.pos) <= r + o.size:
				ignite(o, float(val(a, "ignite")), float(a.get("ignite_dur", 3.0)))
				g.damage_target(o, dmg)


# ================= Применение =================

## Нажатие кнопки умения i (0..2 среди активных: q, w, ult). Возвращает true, если сработало.
## off — ручной прицел (см. aim_off): смещение от героя до точки, куда игрок навёл умение.
func cast(i: int, quiet := false, off = null) -> bool:
	var acts := active_list()
	if i < 0 or i >= acts.size():
		return false
	var a: Dictionary = acts[i]
	if g.state != "play" or g.hero_dead > 0.0 or g.is_key_carrier(g.H) or g.H.stun_t > 0.0 or g.H.ab_frozen:
		return false   # носитель ключа, оглушённый и замороженный не применяют умения
	if rank(a) == 0:
		if not quiet:
			if can_learn(a):
				g.announce("Нажмите «+», чтобы изучить: %s" % a.name)
			else:
				g.announce("%s: можно изучить с %d уровня" % [a.name, req_level(a, 1)])
		return false
	if cd_left[a.id] > 0.0:
		return false
	var ok := false
	last_to = g.hero_pos
	aim_off = off if off is Vector2 and aim_kind(a) != "" else null
	match a.type:
		"line": ok = do_line(a)
		"chain": ok = do_chain(a)
		"nova": ok = do_nova(a)
		"cone": ok = do_cone(a)
		"zone": ok = do_zone(a)
		"wall": ok = do_wall(a)
		"hook": ok = do_hook(a)
		"execute": ok = do_execute(a)
		"bolt": ok = do_bolt(a)
		"buff": ok = do_buff(a)
		"stealth": ok = do_stealth(a)
		"summon": ok = do_summon(a)
		"roar": ok = do_roar(a)
		"heavy_shot": ok = do_heavy_shot(a)
		"barrage": ok = do_barrage(a)
		"strike": ok = do_strike(a)
		"drain": ok = do_drain(a)
		"pillar": ok = do_pillar(a)
		"beam": ok = do_beam(a)
		"ascend": ok = do_ascend(a)
		"mine": ok = do_mine(a)
		"smoke": ok = do_smoke(a)
		"minefield": ok = do_mine(a)
	aim_off = null
	if ok:
		cd_left[a.id] = cooldown(a)
		if a.has("wall"):
			do_wall(a.wall)
		if sealed(a):
			apply_seal(a)
		# метка для звука (audio.gd) и анимации каста (world3d.gd): невидимый эффект; по сети доходит до гостей вместе с остальными
		g.fx.append({"type": "cast", "id": a.id, "slot": a.slot, "hero": int(g.H.slot), "p": g.hero_pos, "to": last_to, "r": float(val(a, "radius", a.get("range", 100.0))), "t": 0.1, "max": 0.1, "col": Color.WHITE, "snd": String(a.get("sfx", a.id))})
	elif not quiet:
		g.add_text(g.hero_pos + Vector2(0, -34), "нет цели", Color(0.8, 0.8, 0.9))
	return ok


func target_pos(t) -> Vector2:
	return t.pos if t is Object else t["pos"]


func foes() -> Array:
	return g.enemies.filter(func(u): return not u.ally)


func nearest(r: float):
	var best = null
	var bd := INF
	for u in foes():
		var dd: float = g.hero_pos.distance_to(u.pos) - u.size
		if dd <= r and dd < bd:
			bd = dd
			best = u
	return best


## Точка с наибольшим числом тварей в радиусе rad (центры — сами твари).
func densest(r: float, rad: float):
	var best = null
	var bn := 0
	var fs := foes()
	for u in fs:
		if g.hero_pos.distance_to(u.pos) > r + u.size:
			continue
		var n := 0
		for o in fs:
			if o.pos.distance_to(u.pos) <= rad:
				n += 1
		if n > bn:
			bn = n
			best = u
	return best


## Самая «толстая» цель: волна/Вестник, иначе больше всего здоровья.
func biggest(r: float):
	var best = null
	var bs := -1.0
	for u in foes():
		if g.hero_pos.distance_to(u.pos) - u.size > r:
			continue
		var s: float = u.max_hp * (3.0 if u.kind in ["wave", "herald"] else 1.0)
		if s > bs:
			bs = s
			best = u
	return best


func aim(r: float) -> Vector2:
	var t = nearest(r)
	if t == null:
		if g.storm and g.nest.hp > 0 and g.hero_pos.distance_to(g.nest.pos) - g.nest.size <= r:
			return (g.nest.pos - g.hero_pos).normalized()
		return Vector2.ZERO
	var d: Vector2 = (t.pos - g.hero_pos).normalized()
	g.hero_dir = d
	return d


func hit_nest_in(p: Vector2, r: float) -> bool:
	return g.storm and g.nest.hp > 0 and g.nest.pos.distance_to(p) <= r + g.nest.size


# ================= Прицел =================

## Как умение целится при перетаскивании кнопки:
## dir — направление (линия, конус), point — точка на земле (зона), unit — цель рядом с точкой
## (цепь, гарпун, казнь), "" — без прицела (вокруг себя, стенка), каст по отпусканию как тап.
## Можно задать в heroes.json ключом "aim" у умения.
func aim_kind(a: Dictionary) -> String:
	if a.has("aim"):
		return String(a.aim)
	match a.type:
		"line", "cone", "beam":
			return "dir"
		"zone":
			return "" if a.get("target", "enemy") == "self" else "point"
		"barrage", "strike", "mine", "smoke", "minefield":
			return "point"
		"chain", "hook", "execute", "heavy_shot", "drain":
			return "unit"
	return ""


## Дальность для индикатора и ограничения точки.
func aim_range(a: Dictionary) -> float:
	return float(val(a, "range", 250.0))


## Направление: ручное, если игрок навёл, иначе на ближайшую тварь (ZERO — некуда).
func aim_dir(r: float) -> Vector2:
	if aim_off is Vector2 and aim_off.length() > 1.0:
		var d: Vector2 = aim_off.normalized()
		g.hero_dir = d
		return d
	return aim(r)


## Точка зоны в пределах дальности r (null — авто).
func aim_point(r: float):
	if aim_off is Vector2:
		return g.hero_pos + aim_off.limit_length(r)
	return null


## Тварь в пределах r от героя, ближайшая к точке прицела (null — никого).
## Твари позади пальца не берутся: цель должна быть в секторе ±50° от направления прицела.
func unit_near(p: Vector2, r: float):
	var best = null
	var bd := INF
	var ad: Vector2 = p - g.hero_pos
	for u in foes():
		if g.hero_pos.distance_to(u.pos) - u.size > r:
			continue
		if ad.length() > 20.0 and u.pos.distance_to(p) > 60.0 and abs(ad.angle_to(u.pos - g.hero_pos)) > deg_to_rad(50.0):
			continue
		var dd: float = u.pos.distance_to(p)
		if dd < bd:
			bd = dd
			best = u
	return best


## Цель для умения «по цели»: при ручном прицеле — ближайшая к точке, иначе fallback (как раньше).
func aim_unit(r: float, fallback):
	if aim_off is Vector2:
		return unit_near(g.hero_pos + aim_off.limit_length(r), r)
	return fallback


func do_line(a: Dictionary) -> bool:
	var L: float = a.get("range", 300.0)
	var dir := aim_dir(L)
	if dir == Vector2.ZERO:
		return false
	var w: float = a.get("width", 40.0)
	var dmg := power_of(a)
	var p0: Vector2 = g.hero_pos
	var p1: Vector2 = p0 + dir * L
	last_to = p1
	g.fx.append({"type": "shot", "hk": g.H.key, "a": p0, "b": p1, "t": 0.3, "max": 0.3, "col": Color(1.0, 0.75, 0.35)})
	for u in foes():
		var q := Geometry2D.get_closest_point_to_segment(u.pos, p0, p1)
		if q.distance_to(u.pos) <= w * 0.5 + u.size:
			if a.has("mark"):
				u.mark_t = max(u.mark_t, float(a.get("mark_dur", 4.0)))
				u.mark_amt = max(u.mark_amt, float(val(a, "mark")))
			g.damage_target(u, dmg)
	var qn := Geometry2D.get_closest_point_to_segment(g.nest.pos, p0, p1)
	if g.storm and g.nest.hp > 0 and qn.distance_to(g.nest.pos) <= w * 0.5 + g.nest.size:
		g.damage_target(g.nest, dmg)
	return true


func do_chain(a: Dictionary) -> bool:
	var t = aim_unit(a.get("range", 200.0), nearest(a.get("range", 200.0)) if aim_off == null else null)
	if t == null:
		return false
	var dmg := power_of(a)
	var n: int = int(val(a, "bounces", 3))
	var fall: float = a.get("falloff", 0.15)
	var jump: float = a.get("jump", 140.0)
	var from: Vector2 = g.hero_pos
	var hit := []
	last_to = t.pos
	for k in n:
		g.fx.append({"type": "shot", "hk": g.H.key, "a": from, "b": t.pos, "t": 0.18, "max": 0.18, "col": Color(1.0, 0.85, 0.4)})
		hit.append(t)
		from = t.pos
		g.damage_target(t, dmg)
		dmg *= 1.0 - fall
		var nxt = null
		var bd := INF
		for u in foes():
			if u in hit or u.hp <= 0.0:
				continue
			var dd: float = u.pos.distance_to(from)
			if dd <= jump and dd < bd:
				bd = dd
				nxt = u
		if nxt == null:
			break
		t = nxt
	return true


func do_nova(a: Dictionary) -> bool:
	var r: float = float(val(a, "radius", 100.0))
	if nearest(r) == null and not hit_nest_in(g.hero_pos, r):
		return false
	var dmg := power_of(a)
	g.fx.append({"type": "ring", "p": g.hero_pos, "r": min(r, 700.0), "t": 0.4, "max": 0.4, "col": Color(1, 0.9, 0.6)})
	for u in foes():
		if u.pos.distance_to(g.hero_pos) > r + u.size:
			continue
		if a.has("stun"):
			stun(u, float(val(a, "stun")))
		if a.has("slow"):
			var sd: float = float(a.get("slow_dur", 2.0)) + (float(val(a, "stun")) if a.has("stun") else 0.0)
			u.slow_t = max(u.slow_t, sd)
			u.slow_amt = max(u.slow_amt, float(val(a, "slow")))
		if a.has("taunt"):
			u.taunt_t = max(u.taunt_t, float(a.taunt))
			u.aggro = true
		g.damage_target(u, dmg)
	if hit_nest_in(g.hero_pos, r):
		g.damage_target(g.nest, dmg)
	if a.has("shield"):
		# щит всем Смотрителям в радиусе удара, не только себе
		var sh := power_of(a, "shield")
		for oh in g.heroes:
			if oh.dead <= 0.0 and oh.pos.distance_to(g.hero_pos) <= r:
				oh.shield = max(oh.shield, sh)
				oh.shield_t = float(a.get("shield_dur", 6.0))
	return true


func do_cone(a: Dictionary) -> bool:
	var R: float = a.get("range", 200.0)
	var dir := aim_dir(R)
	if dir == Vector2.ZERO:
		return false
	var half: float = deg_to_rad(float(a.get("angle", 35.0)))
	last_to = g.hero_pos + dir * R
	var dmg := power_of(a)
	for k in 3:
		var dd := dir.rotated((k - 1) * half * 0.7)
		g.fx.append({"type": "shot", "hk": g.H.key, "a": g.hero_pos, "b": g.hero_pos + dd * R, "t": 0.25, "max": 0.25, "col": Color(1, 0.6, 0.3)})
	for u in foes():
		var off: Vector2 = u.pos - g.hero_pos
		if off.length() > R + u.size or abs(dir.angle_to(off)) > half:
			continue
		if a.has("knockback"):
			u.pos = g.clamp_walk(u.pos + off.normalized() * float(a.knockback), u.size)
		if a.has("ignite"):
			ignite(u, float(val(a, "ignite")), float(a.get("ignite_dur", 3.0)))
		g.damage_target(u, dmg)
	var on: Vector2 = g.nest.pos - g.hero_pos
	if g.storm and g.nest.hp > 0 and on.length() <= R + g.nest.size and abs(dir.angle_to(on)) <= half:
		g.damage_target(g.nest, dmg)
	return true


func do_zone(a: Dictionary) -> bool:
	var p: Vector2 = g.hero_pos
	var manual = aim_point(a.get("range", 250.0)) if a.get("target", "enemy") != "self" else null
	if manual != null:
		p = manual
	elif a.get("target", "enemy") != "self":
		var t = densest(a.get("range", 250.0), a.get("radius", 100.0))
		if t != null:
			p = t.pos
		elif hit_nest_in(g.hero_pos, a.get("range", 250.0)):
			p = g.nest.pos
		else:
			return false
	last_to = p
	var z := {"type": a.id, "pos": p, "r": float(a.get("radius", 100.0)), "t": float(val(a, "dur", 4.0)), "pulse": 0.0,
		"dps": power_of(a, "dps") if a.has("dps") else 0.0,
		"slow": float(val(a, "slow", 0.0)), "ignite": float(val(a, "ignite", 0.0)), "ignite_dur": float(a.get("ignite_dur", 3.0)),
		"haste": float(val(a, "haste", 0.0)), "heal_pct": float(val(a, "heal_pct", 0.0)), "armor": float(val(a, "armor", 0.0)), "pulse_stun": float(a.get("pulse_stun", 0.0)), "light_regen": float(val(a, "light_regen", 0.0)),
		"invuln": bool(a.get("invuln", false)), "follow": bool(a.get("follow", false)), "raise": int(val(a, "raise", 0)), "raised": 0, "raise_dur": float(a.get("raise_dur", 10.0)),
		"col": zone_color(a), "own": g.H.slot}
	g.zones.append(z)
	if a.has("dmg"):
		var dmg := power_of(a)
		for u in foes():
			if u.pos.distance_to(p) <= z.r + u.size:
				u.raise_t = max(u.raise_t, 0.3) if z.raise > 0 else u.raise_t
				g.damage_target(u, dmg)
	return true


func zone_color(a: Dictionary) -> Color:
	match a.id:
		"anvil", "avatar": return Color(1.0, 0.8, 0.4)
		"charge": return Color(1.0, 0.55, 0.2)
		"veil", "thrall": return Color(0.6, 0.75, 1.0)
		"bell": return Color(1.0, 0.95, 0.6)
		"puddle", "ash_rain": return Color(1.0, 0.45, 0.15)
		"whirl": return Color(0.75, 0.8, 1.0)
		"barrage": return Color(1.0, 0.55, 0.2)
	return Color(1, 1, 1)


func do_wall(a: Dictionary) -> bool:
	# Кованая стенка: встаёт перед героем лицом к тварям — на мосту поперёк него, в подземелье поперёк коридора
	var dir: Vector2 = g.hero_dir if g.hero_dir.length() > 0.1 else Vector2.RIGHT
	var near = nearest(420.0)
	if g.dungeon:
		if near != null:
			dir = (near.pos - g.hero_pos).normalized()
	else:
		dir = g.BRIDGE_DIRS[g.bridge_at(g.hero_pos)]
	for z in g.zones.duplicate():
		if z.type == "wall" and int(z.get("own", 0)) == int(g.H.slot):
			g.zones.erase(z)
	var hp: float = power_of(a, "hp") / g.d.spell_amp  # прочность от Силы, не от Магии
	var wp: Vector2 = g.clamp_walk(g.hero_pos + dir * float(a.get("offset", 70.0)), 10.0)
	last_to = wp
	g.zones.append({"type": "wall", "pos": wp, "r": g.BRIDGE_HW, "hw": g.BRIDGE_HW if not g.dungeon else 130.0, "dir": dir,
		"hp": hp, "max_hp": hp, "t": float(val(a, "dur", 6.0)), "pulse": 0.0, "col": Color(0.8, 0.8, 0.85), "own": g.H.slot})
	g.fx.append({"type": "ring", "p": wp, "r": 60, "t": 0.4, "max": 0.4, "col": Color(0.9, 0.9, 1.0)})
	return true


func do_hook(a: Dictionary) -> bool:
	var t = aim_unit(a.get("range", 280.0), biggest(a.get("range", 280.0)) if aim_off == null else null)
	if t == null:
		return false
	last_to = t.pos
	g.fx.append({"type": "shot", "hk": g.H.key, "a": g.hero_pos, "b": t.pos, "t": 0.3, "max": 0.3, "col": Color(0.7, 0.85, 1.0)})
	var d: Vector2 = (g.hero_pos - t.pos)
	t.pos = g.clamp_walk(g.hero_pos - d.normalized() * (t.size + 22.0), t.size)
	stun(t, float(val(a, "stun", 1.0)))
	t.aggro = true
	g.damage_target(t, power_of(a))
	return true


func do_execute(a: Dictionary) -> bool:
	var r: float = a.get("range", 220.0)
	var t = aim_unit(r, biggest(r) if aim_off == null else null)
	var pct: float = float(val(a, "pct", 0.2))
	var dmg := power_of(a)
	var nest_first: bool = t == null or g.nest.max_hp > t.max_hp
	if aim_off is Vector2 and t != null:
		# ручной прицел: гнездо, только если навели ближе к нему, чем к твари
		var ap: Vector2 = g.hero_pos + aim_off.limit_length(r)
		nest_first = ap.distance_to(g.nest.pos) - g.nest.size < ap.distance_to(t.pos)
	if hit_nest_in(g.hero_pos, r) and nest_first:
		last_to = g.nest.pos
		g.fx.append({"type": "ring", "p": g.nest.pos, "r": 70, "t": 0.5, "max": 0.5, "col": Color(1, 0.3, 0.3)})
		g.damage_target(g.nest, dmg + g.nest.max_hp * pct * float(a.get("pct_nest", 0.5)))
		return true
	if t == null:
		return false
	last_to = t.pos
	g.fx.append({"type": "shot", "hk": g.H.key, "a": g.hero_pos, "b": t.pos, "t": 0.3, "max": 0.3, "col": Color(1, 0.3, 0.3)})
	g.fx.append({"type": "ring", "p": t.pos, "r": 50, "t": 0.5, "max": 0.5, "col": Color(1, 0.3, 0.3)})
	g.damage_target(t, dmg + t.max_hp * pct)
	# брызги: соседние твари получают долю удара
	var sp: float = float(a.get("splash_r", 0.0))
	if sp > 0.0:
		var share: float = float(a.get("splash", 0.5))
		var around: Array = []
		for u in g.enemies:
			if u != t and not u.ally and u.pos.distance_to(t.pos) <= sp:
				around.append(u)
		for u in around:
			g.damage_target(u, (dmg + t.max_hp * pct) * share)
		if not around.is_empty():
			g.fx.append({"type": "ring", "p": t.pos, "r": sp, "t": 0.4, "max": 0.4, "col": Color(1, 0.5, 0.3)})
	return true


## Брошенный молот: ближайшая тварь в радиусе, урон и оглушение.
func do_bolt(a: Dictionary) -> bool:
	var t = nearest(a.get("range", 200.0))
	if t == null:
		return false
	g.fx.append({"type": "shot", "hk": g.H.key, "a": g.hero_pos, "b": t.pos, "t": 0.25, "max": 0.25, "col": Color(0.85, 0.9, 1.0)})
	g.fx.append({"type": "ring", "p": t.pos, "r": 34, "t": 0.35, "max": 0.35, "col": Color(0.85, 0.9, 1.0)})
	stun(t, float(val(a, "stun", 1.0)))
	t.aggro = true
	last_to = t.pos
	g.damage_target(t, power_of(a))
	return true


## Бафф на героя (Разрывной заряд, Раскалённый доспех): только когда рядом есть бой.
func do_buff(a: Dictionary) -> bool:
	var near: float = float(g.C_hero.attack_range) + 80.0
	if nearest(near) == null and not hit_nest_in(g.hero_pos, near):
		return false
	var b := {"t": float(val(a, "dur", 6.0)), "a": a, "haste": float(val(a, "haste", 0.0)), "speed": float(val(a, "speed", 0.0)),
		"armor": float(val(a, "armor", 0.0)), "dmg_mult": float(val(a, "dmg_mult", 1.0)), "hp_pct": float(val(a, "hp_pct", 0.0))}
	buffs[a.id] = b
	last_to = g.hero_pos
	if b.hp_pct > 0.0:
		g.recalc()
	g.fx.append({"type": "ring", "p": g.hero_pos, "r": 40, "t": 0.45, "max": 0.45, "col": zone_color(a)})
	return true


## Печать 20-го уровня: добавка после применения умения.
func apply_seal(a: Dictionary) -> void:
	var s: Dictionary = a.seal
	match String(s.kind):
		"overdrive":  # Полный накал: атаки сильнее на время
			buffs["seal"] = {"t": float(s.dur), "dmg_mult": float(s.mult)}
		"double":  # Кузнечное мастерство: второй удар и Кованая стенка
			pending.append({"t": 0.5, "a": a, "kind": "nova"})
			do_wall(s.wall)
		"rage":  # Ярость глубин
			buffs["seal"] = {"t": float(s.dur), "haste": float(s.haste), "speed": float(s.speed)}
		"reset":  # Благовест: перезарядки союзникам в радиусе
			if seal_cd > 0.0:
				return
			seal_cd = float(s.cd)
			for oh in g.heroes:
				if oh.dead <= 0.0 and oh.pos.distance_to(g.hero_pos) <= float(s.radius):
					for k in oh.abil.cd_left.keys():
						if not (oh == g.H and k == a.id):
							oh.abil.cd_left[k] = 0.0
			g.fx.append({"type": "ring", "p": g.hero_pos, "r": float(s.radius), "t": 0.6, "max": 0.6, "col": Color(1, 0.95, 0.6)})
		"cocoon":  # Кокон: самая крупная тварь в пелене замирает
			if seal_cd > 0.0 or g.zones.is_empty():
				return
			var zp: Vector2 = g.zones.back().pos
			var best = null
			var bs := -1.0
			for u in foes():
				if u.pos.distance_to(zp) <= float(a.get("radius", 100.0)) + u.size:
					var sc: float = u.max_hp * (3.0 if u.kind in ["wave", "herald"] else 1.0)
					if sc > bs:
						bs = sc
						best = u
			if best != null:
				seal_cd = float(s.cd)
				stun(best, float(s.stun))
				g.fx.append({"type": "ring", "p": best.pos, "r": best.size + 14, "t": 0.8, "max": 0.8, "col": Color(0.7, 0.85, 1.0)})
		"true_shadow":  # Истинная тень: туман держится до удара, удар сильнее
			g.H.stealth_t = float(s.dur)
			g.H.stealth_dmg *= float(s.mult)
		"beast":  # Зверь внутри
			if seal_cd > 0.0:
				return
			seal_cd = float(s.cd)
			buffs["seal"] = {"t": float(s.dur), "haste": float(s.haste), "speed": float(s.speed), "dmg_mult": float(s.mult)}
			g.fx.append({"type": "ring", "p": g.hero_pos, "r": 60, "t": 0.6, "max": 0.6, "col": Color(1.0, 0.6, 0.3)})
		"sky_fury":  # Ярость небес: молнии вокруг и броня
			if seal_cd > 0.0:
				return
			seal_cd = float(s.cd)
			buffs["seal"] = {"t": float(s.dur), "armor": float(s.armor)}
			var rad: float = g.eff_stats().get("radiance", 0)
			g.zones.append({"type": "sky_fury", "pos": g.hero_pos, "r": float(s.radius), "t": float(s.dur), "pulse": 0.0, "col": Color(0.65, 0.8, 1.0), "own": g.H.slot,
				"strikes": true, "every": float(s.every), "next": 0.0, "dmg": (float(s.dmg) + float(s.dmg_coef) * rad) * g.d.spell_amp})
		"guardian":  # Пепельный страж
			var rad: float = g.eff_stats().get("radiance", 0)
			g.spawn_guardian(g.hero_pos + g.hero_dir * 30.0, float(s.hp) + float(s.hp_coef) * rad, float(s.dmg) + float(s.dmg_coef) * rad, float(s.dur))


# ================= Состояния =================

func stun(u, s: float) -> void:
	u.stun_t = max(u.stun_t, s)


func ignite(u, dps: float, dur: float) -> void:
	if dps <= 0.0:
		return
	u.burn_t = max(u.burn_t, dur)
	u.burn_dps = max(u.burn_dps, dps * g.d.spell_amp)


# ================= Новые роли: Мглорез, Псарь, Пушкарь =================

## Шаг в туман: невидимость (твари не видят героя), ускорение, первый удар сильнее.
func do_stealth(a: Dictionary) -> bool:
	g.H.stealth_t = float(val(a, "dur", 6.0))
	g.H.stealth_dmg = power_of(a)
	g.H.stealth_speed = float(val(a, "speed", 0.5))
	for u in foes():
		if u.pos.distance_to(g.hero_pos) < 260.0 and u.taunt_t <= 0.0:
			u.aggro = false   # потеряли из виду
	g.fx.append({"type": "ring", "p": g.hero_pos, "r": 40, "t": 0.4, "max": 0.4, "col": Color(0.6, 0.65, 0.9)})
	return true


## Призыв союзных существ (unit: hound, eagle, clone). Двойники бьют долей урона героя.
func do_summon(a: Dictionary) -> bool:
	var n: int = int(val(a, "count", 1))
	var kind: String = a.get("unit", "hound")
	# прежний призыв того же умения уходит: не больше одной стаи на героя
	for u in g.enemies.duplicate():
		if u.ally and u.owner == g.H.slot and u.kind == kind:
			g.enemies.erase(u)
	for i in n:
		var ang: float = TAU * i / max(n, 1) + randf() * 0.4
		var p: Vector2 = g.clamp_walk(g.hero_pos + Vector2.from_angle(ang) * 34.0, 12.0)
		var u = g.new_unit()
		u.kind = kind
		u.pos = p
		u.ally = true
		u.ally_t = float(val(a, "dur", 30.0))
		u.owner = g.H.slot
		# dev: здоровье зверей растёт от Силы (hp_coef на очко), в релизе только ранг умения
		u.max_hp = float(val(a, "hp", 500.0))
		if g.is_dev_build():
			u.max_hp += float(a.get("hp_coef", 0.0)) * float(g.eff_stats().get("power", 0))
		u.hp = u.max_hp
		u.size = float(a.get("size", 12.0))
		u.speed = float(a.get("speed", 250.0))
		if a.has("dmg_pct"):
			u.dmg_pct = float(val(a, "dmg_pct"))
			u.range = float(g.C_hero.attack_range)
			u.attack_cd = float(g.d.attack_cd)
		else:
			u.damage = power_of(a)
			if g.is_dev_build():
				u.damage *= float(val(a, "dev_dmg_mult", 1.0))   # dev-эксперимент баланса зверей
			u.range = float(a.get("range", 24.0))
			u.attack_cd = float(a.get("attack_cd", 1.0))
		g.add_unit(u, g.bridge_at(p))
		g.fx.append({"type": "ring", "p": p, "r": 26, "t": 0.4, "max": 0.4, "col": Color(0.6, 0.75, 1.0) if kind == "clone" else Color(1.0, 0.85, 0.5)})
	return true


## Боевой рёв: темп и скорость Смотрителям и своим зверям в радиусе.
func do_roar(a: Dictionary) -> bool:
	var r: float = float(a.get("radius", 220.0))
	var dur: float = float(val(a, "dur", 10.0))
	var haste: float = float(val(a, "haste", 0.0))
	var spd: float = float(val(a, "speed", 0.0))
	for h in g.heroes:
		if h.dead <= 0.0 and h.pos.distance_to(g.hero_pos) <= r:
			h.buff_t = dur
			h.buff_haste = max(h.buff_haste if h.buff_t > 0.0 else 0.0, haste)
			h.buff_speed = max(h.buff_speed if h.buff_t > 0.0 else 0.0, spd)
	for u in g.enemies:
		if u.ally and u.pos.distance_to(g.hero_pos) <= r:
			u.haste_t = dur
			u.haste_amt = haste
	g.fx.append({"type": "ring", "p": g.hero_pos, "r": r, "t": 0.5, "max": 0.5, "col": Color(1.0, 0.55, 0.3)})
	return true


## Тяжёлое ядро: снаряд в самую крупную тварь, урон и оглушение.
func do_heavy_shot(a: Dictionary) -> bool:
	var R: float = a.get("range", 220.0)
	var t = aim_unit(R, biggest(R) if aim_off == null else null)
	if t == null:
		if hit_nest_in(g.hero_pos, R):
			last_to = g.nest.pos
			g.fx.append({"type": "shot", "hk": g.H.key, "a": g.hero_pos, "b": g.nest.pos, "t": 0.3, "max": 0.3, "col": Color(0.35, 0.3, 0.3)})
			g.damage_target(g.nest, power_of(a))
			return true
		return false
	last_to = t.pos
	g.hero_dir = (t.pos - g.hero_pos).normalized()
	g.fx.append({"type": "shot", "hk": g.H.key, "a": g.hero_pos, "b": t.pos, "t": 0.3, "max": 0.3, "col": Color(0.35, 0.3, 0.3)})
	stun(t, float(val(a, "stun", 1.0)))
	g.damage_target(t, power_of(a))
	return true


## Огненный вал: зона, куда за time секунд падают shells ядер (урон и короткое оглушение в hit_r).
func do_barrage(a: Dictionary) -> bool:
	var R: float = a.get("range", 320.0)
	var rad: float = a.get("radius", 140.0)
	var p: Vector2
	var manual = aim_point(R)
	var t = densest(R, rad) if manual == null else null
	if manual != null:
		p = manual
	elif t != null:
		p = t.pos
	elif hit_nest_in(g.hero_pos, R):
		p = g.nest.pos
	else:
		return false
	last_to = p
	var n: int = int(a.get("shells", 20))
	var tm: float = float(a.get("time", 2.0))
	g.zones.append({"type": a.id, "pos": p, "r": rad, "t": tm + 0.3, "pulse": 0.0, "col": zone_color(a), "own": g.H.slot,
		"shells": n, "every": tm / max(n, 1), "next": 0.0, "hit_r": float(a.get("hit_r", 45.0)),
		"dmg": power_of(a), "stun": float(val(a, "stun", 0.3))})
	return true


func tick_barrage(z: Dictionary, delta: float) -> void:
	z.next -= delta
	while z.shells > 0 and z.next <= 0.0:
		z.shells -= 1
		z.next += z.every
		var q: Vector2 = z.pos + Vector2.from_angle(randf() * TAU) * sqrt(randf()) * z.r
		g.fx.append({"type": "shell_hit", "p": q, "t": 0.1, "max": 0.1, "col": Color.WHITE})
		for u in foes():
			if u.pos.distance_to(q) <= z.hit_r + u.size:
				stun(u, z.stun)
				g.damage_target(u, z.dmg)
		if g.storm and g.nest.hp > 0 and g.nest.pos.distance_to(q) <= z.hit_r + g.nest.size:
			g.damage_target(g.nest, z.dmg)
	if z.t <= 0.0:
		g.zones.erase(z)


## Колючая шерсть: тварь ударила героя th — ей урон от ауры (лучшая аура среди Смотрителей рядом).
func thorns_dmg(th) -> float:
	var a = passive("thorns")
	if a == null or g.hero_dead > 0.0:
		return 0.0
	if th.pos.distance_to(g.hero_pos) > float(a.get("radius", 220.0)):
		return 0.0
	return power_of(a)


# ================= Громоотводчица и печати новых ролей =================

## Удар молнии: в точку прицела или в гущу тварей, урон по площади и оглушение.
func do_strike(a: Dictionary) -> bool:
	var R: float = a.get("range", 230.0)
	var rad: float = a.get("radius", 76.0)
	var p: Vector2
	var manual = aim_point(R)
	if manual != null:
		p = manual
	else:
		var t = densest(R, rad)
		if t != null:
			p = t.pos
		elif hit_nest_in(g.hero_pos, R):
			p = g.nest.pos
		else:
			return false
	last_to = p
	var dmg := power_of(a)
	g.fx.append({"type": "bolt_strike", "p": p, "r": rad, "t": 0.1, "max": 0.1, "col": Color.WHITE})
	g.fx.append({"type": "ring", "p": p, "r": rad, "t": 0.4, "max": 0.4, "col": Color(0.7, 0.85, 1.0)})
	for u in foes():
		if u.pos.distance_to(p) <= rad + u.size:
			stun(u, float(val(a, "stun", 1.0)))
			g.damage_target(u, dmg)
	if hit_nest_in(p, rad):
		g.damage_target(g.nest, dmg)
	return true


## Громоотвод: dur секунд тянет здоровье из крупной цели, лечит себя долей урона.
func do_drain(a: Dictionary) -> bool:
	var R: float = a.get("range", 230.0)
	var t = aim_unit(R, biggest(R) if aim_off == null else null)
	if t == null:
		return false
	last_to = t.pos
	drain = {"t": float(val(a, "dur", 10.0)), "u": t, "dps": power_of(a, "dps"), "heal": float(a.get("heal", 0.5)), "range": R * 1.5, "fx": 0.0}
	return true


## Поле грозы и Громоотвод: каждый кадр.
func tick_storm(delta: float) -> void:
	var sa = passive("storm_aura")
	if sa != null and g.hero_dead <= 0.0:
		var R: float = float(sa.get("radius", 140.0))
		var dps := power_of(sa, "dps")
		for u in foes():
			if u.pos.distance_to(g.hero_pos) <= R + u.size:
				g.damage_target(u, dps * delta, true)
	if drain.is_empty():
		return
	drain.t -= delta
	var u = drain.u
	if drain.t <= 0.0 or g.hero_dead > 0.0 or u.hp <= 0.0 or not g.enemies.has(u) or u.pos.distance_to(g.hero_pos) > drain.range:
		# цель пала — молния перескакивает на следующую крупную
		var nxt = biggest(drain.range / 1.5) if drain.t > 0.0 and g.hero_dead <= 0.0 else null
		if nxt == null:
			drain = {}
			return
		drain.u = nxt
		u = nxt
	var dd: float = drain.dps * delta
	g.damage_target(u, dd)
	g.hero_hp = min(g.hero_hp + dd * drain.heal, g.d.max_hp)
	drain.fx -= delta
	if drain.fx <= 0.0:
		drain.fx = 0.2
		g.fx.append({"type": "shot", "hk": g.H.key, "a": g.hero_pos, "b": u.pos, "t": 0.2, "max": 0.2, "col": Color(0.65, 0.8, 1.0)})


## Ярость небес: молнии каждые every с в случайную тварь вокруг героя.
func tick_sky_fury(z: Dictionary, delta: float) -> void:
	z.pos = g.hero_pos
	z.next -= delta
	if z.next <= 0.0:
		z.next += z.every
		var near: Array = foes().filter(func(o): return o.pos.distance_to(g.hero_pos) <= z.r + o.size)
		if near.size() > 0:
			var u = near[randi() % near.size()]
			g.fx.append({"type": "bolt_strike", "p": u.pos, "r": 30.0, "t": 0.1, "max": 0.1, "col": Color.WHITE})
			stun(u, 0.2)
			g.damage_target(u, z.dmg)
	if z.t <= 0.0:
		g.zones.erase(z)


## Закалённый бастион: броня от Печати пассивки.
func seal_armor() -> float:
	var v := 0.0
	for a in list:
		if a.slot == "passive" and rank(a) > 0 and sealed(a) and String(a.seal.get("kind", "")) == "armor":
			v += float(a.seal.get("armor", 0.0))
	return v


# ================= Светоносица и Минёр (секретные, ?new=1) =================

## Заготовка зоны со всеми полями, что читает общий цикл и hero_zone_mods.
func base_zone(type: String, pos: Vector2, r: float, t: float, col: Color) -> Dictionary:
	return {"type": type, "pos": pos, "r": r, "t": t, "pulse": 0.0, "dps": 0.0, "slow": 0.0, "ignite": 0.0, "ignite_dur": 0.0,
		"haste": 0.0, "heal_pct": 0.0, "armor": 0.0, "pulse_stun": 0.0, "light_regen": 0.0, "invuln": false, "follow": false,
		"raise": 0, "raised": 0, "raise_dur": 10.0, "col": col, "own": g.H.slot}


## Столп света: свет с неба лечит всех живых Смотрителей на карте и немного Маяк.
func do_pillar(a: Dictionary) -> bool:
	var need: bool = g.light < g.light_max - 1.0 and float(val(a, "light_pct", 0.0)) > 0.0
	for h in g.heroes:
		if h.dead <= 0.0 and h.hp < float(h.d.get("max_hp", 1.0)) - 1.0:
			need = true
	if not need:
		return false
	var pct := float(val(a, "heal_pct", 0.0))
	var flat := power_of(a, "heal")
	for h in g.heroes:
		if h.dead > 0.0:
			continue
		var mx := float(h.d.get("max_hp", 1.0))
		var add: float = min(mx * pct + flat, mx - h.hp)
		h.hp = min(h.hp + mx * pct + flat, mx)
		g.fx.append({"type": "pillar", "p": h.pos, "k": 1.0, "t": 0.1, "max": 0.1, "col": Color(1.0, 0.93, 0.6)})
		if add >= 1.0:
			g.add_text(h.pos + Vector2(0, -34), "+%d" % int(add), Color(0.5, 1.0, 0.55))
	g.light = min(g.light + g.light_max * float(val(a, "light_pct", 0.0)), g.light_max)
	last_to = g.hero_pos
	return true


## Луч рассвета: 3 с широкий луч; направление ведёт стик (герой стоит, пока луч горит).
func do_beam(a: Dictionary) -> bool:
	var L: float = a.get("range", 240.0)
	var dir := aim_dir(L)
	if dir == Vector2.ZERO:
		dir = g.hero_dir
	beam_s = {"t": float(val(a, "dur", 3.0)), "dir": dir, "a": a, "tick": 0.0}
	last_to = g.hero_pos + dir * L
	return true


func tick_beam(delta: float) -> void:
	if beam_s.is_empty():
		return
	var a: Dictionary = beam_s.a
	beam_s.t -= delta
	if beam_s.t <= 0.0 or g.hero_dead > 0.0:
		beam_s = {}
		return
	var mv: Vector2 = g.H.mv
	if mv.length() > 0.05:
		var cur: float = beam_s.dir.angle()
		var diff := wrapf(mv.angle() - cur, -PI, PI)
		var step: float = float(a.get("turn", 2.6)) * delta
		beam_s.dir = Vector2.from_angle(cur + clampf(diff, -step, step))
	else:
		# стик не тронут: луч медленно тянется к ближайшей твари
		var t = nearest(float(a.get("range", 240.0)))
		if t != null:
			var cur2: float = beam_s.dir.angle()
			var diff2 := wrapf((t.pos - g.hero_pos).angle() - cur2, -PI, PI)
			var step2: float = float(a.get("turn", 2.6)) * 0.6 * delta
			beam_s.dir = Vector2.from_angle(cur2 + clampf(diff2, -step2, step2))
	g.hero_dir = beam_s.dir
	beam_s.tick -= delta
	if beam_s.tick > 0.0:
		return
	beam_s.tick += 0.1
	var L: float = a.get("range", 240.0)
	var w: float = a.get("width", 70.0)
	var p0: Vector2 = g.hero_pos
	var p1: Vector2 = p0 + beam_s.dir * L
	var dmg := power_of(a, "dps") * 0.1
	g.fx.append({"type": "lbeam", "a": p0, "b": p1, "w": w, "t": 0.16, "max": 0.16, "col": Color(1.0, 0.93, 0.6)})
	for u in foes():
		var q := Geometry2D.get_closest_point_to_segment(u.pos, p0, p1)
		if q.distance_to(u.pos) <= w * 0.5 + u.size:
			g.damage_target(u, dmg, true)
			u.slow_t = max(u.slow_t, 0.3)
			u.slow_amt = max(u.slow_amt, float(a.get("slow", 0.0)))
	var qn := Geometry2D.get_closest_point_to_segment(g.nest.pos, p0, p1)
	if g.storm and g.nest.hp > 0 and qn.distance_to(g.nest.pos) <= w * 0.5 + g.nest.size:
		g.damage_target(g.nest, dmg, true)


## Негасимая: радиус света вокруг героя (0 — пассивки нет) и броня за уровень.
func lumen_radius() -> float:
	var a = passive("lumen")
	return float(val(a, "radius", 0.0)) if a != null else 0.0


func lumen_armor() -> float:
	var a = passive("lumen")
	return float(val(a, "armor_lvl", 0.0)) * g.level if a != null else 0.0


## Вознесение: зона-за-героем, раз в every с лучи во все стороны: урон, отталкивание, лечение всех.
func do_ascend(a: Dictionary) -> bool:
	var dur := float(val(a, "dur", 5.0))
	var z := base_zone("ascend", g.hero_pos, float(a.get("radius", 170.0)), dur, Color(1.0, 0.93, 0.6))
	z["follow"] = true
	z["rays"] = true
	z["every"] = float(a.get("every", 0.4))
	z["next"] = 0.0
	z["dmg"] = power_of(a)
	z["push"] = float(a.get("push", 38.0))
	z["heal"] = float(val(a, "heal_pct", 0.3)) * z.every / max(dur, 0.1)
	g.zones.append(z)
	last_to = g.hero_pos
	return true


func tick_ascend(z: Dictionary, delta: float) -> void:
	if g.hero_dead > 0.0 or z.t <= 0.0:
		g.zones.erase(z)
		return
	z.pos = g.hero_pos
	z.next -= delta
	if z.next > 0.0:
		return
	z.next += z.every
	for u in foes():
		var off: Vector2 = u.pos - g.hero_pos
		if off.length() <= z.r + u.size:
			u.pos = g.clamp_walk(u.pos + off.normalized() * z.push, u.size)
			g.damage_target(u, z.dmg)
	if g.storm and g.nest.hp > 0 and g.nest.pos.distance_to(g.hero_pos) <= z.r + g.nest.size:
		g.damage_target(g.nest, z.dmg)
	for h in g.heroes:
		if h.dead <= 0.0:
			var mx := float(h.d.get("max_hp", 1.0))
			h.hp = min(h.hp + mx * z.heal, mx)
			if h != g.H:
				g.fx.append({"type": "pillar", "p": h.pos, "k": 0.5, "t": 0.1, "max": 0.1, "col": Color(1.0, 0.93, 0.6)})
	var a0 := randf() * TAU
	for k in 5:
		var d := Vector2.from_angle(a0 + k * TAU / 5.0)
		g.fx.append({"type": "lbeam", "a": g.hero_pos, "b": g.hero_pos + d * z.r, "w": 26.0, "t": 0.22, "max": 0.22, "col": Color(1.0, 0.93, 0.6)})


## Бонусы пассивки Подрывник: множители урона мин, радиуса взрыва и дыма.
func demo(key: String) -> float:
	var a = passive("demolition")
	return float(val(a, key, 0.0)) if a != null else 0.0


## Мина (и Минное поле): россыпь мин вокруг точки; каждая взводится за 0,5 с.
func do_mine(a: Dictionary) -> bool:
	var R: float = a.get("range", 210.0)
	var dir := aim_dir(R)
	if dir == Vector2.ZERO:
		dir = g.hero_dir
	var c: Vector2 = g.hero_pos + dir * R * 0.7
	var ap = aim_point(R)
	if ap != null:
		c = ap
	var spread: float = float(a.get("radius", a.get("spread", 46.0)))
	var n := int(val(a, "count", 2))
	var dmg := power_of(a) * (1.0 + demo("dmg"))
	var blast: float = float(a.get("blast", 62.0)) * (1.0 + demo("blast"))
	for i in n:
		var off := Vector2.from_angle(randf() * TAU) * spread * sqrt(randf()) if n > 1 else Vector2.ZERO
		var p: Vector2 = g.clamp_walk(c + off, 8.0)
		var z := base_zone("mine", p, 24.0, float(a.get("life", 30.0)), Color(1.0, 0.6, 0.2))
		z["mine"] = true
		z["arm"] = 0.5 + 0.05 * i
		z["trig"] = float(a.get("trigger", 36.0))
		z["blast"] = blast
		z["mdmg"] = dmg
		z["mslow"] = float(val(a, "slow", 0.4))
		z["mslow_t"] = float(a.get("slow_dur", 2.5))
		g.zones.append(z)
	last_to = c
	return true


func tick_mine(z: Dictionary, delta: float) -> void:
	if z.t <= 0.0:
		g.zones.erase(z)
		return
	z.arm -= delta
	if z.arm > 0.0:
		return
	for u in foes():
		if u.pos.distance_to(z.pos) <= z.trig + u.size:
			for o in foes():
				if o.pos.distance_to(z.pos) <= z.blast + o.size:
					o.slow_t = max(o.slow_t, z.mslow_t)
					o.slow_amt = max(o.slow_amt, z.mslow)
					g.damage_target(o, z.mdmg)
			if g.storm and g.nest.hp > 0 and g.nest.pos.distance_to(z.pos) <= z.blast + g.nest.size:
				g.damage_target(g.nest, z.mdmg)
			g.fx.append({"type": "boom", "p": z.pos, "r": z.blast, "t": 0.1, "max": 0.1, "col": Color(1.0, 0.6, 0.2)})
			g.zones.erase(z)
			return


## Дымовая ловушка: облако, твари внутри бьют друг друга.
func do_smoke(a: Dictionary) -> bool:
	var R: float = a.get("range", 220.0)
	var rad: float = float(a.get("radius", 90.0))
	var p: Vector2
	var ap = aim_point(R)
	if ap != null:
		p = ap
	else:
		var t = densest(R, rad)
		if t != null:
			p = t.pos
		else:
			var dir := aim_dir(R)
			p = g.hero_pos + (dir if dir != Vector2.ZERO else g.hero_dir) * R * 0.6
	var dur := float(val(a, "dur", 5.0)) * (1.0 + demo("smoke"))
	var z := base_zone("smoke", p, rad, dur, Color(0.3, 0.28, 0.26))
	z["smoke"] = true
	g.zones.append(z)
	last_to = p
	return true


func tick_smoke(z: Dictionary, delta: float) -> void:
	if z.t <= 0.0:
		g.zones.erase(z)
		return
	for u in foes():
		if u.pos.distance_to(z.pos) <= z.r + u.size and not u.boss and not u.dboss and u.kind != "herald":
			u.confuse_t = max(u.confuse_t, 0.4)
