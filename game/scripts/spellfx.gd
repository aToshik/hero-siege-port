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
	"lightning", "blood", "halo", "claws", "rays", "swirl", "flare", "plus", "shard", "heart"]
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
	"shards": ["shard", true, 10, 0.75, 4.0, 8.0, -12.0, 0.25, 0.5, 80.0, 1.0],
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
		"smoke_cloud":   # густой клубящийся дым Минёра: тёмное низкое облако
			pp.amount = max(14, int(r * r * 4.5 * k))
			pp.lifetime = 3.0
			pp.emission_box_extents = Vector3(r * 0.8, 0.1, r * 0.8)
			pp.spread = 25.0
			pp.initial_velocity_min = 0.5
			pp.initial_velocity_max = 1.3
			pp.gravity = Vector3(0, 0.3, 0)
			pp.scale_amount_min = 3.6
			pp.scale_amount_max = 5.6
			pp.position.y = 0.5
			qm.material = burst_mat("smoke", false)
		"smoke_wisp":   # светлые клочья выше облака: объём и движение
			pp.amount = max(6, int(r * r * 0.9 * k))
			pp.lifetime = 3.4
			pp.emission_box_extents = Vector3(r * 0.6, 0.1, r * 0.6)
			pp.spread = 40.0
			pp.initial_velocity_min = 0.9
			pp.initial_velocity_max = 1.8
			pp.gravity = Vector3(0.15, 0.2, 0)
			pp.scale_amount_min = 2.6
			pp.scale_amount_max = 3.8
			pp.position.y = 1.6
			qm.material = burst_mat("smoke", false)
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.4))
	sc.add_point(Vector2(0.3, 1.0))
	sc.add_point(Vector2(1, 0.3))
	pp.scale_amount_curve = sc
	pp.mesh = qm
	var g := Gradient.new()
	var a0 := 0.55 if kind == "mist" else (1.0 if kind.begins_with("smoke_") else 1.0)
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
	update_columns(delta)
	update_zigs(delta)
	update_projs(delta)
	if flash_a > 0.0:
		flash_a = max(flash_a - delta * 2.2 * max(flash_max, 0.2), 0.0)
		flash_rect.visible = flash_a > 0.0
		flash_rect.modulate.a = flash_a


# ======================= Авто-атака по типу героя (dev) =======================
# Ближник: белый полукруг-взмах. Стрелок: стрела. Пушкарь: ядро. Маги: снаряд по стихии.
const ATK := {
	"signal": "arrow", "smith": "slash", "weaver": "ice", "bellringer": "brass", "harpooner": "slash",
	"ashbearer": "fire", "mistblade": "slash", "houndmaster": "slash", "gunner": "cannon",
	"stormcaller": "lightning", "lightbearer": "light", "sapper": "bomb",
}
var projs: Array = []
var proj_pool := {}
var proj_meshes := {}
var proj_mats := {}
var trail_t := 0.0


func max_projs() -> int:
	return 6 if mobile else 14


func basic_attack(key: String, a: Vector2, b: Vector2) -> bool:
	var kind: String = ATK.get(key, "")
	if kind == "":
		return false
	var A: Vector3 = world.to3(a, 1.2)
	var B: Vector3 = world.to3(b, 1.0)
	var d := Vector3(B.x - A.x, 0, B.z - A.z)
	var L := d.length()
	if L < 0.01:
		return false
	var dir2 := Vector2(d.x, d.z) / L
	var e: Dictionary = ELEM.get(key, ELEM.signal)
	if kind == "slash":
		# полукруг перед героем, повёрнутый по направлению удара
		var c := A + Vector3(d.x, 0, d.z) / L * 0.9
		c.y = 1.0
		sprite("slash", c, 1.3, 2.3, Color(1, 1, 1), 0.2, {"dir": -dir2.orthogonal(), "len": 2.0, "hold": 0.2, "boost": 1.5})
		sprite("star", B, 0.3, 0.9, Color(1, 1, 1), 0.14, {"boost": 1.4})
		return true
	if kind == "lightning":
		bolt3d(A, B, e.c1, 0.16, 0.18)
		sprite("star", B, 0.3, 1.1, e.c2, 0.18, {"spin": 5.0})
		return true
	if projs.size() >= max_projs():
		return false
	var life: float = clampf(L / 22.0, 0.1, 0.4)
	if kind == "cannon":
		life = clampf(L / 14.0, 0.15, 0.5)
	var mi: MeshInstance3D = proj_get(kind)
	var col: Color = e.c1
	var v := {"mi": mi, "kind": kind, "a": A, "b": B, "t": life, "max": life, "col": col, "col2": e.c2}
	projs.append(v)
	mi.visible = true
	mi.position = A
	if kind == "arrow" or kind == "cannon":
		pass
	if kind == "cannon":
		sprite("smoke", A + Vector3(d.x, 0, d.z) / L * 0.6, 0.4, 1.3, Color(0.7, 0.68, 0.65), 0.4, {"boost": 0.8})
		sprite("flare", A + Vector3(d.x, 0, d.z) / L * 0.6, 0.5, 1.2, Color(1, 0.7, 0.3), 0.12)
	return true


func proj_get(kind: String) -> MeshInstance3D:
	var pool: Array = proj_pool.get(kind, [])
	if pool.size() > 0:
		return pool.pop_back()
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	match kind:
		"arrow":
			var bm := BoxMesh.new()
			bm.size = Vector3(0.05, 0.05, 0.7)   # вдоль -Z, смотрит на цель через look_at
			mi.mesh = bm
			m.albedo_color = Color(1.0, 0.92, 0.65) * 1.6
		"cannon":
			var sm := SphereMesh.new()
			sm.radius = 0.2
			sm.height = 0.4
			sm.radial_segments = 10
			sm.rings = 5
			mi.mesh = sm
			m.albedo_color = Color(0.12, 0.12, 0.14)
		_:
			var sm2 := SphereMesh.new()
			sm2.radius = 0.2 if kind != "bomb" else 0.16
			sm2.height = sm2.radius * 2.0
			sm2.radial_segments = 8
			sm2.rings = 4
			mi.mesh = sm2
			m.albedo_color = Color(1, 1, 1) * 2.0
	mi.material_override = m
	add_child(mi)
	return mi


