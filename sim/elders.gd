extends RefCounted
## The Elder Council: budget requests (with padding), soft resistance through compliance,
## skimming, satisfaction with memory, the elders' own seclusion, and the no-confidence vote.

const C := preload("res://sim/config.gd")
const NewGame := preload("res://sim/new_game.gd")


static func size_factor(state: Dictionary) -> float:
	return sqrt(maxf(0.25, NewGame.sect_power(state) / maxf(1.0, state["start_power"])))


static func padding(e: Dictionary) -> float:
	return e["greed"] * (1.2 - e["sat"] / 100.0)


static func true_need(state: Dictionary, hall: String) -> float:
	return C.HALL_NEED[hall] * size_factor(state)


static func requests(state: Dictionary) -> Dictionary:
	var req := {}
	for hall in C.HALLS:
		req[hall] = roundf(true_need(state, hall) * (1.0 + padding(state["elders"][hall])))
	return req


static func compliance(e: Dictionary) -> float:
	var c: float = C.COMPLIANCE_FLOOR + (1.0 - C.COMPLIANCE_FLOOR) * e["sat"] / 100.0
	if e["seclusion"] > 0:
		c *= C.DEPUTY_FACTOR
	return c


static func skim_share(e: Dictionary, audited: bool) -> float:
	if audited:
		return 0.0
	return e["greed"] * 0.25 * (1.0 - e["sat"] / 100.0)


## Year-end satisfaction. ctx carries what the elders react to.
static func update_satisfaction(state: Dictionary, policy: Dictionary, req: Dictionary, ctx: Dictionary) -> Dictionary:
	var notes := {}
	for hall in C.HALLS:
		var e: Dictionary = state["elders"][hall]
		var parts := []
		var ratio: float = float(policy["budgets"][hall]) / maxf(1.0, req[hall])
		var delta := clampf(25.0 * (ratio - 0.9), -20.0, 8.0)
		if ratio < 0.8:
			parts.append("budget cut to %d%% of request" % int(ratio * 100))
		var agenda := _agenda(hall, policy, ctx, parts)
		var faction := 0.0
		if e["faction"] == "merit":
			faction = 4.0 if policy["promotion"] == "merit" else -4.0
		elif e["faction"] == "noble":
			faction = 4.0 if policy["promotion"] == "favor" else -2.0
			faction += 2.0 if policy["noble_quota"] >= 0.3 else -3.0
		var audit := -C.AUDIT_SAT_COST if hall in policy["audits"] else 0.0
		if audit < 0.0:
			parts.append("resents the audit")
		var slight := -(delta + audit)  # what an elder holds against you: cuts and audits
		delta += agenda + faction + audit
		if delta > 0.0:
			delta *= 1.0 - minf(0.6, e["grudge"] / 50.0)
		if slight > 6.0:
			e["grudge"] += slight / 2.0
		e["grudge"] *= 1.0 - C.GRUDGE_DECAY
		# This year's reaction sets where satisfaction is heading; grudges pull it down for years.
		var target: float = C.SAT_BASE + C.SAT_REACTION * delta - C.GRUDGE_WEIGHT * e["grudge"]
		e["sat"] = clampf(e["sat"] + (target - e["sat"]) * C.SAT_SPEED, 0.0, 100.0)
		notes[hall] = parts
	return notes


static func _agenda(hall: String, policy: Dictionary, ctx: Dictionary, parts: Array) -> float:
	match hall:
		"martial":
			var s: int = policy["sponsor"][1] + policy["sponsor"][2]
			if s >= 3:
				return 2.0
			parts.append("wants more fighters sponsored through breakthroughs")
			return -2.0
		"alchemy":
			if ctx["herb_factor"] < 1.0:
				parts.append("short of rare herbs")
				return -3.0
			return 2.0 if ctx["herb_factor"] >= 1.1 else 0.0
		"garden":
			return 0.0  # the noble house's wishes are in the faction term
		"forging":
			if ctx["formation_change"] < 0.0:
				parts.append("formation arrays are decaying")
				return -3.0
			return 2.0
		"outer":
			var v := 2.0 if policy["audits"].size() > 0 else 0.0
			if ctx["emergency_loans"] > 0:
				parts.append("the treasury ran dry")
				v -= 4.0
			if ctx["black_market_ratio"] > 1.5:
				parts.append("points are losing value")
				v -= 2.0
			return v
	return 0.0


## The elders' own cultivation. Peak elders go into seclusion, leaving a deputy.
static func cultivate(state: Dictionary, rng: RandomNumberGenerator) -> Array:
	var events := []
	for hall in C.HALLS:
		var e: Dictionary = state["elders"][hall]
		var r: int = e["realm"]
		if e["seclusion"] > 0:
			e["seclusion"] -= 1
			if e["seclusion"] == 0:
				if rng.randf() < C.BREAK_CHANCE[r] + 0.15:
					e["realm"] += 1
					e["stage"] = 0
					e["years_at_peak"] = 0
					e["sat"] = minf(100.0, e["sat"] + 10.0)
					events.append("%s left seclusion at %s." % [e["name"], C.REALMS[e["realm"]]])
				else:
					e["years_at_peak"] = 0
					e["sat"] = maxf(0.0, e["sat"] - 5.0)
					events.append("%s left seclusion without breaking through." % e["name"])
			continue
		if e["stage"] < 3:
			e["progress"] += e["talent"] * 1.6
			if e["progress"] >= C.STAGE_REQ[r]:
				e["progress"] -= C.STAGE_REQ[r]
				e["stage"] += 1
		else:
			e["years_at_peak"] += 1
			if r < 4 and e["years_at_peak"] >= C.MIN_PEAK_YEARS[r] and rng.randf() < 0.3:
				e["seclusion"] = rng.randi_range(3, 6)
				events.append("%s entered seclusion for a breakthrough; a deputy runs the %s." % [e["name"], C.HALL_NAMES[hall]])
	return events


## Returns "" or the reason the council deposed the Sect Master.
static func no_confidence(state: Dictionary) -> String:
	var angry := 0
	var against := 0
	for hall in C.HALLS:
		var s: float = state["elders"][hall]["sat"]
		if s < C.NO_CONFIDENCE_SAT:
			angry += 1
		if s < 40.0:
			against += 1
	if angry >= 3 and against >= 3:
		return "The Elder Council passed a vote of no confidence (%d of 5 against)." % against
	return ""
