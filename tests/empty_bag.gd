extends SceneTree
## W4/T3 (user report, 2026-12-06): an empty marble bag must never leave the
## board alive. The throw budget can outlive the marbles — the run spent them
## in earlier boards while prize-granted throws still show (a real playtest
## showed 0/7 chibolones and no game over). Three gates must hold:
## 1) opening a board with an empty bag ends the round by itself;
## 2) trying to throw with an empty bag never enters the throw flow;
## 3) an extra-throw consumable is refused (and kept) with no marble to play.
## Run: godot --headless --path . --script res://tests/empty_bag.gd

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
	await _test_board_opens_with_empty_bag_and_ends()
	await _test_throw_with_empty_bag_ends_the_round()
	await _test_extra_throw_refused_without_marbles()
	await _test_last_marble_embed_closes_the_volley()
	_finish()


func _finish() -> void:
	print("EMPTY BAG FAIL" if failed else "EMPTY BAG OK")
	quit(1 if failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	failed = true
	print("EMPTY BAG FAIL: " + label)


## A run whose bag was spent in earlier boards: `begin_board` fills the ammo
## from an empty inventory while prize throws still show on the HUD.
func _start_run_with_empty_bag() -> void:
	game.enter_menu()
	game.start_run()
	game.inventory.clear()
	game.ammo.clear()


func _open_board() -> Node3D:
	var board: Node3D = (load("res://scenes/board/board.tscn") as PackedScene).instantiate()
	root.add_child(board)
	return board


# --- (a) The board opens with nothing to throw and closes itself -------------


func _test_board_opens_with_empty_bag_and_ends() -> void:
	_start_run_with_empty_bag()
	var board := _open_board()
	var waited := 0
	while not board.board_result_sent and waited < 240:
		await physics_frame
		waited += 1
	_check(
		board.board_result_sent,
		"a board opening with an empty bag must end by itself (waited %d frames)" % waited
	)
	_check(
		game.ammo.is_empty(),
		"the fixture should ride an empty bag, got %d marbles" % game.ammo.size()
	)
	board.queue_free()
	await physics_frame


# --- (b) Trying to throw with an empty bag never starts a throw -------------


func _test_throw_with_empty_bag_ends_the_round() -> void:
	_start_run_with_empty_bag()
	var board := _open_board()
	# Open a board that still thinks it has throws: clear the bag AFTER the
	# board started, the way a marble lost mid-run leaves it.
	await physics_frame
	game.ammo.clear()
	board._begin_tilt()
	_check(
		board.state != board.ThrowState.TILT and board.state != board.ThrowState.POWER,
		"an empty bag must not start a throw, state is %d" % board.state
	)
	_check(
		board.state == board.ThrowState.ROUND_OVER or board.board_result_sent,
		"an empty bag must end the round, state is %d" % board.state
	)
	board.queue_free()
	await physics_frame


# --- (c) The last embed closes the volley even when the fireworks defer it --


func _test_last_marble_embed_closes_the_volley() -> void:
	# Every board plays the fireworks show, and the show defers the score (and
	# the throw spend) past the flight scan. The scan's own tail then never
	# runs for that throw: without the shared closure the board stayed in
	# FLIGHT forever after the last marble — the boss softlock (2026-12-07).
	game.enter_menu()
	game.start_run()
	_check(game.phase == game.Phase.BOARD, "the volley test needs a live run board")
	if failed:
		return
	var board := _open_board()
	await physics_frame
	await physics_frame
	_check(board._inventory_mode(), "the volley test board should be in inventory mode")
	# One marble left in the bag: the next embed spends it and ends the round.
	game.ammo.clear()
	game.ammo.append(content.marble_def("common"))
	game.inventory.clear()
	game.inventory.append(content.marble_def("common"))
	board.shots_total = 1
	board.shots_left = 1
	var hole: Dictionary = board.holes[0]
	for h in board.holes:
		if not h.occupied and not h.trap:
			hole = h
			break
	var marble: RigidBody3D = RigidBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	marble.add_child(shape)
	marble.freeze = true
	board.board.add_child(marble)
	board.launched_def = content.marble_def("common")
	board.state = board.ThrowState.FLIGHT
	board._force_score_defer = true
	board._embed(marble, hole)
	# The show plays: the score lands at the detonation, then the volley closes.
	var waited := 0
	while board.state == board.ThrowState.FLIGHT and waited < 900:
		await physics_frame
		waited += 1
	_check(
		board.state != board.ThrowState.FLIGHT,
		"the last embed must close the volley, state stuck at %d" % board.state
	)
	_check(
		board.state == board.ThrowState.ROUND_OVER or board.board_result_sent,
		"with the bag empty the round must end, state is %d" % board.state
	)
	board.queue_free()
	await physics_frame


# --- (d) An extra throw is worthless without a marble ----------------------


func _test_extra_throw_refused_without_marbles() -> void:
	var extra_throw: PrizeDef = null
	for prize in content.prizes():
		if prize.effect == &"instant_extra_throw":
			extra_throw = prize
	_check(extra_throw != null, "the catalog should offer an extra-throw consumable")
	if extra_throw == null:
		return
	game.enter_menu()
	game.start_run()
	var board := _open_board()
	await physics_frame
	game.consumables.clear()
	game.consumables.append(extra_throw)
	game.ammo.clear()
	board.hud.set_consumables(game.consumables)
	var used: bool = board.use_consumable(0)
	_check(not used, "an extra throw without marbles must be rejected")
	_check(
		game.consumables.has(extra_throw),
		"a rejected consumable must stay on the shelf"
	)
	board.queue_free()
	await physics_frame
