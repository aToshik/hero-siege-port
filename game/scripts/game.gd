extends Node2D
## Симуляция забега на 1–4 Смотрителей и отрисовка примитивами.
## Все числа баланса берутся из res://config/*.json.
##
## Кооп: у каждого игрока свой герой (Hero) и свой мост. Поля hero_*, stats, gold, abil и т.п.
## читают «текущего» героя H: перед ходом героя игра переключает H (use_hero), поэтому
## abilities.gd и HUD работают с одним героем, как раньше. После шага H = свой (local_slot).
## net_role: solo / host (считает бой) / guest (только рисует снимки, см. net/snapshot.gd).

# --- Геометрия арены (мировые координаты 1280×720) ---
# Площадь Маяка — большой остров, как центр с замком в X Hero Siege: вокруг Маяка место
# под лавки и порталы (SHOP_SPOTS, PORTAL_SPOTS). Мосты и гнёзда отодвинуты на ISLAND_GROW,
# поэтому длина мостов и бой на них не изменились.
const LH := Vector2(170, 300)          # Маяк
const LH_R := 46.0
const ISLAND_GROW := 348.0              # на сколько остров шире первого (165 → 513; было 342, ×1,5)
const ISLAND_R := 165.0 + ISLAND_GROW
const BRIDGE_HW := 142.5      # половина ширины моста (было 95, ×1,5)
const BRIDGE := Rect2(290 + ISLAND_GROW, 300 - BRIDGE_HW, 950, BRIDGE_HW * 2)  # мост слота 0 (на восток)
const NEST_POS := Vector2(1185 + ISLAND_GROW, 300)
const SPAWN_X := 1130.0 + ISLAND_GROW
const AGGRO_R := 210.0
const SPAWN_HW := 70.0        # твари появляются в полосе ±70 по центру моста, как до расширения: широкий мост — простор героям, а не обход

# --- Мосты: Маяк в центре, мост на каждую сторону света. Мост i принадлежит слоту i. ---
const BRIDGE_DIRS := [Vector2(1, 0), Vector2(-1, 0), Vector2(0, -1), Vector2(0, 1)]
const BRIDGE_START := 120.0 + ISLAND_GROW   # от центра Маяка до начала моста
const BRIDGE_END := 1070.0 + ISLAND_GROW    # до конца моста
const NEST_DIST := 1015.0 + ISLAND_GROW
const SPAWN_DIST := 960.0 + ISLAND_GROW
const HOME_DIST := 90.0 + ISLAND_GROW * 0.6   # где герой появляется и возрождается: ближе к своему мосту

# --- Постройки площади (смещение от Маяка, пиксели симуляции) ---
# Мосты идут по осям, поэтому всё строится по диагоналям, между мостами, и проходы к мостам
# (полоса ±BRIDGE_HW вдоль осей) остаются свободными.
# Лавки — в углах площади, у края: SE, SW, NW, NE. Занятые углы — SHOP_CORNERS_SOLO / SHOP_CORNERS_COOP.
# Порталы — на тех же диагоналях ближе к Маяку, не на пути от дома к лавке.
const SHOP_R := ISLAND_R - 92.0
const SHOP_SPOTS := [
	Vector2(1, 1) * SHOP_R / sqrt(2.0), Vector2(-1, 1) * SHOP_R / sqrt(2.0),
	Vector2(-1, -1) * SHOP_R / sqrt(2.0), Vector2(1, -1) * SHOP_R / sqrt(2.0),
]
const PORTAL_SPOTS := [Vector2(198, 198), Vector2(-198, 198), Vector2(-198, -198), Vector2(198, -198)]
const SPOT_R := 51.0     # полуширина площадки под лавку
# Подземелье (PR 2): зал далеко от острова, мир Маяка заморожен. Вход слева, выход справа.
const DUN_ROOMS := 4
const DUN_CX := 9000.0
const DUN_CY := 9000.0
const DUN_C := Vector2(DUN_CX, DUN_CY)
const DUN_CORR := 800.0                # длина коридора перед комнатой
const DUN_ROOM := 900.0                # длина комнаты
const DUN_PERIOD := DUN_CORR + DUN_ROOM
const DUN_LEN := DUN_PERIOD * DUN_ROOMS
const DUN_HW := 500.0                  # полуширина комнаты
const DUN_CHW := 240.0                 # полуширина коридора
const DUN_X0 := DUN_CX - DUN_LEN / 2.0
const DUN_IN := Vector2(DUN_X0 + 140.0, DUN_CY)
const DUN_OUT := Vector2(DUN_X0 + DUN_LEN - 120.0, DUN_CY)
const DUN_OUT_R := 90.0


## Начало комнаты i по x; костёр и босс внутри неё.
static func dun_room_x(i: int) -> float:
	return DUN_X0 + DUN_CORR + DUN_PERIOD * i


static func dun_fire_pos(i: int) -> Vector2:
	return Vector2(dun_room_x(i) + 110.0, DUN_CY - (DUN_HW - 130.0))   # левый верхний угол комнаты


static func dun_boss_pos(i: int) -> Vector2:
	return Vector2(dun_room_x(i) + 600.0, DUN_CY)


const PORTAL_HOLD := 1.5   # сколько секунд все стоят в порталах до перехода
const PORTAL_R := 72.0   # радиус круга портала

# --- Лавки: где можно покупать и продавать вещи ---
# Лавка — переиспользуемая точка: {pos, name, range, solid, spot}. Одному игроку — одна лавка
# (юго-восточный угол, у восточного моста), с 2 игроков — ещё одна в противоположном углу.
# Позже такие же ставятся у костров-чекпоинтов (add_shop).
const SHOP_CORNERS_SOLO := [0]
const SHOP_CORNERS_COOP := [0, 2]
const SHOP_USE_R := 150.0          # торговать можно, стоя ближе этого к центру лавки
const SHOP_SOLID_R := 52.0         # сквозь здание не пройти
const SHOP_FAR := "Подойдите к лавке"

const AbilitiesScript = preload("res://scripts/abilities.gd")
const AbyssRunScript = preload("res://scripts/abyss_run.gd")

var hud  # ссылка на HUD (ставит main.gd)
var _solo_key := "signal"

# --- Игроки ---
var players: Array = []   # [{slot, key}] до _ready; пусто = один игрок героем hero_key
var heroes: Array = []    # Hero по порядку слотов
var hero_by_slot := {}    # slot -> Hero
var H                     # текущий герой
var local_slot := 0       # чей герой у этого экрана
var open_bridges: Array = [true, false, false, false]
# Крыло за гнездом моста b (config/wing.json): открыто после гнезда; факел; костёр (0..1 разжигание, 1 — горит)
var portal_t := 0.0
var dun_grace := 0.0   # после входа в подземелье: твари стоят, герои неуязвимы (гости ещё грузятся)
const DUN_GRACE := 5.0
var dun_shops: Array = []   # лавки у костров подземелья (добавляются по мере dun_cleared, у хоста и гостя)
var dun_cleared := 0    # сколько боссов подземелья убито (столько костров горит; 4 — выход открыт)
var smoke_tick_t := 0.0  # до следующего зелёного числа урона от дыма (dev)
var arena_on := false   # этаж 5 «Бездны»: арена и демон (arena.gd, только dev)
var arena_bs := 0       # состояние демона для HUD и вида (биты в arena.gd, синхронизируется)
var arena_traps: Array = []   # ловушки арены {pos, kind 0 оглушение/1 замедление, arm}
var arena_braz: Array = []    # жаровни арены {pos, p 0..1, lit}
var arena = null
const Arena = preload("res://scripts/arena.gd")
var dun_bs := 0         # состояние босса для HUD: бит 1 — неуязвим, бит 2 — ярость (синхронизируется)
# Ключ от лестницы Бездны (dev): лежит на полу или у одного из героев. Хост считает, гость получает в снимке.
const KEY_PICK_R := 90.0
var key_on := false       # ключ есть на этаже (выпал из босса)
var key_holder := -1      # слот героя-носителя; -1 — лежит на полу в key_pos
var key_pos := Vector2.ZERO
var dun_spawned := 0    # у хоста: сколько комнат с коридорами уже заселено
var C_dun: Dictionary
var abyss_floor := 0   # Спуск в Бездну (только dev): этаж 1..5, 0 — не в Бездне (dungeon при этом тоже true)
var abyss_run = null    # abyss_run.gd
var dungeon := false   # герои в подземелье: мир Маяка заморожен, волн нет
var wing_open: Array = [false, false, false, false]
var torch_lit: Array = [false, false, false, false]
var fire: Array = [0.0, 0.0, 0.0, 0.0]
var wing_pack_t: Array = [0.0, 0.0, 0.0, 0.0]
var shadow_state: Array = [0, 0, 0, 0]   # Тень крыла: 0 не встала, 1 бьётся, 2 побеждена
var brazier_t: Array = [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]]   # жаровни у костра: сколько ещё горят
var nests: Array = []     # гнездо на конце каждого открытого моста
var net_role := "solo"    # solo / host / guest
var auto_learn := false   # бот: очки навыков тратятся сами
var shops: Array = []      # лавки забега (setup_shops в _ready)
var remote_act: Callable  # гость: отправить действие хосту
var next_uid := 1
signal announced(msg: String)

# --- Конфиги ---
var C_tl: Dictionary
var C_en: Dictionary
var C_wv: Dictionary
var C_lens: Dictionary
var C_items: Dictionary
var C_lh: Dictionary
var C_dark: Dictionary
var C_wing: Dictionary
var C_heroes: Dictionary

# --- Состояние забега ---
var state := "play"   # play / win / lose
var end_reason := ""
var time := 0.0
var tier := 1
var wave_n := 0
var next_wave_at := 0.0
var spawn_timer := 0.0
var herald_timer := 0.0
var last_block_fx := 0

var storm := false
var kills := 0
var end_stats: Array = []   # итоги забега по героям (хост считает при finish, гостям уходит в снимке)
var stat_deaths: Array = []   # статистика: [секунда, волна, комната подземелья или -1, свет %, слот героя]
var light_dmg_by_kind := {}  # статистика: кто сколько выбил света
var hero_dmg_by_kind := {}   # статистика: кто сколько снял здоровья герою

var light := 0.0
var paused := false   # пауза хоста в коопе (уходит гостям в снимке)
var light_max := 0.0

var enemies: Array = []   # твари; союзные мороки тоже здесь, с ally = true
var variant_seen := {}      # виды тварей, о которых уже предупредили (бронированные, тронутые Мглой)
var zones: Array = []     # зоны умений: {type, pos, r, t, …}; стенка: type = "wall", hp, x
var fx: Array = []        # визуальные эффекты: линии выстрелов, кольца
var texts: Array = []     # всплывающие числа

# --- Герой: поля текущего героя H (см. use_hero) ---
var hero_key: String:
	get: return H.key if H else _solo_key
	set(v):
		if H: H.key = v
		else: _solo_key = v
var C_hero: Dictionary:
	get: return H.C
	set(v): H.C = v
var hero_pos: Vector2:
	get: return H.pos
	set(v): H.pos = v
var hero_dir: Vector2:
	get: return H.dir
	set(v): H.dir = v
var hero_hp: float:
	get: return H.hp
	set(v): H.hp = v
var hero_dead: float:     # >0: время до возрождения
	get: return H.dead
	set(v): H.dead = v
var stats: Dictionary:
	get: return H.stats
	set(v): H.stats = v
var level: int:
	get: return H.level
	set(v): H.level = v
var xp: int:
	get: return H.xp
	set(v): H.xp = v
var gold: int:
	get: return H.gold
	set(v): H.gold = v
var attack_cd_left: float:
	get: return H.attack_cd_left
	set(v): H.attack_cd_left = v
var recall_cd_left: float:
	get: return H.recall_cd_left
	set(v): H.recall_cd_left = v
var hero_shield: float:   # щит поглощает урон
	get: return H.shield
	set(v): H.shield = v
var hero_shield_t: float:
	get: return H.shield_t
	set(v): H.shield_t = v
var revives_used: int:   # Кресты возрождения, уже сработавшие за забег
	get: return H.revives_used
	set(v): H.revives_used = v
var deaths: int:
	get: return H.deaths
	set(v): H.deaths = v
var d: Dictionary:        # производные статы героя
	get: return H.d
	set(v): H.d = v
var items: Array:
	get: return H.items
	set(v): H.items = v
var amber: int:
	get: return H.amber
	set(v): H.amber = v
var abil:                 # abilities.gd: умения героя
	get: return H.abil
	set(v): H.abil = v
## Гнездо, ближайшее к текущему герою (для умений и бота); все гнёзда — nests.
var nest: Dictionary:
	get: return nearest_nest(H.pos if H else LH)

var font: Font

class Hero:
	var slot := 0
	var key := "signal"
	var C: Dictionary = {}
	var pos := Vector2.ZERO
	var dir := Vector2.RIGHT
	var hp := 0.0
	var dead := 0.0
	var stats := {"power": 0, "agility": 0, "radiance": 0}
	var stat_acc := {}      # дробные остатки прироста за уровень
	var level := 1
	var xp := 0
	var gold := 0
	var earned := 0         # всего золота за забег (статистика, баланс лавки)
	var items: Array = []   # id предметов в слотах (до items.slots)
	var lenses := 0         # сколько линз куплено (каждая следующая дороже)
	var amber := 0          # Янтарь: вторая валюта, только для реликвий
	var attack_cd_left := 0.0
	var recall_cd_left := 0.0
	var shield := 0.0
	var shield_t := 0.0
	var deaths := 0
	var kills_n := 0        # итоги забега: убитые твари
	var boss_dmg := 0.0     # итоги: урон вожакам и боссам
	var taken := 0.0        # итоги: принятый урон
	var repaired := 0       # итоги: сколько света вернул Маяку
	var revives_used := 0
	var burn_t := 0.0
	var stun_t := 0.0         # ловушка Бездны: оглушён (не ходит, не бьёт, без умений)
	var slow_t := 0.0         # ловушка Бездны: замедлен
	var d := {}
	var abil
	var mv := Vector2.ZERO    # стик: свой с HUD, чужой из сети
	var auto_attack := true   # бьёт сам ближайшую цель; false — только пока зажата кнопка атаки
	var attack_hold := false  # кнопка атаки зажата
	var online := true
	var stealth_t := 0.0      # Шаг в туман: невидим, твари не видят
	var stealth_dmg := 0.0    # бонус первого удара из тумана
	var stealth_speed := 0.0
	var buff_t := 0.0         # Боевой рёв: темп и скорость
	var buff_haste := 0.0
	var buff_speed := 0.0
	var acid_n := 0           # Едкая смола: счётчик выстрелов
	var dark := 0.0           # Тьма 0–100: растёт вне света Маяка (config/darkness.json)
	var dark_hit_t := 0.0     # до следующего удара тени
	var checkpoint := Vector2.ZERO  # зажжённый огонь крыла: возрождение здесь (ZERO — у Маяка)
	var in_ms := 0            # у хоста: когда пришёл этот ввод
	var in_seq := 0           # у хоста: номер последнего ввода гостя (уходит в снимок, гость меряет пинг)
	var ab_move := 0.0        # Бездна: поправка скорости (яд/холод), считает abyss_floors.gd
	var ab_cd := 1.0          # Бездна: множитель отката умений (холод)
	var ab_frozen := false    # Бездна: заморожен — не ходит, не бьёт, не колдует
	var ab_noatk := false     # Бездна: у источника — стоит и не атакует
	var fx_net: Array = []    # у гостя: эффекты героя из снимка хоста [[id, осталось с], …]


class Unit:
	var id := 0
	var bridge := 0         # мост, на котором появилась
	var last_hit := -1      # слот героя, ударившего последним: ему золото и опыт
	var owner := -1         # союзный морок: чей
	var kind := "melee"
	var pos := Vector2.ZERO
	var hp := 1.0
	var max_hp := 1.0
	var reduction := 0.0    # снижение урона ударов (броня)
	var mres := 0.0         # снижение урона умений (сопротивление магии)
	var variant := 0        # 0 обычная, 1 бронированная, 2 тронутая Мглой (enemies.json variants)
	var damage := 1.0
	var range := 30.0
	var attack_cd := 1.0
	var cd_left := 0.0
	var speed := 60.0
	var size := 12.0
	var gold := 0
	var xp := 0
	var tier := 1
	var hit_t := 0.0
	var aggro := false
	# состояния от умений
	var stun_t := 0.0
	var slow_t := 0.0
	var slow_amt := 0.0
	var atk_slow := 0.0    # аура холода: атаки реже на эту долю
	var mark_t := 0.0      # метка: +mark_amt к получаемому урону
	var mark_amt := 0.0
	var burn_t := 0.0
	var burn_dps := 0.0
	var taunt_t := 0.0     # провокация: бьёт только героя
	var confuse_t := 0.0   # дым Минёра: бьёт ближайшую тварь вместо героя
	var raise_t := 0.0     # стоит в Мороке: при смерти может встать за нас
	var boss := false      # вожак большой волны
	var ally := false      # союзный морок или призыв (пёс, орёл, двойник)
	var ally_t := 0.0
	var dmg_pct := 0.0     # двойник: доля урона хозяина
	var haste_t := 0.0     # Боевой рёв на призыве
	var haste_amt := 0.0
	var demon := false     # демон арены (arena.gd): ходит по своей логике
	var dboss := false     # босс подземелья (только у хоста)
	var tag := ""           # метка роли в Бездне (только у хоста): "key_boss" и т.п.
	var inv_t := 0.0       # босс: неуязвим ещё столько секунд
	var phase := 0         # босс: фаза боя (0..2)
	var rev_t := 0.0       # финальный босс: до восстания из мёртвых
	var revived := false   # финальный босс уже восстал (ярость, едкий дым)
	var droom := 0         # комната подземелья, которой принадлежит босс
	var sk := {}           # босс: состояние умений {имя: {t, w, p}}
	var wing := false      # тварь натиска в крыле: без героя рядом стоит во тьме, к Маяку не идёт
	var nova_t := 0.0      # Тень: до тёмной волны
	var wind_t := 0.0      # Тень: замах волны (>0 — волна вот-вот)
	var dash_t := 0.0      # Тень: до шага сквозь тень
	var rage := false      # Тень: ярость после ult_at HP
	var nova_dmg := 0.0    # Тень: урон тёмной волны


