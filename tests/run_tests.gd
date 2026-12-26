extends SceneTree
## Headless checks for the simulation. Run from sect-prototype/:
##   godot --headless --path . --script res://tests/run_tests.gd
## Prints one PASS or FAIL line per check and a total; exits 1 on any failure.

const Sim := preload("res://sim/simulation.gd")
const C := preload("res://sim/config.gd")
const Province := preload("res://sim/province.gd")

var passed := 0
var failed := 0


func _init() -> void:
	_check_determinism()
	_check_ledger_and_invariants()
	_check_currencies()
	_check_soft_resistance()
	_check_province()


## The screens need a running scene tree, so they are checked on the first frame.
func _process(_delta: float) -> bool:
	_check_ui_loads()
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
	main.queue_free()
