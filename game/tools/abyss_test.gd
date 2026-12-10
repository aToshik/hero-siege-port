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
	quit(1 if bad > 0 else 0)
