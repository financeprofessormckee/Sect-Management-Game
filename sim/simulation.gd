extends RefCounted
## The yearly spine. advance_year(state, policy) resolves one year as four quarters with no
## screens attached and returns the year's report. The state's RandomNumberGenerator is the
## only random source once a game starts, so a seed and a list of policies replay a campaign exactly.

const C := preload("res://sim/config.gd")
const NewGame := preload("res://sim/new_game.gd")
const Cult := preload("res://sim/cultivation.gd")
const Econ := preload("res://sim/economy.gd")
const Tourney := preload("res://sim/tourney.gd")
const Province := preload("res://sim/province.gd")
const Elders := preload("res://sim/elders.gd")
const Report := preload("res://sim/report.gd")


static func new_game(seed_value: int) -> Dictionary:
	var state := NewGame.create(seed_value)
	state["requests"] = Elders.requests(state)
	state["last_report"] = {"requests": state["requests"]}
	return state


static func default_policy(state: Dictionary) -> Dictionary:
	return NewGame.default_policy(state)


static func sanitize(policy: Dictionary) -> Dictionary:
	var p := policy.duplicate(true)
	for hall in C.HALLS:
		p["budgets"][hall] = maxf(0.0, float(p["budgets"].get(hall, 0.0)))
	for r in C.REALMS.size():
		p["stipend"][r] = maxf(0.0, float(p["stipend"][r]))
	for k in ["dues", "reward", "borrow", "repay", "restock"]:
		p[k] = maxf(0.0, float(p[k]))
	p["recruits"] = clampi(int(p["recruits"]), 0, 200)
	p["noble_quota"] = clampf(float(p["noble_quota"]), 0.0, 1.0)
	p["tourney_training"] = maxf(0.0, float(p.get("tourney_training", 0.0)))
	if p.get("tourney_pick") != "noble":
		p["tourney_pick"] = "ablest"
	if p["promotion"] != "favor":
		p["promotion"] = "merit"
	return p


