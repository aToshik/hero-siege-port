class_name Settings
extends RefCounted
## Настройки игрока, которые переживают перезапуск. Пока одна: показывать ли кровь.
## Звук хранит свои настройки сам (audio.gd).

const PATH := "user://settings.cfg"
static var gore := true
static var _loaded := false


static func load_once() -> void:
	if _loaded:
		return
	_loaded = true
	var c := ConfigFile.new()
	if c.load(PATH) == OK:
		gore = bool(c.get_value("view", "gore", true))
	for a in OS.get_cmdline_user_args():
		if a == "--no-gore":
			gore = false


static func set_gore(v: bool) -> void:
	gore = v
	var c := ConfigFile.new()
	c.load(PATH)
	c.set_value("view", "gore", v)
	c.save(PATH)
