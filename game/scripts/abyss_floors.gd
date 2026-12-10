extends RefCounted
## «Спуск в Бездну», этажи 2–4 (только dev, подключается из abyss_run.gd по run.cfg.mod):
##   poison — ядовитый: у каждого героя таймер яда; кончился — яд убивает; «чистые источники» в лабиринте
##            сбрасывают таймер всем рядом (источник работает, пока герой стоит на месте, и он не атакует)
##   frost  — холодный: полоска обморожения растёт вдали от союзников и тепла; полная — герой заморожен,
##            отогревают союзники. Соло: только штраф скорости и отката, пока не у костра/жаровни
##   vampire— вампирский: твари встают второй раз (не у освящённой плиты); босс склепа неуязвим, пока два героя
##            одновременно не стоят на рычагах-плитах (соло — один рычаг)
## Всё считает хост. Состояние героев — в словарях по ссылке на героя; в ядро выходит через
## Hero.ab_move / ab_cd / ab_frozen / ab_noatk (game.gd). Баланс — константы K ниже, тюнить по плейтесту.

const AbyssScript = preload("res://scripts/abyss.gd")

const K := {
	"poison_time": 180.0,      # секунд до смертельного яда
	"poison_dps": 0.12,        # доля макс. HP в секунду, когда время вышло
	"src_uses": 2,             # сколько раз источник работает
	"src_count": 3,
	"src_r": 90.0,             # встать так близко
	"src_heal_r": 300.0,       # всех в таком радиусе очищает
	"src_channel": 2.0,        # секунд стоять на месте
	"cold_rate": 5.0,          # %/с вдали от группы
	"cold_cool": 14.0,         # %/с рядом с союзником или теплом
	"cold_ally_r": 380.0,
	"warm_r": 230.0,
	"brazier_count": 4,
	"brazier_light_r": 80.0,
	"thaw_time": 3.0,          # секунд рядом с союзником, чтобы отогреть
	"thaw_failsafe": 14.0,     # все заморожены — оттаивают сами
	"solo_slow": -0.2, "solo_cd": 1.25,
	"coop_slow": -0.3, "coop_cd": 1.4,   # при полной полоске
	"revive_chance": 0.35, "revive_delay": 2.5, "revive_hp": 0.5,
	"plate_r": 150.0, "plate_count": 3, "lever_r": 70.0,
	"regen_pct": 0.015,        # регенерация вампирских тварей, доля макс. HP в секунду
}

var run                       # abyss_run.gd
var g
var mod := ""
var st := {}                  # состояние героев: hero -> словарь
var spots: Array = []         # [{p, kind, uses, lit...}]
var pending: Array = []       # вторая жизнь: [{t, u}]
var open_crypt := false
var fx_t := 0.0
var say_t := 0.0
var remote := {}              # у гостя: слот -> полоски из снимка


func _init(r) -> void:
	run = r
	g = r.g


func on_floor_start(_floor: int) -> void:
	mod = String(run.cfg.get("mod", ""))
	st.clear()
	spots.clear()
	pending.clear()
	open_crypt = false
	if not run.is_host() or mod == "":
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = run.seed * 13 + run.floor
	var d: Dictionary = run.data
	match mod:
		"poison":
			var pts: Array = AbyssScript.pick_cells(d, int(K.src_count), "dead_end", rng)
			if pts.size() < int(K.src_count):
				pts += AbyssScript.pick_cells(d, int(K.src_count) - pts.size(), "room", rng)
			for p in pts:
				spots.append({"p": p, "kind": "source", "uses": int(K.src_uses)})
		"frost":
			for p in AbyssScript.pick_cells(d, int(K.brazier_count), "any", rng):
				spots.append({"p": p, "kind": "brazier", "lit": false, "prog": 0.0})
		"vampire":
			for p in AbyssScript.pick_cells(d, int(K.plate_count), "dead_end", rng):
				spots.append({"p": p, "kind": "plate"})
			for p in AbyssScript.pick_cells(d, 2, "empty_room", rng):
				spots.append({"p": p, "kind": "lever", "on": false})
			g.announce("Склеп закрыт. Двое на рычагах откроют его, плиты не дают тварям встать.")
	for h in g.heroes:
		_hero(h)
	_debug()


