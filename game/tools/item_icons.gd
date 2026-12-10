extends SceneTree
## Иконки вещей лавки: рендер low-poly моделей KayKit (CC0) в PNG 128×128 с прозрачным фоном.
## Модели берутся из исходных паков (их нет в репо, чтобы не тащить лишний вес):
##   ADV — KayKit Adventurers 2.0 FREE (Assets/gltf), DUN — KayKit Dungeon Remastered 1.1 FREE (Assets/gltf),
##   HAL — KayKit Halloween Bits 1.0 (Assets/gltf), HER — герои игры (res://assets/heroes, части тела = одежда).
## Несколько вещей, которых нет в паках (кольцо, колокол, обереги, кристалл), собираются из примитивов
## в той же плоской палитре.
## Запуск (нужен экран: xvfb-run):
##   godot --path game --rendering-driver opengl3 -s res://tools/item_icons.gd -- --adv=… --dun=… --hal=… [--only=id,id] [--sheet=out.png]
## Результат: assets/items/<icon>.png (имя = поле icon в config/items.json без «it_»).

const OUT := "res://assets/items/"
const SIZE := 128
const RENDER := 1280

## id иконки → что рендерить. rot — поворот модели (градусы), only — какие меши оставить,
## tint — домножить цвет материалов, glow — подсветить (эмиссия) материалы с таким именем/всё.
const SPEC := {
	"belt": {"src": "HER:Barbarian.glb", "only": ["Barbarian_Body"], "rot": Vector3(-10, 20, 0), "crop": [0.0, 0.48, 1.0, 1.0]},
	"boots": {"src": "HER:Ranger.glb", "only": ["Ranger_LegLeft", "Ranger_LegRight"], "rot": Vector3(0, 35, 0)},
	"lamp": {"src": "proc:lamp"},
	"cutlass": {"src": "ADV:sword_1handed.gltf", "rot": Vector3(0, 0, -40)},
	"vest": {"src": "HER:Rogue.glb", "only": ["Rogue_Body"], "rot": Vector3(-5, 25, 0)},
	"gloves": {"src": "HER:Barbarian.glb", "only": ["Barbarian_ArmLeft"], "rot": Vector3(0, -30, 0), "crop": [0.4, 0.0, 1.0, 1.0]},
	"ring": {"src": "proc:ring"},
	"cuirass": {"src": "HER:Knight.glb", "only": ["Knight_Body"], "rot": Vector3(-5, 25, 0)},
	"harpoon_blade": {"src": "ADV:crossbow_1handed.gltf", "rot": Vector3(-20, 135, 0)},
	"storm_staff": {"src": "ADV:staff.gltf", "rot": Vector3(0, 0, -40), "tint": Color(0.75, 0.9, 1.2)},
	"sail_cloak": {"src": "HER:Rogue_Hooded.glb", "only": ["RogueHooded_Cape"], "rot": Vector3(0, 200, 0), "tint": Color(0.75, 0.85, 1.1)},
	"charm": {"src": "proc:charm"},
	"breakwater": {"src": "ADV:axe_2handed.gltf", "rot": Vector3(0, 0, -35)},
	"lh_armor": {"src": "HER:Knight.glb", "only": ["Knight_Helmet", "Knight_HelmetVisor"], "rot": Vector3(-10, 30, 0)},
	"dawn_censer": {"src": "HAL:lantern_hanging.gltf", "rot": Vector3(0, 30, 0), "glow": 1.2},
	"gaff": {"src": "ADV:axe_1handed.gltf", "rot": Vector3(0, 0, -35), "tint": Color(1.15, 0.8, 0.8)},
	"lh_heart": {"src": "proc:heart"},
	"mist_eye": {"src": "proc:eye"},
	"herald_fang": {"src": "ADV:dagger.gltf", "rot": Vector3(0, 0, -40), "tint": Color(1.15, 1.0, 0.85)},
	"amber_lamp": {"src": "HAL:lantern_standing.gltf", "rot": Vector3(0, 30, 0), "glow": 1.6, "tint": Color(1.2, 0.95, 0.7)},
	"gather_bell": {"src": "proc:bell"},
	"hp_charm": {"src": "proc:hp_charm"},
	"wood_shield": {"src": "ADV:shield_round_barbarian.gltf", "rot": Vector3(-10, 35, 0)},
	"life_stone": {"src": "proc:life_stone"},
	"tower_shield": {"src": "ADV:shield_square_color.gltf", "rot": Vector3(-10, 35, 0)},
	"balance_crown": {"src": "proc:crown"},
	"ankh": {"src": "proc:ankh"},
	"fire_orb": {"src": "proc:orb_fire"},
	"curse_orb": {"src": "proc:orb_curse"},
	"runner_boots": {"src": "HER:Ranger.glb", "only": ["Ranger_LegLeft", "Ranger_LegRight"], "rot": Vector3(0, 35, 0), "tint": Color(1.3, 1.1, 0.7)},
	"ember_cloak": {"src": "HER:Knight.glb", "only": ["Knight_Cape"], "rot": Vector3(0, 200, 0), "tint": Color(1.3, 0.8, 0.7)},
	"mist_charm": {"src": "proc:mist_charm"},
	"thin_blades": {"src": "ADV:dagger.gltf", "rot": Vector3(0, 0, -40), "tint": Color(0.8, 0.95, 1.2)},
	"ogre_gauntlets": {"src": "HER:Barbarian.glb", "only": ["Barbarian_ArmRight"], "rot": Vector3(0, 30, 0), "crop": [0.0, 0.0, 0.6, 1.0]},
	"hunter_bow": {"src": "ADV:crossbow_2handed.gltf", "rot": Vector3(-20, 135, 0)},
	"warhammer": {"src": "ADV:sword_2handed.gltf", "rot": Vector3(0, 0, -40), "tint": Color(1.1, 0.9, 0.8)},
	"reaper": {"src": "ADV:sword_2handed_color.gltf", "rot": Vector3(0, 0, -40)},
	"scholar_robe": {"src": "HER:Mage.glb", "only": ["Mage_Body"], "rot": Vector3(-5, 25, 0)},
	"mage_amulet": {"src": "proc:mage_amulet"},
	"sage_staff": {"src": "ADV:staff.gltf", "rot": Vector3(0, 0, -40), "tint": Color(1.1, 0.8, 1.2)},
	"mist_cloak": {"src": "HER:Rogue_Hooded.glb", "only": ["RogueHooded_Cape"], "rot": Vector3(0, 200, 0), "tint": Color(0.7, 0.6, 1.3)},
	# ярусы 5–6 (Бездна): те же модели, но в бирюзе/багрянце и с эмиссией
	"abyss_hammer": {"src": "ADV:axe_2handed.gltf", "rot": Vector3(0, 0, -35), "tint": Color(0.55, 1.3, 1.1), "glow": 0.6},
	"abyss_plate": {"src": "HER:Knight.glb", "only": ["Knight_Helmet", "Knight_HelmetVisor"], "rot": Vector3(-10, 30, 0), "tint": Color(0.5, 1.2, 1.1), "glow": 0.5},
	"abyss_censer": {"src": "HAL:lantern_standing.gltf", "rot": Vector3(0, 30, 0), "glow": 1.8, "tint": Color(0.5, 1.3, 1.2)},
	"abyss_fang": {"src": "ADV:axe_1handed.gltf", "rot": Vector3(0, 0, -35), "tint": Color(0.6, 1.2, 1.2), "glow": 0.6},
	"abyss_cloak": {"src": "HER:Rogue_Hooded.glb", "only": ["RogueHooded_Cape"], "rot": Vector3(0, 200, 0), "tint": Color(0.5, 1.2, 1.0), "glow": 0.4},
	"abyss_eye": {"src": "proc:orb_curse", "tint": Color(0.5, 1.3, 1.2), "glow": 0.8},
	"deep_heart": {"src": "proc:heart", "tint": Color(1.3, 0.5, 0.7), "glow": 0.8},
	"deep_mist": {"src": "proc:eye", "tint": Color(1.3, 0.5, 0.8), "glow": 0.8},
	"deep_fang": {"src": "ADV:dagger.gltf", "rot": Vector3(0, 0, -40), "tint": Color(1.4, 0.5, 0.7), "glow": 0.8},
	"deep_bell": {"src": "proc:bell", "tint": Color(1.3, 0.55, 0.8), "glow": 0.7},
}

