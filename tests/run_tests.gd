extends SceneTree
## Headless checks for the simulation. Run from sect-prototype/:
##   godot --headless --path . --script res://tests/run_tests.gd
## Prints one PASS or FAIL line per check and a total; exits 1 on any failure.

const Sim := preload("res://sim/simulation.gd")
const C := preload("res://sim/config.gd")
const Province := preload("res://sim/province.gd")
const NewGame := preload("res://sim/new_game.gd")
const Tide := preload("res://sim/tide.gd")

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
	_check_rivals()
	_check_tide_foretold()
	_check_tide_fronts()
	_check_tide_odds()
	_check_tide_campaign()
	_check_province_orders()
	_check_older_states()
	_check_layout_generator()


## The screens need a running scene tree, so they are checked on the first frame. The map is
## checked on the next one, once it has been drawn.
func _process(_delta: float) -> bool:
	if map_spy == null:
		_check_ui_loads()
		_check_planned_spending()
		_add_map_spy()
		_check_tide_screen()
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


## A sect that holds `n` border wilds at level 2, with a full treasury.
func _sect_with(n: int, seed_value := 1) -> Dictionary:
	var s := Sim.new_game(seed_value)
	s["treasury"] = 50000.0
	for i in n:
		Province.develop(s, ["wild_%d" % i])
		Province.develop(s, ["wild_%d" % i])
	return s


## When tides come, where, and how strong.
func _check_tide_foretold() -> void:
	var early := 0
	var crowded := 0
	var total := 0
	var bad_fronts := 0
	var bad_strength := 0
	for seed_value in range(1, 31):
		var s := _sect_with(7, seed_value)
		var last := 0
		for y in range(1, 41):
			s["year"] = y
			var others: int = Province.territory(s)["owned"].size() - 1
			var coming := Tide.foretell(s)
			if coming.is_empty():
				continue
			total += 1
			early += 1 if y + 1 < 5 else 0
			crowded += 1 if y + 1 - last < 5 else 0
			last = y + 1
			var unique := {}
			for sid in coming:
				unique[sid] = true
			if unique.size() != 1 + ceili(others / 2.0) or not unique.has("seat"):
				bad_fronts += 1
			# A tier-3 site has base 40, growing 2% a year and varying by a quarter either way.
			var mid := 40.0 * (1.0 + 0.02 * y)
			if Tide.fronts(s)["seat"] < floorf(mid * 0.75) or Tide.fronts(s)["seat"] > ceilf(mid * 1.25):
				bad_strength += 1
			s["year"] = y + 1
			Tide.strike(s, {}, 60.0)
	ok(total > 60 and early == 0 and crowded == 0, "tides come, but none before year 5 and at least five years apart (%d tides)" % total)
	ok(bad_fronts == 0, "a tide strikes the Abbey and half of the other holdings")
	ok(bad_strength == 0, "the strength at the Abbey follows its tier and the year")


