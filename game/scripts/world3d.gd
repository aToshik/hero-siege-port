extends Node3D
## 3D-представление забега. Симуляция остаётся в game.gd (плоские координаты 1280×720),
## здесь только картинка: остров с Маяком, мост над морем Мглы, гнездо, герой, твари, эффекты.
## Мир: 1 метр = 32 пикселя симуляции, ось Y вверх.

const S := 32.0
const GRASS := Color(0.27, 0.39, 0.31)
const ROCK := Color(0.62, 0.56, 0.58)
const SOIL := Color(0.62, 0.48, 0.42)
const BONE := Color(0.5, 0.44, 0.6)
const TREES := Color(0.42, 0.52, 0.5)   # хвоя в сумерках: темнее и серее
const MOON := Color(0.55, 0.64, 1.0)          # сумеречный свет: холодный, низкий
const SUN_E := 0.72
const AMBIENT := Color(0.27, 0.3, 0.55)
const ORIGIN := Vector2(640, 300)
const ISLAND_RINGS := 6   # остров Маяка: колец шестигранников вокруг центра (было 2, потом 4)
const BW := 1.5           # во сколько раз мосты шире первых (проходы, флаги, обрубки закрытых мостов)
const GoreScript = preload("res://scripts/gore.gd")
const AbyssScript = preload("res://scripts/abyss.gd")
const SpellFxScript = preload("res://scripts/spellfx.gd")

## Демон арены Бездны: у модели один клип Flying_Idle (он же и ход, и удар); взмах и парение делаем кодом в sync_units.
const DEMON_CFG := {"scene": "res://assets/monsters/Demon_Flying.glb", "attack": "Flying_Idle", "scale": 1.0, "move": "Flying_Idle", "dev": true}
const CREATURES := {
	"melee": {"scene": "res://assets/creatures/Skeleton_Minion.glb", "weapon": "res://assets/creatures/Skeleton_Blade.gltf", "attack": "Chop", "scale": 0.88, "move": "Walk"},
	"ranged": {"scene": "res://assets/creatures/Skeleton_Rogue.glb", "weapon": "res://assets/creatures/Skeleton_Crossbow.gltf", "attack": "Shoot", "scale": 0.85, "move": "Walk"},
	"wave": {"scene": "res://assets/creatures/Skeleton_Warrior.glb", "weapon": "res://assets/creatures/Skeleton_Axe.gltf", "shield": "res://assets/creatures/Skeleton_Shield_Small_A.gltf", "attack": "Chop", "scale": 1.15, "move": "Run"},
	"herald": {"scene": "res://assets/creatures/Skeleton_Mage.glb", "weapon": "res://assets/creatures/Skeleton_Staff.gltf", "attack": "Cast", "scale": 1.45, "move": "Walk"},
	# призывы Смотрителей: двойник Мглореза — его модель в цвете Мглы; псы и орёл собраны кодом (make_beast)
	"clone": {"scene": "res://assets/heroes/Rogue_Hooded.glb", "attach": [[HeroModels.GEAR + "dagger.gltf", "handslot.r"], [HeroModels.GEAR + "dagger.gltf", "handslot.l"]], "attack": "DualChop", "scale": 1.15, "move": "Run", "tint": Color(0.6, 0.68, 1.0), "texture": "res://assets/heroes/rogue_mist_texture.png"},
	"hound": {"beast": "hound", "attack": "Chop", "scale": 1.0, "move": "Run"},
	"eagle": {"beast": "eagle", "attack": "Chop", "scale": 1.0, "move": "Run"},
}

## dev: мультяшные модели Quaternius Ultimate Monsters (CC0) вместо скелетов KayKit.
## У вида несколько обликов, облик тваре достаётся по её id (стабильно). Включается только в dev (Main.is_dev).
const MON := "res://assets/monsters/"
const DEV_MON := {
	"melee": [["Orc", 0.5], ["Dino", 0.5], ["Frog", 0.5]],
	"ranged": [["Cactoro", 0.5], ["Tribal", 0.5], ["Birb", 0.5]],
	"wave": [["Orc_Skull", 0.7], ["Yeti", 0.7], ["Alien", 0.7]],
	"herald": [["Demon", 0.85]],
}
## боссы комнат подземелья: Ржавчина, Пепел, Прилив, Тишина
const DEV_BOSS := [["Orc_Skull", 0.8], ["Demon", 0.85], ["Yeti", 0.85], ["Alien", 0.85]]

var game
var off: PackedStringArray = []   # отладка: что выключить (fog, units, fx, labels, world)
var hero_key := "signal"
var cam_dist := 19.0     # отладка: -- --cam-dist=60 показывает все мосты сверху

var cam: Camera3D
var cam_target := Vector3.ZERO
var sun: DirectionalLight3D
var lamp: OmniLight3D
var lamp_core: MeshInstance3D
var beam_pivot: Node3D
var nest_root: Node3D
var nest_core: MeshInstance3D
var nest_cores: Array = []   # [{core, nest}] на каждое открытое гнездо
var flame_mat: StandardMaterial3D   # пламя факелов и костров (прогревается в меню)
var wing_fx: Array = []      # [{b, torch_fl, torch_glow, fire_fl, fire_glow, ember}] огни крыльев
var build_parent: Node       # куда собирать мост и гнездо (повёрнутый узел для мостов 2–4)
var nest_light: OmniLight3D
var abyss_mat: ShaderMaterial
var mist_mats: Array = []
var dark_vis := 0.0   # сглаженная Тьма своего героя для виньетки
var mobile := false
var env: Environment
var gore: Node3D          # кровь: брызги и лужи (gore.gd), выключается в меню
var spellfx: Node3D       # эффекты умений, тряска экрана, вспышки (spellfx.gd)
var lh_glow: MeshInstance3D   # тёплое пятно света Маяка на земле
var dun_shops_built := 0
var dun_torch: OmniLight3D   # факел героя в подземелье (иначе тьма непроглядная)
var portal_fx: Array = []        # [{fx, rings}] порталы (арка + водоворот), animate_portals
var dun_torches: Array = []      # позиции факелов подземелья (Vector3)
var dun_torch_lights: Array = []
var dun_torch_t := 0.0
var dun_built := false
const ArenaView = preload("res://scripts/arena_view.gd")
var arena_view: Node3D
var maze_root: Node3D        # сцена текущего этажа Бездны
var maze_built_id := -1
var maze_fire: Node3D
var maze_stairs_fx: Node3D
var maze_torch: OmniLight3D
var maze_torches: Array = []   # позиции факелов этажа (Vector3)
var maze_lights: Array = []
var maze_light_t := 0.0
var maze_brick: ImageTexture
var dun_fire_nodes: Array = []
var dun_exit_node: Node3D
var portal_info: Array = []   # [{node, rune, fx, lamp, beam, halo}] порталы площади по слотам
var dun_smoke: CPUParticles3D
var dun_smoke_on := false
var portal_glows: Array = []   # светящийся диск на площадке портала слота i (горит, когда Тень моста побеждена)
var shop_rings: Array = []    # [{mat, shop}] круг торговли у каждой лавки (ярче, когда свой герой внутри)

var hero_node: Node3D   # свой герой (для совместимости)
var hero_anim: AnimationPlayer
var hero_vis := {}       # slot -> {node, anim, key, prev_cd, last_pos, dead_shown}
const SLOT_COLS := [Color(0.4, 1.0, 0.5), Color(0.45, 0.75, 1.0), Color(1.0, 0.85, 0.35), Color(0.95, 0.5, 0.75)]

var units := {}          # Unit -> {node, anim, prev_pos, prev_cd, hit}
var corpses: Array = []  # {node, t}
var effects: Array = []  # {node, t, max, kind, ...}
var labels: Array = []   # {node, t}

var rim_mat: ShaderMaterial
var hit_mat: ShaderMaterial
var herald_rim: ShaderMaterial
var ring_shader: Shader
var cache := {}
var tint_cache := {}


static func to3(p: Vector2, y := 0.0) -> Vector3:
	return Vector3((p.x - ORIGIN.x) / S, y, (p.y - ORIGIN.y) / S)


func _ready() -> void:
	ring_shader = load("res://shaders/glow_ring.gdshader")
	rim_mat = ShaderMaterial.new()
	rim_mat.shader = load("res://shaders/mist_rim.gdshader")
	hit_mat = rim_mat.duplicate()
	hit_mat.set_shader_parameter("flash", 1.0)
	herald_rim = rim_mat.duplicate()
	herald_rim.set_shader_parameter("rim_col", Color(1.0, 0.25, 0.35))
	build_environment()
	build_abyss()
	build_lighthouse_island()
	build_shops()
	build_parent = self
	build_bridge()
	build_nest_island()
	build_wing_path()
	nest_cores.append({"core": nest_core, "nest": game.nests[0] if game.nests.size() > 0 else {}})
	# Мосты других игроков: та же сборка, повёрнутая вокруг Маяка
	var lh3 := to3(game.LH)
	var ni := 1
	for b in range(1, 4):
		if not game.open_bridges[b]:
			continue
		var dv: Vector2 = game.BRIDGE_DIRS[b]
		var pivot := Node3D.new()
		pivot.position = lh3
		pivot.rotation.y = atan2(-dv.y, dv.x)
		add_child(pivot)
		var holder := Node3D.new()
		holder.position = -lh3
		pivot.add_child(holder)
		build_parent = holder
		build_bridge()
		build_nest_island()
		build_wing_path()
		nest_cores.append({"core": nest_core, "nest": game.nests[ni] if ni < game.nests.size() else {}})
		ni += 1
	build_parent = self
	for b in 4:
		if game.open_bridges[b]:
			build_wing_lights(b)
	build_far_islands()
	merge_static()
	if not "fog" in off:
		build_mist_layers()
	build_hero()
	cam = Camera3D.new()
	cam.fov = 42
	cam.far = 220 + cam_dist * 2.0
	add_child(cam)
	cam.make_current()
	Settings.load_once()
	gore = Node3D.new()
	gore.set_script(GoreScript)
	gore.cam = cam
	gore.ground = has_ground
	add_child(gore)
	spellfx = Node3D.new()
	spellfx.set_script(SpellFxScript)
	spellfx.world = self
	spellfx.mobile = mobile
	add_child(spellfx)
	update_camera(1.0)
	start_warmup()
	# допуск LOD в пикселях: твари на экране мелкие, упрощённая сетка не видна
	get_viewport().mesh_lod_threshold = 6.0 if mobile else 3.0


# ======================= Сборка мира =======================

func scene(path: String) -> Node3D:
	if not cache.has(path):
		cache[path] = load(path)
	return cache[path].instantiate()


func put(path: String, pos: Vector3, scl := 1.0, rot_y := 0.0, parent: Node = null) -> Node3D:
	var n := scene(path)
	n.position = pos
	n.scale = Vector3.ONE * scl
	n.rotation.y = rot_y
	(parent if parent else (build_parent if build_parent else self)).add_child(n)
	return n


func build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	# Сумерки: холодный лунный свет и синеватая тень, тёплый только Маяк.
	# Цветокоррекция сделана светом, туманом и палитрой, без постобработки: на телефоне это бесплатно.
	env.background_color = Color(0.018, 0.014, 0.04)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.9
	env.glow_enabled = false
	env.glow_intensity = 0.45
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.1
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.045, 0.11)
	env.fog_density = 0.024
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-34, -35, 0)
	sun.light_color = MOON
	sun.light_energy = SUN_E
	sun.shadow_enabled = false
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 60
	add_child(sun)


var _noise: Texture2D
func mist_noise() -> Texture2D:
	if _noise:
		return _noise
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = 0.012
	fn.fractal_octaves = 4
	nt.noise = fn
	nt.generate_mipmaps = true
	_noise = nt
	return _noise


func build_abyss() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(260, 260)
	mi.mesh = pm
	abyss_mat = ShaderMaterial.new()
	abyss_mat.shader = load("res://shaders/mist_abyss.gdshader")
	abyss_mat.set_shader_parameter("noise_tex", mist_noise())
	abyss_mat.set_shader_parameter("lh_pos", Vector2(to3(game.LH).x, to3(game.LH).z))
	mi.material_override = abyss_mat
	mi.position = Vector3(0, -9, 0)
	mi.add_to_group("dyn")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Остров из шестиугольных плит KayKit: верх на y=0, под ним «корни» скалы уходят в Мглу.
func hex_island(center: Vector3, rings: int, tile_scale: float, rng: RandomNumberGenerator, dark := false) -> Array:
	var w := 2.0 * tile_scale           # ширина плиты по X (плоская сторона)
	var cells := []
	for q in range(-rings, rings + 1):
		for r in range(max(-rings, -q - rings), min(rings, -q + rings) + 1):
			cells.append(Vector2i(q, r))
	var placed := []
	for c in cells:
		var x: float = w * (c.x + c.y * 0.5)
		var z: float = w * 0.866 * c.y
		var p := center + Vector3(x, 0, z)
		var edge: bool = max(abs(c.x), abs(c.y), abs(-c.x - c.y)) == rings
		var top := put("res://assets/env/hex_grass.gltf", p, tile_scale, 0)
		tint(top, Color(0.42, 0.36, 0.5) if dark else GRASS)
		var depth := 1 + rng.randi_range(0, 2) + (0 if edge else 1)
		if not edge and rings >= 3:
			depth = 0   # большой остров: нижние ярусы внутренних плит не видны под верхними, не рисуем их
		for k in depth:
			var b := put("res://assets/env/hex_grass_bottom.gltf", p, tile_scale * (1.0 - 0.12 * k), rng.randf() * TAU)
			b.position.y = -tile_scale * (2.0 * k + 1.0) - tile_scale
			tint(b, Color(0.42, 0.34, 0.48) if dark else SOIL)
		placed.append({"pos": p, "edge": edge})
	return placed


func soil(n: Node3D) -> Node3D:
	tint(n, SOIL)
	return n


func tint(n: Node, c: Color) -> void:
	for m in n.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var mat = mi.mesh.surface_get_material(s)
			if mat is BaseMaterial3D:
				var key := [mat.get_instance_id(), c]
				if not tint_cache.has(key):
					var mm: BaseMaterial3D = mat.duplicate()
					mm.albedo_color = c
					tint_cache[key] = mm
				mi.set_surface_override_material(s, tint_cache[key])


func build_lighthouse_island() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lh := to3(game.LH)
	var ts := 1.6
	var grow: float = game.ISLAND_GROW / S   # на сколько метров остров шире прежнего
	var tiles := hex_island(lh, ISLAND_RINGS, ts, rng)
	# Внешнее кольцо: скалы, лес, обрыв. На всех четырёх сторонах света проход к мосту свободен
	var w := 2.0 * ts
	var ring := ISLAND_RINGS + 1
	for q in range(-ring, ring + 1):
		for r in range(max(-ring, -q - ring), min(ring, -q + ring) + 1):
			if max(abs(q), abs(r), abs(-q - r)) != ring:
				continue
			var p := lh + Vector3(w * (q + r * 0.5), 0, w * 0.866 * r)
			if at_bridge_entrance(p, 6.0 * BW) or abs(p.z - lh.z) < 4.6 * BW or abs(p.x - lh.x) < 4.6 * BW:
				continue  # у открытых мостов широкий проход (горы перед камерой тормозили), у закрытых — под обрубок моста
			var hgt := rng.randf_range(-0.2, 0.6)
			tint(put("res://assets/env/hex_grass.gltf", p + Vector3(0, hgt, 0), ts, 0), GRASS)
			for k in 2 + rng.randi_range(0, 1):
				soil(put("res://assets/env/hex_grass_bottom.gltf", p + Vector3(0, hgt - ts * (2.0 * k + 1.0), 0), ts * (1.0 - 0.15 * k), rng.randf() * TAU))
			var off := Vector3(rng.randf_range(-0.6, 0.6), hgt, rng.randf_range(-0.6, 0.6))
			if (p.x - lh.x) * (p.z - lh.z) > 0.0:
				tint(put(["res://assets/env/mountain_A_grass.gltf", "res://assets/env/mountain_B_grass_trees.gltf", "res://assets/env/mountain_C.gltf", "res://assets/env/trees_A_large.gltf"][rng.randi() % 4], p + off, ts * rng.randf_range(1.3, 1.7), rng.randf() * TAU), Color(0.62, 0.72, 0.58))
			else:
				tint(put(["res://assets/env/trees_A_large.gltf", "res://assets/env/trees_B_large.gltf", "res://assets/env/hills_A_trees.gltf"][rng.randi() % 3], p + off, ts * rng.randf_range(1.2, 1.5), rng.randf() * TAU), TREES)
	# Камни по краю острова
	for i in 40:
		var a := rng.randf() * TAU
		var rr := rng.randf_range(5.6, 7.0) + grow
		var p2 := lh + Vector3(cos(a) * rr, 0, sin(a) * rr)
		if at_bridge_entrance(p2, 3.8 * BW) or abs(p2.z - lh.z) < 3.8 * BW or abs(p2.x - lh.x) < 3.8 * BW:
			continue  # входы на мосты свободны
		tint(put("res://assets/env/rock_single_%s.gltf" % ["A", "B", "C", "D", "E"][rng.randi() % 5], p2, rng.randf_range(5, 9), rng.randf() * TAU), ROCK)
	# Припасы Смотрителей у Маяка
	put("res://assets/env/barrel.gltf", lh + Vector3(-2.6, 0, 2.6), 2.2, 0.3)
	put("res://assets/env/crate_A_big.gltf", lh + Vector3(-3.4, 0, 1.9), 2.0, 0.6)
	put("res://assets/env/sack.gltf", lh + Vector3(-1.9, 0, 3.2), 2.2, 1.0)
	# Флаги у каждого входа на мост
	for dv in game.BRIDGE_DIRS:
		var d3 := Vector3(dv.x, 0, dv.y)
		var sd := Vector3(-dv.y, 0, dv.x)
		var at: float = game.BRIDGE_START / S - 0.6
		for k in [-1.0, 1.0]:
			put("res://assets/env/flag_yellow.gltf", lh + d3 * at + sd * (game.BRIDGE_HW / S + 0.75) * k, 2.4, 0.0)
	build_plaza_spots(lh, rng)
	build_lighthouse(lh)


## Углы под лавки и места порталов (game.SHOP_SPOTS / PORTAL_SPOTS). В занятом углу стоит лавка,
## остальные пока пустые площадки.
## Лавки — квадратные каменные основания, порталы — тёмный круг с кольцом камней.
## Всё уходит в merge_static, на кадр не влияет.
func build_plaza_spots(lh: Vector3, rng: RandomNumberGenerator) -> void:
	var paving := StandardMaterial3D.new()
	paving.albedo_color = Color(0.5, 0.46, 0.44)
	paving.roughness = 0.95
	var edge := StandardMaterial3D.new()
	edge.albedo_color = Color(0.36, 0.33, 0.33)
	edge.roughness = 0.95
	var taken := {}
	for sh in game.shops:
		taken[int(sh.spot)] = true
	for si in game.SHOP_SPOTS.size():
		var sp: Vector2 = game.SHOP_SPOTS[si]
		var p := lh + Vector3(sp.x / S, 0, sp.y / S)
		var side: float = game.SPOT_R * 2.0 / S
		var face := atan2(sp.x, sp.y)   # ровной стороной к Маяку
		var rim := box(Vector3(side + 0.3, 0.16, side + 0.3), edge)
		rim.position = p + Vector3(0, 0.06, 0)
		rim.rotation.y = face
		add_child(rim)
		var top := box(Vector3(side, 0.2, side), paving)
		top.position = p + Vector3(0, 0.08, 0)
		top.rotation.y = face
		add_child(top)
		if taken.has(si):
			put("res://assets/env/building_market_yellow.gltf", p + Vector3(0, 0.18, 0), SHOP_SCALE, face + PI)
	var rune := StandardMaterial3D.new()
	rune.albedo_color = Color(0.24, 0.2, 0.3)
	rune.roughness = 0.9
	for sp in game.PORTAL_SPOTS:
		var p := lh + Vector3(sp.x / S, 0, sp.y / S)
		var pr: float = game.PORTAL_R / S
		var disc := cyl(pr, pr + 0.15, 0.16, 16, rune)
		disc.position = p + Vector3(0, 0.06, 0)
		add_child(disc)
		var halo := MeshInstance3D.new()   # золотое кольцо на земле: герой стоит в портале и ждёт остальных
		halo.mesh = ring_mesh_get()
		var hm := ShaderMaterial.new()
		hm.shader = ring_shader
		hm.set_shader_parameter("col", Color(1.0, 0.85, 0.4))
		hm.set_shader_parameter("fade", 0.9)
		halo.material_override = hm
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		halo.position = p + Vector3(0, 0.3, 0)
		halo.scale = Vector3(pr, 1, pr)
		halo.visible = false
		add_child(halo)
		var to_lh := Vector3(-sp.x, 0, -sp.y)
		var gate := make_portal(Color(0.45, 0.75, 1.0), 0.0)   # все арки лицом к камере
		gate.node.position = p + Vector3(0, 0.12, 0)
		add_child(gate.node)
		portal_glows.append(gate.fx)
		for gm in gate.node.find_children("*", "MeshInstance3D", true, false):
			gm.add_to_group("dyn")   # арку не склеиваем: её прячут, если линия закрыта
		disc.add_to_group("dyn")
		portal_info.append({"node": gate.node, "rune": disc, "lamp": gate.lamp, "beam": gate.beam, "halo": halo, "hm": hm})
		for i in 6:
			var a := TAU * i / 6.0 + rng.randf_range(-0.15, 0.15)
			tint(put("res://assets/env/rock_single_%s.gltf" % ["A", "B", "C", "D", "E"][i % 5], p + Vector3(cos(a), 0, sin(a)) * (pr + 0.25), rng.randf_range(2.2, 3.0), rng.randf() * TAU), ROCK)