var roots := {}
var only: Array = []
var sheet := ""
var vp: SubViewport
var stage: Node3D
var frame := 0
var queue: Array = []
var cur := ""
var shots := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--adv="): roots["ADV"] = a.substr(6)
		elif a.begins_with("--dun="): roots["DUN"] = a.substr(6)
		elif a.begins_with("--hal="): roots["HAL"] = a.substr(6)
		elif a.begins_with("--only="): only = Array(a.substr(7).split(","))
		elif a.begins_with("--sheet="): sheet = a.substr(8)
	roots["HER"] = ProjectSettings.globalize_path("res://assets/heroes")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	vp = SubViewport.new()
	vp.size = Vector2i(RENDER, RENDER)
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_8X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.5, 0.62)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	# свет: тёплый ключ сверху слева, холодная заливка справа, контровой сзади — силуэт читается на тёмной плитке
	for l in [[Color(1.0, 0.88, 0.72), 1.6, Vector3(-50, -35, 0)], [Color(0.6, 0.7, 1.0), 0.55, Vector3(-15, 60, 0)], [Color(1.0, 0.75, 0.5), 1.1, Vector3(-30, 160, 0)]]:
		var d := DirectionalLight3D.new()
		d.light_color = l[0]
		d.light_energy = l[1]
		d.rotation_degrees = l[2]
		vp.add_child(d)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 4.0
	cam.position = Vector3(0, 1.2, 40)
	cam.far = 200
	cam.current = true
	vp.add_child(cam)
	for id in SPEC.keys():
		if only.is_empty() or only.has(id):
			queue.append(id)


