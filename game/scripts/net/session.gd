extends Node
## Кооп-сессия поверх net.gd: лобби на 4 слота, ввод гостей, снимки мира.
## Хост — главный: считает бой и решает, кто в каком слоте.
## Гость шлёт только ввод (стик и действия) и рисует то, что пришло в снимках.

signal changed                    # лобби или состояние связи изменились
signal game_started(seed: int)    # пора строить забег (слоты уже в slots)
signal snapshot(data: PackedByteArray)   # гость: пришёл снимок мира
signal remote_input(slot: int, mv: Vector2, seq: int)  # хост: стик гостя и номер ввода
signal remote_action(slot: int, act: String, arg)    # хост: кнопка гостя
signal banner(text: String)       # гость: объявление хоста
signal save_point(entry: Dictionary)   # гость: хост просит записать героя
signal left(reason: String)       # сессия закончилась

const NetScript = preload("res://scripts/net/net.gd")
const MAX_PLAYERS := 4

# Типы сообщений (первый байт)
const HELLO := 1     # гость → хост: [pid, прошлый pid в этой комнате или ""]
const PICK := 2      # гость → хост: [hero_key]
const READY := 3     # гость → хост: [bool]
const INPUT := 4     # гость → хост: int8 x, int8 y, u8 номер
const ACT := 5       # гость → хост: [name, arg]
const RESUME := 6    # гость → хост: [блоб героя из сохранения]
const SAVEPT := 26   # хост → гость: [запись сохранения] (чекпоинт у костра)
const WELCOME := 20  # хост → гость: [slot]
const LOBBY := 21    # хост → гость: [slots]
const START := 22    # хост → гость: [seed, slots]
const SNAP := 23     # хост → гость: снимок (двоичный, см. snapshot.gd)
const BANNER := 24   # хост → гость: [text]
const BYE := 25      # хост → гость: [reason]

var net
var relay := ""
var is_host := false
var my_slot := -1
var pid := ""                 # постоянный id игрока: вернуться в свой слот после обрыва
var pid_hint := ""            # pid, с которым этот браузер раньше играл в этой комнате (вкладка упала и потеряла pid)
var slots := []               # MAX_PLAYERS × {} пусто | {peer, pid, hero, ready, online}
var my_save := {}             # запись RunSave этого игрока (пусто — новый забег)
var in_game := false
var seed_v := 0
var status := ""              # для экрана лобби: connecting / open / error:<reason>
var _last_mv := Vector2.ZERO
var _mv_t := 0.0
var _in_seq := 0


func _init() -> void:
	pid = _load_pid()
	_reset_slots()


func _reset_slots() -> void:
	slots = []
	for i in MAX_PLAYERS:
		slots.append({})


func active() -> bool:
	return net != null


func player_count() -> int:
	var n := 0
	for s in slots:
		if not s.is_empty():
			n += 1
	return n


# ================= Вход и выход =================

func host(relay_url: String, hero_key: String) -> void:
	_begin(relay_url)
	is_host = true
	slots[0] = {"peer": NetScript.HOST_ID, "pid": pid, "hero": hero_key, "ready": true, "online": true}
	if RunSave.valid(my_save):
		slots[0].hero = String(my_save.hero.key)
		slots[0].save = my_save.hero
	my_slot = 0
	net.host_room(relay)


func join(relay_url: String, code: String) -> void:
	_begin(relay_url)
	is_host = false
	pid_hint = _load_last_pid(code)
	net.join_room(relay, code)


func _begin(relay_url: String) -> void:
	leave_quiet()
	relay = relay_url
	_reset_slots()
	in_game = false
	my_slot = -1
	status = "connecting"
	net = NetScript.new()
	add_child(net)
	net.room_ready.connect(_on_room_ready)
	net.peer_joined.connect(_on_peer_joined)
	net.peer_left.connect(_on_peer_left)
	net.packet.connect(_on_packet)
	net.closed.connect(_on_closed)
	changed.emit()


