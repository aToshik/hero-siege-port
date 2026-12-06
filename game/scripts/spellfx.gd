extends Node3D
## Зрелищные эффекты умений, тряска экрана и вспышки.
## Спрайты: CC0-текстуры Kenney Particle Pack и RPicster (assets/vfx, ~180 КБ), шейдер shaders/vfx_sprite.gdshader.
## Всё из пулов и с потолком на число одновременных эффектов (на телефоне ниже), частицы на CPU:
## так работает в Compatibility-рендерере, в вебе и на слабых телефонах.
## Симуляцию не трогает: стоп-кадра через Engine.time_scale нет (в коопе мир считает хост),
## вместо него короткий «удар» камерой (тряска + приближение).

var world          # world3d.gd: cam, cam_target, to3()
var mobile := false
var quiet := false    # прогрев: эффекты рисуются, но без тряски и вспышек

const TEX := ["glow", "rune", "slash", "trace", "smoke", "twirl", "flame", "fire", "scorch", "star",
	"lightning", "blood", "halo", "claws", "rays", "swirl", "flare", "plus"]
var tex := {}
var sprite_shader: Shader
var quad: QuadMesh
var plane: PlaneMesh

var sprites: Array = []      # живые спрайты
var sprite_pool: Array = []
var bursts: Array = []       # живые всплески частиц
var burst_pool := {}         # рецепт -> [CPUParticles3D]
var burst_mats := {}

# --- тряска ---
var trauma := 0.0
var fov_kick := 0.0
var noise := FastNoiseLite.new()
var shake_t := 0.0
var base_fov := 42.0

# --- вспышка экрана ---
var flash_rect: ColorRect
var flash_a := 0.0
var flash_max := 0.0


func _ready() -> void:
	sprite_shader = load("res://shaders/vfx_sprite.gdshader")
	for n in TEX:
		tex[n] = load("res://assets/vfx/%s.png" % n)
	quad = QuadMesh.new()
	quad.size = Vector2(1, 1)
	plane = PlaneMesh.new()
	plane.size = Vector2(1, 1)
	noise.frequency = 0.9
	noise.fractal_octaves = 1
	var layer := CanvasLayer.new()
	layer.layer = 0   # над 3D, под HUD
	add_child(layer)
	flash_rect = ColorRect.new()
	flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cm := CanvasItemMaterial.new()
	cm.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	flash_rect.material = cm
	flash_rect.visible = false
	layer.add_child(flash_rect)
	if world and world.cam:
		base_fov = world.cam.fov


func max_sprites() -> int:
	return 40 if mobile else 90


func max_bursts() -> int:
	return 10 if mobile else 24


# ======================= Спрайты =======================

## Спрайт: растёт от size0 до size1 и гаснет за life секунд.
## opts: flat (лежит на земле), spin (рад/с), rot (начальный поворот), boost (яркость),
## len/dir (луч вдоль направления), delay (запуск позже), rise (м/с вверх), hold (доля жизни на полной яркости).
func sprite(t: String, p: Vector3, size0: float, size1: float, col: Color, life: float, opts := {}) -> void:
	if sprites.size() >= max_sprites():
		return
	var mi: MeshInstance3D
	var m: ShaderMaterial
	if sprite_pool.size() > 0:
		mi = sprite_pool.pop_back()
		m = mi.material_override
	else:
		mi = MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m = ShaderMaterial.new()
		m.shader = sprite_shader
		mi.material_override = m
		add_child(mi)
	var flat: bool = opts.get("flat", false) or opts.has("dir")
	mi.mesh = plane if flat else quad
	m.set_shader_parameter("tex", tex[t])
	m.set_shader_parameter("col", col)
	m.set_shader_parameter("boost", float(opts.get("boost", 1.1)))
	m.set_shader_parameter("billboard", not flat)
	m.set_shader_parameter("fade", 0.0)
	mi.position = p
	mi.rotation = Vector3.ZERO
	var dir: Vector2 = opts.get("dir", Vector2.ZERO)
	if dir != Vector2.ZERO:
		mi.rotation.y = atan2(-dir.y, dir.x)
	else:
		mi.rotation.y = float(opts.get("rot", randf() * TAU)) if flat else 0.0
	var brot: float = 0.0 if flat else float(opts.get("rot", 0.0))
	m.set_shader_parameter("rot", brot)
	mi.scale = Vector3.ONE * 0.001
	mi.visible = float(opts.get("delay", 0.0)) <= 0.0
	sprites.append({"mi": mi, "m": m, "t": life, "max": life, "s0": size0, "s1": size1,
		"rot": brot, "len": float(opts.get("len", 0.0)), "spin": float(opts.get("spin", 0.0)), "flat": flat,
		"delay": float(opts.get("delay", 0.0)), "rise": float(opts.get("rise", 0.0)), "hold": float(opts.get("hold", 0.15))})


