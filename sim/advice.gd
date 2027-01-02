extends RefCounted
## The elders' advice: a tutorial in the voices of the five elders. Over the first three years
## each explains one part of the game and argues for their own hall, and a few speak up later
## when something goes wrong for the first time. Advice never changes the campaign: it reads
## the state, draws no chance, and keeps only which pieces have been heard.

const C := preload("res://sim/config.gd")
const Econ := preload("res://sim/economy.gd")
const Province := preload("res://sim/province.gd")

## In speaking order: who speaks, and the tab it is about. Those with a year are heard from
## that year on. The others wait for their occasion in _occasion().
const LESSONS := [
	{"id": "welcome", "hall": "outer", "tab": "Budget", "year": 1},
	{"id": "sponsor", "hall": "martial", "tab": "Budget", "year": 1},
	{"id": "begin", "hall": "outer", "tab": "Yearly report", "year": 1},
	{"id": "debt", "hall": "outer", "tab": "Budget"},
	{"id": "unhappy", "hall": "outer", "tab": "Budget"},
	{"id": "raid", "hall": "martial", "tab": "Province"},
	{"id": "prices", "hall": "alchemy", "tab": "Budget"},
	{"id": "points", "hall": "alchemy", "tab": "Budget", "year": 2},
	{"id": "land", "hall": "garden", "tab": "Province", "year": 2},
	{"id": "arrays", "hall": "forging", "tab": "Budget", "year": 3},
	{"id": "audits", "hall": "outer", "tab": "Budget", "year": 3},
]


## The next piece of advice: {"id", "speaker", "hall", "tab", "text"}, or {} when nobody has any.
static func next(state: Dictionary) -> Dictionary:
	var heard := _heard(state)
	if state.get("advice_off", false) or state["game_over"] != "":
		return {}
	for l in LESSONS:
		if l["id"] in heard:
			continue
		if state["year"] >= l["year"] if l.has("year") else _occasion(state, l["id"]):
			return {"id": l["id"], "speaker": state["elders"][l["hall"]]["name"], "hall": C.HALL_NAMES[l["hall"]], "tab": l["tab"], "text": _text(state, l["id"])}
	return {}


static func hear(state: Dictionary, id: String) -> void:
	var heard := _heard(state)
	if id not in heard:
		heard.append(id)
	state["advice_heard"] = heard


static func stop(state: Dictionary) -> void:
	state["advice_off"] = true


static func start_over(state: Dictionary) -> void:
	state["advice_off"] = false
	state["advice_heard"] = []


## A game begun before there was advice is not taught its first years again.
static func _heard(state: Dictionary) -> Array:
	if state.has("advice_heard"):
		return state["advice_heard"]
	if state["year"] <= 3:
		return []
	return LESSONS.filter(func(l): return l.has("year")).map(func(l): return l["id"])


static func _occasion(state: Dictionary, id: String) -> bool:
	match id:
		"debt":
			return Econ.debt(state) > 0.0
		"unhappy":
			return _unhappiest(state) != ""
		"raid":
			return _damaged(state) != ""
		"prices":
			return state["black_market_rate"] > C.OFFICIAL_RATE * 1.3
	return false