func update_projs(delta: float) -> void:
	trail_t -= delta
	var do_trail := trail_t <= 0.0
	if do_trail:
		trail_t = 0.05
	for i in range(projs.size() - 1, -1, -1):
		var v: Dictionary = projs[i]
		v.t -= delta
		var k: float = clampf(1.0 - v.t / v.max, 0.0, 1.0)
		var P: Vector3 = (v.a as Vector3).lerp(v.b, k)
		var arc: float = 0.0
		if v.kind == "cannon" or v.kind == "bomb":
			arc = 4.0 * k * (1.0 - k) * (0.9 if v.kind == "cannon" else 1.3)
		P.y += arc
		var mi: MeshInstance3D = v.mi
		mi.position = P
		if v.kind == "arrow":
			var dd: Vector3 = (v.b as Vector3) - (v.a as Vector3)
			if dd.length() > 0.01:
				mi.look_at(P + dd, Vector3.UP)
		if do_trail:
			match String(v.kind):
				"fire": sprite("fire", P, 0.5, 0.15, v.col, 0.3, {"boost": 1.5})
				"ice": sprite("shard", P, 0.35, 0.1, v.col, 0.3, {"boost": 1.6})
				"light": sprite("glow", P, 0.55, 0.15, v.col, 0.25)
				"brass": sprite("glow", P, 0.4, 0.1, v.col, 0.2)
				"cannon": sprite("smoke", P, 0.35, 0.9, Color(0.6, 0.58, 0.55), 0.35, {"boost": 0.7})
				"bomb": sprite("star", P, 0.3, 0.05, v.col, 0.2)
				"arrow": sprite("trace", P, 0.07, 0.07, Color(1, 0.95, 0.7), 0.12, {"dir": Vector2(v.b.x - v.a.x, v.b.z - v.a.z).normalized(), "len": 0.8, "boost": 1.5})
		if v.t <= 0.0:
			mi.visible = false
			_pool_back(v.kind, mi)
			projs.remove_at(i)
			proj_hit(v)


func _pool_back(kind: String, mi: MeshInstance3D) -> void:
	if not proj_pool.has(kind):
		proj_pool[kind] = []
	proj_pool[kind].append(mi)


func proj_hit(v: Dictionary) -> void:
	var B: Vector3 = v.b
	match String(v.kind):
		"cannon":
			sprite("flare", B, 0.5, 1.8, Color(1, 0.65, 0.25), 0.2)
			burst("debris", B, Color(0.6, 0.55, 0.5), 0.5)
			shake(0.06, B)
		"fire": sprite("flame", B, 0.5, 1.5, v.col, 0.22); burst("embers", B, v.col, 0.5)
		"ice": burst("shards", B, v.col, 0.6); sprite("star", B, 0.4, 1.2, v.col2, 0.2)
		"light", "brass": sprite("star", B, 0.4, 1.4, v.col, 0.2, {"spin": 4.0})
		"bomb": sprite("flare", B, 0.4, 1.4, Color(1, 0.6, 0.2), 0.18); burst("sparks", B, v.col, 0.5)
		"arrow": sprite("star", B, 0.25, 0.7, Color(1, 0.95, 0.75), 0.12)


# ======================= Умения =======================

# ======================= Объёмные приёмы =======================
# Столб света/ударная стена (открытый цилиндр с шейдером) и зигзаг-молния (лента из ImmediateMesh).
# Один вызов отрисовки на эффект, поэтому дешевле россыпи спрайтов.

var column_shader: Shader
var col_mesh: CylinderMesh
var col_pool: Array = []
var cols: Array = []
var zig_pool: Array = []
var zigs: Array = []


func max_volumes() -> int:
	return 8 if mobile else 16


## Столб: p — основание, h — высота, w — радиус; w1 — радиус к концу жизни.
## opts: soft (спад к верху), scroll (бег полос), boost, delay.
func column(p: Vector3, h: float, w: float, col: Color, life: float, opts := {}) -> void:
	if cols.size() >= max_volumes():
		return
	if column_shader == null:
		column_shader = load("res://shaders/vfx_column.gdshader")
	var mi: MeshInstance3D
	var m: ShaderMaterial
	if col_pool.size() > 0:
		mi = col_pool.pop_back()
		m = mi.material_override
	else:
		if col_mesh == null:
			col_mesh = CylinderMesh.new()
			col_mesh.top_radius = 1.0
			col_mesh.bottom_radius = 1.0
			col_mesh.height = 1.0
			col_mesh.radial_segments = 10
			col_mesh.rings = 1
			col_mesh.cap_top = false
			col_mesh.cap_bottom = false
		mi = MeshInstance3D.new()
		mi.mesh = col_mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m = ShaderMaterial.new()
		m.shader = column_shader
		m.set_shader_parameter("streak", tex["trace"])
		mi.material_override = m
		add_child(mi)
	m.set_shader_parameter("col", col)
	m.set_shader_parameter("fade", 0.0)
	m.set_shader_parameter("boost", float(opts.get("boost", 2.4)))
	m.set_shader_parameter("scroll", float(opts.get("scroll", 1.0)))
	m.set_shader_parameter("soft", float(opts.get("soft", 1.5)))
	mi.position = p
	mi.rotation = Vector3(0, randf() * TAU, 0)
	mi.scale = Vector3(0.001, 0.001, 0.001)
	mi.visible = float(opts.get("delay", 0.0)) <= 0.0
	cols.append({"mi": mi, "m": m, "t": life, "max": life, "h": h, "w": w, "w1": float(opts.get("w1", w * 0.4)),
		"y0": p.y, "delay": float(opts.get("delay", 0.0)), "hold": float(opts.get("hold", 0.2))})


