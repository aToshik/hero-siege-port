extends Control
## Звук игры: музыка слоями, эффекты через пул голосов, настройки громкости.
##
## Звуки берутся из состояния игры, а не из логики боя, поэтому одинаково работают у хоста, гостя и в соло:
## новые записи game.fx / game.texts (гость получает их в снимках), разница состояния между кадрами
## (волна, тир, шторм, свет Маяка, здоровье героя, Гнездо). Бой этот файл не трогает.
##
## Чтобы не было каши:
##  - у каждой группы звуков свой лимит голосов и минимальный интервал между запусками;
##  - у звука есть приоритет: важное вытесняет мелкое, мелкое при переполнении просто не играет;
##  - далёкие от своего героя звуки тише, совсем мелкие вдали не играют;
##  - высота каждый раз слегка разная;
##  - громкие события (рог волны, Вестник, ульта) на секунду прижимают музыку.
## Музыка — четыре слоя одной длины и тональности: фон, колокольчики, барабаны, бой. Слои плавно
## включаются по ходу забега: тир угрозы, большая волна, Вестник, шторм.

const DIR := "res://assets/audio/"
const SAVE := "user://audio.cfg"
const POOL := 14
const POOL_LITE := 6

const STEMS := ["m_pad", "m_bells", "m_drums", "m_drive"]
const STEM_DB := [-7.0, -9.0, -8.0, -9.0]
# телефон: два готовых микса (спокойный и боевой) вместо четырёх слоёв
const LITE_STEMS := ["m_calm", "m_battle"]
const LITE_DB := [-7.0, -8.0]   # потолок каждого слоя: музыка остаётся под эффектами

# имя -> [группа, приоритет 0..3, громкость дБ, разброс высоты]
const SOUNDS := {
	"atk_ranged": ["atk", 1, -5.0, 0.07], "atk_ranged2": ["atk", 1, -5.0, 0.07],
	"atk_melee": ["atk", 1, -4.0, 0.06], "atk_melee2": ["atk", 1, -4.0, 0.06],
	"hit": ["hit", 0, -11.0, 0.12], "hit2": ["hit", 0, -11.0, 0.12],
	"die": ["die", 1, -8.0, 0.12], "die2": ["die", 1, -8.0, 0.12], "die_big": ["die_big", 2, -3.0, 0.05],
	"spit": ["spit", 0, -10.0, 0.1], "enemy_hit": ["enemy_hit", 0, -12.0, 0.1],
	"lh_hit": ["lh_hit", 2, -4.0, 0.04], "lh_warn": ["lh_warn", 3, -2.0, 0.0],
	"hurt": ["hurt", 2, -3.0, 0.05], "hero_die": ["hero", 3, 0.0, 0.0], "respawn": ["hero", 2, -3.0, 0.0],
	"recall": ["recall", 2, -4.0, 0.0], "coin": ["coin", 0, -10.0, 0.05],
	"levelup": ["levelup", 2, -3.0, 0.0], "facet": ["facet", 2, -3.0, 0.03],
	"buy": ["shop", 2, -4.0, 0.03], "sell": ["shop", 2, -5.0, 0.03], "craft": ["shop", 2, -3.0, 0.02], "amber": ["coin", 1, -8.0, 0.04],
	"v_m_eff1": ["voice", 2, -4.0, 0.0], "v_m_eff2": ["voice", 2, -4.0, 0.0], "v_f_eff1": ["voice", 2, -4.0, 0.0], "v_f_eff2": ["voice", 2, -4.0, 0.0],
	"v_m_hurt1": ["voicehurt", 2, -3.0, 0.0], "v_m_hurt2": ["voicehurt", 2, -3.0, 0.0], "v_f_hurt1": ["voicehurt", 2, -3.0, 0.0], "v_f_hurt2": ["voicehurt", 2, -3.0, 0.0],
	"v_m_die": ["voicedie", 3, -1.0, 0.0], "v_f_die": ["voicedie", 3, -1.0, 0.0],
	"cry1": ["cry", 1, -7.0, 0.1], "cry2": ["cry", 1, -7.0, 0.1], "cry3": ["cry", 1, -8.0, 0.1], "cry4": ["cry", 1, -7.0, 0.08],
	"nocast": ["ui", 1, -8.0, 0.0], "ui": ["ui", 1, -8.0, 0.0],
	"nest_hit": ["nest_hit", 1, -6.0, 0.06], "nest_die": ["event", 3, 0.0, 0.0],
	"wave_horn": ["event", 3, -1.0, 0.0], "herald": ["event", 3, -1.0, 0.0], "tier_up": ["event", 3, -3.0, 0.0],
	"storm": ["event", 3, -1.0, 0.0], "win": ["event", 3, -1.0, 0.0], "lose": ["event", 3, -1.0, 0.0],
}
# группа -> [сколько голосов одновременно, минимальный интервал, с]
const GROUPS := {
	"atk": [3, 0.07], "hit": [3, 0.05], "die": [3, 0.09], "die_big": [2, 0.25], "spit": [2, 0.12], "enemy_hit": [2, 0.15],
	"lh_hit": [1, 0.35], "lh_warn": [1, 4.0], "hurt": [1, 0.3], "hero": [1, 1.0], "recall": [1, 0.5], "coin": [2, 0.08], "voice": [2, 0.45], "voicehurt": [1, 0.6], "voicedie": [2, 1.0], "cry": [2, 0.5], "shop": [2, 0.1],
	"levelup": [1, 1.0], "facet": [2, 0.12], "ui": [1, 0.1], "nest_hit": [1, 0.3], "event": [2, 0.5], "spell": [4, 0.05],
}
# голос героя: пол набора и поправка высоты (ниже — крупнее)
const VOICES := {"signal": ["m", 1.0], "smith": ["f", 1.0], "weaver": ["m", 1.1], "bellringer": ["m", 0.92], "harpooner": ["m", 0.78], "ashbearer": ["m", 1.04],
	"mistblade": ["m", 1.12], "houndmaster": ["m", 0.82], "gunner": ["m", 0.9], "stormcaller": ["f", 1.08]}