static func _text(state: Dictionary, id: String) -> String:
	match id:
		"welcome":
			return "Sect Master, you govern by setting terms, and the rest of us carry them out. Each hall has asked for its year's stones. Grant less than we asked and we work slower and remember it. We all ask for a little more than we need. I will not say who asks for the most."
		"sponsor":
			return "A disciple at the peak of a realm must break through or wait. Left to themselves, most fail, and some die. When you sponsor one, their chance rises by %d in a hundred. Sponsor at least three a year into Lapis Formation and Homunculus, and you will hear no complaint from the Martial Hall." % roundi(C.SPONSOR_BONUS * 100)
		"begin":
			return "What we asked for will do for a first year, so you may leave the rest alone. When you are content, choose End the year. I will report here on what came of it."
		"debt":
			return "We are in debt. If the treasury runs dry during the year, the Guild-Abbey covers it at %d%%. Borrow before that happens and it is %d%%. Either way, the interest comes due every year until you repay, and I am the one who has to talk to them." % [roundi(C.EMERGENCY_RATE * 100), roundi(C.LOAN_RATE * 100)]
		"unhappy":
			var hall := _unhappiest(state)
			var who := "I am" if hall == "outer" else "%s is" % state["elders"][hall]["name"]
			return "%s losing patience with you. An unhappy elder's hall does less with every stone. Grant what the hall asks, or a little more, and they come round slowly. If three of us fall below %d, the council will vote you out." % [who, int(C.NO_CONFIDENCE_SAT)]
		"raid":
			var sid := _damaged(state)
			var site: Dictionary = state["province"]["sites"][sid]
			var risk := "Nobody can take the abbey itself, but it pays less until it is mended." if sid == "seat" else "A damaged holding pays less, and one left in ruins can be taken from us."
			return "%s was raided and stands at %d%%. %s Deepen it on the Province tab, for %d stones, and it is whole again. A stronger sect takes lighter blows, which is another reason to fund my hall." % [_capital(site["name"]), int(site["integrity"] * 100), risk, roundi(Province.dev_cost(site))]
		"prices":
			return "Disciples now trade points at %d to the stone, and we promise them %d. They hold more points than the Pavilion has goods. Restock it, raise the dues or cut the reward. Or fund the Alchemy Hall, since most of my pills go on those shelves." % [roundi(state["black_market_rate"]), roundi(C.OFFICIAL_RATE)]
		"points":
			return "You pay disciples in contribution points, and they spend them on my pills at the Treasure Pavilion, at %d points to the stone. Pills speed their cultivation. Hand out more points than the Pavilion can honour and the points lose value, and then the disciples lose heart. So fund my hall before you raise the reward." % roundi(C.OFFICIAL_RATE)
		"land":
			var t := "Land is what lasts. A holding pays rent, herbs and ore every year, and brings more mission work than we can find at home."
			var site := _cheapest_wild(state)
			if not site.is_empty():
				t += " %s would cost %d stones, on the Province tab." % [_capital(site["name"]), roundi(Province.dev_cost(site))]
			return t + " And since House Aster will ask me: we do notice how many of your recruits are noble. Three in ten would be proper."
		"arrays":
			return "Nobody thanks the man who keeps the arrays. They lose %d parts in a hundred every year, and the spirit vein gives less as they fade. Ours stand at %d. Fund Forging and Formations steadily and you will never notice me, which is the point." % [roundi(C.FORMATION_DECAY * 100), roundi(state["formation"])]
		"audits":
			return "One more thing and I will leave you to it. You may audit a hall. That year nobody there can skim, but its elder will resent you for it. I think well of a Sect Master who audits somebody every year. The ledger under my report shows how satisfied each of us is."
	return ""


## The hall whose elder is closest to voting against you, or "".
static func _unhappiest(state: Dictionary) -> String:
	var worst := ""
	for hall in C.HALLS:
		var sat: float = state["elders"][hall]["sat"]
		if sat < 35.0 and (worst == "" or sat < state["elders"][worst]["sat"]):
			worst = hall
	return worst


## The worst damaged holding that could be deepened this year, or "".
static func _damaged(state: Dictionary) -> String:
	if not state.has("province"):
		return ""
	var sites: Dictionary = state["province"]["sites"]
	var worst := ""
	for sid in Province.developable(state):
		if sites[sid]["owner"] == "sect" and sites[sid].get("integrity", 1.0) < 0.95:
			if worst == "" or sites[sid]["integrity"] < sites[worst]["integrity"]:
				worst = sid
	return worst


## A place name at the start of a sentence: "The Amber Vein", not "the Amber Vein".
static func _capital(name: String) -> String:
	return name.left(1).to_upper() + name.substr(1)


static func _cheapest_wild(state: Dictionary) -> Dictionary:
	var best := {}
	if state.has("province"):
		for sid in Province.developable(state):
			var site: Dictionary = state["province"]["sites"][sid]
			if site["owner"] == "" and (best.is_empty() or Province.dev_cost(site) < Province.dev_cost(best)):
				best = site
	return best