## Низкая расходящаяся стена: ударная волна «с объёмом».
func shockwave(p: Vector3, R: float, col: Color, life := 0.5, h := 0.7) -> void:
	column(p + Vector3(0, 0.05, 0), h, R * 0.25, col, life, {"w1": R, "soft": 0.8, "scroll": 2.5, "boost": 2.6 / (1.0 + R * 0.25), "hold": 0.1})


func update_columns(delta: float) -> void:
	for i in range(cols.size() - 1, -1, -1):
		var c: Dictionary = cols[i]
		if c.delay > 0.0:
			c.delay -= delta
			if c.delay > 0.0:
				continue
			c.mi.visible = true
		c.t -= delta
		if c.t <= 0.0:
			c.mi.visible = false
			col_pool.append(c.mi)
			cols.remove_at(i)
			continue
		var k: float = 1.0 - c.t / c.max
		var hh: float = c.h * clamp(k / 0.15, 0.02, 1.0)
		var ww: float = lerp(c.w, c.w1, 1.0 - pow(1.0 - k, 2.0))
		c.mi.scale = Vector3(ww, hh, ww)
		c.mi.position.y = c.y0 + hh * 0.5
		var f: float = clamp(k / 0.08, 0.0, 1.0)
		if k > c.hold:
			f *= pow(1.0 - (k - c.hold) / (1.0 - c.hold), 1.4)
		c.m.set_shader_parameter("fade", f)


## Зигзаг-молния от a до b: лента, повёрнутая к камере. width — толщина в метрах.
func zigzag(a: Vector3, b: Vector3, col: Color, width: float, life: float, jitter := 0.45) -> void:
	if zigs.size() >= max_volumes() * 3 / 2 or world == null:
		return
	var d := b - a
	var L := d.length()
	if L < 0.05:
		return
	var camf: Vector3 = -world.cam.global_transform.basis.z
	var side := d.cross(camf)
	if side.length() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized()
	var n: int = clampi(int(L / 0.9) + 3, 4, 10)
	var mi: MeshInstance3D
	var im: ImmediateMesh
	var m: StandardMaterial3D
	if zig_pool.size() > 0:
		mi = zig_pool.pop_back()
		im = mi.mesh
		m = mi.material_override
	else:
		mi = MeshInstance3D.new()
		im = ImmediateMesh.new()
		mi.mesh = im
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.custom_aabb = AABB(Vector3(-200, -20, -200), Vector3(400, 60, 400))
		m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.disable_fog = true
		mi.material_override = m
		add_child(mi)
	m.albedo_color = col
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, m)
	for i in n + 1:
		var q := a.lerp(b, float(i) / n)
		if i > 0 and i < n:
			q += side * randf_range(-jitter, jitter) + Vector3(0, randf_range(-0.12, 0.12), 0)
		var hw: float = width * 0.5 * (1.0 if i > 0 and i < n else 0.5)
		im.surface_add_vertex(q + side * hw)
		im.surface_add_vertex(q - side * hw)
	im.surface_end()
	mi.visible = true
	zigs.append({"mi": mi, "m": m, "t": life, "max": life, "col": col})


## Молния с белой сердцевиной: два слоя.
func bolt3d(a: Vector3, b: Vector3, col: Color, width: float, life: float, jitter := 0.45) -> void:
	zigzag(a, b, col, width * 1.8, life, jitter)
	zigzag(a, b, Color(1, 1, 1), width, life * 0.9, jitter * 0.6)


func update_zigs(delta: float) -> void:
	for i in range(zigs.size() - 1, -1, -1):
		var z: Dictionary = zigs[i]
		z.t -= delta
		if z.t <= 0.0:
			z.mi.visible = false
			zig_pool.append(z.mi)
			zigs.remove_at(i)
			continue
		var f: float = clamp(z.t / z.max, 0.0, 1.0)
		var flick: float = 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.06 + i)
		var c: Color = z.col
		c.a = f * flick
		z.m.albedo_color = c


## Особая отрисовка снарядов умений по герою (метка hk в событии shot). true — отрисовано здесь.
func skill_shot(hk: String, a: Vector2, b: Vector2, col: Color, life: float) -> bool:
	if hk == "stormcaller":
		var A: Vector3 = world.to3(a, 1.3)
		var B: Vector3 = world.to3(b, 1.0)
		bolt3d(A, B, ELEM.stormcaller.c1, 0.22, 0.3)
		sprite("star", B, 0.5, 1.8, ELEM.stormcaller.c1, 0.25, {"spin": 5.0})
		return true
	return false


# Стихия героя: основной цвет и второй (сердцевина или тень). По ней отличаются умения разных героев.
const ELEM := {
	"signal": {"c1": Color(1.0, 0.85, 0.45), "c2": Color(1.0, 0.97, 0.85)},        # свет Маяка
	"smith": {"c1": Color(1.0, 0.55, 0.18), "c2": Color(1.0, 0.85, 0.5)},          # кузня
	"weaver": {"c1": Color(0.5, 0.75, 1.0), "c2": Color(0.85, 0.95, 1.0)},         # мгла и лёд
	"bellringer": {"c1": Color(1.0, 0.82, 0.35), "c2": Color(1.0, 0.95, 0.7)},     # латунь и звук
	"harpooner": {"c1": Color(0.2, 0.75, 0.85), "c2": Color(0.8, 0.12, 0.12)},     # прилив и кровь
	"ashbearer": {"c1": Color(1.0, 0.4, 0.12), "c2": Color(0.3, 0.1, 0.08)},       # огонь и пепел
	"mistblade": {"c1": Color(0.72, 0.5, 1.0), "c2": Color(0.5, 0.35, 0.95)},        # тень
	"houndmaster": {"c1": Color(0.95, 0.62, 0.25), "c2": Color(0.5, 0.32, 0.15)},  # зверь
	"gunner": {"c1": Color(1.0, 0.6, 0.2), "c2": Color(0.5, 0.48, 0.45)},          # порох и дым
	"stormcaller": {"c1": Color(0.55, 0.75, 1.0), "c2": Color(0.95, 0.97, 1.0)},   # гроза
	"lightbearer": {"c1": Color(1.0, 0.9, 0.5), "c2": Color(1.0, 0.98, 0.85)},     # свет с неба
	"sapper": {"c1": Color(1.0, 0.6, 0.2), "c2": Color(0.55, 0.52, 0.48)},          # мины и дым
}


