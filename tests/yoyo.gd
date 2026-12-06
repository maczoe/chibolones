extends SceneTree
## W4/T2: El Yoyo — new vertical-slice pool board. Normal notch scores on a
## classic grid, spirals identity in red and its complementary, and the yoyo
## rule: a marble that scores while returning down the ramp (it climbed,
## stalled and is coming back toward the player) scores x2; scoring while
## still climbing pays the plain value.
## Run: godot --headless --path . --script res://tests/yoyo.gd

var game
var content
var embeds: Array = []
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
	root.get_node("EventBus").embed.connect(func(index, value): embeds.append([index, value]))


func _run() -> void:
	await physics_frame
	await _test_yoyo_def()
	await _test_plain_score_while_climbing()
	await _test_x2_score_on_the_return()
	await _test_return_arms_after_a_reverse()
	_finish()


func _finish() -> void:
	print("YOYO FAIL" if failed else "YOYO OK")
	quit(1 if failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	failed = true
	print("YOYO FAIL: " + label)


func _open_board(def_index: int) -> Node3D:
	# Aim the exact def with the debug match: the run order is a shuffled
	# roster, only the debug picker points straight at a catalog def.
	game.start_debug_run({"board_index": def_index, "marbles": [content.marble_def("common")]})
	var board: Node3D = (load("res://scenes/board/board.tscn") as PackedScene).instantiate()
	root.add_child(board)
	await physics_frame
	await physics_frame
	return board


# --- (a) The def and its modifier load --------------------------------------


func _test_yoyo_def() -> void:
	var found: BoardDef = null
	for i in content.board_count():
		var def = content.board_def(i)
		if def.theme_name == "El Yoyo":
			found = def
	_check(found != null, "a BoardDef named 'El Yoyo' should exist under data/boards")
	if found == null:
		return
	_check(found.cols == 5 and found.rows == 4, "El Yoyo keeps the classic grid")
	_check(found.emblem != null, "El Yoyo needs an emblem texture")
	_check(
		found.backdrop_style == &"spiral",
		"El Yoyo should use the spiral backdrop, got '%s'" % found.backdrop_style
	)
	_check(
		found.modifiers.has(&"yoyo"),
		"El Yoyo should carry the yoyo modifier, got %s" % [found.modifiers]
	)


# --- (b) Scoring while climbing pays the plain value -------------------------


func _test_plain_score_while_climbing() -> void:
	var board := await _open_yoyo_board()
	var hole := _free_hole(board)
	var marble := _loose_marble(board)
	embeds.clear()
	board._embed(marble, hole)
	await physics_frame
	_check(
		embeds.size() == 1 and int(embeds[0][1]) == int(hole.score),
		"climbing embed should pay the plain %d, got %s"
		% [hole.score, str(embeds)]
	)
	board.queue_free()
	await physics_frame


# --- (c) Scoring on the return pays x2 ---------------------------------------


func _test_x2_score_on_the_return() -> void:
	var board := await _open_yoyo_board()
	var hole := _free_hole(board)
	var marble := _loose_marble(board)
	# The marble reached its peak and is coming back down the ramp: the x2
	# rule fires through the same embedding path real play uses.
	marble.set_meta(&"yoyo_returning", true)
	embeds.clear()
	board._embed(marble, hole)
	await physics_frame
	_check(
		embeds.size() == 1 and int(embeds[0][1]) == int(hole.score) * 2,
		"returning embed should pay %d x2, got %s"
		% [hole.score, str(embeds)]
	)
	_check(
		board.hud.label_breakdown.text.contains("Yoyo"),
		"the HUD should show the yoyo x2 line, got '%s'"
		% board.hud.label_breakdown.text
	)
	board.queue_free()
	await physics_frame


# --- (d) The reverse arms the return (position-based peak tracking) ----------


func _test_return_arms_after_a_reverse() -> void:
	var board := await _open_yoyo_board()
	var marble := _loose_marble(board)
	var z0: float = board.board_def.launch_z()
	# The arming guard skips frozen marbles (embedded ones cannot travel);
	# this synthetic one is mid-flight.
	marble.freeze = false
	# Climb: z grows (up the ramp).
	board._arm_yoyo_direction(marble, Vector3(0.0, 0.0, z0 + 0.4))
	board._arm_yoyo_direction(marble, Vector3(0.0, 0.0, z0 + 0.8))
	board._arm_yoyo_direction(marble, Vector3(0.0, 0.0, z0 + 1.1))
	_check(
		not marble.get_meta(&"yoyo_returning", false),
		"climbing marbles must not be armed as returning"
	)
	# Peak and descent: z falls from its own maximum.
	board._arm_yoyo_direction(marble, Vector3(0.0, 0.0, z0 + 1.0))
	board._arm_yoyo_direction(marble, Vector3(0.0, 0.0, z0 + 0.5))
	_check(
		marble.get_meta(&"yoyo_returning", false),
		"descending past the peak should arm the returning x2"
	)
	# Climbing again (wind, magnet, new push) clears it: the yoyo went up.
	board._arm_yoyo_direction(marble, Vector3(0.0, 0.0, z0 + 1.3))
	_check(
		not marble.get_meta(&"yoyo_returning", false),
		"climbing again should clear the returning flag"
	)
	board.queue_free()
	await physics_frame


func _open_yoyo_board() -> Node3D:
	for i in content.board_count():
		if content.board_def(i).theme_name == "El Yoyo":
			return await _open_board(i)
	return await _open_board(0)


func _free_hole(board: Node3D) -> Dictionary:
	for hole in board.holes:
		if not hole.occupied and not hole.covered and not hole.phase_hidden:
			return hole
	return board.holes[0]


func _loose_marble(board: Node3D) -> RigidBody3D:
	var marble := RigidBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	marble.add_child(shape)
	marble.freeze = true
	board.board.add_child(marble)
	marble.position = Vector3(0.0, 0.0, board.board_def.launch_z())
	return marble
