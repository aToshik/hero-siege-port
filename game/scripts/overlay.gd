extends Control
## Полоски здоровья над героем, тварями и гнездом (поверх 3D, в экранных координатах).

var game
var world
var main
var font: Font
var fps_hist: Array = []
var glyph_warm := 0

func _ready() -> void:
	font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	Prof.begin("overlay.draw")
	_draw_p()
	Prof.end("overlay.draw")


func _draw_p() -> void:
	Prof.begin("overlay"); _d(); Prof.end("overlay")


func _d() -> void:
	if game == null or world == null or world.cam == null:
		return
	var k: float = get_viewport_rect().size.y / 720.0
	var tsec := Time.get_ticks_msec() / 1000.0
	# прогрев глифов всплывающих чисел: первое «+3»/«12!» иначе растеризует буквы прямо в бою (рывок)
	if glyph_warm < 3:
		glyph_warm += 1
		var gfs := int(22 * k)
		var gs := "0123456789+−-!% АБВГДЕЖЗИКЛМНОПРСТУФХЦЧШЭЮЯабвгдежзийклмнопрстуфхцчшщъыьэюя"
		draw_string_outline(font, Vector2(4, 40), gs, HORIZONTAL_ALIGNMENT_LEFT, -1, gfs, int(5 * k), Color(0.1, 0.05, 0.1, 0.01))
		draw_string(font, Vector2(4, 40), gs, HORIZONTAL_ALIGNMENT_LEFT, -1, gfs, Color(1, 1, 1, 0.01))
	if main and main.hud and main.hud.has_method("aim_preview"):
		draw_aim(main.hud.aim_preview(), k)
	for u in game.enemies:
		var h := 2.3 if u.kind != "herald" else 3.4
		if u.kind == "wave":
			h = 2.8
		# метки на земле: союзный морок (зелёный), метка Сигнальщика (красный прицел)
		if u.ally or u.mark_t > 0.0:
			var fp: Vector2 = world.screen_pos(u.pos, 0.05)
			var rr: float = (u.size / 32.0 + 0.35) * 34.0 * k
			ellipse(fp, rr, Color(0.4, 1.0, 0.5, 0.8) if u.ally else Color(1.0, 0.3, 0.25, 0.85), 3.0 * k)
			if u.mark_t > 0.0 and not u.ally:
				var top: Vector2 = world.screen_pos(u.pos, h + 0.7)
				crosshair(top, 9 * k, Color(1.0, 0.35, 0.3))
		var sp: Vector2 = world.screen_pos(u.pos, h)
		var w := (34.0 if u.kind in ["melee", "ranged"] else 54.0) * k
		if u.hp < u.max_hp or u.ally:
			var col := Color(0.85, 0.22, 0.22) if u.kind != "herald" else Color(1.0, 0.35, 0.6)
			if u.ally:
				col = Color(0.35, 0.95, 0.45)
			bar(sp, w, u.hp / u.max_hp, col, k)
		# состояния значками над полоской
		var ix := sp.x - 10 * k
		var iy := sp.y - 12 * k
		if u.stun_t > 0.0:
			for i in 3:
				var a := tsec * 6.0 + TAU * i / 3.0
				draw_circle(Vector2(ix + 10 * k + cos(a) * 9 * k, iy + sin(a) * 3 * k), 2.6 * k, Color(1.0, 0.92, 0.3))
			ix += 22 * k
		if u.slow_t > 0.0:
			draw_circle(Vector2(ix, iy), 5 * k, Color(0.45, 0.7, 1.0, 0.9))
			draw_arc(Vector2(ix, iy), 5 * k, 0, TAU, 12, Color(0.85, 0.95, 1.0), 1.5 * k)
			ix += 14 * k
		if u.burn_t > 0.0:
			var fl := 1.0 + 0.25 * sin(tsec * 18.0 + u.pos.x)
			draw_colored_polygon(PackedVector2Array([Vector2(ix - 5 * k, iy + 5 * k), Vector2(ix + 5 * k, iy + 5 * k), Vector2(ix, iy - 8 * k * fl)]), Color(1.0, 0.5, 0.1))
			draw_circle(Vector2(ix, iy + 2 * k), 2.5 * k, Color(1.0, 0.9, 0.4))
			ix += 14 * k
		if u.taunt_t > 0.0:
			draw_string(font, Vector2(ix - 3 * k, iy + 6 * k), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, int(18 * k), Color(1.0, 0.4, 0.3))
	# стенка Ковальщицы: полоска прочности
	for z in game.zones:
		if z.type == "wall" and z.has("hp"):
			bar(world.screen_pos(z.pos, 2.4), 90 * k, z.hp / max(z.max_hp, 1.0), Color(0.8, 0.82, 0.9), k)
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
	if main and main.is_dev:
		var f := ThemeDB.fallback_font
		draw_string_outline(f, Vector2(get_viewport_rect().size.x / 2 - 18, 14), "DEV", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.8))
		draw_string(f, Vector2(get_viewport_rect().size.x / 2 - 18, 14), "DEV", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.35, 0.3, 0.9))