const SHOP_SCALE := 2.1


## Круг торговли вокруг каждой лавки: тусклый, а когда свой герой внутри — ярче (update_world).
## Лавки не на площади (будущие костры) получают здание здесь же.
func build_shops() -> void:
	for sh in game.shops:
		build_shop(sh)


## Здание и круг торговли одной лавки (лавки подземелья добавляются позже, update_world).
func build_shop(sh: Dictionary) -> void:
	if true:
		if int(sh.spot) < 0:
			put("res://assets/env/building_market_yellow.gltf", to3(sh.pos, 0.0), SHOP_SCALE, 0.0)
		var disc := MeshInstance3D.new()
		disc.mesh = ring_mesh_get()
		var m := ShaderMaterial.new()
		m.shader = ring_shader
		m.set_shader_parameter("col", Color(1.0, 0.8, 0.35))
		m.set_shader_parameter("fade", 0.1)
		disc.material_override = m
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.position = to3(sh.pos, 0.2)
		var rr: float = float(sh.range) / S
		disc.scale = Vector3(rr, 1, rr)
		disc.add_to_group("dyn")
		add_child(disc)
		var ent := {"mat": m, "shop": sh}
		if game.dungeon:   # лавка подземелья светит, только когда открыта
			var lamp := OmniLight3D.new()
			lamp.light_color = Color(1.0, 0.8, 0.45)
			lamp.omni_range = 9.0
			lamp.light_energy = 1.4
			lamp.position = to3(sh.pos, 2.4)
			lamp.visible = false
			add_child(lamp)
			ent["lamp"] = lamp
		shop_rings.append(ent)


func build_lighthouse(lh: Vector3) -> void:
	var root := Node3D.new()
	root.position = lh
	root.scale = Vector3.ONE * 0.78
	add_child(root)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.55, 0.52, 0.5)
	stone.roughness = 0.95
	# Цоколь
	var base := cyl(2.0, 2.3, 1.0, 10, stone)
	base.position.y = 0.5
	root.add_child(base)
	# Ствол в полоску
	var tower_mat := ShaderMaterial.new()
	tower_mat.shader = load("res://shaders/lighthouse_tower.gdshader")
	var tower := cyl(1.05, 1.65, 7.0, 12, tower_mat)
	tower.position.y = 1.0 + 3.5
	root.add_child(tower)
	# Галерея
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.18, 0.16, 0.2)
	var gallery := cyl(1.55, 1.35, 0.3, 12, dark)
	gallery.position.y = 8.15
	root.add_child(gallery)
	# Фонарная комната
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(1.0, 0.85, 0.5)
	glass.emission_enabled = true
	glass.emission = Color(1.0, 0.8, 0.45)
	glass.emission_energy_multiplier = 2.2
	lamp_core = cyl(0.85, 0.85, 1.3, 8, glass)
	lamp_core.position.y = 8.95
	lamp_core.add_to_group("dyn")
	root.add_child(lamp_core)
	for i in 8:
		var post := box(Vector3(0.12, 1.3, 0.12), dark)
		var a := TAU * i / 8.0
		post.position = Vector3(cos(a) * 0.9, 8.95, sin(a) * 0.9)
		root.add_child(post)
	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = Color(0.7, 0.16, 0.12)
	var roof := cyl(0.05, 1.2, 1.2, 8, roof_mat)
	roof.position.y = 10.2
	root.add_child(roof)
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.18
	sm.height = 0.36
	ball.mesh = sm
	ball.material_override = dark
	ball.position.y = 10.9
	root.add_child(ball)
	# Дверь
	var door_mat := StandardMaterial3D.new()
	door_mat.albedo_color = Color(0.35, 0.22, 0.12)
	var door := box(Vector3(0.12, 1.5, 0.8), door_mat)
	door.position = Vector3(1.62, 1.75, 0)
	root.add_child(door)

	lamp = OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.66, 0.32)
	lamp.light_energy = 3.0
	lamp.omni_range = 16
	lamp.omni_attenuation = 0.9
	lamp.position.y = 9.0
	lamp.visible = not "lamp" in off
	root.add_child(lamp)

	# Тёплое пятно света на земле вокруг Маяка: один аддитивный диск, дешевле, чем дальность лампы
	lh_glow = MeshInstance3D.new()
	var gpm := PlaneMesh.new()
	gpm.size = Vector2(2, 2)
	lh_glow.mesh = gpm
	var gm := ShaderMaterial.new()
	gm.shader = load("res://shaders/warm_glow.gdshader")
	lh_glow.material_override = gm
	lh_glow.position = lh + Vector3(0, 0.05, 0)
	lh_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lh_glow.add_to_group("dyn")
	add_child(lh_glow)

	# Вращающийся луч
	beam_pivot = Node3D.new()
	beam_pivot.position.y = 8.95
	root.add_child(beam_pivot)
	var bm := ShaderMaterial.new()
	bm.shader = load("res://shaders/beam.gdshader")
	for side in [1.0, -1.0]:
		var beam := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.25
		cm.bottom_radius = 1.8
		cm.height = 22
		cm.radial_segments = 12
		cm.cap_top = false
		cm.cap_bottom = false
		beam.mesh = cm
		beam.material_override = bm
		beam.add_to_group("dyn")
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.rotation = Vector3(0, 0, -PI / 2 * side)
		beam.position = Vector3(11 * side, -1.2, 0)
		beam.rotation.y = 0
		beam_pivot.add_child(beam)
	# Наклон луча вниз
	beam_pivot.rotation.z = 0.0


func cyl(top: float, bottom: float, h: float, seg: int, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top
	cm.bottom_radius = bottom
	cm.height = h
	cm.radial_segments = seg
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	return mi


func box(sz: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	return mi


func build_bridge() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var r: Rect2 = game.BRIDGE
	var x0 := to3(r.position).x - 1.5
	var x1 := to3(r.end).x + 2.0
	var z0 := to3(r.position).z
	var z1 := to3(r.end).z
	var woods := []
	for c in [Color(0.46, 0.33, 0.22), Color(0.42, 0.3, 0.2), Color(0.5, 0.37, 0.25), Color(0.38, 0.27, 0.18)]:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.9
		woods.append(m)
	var beam_mat := StandardMaterial3D.new()
	beam_mat.albedo_color = Color(0.32, 0.2, 0.13)
	# Доски поперёк моста
	var x := x0
	while x < x1:
		var pw := rng.randf_range(0.42, 0.55)
		var plank := box(Vector3(pw - 0.05, 0.18, (z1 - z0) + 0.5 + rng.randf_range(-0.15, 0.15)), woods[rng.randi() % woods.size()])
		plank.position = Vector3(x + pw / 2, -0.09 + rng.randf_range(-0.03, 0.02), (z0 + z1) / 2 + rng.randf_range(-0.1, 0.1))
		plank.rotation.y = rng.randf_range(-0.03, 0.03)
		build_parent.add_child(plank)
		x += pw
	# Продольные балки и перила
	for z in [z0 - 0.1, z1 + 0.1]:
		var bb := box(Vector3(x1 - x0, 0.35, 0.35), beam_mat)
		bb.position = Vector3((x0 + x1) / 2, -0.3, z)
		build_parent.add_child(bb)
		var rail := box(Vector3(x1 - x0, 0.14, 0.14), beam_mat)
		rail.position = Vector3((x0 + x1) / 2, 1.0, z)
		build_parent.add_child(rail)
	# Столбы перил и опоры, уходящие в Мглу
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.5, 0.48, 0.5)
	var px := x0 + 0.5
	var i := 0
	while px < x1:
		for z in [z0 - 0.1, z1 + 0.1]:
			var post := box(Vector3(0.22, 1.3, 0.22), beam_mat)
			post.position = Vector3(px, 0.45, z)
			build_parent.add_child(post)
		if i % 3 == 1:
			var pillar := cyl(0.9, 1.3, 9.0, 7, stone)
			pillar.position = Vector3(px, -4.9, (z0 + z1) / 2)
			build_parent.add_child(pillar)
			var cap := box(Vector3(0.6, 0.5, z1 - z0 + 1.0), beam_mat)
			cap.position = Vector3(px, -0.55, (z0 + z1) / 2)
			build_parent.add_child(cap)
		if i % 3 == 2:
			# фонари вдоль моста: держат кусочек света
			var side := 1.0 if (i / 3) % 2 == 0 else -1.0
			var lz := (z1 + 0.35) if side > 0 else (z0 - 0.35)
			var lp := put("res://assets/halloween/post_lantern.gltf", Vector3(px, 0, lz), 0.55, PI / 2 if side > 0 else -PI / 2)
			lp.name = "bridge_lantern"
		px += 2.6
		i += 1


func build_nest_island() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var np := to3(game.NEST_POS)
	var c := np + Vector3(4.5, 0, 0)
	hex_island(c, 1, 2.2, rng, true)
	nest_root = Node3D.new()
	nest_root.position = np
	build_parent.add_child(nest_root)
	# Кольцо обломанных колонн вокруг разлома
	for i in 9:
		var a := TAU * i / 9.0
		if cos(a) < -0.2:
			continue  # со стороны моста проход открыт
		var pil := put("res://assets/halloween/pillar.gltf", Vector3(cos(a) * 3.4 + 1.0, 0, sin(a) * 3.4), rng.randf_range(0.45, 0.7), rng.randf() * TAU, nest_root)
		tint(pil, Color(0.4, 0.33, 0.5))
	tint(put("res://assets/halloween/arch_gate.gltf", Vector3(5.2, 0, 0), 0.8, PI / 2, nest_root), Color(0.45, 0.38, 0.55))
	for p in [Vector3(1.5, 0, -3.4), Vector3(2.8, 0, 3.3), Vector3(6.5, 0, -2.5), Vector3(6.0, 0, 3.2)]:
		var tr := put(["res://assets/halloween/tree_dead_large.gltf", "res://assets/halloween/tree_dead_medium.gltf"][rng.randi() % 2], p, rng.randf_range(0.8, 1.1), rng.randf() * TAU, nest_root)
		tint(tr, Color(0.55, 0.45, 0.65))
	for p in [Vector3(0.8, 0, 2.6), Vector3(4.6, 0, -3.8), Vector3(0.5, 0, -2.6)]:
		put(["res://assets/halloween/grave_A.gltf", "res://assets/halloween/gravestone.gltf", "res://assets/halloween/ribcage.gltf"][rng.randi() % 3], p, 0.8, rng.randf() * TAU, nest_root)
	# Сердцевина гнезда: тёмный кристалл, парящий над порталом
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.25, 0.08, 0.35)
	core_mat.emission_enabled = true
	core_mat.emission = Color(0.65, 0.2, 1.0)
	core_mat.emission_energy_multiplier = 0.9
	core_mat.metallic = 0.3
	core_mat.roughness = 0.3
	nest_core = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.9
	sm.height = 2.4
	sm.radial_segments = 6
	sm.rings = 3
	nest_core.mesh = sm
	nest_core.material_override = core_mat
	nest_core.position.y = 1.9
	nest_core.add_to_group("dyn")
	nest_root.add_child(nest_core)
	var disc := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(4.0, 4.0)
	disc.mesh = pm
	var dm := ShaderMaterial.new()
	dm.shader = ring_shader
	dm.set_shader_parameter("col", Color(0.6, 0.2, 1.0))
	disc.material_override = dm
	disc.position.y = 0.06
	disc.add_to_group("dyn")
	nest_root.add_child(disc)
	nest_light = OmniLight3D.new()
	nest_light.light_color = Color(0.7, 0.3, 1.0)
	nest_light.light_energy = 2.5
	nest_light.omni_range = 9
	nest_light.position.y = 2.0
	# свет гнезда убран ради скорости: свечение даёт эмиссия кристалла


## Тёмный путь за гнездом (крыло, config/wing.json): плиты в Мгле, мёртвые деревья, костровая площадка.
## Строится в системе моста 0 (вдоль +X), другие мосты — повёрнутая копия, как сам мост.
func build_wing_path() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var hw: float = float(game.C_wing.half_width) / S
	var a0: float = (game.NEST_DIST + 300.0)
	var a1: float = game.wing_end()
	var stones := []
	for c in [Color(0.3, 0.27, 0.34), Color(0.26, 0.23, 0.3), Color(0.34, 0.3, 0.37)]:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 1.0
		stones.append(m)
	var a := a0
	var i := 0
	while a < a1 - 60.0:
		var ln: float = rng.randf_range(1.6, 2.3)
		var slab := box(Vector3(ln - 0.12, 0.35, hw * 2.0 + rng.randf_range(-0.3, 0.4)), stones[rng.randi() % stones.size()])
		var p := to3(game.LH + Vector2(a / 1.0, 0)) + Vector3(ln / 2.0, -0.17 + rng.randf_range(-0.05, 0.03), rng.randf_range(-0.15, 0.15))
		slab.position = p
		slab.rotation.y = rng.randf_range(-0.04, 0.04)
		build_parent.add_child(slab)
		if i % 4 == 0:
			var pil := cyl(0.8, 1.2, 8.0, 6, stones[0])
			pil.position = p + Vector3(0, -4.3, 0)
			build_parent.add_child(pil)
		if i % 3 == 1:
			# по краям пути — мёртвые деревья, надгробья, обломки колонн
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			var path: String = ["res://assets/halloween/tree_dead_medium.gltf", "res://assets/halloween/gravestone.gltf", "res://assets/halloween/fence_pillar_broken.gltf", "res://assets/halloween/tree_dead_small.gltf"][rng.randi() % 4]
			var d := put(path, p + Vector3(rng.randf_range(-0.5, 0.5), 0, side * (hw - 0.4)), rng.randf_range(0.6, 0.9), rng.randf() * TAU)
			tint(d, Color(0.45, 0.4, 0.55))
		a += ln * S
		i += 1
	# площадка костра в конце
	hex_island(to3(game.LH + Vector2(a1 - 90.0, 0)), 1, 1.9, rng, true)


## Факел и костёр крыла b: живые узлы (горят, когда зажжены), ставятся в мировых координатах.
func build_wing_lights(b: int) -> void:
	var e := {"b": b}
	var gsh: Shader = load("res://shaders/warm_glow.gdshader")
	if flame_mat == null:
		flame_mat = StandardMaterial3D.new()
	flame_mat.albedo_color = Color(1.0, 0.55, 0.15)
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(1.0, 0.55, 0.15)
	flame_mat.emission_energy_multiplier = 2.5
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for which in ["torch", "fire"]:
		var wp: Vector2 = game.torch_pos(b) if which == "torch" else game.fire_pos(b)
		var root := Node3D.new()
		root.position = to3(wp)
		add_child(root)
		if which == "torch":
			tint(put("res://assets/halloween/lantern_standing.gltf", Vector3.ZERO, 2.0, 0.0, root), Color(0.6, 0.55, 0.6))
		else:
			# сложенные брёвна в кольце камней
			var wood := StandardMaterial3D.new()
			wood.albedo_color = Color(0.3, 0.2, 0.13)
			for k in 4:
				var lg := box(Vector3(2.0, 0.28, 0.28), wood)
				lg.rotation = Vector3(0, k * PI / 4.0, 0.35 if k % 2 == 0 else -0.35)
				lg.position.y = 0.35
				root.add_child(lg)
			for k in 8:
				var ang := TAU * k / 8.0
				var rk := put("res://assets/env/rock_single_" + ["A", "B", "C"][k % 3] + ".gltf", Vector3(cos(ang) * 1.4, 0, sin(ang) * 1.4), 0.35, ang, root)
				tint(rk, Color(0.45, 0.42, 0.5))
		var fl := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.28 if which == "torch" else 0.75
		cm.height = 0.8 if which == "torch" else 2.0
		cm.radial_segments = 6
		cm.rings = 1
		fl.mesh = cm
		fl.material_override = flame_mat
		fl.position.y = 2.7 if which == "torch" else 1.2
		fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fl.add_to_group("dyn")
		root.add_child(fl)
		var gl := MeshInstance3D.new()
		var gpm := PlaneMesh.new()
		var gr: float = float(game.C_wing.torch_r if which == "torch" else game.C_wing.fire_r) / S
		gpm.size = Vector2(gr, gr) * 2.4
		gl.mesh = gpm
		var gm := ShaderMaterial.new()
		gm.shader = gsh
		gl.material_override = gm
		gl.position.y = 0.06
		gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gl.add_to_group("dyn")
		root.add_child(gl)
		e[which + "_fl"] = fl
		e[which + "_glow"] = gl
	wing_fx.append(e)


## Огни крыльев и дыры в Мгле: у своего героя (видно, куда идёшь) и у зажжённых огней.
func update_wings_vis() -> void:
	var t := Time.get_ticks_msec() * 0.001
	var holes := []
	for e in wing_fx:
		var b: int = e.b
		var open: bool = game.wing_open[b]
		var tl: bool = open and game.torch_lit[b]
		var fv: float = game.fire[b] if open else 0.0
		e.torch_fl.visible = tl
		e.torch_glow.visible = tl
		if tl:
			e.torch_fl.scale = Vector3.ONE * (1.0 + 0.12 * sin(t * 9.0 + b))
			e.torch_glow.material_override.set_shader_parameter("fade", 0.5 + 0.08 * sin(t * 7.0))
			holes.append(Vector3(e.torch_fl.global_position.x, e.torch_fl.global_position.z, float(game.C_wing.torch_r) / S))
		e.fire_fl.visible = fv > 0.0
		e.fire_glow.visible = fv > 0.0
		if fv > 0.0:
			var k: float = 0.3 + 0.7 * fv if fv < 1.0 else 1.0
			e.fire_fl.scale = Vector3(k, k * (1.0 + 0.15 * sin(t * 11.0 + b)), k)
			e.fire_glow.material_override.set_shader_parameter("fade", (0.25 + 0.45 * fv) * (1.0 + 0.1 * sin(t * 6.0)))
			if fv >= 1.0:
				holes.append(Vector3(e.fire_fl.global_position.x, e.fire_fl.global_position.z, float(game.C_wing.fire_r) / S))
	var me = game.local_hero()
	if me and me.dead <= 0 and me.pos.distance_to(game.LH) > game.light_radius() * 0.7:
		var hp3 := to3(me.pos)
		holes.append(Vector3(hp3.x, hp3.z, 4.5))
	while holes.size() < 4:
		holes.append(Vector3(0, 0, 0))
	holes.resize(4)
	var hv := PackedVector3Array(holes)
	for m in mist_mats:
		m.set_shader_parameter("holes", hv)


