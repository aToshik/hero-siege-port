extends RefCounted
## «Спуск в Бездну»: рантайм этажей (живёт в game.abyss_run). Генератор — abyss.gd, отрисовка — world3d.build_abyss.
##
## Этаж грузит и хост, и гость: оба строят один и тот же лабиринт по seed (гость узнаёт этаж и seed из снимка),
## но твари и их спавн только у хоста. Всё работает только в dev (вход из подземелья проверяет is_dev_build).
##
## ТОЧКИ РАСШИРЕНИЯ. Дополнительные модули подхватываются сами, если файл существует, и создаются как
## Script.new(run). Нужные методы определять по желанию, остальные пропускаются:
##   abyss_floors.gd (этажи 2–4), abyss_key.gd (ключ), abyss_traps.gd (ловушки), abyss_arena.gd (этаж 5)
##   on_floor_start(floor) / on_floor_end(floor) — этаж загружен (хост и гость) / покидается
##   on_enemy_killed(u) — убита тварь (только хост); on_hero_died(h) / on_hero_revived(h)
##   on_key_boss_down(pos) -> bool — пал босс комнаты ключа; вернуть true, если модуль сам разбирается с ключом
##                                  (иначе лестница открывается сразу, это заглушка до модуля ключа)
##   tick(delta) — каждый кадр, пока герои на этаже (только хост)
## Данные этажа: run.data (см. abyss.gd), настройки этажа: run.cfg (config/abyss.json, floors[i], cfg.mod — id модификатора).

const AbyssScript = preload("res://scripts/abyss.gd")
const MODULES := ["res://scripts/abyss_floors.gd", "res://scripts/abyss_key.gd", "res://scripts/abyss_traps.gd", "res://scripts/abyss_arena.gd"]

var g                      # game.gd
var C := {}                # config/abyss.json
var floor := 0             # текущий этаж 1..5 (0 — не в Бездне)
var seed := 0              # seed забега в Бездне (этаж = generate(floor, seed))
var data := {}             # данные этажа
var cfg := {}              # настройки этажа
var stairs_open := false   # лестница открыта (ключ найден)
var shop := {}             # лавка этажа у костра
var mods: Array = []
var fields := {}           # блок цели -> поле расстояний (для обхода стен тварями)
var built_id := 0          # растёт при каждой загрузке этажа: world3d перестраивает сцену


func _init(game) -> void:
	g = game
	C = Cfg.load_json("abyss")
	for p in MODULES:
		if ResourceLoader.exists(p):
			var s = load(p)
			if s:
				mods.append(s.new(self))


func hook(name: String, args: Array = []) -> void:
	for m in mods:
		if m.has_method(name):
			m.callv(name, args)


## Снимок: блок этажных модулей (пустой байт-счётчик, если модуля нет).
func net_write(b: StreamPeerBuffer) -> void:
	for m in mods:
		if m.has_method("net_write"):
			m.net_write(b)
			return
	b.put_u8(0)
	b.put_u8(0)


func net_read(b: StreamPeerBuffer) -> void:
	for m in mods:
		if m.has_method("net_read"):
			m.net_read(b)
			return
	var n := b.get_u8()
	b.seek(b.get_position() + n * 5)
	var k := b.get_u8()
	b.seek(b.get_position() + k * 5)


## Для HUD: что показать полоской у героя slot (пустой словарь — ничего).
func hud_info(slot: int) -> Dictionary:
	for m in mods:
		if m.has_method("hud_info"):
			return m.hud_info(slot)
	return {}


func hero_effects(h) -> Array:
	var out: Array = []
	for m in mods:
		if m.has_method("hero_effects"):
			out += m.hero_effects(h)
	return out


func effect_info(h, id: String, info: Dictionary, L: Array) -> void:
	for m in mods:
		if m.has_method("effect_info"):
			m.effect_info(h, id, info, L)


## Модуль этажей (для world3d: точки, холод героя).
func floors_mod():
	for m in mods:
		if m.has_method("frost_level"):
			return m
	return null


func is_host() -> bool:
	return g.net_role != "guest"


## Хост: вход в Бездну (из подземелья, герои уже в режиме dungeon).
func enter(first_floor := 1) -> void:
	seed = randi() % 1000000
	load_floor(first_floor)


func load_floor(f: int) -> void:
	if floor > 0:
		hook("on_floor_end", [floor])
		g.shops.erase(shop)
	floor = clampi(f, 1, AbyssScript.FLOORS)
	g.abyss_floor = floor
	g.dungeon = true
	data = AbyssScript.generate(floor, seed)
	cfg = C.floors[floor - 1]
	stairs_open = false
	fields.clear()
	built_id += 1
	shop = g.add_shop(data.shop, "Лавка у костра", 150.0)
	shop["spot"] = -1
	if is_host():
		g.enemies.clear()
		g.zones.clear()
		g.dun_grace = float(C.get("grace", 4.0))
		var n: int = g.heroes.size()
		for i in n:
			var h = g.heroes[i]
			h.pos = data.start + Vector2(0, (i - (n - 1) * 0.5) * 60.0)
			h.dead = 0.0
			h.dark = 0.0
			h.checkpoint = data.fire
			g.use_hero(h)
			g.hero_hp = g.d.max_hp
		g.use_hero(g.local_hero())
		_spawn_floor()
		g.announce("Спуск в Бездну: этаж %d, %s" % [floor, String(cfg.name)])
	hook("on_floor_start", [floor])


