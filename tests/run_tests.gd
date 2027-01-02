extends SceneTree
## Headless checks for the simulation. Run from sect-prototype/:
##   godot --headless --path . --script res://tests/run_tests.gd
## Prints one PASS or FAIL line per check and a total; exits 1 on any failure.

const Sim := preload("res://sim/simulation.gd")
const C := preload("res://sim/config.gd")
const Province := preload("res://sim/province.gd")
const NewGame := preload("res://sim/new_game.gd")

var passed := 0
var failed := 0
var map_spy: MapSpy


## The province map, recording what it draws so the markers can be checked without a window.
class MapSpy extends "res://main.gd".ProvinceMapView:
	var seat_marks := []
	var outlines := []

	func _draw_seat_mark(center: Vector2, r: float, edge: Color) -> void:
		seat_marks.append(center)
		super(center, r, edge)

	func _draw_outline(pts: PackedVector2Array, edge: Color) -> void:
		outlines.append(pts)
		super(pts, edge)


func _init() -> void:
	_check_determinism()
	_check_ledger_and_invariants()
	_check_currencies()
	_check_soft_resistance()
	_check_province()
	_check_exploration()
	_check_expedition_odds()
	_check_expedition_losses()
	_check_rivals()
	_check_province_orders()
	_check_older_states()
	_check_layout_generator()