# умение без своего файла звучит готовым звуком похожего умения (сейчас у всех 10 героев свои)
const SPELL_ALIAS := {}
# как громко и насколько прижать музыку на ультах (slot == "ult")
const ULT_DUCK := 0.35

var game
var main
var unlocked := false
var lite := false   # телефон: меньше голосов, один трек вместо четырёх слоёв
var vol_music := 0.6
var vol_sfx := 0.85

var _streams := {}
var _music: Array = []      # AudioStreamPlayer на слой
var _pool: Array = []       # [{p, group, prio, t0}]
var _last := {}             # группа -> время последнего запуска
var _mix := [0.0, 0.0, 0.0, 0.0]   # текущие громкости слоёв 0..1
var _battle := 0.0
var _duck := 0.0
var _duck_hold := 0.0
var _scan_t := 0.0
var _threat := 0     # число тварей волны/Вестника на поле
var _heralds := 0
var _music_started := false
var _ended := false

# слежение за состоянием
var _base_ready := false
var _wave := 0
var _tier := 1
var _storm := false
var _state := "play"
var _light := 0.0
var _warn_lvl := 0
var _hp := 0.0
var _dead := 0.0
var _nest_hp: Array = []
var _alt := 0
var _dead_by := {}
var _prev_ms := 0
var _test := false
var _count := {}