## Подпись каждого умения. p — герой, to — куда пришлось (abilities.last_to), r — радиус/дальность в пикселях игры.
## У каждого героя своя стихия (ELEM): свет, кузня, лёд, звук, прилив, огонь, тень, зверь, порох, гроза.
func on_cast(id: String, p: Vector3, to: Vector3, r: float) -> void:
	var R: float = r / world.S
	var dir := Vector2(to.x - p.x, to.z - p.z)
	var dl := dir.length()
	if dl > 0.001:
		dir /= dl
	var mid := (p + to) * 0.5
	var up := Vector3(0, 1.0, 0)
	match id:
		# --- Сигнальщик: свет Маяка ---
		"flare":
			var c: Color = ELEM.signal.c1
			beam(p, to, c, 0.9, 0.45)
			column(to, 5.0, 0.55, ELEM.signal.c2, 0.5, {"w1": 0.15})
			sprite("flare", to + Vector3(0, 1.2, 0), 1.0, 3.4, c, 0.45)
			burst("sparks", to + up, c, 0.8)
			shake(0.12, p)
		"ricochet":
			sprite("star", to + Vector3(0, 1.1, 0), 0.5, 2.0, Color(1.0, 0.85, 0.45), 0.3, {"spin": 6.0})
			burst("sparks", to + up, Color(1.0, 0.85, 0.4), 0.6)
		"charge":
			sprite("flare", p + Vector3(0, 1.3, 0), 0.6, 2.6, ELEM.signal.c1, 0.45)
			shockwave(p, 1.6, ELEM.signal.c1, 0.4, 0.5)
			burst("embers", p + Vector3(0, 0.9, 0), ELEM.signal.c1, 0.8, 0.5)
		"beam":
			# ульта: Луч Маяка — луч, столб света у цели, выжженный след
			var c: Color = ELEM.signal.c1
			beam(p, to, c, 2.6, 0.9)
			beam(p, to, ELEM.signal.c2, 0.9, 0.7)
			column(to, 9.0, 1.4, c, 0.9, {"w1": 0.3, "hold": 0.4})
			column(p, 6.0, 0.9, ELEM.signal.c2, 0.7, {"w1": 0.2})
			sprite("scorch", mid + Vector3(0, 0.06, 0), 1.6, 2.2, Color(1.0, 0.5, 0.15), 1.6, {"dir": dir, "len": dl, "hold": 0.3, "boost": 0.9})
			sprite("rays", p + Vector3(0, 1.4, 0), 1.0, 5.0, c, 0.6, {"spin": 1.5})
			for k in 4:
				burst("embers", p.lerp(to, (k + 0.5) / 4.0) + Vector3(0, 0.6, 0), c, 0.7, 0.6)
			shake(0.55, p)
			punch(5.0, p)
			screen_flash(c, 0.17, p)
		# --- Ковальщица: кузня ---
		"hammer":
			var c: Color = ELEM.smith.c1
			shockwave(p, R * 1.1, c, 0.5, 0.9)
			ground_wave(p, R, c)
			burst("shards", p + Vector3(0, 0.4, 0), ELEM.smith.c2, 1.2, R * 0.4)
			burst("debris", p + Vector3(0, 0.2, 0), Color(0.45, 0.38, 0.35), 1.0, R * 0.5)
			shake(0.3, p)
		"throw":
			var c: Color = ELEM.smith.c1
			beam(p, to, ELEM.smith.c2, 0.5, 0.3)
			shockwave(to, 2.2, c, 0.4, 0.7)
			burst("shards", to + up, ELEM.smith.c2, 1.2, 0.6)
			burst("sparks", to + up, c, 1.0, 1.0)
			sprite("fire", to + up, 0.8, 3.0, c, 0.4)
			shake(0.2, to)
		"avatar":
			# ульта: Раскалённый доспех — столбы пламени вокруг, руна, волна, искры
			var c: Color = ELEM.smith.c1
			sprite("rune", p + Vector3(0, 0.1, 0), R * 2.4, R * 2.2, c, 1.6, {"flat": true, "spin": 0.8, "hold": 0.5, "boost": 0.8})
			shockwave(p, R * 1.6, ELEM.smith.c2, 0.6, 1.1)
			for k in 4:
				var a := TAU * k / 4.0 + 0.4
				column(p + Vector3(cos(a), 0, sin(a)) * R * 0.9, 3.5, 0.45, c, 1.1, {"w1": 0.12, "delay": k * 0.05})
			burst("shards", p + Vector3(0, 0.6, 0), ELEM.smith.c2, 2.0, 0.6)
			burst("embers", p + Vector3(0, 0.4, 0), c, 1.6, R * 0.6)
			shake(0.7, p)
			punch(6.0, p)
			screen_flash(c, 0.18, p)
		# --- Ткач Тумана: мгла и лёд ---
		"veil":
			var c: Color = ELEM.weaver.c1
			sprite("swirl", to + Vector3(0, 0.1, 0), R * 0.6, R * 2.4, c, 0.9, {"flat": true, "spin": 2.5})
			column(to, 2.6, R * 0.5, c, 1.0, {"w1": R * 0.9, "soft": 0.7, "scroll": 0.4, "boost": 0.8})
			burst("smoke", to + Vector3(0, 0.4, 0), Color(0.55, 0.65, 0.85), 0.8, R * 0.5)
			burst("shards", to + Vector3(0, 0.3, 0), ELEM.weaver.c2, 0.8, R * 0.5)
		"thrall":
			var c: Color = ELEM.weaver.c1
			sprite("rune", to + Vector3(0, 0.1, 0), R * 0.8, R * 2.2, c, 1.2, {"flat": true, "spin": -1.5, "hold": 0.4})
			column(to, 4.0, 0.6, ELEM.weaver.c2, 1.0, {"w1": 0.15, "scroll": 0.5})
			burst("motes", to + Vector3(0, 0.5, 0), c, 1.0, R * 0.6)
		"calm":
			# ульта: Штиль — кольцо ледяных шипов и широкая холодная волна
			var c: Color = ELEM.weaver.c1
			shockwave(p, 13.0, c, 1.0, 1.4)
			sprite("halo", p + Vector3(0, 0.12, 0), 2.0, 26.0, c, 1.1, {"flat": true, "boost": 0.7})
			sprite("halo", p + Vector3(0, 0.12, 0), 1.0, 16.0, ELEM.weaver.c2, 0.9, {"flat": true, "boost": 0.7, "delay": 0.15})
			var nsp := 5 if mobile else 8
			for k in nsp:
				var a := TAU * k / nsp
				column(p + Vector3(cos(a), 0, sin(a)) * 4.5, 4.5, 0.5, ELEM.weaver.c2, 1.2, {"w1": 0.1, "delay": 0.1 + k * 0.03, "boost": 1.6})
			burst("shards", p + Vector3(0, 0.8, 0), ELEM.weaver.c2, 2.0, 3.0)
			burst("motes", p + Vector3(0, 0.8, 0), c, 2.0, 2.5)
			shake(0.45, p)
			punch(4.0, p)
			screen_flash(c, 0.18, p)
		# --- Звонарь: латунь и звук ---
		"soundwave":
			var c: Color = ELEM.bellringer.c1
			for k in 3:
				sprite("slash", p + Vector3(dir.x, 0, dir.y) * (0.8 + k * 1.6) + Vector3(0, 0.9, 0), 1.2 + k * 0.9, 2.6 + k * 1.4,
					c, 0.4, {"dir": -dir.orthogonal(), "len": 1.6 + k * 1.2, "delay": k * 0.07, "boost": 1.4})
			shockwave(p + Vector3(dir.x, 0, dir.y) * 1.2, 2.4, ELEM.bellringer.c2, 0.35, 0.6)
			shake(0.12, p)
		"bell":
			var c: Color = ELEM.bellringer.c1
			for k in 3:
				sprite("halo", to + Vector3(0, 0.1, 0), R * 0.3, R * 2.2, c, 0.7, {"flat": true, "boost": 0.8, "delay": k * 0.18})
			column(to, 5.0, 0.4, ELEM.bellringer.c2, 0.8, {"w1": 0.1})
			sprite("flare", to + Vector3(0, 2.4, 0), 0.8, 3.0, c, 0.5)
			burst("motes", to + Vector3(0, 1.2, 0), c, 0.8, R * 0.4)
		"alarm":
			# ульта: Набат — три кольца и четыре латунных столба по сторонам света
			var c: Color = ELEM.bellringer.c1
			for k in 3:
				sprite("halo", p + Vector3(0, 0.12, 0), 1.0, R * 2.4, c, 0.9, {"flat": true, "boost": 0.8, "delay": k * 0.22})
				shockwave(p, R * 1.1, c, 0.8, 0.8)
			for k in 4:
				var a := TAU * k / 4.0 + PI / 4.0
				column(p + Vector3(cos(a), 0, sin(a)) * R * 0.7, 6.0, 0.5, ELEM.bellringer.c2, 0.9, {"w1": 0.15, "delay": 0.15 + k * 0.08})
			sprite("rays", p + Vector3(0, 1.6, 0), 1.0, 6.0, c, 0.7, {"spin": 2.0})
			burst("motes", p + Vector3(0, 1.0, 0), c, 1.6, 1.5)
			shake(0.5, p)
			punch(4.0, p)
			screen_flash(c, 0.13, p)
		# --- Гарпунёр: прилив и кровь ---
		"harpoon":
			var c: Color = ELEM.harpooner.c1
			beam(p, to, c, 0.5, 0.35)
			sprite("star", to + up, 0.6, 2.4, ELEM.signal.c2, 0.3)
			shockwave(to, 2.0, c, 0.4, 0.8)
			burst("motes", to + up, c, 1.0, 0.5)
			burst("blood", to + up, Color(0.55, 0.05, 0.08), 1.0)
			shake(0.15, to)
		"cleave":
			var c: Color = ELEM.harpooner.c1
			sprite("twirl", p + Vector3(0, 0.7, 0), R * 1.2, R * 2.4, c, 0.35, {"flat": true, "spin": -14.0, "boost": 1.8})
			shockwave(p, R * 1.3, c, 0.45, 0.8)
			burst("motes", p + Vector3(0, 0.9, 0), c, 1.2, R * 0.6)
			burst("blood", p + Vector3(0, 0.9, 0), Color(0.55, 0.05, 0.08), 1.4, R * 0.6)
			shake(0.2, p)
		"final":
			# ульта: Последний удар — крест, багровый столб, кровь
			var red: Color = ELEM.harpooner.c2
			sprite("claws", to + Vector3(0, 1.2, 0), 1.0, 4.2, red, 0.55, {"rot": 0.6, "boost": 2.2, "hold": 0.3})
			sprite("claws", to + Vector3(0, 1.2, 0), 1.0, 4.2, red, 0.55, {"rot": -0.9, "boost": 2.2, "hold": 0.3, "delay": 0.08})
			column(to, 7.0, 0.9, red, 0.8, {"w1": 0.25, "hold": 0.35})
			shockwave(to, 3.5, red, 0.5, 0.9)
			sprite("scorch", to + Vector3(0, 0.08, 0), 1.0, 4.5, Color(0.9, 0.15, 0.1), 1.4, {"flat": true, "hold": 0.4, "boost": 1.0})
			burst("blood", to + up, Color(0.55, 0.04, 0.06), 2.2, 0.5)
			burst("sparks", to + up, Color(1.0, 0.35, 0.25), 1.0)
			shake(0.6, to)
			punch(6.0, to)
			screen_flash(red, 0.18, to)
		# --- Пеплоносец: огонь и пепел ---
		"puddle":
			var c: Color = ELEM.ashbearer.c1
			sprite("scorch", to + Vector3(0, 0.06, 0), R * 1.0, R * 2.4, c, 0.9, {"flat": true})
			column(to, 3.2, R * 0.5, c, 0.9, {"w1": R * 0.2, "scroll": 2.0, "boost": 1.6})
			burst("embers", to + Vector3(0, 0.3, 0), c, 1.0, R * 0.6)
			burst("smoke", to + Vector3(0, 0.6, 0), ELEM.ashbearer.c2, 0.6, R * 0.4)
		"ash_shell":
			var c: Color = ELEM.ashbearer.c1
			for k in 3:
				var dd := dir.rotated((k - 1) * 0.4)
				var tp := p + Vector3(dd.x, 0, dd.y) * dl * 0.85
				sprite("fire", tp + Vector3(0, 0.9, 0), 0.6, 2.6, c, 0.45, {"delay": k * 0.05})
				column(tp, 2.4, 0.35, c, 0.5, {"w1": 0.1, "delay": k * 0.05, "scroll": 2.0})
				burst("embers", tp + Vector3(0, 0.8, 0), c, 0.5, 0.5)
			shake(0.15, p)
		"ash_rain":
			var c: Color = ELEM.ashbearer.c1
			sprite("rune", to + Vector3(0, 0.1, 0), R * 0.6, R * 2.2, c, 1.4, {"flat": true, "spin": 0.6, "hold": 0.4})
			shockwave(to, R * 1.2, c, 0.7, 1.0)
			for k in 5:
				var a := randf() * TAU
				var rr := randf() * R * 0.8
				column(to + Vector3(cos(a), 0, sin(a)) * rr, 5.0, 0.3, c, 0.7, {"w1": 0.08, "delay": k * 0.1, "scroll": 3.0})
			sprite("rays", to + Vector3(0, 1.2, 0), 1.0, 6.0, c, 0.5)
			burst("embers", to + Vector3(0, 0.5, 0), c, 2.0, R * 0.8)
			burst("smoke", to + Vector3(0, 1.0, 0), ELEM.ashbearer.c2, 1.4, R * 0.7)
			shake(0.5, to)
			punch(4.0, to)
			screen_flash(c, 0.15, to)
		# --- Мглорез: тень ---
		"whirl":
			var c: Color = ELEM.mistblade.c1
			sprite("twirl", p + Vector3(0, 0.8, 0), R * 1.4, R * 2.4, c, 0.6, {"flat": true, "spin": -16.0, "boost": 1.6, "hold": 0.3})
			sprite("smoke", p + Vector3(0, 0.8, 0), R * 1.2, R * 2.8, ELEM.mistblade.c2, 0.7, {"boost": 0.8})
			burst("shards", p + Vector3(0, 0.9, 0), c, 1.0, R * 0.5)
			shake(0.15, p)
		"mist_step":
			var c: Color = ELEM.mistblade.c1
			sprite("smoke", p + Vector3(0, 0.9, 0), 1.0, 3.6, ELEM.mistblade.c2, 0.8, {"boost": 1.8})
			sprite("flare", p + Vector3(0, 1.0, 0), 0.6, 3.0, c, 0.45, {"boost": 2.2})
			column(p, 4.0, 0.7, c, 0.7, {"w1": 0.1, "boost": 3.0})
			sprite("star", p + Vector3(0, 1.0, 0), 0.5, 2.4, Color(1, 1, 1), 0.35, {"spin": 5.0})
			burst("shards", p + Vector3(0, 0.6, 0), c, 1.2, 0.5)
			burst("motes", p + Vector3(0, 0.5, 0), ELEM.mistblade.c2, 1.2, 0.7)
		"twins":
			# ульта: две тени выходят из Мглы
			var c: Color = ELEM.mistblade.c1
			sprite("swirl", p + Vector3(0, 0.1, 0), 1.0, 6.0, c, 1.1, {"flat": true, "spin": 3.0, "hold": 0.3, "boost": 2.2})
			sprite("rune", p + Vector3(0, 0.1, 0), 3.0, 5.0, ELEM.mistblade.c2, 1.2, {"flat": true, "spin": -1.5, "hold": 0.5, "boost": 1.6})
			shockwave(p, 5.0, c, 0.7, 1.2)
			for k in 3:
				var a := TAU * k / 3.0
				column(p + Vector3(cos(a), 0, sin(a)) * 1.8, 5.0, 0.55, c, 1.1, {"w1": 0.15, "delay": k * 0.1, "boost": 3.0})
			sprite("rays", p + Vector3(0, 1.2, 0), 1.0, 5.0, c, 0.5)
			burst("shards", p + Vector3(0, 0.8, 0), c, 1.8, 1.2)
			burst("smoke", p + Vector3(0, 0.8, 0), ELEM.mistblade.c2, 1.8, 1.2)
			shake(0.35, p)
			punch(3.0, p)
			screen_flash(c, 0.12, p)
		# --- Псарь Маяка: зверь ---
		"pack":
			var c: Color = ELEM.houndmaster.c1
			sprite("rune", p + Vector3(0, 0.1, 0), 1.0, 3.6, c, 0.9, {"flat": true, "spin": 1.5})
			sprite("claws", p + Vector3(0, 0.9, 0), 0.8, 2.8, c, 0.5, {"rot": 0.5, "boost": 1.8})
			burst("debris", p + Vector3(0, 0.2, 0), ELEM.houndmaster.c2, 1.0, 0.9)
		"roar":
			var c: Color = ELEM.houndmaster.c1
			for k in 3:
				sprite("halo", p + Vector3(0, 0.12, 0), 1.0, R * 2.2, c, 0.6, {"flat": true, "boost": 0.9, "delay": k * 0.12})
			shockwave(p, R * 1.2, c, 0.6, 1.0)
			sprite("rays", p + Vector3(0, 1.6, 0), 0.6, 3.5, c, 0.4)
			burst("debris", p + Vector3(0, 0.3, 0), ELEM.houndmaster.c2, 1.2, R * 0.5)
			shake(0.15, p)
		"eagle":
			# ульта: орёл падает с неба по световому столбу
			var c: Color = ELEM.houndmaster.c1
			column(p, 10.0, 1.0, Color(1.0, 0.9, 0.7), 0.8, {"w1": 0.3, "hold": 0.35})
			sprite("flare", p + Vector3(0, 4.0, 0), 1.0, 5.0, Color(1.0, 0.9, 0.7), 0.6)
			shockwave(p, 4.5, c, 0.7, 1.0)
			sprite("halo", p + Vector3(0, 0.12, 0), 1.0, 7.0, c, 0.8, {"flat": true, "boost": 0.9})
			burst("motes", p + Vector3(0, 2.5, 0), Color(1.0, 0.9, 0.7), 1.6, 1.0)
			burst("debris", p + Vector3(0, 0.3, 0), ELEM.houndmaster.c2, 1.2, 1.2)
			shake(0.35, p)
			punch(3.0, p)
		# --- Пушкарь бастиона: порох и дым ---
		"shell":
			var c: Color = ELEM.gunner.c1
			beam(p, to, Color(0.9, 0.55, 0.25), 0.5, 0.3)
			sprite("flare", p + Vector3(0, 1.3, 0), 0.8, 3.0, c, 0.25)
			burst("smoke", p + Vector3(0, 1.3, 0), ELEM.gunner.c2, 1.0, 0.3)
			shockwave(to, 3.0, c, 0.4, 0.9)
			sprite("fire", to + up, 0.8, 3.4, c, 0.45)
			column(to, 4.0, 0.7, c, 0.5, {"w1": 0.2, "scroll": 2.5})
			burst("debris", to + Vector3(0, 0.3, 0), Color(0.4, 0.36, 0.34), 1.2, 0.6)
			burst("shards", to + up, c, 0.8, 0.5)
			shake(0.3, to)
		"grapeshot":
			var c: Color = ELEM.gunner.c1
			ground_wave(p, R, c)
			shockwave(p, R * 1.1, c, 0.4, 0.7)
			burst("sparks", p + up, c, 1.6, R * 0.6)
			burst("smoke", p + up, ELEM.gunner.c2, 1.2, R * 0.5)
			shake(0.25, p)
		"barrage":
			var c: Color = ELEM.gunner.c1
			sprite("rune", to + Vector3(0, 0.1, 0), R * 0.6, R * 2.2, c, 2.2, {"flat": true, "spin": 0.5, "hold": 0.6})
			sprite("flare", p + Vector3(0, 1.4, 0), 1.0, 3.5, c, 0.4)
			burst("smoke", p + Vector3(0, 1.4, 0), ELEM.gunner.c2, 1.8, 0.6)
			punch(3.0, p)
		# --- Светоносица: свет с неба ---
		"pillar":
			var c: Color = ELEM.lightbearer.c1
			sprite("rays", p + Vector3(0, 1.4, 0), 1.0, 4.0, c, 0.5)
			burst("heal", p + Vector3(0, 0.6, 0), c, 1.2, 0.8)
		"sunbeam":
			var c: Color = ELEM.lightbearer.c1
			sprite("flare", p + Vector3(0, 1.3, 0), 0.6, 2.4, c, 0.4)
		"ascension":
			var c: Color = ELEM.lightbearer.c1
			column(p, 14.0, 1.2, ELEM.lightbearer.c2, 0.8, {"w1": 0.3, "hold": 0.4, "boost": 2.0})
			shockwave(p, R, c, 0.7, 1.0)
			sprite("halo", p + Vector3(0, 0.1, 0), 1.0, max(R * 2.2, 3.0), c, 0.7, {"flat": true, "boost": 1.2})
			screen_flash(c, 0.1, p)
			shake(0.15, p)
		# --- Минёр: мины и дым ---
		"mine", "minefield":
			var c: Color = ELEM.sapper.c1
			sprite("star", to + Vector3(0, 0.8, 0), 0.5, 1.6, c, 0.3, {"spin": 4.0})
			burst("smoke", to + Vector3(0, 0.4, 0), ELEM.sapper.c2, 0.5, R * 0.3 if id == "minefield" else 0.3)
			if id == "minefield":
				shockwave(to, R, c, 0.6, 0.6)
		"smoke":
			burst("smoke", to + Vector3(0, 0.6, 0), ELEM.sapper.c2, 3.0, 1.4)
			shockwave(to, R, ELEM.sapper.c2, 0.5, 0.5)
		# --- Громоотводчица: гроза ---
		"chain_lightning":
			var c: Color = ELEM.stormcaller.c1
			bolt3d(p + up, to + up, c, 0.16, 0.3)
			sprite("star", to + Vector3(0, 1.1, 0), 0.8, 2.4, c, 0.3, {"spin": 4.0})
			burst("sparks", to + up, c, 0.7)
		"strike":
			var c: Color = ELEM.stormcaller.c1
			bolt3d(to + Vector3(0.6, 9.0, 0.3), to, c, 0.2, 0.3, 0.7)
			column(to, 9.0, 0.5, ELEM.stormcaller.c2, 0.3, {"w1": 0.15, "hold": 0.3, "boost": 1.8})
			shockwave(to, 2.4, c, 0.35, 0.6)
			sprite("rays", to + up, 0.6, 3.0, c, 0.35)
		"rod":
			# ульта: Громоотвод — дуга к цели, молнии с неба, ослепительная вспышка
			var c: Color = ELEM.stormcaller.c1
			bolt3d(p + Vector3(0, 1.4, 0), to + up, c, 0.26, 0.6, 0.6)
			for k in 3:
				var o := Vector3(randf_range(-2.5, 2.5), 0, randf_range(-2.5, 2.5))
				bolt3d(p + o + Vector3(0.5, 10.0, 0), p + o, c, 0.18, 0.35 + k * 0.1, 0.8)
			column(p, 10.0, 0.9, ELEM.stormcaller.c2, 0.45, {"w1": 0.2, "hold": 0.3, "boost": 1.8})
			shockwave(p, 4.0, c, 0.6, 1.0)
			sprite("lightning", p + Vector3(0, 2.4, 0), 1.0, 4.0, ELEM.stormcaller.c2, 0.5, {"boost": 2.0})
			shake(0.3, p)
			punch(3.0, p)
			screen_flash(c, 0.12, p)


