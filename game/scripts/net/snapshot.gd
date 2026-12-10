extends RefCounted
## Снимок мира: хост упаковывает game.gd в байты, гость раскладывает их в свой game.gd.
## Гость не считает бой: его game держит заглушки тварей (те же объекты Unit) и героев,
## поэтому world3d, overlay и HUD рисуют их как обычно.
##
## Вес: тварь 12 байт, герой ~60 байт, эффекты только новые. 100 тварей при 15 Гц ≈ 20 КБ/с.

const GameScript = preload("res://scripts/game.gd")
const VERSION := 12
const KINDS := ["melee", "ranged", "wave", "herald", "hound", "eagle", "clone", "shadow"]
const STATES := ["play", "win", "lose"]

var interval := 1.0 / 15.0     # как часто хост шлёт снимки (net.json → snapshot_hz)

var _zid := 0          # хост: номер для каждой зоны, чтобы гость обновлял те же словари

# --- гость ---
# Чужих героев и тварей гость рисует чуть в прошлом (буфер ~0,1 с + разброс доставки) и плавно
# ведёт между двумя снимками по времени хоста. Тогда неровная доставка через релей
# (снимки приходят пачками, с паузами) не превращается в «стоп-рывок» на каждом снимке.
# Свой герой идёт от стика сразу; позицию хоста сравниваем с тем, где он был у нас пинг назад.
var zones_by_id := {}  # _zid -> словарь в g.zones (world3d узнаёт зону по самому словарю)
var units := {}        # id -> {u, s: [[время хоста, pos], …]}
var heroes_i := {}     # slot -> [[время хоста, pos], …]
var _efx_n := 0        # хост: эффекты героев шлём каждым 4-м снимком (~4 раза в с), гость досчитывает время сам
var got_first := false
var interp_delay := 0.1   # net.json → interp_delay: минимальный запас буфера, с
const KEEP := 10          # сколько снимков помнить на тварь/героя
const EXTRAP := 0.06      # если снимок опоздал, ведём дальше по скорости не дольше этого, с

var newest_t := -1.0   # время хоста в самом свежем снимке
var play_t := -1.0     # время хоста, которое рисуем сейчас
var _offs := []        # [[местное время прихода, приход − время хоста], …] за 3 с
var _delay := 0.1      # текущий запас буфера (растёт быстро, сжимается медленно)
var _last_s := -1.0

# свой герой
var pred_mv := Vector2.ZERO    # стик, который ушёл хосту (квантованный, как его увидит хост)
var sent_at := {}              # номер ввода -> местное время отправки
var rtt := 0.15                # пинг до хоста и обратно, с (минимум недавних замеров)
var _rtt_s := []               # [[местное время, замер], …]
var _last_ack := -1
var _hist := []                # [[местное время, pos]] свой герой за 1,5 с
var _srv_pos := Vector2.ZERO
var _srv_new := false
var _srv_look := 0.0           # наше местное время, в котором мы были там, где хост видел героя
var _corr := Vector2.ZERO      # остаток поправки к позиции хоста, вливается за ~0,25 с
var stat_corr := 0             # отладка: сколько раз поправляли свою позицию
var stat_snap := 0             # отладка: сколько раз ставили свою позицию жёстко


# ======================= Хост =======================

