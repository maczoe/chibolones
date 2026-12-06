extends CanvasLayer
## Board HUD, W3c (rework S6-S9): the whole fixed structure lives in
## scenes/board/hud.tscn — build the scene in the Godot editor, never in
## code. Left sidebar owns the run state (objective with progress, score,
## money, chibolones, the marble in hand and a scrollable bag); the top
## right rail lists the active prizes with their effect text; top center
## announces the board's rule; bottom center carries the helper and
## resolution messages; bottom left reserves the bonus slot. Script nodes
## are referenced with %Name (unique_name_in_owner), so the tree can be
## reorganized in the editor without touching this file. Dynamic content
## (bag rows, prize cards, consumable cards) is still built at runtime,
## because it depends on run state.

signal bag_selected(index: int)

## W4 debug end menu: REPETIR reloads the debug board, MODO DEBUG routes to
## the setup screen. The board wires them to Game.
signal debug_repeat_requested
signal debug_setup_requested

## Scene-referenced notes (kept as typed members so the board and the tests
## read the same objects the scene provides).
## Sidebar stat value labels.
var label_shots: Label
var label_score: Label
var label_target: Label
var label_money: Label
var label_breakdown: Label
var label_timer: Label
## Board identity: the name lives in the sidebar title, the rule text in
## the top-center cue.
var label_board_title: Label
var label_board_effects: Label
var cue_panel: PanelContainer
var prize_box: VBoxContainer
var consumable_box: VBoxContainer
var label_msg: Label
var power_bar: PowerBar
var end_overlay: ColorRect
var label_final: Label
var msg_tween: Tween
## Sidebar extras.
var label_shots_sub: Label
var hand_orb: TextureRect
var hand_name: Label
var hand_desc: Label
var bag_list: VBoxContainer
var bonus_box: HBoxContainer
var strip_panel: PanelContainer
## Objective progress (artboard bar under the target value).
var progress_bar: ProgressBar
var _objective := 0
## D9 objective state of the run board (null outside a run): the rework
## shows only the rising minimum as the target line.
var _objective_state: ObjectiveState = null
var _score := 0
## Generated orb placeholder textures, cached by color string.
var _orb_cache := {}


func _ready() -> void:
	# The scene owns the structure (rework S6): one %Name read per node the
	# script touches, no UI construction in code. Renaming a node in the
	# editor only means renaming it here once.
	label_shots = %label_shots
	label_shots_sub = %label_shots_sub
	label_score = %label_score
	label_target = %label_target
	label_money = %label_money
	label_breakdown = %label_breakdown
	label_timer = %label_timer
	label_board_title = %label_board_title
	label_board_effects = %label_board_effects
	cue_panel = %cue_panel
	prize_box = %prize_box
	consumable_box = %consumable_box
	label_msg = %label_msg
	power_bar = %power_bar
	end_overlay = %end_overlay
	debug_menu_box = %DebugMenu
	(%DebugRepeat as Button).pressed.connect(func(): debug_repeat_requested.emit())
	(%DebugSetup as Button).pressed.connect(func(): debug_setup_requested.emit())
	label_final = %label_final
	hand_orb = %hand_orb
	hand_name = %hand_name
	hand_desc = %hand_desc
	bag_list = %bag_list
	bonus_box = %bonus_box
	strip_panel = %strip_panel
	progress_bar = %progress_bar


func set_shots(left: int, total: int) -> void:
	label_shots.text = "%d/%d" % [left, total]
	var missing := maxi(total - left, 0)
	label_shots_sub.text = "quedan %d tiros" % missing if missing != 1 else "queda 1 tiro"


func set_score(value: int) -> void:
	_score = value
	label_score.text = str(value)
	_update_objective()


## W4 firework show, phase 2: the score lands at the detonation. The new
## number pops with a scale bounce and a hue sweep, so the read trails the
## explosion instead of a dry text swap.
func score_pop() -> void:
	var pop_hue := randf_range(0.0, 1.0)
	label_score.pivot_offset = label_score.size / 2.0
	var tween := create_tween()
	tween.set_parallel(true)
	label_score.scale = Vector2(0.7, 0.7)
	(
		tween
		. tween_property(label_score, "scale", Vector2.ONE, 0.28)
		. set_ease(Tween.EASE_OUT)
		. set_trans(Tween.TRANS_BACK)
	)
	tween.tween_method(
		func(h: float): label_score.modulate = Color.from_hsv(h, 0.5, 1.0), pop_hue, 0.0, 0.28
	)


## Run objective for this board. Boards played without a run (headless
## tests) pass 0 and no state, and show no objective stat. The rework (S2)
## shows the RISING MINIMUM as the target line for every board; a pattern
## (D9 kind) renders only as the optional jackpot announce in the effects
## line, never as the win condition.
func set_target(value: int, state: ObjectiveState = null) -> void:
	_objective = value
	_objective_state = state
	progress_bar.max_value = maxi(value, 1)
	_update_objective()
	var card := label_target.get_parent().get_parent()
	card.visible = value > 0