func code() -> String:
	return net.code if net else ""


func leave() -> void:
	if net and is_host and net.connected:
		_send_all(BYE, ["host_left"])
	leave_quiet()
	left.emit("left")


func leave_quiet() -> void:
	if net:
		net.close()
		net.queue_free()
	net = null
	in_game = false
	status = ""


func _on_room_ready(_code: String) -> void:
	status = "open"
	if not is_host:
		_send_host(HELLO, [pid, pid_hint])
	changed.emit()


func _on_closed(reason: String) -> void:
	status = "error:" + reason
	var was := net != null
	leave_quiet()
	status = "error:" + reason
	changed.emit()
	if was:
		left.emit(reason)


# ================= Хост =================

func _on_peer_joined(_id: int) -> void:
	pass  # ждём HELLO с pid


func _on_peer_left(id: int) -> void:
	var i := slot_of_peer(id)
	if i < 0:
		return
	if in_game:
		slots[i].online = false   # герой остаётся на мосту, слот ждёт возвращения
		slots[i].peer = -1
		remote_input.emit(i, Vector2.ZERO, -1)
	else:
		slots[i] = {}
	_broadcast_lobby()


func _slot_of_pid(p: String) -> int:
	for i in MAX_PLAYERS:
		if not slots[i].is_empty() and String(slots[i].get("pid", "")) == p and int(slots[i].peer) != NetScript.HOST_ID:
			return i
	return -1


func slot_of_peer(id: int) -> int:
	for i in MAX_PLAYERS:
		if not slots[i].is_empty() and int(slots[i].peer) == id:
			return i
	return -1


func _host_packet(from: int, t: int, body) -> void:
	if t == HELLO:
		var p := String(body[0])
		var hint := String(body[1]) if body.size() > 1 else ""
		var idx := _slot_of_pid(p)   # тот же игрок вернулся (старое соединение могло ещё не закрыться)
		if idx < 0 and in_game and hint != "":
			idx = _slot_of_pid(hint)   # вкладка упала и забыла pid: узнаём по прошлому pid этого браузера
		if idx < 0:
			if in_game:
				# в идущий забег можно войти только в слот выпавшего игрока
				for i in MAX_PLAYERS:
					if not slots[i].is_empty() and not slots[i].online:
						idx = i
						break
			else:
				for i in MAX_PLAYERS:
					if slots[i].is_empty():
						idx = i
						break
		if idx < 0:
			_send(from, BYE, ["full"])
			return
		if slots[idx].is_empty():
			slots[idx] = {"hero": default_hero(idx), "ready": false}
		slots[idx].peer = from
		slots[idx].pid = p
		slots[idx].online = true
		_send(from, WELCOME, [idx])
		_broadcast_lobby()
		if in_game:
			# слоты едут вместе со START: вернувшийся гость строит бой со всеми героями и своим слотом
			_send(from, START, [seed_v, slots])
		return
	var i := slot_of_peer(from)
	if i < 0:
		return
	match t:
		PICK:
			if not in_game:
				slots[i].hero = String(body[0])
				slots[i].ready = false
				_broadcast_lobby()
		RESUME:
			if not in_game and typeof(body[0]) == TYPE_DICTIONARY:
				slots[i].save = body[0]
				slots[i].hero = String(body[0].get("key", slots[i].hero))
				slots[i].ready = false
				_broadcast_lobby()
		READY:
			if not in_game:
				slots[i].ready = bool(body[0])
				_broadcast_lobby()
		ACT:
			remote_action.emit(i, String(body[0]), body[1])


func _host_input(from: int, data: PackedByteArray) -> void:
	var i := slot_of_peer(from)
	if i < 0 or data.size() < 3:
		return
	var mv := Vector2(data.decode_s8(1), data.decode_s8(2)) / 127.0
	remote_input.emit(i, mv, int(data[3]) if data.size() >= 4 else -1)