func encode(g) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.big_endian = false
	b.put_u8(VERSION)
	b.put_float(g.time)
	b.put_u8(STATES.find(g.state) | (0x80 if g.paused else 0) | (0x40 if g.dungeon else 0))
	b.put_u8(g.dun_cleared)
	b.put_u8(g.dun_bs)
	# арена Бездны: состояние демона, жаровни (прогресс; 255 — горит) и ловушки
	b.put_u8(g.arena_bs if g.arena_on else 0)
	if g.arena_on:
		for br in g.arena_braz:
			b.put_u8(255 if br.lit else int(clamp(br.p, 0.0, 0.99) * 254.0))
		b.put_u8(g.arena_traps.size())
		for tp in g.arena_traps:
			b.put_16(int(round(tp.pos.x)))
			b.put_16(int(round(tp.pos.y)))
			b.put_u8(int(tp.kind) | (2 if tp.arm > 0.0 else 0))
	# ключ Бездны: 0 нет, иначе 1 + слот носителя (0 — на полу)
	b.put_u8(0 if not g.key_on else 1 + (g.key_holder + 1))
	if g.key_on:
		b.put_16(int(round(g.key_pos.x)))
		b.put_16(int(round(g.key_pos.y)))
	b.put_u8(g.abyss_floor | (0x80 if g.abyss_run.stairs_open else 0))   # Спуск в Бездну: этаж и открыта ли лестница
	b.put_u32(g.abyss_run.seed)
	g.abyss_run.net_write(b)   # этажи 2–4: точки (источники, жаровни, плиты, рычаги) и полоски героев
	b.put_u8(g.tier)
	b.put_u8(g.wave_n)
	b.put_float(g.next_wave_at)
	b.put_u8(1 if g.storm else 0)
	b.put_float(g.light)
	b.put_u16(g.kills)
	# гнёзда
	b.put_u8(g.nests.size())
	for ns in g.nests:
		b.put_float(ns.hp)
		b.put_u8(1 if ns.hit_t > 0.0 else 0)
	# крылья за гнёздами: открыто/факел и разжигание костра
	for wb in 4:
		b.put_u8((1 if g.wing_open[wb] else 0) | (2 if g.torch_lit[wb] else 0))
		b.put_u8(int(clamp(g.fire[wb], 0.0, 1.0) * 255.0))
		b.put_u8(g.shadow_state[wb])
		b.put_u8(int(ceil(max(g.brazier_t[wb][0], 0.0))))
		b.put_u8(int(ceil(max(g.brazier_t[wb][1], 0.0))))
	# герои
	b.put_u8(g.heroes.size())
	for h in g.heroes:
		b.put_u8(h.slot)
		b.put_16(int(round(h.pos.x)))
		b.put_16(int(round(h.pos.y)))
		b.put_8(int(round(h.dir.x * 127.0)))
		b.put_8(int(round(h.dir.y * 127.0)))
		b.put_float(h.hp)
		b.put_float(h.dead)
		b.put_u8(h.level)
		b.put_u16(h.xp)
		b.put_u32(h.gold)
		b.put_u16(h.stats.power)
		b.put_u16(h.stats.agility)
		b.put_u16(h.stats.radiance)
		b.put_float(h.shield)
		b.put_float(h.attack_cd_left)
		b.put_float(h.recall_cd_left)
		var cds: Array = []
		for a in h.abil.list:
			cds.append(h.abil.cd_left.get(a.id, 0.0))
		b.put_u8(cds.size())
		for c in cds:
			b.put_half(c)
		b.put_u8(h.abil.points)
		for a in h.abil.list:
			b.put_u8(h.abil.rank(a))
		b.put_u16(h.amber)
		b.put_u16(h.lenses)
		b.put_u8(h.items.size())
		for id in h.items:
			b.put_u8(max(item_ids(g).find(id), 0))
		b.put_u8(1 if h.online else 0)
		b.put_u8((1 if h.stealth_t > 0.0 else 0) | (2 if h.buff_t > 0.0 else 0) | (4 if h.stun_t > 0.0 else 0) | (8 if h.slow_t > 0.0 else 0))
		b.put_u8(int(round(h.dark)))
		b.put_u8(h.in_seq & 255)   # последний ввод гостя, который хост уже применил
		b.put_u8(int(clamp((Time.get_ticks_msec() - h.in_ms) / 4.0, 0.0, 255.0)))   # и сколько он уже действует, ×4 мс
	# твари
	b.put_u16(g.enemies.size())
	for u in g.enemies:
		b.put_u16(u.id)
		b.put_u8(max(KINDS.find(u.kind), 0))
		b.put_u8(clamp(u.tier, 0, 63) | (clamp(u.variant, 0, 3) << 6))  # верхние 2 бита: вид твари
		b.put_u8(u.bridge)
		b.put_16(int(round(u.pos.x)))
		b.put_16(int(round(u.pos.y)))
		b.put_u8(int(clamp(u.hp / max(u.max_hp, 0.001), 0.0, 1.0) * 255.0))
		var f := 0
		if u.hit_t > 0.0: f |= 1
		if u.cd_left > u.attack_cd - interval: f |= 2   # ударила с прошлого снимка
		if u.stun_t > 0.0: f |= 4
		if u.slow_t > 0.0: f |= 8
		if u.mark_t > 0.0: f |= 16
		if u.burn_t > 0.0: f |= 32
		if u.ally: f |= 64
		if u.taunt_t > 0.0: f |= 128
		b.put_u8(f)
		b.put_u8(int(clamp(u.size, 0, 255)))
	# новые эффекты и числа, зоны целиком
	var nfx := []
	for fx in g.fx:
		if not fx.has("_net"):
			fx["_net"] = true
			nfx.append(_clean(fx))
	var ntx := []
	for tx in g.texts:
		if not tx.has("_net"):
			tx["_net"] = true
			ntx.append(_clean(tx))
	var zs := []
	for z in g.zones:
		if not z.has("_zid"):
			_zid += 1
			z["_zid"] = _zid
		zs.append({"_zid": z._zid, "type": z.type, "pos": z.pos, "r": z.r, "t": z.t, "col": z.get("col", Color.WHITE),
			"x": z.get("x", 0.0), "b": z.get("b", 0), "dir": z.get("dir", Vector2.RIGHT), "hp": z.get("hp", 0.0), "max_hp": z.get("max_hp", 0.0), "own": z.get("own", 0)})
	# баффы и дебафы героев (иконки у рамки у гостей): {slot: [[id, осталось с], …]}
	var efx = null
	_efx_n += 1
	if _efx_n % 4 == 1:
		efx = {}
	for h in (g.heroes if efx != null else []):
		var l := []
		for e in g.hero_effects(h):
			l.append([e[0], snappedf(e[1], 0.1)])
		efx[h.slot] = l
	var extra := [nfx, ntx, zs, g.end_reason, efx, g.end_stats if g.state != "play" else []]
	b.put_data(var_to_bytes(extra))
	return b.data_array