## What happens on a front that holds, one that falls, and one where nobody stands. A strength
## of 0 always holds and an enormous one never does, so chance can't decide these.
func _check_tide_fronts() -> void:
	var s := _sect_with(4)
	var sites: Dictionary = s["province"]["sites"]
	sites["wild_2"]["developed"] = 1
	s["province"]["tide"] = {"seat": 0.0, "wild_0": 0.0, "wild_1": 1e9, "wild_2": 10.0}
	for h in C.HALLS:
		s["elders"][h]["sat"] = 50.0
	var people: int = s["disciples"].size()
	var treasury: float = s["treasury"]
	var res := Tide.strike(s, {"martial": "wild_0", "forging": "wild_1", "outer": "no such place"}, 60.0)
	ok(res["fronts"] == 4 and res["held"] == 2 and res["fell"] == ["wild_1", "wild_2"] and res["lost"] == ["wild_2"], "each front holds or falls on its own")
	ok(sites["wild_0"]["developed"] == 2 and sites["wild_0"]["integrity"] == 1.0 and s["elders"]["martial"]["sat"] == 54.0, "a front that holds loses nothing and pleases its elder")
	ok(sites["wild_1"]["developed"] == 1 and sites["wild_1"]["owner"] == "sect" and sites["wild_1"]["integrity"] == 0.5 and s["elders"]["forging"]["sat"] == 46.0, "a front that falls loses a level, and its elder blames you")
	ok(sites["wild_2"]["owner"] == "" and sites["wild_2"]["kind"] == "wild" and "wild_2" in Province.developable(s), "a holding that loses its last level is wild again and can be reclaimed")
	ok(s["elders"]["outer"]["sat"] == 54.0 and s["elders"]["garden"]["sat"] == 54.0, "elders with no order, or an impossible one, stand at the Abbey")
	var wounded: int = s["disciples"].filter(func(d): return d["injured"] > 0).size()
	ok(res["wounded"] == 2 and wounded == 2 and s["disciples"].size() == people, "disciples are wounded only where elders were beaten, and nobody dies")
	ok(s["treasury"] == treasury and Tide.fronts(s).is_empty(), "the tide takes no stones and is gone once it has struck")

	s = _sect_with(1)
	s["province"]["tide"] = {"seat": 1e9, "wild_0": 0.0}
	var before: float = s["formation"]
	var all_out := {}
	for h in C.HALLS:
		all_out[h] = "wild_0"
	res = Tide.strike(s, all_out, before)
	var seat: Dictionary = s["province"]["sites"]["seat"]
	ok(seat["owner"] == "sect" and seat["developed"] == 2 and absf(seat["integrity"] - 0.4) < 0.001 and absf(s["formation"] - before * 0.9) < 0.001, "an empty Abbey is never lost, but its walls and arrays suffer")
	ok(res["held"] == 1, "several elders can share a front")

	s = _sect_with(1)
	s["province"]["tide"] = {"seat": 40.0, "wild_0": 20.0}
	s["elders"]["martial"]["seclusion"] = 3
	ok(not Tide.placements(s, {"martial": "wild_0"}).has("martial") and Tide.defence(s, {"martial": "wild_0"}, 60.0)["wild_0"] == 0.0, "an elder in seclusion holds nothing")


## The chance to hold, against values worked by hand and against what happens.
func _check_tide_odds() -> void:
	ok(Tide.hold_chance(30.0, 30.0) == 0.5 and absf(Tide.hold_chance(40.0, 20.0) - 0.8) < 0.0001 and absf(Tide.hold_chance(10.0, 30.0) - 0.1) < 0.0001, "equal strength holds one time in two, double four in five, a third one in ten")
	ok(Tide.hold_chance(0.0, 5.0) == 0.0, "nobody holds nothing")
	# Rupert of Outer Affairs is in Lapis Formation at the third stage: 3.5^2 x 1.3 = 15.925. At
	# satisfaction 50 he gives 0.55 + 0.45 x 0.5 = 0.775 of it, 12.342.
	var s := _sect_with(1)
	for h in C.HALLS:
		s["elders"][h]["sat"] = 50.0
	ok(absf(Tide.elder_power(s, "outer") - 12.342) < 0.001, "an elder's strength is their power, less what they hold back (%.3f)" % Tide.elder_power(s, "outer"))
	s["elders"]["outer"]["sat"] = 90.0
	ok(Tide.elder_power(s, "outer") > 12.35, "a contented elder holds better")
	var orders := {"outer": "wild_0"}
	var n := 4000
	var held := 0
	var odds := 0.0
	for i in n:
		s["elders"]["outer"]["sat"] = 50.0
		s["province"]["sites"]["wild_0"]["owner"] = "sect"
		s["province"]["sites"]["wild_0"]["developed"] = 2
		s["province"]["tide"] = {"seat": 0.0, "wild_0": 15.0}
		odds = Tide.hold_chance(Tide.defence(s, orders, 60.0)["wild_0"], 15.0)
		held += Tide.strike(s, orders, 60.0)["held"] - 1
	ok(absf(float(held) / n - odds) < 0.03, "4,000 fronts hold as often as the odds shown (%.3f of %.3f)" % [float(held) / n, odds])
	s["province"]["tide"] = {"seat": 40.0, "wild_0": 15.0}
	var home: Dictionary = Tide.defence(s, {}, 60.0)
	var bare: Dictionary = Tide.defence(s, {}, 0.0)
	var left := {}
	for h in C.HALLS:
		left[h] = "wild_0"
	ok(absf(home["seat"] - bare["seat"] - 15.0) < 0.001 and Tide.defence(s, left, 60.0)["seat"] == 0.0, "sixty points of arrays lend the Abbey 15, and nothing if nobody is there")


