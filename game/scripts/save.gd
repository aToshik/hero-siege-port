class_name RunSave
extends RefCounted
## Сохранение забега у костра (dev, «Спуск в Бездну»): герой каждого игрока хранится на его устройстве.
## Соло: сохраняется единственный герой. Кооп: хост на чекпоинте шлёт каждому гостю его героя (SAVEPT),
## а при возврате в комнату игрок отдаёт хосту свой блоб (RESUME), хост кладёт его в слот.
## Формат: {v, floor, hero: {key, level, xp, stats, ...}}. Этаж Бездны пишет game.abyss_floor (0 — вне Бездны).

const VERSION := 1
const PATH := "user://run.json"
const LS_KEY := "mayak_run"


static func hero_blob(h) -> Dictionary:
	var ranks := {}
	var pts := 0
	if h.abil:
		ranks = h.abil.ranks.duplicate()
		pts = int(h.abil.points)
	return {
		"key": h.key, "level": h.level, "xp": h.xp, "stats": h.stats.duplicate(), "stat_acc": h.stat_acc.duplicate(),
		"gold": h.gold, "earned": h.earned, "items": h.items.duplicate(), "lenses": h.lenses, "amber": h.amber,
		"ranks": ranks, "points": pts, "kills": h.kills_n, "deaths": h.deaths,
	}


## Положить блоб в героя (до первого кадра боя). g — game.gd, h — герой.
static func apply(g, h, b: Dictionary) -> void:
	g.use_hero(h)
	h.level = int(b.get("level", 1))
	h.xp = int(b.get("xp", 0))
	for k in h.stats.keys():
		h.stats[k] = int(b.get("stats", {}).get(k, h.stats[k]))
	h.stat_acc = Dictionary(b.get("stat_acc", {})).duplicate()
	h.gold = int(b.get("gold", 0))
	h.earned = int(b.get("earned", 0))
	h.items = Array(b.get("items", [])).duplicate()
	h.lenses = int(b.get("lenses", 0))
	h.amber = int(b.get("amber", 0))
	h.kills_n = int(b.get("kills", 0))
	h.deaths = int(b.get("deaths", 0))
	if h.abil:
		var r: Dictionary = b.get("ranks", {})
		for id in r.keys():
			h.abil.ranks[String(id)] = int(r[id])
		h.abil.points = int(b.get("points", 0))
	g.recalc()
	h.hp = h.d.max_hp


static func valid(e) -> bool:
	return typeof(e) == TYPE_DICTIONARY and int(e.get("v", 0)) == VERSION and typeof(e.get("hero")) == TYPE_DICTIONARY and String(e.hero.get("key", "")) != ""


static func store(e: Dictionary) -> void:
	var s := JSON.stringify(e)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("try{localStorage.setItem('%s',%s)}catch(e){}" % [LS_KEY, JSON.stringify(s)], true)
	else:
		var f := FileAccess.open(PATH, FileAccess.WRITE)
		if f:
			f.store_string(s)


static func load_entry() -> Dictionary:
	var s := ""
	if OS.has_feature("web"):
		var r = JavaScriptBridge.eval("(function(){try{return localStorage.getItem('%s')||''}catch(e){return ''}})()" % LS_KEY, true)
		s = String(r) if r != null else ""
	elif FileAccess.file_exists(PATH):
		s = FileAccess.get_file_as_string(PATH)
	if s == "":
		return {}
	var e = JSON.parse_string(s)
	return e if valid(e) else {}


static func clear() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("try{localStorage.removeItem('%s')}catch(e){}" % LS_KEY, true)
	elif FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