func _clean(dct: Dictionary) -> Dictionary:
	var out := {}
	for k in dct.keys():
		if k != "seen" and k != "_net" and k != "_snd":
			out[k] = dct[k]
	return out


# ======================= Гость =======================

func apply(g, data: PackedByteArray) -> void:
	var b := StreamPeerBuffer.new()
	b.big_endian = false
	b.data_array = data
	if b.get_u8() != VERSION:
		return
	var ht := b.get_float()
	var now := _now()
	if newest_t >= 0.0 and ht < newest_t - 2.0:
		reset()   # новый забег у хоста
	g.time = ht
	if ht > newest_t:
		newest_t = ht
	_offs.append([now, now - ht])
	var sb := b.get_u8()
	g.paused = (sb & 0x80) != 0
	g.dungeon = (sb & 0x40) != 0
	g.state = STATES[clamp(sb & 0x3f, 0, 2)]
	g.dun_cleared = b.get_u8()
	g.dun_bs = b.get_u8()
	g.arena_bs = b.get_u8()
	g.arena_on = g.arena_bs != 0
	if g.arena_on:
		if g.arena_braz.size() != 4:
			g.arena_braz = []
			for ai in 4:
				g.arena_braz.append({"pos": Vector2.ZERO, "p": 0.0, "lit": false})
		var ageom: Array = g.arena_geom()
		for bi in 4:
			var br: Dictionary = g.arena_braz[bi]
			br.pos = ageom[0] + Vector2.from_angle(TAU * bi / 4.0) * float(ageom[1]) * 0.88
			var bv := b.get_u8()
			br.lit = bv == 255
			br.p = 1.0 if br.lit else bv / 254.0
		var ntr := b.get_u8()
		g.arena_traps = []
		for ti in ntr:
			var tx := b.get_16()
			var ty := b.get_16()
			var tk := b.get_u8()
			g.arena_traps.append({"pos": Vector2(tx, ty), "kind": tk & 1, "arm": 0.5 if (tk & 2) != 0 else 0.0, "dis": 0.0})
	var kb := b.get_u8()
	g.key_on = kb > 0
	g.key_holder = kb - 2 if kb > 0 else -1
	if g.key_on:
		g.key_pos = Vector2(b.get_16(), b.get_16())
	var ab := b.get_u8()
	var abs_seed := b.get_u32()
	g.abyss_sync(ab & 0x7f, abs_seed, (ab & 0x80) != 0)
	g.abyss_run.net_read(b)
	g.ensure_dun_shop()
	g.tier = b.get_u8()
	g.wave_n = b.get_u8()
	g.next_wave_at = b.get_float()
	g.storm = b.get_u8() == 1
	g.light = b.get_float()
	g.kills = b.get_u16()
	var nn := b.get_u8()
	for i in nn:
		var hp := b.get_float()
		var hit := b.get_u8() == 1
		if i < g.nests.size():
			g.nests[i].hp = hp
			if hit:
				g.nests[i].hit_t = 0.12
	for wb in 4:
		var wf := b.get_u8()
		g.wing_open[wb] = wf & 1 != 0
		g.torch_lit[wb] = wf & 2 != 0
		var fv := b.get_u8()
		g.fire[wb] = 1.0 if fv == 255 else fv / 255.0
		g.shadow_state[wb] = b.get_u8()
		g.brazier_t[wb][0] = float(b.get_u8())
		g.brazier_t[wb][1] = float(b.get_u8())
	var nh := b.get_u8()
	for i in nh:
		var slot := b.get_u8()
		var pos := Vector2(b.get_16(), b.get_16())
		var dir := Vector2(b.get_8(), b.get_8()) / 127.0
		var h = g.hero_by_slot.get(slot)
		var hp := b.get_float()
		var dead := b.get_float()
		var level := b.get_u8()
		var xp := b.get_u16()
		var gold := b.get_u32()
		var st := {"power": b.get_u16(), "agility": b.get_u16(), "radiance": b.get_u16()}
		var shield := b.get_float()
		var acd := b.get_float()
		var rcd := b.get_float()
		var ncd := b.get_u8()
		var cds := []
		for k in ncd:
			cds.append(b.get_half())
		var pts := b.get_u8()
		var rks := []
		for k in ncd:
			rks.append(b.get_u8())
		var amb := b.get_u16()
		var lens_n := b.get_u16()
		var nit := b.get_u8()
		var its := []
		for k in nit:
			var ids := item_ids(g)
			var ii := b.get_u8()
			its.append(ids[ii] if ii < ids.size() else ids[0])
		var online := b.get_u8() == 1
		var hf := b.get_u8()
		var dark := float(b.get_u8())
		var ack := b.get_u8()
		var age := b.get_u8() * 0.004
		if h == null:
			continue
		var stats_changed: bool = h.level != level or h.stats.hash() != st.hash()
		h.level = level
		h.xp = xp
		h.gold = gold
		h.stats = st
		if stats_changed:
			var prev = g.H
			g.use_hero(h)
			g.recalc()
			g.use_hero(prev)
		h.hp = hp
		h.dead = dead
		h.shield = shield
		h.attack_cd_left = acd
		h.recall_cd_left = rcd
		h.online = online
		h.stealth_t = 1.0 if hf & 1 else 0.0
		h.buff_t = 1.0 if hf & 2 else 0.0
		h.stun_t = 1.0 if hf & 4 else 0.0
		h.slow_t = 1.0 if hf & 8 else 0.0
		h.dark = dark
		for k in min(cds.size(), h.abil.list.size()):
			h.abil.cd_left[h.abil.list[k].id] = cds[k]
		h.abil.points = pts
		h.amber = amb
		h.lenses = lens_n
		var items_changed: bool = h.items != its
		h.items = its
		var ranks_changed := false
		for k in min(rks.size(), h.abil.list.size()):
			var aid = h.abil.list[k].id
			if h.abil.ranks.get(aid, 0) != rks[k]:
				h.abil.ranks[aid] = rks[k]
				ranks_changed = true
		if (ranks_changed or items_changed) and not stats_changed:
			var prev2 = g.H
			g.use_hero(h)
			g.recalc()
			g.use_hero(prev2)
		if dir.length() > 0.1:
			h.dir = dir.normalized()
		var hs: Array = heroes_i.get(slot, [])
		if hs.is_empty():
			h.pos = pos
		_push(hs, ht, pos)
		heroes_i[slot] = hs
		if slot == g.local_slot:
			_srv_pos = pos
			_srv_new = true
			# позиция хоста = наш ввод №ack, отправленный тогда-то, плюс age его действия у хоста:
			# ровно там был наш герой в момент «отправка + age» — пинг туда и обратно не важен
			_srv_look = float(sent_at[ack]) + age if sent_at.has(ack) else now - rtt
			if ack != _last_ack:
				_last_ack = ack
				if sent_at.has(ack):
					var smp: float = now - float(sent_at[ack])
					if smp >= 0.0 and smp < 2.0:
						_rtt_s.append([now, smp - age])
	# твари
	var seen := {}
	var nu := b.get_u16()
	for i in nu:
		var id := b.get_u16()
		var kind: String = KINDS[clamp(b.get_u8(), 0, KINDS.size() - 1)]
		var tb := b.get_u8()
		var tier := tb & 63
		var bridge := b.get_u8()
		var pos := Vector2(b.get_16(), b.get_16())
		var hpf := b.get_u8()
		var f := b.get_u8()
		var size := b.get_u8()
		seen[id] = true
		var e: Dictionary = units.get(id, {})
		if e.is_empty():
			var u = GameScript.Unit.new()
			u.id = id
			u.kind = kind
			u.variant = tb >> 6
			u.pos = pos
			u.max_hp = 255.0
			g.enemies.append(u)
			e = {"u": u, "s": []}
			units[id] = e
		var u = e.u
		u.tier = tier
		u.bridge = bridge
		u.size = size
		u.hp = max(hpf, 1)
		u.hit_t = 0.12 if f & 1 else 0.0
		if f & 2:
			u.cd_left += 1.0   # world3d видит рост cd_left и играет удар
		u.stun_t = 1.0 if f & 4 else 0.0
		u.slow_t = 1.0 if f & 8 else 0.0
		u.mark_t = 1.0 if f & 16 else 0.0
		u.burn_t = 1.0 if f & 32 else 0.0
		u.ally = (f & 64) != 0
		u.taunt_t = 1.0 if f & 128 else 0.0
		_push(e.s, ht, pos)
	for id in units.keys():
		if not seen.has(id):
			g.enemies.erase(units[id].u)
			units.erase(id)
	# эффекты, числа, зоны
	if b.get_position() < b.get_size():
		var extra = bytes_to_var(data.slice(b.get_position()))
		if typeof(extra) == TYPE_ARRAY and extra.size() >= 4:
			for fx in extra[0]:
				g.fx.append(fx)
			for tx in extra[1]:
				g.texts.append(tx)
			# зоны обновляем на месте: world3d держит визуал на тот же словарь
			var keep := {}
			var out := []
			for zn in extra[2]:
				var id = zn.get("_zid", 0)
				var zd: Dictionary = zones_by_id.get(id, {})
				if zd.is_empty():
					zd = zn
					zones_by_id[id] = zd
				else:
					for k in zn.keys():
						zd[k] = zn[k]
				keep[id] = true
				out.append(zd)
			for id in zones_by_id.keys():
				if not keep.has(id):
					zones_by_id.erase(id)
			g.zones = out
			g.end_reason = String(extra[3])
			if extra.size() >= 6 and typeof(extra[5]) == TYPE_ARRAY:
				g.end_stats = extra[5]
			if extra.size() >= 5 and typeof(extra[4]) == TYPE_DICTIONARY:
				for slot in extra[4]:
					var eh = g.hero_by_slot.get(int(slot))
					if eh:
						eh.fx_net = extra[4][slot]
	got_first = true