func can_start() -> bool:
	if not is_host or in_game:
		return false
	for s in slots:
		if not s.is_empty() and not s.ready:
			return false
	return true


func start() -> void:
	if not can_start():
		return
	in_game = true
	seed_v = randi()
	_send_all(START, [seed_v, slots])
	_broadcast_lobby()
	game_started.emit(seed_v)


## Хост: отдать гостю его героя для записи на его устройство.
func send_save(slot: int, entry: Dictionary) -> void:
	if is_host and slot > 0 and slot < slots.size() and not slots[slot].is_empty() and slots[slot].get("online", true):
		_send(int(slots[slot].peer), SAVEPT, [entry])


func send_snapshot(data: PackedByteArray) -> void:
	if not net or not net.connected:
		return
	var out := PackedByteArray([SNAP])
	out.append_array(data)
	net.send_to(NetScript.ALL, out)


func send_banner(text: String) -> void:
	if is_host and net and net.connected:
		_send_all(BANNER, [text])


## Хост: забег кончился, все обратно в лобби той же комнаты.
func back_to_lobby() -> void:
	in_game = false
	for i in MAX_PLAYERS:
		if not slots[i].is_empty():
			if not slots[i].get("online", true):
				slots[i] = {}
			else:
				slots[i].ready = i == 0
	_broadcast_lobby()


func _broadcast_lobby() -> void:
	_send_all(LOBBY, [slots, in_game])
	changed.emit()


# ================= Гость =================

func _guest_packet(t: int, body) -> void:
	match t:
		WELCOME:
			my_slot = int(body[0])
			if RunSave.valid(my_save):
				slots[my_slot].hero = String(my_save.hero.key)
				_send_host(RESUME, [my_save.hero])
			_save_last_pid(code())
			changed.emit()
		LOBBY:
			slots = body[0]
			if body.size() > 1 and not bool(body[1]):
				in_game = false
			changed.emit()
		START:
			in_game = true
			seed_v = int(body[0])
			if body.size() > 1 and typeof(body[1]) == TYPE_ARRAY:
				slots = body[1]
			game_started.emit(seed_v)
		SAVEPT:
			if typeof(body[0]) == TYPE_DICTIONARY and RunSave.valid(body[0]):
				save_point.emit(body[0])
		BANNER:
			banner.emit(String(body[0]))
		BYE:
			var reason := String(body[0])
			leave_quiet()
			status = "error:" + reason
			changed.emit()
			left.emit(reason)


## Гость: стик. Шлём при изменении (не чаще 30 раз в секунду) и раз в 0,2 с — по эху номера
## гость меряет пинг. Возвращает номер отправленного ввода или -1.
func send_input(mv: Vector2, delta: float) -> int:
	if is_host or not net or not net.connected:
		return -1
	_mv_t += delta
	var q := (mv.limit_length(1.0) * 127.0).round()
	var changed_mv := q != _last_mv
	if (changed_mv and _mv_t >= 0.03) or _mv_t >= 0.2:
		_mv_t = 0.0
		_last_mv = q
		_in_seq = (_in_seq + 1) & 255
		var b := PackedByteArray([INPUT, 0, 0, _in_seq])
		b.encode_s8(1, int(q.x))
		b.encode_s8(2, int(q.y))
		net.send_host(b)
		return _in_seq
	return -1


## Стик, который хост видит от нас сейчас (по нему гость предсказывает шаг своего героя).
func sent_mv() -> Vector2:
	return _last_mv / 127.0


func send_action(act: String, arg = null) -> void:
	_send_host(ACT, [act, arg])


func pick(hero_key: String) -> void:
	if my_slot < 0 or in_game:
		return
	if is_host:
		slots[0].hero = hero_key
		_broadcast_lobby()
	else:
		slots[my_slot].hero = hero_key
		slots[my_slot].ready = false
		_send_host(PICK, [hero_key])
		changed.emit()


func set_ready(v: bool) -> void:
	if is_host or my_slot < 0:
		return
	slots[my_slot].ready = v
	_send_host(READY, [v])
	changed.emit()


