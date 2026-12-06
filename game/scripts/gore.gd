extends Node3D
## Кровь и куски: брызги при ударах, лужи под телами, разлетающиеся куски при смерти.
## Всё в трёх MultiMesh, то есть три вызова отрисовки на весь бой, без частиц, света и новых узлов
## в кадре. Брызги и куски считаются тут же, в GDScript, их число ограничено (MAX_*), лужи —
## кольцевой буфер: новая затирает самую старую. Куски падают только на землю (остров, мост,
## гнездо); вылетевшие за край улетают в Мглу.
## Settings.gore = false (флаг -- --no-gore) выключает всё, тела уходят быстро, как раньше.

const MAX_DROPS := 260
const MAX_STAINS := 110
const MAX_GIBS := 110
const GRAVITY := 16.0

## Кровь героев красная, у тварей Мглы тёмно-фиолетовая.
const RED := Color(0.48, 0.015, 0.025)
const VIOLET := Color(0.38, 0.02, 0.26)
const BONE_COL := Color(0.62, 0.58, 0.66)

var drops: MultiMesh
var stains: MultiMesh
var gibs: MultiMesh
var cam: Camera3D
var ground: Callable    # (Vector3) -> bool: есть ли под точкой земля (задаёт world3d)

# брызги: позиция, скорость, жизнь, цвет, размер
var d_pos := PackedVector3Array()
var d_vel := PackedVector3Array()
var d_life := PackedFloat32Array()
var d_size := PackedFloat32Array()
var d_col: Array[Color] = []
var d_alive := 0       # сколько первых слотов занято (живые лежат подряд)

# лужи: время жизни и цвет для затухания
var s_t := PackedFloat32Array()
var s_max := PackedFloat32Array()
var s_col: Array[Color] = []
var s_next := 0
var s_y := 0           # крошечный сдвиг по высоте, чтобы новые лужи не мерцали поверх старых

# куски: позиция, скорость, поворот, вращение, размер, жизнь, цвет, лежит ли, капли следом
var g_pos := PackedVector3Array()
var g_vel := PackedVector3Array()
var g_basis: Array[Basis] = []
var g_spin := PackedVector3Array()
var g_size := PackedVector3Array()
var g_life := PackedFloat32Array()
var g_col: Array[Color] = []
var g_blood: Array[Color] = []
var g_rest := PackedByteArray()
var g_trail := PackedFloat32Array()
var g_alive := 0


func _ready() -> void:
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	drops = make_mm(qm, MAX_DROPS, unshaded_mat(drop_tex(), true), AABB(Vector3(-200, -20, -200), Vector3(400, 60, 400)))
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	var sm := unshaded_mat(splat_tex(), false)
	sm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	stains = make_mm(pm, MAX_STAINS, sm, AABB(Vector3(-200, -5, -200), Vector3(400, 10, 400)))
	# Куски: низкополигональные комки со светом сцены, в сумерках темнеют вместе со всем
	var gm := StandardMaterial3D.new()
	gm.vertex_color_use_as_albedo = true
	gm.roughness = 0.35
	var chunk := SphereMesh.new()
	chunk.radius = 0.5
	chunk.height = 1.0
	chunk.radial_segments = 5
	chunk.rings = 2
	gibs = make_mm(chunk, MAX_GIBS, gm, AABB(Vector3(-200, -60, -200), Vector3(400, 120, 400)))

	s_t.resize(MAX_STAINS)
	s_max.resize(MAX_STAINS)
	s_col.resize(MAX_STAINS)
	var zero := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -50, 0))
	for i in MAX_STAINS:
		s_t[i] = 0.0
		s_max[i] = 1.0
		s_col[i] = Color(0, 0, 0, 0)
		stains.set_instance_transform(i, zero)
		stains.set_instance_color(i, Color(0, 0, 0, 0))
	d_pos.resize(MAX_DROPS)
	d_vel.resize(MAX_DROPS)
	d_life.resize(MAX_DROPS)
	d_size.resize(MAX_DROPS)
	d_col.resize(MAX_DROPS)
	drops.visible_instance_count = 0
	g_pos.resize(MAX_GIBS)
	g_vel.resize(MAX_GIBS)
	g_basis.resize(MAX_GIBS)
	g_spin.resize(MAX_GIBS)
	g_size.resize(MAX_GIBS)
	g_life.resize(MAX_GIBS)
	g_col.resize(MAX_GIBS)
	g_blood.resize(MAX_GIBS)
	g_rest.resize(MAX_GIBS)
	g_trail.resize(MAX_GIBS)
	gibs.visible_instance_count = 0


