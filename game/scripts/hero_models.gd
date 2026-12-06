class_name HeroModels
extends RefCounted
## Модели Смотрителей (KayKit Adventurers, CC0): какую сцену брать, какое оружие оставить,
## какой анимацией бить, цвет снаряда. tint — оттенок поверх текстуры, texture — своя перекраска текстуры (Мглорез). Используют world3d.gd и portrait.gd.
## attacks — замахи по очереди на автоатаке; cast — анимация умения по умолчанию, casts — своя для умения (id).
## Имена анимаций — из tools/strip_glb.py (см. assets/CREDITS.md): Chop, Slice, SliceH, Bash, Chop2H, Slice2H, Spin,
## Shoot, ShootFast, Throw, Cast, CastLong, Raise.

const ALL := {
	"signal": {"scene": "res://assets/heroes/Rogue_Hooded.glb", "keep": ["1H_Crossbow"], "attack": "Shoot", "attacks": ["Shoot"], "cast": "Throw", "casts": {"charge": "Raise", "beam": "Raise"}, "scale": 1.2, "bolt": Color(1.0, 0.7, 0.3)},
	"smith": {"scene": "res://assets/heroes/Rogue.glb", "keep": [], "attack": "Chop", "attacks": ["Chop", "Slice", "Chop", "SliceH"], "cast": "SliceH", "casts": {"throw": "Bash", "avatar": "Chop2H"}, "scale": 1.25, "melee": true,
		"attach": [["res://assets/heroes/gear/sword_1handed.gltf", "handslot.r"], ["res://assets/heroes/gear/shield_round_color.gltf", "handslot.l"]], "tint": Color(1.0, 0.86, 0.78)},
	"weaver": {"scene": "res://assets/heroes/Mage.glb", "keep": ["2H_Staff", "Mage_Hat"], "attack": "Cast", "attacks": ["Cast"], "cast": "CastLong", "casts": {"calm": "Raise"}, "scale": 1.2, "bolt": Color(0.55, 0.75, 1.0), "tint": Color(0.75, 0.85, 1.0)},
	"bellringer": {"scene": "res://assets/heroes/Knight.glb", "keep": ["1H_Sword", "Badge_Shield"], "attack": "Chop", "attacks": ["Chop", "Slice"], "cast": "Raise", "casts": {"soundwave": "SliceH", "alarm": "Chop2H"}, "scale": 1.25, "bolt": Color(1.0, 0.92, 0.55), "tint": Color(1.0, 0.92, 0.75)},
	"harpooner": {"scene": "res://assets/heroes/Barbarian.glb", "keep": ["2H_Axe"], "hide": ["Barbarian_Hat"], "attack": "Chop2H", "attacks": ["Slice2H", "Chop2H"], "cast": "Throw", "casts": {"cleave": "Spin", "final": "Chop2H"}, "scale": 1.25, "melee": true},
	"ashbearer": {"scene": "res://assets/heroes/Mage.glb", "keep": ["1H_Wand"], "hide": ["Mage_Hat"], "attack": "Cast", "attacks": ["Cast"], "cast": "CastLong", "casts": {"ash_shell": "Cast", "chain_fire": "Throw"}, "scale": 1.2, "bolt": Color(1.0, 0.45, 0.15), "tint": Color(1.0, 0.72, 0.62)},
	"mistblade": {"scene": "res://assets/heroes/Rogue_Hooded.glb", "keep": ["Knife", "Knife_Offhand"], "attack": "DualChop", "attacks": ["DualChop", "DualSlice", "DualStab"], "cast": "Dodge", "casts": {"whirl": "Spin", "twins": "Raise"}, "scale": 1.2, "melee": true, "texture": "res://assets/heroes/rogue_mist_texture.png"},
	"houndmaster": {"scene": "res://assets/heroes/Barbarian.glb", "keep": ["1H_Axe", "1H_Axe_Offhand"], "attack": "Chop", "attacks": ["Chop", "Chop2H"], "cast": "Raise", "casts": {"roar": "Cheer", "eagle": "Raise"}, "scale": 1.25, "melee": true, "tint": Color(0.85, 0.78, 0.62)},
	"stormcaller": {"scene": "res://assets/heroes/Mage.glb", "keep": ["1H_Wand", "Spellbook_open"], "hide": ["Mage_Hat"], "attack": "Cast", "attacks": ["Cast"], "cast": "CastLong", "casts": {"strike": "Raise", "rod": "CastLong"}, "scale": 1.2, "bolt": Color(0.65, 0.85, 1.0), "texture": "res://assets/heroes/mage_storm_texture.png"},
	"gunner": {"scene": "res://assets/heroes/Knight.glb", "keep": [], "hide": ["Knight_Helmet", "Knight_Cape"], "attack": "Shoot2H", "attacks": ["Shoot2H"], "cast": "Shoot2H", "casts": {"grapeshot": "Throw", "barrage": "Raise"}, "scale": 1.25, "bolt": Color(0.35, 0.32, 0.3),
		"attach": [["res://assets/heroes/gear/crossbow_2handed.gltf", "handslot.r"]], "tint": Color(0.72, 0.76, 0.86)},
}

static func get_cfg(key: String) -> Dictionary:
	return ALL.get(key, ALL.signal)


static func is_gear(nm: String) -> bool:
	return nm.begins_with("1H_") or nm.begins_with("2H_") or nm.contains("Shield") or nm in ["Mug", "Knife", "Knife_Offhand", "Throwable", "Spellbook", "Spellbook_open", "Barbarian_Hat", "Mage_Hat"]


## Прячет лишнее оружие и шляпы, красит модель, если задан оттенок.
static func dress(n: Node, cfg: Dictionary) -> void:
	var keep: Array = cfg.get("keep", [])
	var hide: Array = cfg.get("hide", [])
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var nm: String = mi.name
		if (is_gear(nm) and not (nm in keep)) or nm in hide:
			mi.visible = false
	var sk := n.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk:
		for at in cfg.get("attach", []):
			var ba := BoneAttachment3D.new()
			ba.bone_name = at[1]
			sk.add_child(ba)
			ba.add_child(load(at[0]).instantiate())
	if cfg.has("tint") or cfg.has("texture"):
		var tex: Texture2D = load(cfg.texture) if cfg.has("texture") else null
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			for s in mi.mesh.get_surface_count():
				var mat = mi.mesh.surface_get_material(s)
				if mat is BaseMaterial3D:
					var mm: BaseMaterial3D = mat.duplicate()
					if cfg.has("tint"):
						mm.albedo_color = cfg.tint
					if tex:
						mm.albedo_texture = tex
					mi.set_surface_override_material(s, mm)
