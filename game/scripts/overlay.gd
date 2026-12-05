extends Control
## Полоски здоровья над героем, тварями и гнездом (поверх 3D, в экранных координатах).

var game
var world

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	if game == null or world == null or world.cam == null:
		return
	var k: float = get_viewport_rect().size.y / 720.0
	for u in game.enemies:
		if u.hp >= u.max_hp:
			continue
		var h := 2.3 if u.kind != "herald" else 3.4
		if u.kind == "wave":
			h = 2.8
		var w := (34.0 if u.kind in ["melee", "ranged"] else 54.0) * k
		bar(world.screen_pos(u.pos, h), w, u.hp / u.max_hp, Color(0.85, 0.22, 0.22) if u.kind != "herald" else Color(1.0, 0.35, 0.6), k)
	if game.hero_dead <= 0.0:
		bar(world.screen_pos(game.hero_pos, 2.6), 64 * k, game.hero_hp / game.d.max_hp, Color(0.35, 0.95, 0.4), k)
	if game.storm and game.nest.hp > 0:
		bar(world.screen_pos(game.nest.pos, 4.2), 140 * k, game.nest.hp / game.nest.max_hp, Color(0.8, 0.4, 1.0), k)


func bar(c: Vector2, w: float, v: float, col: Color, k: float) -> void:
	var hgt := 7.0 * k
	var r := Rect2(c - Vector2(w / 2, hgt / 2), Vector2(w, hgt))
	draw_rect(r.grow(1.5 * k), Color(0.05, 0.03, 0.06, 0.85))
	draw_rect(Rect2(r.position, Vector2(w * clamp(v, 0, 1), hgt)), col)
	draw_rect(Rect2(r.position, Vector2(w * clamp(v, 0, 1), hgt * 0.4)), Color(1, 1, 1, 0.18))