## Отладка (dev): -- --abyss-at=spot ставит героя у первой точки этажа (источник, жаровня, плита); --abyss-poison=N — таймер яда.
func _debug() -> void:
	for ar in OS.get_cmdline_user_args():
		if ar == "--abyss-at=spot" and not spots.is_empty():
			for h in g.heroes:
				h.pos = spots[0].p + Vector2(40, 0)
		elif ar.begins_with("--abyss-poison="):
			for h in g.heroes:
				_hero(h).poison = float(ar.substr(15))


func on_floor_end(_floor: int) -> void:
	for h in g.heroes:
		_clear(h)
	st.clear()
	spots.clear()


func _hero(h) -> Dictionary:
	if not st.has(h):
		st[h] = {"poison": float(K.poison_time), "cold": 0.0, "chan": 0.0, "thaw": 0.0, "frozen_t": 0.0, "warn": 3}
	return st[h]


func _clear(h) -> void:
	h.ab_move = 0.0
	h.ab_cd = 1.0
	h.ab_frozen = false
	h.ab_noatk = false


## Снимок для гостей: точки [i16 x, i16 y, u8 вид<<4|состояние] и полоски героев [slot, яд 0..255, холод 0..100, флаги, скорость i8 %].
func net_write(b: StreamPeerBuffer) -> void:
	b.put_u8(spots.size())
	for sp in spots:
		b.put_16(int(round(sp.p.x)))
		b.put_16(int(round(sp.p.y)))
		var kc := 1
		var fl := 0
		match String(sp.kind):
			"source":
				kc = 1
				fl = int(sp.uses)
			"brazier":
				kc = 2
				fl = 1 if sp.lit else 0
			"plate":
				kc = 3
			"lever":
				kc = 4
				fl = 1 if sp.on else 0
		b.put_u8((kc << 4) | fl)
	b.put_u8(st.size())
	for h in st:
		var s: Dictionary = st[h]
		b.put_u8(h.slot)
		b.put_u8(int(clampf(s.poison / float(K.poison_time), 0.0, 1.0) * 255.0))
		b.put_u8(int(clampf(s.cold, 0.0, 100.0)))
		b.put_u8((1 if s.frozen_t > 0.0 else 0) | (2 if open_crypt else 0))
		b.put_8(int(round(h.ab_move * 100.0)))


func net_read(b: StreamPeerBuffer) -> void:
	var n := b.get_u8()
	var sp_new: Array = []
	for i in n:
		var x := b.get_16()
		var y := b.get_16()
		var c := b.get_u8()
		var kc := c >> 4
		var fl := c & 15
		var e := {"p": Vector2(x, y)}
		match kc:
			1:
				e.kind = "source"
				e.uses = fl
			2:
				e.kind = "brazier"
				e.lit = fl == 1
			3:
				e.kind = "plate"
			_:
				e.kind = "lever"
				e.on = fl == 1
		sp_new.append(e)
	var k := b.get_u8()
	remote.clear()
	for i in k:
		var slot := b.get_u8()
		var pz := b.get_u8()
		var cd := b.get_u8()
		var fl2 := b.get_u8()
		var mv := b.get_8()
		remote[slot] = {"poison": float(pz) / 255.0 * float(K.poison_time), "cold": float(cd), "frozen": (fl2 & 1) != 0, "open": (fl2 & 2) != 0}
		var h = g.hero_by_slot.get(slot)
		if h != null and h != g.local_hero():
			pass
		elif h != null:
			h.ab_move = float(mv) / 100.0
			h.ab_frozen = (fl2 & 1) != 0
	if not run.is_host():
		mod = String(run.cfg.get("mod", ""))
		spots = sp_new
		fx_t -= 0.05
		if fx_t <= 0.0:
			fx_t = 0.8
			for sp in spots:
				_marker(sp)


## Данные для полоски HUD локального героя.
func hud_info(slot: int) -> Dictionary:
	var s: Dictionary = {}
	var open := open_crypt
	if run.is_host():
		var h = g.hero_by_slot.get(slot)
		if h != null and st.has(h):
			var hs: Dictionary = st[h]
			s = {"poison": hs.poison, "cold": hs.cold, "frozen": hs.frozen_t > 0.0}
	elif remote.has(slot):
		s = remote[slot]
		open = bool(s.open)
	if s.is_empty():
		return {}
	match mod:
		"poison":
			return {"kind": "poison", "secs": s.poison, "frac": s.poison / float(K.poison_time)}
		"frost":
			if g.n_players() <= 1:
				return {}
			return {"kind": "frost", "frac": s.cold / 100.0, "frozen": s.frozen}
		"vampire":
			return {"kind": "vampire", "open": open}
	return {}


