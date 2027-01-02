extends RefCounted
## The Margrave's Tournament. Every few years the sect and its five rivals each send one
## champion into three rings, one for each of the lower realms. In a ring everyone fights
## everyone once. The bouts run by themselves: what the player decides is how much to spend on
## training and who may stand for the sect. Bouts injure but never kill.
##
## Rings bring prize money and renown. Renown fades a little every year and draws more
## talented recruits while it lasts. It lives in state["renown"].

const C := preload("res://sim/config.gd")
const Names := preload("res://sim/names.gd")
const Elders := preload("res://sim/elders.gd")
const Province := preload("res://sim/province.gd")


static func is_year(year: int) -> bool:
	return year % C.TOURNEY_EVERY == 0


## The year of the next tournament, this year included.
static func next_year(year: int) -> int:
	return ceili(float(year) / C.TOURNEY_EVERY) * C.TOURNEY_EVERY


## How well a disciple fights against others of the same realm.
static func form(d: Dictionary) -> float:
	return d["talent"] * (1.0 + C.STAGE_POWER * d["stage"])


## Who stands for the sect in a ring: the best fighter fit to fight or, under "noble", the best
## of the well-born if there is one. Empty if nobody of that realm is fit.
static func champion(state: Dictionary, realm: int, pick: String) -> Dictionary:
	var best := {}
	for d in state["disciples"]:
		if d["realm"] != realm or d["injured"] > 0:
			continue
		if best.is_empty():
			best = d
			continue
		var outranks: bool = pick == "noble" and d["house"] != "" and best["house"] == ""
		var outranked: bool = pick == "noble" and d["house"] == "" and best["house"] != ""
		if outranks or (not outranked and form(d) > form(best)):
			best = d
	return best


## What training is worth to every champion. The Martial Hall does the training, so stones go
## further under an elder who is pleased with you, and each one buys less than the last.
static func training(state: Dictionary, stones: float) -> float:
	var used: float = stones * Elders.compliance(state["elders"]["martial"])
	return 1.0 + C.TOURNEY_TRAIN_MAX * (1.0 - exp(-used / C.TOURNEY_TRAIN_STONES))


## Chance that strength `a` beats strength `b`.
static func bout_chance(a: float, b: float) -> float:
	var x := pow(a, C.TOURNEY_EDGE)
	return x / (x + pow(b, C.TOURNEY_EDGE))


static func _rival_ids(state: Dictionary) -> Array:
	var ids: Array = state["province"]["rivals"].keys()
	ids.sort()
	return ids


## The strength of the champion a rival happens to have this time.
static func _rival_form(rival: Dictionary, realm: int, rng: RandomNumberGenerator) -> float:
	var f: float = C.TOURNEY_RIVAL_FORM[realm] * rng.randf_range(1.0 - C.TOURNEY_RIVAL_SPREAD, 1.0 + C.TOURNEY_RIVAL_SPREAD)
	if rival["aim"] == "raid":
		f *= C.TOURNEY_DUELLIST   # the Brothers of the Bare Blade live for this
	return f * pow(float(rival.get("power", 1.0)), C.TOURNEY_RIVAL_GROWTH)


## Everyone fights everyone once. Most bouts won takes the ring; the stronger takes a tie.
## Returns the winner's index and the indices that number 0, our champion, beat.
static func _ring(forms: Array, rng: RandomNumberGenerator) -> Dictionary:
	var wins := []
	wins.resize(forms.size())
	wins.fill(0)
	var beat := []
	for i in forms.size():
		for j in range(i + 1, forms.size()):
			var won := i if rng.randf() < bout_chance(forms[i], forms[j]) else j
			wins[won] += 1
			if i == 0 and won == 0:
				beat.append(j)
	var first := 0
	for i in forms.size():
		if wins[i] > wins[first] or (wins[i] == wins[first] and forms[i] > forms[first]):
			first = i
	return {"winner": first, "beat": beat}


## The champions as things stand and their chance of taking each ring, for the screen. Plays
## the ring many times on a generator of its own, so looking never changes the campaign.
static func odds(state: Dictionary, pick: String, stones: float) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var out := []
	for realm in C.TOURNEY_PRIZE.size():
		var d := champion(state, realm, pick)
		if d.is_empty():
			out.append({"realm": realm, "name": "", "chance": 0.0})
			continue
		var ours := form(d) * training(state, stones)
		var took := 0
		for i in C.TOURNEY_ODDS_RUNS:
			var forms := [ours]
			for id in _rival_ids(state):
				forms.append(_rival_form(state["province"]["rivals"][id], realm, rng))
			took += 1 if _ring(forms, rng)["winner"] == 0 else 0
		out.append({"realm": realm, "name": d["name"], "chance": float(took) / C.TOURNEY_ODDS_RUNS})
	return out


