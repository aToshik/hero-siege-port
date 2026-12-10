class_name HeroLook
extends RefCounted
## «Узнаваемые» скины Смотрителей (dev): своя перекраска палитры (tools/hero_recolor.py), силуэтные детали из примитивов
## на костях, свечение оружия (emission, без света) и кольцо-аура под ногами. Всё дешёвое: ≤ 4 меша на героя, без частиц и источников света.
## part: [кость, форма, размер(Vector3), позиция, поворот°, цвет, свечение]; формы: sphere, cyl, cone, box, torus.

static var on := false   # включает main.gd в dev-версии
const TEX := "res://assets/heroes/looks/"

const LOOKS := {
	"signal": {"ring": Color(1.0, 0.65, 0.2), "glow": Color(1.0, 0.6, 0.15), "parts": [
		["hips", "sphere", Vector3(0.16, 0.2, 0.16), Vector3(0.28, 0.02, 0.0), Vector3.ZERO, Color(1.0, 0.6, 0.15), 3.0],   # сигнальный фонарь на поясе
		["head", "cyl", Vector3(0.85, 0.07, 0.85), Vector3(0, 0.62, 0), Vector3.ZERO, Color(0.25, 0.17, 0.1), 0.0],
		["head", "cyl", Vector3(0.55, 0.3, 0.55), Vector3(0, 0.78, 0), Vector3.ZERO, Color(0.3, 0.2, 0.12), 0.0]]},   # шляпа сигнальщика
	"smith": {"ring": Color(1.0, 0.45, 0.1), "glow": Color(1.0, 0.4, 0.05), "show": [], "parts": [
		["chest", "sphere", Vector3(0.3, 0.2, 0.3), Vector3(0.24, 0.12, 0), Vector3.ZERO, Color(0.45, 0.45, 0.5), 0.0],     # наплечники
		["chest", "sphere", Vector3(0.3, 0.2, 0.3), Vector3(-0.24, 0.12, 0), Vector3.ZERO, Color(0.45, 0.45, 0.5), 0.0],
		["chest", "box", Vector3(0.6, 0.12, 0.2), Vector3(0, 0.34, 0), Vector3.ZERO, Color(0.3, 0.28, 0.3), 0.0]]},
	"weaver": {"ring": Color(0.5, 0.8, 1.0), "glow": Color(0.4, 0.8, 1.0), "keep": ["Mage_Hat"], "parts": [
		["chest", "torus", Vector3(0.9, 0.9, 0.9), Vector3(0, 0.15, 0), Vector3(0, 0, 0), Color(0.5, 0.85, 1.0), 2.5]]},      # «нить» вокруг плеч
	"bellringer": {"ring": Color(1.0, 0.85, 0.3), "glow": Color(1.0, 0.85, 0.3), "parts": [
		["chest", "cone", Vector3(0.42, 0.46, 0.42), Vector3(0, -0.12, -0.42), Vector3(180, 0, 0), Color(0.95, 0.75, 0.2), 0.6],   # колокол за спиной
		["chest", "sphere", Vector3(0.1, 0.1, 0.1), Vector3(0, -0.36, -0.42), Vector3.ZERO, Color(0.5, 0.35, 0.1), 0.0]]},
	"harpooner": {"ring": Color(0.3, 0.8, 0.9), "glow": Color(0.3, 0.8, 0.9), "parts": [
		["chest", "cyl", Vector3(0.5, 0.07, 0.5), Vector3(0, 0.0, 0), Vector3(90, 0, 20), Color(0.8, 0.65, 0.3), 0.0],     # канат через грудь
		["head", "cone", Vector3(0.16, 0.5, 0.16), Vector3(0.42, 0.6, 0), Vector3(0, 0, -45), Color(0.9, 0.9, 0.85), 0.0],  # клыки/рога
		["head", "cone", Vector3(0.16, 0.5, 0.16), Vector3(-0.42, 0.6, 0), Vector3(0, 0, 45), Color(0.9, 0.9, 0.85), 0.0]]},
	"ashbearer": {"ring": Color(1.0, 0.4, 0.1), "glow": Color(1.0, 0.35, 0.05), "parts": [
		["chest", "sphere", Vector3(0.18, 0.18, 0.18), Vector3(0.0, 0.55, 0.0), Vector3.ZERO, Color(1.0, 0.4, 0.1), 3.5],   # уголёк над плечом
		["head", "cone", Vector3(0.2, 0.7, 0.2), Vector3(0.32, 0.8, 0), Vector3(0, 0, -25), Color(0.15, 0.12, 0.12), 0.0],
		["head", "cone", Vector3(0.2, 0.7, 0.2), Vector3(-0.32, 0.8, 0), Vector3(0, 0, 25), Color(0.15, 0.12, 0.12), 0.0]]},
	"mistblade": {"ring": Color(0.6, 0.5, 1.0), "glow": Color(0.6, 0.6, 1.0), "parts": [
		["head", "sphere", Vector3(0.09, 0.09, 0.09), Vector3(0.14, 0.18, 0.42), Vector3.ZERO, Color(0.6, 0.9, 1.0), 4.0],  # светящиеся глаза
		["head", "sphere", Vector3(0.09, 0.09, 0.09), Vector3(-0.14, 0.18, 0.42), Vector3.ZERO, Color(0.6, 0.9, 1.0), 4.0]]},
	"houndmaster": {"ring": Color(0.8, 0.5, 0.2), "glow": Color(0.9, 0.55, 0.2), "parts": [
		["chest", "box", Vector3(0.12, 0.3, 0.12), Vector3(0.0, 0.0, 0.2), Vector3(0, 0, 25), Color(0.5, 0.3, 0.15), 0.0],  # перевязь с клыками
		["head", "cone", Vector3(0.14, 0.4, 0.14), Vector3(0.48, 0.3, 0.1), Vector3(0, 0, -55), Color(0.85, 0.8, 0.65), 0.0],
		["head", "cone", Vector3(0.14, 0.4, 0.14), Vector3(-0.48, 0.3, 0.1), Vector3(0, 0, 55), Color(0.85, 0.8, 0.65), 0.0]]},
	"stormcaller": {"ring": Color(0.5, 0.8, 1.0), "glow": Color(0.7, 0.9, 1.0), "parts": [
		["head", "cone", Vector3(0.16, 1.1, 0.16), Vector3(0, 1.25, 0), Vector3.ZERO, Color(0.8, 0.95, 1.0), 4.0],         # молниеотвод на макушке
		["chest", "torus", Vector3(0.9, 0.9, 0.9), Vector3(0, 0.15, 0), Vector3(0, 0, 25), Color(0.7, 0.9, 1.0), 3.0]]},
	"lightbearer": {"ring": Color(1.0, 0.95, 0.5), "glow": Color(1.0, 0.95, 0.5), "parts": [
		["head", "torus", Vector3(1.4, 1.4, 1.4), Vector3(0, 1.05, 0), Vector3.ZERO, Color(1.0, 0.95, 0.5), 4.0],       # нимб
		["chest", "cone", Vector3(0.12, 0.5, 0.12), Vector3(0.0, 0.05, -0.2), Vector3(180, 0, 0), Color(1.0, 0.95, 0.6), 1.5]]},
	"sapper": {"ring": Color(1.0, 0.6, 0.2), "glow": Color(1.0, 0.5, 0.1), "parts": [
		["hips", "sphere", Vector3(0.4, 0.4, 0.4), Vector3(0.0, 0.0, -0.42), Vector3.ZERO, Color(0.12, 0.1, 0.1), 0.0],   # мешок с бомбами
		["hips", "sphere", Vector3(0.08, 0.08, 0.08), Vector3(0.0, 0.25, -0.42), Vector3.ZERO, Color(1.0, 0.6, 0.1), 4.0]]},
	"gunner": {"ring": Color(0.5, 0.6, 0.8), "glow": Color(1.0, 0.6, 0.2),
		"models": [["chest", "res://assets/heroes/gear/cannon.gltf", Vector3(-0.36, -0.3, -0.19), Vector3(0, 180, 0), 1.7, "wood"]],   # ручная пушка (Kenney Pirate Kit, CC0)
		"parts": [
		["chest", "sphere", Vector3(0.28, 0.2, 0.28), Vector3(0.24, 0.12, 0), Vector3.ZERO, Color(0.35, 0.37, 0.45), 0.0],
		["chest", "sphere", Vector3(0.28, 0.2, 0.28), Vector3(-0.24, 0.12, 0), Vector3.ZERO, Color(0.35, 0.37, 0.45), 0.0]]},
}