## Иконки у рамки героя (дебафы этажей): [[id, осталось с | -1], …]. Только хост; гость берёт из снимка.
func hero_effects(h) -> Array:
	var out: Array = []
	if not st.has(h):
		return out
	var s: Dictionary = st[h]
	match mod:
		"poison":
			if s.poison < 60.0:
				out.append(["poison", maxf(s.poison, 0.0) if s.poison > 0.0 else -1.0])
		"frost":
			if s.frozen_t > 0.0:
				out.append(["frozen", -1.0])
			elif h.ab_move < -0.01 or h.ab_cd > 1.01:
				out.append(["cold", -1.0])
	return out


func effect_info(h, id: String, info: Dictionary, L: Array) -> void:
	info.kind = "debuff"
	match id:
		"poison":
			info.name = "Яд"
			info.icon = "fx_poison"
			info.col = Color(0.55, 0.95, 0.25)
			var left: float = _hero(h).poison if st.has(h) else 0.0
			if left > 0.0:
				L.append("Когда время выйдет, яд начнёт убивать: %d%% здоровья в секунду" % int(float(K.poison_dps) * 100.0))
				L.append("Чуть слабее скорость, пока яда мало")
				info.until = "Найдите чистый источник: постойте рядом 2 с на месте"
			else:
				L.append("Яд убивает! Теряешь %d%% здоровья в секунду" % int(float(K.poison_dps) * 100.0))
				info.until = "Скорее к чистому источнику"
		"cold":
			info.name = "Холод"
			info.icon = "fx_cold"
			info.col = Color(0.6, 0.85, 1.0)
			L.append("Скорость %d%%" % int(round(h.ab_move * 100.0)))
			L.append("Умения откатываются на %d%% дольше" % int(round((h.ab_cd - 1.0) * 100.0)))
			if g.n_players() > 1:
				L.append("Полоска обморожения растёт вдали от союзников и огня. Заполнится — заморозит")
			info.until = "Встаньте у костра, жаровни или рядом с союзником"
		_:
			info.name = "Заморожен"
			info.icon = "fx_frozen"
			info.col = Color(0.7, 0.9, 1.0)
			L.append("Не двигаешься, не бьёшь и не колдуешь")
			info.until = "Союзник должен постоять рядом ~%d с" % int(K.thaw_time)


## Для 3D: уровень холода героя 0..1 (1 — заморожен) и вид яда.
func frost_level(h) -> float:
	if mod != "frost":
		return 0.0
	if run.is_host():
		if not st.has(h):
			return 0.0
		var s: Dictionary = st[h]
		if s.frozen_t > 0.0:
			return 1.0
		return clampf(s.cold / 100.0, 0.0, 0.95) if g.n_players() > 1 else (0.5 if h.ab_move < -0.01 else 0.0)
	var r: Dictionary = remote.get(h.slot, {})
	if r.is_empty():
		return 0.0
	return 1.0 if r.frozen else clampf(r.cold / 100.0, 0.0, 0.95)


func on_hero_revived(h) -> void:
	var s := _hero(h)
	s.poison = float(K.poison_time) * 0.5
	s.cold = 0.0
	s.frozen_t = 0.0
	_clear(h)


func on_hero_died(h) -> void:
	_clear(h)


func _dead_t(h) -> float:
	g.use_hero(h)
	var t: float = g.hero_dead
	return t


func tick(delta: float) -> void:
	if not run.is_host():
		return
	_boss(delta)
	if mod == "":
		return
	fx_t -= delta
	say_t -= delta
	var live: Array = []
	for h in g.heroes:
		if h.online and _dead_t(h) <= 0.0:
			live.append(h)
	g.use_hero(g.local_hero())
	match mod:
		"poison":
			_poison(live, delta)
		"frost":
			_frost(live, delta)
		"vampire":
			_vampire(live, delta)
	if fx_t <= 0.0:
		fx_t = 0.8
		for s in spots:
			_marker(s)
	_pending(delta)


