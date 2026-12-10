extends RefCounted
## Этаж 5 «Бездны»: арена и демон (логика хоста). Состояние для гостей лежит в game.arena_* (net/snapshot.gd).
## Демон невидим и неуязвим, пока две жаровни на противоположных краях не горят. Он тушит жаровни,
## ставит ловушки (их разряжают герои) и бьёт огромным сплэшем по ближайшему герою: приманка уводит его от группы.

const AC := Vector2(15000.0, 15000.0)   # автономная арена (?arena); на этаже 5 Бездны центр берётся из генератора
const BITS_ON := 1
const BITS_INV := 2
const BITS_RAGE := 4
const BITS_SPLASH := 8
const BITS_DOUSE := 16

var g
var C: Dictionary
var demon = null
var t := 0.0
var splash_t := 0.0     # до сплэша
var splash_w := 0.0     # замах (>0 — сплэш вот-вот)
var splash_p := Vector2.ZERO
var douse_t := 0.0
var douse_w := 0.0
var douse_i := -1
var trap_t := 0.0
var summon_t := 0.0
var atk_t := 0.0
var done := false
var center := AC
var rad := 680.0
var in_abyss := false   # этаж 5 Бездны: сцену, героев и шаг ведёт abyss_run, мы только бой


func _init(game) -> void:
	g = game
	C = Cfg.load_json("arena")


func brazier_pos(i: int) -> Vector2:
	return center + Vector2.from_angle(TAU * i / 4.0) * rad * 0.88


func start() -> void:
	in_abyss = g.abyss_floor == 5
	center = g.arena_geom()[0]
	rad = g.arena_geom()[1]
	g.arena_on = true
	g.arena_bs = BITS_ON | BITS_INV
	g.arena_traps = []
	g.arena_braz = []
	for i in 4:
		g.arena_braz.append({"pos": brazier_pos(i), "p": 0.0, "lit": false})
	var n: int = g.heroes.size()
	for i in (0 if in_abyss else n):
		var h = g.heroes[i]
		h.pos = center + Vector2((i - (n - 1) * 0.5) * 70.0, rad * 0.5)
		h.dead = 0.0
		h.dark = 0.0
		h.stun_t = 0.0
		h.slow_t = 0.0
		h.checkpoint = h.pos
		g.use_hero(h)
		g.hero_hp = g.d.max_hp
	g.use_hero(g.local_hero())
	if not in_abyss:
		g.enemies.clear()
		g.zones.clear()
	demon = _make_demon()
	g.add_unit(demon, 0)
	t = 0.0
	splash_t = float(C.splash.every)
	douse_t = float(C.douse.first)
	trap_t = float(C.traps.every)
	summon_t = float(C.summon.every)
	var demo := OS.get_environment("ARENA_DEMO")   # кадры для превью: lit — жаровни горят, traps — ловушки, splash — замах
	if demo.contains("show"):   # витрина моделей: демон и свита в ряд, герой далеко за кадром (камера: ARENA_CAM)
		for h in g.heroes:
			h.pos = center + Vector2(0, 600)
		demon.pos = center
		var rc := {"tier_add": 0, "power_mult": 1.0}
		for k in 4:
			var mu = g.make_dun_unit("melee" if k < 2 else "ranged", center + Vector2(-150.0 + 100.0 * k, 130.0), rc)
			mu.aggro = false
	if demo != "":
		for i in 4:
			g.arena_braz[i].lit = demo.contains("lit") and (i % 2 == 0 or demo.contains("all"))
		if demo.contains("traps"):
			for k in 7:
				g.arena_traps.append({"pos": center + Vector2.from_angle(k * 0.9) * (120.0 + 50.0 * k), "kind": k % 2, "arm": 0.0, "dis": 0.0})
		if demo.contains("splash"):
			splash_p = center + Vector2(60, 200)
			splash_w = 60.0
			g.fx.append({"type": "ring", "p": splash_p, "r": float(C.splash.r), "t": 60.0, "max": 60.0, "col": Color(1, 0.3, 0.2)})
		if demo.contains("near"):
			for h in g.heroes:
				h.pos = center + Vector2(0, 170)
			demon.pos = center + Vector2(0, -20)
		if demo.contains("pos"):
			for h in g.heroes:
				h.pos = center + Vector2(0, 260)
			demon.pos = center + Vector2(0, -20)
	g.announce("Арена. Демон невидим: зажгите две жаровни на противоположных краях!")


