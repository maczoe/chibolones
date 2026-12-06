extends SceneTree
## W4/T2: El Diablo — the block-1 boss. Lottery-devil identity on a fire
## backdrop, normal-notch scoring, and two boss rules:
## 1) three null holes (the same trap holes Guacamole uses) that re-roll at
##    the start of every throw and hold still until the next one;
## 2) the boss silences ONE random permanent prize for the whole board: the
##    card stays on the shelf but its effect does not apply.
## Run: godot --headless --path . --script res://tests/diablo.gd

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
	await _test_diablo_def()
	await _test_three_null_holes_at_turn_start()
	await _test_holes_hold_until_next_throw()
	await _test_trap_voids_the_throw()
	await _test_boss_silences_one_prize()
	await _test_silenced_prize_does_not_score()
	await _test_chest_keeps_the_silence()
	_finish()


func _finish() -> void:
	print("DIABLO FAIL" if failed else "DIABLO OK")
	quit(1 if failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	failed = true
	print("DIABLO FAIL: " + label)


func _find_diablo() -> BoardDef:
	for i in content.board_count():
		var def = content.board_def(i)
		if def.theme_name == "El Diablo":
			return def
	return null


func _open_board(def_index: int, prizes: Array = []) -> Node3D:
	game.start_debug_run(
		{"board_index": def_index, "marbles": [content.marble_def("common")], "prizes": prizes}
	)
	var board: Node3D = (load("res://scenes/board/board.tscn") as PackedScene).instantiate()
	root.add_child(board)
	await physics_frame
	await physics_frame
	return board


func _open_diablo(prizes: Array = []) -> Node3D:
	for i in content.board_count():
		if content.board_def(i).theme_name == "El Diablo":
			return await _open_board(i, prizes)
	return await _open_board(0, prizes)


func _traps(board: Node3D) -> Array:
	var out: Array = []
	for hole in board.holes:
		if bool(hole.trap):
			out.append(int(hole.index))
	out.sort()
	return out


# --- (a) The def -----------------------------------------------------------


func _test_diablo_def() -> void:
	var found := _find_diablo()
	_check(found != null, "a BoardDef named 'El Diablo' should exist under data/boards")
	if found == null:
		return
	_check(found.cols == 5 and found.rows == 4, "El Diablo keeps the classic grid")
	_check(found.emblem != null, "El Diablo needs an emblem texture")
	_check(
		found.backdrop_style == &"fire",
		"El Diablo should use the fire backdrop, got '%s'" % found.backdrop_style
	)
	_check(
		found.modifiers.has(&"diablo"),
		"El Diablo should carry the diablo modifier, got %s" % [found.modifiers]
	)
	# Normal scoring: the classic ladder, no matrix overrides.
	for row in 4:
		var expected: int = [10, 20, 30, 50][row]
		_check(
			found.hole_value(row, 0) == expected,
			"row %d should keep its %d, got %d" % [row, expected, found.hole_value(row, 0)]
		)


# --- (b) Three null holes, visible at turn start ---------------------------


func _test_three_null_holes_at_turn_start() -> void:
	var board := await _open_diablo()
	var traps := _traps(board)
	_check(traps.size() == 3, "the board should open with 3 null holes, got %d" % traps.size())
	for hole in board.holes:
		if bool(hole.trap):
			_check(int(hole.score) == 0, "a null hole must score 0")
			_check(hole.label.text == "X", "a null hole paints an X, shows '%s'" % hole.label.text)
	board.queue_free()
	await physics_frame


# --- (c) They hold still until the next throw ------------------------------


func _test_holes_hold_until_next_throw() -> void:
	var board := await _open_diablo()
	var before := _traps(board)
	# No timer: the set must survive the frames of a throw.
	for i in 30:
		await physics_frame
	_check(
		_traps(board) == before,
		"the null holes must not move on their own (%s -> %s)" % [str(before), str(_traps(board))]
	)
	# Next throw: re-rolled (still exactly three) and every previous trap
	# got its real value back before the new draw.
	board.board_theme.on_throw_started()
	await physics_frame
	var after := _traps(board)
	_check(after.size() == 3, "a new throw should still draw 3 nulls, got %d" % after.size())
	for hole in board.holes:
		if not bool(hole.trap):
			_check(
				int(hole.score) == board.board_def.hole_value(int(hole.row), int(hole.col)),
				"a cleared hole should restore its painted value"
			)
	board.queue_free()
	await physics_frame


# --- (d) A null hole voids the throw --------------------------------------


func _test_trap_voids_the_throw() -> void:
	var board := await _open_diablo()
	var trap_hole: Dictionary = {}
	for hole in board.holes:
		if bool(hole.trap):
			trap_hole = hole
			break
	_check(not trap_hole.is_empty(), "the board should have a null hole to test")
	if trap_hole.is_empty():
		return
	var outcomes: Array = []
	var bus: Node = root.get_node("EventBus")
	bus.throw_ended.connect(func(kind): outcomes.append(kind))
	var marble := _loose_marble(board)
	board._embed(marble, trap_hole)
	await physics_frame
	_check(
		outcomes.has(&"trapped"),
		"a marble in a null hole should void the throw, got %s" % str(outcomes)
	)
	_check(
		String(board.pending_result).contains("trampa"),
		"the message should say the throw was voided, got '%s'" % board.pending_result
	)
	board.queue_free()
	await physics_frame


# --- (e) The boss silences one permanent prize ----------------------------


func _test_boss_silences_one_prize() -> void:
	var permanents: Array = []
	for prize in content.prizes():
		if prize.prize_class == PrizeDef.PrizeClass.PERMANENT:
			permanents.append(prize)
	_check(permanents.size() >= 2, "the catalog should offer permanent prizes to silence")
	if permanents.size() < 2:
		return
	var picked: Array = [permanents[0], permanents[1]]
	var board := await _open_diablo(picked)
	_check(
		game.silenced_prize_id != "",
		"the boss should silence one prize, silenced id is '%s'" % game.silenced_prize_id
	)
	var silenced := false
	for prize in game.prizes:
		if prize.id == game.silenced_prize_id:
			silenced = true
	_check(silenced, "the silenced prize must stay on the shelf (visible)")
	_check(
		game.active_prizes().size() == game.prizes.size() - 1,
		"the silenced prize must leave the active list (%d of %d)"
		% [game.active_prizes().size(), game.prizes.size()]
	)
	for prize in game.active_prizes():
		_check(
			prize.id != game.silenced_prize_id,
			"the silenced prize must not be active"
		)
	# A new board starts clean: the silencing is board-scoped.
	game.begin_board()
	_check(
		game.silenced_prize_id == "",
		"begin_board should clear the silencing, got '%s'" % game.silenced_prize_id
	)
	board.queue_free()
	await physics_frame


# --- (f) The silenced prize's effect does not score -----------------------


## Opening a chest rebuilds the prize rail; the silenced prize must stay
## silenced (and marked) across that refresh, and if the chest makes the
## player discard the silenced prize itself the silence must re-target a new
## one instead of evaporating (user report, 2026-12-06).
func _test_chest_keeps_the_silence() -> void:
	var permanents: Array = []
	for prize in content.prizes():
		if prize.prize_class == PrizeDef.PrizeClass.PERMANENT:
			permanents.append(prize)
	if permanents.size() < 3:
		_check(false, "need 3 permanent prizes to test the chest refresh")
		return
	var board := await _open_diablo([permanents[0], permanents[1], permanents[2]])
	var silenced_id: String = game.silenced_prize_id
	_check(silenced_id != "", "the boss should silence one prize first")
	# A chest grant changes the shelf and the board refreshes the rail.
	game.add_prize(permanents[2] if permanents[2].id != silenced_id else permanents[0])
	board._refresh_prizes()
	hud_marked(board, silenced_id, "after a chest grant")
	_check(
		game.silenced_prize_id == silenced_id,
		"a chest must not clear the silence (%s -> %s)" % [silenced_id, game.silenced_prize_id]
	)
	# The player discards the silenced prize itself: the silence re-targets.
	var victim: PrizeDef = null
	for prize in game.prizes:
		if prize.id == silenced_id:
			victim = prize
	if victim != null:
		game.discard_prize(victim)
		board._refresh_prizes()
		_check(
			game.silenced_prize_id != "" and game.silenced_prize_id != silenced_id,
			"the silence should re-target a new prize, still '%s'" % game.silenced_prize_id
		)
		var still_owned := false
		for prize in game.prizes:
			if prize.id == game.silenced_prize_id:
				still_owned = true
		_check(still_owned, "the re-targeted prize must be one the player owns")
		_check(
			game.active_prizes().size() == game.prizes.size() - 1,
			"exactly one prize stays silenced after the re-target"
		)
	board.queue_free()
	await physics_frame


func hud_marked(board: Node3D, prize_id: String, label: String) -> void:
	var marked := false
	for node in board.hud.find_children("*", "Label", true, false):
		var text: String = (node as Label).text
		if text.contains("SILENCIADO"):
			marked = true
	_check(marked, "the rail should keep the silenced mark %s" % label)


func _test_silenced_prize_does_not_score() -> void:
	var probe := SilencedProbe.new()
	probe.display_name = "Diablo Probe"
	game.prizes.clear()
	game.prizes.append(probe)
	var engine: Node = (load("res://scripts/scoring/score_engine.gd") as GDScript).new()
	root.add_child(engine)
	game.silenced_prize_id = probe.id
	var silenced_breakdown: ScoreBreakdown = engine.evaluate_embed(10, {})
	_check(
		silenced_breakdown.adds.is_empty(),
		"a silenced prize must not add anything, got %s" % str(silenced_breakdown.adds)
	)
	game.silenced_prize_id = ""
	var active_breakdown: ScoreBreakdown = engine.evaluate_embed(10, {})
	_check(
		not active_breakdown.adds.is_empty(),
		"an active prize should add its bonus, got %s" % str(active_breakdown.adds)
	)
	game.prizes.clear()
	game.silenced_prize_id = ""
	engine.queue_free()


## A prize that only knows how to add a flat bonus, so the silencing test
## reads one number instead of a catalog effect.
class SilencedProbe:
	extends PrizeDef

	func _init() -> void:
		id = "diablo_probe"
		display_name = "Diablo Probe"

	func contribute_embed(_base: int, ctx: Dictionary) -> void:
		var adds: Dictionary = ctx.get("adds", {})
		adds[StringName(display_name)] = 9


func _loose_marble(board: Node3D) -> RigidBody3D:
	var marble := RigidBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	marble.add_child(shape)
	marble.freeze = true
	board.board.add_child(marble)
	marble.position = Vector3(0.0, 0.0, board.board_def.launch_z())
	return marble
