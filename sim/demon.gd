extends RefCounted
## Demonic cultivators. A disciple stuck at the peak of a realm and neglected for years may
## turn: they consume people, grow fast for a few years and then stop. Nobody is told. The
## clues are the missing, a sudden rise, and who was seen near the missing each year.

const C := preload("res://sim/config.gd")


## Left waiting at the peak well past the years a breakthrough needs, and poorly paid or unhappy.
static func is_neglected(d: Dictionary, policy: Dictionary) -> bool:
	var r: int = d["realm"]
	return d["stage"] == 3 and d["years_at_peak"] > C.MIN_PEAK_YEARS[r] + C.DEMON_WAIT \
		and (float(policy["stipend"][r]) < C.RATION[r] * C.DEMON_THIN_PAY or d["sat"] < C.DEMON_UNHAPPY)


## Disciples neglected for so long that any of them might turn.
static func at_risk(state: Dictionary) -> int:
	return state["disciples"].filter(func(d): return d.get("neglect", 0) >= C.DEMON_NEGLECT_YEARS).size()


## Everyone still in the sect who was seen near the missing: [{"d", "years"}], most often first.
## A disciple questioned and found innocent is cleared of everything before that year.
static func suspects(state: Dictionary) -> Array:
	var years := {}
	for s in state.get("sightings", []):
		for id in s["ids"]:
			if not years.has(id):
				years[id] = []
			years[id].append(s["year"])
	var out := []
	for d in state["disciples"]:
		var since: Array = years.get(d["id"], []).filter(func(y): return y >= d.get("cleared", 0))
		if since.size() > 0:
			out.append({"d": d, "years": since})
	out.sort_custom(func(a, b):
		if a["years"].size() != b["years"].size():
			return a["years"].size() > b["years"].size()
		if a["years"][-1] != b["years"][-1]:
			return a["years"][-1] > b["years"][-1]
		return a["d"]["id"] < b["d"]["id"])
	return out


## Questions up to DEMON_ASK_MAX disciples. It always finds the truth. An
## innocent resents it, and the whole sect grows a little afraid of the questions.
static func question(state: Dictionary, ids: Array) -> Dictionary:
	var rng: RandomNumberGenerator = state["rng"]
	var out := {"asked": 0, "spent": 0.0, "found": 0, "events": []}
	var asked := []
	for id in ids:
		if asked.size() < C.DEMON_ASK_MAX and id not in asked and state["disciples"].any(func(d): return d["id"] == id):
			asked.append(id)
	for id in asked:
		var d: Dictionary = state["disciples"].filter(func(x): return x["id"] == id)[0]
		out["asked"] += 1
		out["spent"] += C.DEMON_ASK_COST
		if not d.has("demon"):
			d["cleared"] = state["year"]
			for o in state["disciples"]:
				o["sat"] = maxf(0.0, o["sat"] - (C.DEMON_ASK_INSULT if o["id"] == id else C.DEMON_ASK_DREAD))
			out["events"].append("%s was questioned about the missing and is innocent." % d["name"])
			continue
		out["found"] += 1
		_remove(state, d)
		var hurt := 0
		for i in mini(1 + int(d["realm"]), state["disciples"].size()):
			var guard: Dictionary = _pick(state["disciples"], rng)
			guard["injured"] = maxi(guard["injured"], 2)
			hurt += 1
		for o in state["disciples"]:
			o["sat"] = minf(100.0, o["sat"] + C.DEMON_RELIEF)
		out["events"].append("%s was a demonic cultivator, and is dead. %d disciples were hurt in the fight." % [d["name"], hurt])
	return out


## The year's hidden work: the demons feed and grow, are seen or not, and the neglected may turn.
static func year(state: Dictionary, policy: Dictionary) -> Dictionary:
	var rng: RandomNumberGenerator = state["rng"]
	var out := {"villagers": 0, "disciples": 0, "fled": 0, "events": []}
	for d in state["disciples"].filter(func(x): return x.has("demon")):
		d["demon"] += 1
		if d["demon"] > C.DEMON_YEARS:
			_break_out(state, d, out, rng)
			continue
		out["villagers"] += rng.randi_range(1, 3)
		if d["demon"] >= C.DEMON_BOLD:
			var prey: Array = state["disciples"].filter(func(x): return not x.has("demon") and x["realm"] <= d["realm"])
			if prey.size() > 0:
				var lost: Dictionary = _pick(prey, rng)
				_remove(state, lost)
				out["disciples"] += 1
				out["events"].append("%s is missing." % lost["name"])
		if d["demon"] % C.DEMON_RISE == 0 and d["realm"] < C.DEMON_PLATEAU:
			d["realm"] += 1
			d["stage"] = 1
			d["progress"] = 0.0
			d["years_at_peak"] = 0
			out["events"].append("%s broke through to %s, with no help from anyone." % [d["name"], C.REALMS[d["realm"]]])
		_sight(state, d, rng)
	if out["disciples"] > 0:
		for o in state["disciples"]:
			o["sat"] = maxf(0.0, o["sat"] - C.DEMON_FEAR * out["disciples"])
	var hidden: int = state["disciples"].filter(func(x): return x.has("demon")).size()
	for d in state["disciples"]:
		if d.has("demon"):
			continue
		d["neglect"] = d.get("neglect", 0) + 1 if is_neglected(d, policy) else maxi(0, d.get("neglect", 0) - 1)
		if d["neglect"] >= C.DEMON_NEGLECT_YEARS and hidden < C.DEMON_MAX and rng.randf() < C.DEMON_TURN:
			d["demon"] = 0
			d["neglect"] = 0
			d["cooldown"] = C.DEMON_YEARS + 1  # no ordinary breakthroughs: this growth stops
			d["injured"] = 0
			hidden += 1
	return out


## Who was near when people went missing: some bystanders, and usually the culprit.
static func _sight(state: Dictionary, demon: Dictionary, rng: RandomNumberGenerator) -> void:
	var ids := []
	if rng.randf() < C.DEMON_SEEN:
		ids.append(demon["id"])
	while ids.size() < mini(C.DEMON_WITNESSED, state["disciples"].size()):
		var id: int = _pick(state["disciples"], rng)["id"]
		if id not in ids and id != demon["id"]:
			ids.append(id)
		elif state["disciples"].size() <= C.DEMON_WITNESSED:
			break
	ids.sort()
	if not state.has("sightings"):
		state["sightings"] = []
	state["sightings"].append({"year": state["year"], "ids": ids})
	state["sightings"] = state["sightings"].filter(func(s): return s["year"] > state["year"] - C.DEMON_YEARS)


## Left alone for long enough, a demon kills a few more in the open and is gone.
static func _break_out(state: Dictionary, d: Dictionary, out: Dictionary, rng: RandomNumberGenerator) -> void:
	_remove(state, d)
	var killed := 0
	for i in C.DEMON_BREAKOUT:
		var prey: Array = state["disciples"].filter(func(x): return not x.has("demon"))
		if prey.size() > 0:
			_remove(state, _pick(prey, rng))
			killed += 1
	out["disciples"] += killed
	out["fled"] += 1
	out["events"].append("%s was a demonic cultivator. They killed %d disciples in one night and fled the province." % [d["name"], killed])


static func _pick(list: Array, rng: RandomNumberGenerator) -> Dictionary:
	return list[rng.randi_range(0, list.size() - 1)]


static func _remove(state: Dictionary, d: Dictionary) -> void:
	state["cp_outstanding"] -= d["cp"]
	state["disciples"] = state["disciples"].filter(func(x): return x["id"] != d["id"])
