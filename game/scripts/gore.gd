extends Node3D
## Кровь: брызги при ударах и лужи под телами. Всё в двух MultiMesh, то есть два вызова отрисовки
## на весь бой, без частиц, света и новых узлов в кадре. Брызги считаются тут же, в GDScript,
## их немного (не больше MAX_DROPS), лужи — кольцевой буфер: новая затирает самую старую.
## Выключается в меню (Settings.gore): тогда ни брызг, ни луж, тела исчезают быстро, как раньше.

const MAX_DROPS := 160
const MAX_STAINS := 64
const GRAVITY := 16.0

## Кровь героев красная, у тварей Мглы тёмно-фиолетовая.
const RED := Color(0.5, 0.02, 0.03)
const VIOLET := Color(0.3, 0.05, 0.36)

var drops: MultiMesh
var stains: MultiMesh
var cam: Camera3D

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


func _ready() -> void:
	drops = MultiMesh.new()
	drops.transform_format = MultiMesh.TRANSFORM_3D
	drops.use_colors = true
	drops.instance_count = MAX_DROPS
	drops.visible_instance_count = 0
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	drops.mesh = qm
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.vertex_color_use_as_albedo = true
	dm.albedo_texture = drop_tex()
	dm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var dmi := MultiMeshInstance3D.new()
	dmi.multimesh = drops
	dmi.material_override = dm
	dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dmi.custom_aabb = AABB(Vector3(-200, -20, -200), Vector3(400, 60, 400))
	add_child(dmi)

	stains = MultiMesh.new()
	stains.transform_format = MultiMesh.TRANSFORM_3D
	stains.use_colors = true
	stains.instance_count = MAX_STAINS
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	stains.mesh = pm
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.vertex_color_use_as_albedo = true
	sm.albedo_texture = splat_tex()
	sm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var smi := MultiMeshInstance3D.new()
	smi.multimesh = stains
	smi.material_override = sm
	smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smi.custom_aabb = AABB(Vector3(-200, -5, -200), Vector3(400, 10, 400))
	add_child(smi)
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


## Удар: брызги из точки p (центр тела), разлёт в сторону dir (от бьющего), сила 0..1.
func hit(p: Vector3, dir: Vector3, col: Color, power := 0.5, stain := true) -> void:
	if not Settings.gore:
		return
	var n := 3 + int(power * 6.0)
	for i in n:
		var v := dir * randf_range(1.5, 3.5) + Vector3(randf_range(-1.6, 1.6), randf_range(2.0, 4.5), randf_range(-1.6, 1.6))
		add_drop(p + Vector3(randf_range(-0.15, 0.15), randf_range(-0.1, 0.2), randf_range(-0.15, 0.15)), v, col, randf_range(0.09, 0.18))
	if stain and randf() < 0.35 + power * 0.4:
		add_stain(Vector3(p.x, 0, p.z) + dir * randf_range(0.3, 0.8), randf_range(0.5, 0.9) * (0.8 + power * 0.5), col, 7.0)


## Смерть: фонтан брызг и лужа под телом.
func death(p: Vector3, col: Color, big := false) -> void:
	if not Settings.gore:
		return
	var n := 14 if big else 9
	for i in n:
		var a := randf() * TAU
		var v := Vector3(cos(a), 0, sin(a)) * randf_range(1.0, 3.2) + Vector3(0, randf_range(2.5, 5.5), 0)
		add_drop(p + Vector3(0, randf_range(0.3, 0.9), 0), v, col, randf_range(0.11, 0.22))
	add_stain(Vector3(p.x, 0, p.z), randf_range(1.5, 2.0) * (1.35 if big else 1.0), col.darkened(0.25), 11.0)


func add_drop(p: Vector3, v: Vector3, col: Color, sz: float) -> void:
	var i := d_alive
	if i >= MAX_DROPS:
		i = randi() % MAX_DROPS   # всё занято: перезаписываем случайную каплю
	else:
		d_alive += 1
	d_pos[i] = p
	d_vel[i] = v
	d_life[i] = randf_range(0.55, 0.9)
	d_size[i] = sz
	d_col[i] = col.lightened(randf_range(0.0, 0.15))


func add_stain(p: Vector3, size: float, col: Color, life: float) -> void:
	var i := s_next
	s_next = (s_next + 1) % MAX_STAINS
	s_y = (s_y + 1) % 32
	var b := Basis(Vector3.UP, randf() * TAU).scaled(Vector3(size * randf_range(0.85, 1.15), 1, size * randf_range(0.85, 1.15)))
	stains.set_instance_transform(i, Transform3D(b, p + Vector3(0, 0.025 + s_y * 0.0008, 0)))
	s_t[i] = life
	s_max[i] = life
	s_col[i] = Color(col, 0.92)
	stains.set_instance_color(i, s_col[i])


## Убрать всё сразу (выключили кровь в меню).
func clear() -> void:
	d_alive = 0
	drops.visible_instance_count = 0
	for i in MAX_STAINS:
		if s_t[i] > 0.0:
			s_t[i] = 0.0
			stains.set_instance_color(i, Color(0, 0, 0, 0))


func _process(delta: float) -> void:
	if not Settings.gore and (d_alive > 0 or s_t[(s_next + MAX_STAINS - 1) % MAX_STAINS] > 0.0):
		clear()
	# брызги: летят по дуге, на земле гаснут (часть оставляет капельку-пятнышко)
	var cb := cam.global_transform.basis if cam else Basis.IDENTITY
	var i := 0
	while i < d_alive:
		d_life[i] -= delta
		var v := d_vel[i]
		v.y -= GRAVITY * delta
		var p := d_pos[i] + v * delta
		if p.y <= 0.03 and v.y < 0.0:
			if randf() < 0.12:
				add_stain(Vector3(p.x, 0, p.z), randf_range(0.2, 0.35), d_col[i], 5.0)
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
		# капля смотрит в камеру и чуть вытянута по скорости
		var s: float = d_size[i]
		drops.set_instance_transform(i, Transform3D(cb.scaled(Vector3(s, s * 1.4, s)), p))
		drops.set_instance_color(i, Color(d_col[i], clamp(d_life[i] * 4.0, 0.0, 1.0)))
		i += 1
	drops.visible_instance_count = d_alive
	# лужи: последние 2 секунды выцветают
	for k in MAX_STAINS:
		if s_t[k] <= 0.0:
			continue
		s_t[k] -= delta
		if s_t[k] < 2.0:
			stains.set_instance_color(k, Color(s_col[k], 0.92 * clamp(s_t[k] / 2.0, 0.0, 1.0)))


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
