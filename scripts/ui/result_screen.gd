extends Control
## Run summary (M1): the RESULT phase screen. Lost runs show what the player
## reached and offer a fresh run; a run that cleared board 20 offers the
## endless opt-in (GDD D6). State is read from Game, never passed around.
## Like the win screen (user request, 2026-11-08): translucent over the live
## board, the title plays alone for `title_delay` seconds, then the resumen
## and its buttons appear with focus on the first one. W3/U3 (rework S6-S9):
## the fixed structure lives in scenes/run/result.tscn — the summary lines
## are runtime content and stay code-built, the buttons do not.

@export_group("Pacing")
## Seconds the title stays alone before the resumen appears.
@export var title_delay := 2.5

var summary_box: VBoxContainer
var label_title: Label
var first_button: Button
var _lines_box: VBoxContainer
var _endless_button: Button
var _retry_button: Button


func _ready() -> void:
	# The scene owns the structure (rework S6): the %Name reads and the fixed
	# button wiring are all this screen needs before the title beat.
	summary_box = %summary_box
	label_title = %title_label
	_lines_box = %lines_box
	_endless_button = %endless_button
	_retry_button = %retry_button
	_endless_button.pressed.connect(_on_endless_pressed)
	_retry_button.pressed.connect(_on_retry_pressed)
	%back_button.pressed.connect(_on_menu_pressed)
	# Only one ending fits this run: the endless opt-in when it was won, a
	# fresh run when it was lost.
	label_title.text = "Run completa!" if Game.run_won else "Fin de la run"
	_endless_button.visible = Game.run_won
	_retry_button.visible = not Game.run_won
	first_button = _endless_button if Game.run_won else _retry_button
	_fill_summary()
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = title_delay
	timer.timeout.connect(_show_summary)
	add_child(timer)
	timer.start()


## Test/read seam: the resumen appears after the title beat.
func summary_visible() -> bool:
	return summary_box != null and summary_box.visible


## The summary rows depend on how the run ended, so they are runtime content
## (rework S6) built here from Game, one label per line.
func _fill_summary() -> void:
	for line in _summary_lines():
		var label := Label.new()
		label.text = line
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 28)
		label.add_theme_color_override("font_color", Color("ff6fb5"))
		label.add_theme_color_override("font_outline_color", Color("120b26"))
		label.add_theme_constant_override("outline_size", 8)
		_lines_box.add_child(label)


## After the title beat: reveal the resumen and hand focus to its first
## button, so keyboard/gamepad reach it right away.
func _show_summary() -> void:
	summary_box.visible = true
	if first_button != null:
		first_button.grab_focus()


## Summary lines: what the run achieved, and how it ended when it was lost.
func _summary_lines() -> Array[String]:
	var lines: Array[String] = []
	if Game.run_won:
		lines.append("Tableros superados: %d de %d" % [Game.BOARDS_PER_RUN, Game.BOARDS_PER_RUN])
	elif Game.endless_mode:
		# Endless loses show the 20 run boards plus the extra ones.
		var extra: int = maxi(0, Game.boards_cleared - Game.BOARDS_PER_RUN)
		lines.append(
			(
				"Tableros superados: %d (%d de la run + %d en infinito)"
				% [Game.boards_cleared, Game.BOARDS_PER_RUN, extra]
			)
		)
	else:
		lines.append("Tableros superados: %d" % Game.boards_cleared)
	lines.append("Dinero: $%d" % Game.money)
	if not Game.run_won:
		lines.append(
			"Te vencio el tablero %d (bloque %d)" % [Game.current_board_in_run, Game.block]
		)
	return lines


func _on_retry_pressed() -> void:
	# Game resets the run and moves back to board 1.
	Game.start_run()


func _on_endless_pressed() -> void:
	# Endless opt-in: the run continues past board 20 at the block-5 rate.
	Game.start_endless()


func _on_menu_pressed() -> void:
	Game.enter_menu()