static func advance_year(state: Dictionary, raw_policy: Dictionary) -> Dictionary:
	if state["game_over"] != "":
		return state["last_report"]
	Province.ensure(state)
	var rng: RandomNumberGenerator = state["rng"]
	var policy := sanitize(raw_policy)
	var prov: Dictionary = Province.territory(state)
	var req: Dictionary = state["requests"]
	var opening: float = state["treasury"]
	var ledger_in := {}
	var ledger_out := {}
	var financing := {"Loans taken": 0.0, "Emergency loans": 0.0, "Loans repaid": 0.0}
	var events := []

	if policy["borrow"] > 0.0:
		state["loans"].append({"lender": "Silberkessel Guild-Abbey", "principal": policy["borrow"], "rate": C.LOAN_RATE})
		state["treasury"] += policy["borrow"]
		financing["Loans taken"] = policy["borrow"]
		events.append("Borrowed %d stones from the Silberkessel Guild-Abbey at %d%%." % [policy["borrow"], int(C.LOAN_RATE * 100)])
	if policy["repay"] > 0.0:
		var paid := Econ.repay(state, minf(policy["repay"], maxf(0.0, state["treasury"])))
		state["treasury"] -= paid
		financing["Loans repaid"] = -paid

	var halls := Econ.halls(state, policy, prov)
	var dev := Province.develop(state, policy.get("claims", []))
	for e in dev["events"]:
		events.append(e)
	var rivals := Province.rivals_turn(state, NewGame.sect_power(state))
	for e in rivals["events"]:
		events.append(e)
	var exped := Province.explore(state, policy.get("explore", []), dev["spent"])
	for e in exped["events"]:
		events.append(e)
	var tourney := Tourney.hold(state, policy["tourney_pick"], policy["tourney_training"])
	events.append_array(tourney["events"])
	if tourney["held"]:
		halls["income"]["Tournament prizes"] = tourney["prize"]
		ledger_out["Tournament training"] = tourney["spent"]
	var prov_end := Province.territory(state)
	var gross := 0.0
	for k in halls["income"]:
		ledger_in[k] = halls["income"][k]
		gross += halls["income"][k]
	var stipends := 0.0
	for d in state["disciples"]:
		stipends += float(policy["stipend"][d["realm"]])
	ledger_out["Imperial tithe"] = gross * C.TITHE_RATE
	for hall in C.HALLS:
		ledger_out[C.HALL_NAMES[hall] + " budget"] = policy["budgets"][hall]
	ledger_out["Cultivation stipends (absorbed)"] = stipends
	ledger_out["Pensions"] = Econ.pension_cost(state)
	ledger_out["Loan interest"] = Econ.interest_due(state)
	ledger_out["Recruitment"] = policy["recruits"] * C.RECRUIT_COST
	ledger_out["Treasure Pavilion restock"] = policy["restock"]
	ledger_out["Territory development"] = dev["spent"]
	ledger_out["Exploration"] = exped["spent"]
	state["pavilion_stock"] += halls["pavilion_add"] + policy["restock"]

	var cp := {"issued": 0.0, "collected": 0.0, "unpaid": 0}
	var sales := {}
	var bt := {}
	var emergency := 0
	var recurring := 0.0
	for k in ledger_out:
		if k not in ["Recruitment", "Treasure Pavilion restock"]:
			recurring += ledger_out[k]
	for q in 4:
		state["treasury"] += (gross - recurring) / 4.0
		var cq := Econ.cp_quarter(state, policy)
		cp["issued"] += cq["issued"]
		cp["collected"] += cq["collected"]
		cp["unpaid"] += cq["unpaid"]
		match q:
			0:
				state["treasury"] -= ledger_out["Recruitment"] + ledger_out["Treasure Pavilion restock"]
				Cult.recruit(state, policy["recruits"], policy["noble_quota"], halls["recruit_talent"] + Tourney.recruit_bonus(state), rng)
			1:
				sales = Econ.pavilion_sales(state, rng)
			3:
				bt = Cult.breakthroughs(state, policy, rng)
				state["treasury"] -= bt["sponsor_cost"]
		if state["treasury"] < 0.0:
			var need: float = -state["treasury"] + 100.0
			state["loans"].append({"lender": "Silberkessel Guild-Abbey (emergency)", "principal": need, "rate": C.EMERGENCY_RATE})
			state["treasury"] += need
			financing["Emergency loans"] += need
			emergency += 1
	ledger_out["Breakthrough sponsorships (absorbed)"] = bt["sponsor_cost"]
	if emergency > 0:
		events.append("The treasury ran dry %d time(s); the Guild-Abbey covered it at %d%%." % [emergency, int(C.EMERGENCY_RATE * 100)])

	var prog := Cult.progress_year(state, policy, rng)
	var deaths := Cult.age_and_bury(state, halls["mission_death_mult"], rng)
	events.append_array(bt["notable"])
	events.append_array(Elders.cultivate(state, rng))
	state["pavilion_stock"] *= 1.0 - C.PAVILION_SPOIL
	var bm := Econ.black_market(state, halls["pavilion_add"])
	state["black_market_rate"] = bm
	var left := _disciple_mood(state, policy, bm, rng)
	for n in left["notable"]:
		events.append("%s defected to a rival sect." % n)
	for p in state["pensions"]:
		p["years_left"] = maxi(0, p["years_left"] - 1)
	var ctx := {"herb_factor": halls["herb_factor"], "formation_change": halls["formation_change"], "emergency_loans": emergency, "black_market_ratio": bm / C.OFFICIAL_RATE}
	var elder_notes := Elders.update_satisfaction(state, policy, req, ctx)
	state["game_over"] = Elders.no_confidence(state)
	if state["game_over"] != "":
		events.append(state["game_over"])
	state["requests"] = Elders.requests(state)

	var totals := {"income": 0.0, "expenses": 0.0}
	for k in ledger_in:
		totals["income"] += ledger_in[k]
	for k in ledger_out:
		totals["expenses"] += ledger_out[k]
	var fin_total := 0.0
	for k in financing:
		fin_total += financing[k]
	var report := {
		"year": state["year"],
		"opening": opening,
		"closing": state["treasury"],
		"income": ledger_in,
		"expenses": ledger_out,
		"financing": financing,
		"totals": totals,
		"net": totals["income"] - totals["expenses"],
		"check": opening + totals["income"] - totals["expenses"] + fin_total - state["treasury"],
		"balance": Econ.balance_sheet(state),
		"cp": cp,
		"pavilion": sales,
		"black_market_rate": bm,
		"breakthroughs": bt,
		"deaths": deaths,
		"departures": left,
		"stage_ups": prog["stage_ups"],
		"stones_absorbed": prog["stones_absorbed"] + bt["sponsor_cost"],
		"realms": Cult.realm_counts(state),
		"power": NewGame.sect_power(state),
		"formation": state["formation"],
		"halls": {"effective": halls["effective"], "skim": halls["skim"], "compliance": halls["compliance"], "herb_factor": halls["herb_factor"]},
		"tourney": {"held": tourney["held"], "rings": tourney["rings"]},
		"renown": state["renown"],
		"elder_notes": elder_notes,
		"elders": _elder_rows(state),
		"requests": state["requests"],
		"recruits": policy["recruits"],
		"events": events,
		"policy": policy,
		"game_over": state["game_over"],
		"province": {"owned": prov_end["owned"], "rent": roundi(prov_end["rent"]), "mission_mult": 1.0 + prov_end["mission"] * C.PROVINCE_MISSION_PER_YIELD, "finds": state["province"]["finds"].size(), "found_this_year": exped["finds"].size(), "revealed_this_year": exped["revealed"].size(), "raided": rivals["raided"], "seized": rivals["seized"], "claimed": rivals["claimed"]},
	}
	report["summary"] = Report.summary(state, report)
	state["last_report"] = report
	state["history"].append(Report.history_row(report))
	state["year"] += 1
	return report


