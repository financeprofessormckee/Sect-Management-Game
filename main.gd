extends Control
## Minimal screens over the headless simulation: the yearly report, the budget screen and
## the sect roster. The screens only read the state and the last report, and only write a
## policy Dictionary; every rule lives in res://sim/.

const Save := preload("res://sim/save.gd")
const Sim := preload("res://sim/simulation.gd")
const C := preload("res://sim/config.gd")
const Econ := preload("res://sim/economy.gd")
const Names := preload("res://sim/names.gd")
const Province := preload("res://sim/province.gd")

## Where saved games are kept. Scripts that open this screen set it to "", so that they neither
## read nor overwrite the saves of whoever runs them.
static var save_dir := "user://saves"

var state: Dictionary
var policy: Dictionary

var notice: Label
var saves_grid: GridContainer
var ask: ConfirmationDialog
var on_yes := Callable()

var header: Label
var tabs: TabContainer
var summary_text: RichTextLabel
var ledger_text: RichTextLabel
var ledger_button: Button
var roster: Tree
var budget_box: VBoxContainer
var projection: Label
var inputs := {}
var stipend_costs: Array[Label] = []
var map_view
var owned_tree: Tree
var frontier_box: VBoxContainer
var province_header: Label
var claim_boxes := {}
var explore_box: VBoxContainer
var explore_boxes := {}
var rivals_tree: Tree


func _ready() -> void:
	var problem := ""
	var saved := {"error": "none"}
	if save_dir != "" and Save.exists(save_dir, Save.AUTO):
		saved = Save.read(save_dir, Save.AUTO)
		if saved["error"] != "":
			problem = "Your last game could not be opened, so this is a new one. %s The file is kept beside the other saves." % saved["error"]
			Save.set_aside(save_dir, Save.AUTO)
	if saved["error"] == "":
		_show_game(saved["state"], saved["policy"])
		_say("Your game goes on from the start of year %d." % state["year"])
	else:
		_start_new()
		_say(problem)


func _start_new() -> void:
	var fresh := Sim.new_game(int(Time.get_unix_time_from_system()) % 100000)
	_show_game(fresh, Sim.default_policy(fresh))


## Puts a game on the screens, which are built afresh so that nothing of the last one stays.
func _show_game(s: Dictionary, p: Dictionary) -> void:
	state = s
	policy = p
	for c in get_children():
		remove_child(c)
		c.queue_free()
	inputs.clear()
	stipend_costs.clear()
	claim_boxes.clear()
	explore_boxes.clear()
	_build()
	_refresh()


func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	var bar := HBoxContainer.new()
	root.add_child(bar)
	header = Label.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(header)
	var end := Button.new()
	end.text = "End the year"
	end.pressed.connect(end_year)
	bar.add_child(end)
	notice = Label.new()
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
	notice.visible = false
	root.add_child(notice)
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(tabs)
	_build_report()
	_build_budget()
	_build_roster()
	_build_province()
	_build_saves()


func _build_report() -> void:
	var box := VBoxContainer.new()
	box.name = "Yearly report"
	tabs.add_child(box)
	summary_text = RichTextLabel.new()
	summary_text.bbcode_enabled = true
	summary_text.fit_content = true
	box.add_child(summary_text)
	ledger_button = Button.new()
	ledger_button.text = "Show the full ledger"
	ledger_button.toggle_mode = true
	ledger_button.toggled.connect(func(on): ledger_text.visible = on; ledger_button.text = "Hide the full ledger" if on else "Show the full ledger")
	box.add_child(ledger_button)
	ledger_text = RichTextLabel.new()
	ledger_text.bbcode_enabled = true
	ledger_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ledger_text.visible = false
	box.add_child(ledger_text)