## Молния с неба (Удар молнии, Ярость небес): столб, вспышка, искры.
func on_bolt_strike(p: Vector3, R: float) -> void:
	var c: Color = ELEM.stormcaller.c1
	bolt3d(p + Vector3(0.5, 9.0, 0.2), p, c, 0.28, 0.28, 0.7)
	sprite("halo", p + Vector3(0, 0.1, 0), 0.5, max(R * 2.4, 1.5), c, 0.35, {"flat": true, "boost": 0.8})
	burst("sparks", p + Vector3(0, 0.6, 0), ELEM.stormcaller.c2, 0.6, 0.4)
	shake(0.1 + R * 0.05, p)


## Огненный вал: одно ядро упало.
func on_shell(p: Vector3) -> void:
	var c: Color = ELEM.gunner.c1
	sprite("fire", p + Vector3(0, 0.6, 0), 0.6, 2.4, c, 0.35)
	column(p, 3.0, 0.5, c, 0.4, {"w1": 0.15, "scroll": 2.5})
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
## Столп света с неба на героя (Светоносица): колонна, кольцо, плюсики.
func on_pillar(p: Vector3, k: float) -> void:
	var c: Color = ELEM.lightbearer.c1
	column(p, 12.0, 0.9 * k, ELEM.lightbearer.c2, 0.7, {"w1": 0.2, "hold": 0.3, "boost": 1.8})
	shockwave(p, 2.4 * k, c, 0.5, 0.6)
	sprite("halo", p + Vector3(0, 0.1, 0), 0.5, 3.0 * k, c, 0.6, {"flat": true, "boost": 1.2})
	burst("heal", p + Vector3(0, 0.4, 0), c, 1.0 * k, 0.6)
	for i in 2:
		sprite("plus", p + Vector3(randf_range(-0.6, 0.6), 1.6 + i * 0.4, randf_range(-0.4, 0.4)), 0.5, 0.85, Color(1.0, 0.95, 0.6), 0.9, {"rise": 1.6, "hold": 0.45, "boost": 2.0, "delay": i * 0.15})


