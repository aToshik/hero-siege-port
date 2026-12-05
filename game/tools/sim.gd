extends SceneTree
## Безголовый прогон забега простым ботом: стоит у начала моста, жмёт Вспышку,
## гранит Мощь раз в 30 с. Запуск: godot --headless --fixed-fps 30 -s res://tools/sim.gd
var main
var g
var frames := 0
var last_log := -1

func _initialize():
	main = load("res://main.tscn").instantiate()
	main.picked_once = true  # без экрана выбора героя
	root.add_child(main)

func _process(delta):
	frames += 1
	g = main.game
	if g == null or g.hud == null:
		return false
	var target := Vector2(420, 300)
	# как живой игрок: сначала гоняется за юнитами волны и вестниками
	var best = null
	for u in g.enemies:
		if u.kind == "wave" or u.kind == "herald":
			if best == null or u.pos.x < best.pos.x:
				best = u
	if best != null:
		target = best.pos + Vector2(-60, 0)
	elif g.storm:
		target = Vector2(1080, 300)
	var off: Vector2 = target - g.hero_pos
	g.hud.joy_vector = off.normalized() if off.length() > 10 else Vector2.ZERO
	g.cast_flash()
	if g.hero_hp < g.d.max_hp * 0.25:
		g.recall()
	var m := int(g.time)
	if m % 30 == 0 and m != last_log:
		last_log = m
		g.facet("power" if (m / 30) % 3 != 2 else "agility")
		print("%s tier=%d wave=%d lvl=%d gold=%d stats=%s light=%d enemies=%d kills=%d hp=%d/%d dmg=%.1f nest=%d" % [g.fmt_time(g.time), g.tier, g.wave_n, g.level, g.gold, g.stats, g.light, g.enemies.size(), g.kills, g.hero_hp, g.d.max_hp, g.d.damage, g.nest.hp])
	if g.state != "play":
		print("END: ", g.state, " ", g.end_reason, " at ", g.fmt_time(g.time), " light_dmg=", g.light_dmg_by_kind)
		return true
	return frames > 30 * 1200