func _build_budget() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Budget"
	tabs.add_child(scroll)
	budget_box = VBoxContainer.new()
	budget_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(budget_box)
	projection = Label.new()
	budget_box.add_child(projection)

	var halls := _grid("Hall budgets for the year (spirit stones)", 4)
	for t in ["Hall", "Elder", "Asked for", "Grant"]:
		halls.add_child(_bold(t))
	for hall in C.HALLS:
		halls.add_child(_label(C.HALL_NAMES[hall]))
		halls.add_child(_label(state["elders"][hall]["name"]))
		var asked := _label("")
		asked.name = "asked_" + hall
		halls.add_child(asked)
		halls.add_child(_spin("budget_" + hall, 0, 5000, 10))

	var cult := _grid("Cultivation stipends (stones per disciple per year; absorbed stones leave circulation)", 4)
	for t in ["Realm", "Full ration", "Stipend", "Yearly cost"]:
		cult.add_child(_bold(t))
	for r in C.REALMS.size():
		cult.add_child(_label("%s (%s)" % [C.REALMS[r], C.REALM_XIANXIA[r]]))
		cult.add_child(_label(str(C.RATION[r])))
		cult.add_child(_spin("stipend_%d" % r, 0, 2000, 1))
		var cost := _label("")
		stipend_costs.append(cost)
		cult.add_child(cost)

	var pts := _grid("Contribution points (official rate %d points to the stone)" % int(C.OFFICIAL_RATE), 2)
	pts.add_child(_label("Reward per unit of work, each quarter"))
	pts.add_child(_spin("reward", 0, 100, 0.5))
	pts.add_child(_label("Dues per unit, each quarter"))
	pts.add_child(_spin("dues", 0, 100, 0.5))
	pts.add_child(_label("Stones spent restocking the Treasure Pavilion"))
	pts.add_child(_spin("restock", 0, 5000, 10))

	var people := _grid("Recruitment and breakthroughs", 2)
	people.add_child(_label("Recruits this year"))
	people.add_child(_spin("recruits", 0, 200, 1))
	people.add_child(_label("Noble share of recruits (%)"))
	people.add_child(_spin("noble_quota", 0, 100, 5))
	people.add_child(_label("Breakthrough sponsorship goes to"))
	var promo := OptionButton.new()
	promo.add_item("the most talented (merit)")
	promo.add_item("noble scions first (favour)")
	promo.item_selected.connect(func(_i): _read_inputs())
	inputs["promotion"] = promo
	people.add_child(promo)
	for r in 4:
		people.add_child(_label("Sponsored attempts into %s (%d stones each)" % [C.REALMS[r + 1], C.SPONSOR_COST[r]]))
		people.add_child(_spin("sponsor_%d" % r, 0, 50, 1))

	var money := _grid("Audits and debt", 2)
	for hall in C.HALLS:
		var cb := CheckBox.new()
		cb.text = "Audit the %s (catches padding, costs goodwill)" % C.HALL_NAMES[hall]
		cb.toggled.connect(func(_on): _read_inputs())
		inputs["audit_" + hall] = cb
		money.add_child(cb)
		money.add_child(Control.new())
	money.add_child(_label("Borrow from the %s at %d%%" % [Names.LENDER, int(C.LOAN_RATE * 100)]))
	money.add_child(_spin("borrow", 0, 20000, 100))
	money.add_child(_label("Repay loans"))
	money.add_child(_spin("repay", 0, 50000, 100))


func _build_roster() -> void:
	roster = Tree.new()
	roster.name = "Roster"
	roster.columns = 7
	roster.column_titles_visible = true
	roster.hide_root = true
	var titles := ["Name", "Realm", "Age", "Talent", "House", "Points", "Mood"]
	for i in titles.size():
		roster.set_column_title(i, titles[i])
	roster.set_column_expand_ratio(0, 3)
	roster.set_column_expand_ratio(1, 3)
	tabs.add_child(roster)


func _build_province() -> void:
	var page := HBoxContainer.new()
	page.name = "Province"
	tabs.add_child(page)
	map_view = ProvinceMapView.new()
	map_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_view.custom_minimum_size = Vector2(540, 380)
	map_view.resized.connect(func(): map_view.queue_redraw())
	page.add_child(map_view)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(320, 0)
	page.add_child(scroll)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 6)
	scroll.add_child(side)
	province_header = Label.new()
	province_header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(province_header)
	side.add_child(HSeparator.new())
	side.add_child(_bold("Holdings of the Abbey"))
	owned_tree = Tree.new()
	owned_tree.columns = 4
	owned_tree.column_titles_visible = true
	owned_tree.custom_minimum_size = Vector2(0, 120)
	owned_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for i in 4:
		owned_tree.set_column_title(i, ["Site", "Rent", "Herb", "Ore"][i])
	side.add_child(owned_tree)
	side.add_child(HSeparator.new())
	side.add_child(_bold("The frontier — develop to claim territory"))
	var note := Label.new()
	note.text = "A new holding raises the mission cap and pays rent, herbs and ore to the sect. Remote wilds stay uncharted until they are explored."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(note)
	frontier_box = VBoxContainer.new()
	side.add_child(frontier_box)
	side.add_child(HSeparator.new())
	side.add_child(_bold("Exploration — send disciples into the wilds"))
	var enote := Label.new()
	enote.text = "An expedition into an unclaimed border wild charts a hidden remote wild or uncovers a new resource site to claim. Remote wilds stay hidden until explored."
	enote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(enote)
	explore_box = VBoxContainer.new()
	side.add_child(explore_box)
	side.add_child(HSeparator.new())
	side.add_child(_bold("Rival sects"))
	var rnote := Label.new()
	rnote.text = "Five rival sects pursue their own aims each year: they raid your holdings, seize wilds, deepen their ground, build renown, and court the province."
	rnote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rnote.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	side.add_child(rnote)
	rivals_tree = Tree.new()
	rivals_tree.columns = 4
	rivals_tree.column_titles_visible = true
	for i in 4:
		rivals_tree.set_column_title(i, ["Sect", "Aim", "Power", "Renown"][i])
	rivals_tree.custom_minimum_size = Vector2(0, 160)
	rivals_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(rivals_tree)