func _process(_dt: float) -> bool:
	frame += 1
	if cur != "" and frame >= 4:
		grab()
		cur = ""
	if cur == "":
		if queue.is_empty():
			if sheet != "":
				make_sheet()
			return true
		cur = queue.pop_front()
		build(cur)
		frame = 0
	return false


func build(id: String) -> void:
	if stage:
		stage.queue_free()
	stage = Node3D.new()
	vp.add_child(stage)
	var s: Dictionary = SPEC[id]
	var src: String = s.src
	var model: Node3D
	if src.begins_with("proc:"):
		model = proc(src.substr(5))
	else:
		var p := src.split(":")
		var path := "%s/%s" % [roots[p[0]], p[1]]
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_file(path, st) != OK:
			push_error("нет модели " + path)
			return
		model = doc.generate_scene(st)
	stage.add_child(model)
	var keep: Array = s.get("only", [])
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if not keep.is_empty() and not keep.has(String(mi.name)) and not keep.has(String(mi.mesh.resource_name if mi.mesh else "")):
			mi.visible = false
			continue
		style(mi, s)
	stage.rotation_degrees = s.get("rot", Vector3.ZERO)
	# центрируем по габаритам видимых мешей (у скиннутых — по позе покоя, дальше доводит обрезка по альфе)
	var box := AABB()
	var first := true
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if not mi.visible:
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if not first:
		stage.position -= box.get_center() - Vector3(0, 1.2, 0)
		var cam: Camera3D = vp.get_camera_3d()
		cam.size = max(box.size.x, box.size.y, box.size.z) * 3.0


func style(mi: MeshInstance3D, s: Dictionary) -> void:
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var m = mi.get_active_material(i)
		if m is StandardMaterial3D:
			var mm: StandardMaterial3D = m.duplicate()
			if s.has("tint"):
				mm.albedo_color = mm.albedo_color * s.tint
			if s.has("glow"):
				mm.emission_enabled = true
				mm.emission_texture = mm.albedo_texture
				mm.emission = Color(1.0, 0.7, 0.35)
				mm.emission_energy_multiplier = float(s.glow) * 0.35
			mi.set_surface_override_material(i, mm)