func _now() -> float:
	return Time.get_ticks_usec() / 1e6


## Снимок в историю твари/героя; телепорт (возврат, рождение) — история с нуля.
func _push(arr: Array, t: float, pos: Vector2) -> void:
	if not arr.is_empty() and (pos.distance_to(arr[-1][1]) > 200.0 or t < arr[-1][0]):
		arr.clear()
	if not arr.is_empty() and t == arr[-1][0]:
		arr[-1][1] = pos
		return
	arr.append([t, pos])
	if arr.size() > KEEP:
		arr.pop_front()


## Позиция по истории на время t: между снимками — по прямой, после последнего — чуть дальше по скорости.
static func sample(arr: Array, t: float) -> Vector2:
	var n := arr.size()
	if n == 1 or t <= arr[0][0]:
		return arr[0][1]
	for i in range(n - 1, -1, -1):
		var a: Array = arr[i]
		if a[0] <= t:
			if i == n - 1:
				var p: Vector2 = a[1]
				var pr: Array = arr[i - 1]
				var dt: float = a[0] - pr[0]
				if dt <= 0.0:
					return p
				return p + (p - pr[1]) / dt * min(t - a[0], EXTRAP)
			var bb: Array = arr[i + 1]
			return (a[1] as Vector2).lerp(bb[1], (t - a[0]) / max(bb[0] - a[0], 0.0001))
	return arr[0][1]