func _build_saves() -> void:
	var box := VBoxContainer.new()
	box.name = "Saved games"
	box.add_theme_constant_override("separation", 12)
	tabs.add_child(box)
	box.add_child(_label("The game saves itself at the end of every year and goes on from there when you open it again. Budget changes made since then are kept only if you save to a slot."))
	saves_grid = GridContainer.new()
	saves_grid.columns = 4
	saves_grid.add_theme_constant_override("h_separation", 16)
	box.add_child(saves_grid)
	var where := "Saves stay on this computer."
	if OS.has_feature("web"):
		where = "Saves stay in this browser. Clearing its data for this site deletes them."
		if not OS.is_userfs_persistent():
			where = "This browser does not let the game keep saves, so they are gone once you close the tab. A private window often does this."
	box.add_child(_label(where))
	var fresh := Button.new()
	fresh.text = "Start a new game"
	fresh.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	fresh.pressed.connect(func(): _confirm("Start a new game? " + _leaving(), "Start", new_game))
	box.add_child(fresh)
	ask = ConfirmationDialog.new()
	ask.title = "Are you sure?"
	ask.dialog_autowrap = true
	ask.confirmed.connect(func(): on_yes.call_deferred())
	add_child(ask)


func _refresh_saves() -> void:
	for c in saves_grid.get_children():
		saves_grid.remove_child(c)
		c.queue_free()
	if save_dir == "":
		return
	for i in Save.SLOTS.size():
		var slot: String = Save.SLOTS[i]
		var used := Save.exists(save_dir, slot)
		var head := Save.read_heading(save_dir, slot) if used else {"error": ""}
		saves_grid.add_child(_bold("Slot %d" % (i + 1)))
		saves_grid.add_child(_label(_slot_text(head) if used else "Empty"))
		var keep := Button.new()
		keep.text = "Save to slot %d" % (i + 1)
		keep.pressed.connect(func():
			if used:
				_confirm("Replace the game in slot %d? It holds: %s" % [i + 1, _slot_text(head)], "Replace", save_to.bind(slot))
			else:
				save_to(slot))
		saves_grid.add_child(keep)
		var open := Button.new()
		open.text = "Load slot %d" % (i + 1)
		open.disabled = not used or head["error"] != ""
		open.pressed.connect(func(): _confirm("Load slot %d? %s" % [i + 1, _leaving()], "Load", load_from.bind(slot)))
		saves_grid.add_child(open)


func _slot_text(head: Dictionary) -> String:
	if head["error"] != "":
		return head["error"]
	return "Year %d, %d disciples, %d stones, debt %d%s. Saved %s." % [
		head["year"], head["disciples"], head["treasury"], head["debt"], ", voted out" if head["over"] else "", head["saved"]]


func _leaving() -> String:
	return "You leave the game you are playing, now in year %d. Save it to a slot first if you want to come back to it." % state["year"]


func _confirm(text: String, yes: String, then: Callable) -> void:
	on_yes = then
	ask.dialog_text = text
	ask.ok_button_text = yes
	ask.popup_centered(Vector2i(460, 0))


func _say(text: String) -> void:
	notice.text = text
	notice.visible = text != ""


func new_game() -> void:
	_start_new()
	_say(_keep(Save.AUTO))


func save_to(slot: String) -> void:
	var problem := _keep(slot)
	_say(problem if problem != "" else "Saved to slot %d." % (Save.SLOTS.find(slot) + 1))
	_refresh_saves()


func load_from(slot: String) -> void:
	var saved := Save.read(save_dir, slot)
	if saved["error"] != "":
		_say(saved["error"])
		return
	_show_game(saved["state"], saved["policy"])
	var problem := _keep(Save.AUTO)
	_say(problem if problem != "" else "Loaded slot %d." % (Save.SLOTS.find(slot) + 1))