func _update_objective() -> void:
	var target_text := str(_objective)
	label_target.text = "%d / %s" % [_score, target_text]
	progress_bar.value = _score


func set_money(value: int) -> void:
	label_money.text = "$%d" % value


## Board identity: the name in the sidebar title, the rules in the
## top-center cue (hidden when the board carries no rule).
func set_board_title(board_name: String, effects: String, subtitle: String = "") -> void:
	label_board_title.text = board_name
	label_board_effects.text = effects
	cue_panel.visible = effects != ""


func set_selected_marble(def: MarbleDef) -> void:
	if def == null:
		hand_name.text = "-"
		hand_desc.text = ""
		return
	hand_name.text = def.display_name
	hand_desc.text = def.effect_description()
	hand_orb.texture = orb_for(_marble_color(def))


## The run bag, one button per owned marble with the active one
## highlighted. Duplicate defs collapse into one row with an x count.
## Rows are runtime state, so their buttons stay code-built (rework S6:
## only FIXED structure lives in the .tscn).
func set_bag(defs: Array[MarbleDef], active_index: int) -> void:
	for child in bag_list.get_children():
		child.queue_free()
	if defs.is_empty():
		return
	var counts := {}
	for def in defs:
		counts[def.id] = int(counts.get(def.id, 0)) + 1
	var shown := {}
	for i in defs.size():
		var def := defs[i]
		if shown.has(def.id):
			continue
		shown[def.id] = true
		var copies := int(counts[def.id])
		var text := def.display_name
		if copies > 1:
			text = "%s x%d" % [text, copies]
		var button := Button.new()
		button.text = text
		button.focus_mode = Control.FOCUS_NONE
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(0, 34)
		button.icon = orb_for(_marble_color(def))
		button.add_theme_font_size_override("font_size", 15)
		button.add_theme_color_override("font_color", Color("cdb8ff"))
		button.add_theme_color_override("font_hover_color", Color("ffe066"))
		button.add_theme_color_override("font_pressed_color", Color("ffe066"))
		button.add_theme_stylebox_override("normal", _bag_style(false))
		button.add_theme_stylebox_override("hover", _bag_style(false))
		button.add_theme_stylebox_override("pressed", _bag_style(false))
		if i == active_index:
			button.add_theme_color_override("font_color", Color("ffe066"))
			button.add_theme_stylebox_override("normal", _bag_style(true))
			button.add_theme_stylebox_override("hover", _bag_style(true))
			button.add_theme_stylebox_override("pressed", _bag_style(true))
		button.pressed.connect(func(): bag_selected.emit(i))
		bag_list.add_child(button)


