class_name RoleDB
extends RefCounted

## Data seluruh role (class). Satu-satunya tempat angka role disimpan,
## jadi balancing cukup dilakukan di file ini.
##
## Stat:
##   max_hp        : HP maksimum
##   gun_mult      : pengali damage senjata api
##   knife_mult    : pengali damage pisau
##   damage_taken  : pengali damage yang diterima (defense; < 1 = lebih tahan)
##   speed_mult    : pengali kecepatan gerak
## Pasif (identitas di luar ultimate):
##   knife_heal_mult, knife_range, parry_window, push_mult, cryo_slow
## Stat bar di menu (1-5) hanya untuk tampilan dan disusun dari angka di atas.

const ORDER: Array[String] = ["berserker", "marksman", "tank", "mage"]
const DEFAULT_ROLE: String = "marksman"

const ROLES: Dictionary = {
	"berserker": {
		"name": "BERSERKER",
		"tag": "Close Combat / Sustain",
		"desc": "Petarung jarak dekat yang hidup dari darah musuh. Makin dekat, makin sulit dibunuh.",
		"color": Color(1.0, 0.22, 0.18),
		"max_hp": 115.0,
		"gun_mult": 1.0,
		"knife_mult": 1.5,
		"damage_taken": 0.9,
		"speed_mult": 1.05,
		"knife_heal_mult": 1.5,
		"knife_range": 5.0,
		"parry_window": 0.2,
		"push_mult": 1.0,
		"cryo_slow": 0.0,
		"bars": {"HP": 3, "DMG": 4, "DEF": 3, "SPD": 4},
		"passive": "Pisau +50% damage, +50% heal, jangkauan 5 m",
		"strength": "Lifesteal & sustain",
		"weakness": "Harus dekat dengan musuh",
		"ult_id": "blood_reaper",
		"ult_name": "BLOOD REAPER",
		"ult_desc": "Aura darah radius 9 m selama 4 dtk. Menguras semua musuh di dalamnya dan mengubah damage jadi HP (bisa overheal).",
		"ult_script": "res://scripts/ults/ult_blood_reaper.gd",
	},
	"marksman": {
		"name": "MARKSMAN",
		"tag": "Ranged / Burst",
		"desc": "Penembak jarak jauh dengan damage senjata tertinggi, tapi tubuhnya rapuh.",
		"color": Color(0.35, 0.85, 1.0),
		"max_hp": 100.0,
		"gun_mult": 1.3,
		"knife_mult": 1.0,
		"damage_taken": 1.15,
		"speed_mult": 1.05,
		"knife_heal_mult": 1.0,
		"knife_range": 4.2,
		"parry_window": 0.2,
		"push_mult": 1.0,
		"cryo_slow": 0.0,
		"bars": {"HP": 3, "DMG": 5, "DEF": 2, "SPD": 4},
		"passive": "Senjata api +30% damage",
		"strength": "Damage laser & senjata tinggi",
		"weakness": "Defense rendah (+15% damage diterima)",
		"ult_id": "hyper_beam",
		"ult_name": "HYPER BEAM",
		"ult_desc": "Charging 1 dtk lalu laser raksasa 3 dtk yang menembus semua musuh di jalurnya.",
		"ult_script": "res://scripts/ults/ult_hyper_beam.gd",
	},
	"tank": {
		"name": "TANK",
		"tag": "Defense / Counter",
		"desc": "Benteng berjalan. Menahan serangan, menangkis, lalu membalas dengan keras.",
		"color": Color(0.4, 1.0, 0.75),
		"max_hp": 180.0,
		"gun_mult": 0.85,
		"knife_mult": 1.0,
		"damage_taken": 0.7,
		"speed_mult": 0.88,
		"knife_heal_mult": 1.0,
		"knife_range": 4.2,
		"parry_window": 0.32,
		"push_mult": 1.6,
		"cryo_slow": 0.0,
		"bars": {"HP": 5, "DMG": 2, "DEF": 5, "SPD": 2},
		"passive": "Jendela parry 0,32 dtk, push 60% lebih kuat",
		"strength": "Counter & perlindungan",
		"weakness": "Damage normal lebih rendah, lambat",
		"ult_id": "aegis",
		"ult_name": "AEGIS REFLECTION",
		"ult_desc": "Perisai 4,5 dtk: kebal, memantulkan semua proyektil ke penembaknya, lalu meledak di akhir.",
		"ult_script": "res://scripts/ults/ult_aegis.gd",
	},
	"mage": {
		"name": "MAGE",
		"tag": "AoE / Crowd Control",
		"desc": "Penyihir rapuh yang mengendalikan medan perang dari kejauhan.",
		"color": Color(1.0, 0.55, 0.15),
		"max_hp": 80.0,
		"gun_mult": 1.05,
		"knife_mult": 1.0,
		"damage_taken": 1.15,
		"speed_mult": 1.0,
		"knife_heal_mult": 1.0,
		"knife_range": 4.2,
		"parry_window": 0.2,
		"push_mult": 1.0,
		"cryo_slow": 0.45,
		"bars": {"HP": 1, "DMG": 5, "DEF": 2, "SPD": 3},
		"passive": "Peluru Cryo memperlambat musuh 45% selama 1,5 dtk",
		"strength": "AoE damage masif",
		"weakness": "HP rendah, harus pandai memilih posisi",
		"ult_id": "apocalypse",
		"ult_name": "APOCALYPSE",
		"ult_desc": "Bidik area, nuklir jatuh 2,4 dtk kemudian: ledakan radius 10 m (makin dekat pusat makin sakit) + area terbakar.",
		"ult_script": "res://scripts/ults/ult_apocalypse.gd",
	},
}


static func get_role(id: String) -> Dictionary:
	return ROLES.get(id, ROLES[DEFAULT_ROLE])


static func is_valid(id: String) -> bool:
	return ROLES.has(id)