func update_sprites(delta: float) -> void:
	for i in range(sprites.size() - 1, -1, -1):
		var s: Dictionary = sprites[i]
		if s.delay > 0.0:
			s.delay -= delta
			if s.delay > 0.0:
				continue
			s.mi.visible = true
		s.t -= delta
		if s.t <= 0.0:
			s.mi.visible = false
			sprite_pool.append(s.mi)
			sprites.remove_at(i)
			continue
		var k: float = 1.0 - s.t / s.max
		var e: float = 1.0 - pow(1.0 - k, 3.0)   # быстро раскрывается, плавно доходит
		var sz: float = lerp(float(s.s0), float(s.s1), e)
		if s.len > 0.0:
			s.mi.scale = Vector3(s.len, 1, sz)
		else:
			s.mi.scale = Vector3(sz, 1, sz) if s.flat else Vector3(sz, sz, 1)
		var f: float = clamp(k / 0.06, 0.0, 1.0)
		if k > s.hold:
			f *= pow(1.0 - (k - s.hold) / (1.0 - s.hold), 1.6)
		s.m.set_shader_parameter("fade", f)
		if s.spin != 0.0:
			if s.flat:
				s.mi.rotation.y += s.spin * delta
			else:
				s.rot += s.spin * delta
				s.m.set_shader_parameter("rot", s.rot)
		if s.rise != 0.0:
			s.mi.position.y += s.rise * delta


# ======================= Частицы =======================

## Рецепты всплесков: [текстура, сложение (add) или обычная прозрачность, количество, жизнь,
## скорость min/max, гравитация, размер min/max, разброс угла, взрывной]
const RECIPES := {
	"sparks": ["star", true, 18, 0.55, 4.0, 9.0, -14.0, 0.25, 0.5, 70.0, 1.0],
	"embers": ["fire", true, 14, 1.1, 1.0, 3.0, 1.2, 0.3, 0.7, 50.0, 0.85],
	"debris": ["smoke", false, 12, 0.8, 3.0, 6.0, -12.0, 0.25, 0.55, 55.0, 1.0],
	"smoke":  ["smoke", false, 8, 1.4, 0.6, 1.6, 0.5, 1.2, 2.2, 80.0, 0.9],
	"motes":  ["glow", true, 16, 1.2, 0.5, 2.0, 0.8, 0.2, 0.45, 180.0, 0.7],
	"heal":   ["glow", true, 12, 1.2, 1.0, 2.2, 1.4, 0.3, 0.6, 30.0, 0.3],
	"blood":  ["blood", false, 10, 0.7, 2.5, 5.5, -11.0, 0.35, 0.8, 60.0, 1.0],
}


func burst(recipe: String, p: Vector3, col: Color, n := 1.0, radius := 0.3) -> void:
	if bursts.size() >= max_bursts():
		return
	if recipe == "blood" and not Settings.gore:
		return
	var r: Array = RECIPES[recipe]
	var pool: Array = burst_pool.get(recipe, [])
	burst_pool[recipe] = pool
	var pp: CPUParticles3D
	if pool.size() > 0:
		pp = pool.pop_back()
	else:
		pp = CPUParticles3D.new()
		pp.one_shot = true
		pp.emitting = false
		pp.lifetime = r[3]
		pp.explosiveness = r[10]
		pp.direction = Vector3.UP
		pp.spread = r[9]
		pp.initial_velocity_min = r[4]
		pp.initial_velocity_max = r[5]
		pp.gravity = Vector3(0, r[6], 0)
		pp.scale_amount_min = r[7]
		pp.scale_amount_max = r[8]
		pp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		pp.angle_min = -180.0
		pp.angle_max = 180.0
		var sc := Curve.new()
		sc.add_point(Vector2(0, 0.6))
		sc.add_point(Vector2(0.25, 1.0))
		sc.add_point(Vector2(1, 0.2))
		pp.scale_amount_curve = sc
		var qm := QuadMesh.new()
		qm.size = Vector2(1, 1)
		qm.material = burst_mat(r[0], r[1])
		pp.mesh = qm
		pp.color_ramp = Gradient.new()
		add_child(pp)
	var g: Gradient = pp.color_ramp
	var c2 := col.darkened(0.35) if r[1] else col
	g.set_color(0, Color(col.r, col.g, col.b, 1.0))
	g.set_color(1, Color(c2.r, c2.g, c2.b, 0.0))
	pp.amount = max(3, int(r[2] * n * (0.55 if mobile else 1.0)))
	pp.emission_sphere_radius = radius
	pp.position = p
	pp.restart()
	pp.emitting = true
	bursts.append({"node": pp, "t": float(r[3]) + 0.2, "recipe": recipe})