func _bag_style(active: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("2d1a63") if active else Color(0.14, 0.08, 0.32, 0.6)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10.0
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	if active:
		style.border_color = Color("ffe066")
		style.set_border_width_all(2)
	return style


## Score math line (S4): the breakdown ScoreEngine produced for the last
## embed, as the strip's violet sub-line. Empty text hides it.
func set_breakdown(line: String) -> void:
	label_breakdown.text = line
	label_breakdown.visible = line != ""
	_update_strip()


## Cronometrado countdown; a negative value hides the line.
func set_timer(seconds_left: int) -> void:
	label_timer.visible = seconds_left >= 0
	if seconds_left >= 0:
		label_timer.text = "Tiempo: %d" % seconds_left


## Active prizes as rail cards: orb, name and what the prize does. Called
## again replaces the whole list. Cards are runtime state per run, so they
## stay code-built (rework S6: only FIXED structure lives in the .tscn).
func set_prizes(list: Array[PrizeDef], silenced: Array[String] = []) -> void:
	for badge in prize_box.get_children():
		prize_box.remove_child(badge)
		badge.queue_free()
	for prize in list:
		var dead: bool = silenced.has(prize.id)
		var card := _rail_card(Color("241552"), Color("2e1b58"), [10.0, 10.0, 8.0, 8.0])
		var column: VBoxContainer = card.get_child(0).get_child(1)
		var name_label := _hud_label(16, Color.WHITE)
		name_label.text = prize.display_name
		if dead:
			name_label.text += "  (SILENCIADO)"
			name_label.modulate = Color(1.0, 0.45, 0.45)
		column.add_child(name_label)
		var desc := _hud_label(14, Color("cdb8ff"))
		desc.text = prize.effect_description()
		if dead:
			desc.text = "El Diablo silencio este premio: su efecto no cuenta en este tablero."
			desc.modulate = Color(1.0, 0.55, 0.55)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(360, 0)
		column.add_child(desc)
		prize_box.add_child(card)


## D8/S10: consumables carried this run, under the prize rail, each with the
## key that spends it. Replaces the whole list on every change.
func set_consumables(list: Array[PrizeDef]) -> void:
	for badge in consumable_box.get_children():
		consumable_box.remove_child(badge)
		badge.queue_free()
	for i in list.size():
		var prize: PrizeDef = list[i]
		if prize == null:
			continue
		var card := _rail_card(Color("2a1d3d"), Color("ffcf5c"), [10.0, 10.0, 6.0, 6.0])
		var row: HBoxContainer = card.get_child(0)
		var column: VBoxContainer = row.get_child(1)
		var key_label := _hud_label(18, Color("ffcf5c"))
		key_label.text = str(i + 1)
		key_label.custom_minimum_size = Vector2(18, 0)
		row.add_child(key_label)
		row.move_child(key_label, 0)
		var name_label := _hud_label(15, Color.WHITE)
		name_label.text = "%s (1 uso)" % prize.display_name
		column.add_child(name_label)
		var desc := _hud_label(13, Color("cdb8ff"))
		desc.text = prize.effect_description()
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(340, 0)
		column.add_child(desc)
		consumable_box.add_child(card)


## One rail card of the prize/consumable rails: styled panel, an orb row
## and the text column the caller fills (orb, name, description).
func _rail_card(bg: Color, border: Color, margins: Array) -> PanelContainer:
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = margins[0]
	style.content_margin_right = margins[1]
	style.content_margin_top = margins[2]
	style.content_margin_bottom = margins[3]
	card.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	card.add_child(row)
	var orb := TextureRect.new()
	orb.texture = orb_for(Color("4deeea"))
	orb.custom_minimum_size = Vector2(32, 32)
	orb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	orb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(orb)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	row.add_child(column)
	return card


## Last message flashed, readable by tests and the HUD cue assertions.
var last_flash := ""


func flash(text: String) -> void:
	if msg_tween and msg_tween.is_valid():
		msg_tween.kill()
	last_flash = text
	label_msg.text = text
	label_msg.modulate.a = 1.0
	_update_strip()
	msg_tween = create_tween()
	msg_tween.tween_interval(2.0)
	msg_tween.tween_property(label_msg, "modulate:a", 0.0, 1.2)


func set_power_visible(value: bool) -> void:
	power_bar.visible = value


func set_power(value: float) -> void:
	power_bar.set_power(value)


func show_game_over(score: int, possible: int) -> void:
	label_final.text = "Puntaje total: %d de %d posibles" % [score, possible]
	end_overlay.visible = true
	flash("Fin de la ronda")


## Board lost inside a run: same overlay, the run objective as the measure
## (the rework minimum).
func show_defeat(score: int, objective: String) -> void:
	label_final.text = "Puntaje total: %d de %s necesarios" % [score, objective]
	end_overlay.visible = true
	flash("Te vencio el tablero")


## W4 debug end menu: the finished debug board keeps its end overlay (score
## readable) and shows the REPETIR / MODO DEBUG choice; a normal run board
## never shows it.
var debug_menu_box: HBoxContainer


func set_debug_end_menu(active: bool) -> void:
	debug_menu_box.visible = active


# --- Placeholder sprites ----------------------------------------------------


## A generated orb: filled circle with a darker rim, cached by color.
func orb_for(color: Color) -> ImageTexture:
	var key := color.to_html()
	if _orb_cache.has(key):
		return _orb_cache[key]
	var s := 32
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var center := Vector2(s / 2.0, s / 2.0)
	var radius := s / 2.0 - 1.0
	var rim := color.darkened(0.55)
	for y in s:
		for x in s:
			var dist := Vector2(x + 0.5, y + 0.5).distance_to(center)
			if dist <= radius:
				var pixel := rim if dist > radius - 2.5 else color
				# A little highlight where the "light" hits.
				if Vector2(x + 0.5, y + 0.5).distance_to(center + Vector2(-4, -4)) < 4.5:
					pixel = pixel.lightened(0.35)
				img.set_pixel(x, y, pixel)
	var tex := ImageTexture.create_from_image(img)
	_orb_cache[key] = tex
	return tex


## Placeholder marble color: the def's first palette color, cyan fallback.
func _marble_color(def: MarbleDef) -> Color:
	if def != null and not def.palette.is_empty():
		return def.palette[0]
	return Color("4deeea")


# --- Runtime-content helpers ------------------------------------------------


## Text label with the dark candy outline (runtime content only; the fixed
## labels of the scene are built by hud.tscn).
func _hud_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color("120b26"))
	label.add_theme_constant_override("outline_size", 5)
	return label


func _update_strip() -> void:
	strip_panel.visible = label_msg.text != "" or label_breakdown.visible