func _marker(s: Dictionary) -> void:
	var col := Color(0.4, 0.8, 1.0)
	var r := 60.0
	match String(s.kind):
		"source":
			col = Color(0.4, 0.85, 1.0) if int(s.uses) > 0 else Color(0.35, 0.4, 0.4)
		"brazier":
			col = Color(1.0, 0.6, 0.2) if s.lit else Color(0.5, 0.5, 0.6)
			r = float(K.warm_r) if s.lit else 40.0
		"plate":
			col = Color(1.0, 0.9, 0.4)
			r = float(K.plate_r)
		"lever":
			col = Color(1.0, 0.95, 0.5) if s.on else Color(0.8, 0.3, 0.3)
	g.fx.append({"type": "ring", "p": s.p, "r": r, "t": 0.9, "max": 0.9, "col": col})


func _near(h, p: Vector2, r: float) -> bool:
	return h.pos.distance_to(p) <= r


## Ядовитый этаж.
func _poison(live: Array, delta: float) -> void:
	for h in live:
		var s := _hero(h)
		var chan := false
		var ss: Dictionary = {}
		if h.mv.length() < 0.05:
			for sp in spots:
				if int(sp.uses) > 0 and _near(h, sp.p, float(K.src_r)):
					ss = sp
					break
		if not ss.is_empty():
			chan = true
			s.chan += delta
			if s.chan >= float(K.src_channel):
				s.chan = 0.0
				ss.uses = int(ss.uses) - 1
				for o in live:
					if _near(o, ss.p, float(K.src_heal_r)):
						_hero(o).poison = float(K.poison_time)
						_hero(o).warn = 3
						g.add_text(o.pos + Vector2(0, -40), "яд снят", Color(0.5, 1.0, 0.6))
				g.fx.append({"type": "ring", "p": ss.p, "r": float(K.src_heal_r), "t": 0.8, "max": 0.8, "col": Color(0.5, 1.0, 0.8)})
		else:
			s.chan = 0.0
		h.ab_noatk = chan
		s.poison = max(s.poison - delta, 0.0)
		if s.poison <= 0.0:
			g.use_hero(h)
			g.hero_take_damage(g.d.max_hp * float(K.poison_dps) * delta, true)
			if say_t <= 0.0:
				g.add_text(h.pos + Vector2(0, -44), "ЯД!", Color(0.5, 1.0, 0.2))
		else:
			var t: float = s.poison
			if say_t <= 0.0 and t < 60.0:
				g.add_text(h.pos + Vector2(0, -44), "яд %d с" % int(t), Color(0.55, 1.0, 0.35))
			if (t < 60.0 and s.warn >= 3) or (t < 30.0 and s.warn >= 2) or (t < 10.0 and s.warn >= 1):
				s.warn -= 1
				g.use_hero(h)
				g.announce("Яд: осталось %d с! Найдите чистый источник" % int(t))
		h.ab_move = -0.1 * (1.0 - clampf(s.poison / 60.0, 0.0, 1.0))   # слабость перед концом
		g.use_hero(g.local_hero())
	if say_t <= 0.0:
		say_t = 1.0


## Холодный этаж.
func _frost(live: Array, delta: float) -> void:
	var solo: bool = g.n_players() <= 1
	# жаровни: зажигаются, если постоять рядом
	for sp in spots:
		if sp.lit:
			continue
		var held := false
		for h in live:
			if _near(h, sp.p, float(K.brazier_light_r)):
				held = true
		sp.prog = (sp.prog + delta) if held else max(sp.prog - delta, 0.0)
		if sp.prog >= 2.0:
			sp.lit = true
			g.announce("Жаровня горит: рядом тепло")
	var warm: Array = [run.data.fire]
	for sp in spots:
		if sp.lit:
			warm.append(sp.p)
	var all_frozen := not live.is_empty()
	for h in live:
		var s := _hero(h)
		var in_warm := false
		for w in warm:
			if _near(h, w, float(K.warm_r)):
				in_warm = true
		var ally_near := false
		for o in live:
			if o != h and _near(o, h.pos, float(K.cold_ally_r)):
				ally_near = true
		if s.frozen_t > 0.0:
			# заморожен: отогревает союзник рядом (или сам тепло, или по таймеру)
			s.frozen_t += delta
			var helper := false
			for o in live:
				if o != h and not _hero(o).frozen_t > 0.0 and _near(o, h.pos, 130.0):
					helper = true
			if helper or in_warm:
				s.thaw += delta
			if s.thaw >= float(K.thaw_time) or s.frozen_t >= float(K.thaw_failsafe) and not helper:
				s.frozen_t = 0.0
				s.thaw = 0.0
				s.cold = 40.0
				g.add_text(h.pos + Vector2(0, -40), "отогрет", Color(1.0, 0.8, 0.5))
			h.ab_frozen = true
			h.ab_move = 0.0
			h.ab_cd = 1.0
			continue
		all_frozen = false
		h.ab_frozen = false
		if solo:
			h.ab_move = 0.0 if in_warm else float(K.solo_slow)
			h.ab_cd = 1.0 if in_warm else float(K.solo_cd)
			continue
		var safe: bool = in_warm or ally_near
		s.cold = clampf(s.cold + (-float(K.cold_cool) if safe else float(K.cold_rate)) * delta, 0.0, 100.0)
		var k: float = s.cold / 100.0
		h.ab_move = float(K.coop_slow) * k
		h.ab_cd = 1.0 + (float(K.coop_cd) - 1.0) * k
		if s.cold >= 100.0:
			s.frozen_t = 0.01
			s.thaw = 0.0
			g.add_text(h.pos + Vector2(0, -44), "заморожен!", Color(0.6, 0.85, 1.0))
			g.announce("Смотритель заморожен — отогрейте его, встав рядом")
		elif say_t <= 0.0 and s.cold > 70.0:
			g.add_text(h.pos + Vector2(0, -44), "холод %d%%" % int(s.cold), Color(0.6, 0.85, 1.0))
	if all_frozen:
		pass   # аварийное оттаивание по frozen_t выше
	if say_t <= 0.0:
		say_t = 1.5


