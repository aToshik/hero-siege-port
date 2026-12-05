extends SceneTree
## Проверка лобби через локальный релей (node relay/local.mjs):
##   godot --headless -s res://tools/net_test.gd -- --relay=ws://127.0.0.1:8787
const SessionScript = preload("res://scripts/net/session.gd")

var relay := "ws://127.0.0.1:8787"
var host
var guests := []
var t := 0.0
var step := 0
var started := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--relay="):
			relay = a.substr(8)
	host = mk("hostpid")
	host.host(relay, "signal")

func mk(p: String):
	var s = SessionScript.new()
	root.add_child(s)
	s.pid = p
	s.game_started.connect(func(_seed): started += 1)
	return s

func _process(delta: float) -> bool:
	t += delta
	match step:
		0:
			if host.code() != "" and host.status == "open":
				print("room ", host.code())
				for i in 3:
					var g = mk("guest%d" % i)
					g.join(relay, host.code().to_lower())
					guests.append(g)
				step = 1
		1:
			if guests.all(func(g): return g.my_slot > 0):
				print("slots ", guests.map(func(g): return g.my_slot), " host sees ", host.player_count())
				guests[0].pick("smith")
				for g in guests:
					g.set_ready(true)
				step = 2
		2:
			if host.can_start():
				print("lobby ", host.slots.map(func(s): return [s.hero, s.ready]))
				host.start()
				step = 3
		3:
			if started == 4:
				print("all started")
				# обрыв и возвращение гостя в свой слот
				var p = guests[1].pid
				guests[1].leave_quiet()
				var g = mk(p)
				g.join(relay, host.code())
				guests[1] = g
				step = 4
		4:
			if guests[1].my_slot > 0 and started == 5:
				print("rejoined slot ", guests[1].my_slot, " in_game ", guests[1].in_game)
				print("OK")
				return true
	if t > 10:
		print("FAIL step ", step, " ", guests.map(func(g): return [g.status, g.my_slot]), host.slots)
		return true
	return false
