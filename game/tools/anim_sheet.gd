extends SceneTree
## Лист кадров анимаций героя: каждая строка — клип (замахи и касты из hero_models.gd), 6 кадров по времени.
## xvfb-run godot --rendering-driver opengl3 --path game -s res://tools/anim_sheet.gd -- --hero=smith --out=/tmp/smith.png [--clips=Chop,Spin]

const CELL := 200
const FRAMES := 6

func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var key: String = args.get("hero", "smith")
	var cfg: Dictionary = HeroModels.get_cfg(key)
	var clips: Array = []
	if args.has("clips"):
		clips = Array(String(args.clips).split(","))
	else:
		for c in cfg.get("attacks", []) + [cfg.get("cast", "")] + cfg.get("casts", {}).values():
			if c != "" and not (c in clips):
				clips.append(c)
	var vp := SubViewport.new()
	vp.size = Vector2i(CELL, CELL)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var world := Node3D.new()
	vp.add_child(world)
	var n: Node3D = load(cfg.scene).instantiate()
	HeroModels.dress(n, cfg)
	world.add_child(n)
	var cam := Camera3D.new()
	cam.fov = 40
	world.add_child(cam)
	cam.look_at_from_position(Vector3(2.4, 2.2, 3.4), Vector3(0, 0.9, 0))
	await process_frame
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
	var sheet := Image.create(CELL * FRAMES, CELL * clips.size(), false, Image.FORMAT_RGB8)
	for ci in clips.size():
		var nm: String = clips[ci]
		if not ap.has_animation(nm):
			push_error("нет клипа " + nm)
			continue
		var ln := ap.get_animation(nm).length
		for fi in FRAMES:
			ap.play(nm)
			ap.seek(ln * fi / float(FRAMES - 1) * 0.98, true)
			await process_frame
			await process_frame
			var img := vp.get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(img, Rect2i(0, 0, CELL, CELL), Vector2i(fi * CELL, ci * CELL))
		print(ci, " ", nm, " ", snappedf(ln, 0.01), " с")
	sheet.save_png(args.get("out", "/tmp/sheet.png"))
	quit()