func burst_mat(t: String, additive: bool) -> StandardMaterial3D:
	var key := "%s_%s" % [t, additive]
	if burst_mats.has(key):
		return burst_mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex[t]
	m.disable_fog = true
	m.no_depth_test = false
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	burst_mats[key] = m
	return m


func update_bursts(delta: float) -> void:
	for i in range(bursts.size() - 1, -1, -1):
		var b: Dictionary = bursts[i]
		b.t -= delta
		if b.t <= 0.0:
			b.node.emitting = false
			burst_pool[b.recipe].append(b.node)
			bursts.remove_at(i)


## Постоянные частицы зоны (огонь лужи, пепельный дождь, туман пелены): живут, пока жив узел зоны.
func zone_emitter(root: Node3D, kind: String, r: float, col: Color) -> CPUParticles3D:
	var pp := CPUParticles3D.new()
	var k := 0.5 if mobile else 1.0
	pp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	pp.direction = Vector3.UP
	pp.angle_min = -180.0
	pp.angle_max = 180.0
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	match kind:
		"fire":
			pp.amount = max(6, int(r * r * 3.0 * k))
			pp.lifetime = 0.9
			pp.emission_box_extents = Vector3(r * 0.7, 0.05, r * 0.7)
			pp.spread = 12.0
			pp.initial_velocity_min = 0.8
			pp.initial_velocity_max = 2.0
			pp.gravity = Vector3(0, 0.8, 0)
			pp.scale_amount_min = 0.5
			pp.scale_amount_max = 1.1
			pp.position.y = 0.2
			qm.material = burst_mat("flame", true)
		"ash":
			pp.amount = max(10, int(r * r * 1.6 * k))
			pp.lifetime = 1.0
			pp.emission_box_extents = Vector3(r * 0.8, 0.1, r * 0.8)
			pp.direction = Vector3(0.15, -1, 0)
			pp.spread = 6.0
			pp.initial_velocity_min = 7.0
			pp.initial_velocity_max = 10.0
			pp.gravity = Vector3(0, -6, 0)
			pp.scale_amount_min = 0.2
			pp.scale_amount_max = 0.45
			pp.position.y = 8.0
			qm.material = burst_mat("fire", true)
		"mist":
			pp.amount = max(5, int(r * r * 0.8 * k))
			pp.lifetime = 2.2
			pp.emission_box_extents = Vector3(r * 0.7, 0.1, r * 0.7)
			pp.spread = 30.0
			pp.initial_velocity_min = 0.1
			pp.initial_velocity_max = 0.4
			pp.gravity = Vector3(0, 0.1, 0)
			pp.scale_amount_min = 1.6
			pp.scale_amount_max = 2.6
			pp.position.y = 0.4
			qm.material = burst_mat("smoke", false)
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.4))
	sc.add_point(Vector2(0.3, 1.0))
	sc.add_point(Vector2(1, 0.3))
	pp.scale_amount_curve = sc
	pp.mesh = qm
	var g := Gradient.new()
	var a0 := 0.55 if kind == "mist" else 1.0
	g.set_color(0, Color(col, 0.0))
	g.add_point(0.2, Color(col, a0))
	g.set_color(g.get_point_count() - 1, Color(col.darkened(0.4), 0.0))
	pp.color_ramp = g
	root.add_child(pp)
	pp.emitting = true
	return pp


# ======================= Тряска и вспышка =======================

## Тряска от события в точке p: в полную силу рядом с камерой, дальше 32 м не чувствуется
## (в коопе ульта на чужом мосту почти не трясёт).
func shake(amount: float, p: Vector3) -> void:
	if quiet:
		return
	if not Settings.shake or world == null:
		return
	var d: float = Vector2(p.x - world.cam_target.x, p.z - world.cam_target.z).length()
	var k: float = clamp(1.0 - (d - 10.0) / 22.0, 0.0, 1.0)
	trauma = min(trauma + amount * k, 1.0)


## «Удар» камерой: короткое приближение, вместо стоп-кадра.
func punch(amount: float, p: Vector3) -> void:
	if quiet:
		return
	if not Settings.shake or world == null:
		return
	var d: float = Vector2(p.x - world.cam_target.x, p.z - world.cam_target.z).length()
	if d < 14.0:
		fov_kick = max(fov_kick, amount)


func screen_flash(col: Color, strength: float, p: Vector3) -> void:
	if quiet:
		return
	if not Settings.shake or world == null:
		return
	var d: float = Vector2(p.x - world.cam_target.x, p.z - world.cam_target.z).length()
	if d > 20.0:
		return
	flash_rect.color = col
	flash_max = strength
	flash_a = strength