# интерфейс
var panel_open := false
var show_button := true   # меню HUD может выключить: main.audio.show_button = false и открывать панель через panel_open
var _drag := ""
var _btn := Rect2()
var _panel := Rect2()
var _sl_music := Rect2()
var _sl_sfx := Rect2()
var _close := Rect2()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_load_settings()
	lite = main != null and bool(main.mobile)
	for b in ["Music", "SFX"]:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")
	for n in (LITE_STEMS if lite else STEMS) + SOUNDS.keys() + _spell_ids():
		_streams[n] = _load(n)
	for n in SPELL_ALIAS.keys():
		_streams[n] = _streams.get(SPELL_ALIAS[n])
	var names: Array = LITE_STEMS if lite else STEMS
	for i in names.size():
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		p.stream = _streams[names[i]]
		p.volume_db = -80.0
		add_child(p)
		_music.append(p)
	for i in (POOL_LITE if lite else POOL):
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append({"p": p, "group": "", "prio": 0, "t0": 0.0})
	_apply_bus()
	if OS.has_feature("web"):
		# HUD и лобби съедают первое касание раньше нашего _input, поэтому ждём жест прямо в браузере
		JavaScriptBridge.eval("window.__gesture = false; ['pointerdown','touchstart','mousedown','keydown'].forEach(function(t){ window.addEventListener(t, function(){ window.__gesture = true; }, {capture: true, passive: true}); });")
	if "--audio-test" in OS.get_cmdline_user_args():
		unlocked = true   # отладка: без касания, считаем запуски по именам
		_test = true
	panel_open = "--audio-panel" in OS.get_cmdline_user_args()


static func _spell_ids() -> Array:
	return ["flare", "charge", "ricochet", "beam", "hammer", "throw", "wall", "anvil", "avatar", "veil", "thrall", "calm",
		"soundwave", "bell", "alarm", "harpoon", "cleave", "final", "puddle", "ash_shell", "ash_rain",
		"whirl", "mist_step", "twins", "pack", "roar", "eagle", "shell", "grapeshot", "barrage",
		"chain_lightning", "strike", "rod"]


func _load(n: String):
	var path := DIR + (n if n.begins_with("m_") else "s_" + n) + ".ogg"
	if not ResourceLoader.exists(path):
		return null
	var st = load(path)
	if st is AudioStreamOggVorbis and n.begins_with("m_"):
		st.loop = true
	return st


## Новая игра (main.start): сбрасываем слежение за состоянием.
func bind(g) -> void:
	game = g
	_base_ready = false
	_ended = false
	_nest_hp = []
	_battle = 0.0
	_threat = 0


# ---------------------------------------------------------------- ввод и запуск

func _input(e: InputEvent) -> void:
	var press := false
	var release := false
	var pos := Vector2.ZERO
	var moving := false
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		press = e.pressed
		release = not e.pressed
		pos = e.position
	elif e is InputEventScreenTouch:
		press = e.pressed
		release = not e.pressed
		pos = e.position
	elif e is InputEventMouseMotion and _drag != "":
		moving = true
		pos = e.position
	elif e is InputEventScreenDrag and _drag != "":
		moving = true
		pos = e.position
	elif e is InputEventKey and e.pressed and not e.echo:
		_unlock()
		if e.keycode == KEY_M:
			vol_music = 0.0 if vol_music > 0.0 else 0.6
			vol_sfx = 0.0 if vol_sfx > 0.0 else 0.85
			_apply_bus()
			_save_settings()
		return
	else:
		return
	if press:
		_unlock()
	# Кнопка и панель перехватывают касание, чтобы стик и умения под ними не срабатывали.
	if press:
		if panel_open:
			if _close.has_point(pos) or not _panel.has_point(pos):
				panel_open = false
				_save_settings()
			elif _sl_music.grow(18).has_point(pos):
				_drag = "music"
				_set_slider(pos)
			elif _sl_sfx.grow(18).has_point(pos):
				_drag = "sfx"
				_set_slider(pos)
			get_viewport().set_input_as_handled()
			queue_redraw()
		elif show_button and _btn.grow(6).has_point(pos):
			panel_open = true
			get_viewport().set_input_as_handled()
			queue_redraw()
	elif moving:
		_set_slider(pos)
		get_viewport().set_input_as_handled()
	elif release and _drag != "":
		_drag = ""
		_save_settings()
		get_viewport().set_input_as_handled()


