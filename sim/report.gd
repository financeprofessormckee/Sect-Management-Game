extends RefCounted
## The yearly report. The summary is written in the Outer Affairs elder's voice, with their
## slant: a merit man who wants his own budget and dislikes favour and debt. The full
## ledger sits under it in the report Dictionary.

const C := preload("res://sim/config.gd")


static func summary(state: Dictionary, rep: Dictionary) -> Array:
	var outer: Dictionary = state["elders"]["outer"]
	var lines := []
	var net: float = rep["net"]
	var y: int = rep["year"]
	if net >= 0.0:
		lines.append("Sect Master, year %d closed with a surplus of %d spirit stones. The treasury holds %d." % [y, roundi(net), roundi(rep["closing"])])
	else:
		lines.append("Sect Master, year %d ran a deficit of %d spirit stones. The treasury holds %d." % [y, roundi(-net), roundi(rep["closing"])])
	var debt: float = rep["balance"]["liabilities"]["Loans"]
	if rep["financing"]["Emergency loans"] > 0.0:
		lines.append("I had to go cap in hand to the Silberkessel Guild-Abbey at fifteen percent. We now owe %d stones. This cannot continue." % roundi(debt))
	elif debt > 0.0:
		lines.append("We owe the Guild-Abbey %d stones, and they will want more than interest in the end." % roundi(debt))
	var realms: Array = rep["realms"]
	var ups: Array = rep["breakthroughs"]["successes"]
	lines.append("The sect counts %d disciples: %d Novitiates, %d in Pneuma Gathering and %d at Lapis Formation or above. %d broke through this year." % [
		realms[0] + realms[1] + realms[2] + realms[3] + realms[4], realms[0], realms[1], realms[2] + realms[3] + realms[4], ups[0] + ups[1] + ups[2] + ups[3]])
	var dead: Dictionary = rep["deaths"]
	var lost: int = dead["old_age"] + dead["missions"] + dead["breakthrough"]
	var gone: int = rep["departures"]["defected"] + rep["departures"]["quit"]
	if lost + gone > 0:
		lines.append("We lost %d to age, %d on missions and %d to failed breakthroughs. %d left us." % [dead["old_age"], dead["missions"], dead["breakthrough"], gone])
	var pv: Dictionary = rep.get("province", {})
	if pv.get("seized", 0) > 0:
		lines.append("Rival sects seized %d of our holdings this year; the province closes in." % pv["seized"])
	elif pv.get("raided", 0) > 0:
		lines.append("Rival sects raided our holdings %d times this year." % pv["raided"])
	var tide: Dictionary = rep.get("tide", {})
	if tide.get("fronts", 0) > 0:
		lines.append("The beasts came down on us at %d %s. We held %d." % [tide["fronts"], "place" if tide["fronts"] == 1 else "places", tide["held"]])
	if tide.get("coming", []).size() > 0:
		lines.append("[b]The beasts are massing in the deep wilds.[/b] Next year they will come down on %s. Say on the Province tab where each elder is to stand before you end the year. Any you don't place will stay at the Abbey." % _list(tide["coming"]))
	var ratio: float = rep["black_market_rate"] / C.OFFICIAL_RATE
	if ratio > 1.3:
		lines.append("Contribution points trade at %d to the stone behind the Pavilion, against our official %d. The disciples know what that means." % [roundi(rep["black_market_rate"]), roundi(C.OFFICIAL_RATE)])
	if rep["pavilion"].get("unmet", 0) > 0:
		lines.append("%d disciples came to the Treasure Pavilion with points and left without a pill." % rep["pavilion"]["unmet"])
	if rep["cp"]["unpaid"] > 0:
		lines.append("Dues went unpaid %d times this year." % rep["cp"]["unpaid"])
	# The slant: Outer Affairs always has a view on its own budget and on favour.
	var pol: Dictionary = rep["policy"]
	var own_ratio: float = pol["budgets"]["outer"] / maxf(1.0, state["requests"]["outer"])
	if own_ratio < 0.9:
		lines.append("With respect, collections suffer when my office is starved. Land taxes came to %d." % roundi(rep["income"]["Mortal land taxes"]))
	if pol["promotion"] == "favor":
		lines.append("Sponsoring the well-born ahead of the able is noticed in the outer courts.")
	for hall in C.HALLS:
		var e: Dictionary = state["elders"][hall]
		if hall != "outer" and e["sat"] < 35.0:
			lines.append("%s is openly unhappy, and the %s's work shows it." % [e["name"], C.HALL_NAMES[hall]])
	if outer["sat"] < 35.0:
		lines.append("I serve, as always. Others may draw their own conclusions about how I am treated.")
	return lines


static func _list(names: Array) -> String:
	if names.size() < 2:
		return "".join(names)
	return ", ".join(names.slice(0, -1)) + " and " + names[-1]


## One compact row per year for the history table and the playtest report.
static func history_row(rep: Dictionary) -> Dictionary:
	var sat := 0.0
	var low := 100.0
	for e in rep["elders"]:
		sat += e["sat"]
		low = minf(low, e["sat"])
	var bt: Dictionary = rep["breakthroughs"]
	var dead: Dictionary = rep["deaths"]
	return {
		"year": rep["year"],
		"treasury": rep["closing"],
		"net": rep["net"],
		"debt": rep["balance"]["liabilities"]["Loans"],
		"equity": rep["balance"]["equity"],
		"income": rep["totals"]["income"],
		"realms": rep["realms"].duplicate(),
		"breakthroughs": bt["successes"].duplicate(),
		"attempts": bt["attempts"],
		"deaths": dead["old_age"] + dead["missions"] + dead["breakthrough"],
		"bt_deaths": dead["breakthrough"],
		"departures": rep["departures"]["defected"] + rep["departures"]["quit"],
		"bm_rate": rep["black_market_rate"],
		"cp_outstanding": rep["balance"]["liabilities"]["Contribution points outstanding"] * C.OFFICIAL_RATE,
		"pavilion_unmet": rep["pavilion"].get("unmet", 0),
		"pills_sold": rep["pavilion"].get("sold", 0),
		"unpaid_dues": rep["cp"]["unpaid"],
		"absorbed": rep["stones_absorbed"],
		"formation": rep["formation"],
		"power": rep["power"],
		"owned": rep.get("province", {}).get("owned", []).size(),
		"rent": rep.get("province", {}).get("rent", 0),
		"mission_mult": rep.get("province", {}).get("mission_mult", 1.0),
		"tide_fronts": rep.get("tide", {}).get("fronts", 0),
		"tide_held": rep.get("tide", {}).get("held", 0),
		"elder_sat_avg": sat / rep["elders"].size(),
		"elder_sat_min": low,
		"skim": _sum(rep["halls"]["skim"]),
		"game_over": rep["game_over"],
	}


static func _sum(d: Dictionary) -> float:
	var t := 0.0
	for k in d:
		t += d[k]
	return t
