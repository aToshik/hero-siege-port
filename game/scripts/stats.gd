extends RefCounted
## Анонимная статистика забегов: одно событие на забег уходит POST-ом в релей (/stat).
## Без личных данных: режим, число игроков, герои, исход, этап, длительность.
## Выход (закрыли вкладку / «Выйти на главную» / «Заново») ловится как outcome "quit".

var game
var relay_http := ""
var sent := false
var t_js := 0.0


func begin(g, relay_ws: String) -> void:
	game = g
	sent = false
	relay_http = relay_ws.replace("wss://", "https://").replace("ws://", "http://").trim_suffix("/")


func _payload(outcome: String) -> Dictionary:
	var heroes := []
	for h in game.heroes:
		heroes.append(h.key)
	var wings := 0
	for w in game.wing_open:
		if w:
			wings += 1
	return {"mode": "solo" if game.net_role == "solo" and heroes.size() == 1 else "coop",
		"players": heroes.size(), "heroes": heroes, "outcome": outcome,
		"wave": game.wave_n, "tier": game.tier, "wings": wings,
		"sec": int(game.time), "ver": 1}


## Каждый кадр из main._process: конец забега и обновление «страховки» на закрытие вкладки.
func tick(delta: float) -> void:
	if sent or game == null or not is_instance_valid(game) or not OS.has_feature("web"):
		return
	if game.net_role == "guest":
		return   # событие шлёт хост, чтобы не считать дважды
	if game.state != "play":
		report(game.state)
		return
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