func build_far_islands() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	# Соседние скалы архипелага, по краям кадра
	var spots := [Vector3(-1, -4.0, -17), Vector3(8, -5.0, 15), Vector3(-30, -3.5, 12), Vector3(26, -4.5, -16), Vector3(-26, -3.0, -16), Vector3(3, -6.0, 24), Vector3(18, -4.0, 19), Vector3(-12, -5.0, 20), Vector3(34, -3.5, 6), Vector3(12, -5.5, -22)]
	var lh3 := to3(game.LH)
	var extra: float = (game.ISLAND_GROW - 177.0) / S   # места подобраны под остров 342 px: отодвигаем от Маяка
	for p0 in spots:
		var v := Vector3(p0.x - lh3.x, 0, p0.z - lh3.z)
		var p: Vector3 = p0 + v.normalized() * extra
		var ts := rng.randf_range(1.4, 2.0)
		if near_open_bridge(Vector2(p.x, p.z), 6.0):
			continue
		tint(put("res://assets/env/hex_grass.gltf", p, ts, rng.randf() * TAU), GRASS)
		for k in 3:
			soil(put("res://assets/env/hex_grass_bottom.gltf", p + Vector3(0, -ts * (2.0 * k + 1.0), 0), ts * (0.95 - 0.2 * k), rng.randf() * TAU))
		var deco := ["res://assets/env/trees_A_large.gltf", "res://assets/env/mountain_A_grass.gltf", "res://assets/env/trees_B_large.gltf", "res://assets/env/mountain_B_grass_trees.gltf", "res://assets/env/hills_A_trees.gltf"]
		put(deco[rng.randi() % deco.size()], p, ts * 1.2, rng.randf() * TAU)
	# Закрытые мосты к другим островам: обрываются в тумане
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.28, 0.18)
	var lh := to3(game.LH)
	for dir in [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(-1, 0, 0)]:
		var bi: int = game.BRIDGE_DIRS.find(Vector2(dir.x, dir.z))
		if bi >= 0 and game.open_bridges[bi]:
			continue  # мост открыт: вместо обрубка стоит настоящий
		var len := 14.0
		var grow: float = game.ISLAND_GROW / S
		var b := box(Vector3(5.6 * BW, 0.2, len) if dir.x == 0 else Vector3(len, 0.2, 5.6 * BW), wood)
		b.position = lh + dir * (7.0 + grow + len / 2) + Vector3(0, -0.12, 0)
		add_child(b)
		var gate := put("res://assets/env/fence_stone_straight.gltf", lh + dir * (6.6 + grow), 3.0 * BW, 0.0 if dir.x != 0 else PI / 2)
		gate.position.y = 0


## Точка острова Маяка (метры) в проходе к открытому мосту? hw — полуширина прохода.
func at_bridge_entrance(p: Vector3, hw: float) -> bool:
	var lh := to3(game.LH)
	var v := Vector2(p.x - lh.x, p.z - lh.z)
	for b in 4:
		if game.open_bridges[b]:
			var dv: Vector2 = game.BRIDGE_DIRS[b]
			if v.dot(dv) > 3.0 and absf(v.dot(Vector2(-dv.y, dv.x))) < hw:
				return true
	return false


## Есть ли под точкой мира земля: остров Маяка, мост или остров гнезда. Для крови и кусков.
func has_ground(p3: Vector3) -> bool:
	var p := Vector2(p3.x * S + ORIGIN.x, p3.z * S + ORIGIN.y)
	if game.clamp_walk(p, 0.0).distance_to(p) < 12.0:
		return true
	for ns in game.nests:
		var c: Vector2 = ns.pos + game.BRIDGE_DIRS[ns.bridge] * 4.5 * S
		if p.distance_to(c) < 6.0 * S:
			return true
	return false


## Точка (в метрах, x/z) рядом с открытым мостом? Чтобы скалы не торчали сквозь доски.
func near_open_bridge(p: Vector2, r: float) -> bool:
	var lh := to3(game.LH)
	for b in 4:
		if game.open_bridges[b]:
			var dv: Vector2 = game.BRIDGE_DIRS[b]
			var v := p - Vector2(lh.x, lh.z)
			var a := v.dot(dv)
			if a > 0 and abs(v.dot(Vector2(-dv.y, dv.x))) < game.BRIDGE_HW / S + r:
				return true
	return false


func build_mist_layers() -> void:
	var lh := to3(game.LH)
	var nest := to3(game.NEST_POS)
	var layers := [[0.35, 0.72, 0.11, 0.05], [-3.0, 0.85, 0.09, 0.04]]
	if mobile:
		layers.resize(1)   # на телефоне один слой: каждый слой — проход шейдера по всему экрану
	for layer in layers:
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(150, 110)
		mi.mesh = pm
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/mist_layer.gdshader")
		m.set_shader_parameter("noise_tex", mist_noise())
		m.set_shader_parameter("lh_pos", Vector2(lh.x, lh.z))
		m.set_shader_parameter("nest_pos", Vector2(nest.x, nest.z))
		m.set_shader_parameter("density", layer[1])
		m.set_shader_parameter("scale", layer[2])
		m.set_shader_parameter("speed", layer[3])
		if layer == layers[0]:
			m.set_shader_parameter("vignette", 0.8)
		mi.material_override = m
		mi.position.y = layer[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mist_mats.append(m)


var canon_mats := {}
## Одинаковые по виду материалы (каждый glTF-файл несёт свою копию атласа) сводим к одному.
func canon(m: Material) -> Material:
	if not (m is StandardMaterial3D):
		return m
	var sm := m as StandardMaterial3D
	var key := [sm.albedo_texture.resource_path if sm.albedo_texture else "", sm.albedo_color, sm.emission_enabled, sm.emission, sm.shading_mode, sm.transparency, sm.roughness]
	if not canon_mats.has(key):
		canon_mats[key] = sm
	return canon_mats[key]


## Склеиваем всю неподвижную геометрию в несколько мешей (по одному на материал):
## было ~900 вызовов отрисовки, станет пара десятков.
func merge_static() -> void:
	var groups := {}   # material -> SurfaceTool
	var done := []
	var inv := global_transform.affine_inverse()
	for m in find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.is_in_group("dyn") or not mi.visible or mi.mesh == null:
			continue
		var x := inv * mi.global_transform
		for si in mi.mesh.get_surface_count():
			var mat := canon(mi.get_active_material(si))
			if not groups.has(mat):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[mat] = st
			groups[mat].append_from(mi.mesh, si, x)
		done.append(mi)
	# убираем исходники только после обхода: у некоторых узлов меши вложены друг в друга
	for mi in done:
		mi.queue_free()
	for mat in groups.keys():
		var st: SurfaceTool = groups[mat]
		var am := st.commit()
		if mat:
			am.surface_set_material(0, mat)
		var out := MeshInstance3D.new()
		out.mesh = am
		out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.add_to_group("dyn")
		add_child(out)


# ======================= Герой и твари =======================

func make_character(path: String, keep: Array, scl: float, hide: Array = []) -> Node3D:
	var n := scene(path)
	n.scale = Vector3.ONE * scl
	var all_keep := keep
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var nm: String = mi.name
		var is_gear := nm.begins_with("1H_") or nm.begins_with("2H_") or nm.contains("Shield") or nm in ["Mug", "Knife", "Knife_Offhand", "Throwable", "Spellbook", "Spellbook_open", "Barbarian_Hat"]
		if (is_gear and not (nm in all_keep)) or nm in hide:
			mi.visible = false
	merge_skinned(n, path + ",".join(hide))
	add_child(n)
	return n


var skinned_cache := {}
## Части тела персонажа (руки, ноги, голова, плащ…) склеиваем в один меш со скином:
## 1 вызов отрисовки на персонажа вместо 8–10.
func merge_skinned(n: Node3D, key: String) -> void:
	var sk := n.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null:
		return
	var parts := []
	for c in sk.get_children():
		if c is MeshInstance3D and c.skin != null and c.visible:
			parts.append(c)
	if parts.size() < 2:
		return
	if not skinned_cache.has(key):
		var by_mat := {}
		for mi in parts:
			for si in mi.mesh.get_surface_count():
				var mat: Material = mi.get_active_material(si)
				if not by_mat.has(mat):
					var st := SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					by_mat[mat] = st
				by_mat[mat].append_from(mi.mesh, si, Transform3D.IDENTITY)
		var am := ArrayMesh.new()
		for mat in by_mat.keys():
			by_mat[mat].index()
			by_mat[mat].commit(am)
			am.surface_set_material(am.get_surface_count() - 1, mat)
		skinned_cache[key] = {"mesh": with_lods(am), "skin": parts[0].skin}
	var out := MeshInstance3D.new()
	out.mesh = skinned_cache[key].mesh
	out.skin = skinned_cache[key].skin
	for mi in parts:
		sk.remove_child(mi)
		mi.queue_free()
	sk.add_child(out)
	out.skeleton = NodePath("..")


## Уровни детализации для склеенного тела: издалека (а камера всегда далеко) движок
## сам берёт упрощённую сетку. Тварь ~5,8 тыс. треугольников, в толпе это основная геометрия.
func with_lods(am: ArrayMesh) -> Mesh:
	if "lod" in off:
		return am
	var im := ImporterMesh.new()
	for si in am.get_surface_count():
		im.add_surface(am.surface_get_primitive_type(si), am.surface_get_arrays(si), [], {}, am.surface_get_material(si))
	im.generate_lods(25.0, 60.0, [])
	if census_on:
		for si in im.get_surface_count():
			var l := []
			for li in im.get_surface_lod_count(si):
				l.append(im.get_surface_lod_indices(si, li).size() / 3)
			print("LOD surf ", si, " tris=", am.surface_get_array_index_len(si) / 3, " lods=", l)
	return im.get_mesh()


func anim_of(n: Node) -> AnimationPlayer:
	return n.find_child("AnimationPlayer", true, false) as AnimationPlayer


func attach(n: Node3D, path: String, bone: String) -> void:
	var sk := n.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null:
		return
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone
	sk.add_child(ba)
	var w := scene(path)
	ba.add_child(w)


func play(ap: AnimationPlayer, name: String, blend := 0.15, speed := 1.0) -> void:
	if ap == null or not ap.has_animation(name):
		return
	if ap.current_animation == name and ap.is_playing():
		return
	ap.play(name, blend, speed)


func set_loop(ap: AnimationPlayer, names: Array) -> void:
	for nm in names:
		if ap.has_animation(nm):
			ap.get_animation(nm).loop_mode = Animation.LOOP_LINEAR


## Анимации героя через AnimationTree (героев не больше 4, это дёшево):
## loco — Idle/Run/Death; full — удар или каст всем телом, когда стоит;
## upper — то же только верхом тела, когда бежит (ноги продолжают бег).
const UPPER_BONES := ["spine", "chest", "head", "upperarm.l", "lowerarm.l", "wrist.l", "hand.l", "handslot.l",
	"upperarm.r", "lowerarm.r", "wrist.r", "hand.r", "handslot.r", "elbowIK.l", "handIK.l", "elbowIK.r", "handIK.r"]

func hero_tree(ap: AnimationPlayer) -> AnimationTree:
	if ap == null:
		return null
	var bt := AnimationNodeBlendTree.new()
	var loco := AnimationNodeTransition.new()
	loco.xfade_time = 0.15
	var li := 0
	for st in [["idle", "Idle"], ["run", "Run"], ["dead", "Death"]]:
		loco.add_input(st[0])
		var an := AnimationNodeAnimation.new()
		an.animation = st[1]
		bt.add_node(st[0], an, Vector2(0, li * 120))
		li += 1
	bt.add_node("loco", loco, Vector2(200, 0))
	for i in 3:
		bt.connect_node("loco", i, ["idle", "run", "dead"][i])
	var paths := {}
	for nm in ["Chop", "Cast", "Shoot", "Idle"]:
		if ap.has_animation(nm):
			var a := ap.get_animation(nm)
			for t in a.get_track_count():
				var tp := a.track_get_path(t)
				if tp.get_subname_count() > 0 and tp.get_concatenated_subnames() in UPPER_BONES:
					paths[tp] = true
	var prev := "loco"
	for part in ["full", "upper"]:
		var an := AnimationNodeAnimation.new()
		an.animation = "Chop" if ap.has_animation("Chop") else "Idle"
		bt.add_node(part + "_anim", an, Vector2(200, 300))
		var ts := AnimationNodeTimeScale.new()
		bt.add_node(part + "_ts", ts, Vector2(350, 300))
		bt.connect_node(part + "_ts", 0, part + "_anim")
		var os := AnimationNodeOneShot.new()
		os.fadein_time = 0.06
		os.fadeout_time = 0.18
		if part == "upper":
			os.filter_enabled = true
			for tp in paths.keys():
				os.set_filter_path(tp, true)
		bt.add_node(part, os, Vector2(500, 0))
		bt.connect_node(part, 0, prev)
		bt.connect_node(part, 1, part + "_ts")
		prev = part
	bt.connect_node("output", 0, prev)
	var tr := AnimationTree.new()
	tr.name = "HeroTree"
	ap.get_parent().add_child(tr)
	tr.tree_root = bt
	tr.anim_player = tr.get_path_to(ap)
	tr.root_node = tr.get_path_to(ap.get_node(ap.root_node))
	tr.active = true
	return tr


func hero_loco(v: Dictionary, st: String) -> void:
	if v.tree == null or v.loco == st:
		return
	v.loco = st
	v.tree.set("parameters/loco/transition_request", st)


func hero_stop_act(v: Dictionary) -> void:
	if v.tree == null:
		return
	for part in ["full", "upper"]:
		v.tree.set("parameters/%s/request" % part, AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)


## Удар или каст: длится dur секунд (анимация ускоряется, но не медленнее min_speed).
## Каст (prio) не перебивается следующим ударом, пока не доиграет.
func hero_act(v: Dictionary, anim: String, dur: float, min_speed: float, prio := false, force_part := "") -> void:
	var tr: AnimationTree = v.tree
	var ap: AnimationPlayer = v.anim
	if tr == null or not ap.has_animation(anim):
		return
	if not prio and v.get("cast_t", 0.0) > Time.get_ticks_msec() / 1000.0:
		return
	var part := force_part if force_part != "" else ("upper" if v.moving else "full")
	var other := "full" if part == "upper" else "upper"
	var speed := maxf(min_speed, ap.get_animation(anim).length / dur)
	(tr.tree_root as AnimationNodeBlendTree).get_node(part + "_anim").animation = anim
	tr.set("parameters/%s_ts/scale" % part, speed)
	tr.set("parameters/%s/request" % other, AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
	tr.set("parameters/%s/request" % part, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	if prio:
		v.cast_t = Time.get_ticks_msec() / 1000.0 + ap.get_animation(anim).length / speed * 0.8


## Длительные умения, которые герой «держит»: клип из holds (id зоны или эффекта героя -> анимация).
## Вихрь — зона, что ходит за героем; Громоотвод — эффект drain. У гостей зоны и эффекты приходят в снимке.
const FULL_BODY_HOLDS := ["Spinning", "Spin"]   # вращение всем телом и на бегу

func hero_hold(h, v: Dictionary) -> String:
	var holds: Dictionary = v.cfg.get("holds", {})
	if holds.is_empty() or h.dead > 0.0:
		return ""
	for z in game.zones:
		if holds.has(z.type) and int(z.get("own", -1)) == int(h.slot) and float(z.t) > 0.05:
			return holds[z.type]
	for e in game.hero_effects(h):
		if holds.has(e[0]) and float(e[1]) > 0.05:
			return holds[e[0]]
	return ""


## Шаг в туман: герой полупрозрачный (свой материал на каждую поверхность, потом прежний возвращаем).
## GeometryInstance3D.transparency в режиме Compatibility (web) не работает, поэтому через материал.
func set_ghost(n: Node, on: bool) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		if m3.mesh == null:
			continue
		if on:
			var saved := []
			for si in m3.mesh.get_surface_count():
				saved.append(m3.get_surface_override_material(si))
				var mat := m3.get_active_material(si)
				if mat is BaseMaterial3D:
					var gm: BaseMaterial3D = mat.duplicate()
					gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					gm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
					var c: Color = gm.albedo_color
					gm.albedo_color = Color(c.r * 0.75, c.g * 0.82, minf(c.b * 1.1, 1.0), 0.38)
					m3.set_surface_override_material(si, gm)
			m3.set_meta("ghost_saved", saved)
		elif m3.has_meta("ghost_saved"):
			var saved: Array = m3.get_meta("ghost_saved")
			for si in mini(saved.size(), m3.mesh.get_surface_count()):
				m3.set_surface_override_material(si, saved[si])
			m3.remove_meta("ghost_saved")


func build_hero() -> void:
	for v in hero_vis.values():
		v.node.queue_free()
	hero_vis.clear()
	for h in game.heroes:
		var mine: bool = h.slot == game.local_slot
		var hc: Dictionary = HeroModels.get_cfg(h.key)
		var n := scene(hc.scene)
		n.scale = Vector3.ONE * hc.scale
		HeroModels.dress(n, hc)
		merge_skinned(n, "hero:" + h.key)
		add_child(n)
		var ap := anim_of(n)
		set_loop(ap, ["Idle", "Run"])
		var tr := hero_tree(ap)
		# Кольцо под ногами: своё зелёное, у товарищей цвет их слота
		var ring := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(1.6, 1.6)
		ring.mesh = pm
		var rm := ShaderMaterial.new()
		rm.shader = ring_shader
		rm.set_shader_parameter("col", SLOT_COLS[0] if mine or game.heroes.size() == 1 else SLOT_COLS[h.slot])
		rm.set_shader_parameter("fade", 0.6)
		ring.material_override = rm
		ring.position.y = 0.04
		n.add_child(ring)
		n.position = to3(h.pos)
		hero_vis[h.slot] = {"node": n, "anim": ap, "tree": tr, "key": h.key, "cfg": hc, "prev_cd": 0.0, "last_pos": h.pos,
			"dead_shown": false, "loco": "idle", "moving": false, "swing": -1, "cast_t": 0.0}
		if mine:
			hero_node = n
			hero_anim = ap


func dev_models() -> bool:
	var par = game.get_parent() if game else null
	return par != null and not ("--classic-models" in OS.get_cmdline_user_args())


## Облик из подборки dev: [файл, масштаб] → конфиг твари; {} — оставить скелета.
func dev_cfg(u) -> Dictionary:
	var e: Array = []
	var k: String = u.kind
	if u is Object and game.dungeon and k == "wave" and u.size >= 30.0:
		e = DEV_BOSS[dun_theme(u.pos)]
	elif DEV_MON.has(k):
		var l: Array = DEV_MON[k]
		e = l[(u.get_instance_id() % l.size()) if u is Object else 0]
	if e.is_empty():
		return {}
	return {"scene": MON + String(e[0]) + ".glb", "attack": "Punch", "scale": float(e[1]), "move": "Run" if k == "wave" else "Walk", "dev": true}


func spawn_unit_visual(u) -> Dictionary:
	var c: Dictionary = CREATURES.get(u.kind, CREATURES.melee)
	if u.kind == "shadow":
		c = shadow_cfg(u)
	elif vkey(u) == "demon":
		c = DEMON_CFG   # демон арены: летающий Demon (Quaternius, CC0)
	elif dev_models():
		var dc := dev_cfg(u)
		if not dc.is_empty():
			c = dc
	var n: Node3D
	if c.has("beast"):
		n = make_beast(String(c.beast))
	else:
		n = make_character(c.scene, c.get("keep", []), c.scale, c.get("hide", []))
		if c.has("weapon"):
			attach(n, c.weapon, "handslot.r")
		if c.has("shield"):
			attach(n, c.shield, "handslot.l")
		for at in c.get("attach", []):
			attach(n, at[0], at[1])
		var tc: Color = c.get("tint", BONE if u.kind != "herald" else Color(0.75, 0.5, 0.6))
		var uv: int = int(u.get("variant")) if u is Object else 0
		if uv == 1:
			tc = Color(0.5, 0.56, 0.66)   # бронированная: холодная сталь
		elif uv == 2:
			tc = Color(0.62, 0.78, 1.0)   # тронутая Мглой: бледно-голубая
		if not c.get("dev", false):
			tint(n, tc)
		elif uv > 0:
			tint(n, tc.lerp(Color.WHITE, 0.45))
		if u.kind == "shadow":
			var srim: ShaderMaterial = rim_mat.duplicate()
			srim.set_shader_parameter("rim_col", Color(0.75, 0.3, 1.0))
			set_overlay(n, srim)
		if c.has("texture"):
			var tx: Texture2D = load(c.texture)
			for mi in n.find_children("*", "MeshInstance3D", true, false):
				for si in (mi as MeshInstance3D).mesh.get_surface_count():
					var om = mi.get_surface_override_material(si)
					if om is BaseMaterial3D:
						om.albedo_texture = tx
	if u is Object and vkey(u) == "demon":
		decorate_demon(n)
	elif u is Object and vkey(u).begins_with("dboss"):
		if c.get("dev", false):
			tint(n, DUN_COLS[dun_theme(u.pos)].lerp(Color.WHITE, 0.55))   # новые модели: босс комнаты в её цвете
		else:
			decorate_dboss(n, dun_theme(u.pos))
	var rim = null
	var ap := anim_of(n)
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	set_loop(ap, ["Walk", "Run", "Idle"])
	play(ap, c.move, 0.0)
	if ap:
		ap.seek(randf() * 1.0, true)
	n.position = to3(u.pos)
	return {"node": n, "anim": ap, "prev": u.pos, "prev_cd": u.cd_left, "prev_hp": 0.0, "blood_cd": 0.0, "acc": 0.0, "cfg": c, "kind": vkey(u)}


## Ключ пула визуала: боссы подземелья у каждой комнаты свои (облик не смешивается с обычными вожаками).
func vkey(u) -> String:
	if u is Object and game.arena_on and u.kind == "wave" and u.size >= 30.0:
		return "demon"
	if u is Object and game.dungeon and u.kind == "wave" and u.size >= 30.0:
		return "dboss%d" % dun_theme(u.pos)
	if u is Object and DEV_MON.has(u.kind) and dev_models():
		return "%s#%d" % [u.kind, u.get_instance_id() % DEV_MON[u.kind].size()]
	return u.kind


func dun_theme(p: Vector2) -> int:
	return clampi(int((p.x - game.DUN_X0) / game.DUN_PERIOD), 0, game.DUN_ROOMS - 1)


## Цвета комнат: Ржавчина, Пепел, Прилив, Тишина.
const DUN_COLS := [Color(0.85, 0.45, 0.2), Color(1.0, 0.3, 0.12), Color(0.25, 0.6, 0.95), Color(0.75, 0.5, 1.0)]


## Облик босса комнаты: цвет, светящиеся глаза, рога или корона, свет и аура под ногами.
func decorate_dboss(n: Node3D, room: int) -> void:
	var col: Color = DUN_COLS[room]
	tint(n, col.darkened(0.2))
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = col.lightened(0.3)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = col.darkened(0.7)
	# глаза
	for sx in [-1.0, 1.0]:
		var e := box(Vector3(0.09, 0.05, 0.05), glow)
		e.position = Vector3(0.08 * sx, 1.52, 0.2)
		n.add_child(e)
	# комнаты 0 и 2: рога, 1: шипы вдоль спины, 3: корона из шипов
	if room == 0 or room == 2:
		for sx in [-1.0, 1.0]:
			var h := PrismMesh.new()
			h.size = Vector3(0.12, 0.45 if room == 2 else 0.32, 0.12)
			var hm := MeshInstance3D.new()
			hm.mesh = h
			hm.material_override = dark
			hm.position = Vector3(0.18 * sx, 1.78, 0.0)
			hm.rotation.z = -0.5 * sx
			n.add_child(hm)
	elif room == 1:
		for k in 4:
			var sp := PrismMesh.new()
			sp.size = Vector3(0.12, 0.34, 0.12)
			var sm := MeshInstance3D.new()
			sm.mesh = sp
			sm.material_override = glow
			sm.position = Vector3(0, 1.45 - k * 0.2, -0.28)
			sm.rotation.x = -0.6
			n.add_child(sm)
	else:
		for k in 5:
			var a := TAU * k / 5.0
			var sp2 := PrismMesh.new()
			sp2.size = Vector3(0.1, 0.38, 0.1)
			var cm := MeshInstance3D.new()
			cm.mesh = sp2
			cm.material_override = glow
			cm.position = Vector3(cos(a) * 0.2, 1.85, sin(a) * 0.2)
			n.add_child(cm)
	# аура на земле
	var disc := MeshInstance3D.new()
	disc.mesh = ring_mesh_get()
	var m := ShaderMaterial.new()
	m.shader = ring_shader
	m.set_shader_parameter("col", col)
	m.set_shader_parameter("fade", 0.45)
	disc.material_override = m
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.position = Vector3(0, 0.05, 0)
	disc.scale = Vector3(1.8, 1, 1.8)
	n.add_child(disc)
	var lamp := OmniLight3D.new()
	lamp.light_color = col
	lamp.omni_range = 5.0
	lamp.light_energy = 1.2
	lamp.position = Vector3(0, 1.4, 0)
	n.add_child(lamp)


## Демон арены: тёмно-красный, крылья, рога, светящиеся глаза. Кузов (n.get_meta демона) гасится при невидимости.
func decorate_demon(n: Node3D) -> void:
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.55, 0.2)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.12, 0.05, 0.08)
	for sx in []:
		var e := box(Vector3(0.09, 0.05, 0.05), glow)
		e.position = Vector3(0.08 * sx, 1.52, 0.2)
		n.add_child(e)
		var h := PrismMesh.new()
		h.size = Vector3(0.14, 0.5, 0.14)
		var hm := MeshInstance3D.new()
		hm.mesh = h
		hm.material_override = dark
		hm.position = Vector3(0.2 * sx, 1.85, 0.0)
		hm.rotation.z = -0.4 * sx
		n.add_child(hm)
		var wing := box(Vector3(0.9, 0.04, 0.7), dark)   # крыло
		wing.position = Vector3(0.65 * sx, 1.2, -0.3)
		wing.rotation = Vector3(0.3, 0.0, -0.5 * sx)
		n.add_child(wing)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.35, 0.2)
	lamp.omni_range = 5.0
	lamp.light_energy = 1.2
	lamp.position = Vector3(0, 1.4, 0)
	n.add_child(lamp)
	lamp.set_meta("keep", true)   # свет и метка остаются при невидимости
	var disc := MeshInstance3D.new()
	disc.mesh = ring_mesh_get()
	var m := ShaderMaterial.new()
	m.shader = ring_shader
	m.set_shader_parameter("col", Color(0.9, 0.2, 0.3))
	m.set_shader_parameter("fade", 0.45)
	disc.material_override = m
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.position = Vector3(0, 0.05, 0)
	disc.scale = Vector3(2.0, 1, 2.0)
	disc.set_meta("keep", true)
	n.add_child(disc)