## Saves the game on the screens, and returns "" or what went wrong.
func _keep(slot: String) -> String:
	if save_dir == "":
		return ""
	return Save.write(save_dir, slot, state, policy, Time.get_datetime_string_from_system(false, true))


## Paints the map and refreshes the holdings list and the develop checkboxes.
func _refresh_province() -> void:
	if map_view == null:
		return
	var prov: Dictionary = state["province"]
	var nodes := []
	for sid in prov["sites"]:
		var site: Dictionary = prov["sites"][sid]
		var col := _owner_color(site["owner"])
		nodes.append({"x": float(site["x"]), "y": float(site["y"]), "name": site["name"], "fill": col[0], "edge": col[1], "kind": site["kind"], "border": site["border"]})
	map_view.nodes = nodes
	map_view.queue_redraw()
	var t := Province.territory(state)
	province_header.text = "Mission cap ×%.2f   ·   Rent %d stones/yr   ·   %d holdings   ·   Treasury %d stones" % [
		Province.mission_cap_mult(state), roundi(t["rent"]), t["owned"].size(), roundi(state["treasury"])]
	owned_tree.clear()
	var root := owned_tree.create_item()
	var owned_sorted: Array = t["owned"].duplicate()
	owned_sorted.sort_custom(func(a, b): return prov["sites"][a]["name"] < prov["sites"][b]["name"])
	for sid in owned_sorted:
		var site: Dictionary = prov["sites"][sid]
		var y := Province.site_yields(site)
		var it := owned_tree.create_item(root)
		it.set_text(0, site["name"])
		it.set_text(1, str(roundi(y["rent"])))
		it.set_text(2, "%0.1f" % y["herbs"])
		it.set_text(3, "%0.1f" % y["ore"])
	# Rebuild the claim checkboxes to match what is developable this year.
	for c in frontier_box.get_children():
		c.queue_free()
	claim_boxes.clear()
	var dev := Province.developable(state)
	dev.sort_custom(func(a, b): return Province.dev_cost(prov["sites"][a]) < Province.dev_cost(prov["sites"][b]))
	for sid in dev:
		var site: Dictionary = prov["sites"][sid]
		var cb := CheckBox.new()
		var verb := "Claim" if site["owner"] == "" else "Deepen"
		cb.text = "%s %s — %d stones" % [verb, site["name"], roundi(Province.dev_cost(site))]
		cb.toggled.connect(func(on): _choose_site(explore_boxes, sid, on))
		cb.set_pressed_no_signal(sid in policy["claims"])
		claim_boxes[sid] = cb
		frontier_box.add_child(cb)
	if dev.size() == 0:
		frontier_box.add_child(_label("Nothing claimable here yet."))
	# Rebuild the exploration checkboxes to match what is explorable this year.
	for c in explore_box.get_children():
		c.queue_free()
	explore_boxes.clear()
	var exp: Array = Province.explorable(state)
	exp.sort_custom(func(a, b): return prov["sites"][a]["name"] < prov["sites"][b]["name"])
	for sid in exp:
		var site: Dictionary = prov["sites"][sid]
		var cb := CheckBox.new()
		cb.text = "%s — %d stones" % [site["name"], int(C.PROVINCE_EXPLORE_COST)]
		cb.toggled.connect(func(on): _choose_site(claim_boxes, sid, on))
		cb.set_pressed_no_signal(sid in policy["explore"])
		explore_boxes[sid] = cb
		explore_box.add_child(cb)
	if exp.size() == 0:
		explore_box.add_child(_label("Nothing left to explore here yet."))
	# Fill the rival sects table from their current standing.
	rivals_tree.clear()
	var rroot := rivals_tree.create_item()
	var rids := []
	for rid in prov["rivals"]:
		rids.append(rid)
	rids.sort()
	for rid in rids:
		var r: Dictionary = prov["rivals"][rid]
		var it := rivals_tree.create_item(rroot)
		it.set_text(0, r["name"])
		it.set_text(1, _aim_name(r.get("aim", "")))
		it.set_text(2, "%0.1f" % float(r.get("power", 1.0)))
		it.set_text(3, "%0.1f" % float(r.get("prestige", 0.0)))


## A wild is either claimed or explored in a year, so ticking one box clears its twin in `other`.
func _choose_site(other: Dictionary, sid: String, on: bool) -> void:
	if on and other.has(sid):
		other[sid].set_pressed_no_signal(false)
	_read_inputs()