func _set_slider(pos: Vector2) -> void:
	var r: Rect2 = _sl_music if _drag == "music" else _sl_sfx
	var v: float = clamp((pos.x - r.position.x) / r.size.x, 0.0, 1.0)
	if v < 0.04:
		v = 0.0
	if _drag == "music":
		vol_music = v
	elif _drag == "sfx":
		vol_sfx = v
		if v > 0.0 and unlocked:
			play("ui")  # звук-образец громкости
	_apply_bus()
	queue_redraw()


## Браузеры не дают играть звук до первого касания: музыку включаем на нём.
func _unlock() -> void:
	if unlocked:
		return
	unlocked = true
	_start_music()


func _start_music() -> void:
	if _music_started:
		return
	_music_started = true
	for p in _music:
		if p.stream:
			p.play()


func _load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(SAVE) == OK:
		vol_music = float(c.get_value("audio", "music", vol_music))
		vol_sfx = float(c.get_value("audio", "sfx", vol_sfx))


func _save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("audio", "music", vol_music)
	c.set_value("audio", "sfx", vol_sfx)
	c.save(SAVE)


func _apply_bus() -> void:
	var sfx_i := AudioServer.get_bus_index("SFX")
	AudioServer.set_bus_volume_db(sfx_i, linear_to_db(max(vol_sfx, 0.0001)))
	AudioServer.set_bus_mute(sfx_i, vol_sfx <= 0.001)
	_apply_music_bus()


func _apply_music_bus() -> void:
	var mi := AudioServer.get_bus_index("Music")
	var g: float = vol_music * (1.0 - 0.6 * clamp(_duck, 0.0, 1.0))
	AudioServer.set_bus_volume_db(mi, linear_to_db(max(g, 0.0001)))
	AudioServer.set_bus_mute(mi, vol_music <= 0.001)


# ---------------------------------------------------------------- голоса

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _listener() -> Vector2:
	if game and is_instance_valid(game):
		var h = game.local_hero()
		if h:
			return h.pos
		return game.LH
	return Vector2.ZERO


## Играет звук name. pos — где он случился (null: у слушателя), db — поправка громкости,
## mine — звук от своего героя (не затухает с расстоянием).
func play(n: String, pos = null, db := 0.0, mine := false, pitch_mul := 1.0) -> void:
	if not unlocked or vol_sfx <= 0.001:
		return
	var st = _streams.get(n)
	if st == null:
		return
	var def: Array = SOUNDS.get(n, ["spell", 2, 0.0, 0.05])
	var group: String = def[0]
	var prio: int = def[1]
	var gdef: Array = GROUPS.get(group, [3, 0.05])
	if lite:
		if prio == 0:
			return   # на телефоне мелкие звуки (удары, плевки) не играем
		gdef = [max(1, int(gdef[0]) / 2), float(gdef[1]) * 1.5]
	var now := _now()
	if now - float(_last.get(group, -9.0)) < float(gdef[1]):
		return
	# расстояние до своего героя
	var gain := 1.0
	if pos != null and not mine:
		var coop: bool = game != null and is_instance_valid(game) and game.heroes.size() > 1
		var d: float = _listener().distance_to(pos)
		if d > 160.0:
			gain = lerp(1.0, 0.12 if coop else 0.25, clamp((d - 160.0) / (500.0 if coop else 700.0), 0.0, 1.0))
			if prio < 2 and d > (480.0 if coop else 650.0):
				return
			if coop and prio < 3 and d > 800.0:
				return
		if coop:
			gain *= 0.6   # в коопе чужое тише своего (~-4,5 дБ)
	# свободный голос / вытеснение
	var same := 0
	var oldest_same = null
	var free = null
	var weakest = null
	for v in _pool:
		var p: AudioStreamPlayer = v.p
		if not p.playing:
			if free == null:
				free = v
			continue
		if v.group == group:
			same += 1
			if oldest_same == null or v.t0 < oldest_same.t0:
				oldest_same = v
		if v.prio < prio and (weakest == null or v.prio < weakest.prio or (v.prio == weakest.prio and v.t0 < weakest.t0)):
			weakest = v
	var slot = null
	if same >= int(gdef[0]):
		if prio >= 2 and oldest_same != null:
			slot = oldest_same
		else:
			return
	elif free != null:
		slot = free
	elif weakest != null:
		slot = weakest
	else:
		return
	_last[group] = now
	if _test:
		_count[n] = int(_count.get(n, 0)) + 1
	var pl: AudioStreamPlayer = slot.p
	pl.stream = st
	pl.volume_db = float(def[2]) + db + linear_to_db(gain)
	pl.pitch_scale = (1.0 + randf_range(-float(def[3]), float(def[3]))) * pitch_mul
	pl.play()
	slot.group = group
	slot.prio = prio
	slot.t0 = now