## Размер кучи wasm (МБ): на iPhone Safari убивает вкладку, когда она слишком раздувается.
func _heap_mb() -> int:
	if OS.has_feature("web"):
		return int(JavaScriptBridge.eval("(window.Module && Module.HEAPU8 ? Module.HEAPU8.length : (window.wasmMemory ? wasmMemory.buffer.byteLength : 0)) / 1048576", true))
	return int(OS.get_static_memory_usage() / 1048576.0)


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
		"память: куча %d МБ  текстуры %d МБ  буферы %d МБ" % [_heap_mb(), int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0), int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0)],
		"узлов %d   объектов %d" % [int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_COUNT))],
	]
	var r := Rect2(12, 112, 360, 18 + lines.size() * 20)
	draw_rect(r, Color(0, 0, 0, 0.6))
	for i in lines.size():
		draw_string(font, Vector2(20, 132 + i * 20), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.7, 1.0, 0.7))


# ================= Индикатор прицела умения (на земле) =================

## Окружность на земле: точки мира → экран.
func ground_circle(c: Vector2, r: float, n := 48) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n + 1:
		var a := TAU * i / n
		pts.append(world.screen_pos(c + Vector2(cos(a), sin(a)) * r, 0.05))
	return pts


func ground_poly(pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(world.screen_pos(p, 0.05))
	return out


func fill_outline(pts: PackedVector2Array, fill: Color, line: Color, w: float) -> void:
	if pts.size() >= 3:
		var poly := pts.duplicate()
		if poly[0].is_equal_approx(poly[poly.size() - 1]):
			poly.remove_at(poly.size() - 1)
		if Geometry2D.triangulate_polygon(poly).size() > 0:
			draw_colored_polygon(poly, fill)
	var closed := pts.duplicate()
	if not closed[0].is_equal_approx(closed[closed.size() - 1]):
		closed.append(closed[0])
	draw_polyline(closed, line, w, true)


## pv из hud.aim_preview(): дальность кругом, а внутри — линия, конус, круг зоны или цель.
func draw_aim(pv: Dictionary, k: float) -> void:
	if pv.is_empty():
		return
	var a: Dictionary = pv.a
	var ab = game.abil
	var hp: Vector2 = game.hero_pos
	var base := Color(0.55, 0.85, 1.0)
	if pv.cancel:
		base = Color(1.0, 0.3, 0.25)
	elif not pv.ready:
		base = Color(0.6, 0.6, 0.65)
	var r: float = ab.aim_range(a)
	var kind: String = pv.kind
	if kind == "":
		r = float(ab.val(a, "radius", r))   # умение вокруг себя: показываем радиус
	fill_outline(ground_circle(hp, r), Color(base, 0.08), Color(base, 0.55), 2.0 * k)
	if pv.off == null:
		return
	var off: Vector2 = pv.off
	var fill := Color(base, 0.38)
	var line := Color(base, 0.95)
	match kind:
		"dir":
			var d := off.normalized()
			var n := Vector2(-d.y, d.x)
			if a.type == "cone":
				var half := deg_to_rad(float(a.get("angle", 35.0)))
				var pts := [hp]
				for i in 17:
					pts.append(hp + d.rotated(-half + 2.0 * half * i / 16.0) * r)
				fill_outline(ground_poly(pts), fill, line, 2.5 * k)
			else:
				var w: float = float(ab.val(a, "width", 40.0)) * 0.5
				var tip: Vector2 = hp + d * r
				var body := tip - d * w * 1.6
				fill_outline(ground_poly([hp + n * w, body + n * w, body + n * w * 1.6, tip, body - n * w * 1.6, body - n * w, hp - n * w]), fill, line, 2.5 * k)
		"point":
			var c: Vector2 = hp + off
			draw_line(world.screen_pos(hp, 0.05), world.screen_pos(c, 0.05), Color(base, 0.5), 2.0 * k, true)
			fill_outline(ground_circle(c, float(ab.val(a, "radius", 100.0)), 40), fill, line, 2.5 * k)
		"unit":
			var p: Vector2 = hp + off
			var t = ab.unit_near(p, r)
			var to: Vector2 = t.pos if t != null else p
			draw_line(world.screen_pos(hp, 0.05), world.screen_pos(to, 0.05), line, 3.0 * k, true)
			if t != null:
				fill_outline(ground_circle(t.pos, t.size + 14.0, 28), fill, line, 3.0 * k)
				crosshair(world.screen_pos(t.pos, 2.0), 10 * k, line)
			else:
				draw_polyline(ground_circle(p, 22.0, 20), Color(base, 0.6), 2.0 * k, true)


func ellipse(c: Vector2, r: float, col: Color, w: float) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var a := TAU * i / 24.0
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * 0.55))
	draw_polyline(pts, col, w, true)


func crosshair(c: Vector2, r: float, col: Color) -> void:
	draw_arc(c, r, 0, TAU, 20, col, 2.0, true)
	draw_line(c - Vector2(r * 1.4, 0), c - Vector2(r * 0.5, 0), col, 2.0)
	draw_line(c + Vector2(r * 0.5, 0), c + Vector2(r * 1.4, 0), col, 2.0)
	draw_line(c - Vector2(0, r * 1.4), c - Vector2(0, r * 0.5), col, 2.0)
	draw_line(c + Vector2(0, r * 0.5), c + Vector2(0, r * 1.4), col, 2.0)


func bar(c: Vector2, w: float, v: float, col: Color, k: float) -> void:
	var hgt := 7.0 * k
	var r := Rect2(c - Vector2(w / 2, hgt / 2), Vector2(w, hgt))
	draw_rect(r.grow(1.5 * k), Color(0.05, 0.03, 0.06, 0.85))
	draw_rect(Rect2(r.position, Vector2(w * clamp(v, 0, 1), hgt)), col)
	draw_rect(Rect2(r.position, Vector2(w * clamp(v, 0, 1), hgt * 0.4)), Color(1, 1, 1, 0.18))