## Fill and edge colour for a site, by who holds it.
func _owner_color(owner: String) -> Array:
	if owner == "sect":
		return [Color(0.55, 0.30, 0.12), Color(0.9, 0.75, 0.4)]
	match owner:
		"r1":
			return [Color(0.6, 0.15, 0.15), Color(0.9, 0.5, 0.5)]
		"r2":
			return [Color(0.33, 0.4, 0.46), Color(0.75, 0.8, 0.86)]
		"r3":
			return [Color(0.2, 0.42, 0.26), Color(0.6, 0.86, 0.66)]
		"r4":
			return [Color(0.3, 0.3, 0.36), Color(0.66, 0.66, 0.72)]
		"r5":
			return [Color(0.5, 0.4, 0.15), Color(0.9, 0.75, 0.45)]
	return [Color(0.29, 0.29, 0.32), Color(0.56, 0.56, 0.6)]


## Plain name for a rival's aim, for the rival sects table.
func _aim_name(aim: String) -> String:
	match aim:
		"raid": return "Raid"
		"develop": return "Develop"
		"prestige": return "Prestige"
		"expand": return "Expand"
		"court": return "Court"
	return aim


func _grid(title: String, cols: int) -> GridContainer:
	budget_box.add_child(HSeparator.new())
	budget_box.add_child(_bold(title))
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 16)
	budget_box.add_child(g)
	return g


func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	return l


func _bold(t: String) -> Label:
	var l := _label(t)
	l.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
	return l