func _ready() -> void:
	font = ThemeDB.fallback_font
	C_tl = Cfg.load_json("run_timeline")
	C_en = Cfg.load_json("enemies")
	C_wv = Cfg.load_json("waves")
	C_heroes = Cfg.load_json("heroes")
	C_lens = Cfg.load_json("lenses")
	C_items = Cfg.load_json("items")
	# вещи с "dev": true видны только в dev-версии (в вебе: /dev/ или ?dev) и в десктопных прогонах бота
	var par = get_parent()
	if OS.has_feature("web") and not (par != null and par.get("is_dev")):
		for id in C_items.items.keys():
			if C_items.items[id].get("dev", false):
				C_items.items.erase(id)
	# fx_dev: новые числа вещей, пока тестируются только в dev (в релизе остаётся fx)
	if is_dev_build():
		for id in C_items.items.keys():
			if C_items.items[id].has("fx_dev"):
				C_items.items[id].fx = C_items.items[id].fx_dev
	C_lh = Cfg.load_json("lighthouse")
	C_dark = Cfg.load_json("darkness")
	C_wing = Cfg.load_json("wing")
	C_dun = Cfg.load_json("dungeon")
	abyss_run = AbyssRunScript.new(self)

	light_max = float(C_lh.light)
	light = light_max
	if players.is_empty():
		players = [{"slot": 0, "key": _solo_key}]
	open_bridges = [false, false, false, false]
	for p in players:
		open_bridges[int(p.slot)] = true
		add_hero(int(p.slot), String(p.key))
		if p.has("save"):
			RunSave.apply(self, hero_by_slot[int(p.slot)], p.save)
	for b in 4:
		if open_bridges[b]:
			nests.append({"pos": LH + BRIDGE_DIRS[b] * NEST_DIST, "bridge": b, "hp": float(C_en.nest.hp), "max_hp": float(C_en.nest.hp),
				"reduction": float(C_en.nest.reduction), "size": float(C_en.nest.size), "hit_t": 0.0, "cd": 2.0})
	setup_shops()
	if not hero_by_slot.has(local_slot):
		local_slot = heroes[0].slot
	use_hero(hero_by_slot[local_slot])
	next_wave_at = float(C_tl.big_wave_first_at)
	spawn_timer = 1.5
	herald_timer = float(C_tl.herald_interval)
	if not resume_world.is_empty():
		apply_world(resume_world)


func add_hero(slot: int, key: String) -> void:
	var h := Hero.new()
	h.slot = slot
	if not C_heroes.heroes.has(key):
		key = C_heroes.order[0]
	h.key = key
	# Смотритель: общие числа + поправки выбранного героя
	h.C = Cfg.load_json("hero")
	var hv: Dictionary = C_heroes.heroes[key]
	for k in hv.keys():
		h.C[k] = hv[k]
	heroes.append(h)
	hero_by_slot[slot] = h
	use_hero(h)
	abil = AbilitiesScript.new()
	abil.setup(self, C_hero.get("abilities", []))
	abil.points = 1  # как в оригинале: на 1-м уровне одно очко, игрок сам выбирает первое умение
	for k in stats.keys():
		stats[k] = int(C_hero.start[k])
	gold = int(C_lens.get("start_gold", 0))
	recalc()
	hero_hp = d.max_hp
	hero_pos = hero_home()
	hero_dir = BRIDGE_DIRS[slot]


## Сделать героя текущим: поля hero_*, stats, gold, abil… теперь его.
## Костёр-чекпоинт (вызывают этажи Бездны): соло пишет героя на устройство, хост шлёт гостям их блобы.
var resume_floor := 0     # этаж Бездны из сохранения: этаж-тред стартует отсюда
signal checkpoint_saved(slot: int, entry: Dictionary)


var resume_world := {}    # мир обороны из сохранения (RunSave.world), применяется в конце _ready


## Состояние обороны на момент чекпоинта: время, волна, свет, погашенные гнёзда и крылья.
func world_blob() -> Dictionary:
	var dead := []
	for ns in nests:
		if ns.hp <= 0.0:
			dead.append(int(ns.bridge))
	return {"time": time, "tier": tier, "wave_n": wave_n, "next_in": next_wave_at - time, "storm": storm, "light": light,
		"dead": dead, "wing_open": wing_open.duplicate(), "torch": torch_lit.duplicate(), "fire": fire.duplicate()}


func apply_world(w: Dictionary) -> void:
	time = float(w.get("time", 0.0))
	tier = int(w.get("tier", 1))
	wave_n = int(w.get("wave_n", 0))
	next_wave_at = time + float(w.get("next_in", 60.0))
	storm = bool(w.get("storm", false))
	light = clamp(float(w.get("light", light_max)), 1.0, light_max)
	var dead := []
	for v in w.get("dead", []):
		dead.append(int(v))   # из JSON приходят числа с плавающей точкой
	for ns in nests:
		if int(ns.bridge) in dead:
			ns.hp = 0.0
	for b in 4:
		if open_bridges[b] and b in dead:
			wing_open[b] = bool(w.wing_open[b])
			torch_lit[b] = bool(w.torch[b])
			fire[b] = float(w.fire[b])


func save_checkpoint() -> void:
	if net_role == "guest":
		return
	for h in heroes:
		var e := {"v": RunSave.VERSION, "floor": abyss_floor, "hero": RunSave.hero_blob(h)}
		if h.slot == local_slot and abyss_floor == 0 and not dungeon:
			e["world"] = world_blob()
		checkpoint_saved.emit(h.slot, e)   # кооп: main пересылает гостям
		if h.slot == local_slot:
			RunSave.store(e)
	announce("Прогресс сохранён")


func use_hero(h) -> void:
	H = h


func local_hero():
	return hero_by_slot.get(local_slot, heroes[0] if heroes.size() > 0 else null)


func hero_home() -> Vector2:
	return LH + BRIDGE_DIRS[H.slot] * HOME_DIST


func n_players() -> int:
	return heroes.size()


# ================= Производные статы =================

func recalc() -> void:
	var old_max: float = d.get("max_hp", 0.0)
	var fx := item_fx(H)
	var nd := derived_for(eff_stats())
	for k in nd:
		d[k] = nd[k]
	# предметы поверх статов
	d.damage += float(fx.get("damage", 0.0))
	d.armor += float(fx.get("armor", 0.0))
	d.max_hp += float(fx.get("hp", 0.0))
	d.regen += float(fx.get("regen", 0.0))
	d.attack_cd /= 1.0 + float(fx.get("attack_speed", 0.0))
	d.spell_amp += float(fx.get("spell", 0.0))
	d.cd_mult *= max(1.0 - float(fx.get("cdr", 0.0)), 0.3)
	d.lifesteal = float(fx.get("lifesteal", 0.0))
	d.spell_vamp = float(fx.get("spell_vamp", 0.0))
	d.crit_chance = float(fx.get("crit_chance", 0.0))
	d.crit_mult = float(fx.get("crit_mult", 2.0))
	d.light_regen = float(fx.get("light_regen", 0.0))
	d.block = float(fx.get("block", 0.0))
	d.revive = int(fx.get("revive", 0.0))
	d.dodge = min(float(fx.get("dodge", 0.0)), 0.5)
	d.onhit = float(fx.get("onhit", 0.0))
	d.burn = float(fx.get("burn", 0.0))
	d.burn_pct = float(fx.get("burn_pct", 0.0))
	d.onhit_pct = float(fx.get("onhit_pct", 0.0))
	d.block_pct = min(float(fx.get("block_pct", 0.0)), 0.5)
	d.move = float(fx.get("move", 0.0))
	# ауры предметов: лучшая среди всех героев
	var aa := 0.0
	var ar := 0.0
	for oh in heroes:
		var ofx := item_fx(oh)
		aa = max(aa, float(ofx.get("aura_armor", 0.0)))
		ar = max(ar, float(ofx.get("aura_regen", 0.0)))
	d.armor += aa
	d.regen += ar
	if abil:
		d.max_hp *= 1.0 + abil.hp_buff()  # Раскалённый доспех
		d.armor += abil.seal_armor()  # Закалённый бастион
		d.armor += abil.lumen_armor()  # Негасимая: броня за уровень
		var au = abil.passive("aura")
		if au != null:
			d.armor += float(abil.val(au, "armor"))
			d.regen += float(abil.val(au, "regen"))
	if awakened():
		var aw: Dictionary = C_hero.get("awaken", {})
		d.spell_amp *= 1.0 + float(aw.get("spell_amp", 0.3))
		d.cd_mult *= float(aw.get("cd_mult", 0.85))
	d.cd_mult = max(d.cd_mult, float(C_hero.get("cd_floor", 0.5)))  # общий потолок: КД не короче половины
	if old_max > 0.0 and hero_dead <= 0.0:
		hero_hp = min(hero_hp + max(0.0, d.max_hp - old_max), d.max_hp)


## Статы → производные числа (без пассивок). Тот же расчёт показывает превью «Улучшить» в интерфейсе.
func derived_for(st: Dictionary) -> Dictionary:
	var h := C_hero
	var main_v: float = st[h.main_stat]
	var r := {}
	r.max_hp = h.base_hp + st.power * h.hp_per_power
	r.damage = h.base_damage + main_v * h.damage_per_main
	var as_mult: float = min(1.0 + st.agility * h.attack_speed_per_agility, h.attack_speed_cap)
	r.attack_cd = h.base_attack_cd / as_mult
	r.armor = float(h.get("base_armor", 0.0)) + st.agility * h.armor_per_agility
	r.regen = float(h.regen)
	# Магия: сила умений и перезарядка (не быстрее, чем на cdr_cap)
	r.spell_amp = 1.0 + st.radiance * float(h.spell_amp_per_radiance)
	r.cd_mult = max(1.0 / (1.0 + st.radiance * float(h.cdr_per_radiance)), 1.0 - float(h.cdr_cap))
	return r


func armor_reduction(a: float) -> float:
	return 0.06 * a / (1.0 + 0.06 * a)


# ================= Цикл =================

func _process(delta: float) -> void:
	if net_role == "guest":
		pass  # мир приходит снимками (net/snapshot.gd)
	elif state == "play" and not paused:
		Prof.begin("game.step"); step(delta); Prof.end("game.step")
	if not paused:
		update_fx(delta)
	if visible:
		queue_redraw()


func step(delta: float) -> void:
	time += delta
	if arena_on and abyss_floor == 0:
		arena.step(delta)
		return
	update_key()
	if dungeon:
		step_dungeon(delta)
		return
	# Тир угрозы по таймлайну
	var t := 0
	for at in C_tl.threat_tier_times:
		if time >= float(at):
			t += 1
	if t != tier:
		tier = t
		announce("Угроза растёт: тир %d" % tier)

	# Поток тварей
	spawn_timer -= delta
	if spawn_timer <= 0.0:
		spawn_timer = spawn_interval() * (float(C_tl.get("storm_spawn_mult", 1.0)) if storm else 1.0)
		spawn_stream()

	# Вестник Мглы
	if tier >= int(C_tl.herald_from_tier):
		herald_timer -= delta
		if herald_timer <= 0.0:
			herald_timer = float(C_tl.herald_interval)
			spawn_herald()

	# Большие волны
	if time >= next_wave_at:
		next_wave_at += float(C_tl.get("storm_wave_interval", C_tl.big_wave_interval)) if storm else float(C_tl.big_wave_interval)
		wave_n += 1
		spawn_wave(wave_n)

	# Шторм
	update_turrets(delta)
	if not storm and time >= float(C_tl.storm_start):
		storm = true
		next_wave_at = min(next_wave_at, time + float(C_tl.get("storm_wave_interval", C_tl.big_wave_interval)))
		announce(("ШТОРМ! Гнездо уязвимо. Погасите его до %s" if bool(C_tl.get("storm_gold", true)) else "ШТОРМ! Погасите гнездо до %s. Пока оно цело, твари не дают золота") % fmt_time(C_tl.storm_deadline))
	if storm and nests_alive() > 0:
		light -= float(C_tl.storm_drain_per_sec) * delta
		if time >= float(C_tl.storm_deadline) and nests_alive() > 0:
			finish("lose", "Шторм поглотил Маяк: гнездо не погашено вовремя")
	light = min(light + float(C_lh.get("regen", 0)) * light_regen_mult() * delta, light_max)
	for h in heroes:
		if h.dead <= 0.0 and h.d.get("light_regen", 0.0) > 0.0:
			light = min(light + h.d.light_regen * light_regen_mult() * delta, light_max)

	read_local_input()
	for h in heroes:
		use_hero(h)
		update_hero(delta)
	use_hero(local_hero())
	update_wings(delta)
	update_portals(delta)
	use_hero(local_hero())
	update_enemies(delta)
	use_hero(local_hero())

	if light <= 0.0:
		light = 0.0
		finish("lose", "Свет Маяка погас")
	elif respawn_limited():
		var all_out := true
		for hh in heroes:
			if hh.dead < 9000.0:
				all_out = false
		if all_out and not heroes.is_empty():
			finish("lose", "Все Смотрители пали, возрождений и крестов не осталось")


## Гнездо отстреливается от героев рядом (отгоняет от спавна).
func update_turrets(delta: float) -> void:
	var t: Dictionary = C_en.nest.get("turret", {})
	if t.is_empty():
		return
	for ns in nests:
		if ns.hp <= 0.0:
			continue
		ns.cd = float(ns.get("cd", 0.0)) - delta
		if ns.cd > 0.0:
			continue
		var th = nearest_hero(ns.pos, float(t.range) + float(ns.size))
		if th == null:
			continue
		ns.cd = float(t.cd)
		var dmg: float = float(t.dmg_base) + float(t.dmg_per_tier) * tier
		if storm:
			dmg *= float(t.get("storm_mult", 1.0))  # в Шторм гнездо надо бить вплотную
		fx.append({"type": "shot", "a": ns.pos, "b": th.pos, "t": 0.25, "max": 0.25, "col": Color(0.8, 0.3, 1)})
		hero_dmg_by_kind["nest"] = hero_dmg_by_kind.get("nest", 0.0) + dmg
		var prev = H
		use_hero(th)
		hero_take_damage(dmg)
		use_hero(prev)


func spawn_interval() -> float:
	var D := float(C_tl.difficulty)
	return max(float(C_tl.spawn_interval_base) - float(C_tl.spawn_interval_step) * (D - 1.0), float(C_tl.spawn_interval_min))


func build_end_stats() -> Array:
	var out := []
	for h in heroes:
		out.append({"slot": h.slot, "key": h.key, "name": String(h.C.get("name", "Смотритель")), "kills": h.kills_n, "boss": int(h.boss_dmg),
			"taken": int(h.taken), "deaths": h.deaths, "repair": h.repaired, "items": h.items.size(), "slots": int(C_items.get("slots", 6)),
			"lenses": h.lenses, "gold": h.earned, "level": h.level})
	return out


func finish(s: String, reason: String) -> void:
	if state != "play":
		return
	state = s
	end_reason = reason
	end_stats = build_end_stats()
	Engine.time_scale = 1.0


# ================= Спавн =================

## Точка на мосту b: along — от центра Маяка вдоль моста, across — поперёк.
func bridge_point(b: int, along: float, across: float) -> Vector2:
	var dv: Vector2 = BRIDGE_DIRS[b]
	return LH + dv * along + Vector2(-dv.y, dv.x) * across


func along(p: Vector2, b: int) -> float:
	return (p - LH).dot(BRIDGE_DIRS[b])


## Чем ниже свет Маяка, тем слабее он восстанавливается (от 100% при полном до 20% у самого дна).
func light_regen_mult() -> float:
	return 0.2 + 0.8 * clamp(light / max(light_max, 1.0), 0.0, 1.0)


## Радиус света Маяка (px): тот же круг раздвигает Мглу в world3d, тускнеет вместе с Маяком.
func light_radius() -> float:
	return ISLAND_R - 5.0 + 560.0 * clamp(light / light_max, 0.0, 1.0)


func in_light(p: Vector2) -> bool:
	if p.distance_to(LH) < light_radius() * float(C_dark.get("lit_k", 0.9)):
		return true
	for h in heroes:   # Светоносица светится: для остальных как костёр
		if h.dead <= 0.0 and h.abil != null and h.abil.lumen_radius() > 0.0 and p.distance_to(h.pos) < h.abil.lumen_radius():
			return true
	for b in 4:
		if not wing_open[b]:
			continue
		if torch_lit[b] and p.distance_to(torch_pos(b)) < float(C_wing.torch_r):
			return true
		if fire[b] >= 1.0 and p.distance_to(fire_pos(b)) < float(C_wing.fire_r):
			return true
	return false


# ================= Крыло за гнездом (config/wing.json) =================

func wing_end() -> float:
	return BRIDGE_END + float(C_wing.len)


func torch_pos(b: int) -> Vector2:
	return LH + BRIDGE_DIRS[b] * (BRIDGE_END + float(C_wing.len) * float(C_wing.torch_at)) + Vector2(-BRIDGE_DIRS[b].y, BRIDGE_DIRS[b].x) * (float(C_wing.half_width) - 30.0)


func fire_pos(b: int) -> Vector2:
	return LH + BRIDGE_DIRS[b] * (wing_end() - 90.0)


## Мост ещё «горячий»: открыт и гнездо на нём живо — с него идут твари.
func bridge_hot(b: int) -> bool:
	return open_bridges[b] and not wing_open[b]


func open_wing(b: int) -> void:
	if wing_open[b]:
		return
	wing_open[b] = true
	wing_pack_t[b] = 3.0
	if abyss_floor == 0 and not dungeon:
		save_checkpoint.call_deferred()   # чекпоинт: гнездо погашено
	if nests_alive() == 0:
		announce("Гнездо погашено! За ним путь во тьму: зажги костёр в конце" if nests.size() == 1 else "Все гнёзда погашены! Зажгите костры в конце крыльев")
	else:
		announce("Гнездо погашено! Осталось: %d. За ним путь к костру" % nests_alive())


func wing_heroes(b: int) -> Array:
	var r := []
	for h in heroes:
		if h.dead <= 0.0 and bridge_at(h.pos) == b and along(h.pos, b) > BRIDGE_END - 40.0:
			r.append(h)
	return r


## Портал героя слота s у Маяка. Ключ = побеждённая Тень своего моста (fire[s] горит).
func portal_pos(slot: int) -> Vector2:
	return LH + PORTAL_SPOTS[slot % PORTAL_SPOTS.size()]


## --- Ключ от лестницы Бездны ---
func key_carrier():
	return hero_by_slot.get(key_holder) if key_on and key_holder >= 0 else null


func is_key_carrier(h) -> bool:
	return h != null and key_on and key_holder == h.slot


## Ключ упал из босса: лежит на полу в точке pos.
func key_spawn(pos: Vector2) -> void:
	key_on = true
	key_holder = -1
	key_pos = pos
	announce("Выпал ключ от лестницы! Поднимите его")


