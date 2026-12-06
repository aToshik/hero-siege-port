extends SceneTree
## Сквозная проверка кооператива: несколько процессов игры через релей.
##   node ../relay/local.mjs &
##   godot --headless -s res://tools/net_play.gd -- --flat --role=host --guests=3 --code-file=/tmp/room.txt &
##   godot --headless -s res://tools/net_play.gd -- --flat --role=guest --code-file=/tmp/room.txt   (×3)
## Хост ждёт гостей, запускает бой; все печатают сводку через --secs секунд игры.
var main
var role := "host"
var guests := 1
var code_file := "/tmp/room.txt"
var secs := 40.0
var relay := "ws://127.0.0.1:8787"
var t := 0.0
var joined := false
var printed := false
var mv_t := 0.0
var quit_at := -1.0   # гость: «вылететь» на этой секунде боя (процесс закрывается без прощания)

# Плавность у гостя (микро-фризы): по кадрам сравниваем шаг своего героя с ожидаемым от стика,
# шаг тварей — с их же средним за 6 кадров. «Рывок» — кадр, где шаг отличается больше чем на треть.
var sm_last_us := 0
var sm_hero_prev := Vector2.INF
var sm_hero_n := 0
var sm_hero_bad := 0
var sm_units := {}     # Unit -> [последняя позиция, [скорости за 6 кадров]]
var sm_unit_n := 0
var sm_unit_bad := 0
var sm_frames := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--role="): role = a.substr(7)
		elif a.begins_with("--guests="): guests = int(a.substr(9))
		elif a.begins_with("--code-file="): code_file = a.substr(12)
		elif a.begins_with("--secs="): secs = float(a.substr(7))
		elif a.begins_with("--relay="): relay = a.substr(8)
		elif a.begins_with("--quit-at="): quit_at = float(a.substr(10))
	main = load("res://main.tscn").instantiate()
	root.add_child(main)

var dbg_t := 0
func _process(delta: float) -> bool:
	t = Time.get_ticks_msec() / 1000.0   # реальное время: в меню time_scale = 0
	if int(t) / 3 != dbg_t:
		dbg_t = int(t) / 3
		var sx = main.session
		print("[%s] t=%d status=%s slot=%d players=%d in_game=%s coop=%s gtime=%.1f" % [role, t, sx.status, sx.my_slot, sx.player_count(), sx.in_game, main.coop, main.game.time if main.game else -1.0])
	var s = main.session
	if t > secs + 60.0:
		print("FAIL timeout role=", role, " status=", s.status, " slot=", s.my_slot)
		return true
	if role == "host":
		if not joined:
			s.host(relay, "signal")
			main.lobby.screen = "lobby"
			joined = true
		if s.code() != "" and not FileAccess.file_exists(code_file):
			var f := FileAccess.open(code_file, FileAccess.WRITE)
			f.store_string(s.code())
			f.close()
		if not s.in_game and s.player_count() == guests + 1 and s.can_start():
			s.start()
	else:
		if not joined and FileAccess.file_exists(code_file):
			var c := FileAccess.get_file_as_string(code_file).strip_edges()
			if c.length() == 4:
				s.join(relay, c)
				joined = true
		if s.my_slot > 0 and not s.in_game and not s.slots[s.my_slot].get("ready", false):
			s.pick(["smith", "signal", "weaver"][s.my_slot % 3])
			s.set_ready(true)
	var g = main.game
	if main.coop and g and quit_at > 0.0 and g.time >= quit_at and role != "host":
		var lh = g.local_hero()
		print("CRASH role=%s slot=%d time=%.1f lvl%d gold%d items%s" % [role, main.coop_local, g.time, lh.level, lh.gold, lh.items])
		return true
	if main.coop and g and role != "host" and g.time > 5.0 and not printed:
		measure(g)
	if main.coop and g:
		# гость водит своего героя по кругу и жмёт умение
		mv_t += 1.0 / 60.0
		if role != "host":
			main.hud.joy_vector = Vector2(cos(mv_t), sin(mv_t * 0.7))
			if int(mv_t * 2) % 7 == 0:
				g.cast(0)
			if g.abil.points > 0:
				g.learn(0)  # очко навыка: гость шлёт «изучить» хосту
			if g.items.is_empty() and g.gold >= 300:
				g.buy_item("vest")  # покупка в лавке: тоже через хоста
		if g.time >= secs and not printed:
			printed = true
			var hs := []
			for h in g.heroes:
				var rk := []
				for a in h.abil.list:
					rk.append(h.abil.rank(a))
				var efx := []   # баффы у рамки: у гостя из снимка хоста
				for e in g.hero_effects(h):
					efx.append(e[0])
				hs.append("%d:%s(%d,%d) lvl%d gold%d ranks%s pts%d items%s amber%d fx%s" % [h.slot, h.key, h.pos.x, h.pos.y, h.level, h.gold, rk, h.abil.points, h.items, h.amber, efx])
			if role != "host":
				print("SMOOTH role=%s frames=%d hero_jerk=%.1f%% (%d кадров) units_jerk=%.1f%% (%d кадров) rtt=%.0fмс буфер=%.0fмс поправок=%d жёстко=%d" % [role, sm_frames,
					100.0 * sm_hero_bad / max(sm_hero_n, 1), sm_hero_n, 100.0 * sm_unit_bad / max(sm_unit_n, 1), sm_unit_n,
					main.snap.rtt * 1000.0, main.snap._delay * 1000.0, main.snap.stat_corr, main.snap.stat_snap])
			print("SUMMARY role=%s slot=%d time=%.1f enemies=%d light=%d kills=%d heroes=%s in=%.1fKB/s out=%.1fKB/s" % [role, main.coop_local, g.time, g.enemies.size(), g.light, g.kills, hs, s.net.bytes_in / 1024.0 / g.time, s.net.bytes_out / 1024.0 / g.time])
			return role != "host"
		if printed and role == "host" and t > secs + 8:
			return true
	return false


