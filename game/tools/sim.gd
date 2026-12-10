extends SceneTree
## Безголовый прогон забега простым ботом: гоняется за волнами и Вестниками, жмёт умения,
## гранит линзы раз в 30 с (основной стат, каждый третий раз — второй по важности).
## Запуск: godot --headless --fixed-fps 30 -s res://tools/sim.gd -- --flat --hero=signal [--quiet]
## Кооп ботами (без сети): --players=4 или --players=signal,smith,weaver — у каждого свой мост.
## Последняя строка: RESULT … — сводка для таблицы (см. tools/sim_all.sh).
var main
var g
var frames := 0
var last_log := -1
var quiet := false
var casts := [0, 0, 0]
var first_wave_clear := {}
var no_items := false
var want_shop := {}   # slot -> true: боту есть что купить, он идёт к лавке
var shop_trips := 0
var retreat := {}    # slot -> true: отходит в свет от Тьмы
var dark_t := [0.0, 0.0, 0.0, 0.0, 0.0]   # секунды на каждом пороге Тьмы (герой 0)
## Сборки бота по основному стату: вещи по порядку (сборка докупает недостающие части).
const BUILDS := {
	"power": ["hp_charm", "life_stone", "vest", "wood_shield", "tower_shield", "cuirass", "gloves", "harpoon_blade", "ring", "gaff", "sail_cloak", "lh_armor", "breakwater", "gather_bell", "lh_heart", "herald_fang"],
	"agility": ["gloves", "cutlass", "harpoon_blade", "boots", "sail_cloak", "breakwater", "vest", "cuirass", "gaff", "herald_fang", "lh_heart", "mist_eye"],
	"radiance": ["lamp", "storm_staff", "vest", "cuirass", "belt", "charm", "dawn_censer", "sail_cloak", "lh_armor", "mist_eye", "lh_heart", "amber_lamp", "gather_bell", "balance_crown"],
}

## Наборы сборок для сравнения (--build=имя): тот же бот, но порядок покупок задан набором, а не основным статом.
const BUILD_SETS := {
	"tank": ["hp_charm", "life_stone", "wood_shield", "tower_shield", "vest", "cuirass", "lh_armor", "gather_bell", "lh_heart", "ankh", "balance_crown"],
	"guard": ["gloves", "hp_charm", "harpoon_blade", "tower_shield", "life_stone", "gaff", "breakwater", "cuirass", "lh_armor", "ankh"],
	"caster": ["scholar_robe", "mage_amulet", "hp_charm", "sage_staff", "vest", "mist_cloak", "dawn_censer", "mist_eye", "lh_armor", "amber_lamp"],
	"striker": ["thin_blades", "ogre_gauntlets", "hunter_bow", "warhammer", "vest", "reaper", "cuirass", "lh_armor", "herald_fang", "lh_heart"],
	"mobile": ["runner_boots", "fire_orb", "mist_charm", "ember_cloak", "gloves", "curse_orb", "vest", "cuirass", "lh_armor", "herald_fang"],
	"sapper": ["belt", "scholar_robe", "hp_charm", "storm_staff", "mage_amulet", "life_stone", "vest", "cuirass", "mist_cloak", "dawn_censer", "mist_eye", "lh_armor"],
	"attack": ["gloves", "cutlass", "harpoon_blade", "boots", "breakwater", "gaff", "sail_cloak", "herald_fang", "lh_heart"],
	"magic": ["lamp", "storm_staff", "charm", "dawn_censer", "mist_eye", "amber_lamp", "lh_heart", "gather_bell"],
	"abyss": ["gloves", "harpoon_blade", "breakwater", "warhammer", "reaper", "abyss_hammer", "lh_armor", "tower_shield", "abyss_plate", "herald_fang", "deep_fang"],
	"mix": ["charm", "hp_charm", "balance_crown", "life_stone", "cuirass", "lh_armor", "mist_eye", "gather_bell", "ankh"],
}
var build_name := ""