## Этаж пройден или забег кончился: ключа больше нет.
func key_clear() -> void:
	key_on = false
	key_holder = -1


## Кнопка ключа: носитель бросает, остальные (и он сам) поднимают, если стоят рядом.
func key_use(slot: int) -> void:
	if net_role == "guest" and remote_act.is_valid():
		remote_act.call("key", null)
		return
	var h = hero_by_slot.get(slot)
	if h == null or not key_on or h.dead > 0.0 or state != "play":
		return
	if key_holder == slot:
		key_holder = -1
		key_pos = h.pos
		fx.append({"type": "ring", "p": h.pos, "r": 40, "t": 0.3, "max": 0.3, "col": Color(1, 0.85, 0.3)})
	elif key_holder < 0 and h.pos.distance_to(key_pos) <= KEY_PICK_R:
		key_holder = slot
		h.attack_hold = false
		fx.append({"type": "ring", "p": h.pos, "r": 40, "t": 0.3, "max": 0.3, "col": Color(1, 0.85, 0.3)})


## Хост: ключ ходит за носителем; погиб или вышел — роняет на месте.
func update_key() -> void:
	if not key_on or net_role == "guest" or key_holder < 0:
		return
	var h = hero_by_slot.get(key_holder)
	if h == null:
		key_holder = -1
		return
	key_pos = h.pos
	if h.dead > 0.0 or not h.online:
		key_holder = -1
		announce("Ключ упал!")


func has_key(h) -> bool:
	return fire[h.slot] >= 1.0


## Кто сейчас стоит в своём портале: [стоят, нужно]. Нужно — все живые подключённые с ключом.
func portal_counts() -> Array:
	var inside := 0
	var need := 0
	for h in heroes:
		if not h.online or h.dead > 0.0:
			continue
		need += 1
		if has_key(h) and h.pos.distance_to(portal_pos(h.slot)) < PORTAL_R:
			inside += 1
	return [inside, need]


## Портал срабатывает, когда все живые подключённые герои с ключом стоят каждый в своём (хотя бы один).
func update_portals(delta: float) -> void:
	if dungeon:
		return
	var n := 0
	var ok := true
	for h in heroes:
		if not h.online or h.dead > 0.0:
			continue
		if has_key(h) and h.pos.distance_to(portal_pos(h.slot)) < PORTAL_R:
			n += 1
		else:
			ok = false
	if ok and n > 0:
		portal_t += delta
		if portal_t >= PORTAL_HOLD:
			enter_dungeon()
	else:
		portal_t = 0.0


## Все в порталах: мир Маяка замирает, герои в зале подземелья (возрождение у входа).
func enter_dungeon() -> void:
	dungeon = true
	dun_grace = DUN_GRACE
	enemies.clear()
	zones.clear()
	for i in heroes.size():
		var h = heroes[i]
		h.pos = DUN_IN + Vector2(0, (i - (heroes.size() - 1) * 0.5) * 70.0)
		h.dead = 0.0
		h.dark = 0.0
		h.checkpoint = h.pos
		use_hero(h)
		hero_hp = d.max_hp
	use_hero(local_hero())
	dun_cleared = 0
	dun_spawned = 0
	announce("Подземелье: тьма. Четыре комнаты, в каждой хозяин. Костёр после босса — чекпоинт и лавка")


## Этаж 5 «Бездны»: арена и демон. Вызывает каркас этажей (или -- --arena для теста).
## Центр и радиус арены: на этаже 5 Бездны из генератора (площадка 900 px посреди зала), иначе автономная (?arena).
func arena_geom() -> Array:
	if abyss_floor == 5 and not abyss_run.data.is_empty():
		for r in abyss_run.data.rooms:
			if String(r.kind) == "arena":
				return [r.center, 900.0]
	return [Arena.AC, 680.0]


func enter_arena() -> void:
	arena = Arena.new(self)
	arena.start()


## Отладка и превью: сразу в подземелье у коридора комнаты n (-- --dungeon=n), боссы до неё убиты.
func debug_dungeon(n: int) -> void:
	enter_dungeon()
	dun_cleared = n
	ensure_dun_shop()
	if n >= DUN_ROOMS:   # превью выхода: все боссы убиты, герой у портала
		dun_cleared = DUN_ROOMS
		ensure_dun_shop()
		enemies.clear()
		for h in heroes:
			h.pos = DUN_OUT - Vector2(260.0, 0.0)
		return
	dun_spawned = n + 1
	enemies.clear()
	spawn_dungeon_room(n)
	for e in enemies.duplicate():
		if e.pos.x < dun_room_x(n):
			enemies.erase(e)   # пачки коридора не нужны на превью: смотрим комнату и босса
	for h in heroes:
		h.pos = Vector2(dun_room_x(n) + 60.0, DUN_CY)
		h.checkpoint = dun_fire_pos(n - 1) if n > 0 else h.pos


## Спуск в Бездну (dev): вход после победы над четырьмя боссами подземелья.
func enter_abyss(f := 1) -> void:
	announce("Портал вниз: Спуск в Бездну")
	abyss_run.enter(f)


## Гость: этаж Бездны из снимка (строим тот же лабиринт по seed, твари приходят снимками).
func abyss_sync(f: int, sd: int, open: bool) -> void:
	if f <= 0:
		return
	if abyss_run.floor != f or abyss_run.seed != sd:
		abyss_run.seed = sd
		abyss_run.load_floor(f)
	abyss_run.stairs_open = open


## Отладка: сразу на этаж f Бездны (-- --abyss=f или ?abyss=f в dev).
func debug_abyss(f: int) -> void:
	enter_dungeon()
	dun_cleared = DUN_ROOMS
	ensure_dun_shop()
	enter_abyss(f)
	for ar in OS.get_cmdline_user_args():   # --abyss-at=key|stairs|room: поставить героев в комнату ключа, у лестницы или в первую комнату
		if ar == "--abyss-at=key" or ar == "--abyss-at=room" or ar == "--abyss-at=boss":
			for r in abyss_run.data.rooms:
				if String(r.kind) == ("empty" if ar.ends_with("room") else "key"):
					for h in heroes:
						h.pos = r.center + Vector2(-170 if ar.ends_with("boss") else -260, 0)
					break
	if "--abyss-unlock" in OS.get_cmdline_user_args():   # проверка спуска: лестница открыта, герои стоят у неё
		abyss_run.unlock_stairs()
		for h in heroes:
			h.pos = abyss_run.data.stairs


func make_dun_unit(kk: String, pos: Vector2, rc: Dictionary) -> Unit:
	var tdata: Dictionary = C_en.tiers[clamp(tier + int(rc.tier_add), 1, C_en.tiers.size()) - 1]
	var kd: Dictionary = C_en.kinds[kk]
	var pm: float = float(rc.power_mult) * float(C_dun.get("mon_mult", 1.0))
	var arm: float = float(C_dun.get("mon_armor_add", 0.0))
	var np: int = n_players() - 1
	var phm: float = 1.0 + float(C_dun.get("per_player_hp", 0.0)) * np
	var pdm: float = 1.0 + float(C_dun.get("per_player_dmg", 0.0)) * np
	var u := Unit.new()
	u.kind = kk
	u.tier = tier
	u.max_hp = tdata.hp * kd.hp_mult * float(C_en.get("hp_scale", 1.0)) * pm * phm
	u.hp = u.max_hp
	u.reduction = min(tdata.reduction + arm, 0.9)
	u.mres = min(tdata.reduction + arm, 0.9)
	u.damage = tdata.damage * kd.damage_mult * float(C_en.get("damage_scale", 1.0)) * pm * pdm
	u.range = kd.range
	u.attack_cd = kd.attack_cd
	u.speed = kd.speed * randf_range(0.9, 1.1) * float(rc.get("speed_mult", 1.0))
	u.size = kd.size
	u.gold = int(tdata.gold)
	u.xp = int(tdata.xp)
	u.wing = true     # ждёт во тьме, пока герой не подойдёт
	u.pos = pos
	add_unit(u, 0)
	return u


## Коридор и комната i: пачки по коридору, босс и свита в комнате. Всё стоит и ждёт героя.
func spawn_dungeon_room(i: int) -> void:
	var rc: Dictionary = C_dun.rooms[i]
	var cx0: float = dun_room_x(i) - DUN_CORR
	for pk in rc.packs:
		var x: float = cx0 + DUN_CORR * float(pk.at)
		var cm: float = 1.0 + float(C_dun.get("mon_count_per_player", 0.0)) * (n_players() - 1)
		var pmel: int = ceili(float(pk.melee) * cm)
		for k in pmel + ceili(float(pk.ranged) * cm):
			var kk := "melee" if k < pmel else "ranged"
			make_dun_unit(kk, Vector2(x + randf_range(-50, 50), DUN_CY + randf_range(-1, 1) * (DUN_CHW - 30.0)), rc)
	var bc: Dictionary = rc.boss
	var tdata: Dictionary = C_en.tiers[clamp(tier + int(rc.tier_add), 1, C_en.tiers.size()) - 1]
	var u := Unit.new()
	u.kind = "wave"
	u.boss = true
	u.dboss = true
	u.droom = i
	u.wing = true
	u.tier = tier
	var bnp: int = n_players() - 1
	u.max_hp = tdata.hp * float(C_en.get("hp_scale", 1.0)) * float(bc.hp_mult) * float(C_dun.get("boss_mult", 1.0)) * float(C_dun.boss_ramp[i]) \
		* (1.0 + float(C_dun.get("per_player_hp", 0.0)) * bnp)
	u.hp = u.max_hp
	u.reduction = tdata.reduction
	u.mres = tdata.reduction
	u.damage = tdata.damage * float(C_en.get("damage_scale", 1.0)) * float(bc.dmg_mult) * float(C_dun.get("boss_mult", 1.0)) * float(C_dun.boss_ramp[i]) \
		* (1.0 + float(C_dun.get("per_player_dmg", 0.0)) * bnp)
	u.range = float(C_wv.range) + 6.0
	u.attack_cd = float(C_wv.attack_cd) / float(C_dun.get("boss_atk_k", 1.0))
	u.speed = float(C_wv.speed) * 0.9 * float(bc.get("speed_mult", 1.0)) * float(C_dun.get("boss_speed_k", 1.0))
	u.size = float(bc.size)
	u.gold = int(tdata.gold * float(bc.gold_mult))
	u.xp = int(tdata.xp * float(bc.xp_mult))
	u.pos = dun_boss_pos(i)
	add_unit(u, 0)
	var mcm: float = 1.0 + float(C_dun.get("mon_count_per_player", 0.0)) * (n_players() - 1)
	var nm := ceili(float(bc.minions_melee) * mcm)
	var nt := nm + ceili(float(bc.minions_ranged) * mcm)
	for k in nt:
		var a := TAU * k / float(nt)
		make_dun_unit("melee" if k < nm else "ranged", dun_boss_pos(i) + Vector2(cos(a), sin(a)) * 190.0, rc)


## Умения босса: slam (круг у босса), rain (круг под героем), summon (призыв).
## Состояние в u.sk[имя] = {t до следующего, w замах, p точка}; ничего не делает, пока героев рядом нет.
func update_dboss(u: Unit, delta: float) -> void:
	var rc: Dictionary = C_dun.rooms[u.droom]
	var bc: Dictionary = rc.boss
	if u.rev_t > 0.0:   # восстаёт из мёртвых: лежит, хохочет и неуязвим
		var was: float = u.rev_t
		u.rev_t -= delta
		u.stun_t = max(u.stun_t, 0.2)
		for lt in [float(C_dun.revive.delay) - 0.1, 3.3, 2.2, 1.1]:   # раскаты смеха
			if was > lt and u.rev_t <= lt:
				fx.append({"type": "snd", "id": "roar", "p": u.pos, "t": 0.05, "max": 0.05})
				fx.append({"type": "ring", "p": u.pos, "r": 260, "t": 0.9, "max": 0.9, "col": Color(0.6, 0.25, 0.9)})
				if lt < 3.0 and lt > 2.0:
					announce("Ха-ха-ха-ха-ха!")
		if u.rev_t <= 0.0:
			var rv: Dictionary = C_dun.revive
			u.revived = true
			u.inv_t = 0.0
			u.hp = u.max_hp * float(rv.hp_frac)
			u.speed *= float(rv.speed_k)
			u.attack_cd /= float(rv.atk_k)
			u.sk.clear()
			announce("Король поднялся вновь, и комнату наполняет едкий дым!")
			fx.append({"type": "ring", "p": u.pos, "r": 320, "t": 1.0, "max": 1.0, "col": Color(0.5, 1.0, 0.3)})
		return
	if nearest_hero(u.pos, AGGRO_R * 1.5) == null:
		return
	# фазы (босс последней комнаты): по доле HP; фаза меняет набор умений и может дать щит-неуязвимость
	var rage := 1.0
	if bc.has("phases"):
		var frac: float = u.hp / max(u.max_hp, 1.0)
		var np := 0 if frac > 0.66 else (1 if frac > 0.33 else 2)
		if np > u.phase:
			u.phase = np
			u.sk.clear()
			var pc: Dictionary = bc.phases[np]
			announce(String(pc.get("say", "")))
			if float(pc.get("inv", 0.0)) > 0.0:
				u.inv_t = float(pc.inv)
			fx.append({"type": "ring", "p": u.pos, "r": 200, "t": 0.8, "max": 0.8, "col": Color(1, 1, 1)})
		var cur: Dictionary = bc.phases[u.phase]
		bc = bc.duplicate()
		bc.merge(cur, true)
		rage = float(cur.get("rage", 1.0))
		if u.revived:
			rage = float(C_dun.revive.rage)
			if bc.has("summon_n"):
				bc["summon_n"] = int(bc.summon_n) + int(C_dun.revive.summon_add)
		if u.inv_t > 0.0:
			u.inv_t -= delta
			if int(u.inv_t * 2.0) != int((u.inv_t + delta) * 2.0):
				fx.append({"type": "ring", "p": u.pos, "r": 70, "t": 0.5, "max": 0.5, "col": Color(1, 0.9, 0.4)})
			if u.inv_t <= 0.0:
				announce("Щит Короля спал: бейте его!")
	var prev = H
	for sn in bc.skills:
		var st: Dictionary = u.sk.get(sn, {})
		if st.is_empty():
			st = {"t": float(bc.get(sn + "_every", 6.0)) * rage, "w": 0.0, "p": u.pos}
			u.sk[sn] = st
		if st.w > 0.0:
			st.w -= delta
			if st.w <= 0.0:
				st.t = float(bc[sn + "_every"]) * rage
				var r: float = float(bc[sn + "_r"])
				var frac: float = float(bc[sn + "_hp_frac"]) * float(C_dun.get("skill_dmg_mult", 1.0))
				for h in heroes:
					if h.dead <= 0.0 and h.pos.distance_to(st.p) < r + 14.0:
						use_hero(h)
						hero_take_damage(d.max_hp * frac)
				fx.append({"type": "impact", "p": st.p, "k": 1.0, "t": 0.15, "max": 0.15, "col": Color.WHITE})
			continue
		st.t -= delta
		if st.t > 0.0:
			continue
		if sn == "slam":
			st.p = u.pos
			st.w = float(bc.slam_wind)
			fx.append({"type": "ring", "p": u.pos, "r": float(bc.slam_r), "t": st.w, "max": st.w, "col": Color(1, 0.35, 0.2)})
		elif sn == "rain":
			var th = nearest_hero(u.pos, AGGRO_R * 1.5)
			if th != null:
				st.p = th.pos
				st.w = float(bc.rain_wind)
				fx.append({"type": "ring", "p": st.p, "r": float(bc.rain_r), "t": st.w, "max": st.w, "col": Color(1, 0.5, 0.2)})
		elif sn == "summon":
			st.t = float(bc.summon_every) * rage
			var alive := 0
			for e in enemies:
				if not e.dboss and e.wing and e.pos.x >= dun_room_x(u.droom):
					alive += 1
			var room_end: float = dun_room_x(u.droom) + DUN_ROOM
			if alive < int(bc.summon_cap):
				for k in int(bc.summon_n):
					var a := TAU * k / float(bc.summon_n)
					var pp: Vector2 = u.pos + Vector2(cos(a), sin(a)) * (u.size + 50.0)
					pp.x = clamp(pp.x, dun_room_x(u.droom) + 30.0, room_end - 30.0)
					var mu := make_dun_unit("melee", pp, rc)
					mu.aggro = true
				fx.append({"type": "ring", "p": u.pos, "r": 120, "t": 0.5, "max": 0.5, "col": Color(0.6, 0.3, 1)})
	use_hero(prev)


## Босс комнаты пал: костёр горит (точка возрождения), остатки комнаты гаснут.
func dungeon_boss_down(u: Unit) -> void:
	dun_cleared = max(dun_cleared, u.droom + 1)
	if has_meta("stats_ref"):
		get_meta("stats_ref").boss_down(u.droom)
	for hh in heroes:
		hh.checkpoint = dun_fire_pos(u.droom)
	var room_end: float = dun_room_x(u.droom) + DUN_ROOM
	for e in enemies.duplicate():
		if e.pos.x <= room_end:
			enemies.erase(e)
			fx.append({"type": "ring", "p": e.pos, "r": 24, "t": 0.3, "max": 0.3, "col": Color(1, 0.6, 0.3)})
	fx.append({"type": "ring", "p": dun_fire_pos(u.droom), "r": 140, "t": 0.8, "max": 0.8, "col": Color(1, 0.7, 0.3)})
	if dun_cleared >= DUN_ROOMS:
		announce("%s пал! Идите к светящемуся кругу" % String(C_dun.rooms[u.droom].boss.name))
	else:
		announce("%s пал, костёр горит! Дальше следующая комната" % String(C_dun.rooms[u.droom].boss.name))


## Лавки у горящих костров подземелья (общий код хоста и гостя).
## Босс подземелья, которого видит HUD: ближайший к герою живой босс в пределах 900 (у гостя dboss нет, ищем по виду твари).
func dun_boss_near(p: Vector2):
	var best = null
	var bd := 900.0
	for u in enemies:
		if u.kind == "wave" and u.size >= 30.0 and u.hp > 0.0:
			var dd: float = u.pos.distance_to(p)
			if dd < bd:
				bd = dd
				best = u
	return best


func ensure_dun_shop() -> void:
	while dun_shops.size() < DUN_ROOMS:   # лавки стоят сразу, но молчат, пока босс комнаты жив
		var sh := add_shop(dun_fire_pos(dun_shops.size()) + Vector2(200.0, 0.0), "Лавка у костра", 150.0)
		sh.spot = -1
		dun_shops.append(sh)
	for k in dun_shops.size():
		dun_shops[k].off = k >= dun_cleared


