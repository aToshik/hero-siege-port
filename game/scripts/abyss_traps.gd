extends RefCounted
## Модуль Бездны: ловушки по run.data.trap_spots (подхватывается abyss_run.gd сам).
## Плиты и их срабатывание — game.add_trap / game.step_traps, рисует world3d.update_traps.

var run


func _init(r) -> void:
	run = r


func on_floor_start(_f: int) -> void:
	var g = run.g
	g.traps.clear()
	var spots: Array = run.data.get("trap_spots", [])
	for i in spots.size():
		g.add_trap(spots[i], "stun" if i % 2 == 0 else "slow")


func on_floor_end(_f: int) -> void:
	run.g.traps.clear()


func tick(dt: float) -> void:
	if run.is_host():
		run.g.step_traps(dt)
