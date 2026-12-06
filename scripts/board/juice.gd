extends Node
## Juice layer of the board (M0.5 seed + W4 fireworks): subscribes to
## EventBus and adds immediate feedback — the embed thunk, the floating
## score popup, and the fireworks score effect (rework W4/U1, S13 + user
## playtest notes).
##
## Fireworks show, three phases (playtest notes):
##   1. The fused rocket flies a PRONOUNCED random arc from the hole's
##      screen position toward the score label.
##   2. At detonation the show reports fx_finished (the board applies the
##      score there, and the PUNTOS label plays its scale + hue pop).
##      A base explosion spread over the full circle, plus one extra
##      explosion per multiplier application, staggered.
##   3. The particles deploy and dim; only when the whole drain ends does
##      the show report drained, releasing the board's control lock.
## Explosion colors roll randomly each time. BoardDef.score_fx selects
## the effect as data; unknown or empty styles disable it, so every board
## opts in. Audio is synthesized in-project (data/audio/thunk.wav): no
## licensed assets, public-domain-equivalent.

const POPUP_RISE := 0.8
const POPUP_LIFE := 0.8

## Fuse palette of the rocket trail: encendida, de hollow a blanco.
const FUSE_COLORS := [
	Color("fff3b0"),
	Color("ffd166"),
	Color("ff9f45"),
	Color("ef6c33"),
]
## Explosion time, per burst.
const TRAIL_TIME := 0.55
## Seconds between one multiplier explosion and the next.
const STAGGER := 0.14

const FireworkScript := preload("res://scripts/board/firework.gd")
## The shell is a scene, not code: editing scenes/board/firework.tscn changes
## the fireworks of EVERY board at once (node structure + particle defaults).
const FIREWORK_SCENE := preload("res://scenes/board/firework.tscn")

signal fx_finished
signal drained

var board: Node3D
var thunk: AudioStreamPlayer3D
var fx_layer: CanvasLayer
## Shows rolled and not yet finished; fx_finished fires when it drains.
var _active_shows := 0
var _active_drains := 0
var _bursts: Array = []


func _ready() -> void:
	board = get_parent()
	thunk = AudioStreamPlayer3D.new()
	thunk.stream = load("res://data/audio/thunk.wav")
	thunk.volume_db = 2.0
	board.add_child(thunk)
	# Missing audio must never break the board (headless tests, failed import).
	if thunk.stream == null:
		push_warning("thunk.wav unavailable; embed sound disabled")
	fx_layer = CanvasLayer.new()
	fx_layer.name = "JuiceFX"
	# Same layer as the HUD (1): draws over the board, under any hosted
	# overlay scene (win/result use layer 2), so the fireworks never bury
	# GANADOR or the shop (playtest note).
	fx_layer.layer = 1
	board.add_child(fx_layer)
	EventBus.embed.connect(_on_embed)


func _on_embed(notch_index: int, value: int) -> void:
	if thunk.stream != null:
		thunk.play()
	_popup(notch_index, value)


func _popup(notch_index: int, value: int) -> void:
	# Espejo mirror scoring (W4/T2): a side embed credits the scored notch
	# with its own base PLUS the mirrored notch's value, so the text lands
	# on BOTH holes — each showing its own contribution, never the total.
	var breakdown: ScoreBreakdown = board.get("last_breakdown")
	var mirror_value := 0
	if breakdown != null:
		for source in breakdown.adds:
			if String(source) == "Espejo":
				mirror_value = int(breakdown.adds[source])
	if mirror_value > 0 and board.board_def != null:
		var scored: Dictionary = _hole_by_index(notch_index)
		if not scored.is_empty():
			var mirror_col: int = int(board.board_def.cols) - 1 - int(scored.col)
			var mirror_index: int = int(scored.row) * int(board.board_def.cols) + mirror_col
			if mirror_index != notch_index:
				var mirror: Dictionary = _hole_by_index(mirror_index)
				if not mirror.is_empty():
					_spawn_popup(notch_index, int(breakdown.base_value))
					_spawn_popup(mirror_index, mirror_value)
					return
	_spawn_popup(notch_index, value)


## Holes carry their layout index (grid position, or the elevated basket's
## rows*cols slot); Bassket's closed ramp lanes drop array positions out of
## sync with it, so lookup matches the field, not the subscript.
func _hole_by_index(notch_index: int) -> Dictionary:
	for hole in board.holes:
		if int(hole.index) == notch_index:
			return hole
	return {}


