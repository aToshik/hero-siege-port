extends RefCounted
## Ключ от лестницы Бездны (dev): выпадает из босса комнаты ключа, его несут к лестнице.
## Сама механика ключа (носитель, бросок, опыт и золото) — в game.gd (key_*), здесь только связка с этажом.

var run   # abyss_run.gd


func _init(r) -> void:
	run = r


func on_floor_start(_f: int) -> void:
	run.g.key_clear()


func on_floor_end(_f: int) -> void:
	run.g.key_clear()


## Босс комнаты ключа пал: ключ падает на пол, лестница откроется, когда его донесут.
func on_key_boss_down(pos: Vector2) -> bool:
	run.g.key_spawn(pos)
	return true


func tick(_delta: float) -> void:
	var g = run.g
	if not g.key_on or run.stairs_open:
		return
	if g.key_pos.distance_to(run.data.stairs) < float(run.C.get("stairs_r", 110.0)):
		g.key_clear()
		run.unlock_stairs()
