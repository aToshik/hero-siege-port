extends RefCounted
## Анонимная статистика забегов: одно событие на забег уходит POST-ом в релей (/stat).
## Без личных данных: режим, число игроков, герои, исход, этап, длительность.
## Выход (закрыли вкладку / «Выйти на главную» / «Заново») ловится как outcome "quit".

var game
var relay_http := ""
var sent := false
var t_js := 0.0
const BUILD := "__BUILD__"   # подставляется сборкой (web.yml)
var rid := ""
var dev := false
var device := ""
var uid := ""                # анонимный id браузера (localStorage), для уникальных игроков и ретеншна
var fps_t := 0.0
var fps_s: Array = []        # кадры/с раз в секунду
var fps_wave := {}           # волна -> [сумма, число]
var dev_clear: Array = []    # секунда забега, когда пал босс комнаты подземелья


func begin(g, relay_ws: String) -> void:
	game = g
	sent = false
	rid = "%d%d" % [Time.get_ticks_msec(), randi() % 100000]
	fps_s = []
	fps_wave = {}
	dev_clear = []
	dev = false
	device = ""
	uid = ""
	if OS.has_feature("web"):
		uid = String(JavaScriptBridge.eval("(function(){try{var k='bhs_uid',v=localStorage.getItem(k);if(!v){v=Math.random().toString(36).slice(2,10)+Date.now().toString(36);localStorage.setItem(k,v)}return v}catch(e){return ''}})()", true))
		var guest: bool = g.net_role == "guest"
		dev = bool(JavaScriptBridge.eval("/\\/dev(\\/|$)/.test(location.pathname) || /[?&]dev\\b/.test(location.search) || location.hostname === 'localhost'", true))   # то же правило, что Main.is_dev
		device = String(JavaScriptBridge.eval("(('ontouchstart' in window)?'touch':'pc')+' '+Math.min(screen.width,screen.height)+'x'+Math.max(screen.width,screen.height)+' dpr'+(window.devicePixelRatio||1)", true))
		if not guest:
			JavaScriptBridge.eval("navigator.sendBeacon(%s,%s);" % [JSON.stringify(relay_ws.replace("wss://", "https://").replace("ws://", "http://").trim_suffix("/") + "/stat"), JSON.stringify(JSON.stringify({"outcome": "start", "rid": rid, "uid": uid, "ver": BUILD, "dev": dev, "device": device}))], true)
	relay_http = relay_ws.replace("wss://", "https://").replace("ws://", "http://").trim_suffix("/")


func boss_down(i: int) -> void:
	dev_clear.append([i, int(game.time)])


func _payload(outcome: String) -> Dictionary:
	var heroes := []
	for h in game.heroes:
		heroes.append(h.key)
	var wings := 0
	for w in game.wing_open:
		if w:
			wings += 1
	var hs := []
	for h in game.heroes:
		hs.append({"key": h.key, "lvl": h.level, "items": h.items.duplicate(), "deaths": h.deaths, "gold": h.earned, "amber": h.amber, "lenses": h.lenses})
	var sm := fps_s.duplicate()
	sm.sort()
	var avg := 0.0
	for f in sm:
		avg += f
	if sm.size() > 0:
		avg /= sm.size()
	var fw := {}
	for k in fps_wave:
		fw[str(k)] = snappedf(fps_wave[k][0] / fps_wave[k][1], 0.1)
	return {"v": 2, "rid": rid, "uid": uid, "ver": BUILD, "dev": dev, "device": device,
		"hs": hs, "deaths_log": game.stat_deaths, "dun_clear": dev_clear, "dun_cleared": game.dun_cleared,
		"in_dun": game.dungeon, "light_pct": int(100.0 * game.light / max(1.0, game.light_max)),
		"fps": {"avg": snappedf(avg, 0.1), "p5": snappedf(sm[int(sm.size() * 0.05)] if sm.size() > 0 else 0.0, 0.1), "by_wave": fw},
		"mode": "solo" if game.net_role == "solo" and heroes.size() == 1 else "coop",
		"players": heroes.size(), "heroes": heroes, "outcome": outcome,
		"wave": game.wave_n, "tier": game.tier, "wings": wings,
		"sec": int(game.time)}


## Каждый кадр из main._process: конец забега и обновление «страховки» на закрытие вкладки.
func tick(delta: float) -> void:
	if sent or game == null or not is_instance_valid(game) or not OS.has_feature("web"):
		return
	if game.net_role == "guest":
		return   # событие шлёт хост, чтобы не считать дважды
	if game.state != "play":
		report(game.state)
		return
	fps_t += delta
	if fps_t >= 1.0:
		fps_t = 0.0
		var f := Engine.get_frames_per_second()
		if fps_s.size() < 1800:
			fps_s.append(f)
		var w: int = game.wave_n
		var e: Array = fps_wave.get(w, [0.0, 0])
		e[0] += f
		e[1] += 1
		fps_wave[w] = e
	t_js += delta
	if t_js >= 5.0:
		t_js = 0.0
		var js := "window._lmStat=%s;window._lmStatUrl=%s;" % [JSON.stringify(JSON.stringify(_payload("quit"))), JSON.stringify(relay_http + "/stat")]
		JavaScriptBridge.eval(js + "if(!window._lmStatHook){window._lmStatHook=1;addEventListener('pagehide',function(){if(window._lmStat){navigator.sendBeacon(window._lmStatUrl,window._lmStat);window._lmStat=null}})}", true)


## outcome: win / lose / quit.
func report(outcome: String) -> void:
	if sent or game == null or not is_instance_valid(game) or not OS.has_feature("web"):
		return
	sent = true
	if game.net_role == "guest" or game.time < 5.0:
		return
	var js := "window._lmStat=null;navigator.sendBeacon(%s,%s);" % [JSON.stringify(relay_http + "/stat"), JSON.stringify(JSON.stringify(_payload(outcome)))]
	JavaScriptBridge.eval(js, true)
