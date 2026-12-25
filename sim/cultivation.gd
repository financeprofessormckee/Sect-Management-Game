extends RefCounted
## Cultivation: yearly progress, breakthroughs (sponsored or self-funded), ageing and death.
## Returns a result Dictionary; it mutates the disciples it is given.

const C := preload("res://sim/config.gd")
const NewGame := preload("res://sim/new_game.gd")


static func progress_year(state: Dictionary, policy: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var out := {"stage_ups": 0, "stones_absorbed": 0.0}
	for d in state["disciples"]:
		var r: int = d["realm"]
		var ration_ratio := minf(float(policy["stipend"][r]) / C.RATION[r], C.RATION_CAP)
		out["stones_absorbed"] += float(policy["stipend"][r])
		var mult := 1.0 + C.RATION_WEIGHT * ration_ratio
		if d["pill"]:
			mult += C.PILL_BOOST
		if d["injured"] > 0:
			mult *= 0.3
			d["injured"] -= 1
		d["progress"] += d["talent"] * mult
		if d["stage"] < 3:
			if d["progress"] >= C.STAGE_REQ[r]:
				d["progress"] -= C.STAGE_REQ[r]
				d["stage"] += 1
				out["stage_ups"] += 1
		else:
			d["years_at_peak"] += 1
			d["progress"] = minf(d["progress"], C.STAGE_REQ[r])
		if d["cooldown"] > 0:
			d["cooldown"] -= 1
		d["pill"] = false
	return out


static func eligible(d: Dictionary) -> bool:
	var r: int = d["realm"]
	return d["stage"] == 3 and r < 4 and C.BREAK_CHANCE[r] > 0.0 \
		and d["years_at_peak"] >= C.MIN_PEAK_YEARS[r] and d["cooldown"] == 0 and d["injured"] == 0


## Sponsored attempts first (picked by the promotion rule), then self-funded ones.
static func breakthroughs(state: Dictionary, policy: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var out := {"attempts": 0, "successes": [0, 0, 0, 0], "deaths": 0, "injuries": 0, "sponsor_cost": 0.0, "sponsored": 0, "notable": []}
	var pools := [[], [], [], []]
	for d in state["disciples"]:
		if eligible(d):
			pools[d["realm"]].append(d)
	for r in 4:
		var pool: Array = pools[r]
		if policy["promotion"] == "favor":
			pool.sort_custom(_favor_first)
		else:
			pool.sort_custom(func(a, b): return a["talent"] > b["talent"])
		var slots: int = int(policy["sponsor"][r]) if r < policy["sponsor"].size() else 0
		for d in pool:
			var sponsored := slots > 0
			var chance: float = C.BREAK_CHANCE[r] + (d["talent"] - 1.0) * 0.2
			if sponsored:
				slots -= 1
				chance += C.SPONSOR_BONUS
				out["sponsor_cost"] += C.SPONSOR_COST[r]
				out["sponsored"] += 1
				d["sat"] = minf(100.0, d["sat"] + 5.0)
			else:
				var price: float = C.PILL_VALUE[r] * C.OFFICIAL_RATE * 3.0
				if d["cp"] < price or rng.randf() > 0.5:
					continue
				d["cp"] -= price
				state["cp_outstanding"] -= price
				chance *= C.SELF_FUNDED_FACTOR
			out["attempts"] += 1
			_attempt(d, clampf(chance, 0.02, 0.95), rng, out)
	return out


## Favour rule: noble scions first, then by talent.
static func _favor_first(a: Dictionary, b: Dictionary) -> bool:
	var an: bool = a["house"] != ""
	var bn: bool = b["house"] != ""
	if an != bn:
		return an
	return a["talent"] > b["talent"]


static func _attempt(d: Dictionary, chance: float, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var r: int = d["realm"]
	if rng.randf() < chance:
		d["realm"] += 1
		d["stage"] = 0
		d["progress"] = 0.0
		d["years_at_peak"] = 0
		out["successes"][r] += 1
		if d["realm"] >= 2:
			out["notable"].append("%s broke through to %s." % [d["name"], C.REALMS[d["realm"]]])
		return
	d["cooldown"] = C.RETRY_COOLDOWN
	var roll := rng.randf()
	if roll < C.FAIL_DEATH[r]:
		d["dead"] = "breakthrough"
		out["deaths"] += 1
		if r >= 1:
			out["notable"].append("%s died attempting %s." % [d["name"], C.REALMS[r + 1]])
	elif roll < C.FAIL_DEATH[r] + C.FAIL_INJURY[r]:
		d["injured"] = rng.randi_range(2, 6)
		out["injuries"] += 1
		d["sat"] = maxf(0.0, d["sat"] - 5.0)
	else:
		d["stage"] = 2
		d["progress"] = C.STAGE_REQ[r] * 0.5
		d["years_at_peak"] = 0


## Ageing, old-age deaths and mission deaths. Removes the dead and returns counts.
static func age_and_bury(state: Dictionary, mission_death_mult: float, rng: RandomNumberGenerator) -> Dictionary:
	var out := {"old_age": 0, "missions": 0, "breakthrough": 0, "by_realm": [0, 0, 0, 0, 0]}
	var living := []
	for d in state["disciples"]:
		d["age"] += 1
		var r: int = d["realm"]
		if not d.has("dead"):
			if d["age"] > C.LIFESPAN[r] * d["lifespan_roll"]:
				d["dead"] = "old_age"
			elif rng.randf() < C.MISSION_DEATH[r] * mission_death_mult:
				d["dead"] = "missions"
		if d.has("dead"):
			out[d["dead"]] += 1
			out["by_realm"][r] += 1
			state["cp_outstanding"] -= d["cp"]
		else:
			living.append(d)
	state["disciples"] = living
	return out


static func recruit(state: Dictionary, count: int, noble_quota: float, talent_bonus: float, rng: RandomNumberGenerator) -> int:
	for i in count:
		var d := NewGame.make_disciple(state, rng.randi_range(12, 16), 0, rng, noble_quota, talent_bonus)
		state["disciples"].append(d)
	return count


static func realm_counts(state: Dictionary) -> Array:
	var counts := [0, 0, 0, 0, 0]
	for d in state["disciples"]:
		counts[d["realm"]] += 1
	return counts
