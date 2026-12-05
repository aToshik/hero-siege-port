class_name Cfg
extends RefCounted
## Загружает JSON-конфиги из res://config/.

static func load_json(name: String) -> Dictionary:
	var path := "res://config/%s.json" % name
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		push_error("Не найден конфиг " + path)
		return {}
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Ошибка в JSON " + path)
		return {}
	return data
