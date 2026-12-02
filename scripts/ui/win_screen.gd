extends Control
## Win interstitial (user request, 2026-11-08): when a board is won the run
## plays a placeholder fanfare, shows a big GANADOR for a few seconds, then
## the board stats (puntuación, canicas restantes, dinero — all placeholder
## layout until the juice pass) and a CONTINUAR button that routes back into
## the run flow (Game.win_screen_continue: shop, or the run summary after
## board 20). W3/U3 (rework S6-S9): the fixed structure lives in
## scenes/run/win.tscn in the candy style of the other screens; the tree is
## edit-friendly and the script only fills the runtime stats.

@export_group("Pacing")
## Seconds the big GANADOR stays alone before the stats appear.
@export var title_delay := 2.5

var stats_box: VBoxContainer
var label_score: Label
var label_marbles: Label
var label_money: Label
var continue_button: Button


func _ready() -> void:
	# The scene owns the structure (rework S6): one %Name read per node the
	# script touches, no UI construction in code.
	stats_box = %stats_box
	label_score = %label_score
	label_marbles = %label_marbles
	label_money = %label_money
	continue_button = %continue_button
	continue_button.pressed.connect(_on_continue)
	_play_fanfare()
	# A Timer child dies with this scene, so freeing the screen early (a
	# test, or the player leaving) never fires into a dead callable.
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = title_delay
	timer.timeout.connect(_show_stats)
	add_child(timer)
	timer.start()


## Placeholder fanfare: the stream is a synthesized arpeggio in-project
## (data/audio/fanfare.wav), same approach as the thunk; swap the asset for
## a real fanfare in the juice pass.
func _play_fanfare() -> void:
	var player := AudioStreamPlayer.new()
	player.stream = load("res://data/audio/fanfare.wav")
	add_child(player)
	player.play()


## After the title beat: fill the placeholders from Game.last_win_stats and
## hand the focus to CONTINUAR so keyboard/gamepad reach it right away.
func _show_stats() -> void:
	var stats: Dictionary = Game.last_win_stats
	label_score.text = "Puntuacion: %d" % int(stats.get("score", 0))
	label_marbles.text = "Canicas restantes: %d" % int(stats.get("marbles_left", 0))
	label_money.text = "Dinero: $%d" % int(Game.money)
	stats_box.visible = true
	continue_button.visible = true
	continue_button.grab_focus()


func _on_continue() -> void:
	Game.win_screen_continue()