## Вампирский этаж.
func _vampire(live: Array, delta: float) -> void:
	var on := 0
	var levers := 0
	for sp in spots:
		if sp.kind != "lever":
			continue
		levers += 1
		var held := false
		for h in live:
			if _near(h, sp.p, float(K.lever_r)):
				held = true
		sp.on = held
		if held:
			on += 1
	var need: int = 2 if g.n_players() > 1 and levers >= 2 else 1
	if not open_crypt and on >= need:
		open_crypt = true
		g.announce("Склеп открыт! Босс уязвим")
	for u in g.enemies:
		if u.ally or u.hp <= 0.0:
			continue
		if u.tag == "key_boss" and not open_crypt:
			u.hp = u.max_hp
			u.inv_t = 0.0
		elif not u.boss and u.hp < u.max_hp:
			u.hp = min(u.max_hp, u.hp + u.max_hp * float(K.regen_pct) * delta)


func on_enemy_killed(u) -> void:
	if mod != "vampire" or u.ally or u.boss or u.tag != "":
		return
	if randf() > float(K.revive_chance):
		return
	for sp in spots:
		if sp.kind == "plate" and u.pos.distance_to(sp.p) <= float(K.plate_r):
			g.add_text(u.pos + Vector2(0, -30), "не встанет", Color(1.0, 0.9, 0.5))
			return
	pending.append({"t": float(K.revive_delay), "u": u})
	g.fx.append({"type": "ring", "p": u.pos, "r": 50.0, "t": 0.8, "max": 0.8, "col": Color(0.8, 0.1, 0.2)})


func _pending(delta: float) -> void:
	for e in pending.duplicate():
		e.t -= delta
		if e.t > 0.0:
			continue
		pending.erase(e)
		var o = e.u
		var n = g.make_dun_unit(o.kind, o.pos, run._rc())
		n.tag = "revived"
		n.tier = o.tier
		n.max_hp = o.max_hp
		n.hp = o.max_hp * float(K.revive_hp)
		n.damage = o.damage
		n.gold = o.gold / 2
		n.xp = o.xp / 2
		n.wing = false
		n.aggro = true
		g.add_text(n.pos + Vector2(0, -30), "встаёт!", Color(0.9, 0.2, 0.3))


## Страж ключа (босс этажа): зрелищные умения по теме этажа. Каждое — предупреждающее кольцо, через паузу удар.
## Этаж 1: «Раскол» (круг у босса, потом кольцо волны); 2: ядовитые лужи под героями (отнимают время яда);
## 3: ледяная буря (круг, +обморожение); 4: кровавая жатва (круг, босс лечится). Плюс призыв свиты.
var tele: Array = []          # [{t, p, r, kind, dmg}]
var boss_cd := 4.0
var summon_cd := 12.0