func step_dungeon(delta: float) -> void:
	if abyss_floor > 0:
		abyss_run.step(delta)
		return
	ensure_dun_shop()
	# коридор следующей комнаты заселяем, когда герой в него вошёл
	if dun_spawned < DUN_ROOMS:
		for h in heroes:
			if h.dead <= 0.0 and h.pos.x > dun_room_x(dun_spawned) - DUN_CORR:
				spawn_dungeon_room(dun_spawned)
				dun_spawned += 1
				break
	read_local_input()
	step_traps(delta)
	for h in heroes:
		use_hero(h)
		update_hero(delta)
	use_hero(local_hero())
	if dun_grace > 0.0:
		dun_grace -= delta
	else:
		update_enemies(delta)
	use_hero(local_hero())
	var n := 0
	var ok := true
	for h in heroes:
		if not h.online or h.dead > 0.0:
			continue
		if h.pos.distance_to(DUN_OUT) < DUN_OUT_R:
			n += 1
		else:
			ok = false
	dun_bs = 0
	for u in enemies.duplicate():
		if u.dboss and u.hp > 0.0:
			update_dboss(u, delta)
			if u.inv_t > 0.0:
				dun_bs |= 1
			if u.phase >= 2:
				dun_bs |= 2
			if u.rev_t > 0.0:
				dun_bs |= 8   # лежит и смеётся
			if u.revived:
				dun_bs |= 6   # ярость и едкий дым
				smoke_tick_t -= delta
				var show_tick := smoke_tick_t <= 0.0
				if show_tick:
					smoke_tick_t = 1.0
				for h in heroes:
					if h.dead <= 0.0 and h.pos.x >= dun_room_x(u.droom) - 20.0:
						use_hero(h)
						hero_take_damage(d.max_hp * float(C_dun.revive.smoke_dps_frac) * delta, true)
						if show_tick:   # раз в секунду: зелёное число и кольцо на герое, чтобы урон от дыма был виден
							add_text(hero_pos + Vector2(0, -34), "−%d дым" % int(d.max_hp * float(C_dun.revive.smoke_dps_frac)), Color(0.55, 0.95, 0.25))
							fx.append({"type": "ring", "p": hero_pos, "r": 60, "t": 0.6, "max": 0.6, "col": Color(0.5, 1.0, 0.3)})
				use_hero(local_hero())
	if ok and n > 0 and dun_cleared >= DUN_ROOMS:
		enter_abyss()   # победа теперь в конце Бездны (этаж 5)


func fires_lit() -> int:
	var n := 0
	for b in 4:
		if open_bridges[b] and fire[b] >= 1.0:
			n += 1
	return n


func update_wings(delta: float) -> void:
	for b in 4:
		if not wing_open[b]:
			continue
		var inside := wing_heroes(b)
		# факел: коснулся — горит, тут же точка возрождения
		if not torch_lit[b]:
			for h in inside:
				if h.pos.distance_to(torch_pos(b)) < float(C_wing.torch_touch) + 20.0:
					torch_lit[b] = true
					for hh in heroes:
						if hh.slot == b or n_players() == 1:
							hh.checkpoint = torch_pos(b) - BRIDGE_DIRS[b] * 40.0
					fx.append({"type": "ring", "p": torch_pos(b), "r": 60, "t": 0.5, "max": 0.5, "col": Color(1, 0.75, 0.35)})
					add_text(torch_pos(b) + Vector2(0, -40), "Факел горит", Color(1, 0.8, 0.4))
					break
		var C_sh: Dictionary = C_wing.shadow
		# холодный костёр: подошёл — из него встаёт Тень героя
		if shadow_state[b] == 0:
			for h in inside:
				if h.pos.distance_to(fire_pos(b)) < float(C_sh.spawn_r):
					spawn_shadow(b)
					break
		# натиск: пока кто-то в крыле, из тьмы впереди лезут твари
		if inside.is_empty() or fire[b] >= 1.0 or shadow_state[b] == 1:
			continue  # пока Тень бьётся, натиск молчит: бой один на один
		wing_pack_t[b] -= delta
		if wing_pack_t[b] > 0.0:
			continue
		var at_fire: bool = false
		wing_pack_t[b] = float(C_wing.pack_every_fire if at_fire else C_wing.pack_every)
		var n_in := 0
		for u in enemies:
			if u.wing and u.bridge == b:
				n_in += 1
		if n_in >= int(C_wing.cap):
			continue
		var far := 0.0
		for h in inside:
			far = max(far, along(h.pos, b))
		spawn_wing_pack(b, min(far + float(C_wing.pack_ahead), wing_end() - 30.0), int(C_wing.pack_size) + (1 if at_fire else 0))


func brazier_pos(b: int, k: int) -> Vector2:
	var side := Vector2(-BRIDGE_DIRS[b].y, BRIDGE_DIRS[b].x) * (1.0 if k == 0 else -1.0)
	return fire_pos(b) - BRIDGE_DIRS[b] * 130.0 + side * (float(C_wing.half_width) - 25.0)


## Тень на свету жаровни (или костра/факела) — без щита.
func shadow_exposed(u: Unit) -> bool:
	return true   # жаровен больше нет: Тень без щита


func spawn_shadow(b: int) -> void:
	var C_sh: Dictionary = C_wing.shadow
	var oh = hero_by_slot.get(b, heroes[0])
	var prev = H
	use_hero(oh)
	var u := Unit.new()
	u.kind = "shadow"
	u.boss = true
	u.tier = tier
	var dps: float = d.damage / max(d.attack_cd, 0.1)
	u.max_hp = d.max_hp * float(C_sh.hp_hero_mult) + dps * float(C_sh.hp_dps_sec)
	u.hp = u.max_hp
	u.reduction = 0.2
	u.mres = 0.2
	u.damage = d.max_hp * float(C_sh.dps_hp_frac) * d.attack_cd   # урон в секунду — доля HP героя: бой длится, а не кончается за пару ударов
	u.nova_dmg = d.max_hp * float(C_sh.nova_hp_frac)
	u.range = float(C_hero.attack_range)
	u.attack_cd = d.attack_cd
	u.speed = float(C_sh.speed)
	u.size = float(C_sh.size)
	u.gold = 0
	u.xp = 0
	u.aggro = true
	u.nova_t = 4.0
	u.dash_t = float(C_sh.dash_every)
	u.pos = fire_pos(b)
	use_hero(prev)
	add_unit(u, b)
	shadow_state[b] = 1
	fx.append({"type": "ring", "p": u.pos, "r": 90, "t": 0.8, "max": 0.8, "col": Color(0.6, 0.2, 1)})
	announce("Из костра встаёт твоя Тень! Зажигай жаровни: в их свете у неё нет щита" if n_players() == 1 else "Из костра встаёт Тень! Жаровни снимают с неё щит")


func update_shadow(u: Unit, delta: float) -> void:
	var C_sh: Dictionary = C_wing.shadow
	var b: int = u.bridge
	var th = null
	var oh = hero_by_slot.get(b)
	if oh and oh.dead <= 0.0 and oh.pos.distance_to(u.pos) < float(C_sh.leash):
		th = oh
	if th == null:
		th = nearest_hero(u.pos, float(C_sh.leash))
	var haste: float = 1.0 + (float(C_sh.ult_haste) if u.rage else 0.0)
	# ярость на половине HP: зовёт тварей и бьёт чаще
	if not u.rage and u.hp <= u.max_hp * float(C_sh.ult_at):
		u.rage = true
		u.nova_t = min(u.nova_t, 1.0)
		spawn_wing_pack(b, along(u.pos, b) + 120.0, int(C_sh.ult_minions))
		fx.append({"type": "ring", "p": u.pos, "r": 140, "t": 0.6, "max": 0.6, "col": Color(0.7, 0.2, 1)})
		announce("Тень в ярости!")
	# тёмная волна: замах (виден кругом), потом удар по всем героям в круге
	if u.wind_t > 0.0:
		u.wind_t -= delta
		if u.wind_t <= 0.0:
			fx.append({"type": "ring", "p": u.pos, "r": float(C_sh.nova_r), "t": 0.35, "max": 0.35, "col": Color(0.55, 0.15, 0.9)})
			for h in heroes:
				if h.dead <= 0.0 and h.pos.distance_to(u.pos) < float(C_sh.nova_r) + 14.0:
					var prev = H
					use_hero(h)
					hero_take_damage(u.nova_dmg)
					use_hero(prev)
		return  # в замахе стоит
	u.nova_t -= delta * haste
	u.dash_t -= delta
	if th != null:
		var dist: float = u.pos.distance_to(th.pos)
		if u.nova_t <= 0.0 and dist < float(C_sh.nova_r) + 60.0:
			u.nova_t = float(C_sh.nova_every)
			u.wind_t = float(C_sh.nova_wind)
			fx.append({"type": "ring", "p": u.pos, "r": float(C_sh.nova_r), "t": u.wind_t, "max": u.wind_t, "col": Color(0.9, 0.3, 1.0)})
			return
		if u.dash_t <= 0.0 and dist > float(C_sh.dash_min):
			# шаг сквозь тень: возникает рядом с героем
			u.dash_t = float(C_sh.dash_every)
			fx.append({"type": "ring", "p": u.pos, "r": 40, "t": 0.3, "max": 0.3, "col": Color(0.5, 0.2, 0.8)})
			u.pos = clamp_walk(th.pos + (u.pos - th.pos).normalized() * (u.range * 0.6 + 20.0), u.size)
			fx.append({"type": "ring", "p": u.pos, "r": 40, "t": 0.3, "max": 0.3, "col": Color(0.5, 0.2, 0.8)})
		var reach: float = min(u.range, 110.0) + 16.0 + u.size   # Тень подходит вплотную: так её можно завести в свет жаровни
		if dist > reach * 0.9:
			u.pos = clamp_walk(u.pos + (th.pos - u.pos).normalized() * u.speed * delta, u.size)
		elif u.cd_left <= 0.0:
			u.cd_left = u.attack_cd / haste
			if u.range > 100.0:
				fx.append({"type": "shot", "a": u.pos, "b": th.pos, "t": 0.15, "max": 0.15, "col": Color(0.6, 0.2, 0.9)})
			var prev = H
			use_hero(th)
			hero_take_damage(u.damage)
			use_hero(prev)
		return
	# героя рядом нет: Тень идёт гасить Маяк
	var dl: float = u.pos.distance_to(LH) - LH_R - u.size
	if dl > u.range:
		u.pos = clamp_walk(u.pos + (LH - u.pos).normalized() * u.speed * delta, u.size)
	elif u.cd_left <= 0.0:
		u.cd_left = u.attack_cd
		var ld: float = u.damage * float(C_sh.lh_dmg_mult)
		light -= ld
		light_dmg_by_kind["shadow"] = light_dmg_by_kind.get("shadow", 0.0) + ld
		fx.append({"type": "ring", "p": LH, "r": LH_R + 6, "t": 0.15, "max": 0.15, "col": Color(0.6, 0.2, 1)})


## Тень повержена: осколок Линзы хозяину крыла, костёр загорается.
func shadow_down(u: Unit) -> void:
	var b: int = u.bridge
	shadow_state[b] = 2
	var oh = hero_by_slot.get(b, H)
	var prev = H
	use_hero(oh)
	var rs := int(C_wing.shadow.reward_stats)
	for k in H.stats.keys():
		H.stats[k] = int(H.stats[k]) + rs
	recalc()
	add_text(oh.pos + Vector2(0, -50), "Осколок Линзы: +%d ко всем статам" % rs, Color(0.75, 0.85, 1.0))
	use_hero(prev)
	light_fire(b)


func light_fire(b: int) -> void:
	if fire[b] >= 1.0:
		return
	fire[b] = 1.0
	for hh in heroes:
		if hh.slot == b or n_players() == 1:
			hh.checkpoint = fire_pos(b) - BRIDGE_DIRS[b] * 60.0
	fx.append({"type": "ring", "p": fire_pos(b), "r": 120, "t": 0.8, "max": 0.8, "col": Color(1, 0.7, 0.3)})
	# твари натиска сгорают в свете костра
	for e in enemies.duplicate():
		if e.wing and e.bridge == b:
			enemies.erase(e)
			fx.append({"type": "ring", "p": e.pos, "r": 24, "t": 0.3, "max": 0.3, "col": Color(1, 0.6, 0.3)})
	if fires_lit() >= n_players():
		announce("Тень повержена! Ключ у вас: встаньте в свой портал у Маяка" if n_players() == 1 else "Все Тени повержены! Встаньте каждый в свой портал у Маяка")
		return
	announce("Тень повержена! Костров горит: %d из %d" % [fires_lit(), n_players()])


func spawn_wing_pack(b: int, at: float, n: int) -> void:
	var tdata: Dictionary = C_en.tiers[clamp(tier, 1, C_en.tiers.size()) - 1]
	var kinds := ["melee", "melee", "ranged"]
	for i in n:
		var kk: String = kinds[i % kinds.size()]
		if not C_en.kinds.has(kk):
			kk = C_en.kinds.keys()[0]
		var kd: Dictionary = C_en.kinds[kk]
		var u := Unit.new()
		u.kind = kk
		u.tier = tier
		u.max_hp = tdata.hp * kd.hp_mult * float(C_en.get("hp_scale", 1.0))
		u.hp = u.max_hp
		u.reduction = tdata.reduction
		u.mres = tdata.reduction
		u.damage = tdata.damage * kd.damage_mult * float(C_en.get("damage_scale", 1.0))
		u.range = kd.range
		u.attack_cd = kd.attack_cd
		u.speed = kd.speed * randf_range(0.9, 1.1)
		u.size = kd.size
		u.gold = int(tdata.gold)
		u.xp = int(tdata.xp)
		u.wing = true
		u.aggro = true
		var pm: float = float(C_wing.get("power_mult", 1.0))  # натиск крыла сильнее обычного потока
		u.max_hp *= pm
		u.hp = u.max_hp
		u.damage *= pm
		u.pos = bridge_point(b, min(at + randf_range(-40, 40), wing_end() - u.size), randf_range(-1, 1) * (float(C_wing.half_width) - 25.0))
		add_unit(u, b)


## Отладка и плейтест финала: гнёзда сразу погашены (?wing в адресе, -- --wing).
func debug_open_wings() -> void:
	for ns in nests:
		ns.hp = 0.0
		open_wing(int(ns.bridge))


## Правило «3 бесплатных возрождения, дальше только Крест»: в игре (под Main) включено, в боте-симуляторе выключено.
func respawn_limited() -> bool:
	var par = get_parent()
	return par != null and par.get("is_dev") != null


func free_respawns_left() -> int:
	return max(0, int(C_hero.get("free_respawns", 3)) - deaths)


## dev-версия (в вебе: /dev/ или ?dev; в десктопных прогонах всегда).
func is_dev_build() -> bool:
	var par = get_parent()
	return not OS.has_feature("web") or (par != null and par.get("is_dev") == true)


## Герой стоит в едком дыму финального босса.
func in_caustic(h) -> bool:
	return dungeon and (dun_bs & 4) != 0 and h.pos.x >= dun_room_x(DUN_ROOMS - 1) - 20.0


## Порог Тьмы текущего (или данного) героя: словарь дебафов из darkness.json, {} — без дебафов.
func dark_tier(h = null) -> Dictionary:
	var v: float = (h if h else H).dark
	var best := {}
	for t in C_dark.get("tiers", []):
		if v >= float(t.at):
			best = t
	return best


func dark_level(h = null) -> int:
	var v: float = (h if h else H).dark
	var n := 0
	for t in C_dark.get("tiers", []):
		if v >= float(t.at):
			n += 1
	return n


# ================= Эффекты на герое (иконки у рамки героя) =================
# id эффекта: "b:<умение>" бафф умения (b:seal — Печать), "z:<слот>:<умение>" зона союзника (Колокол),
# stealth, roar, shield, drain, dark, light, aura, item_aura, awaken.
# Время: секунды до конца или -1 — пока держится условие (стоишь в свете, аура, навсегда).

## Активные эффекты героя: [[id, осталось с], …], дебафы первыми. Гость берёт список из снимка хоста.
func hero_effects(h) -> Array:
	if h == null:
		return []
	if net_role == "guest":
		return h.fx_net
	var out := []
	if h.dead > 0.0:
		return out
	var ab = h.abil
	if dark_level(h) > 0:
		out.append(["dark", -1.0])
	if in_caustic(h):
		out.append(["caustic", -1.0])
	if h.stun_t > 0.0:
		out.append(["stun", h.stun_t])
	if h.slow_t > 0.0:
		out.append(["slow", h.slow_t])
	if abyss_floor > 0:
		out += abyss_run.hero_effects(h)
	for k in ab.buffs.keys():
		out.append(["b:" + String(k), float(ab.buffs[k].t)])
	if h.stealth_t > 0.0:
		out.append(["stealth", h.stealth_t])
	if h.buff_t > 0.0:
		out.append(["roar", h.buff_t])
	if h.shield > 0.0 and h.shield_t > 0.0:
		out.append(["shield", h.shield_t])
	if not ab.drain.is_empty() and ab.drain.t > 0.0:
		out.append(["drain", float(ab.drain.t)])
	var zs := {}
	for z in zones:
		if z.type == "wall" or z.has("shells") or z.has("strikes") or h.pos.distance_to(z.pos) > z.r:
			continue
		if float(z.get("haste", 0.0)) > 0.0 or float(z.get("heal_pct", 0.0)) > 0.0 or z.get("invuln", false) or float(z.get("armor", 0.0)) > 0.0:
			var zid := "z:%d:%s" % [int(z.get("own", 0)), z.type]
			zs[zid] = max(float(zs.get(zid, 0.0)), float(z.t))
	for zid in zs:
		out.append([zid, zs[zid]])
	if h.pos.distance_to(LH) < ISLAND_R:
		out.append(["light", -1.0])
	if ab.passive("aura") != null:
		out.append(["aura", -1.0])
	if not item_aura().is_empty():
		out.append(["item_aura", -1.0])
	if h.level >= int(h.C.get("max_level", 25)):
		out.append(["awaken", -1.0])
	return out


## Лучшая аура вещей среди всех героев: {armor, regen, who, item} или {}.
func item_aura() -> Dictionary:
	var best := {}
	for oh in heroes:
		for id in oh.items:
			var it: Dictionary = C_items.items.get(id, {})
			var f: Dictionary = it.get("fx", {})
			if f.has("aura_armor") or f.has("aura_regen"):
				if best.is_empty() or float(f.get("aura_armor", 0.0)) > float(best.armor):
					best = {"armor": float(f.get("aura_armor", 0.0)), "regen": float(f.get("aura_regen", 0.0)), "who": oh, "item": id}
	return best