## Disciple satisfaction for the year, then departures of the most unhappy.
static func _disciple_mood(state: Dictionary, policy: Dictionary, bm: float, rng: RandomNumberGenerator) -> Dictionary:
	var out := {"defected": 0, "quit": 0, "notable": []}
	var stay := []
	for d in state["disciples"]:
		var r: int = d["realm"]
		var s: float = d["sat"]
		s += (C.DISCIPLE_SAT_TARGET - s) * C.DISCIPLE_SAT_DRIFT
		s += 10.0 * (minf(float(policy["stipend"][r]) / C.RATION[r], 1.2) - 0.6)
		s -= C.BLACK_MARKET_MOOD * maxf(0.0, bm / C.OFFICIAL_RATE - 1.2)
		var noble: bool = d["house"] != ""
		if policy["promotion"] == "favor":
			s += 2.0 if noble else -3.0
		else:
			s += -1.0 if noble else 2.0
		if d["stage"] == 3 and d["years_at_peak"] > 2 * C.MIN_PEAK_YEARS[r]:
			s -= 2.0
		d["sat"] = clampf(s, 0.0, 100.0)
		var gives_up: bool = r == 0 and rng.randf() < C.NOVITIATE_ATTRITION
		if gives_up or (d["sat"] < C.DEFECT_SAT and rng.randf() < C.DEFECT_CHANCE):
			state["cp_outstanding"] -= d["cp"]
			if r == 0:
				out["quit"] += 1
			else:
				out["defected"] += 1
				if r >= 2:
					out["notable"].append(d["name"])
			continue
		stay.append(d)
	state["disciples"] = stay
	return out


static func _elder_rows(state: Dictionary) -> Array:
	var rows := []
	for hall in C.HALLS:
		var e: Dictionary = state["elders"][hall]
		rows.append({
			"hall": hall,
			"name": e["name"],
			"realm": "%s %s" % [C.REALMS[e["realm"]], C.STAGE_LABEL[e["stage"]]],
			"faction": e["faction"],
			"sat": e["sat"],
			"grudge": e["grudge"],
			"compliance": Elders.compliance(e),
			"seclusion": e["seclusion"],
		})
	return rows
