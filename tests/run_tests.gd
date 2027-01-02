extends SceneTree
## Headless checks for the simulation. Run from sect-prototype/:
##   godot --headless --path . --script res://tests/run_tests.gd
## Prints one PASS or FAIL line per check and a total; exits 1 on any failure.

const Sim := preload("res://sim/simulation.gd")
const Cult := preload("res://sim/cultivation.gd")
const Demon := preload("res://sim/demon.gd")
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
	_check_demon_rules()
	_check_demon_years()
	_check_demon_questions()
	_check_demon_campaign()
	_check_province()
	_check_exploration()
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
		_add_map_spy()
		return false
	_check_demon_screen()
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
func _check_demon_rules() -> void:
	var s := Sim.new_game(1)
	var p := Sim.default_policy(s)
	var d: Dictionary = s["disciples"][0]
	d["realm"] = 0
	d["stage"] = 3
	d["years_at_peak"] = C.MIN_PEAK_YEARS[0] + C.DEMON_WAIT + 1
	d["sat"] = 60.0
	ok(not Demon.is_neglected(d, p), "a stuck disciple on a fair stipend is not neglected")
	p["stipend"][0] = 1.0
	ok(Demon.is_neglected(d, p), "a stuck disciple on thin pay is neglected")
	p["stipend"][0] = 4.0
	d["sat"] = C.DEMON_UNHAPPY - 1.0
	ok(Demon.is_neglected(d, p), "a stuck and unhappy disciple is neglected")
	d["years_at_peak"] = 1
	ok(not Demon.is_neglected(d, p), "a disciple who is not stuck is not neglected")
	# Only long neglect turns anyone, at the chance in the config.
	var turned := 0
	var early := 0
	for i in 200:
		s = _all_stuck(i, C.DEMON_NEGLECT_YEARS - 2)
		p["stipend"] = [0.0, 0.0, 0.0, 0.0, 0.0]
		Demon.year(s, p)
		early += _demons(s).size()
		s["disciples"] = s["disciples"].slice(0, 50)
		Demon.year(s, p)
		turned += _demons(s).size()
	var ready := 0
	for i in 20:
		for x in _demons(_turned(i, p)):
			ready += 1 if Cult.eligible(x) else 0
	ok(ready == 0, "a demon makes no ordinary breakthroughs")
	var want := 200.0 * 50.0 * C.DEMON_TURN
	ok(early == 0 and absf(turned - want) < 4.0 * sqrt(want), "after %d years of neglect disciples turn at the stated chance (%d, about %d expected)" % [C.DEMON_NEGLECT_YEARS, turned, want])


func _check_demon_years() -> void:
	var s := Sim.new_game(2)
	var p := Sim.default_policy(s)
	var d: Dictionary = s["disciples"].filter(func(x): return x["realm"] == 0)[0]
	d["demon"] = 0
	d["cooldown"] = 99
	var id: int = d["id"]
	var n: int = s["disciples"].size()
	var realms := []
	var eaten := 0
	var seen := 0
	var cp_ok := true
	for y in C.DEMON_YEARS:
		var out := Demon.year(s, p)
		eaten += out["disciples"]
		realms.append(d["realm"])
		seen += 1 if id in s["sightings"][-1]["ids"] else 0
		cp_ok = cp_ok and absf(s["cp_outstanding"] - _points(s)) < 0.01 and out["villagers"] > 0
		s["year"] += 1
	ok(realms[1] == 1 and realms[3] == 2 and realms[-1] == C.DEMON_PLATEAU, "a demon rises fast and then stops growing")
	ok(eaten == C.DEMON_YEARS - C.DEMON_BOLD + 1 and s["disciples"].size() == n - eaten and cp_ok, "it takes a disciple a year once bold, and their points leave the books")
	ok(seen > 0 and Demon.suspects(s)[0]["d"]["id"] == id, "over the years the culprit is the one seen most often")
	var out := Demon.year(s, p)
	ok(out["fled"] == 1 and out["disciples"] == C.DEMON_BREAKOUT and _demons(s).is_empty(), "left alone too long, it breaks out and is gone")


