extends Node
## Juice layer of the board (M0.5 seed + W4 fireworks): subscribes to
## EventBus and adds immediate feedback — the embed thunk, the floating
## score popup, and the fireworks score effect (rework W4/U1, S13): on
## every embed a firework trails from the hole's screen position to where
## the score appears and explodes with a burst sized by the score.
## BoardDef.score_fx selects the effect as data; unknown or empty styles
## disable it, so every board opts in.
## Audio is synthesized in-project (data/audio/thunk.wav): no licensed
## assets, public-domain-equivalent.

const POPUP_RISE := 0.8
const POPUP_LIFE := 0.8

## Firework presentation (feria / juegos artificiales palette).
const FIREWORK_COLORS := [
	Color("fff3b0"),
	Color("ffd166"),
	Color("ef476f"),
	Color("4deeea"),
	Color("9ff0b5"),
]
const TRAIL_TIME := 0.55
const BURST_TIME := 1.2

var board: Node3D
var thunk: AudioStreamPlayer3D
var fx_layer: CanvasLayer
## Burst nodes alive right now, parented under fx_layer. The juice node
## owns the registry so tests can read and clear the effect.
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
	fx_layer.layer = 100
	board.add_child(fx_layer)
	EventBus.embed.connect(_on_embed)


func _on_embed(notch_index: int, value: int) -> void:
	if thunk.stream != null:
		thunk.play()
	_popup(notch_index, value)
	_spawn_firework(notch_index, value)


func _popup(notch_index: int, value: int) -> void:
	var pos: Vector3 = board.holes[notch_index].pos
	var label := Label3D.new()
	label.text = "+%d" % value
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


## W4/U1 (S13): the cross-board fireworks score effect. Trails from the
## hole's screen position to where the score appears (the HUD PUNTOS
## number), then explodes with a burst sized by the scored value. Every
## burst varies: petal palette, trail jitter and burst count are rolled
## per firework so it reads as a real festival firework.
func _spawn_firework(notch_index: int, value: int) -> void:
	var def: BoardDef = board.board_def
	if def == null or def.score_fx != &"fireworks":
		return
	var burst: FireworkBurst = FireworkBurst.new()
	burst.power = float(maxi(value, 1))
	burst.start_pos = _screen_hole_pos(notch_index)
	burst.end_pos = _screen_score_pos()
	fx_layer.add_child(burst)
	_bursts.append(burst)


## The hole's painted position, projected to screen space by the board
## camera (a little above the surface so the tracer leaves the notch).
func _screen_hole_pos(notch_index: int) -> Vector2:
	var cam := board.get_node_or_null("Camera") as Camera3D
	if cam == null or notch_index < 0 or notch_index >= board.holes.size():
		return Vector2.INF
	var pos: Vector3 = board.holes[notch_index].pos + Vector3(0, 0.25, 0)
	return cam.unproject_position(pos)


## Where the score appears: the HUD PUNTOS number, read from the hud
## scene's label rect once the layout pass has sized it.
func _screen_score_pos() -> Vector2:
	var hud: Object = board.get("hud")
	if hud == null or hud.get("label_score") == null:
		return Vector2.INF
	var rect: Rect2 = (hud.get("label_score") as Control).get_global_rect()
	return rect.get_center() if rect.size.x > 0.0 else Vector2.INF


## Burst nodes alive now; the newest one reads last.
func firework_bursts() -> Array:
	var alive: Array = []
	for burst in _bursts:
		if is_instance_valid(burst) and burst.get_parent() != null:
			alive.append(burst)
	_bursts = alive
	return alive


func clear_fireworks() -> void:
	for burst in _bursts:
		if is_instance_valid(burst):
			burst.queue_free()
	_bursts.clear()


class FireworkBurst:
	extends Node2D
	## One firework: tracer phase from start_pos to end_pos, then a radial
	## burst at end_pos. power is the scored value: it sizes the explosion.
	const TRAIL_POINTS := 14

	var power := 0.0
	var start_pos := Vector2.INF
	var end_pos := Vector2.INF

	var _t := 0.0
	var _phase_trail := true
	var _exploded := false
	var _past: PackedVector2Array = []
	var _trail_wobble := 0.0
	var _burst_count := 0
	var _hue_shift := 0.0

	func _ready() -> void:
		_trail_wobble = randf_range(-26.0, 26.0)
		_hue_shift = randf_range(-0.06, 0.06)
		_burst_count = int(clampf(24.0 + power * 1.8, 24.0, 130.0))

	func _process(delta: float) -> void:
		if start_pos == Vector2.INF or end_pos == Vector2.INF or power <= 0.0:
			queue_free()
			return
		_t += delta
		if _phase_trail and _t < TRAIL_TIME:
			_past.append(_trail_head())
			if _past.size() > TRAIL_POINTS:
				_past.remove_at(0)
			queue_redraw()
			return
		_phase_trail = false
		if not _exploded:
			_exploded = true
			_explode()
		queue_redraw()
		if _t > TRAIL_TIME + BURST_TIME:
			queue_free()

	## Head of the tracer on a rising quadratic arc from the hole to the
	## score, with gentle wobble so it never reads as a straight seam.
	func _trail_head() -> Vector2:
		var t := clampf(_t / TRAIL_TIME, 0.0, 1.0)
		var mid := (start_pos + end_pos) * 0.5 + Vector2(_trail_wobble, -90.0)
		var p1 := start_pos.lerp(mid, t)
		var p2 := mid.lerp(end_pos, t)
		var head := p1.lerp(p2, t)
		head.x += sin(_t * 34.0) * 6.0
		return head

	func _explode() -> void:
		var burst := CPUParticles2D.new()
		burst.one_shot = true
		burst.emitting = true
		burst.amount = _burst_count
		burst.lifetime = BURST_TIME
		burst.explosiveness = 1.0
		burst.spread = 180.0
		burst.gravity = Vector2(0, 340)
		burst.initial_velocity_min = 60.0 + power * 3.0
		burst.initial_velocity_max = 130.0 + power * 4.6
		burst.scale_amount_min = 2.4
		burst.scale_amount_max = 4.6
		burst.damping_min = 60.0
		burst.damping_max = 120.0
		burst.direction = Vector2.UP
		var ramp := Gradient.new()
		ramp.set_color(0, Color(1, 1, 1, 1))
		ramp.set_color(1, Color(1, 1, 1, 0))
		burst.color_ramp = ramp
		var colors := Gradient.new()
		colors.set_color(0, FIREWORK_COLORS[randi() % FIREWORK_COLORS.size()])
		colors.set_color(1, FIREWORK_COLORS[randi() % FIREWORK_COLORS.size()])
		burst.color_initial_ramp = colors
		burst.position = end_pos
		add_child(burst)

	func _draw() -> void:
		if _phase_trail:
			for i in _past.size():
				var p := _past[i]
				var age := float(i) / float(TRAIL_POINTS)
				draw_circle(p, 2.0 + age * 2.6, _palette(age))
			return
		# Flash of the explosion: a bright ball that fades as fast.
		var f := clampf((_t - TRAIL_TIME) * 3.2, 0.0, 1.0)
		var r := 18.0 + power * 0.9 + f * 26.0
		draw_circle(end_pos, r, Color(1, 1, 1, (1.0 - f) * 0.5))

	func _palette(age: float) -> Color:
		var base: Color = FIREWORK_COLORS[randi() % FIREWORK_COLORS.size()]
		base.h += _hue_shift
		base.a = 0.9 - age * 0.4
		return base