## Невидимый демон: тело скрыто, остаётся тёмная метка под ногами и огонёк (чтобы группа понимала, откуда ждать удар).
func set_demon_hidden(n: Node3D, hidden: bool) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		if not (mi as Node).has_meta("keep"):
			(mi as MeshInstance3D).visible = not hidden


## Тень героя: модель хозяина крыла, крупнее, почти чёрная с фиолетовым краем.
func shadow_cfg(u) -> Dictionary:
	var oh = game.hero_by_slot.get(u.bridge, game.heroes[0])
	var hc: Dictionary = HeroModels.get_cfg(oh.key)
	return {"scene": hc.scene, "keep": hc.get("keep", []), "hide": hc.get("hide", []), "attach": hc.get("attach", []), "attack": hc.attack,
		"scale": float(hc.scale) * 1.3, "move": "Run", "tint": Color(0.3, 0.2, 0.45)}


func set_overlay(n: Node, m: Material) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_overlay = m


# ======================= Кадр =======================

func _process(delta: float) -> void:
	if game == null:
		return
	var rd := delta  # реальное время кадра уже умножено на time_scale движком
	# в меню — по две модели за кадр; в бою добираем пул по одной раз в 4 кадра, без рывков
	if game.state != "play" or game.paused:
		if frame_i % 2 == 0:   # по одной модели раз в 2 кадра: две за кадр рвали музыку в меню (звук на том же потоке)
			prewarm_step()
	elif frame_i % 4 == 0:
		prewarm_step()
	warmup_step()
	if census_on and not _dbg_done and game.time > 15.0:
		_dbg_done = true
		debug_census()
	Prof.begin("w.hero"); sync_love(rd); sync_hero(rd); Prof.end("w.hero")
	Prof.begin("w.units"); sync_units(rd); Prof.end("w.units")
	Prof.begin("w.fx"); consume_fx(); update_effects(rd); sync_zones(rd); Prof.end("w.fx")
	Prof.begin("w.world"); update_world(rd); update_camera(rd); Prof.end("w.world")


var love_t := {}   # пара героев -> сколько секунд стоят вплотную


## Пасхалка: два героя вплотную дольше 3 с — над ними поднимаются сердечки. Считается локально по позициям, видно всем.
func sync_love(delta: float) -> void:
	var hs: Array = game.heroes
	for i in hs.size():
		for j in range(i + 1, hs.size()):
			var a = hs[i]
			var b = hs[j]
			var key: int = int(a.slot) * 16 + int(b.slot)
			if a.dead > 0.0 or b.dead > 0.0 or a.pos.distance_to(b.pos) > 44.0:
				love_t.erase(key)
				continue
			var t: float = float(love_t.get(key, 0.0)) + delta
			love_t[key] = t
			if t >= 3.0 and fmod(t - 3.0, 0.7) < delta:
				var mid: Vector3 = to3((a.pos + b.pos) * 0.5)
				spellfx.hearts(mid)


func sync_hero(delta: float) -> void:
	for h in game.heroes:
		var v: Dictionary = hero_vis.get(h.slot, {})
		if v.is_empty():
			continue
		var dead: bool = h.dead > 0.0
		if dead != v.dead_shown:
			v.dead_shown = dead
			hero_stop_act(v)
			if dead:
				hero_loco(v, "dead")
				gore.death(to3(h.pos), gore.RED, false, false)
			else:
				hero_loco(v, "idle")
				ring_fx(h.pos, 1.6, Color(0.6, 0.85, 1.0), 0.5)
		if dead:
			continue
		var p: Vector2 = h.pos
		var lift := 0.0   # Вознесение: герой парит над землёй
		for zz in game.zones:
			if zz.type == "ascend" and int(zz.get("own", -1)) == int(h.slot):
				lift = 1.8
		v["lift"] = lerpf(float(v.get("lift", 0.0)), lift, min(delta * 6.0, 1.0))
		v.node.position = to3(p) + Vector3(0, float(v.lift), 0)
		if game.abyss_floor > 0:
			_frost_shell(h, v)
		var ghost: bool = h.stealth_t > 0.0
		if ghost != v.get("ghost", false):
			v["ghost"] = ghost
			set_ghost(v.node, ghost)
		# ранили: красные брызги, не чаще раза в 0,25 с
		var hp: float = h.hp
		v["blood_cd"] = float(v.get("blood_cd", 0.0)) - delta
		if hp < float(v.get("prev_hp", hp)) - 0.5 and v.blood_cd <= 0.0:
			v.blood_cd = 0.25
			var hd := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
			var mhp: float = float(h.d.get("max_hp", 200.0)) if h.d is Dictionary else 200.0
			gore.hit(to3(p, 1.0), hd, gore.RED, clamp((float(v.get("prev_hp", hp)) - hp) / max(mhp, 1.0) * 6.0, 0.2, 1.0))
		v["prev_hp"] = hp
		# лечение в свете Маяка: золотисто-зелёные искры и кольцо у ног, пока здоровье не полное
		var mhp2: float = float(h.d.get("max_hp", 200.0)) if h.d is Dictionary else 200.0
		v["heal_cd"] = float(v.get("heal_cd", 0.0)) - delta
		var healing: bool = p.distance_to(game.LH) < game.ISLAND_R and hp < mhp2 - 0.5
		if healing and v.heal_cd <= 0.0:
			v.heal_cd = 0.45
			spellfx.heal_pulse(to3(p), not v.get("was_healing", false))
		v["was_healing"] = healing
		var moved: bool = p.distance_to(v.last_pos) > 0.5
		var face: Vector2 = h.dir
		v.moving = moved
		hero_loco(v, "run" if moved else "idle")
		# автоатака: кулдаун вырос (у гостей тоже — он приходит в снимке); замахи по очереди
		# длительное умение (вихрь, Громоотвод): клип повторяется, пока умение действует, замахи не перебивают
		var hold := hero_hold(h, v)
		if hold != "" and v.tree != null:
			var part := "full" if (hold in FULL_BODY_HOLDS or not moved) else "upper"
			if not v.tree.get("parameters/%s/active" % part) or v.get("hold_part", "") != part:
				v["hold_part"] = part
				hero_act(v, hold, v.anim.get_animation(hold).length, 1.0, true, part)
		elif v.get("hold_part", "") != "":
			v["hold_part"] = ""
		if hold == "" and h.attack_cd_left > v.prev_cd + 0.01:
			var sw: Array = v.cfg.get("attacks", [v.cfg.get("attack", "Chop")])
			v.swing = (int(v.swing) + 1) % sw.size()
			hero_act(v, sw[v.swing], clampf(h.attack_cd_left * 0.85, 0.35, 0.8), 1.4)
		v.prev_cd = h.attack_cd_left
		v.last_pos = p
		var target_yaw := atan2(face.x, face.y)
		v.node.rotation.y = lerp_angle(v.node.rotation.y, target_yaw, clamp(delta * 14.0, 0.0, 1.0))


var pools := {}          # kind -> [visual dict]
var frame_i := 0
const SPAWN_BUDGET := 12  # тварей из пула за кадр (дёшево)
const FRESH_BUDGET := 1   # новых моделей за кадр: создание ~5 мс, иначе волна с трёх мостов даёт рывок
const CORPSE_T := 6.5    # сколько тело лежит (с кровью), последние 0,6 с уходит под землю
const MAX_CORPSES := 18

func take_visual(u) -> Dictionary:
	var pool: Array = pools.get(vkey(u), [])
	var v: Dictionary
	if pool.size() > 0:
		v = pool.pop_back()
		v.node.visible = true
		v.node.position.y = 0
	else:
		v = spawn_unit_visual(u)
	v.prev = u.pos
	v.prev_cd = u.cd_left
	v.prev_hp = u.hp
	v.blood_cd = 0.0
	v.acc = 0.0
	v.node.position = to3(u.pos)
	play(v.anim, v.cfg.move, 0.0)
	return v


func release_visual(kind: String, v: Dictionary) -> void:
	if kind == "shadow":
		v.node.queue_free()   # у каждого героя своя Тень: в общий пул не кладём
		return
	v.node.visible = false
	if not pools.has(kind):
		pools[kind] = []
	pools[kind].append(v)


# ======================= Прогрев =======================
## Первый показ каждого эффекта тормозил: браузер (на iPhone — особенно) компилирует шейдер
## при первой отрисовке материала. Пока игрок в меню/выборе героя (3D закрыто интерфейсом),
## рисуем у камеры по разу все эффекты умений, частицы, зоны, кровь и модели тварей, потом убираем.
var warm_frames := -1
var warm_zones: Array = []
var warm_pps: Array = []

func start_warmup() -> void:
	if "fx" in off:
		return
	warm_frames = 4
	var p: Vector3 = cam_target
	var to := p + Vector3(3, 0, 0)
	spellfx.quiet = true
	var ids: Array = []
	var hc: Dictionary = Cfg.load_json("heroes")
	var hs: Dictionary = hc.get("heroes", hc)
	for k in hs:
		if hs[k] is Dictionary:
			for a in hs[k].get("abilities", []):
				ids.append(String(a.id))
	for id in ids:
		spellfx.on_cast(id, p, to, 120.0)
	for rec in spellfx.RECIPES:
		spellfx.burst(rec, p + Vector3(0, 1, 0), Color.WHITE)
	spellfx.on_bolt_strike(p, 1.5)
	spellfx.on_shell(p)
	spellfx.on_impact(p, 0.5)
	spellfx.heal_pulse(p, true)
	spellfx.on_nest_die(p)
	spellfx.quiet = false
	for id in ids + ["wall"]:
		var z := {"type": id, "pos": game.LH + Vector2(120, 0), "r": 90.0, "col": Color(1, 0.8, 0.5), "t": 5.0,
			"hp": 100.0, "max_hp": 100.0, "x": game.LH.x + 120.0, "b": 0, "dir": Vector2(1, 0)}
		var v := make_zone(z)
		warm_zones.append(v.root)
	if flame_mat:
		# пламя огней крыла: до открытия крыла скрыто, шейдер собираем заранее
		var wf := MeshInstance3D.new()
		wf.mesh = BoxMesh.new()
		wf.material_override = flame_mat
		wf.position = p + Vector3(0, 1, 0)
		add_child(wf)
		warm_zones.append(wf)
	# модели тварей: шейдеры компилируются при первой отрисовке, а пулёные модели скрыты —
	# показываем по одной каждого вида у камеры на время прогрева (без этого рывок при первом выходе)
	var wi := 0
	for kind in CREATURES:
		if kind == "shadow":
			continue
		var wu := {"kind": kind, "pos": game.NEST_POS, "cd_left": 0.0}
		var wv := spawn_unit_visual(wu)
		wv.node.position = p + Vector3(-2.0 + wi * 1.2, 0, 2.5)
		warm_zones.append(wv.node)
		wi += 1
	if gore:
		gore.hit(p + Vector3(0, 1, 0), Vector3(1, 0, 0), gore.VIOLET, 1.0)
		gore.death(p, gore.RED, true)
	# на выборе героя время стоит (time_scale = 0) — частицы сами не появятся, просчитаем их сразу
	var pps: Array = []
	for b in spellfx.bursts:
		pps.append(b.node)
	for r in warm_zones:
		pps.append_array(r.find_children("*", "CPUParticles3D", true, false))
	for pp in pps:
		pp.preprocess = 0.3
		pp.restart()
	warm_pps = pps
	for kind in CREATURES:
		if not prewarm.has(kind):
			prewarm[kind] = 1


func warmup_step() -> void:
	if warm_frames < 0:
		return
	warm_frames -= 1
	if warm_frames >= 0:
		return
	for pp in warm_pps:
		if is_instance_valid(pp):
			pp.preprocess = 0.0
			pp.restart()          # стираем уже просчитанные частицы, иначе висят в меню
			pp.emitting = false
	warm_pps.clear()
	spellfx.flush()
	for r in warm_zones:
		r.queue_free()
	warm_zones.clear()
	if gore:
		gore.clear()


## Заранее создаём модели тварей, по несколько за кадр, пока игрок выбирает героя.
## Большая волна поздно — до ~10 тварей и вожак на каждый мост: с тремя мостами это ~30 моделей.
var prewarm := {"melee": 18, "ranged": 18, "wave": 30, "herald": 3}
func prewarm_step() -> void:
	for kind in prewarm.keys():
		if prewarm[kind] > 0:
			prewarm[kind] -= 1
			var fake := {"kind": kind, "pos": game.NEST_POS, "cd_left": 0.0}
			var v := spawn_unit_visual(fake)
			v.kind = kind
			release_visual(kind, v)
			return