## Сдвиг камеры от тряски; world3d вызывает после look_at.
func apply_camera(cam: Camera3D, delta: float) -> void:
	shake_t += delta
	trauma = max(trauma - delta * 1.5, 0.0)
	fov_kick = max(fov_kick - delta * 9.0, 0.0)
	cam.fov = base_fov - fov_kick
	if trauma <= 0.0:
		return
	var s := trauma * trauma
	var b := cam.global_transform.basis
	var ox: float = noise.get_noise_2d(shake_t * 40.0, 0.0) * 0.6 * s
	var oy: float = noise.get_noise_2d(0.0, shake_t * 40.0) * 0.6 * s
	cam.position += b.x * ox + b.y * oy
	cam.rotate_object_local(Vector3.FORWARD, noise.get_noise_2d(shake_t * 40.0, 100.0) * 0.035 * s)


func _process(delta: float) -> void:
	Prof.begin("spellfx")
	_process_p(delta)
	Prof.end("spellfx")


func _process_p(delta: float) -> void:
	update_sprites(delta)
	update_bursts(delta)
	if flash_a > 0.0:
		flash_a = max(flash_a - delta * 2.2 * max(flash_max, 0.2), 0.0)
		flash_rect.visible = flash_a > 0.0
		flash_rect.modulate.a = flash_a


# ======================= Умения =======================