## The screens need a running scene tree, so they are checked on the first frame. The map is
## checked on the next one, once it has been drawn.
func _process(_delta: float) -> bool:
	if map_spy == null:
		_check_ui_loads()
		_check_planned_spending()
		_check_expedition_orders_screen()
		_add_map_spy()
		return false
	_check_map_drawing()
	print("TOTAL: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
	return true


func ok(cond: bool, label: String) -> void:
	if cond:
		passed += 1
		print("PASS  " + label)
	else:
		failed += 1
		print("FAIL  " + label)


func _run(seed_value: int, years: int, tweak := Callable()) -> Dictionary:
	var s := Sim.new_game(seed_value)
	for y in years:
		var p := Sim.default_policy(s)
		if tweak.is_valid():
			tweak.call(p)
		Sim.advance_year(s, p)
	return s


func _check_determinism() -> void:
	var a := _run(7, 10)
	var b := _run(7, 10)
	var c := _run(8, 10)
	ok(JSON.stringify(a["history"]) == JSON.stringify(b["history"]), "same seed replays the same ten years")
	ok(JSON.stringify(a["history"]) != JSON.stringify(c["history"]), "a different seed gives a different campaign")


func _check_ledger_and_invariants() -> void:
	var s := Sim.new_game(3)
	var worst := 0.0
	var bad_entity := false
	for y in 30:
		var rep := Sim.advance_year(s, Sim.default_policy(s))
		worst = maxf(worst, absf(rep["check"]))
		for d in s["disciples"]:
			if d["realm"] < 0 or d["realm"] > 4 or d["stage"] < 0 or d["stage"] > 3 or d["cp"] < -0.01:
				bad_entity = true
			if d["age"] > C.LIFESPAN[d["realm"]] * 1.11:
				bad_entity = true
		if s["game_over"] != "":
			break
	ok(worst < 0.01, "ledger ties out every year: opening + income - expenses + financing = closing (worst %.4f)" % worst)
	ok(not bad_entity, "no disciple has an impossible realm, stage, negative points or outlives the lifespan")
	ok(s["treasury"] >= 0.0, "treasury never ends a year negative (emergency loans cover it)")
	var sum_cp := 0.0
	for d in s["disciples"]:
		sum_cp += d["cp"]
	ok(absf(sum_cp - s["cp_outstanding"]) < 1.0, "points outstanding equal the sum of disciples' balances (%.1f vs %.1f)" % [sum_cp, s["cp_outstanding"]])


func _check_currencies() -> void:
	var s := Sim.new_game(5)
	var rep := Sim.advance_year(s, Sim.default_policy(s))
	ok(rep["stones_absorbed"] > 0.0, "stipends absorb stones out of circulation")
	var printer := _run(5, 10, func(p): p["reward"] = 40.0; p["dues"] = 0.0)
	var tight := _run(5, 10, func(p): p["reward"] = 6.0; p["dues"] = 4.0)
	ok(printer["black_market_rate"] > tight["black_market_rate"], "overissuing points raises the black-market rate (%.1f vs %.1f)" % [printer["black_market_rate"], tight["black_market_rate"]])


func _check_soft_resistance() -> void:
	var cut := _run(9, 3, func(p):
		for h in C.HALLS:
			p["budgets"][h] *= 0.5)
	var full := _run(9, 3)
	ok(cut["elders"]["alchemy"]["sat"] < full["elders"]["alchemy"]["sat"], "halving budgets makes elders unhappier")
	var e: Dictionary = cut["elders"]["martial"]
	ok(e["grudge"] > 0.0, "a deep cut leaves a grudge that outlasts the year")
	var s := Sim.new_game(9)
	var p := Sim.default_policy(s)
	p["budgets"]["martial"] = 0.0
	var rep := Sim.advance_year(s, p)
	ok(rep["year"] == 1 and rep["policy"]["budgets"]["martial"] == 0.0, "the player can always act: a zero budget goes through")


## The province (large build, milestone 1): territory claims, the mission-cap lift, and
## that the ledger still ties out with development active.
func _check_province() -> void:
	# A claim transfers an unowned border wild to the sect and turns it into a holding.
	var s0 := Sim.new_game(2)
	var wilds: Array = Province.developable(s0).filter(func(sid): return s0["province"]["sites"][sid]["owner"] == "")
	var wild: String = wilds.front()
	var site: Dictionary = s0["province"]["sites"][wild]
	ok(site["owner"] == "", "a border wild starts unclaimed")
	var c_break := Province.dev_cost(site)
	var res := Province.develop(s0, [wild])
	ok(res["spent"] > 0.0 and s0["province"]["sites"][wild]["owner"] == "sect", "developing a wild claims it for the sect")
	ok(s0["province"]["sites"][wild]["kind"] == "holding", "a claimed wild becomes a holding")
	ok(absf(res["spent"] - c_break) < 0.01, "claiming costs the quoted dev cost (%.0f)" % c_break)
	ok(Province.dev_cost(site) > c_break, "deepening a holding costs more than breaking it (%.0f -> %.0f)" % [c_break, Province.dev_cost(site)])

	# Owned territory lifts the mission cap, and the ledger still ties out while claiming.
	var s := Sim.new_game(2)
	var worst := 0.0
	for y in 20:
		var p := Sim.default_policy(s)
		for sid in Province.developable(s).slice(0, 2):
			if s["treasury"] > Province.dev_cost(s["province"]["sites"][sid]):
				p["claims"].append(sid)
		var rep := Sim.advance_year(s, p)
		worst = maxf(worst, absf(rep["check"]))
		if s["game_over"] != "":
			break
	ok(Province.mission_cap_mult(s) > 1.0, "owned territory lifts the mission cap (x%.2f)" % Province.mission_cap_mult(s))
	ok(worst < 0.01, "the ledger ties out every year while claiming (worst %.4f)" % worst)

	# The province replays identically for the same seed.
	var a := _prov_expand(2, 15)
	var b := _prov_expand(2, 15)
	ok(JSON.stringify(a["history"]) == JSON.stringify(b["history"]), "the province replays identically for the same seed")


## Play years exploring every border wild the treasury allows; returns the replay history,
## how many finds and charted remotes turned up, and the worst ledger gap.
func _prov_explore_run(seed_value: int, years: int) -> Dictionary:
	var s := Sim.new_game(seed_value)
	s["treasury"] = 20000.0   # so expeditions are actually funded each year
	var worst := 0.0
	var finds := 0
	var revealed := 0
	for y in years:
		var p := Sim.default_policy(s)
		p["explore"] = Province.explorable(s)
		var rep := Sim.advance_year(s, p)
		worst = maxf(worst, absf(rep["check"]))
		finds += rep["province"]["found_this_year"]
		revealed += rep["province"]["revealed_this_year"]
		if s["game_over"] != "":
			break
	return {"history": s["history"], "finds": finds, "revealed": revealed, "worst_check": worst}


## Exploration (milestone 2): expeditions into border wilds chart remotes or uncover claimable
## finds, deterministically, with the ledger still balancing.
func _check_exploration() -> void:
	# With a full treasury every expedition runs, and enough of them turn something up.
	var s := Sim.new_game(4)
	s["treasury"] = 100000.0
	var can: Array = Province.explorable(s)
	ok(can.size() > 0, "there are border wilds worth exploring")
	var exped := Province.explore(s, can)
	ok(exped["spent"] == float(can.size()) * C.PROVINCE_EXPLORE_COST, "each expedition costs the set fee (%d stones)" % int(float(can.size()) * C.PROVINCE_EXPLORE_COST))
	for fid in exped["finds"]:
		var site: Dictionary = s["province"]["sites"][fid]
		ok(site["found"] == true and site["owner"] == "" and site["border"] == true, "a find is a claimable wild")
		ok(fid in Province.developable(s), "a find can be claimed like any wild")
	for rid in exped["revealed"]:
		ok(s["province"]["sites"][rid]["border"] == true, "a revealed remote wild is now within reach")
	ok(exped["finds"].size() + exped["revealed"].size() > 0, "exploring turns up finds or charts wilds (%d find(s), %d revealed)" % [exped["finds"].size(), exped["revealed"].size()])

	# A whole exploring campaign replays identically and keeps the ledger balanced.
	var a := _prov_explore_run(3, 12)
	var b := _prov_explore_run(3, 12)
	ok(JSON.stringify(a["history"]) == JSON.stringify(b["history"]), "exploration replays identically for the same seed")
	ok(a["finds"] + a["revealed"] > 0, "an exploring campaign charts or finds territory (%d + %d)" % [a["finds"], a["revealed"]])
	ok(a["worst_check"] < 0.01, "the ledger ties out every year while exploring (worst %.4f)" % a["worst_check"])


## A bare state for one expedition: the given disciples, one wild of the given tier, and money.
func _expedition_state(people: Array, tier: int, rng: RandomNumberGenerator) -> Dictionary:
	var cp := 0.0
	for d in people:
		cp += d["cp"]
	return {"treasury": 10000.0, "rng": rng, "disciples": people, "cp_outstanding": cp, "province": {"finds": [], "sites": {
		"w": {"id": "w", "name": "the wild", "kind": "wild", "tier": tier, "specialty": "ore", "x": 0.0, "y": 0.0, "border": true, "developed": 0, "owner": "", "integrity": 1.0}}}}


func _people(count: int, realm: int) -> Array:
	var out := []
	for i in count:
		out.append({"id": realm * 100 + i, "name": "Person %d" % (realm * 100 + i), "realm": realm, "stage": 0, "injured": 0, "sat": 60.0, "cp": 10.0})
	return out


## The odds shown before a party leaves, against values worked by hand and against what happens.
func _check_expedition_odds() -> void:
	# Three Pneuma disciples at the first stage have strength 3 x 3.5 = 10.5. A moderate danger
	# weighs 9, so peril is 9 / 19.5 = 0.4615. Pressing on, a find comes at 0.9 - 0.45 x 0.4615 =
	# 0.6923. The leader is hurt at 0.5 x 2 x 0.4615 = 0.4615 and the others at 0.2308, so someone
	# is hurt at 1 - 0.5385 x 0.7692^2 = 0.6814. Half the peril of those wounds kill, 0.2308, so
	# someone dies at 1 - (1 - 0.1065) x (1 - 0.0533)^2 = 0.1992.
	var rng := RandomNumberGenerator.new()
	rng.seed = 20
	var o := Province.expedition_odds(_expedition_state(_people(3, 1), 2, rng), "w", "pneuma", "bold")
	ok(absf(o["find"] - 0.6923) < 0.001 and absf(o["harm"] - 0.6814) < 0.001 and absf(o["death"] - 0.1992) < 0.001, "expedition odds match a case worked by hand (%.4f, %.4f, %.4f)" % [o["find"], o["harm"], o["death"]])

	# Send the same party 4,000 times under each order and count.
	for orders in C.EXPEDITION_ORDERS:
		var n := 4000
		var found := 0
		var harmed := 0
		var deadly := 0
		for i in n:
			var s := _expedition_state(_people(3, 1), 2, rng)
			var res := Province.explore(s, ["w"], 0.0, "pneuma", orders)
			found += res["finds"].size()
			harmed += 1 if res["dead"].size() + res["hurt"].size() > 0 else 0
			deadly += 1 if res["dead"].size() > 0 else 0
		o = Province.expedition_odds(_expedition_state(_people(3, 1), 2, rng), "w", "pneuma", orders)
		ok(absf(float(found) / n - o["find"]) < 0.03 and absf(float(harmed) / n - o["harm"]) < 0.03 and absf(float(deadly) / n - o["death"]) < 0.03,
			"what happens to 4,000 parties told '%s' matches the odds shown (find %.3f of %.3f, hurt %.3f of %.3f, dead %.3f of %.3f)" % [orders, float(found) / n, o["find"], float(harmed) / n, o["harm"], float(deadly) / n, o["death"]])

	# Every choice has a price: no party or order is better on every count.
	var s := Sim.new_game(4)
	var novice := Province.expedition_odds(s, "wild_1", "novitiates", "bold")
	var pneuma := Province.expedition_odds(s, "wild_1", "pneuma", "bold")
	var lapis := Province.expedition_odds(s, "wild_1", "lapis", "bold")
	ok(novice["death"] > pneuma["death"] and pneuma["death"] > lapis["death"] and novice["find"] < pneuma["find"] and pneuma["find"] < lapis["find"], "a stronger party finds more and loses fewer")
	var parties := C.EXPEDITION_PARTIES
	ok(parties["novitiates"]["cost"] < parties["pneuma"]["cost"] and parties["pneuma"]["cost"] < parties["lapis"]["cost"], "a stronger party costs more stones")
	var careful := Province.expedition_odds(s, "wild_1", "pneuma", "careful")
	ok(careful["death"] < pneuma["death"] and careful["find"] < pneuma["find"], "turning back early saves lives and costs finds")
	var sites: Dictionary = s["province"]["sites"]
	ok(Province.danger(sites["wild_0"]) == 1 and Province.danger(sites["wild_1"]) == 2 and Province.danger(sites["wild_5"]) == 4, "danger follows a wild's tier, one worse for a bounty site")


## What an expedition does to the people sent on it.
func _check_expedition_losses() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var bad_books := false
	var bad_wounds := false
	var bad_mood := false
	var ghosts := 0      # finds reported by parties with no survivors
	var wiped_out := 0
	var died := 0
	for i in 3000:
		var people := _people(4, 0)   # three go, one stays home
		var s := _expedition_state(people.duplicate(), 4, rng)
		var res := Province.explore(s, ["w"], 0.0, "novitiates", "bold")
		var dead: Array = res["dead"]
		died += dead.size()
		if s["disciples"].size() != 4 - dead.size() or absf(s["cp_outstanding"] - 10.0 * s["disciples"].size()) > 0.001:
			bad_books = true
		for d in res["hurt"]:
			if d["injured"] < 2 or d["injured"] > 6 or d not in s["disciples"]:
				bad_wounds = true
		var calm: float = s["disciples"].map(func(d): return d["sat"]).min()
		if absf(calm - (60.0 - C.EXPEDITION_DEATH_MOOD * dead.size())) > 0.001:
			bad_mood = true
		if dead.size() == 3:
			wiped_out += 1
			ghosts += res["finds"].size()
	ok(died > 0 and not bad_books, "the dead leave the sect and take their points off the books (%d deaths)" % died)
	ok(not bad_wounds, "the wounded come home and need two to six years")
	ok(not bad_mood, "each death lowers the mood of the realm it came from")
	ok(wiped_out > 0 and ghosts == 0, "a party that never comes back reports no find (%d lost whole)" % wiped_out)

	# Nobody goes twice in a year, and a party that can't be filled costs nothing.
	var s := _expedition_state(_people(5, 1), 1, rng)
	for id in ["w2", "w3"]:
		s["province"]["sites"][id] = s["province"]["sites"]["w"].duplicate()
		s["province"]["sites"][id]["id"] = id
	ok(Province.parties_available(s, "pneuma") == 1 and Province.parties_available(s, "lapis") == 0, "five Pneuma disciples make one party, and none led from Lapis Formation")
	var res := Province.explore(s, ["w", "w2", "w3"], 0.0, "pneuma", "careful")
	ok(res["spent"] == 150.0 and res["events"].filter(func(e): return e.begins_with("No party could be raised")).size() == 2, "expeditions stop when nobody fit is left, and only the one sent is paid for")
	s = _expedition_state(_people(3, 1), 1, rng)
	s["disciples"][0]["injured"] = 2
	res = Province.explore(s, ["w"], 0.0, "pneuma", "careful")
	ok(res["spent"] == 0.0 and res["dead"].size() + res["hurt"].size() == 0, "the wounded are not sent out")

	# Campaigns: losses are reported, the books balance, and a seed still replays.
	var a := _risky_campaign(3, 15, "novitiates", "bold")
	var b := _risky_campaign(3, 15, "novitiates", "bold")
	ok(a["dead"] > 0 and a["history"] == b["history"], "a campaign that loses people exploring replays identically (%d dead)" % a["dead"])
	ok(a["worst_check"] < 0.01 and a["worst_cp"] < 1.0, "money and points balance every year of it (worst %.4f and %.4f)" % [a["worst_check"], a["worst_cp"]])
	ok(a["unreported"] == 0, "every year's death count includes those lost exploring")
	var quiet := _run(7, 10, func(p): p["explore_party"] = "lapis"; p["explore_orders"] = "bold")
	ok(JSON.stringify(quiet["history"]) == JSON.stringify(_run(7, 10)["history"]), "the orders change nothing in a campaign that never explores")
	var odd := Sim.sanitize({"budgets": {}, "stipend": [0, 0, 0, 0, 0], "dues": 0, "reward": 0, "borrow": 0, "repay": 0, "restock": 0, "recruits": 0, "noble_quota": 0, "promotion": "merit", "explore_party": "dragons"})
	ok(odd["explore_party"] == "pneuma" and odd["explore_orders"] == "careful", "an unknown or missing party and orders fall back to the usual ones")


func _risky_campaign(seed_value: int, years: int, party: String, orders: String) -> Dictionary:
	var s := Sim.new_game(seed_value)
	var out := {"dead": 0, "worst_check": 0.0, "worst_cp": 0.0, "unreported": 0}
	for y in years:
		var p := Sim.default_policy(s)
		p["explore"] = Province.explorable(s)
		p["explore_party"] = party
		p["explore_orders"] = orders
		var rep := Sim.advance_year(s, p)
		var toll: int = rep["province"]["expedition_dead"]
		out["dead"] += toll
		out["worst_check"] = maxf(out["worst_check"], absf(rep["check"]))
		var cp := 0.0
		for d in s["disciples"]:
			cp += d["cp"]
		out["worst_cp"] = maxf(out["worst_cp"], absf(cp - s["cp_outstanding"]))
		var by_realm := 0
		for n in rep["deaths"]["by_realm"]:
			by_realm += n
		if by_realm != s["history"][-1]["deaths"] or rep["deaths"]["expeditions"] != toll:
			out["unreported"] += 1
		if s["game_over"] != "":
			break
	out["history"] = JSON.stringify(s["history"])
	return out


## Play 20+ years, claiming the two cheapest border wilds each year the treasury allows.
func _prov_expand(seed_value: int, years: int) -> Dictionary:
	var s := Sim.new_game(seed_value)
	for y in years:
		var p := Sim.default_policy(s)
		for sid in Province.developable(s).slice(0, 2):
			if s["treasury"] > Province.dev_cost(s["province"]["sites"][sid]):
				p["claims"].append(sid)
		Sim.advance_year(s, p)
	return s


## The rival sects (milestone 3): each pursues its own aim once a year -- the raiders damage
## or seize holdings, the developers deepen their ground, the expansionists take wilds, the
## prestige-seekers build renown, and the courtly ones shift their stance -- deterministically
## and without ever touching the sect treasury, so the ledger still ties out.
func _check_rivals() -> void:
	# The raiders strike a sect holding and leave it damaged. In a fresh game the seat is the
	# one developed holding, so it is raided and bloodied (but never seized).
	var s := Sim.new_game(1)
	var seat: Dictionary = s["province"]["sites"]["seat"]
	var before := float(seat["integrity"])
	var res := Province.rivals_turn(s, NewGame.sect_power(s))
	ok(res["raided"] >= 1, "the raiders strike the sect's holdings (%d raid(s))" % res["raided"])
	ok(float(seat["integrity"]) < before, "a raid leaves a holding bloodied (%.2f -> %.2f)" % [before, float(seat["integrity"])])

	# A holding driven to ruin changes hands. Isolate one non-seat holding as the only target.
	var s2 := Sim.new_game(11)
	var prov2: Dictionary = s2["province"]
	prov2["sites"] = {
		"seat": {"id": "seat", "name": "the seat", "kind": "seat", "owner": "sect", "border": true, "developed": 0, "integrity": 1.0},
		"hold": {"id": "hold", "name": "a border holding", "kind": "holding", "owner": "sect", "border": true, "developed": 1, "integrity": 0.13},
	}
	var treasury: float = s2["treasury"]
	var res2 := Province.rivals_turn(s2, 1000.0)
	ok(s2["province"]["sites"]["hold"]["owner"] == "r1", "a holding ruined by raids is seized by the raiders")
	ok(s2["province"]["sites"]["hold"]["kind"] == "holding", "a seized holding stays a holding")
	ok(s2["treasury"] == treasury, "rivals never touch the sect treasury")

	# The expansionists seize an unclaimed border wild. Leave one wild as the only free one.
	var s3 := Sim.new_game(12)
	var prov3: Dictionary = s3["province"]
	var wild_id := ""
	for sid in prov3["sites"]:
		var site: Dictionary = prov3["sites"][sid]
		if site["border"] and site["owner"] == "" and int(site["developed"]) == 0:
			wild_id = sid
			break
	ok(wild_id != "", "there is an unclaimed border wild to contest")
	var keep := {}
	for sid in prov3["sites"]:
		var site: Dictionary = prov3["sites"][sid]
		if not (site["border"] and site["owner"] == "" and int(site["developed"]) == 0 and sid != wild_id):
			keep[sid] = prov3["sites"][sid]
	prov3["sites"] = keep
	var res3 := Province.rivals_turn(s3, NewGame.sect_power(s3))
	ok(res3["claimed"] >= 1, "the expansionists claim a border wild (%d)" % res3["claimed"])
	ok(s3["province"]["sites"][wild_id]["owner"] == "r4", "the expansionist rival took the wild")

	# The developers deepen their own ground, and the prestige-seekers build renown.
	var s4 := Sim.new_game(14)
	var prov4: Dictionary = s4["province"]
	var dev_id: String = _rival_aim(prov4, "develop")
	var pre_id: String = _rival_aim(prov4, "prestige")
	var dev_before := 0
	for sid in Province.rival_owned_ids(s4, dev_id):
		dev_before = maxi(dev_before, int(prov4["sites"][sid]["developed"]))
	var pre_before := float(prov4["rivals"][pre_id]["prestige"])
	Province.rivals_turn(s4, NewGame.sect_power(s4))
	var dev_after := 0
	for sid in Province.rival_owned_ids(s4, dev_id):
		dev_after = maxi(dev_after, int(prov4["sites"][sid]["developed"]))
	ok(dev_after > dev_before, "the developers deepen a holding (%d -> %d)" % [dev_before, dev_after])
	ok(float(prov4["rivals"][pre_id]["prestige"]) > pre_before, "the prestige-seekers build renown")

	# The courtly rival's stance drifts over a few years.
	var s5 := Sim.new_game(15)
	var prov5: Dictionary = s5["province"]
	var court_id: String = _rival_aim(prov5, "court")
	var moved := false
	for i in 5:
		var sb := float(prov5["rivals"][court_id]["stance"])
		Province.rivals_turn(s5, NewGame.sect_power(s5))
		if absf(float(prov5["rivals"][court_id]["stance"]) - sb) > 0.001:
			moved = true
	ok(moved, "the courtly rival's stance shifts over time")

	# A rival year on a province whose rivals predate milestone 3 (missing newer fields) still
	# runs, so an older save loads.
	var s6 := Sim.new_game(16)
	for rid in s6["province"]["rivals"]:
		var r: Dictionary = s6["province"]["rivals"][rid]
		r.erase("stance")
		r.erase("prestige")
	var res6 := Province.rivals_turn(s6, NewGame.sect_power(s6))
	ok(res6.has("events"), "rivals_turn tolerates rivals missing newer fields")

	# A whole campaign with rivals active replays identically and keeps the ledger balanced.
	var a := _rival_campaign(6, 20)
	var b := _rival_campaign(6, 20)
	ok(JSON.stringify(a["history"]) == JSON.stringify(b["history"]), "a campaign with rivals replays identically")
	ok(a["worst_check"] < 0.01, "the ledger ties out every year with rivals active (worst %.4f)" % a["worst_check"])
	ok(a["raids"] > 0, "the raiders act over a campaign (%d raid(s))" % a["raids"])
	# The whole rival standing -- not just the history row -- must replay identically, so the
	# renown and stance the table shows come from the seed and not the engine's global RNG.
	ok(JSON.stringify(a["rivals"]) == JSON.stringify(b["rivals"]), "the rivals' power, renown and stance replay identically from the seed")


## Orders the simulation must refuse or limit, whatever the screens allow: spending past the
## treasury, unknown sites, rival ground, and the same site twice.
func _check_province_orders() -> void:
	# Development takes the whole treasury, so no expedition can be paid for.
	var s := Sim.new_game(1)
	s["treasury"] = 250.0
	var p := Sim.default_policy(s)
	p["claims"] = ["wild_0"]
	p["explore"] = ["wild_1", "wild_2"]
	var rep := Sim.advance_year(s, p)
	var dev: float = rep["expenses"]["Territory development"]
	var exped: float = rep["expenses"]["Exploration"]
	ok(dev == 250.0 and exped == 0.0, "development and exploration together stay within the treasury (%d + %d of 250)" % [dev, exped])
	# What development leaves over still pays for expeditions. Three wilds, so that the one
	# the rivals may take first cannot decide the result.
	s = Sim.new_game(1)
	s["treasury"] = 400.0
	p = Sim.default_policy(s)
	p["claims"] = ["wild_0"]
	p["explore"] = ["wild_1", "wild_2", "wild_3"]
	rep = Sim.advance_year(s, p)
	ok(rep["expenses"]["Exploration"] == 150.0, "exploration can spend exactly what development leaves")

	s = Sim.new_game(1)
	s["treasury"] = 5000.0
	var sites: Dictionary = s["province"]["sites"]
	var cost := Province.dev_cost(sites["wild_2"])
	var res := Province.develop(s, ["missing", "wild_2"])
	ok(res.get("spent", -1.0) == cost and sites["wild_2"]["owner"] == "sect", "an unknown site is skipped and the next order still goes through")
	res = Province.develop(s, ["r0_hold", "remote_0"])
	ok(res["spent"] == 0.0 and sites["r0_hold"]["developed"] == 1 and sites["r0_hold"]["owner"] == "r1", "orders on rival ground or uncharted wilds cost nothing and change nothing")
	cost = Province.dev_cost(sites["wild_0"])
	res = Province.develop(s, ["wild_0", "wild_0"])
	ok(res["spent"] == cost and sites["wild_0"]["developed"] == 1, "a site ordered twice is developed once")
	res = Province.explore(s, ["wild_1", "missing", "wild_1", "r0_hold", "seat"])
	ok(res["spent"] == C.PROVINCE_EXPLORE_COST, "a wild ordered twice gets one expedition; unknown and owned sites get none")


## A campaign from before the province existed gains its map before the year begins.
func _check_older_states() -> void:
	var s := Sim.new_game(1)
	var p := Sim.default_policy(s)
	s.erase("province")
	p.erase("claims")
	p.erase("explore")
	var before: int = s["rng"].state
	Province.ensure(s)
	ok(s["rng"].state == before, "adding a missing province leaves the campaign generator alone")
	ok(JSON.stringify(s["province"]) == JSON.stringify(Sim.new_game(1)["province"]), "a missing province becomes the map a new game would have")
	s.erase("province")
	var rep := Sim.advance_year(s, p)
	ok(s["year"] == 2 and absf(rep.get("check", 1.0)) < 0.01, "a state without a province plays a full, balanced year")


## The map has its own generator, so a seed starts with the disciples it had before the map.
func _check_layout_generator() -> void:
	var s := Sim.new_game(1)
	ok(s["disciples"][0]["name"] == "Hedwig of House Aster" and s["rng"].state == -1161337399844476977, "building the map leaves a seed's starting disciples unchanged")
	ok(JSON.stringify(s["province"]) != JSON.stringify(Sim.new_game(2)["province"]), "a different seed lays out a different map")


## The rival id pursuing a given aim, or "" if none.
func _rival_aim(prov: Dictionary, aim: String) -> String:
	for rid in prov["rivals"]:
		if prov["rivals"][rid].get("aim", "") == aim:
			return rid
	return ""


## Play years with a passive sect (no claims, no exploration) so the rivals have the frontier
## to themselves; returns the replay history, the worst ledger gap, and the rival tally.
func _rival_campaign(seed_value: int, years: int) -> Dictionary:
	var s := Sim.new_game(seed_value)
	var worst := 0.0
	var raids := 0
	var seizures := 0
	var claims := 0
	for y in years:
		var p := Sim.default_policy(s)
		var rep := Sim.advance_year(s, p)
		worst = maxf(worst, absf(rep["check"]))
		raids += rep["province"]["raided"]
		seizures += rep["province"]["seized"]
		claims += rep["province"]["claimed"]
		if s["game_over"] != "":
			break
	return {"history": s["history"], "rivals": s["province"]["rivals"], "worst_check": worst, "raids": raids, "seizures": seizures, "claims": claims}


## Planned spending on the Budget tab counts claims, and a wild is claimed or explored, not both.
func _check_planned_spending() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	main.state = Sim.new_game(1)
	main.policy = Sim.default_policy(main.state)
	main._refresh()
	var novices: int = main.state["disciples"].filter(func(d): return d["realm"] == 0).size()
	main.inputs["stipend_0"].value = 7
	ok(main.stipend_costs[0].text == "x%d disciples = %d stones" % [novices, novices * 7], "a stipend's yearly cost follows the spinner")
	ok(not main.projection.text.contains("Territory"), "no territory spending is planned before a claim")
	main.claim_boxes["wild_0"].button_pressed = true
	ok(main.projection.text.contains("Territory 250 stones"), "planned spending includes a claim")
	main.explore_boxes["wild_0"].button_pressed = true
	ok(main.policy["claims"].is_empty() and main.policy["explore"] == ["wild_0"] and not main.projection.text.contains("Territory"), "exploring a wild clears its claim")
	main.claim_boxes["wild_0"].button_pressed = true
	ok(main.policy["claims"] == ["wild_0"] and main.policy["explore"].is_empty() and not main.projection.text.contains("Exploration"), "claiming a wild clears its expedition")
	main.queue_free()


## The Province tab's two exploration choices reach the policy, move the odds shown, count in
## planned spending, and stay as they were set when the year ends.
func _check_expedition_orders_screen() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	main.state = Sim.new_game(1)
	main.policy = Sim.default_policy(main.state)
	main._refresh()
	var before: String = main.explore_odds["wild_1"].text
	ok(main.explore_boxes["wild_5"].text == "Ravenford: deadly danger", "each wild shows its danger")
	main.explore_boxes["wild_1"].button_pressed = true
	main.inputs["explore_party"].select(2)
	main.inputs["explore_party"].item_selected.emit(2)
	main.inputs["explore_orders"].select(1)
	main.inputs["explore_orders"].item_selected.emit(1)
	ok(main.policy["explore_party"] == "lapis" and main.policy["explore_orders"] == "bold", "choosing who goes and their orders sets the policy")
	ok(main.explore_odds["wild_1"].text != before, "the odds follow the choice")
	ok(main.projection.text.contains("Exploration 250 stones"), "planned spending uses the chosen party's cost")
	main.end_year()
	ok(main.policy["explore_party"] == "lapis" and main.policy["explore_orders"] == "bold" and main.inputs["explore_party"].selected == 2, "the choice carries over to the next year")
	main.queue_free()


func _add_map_spy() -> void:
	map_spy = MapSpy.new()
	map_spy.size = Vector2(1000, 700)
	map_spy.nodes = [
		{"x": 500.0, "y": 350.0, "name": "Seat", "fill": Color.BROWN, "edge": Color.GOLD, "kind": "seat", "border": true},
		{"x": 700.0, "y": 350.0, "name": "Wild", "fill": Color.GRAY, "edge": Color.WHITE, "kind": "wild", "border": true},
	]
	root.add_child(map_spy)


func _check_map_drawing() -> void:
	ok(map_spy.seat_marks.size() == 2 and map_spy.seat_marks[0] == Vector2(500, 350), "the seat's square is drawn on the map as well as in the key")
	var closed := map_spy.outlines.size() == 2
	for pts in map_spy.outlines:
		if pts.size() != 5 or pts[0] != pts[4]:
			closed = false
	ok(closed, "diamond outlines are closed on all four sides")


func _check_ui_loads() -> void:
	var scene: PackedScene = load("res://main.tscn")
	ok(scene != null, "main scene loads")
	if scene == null:
		return
	var main = scene.instantiate()
	root.add_child(main)
	ok(main.has_method("end_year") and main.state.has("year"), "main scene starts a game and exposes end_year")
	if not main.state.has("year"):
		return
	main.end_year()
	ok(main.state["year"] == 2, "ending a year from the screens advances the simulation")
	ok(main.report_text().length() > 100, "the yearly report screen has text")
	ok(main.roster_rows() > 100, "the roster lists the sect's disciples")
	# The province map marks each site by kind and carries the data the renderer keys on.
	if main.has_method("_refresh_province"):
		main._refresh_province()
		var mv = main.get("map_view")
		ok(mv != null, "the province map view exists")
		if mv != null:
			var nodes: Array = mv.get("nodes")
			var kinds := {}
			var typed := nodes.size() > 0
			for n in nodes:
				if not n.has("kind"):
					typed = false
				if not n.has("border"):
					typed = false
				kinds[n.get("kind", "?")] = true
			ok(nodes.size() > 0, "the map draws the province's sites")
			ok(typed, "every map node carries a kind and a border flag")
			ok(kinds.has("seat") and kinds.has("holding") and kinds.has("wild"), "the map shows seats, holdings and wilds")
			# The shape classifier that _draw() relies on.
			ok(mv._site_shape("seat", false) == 0, "seats render as circles")
			ok(mv._site_shape("holding", true) == 0, "holdings render as circles")
			ok(mv._site_shape("wild", true) == 1, "claimable wilds render as diamonds")
			ok(mv._site_shape("wild", false) == 2, "uncharted wilds render as dots")
			ok(mv._site_radius(0, true) > mv._site_radius(0, false), "seats render larger than holdings")
	main.queue_free()
