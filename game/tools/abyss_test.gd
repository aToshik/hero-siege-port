extends SceneTree
## Проверка генератора Бездны: godot --headless -s res://tools/abyss_test.gd [-- --dump]
const A = preload("res://scripts/abyss.gd")

func _init() -> void:
	var bad := 0
	for f in range(1, 6):
		for sd in 200:
			var d := A.generate(f, sd)
			var w: int = d.w
			var sb := A.block_of(d, d.start)
			var dist := A.field_to(d, sb)
			if not d.arena:
				var tb := A.block_of(d, d.stairs)
				if dist[tb.y * w + tb.x] < 0:
					bad += 1
					print("floor ", f, " seed ", sd, ": лестница недостижима")
				var kb := A.block_of(d, A.rect_center(d, d.key_room))
				if dist[kb.y * w + kb.x] < 0:
					bad += 1
					print("floor ", f, " seed ", sd, ": ключ недостижим")
			for y in w:
				for x in w:
					if (x == 0 or y == 0 or x == w - 1 or y == w - 1) and d.grid[y * w + x] != 0:
						bad += 1
						print("рамка пробита ", f, " ", sd)
	print("проверено, ошибок: ", bad)
	if "--dump" in OS.get_cmdline_user_args():
		for f in range(1, 5):
			var d := A.generate(f, 7)
			print("этаж ", f, " путь ", d.main_path.size(), " тупиков ", d.dead_ends.size(), " ловушек ", d.trap_spots.size())
			var kb := A.block_of(d, A.rect_center(d, d.key_room))
			var sb := A.block_of(d, d.start)
			var tb := A.block_of(d, d.stairs)
			for y in d.w:
				var line := ""
				for x in d.w:
					line += "S" if Vector2i(x, y) == sb else ("L" if Vector2i(x, y) == tb else ("K" if Vector2i(x, y) == kb else ("#" if d.grid[y * d.w + x] == 0 else ".")))
				print(line)
	for ar in OS.get_cmdline_user_args():
		if ar.begins_with("--maps="):
			_maps(ar.substr(7))
	quit(1 if bad > 0 else 0)


func _maps(path: String) -> void:   # карты этажей в PNG
	for f in range(1, 6):
		var d := A.generate(f, 7)
		var k := 14
		var img := Image.create(d.w * k, d.w * k, false, Image.FORMAT_RGB8)
		img.fill(Color(0.06, 0.06, 0.09))
		for y in d.w:
			for x in d.w:
				if d.grid[y * d.w + x] != 0:
					img.fill_rect(Rect2i(x * k, y * k, k, k), Color(0.55, 0.52, 0.45))
		for r in d.rooms:
			var col: Color = {"start": Color(0.9, 0.7, 0.3), "key": Color(0.8, 0.25, 0.25), "stairs": Color(0.3, 0.6, 0.95), "empty": Color(0.65, 0.65, 0.7), "arena": Color(0.45, 0.35, 0.4)}[String(r.kind)]
			img.fill_rect(Rect2i(r.rect.position * k, r.rect.size * k), col)
		for p in d.main_path:
			var b := A.block_of(d, p)
			img.fill_rect(Rect2i(b.x * k + 5, b.y * k + 5, 4, 4), Color(0.2, 0.9, 0.3))
		for p in d.trap_spots:
			var b := A.block_of(d, p)
			img.fill_rect(Rect2i(b.x * k + 4, b.y * k + 4, 6, 6), Color(0.95, 0.5, 0.1))
		img.save_png(path + "/maze_floor%d.png" % f)
