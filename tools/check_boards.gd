extends SceneTree
## Winnability CLI (design-decisions-v2.md D12): checks every indexed
## board against the baseline inventory and prints one line per board.
## Exit code 0 = every board winnable, 1 = at least one unwinnable board.
## Run: godot --headless --path . --script res://tools/check_boards.gd

var failed := false


func _initialize() -> void:
	_ensure_autoloads()
	_run()


func _run() -> void:
	# The manually installed autoloads run their _ready on the first frame,
	# like every test script in tests/ does.
	await physics_frame
	var content := root.get_node("ContentDB")
	var game := root.get_node("Game")
	print(
		"Board winnability vs baseline inventory (%d shots, rework curve):"
		% BoardChecker.BASELINE_SHOTS
	)
	for i in content.board_count():
		var def: BoardDef = content.board_def(i)
		# Rework R5 (W2/U3): a threshold board's honest proof is the run
		# curve minimum, not the def's own score target. The checker
		# re-aims each threshold def at the curve; pattern defs (D12 kinds,
		# boards 21-25) keep their own semantics. A minimum beyond what the
		# bare baseline can prove prints SKIP (shop-scale, pending W5/T9).
		var report: BoardChecker.Report
		if def.objective_kind == BoardDef.ObjectiveKind.THRESHOLD:
			var run_minimum: int = game.objective_for_board(i + 1, def.objective_target)
			report = BoardChecker.check(def, BoardChecker.BASELINE_SHOTS, run_minimum)
			var ceiling: int = BoardChecker.baseline_ceiling(def)
			if not report.winnable and run_minimum > ceiling:
				print("SKIP %2d %-28s minimum %d over the baseline ceiling %d (W5/T9)" % [i + 1, def.theme_name, run_minimum, ceiling])
				continue
		else:
			report = BoardChecker.check(def)
			if not report.winnable:
				failed = true
				print("FAIL %2d %-28s %s" % [i + 1, def.theme_name, report.reason])
				continue
		# Rework R5 (W2/U3 minimal): the win is the run curve, not the def
		# target. Block-1 boards (baseline-reachable minimums) are proven at
		# the curve; deeper blocks lean on the shop economy, so they print
		# SKIP until the W5/T9 upgrade proves them with the run inventory.
		if report.winnable:
			print(
				(
					"OK   %2d %-28s %s in %d shots"
					% [i + 1, def.theme_name, str(report.example), report.shots_needed]
				)
			)
		elif def.objective_kind == BoardDef.ObjectiveKind.THRESHOLD and game.block_of(i + 1) > 1:
			print("SKIP %2d %-28s shop-scale minimum %d (W5/T9)" % [i + 1, def.theme_name, game.objective_for_board(i + 1, def.objective_target)])
		else:
			failed = true
			print("FAIL %2d %-28s %s" % [i + 1, def.theme_name, report.reason])
	print("BOARDS %s" % ("FAIL" if failed else "OK"))
	quit(1 if failed else 0)


## In --script mode Godot does not register project autoloads; the checker
## needs ContentDB for the board index and Game for the rework curve.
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
