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
		g.abyss_floor = 3
		g.use_hero(h)
		g.recalc()
		g.save_checkpoint()
		before = RunSave.hero_blob(h)
		phase = 1
		main.continue_run()
		frames = 0
		return false
	var h2 = main.game.local_hero()
	var after := RunSave.hero_blob(h2)
	var ok: bool = JSON.stringify(after) == JSON.stringify(before) and main.game.resume_floor == 3
	print("SAVE_TEST ", "OK" if ok else "FAIL", " ", after.level, " ", after.items, " floor=", main.game.resume_floor)
	if not ok:
		print(before, "\n", after)
	RunSave.clear()
	quit(0 if ok else 1)
	return true