func _make_demon():
	var bc: Dictionary = C.boss
	var td: Dictionary = g.C_en.tiers[clamp(g.tier + int(C.tier_add), 1, g.C_en.tiers.size()) - 1]
	var u = g.new_unit()
	u.kind = "wave"
	u.boss = true
	u.demon = true
	u.tier = g.tier
	var np: int = g.n_players() - 1
	u.max_hp = td.hp * float(g.C_en.get("hp_scale", 1.0)) * float(bc.hp_mult) * (1.0 + float(C.per_player_hp) * np)
	u.hp = u.max_hp
	u.reduction = td.reduction
	u.mres = td.reduction
	u.damage = td.damage * float(g.C_en.get("damage_scale", 1.0)) * float(bc.dmg_mult) * (1.0 + float(C.per_player_dmg) * np)
	u.range = float(g.C_wv.range) + 10.0
	u.attack_cd = float(bc.atk_cd)
	u.speed = float(g.C_wv.speed) * float(bc.speed_mult)
	u.size = float(bc.size)
	u.gold = int(td.gold * float(bc.gold_mult))
	u.xp = int(td.xp * float(bc.xp_mult))
	u.pos = center
	u.aggro = true
	return u


func inv() -> bool:
	return (g.arena_bs & BITS_INV) != 0


## Невидимость спадает, пока горят две жаровни напротив друг друга (0–2 или 1–3).
func revealed() -> bool:
	var b: Array = g.arena_braz
	return (b[0].lit and b[2].lit) or (b[1].lit and b[3].lit)


## Автономный шаг (?arena): герои и враги, потом бой.
func step(delta: float) -> void:
	if done:
		return
	g.read_local_input()
	for h in g.heroes:
		g.use_hero(h)
		g.update_hero(delta)
	g.use_hero(g.local_hero())
	g.update_enemies(delta)
	g.use_hero(g.local_hero())
	fight(delta)


## Бой арены; на этаже 5 Бездны героев и врагов уже провёл abyss_run.step, зовём из хука tick.
func fight(delta: float) -> void:
	if done:
		return
	t += delta
	for h in g.heroes:
		h.stun_t -= delta
		h.slow_t -= delta
	_braziers(delta)
	_traps(delta)
	var all_out: bool = not g.heroes.is_empty()
	for hh in g.heroes:
		if hh.dead < 9000.0:
			all_out = false
	if all_out and g.respawn_limited():
		done = true
		g.finish("lose", "Все Смотрители пали на арене")
		return
	if demon == null or demon.hp <= 0.0 or not g.enemies.has(demon):
		_won()
		return
	if OS.get_environment("ARENA_DEMO").contains("show"):
		g.arena_bs = BITS_ON | (BITS_INV if OS.get_environment("ARENA_DEMO").contains("inv") else 0)
		return
	var was_inv := inv()
	var rv := revealed()
	var bs := BITS_ON | (BITS_RAGE if demon.hp < demon.max_hp * float(C.boss.rage_hp) else 0)
	if not rv:
		bs |= BITS_INV
	if splash_w > 0.0:
		bs |= BITS_SPLASH
	if douse_w > 0.0:
		bs |= BITS_DOUSE
	g.arena_bs = bs
	if was_inv != inv():
		if inv():
			g.announce("Демон снова невидим!")
		else:
			g.announce("Демон виден: бейте его, пока горят жаровни!")
			g.fx.append({"type": "ring", "p": demon.pos, "r": 200, "t": 0.8, "max": 0.8, "col": Color(1, 0.8, 0.4)})
	if t < float(C.intro) or OS.get_environment("ARENA_DEMO") != "":
		return
	_demon(delta)


