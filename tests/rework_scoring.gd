extends SceneTree
## Rework scoring formula test (rework S1/S3): Puntaje = Base * (1 + sum +Mult)
## * product(xMult), order enforced, retriggers repeat a source's math, and
## the HUD line explains itself. Run:
##   godot --headless --path . --script res://tests/rework_scoring.gd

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


func _run() -> void:
	# The reworked buckets must exist before the math tests can read them.
	if not _buckets_exist():
		print("REWORK SCORING FAIL" if failed else "REWORK SCORING OK")
		quit(1 if failed else 0)
		return
	_test_final_order()
	_test_mult_buckets_live_in_one_object()
	_test_action_and_describe()
	_test_retriggers_additive_and_mult()
	_test_retrigger_not_the_same_as_xmult()
	print("REWORK SCORING FAIL" if failed else "REWORK SCORING OK")
	quit(1 if failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	failed = true
	print("REWORK SCORING FAIL: " + label)


## The formula the rework names (S1/S3) needs its buckets on ScoreBreakdown;
## get() (not direct reads) keeps this test crash-free in the RED phase.
func _buckets_exist() -> bool:
	var probe := ScoreBreakdown.new()
	if probe.get("add_mults") == null:
		_check(false, "ScoreBreakdown should hold an add_mults bucket (+Mult)")
		return false
	if probe.get("retriggers") == null:
		_check(false, "ScoreBreakdown should hold a retriggers bucket")
		return false
	return true


# --- (a) Puntaje = (Base + adds) * (1 + addMults) * prod(xMults) --------------


func _test_final_order() -> void:
	var b := ScoreBreakdown.new()
	b.base_value = 10
	b.adds[&"Osito"] = 5
	b.add_mults[&"Dado"] = 0.0  # a +Mult of zero adds nothing
	b.add_mults[&"Estrella"] = 0.5
	b.mults[&"Trompo"] = 1.5
	# Order: flats first, then +Mult raises the flat sum, xMult multiplies last.
	# (10+5) * (1+0.5) * 1.5 = 15 * 1.5 * 1.5 = 34.
	_check(
		b.final() == 34, "(10 + 5) * (1 + 0.5) * 1.5 should be 34, got %d" % b.final()
	)
	# Without the +Mult the same throw scores 23: the +Mult acted (34 != 23).
	var plain := ScoreBreakdown.new()
	plain.base_value = 10
	plain.adds[&"Osito"] = 5
	plain.mults[&"Trompo"] = 1.5
	_check(
		plain.final() == 23, "(10 + 5) * 1.5 without +Mult should be 23, got %d" % plain.final()
	)
	_check(
		plain.final() != b.final(),
		"a +Mult of 0.5 must change the result, got %d twice" % b.final()
	)


# --- (b) The reworked buckets live in one object ------------------------------


func _test_mult_buckets_live_in_one_object() -> void:
	var b := ScoreBreakdown.new()
	b.base_value = 12
	b.mults[&"Canica de Vidrio"] = 2.0
	b.add_mults[&"Ganancia"] = 1.5
	_check(
		b.final() == 60, "12 * 2 * (1 + 1.5) should be 60, got %d" % b.final()
	)


# --- (c) acted()/describe() know the reworked buckets -------------------------


func _test_action_and_describe() -> void:
	var silent := ScoreBreakdown.new()
	silent.base_value = 7
	_check(not silent.acted(), "a breakdown with nothing acting did not act")
	_check(silent.describe() == "", "a silent breakdown should describe nothing")

	var b := ScoreBreakdown.new()
	b.base_value = 20
	b.adds[&"Osito"] = 5
	b.add_mults[&"Corona"] = 0.1
	b.mults[&"Trompo"] = 1.5
	b.retriggers[&"Fenix"] = 2
	var line := b.describe()
	for fragment in ["20", "+5 (Osito)", "+Mult x0.1 (Corona)", "x1.5 (Trompo)", "Fenix"]:
		_check(
			line.contains(fragment), "describe should mention '%s', got '%s'" % [fragment, line]
		)


# --- (d) retriggers repeat the source's own math ------------------------------


func _test_retriggers_additive_and_mult() -> void:
	# Two retriggers on a +Mult of 1.0 = the +Mult applied three times.
	var b := ScoreBreakdown.new()
	b.base_value = 10
	b.add_mults[&"Fenix"] = 1.0
	b.retriggers[&"Fenix"] = 2
	_check(b.final() == 40, "(10) * (1 + 3*1.0) with retriggers should be 40, got %d" % b.final())

	# Retriggers repeat flat adds too.
	var flat := ScoreBreakdown.new()
	flat.base_value = 10
	flat.adds[&"Osito"] = 5
	flat.retriggers[&"Osito"] = 1
	_check(
		flat.final() == 20, "(10) with Osito +5 twice should be 20, got %d" % flat.final()
	)


# --- (e) A retrigger never becomes a multiplier --------------------------------


func _test_retrigger_not_the_same_as_xmult() -> void:
	# Retriggers add more of the same source; an xMult multiplies. Applying the
	# same +Mult 1.0 twice is adding to the sum, not multiplying by 2.
	var a := ScoreBreakdown.new()
	a.base_value = 10
	a.add_mults[&"Llave"] = 1.0
	a.retriggers[&"Llave"] = 1
	var b := ScoreBreakdown.new()
	b.base_value = 10
	b.mults[&"Llave"] = 2.0
	_check(
		a.final() != b.final(),
		"retriggering +Mult 1.0 once (%d) should differ from x2 (%d)" % [a.final(), b.final()]
	)
	# 2 retriggers of +Mult 1.0 happens to equal a real x3 (3 = 1+1+1); that
	# equality is the formula working, not a bug.
