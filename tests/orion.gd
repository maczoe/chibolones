extends SceneTree
## W4/T2: Orion — new vertical-slice pool board. Orion's belt art (the
## three-star diagonal), a calm static night-sky backdrop without the
## psychedelic shader, and a classic board whose only edit is the belt:
## row 1 (the 30s row), columns 1..3 are worth 100 each and carry an extra
## glow like the three stars of the belt.
## Run: godot --headless --path . --script res://tests/orion.gd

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
	await _test_orion_def()
	await _test_belt_values()
	await _test_belt_glow()
	await _test_belt_embed_pays_100()
	_finish()


func _finish() -> void:
	print("ORION FAIL" if failed else "ORION OK")
	quit(1 if failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	failed = true
	print("ORION FAIL: " + label)


func _open_board(def_index: int) -> Node3D:
	game.start_debug_run({"board_index": def_index, "marbles": [content.marble_def("common")]})
	var board: Node3D = (load("res://scenes/board/board.tscn") as PackedScene).instantiate()
	root.add_child(board)
	await physics_frame
	await physics_frame
	return board


func _open_orion_board() -> Node3D:
	for i in content.board_count():
		if content.board_def(i).theme_name == "Orion":
			return await _open_board(i)
	return await _open_board(0)


# --- (a) The def loads with the belt and the stars style ---------------------


func _test_orion_def() -> void:
	var found: BoardDef = null
	for i in content.board_count():
		var def = content.board_def(i)
		if def.theme_name == "Orion":
			found = def
	_check(found != null, "a BoardDef named 'Orion' should exist under data/boards")
	if found == null:
		return
	_check(found.cols == 5 and found.rows == 4, "Orion keeps the classic grid")
	_check(found.emblem != null, "Orion needs an emblem texture")
	_check(
		found.backdrop_style == &"stars",
		"Orion should use the static night-sky style, got '%s'" % found.backdrop_style
	)
	_check(
		found.backdrop_speed > 0.0 and found.backdrop_speed <= 1.0,
		"the night sky should breathe slowly (0..1), speed is %s" % str(found.backdrop_speed)
	)
	# The belt marks itself as glow holes in data.
	for cell in [[2, 1], [2, 2], [2, 3]]:
		_check(
			found.is_glow_hole(cell[0], cell[1]),
			"the belt hole (%d,%d) should be a glow hole" % [cell[0], cell[1]]
		)


# --- (b) The belt scores 100, everything else stays classic ------------------


func _test_belt_values() -> void:
	var def: BoardDef = _find_orion()
	if def == null:
		return
	for col in [1, 2, 3]:
		_check(
			def.hole_value(2, col) == 100,
			"the belt hole (2,%d) should score 100, got %d" % [col, def.hole_value(2, col)]
		)
	# The rest of the board is the classic ladder.
	for col in 5:
		if col == 1 or col == 2 or col == 3:
			continue
		_check(
			def.hole_value(0, col) == 10,
			"outside the belt the 10s stay, (0,%d) got %d" % [col, def.hole_value(0, col)]
		)
	_check(def.hole_value(3, 0) == 50, "the 50s stay outside the belt, got %d" % def.hole_value(3, 0))
	_check(
		not def.is_glow_hole(0, 0) and not def.is_glow_hole(3, 4),
		"holes outside the belt must not glow"
	)


# --- (c) The three stars glow on the live board ------------------------------


func _test_belt_glow() -> void:
	var board := await _open_orion_board()
	var glowing: Dictionary = {}
	for hole in board.holes:
		var glow: Node = hole.get("glow")
		if glow != null and is_instance_valid(glow):
			glowing[int(hole.index)] = glow
	_check(
		glowing.size() == 3,
		"exactly the 3 belt holes should carry a glow node, got %d" % glowing.size()
	)
	for hole in board.holes:
		if int(hole.row) == 2 and int(hole.col) in [1, 2, 3]:
			_check(
				glowing.has(int(hole.index)),
				"the belt hole (%d,%d) must glow" % [hole.row, hole.col]
			)
	board.queue_free()
	await physics_frame


# --- (d) An embed in a star pays its 100 -------------------------------------


func _test_belt_embed_pays_100() -> void:
	var board := await _open_orion_board()
	var star: Dictionary = {}
	for hole in board.holes:
		if int(hole.row) == 2 and int(hole.col) == 2:
			star = hole
			break
	_check(not star.is_empty(), "the board should have a center belt hole")
	if star.is_empty():
		board.queue_free()
		return
	var marble := _loose_marble(board)
	embeds.clear()
	board._embed(marble, star)
	await physics_frame
	_check(
		embeds.size() == 1 and int(embeds[0][1]) == 100,
		"a belt star should pay 100, got %s" % str(embeds)
	)
	board.queue_free()
	await physics_frame


func _find_orion() -> BoardDef:
	for i in content.board_count():
		var def = content.board_def(i)
		if def.theme_name == "Orion":
			return def
	return null


func _loose_marble(board: Node3D) -> RigidBody3D:
	var marble := RigidBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	marble.add_child(shape)
	marble.freeze = true
	board.board.add_child(marble)
	marble.position = Vector3(0.0, 0.0, board.board_def.launch_z())
	return marble