func mat(c: Color, metal := 0.0, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = 0.55 if metal > 0 else 0.8
	if glow > 0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


func add(parent: Node3D, mesh: Mesh, m: Material, pos := Vector3.ZERO, rot := Vector3.ZERO, sc := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = rot
	mi.scale = sc
	parent.add_child(mi)
	return mi


## Огранённый камень: низкополигональная сфера (как самоцветы KayKit).
func gem(r: float, rings := 4, seg := 6) -> SphereMesh:
	var g := SphereMesh.new()
	g.radius = r
	g.height = r * 2.2
	g.radial_segments = seg
	g.rings = rings
	return g


func torus(inner: float, outer: float, seg := 18, ring := 6) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = seg
	t.ring_segments = ring
	return t


## Тело вращения по профилю [(радиус, высота)] — колокол, чаша.
func lathe(profile: Array, seg := 14) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		for j in profile.size() - 1:
			var p0: Vector2 = profile[j]
			var p1: Vector2 = profile[j + 1]
			var v00 := Vector3(cos(a0) * p0.x, p0.y, sin(a0) * p0.x)
			var v01 := Vector3(cos(a1) * p0.x, p0.y, sin(a1) * p0.x)
			var v10 := Vector3(cos(a0) * p1.x, p1.y, sin(a0) * p1.x)
			var v11 := Vector3(cos(a1) * p1.x, p1.y, sin(a1) * p1.x)
			for v in [v00, v10, v11, v00, v11, v01]:
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


const GOLD := Color(0.95, 0.68, 0.25)
const IRON := Color(0.55, 0.56, 0.62)
const WOOD := Color(0.45, 0.28, 0.16)

func proc(kind: String) -> Node3D:
	var n := Node3D.new()
	match kind:
		"ring":
			# Кольцо прилива: золотой обод, морской камень в оправе
			add(n, torus(0.62, 0.86, 20, 6), mat(GOLD, 0.6), Vector3.ZERO, Vector3(70, 0, 15))
			add(n, gem(0.26, 3, 6), mat(GOLD.darkened(0.2), 0.6), Vector3(0.0, 0.78, 0.18), Vector3(0, 0, 0), Vector3(1.2, 0.6, 1.2))
			add(n, gem(0.24, 4, 6), mat(Color(0.25, 0.8, 0.95), 0.1, 0.5), Vector3(0.0, 0.95, 0.2))
			n.rotation_degrees = Vector3(10, 25, 0)
		"charm":
			# Тройной оберег: шнурок и три камня цвета статов (Сила, Ловкость, Магия)
			add(n, torus(0.78, 0.86, 24, 4), mat(WOOD.lightened(0.15)), Vector3(0, 0.35, 0), Vector3(90, 0, 0), Vector3(1, 1, 1.3))
			add(n, torus(0.1, 0.2, 10, 4), mat(GOLD, 0.6), Vector3(0, -0.6, 0.05), Vector3(90, 0, 0))
			var cols := [Color(0.95, 0.3, 0.25), Color(0.35, 0.9, 0.35), Color(0.35, 0.6, 1.0)]
			for i in 3:
				var x := (i - 1) * 0.42
				var y := -0.85 + absf(i - 1) * 0.25
				add(n, gem(0.2, 3, 5), mat(GOLD.darkened(0.25), 0.6), Vector3(x, y, -0.04), Vector3.ZERO, Vector3(1.3, 1.3, 0.6))
				add(n, gem(0.17, 4, 6), mat(cols[i], 0.1, 0.45), Vector3(x, y, 0.06))
		"hp_charm":
			# Талисман прилива: шнурок и красная капля в золотой оправе
			add(n, torus(0.78, 0.86, 24, 4), mat(WOOD.lightened(0.15)), Vector3(0, 0.35, 0), Vector3(90, 0, 0), Vector3(1, 1, 1.3))
			add(n, gem(0.4, 3, 6), mat(GOLD.darkened(0.25), 0.6), Vector3(0, -0.6, -0.04), Vector3.ZERO, Vector3(1.2, 1.4, 0.7))
			add(n, gem(0.32, 4, 6), mat(Color(0.95, 0.25, 0.3), 0.1, 0.5), Vector3(0, -0.6, 0.08), Vector3.ZERO, Vector3(1, 1.3, 1))
		"life_stone":
			# Камень жизни: зелёный кристалл в бронзовых скобах
			add(n, gem(0.55, 3, 6), mat(Color(0.3, 0.9, 0.45), 0.1, 0.4), Vector3.ZERO, Vector3(0, 30, 0), Vector3(1, 1.4, 1))
			for i in 3:
				add(n, torus(0.62, 0.72, 16, 4), mat(GOLD.darkened(0.2), 0.6), Vector3.ZERO, Vector3(90, i * 60, 0), Vector3(0.95, 0.95, 1.4))
		"mage_amulet":
			# Амулет мага: шнурок и синий кристалл в золоте
			add(n, torus(0.78, 0.86, 24, 4), mat(WOOD.lightened(0.15)), Vector3(0, 0.35, 0), Vector3(90, 0, 0), Vector3(1, 1, 1.3))
			add(n, gem(0.4, 3, 6), mat(GOLD.darkened(0.25), 0.6), Vector3(0, -0.6, -0.04), Vector3.ZERO, Vector3(1.2, 1.4, 0.7))
			add(n, gem(0.32, 4, 6), mat(Color(0.3, 0.55, 1.0), 0.1, 0.6), Vector3(0, -0.6, 0.08), Vector3.ZERO, Vector3(1, 1.3, 1))
		"orb_fire":
			add(n, gem(0.6, 6, 10), mat(Color(1.0, 0.5, 0.15), 0.1, 0.9))
			add(n, torus(0.5, 0.7, 16, 4), mat(IRON, 0.5), Vector3(0, -0.1, 0), Vector3(70, 0, 0))
			add(n, lathe([Vector2(0, -0.95), Vector2(0.4, -0.95), Vector2(0.5, -0.78), Vector2(0.25, -0.62), Vector2(0, -0.62)], 8), mat(IRON.darkened(0.3), 0.5))
		"orb_curse":
			add(n, gem(0.6, 6, 10), mat(Color(0.6, 0.25, 0.95), 0.1, 0.9))
			add(n, torus(0.5, 0.7, 16, 4), mat(IRON, 0.5), Vector3(0, -0.1, 0), Vector3(70, 0, 0))
			add(n, lathe([Vector2(0, -0.95), Vector2(0.4, -0.95), Vector2(0.5, -0.78), Vector2(0.25, -0.62), Vector2(0, -0.62)], 8), mat(IRON.darkened(0.3), 0.5))
		"mist_charm":
			add(n, torus(0.78, 0.86, 24, 4), mat(WOOD.lightened(0.15)), Vector3(0, 0.35, 0), Vector3(90, 0, 0), Vector3(1, 1, 1.3))
			add(n, gem(0.4, 3, 6), mat(GOLD.darkened(0.25), 0.6), Vector3(0, -0.6, -0.04), Vector3.ZERO, Vector3(1.2, 1.4, 0.7))
			add(n, gem(0.32, 4, 6), mat(Color(0.85, 0.92, 1.0), 0.1, 0.6), Vector3(0, -0.6, 0.08), Vector3.ZERO, Vector3(1, 1.3, 1))
		"crown":
			# Венец равновесия: золотой обод с тремя камнями цветов статов
			add(n, torus(0.62, 0.8, 20, 6), mat(GOLD, 0.6), Vector3(0, -0.2, 0))
			var cols2 := [Color(0.95, 0.3, 0.25), Color(0.35, 0.9, 0.35), Color(0.35, 0.6, 1.0)]
			for i in 6:
				var a2 := TAU * i / 6.0
				var c2 := CylinderMesh.new()
				c2.top_radius = 0.0
				c2.bottom_radius = 0.17
				c2.height = 0.75
				c2.radial_segments = 5
				add(n, c2, mat(GOLD, 0.6), Vector3(cos(a2) * 0.71, 0.2, sin(a2) * 0.71))
			for i in 3:
				var a3 := TAU * (i * 2 + 0.5) / 6.0 + 0.5
				add(n, gem(0.17, 3, 6), mat(cols2[i], 0.1, 0.5), Vector3(cos(a3) * 0.75, -0.2, sin(a3) * 0.75))
			n.rotation_degrees = Vector3(30, 20, 0)
		"ankh":
			# Крест возрождения: золотая анкх
			add(n, torus(0.22, 0.4, 16, 5), mat(GOLD, 0.6), Vector3(0, 0.55, 0), Vector3(90, 0, 0))
			var bx := BoxMesh.new()
			bx.size = Vector3(0.22, 1.3, 0.22)
			add(n, bx, mat(GOLD, 0.6), Vector3(0, -0.45, 0))
			var bx2 := BoxMesh.new()
			bx2.size = Vector3(0.95, 0.22, 0.22)
			add(n, bx2, mat(GOLD, 0.6), Vector3(0, 0.0, 0))
			add(n, gem(0.12, 3, 6), mat(Color(0.3, 0.8, 1.0), 0.1, 0.9), Vector3(0, 0.55, 0.1))
			n.rotation_degrees = Vector3(0, 25, 0)
		"heart":
			# Сердце Маяка: светящийся кристалл в железных скобах
			add(n, gem(0.55, 3, 6), mat(Color(1.0, 0.55, 0.15), 0.1, 0.35), Vector3.ZERO, Vector3(0, 30, 0), Vector3(1, 1.5, 1))
			for i in 4:
				add(n, torus(0.62, 0.72, 16, 4), mat(IRON, 0.5), Vector3.ZERO, Vector3(90, i * 45, 0), Vector3(0.95, 0.95, 1.45))
			add(n, lathe([Vector2(0, -0.95), Vector2(0.45, -0.95), Vector2(0.5, -0.8), Vector2(0.3, -0.7), Vector2(0, -0.7)], 8), mat(IRON.darkened(0.3), 0.5))
		"eye":
			# Око Мглы: фиолетовый глаз-сфера в костяной оправе
			add(n, gem(0.62, 6, 10), mat(Color(0.9, 0.88, 0.8)), Vector3.ZERO, Vector3.ZERO, Vector3(1, 1, 0.8))
			add(n, gem(0.34, 4, 10), mat(Color(0.6, 0.25, 0.95), 0.0, 1.1), Vector3(0, 0, 0.36), Vector3.ZERO, Vector3(1, 1, 0.5))
			add(n, gem(0.14, 3, 8), mat(Color(0.05, 0.02, 0.08)), Vector3(0, 0, 0.52), Vector3.ZERO, Vector3(0.6, 1.2, 0.4))
			for i in 6:
				var a := TAU * i / 6.0
				var c := CylinderMesh.new()
				c.top_radius = 0.0
				c.bottom_radius = 0.12
				c.height = 0.55
				c.radial_segments = 5
				add(n, c, mat(Color(0.25, 0.12, 0.35)), Vector3(cos(a), sin(a), 0) * 0.78, Vector3(0, 0, rad_to_deg(a) - 90))
		"lamp":
			# Медная лампадка: чаша на ножке, носик и огонёк
			var cu := Color(0.85, 0.45, 0.22)
			add(n, lathe([Vector2(0, -0.9), Vector2(0.45, -0.9), Vector2(0.5, -0.8), Vector2(0.18, -0.7), Vector2(0.14, -0.3), Vector2(0.55, -0.2), Vector2(0.75, 0.05), Vector2(0.7, 0.2), Vector2(0.3, 0.25), Vector2(0, 0.25)], 14), mat(cu, 0.6))
			var sp := CylinderMesh.new()
			sp.top_radius = 0.1
			sp.bottom_radius = 0.18
			sp.height = 0.55
			sp.radial_segments = 6
			add(n, sp, mat(cu, 0.6), Vector3(0.75, 0.2, 0), Vector3(0, 0, -60))
			add(n, gem(0.14, 3, 6), mat(Color(1.0, 0.85, 0.4), 0.0, 1.5), Vector3(1.02, 0.55, 0), Vector3.ZERO, Vector3(1, 1.8, 1))
			add(n, gem(0.24, 3, 6), mat(Color(1.0, 0.5, 0.15), 0.0, 0.8), Vector3(1.02, 0.45, 0), Vector3.ZERO, Vector3(0.7, 1.2, 0.7))
			add(n, torus(0.22, 0.32, 12, 4), mat(cu.darkened(0.2), 0.6), Vector3(-0.68, 0.0, 0), Vector3(90, 0, 0))
			n.rotation_degrees = Vector3(12, -25, 0)
		"bell":
			# Колокол сбора: бронзовый колокол на деревянной перекладине
			var prof := [Vector2(0, 0.95), Vector2(0.28, 0.95), Vector2(0.42, 0.8), Vector2(0.48, 0.4), Vector2(0.58, 0.0), Vector2(0.8, -0.45), Vector2(0.86, -0.58), Vector2(0.7, -0.58)]
			add(n, lathe(prof, 16), mat(Color(0.85, 0.55, 0.22), 0.55))
			var cl := gem(0.16, 4, 8)
			add(n, cl, mat(IRON.darkened(0.3), 0.4), Vector3(0, -0.6, 0))
			var bar := BoxMesh.new()
			bar.size = Vector3(1.6, 0.16, 0.16)
			add(n, bar, mat(WOOD), Vector3(0, 1.1, 0))
			add(n, torus(0.08, 0.16, 10, 4), mat(IRON, 0.5), Vector3(0, 1.0, 0), Vector3(90, 0, 0))
			n.rotation_degrees = Vector3(12, 20, -10)
	return n


func grab() -> void:
	var img: Image = vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var s: Dictionary = SPEC[cur]
	var used := img.get_used_rect()
	if used.size.x <= 0:
		push_error("пусто: " + cur)
		return
	if s.has("crop"):   # доля по ширине/высоте от найденного прямоугольника: оставить кусок (пояс от тела)
		var c: Array = s.crop
		used = Rect2i(used.position.x + int(used.size.x * c[0]), used.position.y + int(used.size.y * c[1]), int(used.size.x * (c[2] - c[0])), int(used.size.y * (c[3] - c[1])))
	var side := int(max(used.size.x, used.size.y) * 1.12)
	var sq := Image.create(side, side, false, Image.FORMAT_RGBA8)
	sq.fill(Color(0, 0, 0, 0))
	sq.blit_rect(img, used, Vector2i((side - used.size.x) / 2, (side - used.size.y) / 2))
	sq.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	var out := outline(sq)
	out.save_png(ProjectSettings.globalize_path(OUT + cur + ".png"))
	shots[cur] = out
	print("иконка ", cur)


## Тёмный контур 2 px + мягкая тень вниз: вещь не теряется на тёмной плитке.
func outline(src: Image) -> Image:
	var w := src.get_width()
	var h := src.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	for y in h:
		for x in w:
			var a := 0.0
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var xx := x + dx
					var yy := y + dy
					if xx >= 0 and yy >= 0 and xx < w and yy < h and dx * dx + dy * dy <= 5:
						a = max(a, src.get_pixel(xx, yy).a)
			var sh := 0.0
			if y >= 4 and x >= 1:
				sh = src.get_pixel(x - 1, y - 4).a * 0.45
			var base := Color(0.04, 0.025, 0.06, max(a * 0.92, sh))
			var c := src.get_pixel(x, y)
			out.set_pixel(x, y, base.blend(c))
	return out


func make_sheet() -> void:
	var ids: Array = shots.keys()
	var cols := 7
	var rows := int(ceil(ids.size() / float(cols)))
	var img := Image.create(cols * (SIZE + 12) + 12, rows * (SIZE + 12) + 12, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.09, 0.07, 0.12))
	for i in ids.size():
		var p := Vector2i(12 + (i % cols) * (SIZE + 12), 12 + (i / cols) * (SIZE + 12))
		img.fill_rect(Rect2i(p, Vector2i(SIZE, SIZE)), Color(0.14, 0.11, 0.18))
		img.blend_rect(shots[ids[i]], Rect2i(0, 0, SIZE, SIZE), p)
	img.save_png(sheet)
