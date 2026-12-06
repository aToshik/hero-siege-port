extends SubViewport
## Крупный живой Смотритель для карточки выбора героя: модель в полный рост на своей маленькой сцене,
## дышит (Idle) и медленно поворачивается. Рисуется только пока открыт экран выбора (active).

var key := ""
var model: Node3D
var ap: AnimationPlayer
var t := 0.0
var cam: Camera3D


func _ready() -> void:
	size = Vector2i(320, 520)
	own_world_3d = true
	transparent_bg = true
	msaa_3d = Viewport.MSAA_2X
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	cam = Camera3D.new()
	cam.fov = 30
	cam.position = Vector3(0, 1.4, 6.4)
	add_child(cam)
	cam.look_at(Vector3(0, 1.12, 0))
	var key_l := DirectionalLight3D.new()
	key_l.rotation_degrees = Vector3(-28, 28, 0)
	key_l.light_color = Color(1.0, 0.86, 0.7)
	key_l.light_energy = 1.1
	add_child(key_l)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-12, 200, 0)
	rim.light_color = Color(0.7, 0.5, 1.0)
	rim.light_energy = 1.6
	add_child(rim)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.52, 0.7)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)


func set_active(v: bool) -> void:
	render_target_update_mode = SubViewport.UPDATE_ALWAYS if v else SubViewport.UPDATE_DISABLED
	if ap:
		if v: ap.play()
		else: ap.pause()


func show_hero(k: String) -> void:
	if k == key:
		return
	key = k
	if model:
		model.queue_free()
	var m: Dictionary = HeroModels.get_cfg(k)
	model = load(m.scene).instantiate()
	HeroModels.dress(model, m)
	model.scale = Vector3.ONE * 1.0
	add_child(model)
	frame_model()
	t = 0.0
	ap = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap and ap.has_animation("Idle"):
		ap.get_animation("Idle").loop_mode = Animation.LOOP_LINEAR
		ap.play("Idle")


## Камера по росту модели: в кадре с головы до пят, с запасом сверху и снизу.
func frame_model() -> void:
	var top := 0.0
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).visible and mi.mesh:
			var ab: AABB = (mi as MeshInstance3D).global_transform * mi.get_aabb()
			top = max(top, ab.end.y)
	var h: float = clamp(top, 1.0, 6.0)
	var half: float = h * 0.72
	var d: float = half / tan(deg_to_rad(cam.fov * 0.5))
	cam.position = Vector3(0, h * 0.5, d)
	cam.look_at(Vector3(0, h * 0.4, 0))


func _process(delta: float) -> void:
	if model == null or render_target_update_mode == SubViewport.UPDATE_DISABLED:
		return
	# в меню time_scale = 0: крутим по реальному времени
	var dt: float = delta if Engine.time_scale > 0.0 else 1.0 / maxf(Engine.get_frames_per_second(), 10.0)
	t += dt
	model.rotation.y = 0.35 + sin(t * 0.6) * 0.3
	if ap and Engine.time_scale == 0.0:
		ap.advance(dt)