func _braziers(delta: float) -> void:
	var lr: float = float(C.light_r)
	for i in 4:
		var b: Dictionary = g.arena_braz[i]
		if b.lit:
			continue
		var near := false
		for h in g.heroes:
			if h.dead <= 0.0 and h.online and h.stun_t <= 0.0 and h.pos.distance_to(b.pos) < lr:
				near = true
		if near:
			b.p = min(b.p + delta / float(C.light_t), 1.0)
			if b.p >= 1.0:
				b.lit = true
				g.fx.append({"type": "ring", "p": b.pos, "r": 120, "t": 0.6, "max": 0.6, "col": Color(1, 0.7, 0.3)})
		else:
			b.p = max(b.p - delta * 0.5, 0.0)


func _traps(delta: float) -> void:
	var tc: Dictionary = C.traps
	for tp in g.arena_traps.duplicate():
		if tp.arm > 0.0:
			tp.arm -= delta
			continue
		var dis := false
		var fired = null
		for h in g.heroes:
			if h.dead > 0.0 or not h.online:
				continue
			var d: float = h.pos.distance_to(tp.pos)
			if d < float(tc.trigger_r):
				fired = h
				break
			if d < float(tc.disarm_r):
				dis = true
		if fired != null:
			g.arena_traps.erase(tp)
			if int(tp.kind) == 0:
				fired.stun_t = float(tc.stun)
				g.add_text(fired.pos + Vector2(0, -34), "оглушён", Color(1, 0.9, 0.4))
			else:
				fired.slow_t = float(tc.slow)
				fired.slow_amt = float(tc.slow_amt)
				g.add_text(fired.pos + Vector2(0, -34), "замедлен", Color(0.5, 0.8, 1))
			g.fx.append({"type": "ring", "p": tp.pos, "r": 70, "t": 0.4, "max": 0.4, "col": Color(1, 0.4, 0.4)})
		elif dis:
			tp.dis += delta
			if tp.dis >= float(tc.disarm_t):
				g.arena_traps.erase(tp)
				g.fx.append({"type": "ring", "p": tp.pos, "r": 50, "t": 0.4, "max": 0.4, "col": Color(0.5, 1, 0.6)})
		else:
			tp.dis = max(tp.dis - delta, 0.0)