func _rc() -> Dictionary:
	return {"tier_add": int(cfg.tier_add), "power_mult": float(cfg.power_mult), "speed_mult": float(cfg.speed_mult)}


func _spawn_floor() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7 + floor
	var rc := _rc()
	var cm: float = 1.0 + float(g.C_dun.get("mon_count_per_player", 0.0)) * (g.n_players() - 1)
	for r in data.rooms:
		match String(r.kind):
			"empty":
				_pack(r.center, ceili(int(cfg.room_melee) * cm), ceili(int(cfg.room_ranged) * cm), 150.0, rc, rng)
			"stairs":
				_pack(r.center, ceili(2 * cm), 0, 120.0, rc, rng)
			"key":
				_key_boss(r.center, rc, rng)
	if int(cfg.corr_every) > 0:
		var cells: Array = data.corridor.duplicate()
		AbyssScript._shuffle(cells, rng)
		var left: int = cells.size() / int(cfg.corr_every)
		for p in cells:
			if left <= 0:
				break
			if p.distance_to(data.start) < AbyssScript.BLOCK * 6.0:
				continue
			left -= 1
			var np: int = ceili(int(cfg.corr_pack) * cm)
			_pack(p, np, np / 3, 40.0, rc, rng)


func _pack(c: Vector2, melee: int, ranged: int, spread: float, rc: Dictionary, rng: RandomNumberGenerator) -> void:
	for k in melee + ranged:
		var p: Vector2 = AbyssScript.push_out(data, c + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * spread, 20.0)
		g.make_dun_unit("melee" if k < melee else "ranged", p, rc)


## Босс комнаты ключа: обычный «хозяин» (kind wave, видна полоса HP), метка tag = "key_boss".
func _key_boss(c: Vector2, rc: Dictionary, rng: RandomNumberGenerator) -> void:
	var bc: Dictionary = cfg.key_boss
	var tdata: Dictionary = g.C_en.tiers[clampi(g.tier + int(cfg.tier_add), 1, g.C_en.tiers.size()) - 1]
	var np: int = g.n_players() - 1
	var u = g.Unit.new()
	u.kind = "wave"
	u.boss = true
	u.wing = true
	u.tag = "key_boss"
	u.tier = g.tier
	u.max_hp = tdata.hp * float(g.C_en.get("hp_scale", 1.0)) * float(bc.hp_mult) * (1.0 + float(g.C_dun.get("per_player_hp", 0.0)) * np)
	u.hp = u.max_hp
	u.reduction = tdata.reduction
	u.mres = tdata.reduction
	u.damage = tdata.damage * float(g.C_en.get("damage_scale", 1.0)) * float(bc.dmg_mult) * (1.0 + float(g.C_dun.get("per_player_dmg", 0.0)) * np)
	u.range = float(g.C_wv.range) + 6.0
	u.attack_cd = float(g.C_wv.attack_cd)
	u.speed = float(g.C_wv.speed) * 0.9 * float(cfg.speed_mult)
	u.size = float(bc.size)
	u.gold = int(tdata.gold * float(bc.gold_mult))
	u.xp = int(tdata.xp * float(bc.xp_mult))
	u.pos = c
	g.add_unit(u, 0)
	_pack(c, 4, 2, 190.0, rc, rng)


func on_enemy_killed(u) -> void:
	if u.tag == "key_boss":
		var handled := false
		for m in mods:
			if m.has_method("on_key_boss_down") and m.on_key_boss_down(u.pos):
				handled = true
		if not handled:
			unlock_stairs()
	hook("on_enemy_killed", [u])


func unlock_stairs() -> void:
	if stairs_open:
		return
	stairs_open = true
	g.announce("Путь вниз открыт: к лестнице!")


## Шаг этажа (хост): то же, что у подземелья, плюс лестница и модули.
func step(delta: float) -> void:
	g.read_local_input()
	for h in g.heroes:
		g.use_hero(h)
		g.update_hero(delta)
	g.use_hero(g.local_hero())
	if g.dun_grace > 0.0:
		g.dun_grace -= delta
	else:
		g.update_enemies(delta)
	g.use_hero(g.local_hero())
	hook("tick", [delta])
	if stairs_open and floor < AbyssScript.FLOORS:
		var n := 0
		var ok := true
		for h in g.heroes:
			if not h.online or h.dead > 0.0:
				continue
			if h.pos.distance_to(data.stairs) < float(C.get("stairs_r", 110.0)):
				n += 1
			else:
				ok = false
		if ok and n > 0:
			load_floor(floor + 1)


## Круг радиуса r не заходит в стены.
func clamp(p: Vector2, r: float) -> Vector2:
	if data.is_empty():
		return p
	return AbyssScript.push_out(data, p, r)


## Направление твари к цели с обходом стен.
func steer(p: Vector2, tp: Vector2, r: float) -> Vector2:
	if data.is_empty() or AbyssScript.has_los(data, p, tp, r):
		return (tp - p).normalized()
	var tb := AbyssScript.block_of(data, tp)
	var key: int = tb.y * int(data.w) + tb.x
	if not fields.has(key):
		if fields.size() > 48:
			fields.clear()
		fields[key] = AbyssScript.field_to(data, tb)
	var wp: Vector2 = AbyssScript.step_toward(data, fields[key], p)
	return (wp - p).normalized() if wp != p else (tp - p).normalized()
