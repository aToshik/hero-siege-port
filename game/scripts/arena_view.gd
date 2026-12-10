extends Node3D
## Вид арены Бездны: пол, стена, четыре жаровни, ловушки, полоски зажигания. Строится world3d при game.arena_on.

var w          # world3d
var g          # game
var braz: Array = []    # {root, flame, lamp, bar}
var traps: Array = []   # {node, mat}
var floor_mat: StandardMaterial3D
var torch: OmniLight3D   # факел героя: иначе на арене непроглядная тьма


func setup(world, game) -> void:
	w = world
	g = game
	var S: float = w.S
	var geom: Array = g.arena_geom()
	var R: float = geom[1]
	var c: Vector3 = w.to3(geom[0])
	var own_floor: bool = g.abyss_floor == 0   # на этаже Бездны пол и стены строит world3d
	if own_floor:
		floor_mat = StandardMaterial3D.new()
		floor_mat.albedo_color = Color(0.3, 0.22, 0.28)
		floor_mat.roughness = 1.0
		var fl := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = R / S
		cm.bottom_radius = R / S
		cm.height = 0.4
		cm.radial_segments = 40
		fl.mesh = cm
		fl.material_override = floor_mat
		fl.position = c + Vector3(0, -0.2, 0)
		add_child(fl)
		var wm := StandardMaterial3D.new()
		wm.albedo_color = Color(0.1, 0.07, 0.11)
		for k in 36:
			var a := TAU * k / 36.0
			var seg: MeshInstance3D = w.box(Vector3(2.4, 3.0, 1.2), wm)
			seg.position = c + Vector3(cos(a), 1.3, sin(a)) * (R / S + 0.6)
			seg.rotation.y = -a + PI * 0.5
			add_child(seg)
	# рунный круг на полу
	var rm := ShaderMaterial.new()
	rm.shader = w.ring_shader
	rm.set_shader_parameter("col", Color(0.7, 0.2, 0.9))
	rm.set_shader_parameter("fade", 0.14)
	var rune := MeshInstance3D.new()
	rune.mesh = w.ring_mesh_get()
	rune.material_override = rm
	rune.position = c + Vector3(0, 0.03, 0)
	rune.scale = Vector3(R / S * 0.6, 1, R / S * 0.6)
	add_child(rune)
	torch = OmniLight3D.new()
	torch.light_color = Color(1.0, 0.78, 0.5)
	torch.omni_range = 11.0
	torch.light_energy = 2.6
	torch.visible = own_floor
	add_child(torch)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.25, 0.18, 0.14)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.32, 0.3, 0.36)
	for i in 4:
		var root := Node3D.new()
		root.position = w.to3(geom[0] + Vector2.from_angle(TAU * i / 4.0) * R * 0.88)
		add_child(root)
		# жаровня: каменная колонна, чаша с углями, череп и кости у основания
		var pil: Node3D = w.put("res://assets/halloween/pillar.gltf", Vector3(0, 0, 0), 0.5, 0.0, root)
		w.tint(pil, Color(0.55, 0.5, 0.6))
		var bowl := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 1.0
		bm.bottom_radius = 0.55
		bm.height = 0.55
		bm.radial_segments = 10
		bowl.mesh = bm
		bowl.material_override = stone
		bowl.position.y = 1.9
		root.add_child(bowl)
		var coals := MeshInstance3D.new()
		var cmesh := CylinderMesh.new()
		cmesh.top_radius = 0.85
		cmesh.bottom_radius = 0.85
		cmesh.height = 0.06
		coals.mesh = cmesh
		var cmat := StandardMaterial3D.new()
		cmat.albedo_color = Color(0.25, 0.08, 0.05)
		cmat.emission_enabled = true
		cmat.emission = Color(0.9, 0.25, 0.08)
		cmat.emission_energy_multiplier = 0.4
		coals.material_override = cmat
		coals.position.y = 2.2
		root.add_child(coals)
		for k in 3:
			var ang := TAU * k / 3.0 + 0.4
			var sk: Node3D = w.put("res://assets/halloween/skull.gltf" if k != 1 else "res://assets/halloween/bone_A.gltf", Vector3(cos(ang) * 1.5, 0, sin(ang) * 1.5), 0.35, ang, root)
			w.tint(sk, Color(0.8, 0.78, 0.7))
		var flame := MeshInstance3D.new()
		var fm := CylinderMesh.new()
		fm.top_radius = 0.0
		fm.bottom_radius = 0.7
		fm.height = 1.8
		fm.radial_segments = 6
		flame.mesh = fm
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(1.0, 0.55, 0.15)
		fmat.emission_enabled = true
		fmat.emission = Color(1.0, 0.55, 0.15)
		fmat.emission_energy_multiplier = 2.5
		fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		flame.material_override = fmat
		flame.position.y = 3.1
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(flame)
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.7, 0.35)
		lamp.omni_range = 12.0
		lamp.position.y = 3.4
		root.add_child(lamp)
		# кольцо зажигания: заполняется, пока герой стоит рядом
		var ring := MeshInstance3D.new()
		ring.mesh = w.ring_mesh_get()
		var rmat := ShaderMaterial.new()
		rmat.shader = w.ring_shader
		rmat.set_shader_parameter("col", Color(1.0, 0.75, 0.3))
		rmat.set_shader_parameter("fade", 0.2)
		ring.material_override = rmat
		ring.position.y = 0.05
		ring.scale = Vector3(75.0 / S, 1, 75.0 / S)
		root.add_child(ring)
		# искры над пламенем
		var sp := CPUParticles3D.new()
		sp.amount = 14
		sp.lifetime = 1.4
		sp.direction = Vector3.UP
		sp.spread = 25.0
		sp.gravity = Vector3(0, 1.2, 0)
		sp.initial_velocity_min = 0.6
		sp.initial_velocity_max = 1.4
		var spm := SphereMesh.new()
		spm.radius = 0.05
		spm.height = 0.1
		var spmat := StandardMaterial3D.new()
		spmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		spmat.albedo_color = Color(1.0, 0.7, 0.3)
		spm.material = spmat
		sp.mesh = spm
		sp.position.y = 3.3
		sp.emitting = false
		root.add_child(sp)
		braz.append({"root": root, "flame": flame, "lamp": lamp, "ring": rmat, "sparks": sp, "coals": cmat})


