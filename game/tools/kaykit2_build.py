"""Собирает героя KayKit Adventurers 2.0: модель персонажа + нужные клипы из KayKit Character Animations (Rig_Medium).

Модель 2.0 приходит без анимаций, клипы лежат отдельными .glb на том же скелете (23 кости).
Скрипт дописывает выбранные клипы в .glb персонажа (каналы находятся по имени кости) и даёт им
короткие имена, которые использует игра (Idle, Run, Chop...).

  python3 tools/kaykit2_build.py <Characters/gltf/X.glb> <папка Rig_Medium> <выход.glb> "Idle_A=Idle,Running_A=Run,..."

Полный список того, что берём каждому герою: HEROES ниже, запуск без аргументов собирает всё:
  python3 tools/kaykit2_build.py --all <KayKit_Adventurers_2.0_FREE> <KayKit_Character_Animations_1.1> assets/heroes
После замены .glb нужен godot --headless --import.
"""
import glob, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from strip_glb import load, save

# Общие клипы всем героям: стойка, бег, смерть, бросок, касты. Неиспользуемые не берём: каждый клип ~30 КБ.
COMMON = {
    "Idle_A": "Idle", "Running_A": "Run", "Death_A": "Death", "Throw": "Throw",
    "Ranged_Magic_Raise": "Raise", "Ranged_Magic_Shoot": "Cast", "Ranged_Magic_Spellcasting_Long": "CastLong",
}
MELEE_1H = {"Melee_1H_Attack_Chop": "Chop", "Melee_1H_Attack_Slice_Diagonal": "Slice", "Melee_1H_Attack_Slice_Horizontal": "SliceH",
    "Melee_1H_Attack_Jump_Chop": "JumpChop", "Melee_1H_Attack_Stab": "Stab", "Melee_Block_Attack": "Bash", "Skeletons_Taunt": "Taunt"}
MELEE_2H = {"Melee_2H_Attack_Chop": "Chop2H", "Melee_2H_Attack_Slice": "Slice2H", "Melee_2H_Attack_Spin": "Spin",
    "Melee_2H_Attack_Stab": "Stab2H"}
DUAL = {"Melee_Dualwield_Attack_Chop": "DualChop", "Melee_Dualwield_Attack_Slice": "DualSlice", "Melee_Dualwield_Attack_Stab": "DualStab"}
MAGIC = {"Ranged_Magic_Spellcasting": "Spell", "Ranged_Magic_Summon": "Summon"}
RANGED_1H = {"Ranged_1H_Shoot": "Shoot", "Ranged_1H_Reload": "Reload"}
RANGED_2H = {"Ranged_2H_Shoot": "Shoot2H", "Ranged_2H_Shooting": "Volley2H"}

# Модель -> клипы (объединение того, что нужно её героям, см. scripts/hero_models.gd)
HEROES = {
    "Ranger": [COMMON, RANGED_1H],                                                  # Сигнальщик
    "Rogue": [COMMON, {k: v for k, v in MELEE_1H.items() if v != "Stab"}],                                                    # Ковальщица
    "Knight": [COMMON, {k: v for k, v in MELEE_1H.items() if v != "Taunt"}, RANGED_2H],                                        # Звонарь, Пушкарь
    "Mage": [COMMON, MAGIC],                                                        # Ткач, Пеплоносец, Громоотводчица
    "Barbarian": [COMMON, MELEE_2H, DUAL, {"Skeletons_Taunt": "Taunt", "Waving": "Wave"}],  # Гарпунёр, Псарь
    "Rogue_Hooded": [COMMON, DUAL, {"Melee_2H_Attack_Spinning": "Spinning", "Dodge_Forward": "Dodge", "Ranged_Magic_Summon": "Summon"}],  # Мглорез и его двойники
}


def acc_bytes(j, b, ai):
    acc = j["accessors"][ai]
    v = j["bufferViews"][acc["bufferView"]]
    comp = {5126: 4, 5123: 2, 5125: 4, 5121: 1, 5122: 2, 5120: 1}[acc["componentType"]]
    n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[acc["type"]]
    assert "byteStride" not in v or v["byteStride"] == comp * n, "interleaved animation data"
    off = v.get("byteOffset", 0) + acc.get("byteOffset", 0)
    return b[off: off + acc["count"] * comp * n]


def build(char, anim_dir, out, wanted):
    j, b = load(char)
    b = bytearray(b)
    by_name = {n.get("name"): i for i, n in enumerate(j["nodes"])}
    j["animations"] = []
    found = set()
    for path in sorted(glob.glob(os.path.join(anim_dir, "*.glb"))):
        ja, ba = load(path)
        for a in ja.get("animations", []):
            if a["name"] not in wanted or a["name"] in found:
                continue
            found.add(a["name"])
            amap = {}
            samplers = []
            for s in a["samplers"]:
                ns = dict(s)
                for k in ("input", "output"):
                    ai = s[k]
                    if ai not in amap:
                        data = acc_bytes(ja, ba, ai)
                        while len(b) % 4:
                            b.append(0)
                        j["bufferViews"].append({"buffer": 0, "byteOffset": len(b), "byteLength": len(data)})
                        b += data
                        acc = dict(ja["accessors"][ai])
                        acc["bufferView"] = len(j["bufferViews"]) - 1
                        acc.pop("byteOffset", None)
                        j["accessors"].append(acc)
                        amap[ai] = len(j["accessors"]) - 1
                    ns[k] = amap[ai]
                samplers.append(ns)
            channels = []
            for c in a["channels"]:
                nm = ja["nodes"][c["target"]["node"]].get("name")
                if nm in by_name:
                    channels.append({"sampler": c["sampler"], "target": {"node": by_name[nm], "path": c["target"]["path"]}})
            j["animations"].append({"name": wanted[a["name"]], "samplers": samplers, "channels": channels})
    missing = set(wanted) - found
    if missing:
        raise SystemExit("нет клипов: %s" % ", ".join(sorted(missing)))
    j["buffers"] = [{"byteLength": len(b)}]
    save(out, j, bytes(b))
    print("%s: %d клипов, %d КБ" % (os.path.basename(out), len(j["animations"]), os.path.getsize(out) // 1024))


if __name__ == "__main__":
    if sys.argv[1] == "--all":
        adv, anims, dst = sys.argv[2:5]
        anim_dir = os.path.join(anims, "Animations/gltf/Rig_Medium")
        for model, groups in HEROES.items():
            wanted = {}
            for g in groups:
                wanted.update(g)
            build(os.path.join(adv, "Characters/gltf/%s.glb" % model), anim_dir, os.path.join(dst, model + ".glb"), wanted)
    else:
        wanted = {}
        for a in sys.argv[4].split(","):
            o, _, n = a.partition("=")
            wanted[o] = n or o
        build(sys.argv[1], sys.argv[2], sys.argv[3], wanted)