func _check_demon_questions() -> void:
	var s := Sim.new_game(3)
	s["disciples"][5]["demon"] = 3
	var guilty: int = s["disciples"][5]["id"]
	var innocent: int = s["disciples"][6]["id"]
	var mood: float = s["disciples"][7]["sat"]
	s["sightings"] = [{"year": 0, "ids": [guilty, innocent]}]
	var out := Demon.question(s, [innocent, innocent, 999999])
	ok(out["asked"] == 1 and out["found"] == 0 and out["spent"] == C.DEMON_ASK_COST, "each living disciple is questioned and paid for once")
	ok(s["disciples"][6]["sat"] == mood - C.DEMON_ASK_INSULT and s["disciples"][7]["sat"] == mood - C.DEMON_ASK_DREAD, "an innocent resents it and the others take fright")
	ok(Demon.suspects(s).map(func(x): return x["d"]["id"]) == [guilty], "an innocent is cleared from the list")
	out = Demon.question(s, [guilty])
	ok(out["found"] == 1 and _demons(s).is_empty() and absf(s["cp_outstanding"] - _points(s)) < 0.01, "questioning the culprit ends it")
	ok(s["disciples"].filter(func(x): return x["injured"] > 0).size() > 0, "and the fight hurts someone")
	out = Demon.question(s, s["disciples"].slice(0, 9).map(func(x): return x["id"]))
	ok(out["asked"] == C.DEMON_ASK_MAX, "no more than %d are questioned in a year" % C.DEMON_ASK_MAX)


func _check_demon_campaign() -> void:
	var worst := 0.0
	var unpaid := 0.0
	var found := 0
	var thin := 0
	var fair := 0
	for seed_value in 4:
		for pay in [0.5, 1.0]:
			var s := Sim.new_game(seed_value + 1)
			for d in s["disciples"]:
				if d.has("neglect"):
					d.erase("neglect")
			for y in 25:
				var p := Sim.default_policy(s)
				for r in C.REALMS.size():
					p["stipend"][r] = C.RATION[r] * pay
				p["question"] = Demon.suspects(s).slice(0, 3).map(func(x): return x["d"]["id"])
				var rep := Sim.advance_year(s, p)
				worst = maxf(worst, absf(rep.get("check", 1.0)))
				unpaid += absf(rep["expenses"]["Inquiries"] - rep["inquiry"]["asked"] * C.DEMON_ASK_COST)
				found += rep["inquiry"]["found"]
				if pay < 1.0:
					thin += rep["at_risk"]
				else:
					fair += rep["at_risk"]
	ok(worst < 0.01 and unpaid < 0.01 and found > 0, "inquiries are paid for and the ledger balances through whole campaigns")
	ok(thin > 5 * fair, "half pay leaves far more disciples at risk than full pay (%d to %d)" % [thin, fair])


## A sect of stuck disciples, run until someone turns.
func _turned(seed_value: int, p: Dictionary) -> Dictionary:
	var s := _all_stuck(seed_value, 99)
	while _demons(s).is_empty():
		Demon.year(s, p)
	return s


func _all_stuck(seed_value: int, neglect: int) -> Dictionary:
	var s := Sim.new_game(seed_value)
	for d in s["disciples"]:
		d["stage"] = 3
		d["years_at_peak"] = 99
		d["neglect"] = neglect
	return s


func _demons(s: Dictionary) -> Array:
	return s["disciples"].filter(func(d): return d.has("demon"))


func _points(s: Dictionary) -> float:
	return s["disciples"].reduce(func(t, d): return t + d["cp"], 0.0)


func _check_demon_screen() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	main.state = Sim.new_game(1)
	main.policy = Sim.default_policy(main.state)
	main._refresh()
	ok(main.question_boxes.is_empty(), "nobody is listed before anyone goes missing")
	var ids: Array = main.state["disciples"].slice(0, 5).map(func(d): return d["id"])
	main.state["disciples"][0]["demon"] = 1
	main.state["sightings"] = [{"year": 1, "ids": ids}]
	main._refresh()
	for id in ids:
		main.question_boxes[id].button_pressed = true
	ok(main.policy["question"] == ids.slice(0, C.DEMON_ASK_MAX) and not main.question_boxes[ids[4]].button_pressed, "the screen takes no more names than can be questioned")
	ok(main.projection.text.contains("Inquiries %d stones" % int(C.DEMON_ASK_MAX * C.DEMON_ASK_COST)), "planned spending includes the inquiries")
	main.end_year()
	ok(main.state["last_report"]["inquiry"]["found"] == 1 and main.policy["question"].is_empty(), "ending the year questions them, and the next year starts with nobody named")
	main.queue_free()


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
