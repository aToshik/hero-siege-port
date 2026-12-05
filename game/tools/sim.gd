extends SceneTree
## Безголовый прогон забега простым ботом: гоняется за волнами и Вестниками, жмёт умения,
## гранит линзы раз в 30 с (основной стат, каждый третий раз — второй по важности).
## Запуск: godot --headless --fixed-fps 30 -s res://tools/sim.gd -- --flat --hero=signal [--quiet]
## Последняя строка: RESULT … — сводка для таблицы (см. tools/sim_all.sh).
var main
var g
var frames := 0
var last_log := -1
var quiet := false
var casts := [0, 0, 0]
var first_wave_clear := {}

func _initialize():
	quiet = "--quiet" in OS.get_cmdline_user_args()
	# --tune=файл.ключ.ключ=число — правка конфига на один прогон (можно несколько)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tune="):
			var kv := a.substr(7).split("=")
			Cfg.overrides[kv[0]] = JSON.parse_string(kv[1])
	main = load("res://main.tscn").instantiate()
	main.picked_once = true  # без экрана выбора героя
	root.add_child(main)

func _process(delta):
	frames += 1
	if frames > 30 * 1300:
		print("RESULT ERROR: забег не запустился или завис")
		return true
	g = main.get("game")
	if g == null or g.hud == null:
		return false
	var target := Vector2(420, 300)
	# как живой игрок: сначала гоняется за юнитами волны и вестниками
	var best = null
	for u in g.enemies:
		if u.ally:
			continue
		if u.kind == "wave" or u.kind == "herald":
			if best == null or u.pos.x < best.pos.x:
				best = u
	var melee: bool = float(g.C_hero.attack_range) < 100
	if best != null:
		target = best.pos + Vector2(-20 if melee else -60, 0)
	elif g.storm:
		target = Vector2(1080, 300)
	var off: Vector2 = target - g.hero_pos
	g.hud.joy_vector = off.normalized() if off.length() > 10 else Vector2.ZERO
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
		if g.abil.cast(i, true):
			casts[i] += 1
	if g.hero_hp < g.d.max_hp * 0.25 and g.abil.hero_zone_mods()[2] == false:
		g.recall()
	var m := int(g.time)
	if m % 30 == 0 and m != last_log:
		last_log = m
		var main_stat: String = g.C_hero.main_stat
		var second := "power" if main_stat != "power" else "agility"
		g.facet(main_stat if (m / 30) % 3 != 2 else second)
		if not quiet:
			print("%s tier=%d wave=%d lvl=%d gold=%d stats=%s light=%d enemies=%d kills=%d deaths=%d hp=%d/%d dmg=%.1f amp=%.2f nest=%d" % [g.fmt_time(g.time), g.tier, g.wave_n, g.level, g.gold, g.stats, g.light, g.enemies.size(), g.kills, g.deaths, g.hero_hp, g.d.max_hp, g.d.damage, g.d.spell_amp, g.nest.hp])
	if g.state != "play" or frames > 30 * 1200:
		if not quiet:
			print("END: ", g.state, " ", g.end_reason, " at ", g.fmt_time(g.time), " light_dmg=", g.light_dmg_by_kind, " hero_dmg=", g.hero_dmg_by_kind)
		print("RESULT hero=%s state=%s time=%s light=%d lvl=%d kills=%d deaths=%d casts=%s stats=%s" % [g.hero_key, g.state, g.fmt_time(g.time), g.light, g.level, g.kills, g.deaths, casts, g.stats])
		return true
	return false