func sync_units(delta: float) -> void:
	frame_i += 1
	var alive := {}
	var spawned := 0
	var fresh := 0
	var n_units: int = game.enemies.size()
	# при толпе анимации считаем через кадр или два (по очереди), за кадром — реже всего
	var step := 1 if n_units <= 16 else (2 if n_units <= 36 else (3 if n_units <= 120 else 4))
	var idx := 0
	# dev: анимация LOD по расстоянию до героя (скелеты считаются на процессоре, дальние — реже)
	var lod_on: bool = n_units > 16 and not ("--nolod" in OS.get_cmdline_user_args())
	var lh = game.local_hero() if lod_on else null
	for u in game.enemies:
		alive[u] = true
		if not units.has(u):
			if spawned >= SPAWN_BUDGET:
				continue
			if pools.get(vkey(u), []).is_empty():
				if fresh >= FRESH_BUDGET:
					continue
				fresh += 1
			spawned += 1
			Prof.begin("w.spawn"); units[u] = take_visual(u); Prof.end("w.spawn")
			units[u].kind = vkey(u)
			if "units" in off:
				units[u].node.visible = false
		var v: Dictionary = units[u]
		var n: Node3D = v.node
		var dp: Vector2 = u.pos - v.prev
		n.position = to3(u.pos)
		if vkey(u) == "demon":
			n.position.y = 1.4 + 0.25 * sin(Time.get_ticks_msec() * 0.003)   # парит
			var hid: bool = (game.arena_bs & 2) != 0
			if hid != v.get("hid", false):
				v["hid"] = hid
				set_demon_hidden(n, hid)
		var lying: bool = u.size >= 30.0 and game.dungeon and (game.dun_bs & 8) != 0 and vkey(u) == "dboss%d" % (game.DUN_ROOMS - 1)
		if lying != v.get("lying", false):   # финальный босс пал и смеётся: лежит, потом встаёт
			v["lying"] = lying
			play(v.anim, "Death" if lying else v.cfg.move, 0.05, 1.0)
		if lying:
			v.prev = u.pos
			v.acc = 0.0
			v.anim.advance(delta)
			continue
		var ap: AnimationPlayer = v.anim
		var attacked: bool = u.cd_left > v.prev_cd + 0.01
		v["ally"] = u.ally
		if attacked:
			# удар: смотрим на цель (герой рядом или Маяк; у призыва — ближайшая тварь)
			var th = game.nearest_hero(u.pos, game.AGGRO_R * 1.8)
			var tgt: Vector2 = th.pos if th != null else game.LH
			if u.ally:
				tgt = nearest_foe(u.pos, tgt)
			var dir: Vector2 = tgt - u.pos
			n.rotation.y = atan2(dir.x, dir.y)
			play(ap, v.cfg.attack, 0.05, 1.4)
			ap.queue(v.cfg.move)
		elif dp.length() > 0.05:
			n.rotation.y = lerp_angle(n.rotation.y, atan2(dp.x, dp.y), clamp(delta * 10.0, 0.0, 1.0))
			if ap and (ap.current_animation == "Idle" or not ap.is_playing()):
				play(ap, v.cfg.move, 0.15)
		v.prev = u.pos
		v.prev_cd = u.cd_left
		# получила урон: фиолетовые брызги от бьющего (не чаще раза в 0,15 с на тварь)
		v.blood_cd -= delta
		if u.hp < v.prev_hp - 0.01 and v.blood_cd <= 0.0 and Settings.gore:
			v.blood_cd = 0.15
			var th2 = game.nearest_hero(u.pos, 400.0)
			var bd := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
			if th2 != null and th2.pos.distance_to(u.pos) > 1.0:
				bd = (to3(u.pos) - to3(th2.pos)).normalized()
			gore.hit(n.position + Vector3(0, 0.9 * v.cfg.scale, 0), bd, gore.VIOLET, clamp((v.prev_hp - u.hp) / max(u.max_hp, 1.0) * 3.0, 0.15, 1.0))
		v.prev_hp = u.hp
		var k: float = 1.0 + (0.12 * u.hit_t / 0.12 if u.hit_t > 0.0 else 0.0)
		if u.kind == "wave" and u.size > 24.0:
			k *= u.size / 20.0   # вожак волны крупнее
		n.scale = Vector3.ONE * v.cfg.scale * k
		# ручной шаг анимации
		v.acc += delta
		var on_screen: bool = cam.is_position_in_frustum(n.position + Vector3(0, 1, 0))
		var my_step: int = step if on_screen else 8
		if lod_on and lh != null and on_screen:
			var dd: float = u.pos.distance_to(lh.pos)
			if dd > 900.0:
				my_step = maxi(my_step, 8)
			elif dd > 500.0:
				my_step = maxi(my_step, 6)
			elif dd > 300.0:
				my_step = maxi(my_step, 4)
		if attacked or (frame_i + idx) % my_step == 0:
			ap.advance(v.acc)
			v.acc = 0.0
		idx += 1
	for u in units.keys():
		if not alive.has(u):
			var v: Dictionary = units[u]
			if v.get("ally", false):
				# призыв ушёл: дымка Мглы, без тела и крови
				puff(v.prev, Color(0.55, 0.65, 1.0))
				release_visual(v.kind, v)
				units.erase(u)
				continue
			play(v.anim, "Death", 0.05, 1.3)
			# с кровью тела лежат дольше; без неё — как раньше, сразу уходят в Мглу
			corpses.append({"v": v, "t": CORPSE_T if Settings.gore else 1.6, "anim_t": 1.2})
			if Settings.gore:
				gore.death(to3(u.pos), gore.VIOLET, u.kind in ["wave", "herald"])
			else:
				puff(u.pos, Color(0.55, 0.3, 0.8))
			units.erase(u)
	# тел слишком много (большая волна): старые уходят раньше, чтобы не держать лишние модели
	var extra := corpses.size() - MAX_CORPSES
	for c in corpses.duplicate():
		if extra > 0 and c.t > 0.6:
			c.t = 0.6
			extra -= 1
		c.t -= delta
		var cv: Dictionary = c.v
		# анимацию смерти доигрываем и замираем: лежащее тело анимацию не считает
		if c.anim_t > 0.0:
			c.anim_t -= delta
			cv.anim.advance(delta)
		if c.t < 0.6:
			cv.node.position.y -= delta * 1.5
		if c.t <= 0:
			release_visual(cv.kind, cv)
			corpses.erase(c)


## Эффекты симуляции (выстрелы, кольца) превращаем в 3D и подписи.
func consume_fx() -> void:
	if "fx" in off:
		for f in game.fx: f["seen"] = true
		for tx in game.texts: tx["seen"] = true
		return
	for f in game.fx:
		if f.get("seen", false):
			continue
		f["seen"] = true
		if f.type == "shot":
			var shooter = game.nearest_hero(f.a, 4.0)
			var hk: String = String(f.get("hk", ""))   # умение героя (отскок цепной молнии стартует не у героя)
			var hero_shot: bool = shooter != null or hk != ""
			var hc: Dictionary = HeroModels.get_cfg(shooter.key) if shooter != null else {}
			var basic: bool = hero_shot and absf(float(f.max) - 0.12) < 0.005  # обычная атака героя
			if basic and shooter != null and game.is_dev_build() and spellfx.basic_attack(String(shooter.key), f.a, f.b):
				pass  # dev: эффекты авто-атаки по типу героя
			elif basic and hc.get("melee", false):
				spark(to3(f.b, 1.0), Color(1.0, 0.85, 0.6))  # удар клинком: искры на цели
			elif basic:
				bolt(f.a, f.b, hc.get("bolt", Color(1.0, 0.7, 0.3)), f.max)
			elif hero_shot:
				if hk == "" or not spellfx.skill_shot(hk, f.a, f.b, f.col, f.max):
					bolt(f.a, f.b, f.col, max(float(f.max), 0.2))  # снаряд умения
			else:
				bolt(f.a, f.b, Color(0.75, 0.35, 1.0), f.max)
		elif f.type == "cast":
			var hs = game.hero_by_slot.get(int(f.get("hero", -1)))
			if hs == null:
				hs = game.nearest_hero(f.p, 4.0)
			var hv: Dictionary = hero_vis.get(hs.slot, {}) if hs != null else {}
			if not hv.is_empty() and not hv.dead_shown:
				var cs: Dictionary = hv.cfg.get("casts", {})
				var ca: String = cs.get(f.get("id", ""), hv.cfg.get("cast", "Cast"))
				# Длинные клипы (призыв, взмах руками) играем дольше, но не дольше 1,5 с
				var cl: float = hv.anim.get_animation(ca).length if hv.anim and hv.anim.has_animation(ca) else 0.9
				hero_act(hv, ca, clampf(cl / 1.8, 0.9, 1.5), 1.3, true)
			spellfx.on_cast(String(f.get("id", "")), to3(f.p), to3(f.get("to", f.p)), float(f.get("r", 100.0)))
		elif f.type == "impact":
			spellfx.on_impact(to3(f.p), float(f.get("k", 0.4)))
		elif f.type == "pillar":
			spellfx.on_pillar(to3(f.p), float(f.get("k", 1.0)))
		elif f.type == "lbeam":
			spellfx.on_lbeam(to3(f.a), to3(f.b), float(f.get("w", 60.0)))
		elif f.type == "boom":
			spellfx.on_boom(to3(f.p), float(f.get("r", 62.0)))
		elif f.type == "shell_hit":
			spellfx.on_shell(to3(f.p))
		elif f.type == "bolt_strike":
			spellfx.on_bolt_strike(to3(f.p), float(f.get("r", 40.0)) / S)
		elif f.type == "nest_die":
			spellfx.on_nest_die(to3(f.p))
		elif f.type == "ring":
			if f.p.distance_to(game.LH) < 2.0 and f.r < 60:
				lamp_flicker()
			else:
				ring_fx(f.p, f.r / S * 1.15, f.col, f.max + 0.15)
	# всплывающие числа рисует overlay.gd в 2D: это дешевле, чем 3D-подписи


var bolt_pool: Array = []
var bolt_mesh: SphereMesh
var bolt_mats := {}
func bolt(a: Vector2, b: Vector2, col: Color, life: float) -> void:
	var mi: MeshInstance3D
	if bolt_pool.size() > 0:
		mi = bolt_pool.pop_back()
		mi.visible = true
	else:
		if bolt_mesh == null:
			bolt_mesh = SphereMesh.new()
			bolt_mesh.radius = 0.16
			bolt_mesh.height = 0.32
			bolt_mesh.radial_segments = 8
			bolt_mesh.rings = 4
		mi = MeshInstance3D.new()
		mi.mesh = bolt_mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	if not bolt_mats.has(col):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = col * 2.5
		bolt_mats[col] = m
	mi.material_override = bolt_mats[col]
	effects.append({"node": mi, "t": life, "max": life, "kind": "bolt", "a": to3(a, 1.3), "b": to3(b, 1.0), "col": col})


var ring_pool: Array = []
var ring_mesh: PlaneMesh
func ring_fx(p: Vector2, radius: float, col: Color, life: float) -> void:
	var mi: MeshInstance3D
	var m: ShaderMaterial
	if ring_pool.size() > 0:
		mi = ring_pool.pop_back()
		mi.visible = true
		m = mi.material_override
	else:
		if ring_mesh == null:
			ring_mesh = PlaneMesh.new()
			ring_mesh.size = Vector2(2, 2)
		mi = MeshInstance3D.new()
		mi.mesh = ring_mesh
		m = ShaderMaterial.new()
		m.shader = ring_shader
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	m.set_shader_parameter("col", col)
	mi.position = to3(p, 0.15)
	effects.append({"node": mi, "t": life, "max": life, "kind": "ring", "r": radius, "mat": m})


func flash_light(p: Vector2) -> void:
	var ol := OmniLight3D.new()
	ol.light_color = Color(1.0, 0.9, 0.6)
	ol.light_energy = 6.0
	ol.omni_range = 7.0
	ol.position = to3(p, 1.5)
	add_child(ol)
	effects.append({"node": ol, "t": 0.45, "max": 0.45, "kind": "light", "e": 6.0})


var puff_pool: Array = []
var puff_mat: StandardMaterial3D
func puff(p: Vector2, col: Color) -> void:
	var pp: CPUParticles3D
	if puff_pool.size() > 0:
		pp = puff_pool.pop_back()
	else:
		pp = CPUParticles3D.new()
		pp.one_shot = true
		pp.amount = 10
		pp.lifetime = 0.8
		pp.explosiveness = 0.9
		pp.direction = Vector3.UP
		pp.spread = 60
		pp.initial_velocity_min = 1.0
		pp.initial_velocity_max = 2.5
		pp.gravity = Vector3(0, 0.5, 0)
		pp.scale_amount_min = 0.4
		pp.scale_amount_max = 0.9
		var qm := QuadMesh.new()
		qm.size = Vector2(0.6, 0.6)
		if puff_mat == null:
			puff_mat = StandardMaterial3D.new()
			puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			puff_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			puff_mat.vertex_color_use_as_albedo = true
			puff_mat.albedo_texture = soft_dot()
		qm.material = puff_mat
		pp.mesh = qm
		var g := Gradient.new()
		g.set_color(0, Color(col, 0.8))
		g.set_color(1, Color(col, 0.0))
		pp.color_ramp = g
		add_child(pp)
	pp.position = to3(p, 0.8)
	pp.restart()
	pp.emitting = true
	effects.append({"node": pp, "t": 1.0, "max": 1.0, "kind": "puff"})


var _dot: Texture2D
func soft_dot() -> Texture2D:
	if _dot:
		return _dot
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	gt.gradient = g
	gt.width = 32
	gt.height = 32
	_dot = gt
	return _dot


var flicker_t := 0.0
func lamp_flicker() -> void:
	flicker_t = 0.15


func update_effects(delta: float) -> void:
	for e in effects.duplicate():
		e.t -= delta
		var k: float = clamp(1.0 - e.t / e.max, 0.0, 1.0)
		match e.kind:
			"bolt":
				e.node.position = e.a.lerp(e.b, k)
			"ring":
				var r: float = e.r * (0.35 + 0.65 * sqrt(k))
				e.node.scale = Vector3(r, 1, r)
				e.mat.set_shader_parameter("fade", 1.0 - k)
			"light":
				e.node.light_energy = e.e * (1.0 - k)
		if e.t <= 0:
			effects.erase(e)
			match e.kind:
				"bolt":
					e.node.visible = false
					bolt_pool.append(e.node)
					spark(e.b, e.col)
				"ring":
					e.node.visible = false
					ring_pool.append(e.node)
				"spark":
					e.node.visible = false
					spark_pool.append(e.node)
				"puff":
					puff_pool.append(e.node)
				_:
					e.node.queue_free()
	for l in labels.duplicate():
		l.t -= delta
		l.node.position.y += delta * 1.2
		l.node.modulate.a = clamp(l.t * 2.0, 0.0, 1.0)
		l.node.outline_modulate.a = l.node.modulate.a
		if l.t <= 0:
			l.node.queue_free()
			labels.erase(l)


var spark_pool: Array = []
var spark_mats := {}
func spark(p: Vector3, col: Color) -> void:
	var mi: MeshInstance3D
	if spark_pool.size() > 0:
		mi = spark_pool.pop_back()
		mi.visible = true
	else:
		mi = MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(1.2, 1.2)
		mi.mesh = qm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	if not spark_mats.has(col):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.albedo_texture = soft_dot()
		m.albedo_color = col * 1.5
		spark_mats[col] = m
	mi.material_override = spark_mats[col]
	mi.position = p
	effects.append({"node": mi, "t": 0.18, "max": 0.18, "kind": "spark"})


var key_node: Node3D   # ключ Бездны: парит над головой носителя или лежит на полу


func make_key_node() -> Node3D:
	var n := Node3D.new()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.82, 0.25)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.7, 0.15)
	m.emission_energy_multiplier = 1.6
	m.metallic = 0.8
	m.roughness = 0.3
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.17
	tm.outer_radius = 0.34
	ring.mesh = tm
	ring.rotation_degrees = Vector3(90, 0, 0)
	ring.position = Vector3(0, 0.55, 0)
	ring.material_override = m
	n.add_child(ring)
	var shaft := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 0.8, 0.12)
	shaft.mesh = bm
	shaft.position = Vector3(0, -0.05, 0)
	shaft.material_override = m
	n.add_child(shaft)
	for k in 2:
		var tooth := MeshInstance3D.new()
		var tb := BoxMesh.new()
		tb.size = Vector3(0.3, 0.1, 0.1)
		tooth.mesh = tb
		tooth.position = Vector3(0.17, -0.3 + k * 0.2, 0)
		tooth.material_override = m
		n.add_child(tooth)
	var gl := OmniLight3D.new()
	gl.light_color = Color(1.0, 0.8, 0.3)
	gl.omni_range = 5.0
	gl.light_energy = 1.2
	gl.position = Vector3(0, 0.3, 0)
	n.add_child(gl)
	add_child(n)
	return n


func update_key_vis(delta: float) -> void:
	if not game.key_on:
		if key_node:
			key_node.visible = false
		return
	if key_node == null:
		key_node = make_key_node()
	key_node.visible = true
	var carrier = game.key_carrier()
	var bob := sin(game.time * 3.0) * 0.12
	var target: Vector3
	if carrier != null:
		var v: Dictionary = hero_vis.get(carrier.slot, {})
		var base: Vector3 = v.node.position if not v.is_empty() else to3(carrier.pos)
		target = base + Vector3(0, 3.6 + bob, 0)
	else:
		target = to3(game.key_pos) + Vector3(0, 0.9 + bob, 0)
	key_node.position = key_node.position.lerp(target, min(delta * 14.0, 1.0)) if key_node.position.distance_to(target) < 8.0 else target
	key_node.rotation.y += delta * 2.0


func update_world(delta: float) -> void:
	update_key_vis(delta)
	var ratio: float = clamp(game.light / game.light_max, 0.0, 1.0)
	# Радиус света Маяка: тот же, что рисовала 2D-версия
	var lr: float = game.light_radius() / S
	# Тьма своего героя сужает обзор (виньетка в том же слое Мглы — без лишнего прохода)
	var lh_me = game.local_hero()
	var dk: float = (lh_me.dark / 100.0) if lh_me else 0.0
	dark_vis = move_toward(dark_vis, dk, delta * 1.5)
	for m in mist_mats:
		m.set_shader_parameter("light_r", lr)
		m.set_shader_parameter("dark", dark_vis)
	update_wings_vis()
	abyss_mat.set_shader_parameter("light_r", lr)
	flicker_t -= delta
	var fl := 0.4 if flicker_t > 0 else 1.0
	lamp.light_energy = 2.5 * ratio * fl   # гаснет вместе с Маяком
	lamp.omni_range = 8.0 + game.ISLAND_GROW / S + 9.0 * ratio   # свет достаёт до края площади
	if lh_glow:
		var gr: float = lr * 0.55
		lh_glow.scale = Vector3(gr, 1, gr)
		lh_glow.material_override.set_shader_parameter("fade", 0.45 * ratio * fl)
	(lamp_core.material_override as StandardMaterial3D).emission_energy_multiplier = 2.8 * ratio * fl
	beam_pivot.rotation.y += delta * 0.6
	beam_pivot.visible = ratio > 0.02
	for b in beam_pivot.get_children():
		(b as MeshInstance3D).material_override.set_shader_parameter("strength", 0.11 * ratio)
	# Шторм: всё темнеет и краснеет
	var storm: bool = game.storm
	sun.light_energy = lerp(sun.light_energy, 0.1 if (game.dungeon or game.arena_on) else (0.4 if storm else SUN_E), delta)
	sun.light_color = sun.light_color.lerp(Color(0.85, 0.5, 0.7) if storm else MOON, delta)
	env.ambient_light_color = env.ambient_light_color.lerp((Color(0.22, 0.34, 0.2) if dun_smoke_on else Color(0.22, 0.2, 0.34)) if (game.dungeon or game.arena_on) else (Color(0.5, 0.22, 0.4) if storm else AMBIENT), delta)
	# Лавки: круг ярче, когда свой герой может торговать
	var me = game.local_hero()
	if game.arena_on:
		if arena_view == null:
			arena_view = ArenaView.new()
			add_child(arena_view)
			arena_view.setup(self, game)
		arena_view.update(delta)
	if game.dungeon:
		if game.abyss_floor > 0:
			update_maze(delta)
			update_traps()
		else:
			if not dun_built:
				build_dungeon()
			while dun_shops_built < game.dun_shops.size():
				build_shop(game.dun_shops[dun_shops_built])
				dun_shops_built += 1
			for k in dun_fire_nodes.size():
				dun_fire_nodes[k].visible = k < game.dun_cleared
			update_traps()
			dun_exit_node.visible = game.dun_cleared >= game.DUN_ROOMS
			var smoke: bool = (game.dun_bs & 4) != 0
			if dun_smoke and smoke != dun_smoke_on:
				dun_smoke_on = smoke
				dun_smoke.emitting = smoke
			var tl = game.local_hero()
			if tl and dun_torch:
				dun_torch.position = to3(tl.pos, 2.2)
				dun_torch_t -= delta
				if dun_torch_t <= 0.0:
					dun_torch_t = 0.4
					update_torch_lights(to3(tl.pos))
	var np: int = game.n_players()
	var tnow := Time.get_ticks_msec() * 0.001
	for i in portal_glows.size():
		if not is_instance_valid(portal_glows[i]):
			break
		var pi: Dictionary = portal_info[i]
		var shown: bool = i < np   # столько порталов, сколько открытых линий
		if is_instance_valid(pi.node):
			pi.node.visible = shown
		if is_instance_valid(pi.rune):
			pi.rune.visible = shown
		portal_glows[i].visible = shown and game.fire[i] >= 1.0
		# герой стоит в своём портале с ключом: портал вспыхивает, под ним золотое кольцо
		var here := false
		for h in game.heroes:
			if h.slot == i and h.online and h.dead <= 0.0 and game.has_key(h) and h.pos.distance_to(game.portal_pos(i)) < game.PORTAL_R:
				here = true
		if not is_instance_valid(pi.halo):
			continue
		pi.halo.visible = here
		if here:
			pi.hm.set_shader_parameter("fade", 0.7 + 0.3 * sin(tnow * 6.0))
			pi.halo.scale = Vector3.ONE * (game.PORTAL_R / S) * (1.0 + 0.06 * sin(tnow * 6.0))
		pi.lamp.light_energy = 6.0 if here else 1.8
		pi.beam.albedo_color.a = 0.3 if here else 0.07
	animate_portals()
	for sr in shop_rings:
		var inside: bool = me != null and me.dead <= 0 and me.pos.distance_to(sr.shop.pos) <= float(sr.shop.range)
		var f: float = 0.3 + 0.08 * sin(Time.get_ticks_msec() * 0.004) if inside else 0.1
		if sr.shop.get("off", false):
			f = 0.0
		sr.mat.set_shader_parameter("fade", f)
		if sr.has("lamp"):
			sr.lamp.visible = not sr.shop.get("off", false)
	# Гнездо
	for nc in nest_cores:
		var core: MeshInstance3D = nc.core
		var ns: Dictionary = nc.nest
		if core == null or ns.is_empty():
			continue
		core.visible = ns.hp > 0
		core.rotation.y += delta * 0.8
		core.position.y = 1.9 + sin(Time.get_ticks_msec() * 0.002) * 0.2
		var pulse := 0.9 + (1.0 if storm else 0.0) + (1.5 if ns.hit_t > 0 else 0.0)
		(core.material_override as StandardMaterial3D).emission_energy_multiplier = pulse


