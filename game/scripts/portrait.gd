extends SubViewport
## Живой портрет Смотрителя: модель героя в своём маленьком 3D-мире, камера на лицо.

const MODELS := {
	"signal": {"scene": "res://assets/heroes/Rogue_Hooded.glb", "keep": ["1H_Crossbow"]},
	"smith": {"scene": "res://assets/heroes/Knight.glb", "keep": ["1H_Sword", "Round_Shield"]},
}

func setup(key: String) -> void:
	size = Vector2i(128, 128)
	own_world_3d = true
	transparent_bg = true
	render_target_update_mode = SubViewport.UPDATE_ONCE
	var m: Dictionary = MODELS.get(key, MODELS.signal)  # пока у героя нет своей модели
	var n: Node3D = load(m.scene).instantiate()
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var nm: String = mi.name
		var gear := nm.begins_with("1H_") or nm.begins_with("2H_") or nm.contains("Shield") or nm in ["Mug", "Knife", "Knife_Offhand", "Throwable", "Barbarian_Hat"]
		if gear and not (nm in m.keep):
			mi.visible = false
	n.rotation.y = 0.35
	add_child(n)
	var ap := n.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap and ap.has_animation("Idle"):
		ap.get_animation("Idle").loop_mode = Animation.LOOP_LINEAR
		ap.play("Idle")
		ap.seek(0.6, true)
	var cam := Camera3D.new()
	cam.fov = 30
	cam.position = Vector3(0, 1.85, 2.6)
	add_child(cam)
	cam.look_at(Vector3(0, 1.6, 0))
	var key_l := DirectionalLight3D.new()
	key_l.rotation_degrees = Vector3(-30, 30, 0)
	key_l.light_color = Color(1.0, 0.9, 0.78)
	add_child(key_l)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-10, 200, 0)
	rim.light_color = Color(0.7, 0.55, 1.0)
	rim.light_energy = 1.4
	add_child(rim)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.55, 0.7)
	env.ambient_light_energy = 0.6
	we.environment = env
	add_child(we)
