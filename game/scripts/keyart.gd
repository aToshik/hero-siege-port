extends Node
## Ключевой арт для экрана загрузки и главного меню: четыре Смотрителя плечом к плечу на площади,
## за спиной Маяк, вокруг Мгла. Собирается из настоящего мира игры (world3d) и моделей героев.
## Запуск: godot --path game --resolution 2560x1440 -- --keyart=out.png [--keyart-heroes=a,b,c,d]
## Готовый кадр лежит в assets/ui/keyart.jpg (меню) и web/keyart.jpg (страница загрузки).

const HEROES := ["harpooner", "bellringer", "signal", "weaver"]
const POSES := {"harpooner": ["Idle", 0.4], "bellringer": ["Idle", 1.1], "signal": ["Idle", 0.2], "weaver": ["Idle", 0.8]}
const TURN := {"harpooner": 0.4}   # секира не лезет в кадр рукоятью вперёд
## Кадр: герои левее центра, Маяк справа за ними (справа в меню колонка кнопок, на загрузке — воздух)
@export var group_side := 3.0      # насколько строй левее Маяка (м)
@export var cam_back := 14.0
@export var cam_h := 2.4
@export var fov := 30.0

var main
var out := ""
var keys: Array = HEROES
var frames := 0
var cam: Camera3D
var mists: Array = []
var live := false            # живое меню (dev): анимации идут, луч вращается, камера плывёт, летят искры
var anims: Array = []
var warm_light: OmniLight3D
var cam_base := Vector3.ZERO
var cam_look := Vector3.ZERO
var t := 0.0
var last_t := 0.0
var flash := 0.0
var next_flash := 4.0
var embers: CPUParticles3D


func setup() -> void:
	var world = main.world
	var game = main.game
	if not live:
		Engine.time_scale = 0.0
	main.hud.visible = false
	if main.overlay:
		main.overlay.visible = false
	for v in world.hero_vis.values():
		v.node.visible = false
	if world.gore:
		world.gore.visible = false
	var lh: Vector3 = world.to3(game.LH)
	# Четверо на площади между Маяком и восточным мостом, лицом к зрителю
	var front := Vector3(1, 0, 0)
	var side := Vector3(0, 0, 1)
	var base := lh + front * 7.2 + side * group_side
	var n := keys.size()
	for i in n:
		var key: String = keys[i]
		var hc: Dictionary = HeroModels.get_cfg(key)
		var node: Node3D = world.scene(hc.scene)
		node.scale = Vector3.ONE * hc.scale * 1.05
		HeroModels.dress(node, hc)
		world.add_child(node)
		var off: float = ((n - 1) / 2.0 - i) * 1.6
		var arc: float = absf(i - (n - 1) / 2.0)
		node.position = base + side * off - front * arc * 0.35
		node.rotation.y = PI / 2 + 0.12 - off * 0.06 + float(TURN.get(key, 0.0))   # к камере, чуть внутрь строя
		var ap := node.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var pose: Array = POSES.get(key, ["Idle", 0.5])
		if ap and ap.has_animation(pose[0]):
			ap.play(pose[0])
			ap.seek(pose[1], true)
			ap.pause()
			if live:
				ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
				anims.append(ap)
	# Тёплый контровой от Маяка и холодная заливка спереди: силуэты читаются на тёмной Мгле
	var warm := OmniLight3D.new()
	warm.light_color = Color(1.0, 0.62, 0.3)
	warm.light_energy = 4.0
	warm.omni_range = 14
	warm.position = base - front * 3.5 + Vector3(0, 4.0, 0)
	world.add_child(warm)
	warm_light = warm
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.62, 0.68, 1.0)
	fill.light_energy = 0.55
	fill.rotation_degrees = Vector3(-18, 90 + 25, 0)
	world.add_child(fill)
	var env: Environment = world.env
	# Небо сумерек: тёмный зенит, у горизонта фиолетовое свечение Мглы; туман того же цвета
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.03, 0.03, 0.08)
	sm.sky_horizon_color = Color(0.3, 0.16, 0.42)
	sm.ground_horizon_color = Color(0.3, 0.16, 0.42)
	sm.ground_bottom_color = Color(0.08, 0.04, 0.14)
	sm.sky_curve = 0.12
	sm.sun_angle_max = 0.0
	sm.sky_energy_multiplier = 1.0
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.fog_light_color = Color(0.2, 0.11, 0.3)
	env.fog_density = 0.017 if live else 0.016
	if live:
		sm.sky_top_color = Color(0.01, 0.01, 0.04)
		sm.sky_horizon_color = Color(0.42, 0.12, 0.3)
		env.fog_light_color = Color(0.28, 0.08, 0.22)
	env.fog_sky_affect = 0.0
	if world.spellfx:
		world.spellfx.visible = false
	env.tonemap_exposure = 1.05
	env.ambient_light_energy = 0.55
	world.beam_pivot.rotation.y = 0.55
	cam = Camera3D.new()
	cam.fov = fov
	cam.far = 400
	world.add_child(cam)
	if live:
		cam_back = 10.0
		cam_h = 0.7
		fov = 42.0
		cam.fov = fov
	var look := lh + front * 4.0 + side * (group_side * 0.25) + Vector3(0, 3.6, 0)
	cam.position = base + front * cam_back + side * (group_side * -0.3) + Vector3(0, cam_h, 0)
	if live:
		look.y = 4.6   # снизу вверх: Маяк нависает над строем
	cam.look_at(look, Vector3.UP)
	cam.make_current()
	cam_base = cam.position
	cam_look = look
	if live:
		add_embers(world, lh)
	add_creatures(world, lh, base, front, side)
	add_mist(world, lh, base, front, side)
	for mi in mists:
		var to: Vector3 = cam.position - mi.position
		mi.rotation.y = atan2(to.x, to.z)
	var vp := get_viewport()
	if not live:
		vp.scaling_3d_scale = 1.0
		vp.msaa_3d = Viewport.MSAA_4X