## The sect's year at the tournament. Renown fades every year; in a quiet one nothing else
## happens. The caller books the prize as income and the training as an expense.
static func hold(state: Dictionary, pick: String, stones: float) -> Dictionary:
	var out := {"held": false, "rings": 0, "prize": 0.0, "spent": 0.0, "events": []}
	state["renown"] = state.get("renown", 0.0) * (1.0 - C.RENOWN_FADE)
	if not is_year(state["year"]):
		return out
	out["held"] = true
	out["spent"] = stones
	var rng: RandomNumberGenerator = state["rng"]
	var rivals: Dictionary = state["province"]["rivals"]
	var ids := _rival_ids(state)
	var mult := training(state, stones)
	for realm in C.TOURNEY_PRIZE.size():
		var ours := champion(state, realm, pick)
		# An empty place in the ring still fights, and loses to everyone.
		var forms := [form(ours) * mult if not ours.is_empty() else 0.0]
		var sects := [""]
		var fighters := [""]
		for id in ids:
			sects.append(short_name(rivals[id]))
			fighters.append(Names.disciple_name(rng, ""))
			forms.append(_rival_form(rivals[id], realm, rng))
		var ring := _ring(forms, rng)
		var w: int = ring["winner"]
		var line := "%s ring: " % C.REALMS[realm]
		if ours.is_empty():
			line += "nobody was fit to stand for us."
		else:
			line += _bouts(ours["name"], ring["beat"], sects)
			for i in ids.size() - ring["beat"].size():
				if ours["injured"] == 0 and rng.randf() < C.TOURNEY_INJURY:
					ours["injured"] = rng.randi_range(C.TOURNEY_INJURY_YEARS[0], C.TOURNEY_INJURY_YEARS[1])
					line = line.trim_suffix(".") + " and was carried home injured."
		if w == 0:
			out["rings"] += 1
			out["prize"] += C.TOURNEY_PRIZE[realm]
			state["renown"] += C.TOURNEY_RENOWN[realm]
			line += " The ring is ours, with %d stones." % C.TOURNEY_PRIZE[realm]
			for d in state["disciples"]:
				if d["realm"] == realm:
					d["sat"] = minf(100.0, d["sat"] + C.TOURNEY_PRIDE)
		else:
			line += " %s of %s took the ring." % [fighters[w], sects[w]]
			var r: Dictionary = rivals[ids[w - 1]]
			r["prestige"] = float(r.get("prestige", 0.0)) + C.TOURNEY_RENOWN[realm]
		out["events"].append(line)
	_judge(state, pick, out["rings"])
	return out


## The elders' view: the Martial Hall wants glory, and the two factions care who was sent.
static func _judge(state: Dictionary, pick: String, rings: int) -> void:
	for hall in C.HALLS:
		var e: Dictionary = state["elders"][hall]
		var by := 0.0
		if hall == "martial":
			by += C.TOURNEY_GLORY * rings if rings > 0 else -C.TOURNEY_SHAME
		if e["faction"] == "noble":
			by += C.TOURNEY_FAVOUR if pick == "noble" else 0.0
		elif e["faction"] == "merit":
			by -= C.TOURNEY_FAVOUR if pick == "noble" else 0.0
		e["sat"] = clampf(e["sat"] + by, 0.0, 100.0)


## Talent that the sect's renown adds to this year's recruits.
static func recruit_bonus(state: Dictionary) -> float:
	return minf(C.RENOWN_TALENT_MAX, state.get("renown", 0.0) * C.RENOWN_TALENT)


## A rival's place name, as the map has it.
static func short_name(rival: Dictionary) -> String:
	for sect in Province.RIVAL_SECTS:
		if sect["full"] == rival["name"]:
			return sect["short"]
	return rival["name"]


static func _bouts(name: String, beat: Array, sects: Array) -> String:
	var won := []
	var lost := []
	for i in range(1, sects.size()):
		(won if i in beat else lost).append(sects[i])
	if lost.is_empty():
		return "%s beat everyone." % name
	if won.is_empty():
		return "%s lost every bout." % name
	return "%s beat %s and lost to %s." % [name, _list(won), _list(lost)]


static func _list(names: Array) -> String:
	if names.size() < 2:
		return "".join(names)
	return ", ".join(names.slice(0, -1)) + " and " + names[-1]
