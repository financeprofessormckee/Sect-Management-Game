extends RefCounted
## The economy: hall production, both currencies, the Treasure Pavilion, the black-market
## rate for contribution points, loans, pensions and the balance sheet.

const C := preload("res://sim/config.gd")
const Elders := preload("res://sim/elders.gd")


static func returns(x: float) -> float:
	return pow(maxf(0.0, x), C.RETURNS_EXP)


## Turns granted budgets into effective work, then into production. Mutates formation.
static func halls(state: Dictionary, policy: Dictionary, prov: Dictionary = {}) -> Dictionary:
	var eff := {}
	var skim := {}
	var comp := {}
	for hall in C.HALLS:
		var e: Dictionary = state["elders"][hall]
		var granted: float = policy["budgets"][hall]
		var s := Elders.skim_share(e, hall in policy["audits"])
		skim[hall] = granted * s
		comp[hall] = Elders.compliance(e)
		eff[hall] = granted * (1.0 - s) * comp[hall]
	var herbs: float = C.GARDEN_MULT * returns(eff["garden"]) + prov.get("herbs", 0.0)
	var herb_need: float = 0.5 * eff["alchemy"]
	var herb_factor := clampf(herbs / maxf(1.0, herb_need), 0.4, 1.3)
	var pills := C.ALCHEMY_MULT * returns(eff["alchemy"]) * herb_factor
	var ore_bonus: float = prov.get("ore", 0.0) * C.PROVINCE_ORE_PER_STONE
	var before: float = state["formation"]
	state["formation"] = before * (1.0 - C.FORMATION_DECAY) + (eff["forging"] + ore_bonus) * C.FORGE_FORMATION_SHARE * C.FORMATION_PER_STONE
	var martial_ratio := minf(1.5, eff["martial"] / maxf(1.0, Elders.true_need(state, "martial")))
	var outer_ratio := minf(1.4, eff["outer"] / maxf(1.0, Elders.true_need(state, "outer")))
	var missions := 0.0
	for d in state["disciples"]:
		if d["injured"] == 0:
			missions += C.MISSION_STONES[d["realm"]]
	var tax_eff := 0.75 + 0.25 * outer_ratio
	var mission_cap: float = C.MISSION_CAP * (1.0 + prov.get("mission", 0.0) * C.PROVINCE_MISSION_PER_YIELD)
	return {
		"effective": eff,
		"skim": skim,
		"compliance": comp,
		"herb_factor": herb_factor,
		"income": {
			"Spirit vein": C.VEIN_BASE * (0.7 + 0.006 * state["formation"]),
			"Mortal land taxes": C.LAND_TAX_BASE * tax_eff,
			"Missions and bounties": mission_cap * (1.0 - exp(-missions * (0.8 + 0.4 * martial_ratio) / mission_cap)),
			"Rents and tithes": prov.get("rent", 0.0),
			"Pill sales": pills * C.PILL_SALE_SHARE,
			"Herb sales": C.HERB_SALE_PRICE * maxf(0.0, herbs - herb_need),
			"Artifact sales": C.ARTIFACT_MULT * returns((eff["forging"] + ore_bonus) * (1.0 - C.FORGE_FORMATION_SHARE)),
		},
		"pavilion_add": pills * (1.0 - C.PILL_SALE_SHARE),
		"formation_change": state["formation"] - before,
		"mission_death_mult": 1.5 - 0.5 * martial_ratio,
		"recruit_talent": 0.1 * (tax_eff - 1.0) * 4.0,
	}


## One quarter of contribution points: work rewards issued, dues collected (retired).
static func cp_quarter(state: Dictionary, policy: Dictionary) -> Dictionary:
	var issued := 0.0
	var collected := 0.0
	var unpaid := 0
	for d in state["disciples"]:
		var scale: float = C.CP_SCALE[d["realm"]]
		var earn: float = policy["reward"] * scale * (0.3 if d["injured"] > 0 else 1.0)
		d["cp"] += earn
		issued += earn
		var due: float = policy["dues"] * scale
		if d["cp"] >= due:
			d["cp"] -= due
			collected += due
		else:
			unpaid += 1
			d["sat"] = maxf(0.0, d["sat"] - C.UNPAID_DUES_MOOD)
	state["cp_outstanding"] += issued - collected
	return {"issued": issued, "collected": collected, "unpaid": unpaid}


## Disciples buy one cultivation pill a year at the official rate while stock lasts.
static func pavilion_sales(state: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var order: Array = state["disciples"].duplicate()
	# Deterministic shuffle through the one RNG.
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = order[i]
		order[i] = order[j]
		order[j] = t
	var sold := 0
	var unmet := 0
	var cp_spent := 0.0
	for d in order:
		var value: float = C.PILL_VALUE[d["realm"]]
		var price := value * C.OFFICIAL_RATE
		if d["cp"] < price:
			continue
		if state["pavilion_stock"] < value:
			unmet += 1
			d["sat"] = maxf(0.0, d["sat"] - C.NO_PILL_MOOD)
			continue
		state["pavilion_stock"] -= value
		d["cp"] -= price
		cp_spent += price
		d["pill"] = true
		sold += 1
	state["cp_outstanding"] -= cp_spent
	return {"sold": sold, "unmet": unmet, "cp_spent": cp_spent}


static func black_market(state: Dictionary, pavilion_add: float) -> float:
	var backing: float = (state["pavilion_stock"] + pavilion_add) * C.OFFICIAL_RATE
	var ratio: float = state["cp_outstanding"] / maxf(1.0, backing)
	return C.OFFICIAL_RATE * pow(maxf(1.0, ratio), 0.7)


static func interest_due(state: Dictionary) -> float:
	var i := 0.0
	for loan in state["loans"]:
		i += loan["principal"] * loan["rate"]
	return i


static func debt(state: Dictionary) -> float:
	var t := 0.0
	for loan in state["loans"]:
		t += loan["principal"]
	return t


static func pension_cost(state: Dictionary) -> float:
	var t := 0.0
	for p in state["pensions"]:
		if p["years_left"] > 0:
			t += p["stipend"]
	return t


static func pension_pv(state: Dictionary) -> float:
	var t := 0.0
	var r := C.DISCOUNT_RATE
	for p in state["pensions"]:
		t += p["stipend"] * (1.0 - pow(1.0 + r, -p["years_left"])) / r
	return t


static func repay(state: Dictionary, amount: float) -> float:
	var left := amount
	for loan in state["loans"]:
		var pay := minf(left, loan["principal"])
		loan["principal"] -= pay
		left -= pay
	state["loans"] = state["loans"].filter(func(l): return l["principal"] > 0.01)
	return amount - left


static func balance_sheet(state: Dictionary) -> Dictionary:
	var assets := {
		"Treasury (spirit stones)": state["treasury"],
		"Treasure Pavilion stock": state["pavilion_stock"],
		"Formation arrays (book value)": state["formation"] * C.FORMATION_BOOK_VALUE,
	}
	var liabilities := {
		"Loans": debt(state),
		"Pension promises (present value)": pension_pv(state),
		"Contribution points outstanding": state["cp_outstanding"] / C.OFFICIAL_RATE,
	}
	var a := 0.0
	for k in assets:
		a += assets[k]
	var l := 0.0
	for k in liabilities:
		l += liabilities[k]
	return {"assets": assets, "liabilities": liabilities, "total_assets": a, "total_liabilities": l, "equity": a - l}