static var _ring_tex: Texture2D


static func tex_for(key: String) -> Texture2D:
	var p := TEX + key + ".png"
	return load(p) if ResourceLoader.exists(p) else null


## Вешает детали и свечение; вызывается после HeroModels.dress.
static func apply(n: Node, key: String) -> void:
	if not LOOKS.has(key):
		return
	var look: Dictionary = LOOKS[key]
	var sk := n.find_child("Skeleton3D", true, false) as Skeleton3D
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		if mi.name in look.get("keep", []):
			mi.visible = true
	# перекраска палитры
	var tex := tex_for(key)
	if tex:
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			if _on_gear(mi):
				continue
			for s in mi.mesh.get_surface_count():
				var mat = mi.mesh.surface_get_material(s)
				if mat is BaseMaterial3D:
					var mm: BaseMaterial3D = mat.duplicate()
					mm.albedo_texture = tex
					mm.albedo_color = Color.WHITE
					mi.set_surface_override_material(s, mm)
	# свечение оружия в руках
	var g: Color = look.get("glow", Color.BLACK)
	if g != Color.BLACK:
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			if mi.get_parent() is BoneAttachment3D and mi.visible:
				for s in mi.mesh.get_surface_count():
					var mat = mi.mesh.surface_get_material(s)
					if mat is BaseMaterial3D:
						var mm: BaseMaterial3D = mat.duplicate()
						mm.emission_enabled = true
						mm.emission = g
						mm.emission_energy_multiplier = 0.35
						mi.set_surface_override_material(s, mm)
	if sk:
		for m in look.get("models", []):
			var mb := BoneAttachment3D.new()
			mb.bone_name = m[0]
			sk.add_child(mb)
			var mn: Node3D = load(m[1]).instantiate()
			for q in mn.find_children("*", "MeshInstance3D", true, false):
				if q.position.length() > 3.0:
					q.position = Vector3.ZERO   # в Kenney-модели корневой меш смещён
				if m.size() > 5 and m[5] != "":   # убрать поверхность с материалом по имени (деревянный лафет)
					var src: Mesh = q.mesh
					var am := ArrayMesh.new()
					for si in src.get_surface_count():
						var sm := src.surface_get_material(si)
						if sm and sm.resource_name == m[5]:
							continue
						am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(si))
						am.surface_set_material(am.get_surface_count() - 1, sm)
					q.mesh = am
			mn.position = m[2]
			mn.rotation_degrees = m[3]
			mn.scale = Vector3.ONE * m[4]
			mb.add_child(mn)
		for p in look.get("parts", []):
			var ba := BoneAttachment3D.new()
			ba.bone_name = p[0]
			sk.add_child(ba)
			var pm := _part(p)
			ba.add_child(pm)
			if OS.get_cmdline_user_args().has("--dbg"):
				print(p[0], " ", pm.global_position, " ", sk.get_bone_global_rest(sk.find_bone(p[0])).origin, " skscale ", sk.global_transform.basis.get_scale())
	# кольцо-аура под ногами
	var ring := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.5, 1.5)
	q.orientation = PlaneMesh.FACE_Y
	ring.mesh = q
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rm.albedo_texture = ring_texture()
	rm.albedo_color = look.get("ring", Color.WHITE)
	rm.no_depth_test = false
	ring.material_override = rm
	ring.position.y = 0.03
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(ring)


