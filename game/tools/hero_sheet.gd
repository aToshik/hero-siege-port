extends SceneTree
## Лист всех Смотрителей в позе Idle (для сравнения «до/после»).
## xvfb-run godot --rendering-driver opengl3 --path game -s res://tools/hero_sheet.gd -- --out=/tmp/heroes.png
const CELL := Vector2i(300, 380)

func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	HeroLook.on = args.has("v2")
	var keys: Array = HeroModels.ALL.keys()
	if args.has("only"):
		keys = String(args.only).split(",")
	var cols := 6
	if args.has("back"):
		cols = keys.size()
	var sheet := Image.create(CELL.x * cols, CELL.y * ceili(keys.size() / float(cols)), false, Image.FORMAT_RGB8)
	for i in keys.size():
		var cfg: Dictionary = HeroModels.get_cfg(keys[i])
		var vp := SubViewport.new()
		vp.size = CELL
		vp.own_world_3d = true
		vp.msaa_3d = Viewport.MSAA_4X
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(vp)
		var world := Node3D.new()
		vp.add_child(world)
		var n: Node3D = load(cfg.scene).instantiate()
		HeroModels.dress(n, cfg)
		n.scale = Vector3.ONE * cfg.get("scale", 1.0) * 0.8
		world.add_child(n)
		var cam := Camera3D.new()
		cam.fov = 46
		world.add_child(cam)
		cam.look_at_from_position(Vector3(1.6, 2.0, -3.8) if args.has("back") else (Vector3(-6.0, 1.6, 0.2) if args.has("side") else Vector3(1.6, 2.0, 3.8)), Vector3(0, 1.0, 0))
		var l := DirectionalLight3D.new()
		l.rotation_degrees = Vector3(-45, 35, 0)
		world.add_child(l)
		var we := WorldEnvironment.new()
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.16, 0.15, 0.2)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.7, 0.7, 0.75)
		we.environment = env
		world.add_child(we)
		var ap := n.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var clip: String = args.get("clip", "Idle")
		if ap and ap.has_animation(clip):
			ap.play(clip)
			ap.seek(float(args.get("t", "0.3")), true)
		await process_frame
		await process_frame
		await process_frame
		if args.has("dbg"):
			for mi in n.find_children("*", "MeshInstance3D", true, false):
				if mi.get_parent() is BoneAttachment3D:
					print(keys[i], " ", mi.mesh.get_class(), " ", mi.global_position, " ", mi.visible, " ", mi.scale)
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, CELL), Vector2i((i % cols) * CELL.x, (i / cols) * CELL.y))
		print(i, " ", keys[i])
		vp.queue_free()
	sheet.save_png(args.get("out", "/tmp/heroes.png"))
	quit()
