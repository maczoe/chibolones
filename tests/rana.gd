extends SceneTree
## W4/T2: La Rana — new vertical-slice pool board. Green lottery-frog
## identity on vertical wavy patterns, and the bumper walls: the board
## edges bounce the marble with real inertia and every wall hit of a throw
## compounds an x2 into its score (1 hit x2, 2 hits x4, 3 hits x8...).
## Run: godot --headless --path . --script res://tests/rana.gd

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
	await _test_rana_def()
	await _test_one_hit_doubles()
	await _test_hits_compound()
	await _test_scored_embed_carries_the_walls()
	await _test_bumper_shake()
	_finish()


func _finish() -> void:
	print("RANA FAIL" if failed else "RANA OK")
	quit(1 if failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	failed = true
	print("RANA FAIL: " + label)


func _open_board(def_index: int) -> Node3D:
	# Aim the exact def with the debug match: the run order is a shuffled
	# roster, only the debug picker points straight at a catalog def.
	game.start_debug_run({"board_index": def_index, "marbles": [content.marble_def("common")]})
	var board: Node3D = (load("res://scenes/board/board.tscn") as PackedScene).instantiate()
	root.add_child(board)
	await physics_frame
	await physics_frame
	return board


func _open_rana_board() -> Node3D:
	for i in content.board_count():
		if content.board_def(i).theme_name == "La Rana":
			return await _open_board(i)
	return await _open_board(0)


# --- (a) The def and its bumper modifier load -------------------------------


func _test_rana_def() -> void:
	var found: BoardDef = null
	for i in content.board_count():
		var def = content.board_def(i)
		if def.theme_name == "La Rana":
			found = def
	_check(found != null, "a BoardDef named 'La Rana' should exist under data/boards")
	if found == null:
		return
	_check(found.cols == 5 and found.rows == 4, "La Rana keeps the classic grid")
	_check(found.emblem != null, "La Rana needs an emblem texture")
	_check(
		found.modifiers.has(&"rana"),
		"La Rana should carry the rana bumper modifier, got %s" % [found.modifiers]
	)
	var modifier: BoardModifierDef = content.modifier_def(&"rana")
	if modifier != null:
		_check(
			is_equal_approx(modifier.wall_hit_mult, 2.0),
			"every wall hit should compound an x2, got %s" % str(modifier.wall_hit_mult)
		)
		_check(
			modifier.wall_bounciness > 0.3,
			"the bumper walls should bounce with real inertia, got %s"
			% str(modifier.wall_bounciness)
		)


# --- (b) One wall hit doubles the throw -------------------------------------


func _test_one_hit_doubles() -> void:
	var board := await _open_rana_board()
	embeds.clear()
	board._on_wall_hit(&"left", 5.0)
	_check(
		is_equal_approx(board.wall_total(), 2.0),
		"one wall hit should pay x2, got %s" % str(board.wall_total())
	)
	board.queue_free()
	await physics_frame


# --- (c) The hits compound: x2, x4, x8 --------------------------------------


func _test_hits_compound() -> void:
	var board := await _open_rana_board()
	for i in 3:
		board._on_wall_hit(&"left", 5.0)
	_check(
		is_equal_approx(board.wall_total(), 8.0),
		"three wall hits should compound to x8, got %s" % str(board.wall_total())
	)
	board.queue_free()
	await physics_frame


# --- (d) A scored embed carries the wall multiplier into the breakdown ------


func _test_scored_embed_carries_the_walls() -> void:
	var board := await _open_rana_board()
	board._on_wall_hit(&"left", 5.0)
	board._on_wall_hit(&"right", 4.0)
	var hole: Dictionary = {}
	for h in board.holes:
		if not h.occupied:
			hole = h
			break
	var marble := _loose_marble(board)
	embeds.clear()
	board._embed(marble, hole)
	await physics_frame
	var base: int = int(hole.score)
	_check(
		embeds.size() == 1 and int(embeds[0][1]) == base * 4,
		"an embed after two bumper hits should pay %d x4, got %s"
		% [base, str(embeds)]
	)
	_check(
		board.hud.label_breakdown.text.contains("Rana"),
		"the HUD should show the rana bumper line, got '%s'"
		% board.hud.label_breakdown.text
	)
	board.queue_free()
	await physics_frame


# --- (e) The bumper shake: every wall hit shakes the camera ------------------


func _test_bumper_shake() -> void:
	var board := await _open_rana_board()
	# Bounce tuning: the playtest upped it from 0.6 to 0.7.
	var modifier: BoardModifierDef = content.modifier_def(&"rana")
	_check(
		is_equal_approx(modifier.wall_bounciness, 0.7),
		"the bumper bounce should read as 0.7, got %s" % str(modifier.wall_bounciness)
	)
	board._on_wall_hit(&"left", 6.0)
	_check(
		board.shake_trauma > 0.0,
		"a wall hit should charge the screen shake"
	)
	var before: Transform3D = board.cam.transform
	for i in 6:
		await physics_frame
	_check(
		not board.cam.transform.origin.is_equal_approx(before.origin) or board.shake_trauma > 0.0,
		"the camera should be shaking while the trauma drains"
	)
	for i in 300:
		await physics_frame
	_check(
		board.shake_trauma <= 0.0,
		"the shake should drain to rest, left %s" % str(board.shake_trauma)
	)
	board.queue_free()
	await physics_frame


func _loose_marble(board: Node3D) -> RigidBody3D:
	var marble := RigidBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	marble.add_child(shape)
	marble.freeze = true
	board.board.add_child(marble)
	marble.position = Vector3(0.0, 0.0, board.board_def.launch_z())
	return marble