func make_mm(mesh: Mesh, count: int, mat: Material, aabb: AABB) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = aabb
	add_child(mi)
	return mm


func unshaded_mat(tex: Texture2D, two_sided: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex
	if two_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func on_ground(p: Vector3) -> bool:
	return ground.is_null() or bool(ground.call(p))


## Удар: брызги из точки p (центр тела), разлёт в сторону dir (от бьющего), сила 0..1.
func hit(p: Vector3, dir: Vector3, col: Color, power := 0.5, stain := true) -> void:
	if not Settings.gore:
		return
	var n := 6 + int(power * 10.0)
	for i in n:
		var v := dir * randf_range(1.8, 4.5) + Vector3(randf_range(-1.8, 1.8), randf_range(1.8, 4.8), randf_range(-1.8, 1.8))
		add_drop(p + Vector3(randf_range(-0.15, 0.15), randf_range(-0.1, 0.2), randf_range(-0.15, 0.15)), v, col, randf_range(0.1, 0.22))
	if stain:
		var sp := Vector3(p.x, 0, p.z) + dir * randf_range(0.4, 1.1)
		if on_ground(sp):
			add_stain(sp, randf_range(0.6, 1.0) * (0.9 + power * 0.7), col, 12.0)
	# сильный удар вырывает кусок
	if power > 0.6 and randf() < 0.35:
		add_gib(p, dir * randf_range(1.5, 3.0) + Vector3(0, randf_range(2.5, 4.0), 0), col.darkened(0.1), col, randf_range(0.12, 0.2))


## Смерть: фонтан брызг, лужа и куски. У тварей Мглы — осколки костей вперемешку с тёмной плотью.
func death(p: Vector3, col: Color, big := false, bones := true) -> void:
	if not Settings.gore:
		return
	var n := 26 if big else 16
	for i in n:
		var a := randf() * TAU
		var v := Vector3(cos(a), 0, sin(a)) * randf_range(1.2, 4.0) + Vector3(0, randf_range(2.5, 6.5), 0)
		add_drop(p + Vector3(0, randf_range(0.3, 1.0), 0), v, col, randf_range(0.12, 0.26))
	if on_ground(p):
		add_stain(Vector3(p.x, 0, p.z), randf_range(1.7, 2.3) * (1.4 if big else 1.0), col.darkened(0.3), 16.0)
	for i in (4 if big else 2):
		var a2 := randf() * TAU
		var sp := Vector3(p.x, 0, p.z) + Vector3(cos(a2), 0, sin(a2)) * randf_range(1.0, 1.9)
		if on_ground(sp):
			add_stain(sp, randf_range(0.4, 0.8), col, 12.0)
	for i in (9 if big else 6):
		var a3 := randf() * TAU
		var v3 := Vector3(cos(a3), 0, sin(a3)) * randf_range(1.0, 3.4) + Vector3(0, randf_range(3.0, 6.0), 0)
		var c: Color = BONE_COL.lerp(col, randf_range(0.0, 0.35)) if bones and i % 2 == 0 else col.darkened(randf_range(0.0, 0.3))
		add_gib(p + Vector3(randf_range(-0.2, 0.2), randf_range(0.4, 1.0), randf_range(-0.2, 0.2)), v3, c, col, randf_range(0.2, 0.38) * (1.25 if big else 1.0))


func add_drop(p: Vector3, v: Vector3, col: Color, sz: float) -> void:
	var i := d_alive
	if i >= MAX_DROPS:
		i = randi() % MAX_DROPS   # всё занято: перезаписываем случайную каплю
	else:
		d_alive += 1
	d_pos[i] = p
	d_vel[i] = v
	d_life[i] = randf_range(0.6, 1.0)
	d_size[i] = sz
	d_col[i] = col.lightened(randf_range(0.0, 0.15))


func add_gib(p: Vector3, v: Vector3, col: Color, blood: Color, sz: float) -> void:
	var i := g_alive
	if i >= MAX_GIBS:
		i = randi() % MAX_GIBS
	else:
		g_alive += 1
	g_pos[i] = p
	g_vel[i] = v
	g_basis[i] = Basis(Vector3(randf() + 0.1, randf(), randf()).normalized(), randf() * TAU)
	g_spin[i] = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1) + 0.01).normalized() * randf_range(6.0, 14.0)
	g_size[i] = Vector3(sz * randf_range(0.8, 1.6), sz * randf_range(0.5, 0.9), sz * randf_range(0.8, 1.3))
	g_life[i] = randf_range(9.0, 13.0)
	g_col[i] = col
	g_blood[i] = blood
	g_rest[i] = 0
	g_trail[i] = 0.0