## Подпись каждого умения. p — герой, to — куда пришлось (abilities.last_to), r — радиус/дальность в пикселях игры.
func on_cast(id: String, p: Vector3, to: Vector3, r: float) -> void:
	var R: float = r / world.S
	var dir := Vector2(to.x - p.x, to.z - p.z)
	var dl := dir.length()
	if dl > 0.001:
		dir /= dl
	var mid := (p + to) * 0.5
	match id:
		# --- Сигнальщик ---
		"flare":
			beam(p, to, Color(1.0, 0.6, 0.25), 0.9, 0.45)
			sprite("flare", to + Vector3(0, 1.2, 0), 1.0, 3.2, Color(1.0, 0.65, 0.3), 0.45)
			burst("sparks", to + Vector3(0, 1.0, 0), Color(1.0, 0.7, 0.3), 0.8)
			shake(0.12, p)
		"ricochet":
			sprite("star", to + Vector3(0, 1.1, 0), 0.5, 2.0, Color(1.0, 0.85, 0.45), 0.3, {"spin": 6.0})
			burst("sparks", to + Vector3(0, 1.0, 0), Color(1.0, 0.85, 0.4), 0.6)
		"charge":
			# Разрывной заряд: вспышка на арбалете и искры вокруг
			sprite("flare", p + Vector3(0, 1.3, 0), 0.6, 2.4, Color(1.0, 0.55, 0.2), 0.45)
			burst("embers", p + Vector3(0, 0.9, 0), Color(1.0, 0.55, 0.2), 0.8, 0.5)
		"beam":
			# ульта: широкий луч Маяка, след на земле, тряска и тёплая вспышка
			beam(p, to, Color(1.0, 0.85, 0.45), 2.6, 0.9)
			beam(p, to, Color(1.0, 0.95, 0.8), 0.9, 0.7)
			sprite("scorch", mid + Vector3(0, 0.06, 0), 1.6, 2.2, Color(1.0, 0.5, 0.15), 1.6, {"dir": dir, "len": dl, "hold": 0.3, "boost": 0.9})
			sprite("rays", p + Vector3(0, 1.4, 0), 1.0, 5.0, Color(1.0, 0.85, 0.5), 0.6, {"spin": 1.5})
			for k in 4:
				burst("embers", p.lerp(to, (k + 0.5) / 4.0) + Vector3(0, 0.6, 0), Color(1.0, 0.7, 0.3), 0.7, 0.6)
			shake(0.55, p)
			punch(5.0, p)
			screen_flash(Color(1.0, 0.75, 0.35), 0.17, p)
		# --- Ковальщица ---
		"hammer":
			ground_wave(p, R, Color(1.0, 0.7, 0.35))
			burst("debris", p + Vector3(0, 0.2, 0), Color(0.45, 0.38, 0.35), 1.0, R * 0.5)
			burst("sparks", p + Vector3(0, 0.6, 0), Color(1.0, 0.7, 0.3), 0.8, 0.4)
			shake(0.3, p)
		"throw":
			beam(p, to, Color(0.85, 0.9, 1.0), 0.5, 0.3)
			burst("debris", to + Vector3(0, 0.3, 0), Color(0.5, 0.45, 0.45), 1.2, 1.2)
			burst("sparks", to + Vector3(0, 1.2, 0), Color(1.0, 0.6, 0.25), 1.0, 1.0)
			sprite("halo", to + Vector3(0, 0.1, 0), 1.0, 4.0, Color(1.0, 0.55, 0.2), 0.5, {"flat": true, "boost": 0.7})
			shake(0.2, to)
		"avatar":
			# ульта: Раскалённый доспех — руна под ногами, ударная волна, искры, сильная тряска — руна, ударная волна, искры, сильная тряска
			sprite("rune", p + Vector3(0, 0.1, 0), R * 2.4, R * 2.2, Color(1.0, 0.7, 0.3), 1.6, {"flat": true, "spin": 0.8, "hold": 0.5, "boost": 0.8})
			ground_wave(p, R * 1.4, Color(1.0, 0.75, 0.4))
			sprite("rays", p + Vector3(0, 1.0, 0), 1.0, 6.0, Color(1.0, 0.8, 0.45), 0.5)
			burst("sparks", p + Vector3(0, 0.6, 0), Color(1.0, 0.75, 0.35), 2.0, 0.6)
			burst("debris", p + Vector3(0, 0.2, 0), Color(0.45, 0.4, 0.38), 1.4, R * 0.6)
			shake(0.7, p)
			punch(6.0, p)
			screen_flash(Color(1.0, 0.7, 0.3), 0.18, p)
		# --- Ткач Тумана ---
		"veil":
			sprite("swirl", to + Vector3(0, 0.1, 0), R * 0.6, R * 2.4, Color(0.55, 0.7, 1.0), 0.9, {"flat": true, "spin": 2.5})
			burst("smoke", to + Vector3(0, 0.4, 0), Color(0.55, 0.65, 0.85), 0.8, R * 0.5)
		"thrall":
			sprite("rune", to + Vector3(0, 0.1, 0), R * 0.8, R * 2.2, Color(0.55, 0.7, 1.0), 1.2, {"flat": true, "spin": -1.5, "hold": 0.4})
			burst("motes", to + Vector3(0, 0.5, 0), Color(0.6, 0.75, 1.0), 1.0, R * 0.6)
		"calm":
			# ульта: Штиль — холодная волна на весь мост
			sprite("halo", p + Vector3(0, 0.12, 0), 2.0, 26.0, Color(0.55, 0.75, 1.0), 1.1, {"flat": true, "boost": 0.7})
			sprite("halo", p + Vector3(0, 0.12, 0), 1.0, 16.0, Color(0.75, 0.9, 1.0), 0.9, {"flat": true, "boost": 0.7, "delay": 0.15})
			sprite("rays", p + Vector3(0, 1.2, 0), 1.0, 6.5, Color(0.7, 0.85, 1.0), 0.6, {"spin": -1.2})
			burst("motes", p + Vector3(0, 0.8, 0), Color(0.7, 0.85, 1.0), 2.0, 2.5)
			shake(0.45, p)
			punch(4.0, p)
			screen_flash(Color(0.45, 0.65, 1.0), 0.18, p)
		# --- Звонарь ---
		"soundwave":
			for k in 3:
				sprite("slash", p + Vector3(dir.x, 0, dir.y) * (0.8 + k * 1.6) + Vector3(0, 0.9, 0), 1.2 + k * 0.9, 2.6 + k * 1.4,
					Color(1.0, 0.9, 0.55), 0.4, {"dir": -dir.orthogonal(), "len": 1.6 + k * 1.2, "delay": k * 0.07, "boost": 1.4})
			shake(0.12, p)
		"bell":
			sprite("halo", to + Vector3(0, 0.1, 0), R * 0.5, R * 2.2, Color(1.0, 0.92, 0.55), 0.8, {"flat": true, "boost": 0.7})
			sprite("flare", to + Vector3(0, 2.4, 0), 0.8, 3.0, Color(1.0, 0.9, 0.55), 0.5)
		"alarm":
			# ульта: Набат — три удара колокола расходятся кольцами
			for k in 3:
				sprite("halo", p + Vector3(0, 0.12, 0), 1.0, R * 2.4, Color(1.0, 0.88, 0.5), 0.9, {"flat": true, "boost": 0.7, "delay": k * 0.22})
			sprite("rays", p + Vector3(0, 1.6, 0), 1.0, 6.0, Color(1.0, 0.9, 0.55), 0.7, {"spin": 2.0})
			burst("motes", p + Vector3(0, 1.0, 0), Color(1.0, 0.88, 0.5), 1.6, 1.5)
			shake(0.5, p)
			punch(4.0, p)
			screen_flash(Color(1.0, 0.85, 0.45), 0.13, p)
		# --- Гарпунёр ---
		"harpoon":
			beam(p, to, Color(0.65, 0.85, 1.0), 0.5, 0.35)
			sprite("star", to + Vector3(0, 1.0, 0), 0.6, 2.4, Color(0.75, 0.9, 1.0), 0.3)
			burst("blood", to + Vector3(0, 1.0, 0), Color(0.55, 0.05, 0.08), 0.8)
			shake(0.15, to)
		"cleave":
			sprite("twirl", p + Vector3(0, 0.7, 0), R * 1.2, R * 2.4, Color(1.0, 0.45, 0.35), 0.35, {"flat": true, "spin": -14.0, "boost": 1.8})
			burst("blood", p + Vector3(0, 0.9, 0), Color(0.55, 0.05, 0.08), 1.2, R * 0.6)
			shake(0.2, p)
		"final":
			# ульта: Последний удар — крестом по цели, кровь, красная вспышка
			sprite("claws", to + Vector3(0, 1.2, 0), 1.0, 4.2, Color(1.0, 0.25, 0.2), 0.55, {"rot": 0.6, "boost": 2.2, "hold": 0.3})
			sprite("claws", to + Vector3(0, 1.2, 0), 1.0, 4.2, Color(1.0, 0.25, 0.2), 0.55, {"rot": -0.9, "boost": 2.2, "hold": 0.3, "delay": 0.08})
			sprite("scorch", to + Vector3(0, 0.08, 0), 1.0, 4.5, Color(0.9, 0.15, 0.1), 1.4, {"flat": true, "hold": 0.4, "boost": 1.0})
			sprite("rays", to + Vector3(0, 1.2, 0), 1.0, 5.0, Color(1.0, 0.3, 0.25), 0.4)
			burst("blood", to + Vector3(0, 1.0, 0), Color(0.55, 0.04, 0.06), 2.2, 0.5)
			burst("sparks", to + Vector3(0, 1.0, 0), Color(1.0, 0.35, 0.25), 1.0)
			shake(0.6, to)
			punch(6.0, to)
			screen_flash(Color(0.9, 0.12, 0.1), 0.18, to)
		# --- Пеплоносец ---
		"puddle":
			sprite("scorch", to + Vector3(0, 0.06, 0), R * 1.0, R * 2.4, Color(1.0, 0.4, 0.1), 0.9, {"flat": true})
			burst("embers", to + Vector3(0, 0.3, 0), Color(1.0, 0.55, 0.2), 1.0, R * 0.6)
		"ash_shell":
			for k in 3:
				var dd := dir.rotated((k - 1) * 0.4)
				var tp := p + Vector3(dd.x, 0, dd.y) * dl * 0.85
				sprite("fire", tp + Vector3(0, 0.9, 0), 0.6, 2.6, Color(1.0, 0.5, 0.15), 0.45, {"delay": k * 0.05})
				burst("embers", tp + Vector3(0, 0.8, 0), Color(1.0, 0.5, 0.15), 0.5, 0.5)
			shake(0.15, p)
		"ash_rain":
			sprite("rune", to + Vector3(0, 0.1, 0), R * 0.6, R * 2.2, Color(1.0, 0.45, 0.15), 1.4, {"flat": true, "spin": 0.6, "hold": 0.4})
			sprite("rays", to + Vector3(0, 1.2, 0), 1.0, 6.0, Color(1.0, 0.5, 0.2), 0.5)
			burst("embers", to + Vector3(0, 0.5, 0), Color(1.0, 0.5, 0.15), 2.0, R * 0.8)
			shake(0.5, to)
			punch(4.0, to)
			screen_flash(Color(1.0, 0.4, 0.1), 0.15, to)
		# --- Мглорез ---
		"whirl":
			sprite("twirl", p + Vector3(0, 0.8, 0), R * 1.4, R * 2.4, Color(0.75, 0.8, 1.0), 0.6, {"flat": true, "spin": -16.0, "boost": 1.6, "hold": 0.3})
			burst("sparks", p + Vector3(0, 0.9, 0), Color(0.8, 0.85, 1.0), 0.8, R * 0.5)
			shake(0.15, p)
		"mist_step":
			sprite("smoke", p + Vector3(0, 0.9, 0), 1.0, 3.0, Color(0.55, 0.6, 0.85), 0.7)
			burst("smoke", p + Vector3(0, 0.5, 0), Color(0.5, 0.55, 0.8), 1.0, 0.6)
		"twins":
			# ульта: три тени выходят из Мглы
			sprite("swirl", p + Vector3(0, 0.1, 0), 1.0, 5.0, Color(0.5, 0.6, 1.0), 1.0, {"flat": true, "spin": 3.0, "hold": 0.3})
			sprite("rays", p + Vector3(0, 1.2, 0), 1.0, 4.5, Color(0.6, 0.7, 1.0), 0.5)
			burst("smoke", p + Vector3(0, 0.8, 0), Color(0.45, 0.5, 0.85), 1.8, 1.2)
			shake(0.35, p)
			punch(3.0, p)
			screen_flash(Color(0.4, 0.45, 1.0), 0.12, p)
		# --- Псарь Маяка ---
		"pack":
			sprite("rune", p + Vector3(0, 0.1, 0), 1.0, 3.6, Color(1.0, 0.8, 0.45), 0.9, {"flat": true, "spin": 1.5})
			burst("debris", p + Vector3(0, 0.2, 0), Color(0.45, 0.4, 0.35), 0.8, 0.8)
		"roar":
			for k in 2:
				sprite("halo", p + Vector3(0, 0.12, 0), 1.0, R * 2.2, Color(1.0, 0.55, 0.3), 0.6, {"flat": true, "boost": 0.7, "delay": k * 0.15})
			sprite("rays", p + Vector3(0, 1.6, 0), 0.6, 3.0, Color(1.0, 0.6, 0.3), 0.4)
		"eagle":
			# ульта: орёл падает с неба
			sprite("flare", p + Vector3(0, 4.0, 0), 1.0, 5.0, Color(1.0, 0.9, 0.7), 0.6)
			sprite("halo", p + Vector3(0, 0.12, 0), 1.0, 7.0, Color(1.0, 0.85, 0.55), 0.8, {"flat": true, "boost": 0.7})
			burst("motes", p + Vector3(0, 2.5, 0), Color(1.0, 0.9, 0.7), 1.6, 1.0)
			shake(0.35, p)
			punch(3.0, p)
		# --- Громоотводчица ---
		"chain_lightning":
			sprite("lightning", to + Vector3(0, 1.1, 0), 0.8, 2.4, Color(0.7, 0.85, 1.0), 0.3, {"spin": 4.0, "boost": 1.6})
			burst("sparks", to + Vector3(0, 1.0, 0), Color(0.75, 0.85, 1.0), 0.6)
		"strike":
			sprite("rays", to + Vector3(0, 1.0, 0), 0.6, 3.0, Color(0.7, 0.85, 1.0), 0.35)
		"rod":
			# ульта: громоотвод — дуга к цели, вспышка
			beam(p, to, Color(0.6, 0.8, 1.0), 0.8, 0.6)
			sprite("lightning", p + Vector3(0, 2.4, 0), 1.0, 4.0, Color(0.75, 0.85, 1.0), 0.5, {"boost": 2.0})
			shake(0.3, p)
			punch(3.0, p)
			screen_flash(Color(0.55, 0.7, 1.0), 0.12, p)
		# --- Пушкарь бастиона ---
		"shell":
			beam(p, to, Color(0.9, 0.55, 0.25), 0.5, 0.3)
			sprite("fire", to + Vector3(0, 1.0, 0), 0.8, 3.0, Color(1.0, 0.55, 0.2), 0.45)
			burst("debris", to + Vector3(0, 0.3, 0), Color(0.4, 0.36, 0.34), 1.0, 0.6)
			burst("smoke", p + Vector3(0, 1.3, 0), Color(0.5, 0.48, 0.45), 0.6, 0.3)
			shake(0.3, to)
		"grapeshot":
			ground_wave(p, R, Color(1.0, 0.6, 0.3))
			burst("sparks", p + Vector3(0, 1.0, 0), Color(1.0, 0.7, 0.35), 1.4, R * 0.6)
			burst("smoke", p + Vector3(0, 1.0, 0), Color(0.5, 0.48, 0.45), 0.8, 0.6)
			shake(0.25, p)
		"barrage":
			sprite("rune", to + Vector3(0, 0.1, 0), R * 0.6, R * 2.2, Color(1.0, 0.5, 0.2), 2.2, {"flat": true, "spin": 0.5, "hold": 0.6})
			burst("smoke", p + Vector3(0, 1.4, 0), Color(0.5, 0.48, 0.45), 1.2, 0.5)
			punch(3.0, p)