## Подземелье (по требованию, когда game.dungeon): 4 комнаты, перед каждой коридор; тёмный пол, стены,
## костёр в каждой комнате (горит после босса) и круг выхода (когда убиты все боссы).
## Спуск в Бездну (dev): сцена текущего этажа; пересобирается при каждой загрузке этажа (abyss_run.built_id).
func build_maze() -> void:
	var run = game.abyss_run
	var data: Dictionary = run.data
	maze_built_id = run.built_id
	if maze_root and is_instance_valid(maze_root):
		maze_root.queue_free()
	maze_root = Node3D.new()
	add_child(maze_root)
	var old_bp = build_parent
	build_parent = maze_root
	var cfg: Dictionary = run.cfg
	var fl := StandardMaterial3D.new()
	fl.albedo_color = Color(cfg.floor[0], cfg.floor[1], cfg.floor[2])
	fl.roughness = 1.0
	var wl := StandardMaterial3D.new()
	wl.albedo_color = Color(cfg.wall[0], cfg.wall[1], cfg.wall[2]) * 2.2
	wl.albedo_texture = _brick_tex()
	wl.uv1_triplanar = true
	wl.uv1_world_triplanar = true
	wl.uv1_scale = Vector3(0.35, 0.35, 0.35)
	wl.roughness = 1.0
	var w: int = data.w
	var B: float = AbyssScript.BLOCK
	var org: Vector2 = data.origin
	var fn := box(Vector3(w * B / S, 0.3, w * B / S), fl)
	fn.position = to3(org + Vector2(w, w) * B * 0.5, -0.15)
	maze_root.add_child(fn)
	# стены: подряд идущие блоки стены в ряду, у которых есть пол по соседству, склеиваем в одну коробку
	for by in w:
		var bx := 0
		while bx < w:
			if not _maze_edge(data, bx, by):
				bx += 1
				continue
			var ex := bx
			while ex + 1 < w and _maze_edge(data, ex + 1, by):
				ex += 1
			var wn := box(Vector3((ex - bx + 1) * B / S, 3.0, B / S), wl)
			wn.position = to3(org + Vector2((bx + ex + 1) * 0.5, by + 0.5) * B, 1.3)
			maze_root.add_child(wn)
			bx = ex + 1
	# пол единого цвета на весь этаж (комнаты не перекрашиваем: свой цвет только у этажа)
	maze_fire = _dun_campfire(data.fire, maze_root)
	maze_fire.visible = true
	if not data.arena:
		var ex2 := make_portal(Color(0.5, 0.8, 1.0), 0.0)
		ex2.node.position = to3(data.stairs, 0.05)
		maze_root.add_child(ex2.node)
		maze_stairs_fx = ex2.fx
		maze_stairs_fx.visible = false
	else:
		maze_stairs_fx = null
	_maze_decor(data, cfg)
	build_shop(run.shop)
	if maze_torch == null:
		maze_torch = OmniLight3D.new()
		maze_torch.light_color = Color(1.0, 0.78, 0.5)
		maze_torch.omni_range = 11.0
		maze_torch.light_energy = 1.8
		add_child(maze_torch)
	build_parent = old_bp


## Факелы на стенах и предметы вдоль стен, колонны в комнатах (бюджет ограничен ради телефонов).
func _maze_decor(data: Dictionary, cfg: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(data.seed) * 13 + int(data.floor)
	var B: float = AbyssScript.BLOCK
	var w: int = data.w
	var floor_i: int = int(data.floor)
	var bracket := StandardMaterial3D.new()
	bracket.albedo_color = Color(0.12, 0.1, 0.09)
	var flame_col := Color(1.0, 0.62, 0.2)
	if floor_i == 2:
		flame_col = Color(0.5, 1.0, 0.35)
	elif floor_i == 3:
		flame_col = Color(0.55, 0.8, 1.0)
	elif floor_i == 4:
		flame_col = Color(1.0, 0.3, 0.25)
	var flame_m := StandardMaterial3D.new()
	flame_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_m.albedo_color = flame_col
	var halo_m := StandardMaterial3D.new()   # мягкий ореол вокруг пламени
	halo_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_m.albedo_color = Color(flame_col.r, flame_col.g, flame_col.b, 0.22)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(cfg.wall[0] * 3.0 + 0.25, cfg.wall[1] * 1.5, cfg.wall[2] * 1.5).clamp()
	maze_torches.clear()
	var props := 0
	var torches := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for by in w:
		for bx in w:
			if AbyssScript.is_wall(data, bx, by):
				continue
			var c: Vector2 = AbyssScript.block_center(data, bx, by)
			if c.distance_to(data.start) < B * 1.2:
				continue
			for d in dirs:
				if not AbyssScript.is_wall(data, bx + d.x, by + d.y):
					continue
				var wp: Vector2 = c + Vector2(d) * (B * 0.5 - 14.0)   # у самой стены, внутри
				var r := rng.randf()
				if r < 0.22 and torches < 70:
					torches += 1
					var tp := to3(wp, 1.9)
					var br := box(Vector3(0.14, 0.5, 0.14), bracket)
					br.position = tp - Vector3(0, 0.25, 0)
					maze_root.add_child(br)
					var fl := cyl(0.14, 0.28, 0.55, 6, flame_m)
					fl.position = tp + Vector3(0, 0.2, 0)
					maze_root.add_child(fl)
					var halo := MeshInstance3D.new()
					var sm := SphereMesh.new()
					sm.radius = 0.85
					sm.height = 1.7
					sm.radial_segments = 8
					sm.rings = 4
					halo.mesh = sm
					halo.material_override = halo_m
					halo.position = tp + Vector3(0, 0.25, 0)
					halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					maze_root.add_child(halo)
					maze_torches.append(tp + Vector3(-d.x, 0.4, -d.y) * Vector3(0.8, 1.0, 0.8))
				elif r < 0.62 and props < 230:
					props += 1
					if rng.randf() < 0.5:
						_maze_theme_prop(floor_i, to3(c + Vector2(d) * (B * 0.5 - 45.0 - rng.randf() * 25.0), 0.0), rng)
						continue
					var pos := to3(c + Vector2(d) * (B * 0.5 - 40.0 - rng.randf() * 20.0), 0.0)
					var rot := rng.randf() * TAU
					match rng.randi() % 9:
						0:
							put("res://assets/halloween/skull.gltf", pos, 0.9, rot)
						1:
							put("res://assets/halloween/bone_A.gltf", pos, 1.6, rot)
						2:
							put("res://assets/halloween/ribcage.gltf", pos, 1.4, rot)
						3:
							put("res://assets/env/crate_B_small.gltf", pos, 1.5, rot)
						4:
							put("res://assets/env/barrel.gltf", pos, 1.4, rot)
						5:
							put("res://assets/env/sack.gltf", pos, 1.4, rot)
						6:
							var rk := put("res://assets/env/rock_single_" + ["A", "B", "C"][rng.randi() % 3] + ".gltf", pos, 0.5, rot)
							tint(rk, Color(cfg.floor[0] * 2.5 + 0.2, cfg.floor[1] * 2.5 + 0.2, cfg.floor[2] * 2.5 + 0.2))
						7:
							put("res://assets/halloween/gravestone.gltf", pos, 1.3, rot)
						_:
							# знамя на стене
							var bn := box(Vector3(0.9, 1.6, 0.06), cloth)
							bn.position = to3(wp, 1.7)
							bn.rotation.y = 0.0 if d.x == 0 else PI / 2.0
							maze_root.add_child(bn)
	# комнаты: колонны по углам, фонарь в центре
	for r in data.rooms:
		if String(r.kind) in ["start", "arena"]:
			continue
		var wr: Rect2 = AbyssScript.world_rect(data, r.rect)
		for sx in [0.12, 0.88]:
			for sy in [0.12, 0.88]:
				var pl := put("res://assets/halloween/pillar.gltf", to3(wr.position + wr.size * Vector2(sx, sy), 0.0), 0.8, 0.0)
				tint(pl, Color(0.4, 0.36, 0.45))
		if String(r.kind) == "stairs":
			put("res://assets/halloween/arch_gate.gltf", to3(r.center, 0.0), 1.0, 0.0)
		maze_torches.append(to3(r.center, 2.2))
	# пул огней: ходят за ближайшими к герою факелами
	for l in maze_lights:
		if is_instance_valid(l):
			l.queue_free()
	maze_lights.clear()
	for k in 7:
		var l := OmniLight3D.new()
		l.light_color = flame_col.lerp(Color(1, 0.7, 0.4), 0.4)
		l.omni_range = 8.0
		l.light_energy = 1.6
		maze_root.add_child(l)
		maze_lights.append(l)



## Текстура кладки (рисуется один раз): кирпичи со швами.
func _brick_tex() -> ImageTexture:
	if maze_brick != null:
		return maze_brick
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.22, 0.22, 0.24))   # шов
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for row in 4:
		var off := 0 if row % 2 == 0 else 16
		for k in 3:
			var x0 := (k * 32 + off) % 64
			var v := 0.55 + rng.randf() * 0.35
			img.fill_rect(Rect2i(x0 + 1, row * 16 + 1, 30, 14), Color(v, v * 0.97, v * 0.95))
	maze_brick = ImageTexture.create_from_image(img)
	return maze_brick


## Предмет под тему этажа: 1 склеп-подвал, 2 ядовитый (лужи, мёртвые деревья), 3 ледяной (кристаллы, снег), 4 кровавый (свечи, гробы, кровь).
func _maze_theme_prop(floor_i: int, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var rot := rng.randf() * TAU
	match floor_i:
		1:
			put(["res://assets/halloween/grave_A.gltf", "res://assets/halloween/grave_B.gltf", "res://assets/halloween/fence_broken.gltf"][rng.randi() % 3], pos, 1.1, rot)
		2:
			if rng.randf() < 0.55:
				var m := StandardMaterial3D.new()   # ядовитая лужа
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				m.albedo_color = Color(0.3, 0.9, 0.2, 0.8)
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				var rr := rng.randf_range(0.5, 1.1)
				var pd := cyl(rr, rr, 0.04, 10, m)
				pd.position = pos + Vector3(0, 0.03, 0)
				maze_root.add_child(pd)
				var bub := MeshInstance3D.new()
				var sp := SphereMesh.new()
				sp.radius = 0.16
				sp.height = 0.32
				sp.radial_segments = 6
				sp.rings = 3
				bub.mesh = sp
				bub.material_override = m
				bub.position = pos + Vector3(rng.randf_range(-0.3, 0.3), 0.15, rng.randf_range(-0.3, 0.3))
				maze_root.add_child(bub)
			else:
				put(["res://assets/halloween/tree_dead_small.gltf", "res://assets/halloween/tree_dead_medium.gltf"][rng.randi() % 2], pos, 0.7, rot)
		3:
			var ice := StandardMaterial3D.new()
			ice.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			ice.albedo_color = Color(0.6, 0.85, 1.0, 0.75)
			ice.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			if rng.randf() < 0.7:
				for k in rng.randi_range(2, 4):   # ледяные кристаллы
					var cone := cyl(0.0, rng.randf_range(0.15, 0.3), rng.randf_range(0.8, 1.8), 5, ice)
					cone.position = pos + Vector3(rng.randf_range(-0.4, 0.4), 0.5, rng.randf_range(-0.4, 0.4))
					cone.rotation = Vector3(rng.randf_range(-0.3, 0.3), 0.0, rng.randf_range(-0.3, 0.3))
					maze_root.add_child(cone)
			else:
				var snow := StandardMaterial3D.new()   # сугроб
				snow.albedo_color = Color(0.85, 0.9, 0.95)
				var sn := MeshInstance3D.new()
				var sps := SphereMesh.new()
				sps.radius = 0.8
				sps.height = 0.7
				sn.mesh = sps
				sn.material_override = snow
				sn.position = pos
				maze_root.add_child(sn)
		4:
			var r4 := rng.randf()
			if r4 < 0.4:
				put("res://assets/halloween/shrine_candles.gltf", pos, 1.2, rot)
			elif r4 < 0.7:
				var wood := StandardMaterial3D.new()   # гроб
				wood.albedo_color = Color(0.2, 0.1, 0.1)
				var cb := box(Vector3(0.7, 0.45, 1.8), wood)
				cb.position = pos + Vector3(0, 0.22, 0)
				cb.rotation.y = rot
				maze_root.add_child(cb)
				var lid := box(Vector3(0.78, 0.1, 1.9), wood)
				lid.position = pos + Vector3(0, 0.5, 0)
				lid.rotation.y = rot
				maze_root.add_child(lid)
			else:
				var bl := StandardMaterial3D.new()   # лужа крови
				bl.albedo_color = Color(0.4, 0.03, 0.05)
				var rr := rng.randf_range(0.4, 0.9)
				var pd := cyl(rr, rr, 0.04, 10, bl)
				pd.position = pos + Vector3(0, 0.03, 0)
				maze_root.add_child(pd)


func _maze_edge(data: Dictionary, bx: int, by: int) -> bool:
	if not AbyssScript.is_wall(data, bx, by):
		return false
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		if not AbyssScript.is_wall(data, bx + d.x, by + d.y):
			return true
	return false


## Иней на герое (этаж 3): прозрачная льдина вокруг героя, плотнее по мере обморожения; заморожен — глыба льда.
func _frost_shell(h, v: Dictionary) -> void:
	var fm = game.abyss_run.floors_mod()
	var lvl: float = fm.frost_level(h) if fm else 0.0
	var ice: MeshInstance3D = v.get("ice")
	if lvl < 0.25:
		if ice:
			ice.visible = false
		return
	if ice == null:
		ice = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.7, 2.6, 1.7)
		ice.mesh = bm
		ice.position = Vector3(0, 1.2, 0)
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.6, 0.85, 1.0, 0.3)
		m.emission_enabled = true
		m.emission = Color(0.4, 0.7, 1.0)
		m.emission_energy_multiplier = 0.6
		m.roughness = 0.1
		ice.material_override = m
		v.node.add_child(ice)
		v["ice"] = ice
	ice.visible = true
	var m2: StandardMaterial3D = ice.material_override
	m2.albedo_color.a = 0.12 + 0.5 * lvl
	ice.scale = Vector3.ONE * (0.85 + 0.2 * lvl)


## Реквизит этажей 2–4 (источники яда, жаровни, плиты, рычаги) по точкам модуля abyss_floors.gd.
var fprops: Array = []
var fprops_key := ""


