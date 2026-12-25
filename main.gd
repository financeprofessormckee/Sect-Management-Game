extends Control
## Minimal screens over the headless simulation: the yearly report, the budget screen and
## the sect roster. The screens only read the state and the last report, and only write a
## policy Dictionary; every rule lives in res://sim/.

const Sim := preload("res://sim/simulation.gd")
const C := preload("res://sim/config.gd")
const Econ := preload("res://sim/economy.gd")
const Names := preload("res://sim/names.gd")

var state: Dictionary
var policy: Dictionary

var header: Label
var tabs: TabContainer
var summary_text: RichTextLabel
var ledger_text: RichTextLabel
var ledger_button: Button
var roster: Tree
var budget_box: VBoxContainer
var projection: Label
var inputs := {}


func _ready() -> void:
	state = Sim.new_game(int(Time.get_unix_time_from_system()) % 100000)
	policy = Sim.default_policy(state)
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
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(tabs)
	_build_report()
	_build_budget()
	_build_roster()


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

	var cult := _grid("Cultivation stipends (stones per disciple per year; absorbed stones leave circulation)", 3)
	for t in ["Realm", "Full ration", "Stipend"]:
		cult.add_child(_bold(t))
	for r in C.REALMS.size():
		cult.add_child(_label("%s (%s)" % [C.REALMS[r], C.REALM_XIANXIA[r]]))
		cult.add_child(_label(str(C.RATION[r])))
		cult.add_child(_spin("stipend_%d" % r, 0, 2000, 1))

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
	_update_projection()


func _update_projection() -> void:
	var spend := 0.0
	for hall in C.HALLS:
		spend += policy["budgets"][hall]
	var stipends := 0.0
	for d in state["disciples"]:
		stipends += policy["stipend"][d["realm"]]
	var last: Dictionary = state["last_report"]
	var income: float = last.get("totals", {}).get("income", 0.0)
	var t := "Planned: halls %d, stipends %d, restock %d, recruits %d stones." % [spend, stipends, policy["restock"], policy["recruits"] * C.RECRUIT_COST]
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
	_refresh()
	tabs.current_tab = 0


func _refresh() -> void:
	var counts := [0, 0, 0, 0, 0]
	for d in state["disciples"]:
		counts[d["realm"]] += 1
	header.text = "%s, %s   |   Year %d   |   Treasury %d stones   |   Debt %d   |   Points trade at %.1f to the stone   |   %d disciples" % [
		Names.SECT_NAME, Names.PROVINCE, state["year"], state["treasury"], Econ.debt(state), state["black_market_rate"], state["disciples"].size()]
	summary_text.text = report_text()
	ledger_text.text = _ledger_bbcode()
	_write_inputs()
	_fill_roster()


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
		t += "\n[b]%s[/b]\n" % state["game_over"]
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