static func _on_gear(n: Node) -> bool:
	var p := n.get_parent()
	while p:
		if p is BoneAttachment3D:
			return true
		p = p.get_parent()
	return false


static func ring_texture() -> Texture2D:
	if _ring_tex == null:
		var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
		for y in 128:
			for x in 128:
				var d := Vector2(x - 63.5, y - 63.5).length() / 64.0
				var a := clampf(1.0 - absf(d - 0.78) / 0.14, 0.0, 1.0) * 0.9 + clampf(1.0 - d, 0.0, 1.0) * 0.22
				img.set_pixel(x, y, Color(1, 1, 1, a if d < 1.0 else 0.0))
		_ring_tex = ImageTexture.create_from_image(img)
	return _ring_tex


static func _part(p: Array) -> MeshInstance3D:
	var m: Mesh
	var sz: Vector3 = p[2]
	match p[1]:
		"sphere":
			var s := SphereMesh.new()
			s.radius = 0.5; s.height = 1.0; s.radial_segments = 10; s.rings = 5
			m = s
		"cyl":
			var c := CylinderMesh.new()
			c.top_radius = 0.5; c.bottom_radius = 0.5; c.height = 1.0; c.radial_segments = 12
			m = c
		"cone":
			var c2 := CylinderMesh.new()
			c2.top_radius = 0.0; c2.bottom_radius = 0.5; c2.height = 1.0; c2.radial_segments = 8
			m = c2
		"torus":   # кольцо: плоский квад с текстурой кольца, аддитивный, виден с двух сторон
			var q := QuadMesh.new()
			q.orientation = PlaneMesh.FACE_Y
			m = q
		_:
			var b := BoxMesh.new()
			m = b
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.scale = sz
	mi.position = p[3]
	mi.rotation_degrees = p[4]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = p[5]
	mat.roughness = 0.6
	if p[6] > 0.0:
		mat.emission_enabled = true
		mat.emission = p[5]
		mat.emission_energy_multiplier = p[6]
	if p[1] == "torus":
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.albedo_texture = ring_texture()
		mat.emission_enabled = false
		mi.scale = Vector3(sz.x * 1.2, 1.0, sz.z * 1.2)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