func _emit_mat(c: Color, e: float, a := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c.r, c.g, c.b, a)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	if a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _cyl(r_top: float, r_bot: float, hh: float, mat: Material, y: float, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = hh
	cm.radial_segments = 14
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position.y = y
	parent.add_child(mi)
	return mi


func _sync_floor_props(delta: float) -> void:
	var fm = game.abyss_run.floors_mod()
	var spots: Array = fm.spots if fm else []
	var key := "%d:%d" % [game.abyss_run.built_id, spots.size()]
	for sp in spots:
		key += String(sp.kind)[0]
	if key != fprops_key:
		fprops_key = key
		for e in fprops:
			if is_instance_valid(e.root):
				e.root.queue_free()
		fprops.clear()
		for sp in spots:
			var root := Node3D.new()
			root.position = to3(sp.p, 0.0)
			maze_root.add_child(root)
			var e := {"root": root, "kind": String(sp.kind)}
			var stone := StandardMaterial3D.new()
			stone.albedo_color = Color(0.36, 0.35, 0.4)
			match e.kind:
				"source":
					_cyl(1.5, 1.7, 0.7, stone, 0.35, root)
					e["water"] = _cyl(1.25, 1.25, 0.06, _emit_mat(Color(0.1, 0.6, 1.0), 0.9), 0.72, root)
					e["beam"] = _cyl(0.35, 0.5, 5.0, _emit_mat(Color(0.5, 0.9, 1.0), 1.2, 0.28), 3.2, root)
					var l := OmniLight3D.new()
					l.light_color = Color(0.5, 0.85, 1.0)
					l.omni_range = 9.0
					l.light_energy = 1.4
					l.position.y = 2.0
					root.add_child(l)
					e["light"] = l
				"brazier":
					_cyl(0.3, 0.45, 1.4, stone, 0.7, root)
					_cyl(1.0, 0.55, 0.55, stone, 1.55, root)
					e["coals"] = _cyl(0.85, 0.85, 0.06, _emit_mat(Color(0.9, 0.3, 0.1), 0.8), 1.8, root)
					var fl := _cyl(0.0, 0.7, 1.7, _emit_mat(Color(1.0, 0.55, 0.15), 2.2, 0.8), 2.7, root)
					e["flame"] = fl
					var l2 := OmniLight3D.new()
					l2.light_color = Color(1.0, 0.65, 0.3)
					l2.omni_range = 8.0
					l2.light_energy = 1.3
					l2.position.y = 3.0
					root.add_child(l2)
					e["light"] = l2
				"plate":
					_cyl(2.0, 2.0, 0.1, _emit_mat(Color(1.0, 0.85, 0.35), 0.9), 0.06, root)
					_cyl(1.2, 1.2, 0.14, _emit_mat(Color(1.0, 0.95, 0.65), 1.4), 0.08, root)
					e["beam"] = _cyl(0.15, 0.15, 3.0, _emit_mat(Color(1.0, 0.9, 0.5), 1.0, 0.25), 1.6, root)
				_:
					_cyl(0.9, 1.1, 0.5, stone, 0.25, root)
					var knob := MeshInstance3D.new()
					var sm := SphereMesh.new()
					sm.radius = 0.5
					sm.height = 1.0
					knob.mesh = sm
					knob.position.y = 1.3
					root.add_child(knob)
					e["knob"] = knob
					_cyl(0.12, 0.12, 1.0, stone, 0.9, root)
			fprops.append(e)
	var t := Time.get_ticks_msec() * 0.001
	for i in fprops.size():
		if i >= spots.size():
			break
		var sp: Dictionary = spots[i]
		var e: Dictionary = fprops[i]
		match e.kind:
			"source":
				var on: bool = int(sp.uses) > 0
				e.beam.visible = on
				e.light.visible = on
				e.water.material_override.emission = Color(0.1, 0.6, 1.0) if on else Color(0.2, 0.22, 0.25)
				e.water.material_override.albedo_color = e.water.material_override.emission
				e.beam.scale = Vector3(1.0 + 0.1 * sin(t * 3.0 + i), 1.0, 1.0 + 0.1 * sin(t * 3.0 + i))
			"brazier":
				var lit: bool = sp.lit
				e.flame.visible = lit
				e.light.visible = lit
				e.coals.material_override.emission = Color(1.0, 0.5, 0.2) if lit else Color(0.5, 0.15, 0.08)
				if lit:
					e.flame.scale = Vector3(1.0 + 0.12 * sin(t * 9.0 + i), 1.0 + 0.2 * sin(t * 7.0 + i * 2.0), 1.0 + 0.12 * sin(t * 9.0 + i))
					e.light.light_energy = 1.3 + 0.3 * sin(t * 8.0 + i)
			"lever":
				var on2: bool = sp.on
				var km: StandardMaterial3D = StandardMaterial3D.new() if e.knob.material_override == null else e.knob.material_override
				km.albedo_color = Color(1.0, 0.9, 0.4) if on2 else Color(0.75, 0.2, 0.2)
				km.emission_enabled = true
				km.emission = km.albedo_color
				km.emission_energy_multiplier = 1.6 if on2 else 0.6
				e.knob.material_override = km
			"plate":
				e.beam.scale = Vector3(1.0 + 0.2 * sin(t * 2.5 + i), 1.0, 1.0 + 0.2 * sin(t * 2.5 + i))


func update_maze(delta: float) -> void:
	var run = game.abyss_run
	if maze_built_id != run.built_id:
		build_maze()
	_sync_floor_props(delta)
	if maze_stairs_fx:
		maze_stairs_fx.visible = run.stairs_open
	var a: Array = run.cfg.ambient
	env.ambient_light_color = env.ambient_light_color.lerp(Color(a[0], a[1], a[2]), clamp(delta * 2.0, 0.0, 1.0))
	var tl = game.local_hero()
	if tl and maze_torch:
		maze_torch.position = to3(tl.pos, 2.2)
		maze_light_t -= delta
		if maze_light_t <= 0.0 and not maze_torches.is_empty():
			maze_light_t = 0.4
			var hp3 := to3(tl.pos)
			var idx: Array = range(maze_torches.size())
			idx.sort_custom(func(x, y): return maze_torches[x].distance_squared_to(hp3) < maze_torches[y].distance_squared_to(hp3))
			for k in mini(maze_lights.size(), idx.size()):
				maze_lights[k].position = maze_torches[idx[k]]


func build_dungeon() -> void:
	dun_built = true
	var fl := StandardMaterial3D.new()
	fl.albedo_color = Color(0.2, 0.18, 0.24)
	fl.roughness = 1.0
	var wl := StandardMaterial3D.new()
	wl.albedo_color = Color(0.1, 0.09, 0.14)
	var cy: float = game.DUN_CY
	var hw: float = game.DUN_HW
	var chw: float = game.DUN_CHW
	var x0: float = game.DUN_X0
	for i in game.DUN_ROOMS:
		var rs: float = game.dun_room_x(i)
		var re: float = rs + game.DUN_ROOM
		_dun_box(Vector2(rs - game.DUN_CORR, cy - chw), Vector2(rs, cy + chw), -0.15, 0.3, fl)
		_dun_box(Vector2(rs, cy - hw), Vector2(re, cy + hw), -0.15, 0.3, fl)
		for sgn in [-1.0, 1.0]:
			_dun_wall(Vector2(rs - game.DUN_CORR, cy + sgn * chw), Vector2(rs, cy + sgn * chw), wl)
			_dun_wall(Vector2(rs, cy + sgn * hw), Vector2(re, cy + sgn * hw), wl)
			_dun_wall(Vector2(rs, cy + sgn * chw), Vector2(rs, cy + sgn * hw), wl)
			if i < game.DUN_ROOMS - 1:
				_dun_wall(Vector2(re, cy + sgn * chw), Vector2(re, cy + sgn * hw), wl)
		dun_fire_nodes.append(_dun_campfire(game.dun_fire_pos(i)))
	_dun_wall(Vector2(x0, cy - chw), Vector2(x0, cy + chw), wl)
	_dun_wall(Vector2(x0 + game.DUN_LEN, cy - hw), Vector2(x0 + game.DUN_LEN, cy + hw), wl)
	# портал выхода: арка и водоворот (появляется, когда убиты все боссы)
	var ex := make_portal(Color(0.5, 0.8, 1.0), 0.0)
	ex.node.position = to3(game.DUN_OUT, 0.05)
	add_child(ex.node)
	dun_exit_node = ex.fx
	dun_smoke = CPUParticles3D.new()   # едкий дым в комнате финального босса
	dun_smoke.emitting = false
	dun_smoke.amount = 60
	dun_smoke.lifetime = 5.0
	dun_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dun_smoke.emission_box_extents = Vector3(game.DUN_ROOM * 0.5 / S, 0.3, game.DUN_HW / S)
	dun_smoke.direction = Vector3.UP
	dun_smoke.spread = 40.0
	dun_smoke.gravity = Vector3.ZERO
	dun_smoke.initial_velocity_min = 0.2
	dun_smoke.initial_velocity_max = 0.7
	dun_smoke.scale_amount_min = 5.0
	dun_smoke.scale_amount_max = 9.0
	var smq := QuadMesh.new()
	var smm := StandardMaterial3D.new()
	smm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	smm.albedo_color = Color(0.35, 0.85, 0.15, 0.3)
	smq.material = smm
	dun_smoke.mesh = smq
	dun_smoke.position = to3(Vector2(game.dun_room_x(game.DUN_ROOMS - 1) + game.DUN_ROOM * 0.5, cy), 1.2)
	add_child(dun_smoke)
	dun_exit_node.visible = false
	build_dungeon_decor()
	dun_torch = OmniLight3D.new()
	dun_torch.light_color = Color(1.0, 0.78, 0.5)
	dun_torch.omni_range = 9.0
	dun_torch.light_energy = 1.6
	add_child(dun_torch)


## Каменная арка и водоворот света (три расходящихся кольца, лучи, искры, свет). node.rotation.y смотрит порталом
## в сторону z локальной оси; fx — то, что включается, когда портал открыт.
func make_portal(col: Color, yaw: float) -> Dictionary:
	var root := Node3D.new()
	root.rotation.y = yaw
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.5, 0.48, 0.5)
	stone.roughness = 1.0
	for sx in [-1.0, 1.0]:
		var pl := box(Vector3(0.6, 3.6, 0.7), stone)
		pl.position = Vector3(1.75 * sx, 1.8, 0)
		root.add_child(pl)
		var cap := box(Vector3(0.9, 0.3, 1.0), stone)
		cap.position = Vector3(1.75 * sx, 3.7, 0)
		root.add_child(cap)
	var lintel := box(Vector3(4.6, 0.5, 0.8), stone)
	lintel.position = Vector3(0, 3.75, 0)
	root.add_child(lintel)
	var fx := Node3D.new()
	root.add_child(fx)
	var rings: Array = []
	for k in 3:
		var disc := MeshInstance3D.new()
		disc.mesh = ring_mesh_get()
		var m := ShaderMaterial.new()
		m.shader = ring_shader
		m.set_shader_parameter("col", col)
		m.set_shader_parameter("fade", 0.8)
		disc.material_override = m
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.rotation.x = PI / 2.0
		disc.position = Vector3(0, 1.9, 0)
		fx.add_child(disc)
		rings.append({"disc": disc, "mat": m})
	var beam_m := StandardMaterial3D.new()
	beam_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_m.albedo_color = Color(col.r, col.g, col.b, 0.07)
	var beam := cyl(0.9, 0.9, 6.0, 16, beam_m)
	beam.position = Vector3(0, 3.5, 0)
	fx.add_child(beam)
	var ps := CPUParticles3D.new()
	ps.amount = 14
	ps.lifetime = 1.6
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	ps.emission_sphere_radius = 1.1
	ps.direction = Vector3(0, 1, 0)
	ps.spread = 25.0
	ps.initial_velocity_min = 1.0
	ps.initial_velocity_max = 2.2
	ps.gravity = Vector3(0, 0.4, 0)
	ps.scale_amount_min = 0.5
	ps.scale_amount_max = 1.0
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.14
	sm.radial_segments = 6
	sm.rings = 3
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.albedo_color = col.lightened(0.4)
	sm.material = pm
	ps.mesh = sm
	ps.position = Vector3(0, 1.0, 0)
	fx.add_child(ps)
	var lamp := OmniLight3D.new()
	lamp.light_color = col
	lamp.omni_range = 8.0
	lamp.light_energy = 1.8
	lamp.position = Vector3(0, 2.0, 1.2)
	fx.add_child(lamp)
	fx.visible = false
	portal_fx.append({"fx": fx, "rings": rings})
	return {"node": root, "fx": fx, "lamp": lamp, "beam": beam_m}


## Анимация порталов: кольца расходятся от центра и гаснут.
func animate_portals() -> void:
	var t := Time.get_ticks_msec() * 0.001
	for pf in portal_fx:
		if not pf.fx.visible:
			continue
		for k in pf.rings.size():
			var s: float = fposmod(t * 0.55 + k / float(pf.rings.size()), 1.0)
			var sc := 0.25 + 1.25 * s
			pf.rings[k].disc.scale = Vector3(sc, 1, sc)
			pf.rings[k].mat.set_shader_parameter("fade", 1.2 * (1.0 - s))


## Атмосфера подземелья: факелы на стенах (свет у ближайших), кости, ящики и бочки, шкуры, колонны.
func build_dungeon_decor() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var cy: float = game.DUN_CY
	var bracket := StandardMaterial3D.new()
	bracket.albedo_color = Color(0.12, 0.1, 0.09)
	var flame_m := StandardMaterial3D.new()
	flame_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_m.albedo_color = Color(1.0, 0.62, 0.2)
	var hide_m := StandardMaterial3D.new()
	hide_m.albedo_color = Color(0.34, 0.2, 0.14)
	var wood_m := StandardMaterial3D.new()
	wood_m.albedo_color = Color(0.3, 0.2, 0.12)
	var segs: Array = []   # [x от, x до, полуширина]
	for i in game.DUN_ROOMS:
		var rs: float = game.dun_room_x(i)
		segs.append([rs - game.DUN_CORR, rs, game.DUN_CHW, true])
		segs.append([rs, rs + game.DUN_ROOM, game.DUN_HW, false])
	for sg in segs:
		var x0: float = sg[0]
		var x1: float = sg[1]
		var hw: float = sg[2]
		var is_corr: bool = sg[3]
		for sgn in [-1.0, 1.0]:
			# факелы вдоль стены через ~300 px, стороны вразнобой
			var x := x0 + (110.0 if sgn < 0 else 260.0)
			while x < x1 - 40.0:
				var tp := to3(Vector2(x, cy + sgn * (hw - 24.0)), 1.9)
				var br := box(Vector3(0.12, 0.5, 0.12), bracket)
				br.position = tp - Vector3(0, 0.25, 0)
				add_child(br)
				var fl := cyl(0.1, 0.18, 0.3, 6, flame_m)
				fl.position = tp + Vector3(0, 0.1, 0)
				add_child(fl)
				dun_torches.append(tp + Vector3(0, 0.4, -sgn * 0.8))
				x += 300.0
			# мусор у стены
			var n := 4 if is_corr else 7
			for k in n:
				var px: float = rng.randf_range(x0 + 60.0, x1 - 60.0)
				var py: float = cy + sgn * (hw - rng.randf_range(40.0, 90.0))
				var pos := to3(Vector2(px, py), 0.0)
				var rot: float = rng.randf() * TAU
				match rng.randi() % 7:
					0:
						put("res://assets/halloween/skull.gltf", pos, 1.6, rot)
					1:
						put("res://assets/halloween/bone_A.gltf", pos, 1.8, rot)
					2:
						put("res://assets/halloween/ribcage.gltf", pos, 1.4, rot)
					3:
						put("res://assets/env/crate_B_small.gltf", pos, 1.5, rot)
					4:
						put("res://assets/env/barrel.gltf", pos, 1.4, rot)
					5:
						# пустой сундук: крышка открыта
						var cb := box(Vector3(1.1, 0.6, 0.7), wood_m)
						cb.position = pos + Vector3(0, 0.3, 0)
						cb.rotation.y = rot
						add_child(cb)
						var lid := box(Vector3(1.1, 0.12, 0.7), wood_m)
						lid.position = pos + Vector3(0, 0.95, -0.45).rotated(Vector3.UP, rot)
						lid.rotation = Vector3(-1.1, rot, 0)
						add_child(lid)
					_:
						# шкура на стене
						var hd := box(Vector3(1.3, 1.7, 0.08), hide_m)
						hd.position = to3(Vector2(px, cy + sgn * (hw - 6.0)), 1.8)
						add_child(hd)
		if not is_corr:
			# колонны по углам комнаты
			for sgn in [-1.0, 1.0]:
				var pl := put("res://assets/halloween/pillar.gltf", to3(Vector2(x0 + 70.0, cy + sgn * (hw - 70.0)), 0.0), 0.9, 0.0)
				tint(pl, Color(0.4, 0.36, 0.45))
	# лёгкие огни: 4 штуки, ходят за ближайшими к герою факелами (в Compatibility много света дорого)
	for k in 4:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.6, 0.25)
		l.omni_range = 7.0
		l.light_energy = 1.3
		add_child(l)
		dun_torch_lights.append(l)


## Раз в пол секунды ставим 4 огня к ближайшим к герою факелам.
func update_torch_lights(p: Vector3) -> void:
	if dun_torches.is_empty():
		return
	var idx: Array = range(dun_torches.size())
	idx.sort_custom(func(a, b): return dun_torches[a].distance_squared_to(p) < dun_torches[b].distance_squared_to(p))
	for k in dun_torch_lights.size():
		dun_torch_lights[k].position = dun_torches[idx[k]]


## Плиты ловушек: почти невидимы (альфа 0.03), проявляются при подходе героя, сработавшая вспыхивает.
var trap_nodes: Array = []
var trap_mats := {}
var trap_ids := Vector2.ZERO   # первая плита: сменилась — этаж другой, узлы пересоздать


func update_traps() -> void:
	if trap_nodes.size() > game.traps.size() or (trap_nodes.size() > 0 and game.traps.size() > 0 and trap_ids != game.traps[0].pos):
		for n in trap_nodes:
			n.queue_free()
		trap_nodes.clear()
	if game.traps.size() > 0:
		trap_ids = game.traps[0].pos
	while trap_nodes.size() < game.traps.size():
		var t: Dictionary = game.traps[trap_nodes.size()]
		if not trap_mats.has(t.kind):
			var m := StandardMaterial3D.new()
			m.albedo_texture = load("res://assets/traps/trap_%s.png" % t.kind)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			trap_mats[t.kind] = m
		var q := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(1.0, 1.0) * game.TRAP_R * 2.0 / S
		q.mesh = pm
		q.material_override = (trap_mats[t.kind] as StandardMaterial3D).duplicate()
		q.position = to3(t.pos, 0.06)
		add_child(q)
		trap_nodes.append(q)
	for i in trap_nodes.size():
		var f: float = clamp(game.traps[i].flash / 1.2, 0.0, 1.0)
		var near: float = 0.0
		var lh = game.local_hero()
		if lh != null and lh.dead <= 0.0:
			near = 1.0 - clamp((lh.pos.distance_to(game.traps[i].pos) - 60.0) / 140.0, 0.0, 1.0)   # проявляется вблизи (60..200 px)
		(trap_nodes[i].material_override as StandardMaterial3D).albedo_color = Color(1, 1, 1, max(0.03 + 0.67 * near * near, f))


## Костёр (брёвна, камни; пламя и свет в узле lit, который возвращается скрытым).
func _dun_campfire(fp: Vector2, parent: Node = null) -> Node3D:
	# костёр комнаты: те же брёвна и камни, что у костров крыльев; пламя и свет — после босса
	var fire_root := Node3D.new()
	fire_root.position = to3(fp, 0.0)
	(parent if parent else self).add_child(fire_root)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.3, 0.2, 0.13)
	for k in 4:
		var lg := box(Vector3(2.0, 0.28, 0.28), wood)
		lg.rotation = Vector3(0, k * PI / 4.0, 0.35 if k % 2 == 0 else -0.35)
		lg.position.y = 0.35
		fire_root.add_child(lg)
	for k in 8:
		var ang := TAU * k / 8.0
		var rk := put("res://assets/env/rock_single_" + ["A", "B", "C"][k % 3] + ".gltf", Vector3(cos(ang) * 1.4, 0, sin(ang) * 1.4), 0.35, ang, fire_root)
		tint(rk, Color(0.45, 0.42, 0.5))
	var lit := Node3D.new()
	fire_root.add_child(lit)
	if flame_mat == null:
		flame_mat = StandardMaterial3D.new()
	flame_mat.albedo_color = Color(1.0, 0.55, 0.15)
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(1.0, 0.55, 0.15)
	flame_mat.emission_energy_multiplier = 2.5
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var flame_mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 0.75
	cm.height = 2.0
	cm.radial_segments = 6
	cm.rings = 1
	flame_mi.mesh = cm
	flame_mi.material_override = flame_mat
	flame_mi.position.y = 1.2
	flame_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lit.add_child(flame_mi)
	var glow_mi := MeshInstance3D.new()
	var gpm := PlaneMesh.new()
	gpm.size = Vector2(9.0, 9.0)
	glow_mi.mesh = gpm
	var glow_mat := ShaderMaterial.new()
	glow_mat.shader = load("res://shaders/warm_glow.gdshader")
	glow_mi.material_override = glow_mat
	glow_mi.position.y = 0.06
	glow_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lit.add_child(glow_mi)
	var fl_l := OmniLight3D.new()
	fl_l.light_color = Color(1.0, 0.7, 0.35)
	fl_l.omni_range = 10.0
	fl_l.light_energy = 2.0
	fl_l.position = Vector3(0, 1.8, 0)
	lit.add_child(fl_l)
	lit.visible = false
	return lit



func _dun_box(a: Vector2, b: Vector2, y: float, h: float, m: Material) -> void:
	var n := box(Vector3((b.x - a.x) / S, h, (b.y - a.y) / S), m)
	n.position = to3((a + b) * 0.5, y)
	add_child(n)


## Стена вдоль отрезка a-b (по x или по y), толщина 1 м, высота 3 м.
func _dun_wall(a: Vector2, b: Vector2, m: Material) -> void:
	var horiz: bool = abs(b.x - a.x) >= abs(b.y - a.y)
	var len: float = (abs(b.x - a.x) if horiz else abs(b.y - a.y)) / S + 1.0
	var n := box(Vector3(len, 3.0, 1.0) if horiz else Vector3(1.0, 3.0, len), m)
	n.position = to3((a + b) * 0.5, 1.3)
	add_child(n)


