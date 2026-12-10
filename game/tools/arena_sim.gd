extends SceneTree
## Безголовый прогон арены Бездны ботами: godot --headless --fixed-fps 30 -s res://tools/arena_sim.gd -- --players=2
## Бот: первый идёт к жаровне 0, второй к жаровне 2; когда демон виден, оба бьют его. Печатает ход боя.
var main
var g
var frames := 0
var entered := false


func _initialize():
	main = load("res://main.tscn").instantiate()
	main.picked_once = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--players="):
			var order: Array = Cfg.load_json("heroes").order
			for i in int(a.substr(10)):
				main.bot_players.append({"slot": i, "key": order[i % order.size()]})
	root.add_child(main)


func _process(delta):
	frames += 1
	g = main.get("game")
	if g == null or g.hud == null:
		return false
	if not entered:
		entered = true
		if "--abyss" in OS.get_cmdline_user_args():
			g.debug_abyss(5)   # этаж 5 каркаса Бездны (модуль abyss_arena)
		else:
			g.enter_arena()
		for h in g.heroes:
			g.use_hero(h)
			g.level = 20
			g.recalc()
			g.hero_hp = g.d.max_hp
		g.use_hero(g.local_hero())
	for h in g.heroes:
		g.use_hero(h)
		h.auto_attack = true
		h.abil.auto_learn()
		var tgt: Vector2 = g.arena.brazier_pos(0 if h.slot % 2 == 0 else 2)
		if g.arena_braz[0 if h.slot % 2 == 0 else 2].lit and g.arena.demon != null:
			tgt = g.arena.demon.pos
		var dd: Vector2 = tgt - h.pos
		h.mv = dd.normalized() if dd.length() > 40.0 else Vector2.ZERO
	g.use_hero(g.local_hero())
	if "--cheat" in OS.get_cmdline_user_args() and frames == 60:
		g.arena.demon.hp = 300.0
		for bb in g.arena_braz:
			bb.lit = true
		for hh in g.heroes:
			hh.hp = 1e6
			hh.d.max_hp = 1e6
	if frames % 150 == 0:
		var dm = g.arena.demon
		print("t=%.0f bs=%d demon=%d/%d traps=%d braz=%s heroes=%s en=%d" % [g.time, g.arena_bs, dm.hp if dm else 0, dm.max_hp if dm else 0, g.arena_traps.size(), g.arena_braz.map(func(b): return "L" if b.lit else "%.1f" % b.p), g.heroes.map(func(h): return "%d/%d%s" % [h.hp, h.d.max_hp, "S" if h.stun_t > 0 else ""]), g.enemies.size()])
	if g.state != "play" or frames > 30 * 240:
		print("END ", g.state, " ", g.end_reason, " t=", int(g.time))
		return true
	return false