func reset() -> void:
	for e in units.values():
		e.s.clear()
	heroes_i.clear()
	newest_t = -1.0
	play_t = -1.0
	_offs.clear()
	_hist.clear()
	_corr = Vector2.ZERO


## Каждый кадр у гостя: твари и чужие герои — из буфера снимков, свой герой — от стика с поправкой.
func tick(g, _delta: float) -> void:
	var now := _now()
	var dt: float = clamp(now - _last_s, 0.0, 0.25) if _last_s >= 0.0 else 0.0
	_last_s = now
	for h in g.heroes:
		for e in h.fx_net:
			if e[1] > 0.0:
				e[1] = max(e[1] - dt, 0.05)
	if newest_t < 0.0 or g.paused:
		return
	# часы буфера: время хоста = местное − наименьшая задержка за 3 с; запас = базовый + разброс доставки
	while _offs.size() > 1 and now - _offs[0][0] > 3.0:
		_offs.pop_front()
	var omin := INF
	var omax := -INF
	for o in _offs:
		omin = min(omin, o[1])
		omax = max(omax, o[1])
	var want: float = clamp(interp_delay + (omax - omin), interp_delay, 0.4)
	if want > _delay:
		_delay = min(want, _delay + dt * 0.5)
	else:
		_delay = max(want, _delay - dt * 0.05)
	var target: float = now - omin - _delay
	if play_t < 0.0 or abs(target - play_t) > 0.3:
		play_t = target
	else:
		play_t += dt
		play_t += (target - play_t) * clamp(dt * 2.0, 0.0, 1.0)
	play_t = min(play_t, newest_t + EXTRAP)
	for e in units.values():
		if not e.s.is_empty():
			e.u.pos = sample(e.s, play_t)
	# пинг: самый быстрый замер за 4 с (остальные ждали снимка хоста)
	while _rtt_s.size() > 1 and now - _rtt_s[0][0] > 4.0:
		_rtt_s.pop_front()
	if not _rtt_s.is_empty():
		var r := INF
		for x in _rtt_s:
			r = min(r, x[1])
		rtt = r
	for slot in heroes_i.keys():
		var h = g.hero_by_slot.get(slot)
		var hs: Array = heroes_i[slot]
		if h == null or hs.is_empty():
			continue
		if slot == g.local_slot and h.dead <= 0.0 and g.state == "play":
			_local(g, h, now, dt)
		else:
			h.pos = sample(hs, play_t)
			if slot == g.local_slot:
				_hist.clear()
				_corr = Vector2.ZERO