## Whole campaigns with tides: foretold a year ahead, balanced, and replayable.
func _check_tide_campaign() -> void:
	var a := _tide_campaign(2)
	var b := _tide_campaign(2)
	ok(a["history"] == b["history"] and a["tides"] >= 2, "a campaign with beast tides replays identically (%d tides)" % a["tides"])
	ok(a["worst_check"] < 0.01, "the ledger ties out every year with tides (worst %.4f)" % a["worst_check"])
	ok(a["surprises"] == 0, "every tide strikes the places named in the last year's report, and no others")
	var s := Sim.new_game(2)
	s["province"]["tide"] = {"seat": 30.0}
	var p := Sim.default_policy(s)
	p.erase("fronts")
	var rep := Sim.advance_year(s, p)
	ok(rep["tide"]["fronts"] == 1, "a policy without placements still meets the tide at the Abbey")


func _tide_campaign(seed_value: int) -> Dictionary:
	var s := Sim.new_game(seed_value)
	var out := {"tides": 0, "surprises": 0, "worst_check": 0.0}
	var warned := 0
	for y in 25:
		var p := Sim.default_policy(s)
		p["claims"] = Province.developable(s).slice(0, 2)
		for i in Tide.fronts(s).size():
			if i < C.HALLS.size():
				p["fronts"][C.HALLS[i]] = Tide.fronts(s).keys()[i]
		var rep := Sim.advance_year(s, p)
		out["worst_check"] = maxf(out["worst_check"], absf(rep["check"]))
		out["tides"] += 1 if rep["tide"]["fronts"] > 0 else 0
		out["surprises"] += 1 if rep["tide"]["fronts"] != warned else 0
		warned = rep["tide"]["coming"].size()
		for name in rep["tide"]["coming"]:
			if not "\n".join(rep["summary"]).contains(name):
				out["surprises"] += 1
		if s["game_over"] != "":
			break
	out["history"] = JSON.stringify(s["history"])
	return out


## The Province tab shows a foretold tide, lets each elder be placed, and is clear afterwards.
func _check_tide_screen() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	main.state = _sect_with(2)
	main.policy = Sim.default_policy(main.state)
	main._refresh()
	ok(not main.tide_box.visible and main.tide_choices.is_empty() and main.tabs.get_tab_title(3) == "Province", "a quiet year shows no tide")
	main.state["province"]["tide"] = {"seat": 40.0, "wild_1": 20.0}
	main.state["elders"]["garden"]["seclusion"] = 2
	main._refresh()
	ok(main.tide_box.visible and main.tabs.get_tab_title(3).contains("the beasts are coming"), "a foretold tide shows on the Province tab and in its title")
	ok(main.map_view.nodes.filter(func(n): return n["threat"]).size() == 2, "the map marks the places under threat")
	ok(main.tide_choices.size() == 4 and not main.tide_choices.has("garden"), "every elder out of seclusion can be placed")
	ok(main.tide_odds["wild_1"].text.ends_with("nobody there"), "an empty front says so")
	var pick: OptionButton = main.tide_choices["martial"]
	for i in pick.item_count:
		if pick.get_item_metadata(i) == "wild_1":
			pick.select(i)
			pick.item_selected.emit(i)
	ok(main.policy["fronts"]["martial"] == "wild_1" and main.tide_odds["wild_1"].text.ends_with("% to hold"), "placing an elder sets the policy and the odds")
	main.end_year()
	ok(main.state["last_report"]["tide"]["fronts"] == 2 and main.tide_choices.is_empty() and main.policy["fronts"].is_empty(), "ending the year meets the tide and clears the placements")
	main.queue_free()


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