func update_camera(delta: float) -> void:
	if game.arena_on and OS.get_environment("ARENA_CAM") != "":   # витрина моделей: ARENA_CAM=dx,dy,dz,ty — смещение камеры от демона и высота цели
		var cv := OS.get_environment("ARENA_CAM").split_floats(",")
		var tg := to3(game.Arena.AC, cv[3])
		cam.position = tg + Vector3(cv[0], cv[1], cv[2])
		cam.look_at(tg, Vector3.UP)
		return
	if game.dungeon or game.arena_on:
		var dl = game.local_hero()
		var dp: Vector2 = dl.pos if dl else game.DUN_IN
		cam_target = cam_target.lerp(to3(dp) + Vector3(1.5, 0, 0), clamp(delta * 6.0, 0.0, 1.0))
		var dpitch := deg_to_rad(54.0)
		cam.position = cam_target + Vector3(0, sin(dpitch) * cam_dist, cos(dpitch) * cam_dist)
		cam.look_at(cam_target, Vector3.UP)
		return
	# свой герой; держим кадр чуть впереди по ходу его моста (у Маяка — его мост)
	var lh = game.local_hero()
	var p: Vector2 = lh.pos if lh and lh.dead <= 0 else game.LH
	var b: int = lh.slot if lh else 0
	var on_island: bool = p.distance_to(game.LH) <= game.ISLAND_R
	if not on_island:
		b = game.bridge_at(p)
	var dv: Vector2 = game.BRIDGE_DIRS[b]
	var side := Vector2(-dv.y, dv.x)
	var lh3 := to3(game.LH)
	var t: Vector3
	if on_island:
		# площадь большая: камера идёт за героем, чуть сдвинута к его мосту
		t = to3(p) + Vector3(dv.x, 0, dv.y) * 2.0
	else:
		var a_max: float = (game.wing_end() - 120.0) / S if game.wing_open[b] else (game.NEST_DIST - 33.0) / S
		var a: float = clamp((p - game.LH).dot(dv) / S + 3.0, 4.7, a_max)
		var c: float = clamp((p - game.LH).dot(side) / S * 0.5, -2.0, 2.0)
		t = lh3 + Vector3(dv.x, 0, dv.y) * a + Vector3(side.x, 0, side.y) * c
	cam_target = cam_target.lerp(t, clamp(delta * 3.0, 0.0, 1.0))
	var pitch := deg_to_rad(54.0)
	var dist := cam_dist
	cam.position = cam_target + Vector3(0, sin(pitch) * dist, cos(pitch) * dist)
	cam.look_at(cam_target, Vector3.UP)
	if spellfx:
		spellfx.apply_camera(cam, delta)


# ======================= Зоны умений =======================
# game.zones: {type, pos, r, t, col, ...}; стенка: type = "wall", x, hp, max_hp.

var zone_vis: Array = []   # [{z (тот же словарь из game.zones), root, mat, kind, ...}]
# словари сравниваются по содержимому, а hp/t меняются каждый кадр — ищем по is_same

func zone_entry(z: Dictionary) -> Dictionary:
	for v in zone_vis:
		if is_same(v.z, z):
			return v
	var nv := make_zone(z)
	nv["z"] = z
	nv["last_hp"] = float(z.get("hp", 0.0))
	zone_vis.append(nv)
	return nv

func sync_zones(delta: float) -> void:
	var tsec := Time.get_ticks_msec() / 1000.0
	for v in zone_vis:
		v["seen"] = false
	for z in game.zones:
		var v := zone_entry(z)
		v["seen"] = true
		var root: Node3D = v.root
		root.position = to3(z.pos)
		match v.kind:
			"wall":
				var hr: float = clamp(z.hp / max(z.max_hp, 1.0), 0.0, 1.0)
				root.scale.y = 0.4 + 0.6 * hr
				if v.last_hp > z.hp:
					root.position += Vector3(randf_range(-0.08, 0.08), 0, randf_range(-0.08, 0.08))
				v["last_hp"] = z.hp
			"bell":
				v.bell.rotation.z = sin(tsec * 3.0) * 0.35
				v.mat.set_shader_parameter("fade", 0.3 + 0.12 * sin(tsec * 4.0))
			"fire":
				v.mat.set_shader_parameter("fade", 0.7 + 0.3 * sin(tsec * 13.0 + z.pos.x))
			_:
				v.mat.set_shader_parameter("fade", 0.6 + 0.15 * sin(tsec * 2.5))
		if v.has("spin"):
			v.spin.rotation.y += delta * 0.6
		# в последние полсекунды зона гаснет
		if z.t < 0.5 and v.has("mat") and v.kind != "wall":
			v.mat.set_shader_parameter("fade", clamp(z.t * 2.0, 0.0, 1.0))
	for i in range(zone_vis.size() - 1, -1, -1):
		if not zone_vis[i].seen:
			zone_vis[i].root.queue_free()
			zone_vis.remove_at(i)

func make_zone(z: Dictionary) -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	var r: float = float(z.get("r", 100.0)) / S
	var col: Color = z.get("col", Color.WHITE)
	if z.type == "wall":
		# кованая стенка поперёк моста: щиты с шипами
		var iron := StandardMaterial3D.new()
		iron.albedo_color = Color(0.62, 0.62, 0.68)
		iron.metallic = 0.15
		iron.roughness = 0.6
		var hot := StandardMaterial3D.new()
		hot.albedo_color = Color(1.0, 0.5, 0.2)
		hot.emission_enabled = true
		hot.emission = Color(1.0, 0.45, 0.1)
		hot.emission_energy_multiplier = 1.2
		var width: float = float(z.get("hw", game.BRIDGE_HW)) * 2.0 / S
		var n := 5
		for i in n:
			var zz: float = -width / 2 + width * (i + 0.5) / n
			var plate := box(Vector3(0.7, 1.8, width / n - 0.08), iron)
			plate.position = Vector3(0, 0.9, zz)
			plate.rotation.z = 0.12 if i % 2 == 0 else -0.08
			root.add_child(plate)
			var spike := cyl(0.0, 0.2, 0.7, 6, iron)
			spike.position = Vector3(0, 2.1, zz)
			root.add_child(spike)
		var seam := box(Vector3(0.75, 0.14, width), hot)
		seam.position = Vector3(0, 1.1, 0)
		root.add_child(seam)
		ring_fx(z.pos, 1.8, Color(1.0, 0.6, 0.3), 0.4)
		# в коопе стенка бывает на западном, северном или южном мосту: поворачиваем поперёк него
		var wd: Vector2 = z.get("dir", Vector2.RIGHT)
		root.rotation.y = atan2(-wd.y, wd.x)
		return {"root": root, "kind": "wall"}
	var kind := "disc"
	if z.type in ["puddle", "ash_rain"]:
		kind = "fire"
	elif z.type == "bell":
		kind = "bell"
	var disc := MeshInstance3D.new()
	disc.mesh = ring_mesh_get()
	var m := ShaderMaterial.new()
	m.shader = ring_shader
	m.set_shader_parameter("col", col)
	disc.material_override = m
	disc.scale = Vector3(r, 1, r)
	disc.position.y = 0.08
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(disc)
	var out := {"root": root, "mat": m, "kind": kind}
	# живые частицы зоны: огонь лужи, пепел с неба, туман пелены (spellfx.gd)
	if z.type == "puddle":
		spellfx.zone_emitter(root, "fire", r, Color(1.0, 0.5, 0.18))
	elif z.type == "ash_rain":
		spellfx.zone_emitter(root, "ash", r, Color(1.0, 0.5, 0.18))
		spellfx.zone_emitter(root, "fire", r * 0.8, Color(1.0, 0.45, 0.15))
	elif z.type == "veil":
		spellfx.zone_emitter(root, "mist", r, Color(0.6, 0.72, 0.95))
	elif z.type == "smoke":
		spellfx.zone_emitter(root, "smoke_cloud", r, Color(0.78, 0.74, 0.7))
		spellfx.zone_emitter(root, "smoke_wisp", r, Color(0.95, 0.92, 0.88))
	if z.type in ["veil", "thrall", "anvil"]:
		# второе, медленно вращающееся кольцо: «живая» зона
		var d2 := MeshInstance3D.new()
		d2.mesh = ring_mesh_get()
		var m2 := ShaderMaterial.new()
		m2.shader = ring_shader
		m2.set_shader_parameter("col", col * 0.7)
		m2.set_shader_parameter("fade", 0.5)
		d2.material_override = m2
		d2.scale = Vector3(r * 0.7, 1, r * 0.7)
		d2.position.y = 0.1
		root.add_child(d2)
		out.spin = d2
	if kind == "bell":
		var gold := StandardMaterial3D.new()
		gold.albedo_color = Color(0.95, 0.75, 0.3)
		gold.metallic = 0.7
		gold.roughness = 0.35
		gold.emission_enabled = true
		gold.emission = Color(0.6, 0.45, 0.1)
		var pivot := Node3D.new()
		pivot.position.y = 2.6
		root.add_child(pivot)
		var bell := cyl(0.25, 0.7, 0.9, 10, gold)
		bell.position.y = -0.5
		pivot.add_child(bell)
		var tongue := cyl(0.06, 0.06, 0.5, 6, gold)
		tongue.position.y = -0.9
		pivot.add_child(tongue)
		out.bell = pivot
	if kind == "fire" or z.type == "veil":
		var pp := CPUParticles3D.new()
		pp.amount = 16 if z.type == "ash_rain" else 10
		pp.lifetime = 1.2
		pp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		pp.emission_sphere_radius = r * 0.8
		pp.direction = Vector3.DOWN if z.type == "ash_rain" else Vector3.UP
		pp.spread = 15
		pp.gravity = Vector3(0, -6, 0) if z.type == "ash_rain" else Vector3(0, 0.6, 0)
		pp.initial_velocity_min = 0.5
		pp.initial_velocity_max = 1.5
		pp.scale_amount_min = 0.3
		pp.scale_amount_max = 0.7
		var qm := QuadMesh.new()
		qm.size = Vector2(0.5, 0.5)
		var pm := StandardMaterial3D.new()
		pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		pm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		pm.albedo_texture = soft_dot()
		pm.albedo_color = col
		qm.material = pm
		pp.mesh = qm
		pp.position.y = 5.0 if z.type == "ash_rain" else 0.3
		root.add_child(pp)
	return out


func ring_mesh_get() -> PlaneMesh:
	if ring_mesh == null:
		ring_mesh = PlaneMesh.new()
		ring_mesh.size = Vector2(2, 2)
	return ring_mesh


## Точка мира → экран (для полосок здоровья в HUD).
func screen_pos(p: Vector2, h: float) -> Vector2:
	return cam.unproject_position(to3(p, h))


## Экран → точка на земле (px мира); null, если луч не падает на землю.
func ground_at(sp: Vector2):
	if cam == null:
		return null
	var o: Vector3 = cam.project_ray_origin(sp)
	var n: Vector3 = cam.project_ray_normal(sp)
	if abs(n.y) < 0.0001:
		return null
	var t: float = -o.y / n.y
	if t < 0.0:
		return null
	var q: Vector3 = o + n * t
	return Vector2(q.x * S + ORIGIN.x, q.z * S + ORIGIN.y)


func is_visible_at(p: Vector2, h: float) -> bool:
	return not cam.is_position_behind(to3(p, h))


## Ближайшая к p тварь (для поворота призыва при ударе); нет — def.
func nearest_foe(p: Vector2, def: Vector2) -> Vector2:
	var best := def
	var bd := 300.0
	for o in game.enemies:
		if not o.ally:
			var dd: float = o.pos.distance_to(p)
			if dd < bd:
				bd = dd
				best = o.pos
	return best


var beast_mats := {}
func beast_mat(c: Color, glow := false) -> StandardMaterial3D:
	var key := [c, glow]
	if not beast_mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.85
		if glow:
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 2.0
		beast_mats[key] = m
	return beast_mats[key]


func part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, nm := "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if nm != "":
		mi.name = nm
	parent.add_child(mi)
	return mi


func pivot(parent: Node3D, pos: Vector3, nm: String) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	n.position = pos
	parent.add_child(n)
	return n


func bx(x: float, y: float, z: float) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(x, y, z)
	return m


## Звери Псаря собраны из простых форм в духе low-poly KayKit, анимации — ключами по узлам
## (Run, Idle, Chop — укус/пике, Death), чтобы sync_units вёл их как скелетов.
func make_beast(kind: String) -> Node3D:
	var root := Node3D.new()
	var body := pivot(root, Vector3.ZERO, "Body")
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	root.add_child(ap)
	var lib := AnimationLibrary.new()
	if kind == "hound":
		var fur := beast_mat(Color(0.33, 0.33, 0.4))
		var dark := beast_mat(Color(0.18, 0.18, 0.24))
		var eye := beast_mat(Color(1.0, 0.75, 0.3), true)
		part(body, bx(0.42, 0.42, 0.95), fur, Vector3(0, 0.62, 0))
		part(body, bx(0.46, 0.46, 0.4), dark, Vector3(0, 0.68, 0.3))   # загривок
		var head := pivot(body, Vector3(0, 0.88, 0.55), "Head")
		part(head, bx(0.34, 0.32, 0.34), fur, Vector3.ZERO)
		part(head, bx(0.2, 0.16, 0.26), dark, Vector3(0, -0.06, 0.26))
		for sx in [-1, 1]:
			var ear := PrismMesh.new()
			ear.size = Vector3(0.1, 0.18, 0.08)
			part(head, ear, dark, Vector3(0.11 * sx, 0.24, -0.06))
			part(head, bx(0.06, 0.05, 0.02), eye, Vector3(0.09 * sx, 0.05, 0.17))
		var tail := pivot(body, Vector3(0, 0.75, -0.48), "Tail")
		part(tail, bx(0.08, 0.08, 0.4), dark, Vector3(0, 0.08, -0.18)).rotation.x = -0.5
		var legs := {"LegFL": Vector3(-0.14, 0.45, 0.34), "LegFR": Vector3(0.14, 0.45, 0.34), "LegBL": Vector3(-0.14, 0.45, -0.34), "LegBR": Vector3(0.14, 0.45, -0.34)}
		for nm in legs:
			var lg := pivot(body, legs[nm], nm)
			part(lg, bx(0.12, 0.45, 0.12), dark, Vector3(0, -0.22, 0))
		lib.add_animation("Run", beast_anim(0.42, true, [
			["Body", "position:y", [0.0, 0.06, 0.0, 0.06, 0.0]],
			["LegFL", "rotation:x", [0.7, -0.7, 0.7]], ["LegBR", "rotation:x", [0.7, -0.7, 0.7]],
			["LegFR", "rotation:x", [-0.7, 0.7, -0.7]], ["LegBL", "rotation:x", [-0.7, 0.7, -0.7]],
			["Tail", "rotation:y", [0.4, -0.4, 0.4]]]))
		lib.add_animation("Idle", beast_anim(1.2, true, [["Head", "rotation:x", [0.0, 0.12, 0.0]], ["Tail", "rotation:y", [0.3, -0.3, 0.3]]]))
		lib.add_animation("Chop", beast_anim(0.35, false, [["Body", "position:z", [0.0, 0.25, 0.0]], ["Head", "rotation:x", [0.0, 0.5, -0.2, 0.0]]]))
		lib.add_animation("Death", beast_anim(0.6, false, [["Body", "rotation:z", [0.0, 1.5]], ["Body", "position:y", [0.0, -0.25]]]))
	else:
		var feather := beast_mat(Color(0.36, 0.28, 0.22))
		var white := beast_mat(Color(0.92, 0.9, 0.85))
		var beak := beast_mat(Color(1.0, 0.72, 0.2))
		body.position.y = 2.4   # парит над полем
		var sp := SphereMesh.new()
		sp.radius = 0.3
		sp.height = 0.6
		sp.radial_segments = 8
		sp.rings = 4
		part(body, sp, feather, Vector3.ZERO).scale = Vector3(1.0, 0.8, 1.7)
		var hs := SphereMesh.new()
		hs.radius = 0.2
		hs.height = 0.4
		hs.radial_segments = 8
		hs.rings = 4
		part(body, hs, white, Vector3(0, 0.12, 0.5))
		var bk := PrismMesh.new()
		bk.size = Vector3(0.1, 0.18, 0.12)
		part(body, bk, beak, Vector3(0, 0.08, 0.72)).rotation.x = PI / 2
		part(body, bx(0.34, 0.05, 0.4), feather, Vector3(0, 0.0, -0.6))
		for sx in [-1, 1]:
			var w := pivot(body, Vector3(0.2 * sx, 0.05, 0.05), "WingL" if sx < 0 else "WingR")
			part(w, bx(1.1, 0.05, 0.42), feather, Vector3(0.55 * sx, 0, 0))
			part(w, bx(0.4, 0.04, 0.3), white, Vector3(1.0 * sx, 0, -0.04))
		lib.add_animation("Run", beast_anim(0.5, true, [
			["WingL", "rotation:z", [0.5, -0.6, 0.5]], ["WingR", "rotation:z", [-0.5, 0.6, -0.5]],
			["Body", "position:y", [2.4, 2.25, 2.4]]]))
		lib.add_animation("Idle", beast_anim(0.9, true, [
			["WingL", "rotation:z", [0.3, -0.3, 0.3]], ["WingR", "rotation:z", [-0.3, 0.3, -0.3]]]))
		# пике: падает к цели и взмывает
		lib.add_animation("Chop", beast_anim(0.55, false, [
			["Body", "position:y", [2.4, 0.7, 2.4]], ["Body", "position:z", [0.0, 0.6, 0.0]], ["Body", "rotation:x", [0.0, 0.7, 0.0]],
			["WingL", "rotation:z", [0.9, 0.9, 0.0]], ["WingR", "rotation:z", [-0.9, -0.9, 0.0]]]))
		lib.add_animation("Death", beast_anim(0.7, false, [["Body", "position:y", [2.4, 0.2]], ["Body", "rotation:z", [0.0, 2.0]]]))
	ap.add_animation_library("", lib)
	add_child(root)
	return root


## Анимация по ключам, равномерно по времени: tracks = [[узел, свойство, [значения]]].
func beast_anim(len: float, loop: bool, tracks: Array) -> Animation:
	var a := Animation.new()
	a.length = len
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	for tr in tracks:
		var i := a.add_track(Animation.TYPE_VALUE)
		var path: String = tr[0] if tr[0] == "Body" else "Body/" + tr[0]
		a.track_set_path(i, NodePath("%s:%s" % [path, tr[1]]))
		var vals: Array = tr[2]
		for k in vals.size():
			a.track_insert_key(i, len * k / max(vals.size() - 1, 1), vals[k])
	return a


var _dbg_done := false
static var census_on: bool = "--census" in OS.get_cmdline_user_args()   # отладка: перепись того, что рисуется
func debug_census() -> void:
	var hist := {}
	for n in find_children("*", "VisualInstance3D", true, false):
		var vi := n as VisualInstance3D
		if not vi.is_visible_in_tree():
			continue
		var path := String(get_path_to(vi)).split("/")
		var key := vi.get_class() + " @ " + (path[0] if path.size() > 0 else "") 
		var tris := 0
		if vi is MeshInstance3D and vi.mesh:
			for si in vi.mesh.get_surface_count():
				var arr = vi.mesh.surface_get_arrays(si)
				var idx = arr[Mesh.ARRAY_INDEX]
				tris += (idx.size() if idx else arr[Mesh.ARRAY_VERTEX].size()) / 3
		if not hist.has(key):
			hist[key] = [0, 0]
		hist[key][0] += 1
		hist[key][1] += tris
	var keys := hist.keys()
	keys.sort_custom(func(a, b): return hist[a][1] > hist[b][1])
	var tn := 0
	var tt := 0
	var bycls := {}
	for k in keys:
		tn += hist[k][0]
		tt += hist[k][1]
		var c: String = k.split(" @ ")[0]
		bycls[c] = bycls.get(c, 0) + hist[k][0]
	var vrid := get_viewport().get_viewport_rid()
	for t in [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS]:
		print("CENSUS VP type=", t, " objects=", RenderingServer.viewport_get_render_info(vrid, t, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME), " prims=", RenderingServer.viewport_get_render_info(vrid, t, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME), " draws=", RenderingServer.viewport_get_render_info(vrid, t, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME))
	var all_vi := get_tree().root.find_children("*", "VisualInstance3D", true, false)
	var vis_all := 0
	for n in all_vi:
		if (n as VisualInstance3D).is_visible_in_tree():
			vis_all += 1
	print("CENSUS whole tree VisualInstance3D visible=", vis_all, " total=", all_vi.size())
	var ch := {}
	for n in get_tree().root.find_children("*", "CanvasItem", true, false):
		var ci := n as CanvasItem
		if ci.is_visible_in_tree():
			var key2: String = ci.get_class() + " <- " + String(ci.get_parent().name if ci.get_parent() else "") + " " + (ci.get_script().resource_path if ci.get_script() else "")
			ch[key2] = ch.get(key2, 0) + 1
	var ck := ch.keys()
	ck.sort_custom(func(a, b): return ch[a] > ch[b])
	for k in ck.slice(0, 15):
		print("CENSUS CI ", k, " ", ch[k])
	print("CENSUS TOTAL n=", tn, " tris=", tt, " ", bycls)
	for k in keys.slice(0, 8):
		print("CENSUS ", k, " n=", hist[k][0], " tris=", hist[k][1])
