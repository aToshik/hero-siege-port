extends SceneTree
## Стресс толпы: три героя-бота (бессмертные), каждые 8 с — большая волна на все мосты плюс поток.
## Меряет время кадра (среднее, 99-й перцентиль, максимум) и метки Prof.
## godot --headless --fixed-fps 30 -s res://tools/stress.gd -- [--players=3] [--secs=60] [--snap]
var main
var g
var frames := 0
var t0 := 0
var times: Array = []
var secs := 60.0
var started := false
var wave := 10
var timer := 0.0
var snap_bytes: Array = []
var do_snap := false
var snapper
var gsnap
var guest
var prev_acc := {}
var peak := {}

func _initialize():
	var np := 3
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--players="):
			np = int(a.substr(10))
		elif a.begins_with("--secs="):
			secs = float(a.substr(7))
		elif a == "--snap":
			do_snap = true
	main = load("res://main.tscn").instantiate()
	main.picked_once = true
	var order: Array = Cfg.load_json("heroes").order
	for i in np:
		main.bot_players.append({"slot": i, "key": order[i % order.size()]})
	root.add_child(main)
	Prof.on = true

func _process(delta):
	g = main.get("game")
	if g == null or g.hud == null:
		return false
	frames += 1
	for h in g.heroes:
		h.auto_attack = true
		h.hp = 1e9
	g.light = g.light_max
	if not started:
		# ждём, пока мир заготовит модели (в игре это делается на экране выбора героя)
		for k in main.world.prewarm.keys():
			if main.world.prewarm[k] > 0:
				g.paused = true
				return false
		g.paused = false
		started = true
		g.time = 610.0
		g.next_wave_at = 1e9
		Prof.acc.clear()
		t0 = Time.get_ticks_usec()
		if do_snap:
			snapper = load("res://scripts/net/snapshot.gd").new()
			gsnap = load("res://scripts/net/snapshot.gd").new()
			guest = load("res://scripts/game.gd").new()
			guest.players = main.bot_players.duplicate()
			guest.net_role = "guest"
			guest.visible = false
			root.add_child(guest)
		return false
	var now := Time.get_ticks_usec()
	times.append(now - t0)
	t0 = now
	for k in Prof.acc.keys():
		var dv: int = Prof.acc[k] - prev_acc.get(k, 0)
		peak[k] = max(peak.get(k, 0), dv)
	prev_acc = Prof.acc.duplicate()
	timer -= delta
	if timer <= 0.0:
		timer = 8.0
		wave += 1
		Prof.begin("g.wave"); g.spawn_wave(wave); Prof.end("g.wave")
	if do_snap and frames % 3 == 0 and true:
		var tt := Time.get_ticks_usec()
		var data: PackedByteArray = snapper.encode(g)
		Prof.acc["snap.encode"] = Prof.acc.get("snap.encode", 0) + Time.get_ticks_usec() - tt
		snap_bytes.append(data.size())
		tt = Time.get_ticks_usec()
		gsnap.apply(guest, data)
		Prof.acc["guest.apply"] = Prof.acc.get("guest.apply", 0) + Time.get_ticks_usec() - tt
	if do_snap:
		var t2 := Time.get_ticks_usec()
		gsnap.tick(guest, delta)
		Prof.acc["guest.tick"] = Prof.acc.get("guest.tick", 0) + Time.get_ticks_usec() - t2
	if frames % 90 == 0:
		print("t=%.0f enemies=%d" % [g.time - 610.0, g.enemies.size()])
	if g.time - 610.0 >= secs:
		var s := times.duplicate()
		s.sort()
		var sum := 0
		for x in s:
			sum += x
		var n := s.size()
		print("FRAMES n=%d avg=%.2fms p99=%.2fms max=%.2fms" % [n, sum / 1000.0 / n, s[int(n * 0.99)] / 1000.0, s[n - 1] / 1000.0])
		var ks := Prof.acc.keys()
		ks.sort_custom(func(a, b): return Prof.acc[a] > Prof.acc[b])
		for k in ks:
			print("  %-14s %.2fms/frame  peak %.1fms" % [k, Prof.acc[k] / 1000.0 / n, peak.get(k, 0) / 1000.0])
		if not snap_bytes.is_empty():
			var mx := 0
			var sm := 0
			for b in snap_bytes:
				mx = max(mx, b)
				sm += b
			print("SNAP avg=%d max=%d bytes" % [sm / snap_bytes.size(), mx])
		return true
	return false
