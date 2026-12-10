extends RefCounted
## «Спуск в Бездну»: генератор лабиринта этажа и геометрия (чистые функции, без узлов и без game.gd).
##
## Этаж — сетка блоков BLOCK×BLOCK пикселей: 0 стена, 1 пол. Лабиринт строится из клеток n×n (блок 2n+1):
## дерево «рекурсивного поиска» — единственный путь между любыми двумя клетками, всё, что не на нём, ложные ветки.
## Поверх ставятся комнаты (3×3 блока, могут дать петли), стартовая комната, комната ключа 5×5 (в стороне от
## главного пути) и лестница вниз в самой дальней клетке. Одинаковый seed даёт одинаковый этаж: гости строят
## этаж у себя по seed из снимка, а не получают его по сети.
##
## Данные этажа (словарь data):
##   floor, seed, w (блоков в ряду), origin (Vector2, левый верх), grid (PackedByteArray w*w), arena (bool)
##   start (Vector2, центр стартовой комнаты), stairs (Vector2), key_room (Rect2i блоков или пусто)
##   rooms: [{rect: Rect2i, kind: "start"|"key"|"stairs"|"empty", center: Vector2}]
##   main_path: [Vector2] верный путь от старта к лестнице (центры блоков)
##   dead_ends: [Vector2] тупики; corridor: [Vector2] блоки пола вне комнат; trap_spots: [Vector2] места для ловушек
##   fire: Vector2 (костёр у старта), shop: Vector2 (лавка у старта)

const BLOCK := 170.0                       # размер блока, пикселей: коридор шириной 170
const CENTER := Vector2(9000.0, 22000.0)   # центр этажа в мире (подземелье лежит на (9000, 9000))
const FLOORS := 5
const ARENA_W := 25                        # этаж 5: открытая арена, блоков по стороне
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## Клеток лабиринта по стороне на этаже (каждый больше предыдущего). 0 — арена.
static func cells_for(floor: int) -> int:
	return [7, 9, 11, 13, 0][clampi(floor, 1, FLOORS) - 1]


