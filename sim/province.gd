extends RefCounted
## The province: the Margraviate of Nebelmark. A map of named sites -- the sect's seat,
## holdings it develops, wilds it can claim, and sites five rival sects own from the start.
## Owned territory raises the mission cap and feeds rent, herbs and ore into the economy,
## which is what lets a growing sect escape the debt spiral (the mission cap is otherwise
## fixed). Rival sects act on their own aims from milestone 3. Everything is plain
## Dictionaries and Arrays, so the province saves as JSON and a seed replays exactly.

const C := preload("res://sim/config.gd")
const NewGame := preload("res://sim/new_game.gd")


## The five rival sects of the Margraviate of Nebelmark, one per aim, in a fixed order so the
## map layout and the rival ids (r1..r5) are deterministic. `full` is the sect's proper style
## (the Rival sects table); `short` is the place-name (map site labels). The sects are Eric's
## canon; the aim each pursues here is a gameplay mapping we invented for this build -- see the
## PR's "New canon" note, since the owner may want a different sect to raid/develop/etc.
const RIVAL_SECTS := [
	{"aim": "raid", "full": "Klingenbrueder, Brothers of the Bare Blade", "short": "Klingenbrueder"},
	{"aim": "develop", "full": "Silberkessel Guild-Abbey", "short": "Silberkessel"},
	{"aim": "prestige", "full": "Prince-Bishopric of Goldenstein", "short": "Goldenstein"},
	{"aim": "expand", "full": "Stillwasser Priory", "short": "Stillwasser"},
	{"aim": "court", "full": "Falkenrath Hall", "short": "Falkenrath"},
]


## Sets the layout generator apart from the campaign generator, which uses the bare seed.
const LAYOUT_SALT := 0x4E6562656C


## Build the starting province. Positions come from a radial layout (the sect at the
## centre, rivals in a ring around it) with a little seeded jitter, so the map looks the
## same for a given seed.
static func create(rng: RandomNumberGenerator) -> Dictionary:
	var sites := {}
	for s in _layout(rng):
		sites[s["id"]] = {
			"id": s["id"],
			"name": s["name"],
			"x": s["x"],
			"y": s["y"],
			"kind": s["kind"],
			"tier": s["tier"],
			"specialty": s["specialty"],
			"owner": s["owner"],
			"border": s["border"],
			"developed": s["developed"],
			"integrity": 1.0,
		}
	return {"sites": sites, "rivals": _make_rivals(), "finds": []}


