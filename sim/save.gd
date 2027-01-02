extends RefCounted
## Saved games. A save is one small JSON file: a readable heading, then the whole state and
## the player's settings as packed bytes, because JSON text alters about a quarter of the
## fractional numbers and a loaded game must play on exactly as it would have.
##
## A later version must still open older saves. A rule that adds something to the state either
## reads it with .get() and a default, or fills it in from `upgrade`. Raise FORMAT only when an
## older game could not read the file at all.

const C := preload("res://sim/config.gd")
const NewGame := preload("res://sim/new_game.gd")
const Econ := preload("res://sim/economy.gd")
const Province := preload("res://sim/province.gd")

const GAME := "sect-management-game"
const FORMAT := 1
const AUTO := "auto"
const SLOTS := ["slot_1", "slot_2", "slot_3"]

## What every state has had since the first save. A file without one of these is damaged.
const STATE_KEYS := ["seed", "year", "rng", "treasury", "pavilion_stock", "cp_outstanding", "formation",
	"loans", "pensions", "master", "elders", "disciples", "next_id", "start_power", "black_market_rate",
	"history", "game_over", "last_report", "requests"]

const DAMAGED := "The save is damaged and cannot be opened."
const TOO_NEW := "The save comes from a newer version of the game."


## The whole game as the text of a save file.
static func pack(state: Dictionary, policy: Dictionary, when := "") -> String:
	var rng: RandomNumberGenerator = state["rng"]
	var plain := state.duplicate()
	plain["rng"] = {"seed": rng.seed, "state": rng.state}
	var data := Marshalls.raw_to_base64(var_to_bytes({"state": plain, "policy": policy}).compress(FileAccess.COMPRESSION_GZIP))
	return JSON.stringify({
		"game": GAME,
		"format": FORMAT,
		"saved": when,
		"year": state["year"],
		"disciples": state["disciples"].size(),
		"treasury": int(state["treasury"]),
		"debt": int(Econ.debt(state)),
		"over": state["game_over"] != "",
		"data": data,
	}, "\t", false)


## Reads the text of a save file. "error" is "" when "state" and "policy" are ready to play.
static func unpack(text: String) -> Dictionary:
	var h := heading(text)
	if h["error"] != "":
		return h
	# Unpacking checks the bytes and yields none if any are wrong. bytes_to_var never builds
	# objects, so a save from elsewhere cannot run code.
	var bytes := Marshalls.base64_to_raw(str(h.get("data", ""))).decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	var all = bytes_to_var(bytes) if bytes.size() > 0 else null
	if not (all is Dictionary and all.get("state") is Dictionary and all.get("policy") is Dictionary):
		return {"error": DAMAGED}
	var state: Dictionary = all["state"]
	if not state.has_all(STATE_KEYS):
		return {"error": DAMAGED}
	var rng := RandomNumberGenerator.new()
	rng.seed = state["rng"]["seed"]
	rng.state = state["rng"]["state"]
	state["rng"] = rng
	upgrade(state, all["policy"])
	return {"error": "", "state": state, "policy": all["policy"]}


## The heading of a save file, for the list of saves.
static func heading(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary or json.data.get("game") != GAME:
		return {"error": DAMAGED}
	var h: Dictionary = json.data
	if int(h.get("format", 0)) > FORMAT:
		return {"error": TOO_NEW}
	h["error"] = ""
	return h


## Fills in what an older save lacks: the province, and any setting added since.
static func upgrade(state: Dictionary, policy: Dictionary) -> void:
	Province.ensure(state)
	policy.merge(NewGame.default_policy(state))


## Writes a save and returns "", or the reason it could not. The old file is replaced only
## once the new one is complete.
static func write(dir: String, slot: String, state: Dictionary, policy: Dictionary, when := "") -> String:
	DirAccess.make_dir_recursive_absolute(dir)
	var part := path(dir, slot) + ".part"
	var f := FileAccess.open(part, FileAccess.WRITE)
	if f == null:
		return "The game could not be saved (%s)." % error_string(FileAccess.get_open_error())
	var whole := f.store_string(pack(state, policy, when))
	f.close()
	if not whole or DirAccess.rename_absolute(part, path(dir, slot)) != OK:
		return "The game could not be saved. The disk may be full."
	return ""


static func read(dir: String, slot: String) -> Dictionary:
	return unpack(FileAccess.get_file_as_string(path(dir, slot)))


static func read_heading(dir: String, slot: String) -> Dictionary:
	return heading(FileAccess.get_file_as_string(path(dir, slot)))


static func exists(dir: String, slot: String) -> bool:
	return FileAccess.file_exists(path(dir, slot))


## Moves a save that cannot be opened out of the way, so the next one does not replace it.
static func set_aside(dir: String, slot: String) -> void:
	DirAccess.rename_absolute(path(dir, slot), path(dir, slot + "_unreadable"))


static func path(dir: String, slot: String) -> String:
	return dir.path_join(slot + ".json")
