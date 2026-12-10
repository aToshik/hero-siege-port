class_name HeroModels
extends RefCounted
## Модели Смотрителей (KayKit Adventurers 2.0 + Character Animations, CC0): какую сцену брать, какое оружие
## повесить на кисти (attach: [сцена, кость]), что спрятать (hide), какой анимацией бить, цвет снаряда.
## tint — оттенок поверх текстуры, texture — своя перекраска текстуры (Мглорез, Громоотводчица). Используют world3d.gd и portrait.gd.
## attacks — замахи по очереди на автоатаке; cast — анимация умения по умолчанию, casts — своя для умения (id).
## holds — клип, который повторяется всё время действия умения (id зоны или эффекта героя, см. world3d.hero_hold).
## Имена анимаций — из tools/kaykit2_build.py (см. assets/CREDITS.md):
##   ближний бой: Chop, Slice, SliceH, Stab, JumpChop (прыжок с ударом), Bash (удар щитом), Taunt (рёв),
##   Chop2H, Slice2H, Stab2H, Spin, Spinning (быстрый волчок), DualChop, DualSlice, DualStab, Dodge;
##   стрельба: Shoot, Reload, Shoot2H, Volley2H, Throw;
##   магия: Cast, Spell (короткий взмах), CastLong, Raise, Summon (призыв, двумя руками вверх); прочее: Wave.
## Какие клипы есть у какой модели — HEROES в tools/kaykit2_build.py.

const GEAR := "res://assets/heroes/gear/"
const R := "handslot.r"
const L := "handslot.l"

