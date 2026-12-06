class_name Settings
extends RefCounted
## Настройки игрока, которые переживают перезапуск: кровь и тряска экрана со вспышками.
## Звук хранит свои настройки сам (audio.gd).

const PATH := "user://settings.cfg"
static var gore := true
static var shake := true   # тряска экрана, «удар» камерой и вспышки на ультах (spellfx.gd)
static var _loaded := false


static func load_once() -> void:
	if _loaded:
		return
	_loaded = true
	var c := ConfigFile.new()
	if c.load(PATH) == OK:
		gore = bool(c.get_value("view", "gore", true))
		shake = bool(c.get_value("view", "shake", true))
	for a in OS.get_cmdline_user_args():
		if a == "--no-gore":
			gore = false
		elif a == "--no-shake":
			shake = false


static func set_gore(v: bool) -> void:
	gore = v
	var c := ConfigFile.new()
	c.load(PATH)
	c.set_value("view", "gore", v)
	c.save(PATH)


static func set_shake(v: bool) -> void:
	shake = v
	var c := ConfigFile.new()
	c.load(PATH)
	c.set_value("view", "shake", v)
	c.save(PATH)