const BOSS := {
	1: {"cd": 6.0, "r": 230.0, "warn": 1.3, "dmg": 2.2, "col": Color(1.0, 0.75, 0.3)},
	2: {"cd": 5.0, "r": 150.0, "warn": 1.2, "dmg": 2.0, "col": Color(0.55, 1.0, 0.25)},
	3: {"cd": 5.5, "r": 300.0, "warn": 1.4, "dmg": 2.2, "col": Color(0.55, 0.85, 1.0)},
	4: {"cd": 5.5, "r": 260.0, "warn": 1.3, "dmg": 2.4, "col": Color(0.95, 0.15, 0.25)},
}


func _key_boss():
	for u in g.enemies:
		if u.tag == "key_boss" and u.hp > 0.0:
			return u
	return null


func _boss(delta: float) -> void:
	var cfgb: Dictionary = BOSS.get(run.floor, {})
	if cfgb.is_empty():
		return
	var u = _key_boss()
	# удары, уже объявленные
	for e in tele.duplicate():
		e.t -= delta
		if e.t > 0.0:
			continue
		tele.erase(e)
		_boom(e, cfgb)
	if u == null:
		tele.clear()
		return
	if u.stun_t > 0.0:
		return
	var near: Array = []
	for h in g.heroes:
		if h.online and h.pos.distance_to(u.pos) < 750.0 and _dead_t(h) <= 0.0:
			near.append(h)
	g.use_hero(g.local_hero())
	if near.is_empty():
		return
	boss_cd -= delta
	summon_cd -= delta
	if boss_cd <= 0.0:
		boss_cd = float(cfgb.cd)
		var col: Color = cfgb.col
		if run.floor == 2:
			for h in near:
				_tele(h.pos, cfgb, "pool")
		else:
			_tele(u.pos, cfgb, "burst")
		g.announce("%s готовит удар!" % String(run.cfg.get("key_boss", {}).get("name", "Страж")))
	if summon_cd <= 0.0 and g.enemies.size() < 70:
		summon_cd = 14.0
		var rc: Dictionary = run._rc()
		for k in 3:
			var a := TAU * k / 3.0
			g.make_dun_unit("melee", AbyssScript.push_out(run.data, u.pos + Vector2(cos(a), sin(a)) * 110.0, 20.0), rc).aggro = true
		g.fx.append({"type": "ring", "p": u.pos, "r": 170.0, "t": 0.7, "max": 0.7, "col": cfgb.col})


func _tele(p: Vector2, cfgb: Dictionary, kind: String) -> void:
	tele.append({"t": float(cfgb.warn), "p": p, "r": float(cfgb.r), "kind": kind})
	# предупреждение: круг, мигающий до удара
	for k in 3:
		g.fx.append({"type": "ring", "p": p, "r": float(cfgb.r), "t": float(cfgb.warn), "max": float(cfgb.warn), "col": Color(cfgb.col.r, cfgb.col.g, cfgb.col.b, 0.9)})


func _boom(e: Dictionary, cfgb: Dictionary) -> void:
	var u = _key_boss()
	var dmg: float = (u.damage if u != null else 100.0) * float(cfgb.dmg)
	g.fx.append({"type": "ring", "p": e.p, "r": e.r * 1.25, "t": 0.5, "max": 0.5, "col": Color(1, 1, 1)})
	g.fx.append({"type": "ring", "p": e.p, "r": e.r, "t": 0.9, "max": 0.9, "col": cfgb.col})
	g.fx.append({"type": "snd", "id": "roar", "p": e.p, "t": 0.05, "max": 0.05})
	for h in g.heroes:
		if not h.online or h.pos.distance_to(e.p) > e.r or _dead_t(h) > 0.0:
			continue
		g.use_hero(h)
		g.hero_take_damage(dmg)
		var s := _hero(h)
		match run.floor:
			2:
				s.poison = maxf(s.poison - 25.0, 0.0)
				g.add_text(h.pos + Vector2(0, -50), "яд −25 с", Color(0.5, 1.0, 0.2))
			3:
				if g.n_players() > 1:
					s.cold = minf(s.cold + 40.0, 100.0)
				else:
					h.ab_move = minf(h.ab_move, -0.3)
				g.add_text(h.pos + Vector2(0, -50), "холод!", Color(0.6, 0.85, 1.0))
			4:
				if u != null:
					u.hp = minf(u.max_hp, u.hp + u.max_hp * 0.04)
					g.add_text(u.pos + Vector2(0, -50), "пьёт кровь", Color(1.0, 0.3, 0.35))
	g.use_hero(g.local_hero())
