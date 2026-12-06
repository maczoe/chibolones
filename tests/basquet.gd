extends SceneTree
## W4/T2: Basquetbol de Feria — the platform board. Columns 1 and 5 keep the
## classic scoring holes; the middle (columns 2-4) is a smooth ramp pitched
## steeper than the deck, and at the back a platform carries the basket: one
## 200-point hole. The platform tilts perpendicular to the deck, so a missed
## marble falls back into a side channel and can still score. Buying info:
## def canasta_score is the base of the basket hole.
## Run: godot --headless --path . --script res://tests/basquet.gd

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
	await _test_basquet_def()
	await _test_built_structure()
	await _test_canasta_pays_200()
	await _test_side_holes_score_normal()
	_finish()


func _finish() -> void:
	print("BASQUET FAIL" if failed else "BASQUET OK")
	quit(1 if failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	failed = true
	print("BASQUET FAIL: " + label)


func _open_board(def_index: int) -> Node3D:
	game.start_debug_run({"board_index": def_index, "marbles": [content.marble_def("common")]})
	var board: Node3D = (load("res://scenes/board/board.tscn") as PackedScene).instantiate()
	root.add_child(board)
	await physics_frame
	await physics_frame
	return board


# --- (a) The def: canasta, closed ramp columns, rings backdrop ---------------


func _test_basquet_def() -> void:
	var found: BoardDef = null
	for i in content.board_count():
		var def = content.board_def(i)
		if def.theme_name.contains("Basquet"):
			found = def
	_check(found != null, "a BoardDef named like 'Basquetbol de Feria' should exist")
	if found == null:
		return
	_check(found.canasta_score == 200, "the basket should base 200, got %d" % found.canasta_score)
	_check(found.cols == 5 and found.rows == 4, "Basquet keeps the classic grid")
	_check(found.emblem != null, "Basquet needs an emblem texture")
	_check(
		found.backdrop_style == &"rings",
		"Basquet should use the circle-pattern backdrop, got '%s'" % found.backdrop_style
	)
	# The ramp lanes (grid columns 1..3) place no scoring holes; the side
	# columns keep theirs.
	for col in [1, 2, 3]:
		_check(
			not found.is_notch_col(col),
			"ramp column %d should carry no holes" % col
		)
	for col in [0, 4]:
		_check(
			found.is_notch_col(col),
			"side column %d should keep its scoring holes" % col
		)


# --- (b) The live board builds ramp, platform and the elevated basket --------


func _test_built_structure() -> void:
	var board := await _open_basquet_board()
	var holes: Array = board.holes
	# 2 side columns x 4 rows + the basket.
	_check(holes.size() == 9, "the board should carry 8 side holes + the basket, got %d" % holes.size())
	var elevated: Dictionary = {}
	for hole in holes:
		if float(hole.pos.y) > 0.05:
			elevated = hole
	_check(elevated.size() > 0, "the board should have an elevated basket hole")
	if elevated.size() > 0:
		_check(
			int(elevated.score) == 200,
			"the basket hole should score 200, got %d" % int(elevated.score)
		)
		_check(
			board.board.get_node_or_null("RampBody") != null,
			"the board should build its ramp body"
		)
		_check(
			board.board.get_node_or_null("CanastaPlatform") != null,
			"the board should build its basket platform"
		)
		_check(
			board.board.get_node_or_null("CanastaBackboard") != null,
			"the board should build the backboard so hard throws stay in"
		)
		# The hole must rest ON the platform's top face, not float in the air:
		# the platform's top y equals the hole's y.
		var platform: Node3D = board.board.get_node_or_null("CanastaPlatform")
		var platform_shape: CollisionShape3D = platform.get_child(0) as CollisionShape3D
		var platform_top: float = (
			platform.position.y
			+ (platform_shape.shape as BoxShape3D).size.y * 0.5
		)
		_check(
			absf(float(elevated.pos.y) - platform_top) < 0.01,
			"the basket should sit on the platform top (%.3f vs %.3f)"
				% [float(elevated.pos.y), platform_top]
		)
		# The ramp must meet the deck with no step: its top face at the front
		# end is at or below deck level (a lip would stop the marble dead).
		var ramp: Node3D = board.board.get_node_or_null("RampBody")
		var ramp_shape: CollisionShape3D = ramp.get_child(0) as CollisionShape3D
		var ramp_size: Vector3 = (ramp_shape.shape as BoxShape3D).size
		var half_len: float = ramp_size.z * 0.5
		# Front end is board-local -Z (the player side is lower): the ramp's
		# top face there must sit at deck level, not one step above it.
		var front_top: float = (
			ramp.position.y
			- half_len * sin(deg_to_rad(-ramp.rotation_degrees.x))
			+ (ramp_size.y * 0.5) * cos(deg_to_rad(ramp.rotation_degrees.x))
		)
		_check(
			front_top <= 0.02,
			"the ramp should start at deck level with no lip, front top is %.3f" % front_top
		)
	board.queue_free()
	await physics_frame


# --- (c) Dropping one into the basket pays its 200 ---------------------------


func _test_canasta_pays_200() -> void:
	var board := await _open_basquet_board()
	var basket: Dictionary = {}
	for hole in board.holes:
		if float(hole.pos.y) > 0.05:
			basket = hole
			break
	if basket.is_empty():
		_check(false, "no elevated basket hole to score")
		return
	var marble := _loose_marble(board)
	embeds.clear()
	board._embed(marble, basket)
	await physics_frame
	_check(
		embeds.size() == 1 and int(embeds[0][1]) == 200,
		"a canasta embed should pay 200, got %s" % str(embeds)
	)
	board.queue_free()
	await physics_frame


# --- (d) The side columns score exactly like the classic ladder --------------


func _test_side_holes_score_normal() -> void:
	var board := await _open_basquet_board()
	var side: Dictionary = {}
	for hole in board.holes:
		if int(hole.col) == 0 and int(hole.row) == 3:
			side = hole
			break
	_check(not side.is_empty(), "the board should keep the 50-point side hole")
	if side.is_empty():
		return
	_check(
		int(side.score) == 50,
		"the side hole should keep its 50, got %d" % int(side.score)
	)
	var marble := _loose_marble(board)
	embeds.clear()
	board._embed(marble, side)
	await physics_frame
	_check(
		embeds.size() == 1 and int(embeds[0][1]) == 50,
		"a side embed should pay its plain 50, got %s" % str(embeds)
	)
	board.queue_free()
	await physics_frame


func _open_basquet_board() -> Node3D:
	for i in content.board_count():
		if content.board_def(i).theme_name.contains("Basquet"):
			return await _open_board(i)
	return await _open_board(0)


func _loose_marble(board: Node3D) -> RigidBody3D:
	var marble := RigidBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	marble.add_child(shape)
	marble.freeze = true
	board.board.add_child(marble)
	marble.position = Vector3(0.0, 0.0, board.board_def.launch_z())
	return marble