func _trap_node() -> Dictionary:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.5, 0.2, 0.2, 0.5)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.55
	cm.bottom_radius = 0.55
	cm.height = 0.04
	cm.radial_segments = 8
	mi.mesh = cm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return {"node": mi, "mat": m}


func update(_delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	var me = g.local_hero()
	if me != null:
		torch.position = w.to3(me.pos, 2.4)
		if OS.get_environment("ARENA_CAM") != "":
			torch.position = w.to3(g.arena_geom()[0], 6.0) + Vector3(2.0, 0, 6.0)
			torch.omni_range = 30.0
	for i in braz.size():
		if i >= g.arena_braz.size():
			break
		var b: Dictionary = g.arena_braz[i]
		var v: Dictionary = braz[i]
		v.flame.visible = b.lit
		v.sparks.emitting = b.lit
		v.coals.emission_energy_multiplier = (2.2 + 0.5 * sin(t * 8.0 + i)) if b.lit else 0.3 + 1.2 * b.p
		v.lamp.light_energy = (2.2 + 0.4 * sin(t * 9.0 + i)) if b.lit else 0.3 + 1.2 * b.p
		v.ring.set_shader_parameter("fade", 0.12 + 0.5 * b.p if not b.lit else 0.0)
		if not b.lit and b.p > 0.0:
			v.flame.visible = true
			v.flame.scale = Vector3.ONE * (0.2 + 0.5 * b.p)
		else:
			v.flame.scale = Vector3(1.0 + 0.08 * sin(t * 11.0 + i), 1.0 + 0.15 * sin(t * 7.0 + i * 2.0), 1.0 + 0.08 * sin(t * 11.0 + i))
	while traps.size() < g.arena_traps.size():
		traps.append(_trap_node())
	for k in traps.size():
		var tv: Dictionary = traps[k]
		if k >= g.arena_traps.size():
			tv.node.visible = false
			continue
		var tp: Dictionary = g.arena_traps[k]
		tv.node.visible = true
		tv.node.position = w.to3(tp.pos, 0.06)
		# малозаметные: бледный круг, мигает пока взводится; оглушение красноватое, замедление синеватое
		var col := Color(0.55, 0.25, 0.2) if int(tp.kind) == 0 else Color(0.2, 0.35, 0.6)
		var md := 9999.0
		for hh in g.heroes:
			if hh.dead <= 0.0:
				md = min(md, hh.pos.distance_to(tp.pos))
		var near: float = clamp(1.0 - (md - 70.0) / 150.0, 0.0, 1.0)   # почти невидимы, проявляются вблизи
		col.a = (0.03 + near * 0.6) * ((0.7 + 0.3 * sin(t * 12.0)) if tp.arm > 0.0 else 1.0)
		tv.mat.albedo_color = col
