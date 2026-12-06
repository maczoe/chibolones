extends SceneTree
## W4/T3: the vertical-slice run roster. A demo run plays FIVE boards:
## Cohete always opens, El Diablo always closes (the block-1 boss), and the
## three in between are distinct draws from the nine-board slice pool. The 25
## legacy boards never enter the run roster, but the debug picker still
## reaches every catalog def.
## Run: godot --headless --path . --script res://tests/vertical_slice_run.gd

var game
var content
var failed := false


func _initialize() -> void:
	_ensure_autoloads()
	_run()


func _ensure_autoloads() -> void:
	var autoloads := [
		["EventBus", "res://autoload/event_bus.gd"],
		["ContentDB", "res://autoload/content_db.gd"],
		["Economy", "res://autoload/economy.gd"],
		["Game", "res://autoload/game.gd"],
	]
	for entry in autoloads:
		if not root.has_node(entry[0]):
			var node: Node = (load(entry[1]) as GDScript).new()
			node.name = entry[0]
			root.add_child(node)
	game = root.get_node("Game")
	content = root.get_node("ContentDB")


func _run() -> void:
	await physics_frame
	_test_run_length()
	_test_opener_and_closer()
	_test_middle_draws()
	_test_legacy_boards_stay_out()
	_test_debug_still_reaches_every_def()
	_finish()


func _finish() -> void:
	print("SLICE RUN FAIL" if failed else "SLICE RUN OK")
	quit(1 if failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	failed = true
	print("SLICE RUN FAIL: " + label)


func _theme_of(n: int) -> String:
	return content.board_def(game.board_def_index(n)).theme_name


# --- (a) The run is five boards -------------------------------------------


func _test_run_length() -> void:
	_check(game.run_boards() == 5, "a slice run should play 5 boards, got %d" % game.run_boards())


# --- (b) Cohete opens, El Diablo closes -----------------------------------


func _test_opener_and_closer() -> void:
	var opener_ok := true
	var closer_ok := true
	for attempt in 12:
		game.start_run()
		var first := _theme_of(1)
		var last := _theme_of(5)
		if first != "Cohete":
			opener_ok = false
			_check(false, "board 1 should be Cohete, got '%s'" % first)
		if last != "El Diablo":
			closer_ok = false
			_check(false, "board 5 should be El Diablo, got '%s'" % last)
	_check(opener_ok, "the opener must never change across runs")
	_check(closer_ok, "the closer must never change across runs")


# --- (c) The three middle boards: distinct pool draws --------------------


func _test_middle_draws() -> void:
	var pool: Array[String] = []
	for name in game.SLICE_POOL:
		pool.append(name)
	var seen_variety := {}
	for attempt in 10:
		game.start_run()
		var middle: Array[String] = []
		for n in [2, 3, 4]:
			middle.append(_theme_of(n))
		# Distinct, inside the pool, never the fixed opener or closer.
		var unique := {}
		for name in middle:
			unique[name] = true
			_check(
				pool.has(name),
				"board draws must come from the slice pool, got '%s'" % name
			)
			_check(
				name != "Cohete" and name != "El Diablo",
				"the middle draws must not repeat the fixed boards, got '%s'" % name
			)
		_check(
			unique.size() == 3,
			"the three middle boards must be distinct, got %s" % str(middle)
		)
		seen_variety[str(middle)] = true
	_check(
		seen_variety.size() > 1,
		"the middle draws should vary between runs, saw %s" % str(seen_variety.keys())
	)


# --- (d) Legacy boards never enter the run ------------------------------


func _test_legacy_boards_stay_out() -> void:
	for attempt in 8:
		game.start_run()
		for n in range(1, game.run_boards() + 1):
			var theme := _theme_of(n)
			_check(
				game.SLICE_POOL.has(theme),
				"run board %d resolved to a legacy def '%s'" % [n, theme]
			)


# --- (e) The debug picker still reaches every def -----------------------


func _test_debug_still_reaches_every_def() -> void:
	# A debug match renders the picked def whatever the run roster says.
	game.start_debug_run({"board_index": 0, "marbles": [content.marble_def("common")]})
	game.debug_board_index = 17
	_check(
		game.board_def_index(3) == 17,
		"a debug match should render the picked def, got %d" % game.board_def_index(3)
	)
	game.debug_board_index = 0
	game.enter_menu()
