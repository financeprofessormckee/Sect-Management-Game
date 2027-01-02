extends SceneTree
## Saves a PNG of the province map (with the key and the seat/holding/wild shapes) after a few
## simulated years. Needs a real window (no --headless):
##   godot --path . --script res://tests/agent/mapshot.gd -- --out=DIR [--years=5] [--seed=1]

const Sim := preload("res://sim/simulation.gd")

var main
var frame := 0
var out_dir := "user://"
var years := 5
var seed_value := 1
var captured := false


func _initialize() -> void:
	DisplayServer.window_set_size(Vector2i(1100, 720))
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


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 2:
		main.state = Sim.new_game(seed_value)
		main.policy = Sim.default_policy(main.state)
		for y in years:
			main.end_year()
		# Switch to the province tab and repaint the map so the key and shapes show.
		for i in main.tabs.get_tab_count():
			if main.tabs.get_tab_title(i) == "Province":
				main.tabs.current_tab = i
		main._refresh_province()
		return false
	if captured:
		return true
	if frame >= 6:
		captured = true
		var img := root.get_texture().get_image()
		img.save_png("%s/province_map.png" % out_dir)
		print("Saved province_map.png (%d x %d)" % [img.get_width(), img.get_height()])
		quit(0)
		return true
	return false