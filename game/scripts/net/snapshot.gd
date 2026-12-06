extends RefCounted
## Снимок мира: хост упаковывает game.gd в байты, гость раскладывает их в свой game.gd.
## Гость не считает бой: его game держит заглушки тварей (те же объекты Unit) и героев,
## поэтому world3d, overlay и HUD рисуют их как обычно.
##
## Вес: тварь 12 байт, герой ~60 байт, эффекты только новые. 100 тварей при 15 Гц ≈ 20 КБ/с.

const GameScript = preload("res://scripts/game.gd")
const VERSION := 4
const KINDS := ["melee", "ranged", "wave", "herald", "hound", "eagle", "clone", "shadow"]
const STATES := ["play", "win", "lose"]

var interval := 1.0 / 15.0     # как часто хост шлёт снимки (net.json → snapshot_hz)

var _zid := 0          # хост: номер для каждой зоны, чтобы гость обновлял те же словари

# --- гость ---
var zones_by_id := {}  # _zid -> словарь в g.zones (world3d узнаёт зону по самому словарю)
var units := {}        # id -> {u, from, to}
var heroes_i := {}     # slot -> {from, to}
var since := 0.0       # сколько прошло с последнего снимка
var _efx_n := 0        # хост: эффекты героев шлём каждым 4-м снимком (~4 раза в с), гость досчитывает время сам
var got_first := false


# ======================= Хост =======================

func encode(g) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.big_endian = false
	b.put_u8(VERSION)
	b.put_float(g.time)
	b.put_u8(STATES.find(g.state))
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
		b.put_u8((1 if h.stealth_t > 0.0 else 0) | (2 if h.buff_t > 0.0 else 0))
		b.put_u8(int(round(h.dark)))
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
	var extra := [nfx, ntx, zs, g.end_reason, efx]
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
	g.time = b.get_float()
	g.state = STATES[clamp(b.get_u8(), 0, 2)]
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
		var hi: Dictionary = heroes_i.get(slot, {})
		if hi.is_empty() or pos.distance_to(h.pos) > 200.0:
			h.pos = pos
			heroes_i[slot] = {"from": pos, "to": pos}
		else:
			heroes_i[slot] = {"from": h.pos, "to": pos}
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
			e = {"u": u, "from": pos, "to": pos}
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
		e.from = u.pos
		e.to = pos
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
			if extra.size() >= 5 and typeof(extra[4]) == TYPE_DICTIONARY:
				for slot in extra[4]:
					var eh = g.hero_by_slot.get(int(slot))
					if eh:
						eh.fx_net = extra[4][slot]
	since = 0.0
	got_first = true


## Каждый кадр у гостя: плавно ведём тварей и героев к последним координатам.
## Свой герой двигается сразу от стика (без задержки сети) и мягко подтягивается к хосту.
func tick(g, delta: float) -> void:
	g.read_local_input()
	for h in g.heroes:
		for e in h.fx_net:
			if e[1] > 0.0:
				e[1] = max(e[1] - delta, 0.05)
	since += delta
	var k: float = clamp(since / interval, 0.0, 1.0)
	for e in units.values():
		e.u.pos = e.from.lerp(e.to, k)
	for slot in heroes_i.keys():
		var h = g.hero_by_slot.get(slot)
		if h == null:
			continue
		var hi: Dictionary = heroes_i[slot]
		if slot == g.local_slot and h.dead <= 0.0 and g.state == "play":
			var prev = g.H
			g.use_hero(h)
			if h.mv.length() > 0.05:
				h.dir = h.mv.normalized()
				h.pos = g.clamp_walk(h.pos + h.mv * float(h.C.speed) * delta, 16.0)
			# поправка к позиции хоста: мягко, большие расхождения сразу
			var err: Vector2 = hi.to - h.pos
			if err.length() > 160.0:
				h.pos = hi.to
			elif h.mv.length() <= 0.05 or err.length() > 40.0:
				h.pos += err * clamp(delta * 6.0, 0.0, 1.0)
			g.use_hero(prev)
		else:
			h.pos = hi.from.lerp(hi.to, k)


var _item_ids := []
## Порядок предметов в снимке: ключи items.json (одинаковы у хоста и гостей одной сборки).
func item_ids(g) -> Array:
	if _item_ids.is_empty():
		_item_ids = g.C_items.items.keys()
	return _item_ids