## Луч света (Луч рассвета, лучи Вознесения).
func on_lbeam(a: Vector3, b: Vector3, w: float) -> void:
	beam(a + Vector3(0, 1.2, 0), b, ELEM.lightbearer.c1, max(w / world.S * 0.5, 0.5), 0.16)
	burst("sparks", b, ELEM.lightbearer.c2, 0.2, 0.3)


## Взрыв мины.
func on_boom(p: Vector3, R: float) -> void:
	var c: Color = ELEM.sapper.c1
	shockwave(p, R / world.S * 1.1, c, 0.35, 0.6)
	burst("embers", p + Vector3(0, 0.5, 0), c, 1.2, 0.5)
	burst("smoke", p + Vector3(0, 0.5, 0), ELEM.sapper.c2, 0.8, 0.5)
	shake(0.08, p)


func heal_pulse(p: Vector3, first: bool) -> void:
	var c := Color(0.45, 1.0, 0.5)
	burst("heal", p + Vector3(0, 0.4, 0), c.lerp(Color(1.0, 0.9, 0.5), randf() * 0.4), 1.0, 0.6)
	sprite("halo", p + Vector3(0, 0.08, 0), 1.0, 3.2 if first else 2.4, c, 0.8, {"flat": true, "boost": 1.4 if first else 1.0})
	# плюсики поднимаются над героем — читается как «лечит» даже мельком
	for k in 2 if first else 1:
		sprite("plus", p + Vector3(randf_range(-0.6, 0.6), 1.6 + k * 0.4, randf_range(-0.4, 0.4)), 0.5, 0.85, Color(0.5, 1.0, 0.55), 0.9, {"rise": 1.6, "hold": 0.45, "boost": 2.0, "delay": k * 0.15})


## Сердечки над парой героев: 4 штуки плывут вверх и чуть в стороны.
func hearts(p: Vector3) -> void:
	for k in 4:
		var c := Color(1.0, 0.25, 0.45).lerp(Color(1.0, 0.5, 0.65), randf())
		sprite("heart", p + Vector3(randf_range(-0.7, 0.7), 1.8 + k * 0.1, randf_range(-0.3, 0.3)), 0.3, randf_range(0.4, 0.6), c, 1.8, {"rise": 1.8, "hold": 0.8, "boost": 0.9, "delay": k * 0.18})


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
	for c in cols:
		c.mi.visible = false
		col_pool.append(c.mi)
	cols.clear()
	for z in zigs:
		z.mi.visible = false
		zig_pool.append(z.mi)
	zigs.clear()
	trauma = 0.0
	fov_kick = 0.0
	flash_a = 0.0
	flash_rect.visible = false