func _spin(key: String, lo: float, hi: float, step: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.custom_minimum_size.x = 120
	s.value_changed.connect(func(_v): _read_inputs())
	inputs[key] = s
	return s


## Policy -> widgets.
func _write_inputs() -> void:
	for hall in C.HALLS:
		inputs["budget_" + hall].set_value_no_signal(policy["budgets"][hall])
		budget_box.find_child("asked_" + hall, true, false).text = str(int(state["requests"][hall]))
		inputs["audit_" + hall].set_pressed_no_signal(hall in policy["audits"])
	for r in C.REALMS.size():
		inputs["stipend_%d" % r].set_value_no_signal(policy["stipend"][r])
	for r in 4:
		inputs["sponsor_%d" % r].set_value_no_signal(policy["sponsor"][r])
	for k in ["reward", "dues", "restock", "recruits", "borrow", "repay"]:
		inputs[k].set_value_no_signal(policy[k])
	inputs["noble_quota"].set_value_no_signal(policy["noble_quota"] * 100.0)
	inputs["promotion"].select(1 if policy["promotion"] == "favor" else 0)
	_update_projection()


## Widgets -> policy.
func _read_inputs() -> void:
	for hall in C.HALLS:
		policy["budgets"][hall] = inputs["budget_" + hall].value
	for r in C.REALMS.size():
		policy["stipend"][r] = inputs["stipend_%d" % r].value
	for r in 4:
		policy["sponsor"][r] = int(inputs["sponsor_%d" % r].value)
	for k in ["reward", "dues", "restock", "borrow", "repay"]:
		policy[k] = inputs[k].value
	policy["recruits"] = int(inputs["recruits"].value)
	policy["noble_quota"] = inputs["noble_quota"].value / 100.0
	policy["promotion"] = "favor" if inputs["promotion"].selected == 1 else "merit"
	policy["audits"] = C.HALLS.filter(func(h): return inputs["audit_" + h].button_pressed)
	policy["claims"] = claim_boxes.keys().filter(func(sid): return sid in claim_boxes and claim_boxes[sid].button_pressed)
	policy["explore"] = explore_boxes.keys().filter(func(sid): return sid in explore_boxes and explore_boxes[sid].button_pressed)
	_update_projection()


func _update_projection() -> void:
	var spend := 0.0
	for hall in C.HALLS:
		spend += policy["budgets"][hall]
	var counts := [0, 0, 0, 0, 0]
	for d in state["disciples"]:
		counts[d["realm"]] += 1
	var stipends := 0.0
	for r in C.REALMS.size():
		var cost: float = counts[r] * policy["stipend"][r]
		stipends += cost
		stipend_costs[r].text = "x%d %s = %d stones" % [counts[r], "disciple" if counts[r] == 1 else "disciples", cost]
	var last: Dictionary = state["last_report"]
	var income: float = last.get("totals", {}).get("income", 0.0)
	var t := "Planned: halls %d, stipends %d, restock %d, recruits %d stones." % [spend, stipends, policy["restock"], policy["recruits"] * C.RECRUIT_COST]
	var claim_cost := 0.0
	for sid in policy["claims"]:
		claim_cost += Province.dev_cost(state["province"]["sites"][sid])
	if claim_cost > 0.0:
		t += "  Territory %d stones." % roundi(claim_cost)
	var explore_cost: float = policy["explore"].size() * C.PROVINCE_EXPLORE_COST
	if explore_cost > 0.0:
		t += "  Exploration %d stones." % int(explore_cost)
	if income > 0.0:
		t += "  Last year's income was %d before the %d%% imperial tithe." % [income, int(C.TITHE_RATE * 100)]
	projection.text = t


func end_year() -> void:
	if state["game_over"] != "":
		return
	_read_inputs()
	Sim.advance_year(state, policy)
	var next := Sim.default_policy(state)
	# Keep the player's own settings; refresh the budget lines to this year's requests only
	# where the player had simply granted what was asked.
	for hall in C.HALLS:
		next["budgets"][hall] = policy["budgets"][hall]
	for k in ["stipend", "sponsor", "reward", "dues", "recruits", "noble_quota", "promotion"]:
		next[k] = policy[k]
	policy = next
	_say(_keep(Save.AUTO))
	_refresh()
	tabs.current_tab = 0


func _refresh() -> void:
	header.text = "%s, %s   |   Year %d   |   Treasury %d stones   |   Debt %d   |   Points trade at %.1f to the stone   |   %d disciples" % [
		Names.SECT_NAME, Names.PROVINCE, state["year"], state["treasury"], Econ.debt(state), state["black_market_rate"], state["disciples"].size()]
	summary_text.text = report_text()
	ledger_text.text = _ledger_bbcode()
	_write_inputs()
	_fill_roster()
	_refresh_province()
	_refresh_saves()


func report_text() -> String:
	var rep: Dictionary = state["last_report"]
	var outer: String = state["elders"]["outer"]["name"]
	if not rep.has("summary"):
		return "[b]%s, Outer Affairs[/b]\n\nSect Master, the council chose you because nobody stronger would take the chair. The sect has %d disciples, %d spirit stones in the treasury and five elders who each know what you should do with them.\n\nSet the year's budgets, then end the year. I will report when it closes." % [outer, state["disciples"].size(), state["treasury"]]
	var t := "[b]Year %d report from %s, Outer Affairs[/b]\n\n" % [rep["year"], outer]
	for line in rep["summary"]:
		t += line + "\n\n"
	if rep["events"].size() > 0:
		t += "[b]Of note[/b]\n"
		for e in rep["events"]:
			t += "- " + e + "\n"
	if state["game_over"] != "":
		t += "\n[b]%s[/b]\n\nYou can start a new game on the Saved games tab.\n" % state["game_over"]
	return t


func _ledger_bbcode() -> String:
	var rep: Dictionary = state["last_report"]
	if not rep.has("income"):
		return ""
	var t := "[b]Income statement, year %d[/b]\n" % rep["year"]
	for k in rep["income"]:
		t += "  %s: %d\n" % [k, rep["income"][k]]
	t += "  [i]Total income: %d[/i]\n" % rep["totals"]["income"]
	for k in rep["expenses"]:
		t += "  %s: (%d)\n" % [k, rep["expenses"][k]]
	t += "  [i]Total expenses: (%d)[/i]\n  [b]Net: %d[/b]\n\n" % [rep["totals"]["expenses"], rep["net"]]
	t += "[b]Financing[/b]\n"
	for k in rep["financing"]:
		t += "  %s: %d\n" % [k, rep["financing"][k]]
	var bs: Dictionary = rep["balance"]
	t += "\n[b]Balance sheet[/b]\n"
	for k in bs["assets"]:
		t += "  %s: %d\n" % [k, bs["assets"][k]]
	t += "  [i]Total assets: %d[/i]\n" % bs["total_assets"]
	for k in bs["liabilities"]:
		t += "  %s: %d\n" % [k, bs["liabilities"][k]]
	t += "  [i]Total liabilities: %d[/i]\n  [b]Equity: %d[/b]\n\n" % [bs["total_liabilities"], bs["equity"]]
	t += "[b]Contribution points[/b]\n  Issued %d, dues collected %d, spent at the Pavilion %d. Black-market rate %.1f to the stone.\n" % [
		rep["cp"]["issued"], rep["cp"]["collected"], rep["pavilion"].get("cp_spent", 0.0), rep["black_market_rate"]]
	t += "  Stones absorbed by cultivation this year: %d\n\n" % rep["stones_absorbed"]
	t += "[b]Elder Council[/b]\n"
	for e in rep["elders"]:
		var note: Array = rep["elder_notes"][e["hall"]]
		t += "  %s (%s, %s, %s): satisfaction %d, compliance %d%%%s%s\n" % [
			e["name"], C.HALL_NAMES[e["hall"]], e["realm"], e["faction"], e["sat"], roundi(e["compliance"] * 100.0),
			", in seclusion %d more years" % e["seclusion"] if e["seclusion"] > 0 else "",
			"; " + ", ".join(note) if note.size() > 0 else ""]
	return t


func _fill_roster() -> void:
	roster.clear()
	var root := roster.create_item()
	var council := roster.create_item(root)
	council.set_text(0, "Elder Council")
	var m: Dictionary = state["master"]
	var you := roster.create_item(council)
	you.set_text(0, m["name"])
	you.set_text(1, "%s %s" % [C.REALMS[m["realm"]], C.STAGE_LABEL[m["stage"]]])
	for hall in C.HALLS:
		var e: Dictionary = state["elders"][hall]
		var it := roster.create_item(council)
		it.set_text(0, "%s, %s" % [e["name"], C.HALL_NAMES[hall]])
		it.set_text(1, "%s %s%s" % [C.REALMS[e["realm"]], C.STAGE_LABEL[e["stage"]], " (secluded)" if e["seclusion"] > 0 else ""])
		it.set_text(4, e["faction"])
		it.set_text(6, str(roundi(e["sat"])))
	var list: Array = state["disciples"].duplicate()
	list.sort_custom(func(a, b): return a["realm"] * 4 + a["stage"] > b["realm"] * 4 + b["stage"])
	var groups := {}
	for r in range(C.REALMS.size() - 1, -1, -1):
		var g := roster.create_item(root)
		g.set_text(0, "%s disciples" % C.REALMS[r])
		g.collapsed = r == 0
		groups[r] = g
	for d in list:
		var it := roster.create_item(groups[d["realm"]])
		it.set_text(0, d["name"])
		it.set_text(1, "%s %s%s" % [C.REALMS[d["realm"]], C.STAGE_LABEL[d["stage"]], " (injured)" if d["injured"] > 0 else ""])
		it.set_text(2, str(d["age"]))
		it.set_text(3, "%.2f" % d["talent"])
		it.set_text(4, d["house"])
		it.set_text(5, str(roundi(d["cp"])))
		it.set_text(6, str(roundi(d["sat"])))
	for r in groups:
		var n := 0
		var c: TreeItem = groups[r].get_first_child()
		while c:
			n += 1
			c = c.get_next()
		groups[r].set_text(0, "%s disciples (%d)" % [C.REALMS[r], n])


## Disciple rows actually shown in the roster tree (the elder council is not counted).
func roster_rows() -> int:
	var n := 0
	var g := roster.get_root().get_first_child().get_next()
	while g:
		n += g.get_child_count()
		g = g.get_next()
	return n


class ProvinceMapView extends Control:
	## A top-down map of the province: one marker per site, coloured by owner and shaped by
	## its kind, so a glance reads the seat, the holdings, the claimable wilds and the distant
	## uncharted frontier. A key in the corner explains the shapes. Purely cosmetic -- it reads
	## `nodes` and paints them to scale.
	var nodes: Array = []

	# Shape codes, kept in sync with _site_shape(): 0 circle, 1 diamond, 2 dot.
	const _SHAPE_CIRCLE := 0
	const _SHAPE_DIAMOND := 1
	const _SHAPE_DOT := 2

	# The map key: each row carries its own swatch colour and shape so the legend is
	# self-contained (it can't call the main script's _owner_color). The colours mirror the
	# site colours on the map: sect brown/gold for the seat and holdings, neutral greys for the
	# unclaimed and uncharted wilds.
	const _LEGEND := [
		{"label": "Seat", "kind": "seat", "fill": [0.55, 0.30, 0.12], "edge": [0.9, 0.75, 0.4]},
		{"label": "Holding (developed)", "kind": "holding", "fill": [0.55, 0.30, 0.12], "edge": [0.9, 0.75, 0.4]},
		{"label": "Wild (claimable)", "kind": "wild", "border": true, "fill": [0.29, 0.29, 0.32], "edge": [0.56, 0.56, 0.6]},
		{"label": "Uncharted wild", "kind": "wild", "border": false, "fill": [0.34, 0.36, 0.42], "edge": [0.6, 0.62, 0.68]},
	]


	func _draw() -> void:
		var w := size.x
		var h := size.y
		var mw: float = C.PROVINCE_WIDTH
		var mh: float = C.PROVINCE_HEIGHT
		var sx: float = w / mw
		var sy: float = h / mh
		var scale := minf(sx, sy)
		var ox: float = (w - mw * scale) * 0.5
		var oy: float = (h - mh * scale) * 0.5
		# Background wash.
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.09, 0.09, 0.11))
		for n in nodes:
			var nx: float = ox + float(n["x"]) * scale
			var ny: float = oy + float(n["y"]) * scale
			var fill: Color = n["fill"]
			var edge: Color = n["edge"]
			var shape: int = _site_shape(n.get("kind", "wild"), n.get("border", false))
			var r: float = _site_radius(shape, n.get("kind", "wild") == "seat")
			_draw_shape(Vector2(nx, ny), r, shape, fill, edge)
			if n.get("kind", "wild") == "seat":
				_draw_seat_mark(Vector2(nx, ny), r, edge)
			var label := str(n["name"])
			draw_string(ThemeDB.fallback_font, Vector2(nx + r + 3, ny + 4), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, edge)
		_draw_legend()


	## Shape code for a site, from its kind and whether it is a claimable border wild. Pure so
	## the classification can be checked headlessly: 0 circle, 1 diamond, 2 small dot.
	func _site_shape(kind: String, border: bool) -> int:
		if kind == "seat" or kind == "holding":
			return _SHAPE_CIRCLE
		if kind == "wild" and border:
			return _SHAPE_DIAMOND
		return _SHAPE_DOT


	## Marker radius for a shape. Seats read larger than ordinary holdings.
	func _site_radius(shape: int, is_seat: bool) -> float:
		if is_seat:
			return 15.0
		match shape:
			_SHAPE_CIRCLE: return 11.0
			_SHAPE_DIAMOND: return 9.0
			_SHAPE_DOT: return 6.0
		return 11.0


	func _draw_shape(center: Vector2, r: float, shape: int, fill: Color, edge: Color) -> void:
		match shape:
			_SHAPE_CIRCLE:
				draw_circle(center, r, fill)
				draw_circle(center, r, edge, false, 2.0)
			_SHAPE_DIAMOND:
				var pts := _diamond(center, r)
				draw_colored_polygon(pts, fill)
				pts.append(pts[0])   # back to the start, so the outline has all four sides
				_draw_outline(pts, edge)
			_SHAPE_DOT:
				draw_circle(center, r, fill)
				draw_circle(center, r, edge, false, 1.5)


	func _diamond(center: Vector2, r: float) -> PackedVector2Array:
		return PackedVector2Array([
			Vector2(center.x, center.y - r),
			Vector2(center.x + r, center.y),
			Vector2(center.x, center.y + r),
			Vector2(center.x - r, center.y),
		])


	func _draw_outline(pts: PackedVector2Array, edge: Color) -> void:
		draw_polyline(pts, edge, 2.0)


	## The square inset that marks a capital, on the map and in the key.
	func _draw_seat_mark(center: Vector2, r: float, edge: Color) -> void:
		var sq := r * 0.45
		var box := Rect2(center - Vector2(sq, sq), Vector2(sq, sq) * 2.0)
		draw_rect(box, Color(0.05, 0.05, 0.07, 0.9))
		draw_rect(box, edge, false, 2.0)


	func _draw_legend() -> void:
		var pad := 12.0
		var row_h := 22.0
		var sw := 16.0
		var count := _LEGEND.size()
		var bg_pad := 8.0
		var bg_h := float(count) * row_h + bg_pad * 2.0
		var bg_w := 220.0
		var bx := pad
		var by := size.y - bg_h - pad
		# Semi-transparent panel so the key reads over the map.
		draw_rect(Rect2(bx, by, bg_w, bg_h), Color(0.05, 0.05, 0.07, 0.62))
		draw_rect(Rect2(bx, by, bg_w, bg_h), Color(0.35, 0.35, 0.4), false, 1.0)
		var y := by + bg_pad
		for entry in _LEGEND:
			var cx := bx + bg_pad + sw * 0.5
			var cy := y + row_h * 0.5
			var fill: Color = Color(entry["fill"][0], entry["fill"][1], entry["fill"][2])
			var edge: Color = Color(entry["edge"][0], entry["edge"][1], entry["edge"][2])
			var shape: int = _site_shape(entry["kind"], entry.get("border", false))
			var is_seat: bool = entry["kind"] == "seat"
			var r := 9.0 if is_seat else 8.0
			if shape == _SHAPE_DIAMOND:
				r = 7.0
			elif shape == _SHAPE_DOT:
				r = 4.0
			_draw_shape(Vector2(cx, cy), r, shape, fill, edge)
			if is_seat:
				_draw_seat_mark(Vector2(cx, cy), r, edge)
			draw_string(ThemeDB.fallback_font, Vector2(bx + bg_pad + sw + 4, y + 15), entry["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.88, 0.88, 0.9))
			y += row_h