static func generate(floor: int, seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 31 + floor
	var n := cells_for(floor)
	if n == 0:
		return _arena(floor, seed)
	var w := 2 * n + 1
	var grid := PackedByteArray()
	grid.resize(w * w)
	# 1. дерево лабиринта (итеративный DFS); depth — расстояние по дереву от старта
	var start_cell := Vector2i(0, n / 2)
	var depth := {}
	var parent := {}
	var stack: Array = [start_cell]
	depth[start_cell] = 0
	grid[(2 * start_cell.y + 1) * w + 2 * start_cell.x + 1] = 1
	while not stack.is_empty():
		var c: Vector2i = stack.back()
		var opts: Array = []
		for d in DIRS:
			var nc: Vector2i = c + d
			if nc.x >= 0 and nc.y >= 0 and nc.x < n and nc.y < n and not depth.has(nc):
				opts.append(nc)
		if opts.is_empty():
			stack.pop_back()
			continue
		var nxt: Vector2i = opts[rng.randi() % opts.size()]
		depth[nxt] = int(depth[c]) + 1
		parent[nxt] = c
		grid[(2 * nxt.y + 1) * w + 2 * nxt.x + 1] = 1
		grid[(c.y + nxt.y + 1) * w + c.x + nxt.x + 1] = 1   # проход между клетками
		stack.append(nxt)
	# 2. лестница: самая дальняя по дереву клетка; верный путь = цепочка родителей
	var stairs_cell := start_cell
	for c in depth:
		if int(depth[c]) > int(depth[stairs_cell]):
			stairs_cell = c
	var path_cells: Array = []
	var pc: Vector2i = stairs_cell
	while true:
		path_cells.append(pc)
		if pc == start_cell:
			break
		pc = parent[pc]
	path_cells.reverse()
	var on_path := {}
	for c in path_cells:
		on_path[c] = true
	# 3. стартовая комната у левого края (3×3, не задевает рамку)
	var rooms: Array = []
	var sr := Rect2i(1, 2 * start_cell.y, 3, 3)
	_carve(grid, w, sr)
	rooms.append({"rect": sr, "kind": "start"})
	# 4. обычные комнаты 3×3 в клетках внутри (рамка остаётся стеной), не на старте и не на лестнице
	var inner: Array = []
	for c in depth:
		if c.x >= 1 and c.y >= 1 and c.x <= n - 2 and c.y <= n - 2 and c != stairs_cell and c.x > 1:
			inner.append(c)
	_shuffle(inner, rng)
	var taken: Array = [start_cell, stairs_cell]
	for c in inner:
		if rooms.size() >= n / 2 + 2:   # стартовая + до n-1 комнат: лабиринт остаётся лабиринтом, а не залом
			break
		var far := true
		for t in taken:
			if maxi(absi(c.x - t.x), absi(c.y - t.y)) < 3:
				far = false
		if not far:
			continue
		taken.append(c)
		var r := Rect2i(2 * c.x, 2 * c.y, 3, 3)
		_carve(grid, w, r)
		rooms.append({"rect": r, "kind": "empty"})
	# 5. комната ключа 5×5: клетка с наибольшим min(расстояние до старта, до лестницы), лучше вне главного пути
	var ds := _bfs(grid, w, _block_of_cell(start_cell, w))
	var dt := _bfs(grid, w, _block_of_cell(stairs_cell, w))
	var best_c := Vector2i(-1, -1)
	var best_v := -1.0
	for c in depth:
		if c.x < 2 or c.y < 1 or c.x > n - 3 or c.y > n - 3 or c == stairs_cell:
			continue
		var b := _block_of_cell(c, w)
		var v: float = minf(float(ds[b]), float(dt[b])) + (6.0 if not on_path.has(c) else 0.0) + rng.randf() * 3.0
		if v > best_v:
			best_v = v
			best_c = c
	if best_c.x < 0:
		best_c = Vector2i(n / 2, n / 2)
	var kr := Rect2i(2 * best_c.x - 1, 2 * best_c.y - 1, 5, 5)
	_carve(grid, w, kr)
	rooms.append({"rect": kr, "kind": "key"})
	# 6. лестница получает свою нишу-комнату, если клетка не у рамки
	var st_block := _block_of_cell(stairs_cell, w)
	var stx: int = st_block % w
	var sty: int = st_block / w
	var stairs_rect := Rect2i(stx - 1, sty - 1, 3, 3)
	if stairs_rect.position.x >= 1 and stairs_rect.position.y >= 1 and stairs_rect.end.x <= w - 1 and stairs_rect.end.y <= w - 1:
		_carve(grid, w, stairs_rect)
		rooms.append({"rect": stairs_rect, "kind": "stairs"})
	var data := {"floor": floor, "seed": seed, "w": w, "grid": grid, "arena": false}
	data["origin"] = CENTER - Vector2(w, w) * BLOCK * 0.5
	for r in rooms:
		r["center"] = rect_center(data, r.rect)
	data["rooms"] = rooms
	data["start"] = rect_center(data, sr)
	data["stairs"] = block_center(data, stx, sty)
	data["key_room"] = kr
	data["fire"] = block_center(data, sr.position.x, sr.position.y)
	data["shop"] = block_center(data, sr.position.x, sr.position.y + 2)
	var mp: Array = []
	for c in path_cells:
		var b := _block_of_cell(c, w)
		mp.append(block_center(data, b % w, b / w))
	data["main_path"] = mp
	# 7. тупики, коридоры, места для ловушек
	var dead: Array = []
	var corr: Array = []
	var traps: Array = []
	var in_room := {}
	for r in rooms:
		for y in range(r.rect.position.y, r.rect.end.y):
			for x in range(r.rect.position.x, r.rect.end.x):
				in_room[y * w + x] = true
	var near_start := {}
	for y in w:
		for x in w:
			if grid[y * w + x] == 0:
				continue
			var p := block_center(data, x, y)
			if in_room.has(y * w + x):
				continue
			corr.append(p)
			var open := 0
			for d in DIRS:
				if grid[(y + d.y) * w + x + d.x] != 0:
					open += 1
			if open == 1:
				dead.append(p)
			if p.distance_to(data.start) > BLOCK * 5.0 and p.distance_to(data.stairs) > BLOCK * 3.0 and rng.randf() < 0.18:
				traps.append(p)
	data["dead_ends"] = dead
	data["corridor"] = corr
	data["trap_spots"] = traps
	return data


## Этаж-арена (этаж 5): пустой зал с рамкой, старт слева. Расстановку (босс, колонны, жаровни) делает модуль арены.
static func _arena(floor: int, seed: int) -> Dictionary:
	var w := ARENA_W
	var grid := PackedByteArray()
	grid.resize(w * w)
	_carve(grid, w, Rect2i(1, 1, w - 2, w - 2))
	var data := {"floor": floor, "seed": seed, "w": w, "grid": grid, "arena": true}
	data["origin"] = CENTER - Vector2(w, w) * BLOCK * 0.5
	var sr := Rect2i(1, w / 2 - 1, 3, 3)
	data["start"] = block_center(data, 2, w / 2)
	data["fire"] = block_center(data, 2, w / 2 - 1)
	data["shop"] = block_center(data, 2, w / 2 + 2)
	data["stairs"] = Vector2.ZERO
	data["rooms"] = [{"rect": sr, "kind": "start", "center": data.start}, {"rect": Rect2i(1, 1, w - 2, w - 2), "kind": "arena", "center": block_center(data, w / 2, w / 2)}]
	data["key_room"] = Rect2i()
	data["main_path"] = []
	data["dead_ends"] = []
	data["corridor"] = []
	data["trap_spots"] = []
	return data


static func _carve(grid: PackedByteArray, w: int, r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			grid[y * w + x] = 1


static func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


static func _block_of_cell(c: Vector2i, w: int) -> int:
	return (2 * c.y + 1) * w + 2 * c.x + 1


## Расстояния по блокам пола от блока src (-1 — недостижим), 4 соседа.
static func _bfs(grid: PackedByteArray, w: int, src: int) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(w * w)
	dist.fill(-1)
	var q := PackedInt32Array([src])
	dist[src] = 0
	var qi := 0
	while qi < q.size():
		var cur: int = q[qi]
		qi += 1
		var cx: int = cur % w
		var cy: int = cur / w
		for d in DIRS:
			var nx: int = cx + d.x
			var ny: int = cy + d.y
			if nx < 0 or ny < 0 or nx >= w or ny >= w:
				continue
			var ni: int = ny * w + nx
			if grid[ni] != 0 and dist[ni] < 0:
				dist[ni] = dist[cur] + 1
				q.append(ni)
	return dist


# ---------------- геометрия ----------------

static func block_center(data: Dictionary, bx: int, by: int) -> Vector2:
	return data.origin + Vector2(bx + 0.5, by + 0.5) * BLOCK


static func rect_center(data: Dictionary, r: Rect2i) -> Vector2:
	return data.origin + (Vector2(r.position) + Vector2(r.size) * 0.5) * BLOCK


static func block_of(data: Dictionary, p: Vector2) -> Vector2i:
	var q: Vector2 = (p - data.origin) / BLOCK
	return Vector2i(floori(q.x), floori(q.y))


static func is_wall(data: Dictionary, bx: int, by: int) -> bool:
	var w: int = data.w
	if bx < 0 or by < 0 or bx >= w or by >= w:
		return true
	return data.grid[by * w + bx] == 0


static func world_rect(data: Dictionary, r: Rect2i) -> Rect2:
	return Rect2(data.origin + Vector2(r.position) * BLOCK, Vector2(r.size) * BLOCK)


## Вытолкнуть круг радиуса r из стен (скольжение вдоль стены без залипания).
static func push_out(data: Dictionary, p: Vector2, r: float) -> Vector2:
	for _it in 2:
		var b := block_of(data, p)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var bx := b.x + dx
				var by := b.y + dy
				if not is_wall(data, bx, by):
					continue
				var lo: Vector2 = data.origin + Vector2(bx, by) * BLOCK
				var hi: Vector2 = lo + Vector2(BLOCK, BLOCK)
				var q := Vector2(clampf(p.x, lo.x, hi.x), clampf(p.y, lo.y, hi.y))
				var v := p - q
				var dd := v.length()
				if dd >= r:
					continue
				if dd > 0.001:
					p = q + v / dd * r
				else:   # центр внутри стены: выходим по ближайшей грани
					var ex := minf(p.x - lo.x, hi.x - p.x)
					var ey := minf(p.y - lo.y, hi.y - p.y)
					if ex < ey:
						p.x = (lo.x - r) if p.x - lo.x < hi.x - p.x else (hi.x + r)
					else:
						p.y = (lo.y - r) if p.y - lo.y < hi.y - p.y else (hi.y + r)
	return p


## Прямая видимость кругом радиуса r между a и b (по пути нет стен).
static func has_los(data: Dictionary, a: Vector2, b: Vector2, r: float) -> bool:
	var dist := a.distance_to(b)
	var steps := maxi(1, ceili(dist / (BLOCK * 0.4)))
	var side := (b - a).orthogonal().normalized() * r * 0.8
	for i in steps + 1:
		var p := a.lerp(b, float(i) / steps)
		for o in [Vector2.ZERO, side, -side]:
			var bb := block_of(data, p + o)
			if is_wall(data, bb.x, bb.y):
				return false
	return true


## Поле расстояний до блока target (для обхода стен тварями), кэшируется вызывающим.
static func field_to(data: Dictionary, target: Vector2i) -> PackedInt32Array:
	return _bfs(data.grid, data.w, target.y * data.w + target.x)


## Следующая точка пути из p по полю расстояний (центр соседнего блока с меньшим расстоянием).
static func step_toward(data: Dictionary, field: PackedInt32Array, p: Vector2) -> Vector2:
	var b := block_of(data, p)
	var w: int = data.w
	if b.x < 0 or b.y < 0 or b.x >= w or b.y >= w:
		return p
	var cur: int = field[b.y * w + b.x]
	var best := Vector2i(-1, -1)
	var bd := cur if cur >= 0 else 1 << 30
	for d in DIRS:
		var nx: int = b.x + d.x
		var ny: int = b.y + d.y
		if nx < 0 or ny < 0 or nx >= w or ny >= w:
			continue
		var v: int = field[ny * w + nx]
		if v >= 0 and v < bd:
			bd = v
			best = Vector2i(nx, ny)
	if best.x < 0:
		return p
	return block_center(data, best.x, best.y)


## n позиций нужного вида ("dead_end", "corridor", "room", "any") без повторов; точки в комнатах — внутри комнаты.
## Комнаты "start" и "stairs" не берутся, пока не попросили kind "start_room"/"stairs_room".
static func pick_cells(data: Dictionary, n: int, kind: String, rng: RandomNumberGenerator) -> Array:
	var pool: Array = []
	match kind:
		"dead_end":
			pool = data.dead_ends.duplicate()
		"corridor":
			pool = data.corridor.duplicate()
		"room", "empty_room":
			for r in data.rooms:
				if r.kind == "empty" or (kind == "room" and r.kind == "key"):
					pool.append(r.center)
		"any":
			pool = data.corridor.duplicate()
			for r in data.rooms:
				if r.kind != "start":
					pool.append(r.center)
	_shuffle(pool, rng)
	return pool.slice(0, n)