const MIST_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec4 col : source_color = vec4(0.32, 0.18, 0.46, 0.6);
uniform vec2 shift = vec2(0.0);
void fragment() {
	vec2 c = UV - 0.5;
	float r = length(c * vec2(2.0, 2.6));
	float n = texture(noise_tex, UV * 0.55 + shift).r * 0.65 + texture(noise_tex, UV * 1.3 - shift).r * 0.35;
	float a = clamp(1.0 - r, 0.0, 1.0) * mix(0.3, 1.0, smoothstep(0.2, 0.65, n));
	ALBEDO = mix(col.rgb, col.rgb * 1.7 + vec3(0.05), smoothstep(0.55, 0.8, n));
	ALPHA = a * col.a;
}
"""

## Твари выходят из Мглы справа, за Маяком: тёмные, с фиолетовой каймой
func add_creatures(world, lh: Vector3, base: Vector3, front: Vector3, side: Vector3) -> void:
	var list := [["melee", -6.0, -2.5], ["ranged", -8.0, -4.5], ["wave", -7.0, -6.5], ["melee", -10.0, -3.0], ["herald", -9.5, -8.5], ["ranged", -11.5, -6.0], ["melee", -13.0, -1.5], ["melee", -14.0, -4.5], ["wave", -15.0, -7.5], ["melee", -16.0, -2.5]]
	for i in list.size():
		var c: Array = list[i]
		var v: Dictionary = world.spawn_unit_visual({"kind": c[0], "pos": Vector2.ZERO, "cd_left": 0.0, "variant": 0})
		var n: Node3D = v.node
		n.position = lh + side * c[1] + front * c[2]
		var to: Vector3 = base - n.position
		n.rotation.y = atan2(to.x, to.z)
		world.set_overlay(n, world.rim_mat)
		if live:
			add_eyes(n)
		var ap: AnimationPlayer = v.anim
		if ap:
			ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
			ap.play(v.cfg.move)
			ap.seek(0.3 * i, true)
			ap.pause()
			if live:
				ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
				anims.append(ap)


## Клубы Мглы: за строем у края острова, над обрывом и по углам кадра. Плоские облака с шумом, всегда к камере.
func add_mist(world, lh: Vector3, base: Vector3, front: Vector3, side: Vector3) -> void:
	var sh := Shader.new()
	sh.code = MIST_CODE
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var spots := []
	# дальний пояс за Маяком и по бокам (край острова и обрыв)
	for i in 26:
		var a := rng.randf_range(-1.25, 1.25)
		var d := rng.randf_range(16.0, 30.0)
		spots.append([lh + (-front * cos(a) + side * sin(a)) * d + Vector3(0, rng.randf_range(1.0, 3.2), 0), rng.randf_range(9.0, 16.0), rng.randf_range(0.5, 0.8)])
	# Мгла вокруг тварей справа
	for i in 6:
		spots.append([lh + side * rng.randf_range(-6.0, -13.0) + front * rng.randf_range(-10.0, -3.0) + Vector3(0, rng.randf_range(0.6, 1.6), 0), rng.randf_range(6.0, 9.0), rng.randf_range(0.45, 0.6)])
	# ближние клубы у краёв кадра, низко, чтобы не закрывать лица
	for k in [[1.0, 7.5], [1.0, 10.0], [-1.0, 8.5], [-1.0, 12.0]]:
		spots.append([base + side * (k[0] * k[1]) + front * rng.randf_range(1.0, 5.0) + Vector3(0, 0.9, 0), rng.randf_range(6.0, 9.0), 0.55])
	# низкий слой у ног строя
	for i in 5:
		spots.append([base + side * (6.0 - i * 3.2) + front * rng.randf_range(1.5, 3.0) + Vector3(0, 0.5, 0), rng.randf_range(7.0, 9.0), 0.32])
	for sp in spots:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(sp[1], sp[1] * 0.55)
		mi.mesh = q
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("noise_tex", world.mist_noise())
		m.set_shader_parameter("shift", Vector2(rng.randf(), rng.randf()))
		m.set_shader_parameter("col", Color(0.3 + rng.randf() * 0.08, 0.16, 0.44 + rng.randf() * 0.08, sp[2]))
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(mi)
		mi.position = sp[0]
		mists.append(mi)


## Красные глаза тварей в темноте: сразу читается угроза
func add_eyes(n: Node3D) -> void:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.18, 0.12)
	for dx in [-0.12, 0.12]:
		var mi := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.06
		sp.height = 0.12
		sp.radial_segments = 6
		sp.rings = 3
		mi.mesh = sp
		mi.material_override = m
		mi.position = Vector3(dx, 1.15, 0.28)
		n.add_child(mi)


## Искры и пепел поднимаются от площади к небу: один излучатель на 40 частиц, дёшево для телефона
func add_embers(world, lh: Vector3) -> void:
	embers = CPUParticles3D.new()
	embers.amount = 40
	embers.lifetime = 7.0
	embers.preprocess = 7.0
	embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	embers.emission_box_extents = Vector3(9, 0.2, 9)
	embers.direction = Vector3(0.2, 1, 0.1)
	embers.spread = 20.0
	embers.gravity = Vector3.ZERO
	embers.initial_velocity_min = 0.5
	embers.initial_velocity_max = 1.3
	embers.scale_amount_min = 0.5
	embers.scale_amount_max = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(0.07, 0.07)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Color(1.0, 0.62, 0.25)
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	q.material = m
	embers.mesh = q
	embers.position = lh + Vector3(3, 0.2, 0)
	world.add_child(embers)


func live_tick(dt: float) -> void:
	t += dt
	var world = main.world
	for ap in anims:
		if is_instance_valid(ap):
			ap.advance(dt)
	if is_instance_valid(world.beam_pivot):
		world.beam_pivot.rotation.y = 0.55 + t * 0.5
	if cam:
		# медленный дрейф камеры, как дыхание
		cam.position = cam_base + Vector3(sin(t * 0.25) * 0.25 + 1.1, sin(t * 0.4) * 0.12, cos(t * 0.2) * 0.3)
		cam.look_at(cam_look, Vector3.UP)
	# редкая вспышка грозы над Мглой: небо и туман на миг светлеют
	flash = maxf(flash - dt * 3.0, 0.0)
	next_flash -= dt
	if next_flash <= 0.0:
		flash = 1.0
		next_flash = randf_range(5.0, 11.0)
	var envx: Environment = world.env
	envx.ambient_light_energy = 0.55 + flash * 1.6
	if warm_light:
		warm_light.light_energy = 4.0 + sin(t * 9.0) * 0.35 + sin(t * 23.0) * 0.2
	for mi in mists:
		var m: ShaderMaterial = mi.material_override
		var sh: Vector2 = m.get_shader_parameter("shift")
		m.set_shader_parameter("shift", sh + Vector2(0.004, 0.0015) * dt * 6.0)


func _process(d: float) -> void:
	if main == null or main.world == null:
		return
	if live:
		if frames < 3:
			frames += 1
			if frames == 3:
				setup()
				last_t = Time.get_ticks_msec() / 1000.0
		elif cam:
			var now := Time.get_ticks_msec() / 1000.0
			live_tick(minf(now - last_t, 0.1))
			last_t = now
			frames += 1
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--live-shot=") and (frames == 60 or frames == 140):
					await RenderingServer.frame_post_draw
					var base: String = a.substr(12)
					get_viewport().get_texture().get_image().save_png(base.replace(".png", "_%d.png" % frames))
					if frames == 140:
						get_tree().quit()
		return
	frames += 1
	if frames == 3:
		setup()
	elif frames == 90:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out)
		print("keyart saved ", out)
		get_tree().quit()