## Молния с неба (Удар молнии, Ярость небес): столб, вспышка, искры.
func on_bolt_strike(p: Vector3, R: float) -> void:
	sprite("lightning", p + Vector3(0, 2.2, 0), 2.0, 4.5, Color(0.75, 0.85, 1.0), 0.3, {"boost": 2.0})
	sprite("halo", p + Vector3(0, 0.1, 0), 0.5, max(R * 2.4, 1.5), Color(0.65, 0.8, 1.0), 0.35, {"flat": true, "boost": 0.8})
	burst("sparks", p + Vector3(0, 0.6, 0), Color(0.75, 0.85, 1.0), 0.6, 0.4)
	shake(0.1 + R * 0.05, p)


## Огненный вал: одно ядро упало.
func on_shell(p: Vector3) -> void:
	sprite("fire", p + Vector3(0, 0.6, 0), 0.6, 2.2, Color(1.0, 0.5, 0.15), 0.35)
	sprite("scorch", p + Vector3(0, 0.06, 0), 0.8, 1.8, Color(0.3, 0.15, 0.08), 1.2, {"flat": true})
	burst("debris", p + Vector3(0, 0.2, 0), Color(0.4, 0.35, 0.32), 0.5, 0.4)
	shake(0.12, p)


## Луч: два спрайта вдоль линии (ядро и свечение) + вспышка у героя.
func beam(a: Vector3, b: Vector3, col: Color, width: float, life: float) -> void:
	var d := Vector2(b.x - a.x, b.z - a.z)
	var L := d.length()
	if L < 0.01:
		return
	var mid := (a + b) * 0.5 + Vector3(0, 1.1, 0)
	sprite("trace", mid, width, width * 1.2, col, life, {"dir": d / L, "len": L * 1.05, "hold": 0.25, "boost": 2.2})
	sprite("glow", a + Vector3(0, 1.2, 0), 0.6, 2.2 * width, col, life * 0.7)


