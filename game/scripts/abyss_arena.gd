extends RefCounted
## Этаж 5 «Бездны» (модуль abyss_run): арена и демон. Бой, жаровни и ловушки ведёт arena.gd; тут только хуки каркаса.

var run


func _init(r) -> void:
	run = r


func on_floor_start(f: int) -> void:
	if f == 5 and run.is_host():
		run.g.enter_arena()


func on_floor_end(f: int) -> void:
	if f == 5:
		run.g.arena_on = false
		run.g.arena_bs = 0
		run.g.arena = null


func tick(delta: float) -> void:
	if run.floor == 5 and run.g.arena != null and run.is_host():
		run.g.arena.fight(delta)