## Голос героя: kind = eff (усилие), hurt (кряхтение), die (крик смерти).
func _say(kind: String, hero, mine: bool) -> void:
	if hero == null:
		return
	var v: Array = VOICES.get(hero.key, ["m", 1.0])
	var nm := "v_%s_%s" % [v[0], kind]
	if kind != "die":
		nm += str(1 + randi() % 2)
	play(nm, hero.pos, 0.0, mine, float(v[1]))


func duck(amount: float, hold := 0.8) -> void:
	_duck = max(_duck, amount)
	_duck_hold = max(_duck_hold, hold)


# ---------------------------------------------------------------- события из игры

func _process(_scaled_delta: float) -> void:
	Prof.begin("audio")
	_process_p(_scaled_delta)
	Prof.end("audio")


func _process_p(_scaled_delta: float) -> void:
	# настоящее время: при паузе и выборе героя Engine.time_scale = 0, а музыка должна идти
	var now_ms := Time.get_ticks_msec()
	var delta: float = clamp((now_ms - _prev_ms) / 1000.0, 0.0, 0.1)
	_prev_ms = now_ms
	if not unlocked:
		if OS.has_feature("web"):
			if bool(JavaScriptBridge.eval("window.__gesture === true", true)):
				_unlock()
		elif Input.is_anything_pressed():
			_unlock()
	if not is_instance_valid(game):
		return
	if unlocked:
		_start_music()
	_scan_events()
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.25
		_scan_threat()
	_update_music(delta)
	if visible:
		queue_redraw()


func _scan_threat() -> void:
	var th := 0
	var he := 0
	for u in game.enemies:
		if u.ally:
			continue
		if u.kind == "wave" or u.kind == "herald":
			th += 1
		if u.kind == "herald":
			he += 1
	_threat = th
	if _base_ready and he > _heralds:
		play("herald", null, 0.0, true)
		duck(0.5, 1.6)
	_heralds = he