func _initialize():
	quiet = "--quiet" in OS.get_cmdline_user_args()
	no_items = "--no-items" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--build="):
			build_name = a.substr(8)
	# --tune=файл.ключ.ключ=число — правка конфига на один прогон (можно несколько)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tune="):
			var kv := a.substr(7).split("=")
			Cfg.overrides[kv[0]] = JSON.parse_string(kv[1])
	main = load("res://main.tscn").instantiate()
	main.picked_once = true  # без экрана выбора героя
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--players="):
			var v := a.substr(10)
			var keys: Array = []
			if v.is_valid_int():
				var order: Array = Cfg.load_json("heroes").order
				for i in int(v):
					keys.append(order[i % order.size()])
			else:
				keys = Array(v.split(","))
			for i in min(keys.size(), 4):
				main.bot_players.append({"slot": i, "key": keys[i]})
	root.add_child(main)

func _process(delta):
	frames += 1
	if frames > 30 * 1300:
		print("RESULT ERROR: забег не запустился или завис")
		return true
	g = main.get("game")
	if g == null or g.hud == null:
		return false
	g.auto_learn = true
	g.hud.auto_attack = true   # бот не жмёт кнопку атаки: бьёт сам
	for hh in g.heroes:
		hh.auto_attack = true
	for h in g.heroes:
		g.use_hero(h)
		h.abil.auto_learn()
		bot(h)
	g.use_hero(g.local_hero())
	if OS.get_environment("SHDBG") != "" and frames % 60 == 0:
		for u in g.enemies:
			if u.kind == "shadow":
				print("t=%.0f shadow hp=%d/%d pos=%s exposed=%s hero hp=%d/%d dead=%.0f braz=%s light=%d" % [g.time, u.hp, u.max_hp, u.pos.round(), g.shadow_exposed(u), g.heroes[0].hp, g.heroes[0].d.max_hp, g.heroes[0].dead, g.brazier_t[0], g.light])
	if g.state == "play":
		dark_t[g.dark_level(g.heroes[0])] += delta
	var m := int(g.time)
	if m % 30 == 0 and m != last_log:
		last_log = m
		for h in g.heroes:
			g.use_hero(h)
			var main_stat: String = g.C_hero.main_stat
			bot_spend(main_stat)
		g.use_hero(g.local_hero())
		if not quiet:
			print("%s tier=%d wave=%d lvl=%d earned=%d gold=%d stats=%s want=%s pos=%s light=%d enemies=%d kills=%d deaths=%d hp=%d/%d dmg=%.1f amp=%.2f nest=%d" % [g.fmt_time(g.time), g.tier, g.wave_n, g.level, g.H.earned, g.gold, g.stats, want_shop, g.hero_pos.round(), g.light, g.enemies.size(), g.kills, g.deaths, g.hero_hp, g.d.max_hp, g.d.damage, g.d.spell_amp, g.nest.hp])
	if g.state != "play" or frames > 30 * 1200:
		if not quiet:
			print("END: ", g.state, " ", g.end_reason, " at ", g.fmt_time(g.time), " light_dmg=", g.light_dmg_by_kind, " hero_dmg=", g.hero_dmg_by_kind)
		if g.heroes.size() > 1:
			for h in g.heroes:
				print("HERO slot=%d %s lvl=%d gold=%d deaths=%d stats=%s" % [h.slot, h.key, h.level, h.gold, h.deaths, h.stats])
		print("RESULT hero=%s players=%d state=%s time=%s light=%d lvl=%d kills=%d deaths=%d earned=%d amber=%d items=%s lenses=%d shop_trips=%d casts=%s stats=%s dark=%s" % [g.hero_key, g.heroes.size(), g.state, g.fmt_time(g.time), g.light, g.level, g.kills, g.deaths, g.H.earned, g.amber, g.items, g.H.lenses, shop_trips, casts, g.stats, dark_t.map(func(x): return int(x))])
		return true
	return false