func _demon(delta: float) -> void:
	var u = demon
	var bc: Dictionary = C.boss
	var rage: float = float(bc.rage_k) if u.hp < u.max_hp * float(bc.rage_hp) else 1.0
	var invis := inv()
	u.stun_t -= delta
	if u.stun_t > 0.0:
		return
	# сплэш: замах с областью, потом удар (в точку, где стоял ближайший герой)
	if splash_w > 0.0:
		splash_w -= delta
		if splash_w <= 0.0:
			var r: float = float(C.splash.r)
			for h in g.heroes:
				if h.dead <= 0.0 and h.pos.distance_to(splash_p) < r + 14.0:
					g.use_hero(h)
					g.hero_take_damage(g.d.max_hp * float(C.splash.hp_frac))
			g.use_hero(g.local_hero())
			g.fx.append({"type": "impact", "p": splash_p, "k": 1.0, "t": 0.15, "max": 0.15, "col": Color.WHITE})
			splash_t = float(C.splash.every) * rage
	else:
		splash_t -= delta
		if splash_t <= 0.0:
			var th = g.nearest_hero(u.pos, INF)
			if th != null:
				splash_p = th.pos
				splash_w = float(C.splash.wind)
				g.fx.append({"type": "ring", "p": splash_p, "r": float(C.splash.r), "t": splash_w, "max": splash_w, "col": Color(1, 0.3, 0.2)})
	# тушит жаровню
	if douse_w > 0.0:
		douse_w -= delta
		if douse_w <= 0.0:
			var b: Dictionary = g.arena_braz[douse_i]
			var guarded := false
			for h in g.heroes:
				if h.dead <= 0.0 and h.pos.distance_to(b.pos) < float(C.light_r) + 25.0:
					guarded = true
			if guarded:
				u.stun_t = float(C.douse.stun)
				g.announce("Жаровню защитили: демон оглушён!")
				g.fx.append({"type": "ring", "p": u.pos, "r": 160, "t": 0.6, "max": 0.6, "col": Color(0.6, 0.9, 1)})
			else:
				b.lit = false
				b.p = 0.0
				g.announce("Демон потушил жаровню!")
			douse_t = float(C.douse.every) * rage
		else:
			u.pos = g.clamp_walk(u.pos + (g.arena_braz[douse_i].pos - u.pos).normalized() * u.speed * 1.2 * delta, u.size)
			return
	else:
		douse_t -= delta
		if douse_t <= 0.0:
			var lit: Array = []
			for i in 4:
				if g.arena_braz[i].lit:
					lit.append(i)
			if not lit.is_empty():
				douse_i = lit[randi() % lit.size()]
				douse_w = float(C.douse.wind)
				g.fx.append({"type": "ring", "p": g.arena_braz[douse_i].pos, "r": float(C.light_r) + 25.0, "t": douse_w, "max": douse_w, "col": Color(0.4, 0.3, 0.9)})
	# ловушки
	trap_t -= delta
	if trap_t <= 0.0:
		trap_t = float(C.traps.every) * rage
		if g.arena_traps.size() < int(C.traps.cap):
			var th2 = g.nearest_hero(u.pos, INF)
			var base: Vector2 = th2.pos if th2 != null else center
			var p: Vector2 = base + Vector2.from_angle(randf() * TAU) * randf_range(60.0, 200.0)
			p = center + (p - center).limit_length(rad - 40.0)
			g.arena_traps.append({"pos": p, "kind": randi() % 2, "arm": float(C.traps.arm), "dis": 0.0})
	# призыв
	summon_t -= delta
	if summon_t <= 0.0:
		summon_t = float(C.summon.every) * rage
		var alive := 0
		for e in g.enemies:
			if not e.demon and not e.ally:
				alive += 1
		if alive < int(C.summon.cap):
			var rc := {"tier_add": int(C.tier_add), "power_mult": float(C.summon.power_mult)}
			for k in int(C.summon.n):
				var a := TAU * k / float(C.summon.n)
				var mu = g.make_dun_unit("melee", u.pos + Vector2.from_angle(a) * (u.size + 50.0), rc)
				mu.aggro = true
			g.fx.append({"type": "ring", "p": u.pos, "r": 120, "t": 0.5, "max": 0.5, "col": Color(0.6, 0.3, 1)})
	# движение и удар
	var th3 = g.nearest_hero(u.pos, INF)
	if th3 == null:
		return
	var spd: float = u.speed * (float(bc.inv_speed_k) if invis else 1.0)
	var dist: float = u.pos.distance_to(th3.pos) - u.size - 16.0
	if dist > u.range:
		u.pos = g.clamp_walk(u.pos + (th3.pos - u.pos).normalized() * spd * delta, u.size)
	else:
		atk_t -= delta
		if atk_t <= 0.0:
			atk_t = u.attack_cd * rage
			var dmg: float = u.damage
			if invis and randf() < float(bc.crit_chance):
				dmg *= float(bc.crit_mult)
				g.add_text(th3.pos + Vector2(0, -30), "крит!", Color(1, 0.4, 0.3))
			u.cd_left = u.attack_cd
			g.use_hero(th3)
			g.hero_take_damage(dmg)
			g.use_hero(g.local_hero())
			g.fx.append({"type": "impact", "p": th3.pos, "k": 0.5, "t": 0.1, "max": 0.1, "col": Color.WHITE})


func _won() -> void:
	done = true
	g.arena_bs = 0
	g.announce("Владыка Бездны повержен!")
	g.finish("win", "Демон Бездны побеждён")