func _scan_events() -> void:
	var g = game
	for f in g.fx:
		if f.has("_snd"):
			continue
		f["_snd"] = true
		if not _base_ready:
			continue
		_on_fx(f)
	for tx in g.texts:
		if tx.has("_snd"):
			continue
		tx["_snd"] = true
		if not _base_ready:
			continue
		_on_text(tx)

	var lh = g.local_hero()
	if not _base_ready:
		_wave = g.wave_n
		_tier = g.tier
		_storm = g.storm
		_state = g.state
		_light = g.light
		_hp = lh.hp if lh else 0.0
		_dead = lh.dead if lh else 0.0
		_nest_hp = []
		for ns in g.nests:
			_nest_hp.append(ns.hp)
		_base_ready = true
		return

	if g.wave_n > _wave:
		play("wave_horn", null, 0.0, true)
		duck(0.55, 2.4)
	_wave = g.wave_n
	if g.tier > _tier:
		play("tier_up", null, 0.0, true)
		duck(0.3, 1.5)
	_tier = g.tier
	if g.storm and not _storm:
		play("storm", null, 0.0, true)
		duck(0.5, 2.0)
	_storm = g.storm
	if g.state != _state:
		_state = g.state
		if _state == "win" or _state == "lose":
			_ended = true
			play(_state, null, 0.0, true)
			duck(0.8, 4.5)
	# свет Маяка: предупреждение на 35% и 15%
	var ratio: float = g.light / max(g.light_max, 1.0)
	var lvl := 0
	if ratio < 0.15:
		lvl = 2
	elif ratio < 0.35:
		lvl = 1
	if lvl > _warn_lvl:
		play("lh_warn", null, 0.0, true)
	_warn_lvl = lvl
	_light = g.light
	# свой герой: боль, смерть, возрождение
	if lh:
		if lh.hp < _hp - 0.5 and lh.dead <= 0.0:
			play("hurt", null, 0.0, true)
			_say("hurt", lh, true)
		if lh.dead > 0.0 and _dead <= 0.0:
			play("hero_die", null, 0.0, true)
			duck(0.4, 1.5)
		elif lh.dead <= 0.0 and _dead > 0.0:
			play("respawn", null, 0.0, true)
		_hp = lh.hp
		_dead = lh.dead
	# крик смерти любого героя (свой и чужие)
	for h in g.heroes:
		var was: float = float(_dead_by.get(h.slot, 0.0))
		if h.dead > 0.0 and was <= 0.0:
			_say("die", h, h.slot == g.local_slot)
		_dead_by[h.slot] = h.dead
	# Гнёзда
	for i in g.nests.size():
		var hp: float = g.nests[i].hp
		if i < _nest_hp.size():
			if hp <= 0.0 and _nest_hp[i] > 0.0:
				play("nest_die", g.nests[i].pos)
				duck(0.5, 2.0)
			elif hp < _nest_hp[i] - 1.0:
				play("nest_hit", g.nests[i].pos)
			_nest_hp[i] = hp
		else:
			_nest_hp.append(hp)


func _on_fx(f: Dictionary) -> void:
	var g = game
	match String(f.type):
		"cast":
			var id := String(f.get("snd", f.get("id", "")))  # snd: звук другого умения (новые умения без своего файла)
			if _streams.get(id) == null:
				return
			var shooter = g.nearest_hero(f.p, 4.0)
			var mine: bool = shooter != null and shooter.slot == g.local_slot
			var ult: bool = f.get("slot", "") == "ult"
			play(id, f.p, 2.0 if ult else 0.0, mine)
			if ult or randf() < 0.55:
				_say("eff", shooter, mine)
			if ult:
				duck(ULT_DUCK, 0.9)
		"snd":
			var sid := String(f.get("id", ""))
			var who = g.nearest_hero(f.p, 4.0)
			play(sid, f.p, 0.0, who != null and who.slot == g.local_slot)
		"shot":
			var mx := float(f.max)
			if absf(mx - 0.12) < 0.005:
				var h = g.nearest_hero(f.a, 4.0)
				if h == null:
					return
				var melee: bool = HeroModels.get_cfg(h.key).get("melee", false)
				_alt += 1
				var nm: String = ("atk_melee" if melee else "atk_ranged") + ("2" if _alt % 2 == 0 else "")
				var mine: bool = h.slot == g.local_slot
				play(nm, f.a, 0.0 if mine else -3.0, mine)
				play("hit" if _alt % 3 else "hit2", f.b, 0.0)
				if randf() < 0.22:
					_say("eff", h, mine)
			elif absf(mx - 0.15) < 0.005:
				var c: Color = f.col
				if c.b > 0.9 and c.r < 0.7:
					return  # выстрел союзного Морока
				play("spit", f.a)
				if randf() < 0.3:
					play("cry3", f.a)
		"ring":
			var p: Vector2 = f.p
			var r := float(f.r)
			if p.distance_to(g.LH) < 2.0:
				if absf(r - (g.LH_R + 6.0)) < 0.5:
					play("lh_hit", g.LH)
				elif absf(r - 90.0) < 0.5:
					play("facet", g.LH, 0.0, true)
			elif absf(r - 40.0) < 0.5 and absf(float(f.max) - 0.3) < 0.01:
				play("recall", p)


