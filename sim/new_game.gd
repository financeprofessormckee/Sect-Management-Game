extends RefCounted
## Builds the starting sect. Every entity is a plain Dictionary so the whole state can be
## printed, compared and saved as JSON.

const C := preload("res://sim/config.gd")
const Names := preload("res://sim/names.gd")
const Province := preload("res://sim/province.gd")

## Starting roster by realm: count, age range.
const START_ROSTER := [
	[150, 14, 70],
	[35, 30, 150],
	[8, 80, 300],
]


static func create(seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var state := {
		"seed": seed_value,
		"year": 1,
		"rng": rng,
		"treasury": 1500.0,
		"pavilion_stock": 250.0,
		"cp_outstanding": 0.0,
		"formation": C.FORMATION_START,
		"loans": [],
		"pensions": [
			{"name": "Retired Elder Mathilde", "stipend": 120.0, "years_left": 400},
			{"name": "Retired Elder Ortwin", "stipend": 120.0, "years_left": 700},
		],
		"master": {"name": Names.MASTER, "realm": 2, "stage": 2},
		"elders": _make_elders(),
		"disciples": [],
		"next_id": 1,
		"start_power": 0.0,
		"black_market_rate": C.OFFICIAL_RATE,
		"history": [],
		"game_over": "",
		"last_report": {},
		"province": Province.create_for_seed(seed_value),
	}
	for r in START_ROSTER.size():
		var spec: Array = START_ROSTER[r]
		for i in int(spec[0]):
			var d := make_disciple(state, rng.randi_range(spec[1], spec[2]), r, rng)
			d["stage"] = rng.randi_range(0, 3)
			d["progress"] = rng.randf_range(0.0, C.STAGE_REQ[r] * 0.9)
			d["cp"] = rng.randf_range(0.0, 20.0) * C.CP_SCALE[r]
			state["cp_outstanding"] += d["cp"]
			state["disciples"].append(d)
	state["start_power"] = sect_power(state)
	return state


static func make_disciple(state: Dictionary, age: int, realm: int, rng: RandomNumberGenerator, noble_share := 0.25, talent_bonus := 0.0) -> Dictionary:
	var house := ""
	if rng.randf() < noble_share:
		house = Names.HOUSES[rng.randi_range(0, Names.HOUSES.size() - 1)]
	var talent := rng.randfn(1.15 if house != "" else 1.0, 0.25) + talent_bonus
	var d := {
		"id": state["next_id"],
		"name": Names.disciple_name(rng, house),
		"house": house,
		"age": age,
		"lifespan_roll": rng.randf_range(0.9, 1.1),
		"realm": realm,
		"stage": 0,
		"progress": 0.0,
		"talent": clampf(talent, 0.4, 2.2),
		"cp": 0.0,
		"sat": 60.0,
		"years_at_peak": 0,
		"cooldown": 0,
		"injured": 0,
		"pill": false,
	}
	state["next_id"] += 1
	return d


static func _make_elders() -> Dictionary:
	# hall: realm, stage, faction, greed, starting satisfaction, talent
	var spec := {
		"martial": [3, 1, "merit", 0.20, 62.0, 1.1],
		"alchemy": [3, 2, "neutral", 0.30, 55.0, 1.2],
		"garden": [2, 3, "noble", 0.35, 58.0, 1.0],
		"forging": [3, 3, "noble", 0.15, 60.0, 1.1],
		"outer": [2, 2, "merit", 0.10, 65.0, 1.0],
	}
	var elders := {}
	for hall in C.HALLS:
		var s: Array = spec[hall]
		elders[hall] = {
			"name": Names.ELDERS[hall],
			"hall": hall,
			"realm": s[0],
			"stage": s[1],
			"progress": 0.0,
			"years_at_peak": 3 if s[1] == 3 else 0,
			"faction": s[2],
			"greed": s[3],
			"sat": s[4],
			"talent": s[5],
			"grudge": 0.0,
			"seclusion": 0,
		}
	return elders


static func power_of(realm: int, stage: int) -> float:
	return pow(C.POWER_BASE, realm) * (1.0 + C.STAGE_POWER * stage)


static func sect_power(state: Dictionary) -> float:
	var p := 0.0
	for d in state["disciples"]:
		p += power_of(d["realm"], d["stage"])
	for hall in state["elders"]:
		var e: Dictionary = state["elders"][hall]
		if e["seclusion"] == 0:
			p += power_of(e["realm"], e["stage"])
	p += power_of(state["master"]["realm"], state["master"]["stage"])
	return p


static func default_policy(state: Dictionary) -> Dictionary:
	var budgets := {}
	for hall in C.HALLS:
		budgets[hall] = roundf(state["last_report"].get("requests", {}).get(hall, C.HALL_NEED[hall]))
	var stipend := []
	for r in C.REALMS.size():
		stipend.append(roundf(C.RATION[r] * 0.75))
	return {
		"budgets": budgets,
		"stipend": stipend,
		"dues": 3.0,
		"reward": 6.0,
		"recruits": 15,
		"noble_quota": 0.3,
		"promotion": "merit",
		"sponsor": [6, 2, 1, 0],
		"audits": [],
		"borrow": 0.0,
		"repay": 0.0,
		"restock": 0.0,
		"claims": [],
		"explore": [],
		"explore_party": C.EXPEDITION_PARTY_DEFAULT,
		"explore_orders": C.EXPEDITION_ORDERS_DEFAULT,
	}