## Умение по id у героя (или у любого героя, если h = null).
func find_ability(h, id: String) -> Array:
	for oh in ([h] if h else heroes):
		if oh == null or oh.abil == null:
			continue
		for a in oh.abil.list:
			if a.id == id:
				return [oh, a]
	return []


## Описание эффекта для подсказки: {name, icon, col, kind (buff/debuff/aura), lines, until}.
## Работает и у гостя: берёт ранги умений и предметы из снимка.
func effect_info(h, id: String) -> Dictionary:
	var BUFF := Color(0.55, 0.95, 0.55)
	var info := {"name": id, "icon": "", "col": BUFF, "kind": "buff", "lines": [], "until": ""}
	var L: Array = info.lines
	if id.begins_with("b:"):
		var bid := id.substr(2)
		if bid == "seal":
			for a in h.abil.list:
				var sk := String(a.get("seal", {}).get("kind", ""))
				if sk in ["overdrive", "rage", "beast", "sky_fury"]:
					info.name = String(a.seal.name)
					info.icon = String(a.get("icon", ""))
					info.col = Color(1.0, 0.85, 0.4)
					L.append("Печать умения «%s»" % String(a.name))
					_fx_lines(L, a.seal, null, h)
					break
		else:
			var fa: Array = find_ability(h, bid)
			if not fa.is_empty():
				var a: Dictionary = fa[1]
				info.name = String(a.name)
				info.icon = String(a.get("icon", ""))
				info.col = Color(1.0, 0.7, 0.35)
				_fx_lines(L, a, h.abil, h)
	elif id.begins_with("z:"):
		var parts := id.split(":")
		var owner = hero_by_slot.get(int(parts[1]))
		var fa: Array = find_ability(owner, parts[2]) if owner else []
		if not fa.is_empty():
			var a: Dictionary = fa[1]
			info.name = String(a.name)
			info.icon = String(a.get("icon", ""))
			info.col = Color(1.0, 0.95, 0.6)
			if owner != h:
				L.append("От союзника: %s" % String(owner.C.get("name", "Смотритель")))
			_fx_lines(L, a, owner.abil, h)
			info.until = "Пока стоишь в круге"
	else:
		match id:
			"stealth":
				var fa: Array = find_ability(h, "mist_step")
				info.name = String(fa[1].name) if not fa.is_empty() else "Туман"
				info.icon = "mist_step"
				info.col = Color(0.7, 0.75, 1.0)
				L.append("Твари тебя не видят")
				if not fa.is_empty():
					L.append("Скорость +%d%%" % int(round(float(fa[1].get("speed", 0.5)) * 100)))
				L.append("Первый удар из тумана сильнее и снимает туман")
			"roar":
				var fa: Array = find_ability(null, "roar")
				info.name = "Боевой рёв"
				info.icon = "roar"
				info.col = Color(1.0, 0.6, 0.35)
				var hs: float = h.buff_haste if h.buff_haste > 0.0 else (float(fa[0].abil.val(fa[1], "haste")) if not fa.is_empty() else 0.0)
				var sp: float = h.buff_speed if h.buff_speed > 0.0 else (float(fa[0].abil.val(fa[1], "speed")) if not fa.is_empty() else 0.0)
				if not fa.is_empty() and fa[0] != h:
					L.append("От союзника: %s" % String(fa[0].C.get("name", "Смотритель")))
				if hs > 0.0:
					L.append("Темп атаки +%d%%" % int(round(hs * 100)))
				if sp > 0.0:
					L.append("Скорость +%d%%" % int(round(sp * 100)))
			"shield":
				info.name = "Щит"
				info.icon = "fx_shield"
				info.col = Color(0.6, 0.85, 1.0)
				var fa: Array = find_ability(null, "alarm")
				if not fa.is_empty():
					L.append("От умения «%s»" % String(fa[1].name))
				L.append("Поглотит ещё %d урона" % int(ceil(h.shield)))
			"drain":
				var fa: Array = find_ability(h, "rod")
				info.name = String(fa[1].name) if not fa.is_empty() else "Громоотвод"
				info.icon = "rod"
				info.col = Color(0.65, 0.8, 1.0)
				L.append("Тянет здоровье из крупной твари")
				if not fa.is_empty():
					L.append("Лечит на %d%% нанесённого урона" % int(round(float(fa[1].get("heal", 0.5)) * 100)))
			"dark":
				var t := dark_tier(h)
				var lv := dark_level(h)
				info.name = "Тьма %s" % ["", "I", "II", "III", "IV"][clamp(lv, 0, 4)]
				info.icon = "fx_dark"
				info.col = Color(0.8, 0.5, 1.0)
				info.kind = "debuff"
				if float(t.get("dmg_taken", 0.0)) > 0.0:
					L.append("Урон по тебе +%d%%" % int(round(float(t.dmg_taken) * 100)))
				if t.get("no_regen", false):
					L.append("Своё восстановление здоровья не работает")
				if t.has("spell_mult"):
					L.append("Умения слабее на %d%%" % int(round((1.0 - float(t.spell_mult)) * 100)))
				if t.has("strike_pct"):
					L.append("Тени бьют: −%d%% здоровья каждые %s с" % [int(round(float(t.strike_pct) * 100)), _num(float(t.strike_every))])
				if in_light(h.pos):
					info.until = "В свете Маяка пройдёт за ~%d с" % int(ceil(h.dark / float(C_dark.decay_per_sec)))
				else:
					info.until = "Растёт вне света Маяка. Вернись в свет"
			"poison", "cold", "frozen":
				abyss_run.effect_info(h, id, info, L)
			"stun":
				info.name = "Оглушение"
				info.icon = "fx_stun"
				info.col = Color(1.0, 0.85, 0.3)
				info.kind = "debuff"
				L.append("Не можешь ходить, бить и применять умения")
				L.append("Наступил на ловушку")
			"slow":
				info.name = "Замедление"
				info.icon = "fx_slow"
				info.col = Color(0.5, 0.8, 1.0)
				info.kind = "debuff"
				L.append("Скорость −%d%%" % int(round(TRAP_SLOW_K * 100)))
				L.append("Наступил на ловушку")
			"caustic":
				var rv: Dictionary = C_dun.revive
				info.name = "Едкий дым"
				info.icon = "fx_dark"
				info.col = Color(0.55, 0.95, 0.25)
				info.kind = "debuff"
				L.append("Теряешь %s%% здоровья каждую секунду" % _num(float(rv.smoke_dps_frac) * 100))
				L.append("Лечение и восстановление не работают")
				L.append("От поднявшегося Короля")
				info.until = "Дым заполнил всю комнату. Победи Короля или выйди из комнаты"
			"light":
				info.name = "Свет Маяка"
				info.icon = "fx_light"
				info.col = Color(1.0, 0.85, 0.45)
				info.kind = "aura"
				L.append("Лечит %s%% здоровья в секунду" % _num(float(h.C.get("light_regen_pct", 0.06)) * 100))
				L.append("Тьма спадает")
				info.until = "Пока стоишь на площади Маяка"
			"aura":
				var a = h.abil.passive("aura")
				info.name = String(a.name) if a else "Аура"
				info.icon = String(a.get("icon", "fx_aura")) if a else "fx_aura"
				info.col = Color(1.0, 0.95, 0.6)
				info.kind = "aura"
				if a:
					L.append("Броня +%s" % _num(float(h.abil.val(a, "armor"))))
					L.append("Здоровье +%s в с" % _num(float(h.abil.val(a, "regen"))))
				info.until = "Постоянно (пассивка)"
			"item_aura":
				var au := item_aura()
				info.name = String(C_items.items.get(au.get("item", ""), {}).get("name", "Аура вещи"))
				info.icon = String(C_items.items.get(au.get("item", ""), {}).get("icon", "fx_aura"))
				info.col = Color(1.0, 0.8, 0.4)
				info.kind = "aura"
				if not au.is_empty() and au.who != h:
					L.append("От союзника: %s" % String(au.who.C.get("name", "Смотритель")))
				if float(au.get("armor", 0.0)) > 0.0:
					L.append("Броня +%s" % _num(float(au.armor)))
				if float(au.get("regen", 0.0)) > 0.0:
					L.append("Здоровье +%s в с" % _num(float(au.regen)))
				info.until = "Аура вещи, действует на всех"
			"awaken":
				var aw: Dictionary = h.C.get("awaken", {})
				info.name = "Пробуждение"
				info.icon = "fx_awaken"
				info.col = Color(1.0, 0.88, 0.55)
				info.kind = "aura"
				L.append("Сила умений +%d%%" % int(round(float(aw.get("spell_amp", 0.3)) * 100)))
				L.append("Перезарядка −%d%%" % int(round((1.0 - float(aw.get("cd_mult", 0.85))) * 100)))
				info.until = "Навсегда (%d уровень)" % int(h.C.get("max_level", 25))
	return info


## Строки «Темп атаки +40%», «Броня +12»… из чисел умения (по рангу) или Печати.
func _fx_lines(L: Array, a: Dictionary, ab, h) -> void:
	var v := func(k: String) -> float:
		return float(ab.val(a, k, 0.0)) if ab else float(a.get(k, 0.0))
	var n0 := L.size()
	if v.call("haste") > 0.0:
		L.append("Темп атаки +%d%%" % int(round(v.call("haste") * 100)))
	if v.call("speed") > 0.0 and v.call("speed") < 5.0:
		L.append("Скорость +%d%%" % int(round(v.call("speed") * 100)))
	if v.call("armor") > 0.0:
		L.append("Броня +%s" % _num(v.call("armor")))
	if v.call("hp_pct") > 0.0:
		L.append("Здоровье +%d%%" % int(round(v.call("hp_pct") * 100)))
	var dm: float = v.call("dmg_mult") if a.has("dmg_mult") else v.call("mult")
	if dm > 1.0:
		L.append("Удары ×%s" % _num(dm))
	if v.call("heal_pct") > 0.0:
		L.append("Лечит %s%% здоровья в с" % _num(v.call("heal_pct") * 100))
	if a.get("invuln", false):
		L.append("Неуязвим")
	if L.size() == n0 and a.has("desc"):
		L.append(String(a.desc))  # чисел нет — словами из описания умения


func _num(x: float) -> String:
	var s := ("%.1f" % x).replace(".", ",")
	return s.trim_suffix(",0")


## Мост, на котором (или напротив которого) точка p.
func bridge_at(p: Vector2) -> int:
	var best := 0
	var bd := -INF
	var v := p - LH
	for b in 4:
		if open_bridges[b]:
			var dd: float = v.dot(BRIDGE_DIRS[b])
			if dd > bd:
				bd = dd
				best = b
	return best


func spawn_pos(b: int, extra := 0.0) -> Vector2:
	return bridge_point(b, SPAWN_DIST + randf_range(-20, 30) + extra, randf_range(-SPAWN_HW, SPAWN_HW))


func rand_spawn_pos() -> Vector2:
	return spawn_pos(0)


func add_unit(u: Unit, b: int) -> void:
	u.id = next_uid
	next_uid = next_uid % 65000 + 1
	u.bridge = b
	enemies.append(u)


func nests_alive() -> int:
	var n := 0
	for ns in nests:
		if ns.hp > 0:
			n += 1
	return n


## В Шторм золото за тварей не начисляется, пока цело гнездо моста, с которого они пришли
## (run_timeline.storm_gold = false). Погасили гнездо — его мост снова платит.
func storm_no_gold(b: int) -> bool:
	if not storm or bool(C_tl.get("storm_gold", true)):
		return false
	for ns in nests:
		if int(ns.bridge) == b:
			return ns.hp > 0
	return false


func nearest_nest(p: Vector2) -> Dictionary:
	var best: Dictionary = nests[0] if nests.size() > 0 else {}
	var bd := INF
	for ns in nests:
		if ns.hp > 0 and ns.pos.distance_to(p) < bd:
			bd = ns.pos.distance_to(p)
			best = ns
	return best


func spawn_stream() -> void:
	var tdata: Dictionary = C_en.tiers[clamp(tier, 1, C_en.tiers.size()) - 1]
	for b in 4:
		if bridge_hot(b):
			spawn_stream_on(b, tdata)


## Смягчение Шторма: твари потока и волн слабее на storm_creep_mult (run_timeline.json).
func storm_ease(u: Unit) -> void:
	if not storm:
		return
	var m := float(C_tl.get("storm_creep_mult", 1.0))
	u.max_hp *= m
	u.hp = u.max_hp
	u.damage *= m


func spawn_stream_on(b: int, tdata: Dictionary) -> void:
	# active_bridges из таймлайна множит поток на каждом мосту (для подстройки сложности)
	for g in C_tl.spawn_groups:
		var kd: Dictionary = C_en.kinds[g.kind]
		for i in int(g.count) * int(C_tl.active_bridges):
			var u := Unit.new()
			u.kind = g.kind
			u.tier = tier
			u.max_hp = tdata.hp * kd.hp_mult * float(C_en.get("hp_scale", 1.0))
			u.hp = u.max_hp
			u.reduction = tdata.reduction
			u.mres = tdata.reduction
			apply_variant(u, g.kind, i, int(g.count) * int(C_tl.active_bridges))
			u.damage = tdata.damage * kd.damage_mult * float(C_en.get("damage_scale", 1.0))
			u.range = kd.range
			u.attack_cd = kd.attack_cd
			u.speed = kd.speed * randf_range(0.9, 1.1)
			u.size = kd.size
			u.gold = int(tdata.gold)
			u.xp = int(tdata.xp)
			u.pos = spawn_pos(b, i * 14)
			storm_ease(u)
			add_unit(u, b)


## Бронированные (удары слабее) и тронутые Мглой (умения слабее): доля share пачки своего вида с тира from_tier.
func apply_variant(u: Unit, kind: String, i: int, n: int) -> void:
	var vs: Dictionary = C_en.get("variants", {})
	var vi := 0
	for vk in vs.keys():
		vi += 1
		var v: Dictionary = vs[vk]
		if String(v.on) != kind or tier < int(v.from_tier) or i >= int(round(n * float(v.share))):
			continue
		u.variant = vi
		u.reduction = clamp(u.reduction + float(v.phys), 0.0, 0.9)
		u.mres = clamp(u.mres + float(v.magic), 0.0, 0.9)
		u.max_hp *= float(v.get("hp_mult", 1.0))
		u.hp = u.max_hp
		if not variant_seen.has(vk):
			variant_seen[vk] = true
			announce(String(v.hint))


func spawn_herald() -> void:
	if nests_alive() == 0:
		return
	for b in 4:
		if bridge_hot(b):
			spawn_herald_on(b)
	announce("Вестник Мглы на мосту" if n_players() == 1 else "Вестники Мглы на мостах")


func spawn_herald_on(b: int) -> void:
	var h: Dictionary = C_en.herald
	var stat: float = tier * float(C_tl.difficulty) * 50.0
	var u := Unit.new()
	u.kind = "herald"
	u.tier = tier
	u.max_hp = (h.hp_base + stat * h.hp_per_stat) * float(C_en.get("hp_scale", 1.0))
	u.hp = u.max_hp
	u.reduction = h.reduction
	u.mres = h.reduction
	u.damage = (h.dmg_base + stat * h.dmg_per_stat) * float(C_en.get("damage_scale", 1.0))
	u.range = h.range
	u.attack_cd = h.attack_cd
	u.speed = h.speed
	u.size = h.size
	u.gold = int(h.gold_per_tier * tier)
	u.xp = int(h.xp_per_tier * tier)
	u.pos = spawn_pos(b)
	add_unit(u, b)


func spawn_wave(n: int) -> void:
	var w := C_wv
	var hp: float = min(w.hp_base + w.hp_per_wave * (n - 1), w.hp_cap)
	var dmg: float = w.dmg_coef * pow(n, w.dmg_exp) * w.dmg_scale
	var g: int = int(min(w.gold_per_wave * (n + 1), w.gold_cap))
	var count: int = (int(w.count_base) + int(ceil(n / 2.0))) * int(C_tl.active_bridges)
	if nests_alive() == 0:
		return  # гнёзда погашены: волнам неоткуда идти
	for b in 4:
		if bridge_hot(b):
			spawn_wave_on(b, n, count, hp, dmg, g)
			if n >= int(w.get("boss", {}).get("from_wave", 999)):
				spawn_boss_on(b, n, hp, dmg, g)
	announce("Большая волна %d: %d тварей и вожак" % [n, count * n_players()] if n >= int(w.get("boss", {}).get("from_wave", 999)) else "Большая волна %d: %d тварей" % [n, count * n_players()])


func spawn_wave_on(b: int, n: int, count: int, hp: float, dmg: float, g: int) -> void:
	var w := C_wv
	for i in count:
		var u := Unit.new()
		u.kind = "wave"
		u.tier = n
		u.max_hp = hp
		u.hp = hp
		u.reduction = w.reduction
		u.mres = w.reduction
		u.damage = dmg
		storm_ease(u)
		u.range = w.range
		u.attack_cd = w.attack_cd
		u.speed = w.speed
		u.size = w.size
		u.gold = g
		u.xp = int(w.xp)
		u.pos = spawn_pos(b, 40 + (i % 3) * 30)
		add_unit(u, b)


func spawn_boss_on(b: int, n: int, hp: float, dmg: float, g: int) -> void:
	var w := C_wv
	var bc: Dictionary = w.boss
	var u := Unit.new()
	u.kind = "wave"
	u.boss = true
	u.tier = n
	u.max_hp = hp * float(bc.hp_mult)
	u.hp = u.max_hp
	u.reduction = w.reduction
	u.mres = w.reduction
	u.damage = dmg * float(bc.dmg_mult)
	u.range = w.range + 6
	u.attack_cd = w.attack_cd
	u.speed = w.speed * 0.9
	u.size = float(bc.size)
	u.gold = int(g * float(bc.gold_mult))
	u.xp = int(w.xp) * 3
	u.pos = spawn_pos(b, 10)
	add_unit(u, b)


# ================= Герой =================

func new_unit() -> Unit:
	return Unit.new()


## Ловушки Бездны: плиты в полу, почти незаметны. kind: "stun" (3 с) или "slow" (5 с, −40% скорости).
## Раскладку задаёт каркас этажей: add_trap(pos, kind) / scatter_traps(rects, n, seed). Сработавшая плита вспыхивает и взводится заново.
const TRAP_R := 30.0
const TRAP_REARM := 8.0
const TRAP_STUN := 3.0
const TRAP_SLOW := 5.0
const TRAP_SLOW_K := 0.4
var traps: Array = []   # {pos, kind, cd, flash}