const ALL := {
	"signal": {"scene": "res://assets/heroes/Ranger.glb", "attach": [[GEAR + "crossbow_1handed.gltf", R]],
		"attack": "Shoot", "attacks": ["Shoot"], "cast": "Shoot", "casts": {"charge": "Reload", "beam": "Raise"}, "scale": 1.2, "bolt": Color(1.0, 0.7, 0.3)},
	"smith": {"scene": "res://assets/heroes/Rogue.glb", "attach": [[GEAR + "sword_1handed.gltf", R], [GEAR + "shield_round_color.gltf", L]],
		"attack": "Chop", "attacks": ["Chop", "Slice", "Bash", "SliceH"], "cast": "JumpChop", "casts": {"throw": "Throw", "avatar": "Taunt"}, "scale": 1.25, "melee": true, "tint": Color(1.0, 0.86, 0.78)},
	"weaver": {"scene": "res://assets/heroes/Mage.glb", "attach": [[GEAR + "staff.gltf", R]],
		"attack": "Cast", "attacks": ["Cast"], "cast": "CastLong", "casts": {"thrall": "Summon", "calm": "Raise"}, "scale": 1.2, "bolt": Color(0.55, 0.75, 1.0), "tint": Color(0.75, 0.85, 1.0)},
	"bellringer": {"scene": "res://assets/heroes/Knight.glb", "attach": [[GEAR + "sword_1handed.gltf", R], [GEAR + "shield_badge_color.gltf", L]],
		"attack": "Chop", "attacks": ["Chop", "Slice", "Stab"], "cast": "Raise", "casts": {"soundwave": "Bash", "alarm": "JumpChop"}, "scale": 1.25, "bolt": Color(1.0, 0.92, 0.55), "tint": Color(1.0, 0.92, 0.75)},
	"harpooner": {"scene": "res://assets/heroes/Barbarian.glb", "attach": [[GEAR + "axe_2handed.gltf", R]], "hide": ["Barbarian_BearHat"],
		"attack": "Chop2H", "attacks": ["Slice2H", "Chop2H", "Stab2H"], "cast": "Throw", "casts": {"cleave": "Spin", "final": "Chop2H"}, "scale": 1.25, "melee": true},
	"ashbearer": {"scene": "res://assets/heroes/Mage.glb", "attach": [[GEAR + "wand.gltf", R]], "hide": ["Mage_Hat"],
		"attack": "Cast", "attacks": ["Cast", "Spell"], "cast": "CastLong", "casts": {"ash_shell": "Spell", "chain_fire": "Throw", "ash_rain": "Summon"}, "scale": 1.2, "bolt": Color(1.0, 0.45, 0.15), "tint": Color(1.0, 0.72, 0.62)},
	"mistblade": {"scene": "res://assets/heroes/Rogue_Hooded.glb", "attach": [[GEAR + "dagger.gltf", R], [GEAR + "dagger.gltf", L]],
		"attack": "DualChop", "attacks": ["DualChop", "DualSlice", "DualStab"], "cast": "Dodge", "casts": {"whirl": "Spinning", "twins": "Summon"}, "holds": {"whirl": "Spinning"}, "scale": 1.2, "melee": true, "texture": "res://assets/heroes/rogue_mist_texture.png"},
	"houndmaster": {"scene": "res://assets/heroes/Barbarian.glb", "attach": [[GEAR + "axe_1handed.gltf", R], [GEAR + "axe_1handed.gltf", L]],
		"attack": "DualChop", "attacks": ["DualChop", "DualSlice"], "cast": "Wave", "casts": {"roar": "Taunt", "eagle": "Raise"}, "scale": 1.25, "melee": true, "tint": Color(0.85, 0.78, 0.62)},
	"stormcaller": {"scene": "res://assets/heroes/Mage.glb", "attach": [[GEAR + "wand.gltf", R], [GEAR + "spellbook_open.gltf", L]], "hide": ["Mage_Hat"],
		"attack": "Cast", "attacks": ["Cast"], "cast": "Spell", "casts": {"strike": "Raise", "rod": "CastLong"}, "holds": {"drain": "Spell"}, "scale": 1.2, "bolt": Color(0.65, 0.85, 1.0), "texture": "res://assets/heroes/mage_storm_texture.png"},
	"lightbearer": {"scene": "res://assets/heroes/Rogue.glb", "attach": [[GEAR + "staff.gltf", R]],
		"attack": "Cast", "attacks": ["Cast"], "cast": "Raise", "casts": {"sunbeam": "CastLong", "ascension": "Raise"}, "scale": 1.2, "bolt": Color(1.0, 0.93, 0.6), "tint": Color(1.0, 0.95, 0.7)},
	"sapper": {"scene": "res://assets/heroes/Ranger.glb", "attach": [],
		"attack": "Throw", "attacks": ["Throw"], "cast": "Throw", "casts": {"smoke": "Reload", "minefield": "Raise"}, "scale": 1.2, "bolt": Color(1.0, 0.6, 0.2), "tint": Color(1.0, 0.78, 0.55)},
	"gunner": {"scene": "res://assets/heroes/Knight.glb", "attach": [[GEAR + "crossbow_2handed.gltf", R]], "hide": ["Knight_Helmet", "Knight_HelmetVisor", "Knight_Cape"],
		"attack": "Shoot2H", "attacks": ["Shoot2H"], "cast": "Shoot2H", "casts": {"grapeshot": "Volley2H", "barrage": "Raise"}, "scale": 1.25, "bolt": Color(0.35, 0.32, 0.3), "tint": Color(0.72, 0.76, 0.86)},
}

static var _cache := {}


static func get_cfg(key: String) -> Dictionary:
	var k: String = key if ALL.has(key) else "signal"
	if not _cache.has(k):
		var c: Dictionary = ALL[k].duplicate()
		c["key"] = k
		_cache[k] = c
	return _cache[k]


static func is_gear(nm: String) -> bool:
	return nm.begins_with("1H_") or nm.begins_with("2H_") or nm.contains("Shield") or nm in ["Mug", "Knife", "Knife_Offhand", "Throwable", "Spellbook", "Spellbook_open", "Barbarian_Hat", "Mage_Hat"]


## Прячет лишнее оружие и шляпы, красит модель, если задан оттенок.
static func dress(n: Node, cfg: Dictionary) -> void:
	_dress(n, cfg)
	if HeroLook.on and cfg.has("key"):
		HeroLook.apply(n, cfg.key)   # dev: узнаваемые скины (hero_look.gd)


static func _dress(n: Node, cfg: Dictionary) -> void:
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