func measure(g) -> void:
	var now := Time.get_ticks_usec()
	var dt := (now - sm_last_us) / 1e6
	sm_last_us = now
	if dt <= 0.0 or dt > 0.2:
		sm_hero_prev = Vector2.INF
		sm_units.clear()
		return
	sm_frames += 1
	var h = g.local_hero()
	if h and h.dead <= 0.0:
		var mv: Vector2 = main.hud.joy_vector.limit_length(1.0)
		if sm_hero_prev != Vector2.INF and mv.length() > 0.3 and float(h.C.speed) * mv.length() * dt > 1.0:
			var pv = g.H
			g.use_hero(h)
			var step: Vector2 = mv * float(h.C.speed) * g.hero_speed_k() * dt
			g.use_hero(pv)
			var want: float = g.clamp_walk(sm_hero_prev + step, 16.0).distance_to(sm_hero_prev)   # у стены идёт медленнее — это не рывок
			var got: float = h.pos.distance_to(sm_hero_prev)
			if want >= 1.0:
				sm_hero_n += 1
			if want >= 1.0 and abs(got - want) > want * 0.34:
				sm_hero_bad += 1
				if OS.get_environment("SMDBG") != "" and sm_hero_bad < 40:
					print("JERK dt=%.4f want=%.1f got=%.1f k=%.2f pos=%s" % [dt, want, got, g.hero_speed_k() if g.H == h else -1.0, h.pos])
		sm_hero_prev = h.pos
	var keep := {}
	for u in g.enemies:
		keep[u] = true
		var e: Array = sm_units.get(u, [])
		if e.is_empty():
			sm_units[u] = [u.pos, []]
			continue
		var v: float = u.pos.distance_to(e[0]) / dt
		e[0] = u.pos
		var hist: Array = e[1]
		if hist.size() >= 6:
			var avg := 0.0
			for x in hist:
				avg += x
			avg /= hist.size()
			if avg > 20.0:
				sm_unit_n += 1
				if abs(v - avg) > avg * 0.34:
					sm_unit_bad += 1
			hist.pop_front()
		hist.append(v)
	for u in sm_units.keys():
		if not keep.has(u):
			sm_units.erase(u)