## One floating score label above a notch. The twin popups share the same
## rise-and-fade tween as the single one had.
func _spawn_popup(notch_index: int, shown: int) -> void:
	var hole: Dictionary = _hole_by_index(notch_index)
	if hole.is_empty():
		return
	var pos: Vector3 = hole.pos
	var label := Label3D.new()
	label.text = "+%d" % shown
	label.font_size = 140
	label.pixel_size = 0.0025
	label.modulate = Color("ffe066")
	label.outline_size = 24
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = pos + Vector3(0, 0.45, 0)
	board.add_child(label)
	var tween := create_tween()
	tween.set_parallel(true)
	(
		tween
		. tween_property(label, "position:y", label.position.y + POPUP_RISE, POPUP_LIFE)
		. set_ease(Tween.EASE_OUT)
		. set_trans(Tween.TRANS_CUBIC)
	)
	tween.tween_property(label, "modulate:a", 0.0, POPUP_LIFE).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(label.queue_free)


## W4/U1 (S13 + playtest notes): the cross-board fireworks score effect.
## The board launches the show — before the score applies, real play defers
## the apply to fx_finished so the HUD and the win/loss wait for the
## explosion. The rocket size follows the marble's base score and every
## multiplier application in this embed's breakdown adds an explosion to
## the finale.
func show_firework(notch_index: int) -> bool:
	var def: BoardDef = board.board_def
	if def == null or def.score_fx != &"fireworks":
		return false
	var breakdown: ScoreBreakdown = board.get("last_breakdown")
	var base: float = float(breakdown.base_value) if breakdown != null else 0.0
	if base <= 0.0:
		return false
	var extra := breakdown.add_mults.size() + breakdown.mults.size() if breakdown != null else 0
	var burst: FireworkShow = FireworkShow.new()
	burst.power = base
	burst.extra_bursts = extra
	burst.start_pos = _screen_hole_pos(notch_index)
	burst.end_pos = _screen_score_pos()
	burst.finished.connect(_on_show_finished)
	burst.drained.connect(_on_show_drained)
	fx_layer.add_child(burst)
	_bursts.append(burst)
	_active_shows += 1
	_active_drains += 1
	return true


## When every show rolled so far has detonated, the score may land.
func _on_show_finished() -> void:
	_active_shows = maxi(_active_shows - 1, 0)
	if _active_shows == 0:
		fx_finished.emit()


## When every show's particles have drained, the controls come back.
func _on_show_drained() -> void:
	_active_drains = maxi(_active_drains - 1, 0)
	if _active_drains == 0:
		drained.emit()


## The hole's painted position, projected to screen space by the board
## camera (a little above the surface so the rocket leaves the notch).
func _screen_hole_pos(notch_index: int) -> Vector2:
	var cam := board.get_node_or_null("Camera") as Camera3D
	var hole: Dictionary = _hole_by_index(notch_index)
	if cam == null or hole.is_empty():
		return Vector2.INF
	var pos: Vector3 = hole.pos + Vector3(0, 0.25, 0)
	return cam.unproject_position(pos)


## Where the score appears: the HUD PUNTOS number, read from the hud
## scene's label rect once the layout pass has sized it.
func _screen_score_pos() -> Vector2:
	var hud: Object = board.get("hud")
	if hud == null or hud.get("label_score") == null:
		return Vector2.INF
	var rect: Rect2 = (hud.get("label_score") as Control).get_global_rect()
	return rect.get_center() if rect.size.x > 0.0 else Vector2.INF


## Burst nodes rolled by this board (mostly for tests).
func firework_bursts() -> Array:
	return _bursts.duplicate()


func clear_fireworks() -> void:
	for burst in _bursts:
		if is_instance_valid(burst):
			burst.queue_free()
	_bursts.clear()
	_active_shows = 0
	_active_drains = 0