## Свой герой: шаг от стика (как его посчитает хост), затем сверка с хостом.
## Хост присылает позицию, в которой герой был, когда до хоста дошёл наш ввод, — то есть
## примерно пинг назад по нашим часам. Сравниваем с тем, где был герой у нас тогда, и разницу
## вливаем мягко. Раньше сравнивали с текущей позицией: на пинге 0,2 с бегущий герой отставал
## на ~50 единиц, и его на каждом снимке дёргало назад.
func _local(g, h, now: float, dt: float) -> void:
	var prev = g.H
	g.use_hero(h)
	if pred_mv.length() > 0.05:
		h.dir = pred_mv.normalized()
		h.pos = g.clamp_walk(h.pos + pred_mv * float(h.C.speed) * g.hero_speed_k() * dt, 16.0)
	g.use_hero(prev)
	if _srv_new:
		_srv_new = false
		if _hist.is_empty():
			h.pos = _srv_pos
			_corr = Vector2.ZERO
		else:
			var then := _hist_at(min(_srv_look, now))
			var err: Vector2 = _srv_pos - then
			if err.length() > 160.0:
				h.pos = _srv_pos
				_hist.clear()
				_corr = Vector2.ZERO
				stat_snap += 1
			elif err.length() > 6.0:
				_corr = err
				stat_corr += 1
			else:
				_corr = Vector2.ZERO
	if _corr != Vector2.ZERO:
		var c: Vector2 = _corr * clamp(dt * 4.0, 0.0, 1.0)
		if _corr.length() < 0.5:
			c = _corr
		_corr -= c
		h.pos += c
		for x in _hist:
			x[1] += c
	_hist.append([now, h.pos])
	while _hist.size() > 2 and now - _hist[0][0] > 1.5:
		_hist.pop_front()


func _hist_at(t: float) -> Vector2:
	if t <= _hist[0][0]:
		return _hist[0][1]
	for i in range(_hist.size() - 1, -1, -1):
		if _hist[i][0] <= t:
			if i == _hist.size() - 1:
				return _hist[i][1]
			var a: Array = _hist[i]
			var bb: Array = _hist[i + 1]
			return (a[1] as Vector2).lerp(bb[1], (t - a[0]) / max(bb[0] - a[0], 0.0001))
	return _hist[0][1]


var _item_ids := []
## Порядок предметов в снимке: ключи items.json (одинаковы у хоста и гостей одной сборки).
func item_ids(g) -> Array:
	if _item_ids.is_empty():
		_item_ids = g.C_items.items.keys()
	return _item_ids