## The starting province for a campaign seed. The layout draws from a generator of its own,
## so building the map never moves the campaign's generator and a seed keeps its disciples.
static func create_for_seed(seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ LAYOUT_SALT
	return create(rng)


## Give a state from before the province existed its map: the one a new game with the same
## seed would have. Leaves any other state alone, and never touches the campaign's generator.
static func ensure(state: Dictionary) -> void:
	if not state.has("province"):
		state["province"] = create_for_seed(int(state["seed"]))


static func _s(id, name, kind, tier, spec, x, y, border, developed, owner) -> Dictionary:
	return {"id": id, "name": name, "kind": kind, "tier": tier, "specialty": spec,
		"x": x, "y": y, "border": border, "developed": developed, "owner": owner}


## Radial layout: seat centre, five rival seats and a holding each in a ring, border wilds
## between them (claimable now), and remote wilds farther out (uncharted until explored).
static func _layout(rng: RandomNumberGenerator) -> Array:
	var cx := C.PROVINCE_WIDTH * 0.5
	var cy := C.PROVINCE_HEIGHT * 0.5
	var out := []
	out.append(_s("seat", "Blauquell Abbey", "seat", 3, "vein", cx, cy, true, 2, "sect"))
	for i in 5:
		var a := 2.0 * PI * (float(i) / 5.0)
		var rx := cx + cos(a) * 380.0 + rng.randf_range(-20.0, 20.0)
		var ry := cy + sin(a) * 300.0 + rng.randf_range(-20.0, 20.0)
		out.append(_s("r%d_home" % i, RIVAL_SECTS[i]["short"] + " seat", "holding", 3, "mixed", rx, ry, true, 2, "r%d" % (i + 1)))
		var hx := cx + cos(a) * 470.0 + rng.randf_range(-20.0, 20.0)
		var hy := cy + sin(a) * 380.0 + rng.randf_range(-20.0, 20.0)
		out.append(_s("r%d_hold" % i, RIVAL_SECTS[i]["short"] + " holding", "holding", 2, "mixed", hx, hy, true, 1, "r%d" % (i + 1)))
	var wild_names := ["the Amber Vein", "the Saltmarsh", "Corvin Pass", "St. Alda's Well", "the Hollowmere", "Ravenford", "the Thornreach", "Greycross Mine"]
	var specs := ["vein", "herbs", "ore", "bounty", "mixed", "bounty", "ore", "herbs"]
	for i in 8:
		var a := 2.0 * PI * ((float(i) + 0.5) / 8.0)
		var wx := cx + cos(a) * 230.0 + rng.randf_range(-15.0, 15.0)
		var wy := cy + sin(a) * 175.0 + rng.randf_range(-15.0, 15.0)
		out.append(_s("wild_%d" % i, wild_names[i], "wild", (i % 3) + 1, specs[i], wx, wy, true, 0, ""))
	var remote := ["the Murkwater Fen", "Ostermark Ford", "the Duskreach", "the Weeping Downs"]
	var rspecs := ["vein", "herbs", "ore", "bounty"]
	for i in 4:
		var a := 2.0 * PI * ((float(i) + 0.25) / 4.0)
		var wx := cx + cos(a) * 500.0 + rng.randf_range(-20.0, 20.0)
		var wy := cy + sin(a) * 430.0 + rng.randf_range(-20.0, 20.0)
		out.append(_s("remote_%d" % i, remote[i], "wild", (i % 2) + 2, rspecs[i], wx, wy, false, 0, ""))
	return out


static func _make_rivals() -> Dictionary:
	var rivals := {}
	for i in 5:
		rivals["r%d" % (i + 1)] = {
			"id": "r%d" % (i + 1),
			"name": RIVAL_SECTS[i]["full"],
			"aim": RIVAL_SECTS[i]["aim"],
			"home": "r%d_home" % i,
			"owned": ["r%d_home" % i, "r%d_hold" % i],
			"power": 1.0,
			"stance": 0.0,
			"prestige": 0.0,
		}
	return rivals


## The yield-points a site delivers to its owner this year, split by kind. Only sect-owned,
## developed sites feed the sect's economy; a site's integrity (damaged by raids) scales it.
static func site_yields(site: Dictionary) -> Dictionary:
	var active: bool = site["owner"] == "sect"
	var lvl: int = int(site["developed"]) if active else 0
	var integ := clampf(float(site.get("integrity", 1.0)), 0.0, 1.0)
	var p := float(site["tier"]) * float(lvl) * integ
	var y := {"rent": 0.0, "herbs": 0.0, "ore": 0.0, "mission": 0.0}
	y["rent"] = p * C.PROVINCE_RENT * 0.5
	y["mission"] = p
	y["herbs"] = p * C.PROVINCE_HERB_PER_YIELD
	y["ore"] = p * C.PROVINCE_ORE_PER_YIELD
	match site.get("specialty", "mixed"):
		"vein":
			y["rent"] *= 2.0
		"herbs":
			y["herbs"] *= 3.0
			y["rent"] *= 0.6
		"ore":
			y["ore"] *= 3.0
			y["rent"] *= 0.6
		"bounty":
			y["mission"] *= 2.0
	return y


## Aggregate the yields of every sect-owned developed site, and list them.
static func territory(state: Dictionary) -> Dictionary:
	var prov: Dictionary = state["province"]
	var rent := 0.0
	var herbs := 0.0
	var ore := 0.0
	var mission := 0.0
	var owned := []
	for sid in prov["sites"]:
		var site: Dictionary = prov["sites"][sid]
		if site["owner"] == "sect" and int(site["developed"]) > 0:
			var y := site_yields(site)
			rent += y["rent"]
			herbs += y["herbs"]
			ore += y["ore"]
			mission += y["mission"]
			owned.append(sid)
	owned.sort()
	return {"rent": rent, "herbs": herbs, "ore": ore, "mission": mission, "owned": owned}


## How far owned territory lifts the mission cap. A sect with no holdings returns 1.0.
static func mission_cap_mult(state: Dictionary) -> float:
	return 1.0 + territory(state)["mission"] * C.PROVINCE_MISSION_PER_YIELD


## Stones to claim a wild (developed 0 -> 1) or deepen a holding (developed n -> n+1).
static func dev_cost(site: Dictionary) -> float:
	var lvl: int = int(site["developed"])
	var base: float = C.PROVINCE_DEV_BASE + C.PROVINCE_DEV_TIER * (site["tier"] - 1)
	return base * (1.0 + C.PROVINCE_DEV_STEP * float(lvl))


## Sites the player may develop this year: border wilds to claim, and owned holdings to
## deepen. Remote wilds need exploration (milestone 2).
static func developable(state: Dictionary) -> Array:
	var prov: Dictionary = state["province"]
	var out := []
	for sid in prov["sites"]:
		var site: Dictionary = prov["sites"][sid]
		if not site["border"]:
			continue
		if site["owner"] == "" or site["owner"] == "sect":
			out.append(sid)
	out.sort()
	return out


## Apply the player's chosen developments. Claims unowned border wilds for the sect and
## deepens owned holdings, as far as the treasury stretches. Each site is developed at most
## once a year; unknown sites, rival ground and remote wilds are skipped. Returns the events
## and the total spent; the spent sum is booked as a ledger expense by the caller, so this
## does not touch the treasury itself.
static func develop(state: Dictionary, claims: Array) -> Dictionary:
	var prov: Dictionary = state["province"]
	var events := []
	var spent := 0.0
	var can: Array = developable(state)
	for sid in claims:
		if sid not in can:
			continue
		can.erase(sid)
		var site: Dictionary = prov["sites"][sid]
		var claiming: bool = site["owner"] == ""
		var cost: float = dev_cost(site)
		if state["treasury"] - spent < cost:
			continue
		if claiming:
			site["owner"] = "sect"
			site["kind"] = "holding"
			site["developed"] = 1
			events.append("Broke ground at %s for %d stones; it now yields rent and work to the sect." % [site["name"], int(cost)])
		else:
			site["developed"] = int(site["developed"]) + 1
			events.append("Deepened %s to level %d for %d stones; its rent and work grow." % [site["name"], int(site["developed"]), int(cost)])
		site["integrity"] = 1.0
		spent += cost
	return {"events": events, "spent": spent}


## Border wilds worth an expedition: unclaimed, undeveloped, and not already a find.
## Remote wilds stay out of reach until charted; owned or claimed sites are already known.
static func explorable(state: Dictionary) -> Array:
	var prov: Dictionary = state["province"]
	var out := []
	for sid in prov["sites"]:
		var site: Dictionary = prov["sites"][sid]
		if not site["border"]:
			continue
		if site["owner"] != "" or int(site["developed"]) > 0:
			continue
		if site.get("found", false):
			continue
		out.append(sid)
	out.sort()
	return out


## Remote wilds still hidden from the map (border false), for exploration to reveal.
static func _uncharted_remotes(prov: Dictionary) -> Array:
	var out := []
	for sid in prov["sites"]:
		var site: Dictionary = prov["sites"][sid]
		if not site["border"] and site["owner"] == "" and int(site["developed"]) == 0:
			out.append(sid)
	out.sort()
	return out


## A fresh resource site uncovered by exploring: a claimable wild placed near the
## expedition's origin, with a seeded name, tier and specialty.
static func _new_find(prov: Dictionary, rng: RandomNumberGenerator, from_sid: String) -> Dictionary:
	var names := ["a buried spirit vein", "an abandoned herb garden", "an exposed ore lode", "a ruined watchtower", "a spirit-washed grove", "a collapsed mine adit", "a salt pan", "a beast-haunted fen", "an old battle-mound", "a jade spring"]
	var specs := ["vein", "herbs", "ore", "bounty", "mixed"]
	var spec: String = specs[rng.randi_range(0, specs.size() - 1)]
	var tier := rng.randi_range(1, 2)
	var id := "find_1"
	var n := 1
	while prov["sites"].has(id):
		n += 1
		id = "find_%d" % n
	var base: Dictionary = prov["sites"][from_sid]
	var site := {
		"id": id,
		"name": names[rng.randi_range(0, names.size() - 1)],
		"kind": "wild",
		"tier": tier,
		"specialty": spec,
		"x": float(base["x"]) + rng.randf_range(-40.0, 40.0),
		"y": float(base["y"]) + rng.randf_range(-40.0, 40.0),
		"border": true,
		"developed": 0,
		"owner": "",
		"found": true,
		"integrity": 1.0,
	}
	return {"id": id, "name": site["name"], "specialty": spec, "tier": tier, "site": site}


## How dangerous a wild is, as an index into C.DANGER_LABEL: its tier, one worse for a bounty
## site, where the beasts are the work.
static func danger(site: Dictionary) -> int:
	var level := int(site["tier"]) + (1 if site.get("specialty", "") == "bounty" else 0)
	return clampi(level, 1, C.DANGER_LABEL.size() - 1)


## The danger's weight against the party's strength, from 0 towards 1.
static func peril(site: Dictionary, strength: float) -> float:
	var weight: float = C.DANGER_WEIGHT[danger(site)]
	return weight / (weight + maxf(0.01, strength))


static func _find_chance(p: float, orders: String) -> float:
	return (C.EXPEDITION_FIND_BASE - C.EXPEDITION_FIND_PERIL * p) * C.EXPEDITION_ORDERS[orders]["find"]


static func _harm_chance(p: float, orders: String, leads: bool) -> float:
	return C.EXPEDITION_HARM * p * C.EXPEDITION_ORDERS[orders]["harm"] * (C.EXPEDITION_LEADER_HARM if leads else 1.0)


## Disciples of a realm fit to travel.
static func _fit(state: Dictionary, realm: int) -> Array:
	return state["disciples"].filter(func(d): return d["realm"] == realm and d["injured"] == 0)


## How many expeditions the sect can man this year with the chosen party.
static func parties_available(state: Dictionary, party: String) -> int:
	var realms: Array = C.EXPEDITION_PARTIES[party]["realms"]
	var most := 1000000
	for r in C.REALMS.size():
		if realms.count(r) > 0:
			most = mini(most, _fit(state, r).size() / realms.count(r))
	return most


## The odds the player sees before sending a party: the chance of a find, of anyone being
## hurt (wounded or killed), and of at least one death. Reckoned for a party of average strength from
## those fit to travel, since nobody knows yet who will go. Draws no chance of its own.
static func expedition_odds(state: Dictionary, sid: String, party: String, orders: String) -> Dictionary:
	var strength := 0.0
	for r in C.EXPEDITION_PARTIES[party]["realms"]:
		var fit := _fit(state, r)
		var sum := 0.0
		for d in fit:
			sum += NewGame.power_of(d["realm"], d["stage"])
		strength += sum / fit.size() if fit.size() > 0 else NewGame.power_of(r, 0)
	var p := peril(state["province"]["sites"][sid], strength)
	var unhurt := 1.0
	var no_death := 1.0
	for i in C.EXPEDITION_PARTIES[party]["realms"].size():
		var harm := _harm_chance(p, orders, i == 0)
		unhurt *= 1.0 - harm
		no_death *= 1.0 - harm * C.EXPEDITION_DEATH_SHARE * p
	return {"find": _find_chance(p, orders), "harm": 1.0 - unhurt, "death": 1.0 - no_death}


## Draw a party by lot from those fit to travel, strongest first. `away` holds the ids already
## sent this year. Returns an empty list if the sect can't fill it.
static func _muster(state: Dictionary, party: String, away: Dictionary, rng: RandomNumberGenerator) -> Array:
	var members := []
	var realms: Array = C.EXPEDITION_PARTIES[party]["realms"]
	var pools := {}
	for r in realms:
		if not pools.has(r):
			pools[r] = _fit(state, r).filter(func(d): return not away.has(d["id"]))
			if pools[r].size() < realms.count(r):
				return []
	for r in realms:
		members.append(pools[r].pop_at(rng.randi_range(0, pools[r].size() - 1)))
	members.sort_custom(func(a, b):
		var pa := NewGame.power_of(a["realm"], a["stage"])
		var pb := NewGame.power_of(b["realm"], b["stage"])
		return pa > pb if pa != pb else a["id"] < b["id"])
	for d in members:
		away[d["id"]] = true
	return members


## Settle who is hurt on one expedition. The dead leave the sect at once, with their points,
## and every disciple of their realm takes it badly.
static func _casualties(state: Dictionary, members: Array, p: float, orders: String, rng: RandomNumberGenerator) -> Dictionary:
	var dead := []
	var hurt := []
	for i in members.size():
		var d: Dictionary = members[i]
		if rng.randf() >= _harm_chance(p, orders, i == 0):
			continue
		if rng.randf() < C.EXPEDITION_DEATH_SHARE * p:
			dead.append(d)
		else:
			d["injured"] = rng.randi_range(C.EXPEDITION_INJURY_YEARS[0], C.EXPEDITION_INJURY_YEARS[1])
			hurt.append(d)
	for d in dead:
		state["disciples"].erase(d)
		state["cp_outstanding"] -= d["cp"]
		for other in state["disciples"]:
			if other["realm"] == d["realm"]:
				other["sat"] = maxf(0.0, other["sat"] - C.EXPEDITION_DEATH_MOOD)
	return {"dead": dead, "hurt": hurt}


static func _names(people: Array) -> String:
	var names := people.map(func(d): return d["name"])
	if names.size() < 2:
		return "".join(names)
	return ", ".join(names.slice(0, -1)) + " and " + names[-1]


## Send disciples into unclaimed border wilds. Each expedition costs stones; on a success it
## charts a hidden remote wild (bringing it within reach) or uncovers a new resource site
## the sect can claim. New sites are appended to province["sites"] and logged in
## province["finds"]. Each wild takes at most one expedition a year. `committed` is what the
## year's development already spent from the treasury, so the two together never exceed it.
## The spent sum is booked as a ledger expense by the caller, so this does not touch the
## treasury itself.
##
## `party` and `orders` are keys of C.EXPEDITION_PARTIES and C.EXPEDITION_ORDERS and hold for
## every expedition of the year. Nobody goes out twice in a year, and a party that can't be
## filled stays home and costs nothing. A find needs someone to come back and tell of it.
static func explore(state: Dictionary, targets: Array, committed := 0.0, party: String = C.EXPEDITION_PARTY_DEFAULT, orders: String = C.EXPEDITION_ORDERS_DEFAULT) -> Dictionary:
	var prov: Dictionary = state["province"]
	var rng: RandomNumberGenerator = state["rng"]
	var events := []
	var spent := 0.0
	var finds := []
	var revealed := []
	var dead := []
	var hurt := []
	var away := {}
	var can: Array = explorable(state)
	var sorted: Array = targets.duplicate()
	sorted.sort()
	for sid in sorted:
		if sid not in can:
			continue
		can.erase(sid)
		var cost: float = C.EXPEDITION_PARTIES[party]["cost"]
		if state["treasury"] - committed - spent < cost:
			continue
		var site: Dictionary = prov["sites"][sid]
		var members := _muster(state, party, away, rng)
		if members.is_empty():
			events.append("No party could be raised for %s: too few disciples were fit to go." % site["name"])
			continue
		spent += cost
		var strength := 0.0
		for d in members:
			strength += NewGame.power_of(d["realm"], d["stage"])
		var p := peril(site, strength)
		var line := ""
		var toll := _casualties(state, members, p, orders, rng)
		var found: bool = rng.randf() < _find_chance(p, orders) and toll["dead"].size() < members.size()
		if found:
			var remotes := _uncharted_remotes(prov)
			if remotes.size() > 0 and rng.randf() < C.PROVINCE_REVEAL_SHARE:
				var target_id: String = remotes[rng.randi_range(0, remotes.size() - 1)]
				prov["sites"][target_id]["border"] = true
				revealed.append(target_id)
				line = "Pushing out of %s, %s charted %s; it now lies within reach." % [site["name"], _names(members), prov["sites"][target_id]["name"]]
			else:
				var find := _new_find(prov, rng, sid)
				prov["sites"][find["id"]] = find["site"]
				prov["finds"].append({"id": find["id"], "name": find["name"], "specialty": find["specialty"], "tier": find["tier"], "from": sid})
				finds.append(find["id"])
				line = "Exploring out from %s, %s uncovered %s, a %s site now open to claim." % [site["name"], _names(members), find["name"], find["specialty"]]
		else:
			line = "%s went into %s and found nothing." % [_names(members), site["name"]]
		if toll["dead"].size() > 0:
			line += " %s died there." % _names(toll["dead"])
		if toll["hurt"].size() > 0:
			line += " %s came back wounded." % _names(toll["hurt"])
		if found:
			for d in members:
				if d not in toll["dead"]:
					d["sat"] = minf(100.0, d["sat"] + C.EXPEDITION_FIND_MOOD)
		dead.append_array(toll["dead"])
		hurt.append_array(toll["hurt"])
		events.append(line)
	return {"events": events, "spent": spent, "finds": finds, "revealed": revealed, "dead": dead, "hurt": hurt}


## Each rival sect takes its turn once a year, pursuing its own aim: the raiders damage the
## sect's holdings, the developers and expansionists seize ground, the prestige-seekers build
## renown, and the courtly ones shift their stance toward the sect. Every choice and every
## draw of chance comes from state["rng"], so a campaign with rivals replays exactly. Rivals
## never touch the sect's treasury, so the ledger still ties out. sect_power is the sect's
## strength as the sect counts it, used to resolve raids. Returns the events and a tally of
## what the rivals did this year.
static func rivals_turn(state: Dictionary, sect_power: float) -> Dictionary:
	var prov: Dictionary = state["province"]
	var rng: RandomNumberGenerator = state["rng"]
	var events := []
	var raided := 0
	var seized := 0
	var claimed := 0
	for rid in _rival_ids(prov):
		var r: Dictionary = prov["rivals"].get(rid)
		if r == null:
			continue
		match r.get("aim", ""):
			"raid":
				var rc: int = _rival_raid(prov, r, sect_power, events, rng)
				if rc >= 1:
					raided += 1
				if rc == 2:
					seized += 1
			"develop":
				_rival_develop(prov, r, events, rng)
			"prestige":
				_rival_prestige(prov, r, events, rng)
			"expand":
				claimed += _rival_expand(prov, r, events, rng)
			"court":
				_rival_court(prov, r, events, rng)
	return {"events": events, "raided": raided, "seized": seized, "claimed": claimed}


## Rival ids in a fixed order, so a year resolves the same way every time.
static func _rival_ids(prov: Dictionary) -> Array:
	var out := []
	for rid in prov["rivals"]:
		out.append(rid)
	out.sort()
	return out


## The developed holdings the sect holds, cheapest to hit. The seat is included but never
## seized.
static func _sect_holdings(prov: Dictionary) -> Array:
	var out := []
	for sid in prov["sites"]:
		var site: Dictionary = prov["sites"][sid]
		if site["owner"] == "sect" and int(site.get("developed", 0)) > 0:
			out.append(sid)
	out.sort()
	return out


## The raiders (e.g. Klingenbrueder, Brothers of the Bare Blade) strike a sect holding and damage its integrity, so it
## yields less next year. A holding driven to ruin can be seized outright. The sect's share of
## the combined power blunts the blow.
static func _rival_raid(prov: Dictionary, r: Dictionary, sect_power: float, events: Array, rng: RandomNumberGenerator) -> int:
	var holdings := _sect_holdings(prov)
	if holdings.is_empty():
		return 0
	var sid: String = holdings[rng.randi_range(0, holdings.size() - 1)]
	var site: Dictionary = prov["sites"][sid]
	var power: float = float(r.get("power", 1.0))
	var defense: float = sect_power / maxf(1.0, sect_power + power)
	var dmg: float = C.RIVAL_RAID_DMG * (1.0 - C.RIVAL_RAID_DEFENSE * defense)
	dmg = clampf(dmg, 0.05, C.RIVAL_RAID_DMG)
	var integ: float = maxf(0.0, float(site.get("integrity", 1.0)) - dmg)
	if sid == "seat":
		integ = maxf(integ, 0.2)   # the fortified capital can be bloodied but not broken
	if integ <= C.RIVAL_RAID_SEIZE and sid != "seat":
		site["owner"] = r["id"]
		site["kind"] = "holding"
		site["developed"] = maxi(1, int(site.get("developed", 0)))
		site["integrity"] = 0.5
		var owned := Array(r.get("owned", []))
		if sid not in owned:
			owned.append(sid)
			r["owned"] = owned
		r["power"] = power * (1.0 + C.RIVAL_DEVELOP_GAIN)
		events.append("%s overran %s; the sect lost the holding." % [r["name"], site["name"]])
		return 2
	site["integrity"] = integ
	r["power"] = power * (1.0 + C.RIVAL_DEVELOP_GAIN * 0.5)
	events.append("%s raided %s; its integrity falls to %d%%." % [r["name"], site["name"], int(integ * 100.0)])
	return 1


## The developers (e.g. Silberkessel Guild-Abbey) deepen one of their own holdings, growing richer
## and stronger without taking new ground.
static func _rival_develop(prov: Dictionary, r: Dictionary, events: Array, rng: RandomNumberGenerator) -> void:
	var owned := _rival_holdings(prov, r["id"])
	if owned.is_empty():
		return
	var sid: String = owned[rng.randi_range(0, owned.size() - 1)]
	var site: Dictionary = prov["sites"][sid]
	site["developed"] = int(site.get("developed", 0)) + 1
	site["integrity"] = 1.0
	r["power"] = float(r.get("power", 1.0)) * (1.0 + C.RIVAL_DEVELOP_GAIN)
	if rng.randf() < C.RIVAL_QUIET_CHANCE:
		events.append("%s deepened %s; its rents and work grow." % [r["name"], site["name"]])


## The prestige-seekers (e.g. the Prince-Bishopric of Goldenstein) build renown and the influence it buys. They
## take no ground this year, but their growing name draws strength.
static func _rival_prestige(prov: Dictionary, r: Dictionary, events: Array, rng: RandomNumberGenerator) -> void:
	r["prestige"] = float(r.get("prestige", 0.0)) + C.RIVAL_PRESTIGE_GAIN * rng.randf_range(0.6, 1.4)
	r["power"] = float(r.get("power", 1.0)) * (1.0 + C.RIVAL_DEVELOP_GAIN * 0.5)
	if rng.randf() < C.RIVAL_QUIET_CHANCE:
		events.append("%s's renown spreads through the province." % r["name"])


## The expansionists (e.g. Stillwasser Priory) seize an unclaimed border wild within reach,
## planting a holding there and racing the sect for the frontier.
static func _rival_expand(prov: Dictionary, r: Dictionary, events: Array, rng: RandomNumberGenerator) -> int:
	var wilds := []
	for sid in prov["sites"]:
		var site: Dictionary = prov["sites"][sid]
		if site["border"] and site["owner"] == "" and int(site.get("developed", 0)) == 0:
			wilds.append(sid)
	wilds.sort()
	if wilds.is_empty():
		return 0
	var sid: String = wilds[rng.randi_range(0, wilds.size() - 1)]
	var site: Dictionary = prov["sites"][sid]
	site["owner"] = r["id"]
	site["kind"] = "holding"
	site["developed"] = 1
	site["integrity"] = 1.0
	var owned := Array(r.get("owned", []))
	if sid not in owned:
		owned.append(sid)
		r["owned"] = owned
	r["power"] = float(r.get("power", 1.0)) * (1.0 + C.RIVAL_DEVELOP_GAIN)
	events.append("%s claimed %s and planted a holding there." % [r["name"], site["name"]])
	return 1


## The courtly ones (e.g. Falkenrath Hall) work the hall of princes: their stance toward the
## sect warms or cools. A warm stance keeps their envoys friendly; a cold one leaves them
## ready to side against the sect. This sets the ground for later diplomacy.
static func _rival_court(prov: Dictionary, r: Dictionary, events: Array, rng: RandomNumberGenerator) -> void:
	var stance: float = clampf(float(r.get("stance", 0.0)) + rng.randf_range(-0.15, 0.2), -1.0, 1.0)
	r["stance"] = stance
	# A sect strong enough to be worth courting nudges them warmer.
	if rng.randf() < C.RIVAL_QUIET_CHANCE:
		events.append("%s's envoys grow %s with the sect." % [r["name"], "warmer" if stance >= 0.0 else "colder"])


## A rival's developed holdings, for developing or raiding.
static func _rival_holdings(prov: Dictionary, rival_id: String) -> Array:
	var out := []
	for sid in prov["sites"]:
		var site: Dictionary = prov["sites"][sid]
		if site["owner"] == rival_id and int(site.get("developed", 0)) > 0:
			out.append(sid)
	out.sort()
	return out


## Names of the sites a rival owns, for the map and reports.
static func rival_owned_ids(state: Dictionary, rival_id: String) -> Array:
	var prov: Dictionary = state["province"]
	var out := []
	for sid in prov["sites"]:
		if prov["sites"][sid]["owner"] == rival_id:
			out.append(sid)
	out.sort()
	return out