## Ударная волна по земле: кольцо-свечение + пыль по краю.
func ground_wave(p: Vector3, R: float, col: Color) -> void:
	sprite("halo", p + Vector3(0, 0.1, 0), R * 0.4, R * 2.6, col, 0.55, {"flat": true, "boost": 0.7})
	sprite("scorch", p + Vector3(0, 0.06, 0), R * 0.8, R * 1.8, col.darkened(0.2), 0.9, {"flat": true, "boost": 0.8})


# ======================= Лечение у Маяка =======================

## Пульс лечения раз в ~0,45 с: искры поднимаются от ног, мягкое кольцо на земле.
## first — герой только вошёл в свет: кольцо ярче и шире. Без тряски и вспышек.
func heal_pulse(p: Vector3, first: bool) -> void:
	var c := Color(0.45, 1.0, 0.5)
	burst("heal", p + Vector3(0, 0.4, 0), c.lerp(Color(1.0, 0.9, 0.5), randf() * 0.4), 1.0, 0.6)
	sprite("halo", p + Vector3(0, 0.08, 0), 1.0, 3.2 if first else 2.4, c, 0.8, {"flat": true, "boost": 1.4 if first else 1.0})
	# плюсики поднимаются над героем — читается как «лечит» даже мельком
	for k in 2 if first else 1:
		sprite("plus", p + Vector3(randf_range(-0.6, 0.6), 1.6 + k * 0.4, randf_range(-0.4, 0.4)), 0.5, 0.85, Color(0.5, 1.0, 0.55), 0.9, {"rise": 1.6, "hold": 0.45, "boost": 2.0, "delay": k * 0.15})