func add_stain(p: Vector3, size: float, col: Color, life: float) -> void:
	var i := s_next
	s_next = (s_next + 1) % MAX_STAINS
	s_y = (s_y + 1) % 40
	var b := Basis(Vector3.UP, randf() * TAU).scaled(Vector3(size * randf_range(0.85, 1.15), 1, size * randf_range(0.85, 1.15)))
	stains.set_instance_transform(i, Transform3D(b, p + Vector3(0, 0.025 + s_y * 0.0008, 0)))
	s_t[i] = life
	s_max[i] = life
	s_col[i] = Color(col, 0.94)
	stains.set_instance_color(i, s_col[i])


## Убрать всё сразу (кровь выключили).
func clear() -> void:
	d_alive = 0
	g_alive = 0
	drops.visible_instance_count = 0
	gibs.visible_instance_count = 0
	for i in MAX_STAINS:
		if s_t[i] > 0.0:
			s_t[i] = 0.0
			stains.set_instance_color(i, Color(0, 0, 0, 0))


func _process(delta: float) -> void:
	Prof.begin("gore")
	_process_p(delta)
	Prof.end("gore")


func _process_p(delta: float) -> void:
	if not Settings.gore:
		if d_alive > 0 or g_alive > 0 or s_t[(s_next + MAX_STAINS - 1) % MAX_STAINS] > 0.0:
			clear()
		return
	update_drops(delta)
	update_gibs(delta)
	# лужи: последние 3 секунды выцветают
	for k in MAX_STAINS:
		if s_t[k] <= 0.0:
			continue
		s_t[k] -= delta
		if s_t[k] < 3.0:
			stains.set_instance_color(k, Color(s_col[k], 0.94 * clampf(s_t[k] / 3.0, 0.0, 1.0)))


## Брызги: летят по дуге, на земле гаснут (часть оставляет капельку-пятнышко), за краем падают в Мглу.
func update_drops(delta: float) -> void:
	var cb := cam.global_transform.basis if cam else Basis.IDENTITY
	var i := 0
	while i < d_alive:
		d_life[i] -= delta
		var v := d_vel[i]
		v.y -= GRAVITY * delta
		var p := d_pos[i] + v * delta
		if p.y <= 0.03 and v.y < 0.0 and p.y > -0.5 and on_ground(p):
			if randf() < 0.18:
				add_stain(Vector3(p.x, 0, p.z), randf_range(0.2, 0.4), d_col[i], 8.0)
			d_life[i] = 0.0
		if d_life[i] <= 0.0:
			# на место умершей ставим последнюю живую
			d_alive -= 1
			d_pos[i] = d_pos[d_alive]
			d_vel[i] = d_vel[d_alive]
			d_life[i] = d_life[d_alive]
			d_size[i] = d_size[d_alive]
			d_col[i] = d_col[d_alive]
			continue
		d_pos[i] = p
		d_vel[i] = v
		var s: float = d_size[i]
		drops.set_instance_transform(i, Transform3D(cb.scaled(Vector3(s, s * 1.4, s)), p))
		drops.set_instance_color(i, Color(d_col[i], clampf(d_life[i] * 4.0, 0.0, 1.0)))
		i += 1
	drops.visible_instance_count = d_alive