func add_trap(pos: Vector2, kind: String) -> void:
	traps.append({"pos": pos, "kind": kind, "cd": 0.0, "flash": 0.0})


## n ловушек в прямоугольниках rects (Rect2 в мировых координатах), поровну двух видов; seed — одинаков у всех игроков.
func scatter_traps(rects: Array, n: int, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	for i in n:
		var r: Rect2 = rects[rng.randi() % rects.size()]
		add_trap(Vector2(rng.randf_range(r.position.x, r.end.x), rng.randf_range(r.position.y, r.end.y)), "stun" if i % 2 == 0 else "slow")


func step_traps(delta: float) -> void:
	for t in traps:
		t.cd = max(t.cd - delta, 0.0)
		t.flash = max(t.flash - delta, 0.0)
		if t.cd > 0.0:
			continue
		for h in heroes:
			if h.dead > 0.0 or not h.online or h.pos.distance_to(t.pos) > TRAP_R:
				continue
			t.cd = TRAP_REARM
			t.flash = 1.2
			if t.kind == "stun":
				h.stun_t = TRAP_STUN
			else:
				h.slow_t = TRAP_SLOW
			fx.append({"type": "ring", "p": t.pos, "r": 90.0, "t": 0.5, "max": 0.5, "col": Color(1, 0.85, 0.3) if t.kind == "stun" else Color(0.5, 0.8, 1.0)})
			if h == local_hero():
				announce("Ловушка! " + ("Оглушение" if t.kind == "stun" else "Замедление"))
			break


## Отладка: подземелье с рядом ловушек в коридоре (-- --traps).
func debug_traps() -> void:
	enter_dungeon()
	for k in 8:
		add_trap(Vector2(DUN_IN.x + 260.0 + k * 120.0, DUN_CY + (k % 3 - 1) * 60.0), "stun" if k % 2 == 0 else "slow")


func update_hero(delta: float) -> void:
	H.stun_t -= delta
	H.slow_t -= delta
	if H.stun_t > 0.0:
		attack_cd_left = max(attack_cd_left, 0.1)
	attack_cd_left -= delta
	recall_cd_left -= delta
	H.stealth_t -= delta
	H.buff_t -= delta
	abil.tick(delta)
	hero_shield_t -= delta
	if hero_shield_t <= 0.0:
		hero_shield = 0.0
	if hero_dead > 0.0:
		hero_dead -= delta
		if hero_dead <= 0.0:
			hero_dead = 0.0
			hero_pos = H.checkpoint if H.checkpoint != Vector2.ZERO else hero_home()
			hero_hp = d.max_hp
			if abyss_floor > 0:
				abyss_run.hook("on_hero_revived", [H])
		return

	# Движение: стик своего игрока (read_local_input) или пришедший по сети
	var mv: Vector2 = H.mv
	var beam_k := 0.35 if not abil.beam_s.is_empty() else 1.0   # Луч рассвета: стик ведёт луч, шаг медленнее
	if mv.length() > 0.05 and H.stun_t <= 0.0 and not H.ab_frozen:
		hero_dir = mv.normalized() if beam_k == 1.0 else abil.beam_s.dir
		hero_pos = clamp_walk(hero_pos + mv * float(C_hero.speed) * hero_speed_k() * beam_k * delta, 16.0)

	# Тьма: вне света копится, в свете спадает; на порогах — дебафы
	var lit: bool = dungeon or arena_on or in_light(hero_pos) or abil.lumen_radius() > 0.0   # в подземелье Тьма не копится (пока без света костров)
	H.dark = clamp(H.dark + (-float(C_dark.decay_per_sec) if lit else float(C_dark.gain_per_sec)) * delta, 0.0, 100.0)
	var dt: Dictionary = dark_tier()
	if dt.has("strike_pct"):
		H.dark_hit_t -= delta
		if H.dark_hit_t <= 0.0:
			H.dark_hit_t = float(dt.strike_every)
			add_text(hero_pos + Vector2(0, -34), "тень", Color(0.7, 0.45, 1.0))
			hero_take_damage(d.max_hp * float(dt.strike_pct))
			if hero_dead > 0.0:
				return
	else:
		H.dark_hit_t = 1.0  # первый удар тени — через секунду после порога

	# Регенерация; в свете Маяка и у Колокола лечит сильнее, во тьме своя регенерация гаснет
	var zm: Array = abil.hero_zone_mods()
	var regen: float = (0.0 if dt.get("no_regen", false) else d.regen) + d.max_hp * zm[1]
	if hero_pos.distance_to(LH) < ISLAND_R:
		regen += d.max_hp * float(C_hero.light_regen_pct)
	if dungeon and (dun_bs & 4) != 0 and hero_pos.x >= dun_room_x(DUN_ROOMS - 1) - 20.0:
		regen *= float(C_dun.revive.smoke_regen_k)   # едкий дым не даёт лечиться
	hero_hp = min(hero_hp + regen * delta, d.max_hp)
	# Огненный плащ: раз в полсекунды жжёт всех рядом
	if d.get("burn", 0.0) > 0.0 or d.get("burn_pct", 0.0) > 0.0:
		H.burn_t -= delta
		if H.burn_t <= 0.0:
			H.burn_t = 0.5
			if d.get("burn_pct", 0.0) > 0.0:
				fx.append({"type": "ring", "p": hero_pos, "r": 110.0, "t": 0.5, "max": 0.5, "col": Color(1, 0.5, 0.15)})   # тлеющее кольцо в такт жжению
			for o in enemies.duplicate():
				if not o.ally and o.hp > 0.0 and o.pos.distance_to(hero_pos) <= 110.0 + o.size:
					# % от HP цели; вожакам, Вестникам, боссам и гнёздам в 5 раз меньше
					var k: float = 0.2 if (o.boss or o.dboss or o.kind in ["herald", "nest", "shadow"]) else 1.0
					damage_target(o, d.burn * 0.5 + d.get("burn_pct", 0.0) * o.max_hp * k * 0.5, true, "magic")

	# Атака ближайшей цели: сама (авто) или пока зажата кнопка атаки
	if attack_cd_left <= 0.0 and H.stun_t <= 0.0 and (H.auto_attack or H.attack_hold) and not is_key_carrier(H) and not H.ab_frozen and not H.ab_noatk:
		var target = nearest_target(float(C_hero.attack_range))
		if target != null:
			attack_cd_left = d.attack_cd / (1.0 + max(zm[0], H.buff_haste if H.buff_t > 0.0 else 0.0))
			var tp: Vector2 = target.pos if target is Unit else target["pos"]
			if H.mv.length() <= 0.05 and tp != hero_pos:
				hero_dir = (tp - hero_pos).normalized()  # стоя разворачивается к цели (видно удар, у гостей тоже)
			fx.append({"type": "shot", "a": hero_pos, "b": tp, "t": 0.12, "max": 0.12, "col": Color(0.95, 0.95, 0.8)})
			var tgt_inv: bool = target is Unit and target.dboss and target.inv_t > 0.0   # босс неуязвим: ни урона, ни вампиризма
			var dmg: float = abil.on_attack(target, d.damage * zm[4])
			if H.stealth_t > 0.0:
				# удар из тумана: бонус и туман спадает
				H.stealth_t = 0.0
				dmg += H.stealth_dmg
				add_text(tp + Vector2(0, -30), "%d!" % int(dmg), Color(0.75, 0.8, 1.0))
			if d.get("crit_chance", 0.0) > 0.0 and randf() < d.crit_chance:
				dmg *= d.crit_mult
				add_text(tp + Vector2(0, -24), "%d!" % int(dmg), Color(1, 0.5, 0.3))
			dmg += d.get("onhit", 0.0) + d.get("onhit_pct", 0.0) * dmg  # Сфера: плоская добавка и % к удару
			if d.get("lifesteal", 0.0) > 0.0 and not tgt_inv:
				hero_hp = min(hero_hp + dmg * d.lifesteal, d.max_hp)
			# Ближний бой: размашистый удар задевает соседей цели (cleave в hero/heroes.json)
			var cl: Dictionary = C_hero.get("cleave", {})
			if cl.size() > 0 and target is Unit:
				for o in enemies.duplicate():
					if o != target and not o.ally and o.pos.distance_to(tp) <= float(cl.radius) + o.size:
						damage_target(o, dmg * float(cl.pct), false, "phys")
			damage_target(target, dmg, false, "phys")


## Множитель скорости текущего героя H (туман, рёв, зоны). Гость считает им шаг своего героя.
func hero_speed_k() -> float:
	var k: float = 1.0 + H.d.get("move", 0.0) + (H.stealth_speed if H.stealth_t > 0.0 else 0.0) + (H.buff_speed if H.buff_t > 0.0 else 0.0) + abil.hero_zone_mods()[5] + H.ab_move
	return k * (0.0 if H.stun_t > 0.0 else (1.0 - TRAP_SLOW_K if H.slow_t > 0.0 else 1.0))


## Стик своего игрока: экранный стик HUD или клавиатура.
func read_local_input() -> void:
	var h = hero_by_slot.get(local_slot)
	if h == null:
		return
	var mv: Vector2 = hud.joy_vector if hud else Vector2.ZERO
	var kb := Vector2(
		float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)),
		float(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)))
	if kb != Vector2.ZERO:
		mv = kb.normalized()
	h.mv = mv


## Стик чужого игрока (хост получает по сети).
func set_input(slot: int, mv: Vector2, seq := -1) -> void:
	var h = hero_by_slot.get(slot)
	if h:
		h.mv = mv.limit_length(1.0)
		if seq >= 0:
			h.in_seq = seq
			h.in_ms = Time.get_ticks_msec()


## Действие чужого игрока: делаем его героя текущим и жмём кнопку.
func act(slot: int, name: String, arg = null) -> void:
	var h = hero_by_slot.get(slot)
	if h == null:
		return
	use_hero(h)
	match name:
		"cast":
			# arg: номер умения (авто-прицел) или [номер, x, y] — смещение прицела от героя
			if arg is Array and arg.size() >= 3:
				abil.cast(int(arg[0]), false, Vector2(float(arg[1]), float(arg[2])))
			else:
				abil.cast(int(arg))
		"recall": recall()
		"facet": facet(String(arg))
		"learn": learn(int(arg))
		"buy": buy_item(String(arg))
		"sell": sell_item(int(arg))
		"repair": repair_lighthouse(int(arg))
		"attack": set_attack(bool(arg))
		"auto_attack": set_auto_attack(bool(arg))
		"key": key_use(slot)
	use_hero(local_hero())


func nearest_target(r: float):
	var best = null
	var best_d := INF
	var hp_: Vector2 = hero_pos
	for u in enemies:
		if u.ally or (u.demon and arena != null and arena.inv()):
			continue
		var dist: float = hp_.distance_to(u.pos) - u.size
		if dist <= r and dist < best_d:
			best_d = dist
			best = u
	if best == null and storm:
		var ns := nearest_nest(hp_)
		if ns.size() > 0 and ns.hp > 0 and hp_.distance_to(ns.pos) - ns.size <= r:
			best = ns
	return best


## Ближайший живой герой к точке p (или null).
func nearest_hero(p: Vector2, r := INF):
	var best = null
	var bd := r
	for h in heroes:
		if h.dead <= 0.0 and h.stealth_t <= 0.0:
			var dd: float = h.pos.distance_to(p)
			if dd < bd:
				bd = dd
				best = h
	return best


## Урон по твари или гнезду. Метка и «Крупная дичь» усиливают любой урон команды.
## kind: "phys" — удар (автоатака, раскол, союзники), режет броня твари; "magic" — умения, поджог, шипы, режет сопротивление.
func damage_target(target, amount: float, _tick := false, kind := "magic") -> void:
	amount *= abil.hunter_mult(target)
	if target is Unit:
		if target.ally or target.hp <= 0.0:
			return
		if target.demon and arena != null and arena.inv():
			return   # невидимый демон неуязвим
		if target.dboss and target.inv_t > 0.0:
			return   # босс подземелья неуязвим в фазе щита
		if target.mark_t > 0.0:
			amount *= 1.0 + target.mark_amt
		if target.kind == "shadow" and not shadow_exposed(target):
			amount *= float(C_wing.shadow.dark_shield)  # во тьме Тень под щитом
		var dealt: float = amount * (1.0 - (target.reduction if kind == "phys" else target.mres))
		if target.dboss and kind == "magic":   # каждый босс на 50% стойкий к одной стихии героев
			var el: String = String(C_dun.hero_elem.get(hero_key, ""))
			if el != "" and el == String(C_dun.rooms[target.droom].boss.get("resist", "")):
				dealt *= 1.0 - float(C_dun.resist_pct)
		target.hp -= dealt
		if target.boss or target.dboss:
			H.boss_dmg += max(dealt, 0.0)
		if kind == "magic" and d.get("spell_vamp", 0.0) > 0.0 and hero_dead <= 0.0:
			hero_hp = min(hero_hp + dealt * d.spell_vamp, d.max_hp)  # вампиризм умений (Янтарная лампада)
		target.hit_t = 0.12
		target.aggro = true
		target.last_hit = H.slot
		if target.hp <= 0.0:
			if target.dboss and target.droom == DUN_ROOMS - 1 and not target.revived:
				target.hp = 1.0   # финальный босс падает, но через 3 секунды восстаёт
				target.rev_t = float(C_dun.revive.delay)
				target.inv_t = target.rev_t + 0.5
				announce("Король пал… Ха-ха-ха! Тьма не отпускает его!")
				fx.append({"type": "snd", "id": "roar", "p": target.pos, "t": 0.05, "max": 0.05})
				fx.append({"type": "ring", "p": target.pos, "r": 200, "t": 0.8, "max": 0.8, "col": Color(0.6, 0.2, 0.9)})
			else:
				kill(target)
	elif target is Dictionary and target.has("bridge"):
		var ns: Dictionary = target
		if ns.hp <= 0.0:
			return
		var dealt2: float = amount * (1.0 - ns.reduction)
		ns.hp -= dealt2
		ns.hit_t = 0.12
		if ns.hp <= 0.0:
			ns.hp = 0.0
			fx.append({"type": "nest_die", "p": ns.pos, "t": 0.1, "max": 0.1, "col": Color.WHITE})
			open_wing(int(ns.bridge))


func kill(u: Unit) -> void:
	if not enemies.has(u):
		return
	enemies.erase(u)
	if u.kind == "shadow":
		shadow_down(u)
	if u.dboss:
		dungeon_boss_down(u)
	if abyss_floor > 0 and is_instance_valid(abyss_run):
		abyss_run.on_enemy_killed(u)
	# золото и опыт — тому, кто ударил последним (горение, мороки и т.п. тоже его)
	var prev = H
	var killer = hero_by_slot.get(u.last_hit, H)
	use_hero(killer)
	abil.on_kill(u)
	kills += 1
	H.kills_n += 1
	var gg := int(round(u.gold * float(C_tl.get("gold_mult", 1.0))))
	if storm_no_gold(u.bridge):
		gg = 0  # в Шторм твари не платят, пока гнездо их моста цело
	gold += gg
	H.earned += gg
	gain_amber(u)
	if gg > 0:
		add_text(u.pos, "+%d" % gg, Color(1, 0.85, 0.3))
	gain_xp(u.xp)
	# носитель ключа не бьёт сам, но получает ровно столько же, сколько убийца (не отстаёт)
	var kh = key_carrier()
	if kh != null and kh != killer and kh.online and kh.dead <= 0.0:
		use_hero(kh)
		gold += gg
		H.earned += gg
		gain_xp(u.xp)
		if gg > 0:
			add_text(kh.pos + Vector2(0, -20), "+%d" % gg, Color(1, 0.85, 0.3))
	use_hero(prev)


func gain_xp(amount: int) -> void:
	if level >= int(C_hero.max_level):
		return
	xp += amount
	while xp >= xp_needed() and level < int(C_hero.max_level):
		xp -= xp_needed()
		level += 1
		# прирост за уровень × per_level_mult (дробные остатки копятся, чтобы 25 уровней дали тот же бюджет, что раньше 15)
		var mult := float(C_hero.get("per_level_mult", 1.0))
		for k in stats.keys():
			var acc: float = float(H.stat_acc.get(k, 0.0)) + float(C_hero.per_level[k]) * mult
			var whole := int(floor(acc))
			stats[k] += whole
			H.stat_acc[k] = acc - whole
		# очко навыка, пока есть что учить; лишние уровни дают статы (как «бонус к атрибутам» в WC3)
		if abil.points < abil.ranks_left():
			abil.points += 1
		else:
			var bonus := int(C_hero.get("spare_point_stats", 3))
			for k in stats.keys():
				stats[k] += bonus
		recalc()
		hero_hp = min(hero_hp + d.max_hp * 0.25, d.max_hp)
		add_text(hero_pos + Vector2(0, -30), "Уровень %d!" % level, Color(0.6, 0.9, 1))
		if awakened():
			add_text(hero_pos + Vector2(0, -56), "Пробуждение!", Color(1, 0.85, 0.4))
			if H.slot == local_slot:
				announce("Пробуждение: умения сильнее и быстрее перезаряжаются")
		if level == int(C_hero.get("seal_level", 20)) and H.slot == local_slot:
			for sa in abil.list:
				if sa.has("seal"):
					announce("Печать 20-го уровня: %s" % String(sa.seal.name))
		if auto_learn or not H.online:
			abil.auto_learn()  # бот и отключившийся игрок учат умения сами


# ================= Предметы и Янтарь =================

## Статы героя с учётом предметов (для урона, здоровья, умений).
func eff_stats() -> Dictionary:
	var fx := item_fx(H)
	var st: Dictionary = stats.duplicate()
	for k in st.keys():
		st[k] = int(st[k]) + int(fx.get(k, 0))
	return st


## Сумма эффектов всех предметов героя.
func item_fx(h) -> Dictionary:
	var r := {}
	if h == null:
		return r
	for id in h.items:
		var it: Dictionary = C_items.items.get(id, {})
		for k in it.get("fx", {}).keys():
			if k == "crit_mult":
				r[k] = max(float(r.get(k, 0.0)), float(it.fx[k]))
			elif k.begins_with("aura_"):
				r[k] = max(float(r.get(k, 0.0)), float(it.fx[k]))
			else:
				r[k] = float(r.get(k, 0.0)) + float(it.fx[k])
	return r


## Полная цена вещи в золоте (с частями), для продажи и подсказок.
func item_full_price(id: String) -> int:
	var it: Dictionary = C_items.items[id]
	var p := int(it.get("price", 0))
	for part in it.get("parts", []):
		p += item_full_price(part)
	return p


