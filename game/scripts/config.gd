class_name Cfg
extends RefCounted
## Загружает JSON-конфиги из res://config/.
## overrides: правки поверх конфигов для экспериментов бота ("hero.regen" -> 2.0, "heroes.heroes.smith.base_hp" -> 200).

static var overrides := {}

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
	for k in overrides.keys():
		var parts: PackedStringArray = String(k).split(".")
		if parts[0] != name:
			continue
		var node = data
		for i in range(1, parts.size() - 1):
			node = node[parts[i]] if node is Dictionary else node[int(parts[i])]
		var last := parts[parts.size() - 1]
		if node is Dictionary:
			node[last] = overrides[k]
		else:
			node[int(last)] = overrides[k]
	return data
