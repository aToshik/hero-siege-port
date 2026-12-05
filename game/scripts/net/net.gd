extends Node
## Транспорт: WebSocket до релея комнат (папка relay/ в корне репо).
## Хост создаёт комнату и получает код из 4 букв, гости входят по коду.
## Здесь нет ничего об игре: только байты, id участников и события комнаты.
## Чтобы сменить транспорт (свой сервер, WebRTC), достаточно заменить этот файл
## с теми же сигналами и методами.

signal room_ready(code: String)          # комната создана (хост) или вход удался (гость)
signal peer_joined(id: int)              # только у хоста
signal peer_left(id: int)                # только у хоста
signal packet(from_id: int, data: PackedByteArray)  # у гостя from_id всегда 0 (хост)
signal closed(reason: String)            # no_room, full, host_left, net — связь закончилась

const HOST_ID := 0
const ALL := 0

var ws: WebSocketPeer
var is_host := false
var my_id := -1
var code := ""
var connected := false
var _was_open := false
var _reason := ""
var bytes_in := 0
var bytes_out := 0


func host_room(relay: String) -> void:
	is_host = true
	_open(relay.trim_suffix("/") + "/create")


func join_room(relay: String, room_code: String) -> void:
	is_host = false
	code = room_code.to_upper()
	_open(relay.trim_suffix("/") + "/join/" + code)


func _open(url: String) -> void:
	close()
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = 1 << 20
	ws.outbound_buffer_size = 1 << 20
	ws.max_queued_packets = 8192
	_was_open = false
	_reason = ""
	var err := ws.connect_to_url(url)
	if err != OK:
		ws = null
		closed.emit.call_deferred("net")


func close() -> void:
	if ws:
		ws.close()
	ws = null
	connected = false
	my_id = -1


## Хост: отправить гостю id (ALL = всем гостям).
func send_to(id: int, data: PackedByteArray) -> void:
	if not connected or not is_host:
		return
	var out := PackedByteArray([id])
	out.append_array(data)
	bytes_out += out.size()
	ws.put_packet(out)


## Гость: отправить хосту.
func send_host(data: PackedByteArray) -> void:
	if not connected or is_host:
		return
	bytes_out += data.size()
	ws.put_packet(data)


func _process(_delta: float) -> void:
	if ws == null:
		return
	ws.poll()
	var st := ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		_was_open = true
		while ws.get_available_packet_count() > 0:
			var pkt := ws.get_packet()
			if ws.was_string_packet():
				_on_text(pkt.get_string_from_utf8())
			else:
				bytes_in += pkt.size()
				if is_host:
					if pkt.size() >= 1:
						packet.emit(int(pkt[0]), pkt.slice(1))
				else:
					packet.emit(HOST_ID, pkt)
	elif st == WebSocketPeer.STATE_CLOSED:
		ws = null
		connected = false
		closed.emit(_reason if _reason != "" else "net")


func _on_text(s: String) -> void:
	var m = JSON.parse_string(s)
	if typeof(m) != TYPE_DICTIONARY:
		return
	match String(m.get("t", "")):
		"room", "joined":
			code = String(m.code)
			my_id = int(m.id)
			connected = true
			room_ready.emit(code)
		"peer_join":
			peer_joined.emit(int(m.id))
		"peer_leave":
			peer_left.emit(int(m.id))
		"error":
			_reason = String(m.get("reason", "net"))