func _on_text(tx: Dictionary) -> void:
	var s: String = String(tx.s)
	var p: Vector2 = tx.p
	if s.begins_with("+") and s.find("янтар") < 0:
		var gold := int(s.substr(1))
		if gold >= 60:
			play("die_big", p)
		else:
			_alt += 1
			play("die" if _alt % 2 else "die2", p)
			if randf() < 0.3:
				play("cry%d" % (1 + randi() % 4), p)
	elif s.begins_with("Пробуждение"):
		play("tier_up", p, 0.0, p.distance_to(_listener()) < 80.0)
		duck(0.3, 1.2)
	elif s.find("янтар") >= 0 and s.begins_with("+"):
		play("amber", p)
	elif s.begins_with("Уровень"):
		play("levelup", p, 0.0, p.distance_to(_listener()) < 80.0)
	elif s == "нет цели":
		if p.distance_to(_listener()) < 80.0:
			play("nocast", null, 0.0, true)


# ---------------------------------------------------------------- музыка

func _update_music(delta: float) -> void:
	var g = game
	# насколько бой: большая волна/Вестник на поле — полный, шторм — высокий
	var target := 0.0
	if _threat > 0:
		target = 1.0
	elif g.storm:
		target = 0.75
	if _ended:
		target = 0.0
	_battle = move_toward(_battle, target, delta * (0.5 if target > _battle else 0.14))
	var tension: float = clamp((float(g.tier) - 1.0) / 3.0, 0.0, 1.0)
	var want: Array
	var db: Array = STEM_DB
	if lite:
		# два готовых микса: спокойный всегда звучит, боевой вплывает на волне и держится на высоком тире
		db = LITE_DB
		want = [
			(0.95 - 0.7 * _battle) if not _ended else 0.5,
			0.0 if _ended else max(_battle, tension * 0.35),
		]
	else:
		want = [
			0.95 if not _ended else 0.5,
			(0.95 - 0.5 * _battle) if not _ended else 0.25,
			0.0 if _ended else max(tension * 0.6, _battle),
			0.0 if _ended else _battle * (0.7 + 0.3 * tension),
		]
	var lead: float = _music[0].get_playback_position()
	for i in _music.size():
		_mix[i] = move_toward(_mix[i], want[i], delta * 0.35)
		var p: AudioStreamPlayer = _music[i]
		p.volume_db = db[i] + linear_to_db(max(_mix[i], 0.0001)) if _mix[i] > 0.001 else -80.0
		# тихий слой не декодируем: на телефоне каждый стрим Vorbis — нагрузка на главный поток.
		# Просыпаясь, слой встаёт на позицию ведущего, иначе ритм разъедется.
		var silent: bool = _mix[i] <= 0.001 and want[i] <= 0.001
		if p.stream_paused != silent:
			p.stream_paused = silent
			if not silent and i > 0:
				p.seek(lead)
	# дакинг музыки
	if _duck_hold > 0.0:
		_duck_hold -= delta
	else:
		_duck = move_toward(_duck, 0.0, delta * 0.7)
	_apply_music_bus()


# ---------------------------------------------------------------- кнопка и панель настроек

func _draw() -> void:
	var S: Vector2 = get_viewport_rect().size
	_btn = Rect2(S.x - 74, 112, 52, 52)
	var c := _btn.get_center()
	if show_button:
		_draw_button(c)
	if not panel_open:
		return
	_draw_panel(S)


