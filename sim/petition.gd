extends RefCounted
## The ending: the petition for imperial immediacy, which would answer to nobody but the
## Emperor. The council votes on sending it. Then the court watches the sect for three years,
## and every demand must still be met at the close of each one. No chance is involved.

const C := preload("res://sim/config.gd")
const Econ := preload("res://sim/economy.gd")
const NewGame := preload("res://sim/new_game.gd")


## What the Emperor asks, as it stands now: [{"id", "text", "met"}].
static func demands(state: Dictionary) -> Array:
	var land := holdings(state)
	var power: float = NewGame.sect_power(state) / maxf(1.0, state["start_power"])
	var debt := Econ.debt(state)
	return [
		{"id": "land", "met": land >= C.PETITION_HOLDINGS,
			"text": "Land of its own: %d holdings, counting the abbey. You have %d." % [C.PETITION_HOLDINGS, land]},
		{"id": "power", "met": power >= C.PETITION_POWER,
			"text": "Strength to defend it: %d%% of the sect's power when you took the chair. You have %d%%." % [roundi(C.PETITION_POWER * 100), int(power * 100.0)]},
		{"id": "debt", "met": debt <= 0.0,
			"text": "No debts. You owe %s." % ("nothing" if debt <= 0.0 else "%d stones" % ceili(debt))},
		{"id": "council", "met": in_favour(state) >= C.PETITION_VOTES,
			"text": "The consent of the Elder Council: %d of 5. You have %d." % [C.PETITION_VOTES, in_favour(state)]},
	]


static func holdings(state: Dictionary) -> int:
	var n := 0
	var sites: Dictionary = state.get("province", {}).get("sites", {})
	for sid in sites:
		if sites[sid]["owner"] == "sect" and int(sites[sid]["developed"]) > 0:
			n += 1
	return n


static func votes_for(elder: Dictionary) -> bool:
	return elder["sat"] >= C.PETITION_SAT


static func in_favour(state: Dictionary) -> int:
	return C.HALLS.filter(func(h): return votes_for(state["elders"][h])).size()


static func granted(state: Dictionary) -> bool:
	return state.get("immediacy", 0) > 0


static func under_review(state: Dictionary) -> bool:
	return state.get("petition", {}).has("years")


## The first year a new petition would be read, after one was dismissed.
static func next_year(state: Dictionary) -> int:
	return state.get("petition", {}).get("again", 0)


static func can_file(state: Dictionary) -> bool:
	return not granted(state) and not under_review(state) and state["year"] >= next_year(state) \
		and demands(state).all(func(d): return d["met"])


## The start of a year: sends the petition if the player asked and it can go. Returns what the
## sect pays at court this year.
static func open(state: Dictionary, policy: Dictionary) -> float:
	if policy.get("petition", false) and can_file(state):
		state["petition"] = {"years": 0}
	return C.PETITION_COST if under_review(state) else 0.0


## The close of a year under review. Returns the events to report.
static func review(state: Dictionary) -> Array:
	if not under_review(state) or state["game_over"] != "":
		return []
	var failed := demands(state).filter(func(d): return not d["met"])
	if failed.size() > 0:
		var again: int = state["year"] + C.PETITION_WAIT + 1
		state["petition"] = {"again": again}
		var why := {"land": "too little land", "power": "too little strength", "debt": "debts", "council": "a council that no longer consents"}
		return ["The Emperor dismissed our petition. The inspectors found %s. Hochhimmel will read another from year %d." % [" and ".join(failed.map(func(d): return why[d["id"]])), again]]
	state["petition"]["years"] += 1
	if state["petition"]["years"] < C.PETITION_YEARS:
		return ["The Emperor's inspectors found everything in order. That makes %d of %d years." % [state["petition"]["years"], C.PETITION_YEARS]]
	state["immediacy"] = state["year"]
	state.erase("petition")
	return ["The Emperor granted the Abbey imperial immediacy."]


## The closing words, in the year it is granted.
static func ending(state: Dictionary) -> String:
	var years: int = state["immediacy"]
	var halls := C.HALLS.filter(func(h): return votes_for(state["elders"][h]))
	var names := halls.map(func(h): return state["elders"][h]["name"])
	var against := C.HALLS.filter(func(h): return not votes_for(state["elders"][h])).map(func(h): return state["elders"][h]["name"])
	var t := "The sealed letter came up the mountain from Hochhimmel in the last week of the year. From today the Abbey of Blauquell answers to the Emperor and to nobody else. No prince may tax it, judge it or send it orders.\n\n"
	t += "You took the chair because nobody stronger wanted it. That was %d years ago. You leave your mark on %d disciples and %d holdings, and on a treasury of %d stones that is owed to no one.\n\n" % [years, state["disciples"].size(), holdings(state), state["treasury"]]
	t += "%s spoke for the petition." % _list(names)
	if against.size() > 0:
		t += " %s did not, and came to the feast anyway." % _list(against)
	return t + "\n\nThen they all went back to cultivating, and somebody had to set next year's budgets. You may go on for as long as you like."


static func _list(names: Array) -> String:
	if names.size() < 2:
		return "".join(names)
	return ", ".join(names.slice(0, -1)) + " and " + names[-1]