## Траты бота: вещи по сборке, остаток — в линзы (тоже только в лавке: иначе идёт к ней).
func bot_spend(main_stat: String) -> void:
	if not no_items and bot_shop(main_stat):
		return  # копит на следующую вещь (или уже идёт за ней)
	var second := "power" if main_stat != "power" else "agility"
	if not g.at_shop():
		# за линзами — когда хватает хотя бы на три (дорогу в угол окупает пачка), иначе копит
		if g.gold < g.lens_price() * 3 + int(g.C_lens.price_step) * 3:
			return
		if not want_shop.has(g.H.slot):
			shop_trips += 1
		want_shop[g.H.slot] = true
		return
	# линзы дорожают: берёт, пока хватает (каждая третья — во второй стат)
	while g.facet_preview(main_stat)[0] > 0:
		g.facet(main_stat if g.H.lenses % 3 != 2 else second)


## Лавка бота: покупает вещи по сборке. true — копит на следующую (линзы не берёт).
func bot_shop(main_stat: String) -> bool:
	for id in (BUILD_SETS[build_name] if build_name != "" else BUILDS[main_stat]):
		if g.items.has(id) or _built_into(id):
			continue
		var why: String = g.item_block(id)
		if why == "":
			g.buy_item(id)
			continue
		if why == g.SHOP_FAR:
			if not want_shop.has(g.H.slot):
				shop_trips += 1
			want_shop[g.H.slot] = true   # денег хватает — идёт к лавке (см. bot)
			return true
		if why.begins_with("Нужно") or why.begins_with("Нет"):
			continue  # реликвия без янтаря или слоты кончились — дальше по списку
		return true
	return false


## Вещь уже ушла в сборку, которая есть у героя.
func _built_into(id: String) -> bool:
	for have in g.items:
		if id in _all_parts(have):
			return true
	return false


func _all_parts(id: String) -> Array:
	var r: Array = []
	for p in g.C_items.items[id].get("parts", []):
		r.append(p)
		r.append_array(_all_parts(p))
	return r


