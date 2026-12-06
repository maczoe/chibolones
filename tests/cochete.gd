extends SceneTree
## W4/U1 (S13, S14): the Cohete vertical-slice unit — board 1 re-themed to
## Cohete (feria espacial / juegos artificiales, mechanics unchanged) and the
## cross-board fireworks score effect: on every embed, a firework trails from
## the hole's screen position to where the score appears and explodes with a
## burst sized by the score. For this first pass the effect runs on Cohete
## only (BoardDef.score_fx selects it, so every future board opts in as data).
## Run: godot --headless --path . --script res://tests/cochete.gd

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
	await _test_cohete_def()
	await _test_fireworks_on_embed()
	await _test_fireworks_on_every_board()
	await _test_fireworks_opt_out_is_data()
	await _test_firework_scene_is_the_reference()
	_finish()


func _finish() -> void:
	print("COCHETE FAIL" if failed else "COCHETE OK")
	quit(1 if failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	failed = true
	print("COCHETE FAIL: " + label)


# --- (a) Board 1 is Cohete (S14: mechanics unchanged) -----------------------


func _test_cohete_def() -> void:
	var def: BoardDef = content.board_def(0)
	_check(def != null, "board 1 should load a BoardDef")
	if def == null:
		return
	_check(def.theme_name == "Cohete", "board 1 theme should be Cohete, got '%s'" % def.theme_name)
	_check(
		def.score_fx == &"fireworks",
		"board 1 should select the fireworks score effect, got '%s'" % def.score_fx
	)
	# Mechanics unchanged: same board chassis the tutorial had (rows x cols,
	# row scores, no modifiers), only the identity and the fx changed.
	_check(def.cols == 5 and def.rows == 4, "Cohete keeps the classic grid")
	_check(def.modifiers.is_empty(), "Cohete carries no modifiers")
	_check(def.emblem != null, "Cohete needs an emblem texture")


# --- (b) The fireworks run on embed, sized by the score (S13) ---------------


func _test_fireworks_on_embed() -> void:
	game.start_run()
	game.current_board_in_run = 1
	var board: Node3D = (load("res://scenes/board/board.tscn") as PackedScene).instantiate()
	root.add_child(board)
	await physics_frame
	await physics_frame
	var juice: Object = _juice(board)
	_check(juice != null, "the board should carry its juice layer")
	if juice == null:
		board.queue_free()
		return
	juice.clear_fireworks()
	var hole := _free_hole(board)
	var marble := _loose_marble(board)
	embeds.clear()
	# The deferred ordering: real play reaches _embed inside the physics
	# tick; this suite runs between frames, so force the defer to watch
	# exactly the game sequence.
	board._force_score_defer = true
	board._embed(marble, hole)
	await physics_frame
	_check(board.fx_lock, "the animation should lock the controls")
	_check(
		embeds.size() == 0 and board.score_engine.total == 0,
		(
			"the score must wait for the show: bus sees %s, total is %d"
			% [str(embeds.size()), board.score_engine.total]
		)
	)
	var burst: Array = juice.firework_bursts()
	_check(burst.size() >= 1, "an embed should spawn a firework burst")
	var fw: Object = null
	if burst.size() >= 1:
		fw = burst[burst.size() - 1]
		_check(
			is_equal_approx(float(fw.get("power")), float(board.last_breakdown.base_value)),
			(
				"the rocket size should follow the marble's base score, got %s for %s"
				% [str(fw.get("power")), str(board.last_breakdown.base_value)]
			)
		)
		_check(
			fw.get("extra_bursts") == _mult_applications(board),
			(
				"every multiplier application should add an explosion, got %s for %s"
				% [str(fw.get("extra_bursts")), str(_mult_applications(board))]
			)
		)
		_check(
			fw.get("start_pos") != Vector2.INF,
			"the burst should start at the hole's screen position"
		)
		_check(fw.get("end_pos") != Vector2.INF, "the burst should end where the score appears")
	if fw != null:
		_check(fw.get_parent() == juice.fx_layer, "the burst should live in the juice fx layer")
	# The show ends, and only then the score lands and the controls unlock.
	await juice.fx_finished
	_check(
		embeds.size() == 1, "the embed score should land once the show ends, got %s" % str(embeds)
	)
	var expected: int = board.last_breakdown.final()
	_check(
		board.score_engine.total == expected,
		(
			"the HUD total should move only after the detonation, %d vs %d"
			% [board.score_engine.total, expected]
		)
	)
	# Phase 3: the controls come back only when the particles drain.
	await juice.drained
	_check(not board.fx_lock, "the controls should unlock when the animation ends")
	# Phase 2 vs 3 (playtest note): the score lands at the explosion, the
	# unlock waits for the particles to drain.
	_check(
		board.score_changed_at_explosion,
		"the score should land at the explosion instant, not after the particles"
	)
	# The new look (user-provided SingleFirework): the show fired real
	# shells through the detonation + staggered extra bursts.
	_check(
		fw != null and fw.get("burst_count") >= 1,
		(
			"the show should fire SingleFirework shells, got burst_count %s"
			% (str(fw.get("burst_count")) if fw != null else "none")
		)
	)
	board._force_score_defer = false
	board.settle_times.clear()
	board.queue_free()
	await physics_frame


# --- (c) Opt-in as data: a def without score_fx shows no fireworks ---------


func _test_fireworks_on_every_board() -> void:
	# W4 (user request): the fireworks are the game's general juice, so every
	# board fires them unless its def opts out. Board 2 (Cuerda) never asked
	# for the effect and must still show it.
	game.run_active = false
	var board: Node3D = (load("res://scenes/board/board.tscn") as PackedScene).instantiate()
	root.add_child(board)
	await physics_frame
	board.board_def = content.board_def(1)
	var every: BoardDef = content.board_def(1)
	_check(
		every.score_fx == &"fireworks",
		"a board that never set the effect should default to fireworks, got '%s'" % every.score_fx
	)
	var juice := _juice(board)
	if juice != null:
		juice.clear_fireworks()
	var hole := _free_hole(board)
	board._force_score_defer = true
	board._embed(_loose_marble(board), hole)
	await physics_frame
	if juice != null:
		_check(
			not juice.firework_bursts().is_empty(),
			"a non-Cohete board should still fire the general fireworks juice"
		)
	board.active_marbles.clear()
	board.settle_times.clear()
	board.queue_free()
	await physics_frame


func _test_fireworks_opt_out_is_data() -> void:
	# A def can still opt out: score_fx = &"" is the single, data-only switch.
	game.run_active = false
	var board: Node3D = (load("res://scenes/board/board.tscn") as PackedScene).instantiate()
	root.add_child(board)
	await physics_frame
	var mute: BoardDef = content.board_def(1).duplicate()
	mute.score_fx = &""
	board.board_def = mute
	var juice := _juice(board)
	if juice != null:
		juice.clear_fireworks()
	var hole := _free_hole(board)
	board._force_score_defer = true
	board._embed(_loose_marble(board), hole)
	await physics_frame
	if juice != null:
		_check(
			juice.firework_bursts().is_empty(),
			"a def that opts out (score_fx = '') should not fire fireworks"
		)
	board.active_marbles.clear()
	board.settle_times.clear()
	board.queue_free()
	await physics_frame


func _test_firework_scene_is_the_reference() -> void:
	# The shell lives in one scene: editing it changes every board's show.
	var path := "res://scenes/board/firework.tscn"
	_check(ResourceLoader.exists(path), "the firework shell should be a scene at %s" % path)
	if not ResourceLoader.exists(path):
		return
	var scene: PackedScene = load(path)
	var shell: Node = scene.instantiate()
	_check(
		shell.get_node_or_null("%SparksParticles") != null,
		"the shell scene should expose %SparksParticles for the sparks shape"
	)
	_check(
		shell.get_node_or_null("%FlashParticles") != null,
		"the shell scene should expose %FlashParticles for the flash"
	)
	_check(
		shell.get_script() != null,
		"the shell scene should carry the firework script"
	)
	shell.queue_free()


func _juice(board: Node3D) -> Object:
	for child in board.get_children():
		if child.has_method("firework_bursts"):
			return child
	return null


## How many +Mult / xMult applications the breakdown applied this embed:
## each one adds an explosion to the show.
func _mult_applications(board: Node3D) -> int:
	var breakdown: ScoreBreakdown = board.last_breakdown
	if breakdown == null:
		return 0
	return breakdown.add_mults.size() + breakdown.mults.size()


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
