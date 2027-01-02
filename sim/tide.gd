extends RefCounted
## Beast tides. Every few years the beasts of the deep wilds come down on many holdings at
## once. A tide is foretold at the end of the year before, with its fronts and the strength of
## each, so the player has one year to place the elders. An elder holds one front, and one
## nobody places stays at the Abbey, which is always a front. A sect with many holdings has
## more fronts than elders and must choose what to lose.
##
## The tide lives in state["province"]: "tide" holds the fronts foretold for the coming year as
## {site id: strength}, or nothing, and "last_tide" the year of the last one.

const C := preload("res://sim/config.gd")
const NewGame := preload("res://sim/new_game.gd")
const Elders := preload("res://sim/elders.gd")


## The fronts foretold for this year, as {site id: strength}. Empty in a quiet year.
static func fronts(state: Dictionary) -> Dictionary:
	return state["province"].get("tide", {})


## Called when a year closes: may foretell a tide for the next one. Returns the front ids.
static func foretell(state: Dictionary) -> Array:
	var prov: Dictionary = state["province"]
	var coming: int = state["year"] + 1
	if coming < C.TIDE_FIRST_YEAR or coming - int(prov.get("last_tide", 0)) < C.TIDE_MIN_GAP:
		return []
	var rng: RandomNumberGenerator = state["rng"]
	if rng.randf() >= C.TIDE_CHANCE:
		return []
	var holdings := []
	for sid in prov["sites"]:
		if sid != "seat" and prov["sites"][sid]["owner"] == "sect" and int(prov["sites"][sid]["developed"]) > 0:
			holdings.append(sid)
	holdings.sort()
	var chosen := ["seat"]
	for i in mini(ceili(holdings.size() * C.TIDE_SHARE), C.TIDE_MAX_HOLDINGS):
		chosen.append(holdings.pop_at(rng.randi_range(0, holdings.size() - 1)))
	var tide := {}
	for sid in chosen:
		tide[sid] = _strength(prov["sites"][sid], coming, rng)
	prov["tide"] = tide
	return chosen


static func _strength(site: Dictionary, year: int, rng: RandomNumberGenerator) -> float:
	var base: float = C.TIDE_STRENGTH[clampi(int(site["tier"]), 1, C.TIDE_STRENGTH.size() - 1)]
	return roundf(base * (1.0 + C.TIDE_GROWTH * (year - 1)) * rng.randf_range(1.0 - C.TIDE_SPREAD, 1.0 + C.TIDE_SPREAD))


## What an elder is worth on a front: power, less whatever they hold back from a Sect Master
## they dislike. An elder in seclusion doesn't come out for beasts.
static func elder_power(state: Dictionary, hall: String) -> float:
	var e: Dictionary = state["elders"][hall]
	if e["seclusion"] > 0:
		return 0.0
	return NewGame.power_of(e["realm"], e["stage"]) * Elders.compliance(e)


## Where each elder stands, {hall: site id}, given the player's orders. Anyone without a valid
## order stays at the Abbey; elders in seclusion stand nowhere.
static func placements(state: Dictionary, orders: Dictionary) -> Dictionary:
	var tide := fronts(state)
	var out := {}
	for hall in C.HALLS:
		if state["elders"][hall]["seclusion"] > 0:
			continue
		var sid = orders.get(hall, "seat")
		out[hall] = sid if tide.has(sid) else "seat"
	return out


## Power standing on each front, {site id: power}. The formation arrays help to hold the Abbey,
## but hold nothing by themselves.
static func defence(state: Dictionary, orders: Dictionary, arrays: float) -> Dictionary:
	var out := {}
	for sid in fronts(state):
		out[sid] = 0.0
	var placed := placements(state, orders)
	for hall in placed:
		out[placed[hall]] += elder_power(state, hall)
	if out.get("seat", 0.0) > 0.0:
		out["seat"] += arrays * C.TIDE_ARRAY_POWER
	return out


## Chance that a front holds. Equal powers give one in two, and it climbs steeply from there.
static func hold_chance(power: float, strength: float) -> float:
	if power <= 0.0:
		return 0.0
	return power * power / (power * power + strength * strength)


## The tide breaks. A front that holds pleases the elders who held it. One that falls drops a
## level and half its integrity, and a holding with no level left goes back to the wild. The
## Abbey never falls, but loses its walls and part of its arrays. Elders who were beaten blame
## the Sect Master, and some of the disciples who stood with them come home wounded.
static func strike(state: Dictionary, orders: Dictionary, arrays: float) -> Dictionary:
	var out := {"events": [], "fronts": 0, "held": 0, "fell": [], "lost": [], "wounded": 0}
	var tide := fronts(state)
	if tide.is_empty():
		return out
	var prov: Dictionary = state["province"]
	var rng: RandomNumberGenerator = state["rng"]
	var power := defence(state, orders, arrays)
	var placed := placements(state, orders)
	var order := tide.keys()
	order.sort()
	for sid in order:
		var site: Dictionary = prov["sites"][sid]
		var standing := placed.keys().filter(func(h): return placed[h] == sid)
		var names := _names(standing.map(func(h): return state["elders"][h]["name"]))
		out["fronts"] += 1
		if standing.size() > 0 and rng.randf() < hold_chance(power[sid], tide[sid]):
			out["held"] += 1
			for h in standing:
				_please(state["elders"][h], C.TIDE_GLORY)
			out["events"].append("%s held %s against the beasts." % [names, site["name"]])
			continue
		out["fell"].append(sid)
		var line := "The beasts broke %s at %s." % [names, site["name"]] if standing.size() > 0 else "Nobody stood at %s when the beasts came." % site["name"]
		if sid == "seat":
			site["integrity"] = minf(site["integrity"], C.TIDE_SEAT_INTEGRITY)
			state["formation"] *= 1.0 - C.TIDE_ARRAY_LOSS
			line += " The Abbey stands, but its walls and arrays are in ruins."
		else:
			site["developed"] = int(site["developed"]) - 1
			site["integrity"] = C.TIDE_INTEGRITY
			if site["developed"] <= 0:
				site["developed"] = 0
				site["owner"] = ""
				site["kind"] = "wild"
				site["integrity"] = 1.0
				out["lost"].append(sid)
				line += " It has gone back to the wild."
			else:
				line += " It falls back to level %d." % site["developed"]
		for h in standing:
			_please(state["elders"][h], -C.TIDE_BLAME)
		if standing.size() > 0:
			var hurt := _wound(state, rng)
			out["wounded"] += hurt
			if hurt > 0:
				line += " %d disciples came home wounded." % hurt
		out["events"].append(line)
	prov["tide"] = {}
	prov["last_tide"] = state["year"]
	return out


static func _please(e: Dictionary, by: float) -> void:
	e["sat"] = clampf(e["sat"] + by, 0.0, 100.0)


## Wounds a few disciples, drawn by lot from everyone fit to stand.
static func _wound(state: Dictionary, rng: RandomNumberGenerator) -> int:
	var fit: Array = state["disciples"].filter(func(d): return d["injured"] == 0)
	var n := mini(C.TIDE_WOUNDED, fit.size())
	for i in n:
		fit.pop_at(rng.randi_range(0, fit.size() - 1))["injured"] = rng.randi_range(C.TIDE_WOUND_YEARS[0], C.TIDE_WOUND_YEARS[1])
	return n


static func _names(names: Array) -> String:
	if names.size() < 2:
		return "".join(names)
	return ", ".join(names.slice(0, -1)) + " and " + names[-1]