func bot(h) -> void:
	var b: int = h.slot
	if g.dungeon:
		var dt: Vector2 = g.DUN_OUT
		if g.dun_cleared < g.DUN_ROOMS:
			var bd := INF
			for u in g.enemies:
				var dd: float = u.pos.distance_to(h.pos)
				if dd < bd:
					bd = dd
					dt = u.pos
			if bd == INF:
				dt = g.dun_boss_pos(g.dun_cleared)
			elif bd < (130.0 if not melee_hero(h) else 40.0):
				dt = h.pos
		var dmv: Vector2 = (dt - h.pos).normalized() if h.pos.distance_to(dt) > 30.0 else Vector2.ZERO
		if h.slot == g.local_slot:
			g.hud.joy_vector = dmv
		else:
			h.mv = dmv
		return
	var target: Vector2 = g.bridge_point(b, g.BRIDGE_START + 130, 0)
	# как живой игрок: сначала гоняется за юнитами волны и вестниками
	var best = null
	for u in g.enemies:
		if u.ally:
			continue
		if u.kind == "wave" or u.kind == "herald":
			if u.bridge == b and (best == null or g.along(u.pos, b) < g.along(best.pos, b)):
				best = u
	var melee: bool = float(g.C_hero.attack_range) < 100
	# в лавку (она в углу площади) — когда мост почти пуст или герой и так у дома (после
	# возрождения или портала), иначе поток тварей проходит к Маяку, пока он ходит
	var on_bridge := 0
	for u in g.enemies:
		if not u.ally and u.bridge == b:
			on_bridge += 1
	var shopping: bool = want_shop.has(h.slot) and h.dead <= 0 and not g.wing_open[b] \
		and (on_bridge < 3 or g.hero_pos.distance_to(g.hero_home()) < 220 or g.at_shop())
	if shopping and g.at_shop():
		# у лавки: докупает по сборке, остаток золота уйдёт в линзы на следующем круге
		want_shop.erase(h.slot)
		bot_spend(String(g.C_hero.main_stat))
		shopping = want_shop.has(h.slot)
	if shopping:
		var sh: Dictionary = g.nearest_shop(g.hero_pos)
		target = sh.pos + (g.hero_pos - sh.pos).normalized() * float(sh.range) * 0.6
		if g.hero_pos.distance_to(sh.pos) > g.hero_home().distance_to(sh.pos) + 200:
			g.recall()   # от дома до лавки ближе: порталом домой, оттуда пешком
	elif best != null:
		target = best.pos - g.BRIDGE_DIRS[b] * (20 if melee else 60)
	elif g.storm:
		target = g.bridge_point(b, g.NEST_DIST - 105, 0)
	# до Шторма не лезет под выстрелы гнезда (как живой игрок, которого гнездо отгоняет)
	var tr: Dictionary = g.C_en.nest.get("turret", {})
	if not g.storm and not tr.is_empty() and not shopping:
		var ns: Dictionary = g.nest
		var safe: float = float(tr.range) + float(ns.size) + 30.0
		if target.distance_to(ns.pos) < safe:
			target = ns.pos + (target - ns.pos).normalized() * safe
	# Крыло за погашенным гнездом: к факелу, потом к костру и стоять, пока не разгорится
	if g.wing_open[b] and not shopping:
		if g.fire[b] >= 1.0:
			target = g.portal_pos(h.slot)
		elif not g.torch_lit[b]:
			target = g.torch_pos(b)
		elif g.shadow_state[b] == 1 and _shadow_far(b):
			target = _shadow_pos(b)   # Тень ушла к Маяку — догнать
		elif g.shadow_state[b] == 1:
			target = g.fire_pos(b) - g.BRIDGE_DIRS[b] * 30.0
		else:
			target = g.fire_pos(b) - g.BRIDGE_DIRS[b] * 30.0
	# Тьма: до Шторма отступает в свет, когда шкала подходит к ударам теней (в Шторм дожимает гнездо)
	if h.dark >= 60.0 and not g.storm and not shopping and not g.wing_open[b]:
		retreat[h.slot] = true
	if retreat.get(h.slot, false):
		if h.dark <= 5.0 or g.storm:
			retreat[h.slot] = false
		else:
			target = g.LH + (g.hero_pos - g.LH).normalized() * g.light_radius() * float(g.C_dark.lit_k) * 0.8
	var off: Vector2 = target - g.hero_pos
	var mv: Vector2 = off.normalized() if off.length() > 10 else Vector2.ZERO
	if h.slot == g.local_slot:
		g.hud.joy_vector = mv
	else:
		h.mv = mv
	# Q и W — сразу, как готовы; ульту бережёт для волны, Вестника, гнезда или спасения
	var big_near := false
	for u in g.enemies:
		if not u.ally and (u.kind == "wave" or u.kind == "herald") and u.pos.distance_to(g.hero_pos) < 260:
			big_near = true
	if g.storm and g.nest.pos.distance_to(g.hero_pos) < 300:
		big_near = true
	for i in 3:
		if i == 2 and not big_near and g.hero_hp > g.d.max_hp * 0.4:
			continue
		# прицел: на ближайшую тварь (мины, луч, дым, рывки идут туда, а не туда, куда смотрит герой)
		var aim_to = null
		var nd := 420.0
		for u in g.enemies:
			if u.ally:
				continue
			var dd: float = u.pos.distance_to(g.hero_pos)
			if dd < nd:
				nd = dd
				aim_to = u.pos - g.hero_pos
		if g.abil.cast(i, true, aim_to):
			casts[i] += 1
	if g.hero_hp < g.d.max_hp * 0.25 and g.abil.hero_zone_mods()[2] == false:
		g.recall()


func _shadow_pos(b: int) -> Vector2:
	for u in g.enemies:
		if u.kind == "shadow" and u.bridge == b:
			return u.pos
	return g.fire_pos(b)


func _shadow_far(b: int) -> bool:
	return _shadow_pos(b).distance_to(g.fire_pos(b)) > 450.0


func melee_hero(_h) -> bool:
	return float(g.C_hero.attack_range) < 100
