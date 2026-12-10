extends SceneTree
## Круг сохранения: прокачиваем героев, пишем чекпоинт, строим новый забег из записи и сверяем.
## Запуск: godot --headless --fixed-fps 30 -s res://tools/save_test.gd
var main
var phase := 0
var before := {}
var frames := 0

func _initialize():
	main = load("res://main.tscn").instantiate()
	main.picked_once = true
	main.flat = true
	main.is_dev = true
	main.hero_key = "smith"
	root.add_child(main)

func _process(_d):
	frames += 1
	if frames < 5 or main.game == null:
		return false
	var g = main.game
	if phase == 0:
		var h = g.local_hero()
		h.level = 7
		h.xp = 55
		h.gold = 321
		h.items = ["hp_charm", "vest"]
		h.lenses = 2
		h.stats.power += 9
		h.abil.points = 3
		g.time = 321.0
		g.wave_n = 4
		g.next_wave_at = 351.0
		g.light = 2500.0
		g.nests[0].hp = 0.0
		g.open_wing(int(g.nests[0].bridge))
		g.use_hero(h)
		g.recalc()
		phase = 9
		frames = 0
		return false
	if phase == 9:
		if frames < 10:
			return false
		var h = g.local_hero()
		before = RunSave.hero_blob(h)
		phase = 1
		main.continue_run()
		frames = 0
		return false
	var h2 = main.game.local_hero()
	var after := RunSave.hero_blob(h2)
	var ok: bool = JSON.stringify(after) == JSON.stringify(before) and main.game.wave_n == 4 and absf(main.game.light - 2500.0) < 1.0 and main.game.time >= 321.0 and main.game.nests[0].hp == 0.0 and main.game.wing_open[0]
	print("SAVE_TEST ", "OK" if ok else "FAIL", " ", after.level, " ", after.items, " wave=", main.game.wave_n, " t=", main.game.time)
	if not ok:
		print(before, "\n", after)
	RunSave.clear()
	quit(0 if ok else 1)
	return true
