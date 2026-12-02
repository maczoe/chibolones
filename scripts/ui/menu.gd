extends Control
## Title screen (M1): the fair is open, one button plays the run. Since M4 the
## library button opens the collection index (D11) with the menu as its back
## target. W3/U3 (rework S6-S9): the whole fixed structure — the candy panel,
## the title, the subtitle, the three entries and the controls hint — lives in
## scenes/menu/menu.tscn, editable in the Godot editor; this script only wires
## the buttons.

## Debug match setup (S1): one board played with a custom loadout.
const DEBUG_SCENE := "res://scenes/debug/debug_setup.tscn"
## Library index (D11; M4): the collection, with `return_to = "menu"`.
const LIBRARY_SCENE := "res://scenes/library/library.tscn"


func _ready() -> void:
	# The scene owns the structure (rework S6): one %Name read per node the
	# script touches, so the tree can be reorganised in the editor.
	%play_button.pressed.connect(_on_play_pressed)
	%debug_button.pressed.connect(_on_debug_pressed)
	%library_button.pressed.connect(_on_library_pressed)
	# Keyboard/gamepad navigation starts on the run button: arrows move
	# between the menu entries and SPACE/ENTER activates the focused one.
	%play_button.grab_focus()


func _on_play_pressed() -> void:
	# Game starts the run and moves to the board scene.
	Game.start_run()


func _on_debug_pressed() -> void:
	# The setup screen owns the pickers; Game only launches the match.
	get_tree().change_scene_to_file(DEBUG_SCENE)


func _on_library_pressed() -> void:
	# The screen reads `return_to` when it goes back, so it is set before the
	# scene enters the tree: from here, back lands on this menu.
	var screen := (load(LIBRARY_SCENE) as PackedScene).instantiate() as Control
	screen.return_to = "menu"
	get_tree().change_scene_to_node(screen)