# ================= Пакеты =================

func _on_packet(from: int, data: PackedByteArray) -> void:
	if data.is_empty():
		return
	var t := int(data[0])
	if is_host:
		if t == INPUT:
			_host_input(from, data)
			return
		var body = bytes_to_var(data.slice(1))
		if typeof(body) == TYPE_ARRAY:
			_host_packet(from, t, body)
	else:
		if t == SNAP:
			snapshot.emit(data.slice(1))
			return
		var body2 = bytes_to_var(data.slice(1))
		if typeof(body2) == TYPE_ARRAY:
			_guest_packet(t, body2)


func _pack(t: int, body: Array) -> PackedByteArray:
	var b := PackedByteArray([t])
	b.append_array(var_to_bytes(body))
	return b


func _send(peer: int, t: int, body: Array) -> void:
	if net and net.connected:
		net.send_to(peer, _pack(t, body))


func _send_all(t: int, body: Array) -> void:
	if net and net.connected:
		net.send_to(NetScript.ALL, _pack(t, body))


func _send_host(t: int, body: Array) -> void:
	if net and net.connected:
		net.send_host(_pack(t, body))


# ================= Разное =================

func default_hero(i: int) -> String:
	var keys := playable_heroes()
	return keys[i % keys.size()] if keys.size() > 0 else "signal"


## Таблица Смотрителей: config/heroes.json, если есть, иначе секция heroes в hero.json.
static func hero_table() -> Dictionary:
	if FileAccess.file_exists("res://config/heroes.json"):
		var hs: Dictionary = Cfg.load_json("heroes")
		return hs.get("heroes", hs)
	return Cfg.load_json("hero").get("heroes", {})


## Герои, которых можно выбрать в меню.
static var secret_on := false   # ?new=1 / -- --new: показать секретных героев (heroes.json secret) в выборе


static func hero_open(h) -> bool:
	return typeof(h) == TYPE_DICTIONARY and h.get("playable", true) and (secret_on or not h.get("secret", false))


static func playable_heroes() -> Array:
	var out := []
	var h := hero_table()
	for k in h.keys():
		if hero_open(h[k]):
			out.append(k)
	return out


func _load_pid() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pid="):
			return a.substr(6)
	if OS.has_feature("web"):
		# своя вкладка = свой игрок; перезагрузка вкладки возвращает в тот же слот
		var js := "(function(){var k='mayak_pid',v=sessionStorage.getItem(k);if(!v){v=Math.random().toString(16).slice(2)+Date.now().toString(16);sessionStorage.setItem(k,v);}return v;})()"
		return String(JavaScriptBridge.eval(js, true))
	var path := "user://player_id.txt"
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		var s := f.get_as_text().strip_edges()
		if s.length() >= 8:
			return s
	var r := RandomNumberGenerator.new()
	r.randomize()
	var s2 := "%08x%08x" % [r.randi(), r.randi()]
	var w := FileAccess.open(path, FileAccess.WRITE)
	if w:
		w.store_string(s2)
	return s2


## Веб: какой pid этот браузер использовал в комнате code (localStorage, переживает падение вкладки).
func _load_last_pid(room_code: String) -> String:
	if not OS.has_feature("web"):
		return ""
	var js := "(function(){try{var m=JSON.parse(localStorage.getItem('mayak_last')||'{}');return m.code==='%s'&&m.pid?m.pid:'';}catch(e){return '';}})()" % room_code.to_upper()
	var v = JavaScriptBridge.eval(js, true)
	var s := String(v) if v != null else ""
	return "" if s == pid else s


func _save_last_pid(room_code: String) -> void:
	if not OS.has_feature("web") or room_code == "":
		return
	JavaScriptBridge.eval("try{localStorage.setItem('mayak_last',JSON.stringify({code:'%s',pid:'%s'}))}catch(e){}" % [room_code.to_upper(), pid], true)