# ======================= Враги и гнездо =======================

func on_impact(p: Vector3, k: float) -> void:
	sprite("halo", p + Vector3(0, 0.1, 0), 0.5, 3.0 * k + 1.0, Color(0.75, 0.45, 1.0), 0.4, {"flat": true, "boost": 0.7})
	burst("debris", p + Vector3(0, 0.2, 0), Color(0.4, 0.35, 0.45), 0.6 * k + 0.4, 0.5)
	shake(k * 0.7, p)


func on_nest_die(p: Vector3) -> void:
	var c := Color(0.75, 0.35, 1.0)
	sprite("rays", p + Vector3(0, 2.0, 0), 2.0, 14.0, c, 1.2, {"spin": 1.0, "hold": 0.3})
	sprite("halo", p + Vector3(0, 0.15, 0), 2.0, 30.0, c, 1.3, {"flat": true, "boost": 0.7})
	sprite("halo", p + Vector3(0, 0.15, 0), 1.0, 20.0, Color(1.0, 0.7, 1.0), 1.0, {"flat": true, "boost": 0.7, "delay": 0.25})
	sprite("flare", p + Vector3(0, 2.0, 0), 2.0, 10.0, Color(1.0, 0.8, 1.0), 0.8)
	burst("motes", p + Vector3(0, 2.0, 0), c, 2.5, 2.0)
	burst("smoke", p + Vector3(0, 1.0, 0), Color(0.3, 0.2, 0.4), 1.5, 2.0)
	burst("sparks", p + Vector3(0, 2.0, 0), Color(1.0, 0.7, 1.0), 2.0, 1.0)
	if Settings.shake:
		trauma = 1.0   # гнездо видно всем: трясёт сильно, где бы ни стоял герой
		fov_kick = 7.0
		flash_rect.color = Color(0.7, 0.4, 1.0)
		flash_max = 0.3
		flash_a = 0.3


## Убрать всё живое в пулы (после прогрева).
func flush() -> void:
	for sp in sprites:
		sp.mi.visible = false
		sprite_pool.append(sp.mi)
	sprites.clear()
	for b in bursts:
		b.node.emitting = false
		burst_pool[b.recipe].append(b.node)
	bursts.clear()
	trauma = 0.0
	fov_kick = 0.0
	flash_a = 0.0
	flash_rect.visible = false
