extends SceneTree
## Saves a PNG of each screen after a few simulated years. Needs a display (or xvfb-run):
##   godot --path . --script res://tests/agent/screens.gd -- --out=DIR [--years=3] [--seed=1]

const Sim := preload("res://sim/simulation.gd")

var main
var frame := 0
var shot := 0
var out_dir := "user://"


func _initialize() -> void:
	var years := 3
	var seed_value := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.trim_prefix("--out=")
		elif a.begins_with("--years="):
			years = int(a.trim_prefix("--years="))
		elif a.begins_with("--seed="):
			seed_value = int(a.trim_prefix("--seed="))
	load("res://main.gd").save_dir = ""
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	set_meta("years", years)
	set_meta("seed", seed_value)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 2:
		main.state = Sim.new_game(get_meta("seed"))
		main.policy = Sim.default_policy(main.state)
		for y in get_meta("years"):
			main.end_year()
	if frame % 10 != 0:
		return false
	var names := ["report", "budget", "roster"]
	if shot > 0:
		root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, names[shot - 1]])
	if shot == 1:
		main.tabs.current_tab = 1
	elif shot == 2:
		main.tabs.current_tab = 2
	elif shot == 3:
		quit(0)
		return true
	if shot == 0:
		main.ledger_button.button_pressed = true
	shot += 1
	return false