## План покупки: что нужно доплатить с учётом своих вещей.
## Возвращает {gold, amber, use: [индексы слотов, которые уйдут в сборку], buy: [части, которые докупаются]}.
func item_plan(id: String) -> Dictionary:
	var pool: Array = []
	for i in items.size():
		pool.append(i)
	var plan := {"gold": 0, "amber": 0, "use": [], "buy": []}
	_plan_parts(id, pool, plan, true)
	return plan


func _plan_parts(id: String, pool: Array, plan: Dictionary, top: bool) -> void:
	var it: Dictionary = C_items.items[id]
	if not top:
		for i in pool:
			if items[i] == id:
				pool.erase(i)
				plan.use.append(i)
				return
		plan.buy.append(id)
	plan.gold += int(it.get("price", 0))
	plan.amber += int(it.get("amber", 0))
	for part in it.get("parts", []):
		_plan_parts(part, pool, plan, false)


## Лавки площади: одна на одиночную игру, две в противоположных углах с 2 игроков.
func setup_shops() -> void:
	shops.clear()
	for ci in (SHOP_CORNERS_COOP if heroes.size() >= 2 else SHOP_CORNERS_SOLO):
		var sh := add_shop(LH + SHOP_SPOTS[ci])
		sh.spot = ci


## Добавить лавку (для будущих костров-чекпоинтов). Статична: гостям не передаётся,
## у всех строится одинаково.
func add_shop(pos: Vector2, name := "Лавка", use_r := SHOP_USE_R) -> Dictionary:
	var sh := {"pos": pos, "name": name, "range": use_r, "solid": SHOP_SOLID_R, "spot": -1}
	shops.append(sh)
	return sh


## Ближайшая лавка к точке (без учёта дальности).
func nearest_shop(p: Vector2) -> Dictionary:
	var best := {}
	for sh in shops:
		if sh.get("off", false):
			continue
		if best.is_empty() or p.distance_to(sh.pos) < p.distance_to(best.pos):
			best = sh
	return best


## Лавка, у которой стоит текущий герой ({} — ни у какой).
func shop_here() -> Dictionary:
	var sh := nearest_shop(hero_pos)
	if not sh.is_empty() and hero_pos.distance_to(sh.pos) <= float(sh.range):
		return sh
	return {}


func at_shop() -> bool:
	return not shop_here().is_empty()


## Можно ли продать: "" — да, иначе причина.
func sell_block(slot_i: int) -> String:
	if slot_i < 0 or slot_i >= items.size():
		return "?"
	if not at_shop():
		return SHOP_FAR
	return ""


## Можно ли купить: "" — да, иначе причина. Дальность до лавки проверяется последней:
## если не хватает золота, идти к лавке незачем.
func item_block(id: String) -> String:
	if not C_items.items.has(id):
		return "?"
	# фиолетовые (мастерские) и оранжевые (реликвии) вещи не повторяются: эффекты не дублируются
	if String(C_items.items[id].tier) in ["master", "relic", "abyss", "deep"] and items.has(id):
		return "Уже есть"
	var pl := item_plan(id)
	if items.size() - pl.use.size() + 1 > int(C_items.slots):
		return "Нет свободного слота"
	if amber < int(pl.amber):
		return "Нужен янтарь: падает с Тени и боссов подземелья"
	if gold < int(pl.gold):
		return "Не хватает %d золота" % (int(pl.gold) - gold)
	if not at_shop():
		return SHOP_FAR
	return ""


func buy_item(id: String) -> void:
	if net_role == "guest":
		remote_act.call("buy", id)
		return
	if state != "play" or item_block(id) != "":
		return
	var pl := item_plan(id)
	var use: Array = pl.use.duplicate()
	use.sort()
	use.reverse()
	for i in use:
		items.remove_at(i)
	items.append(id)
	gold -= int(pl.gold)
	amber -= int(pl.amber)
	fx.append({"type": "snd", "id": "craft" if use.size() > 0 else "buy", "p": hero_pos, "t": 0.1, "max": 0.1, "col": Color.WHITE})  # звук (audio.gd)
	fx.append({"type": "ring", "p": hero_pos, "r": 36, "t": 0.35, "max": 0.35, "col": Color(1, 0.85, 0.4)})
	recalc_all()


## Ремонт Маяка в лавке: [свет, золото].
const REPAIRS := [[250, 2500], [500, 4000]]


func repair_block(i: int) -> String:
	if i < 0 or i >= REPAIRS.size():
		return "?"
	if light >= light_max - 0.5:
		return "Маяк цел"
	if gold < int(REPAIRS[i][1]):
		return "Не хватает %d золота" % (int(REPAIRS[i][1]) - gold)
	if not at_shop():
		return SHOP_FAR
	return ""


func repair_lighthouse(i: int) -> void:
	if net_role == "guest":
		remote_act.call("repair", i)
		return
	if state != "play" or repair_block(i) != "":
		return
	gold -= int(REPAIRS[i][1])
	H.repaired += int(REPAIRS[i][0])
	light = min(light + float(REPAIRS[i][0]), light_max)
	fx.append({"type": "snd", "id": "buy", "p": hero_pos, "t": 0.1, "max": 0.1, "col": Color.WHITE})
	fx.append({"type": "ring", "p": LH, "r": 120, "t": 0.6, "max": 0.6, "col": Color(1, 0.9, 0.5)})
	add_text(LH + Vector2(0, -60), "+%d света" % int(REPAIRS[i][0]), Color(1.0, 0.9, 0.5))


func sell_item(slot_i: int) -> void:
	if net_role == "guest":
		remote_act.call("sell", slot_i)
		return
	if state != "play" or sell_block(slot_i) != "":
		return
	var id: String = items[slot_i]
	items.remove_at(slot_i)
	gold += int(item_full_price(id) * float(C_items.get("sell_share", 0.5)))
	fx.append({"type": "snd", "id": "sell", "p": hero_pos, "t": 0.1, "max": 0.1, "col": Color.WHITE})
	recalc_all()


## Пересчитать всех героев (ауры предметов действуют на всех).
func recalc_all() -> void:
	var prev = H
	for h in heroes:
		use_hero(h)
		recalc()
	use_hero(prev)


func gain_amber(u: Unit) -> void:
	# Янтарь только за Тень и боссов подземелья (по 1 — на одну реликвию)
	var a: Dictionary = C_items.get("amber", {})
	var n := 0
	if u.kind == "shadow":
		n = int(a.get("shadow", 1))
	elif u.dboss:
		n = int(a.get("dungeon_boss", 1))
	if n > 0:
		amber += n
		add_text(u.pos + Vector2(0, -18), "+%d янтаря" % n, Color(1.0, 0.65, 0.2))


func awakened() -> bool:
	return level >= int(C_hero.max_level)


## Изучить умение (кнопка «+»). i — индекс в abil.list: 0 q, 1 w, 2 пассивка, 3 ульта.
func learn(i: int) -> void:
	if net_role == "guest":
		remote_act.call("learn", i)
		return
	if state != "play":
		return
	if abil.learn(i):
		recalc()
		fx.append({"type": "ring", "p": hero_pos, "r": 34, "t": 0.35, "max": 0.35, "col": Color(1, 0.88, 0.5)})


func xp_needed() -> int:
	return int(C_hero.xp_per_level) * level


func hero_take_damage(amount: float, pierce := false) -> void:
	if hero_dead > 0.0:
		return
	if dungeon and dun_grace > 0.0:
		return
	var zm: Array = abil.hero_zone_mods()
	if zm[2]:
		return  # зона неуязвимости: урон не проходит
	if not pierce and d.get("dodge", 0.0) > 0.0 and randf() < d.dodge:
		add_text(hero_pos + Vector2(0, -30), "мимо", Color(0.8, 0.9, 1.0))
		return  # уворот
	# блок щитов: плоское снижение каждого удара (не больше 70%), не действует на пробивающий урон
	if not pierce and d.get("block", 0.0) > 0.0:
		var blocked: float = amount
		amount = max(amount * (1.0 - d.get("block_pct", 0.0)) - d.block, amount * 0.3)
		if amount < blocked * 0.95 and Time.get_ticks_msec() - last_block_fx > 400:
			last_block_fx = Time.get_ticks_msec()
			fx.append({"type": "ring", "p": hero_pos, "r": 38.0, "t": 0.25, "max": 0.25, "col": Color(0.85, 0.92, 1.0)})   # звон щита
	var dealt := amount if pierce else amount * (1.0 - armor_reduction(d.armor + zm[3])) * (1.0 + float(dark_tier().get("dmg_taken", 0.0)))
	if hero_shield > 0.0:
		var ab: float = min(hero_shield, dealt)
		hero_shield -= ab
		dealt -= ab
	hero_hp -= dealt
	H.taken += max(dealt, 0.0)
	if hero_hp <= 0.0 and int(d.get("revive", 0)) > revives_used and (not respawn_limited() or free_respawns_left() <= 0):
		revives_used += 1  # Крест возрождения: встаёт на месте с половиной здоровья
		hero_hp = d.max_hp * 0.5
		hero_shield = max(hero_shield, d.max_hp * 0.3)
		hero_shield_t = 3.0
		announce("Крест возрождения спас Смотрителя")
	elif hero_hp <= 0.0:
		hero_hp = 0.0
		deaths += 1
		if abyss_floor > 0:
			abyss_run.hook("on_hero_died", [H])
		stat_deaths.append([int(time), wave_n, (dun_cleared if dungeon else -1), int(100.0 * light / max(1.0, light_max)), heroes.find(H)])
		var who: String = "Смотритель" if n_players() == 1 else String(C_hero.get("name", "Смотритель"))
		if respawn_limited() and deaths > int(C_hero.get("free_respawns", 3)):
			hero_dead = 99999.0   # бесплатные возрождения кончились, креста нет: не встанет
			announce("%s пал. Бесплатные возрождения кончились, нужен Крест возрождения" % who)
			return
		hero_dead = float(C_hero.respawn_base) + float(C_hero.respawn_per_level) * level
		H.dark = 0.0  # возрождается у Маяка без Тьмы
		announce("%s пал. Возрождение у Маяка через %d с" % [who, int(ceil(hero_dead))])


# --- Действия игрока (вызывает HUD) ---

## Кнопка атаки зажата/отпущена (HUD). У гостя меняем и своего героя, чтобы интерфейс сразу видел режим.
func set_attack(hold: bool) -> void:
	if net_role == "guest" and remote_act.is_valid():
		remote_act.call("attack", hold)
	if H:
		H.attack_hold = hold


## Авто-атака вкл/выкл (долгое нажатие на кнопку атаки).
func set_auto_attack(on: bool) -> void:
	if net_role == "guest" and remote_act.is_valid():
		remote_act.call("auto_attack", on)
	if H:
		H.auto_attack = on


## Умение по кнопке: 0, 1 — активные, 2 — ульта (см. abilities.gd).
## off — ручной прицел (смещение от героя до точки в px мира), null — авто-прицел.
## Хосту уходит смещение, а не точка: так прицел не съезжает из-за задержки сети.
func cast(i: int, off = null) -> bool:
	if local_hero() != null and local_hero().stun_t > 0.0:
		return false   # оглушён ловушкой
	if is_key_carrier(hero_by_slot.get(local_slot)):
		announce("С ключом нельзя применять умения: бросьте его")
		return false
	if net_role == "guest":
		remote_act.call("cast", [i, off.x, off.y] if off is Vector2 else i)
		return true
	return abil.cast(i, false, off)


## Поднять павшую тварь союзным мороком на dur секунд.
func raise_thrall(src: Unit, dur: float) -> void:
	var u := Unit.new()
	u.kind = src.kind
	u.tier = src.tier
	u.max_hp = src.max_hp * 0.6
	u.hp = u.max_hp
	u.damage = src.damage * 0.9  # Морок: -10%
	u.range = src.range
	u.attack_cd = src.attack_cd
	u.speed = src.speed
	u.size = src.size
	u.pos = src.pos
	u.ally = true
	u.ally_t = dur
	u.owner = H.slot
	add_unit(u, src.bridge)
	fx.append({"type": "ring", "p": u.pos, "r": 30, "t": 0.4, "max": 0.4, "col": Color(0.6, 0.75, 1.0)})


## Печать Пеплоносца: союзный страж на dur секунд.
func spawn_guardian(p: Vector2, hp: float, dmg: float, dur: float) -> void:
	var u := Unit.new()
	u.kind = "herald"
	u.tier = 1
	u.max_hp = hp
	u.hp = hp
	u.damage = dmg
	u.range = 40.0
	u.attack_cd = 1.0
	u.speed = 85.0
	u.size = 18.0
	u.pos = clamp_walk(p, 18.0)
	u.ally = true
	u.ally_t = dur
	u.owner = H.slot
	add_unit(u, bridge_at(p))
	fx.append({"type": "ring", "p": u.pos, "r": 46, "t": 0.5, "max": 0.5, "col": Color(1.0, 0.45, 0.15)})


func recall() -> void:
	if is_key_carrier(H):
		announce("С ключом к Маяку не вернуться: бросьте его")
		return
	if dungeon:
		return   # из подземелья к Маяку не вернуться
	if net_role == "guest":
		remote_act.call("recall", null)
		return
	if state != "play" or hero_dead > 0.0 or recall_cd_left > 0.0:
		return
	recall_cd_left = float(C_hero.recall_cooldown)
	fx.append({"type": "ring", "p": hero_pos, "r": 40, "t": 0.3, "max": 0.3, "col": Color(0.6, 0.8, 1)})
	hero_pos = hero_home()
	fx.append({"type": "ring", "p": hero_pos, "r": 40, "t": 0.3, "max": 0.3, "col": Color(0.6, 0.8, 1)})


## Цена следующей линзы героя: растёт с каждой купленной (как книги в оригинале, только дорожают).
func lens_price(_stat := "") -> int:
	return int(C_lens.price_base) + int(C_lens.price_step) * int(H.lenses)


func lens_amount(stat: String) -> int:
	return int(C_lens.amount_main) if stat == String(C_hero.get("main_stat", "power")) else int(C_lens.amount)


## Что даст «Улучшить» сейчас: [прирост (0 — не хватает золота), цена].
func facet_preview(stat: String) -> Array:
	var price := lens_price(stat)
	return [lens_amount(stat) if gold >= price else 0, price]


func facet(stat: String) -> void:
	if net_role == "guest":
		remote_act.call("facet", stat)
		return
	if state != "play" or not stats.has(stat):
		return
	if not at_shop():
		return   # линзы, как и вещи, продаются только в лавке (у гостя проверяет хост)
	var p := facet_preview(stat)
	if p[0] <= 0:
		announce("Линза стоит %d золота" % p[1])
		return
	stats[stat] += p[0]
	gold -= p[1]
	H.lenses += 1
	recalc()
	add_text(hero_pos + Vector2(0, -34), "+%d %s" % [p[0], stat_name(stat)], Color(0.7, 1, 0.7))
	fx.append({"type": "ring", "p": LH, "r": 90, "t": 0.5, "max": 0.5, "col": Color(1, 1, 0.8)})


static func stat_name(s: String) -> String:
	return {"power": "Сила", "agility": "Ловкость", "radiance": "Магия", "all": "ко всем"}[s]


# ================= Твари =================

## Дым: тварь бьёт ближайшую тварь, не героя и не Маяк.
func update_confused(u, delta: float) -> void:
	var best = null
	var bd := 160.0
	for o in enemies:
		if o == u or o.ally or o.hp <= 0.0:
			continue
		var dd: float = o.pos.distance_to(u.pos)
		if dd < bd:
			bd = dd
			best = o
	if best == null:
		return
	var dist: float = u.pos.distance_to(best.pos) - best.size - u.size
	if dist > u.range:
		u.pos = clamp_walk(u.pos + (best.pos - u.pos).normalized() * u.speed * 0.8 * delta, u.size)
	elif u.cd_left <= 0.0:
		u.cd_left = u.attack_cd
		fx.append({"type": "shot", "a": u.pos, "b": best.pos, "t": 0.12, "max": 0.12, "col": Color(0.8, 0.8, 0.7)})
		damage_target(best, u.damage, true)