class FireworkShow:
	extends Node2D
	## One fireworks show: fuse-colored rocket from start_pos to end_pos,
	## then the finale — a base explosion sized by power plus extra_bursts
	## staggered explosions (one per multiplier application). Colors are
	## rolled randomly; the rocket trail burns in the fuse palette.
	signal finished
	signal drained

	var power := 0.0
	var extra_bursts := 0
	var start_pos := Vector2.INF
	var end_pos := Vector2.INF
	## Test evidence (W4): how many SingleFirework shells this show has
	## fired (base + one per multiplier application).
	var burst_count := 0

	var _t := 0.0
	var _phase_trail := true
	var _exploded := false
	var _past: PackedVector2Array = []
	var _trail_wobble := 0.0
	## Lateral control point of the quadratic arc, relative to the start-
	## end midpoint: rolled per show so the rocket bends hard one way or
	## the other — a pronounced festival arc (playtest note).
	var _arc_bend := 0.0

	func _ready() -> void:
		_trail_wobble = randf_range(-26.0, 26.0)
		_arc_bend = randf_range(-220.0, 220.0)
		# A show whose geometry never resolved still ends: no silent lock.
		if start_pos == Vector2.INF or end_pos == Vector2.INF or power <= 0.0:
			var bail := get_tree().create_timer(0.05)
			bail.timeout.connect(func(): _end_show())

	func _process(delta: float) -> void:
		if start_pos == Vector2.INF or end_pos == Vector2.INF or power <= 0.0:
			return
		_t += delta
		if _phase_trail and _t < TRAIL_TIME:
			_past.append(_trail_head())
			if _past.size() > 14:
				_past.remove_at(0)
			queue_redraw()
			return
		_phase_trail = false
		if not _exploded:
			_exploded = true
			_finale()
		queue_redraw()
		if _t > TRAIL_TIME + _show_time():
			_end_show()

	func _end_show() -> void:
		drained.emit()
		queue_free()

	func _show_time() -> float:
		return (
			float(FireworkScript.SIZE_CONFIGS[_size_for(power)]["lifetime"])
			+ extra_bursts * STAGGER
			+ 0.15
		)

	## Head of the rocket on a quadratic arc from the hole to the score:
	## the control point swings far off the chord (per-show roll), so the
	## flight reads as a pronounced curve, never a straight seam.
	func _trail_head() -> Vector2:
		var t := clampf(_t / TRAIL_TIME, 0.0, 1.0)
		var span := end_pos - start_pos
		var mid := (
			(start_pos + end_pos) * 0.5
			+ span.orthogonal().normalized() * _arc_bend
			+ Vector2(_trail_wobble, -30.0 - span.y * 0.15)
		)
		var p1 := start_pos.lerp(mid, t)
		var p2 := mid.lerp(end_pos, t)
		var head := p1.lerp(p2, t)
		head.x += sin(_t * 34.0) * 6.0
		return head

	## Base explosion at the score (sized by power) plus one extra
	## explosion per multiplier application, spread over the finale.
	func _finale() -> void:
		finished.emit()  # phase 2: the score lands at the detonation
		_burst(end_pos, power)
		for i in extra_bursts:
			var delay := 0.05 + i * STAGGER
			var t := get_tree().create_timer(delay)
			var offset := (
				Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _show_radius(power) * 0.8
			)
			var at: Vector2 = end_pos + offset
			t.timeout.connect(func(): _burst(at, power * 0.6))

	## One SingleFirework shell: a fresh node per burst (shows are
	## transient), fired at the tier the power maps to, auto-freed after
	## its own lifetime.
	func _burst(at: Vector2, scaled_power: float) -> void:
		if not is_inside_tree():
			return
		var size := _size_for(scaled_power)
		var shell: Object = FIREWORK_SCENE.instantiate()
		add_child(shell)
		burst_count += 1
		shell.trigger_explosion(at, size)
		var life := float(FireworkScript.SIZE_CONFIGS[size]["lifetime"])
		get_tree().create_timer(life + 0.1).timeout.connect(
			func():
				if is_instance_valid(shell):
					shell.queue_free()
		)

	## Score tier -> shell tier (row paints run 10..50 on Cohete; boss
	## boards climb higher).
	func _size_for(base: float) -> int:
		if base <= 15.0:
			return FireworkScript.ExplosionSize.PEQUENA
		if base <= 35.0:
			return FireworkScript.ExplosionSize.MEDIANA
		if base <= 90.0:
			return FireworkScript.ExplosionSize.GRANDE
		return FireworkScript.ExplosionSize.MEGA

	func _show_radius(base: float) -> float:
		return clampf(14.0 + base * 0.55, 16.0, 90.0)

	func _draw() -> void:
		if not _phase_trail:
			return
		# The rocket burns as a lit fuse: bright hollow-core sparks.
		for i in _past.size():
			var p := _past[i]
			var age := float(i) / float(14.0)
			draw_circle(p, 2.0 + age * 2.4, _fuse_color(age, 1.0 - age * 0.35))

	func _fuse_color(age: float, alpha: float) -> Color:
		var color: Color = FUSE_COLORS[mini(int(age * FUSE_COLORS.size()), FUSE_COLORS.size() - 1)]
		color.a = clampf(alpha, 0.0, 1.0)
		return color