func _draw_button(c: Vector2) -> void:
	var gold := Color(0.93, 0.78, 0.38)
	draw_circle(c, 26, Color(0.1, 0.08, 0.13, 0.82))
	draw_arc(c, 26, 0, TAU, 40, Color(gold, 0.8), 2.5, true)
	# динамик
	var col := gold if (vol_music > 0.0 or vol_sfx > 0.0) else Color(0.6, 0.55, 0.6)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-13, -5), c + Vector2(-6, -5), c + Vector2(2, -12), c + Vector2(2, 12), c + Vector2(-6, 5), c + Vector2(-13, 5)]), col)
	if vol_music > 0.0 or vol_sfx > 0.0:
		draw_arc(c + Vector2(2, 0), 8, -0.9, 0.9, 10, col, 2.5, true)
		draw_arc(c + Vector2(2, 0), 14, -0.9, 0.9, 12, col, 2.5, true)
	else:
		draw_line(c + Vector2(6, -8), c + Vector2(16, 8), Color(0.9, 0.4, 0.4), 3)
		draw_line(c + Vector2(16, -8), c + Vector2(6, 8), Color(0.9, 0.4, 0.4), 3)


func _draw_panel(S: Vector2) -> void:
	var gold := Color(0.93, 0.78, 0.38)
	draw_rect(Rect2(Vector2.ZERO, S), Color(0, 0, 0, 0.55))
	var w: float = min(S.x - 60.0, 560.0)
	_panel = Rect2((S.x - w) / 2.0, S.y / 2.0 - 190.0, w, 380.0)
	draw_rect(_panel, Color(0.09, 0.075, 0.12, 0.97))
	draw_rect(_panel, gold, false, 3)
	var f: Font = ThemeDB.fallback_font
	draw_string(f, Vector2(_panel.position.x, _panel.position.y + 56), "Звук", HORIZONTAL_ALIGNMENT_CENTER, _panel.size.x, 34, Color(1, 0.92, 0.7))
	_sl_music = Rect2(_panel.position.x + 40, _panel.position.y + 142, _panel.size.x - 80, 18)
	_sl_sfx = Rect2(_panel.position.x + 40, _panel.position.y + 236, _panel.size.x - 80, 18)
	_slider(f, _sl_music, "Музыка", vol_music, gold)
	_slider(f, _sl_sfx, "Эффекты", vol_sfx, gold)
	_close = Rect2(_panel.position.x + _panel.size.x / 2.0 - 110, _panel.end.y - 80, 220, 56)
	draw_rect(_close, Color(0.55, 0.4, 0.15))
	draw_rect(_close, gold, false, 2)
	draw_string(f, Vector2(_close.position.x, _close.position.y + 38), "Готово", HORIZONTAL_ALIGNMENT_CENTER, _close.size.x, 26, Color(1, 0.95, 0.8))


func _slider(f: Font, r: Rect2, label: String, v: float, gold: Color) -> void:
	draw_string(f, Vector2(r.position.x, r.position.y - 18), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(0.92, 0.88, 0.8))
	draw_string(f, Vector2(r.position.x, r.position.y - 18), "%d%%" % int(round(v * 100.0)), HORIZONTAL_ALIGNMENT_RIGHT, r.size.x, 24, Color(0.75, 0.7, 0.65))
	draw_rect(r, Color(0.2, 0.17, 0.24))
	draw_rect(Rect2(r.position, Vector2(r.size.x * v, r.size.y)), gold)
	draw_circle(Vector2(r.position.x + r.size.x * v, r.get_center().y), 17, Color(1, 0.92, 0.65))
	draw_arc(Vector2(r.position.x + r.size.x * v, r.get_center().y), 17, 0, TAU, 24, Color(0.4, 0.3, 0.1), 2, true)


func _exit_tree() -> void:
	if _test:
		print("AUDIO plays: ", _count)
