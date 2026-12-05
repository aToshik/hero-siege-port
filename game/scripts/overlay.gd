extends Control
## Полоски здоровья над героем, тварями и гнездом (поверх 3D, в экранных координатах).

var game
var world
var main
var font: Font
var fps_hist: Array = []

func _ready() -> void:
	font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	Prof.begin("overlay"); _d(); Prof.end("overlay")


func _d() -> void:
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
	for h in game.heroes:
		if h.dead <= 0.0:
			var mine: bool = h.slot == game.local_slot
			bar(world.screen_pos(h.pos, 2.6), (64 if mine else 52) * k, h.hp / max(h.d.max_hp, 1.0), Color(0.35, 0.95, 0.4) if mine else Color(0.45, 0.75, 1.0), k)
	if game.storm:
		for ns in game.nests:
			if ns.hp > 0:
				bar(world.screen_pos(ns.pos, 4.2), 140 * k, ns.hp / ns.max_hp, Color(0.8, 0.4, 1.0), k)
	# всплывающие числа (золото, уровень)
	for tx in game.texts:
		var sp: Vector2 = world.screen_pos(tx.p, 2.4)
		var a: float = clamp(tx.t * 2.0, 0.0, 1.0)
		var fs := int(22 * k)
		var w := font.get_string_size(tx.s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string_outline(font, sp - Vector2(w / 2, 0), tx.s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(5 * k), Color(0.1, 0.05, 0.1, a))
		draw_string(font, sp - Vector2(w / 2, 0), tx.s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(tx.c, a))
	if main and main.perf:
		draw_perf()


func draw_perf() -> void:
	var fps := Engine.get_frames_per_second()
	var rs := RenderingServer
	var lines := [
		"FPS %d   кадр %.1f мс" % [fps, 1000.0 / max(fps, 1)],
		"скрипты %.1f мс" % (Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0),
		"вызовов отрисовки %d" % rs.get_rendering_info(rs.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"треугольников %dk" % (rs.get_rendering_info(rs.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000),
		"тварей %d   3D %d%%" % [game.enemies.size(), int(get_viewport().scaling_3d_scale * 100)],
		"экран %dx%d" % [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
	]
	var r := Rect2(12, 112, 250, 18 + lines.size() * 20)
	draw_rect(r, Color(0, 0, 0, 0.6))
	for i in lines.size():
		draw_string(font, Vector2(20, 132 + i * 20), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.7, 1.0, 0.7))


func bar(c: Vector2, w: float, v: float, col: Color, k: float) -> void:
	var hgt := 7.0 * k
	var r := Rect2(c - Vector2(w / 2, hgt / 2), Vector2(w, hgt))
	draw_rect(r.grow(1.5 * k), Color(0.05, 0.03, 0.06, 0.85))
	draw_rect(Rect2(r.position, Vector2(w * clamp(v, 0, 1), hgt)), col)
	draw_rect(Rect2(r.position, Vector2(w * clamp(v, 0, 1), hgt * 0.4)), Color(1, 1, 1, 0.18))