func update_enemies(delta: float) -> void:
	var walls: Array = []   # стенки героев
	for z in zones:
		if z.type == "wall":
			walls.append(z)
	var allies: Array = enemies.filter(func(a): return a.ally and a.hp > 0.0)
	build_sep_grid()
	for u in enemies.duplicate():
		if u.hp <= 0.0:
			continue
		u.cd_left -= delta
		u.hit_t -= delta
		u.stun_t -= delta
		u.slow_t -= delta
		u.mark_t -= delta
		u.taunt_t -= delta
		u.confuse_t -= delta
		u.raise_t -= delta
		if u.burn_t > 0.0:
			u.burn_t -= delta
			damage_target(u, u.burn_dps * delta, true)
			if u.hp <= 0.0:
				continue
		if u.demon:
			continue
		if u.ally:
			update_ally(u, delta)
			continue
		if u.stun_t > 0.0:
			continue
		if u.confuse_t > 0.0 and u.kind != "shadow":
			update_confused(u, delta)
			continue
		if u.kind == "shadow":
			update_shadow(u, delta)
			continue
		var spd: float = u.speed * (1.0 - u.slow_amt if u.slow_t > 0.0 else 1.0)
		if u.slow_t <= 0.0:
			u.slow_amt = 0.0
			u.atk_slow = 0.0
		# Цель: ближайший герой, если рядом, ударил или провоцирует; иначе Маяк
		var reach: float = AGGRO_R * (2.5 if u.taunt_t > 0.0 else 1.8)
		var th = nearest_hero(u.pos, reach if u.aggro else AGGRO_R)
		if th == null:
			u.aggro = false
		# Союзные звери и мороки тоже цель: берём ближайшего, если он ближе героя
		var tal = null
		var tad: float = reach if u.aggro else AGGRO_R
		if th != null:
			tad = min(tad, th.pos.distance_to(u.pos))
		for al in allies:
			var ad: float = al.pos.distance_to(u.pos)
			if ad < tad:
				tad = ad
				tal = al
		var to_hero: bool = th != null and tal == null
		if tal == null and th == null and u.wing:
			if u.dboss and dungeon:
				# босс потерял цель: возвращается в центр своей комнаты (поводок), а не зависает у двери
				var home := Vector2(dun_room_x(u.droom) + DUN_ROOM * 0.5, DUN_CY)
				if u.pos.distance_to(home) > 40.0:
					u.pos = clamp_walk(u.pos + dun_steer(u.pos, home, u.size) * spd * delta, u.size)
			continue  # натиск крыла ждёт во тьме
		var tpos: Vector2 = tal.pos if tal != null else (th.pos if to_hero else LH)
		var trad: float = tal.size if tal != null else (16.0 if to_hero else LH_R)
		var dist: float = u.pos.distance_to(tpos) - trad - u.size
		# Кованая стенка: тварь по ту сторону упирается в неё, если цель за стенкой
		var wall = null
		var ua := 0.0
		var ta := 0.0
		for w in walls:
			var wd: Vector2 = w.dir
			var wu: float = (u.pos - w.pos).dot(wd)
			var wt: float = (tpos - w.pos).dot(wd)
			var lat: float = absf((u.pos - w.pos).dot(Vector2(-wd.y, wd.x)))
			if wu > 0.0 and wt < 0.0 and lat <= float(w.hw) + u.size:
				wall = w
				ua = wu
				break
		var at_wall: bool = wall != null and ua - u.size <= max(u.range, 6.0)
		if at_wall:
			if u.cd_left <= 0.0:
				u.cd_left = u.attack_cd * (1.0 + u.atk_slow)
				wall.hp -= u.damage
				if u.kind == "ranged":
					fx.append({"type": "shot", "a": u.pos, "b": u.pos - wall.dir * ua, "t": 0.15, "max": 0.15, "col": Color(0.8, 0.4, 1)})
		elif dist > u.range:
			var dir: Vector2 = (tpos - u.pos).normalized()
			if abyss_floor > 0:
				dir = abyss_run.steer(u.pos, tpos, u.size)
			elif dungeon:
				dir = dun_steer(u.pos, tpos, u.size)
			u.pos = clamp_walk(u.pos + (dir * spd + separation(u) * 60.0) * delta, u.size)
			if wall != null:
				var na: float = (u.pos - wall.pos).dot(wall.dir)
				if na < u.size:
					u.pos += wall.dir * (u.size - na)
		elif u.cd_left <= 0.0:
			u.cd_left = u.attack_cd * (1.0 + u.atk_slow)
			if u.kind == "ranged":
				fx.append({"type": "shot", "a": u.pos, "b": tpos, "t": 0.15, "max": 0.15, "col": Color(0.8, 0.4, 1)})
			if u.boss or u.kind == "herald":
				# тяжёлый удар вожака/Вестника: пыль и тряска у того, кто рядом (spellfx.gd)
				fx.append({"type": "impact", "p": tpos, "k": 0.5 if u.boss else 0.35, "t": 0.1, "max": 0.1, "col": Color.WHITE})
			if tal != null:
				tal.hp -= u.damage
				tal.hit_t = 0.12
				if tal.hp <= 0.0:
					enemies.erase(tal)
					allies.erase(tal)
					fx.append({"type": "ring", "p": tal.pos, "r": 28, "t": 0.3, "max": 0.3, "col": Color(0.6, 0.75, 1.0)})
			elif to_hero:
				hero_dmg_by_kind[u.kind] = hero_dmg_by_kind.get(u.kind, 0.0) + u.damage
				use_hero(th)
				hero_take_damage(u.damage)
				# Колючая шерсть: аура Псаря рядом с ударенным героем
				var thorn := 0.0
				for hh in heroes:
					use_hero(hh)
					thorn = max(thorn, abil.thorns_dmg(th))
				if thorn > 0.0:
					use_hero(th)
					damage_target(u, thorn)
				use_hero(local_hero())
			else:
				var ld: float = u.damage * float(C_lh.get("damage_taken_mult", 1.0))
				light -= ld
				light_dmg_by_kind[u.kind] = light_dmg_by_kind.get(u.kind, 0.0) + ld
				fx.append({"type": "ring", "p": LH, "r": LH_R + 6, "t": 0.15, "max": 0.15, "col": Color(0.7, 0.3, 1)})


## Лёгкое расталкивание, чтобы не стояли в одной точке.
## Соседей ищем по сетке (sep_grid, строится раз за шаг в update_enemies): перебор всех пар
## при 300+ тварях с трёх мостов съедал весь кадр (O(n²), ~90% game.step).
const SEP_CELL := 64.0   # ≥ двух самых крупных размеров (вожак 32), чтобы хватало соседних клеток
var sep_grid := {}

func build_sep_grid() -> void:
	sep_grid.clear()
	for o in enemies:
		var k := Vector2i(floori(o.pos.x / SEP_CELL), floori(o.pos.y / SEP_CELL))
		var cell = sep_grid.get(k)
		if cell == null:
			sep_grid[k] = [o]
		else:
			cell.append(o)


func separation(u: Unit) -> Vector2:
	var sep := Vector2.ZERO
	var cx := floori(u.pos.x / SEP_CELL)
	var cy := floori(u.pos.y / SEP_CELL)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var cell = sep_grid.get(Vector2i(cx + dx, cy + dy))
			if cell == null:
				continue
			for o in cell:
				if o != u:
					var off: Vector2 = u.pos - o.pos
					var md: float = u.size + o.size
					var l2 := off.length_squared()
					if l2 < md * md and l2 > 0.01:
						var l := sqrt(l2)
						sep += off / l * (md - l) / md
	return sep


## Союзный морок: идёт к ближайшей твари и бьёт её, через ally_t исчезает.
func update_ally(u: Unit, delta: float) -> void:
	u.ally_t -= delta
	u.haste_t -= delta
	if u.ally_t <= 0.0:
		enemies.erase(u)
		fx.append({"type": "ring", "p": u.pos, "r": 24, "t": 0.3, "max": 0.3, "col": Color(0.6, 0.75, 1.0)})
		return
	var best = null
	var bd := 260.0
	for o in enemies:
		if not o.ally:
			var dd: float = o.pos.distance_to(u.pos) - o.size
			if dd < bd:
				bd = dd
				best = o
	if best == null:
		var oh = hero_by_slot.get(u.owner, H)
		var home: Vector2 = oh.pos + BRIDGE_DIRS[oh.slot] * 40.0
		if u.pos.distance_to(home) > 30:
			u.pos = clamp_walk(u.pos + (home - u.pos).normalized() * u.speed * delta, u.size)
		return
	if bd - u.size > u.range:
		u.pos = clamp_walk(u.pos + ((best.pos - u.pos).normalized() * u.speed + separation(u) * 60.0) * delta, u.size)
	elif u.cd_left <= 0.0:
		var oh = hero_by_slot.get(u.owner, H)
		u.cd_left = u.attack_cd / (1.0 + (u.haste_amt if u.haste_t > 0.0 else 0.0))
		fx.append({"type": "shot", "a": u.pos, "b": best.pos, "t": 0.15, "max": 0.15, "col": Color(0.6, 0.75, 1.0)})
		var prev = H
		use_hero(oh)
		# двойник бьёт долей текущего урона хозяина
		damage_target(best, d.damage * u.dmg_pct if u.dmg_pct > 0.0 else u.damage, false, "phys")
		use_hero(prev)


## Подземелье: направление к цели с обходом стен. Если цель в другом отрезке (комната/коридор) и тварь стоит
## вне полосы коридора, сначала идёт к проходу, иначе упирается в стену у двери.
func dun_steer(p: Vector2, tp: Vector2, r: float) -> Vector2:
	var seg := func(x: float) -> int:
		var i: int = clamp(floori((x - DUN_X0) / DUN_PERIOD), 0, DUN_ROOMS - 1)
		var rs: float = dun_room_x(i)
		return i * 2 + (1 if x >= rs else 0)   # чётное — коридор, нечётное — комната
	var sp: int = seg.call(p.x)
	var st: int = seg.call(tp.x)
	var lane: float = DUN_CHW - r - 4.0
	if sp != st and absf(p.y - DUN_CY) > lane:
		var rs: float = dun_room_x(sp / 2)
		var door_x: float = (rs + DUN_ROOM + 2.0) if (sp % 2 == 1 and st > sp) else ((rs - 2.0) if (sp % 2 == 1) else (rs if st > sp else p.x))
		var w := Vector2(door_x, DUN_CY)
		if absf(p.x - door_x) < 30.0 or (sp % 2 == 0 and st > sp):
			w = Vector2(p.x + signf(tp.x - p.x) * 20.0, DUN_CY)
		return (w - p).normalized()
	return (tp - p).normalized()


## Держим точку на острове или на открытом мосту.
func clamp_walk(p: Vector2, r: float) -> Vector2:
	if arena_on and abyss_floor == 0:
		return Arena.AC + (p - Arena.AC).limit_length(arena.rad - r)
	if abyss_floor > 0:
		return abyss_run.clamp(p, r)
	if dungeon:
		var q := Vector2(clamp(p.x, DUN_X0 + r, DUN_X0 + DUN_LEN - r), clamp(p.y, DUN_CY - DUN_HW + r, DUN_CY + DUN_HW - r))
		var idx: int = clamp(floori((q.x - DUN_X0) / DUN_PERIOD), 0, DUN_ROOMS - 1)
		var rs: float = dun_room_x(idx)
		var wide: bool = abs(q.y - DUN_CY) > DUN_CHW
		if q.x < rs + r:
			if wide and q.x > rs - DUN_CORR + r:
				q.x = rs + r        # стена между комнатой и коридором (вход)
			else:
				q.y = clamp(q.y, DUN_CY - DUN_CHW + r, DUN_CY + DUN_CHW - r)
		elif q.x > rs + DUN_ROOM - r and idx < DUN_ROOMS - 1 and wide:
			q.x = rs + DUN_ROOM - r   # стена между комнатой и следующим коридором (выход)
		return q
	if p.distance_to(LH) <= ISLAND_R - r:
		return push_out_shops(p, r)
	var b := bridge_at(p)
	var dv: Vector2 = BRIDGE_DIRS[b]
	var a := (p - LH).dot(dv)
	if a >= BRIDGE_START:
		var c: float = clamp((p - LH).dot(Vector2(-dv.y, dv.x)), -BRIDGE_HW + r, BRIDGE_HW - r)
		# Начало моста заходит на площадь так, чтобы крупная тварь (вожак, r 32) с любого места
		# поперёк моста уже стояла на острове: иначе она застревала на стыке моста и площади.
		var rin := ISLAND_R - r
		var a_min: float = min(BRIDGE_START + r, sqrt(max(rin * rin - (BRIDGE_HW - r) * (BRIDGE_HW - r), 0.0)) - 2.0)
		if wing_open[b] and a > BRIDGE_END - 60.0:
			# тёмный путь за гнездом: уже моста
			var hw: float = float(C_wing.half_width)
			c = clamp(c, -hw + r, hw - r) if a > BRIDGE_END + 40.0 else c
			return bridge_point(b, clamp(a, a_min, wing_end() - r), c)
		return bridge_point(b, clamp(a, a_min, BRIDGE_END - r), c)
	var q := LH + (p - LH).limit_length(ISLAND_R - r)
	return q


## Не даём пройти сквозь здания лавок (лавки стоят на площади, не у края, поэтому только внутри острова).
func push_out_shops(p: Vector2, r: float) -> Vector2:
	for sh in shops:
		var v: Vector2 = p - sh.pos
		var m: float = float(sh.solid) + r
		if v.length() < m:
			p = sh.pos + (v.normalized() if v.length() > 0.01 else Vector2.RIGHT) * m
	return p


# ================= Эффекты и текст =================

func announce(msg: String) -> void:
	if hud:
		hud.show_banner(msg)
	announced.emit(msg)


func add_text(p: Vector2, s: String, c: Color) -> void:
	texts.append({"p": p, "s": s, "c": c, "t": 0.9})


func update_fx(delta: float) -> void:
	for f in fx.duplicate():
		f.t -= delta
		if f.t <= 0:
			fx.erase(f)
	for tx in texts.duplicate():
		tx.t -= delta
		tx.p.y -= 30 * delta
		if tx.t <= 0:
			texts.erase(tx)


static func fmt_time(sec) -> String:
	var s := int(sec)
	return "%d:%02d" % [s / 60, s % 60]


# ================= Отрисовка =================

func _draw() -> void:
	var ratio: float = clamp(light / light_max, 0.0, 1.0)
	# Мгла (фон) и свет Маяка
	draw_rect(Rect2(-800, -600, 2880, 1920), Color(0.10, 0.09, 0.14) if not storm else Color(0.13, 0.07, 0.15))
	var lr := 160.0 + 560.0 * ratio
	for i in 6:
		var k := 1.0 - i / 6.0
		draw_circle(LH, lr * k, Color(1, 0.93, 0.65, 0.035 + 0.015 * i))

	# Остров и мост
	draw_circle(LH, ISLAND_R, Color(0.33, 0.33, 0.36))
	for bi in 4:
		if not open_bridges[bi]:
			continue
		var pts := PackedVector2Array([bridge_point(bi, BRIDGE_START, -BRIDGE_HW), bridge_point(bi, BRIDGE_END, -BRIDGE_HW), bridge_point(bi, BRIDGE_END, BRIDGE_HW), bridge_point(bi, BRIDGE_START, BRIDGE_HW)])
		draw_colored_polygon(pts, Color(0.28, 0.27, 0.3))
		if wing_open[bi]:
			var hw: float = float(C_wing.half_width)
			draw_colored_polygon(PackedVector2Array([bridge_point(bi, BRIDGE_END, -hw), bridge_point(bi, wing_end(), -hw), bridge_point(bi, wing_end(), hw), bridge_point(bi, BRIDGE_END, hw)]), Color(0.16, 0.14, 0.2))
			draw_circle(torch_pos(bi), 10, Color(1, 0.7, 0.3) if torch_lit[bi] else Color(0.4, 0.3, 0.2))
			draw_circle(fire_pos(bi), 22, Color(1, 0.6, 0.2).lerp(Color(0.3, 0.2, 0.15), 1.0 - fire[bi]))

	# Лавки: здание и круг, в котором можно торговать
	for sh in shops:
		draw_arc(sh.pos, float(sh.range), 0, TAU, 48, Color(1, 0.85, 0.4, 0.35), 2)
		draw_rect(Rect2(sh.pos - Vector2.ONE * sh.solid, Vector2.ONE * sh.solid * 2), Color(0.55, 0.4, 0.2))
		draw_string(font, sh.pos + Vector2(-20, 5), "Лавка", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.9, 0.6))

	# Гнёзда Мглы
	for ns in nests:
		var nc := Color(0.35, 0.15, 0.45)
		if ns.hit_t > 0:
			nc = nc.lightened(0.4)
		if ns.hp > 0:
			draw_circle(ns.pos, ns.size, nc)
			draw_circle(ns.pos, ns.size * 0.5, Color(0.55, 0.25, 0.7))
			if not storm:
				draw_arc(ns.pos, ns.size + 8, 0, TAU, 40, Color(0.7, 0.7, 0.9, 0.6), 3)
			else:
				bar(ns.pos + Vector2(0, -ns.size - 14), 90, ns.hp / ns.max_hp, Color(0.8, 0.4, 1))

	# Маяк
	draw_circle(LH, LH_R, Color(0.75, 0.75, 0.78))
	draw_circle(LH, LH_R * 0.62, Color(0.2, 0.2, 0.22))
	draw_circle(LH, LH_R * 0.55 * max(ratio, 0.08), Color(1, 0.9, 0.5))

	# Твари
	for u in enemies:
		var col := tier_color(u)
		if u.hit_t > 0:
			col = col.lightened(0.5)
		var s: float = u.size
		match u.kind:
			"melee":
				draw_rect(Rect2(u.pos - Vector2(s, s), Vector2(s, s) * 2), col)
			"ranged":
				draw_colored_polygon(PackedVector2Array([u.pos + Vector2(-s, s), u.pos + Vector2(s, s), u.pos + Vector2(0, -s * 1.2)]), col)
			"herald":
				draw_colored_polygon(PackedVector2Array([u.pos + Vector2(0, -s), u.pos + Vector2(s, 0), u.pos + Vector2(0, s), u.pos + Vector2(-s, 0)]), col)
				draw_arc(u.pos, s + 4, 0, TAU, 24, Color(1, 0.4, 0.4), 2)
			"wave":
				draw_rect(Rect2(u.pos - Vector2(s, s), Vector2(s, s) * 2), col)
				draw_rect(Rect2(u.pos - Vector2(s, s), Vector2(s, s) * 2), Color(0, 0, 0, 0.6), false, 3)
		if u.hp < u.max_hp:
			bar(u.pos + Vector2(0, -s - 8), s * 2.2, u.hp / u.max_hp, Color(0.9, 0.3, 0.3))

	# Герои
	for h in heroes:
		if h.dead <= 0.0:
			draw_arc(h.pos, float(h.C.attack_range), 0, TAU, 48, Color(1, 1, 1, 0.06), 2)
			draw_circle(h.pos, 17, Color(0.55, 0.8, 1))
			draw_line(h.pos, h.pos + h.dir * 24, Color(1, 1, 1), 4)
			bar(h.pos + Vector2(0, -30), 50, h.hp / h.d.max_hp, Color(0.4, 1, 0.5))
		else:
			draw_arc(LH + BRIDGE_DIRS[h.slot] * HOME_DIST, 17, 0, TAU, 24, Color(0.55, 0.8, 1, 0.5), 2)

	# Эффекты
	for f in fx:
		var a: float = f.t / f.max
		var c: Color = f.col
		c.a = a
		if f.type == "shot":
			draw_line(f.a, f.b, c, 3)
		elif f.type == "ring":
			draw_arc(f.p, f.r * (1.2 - 0.2 * a), 0, TAU, 48, c, 4)
	for tx in texts:
		var c2: Color = tx.c
		c2.a = clamp(tx.t * 2, 0, 1)
		draw_string(font, tx.p - Vector2(30, 0), tx.s, HORIZONTAL_ALIGNMENT_CENTER, 60, 18, c2)


func tier_color(u: Unit) -> Color:
	match u.kind:
		"herald":
			return Color(0.85, 0.25, 0.3)
		"wave":
			return Color(0.45, 0.2, 0.55)
	var cols := [Color(0.7, 0.55, 0.5), Color(0.75, 0.45, 0.35), Color(0.8, 0.35, 0.3), Color(0.65, 0.25, 0.5), Color(0.5, 0.2, 0.65)]
	return cols[clamp(u.tier - 1, 0, 4)]


func bar(center: Vector2, w: float, v: float, col: Color) -> void:
	var r := Rect2(center - Vector2(w / 2, 3), Vector2(w, 6))
	draw_rect(r, Color(0, 0, 0, 0.6))
	draw_rect(Rect2(r.position, Vector2(w * clamp(v, 0, 1), 6)), col)