## Куски: летят кувырком, пару раз подпрыгивают и лежат; в конце уходят под землю.
func update_gibs(delta: float) -> void:
	var i := 0
	while i < g_alive:
		g_life[i] -= delta
		if g_life[i] <= 0.0 or g_pos[i].y < -12.0:
			g_alive -= 1
			g_pos[i] = g_pos[g_alive]
			g_vel[i] = g_vel[g_alive]
			g_basis[i] = g_basis[g_alive]
			g_spin[i] = g_spin[g_alive]
			g_size[i] = g_size[g_alive]
			g_life[i] = g_life[g_alive]
			g_col[i] = g_col[g_alive]
			g_blood[i] = g_blood[g_alive]
			g_rest[i] = g_rest[g_alive]
			g_trail[i] = g_trail[g_alive]
			continue
		var p := g_pos[i]
		var sz := g_size[i]
		if g_rest[i] == 0:
			var v := g_vel[i]
			v.y -= GRAVITY * delta
			p += v * delta
			var floor_y := sz.y * 0.5
			if p.y <= floor_y and v.y < 0.0 and p.y > -0.6 and on_ground(p):
				p.y = floor_y
				if absf(v.y) < 2.2:
					g_rest[i] = 1
					g_basis[i] = Basis(Vector3.UP, randf() * TAU)   # лёг плашмя
					if randf() < 0.5:
						add_stain(Vector3(p.x, 0, p.z), randf_range(0.25, 0.5), g_blood[i].darkened(0.2), 9.0)
				else:
					v = Vector3(v.x * 0.45, -v.y * 0.32, v.z * 0.45)
					g_spin[i] *= 0.5
			if g_rest[i] == 0:
				var sp := g_spin[i]
				if sp.length_squared() > 0.0001:
					g_basis[i] = Basis(sp.normalized(), sp.length() * delta) * g_basis[i]
				# в полёте за куском тянется кровь
				g_trail[i] -= delta
				if g_trail[i] <= 0.0 and d_alive < MAX_DROPS - 20:
					g_trail[i] = 0.07
					add_drop(p, v * 0.2, g_blood[i], 0.09)
			g_vel[i] = v
		elif g_life[i] < 1.0:
			p.y -= delta * 0.4   # последнюю секунду уходит под землю
		g_pos[i] = p
		gibs.set_instance_transform(i, Transform3D(g_basis[i].orthonormalized().scaled(sz), p))
		gibs.set_instance_color(i, g_col[i])
		i += 1
	gibs.visible_instance_count = g_alive


# ======================= Текстуры =======================
# Рисуем в коде, чтобы не тянуть файлы: мягкая капля и рваное пятно.

static var _drop: Texture2D
static func drop_tex() -> Texture2D:
	if _drop:
		return _drop
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var d := Vector2(x - 15.5, (y - 15.5) * 0.85).length() / 15.5
			img.set_pixel(x, y, Color(1, 1, 1, clampf((1.0 - d) * 2.5, 0.0, 1.0)))
	img.generate_mipmaps()
	_drop = ImageTexture.create_from_image(img)
	return _drop


static var _splat: Texture2D
static func splat_tex() -> Texture2D:
	if _splat:
		return _splat
	const N := 128
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# Пятно = несколько кругов разного размера: центральная лужа и брызги вокруг
	var blobs := [[Vector2(64, 64), 34.0]]
	for i in 7:
		var a := rng.randf() * TAU
		var r := rng.randf_range(14, 36)
		blobs.append([Vector2(64, 64) + Vector2(cos(a), sin(a)) * r, rng.randf_range(8, 18)])
	for i in 14:
		var a := rng.randf() * TAU
		var r := rng.randf_range(38, 58)
		blobs.append([Vector2(64, 64) + Vector2(cos(a), sin(a)) * r, rng.randf_range(2, 5)])
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.08
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for y in N:
		for x in N:
			var p := Vector2(x, y)
			var v := 0.0
			for b in blobs:
				v = maxf(v, 1.0 - p.distance_to(b[0]) / float(b[1]))
			v += noise.get_noise_2d(x, y) * 0.25
			var a := clampf(v * 6.0, 0.0, 1.0)
			# к краю чуть темнее и плотнее, в середине «влажный» блик светлее
			var shade := 0.82 + 0.18 * clampf(1.0 - v * 1.6, 0.0, 1.0)
			img.set_pixel(x, y, Color(shade, shade, shade, a))
	img.generate_mipmaps()
	_splat = ImageTexture.create_from_image(img)
	return _splat
