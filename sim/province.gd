extends RefCounted
## The province: the Margraviate of Nebelmark. A map of named sites -- the sect's seat,
## holdings it develops, wilds it can claim, and sites five rival sects own from the start.
## Owned territory raises the mission cap and feeds rent, herbs and ore into the economy,
## which is what lets a growing sect escape the debt spiral (the mission cap is otherwise
## fixed). Rival sects act on their own aims from milestone 3. Everything is plain
## Dictionaries and Arrays, so the province saves as JSON and a seed replays exactly.

const C := preload("res://sim/config.gd")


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
	return {"sites": sites, "rivals": _make_rivals(rng), "finds": []}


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
	var rnames := ["the Crimson March", "the Silver Compact", "the Pale Choir", "the Iron Covenant", "the Gilded See"]
	for i in 5:
		var a := 2.0 * PI * (float(i) / 5.0)
		var rx := cx + cos(a) * 380.0 + rng.randf_range(-20.0, 20.0)
		var ry := cy + sin(a) * 300.0 + rng.randf_range(-20.0, 20.0)
		out.append(_s("r%d_home" % i, rnames[i] + " seat", "holding", 3, "mixed", rx, ry, true, 2, "r%d" % (i + 1)))
		var hx := cx + cos(a) * 470.0 + rng.randf_range(-20.0, 20.0)
		var hy := cy + sin(a) * 380.0 + rng.randf_range(-20.0, 20.0)
		out.append(_s("r%d_hold" % i, rnames[i] + " holding", "holding", 2, "mixed", hx, hy, true, 1, "r%d" % (i + 1)))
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


static func _make_rivals(rng: RandomNumberGenerator) -> Dictionary:
	var rnames := ["the Crimson March", "the Silver Compact", "the Pale Choir", "the Iron Covenant", "the Gilded See"]
	var raims := ["raid", "develop", "prestige", "expand", "court"]
	var rivals := {}
	for i in 5:
		rivals["r%d" % (i + 1)] = {
			"id": "r%d" % (i + 1),
			"name": rnames[i],
			"aim": raims[i],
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
## deepens owned holdings, charging the treasury. Returns the events and the total spent;
## the spent sum is booked as a ledger expense by the caller, so this does not touch the
## treasury itself.
static func develop(state: Dictionary, claims: Array) -> Dictionary:
	var prov: Dictionary = state["province"]
	var events := []
	var spent := 0.0
	for sid in claims:
		var site: Dictionary = prov["sites"].get(sid)
		if site == null or not site["border"]:
			continue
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


## Names of the sites a rival owns, for the map and reports.
static func rival_owned_ids(state: Dictionary, rival_id: String) -> Array:
	var prov: Dictionary = state["province"]
	var out := []
	for sid in prov["sites"]:
		if prov["sites"][sid]["owner"] == rival_id:
			out.append(sid)
	out.sort()
	return out