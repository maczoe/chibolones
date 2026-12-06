extends Node3D
## Board scene: one chibolones board built from a BoardDef, with the POC
## throw flow (aim -> tilt -> power -> flight) and physics capture.
## Presentation and physics only: the score lives in a ScoreEngine child,
## cross-cutting events go through the EventBus, and run flow belongs to
## the Game autoload. Behavior matches the POC one to one.
##
## The fixed 3D structure (room, lighting rig, camera, cabinet, aim marker and
## guide, deck art, wall bulbs and every runtime container) lives in
## scenes/board/board.tscn (rework S6), so it is editable in the editor:
## _ready binds the %Name references and paints this board's BoardDef geometry
## and palette onto those nodes. The notch unit is scenes/board/hole.tscn and
## the marble unit is scenes/board/marble.tscn.

const MarbleFactory := preload("res://scripts/board/marble_factory.gd")
const HoleScene := preload("res://scenes/board/hole.tscn")
const ScoreEngineScript := preload("res://scripts/scoring/score_engine.gd")

const ChestChoiceScript := preload("res://scripts/board/chest_choice.gd")
const BoardThemeScript := preload("res://scripts/board/board_theme.gd")
## Seconds between two bonificador announcements at board start.
const ANNOUNCE_DELAY := 1.2
## W3 marble force constants: Remolino's center pull and Teledirigida's
## homing steer, both scaled by the marble mass like the wind.
const REMOLINO_PULL_SCALE := 6.0
const HOMING_PULL := 8.0
## D10 chests (S12): the trigger is generous on the horizontal plane so the
## marble rolls over it, and blind above it so a body that fell through the
## deck opens nothing. A trigger, never a collider: it must not deflect.
const CHEST_TRIGGER_RADIUS := 0.28
const CHEST_TRIGGER_HEIGHT := 0.4
## The gold box resting on the deck, small enough to read as a pickup and
## wide enough to see behind the last notch row.
const CHEST_SIZE := Vector3(0.34, 0.22, 0.34)
const CHEST_COLOR := Color("ffcc33")
## The hidden chest keeps clear of the fixed one, so two chests never stack
## into one unreadable box. A colliding placement is rolled again.
const CHEST_CLEARANCE := 0.6
const CHEST_SPAWN_TRIES := 8
## Reveal (S17): the chest pops and spins under the wheel, which owns the fold
## for the whole find. The whole animation stays far inside the 2-3 s the throw
## loop can afford.
const CHEST_POP := 0.18
const CHEST_SPIN_TIME := 0.6
const CHEST_SETTLE := 0.2
const CHEST_POP_SCALE := 1.25

enum ThrowState { AIM, TILT, POWER, FLIGHT, ROUND_OVER, CAMERA }

var board_def: BoardDef
var rules: ShootingRules
## Base marble def: it drives the board geometry (notch size) and is the
## fallback when the run has no ammo yet (headless tests, no start_run).
var marble_def: MarbleDef
## Ammo slot of the marble the next throw uses; Up/Down swaps it while aiming.
var selected_ammo_index := 0
## Walls the marble hit this throw: prizes multiply their own score once per
## wall from this count, inside the hook contract.
var wall_hits := 0
## Bonificador wall multiplier accumulated this throw (Cuerda = x1.2 per
## wall). The pipeline reads it as one mult source, so the total math is the
## same product the M1 board computed inline.
var wall_mult := 1.0
var wall_mult_announced := false
var launched_def: MarbleDef  # def of the marble in flight, for score_mult
## W3 marble effects: the homing target picked at launch (empty when the
## throw is not Teledirigida), the score this throw produced and the score
## the previous throw produced (Espejo copies it, only when > 0).
var homing_target: Dictionary = {}
var throw_score := 0
var last_throw_score := 0
## Breakdown of the last embed (W4/U1): the fireworks show reads the base
## score and the +Mult/xMult applications from here (set before the embed
## event, cleared with the throw).
var last_breakdown: ScoreBreakdown
## True while a score fx show plays: the player controls go quiet until the
## juice layer reports fx_finished (playtest note).
var fx_lock := false
## Test seam: when a suite runs outside the physics step it can turn the
## deferred fireworks apply on to watch the exact real-game ordering.
var _force_score_defer := false
## El Yoyo: descend this far below the marble's own z peak to arm the
## returning x2 (the ramp lost its marble; it is coming back).
const YOYO_RETURN_DESCENT := 0.08
## El Yoyo: climb this far above the peak to clear a returning flag --
## going up again is not the return.
const YOYO_RECLIMB_CLEAR := 0.05

## True only while _update_flight scans the marbles in the physics tick:
## the real-play discriminator for deferring the score apply behind the
## fireworks show.
var _in_marble_scan := false
## Test evidence (W4): set by the deferred apply when it fires at the
## explosion instant (phase 2), not after the particle drain (phase 3).
var score_changed_at_explosion := false
## Throws resolved to a final outcome this board (refunds don't count):
## the boleto reads it to know the first throw.
var resolved_throws := 0

var state: ThrowState = ThrowState.AIM
## Throws the board has: the run inventory size at board start (S9), or the
## rules baseline when the board is played outside a run.
var shots_total := 0
var shots_left := 0
## The launched marble was already taken from the ammo: one consumption per
## throw, whatever resolves it.
var throw_consumed := false
## D8/S9: capture-threshold scale the current board's instant consumable set
## (Muñeco de Nieve x0.5). One board only; a new board starts at 1.0.
var consumable_skip_scale := 1.0
var aim_x := 0.0
var aim_limit := 0.0
var shot_tilt := 0.0
## Tilt acceleration (user request, 2026-11-08): how long the current
## direction has been held, and which direction that is. Releasing or
## reversing resets both, so taps and reversals give fine adjustment.
var tilt_hold_time := 0.0
var tilt_last_dir := 0.0
var tilt_max_left := 0.0  # per-side aim limits, so the guide cannot point
var tilt_max_right := 0.0  # past the side walls from this launch spot
var power := 0.0
var power_dir := 1.0
var pending_result := ""  # resolution message flashed when the volley ends
var launch_timer := 0.0
var throw_index := 0

var board: Node3D
var score_engine: ScoreEngine
var hud: Node
## Board's juice layer (scripts/board/juice.gd): fireworks shows and fx_lock
## lifecycle.
var juice: Node
## Bonificadores of this board (BoardModifierDef). Tests and future board
## defs inject the list before the node enters the tree; otherwise the run
## asks Game for the board's modifiers.
var modifier_override: Array[BoardModifierDef] = []
var board_theme: BoardTheme
## Parent of the notch visuals: Trapecio sways this node and the hole
## positions together, so capture keeps working in board-local space.
var notch_root: Node3D
## Containers the runtime fills: the launched/embedded marbles (board-local, so
## the tilted surface frames them), the chest pickups and the fair bulbs of the
## cabinet edges. The scene owns them so a developer can move them in the
## editor; the runtime only adds the units it spawns.
var marble_root: Node3D
var chest_root: Node3D
var bulb_root: Node3D
## Anchor for the wind cue (S12): the backdrop chevrons are today's indicator,
## the empty anchor marks where a 3D wind visual attaches.
var wind_anchor: Node3D
var announce_timer: Timer
## Board-start cues waiting for their turn (board number and name, one per
## bonificador), spaced by ANNOUNCE_DELAY.
var announce_queue: Array[String] = []

## Controls guides (the opening controls line and the per-step hints) stay
## hidden during normal play: the tutorial (when it exists) can turn them
## on, and 20 s without any action bring them back on their own (user
## request, 2026-11-08).
const PAUSE_SCENE := "res://scenes/pause/pause_menu.tscn"

var tutorial_mode := false
const GUIDE_IDLE_SECONDS := 20.0
const CONTROLS_HINT := "Movi con <- -> y apreta ESPACIO para elegir la posicion"
var idle_time := 0.0
var idle_guide_shown := false
## Run objective for this board: 0 when the board is played outside a run
## (headless tests, --script mode), which keeps the plain POC round over.
var run_objective := 0
## D9 objective of the run board (null outside a run): the win check, the
## HUD target line and the defeat label all read this one state, so every
## objective kind lives in exactly one place.
var objective_state: ObjectiveState = null
## REWORK R3: the optional jackpot's own state. True once paid this board;
## a pattern break (score bending past the exact target) re-arms it, so a
## re-satisfying climb pays again instead of losing the bonus forever.
var jackpot_paid := false
## The win/loss of this board was already reported to the Game run flow.
var board_result_sent := false
var launch_marker: MeshInstance3D
## Base capture assist range: only notches closer than this pull (see
## BoardDef.capture_pull); beyond it the throw flies untouched.
const CAPTURE_PULL_RANGE := 0.5
## Force scale, matching the Iman magnet's convention (design 1.0 reads as
## a mild pull; the base assist uses 0.4).
const CAPTURE_PULL_FORCE_SCALE := 4.0
## An embedded marble is a dead obstacle: arriving marbles must lose energy
## on it instead of ping-ponging until the throw times out (user request,
## 2026-11-08).
const EMBED_BOUNCE := 0.1
const EMBED_FRICTION := 0.9
## Stuck detector: a marble that barely displaces for STUCK_CHECKS checks
## spaced STUCK_CHECK_INTERVAL apart is lost with the settle presentation,
## so magnet/wind oscillations never hang the throw to the 15 s timeout.
const STUCK_CHECK_INTERVAL := 0.5
const STUCK_DISTANCE := 0.1
const STUCK_CHECKS := 4
## UFO abduction of a lost marble: it rises on the world vertical inside a
## fading light beam, then frees itself. Presentation only: the throw
## resolution does not wait for the animation (user request, 2026-11-08).
const ABDUCT_HEIGHT := 2.6
const ABDUCT_TIME := 1.2
const ABDUCT_COLOR := Color(0.35, 0.9, 1.0)
var shot_guide: Node3D
## Backdrop material of the back wall: the only one that carries the wind
## chevron arrows (Ventoso), driven by wind_dir / wind_arrow uniforms.
var backdrop_arrows_mat: ShaderMaterial
var wind_fade_tween: Tween
var skirt: MeshInstance3D
var bulbs: Array[MeshInstance3D] = []
var bulb_on_mat: StandardMaterial3D
var bulb_off_mat: StandardMaterial3D
var bulb_clock := 0.0
var celebrate_left := 0.0
var cam: Camera3D
var cam_look_target: Vector3
var cam_orbit_radius := 8.0
var cam_azimuth_deg := 0.0  # 0 = in front of the player edge
var cam_elev_deg := 0.0  # elevation over the surface plane
var cam_default_elev_deg := 0.0
var holes: Array[Dictionary] = []  # {pos, score, occupied}
## D10 chests on the deck: {pos, opened, node}. Board-local like `holes`,
## which is the space the flight loop checks them in.
var chests: Array[Dictionary] = []
## S11/S18: the wheel panel while a chest reveals, null otherwise (headless
## tests read it off the board).
var chest_choice: CanvasLayer = null
var active_marbles: Array[RigidBody3D] = []
var settle_times := {}  # marble -> seconds under slow speed
## Stuck-detector checkpoints: marble -> {"pos": Vector3, "checks": int}.
var stuck_track := {}


func _ready() -> void:
	board_def = ContentDB.board_def(_board_def_index())
	rules = ContentDB.rules()
	marble_def = ContentDB.marble_def("common")
	# W3 contract: relay throw endings to the prizes with the board in ctx.
	EventBus.throw_ended.connect(_on_throw_ended_event)
	# Run context: a board played inside a run aims at that board's objective,
	# spends the marble inventory and reports its result to Game. A board
	# opened without a run (headless tests) has no objective and keeps the
	# plain round-over overlay.
	if _inventory_mode():
		# R3: every run board is won at the run's rising minimum, whatever
		# kind the def builds; an exact/pattern objective only adds the
		# optional jackpot pattern on top of it.
		run_objective = Game.objective_for_board(
			Game.current_board_in_run,
			board_def.objective_target if board_def.objective_target > 0 else 60
		)
		# The pattern (kinds beyond THRESHOLD) stays unscaled: its number is
		# a raw jackpot (EXACT =21), never a defeat.
		objective_state = ObjectiveState.for_def(board_def)
		# S5: the ammo is the whole run inventory again. The ammo is the throw
		# budget (S9), so rules.shots_per_board stays untouched for the boards
		# played without a run. Globo's extra throw joins the budget (W3).
		Game.begin_board()
		shots_total = Game.ammo.size() + _prize_extra_throws()
	else:
		shots_total = rules.shots_per_board
	selected_ammo_index = _common_ammo_index()
	shots_left = shots_total
	aim_limit = board_def.width / 2.0 - board_def.aim_limit_margin
	# Bonificadores first: the wall bounce rule must be in place before the
	# walls are built, and every other rule reads the same state later.
	board_theme = BoardThemeScript.new()
	board_theme.name = "BoardTheme"
	add_child(board_theme)
	board_theme.setup(self, _board_modifiers())
	# The fixed structure is the scene's (rework S6): bind the %Name refs, then
	# paint this board's geometry and palette onto them.
	_bind_scene_structure()
	_apply_environment_theme()
	_apply_board_structure()
	score_engine = ScoreEngineScript.new()
	add_child(score_engine)
	hud = (load("res://scenes/board/hud.tscn") as PackedScene).instantiate()
	add_child(hud)
	# D9: every score change re-evaluates the objective (list goals count
	# exactly once per score change; the win never waits a flight frame).
	# Connected before the HUD so the target line already shows the next
	# list goal when the HUD renders.
	score_engine.score_changed.connect(_on_score_changed)
	score_engine.score_changed.connect(hud.set_score)
	EventBus.embed.connect(_on_embed_celebrate)
	EventBus.wall_hit.connect(_on_wall_hit)
	var fx: Node = preload("res://scripts/board/juice.gd").new()
	add_child(fx)
	juice = fx
	juice.drained.connect(func(): fx_lock = false)
	hud.set_shots(shots_left, shots_total)
	# A run board that opens with an empty bag is unplayable: extra throws from
	# prizes would otherwise sit there as 0/n chibolones with no game over
	# (user report, 2026-12-06). Deferred so the board finishes building.
	if _out_of_ammo():
		_round_over.call_deferred()
	hud.set_target(run_objective, objective_state)
	hud.set_money(Game.money)
	Game.money_changed.connect(hud.set_money)
	_refresh_prizes()
	hud.set_consumables(Game.consumables)
	_refresh_hand()
	# El Diablo (W4): this boss silences one random permanent prize for the
	# whole board. The card stays on the rail, crossed out, and every effect
	# path reads Game.active_prizes() so the silenced one never applies.
	if board_def.modifiers.has(&"diablo"):
		var silenced: PrizeDef = Game.silence_random_prize()
		if silenced != null:
			var dead_list: Array[String] = [Game.silenced_prize_id]
			hud.set_prizes(Game.prizes, dead_list)
			hud.flash("El Diablo silencio: %s" % silenced.display_name)
	# W3c HUD: the board rule goes to the top-center cue, the name to the
	# sidebar title with the run subtitle.
	hud.set_board_title(board_def.theme_name, _effects_line(), _board_subtitle())
	# The bag list selects a marble with a click.
	hud.bag_selected.connect(_on_bag_selected)
	# W4 debug end menu: in a debug match the end overlay gains the
	# REPETIR / MODO DEBUG choice, wired to Game like every screen. The flag
	# lives in Game: begin_board clears it, so REPETIR re-arms the menu.
	if Game.debug_mode:
		hud.set_debug_end_menu(true)
	hud.debug_repeat_requested.connect(func(): Game.restart_board())
	hud.debug_setup_requested.connect(Game.debug_back_to_setup)
	# Bonificador announcements: one cue per modifier, queued so a boss board
	# with two rules still reads (the board emits modifier_active once each).
	announce_timer = Timer.new()
	announce_timer.one_shot = true
	announce_timer.wait_time = ANNOUNCE_DELAY
	announce_timer.timeout.connect(_on_announce_timeout)
	add_child(announce_timer)
	EventBus.modifier_active.connect(_on_modifier_active)
	EventBus.throw_timer_tick.connect(hud.set_timer)
	# Opening cues: which board this is and its rules. The controls guide
	# stays quiet until the tutorial asks for it or idle brings it back
	# (_tick_idle).
	_queue_announcement("Tablero %d: %s" % [_board_number(), board_def.theme_name])
	board_theme.announce()
	# Ventoso cue: the arrows turn on for the whole aiming turn and the queue
	# carries the text the same way the other board-start cues do.
	_show_wind_indicator(true)
	# The board opens in AIM, so the Cronometrado clock starts with it (boards
	# without the rule ignore this).
	_reset_step_timer()
	if OS.is_debug_build():
		print(_diag_line("start"))


## S21: diagnostics only, no behavior. The playtest report "en la run ahora no
## se puede ganar ni perder" is state no test reproduces, so the board prints
## one line at its start and one when the round ends (debug builds only) with
## every condition that decides whether it reports: the run phase, the run
## flag, the throw mode, the objective, the shot counters, the ammo and whether
## the result was already sent. If a run board never routes its ending, the
## missing or wrong line names the condition.
func _diag_line(tag: String) -> String:
	return (
		(
			("BOARD %s: phase=%s run_active=%s inventory_mode=%s objective=%s")
			% [
				tag,
				str(Game.Phase.find_key(Game.phase)),
				str(Game.run_active),
				str(_inventory_mode()),
				"set" if objective_state != null else "none",
			]
		)
		+ (
			(" shots=%d/%d ammo=%d result_sent=%s")
			% [shots_left, shots_total, Game.ammo.size(), str(board_result_sent)]
		)
	)


## The board was won inside a run: the win screen plays as a translucent
## overlay ON this board (user request, 2026-11-08), so the game stays
## visible and alive behind GANADOR and the stats resumen. Game calls this
## when it enters the WIN phase; CONTINUAR routes on from there.
const WIN_SCENE := "res://scenes/run/win.tscn"
const RESULT_SCENE := "res://scenes/run/result.tscn"
var win_overlay: Control
var result_overlay: Control


## The run wants the win sequence on screen. Returns whether the board hosted
## it: the phase (WIN) is the authority, never the board's internal state — the
## throw that scored is often still resolving when this runs, and refusing in
## that window left the phase on WIN with nothing on screen (the reported
## softlock). Idempotent: a second call keeps the overlay already up.
##
## The board keeps rendering and its bulbs keep chasing: only the player
## controls go quiet.
func host_win_overlay() -> bool:
	if win_overlay != null:
		return true
	var layer := CanvasLayer.new()
	layer.layer = 2  # over the HUD layer, under nothing else
	add_child(layer)
	win_overlay = (load(WIN_SCENE) as PackedScene).instantiate()
	layer.add_child(win_overlay)
	return true


## The run summary (win after board 20, or defeat) plays over this live
## board too, replacing any win overlay and the HUD defeat panel, so one
## message owns the screen at a time (user request, 2026-11-08). Returns
## whether it hosted, with the same rule as host_win_overlay.
func host_result_overlay() -> bool:
	if result_overlay != null:
		return true
	if win_overlay != null and is_instance_valid(win_overlay):
		win_overlay.get_parent().queue_free()
		win_overlay = null
	hud.end_overlay.visible = false
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	result_overlay = (load(RESULT_SCENE) as PackedScene).instantiate()
	layer.add_child(result_overlay)
	return true


func _unhandled_input(event: InputEvent) -> void:
	# Pause first: any state except the round-over overlay (which already
	# offers its own choices) can open the pause menu (ESC / Start).
	if event.is_action_pressed("pause"):
		_toggle_pause()
		return
	# W4/U1 playtest note: while a fireworks show plays the board owns the
	# screen — every other action waits until the juice layer frees it.
	if fx_lock:
		return
	if event.is_action_pressed("restart"):
		# The win and result overlays play over the live board with no controls
		# (user request, 2026-11-08): R must not reload the board out from
		# under either of them.
		if Game.phase != Game.Phase.WIN and Game.phase != Game.Phase.RESULT:
			Game.restart_board()
		return
	# D8/S10: consumables are spent with 1/2/3 at any throw stage, so a replay
	# or an extra throw is available the moment the player needs it.
	if Game.phase != Game.Phase.WIN and Game.phase != Game.Phase.RESULT:
		for slot in Game.CONSUMABLE_CAP:
			if event.is_action_pressed("use_consumable_%d" % (slot + 1)):
				use_consumable(slot)
				break
	if event.is_action_pressed("cancel"):
		# X / B: step back one stage of the throw flow.
		match state:
			ThrowState.TILT:
				state = ThrowState.AIM
				shot_tilt = 0.0
				shot_guide.visible = false
				hud.flash("Tiro cancelado: movi y apreta ESPACIO de nuevo")
			ThrowState.POWER:
				state = ThrowState.TILT
				power = 0.0
				power_dir = 1.0
				hud.set_power_visible(false)
				_reset_step_timer()
				hud.flash("Inclina con <- ->; X vuelve atras")
			ThrowState.CAMERA:
				state = ThrowState.AIM
				launch_marker.visible = true
				_show_guide(CONTROLS_HINT)
			_:
				pass
		return
	# Marble selection over the board ammo: edge-triggered on the vertical
	# arrows while aiming, so holding a direction never cycles (the sideways
	# arrows are held for aiming; these two are taps instead).
	if state == ThrowState.AIM:
		if event.is_action_pressed("move_up"):
			_cycle_ammo(-1)
			return
		if event.is_action_pressed("move_down"):
			_cycle_ammo(1)
			return
	if event.is_action_pressed("camera_mode"):
		# Camera mode: free the view to read the whole board; only from AIM
		# so a throw flow is never interrupted mid-decision.
		if state == ThrowState.AIM:
			state = ThrowState.CAMERA
			launch_marker.visible = false
			hud.flash("Modo camara: flechas recorren el tablero, Z para volver")
		elif state == ThrowState.CAMERA:
			# Keep the camera where the player left it: the throw can be
			# made from any angle they chose. Restart resets the board.
			state = ThrowState.AIM
			launch_marker.visible = true
			_show_guide(CONTROLS_HINT)
		return
	if event.is_action_pressed("shoot"):
		match state:
			ThrowState.AIM:
				_begin_tilt()
			ThrowState.TILT:
				_begin_power()
			ThrowState.POWER:
				_fire()
			_:
				pass


func _physics_process(delta: float) -> void:
	# Bumper shake: the trauma drains on the same fixed tick the camera
	# math runs on; zero stays zero, so neutral boards keep the plain orbit.
	if shake_trauma > 0.0:
		shake_trauma = maxf(shake_trauma - SHAKE_DECAY_PER_SEC * delta, 0.0)
		_apply_camera()
	# The stars backdrop breathes through a uniform clock (a pure camera
	# material, no node to tick): Orion's def carries speed~0.6.
	if not backdrop_mats.is_empty() and board_def.backdrop_style == &"stars":
		for mat in backdrop_mats:
			mat.set_shader_parameter("sky_time", Time.get_ticks_msec() / 1000.0)
	_tick_idle(delta)
	_animate_bulbs(delta)
	# Cronometrado: every decision step runs on a clock; on expiry the board
	# takes the step with whatever the player had chosen so far.
	if board_theme != null and board_theme.has_decision_timer():
		match state:
			ThrowState.AIM, ThrowState.TILT, ThrowState.POWER:
				if board_theme.tick_decision(delta):
					_auto_advance()
			_:
				pass
	match state:
		ThrowState.AIM:
			var move := 0.0
			if Input.is_action_pressed("move_left"):
				move -= 1.0
			if Input.is_action_pressed("move_right"):
				move += 1.0
			# Screen directions: the camera looks down +Z, so world +X shows on
			# the player's LEFT. Invert the sign so each key moves the marker
			# the way its arrow points on screen.
			aim_x = clampf(aim_x - move * rules.aim_speed * delta, -aim_limit, aim_limit)
			launch_marker.position.x = aim_x
			shot_guide.position.x = aim_x
		ThrowState.TILT:
			# Analog-aware: the same actions fire from keys (±1.0) and the
			# gamepad stick (0..1 magnitude), so one path covers both inputs.
			var turn := Input.get_axis("move_left", "move_right")
			# Screen directions: the camera looks down +Z, so world +X shows on
			# the player's LEFT. Invert the sign so each arrow leans the guide
			# the way it points on screen, clamped so it never aims off-board.
			var move_dir := -signf(turn)
			if move_dir != 0.0 and move_dir == tilt_last_dir:
				# Same direction held: keep ramping toward full speed.
				tilt_hold_time += delta
			else:
				# Released or reversed: the next press starts fine again.
				tilt_hold_time = 0.0
				tilt_last_dir = move_dir
			var speed := rules.tilt_frame_speed(turn, tilt_hold_time)
			shot_tilt = clampf(shot_tilt + move_dir * speed * delta, -tilt_max_left, tilt_max_right)
			shot_guide.rotation.y = deg_to_rad(shot_tilt)
		ThrowState.POWER:
			power += power_dir * rules.power_speed * delta
			if power >= 100.0:
				power = 100.0
				power_dir = -1.0
			elif power <= 0.0:
				power = 0.0
				power_dir = 1.0
			hud.set_power(power)
		ThrowState.FLIGHT:
			launch_timer += delta
			_update_flight(delta)
		ThrowState.CAMERA:
			# Orbit view: horizontal arrows circle the board center (see the
			# side walls), up/down raise or lower the view. Elevation is
			# clamped so the camera never crosses the surface plane: the
			# board can never be seen at more than cam_max_elev from a
			# vertical, i.e. the view can't flip past 90 degrees.
			var orbit := 0.0
			if Input.is_action_pressed("move_left"):
				orbit += 1.0
			if Input.is_action_pressed("move_right"):
				orbit -= 1.0
			var lift := 0.0
			if Input.is_action_pressed("move_up"):
				lift += 1.0
			if Input.is_action_pressed("move_down"):
				lift -= 1.0
			cam_azimuth_deg = clampf(
				cam_azimuth_deg + orbit * rules.cam_orbit_speed * delta,
				-rules.cam_azimuth_limit_deg,
				rules.cam_azimuth_limit_deg
			)
			cam_elev_deg = clampf(
				cam_elev_deg + lift * rules.cam_orbit_speed * delta,
				rules.cam_min_elev_deg,
				rules.cam_max_elev_deg
			)
			_apply_camera()
		_:
			pass


## Screen shake (W4 La Rana): bumper wall hits charge a trauma value; the
## camera position decays it with noise. Ranges 0..1. The strength reads
## LINEAR on the offset: with the usual trauma^2 falloff a single 0.35 hit
## applied 12% of the max offset (about 2 px) and the shake was invisible
## (playtest, 2026-12-04).
var shake_trauma := 0.0
## Trauma charged per bumper wall hit, and how fast it drains per second.
const SHAKE_PER_WALL_HIT := 0.5
const SHAKE_DECAY_PER_SEC := 1.2
## Peak positional jitter at full trauma, in board units.
const SHAKE_MAX_OFFSET := 0.28

func _apply_camera() -> void:
	var horiz := cam_orbit_radius * cos(deg_to_rad(cam_elev_deg))
	cam.position = (
		cam_look_target
		+ Vector3(
			sin(deg_to_rad(cam_azimuth_deg)) * horiz,
			cam_orbit_radius * sin(deg_to_rad(cam_elev_deg)),
			-cos(deg_to_rad(cam_azimuth_deg)) * horiz
		)
	)
	cam.look_at(cam_look_target, Vector3.UP)
	# The bumper shake rides on top of the orbit position: a decaying noise
	# offset that never accumulates (no permanent drift, no roll to undo).
	if shake_trauma > 0.0 and DisplayServer.get_name() != &"headless":
		var strength: float = shake_trauma
		var t: float = float(Time.get_ticks_msec()) / 1000.0
		cam.position += (
			Vector3(
			sin(t * 73.0) + sin(t * 41.0 + 1.7),
				sin(t * 57.0 + 0.9) + sin(t * 29.0),
				0.0
			)
			* 0.5
			* SHAKE_MAX_OFFSET
			* strength
		)
		cam.look_at(cam_look_target, Vector3.UP)


# --- Shooting ----------------------------------------------------------------


## True when a run board has an empty bag: the throw budget may still read a
## shot left (a glass marble broke, a chest took the last one), and the board
## must end instead of waiting for a marble that does not exist.
func _out_of_ammo() -> bool:
	return _inventory_mode() and Game.ammo.is_empty()


## Throw flow steps as plain methods: the input handler and the Cronometrado
## auto-advance both drive them, so a forced step is never a second code
## path with its own rules.
func _begin_tilt() -> void:
	if shots_left <= 0:
		return
	# A shot budget that outlives the bag must never hand the turn back: with
	# no marble to launch the board sat in AIM forever (reported: marbles gone,
	# run never ended, 2026-12-06).
	if _out_of_ammo():
		_round_over()
		return
	state = ThrowState.TILT
	shot_tilt = 0.0
	tilt_hold_time = 0.0
	tilt_last_dir = 0.0
	_update_tilt_limits()
	shot_guide.visible = true
	# Starting the next throw cancels any leftover celebration so the bulbs
	# drop to the slow chase right away.
	celebrate_left = 0.0
	_reset_step_timer()
	_show_guide("Inclina con <- -> y apreta ESPACIO para fijar")


func _begin_power() -> void:
	state = ThrowState.POWER
	power = 0.0
	power_dir = 1.0
	hud.set_power_visible(true)
	_reset_step_timer()
	_show_guide("Apreta ESPACIO para disparar con esta potencia")


func _fire() -> void:
	hud.set_power_visible(false)
	hud.set_timer(-1)
	shot_guide.visible = false
	_launch(shot_tilt, power)


## Cronometrado ran out on this step: take it with the current choice.
func _auto_advance() -> void:
	match state:
		ThrowState.AIM:
			_begin_tilt()
		ThrowState.TILT:
			_begin_power()
		ThrowState.POWER:
			_fire()
		_:
			pass


## Restart the decision clock of a step (no-op on boards without the rule).
func _reset_step_timer() -> void:
	if board_theme != null:
		board_theme.reset_decision()


## Turn-start wind cue (user request, 2026-11-08): on Ventoso boards the
## backdrop arrows turn on pointing where the NEXT throw will drift, and the
## board-start text joins the announcement queue. The screen mapping is the
## aim convention: wind_direction +1 pushes toward world +X, which reads as
## screen-left.
func _show_wind_indicator(announce_text: bool) -> void:
	if backdrop_arrows_mat == null or board_theme == null or board_theme.wind_strength <= 0.0:
		return
	# A fade-out from the previous launch may still be running: it must not
	# fight the turn-start turn-on.
	if wind_fade_tween != null and wind_fade_tween.is_valid():
		wind_fade_tween.kill()
	var dir: float = board_theme.upcoming_wind_direction()
	backdrop_arrows_mat.set_shader_parameter("wind_dir", dir)
	backdrop_arrows_mat.set_shader_parameter("wind_arrow", 1.0)
	if announce_text:
		_queue_announcement("Viento hacia la %s" % ("izquierda" if dir > 0.0 else "derecha"))


## --- Pause (ESC / Start) ---------------------------------------------------


## Open the pause overlay: it pauses the tree itself once it is on the tree,
## and it owns the unpause, so the board never touches the paused state.
func _toggle_pause() -> void:
	if get_tree().paused or state == ThrowState.ROUND_OVER:
		return
	add_child((load(PAUSE_SCENE) as PackedScene).instantiate())


## --- Controls guides (tutorial / idle) -------------------------------------


## A per-step guide reaches the HUD only when the tutorial asked for it or
## the player has already idled long enough to need it (see _tick_idle);
## normal play keeps the screen clean.
func _show_guide(text: String) -> void:
	if tutorial_mode or idle_guide_shown:
		hud.flash(text)


## One idle tick: any held gameplay action resets the clock; otherwise 20 s
## without actions bring the full controls guide back, once, until the next
## input. Only shown while aiming, where the guide applies.
func _tick_idle(delta: float) -> void:
	if _any_input_active():
		idle_time = 0.0
		idle_guide_shown = false
		return
	if state != ThrowState.AIM:
		return
	idle_time += delta
	if idle_time >= GUIDE_IDLE_SECONDS and not idle_guide_shown:
		idle_guide_shown = true
		hud.flash(CONTROLS_HINT)


## Whether the player is doing something right now: any movement vector or
## a held gameplay action. Edge taps are also caught by the events handled
## in the same frame.
func _any_input_active() -> bool:
	if Input.get_vector("move_left", "move_right", "move_up", "move_down") != Vector2.ZERO:
		return true
	return (
		Input.is_action_pressed("shoot")
		or Input.is_action_pressed("cancel")
		or Input.is_action_pressed("camera_mode")
		or Input.is_action_pressed("restart")
	)


## Marble the next throw uses: the selected ammo entry, or the base def when
## the run has no ammo (headless tests build the board without a run).
func _selected_marble_def() -> MarbleDef:
	if Game.ammo.is_empty():
		return marble_def
	return Game.ammo[selected_ammo_index % Game.ammo.size()]


## Ammo slot of the common marble: the run always starts on it, so the first
## throw keeps the POC feel.
func _common_ammo_index() -> int:
	for i in Game.ammo.size():
		if Game.ammo[i].id == "common":
			return i
	return 0


func _cycle_ammo(step: int) -> void:
	var count := Game.ammo.size()
	if count > 0:
		selected_ammo_index = (selected_ammo_index + step + count) % count
	var def := _selected_marble_def()
	_refresh_hand()
	hud.flash("%s: %s" % [def.display_name, _marble_hint(def)])


## Refresh the hand card and the bag highlight (W3c HUD).
func _refresh_hand() -> void:
	hud.set_bag(Game.ammo, selected_ammo_index)
	hud.set_selected_marble(_selected_marble_def())


## A bag row was clicked: select that marble.
func _on_bag_selected(index: int) -> void:
	selected_ammo_index = index
	var def := _selected_marble_def()
	hud.set_selected_marble(def)
	hud.flash("%s: %s" % [def.display_name, _marble_hint(def)])


## Sidebar subtitle: which run board and block this is (W3c).
func _board_subtitle() -> String:
	var n := Game.current_board_in_run if Game.current_board_in_run > 0 else 1
	var boss := " · JEFE" if Game.is_boss(n) else ""
	return "TABLERO %d · BLOQUE %d%s" % [n, Game.block_of(n), boss]


## Keep the selection on a marble that still exists after the ammo shrank.
func _keep_selection_valid() -> void:
	if Game.ammo.is_empty():
		selected_ammo_index = 0
	else:
		selected_ammo_index %= Game.ammo.size()


## One-line effect hint for the ammo flash: the launch speed when the marble
## changes it, otherwise its flavor line.
func _marble_hint(def: MarbleDef) -> String:
	if not is_equal_approx(def.speed_mult, 1.0):
		return "Velocidad x%.2f" % def.speed_mult
	if not is_equal_approx(def.score_mult, 1.0):
		return "Puntos x%s" % PrizeDef.format_mult(def.score_mult)
	return def.flavor if def.flavor != "" else "Sin efecto especial"


func _update_tilt_limits() -> void:
	# The guide pivots at the launch spot; clamp each side so its far end
	# stays inside the walls even at the far edge of the board. tilt_range_mult
	# widens the playable angles past the wall-derived values and tilt_max_deg
	# is the hard ceiling (S5: 60 degrees per side, 120 total).
	var dist_to_far := board_def.length / 2.0 - board_def.launch_z()
	var side_margin := board_def.width / 2.0 - board_def.aim_limit_margin
	tilt_max_left = minf(
		rad_to_deg(atan(maxf(0.0, side_margin + aim_x) / dist_to_far)) * rules.tilt_range_mult,
		rules.tilt_max_deg
	)
	tilt_max_right = minf(
		rad_to_deg(atan(maxf(0.0, side_margin - aim_x) / dist_to_far)) * rules.tilt_range_mult,
		rules.tilt_max_deg
	)


func _launch(tilt_deg: float, power_value: float) -> void:
	# Prize effects are per throw: the wall multiplier starts neutral.
	wall_mult = 1.0
	wall_mult_announced = false
	wall_hits = 0
	# The throw is spent when it resolves (S4), so a refund never spends it.
	throw_consumed = false
	if board_theme != null:
		# Per-throw rules first: Borracho reshuffles the values, Ventoso picks
		# a side, Mochila covers a notch, Cronometrado restarts its clock.
		board_theme.on_throw_started()
	var def := _selected_marble_def()
	# W3 throw state: the score slot for Espejo resets, and Teledirigida
	# picks its target from the aim line before anything flies.
	throw_score = 0
	if def != null and def.effects.has(&"homing"):
		homing_target = _nearest_free_hole(aim_x)
		if not homing_target.is_empty():
			hud.flash("Teledirigida: objetivo fila %d" % (int(homing_target["row"]) + 1))
	else:
		homing_target = {}
	# The throw commits the wind side it will fly with: fade the indicator
	# arrows out until the next turn.
	if backdrop_arrows_mat != null:
		if wind_fade_tween != null and wind_fade_tween.is_valid():
			wind_fade_tween.kill()
		wind_fade_tween = create_tween()
		wind_fade_tween.tween_property(backdrop_arrows_mat, "shader_parameter/wind_arrow", 0.0, 0.6)
	# Glass durability (S3): one roll per throw, before the marble exists. A
	# broken marble leaves the ammo and the throw goes on with the next one.
	if _try_break(def):
		def = _selected_marble_def()
	launched_def = def
	var marble := MarbleFactory.make(def, throw_index)
	throw_index += 1
	if board_theme != null:
		# Mojado: the spawned marble rolls with the board's friction.
		board_theme.apply_marble(marble)
	# Marble is a child of the tilted board so local coordinates stay handy.
	# Spawn clear of the surface: a marble born intersecting the board can
	# escape through it in the physics engine.
	marble.position = Vector3(aim_x, def.radius + 0.05, board_def.launch_z())
	marble.body_entered.connect(_on_marble_body_entered.bind(marble))
	marble_root.add_child(marble)
	# W3: the marble carries its def for per-marble force rules (wind steady).
	marble.set_meta("def", def)
	# W3 contract: prizes may still edit the fresh marble's physics (bounce,
	# speed) before the impulse is applied.
	var spawn_ctx := {
		"board": self, "body": marble, "def": def, "bounce_scale": 1.0, "speed_mult": 1.0
	}
	Game.dispatch_event(&"marble_spawn", spawn_ctx)
	if not is_equal_approx(float(spawn_ctx["bounce_scale"]), 1.0):
		marble.physics_material_override.bounce *= float(spawn_ctx["bounce_scale"])
	var tilt_rad := deg_to_rad(tilt_deg)
	# Direction includes the locked shot tilt: positive tilts toward the
	# player's left on screen, exactly like the guide line showed.
	var dir := (board.global_transform.basis * Vector3(sin(tilt_rad), 0.0, 1.0)).normalized()
	var speed := (
		lerpf(rules.min_speed, rules.max_speed, power_value / 100.0)
		* def.speed_mult
		* float(spawn_ctx["speed_mult"])
	)
	marble.apply_central_impulse(dir * speed * marble.mass)
	active_marbles.append(marble)
	settle_times.clear()
	stuck_track.clear()
	pending_result = ""
	launch_timer = 0.0
	launch_marker.visible = false
	# Outside a run the shot is spent at launch, exactly like the POC; a run
	# board spends the marble when the throw resolves instead (S4).
	if not _inventory_mode():
		shots_left -= 1
	state = ThrowState.FLIGHT
	hud.set_shots(shots_left, shots_total)
	EventBus.throw_started.emit(def.id)
	Game.dispatch_event(&"throw_started", {"board": self, "def": def})


func _update_flight(delta: float) -> void:
	# The physically-driven scan window: embeds landing here are real play,
	# and with the fireworks on they defer their score apply to the show's
	# end (W4/U1). Test scripts never set this.
	_in_marble_scan = true
	for marble in active_marbles.duplicate():
		if not is_instance_valid(marble):
			active_marbles.erase(marble)
			continue
		var speed: float = marble.linear_velocity.length()
		var local: Vector3 = board.to_local(marble.global_position)
		# El Yoyo: track the marble's own z travel. The first descent from
		# its peak arms the returning x2 for the rest of the flight.
		_arm_yoyo_direction(marble, local)
		# Off-board exits. Only the player-side edge forgives: the throw is
		# returned so it can be thrown again. Back and side exits lose it —
		# unless the marble is a Rebote: its side exits refund too.
		if local.z < -board_def.length / 2.0 - rules.edge_margin:
			_discard_marble(marble)
			pending_result = "Salio por el borde del jugador: se puede volver a tirar"
			EventBus.refund.emit()
			EventBus.throw_ended.emit(&"refunded")
			continue
		if (
			local.z > board_def.length / 2.0 + rules.edge_margin
			or absf(local.x) > board_def.width / 2.0 + rules.edge_margin
			or local.y < -0.05
		):
			_discard_marble(marble)
			if (
				absf(local.x) > board_def.width / 2.0 + rules.edge_margin
				and _def_has(&"side_refund")
			):
				pending_result = "Rebote volvio del costado: se puede volver a tirar"
				EventBus.refund.emit()
				EventBus.throw_ended.emit(&"refunded")
			else:
				_consume_throw()
				pending_result = "La canica salio del tablero: 0 puntos"
				EventBus.throw_ended.emit(&"off_board")
			continue
		# Teledirigida: the target notch captures the marble whenever its
		# center crosses the capture circle, however fast it flies.
		if (
			_def_has(&"homing")
			and not homing_target.is_empty()
			and local.distance_to(homing_target["pos"]) < board_def.capture_radius
		):
			_embed(marble, homing_target, speed)
			continue
		# A fast marble hops over the notches, a slow one embeds itself when
		# its center crosses the capture circle. Skip-speed prizes (Muñeco)
		# lower the threshold.
		#
		# D10/S12: the chest check comes first, above the speed gate: a chest is a
		# find on the deck, not a capture, so a marble flying over it still opens
		# it. _check_chests keeps its own "rolling on the surface" band.
		_check_chests(local)
		if speed >= effective_skip_speed():
			continue
		# Stuck detector first: an oscillating marble (magnet, wind, or a
		# bounce trapped between embedded marbles) may never cross the slow
		# settle threshold, so displacement is what decides here.
		if _tick_stuck(marble, local, delta):
			continue
		# Only capture when the marble is actually rolling on a surface: a
		# body that fell through the board must never score. The per-hole y
		# band keeps deck holes deck-level and lets the elevated Basquet
		# canasta capture marbles rolling on the platform (W4).
		if local.y > marble_def.radius + 1.0:
			continue
		# Base capture assist (tuning 2026-11-08): a gentle pull toward the
		# nearest open notch helps the drop-in without steering the throw.
		_apply_capture_pull(marble, local)
		var reach: float = board_def.capture_radius
		for hole in holes:
			# An occupied notch already holds an embedded marble: shots can
			# only bounce off it, never fall into the same spot. Mochila
			# covers one notch and Fantasma hides another: neither can take a
			# marble while its rule is on.
			if hole.occupied or hole.covered or hole.phase_hidden:
				continue
			var d := Vector2(local.x - hole.pos.x, local.z - hole.pos.z).length()
			if d > reach:
				continue
			if float(hole.pos.y) > 0.05:
				if absf(local.y - float(hole.pos.y)) > 0.35:
					continue
			elif local.y > marble_def.radius + 0.25:
				continue
			_embed(marble, hole, speed)
			break
		if is_instance_valid(marble) and not marble.freeze:
			if speed < rules.settle_speed:
				settle_times[marble] = float(settle_times.get(marble, 0.0)) + delta
			else:
				settle_times[marble] = 0.0
			if float(settle_times.get(marble, 0.0)) >= rules.settle_time:
				# Marble came to rest on the board: 0 points, beamed up.
				_abduct_marble(marble)
				_consume_throw()
				pending_result = "La canica se quedo quieta: 0 puntos"
				EventBus.throw_ended.emit(&"settled")
		# Run board: reaching the objective wins the board right here, no
		# need to wait for the marble to settle.
		if _run_win_reached():
			return
	# End the volley once every marble stopped, sank, or the timeout hit.
	_in_marble_scan = false
	if active_marbles.is_empty() or launch_timer >= rules.flight_timeout:
		if launch_timer >= rules.flight_timeout and not active_marbles.is_empty():
			# Timed out: the throw is lost, and the leftovers are beamed up
			# like any other lost marble instead of popping out of existence.
			for marble in active_marbles.duplicate():
				_abduct_marble(marble)
			active_marbles.clear()
			EventBus.throw_ended.emit(&"timed_out")
			_consume_throw()
		_after_volley()


## The volley is over: hand the turn back or close the round. One function
## because two paths reach it — the flight scan and a deferred firework embed
## (whose score lands after the scan finished, so the scan's own tail cannot
## run for it: that omission left the board frozen in FLIGHT after the last
## marble, the boss softlock reported on 2026-12-07).
func _after_volley() -> void:
	# A fireworks show still owns this throw: its deferred apply will close the
	# volley once the explosion lands. Closing it now handed the turn back with
	# the throw unspent, and the last marble left the round open (softlock).
	if fx_lock:
		return
	if shots_left > 0 and not _out_of_ammo():
		# The board already reported its result: the volley is over for good.
		# Without this the tail handed the turn back to the player, so a won
		# board kept taking throws (playtest 2026-11-21: score 60 -> 130).
		if board_result_sent:
			state = ThrowState.ROUND_OVER
			return
		state = ThrowState.AIM
		launch_marker.visible = true
		_reset_step_timer()
		# New turn: the arrows come back pointing where the next throw will
		# drift (the stored side flipped at launch).
		_show_wind_indicator(false)
		if pending_result != "":
			# Resolution messages would otherwise be overwritten by the
			# next-throw prompt in the same frame, so flash them here.
			hud.flash(pending_result)
			pending_result = ""
		else:
			hud.flash("Tiro %d de %d" % [shots_total - shots_left + 1, shots_total])
		return
	_round_over()


func _discard_marble(marble: RigidBody3D) -> void:
	active_marbles.erase(marble)
	settle_times.erase(marble)
	stuck_track.erase(marble)
	marble.queue_free()


func _arm_yoyo_direction(marble: RigidBody3D, local: Vector3) -> void:
	if marble == null or marble.freeze:
		return
	var z: float = local.z
	var peak: float = float(marble.get_meta(&"yoyo_peak", z))
	if z > peak + YOYO_RECLIMB_CLEAR:
		# Climbing again: a new personal peak and the return is gone.
		marble.set_meta(&"yoyo_peak", z)
		marble.set_meta(&"yoyo_returning", false)
	elif z < peak - YOYO_RETURN_DESCENT:
		# The marble reversed at its peak and is coming back down the ramp
		# toward the player: the yoyo x2 runs from here on.
		marble.set_meta(&"yoyo_peak", maxf(peak, z))
		marble.set_meta(&"yoyo_returning", true)
	else:
		marble.set_meta(&"yoyo_peak", maxf(peak, z))


## One stuck-detector checkpoint per marble: every STUCK_CHECK_INTERVAL the
## marble must have displaced at least STUCK_DISTANCE, or the check counter
## grows. STUCK_CHECKS consecutive tiny displacements lose the marble with
## the settle presentation (0 points, abduction). Returns true when the
## marble was just resolved, so the flight loop skips its other rules.
func _tick_stuck(marble: RigidBody3D, local: Vector3, delta: float) -> bool:
	if not is_instance_valid(marble) or marble.freeze:
		stuck_track.erase(marble)
		return false
	var entry: Dictionary = stuck_track.get(marble, {"pos": local, "checks": 0})
	var last_pos: Vector3 = entry["pos"]
	var checks: int = entry["checks"]
	entry["t"] = float(entry.get("t", 0.0)) + delta
	if float(entry["t"]) < STUCK_CHECK_INTERVAL:
		stuck_track[marble] = entry
		return false
	entry["t"] = 0.0
	if Vector2(local.x - last_pos.x, local.z - last_pos.z).length() < STUCK_DISTANCE:
		checks += 1
	else:
		checks = 0
		last_pos = local
	entry["pos"] = last_pos
	entry["checks"] = checks
	stuck_track[marble] = entry
	if checks < STUCK_CHECKS:
		return false
	# Trapped and going nowhere: 0 points, same presentation as a settle.
	_abduct_marble(marble)
	_consume_throw()
	pending_result = "La canica se quedo quieta: 0 puntos"
	EventBus.throw_ended.emit(&"settled")
	return true


## UFO abduction of a lost marble (user request, 2026-11-08): the marble
## stops simulating and rises on the world vertical inside a fading light
## beam, spinning and shrinking, then frees itself. Presentation only: the
## throw resolution does not wait for the animation.
func _abduct_marble(marble: RigidBody3D) -> void:
	if not is_instance_valid(marble) or marble.has_meta("abducted"):
		return
	marble.set_meta("abducted", true)
	active_marbles.erase(marble)
	settle_times.erase(marble)
	stuck_track.erase(marble)
	marble.freeze = true
	# The beam: a translucent light column at the marble, on the world
	# vertical. It lives directly under the board root so the tilted board
	# never bends it.
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.16
	cyl.bottom_radius = 0.08
	cyl.height = ABDUCT_HEIGHT
	cyl.radial_segments = 16
	beam.mesh = cyl
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.albedo_color = Color(ABDUCT_COLOR, 0.35)
	beam_mat.emission_enabled = true
	beam_mat.emission = ABDUCT_COLOR
	beam_mat.emission_energy_multiplier = 1.5
	beam.material_override = beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position = marble.global_position + Vector3(0, ABDUCT_HEIGHT / 2.0, 0)
	add_child(beam)
	var top := marble.global_position + Vector3(0, ABDUCT_HEIGHT, 0)
	var tw := marble.create_tween()
	tw.set_parallel(true)
	(
		tw
		. tween_property(marble, "global_position", top, ABDUCT_TIME)
		. set_trans(Tween.TRANS_SINE)
		. set_ease(Tween.EASE_IN)
	)
	tw.tween_property(marble, "rotation:y", marble.rotation.y + TAU * 1.5, ABDUCT_TIME)
	tw.tween_property(marble, "scale", Vector3.ONE * 0.3, ABDUCT_TIME)
	(
		tw
		. tween_property(beam, "position:y", beam.position.y + ABDUCT_HEIGHT, ABDUCT_TIME)
		. set_trans(Tween.TRANS_SINE)
		. set_ease(Tween.EASE_IN)
	)
	tw.tween_property(beam_mat, "albedo_color:a", 0.0, ABDUCT_TIME)
	tw.chain().tween_callback(marble.queue_free)
	tw.chain().tween_callback(beam.queue_free)


## Gentle attraction toward the nearest open notch: only below skip speed
## (a fast marble must hop over notches) and inside CAPTURE_PULL_RANGE, so
## it nudges the drop-in instead of bending the whole throw.
func _apply_capture_pull(marble: RigidBody3D, local: Vector3) -> void:
	if board_def.capture_pull <= 0.0 or marble.freeze:
		return
	var best: Dictionary = {}
	var best_d := CAPTURE_PULL_RANGE
	for hole in holes:
		if hole.occupied or hole.covered or hole.phase_hidden:
			continue
		var d := Vector2(local.x - hole.pos.x, local.z - hole.pos.z).length()
		if d < best_d:
			best_d = d
			best = hole
	if best.is_empty():
		return
	var pull := Vector3(best.pos.x - local.x, 0.0, best.pos.z - local.z)
	marble.apply_central_force(
		(
			board.global_transform.basis
			* pull.normalized()
			* board_def.capture_pull
			* CAPTURE_PULL_FORCE_SCALE
			* marble.mass
		)
	)


## A run board spends the marble inventory: the ammo is the throw budget and
## every resolved throw consumes a marble. A board opened without a run
## (headless tests, --script mode) keeps the plain POC round.
func _inventory_mode() -> bool:
	return Game.in_run() and Game.phase == Game.Phase.BOARD


## The throw resolved without a refund: the marble leaves the board ammo
## (S4) and the run is told through marble_removed. The inventory keeps it,
## so the next board restores it (S5).
func _consume_throw() -> void:
	if throw_consumed or not _inventory_mode():
		return
	throw_consumed = true
	if Game.spend_ammo(launched_def) == null:
		return
	shots_left = Game.ammo.size()
	_keep_selection_valid()
	hud.set_shots(shots_left, shots_total)
	_refresh_hand()


func _embed(marble: RigidBody3D, hole: Dictionary, speed: float = 0.0) -> void:
	# W3 capture rule: a marble at or above the skip speed never embeds —
	# except Trampa, which sticks wherever it touches, any speed.
	if speed >= effective_skip_speed() and not _def_has(&"embed_anywhere"):
		return
	# D12 trap hole (tiro anulado): the marble sinks with no score, no ammo
	# spent and the throw not resolved — it comes back like a refund, and
	# the trap stays open for the next danger.
	if hole.get("trap", false):
		active_marbles.erase(marble)
		settle_times.erase(marble)
		stuck_track.erase(marble)
		marble.queue_free()
		pending_result = "Cayo en la trampa: tiro anulado, 0 puntos"
		EventBus.throw_ended.emit(&"trapped")
		return
	active_marbles.erase(marble)
	settle_times.erase(marble)
	hole.occupied = true
	# Like the carved notches of the real board: the marble stays stuck with
	# its center at surface level, so half its circumference is exposed. It
	# freezes in place (immovable) but keeps colliding, so later shots
	# bounce off it instead of falling into the same notch.
	marble.freeze = true
	marble.position = Vector3(hole.pos.x, float(hole.pos.y), hole.pos.z)
	marble.add_to_group("embedded")
	marble.set_meta("notch_index", hole.index)
	# Dead obstacle material: arriving marbles lose energy on it instead of
	# ping-ponging until the throw times out (user request, 2026-11-08).
	var phys := PhysicsMaterial.new()
	phys.bounce = EMBED_BOUNCE
	phys.friction = EMBED_FRICTION
	marble.physics_material_override = phys
	# One seam for every score edit (M2): the pipeline applies flats, then
	# multipliers, then rounds once. The boosted value is what the bus
	# carries, so the HUD message, the popup and the ScoreEngine agree.
	# W3 Espejo: copies the previous throw's embed score instead of the
	# notch's own value, but only when that score was above zero.
	var base_value: int = hole.score
	if _def_has(&"copy_prev") and last_throw_score > 0:
		base_value = last_throw_score
	var breakdown := score_engine.evaluate_embed(base_value, _score_context(hole, marble))
	last_breakdown = breakdown
	var boosted := breakdown.final()
	pending_result = "Incrustada en muesca de %d: +%d" % [base_value, boosted]
	throw_score = boosted
	if breakdown.acted():
		hud.set_breakdown(breakdown.describe())
	# W4/U1 playtest note: with the fireworks show on, the score may only
	# change — and the win/loss may only be decided — once the rocket has
	# landed and exploded. Real play reaches this through the physics tick,
	# so those runs defer the apply behind juice.fx_finished; scripts and
	# headless tests (between frames) keep the immediate path unless they
	# force the defer with _force_score_defer.
	if (
		board_def != null
		and board_def.score_fx == &"fireworks"
		and (_in_marble_scan or _force_score_defer)
	):
		if juice.show_firework(hole.index):
			fx_lock = true
			juice.fx_finished.connect(_apply_embed_score.bind(hole, boosted), CONNECT_ONE_SHOT)
			return
	_apply_embed_score(hole, boosted)


## The moment the score becomes real: the bus carries the boosted value,
## which moves the HUD, the objective check, the jackpot, then resolves
## the volley (ammo, and with it the win/loss call).
func _apply_embed_score(hole: Dictionary, boosted: int) -> void:
	score_changed_at_explosion = true
	EventBus.embed.emit(hole.index, boosted)
	_consume_throw()
	EventBus.throw_ended.emit(&"embedded")
	# The fireworks deferred this apply past the flight scan, so the volley
	# still needs its closure here (turn back, or the round over).
	if not _in_marble_scan:
		_after_volley()
	# The read trails the detonation: scale + hue pop on the PUNTOS label
	# exactly when the show's phase 2 fires the score in.
	hud.score_pop()


## Facts the hook contract reads for one embed: the board node plus this
## throw's state. Every contribution lands in the breakdown, never here.
func _score_context(hole: Dictionary, marble: RigidBody3D = null) -> Dictionary:
	return {
		"board": self,
		"throw":
		{
			"marble": launched_def,
			"notch": hole,
			"wall_hits": wall_hits,
			"wall_mult": wall_mult,
			"wall_source": wall_source_name(),
			"center": _is_center_hole(hole),
			"returning": is_instance_valid(marble) and bool(marble.get_meta(&"yoyo_returning", false)),
			"tilt": shot_tilt,
			"power": power,
		},
	}


func _round_over() -> void:
	state = ThrowState.ROUND_OVER
	hud.set_timer(-1)
	if OS.is_debug_build():
		print(_diag_line("round end"))
	if board_result_sent:
		return
	var possible: int = shots_total * board_def.row_scores[board_def.rows - 1]
	# REWORK R3: the defeat condition is the run's rising minimum only. An
	# exact/pattern objective (EXACT/RANGE/MATH/...) never loses a board:
	# falling under the minimum while out of marbles is the one loss path.
	var under_minimum := score_engine.total < run_objective
	if under_minimum and Game.in_run():
		# Run board lost: the ammo ran out under the minimum (rework S2: an
		# overshoot can't lose; a rising minimum can only fail this way).
		board_result_sent = true
		hud.show_defeat(score_engine.total, _objective_label())
		EventBus.board_ended.emit(score_engine.total)
		Game.board_lost.call_deferred()
		return
	hud.show_game_over(score_engine.total, possible)
	EventBus.board_ended.emit(score_engine.total)


## D9: any score change re-evaluates the run objective right away (the
## flight-frame check stays as a safety net for exotic paths). The rework
## jackpot rides the same signal: one check per score change, paid once
## per board unless the pattern breaks and re-satisfies.
func _on_score_changed(_total: int) -> void:
	_run_win_reached()
	_check_jackpot()


## REWORK R3: the optional in-board jackpot. When the def carries an
## exact/pattern objective (EXACT/RANGE/MATH/...) and jackpot_reward > 0,
## satisfying the pattern pays the reward on the spot — announced, without
## winning or losing the board. Overshoot voids the pattern like today's
## exact play would miss it, so a later drop re-arms the payout.
func _check_jackpot() -> void:
	if objective_state == null or board_def == null or board_def.jackpot_reward <= 0:
		return
	var satisfied: bool = (
		objective_state.kind() != BoardDef.ObjectiveKind.THRESHOLD
		and objective_state.evaluate(score_engine.total)
	)
	if satisfied and not jackpot_paid:
		jackpot_paid = true
		var reward: int = board_def.jackpot_reward
		if Game.in_run():
			Game.money += reward
			Game.money_changed.emit(Game.money)
		(
			hud
			. flash(
				"JACKPOT %s: +$%d" % [objective_state.target_text(), reward],
			)
		)
	elif not satisfied and jackpot_paid:
		# The pattern broke (a consumable bent the score, an embed pushed
		# past the exact total): re-arm so a re-satisfying climb pays again —
		# the player regains the pending bonus rather than losing it forever.
		jackpot_paid = false


## Run objective reached during the throw. The remaining marbles are frozen
## and freed here, and Game is called one frame later so the physics frame
## finishes before the scene changes to the shop.
func _run_win_reached() -> bool:
	if board_result_sent or run_objective <= 0:
		return false
	# REWORK R3: the win is the run's rising minimum, never the exact
	# pattern — the def's pattern is the optional jackpot (S2/S5).
	if score_engine.total < run_objective:
		return false
	board_result_sent = true
	for marble in active_marbles.duplicate():
		if is_instance_valid(marble):
			marble.freeze = true
			marble.queue_free()
	active_marbles.clear()
	settle_times.clear()
	launch_marker.visible = false
	hud.set_power_visible(false)
	state = ThrowState.ROUND_OVER
	hud.flash("Tablero superado!")
	# W4 debug: the win no longer swaps the scene, so the end overlay with
	# the final score (plus the REPETIR / MODO DEBUG menu) is what shows.
	# Without it the board sat round-over and silent: the frozen read the
	# playtest hit (user report, 2026-12-03).
	if Game.debug_mode:
		var possible: int = shots_total * board_def.row_scores[board_def.rows - 1]
		hud.show_game_over(score_engine.total, possible)
	_dispatch_board_end()
	EventBus.board_ended.emit(score_engine.total)
	Game.board_won.call_deferred(shots_left, 0, score_engine.total)
	return true


func _on_marble_body_entered(other: Node, marble: RigidBody3D) -> void:
	# Physics contact -> domain events. Impact speed is the marble speed at
	# contact time; M2 modifiers react to these.
	var impact := marble.linear_velocity.length()
	if other.is_in_group("walls"):
		EventBus.wall_hit.emit(other.get_meta("side"), impact)
	elif other.is_in_group("embedded"):
		EventBus.embedded_marble_hit.emit(other.get_meta("notch_index"), impact)


func _on_wall_hit(_side: StringName, _impact_speed: float) -> void:
	# Wall rules: prizes multiply once per wall through the hook contract, so
	# only the bonificador part accumulates here (Cuerda x1.2 per wall).
	# Neither rule in play leaves every value at x1.0, exactly like M1.
	wall_hits += 1
	Game.dispatch_event(&"wall_hit", {"board": self, "side": _side, "impact": _impact_speed})
	if board_theme != null:
		var step := board_theme.wall_step()
		if not is_equal_approx(step, 1.0):
			wall_mult *= step
		if board_theme.wall_hit_mult > 1.0 or not is_equal_approx(step, 1.0):
			shake_trauma = minf(shake_trauma + SHAKE_PER_WALL_HIT, 1.0)
	if wall_mult_announced:
		return
	# Announced once per throw, on the first wall: readable feedback without
	# a wall-hit spam of messages.
	var total := wall_total()
	if is_equal_approx(total, 1.0):
		return
	wall_mult_announced = true
	hud.flash("%s %s!" % [wall_source_name(), PrizeDef.format_mult(total)])


## Combined wall multiplier of this throw: the bonificador accumulation the
## board keeps plus each prize's own per-wall factor.
func wall_total() -> float:
	var total := wall_mult
	for prize in Game.active_prizes():
		total *= pow(prize.wall_mult_per_hit(), wall_hits)
	return total


## Name the HUD credits for a wall multiplier: the active bonificador first,
## then the prize carrying the rule.
func wall_source_name() -> String:
	if board_theme != null and not is_equal_approx(board_theme.wall_hit_mult, 1.0):
		return String(board_theme.wall_source)
	for prize in Game.active_prizes():
		if not is_equal_approx(prize.wall_mult_per_hit(), 1.0):
			return prize.display_name
	return "Paredes"


## W3 contract: board-end prize effects (Osito de Peluche flat bonus) land
## in the total before anything reads it.
## Globo's per-board extra throws, summed over the run's prizes.
func _prize_extra_throws() -> int:
	var extra := 0
	for prize in Game.active_prizes():
		if prize != null and prize.effect == &"extra_throw":
			extra += int(prize.params.get("per_board", 1))
	return extra


## Effective capture threshold: the board's own skip speed scaled by every
## owned skip-speed prize (Muñeco de Nieve halves it) and by the current
## board's instant consumable (D8, one board only).
func effective_skip_speed() -> float:
	var scale := consumable_skip_scale
	for prize in Game.active_prizes():
		if prize != null and prize.effect == &"skip_speed_scale":
			scale *= float(prize.params.get("scale", 1.0))
	return board_def.skip_speed * scale


## D8/S10: spend the consumable at shelf index. The effect applies first and
## only then leaves the shelf, so a use that cannot apply anything (a replay
## with no resolved throw) is rejected and the prize stays.
func use_consumable(index: int) -> bool:
	if not _inventory_mode() or index < 0 or index >= Game.consumables.size():
		return false
	var prize: PrizeDef = Game.consumables[index]
	if prize == null or not _apply_consumable(prize):
		return false
	Game.take_consumable(index)
	hud.set_consumables(Game.consumables)
	return true


## S9: the four instant consumable effects, one branch each. The def carries
## the numbers, the board owns the seam.
func _apply_consumable(prize: PrizeDef) -> bool:
	match prize.effect:
		&"instant_extra_throw":
			# A phantom throw would be wasted: without a marble in the bag the
			# extra shot cannot be played, so the item stays on the shelf.
			if _out_of_ammo():
				hud.flash("Sin canicas: %s no se puede usar" % prize.display_name)
				return false
			var extra := int(prize.params.get("throws", 1))
			shots_total += extra
			shots_left += extra
			hud.set_shots(shots_left, shots_total)
			hud.flash("%s: +%d tiro" % [prize.display_name, extra])
			return true
		&"instant_replay":
			if not grant_replay():
				return false
			hud.flash("%s: tiro repetido" % prize.display_name)
			return true
		&"instant_money":
			var amount := int(prize.params.get("amount", 0))
			Game.add_money(amount)
			hud.flash("%s: +$%d" % [prize.display_name, amount])
			return true
		&"instant_skip_scale":
			consumable_skip_scale = float(prize.params.get("scale", 1.0))
			hud.flash(
				(
					"%s: este tablero empotra al umbral x%s"
					% [prize.display_name, PrizeDef.format_mult(consumable_skip_scale)]
				)
			)
			return true
	return false


## S9: hand the last resolved throw back (Boleto Retro as a consumable, and
## the passive first_throw_replay seam). The marble was already spent, so it
## returns to the ammo, which is also the throw budget.
func grant_replay() -> bool:
	if resolved_throws < 1 or launched_def == null:
		return false
	Game.restore_ammo(launched_def)
	shots_left = Game.ammo.size()
	hud.set_shots(shots_left, shots_total)
	EventBus.refund.emit()
	return true


## The launched marble carries an effect id (W3 MarbleDef.effects).
func _def_has(effect: StringName) -> bool:
	return launched_def != null and launched_def.effects.has(effect)


## How much of the wind this marble feels: 1.0 by default, 0.0 for a
## wind_steady marble (Agata).
func wind_steady_scale(def: MarbleDef) -> float:
	if def != null and def.effects.has(&"wind_steady"):
		return 0.0
	return 1.0


## W3 per-frame steering forces for one marble in flight (board-local):
## Remolino pulls toward the board's center line, Teledirigida steers
## toward its picked target. Marbles without those effects feel nothing.
func marble_force(_marble: RigidBody3D, local: Vector3) -> Vector3:
	if _def_has(&"homing") and not homing_target.is_empty():
		var to_target: Vector3 = homing_target["pos"] - local
		if to_target.length() > 0.001:
			return to_target.normalized() * HOMING_PULL
		return Vector3.ZERO
	if _def_has(&"center_pull"):
		return Vector3(-local.x, 0.0, 0.0) * REMOLINO_PULL_SCALE
	return Vector3.ZERO


## Nearest notch still able to take a marble, by distance to the aim line.
func _nearest_free_hole(aim_line_x: float) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := INF
	for hole in holes:
		if hole.occupied or hole.covered or hole.phase_hidden:
			continue
		var dist := absf(hole.pos.x - aim_line_x)
		if dist < best_dist:
			best_dist = dist
			best = hole
	return best


func _dispatch_board_end() -> void:
	var ctx := {"board": self, "score_bonus": {}, "score_mult_all": 1.0}
	Game.dispatch_event(&"board_ended", ctx)
	var bonus := 0
	for value in ctx["score_bonus"].values():
		bonus += int(value)
	var mult := float(ctx["score_mult_all"])
	score_engine.total = roundi(float(score_engine.total + bonus) * mult)


## Relay throw endings to the prize contract with the board in ctx (one
## connect covers all the emit sites). Espejo reads the score afterwards.
func _on_throw_ended_event(outcome: StringName) -> void:
	last_throw_score = throw_score
	if outcome != &"refunded":
		resolved_throws += 1
		if _boleto_replay(outcome):
			return
	Game.dispatch_event(&"throw_ended", {"board": self, "outcome": outcome})


## Boleto Retro: the first throw of the board that scored 0 comes back
## (the marble was already consumed, so it returns to the ammo). The
## replay itself is throw 2, so it can never loop.
func _boleto_replay(outcome: StringName) -> bool:
	if resolved_throws != 1 or throw_score != 0 or not _inventory_mode():
		return false
	if not _prize_has(&"first_throw_replay"):
		return false
	pending_result = "Boleto Retro: el primer tiro se repite"
	return grant_replay()


## Any owned run prize carries this effect id.
func _prize_has(effect: StringName) -> bool:
	for prize in Game.active_prizes():
		if prize != null and prize.effect == effect:
			return true
	return false


# --- Bonificadores (M2 rules) ------------------------------------------------


## Bonificadores of this board: a test/board override wins, otherwise the run
## asks Game. Without a run there are none, which keeps the plain POC round
## (headless tests) untouched.
func _board_modifiers() -> Array[BoardModifierDef]:
	if not modifier_override.is_empty():
		return modifier_override
	if Game.in_run() and Game.phase == Game.Phase.BOARD:
		return Game.board_modifiers(Game.current_board_in_run)
	return []


## BoardDef this scene renders: inside a run it is the run board's own def
## (board N -> def N-1, in filename order); outside a run (headless smoke
## path) it stays on Game.board_index, which is the first def.
func _board_def_index() -> int:
	if Game.in_run() and Game.phase == Game.Phase.BOARD:
		return Game.board_def_index(Game.current_board_in_run)
	return Game.board_index


## Board number shown by the HUD: the run board, or 1 outside a run.
func _board_number() -> int:
	if Game.in_run() and Game.phase == Game.Phase.BOARD:
		return maxi(Game.current_board_in_run, 1)
	return 1


## Rule text for the top-center cue: each bonificador's description, so
## the board announces what it does; a non-threshold objective (D9)
## announces itself too, so the player can plan around it. Empty when the
## board has no rule.
func _effects_line() -> String:
	var lines: Array[String] = []
	for modifier in active_modifiers():
		if modifier != null:
			lines.append("%s: %s" % [modifier.display_name, modifier.description])
	if (
		objective_state != null
		and objective_state.kind() != BoardDef.ObjectiveKind.THRESHOLD
		and board_def != null
		and board_def.jackpot_reward > 0
	):
		lines.append(objective_state.announce_text())
	return "\n".join(lines)


## The objective as the HUD and defeat overlay name it: the rising minimum
## (rework S2), the one number the player climbs to.
func _objective_label() -> String:
	return str(run_objective)


## The board's active bonificadores, asked by ScoreEngine for their score
## contributions through the hook contract.
func active_modifiers() -> Array[BoardModifierDef]:
	return board_theme.modifiers if board_theme != null else []


## Center column of an odd grid: ctx flag the Espejo hooks read.
func _is_center_hole(hole: Dictionary) -> bool:
	if board_def.cols % 2 == 0:
		return false
	return int(hole.col) == (board_def.cols - 1) / 2


## Trapecio: move the notch grid sideways in board-local space. Hole
## positions and the marbles already embedded in them follow, so capture and
## rendering keep agreeing while the grid sways.
func apply_grid_offset(offset: float) -> void:
	if notch_root == null or marble_root == null:
		return
	notch_root.position.x = offset
	for hole in holes:
		hole.pos = Vector3(hole.base.x + offset, hole.base.y, hole.base.z)
	for child in marble_root.get_children():
		if not (child is RigidBody3D) or not child.is_in_group("embedded"):
			continue
		var notch: int = int(child.get_meta("notch_index", -1))
		# Layout index, not array slot: Basquet's closed ramp lanes shift
		# positions (and the basket's slot is rows*cols).
		for hole in holes:
			if int(hole.index) == notch:
				child.position.x = hole.pos.x
				break


## Notch visuals follow the rule flags: a covered (Mochila) or hidden
## (Fantasma) notch drops its neon rim and fades its number, so the player
## reads at a glance which notch cannot take a marble right now.
func paint_hole(hole: Dictionary) -> void:
	var open: bool = not hole.covered and not hole.phase_hidden
	hole.ring.visible = open
	if open:
		hole.label.modulate = board_def.notch_label_color
	else:
		hole.label.modulate = Color(0.7, 0.65, 0.55, 0.3)


## Glass durability (S3): one roll per throw, before the marble spawns. A
## broken marble leaves the ammo and the run inventory for good (S5), so the
## next board does not restore it, and the throw goes on with the next ammo
## marble. The last marble never breaks, so a throw always has something to
## launch.
func _try_break(def: MarbleDef) -> bool:
	if def == null or not _inventory_mode():
		return false
	if def.break_chance <= 0.0 or Game.ammo.size() <= 1:
		return false
	if randf() >= def.break_chance:
		return false
	if Game.break_ammo(def) == null:
		return false
	_keep_selection_valid()
	hud.flash("Tu canica de vidrio se rompio!")
	_refresh_hand()
	return true


## Bonificador banner at board start: queue the cue and let the timer space
## them, so a boss board with two rules still reads (the board emits
## modifier_active once each).
func _on_modifier_active(id: StringName) -> void:
	var def: BoardModifierDef = board_theme.modifier_by_id(id) if board_theme != null else null
	if def == null:
		def = ContentDB.modifier_def(id)
	if def == null:
		return
	_queue_announcement("%s: %s" % [def.display_name, def.description])


## One board-start cue: the first shows right away, the timer spaces the
## rest by ANNOUNCE_DELAY so every line gets read.
func _queue_announcement(text: String) -> void:
	announce_queue.append(text)
	if announce_timer == null:
		hud.flash(text)
		return
	if announce_timer.is_stopped():
		_announce_next()


func _announce_next() -> void:
	if announce_queue.is_empty():
		return
	hud.flash(announce_queue.pop_front())
	announce_timer.start(ANNOUNCE_DELAY)


func _on_announce_timeout() -> void:
	_announce_next()


# --- Structure ---------------------------------------------------------------
# The board's fixed 3D structure lives in scenes/board/board.tscn (rework S6):
# room, lighting rig, camera, cabinet, aim marker and guide, deck art, wall
# bulbs and every container the runtime fills. Nothing here builds a node:
# _ready binds the %Name references and pushes the BoardDef's geometry and
# palette onto those nodes, so a developer can move or reshape the rig in the
# editor without touching code.


## The scene's containers and anchors, bound once so the runtime never walks a
## node path (rework S8).
func _bind_scene_structure() -> void:
	board = %PlaySurface
	notch_root = %NotchRoot
	marble_root = %Marbles
	chest_root = %Chests
	bulb_root = %Bulbs
	wind_anchor = %WindAnchor
	launch_marker = %LaunchMarker
	shot_guide = %ShotGuide
	skirt = %Skirt
	cam = %Camera


## Per-board theme of the room (S12): the scene carries the neutral classic
## rig, and this paints the BoardDef's own half onto it: ambient energy,
## cabinet spotlight tint, the moving backdrop shader, the checker floor and
## the camera framing.
func _apply_environment_theme() -> void:
	var world_env: WorldEnvironment = %WorldEnvironment
	# The environment resource is shared by every instance of the scene: it is
	# duplicated before this board's ambient energy lands on it, so two boards
	# with different palettes never share one resource.
	var env: Environment = world_env.environment.duplicate()
	env.ambient_light_energy = board_def.ambient_energy
	world_env.environment = env
	var spot: OmniLight3D = %CabinetLight
	spot.light_color = board_def.light_color
	# Compact closed room: back wall plus both side walls share the board's
	# psychedelic backdrop, so orbiting the cabinet always shows the same living
	# void with no visible edges. The player side is open. The back wall (the one
	# the camera faces) gets its own material so it alone can carry the wind
	# chevron arrows (Ventoso indicator).
	var room_mat := _build_backdrop()
	backdrop_arrows_mat = _build_backdrop()
	var back_wall: MeshInstance3D = %BackWall
	back_wall.material_override = backdrop_arrows_mat
	var left_wall: MeshInstance3D = %SideWallLeft
	left_wall.material_override = room_mat
	var right_wall: MeshInstance3D = %SideWallRight
	right_wall.material_override = room_mat
	_apply_room_layout()
	var floor_mesh: MeshInstance3D = %Floor
	floor_mesh.material_override = _build_floor_material()
	# Cenital-leaning default: high and steep enough that even the far row's
	# numbers read at a glance, while keeping some diagonal drama. The orbit
	# parameters derive from the framing, so camera mode starts here.
	cam_look_target = Vector3(0, -0.2, rules.cam_look_z)
	var back := board_def.length / 2.0 - rules.cam_back + rules.cam_look_z
	var up := rules.cam_height - cam_look_target.y
	cam_orbit_radius = sqrt(up * up + back * back)
	cam_default_elev_deg = rad_to_deg(atan2(up, back))
	cam_elev_deg = cam_default_elev_deg
	_apply_camera()


## Room layout of this def: a def may change the board's length or its skirt,
## and the room has to follow (the scene holds the classic-def values).
func _apply_room_layout() -> void:
	var wall_h := 16.0
	var room_half := 14.0
	var back_z := board_def.length / 2.0 + 10.0
	var floor_y := -board_def.skirt_height - 0.1
	var back_wall: MeshInstance3D = %BackWall
	back_wall.position = Vector3(0, floor_y + wall_h / 2.0, back_z)
	var left_wall: MeshInstance3D = %SideWallLeft
	left_wall.position = Vector3(-room_half, floor_y + wall_h / 2.0, back_z - room_half)
	var right_wall: MeshInstance3D = %SideWallRight
	right_wall.position = Vector3(room_half, floor_y + wall_h / 2.0, back_z - room_half)
	var floor_mesh: MeshInstance3D = %Floor
	floor_mesh.position = Vector3(0, floor_y, 2.0)


func _build_floor_material() -> ShaderMaterial:
	# Circus checker floor below the cabinet, seen in perspective.
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/board/shaders/checker_floor.gdshader")
	mat.set_shader_parameter("col_a", board_def.floor_checker_a)
	mat.set_shader_parameter("col_b", board_def.floor_checker_b)
	mat.set_shader_parameter("checker_size", board_def.floor_checker_size)
	return mat


## Moving backdrop of the room walls. The BoardDef picks the shader variant
## (waves, spiral, rays or the Orion stars); every variant takes the same
## colors, speed and scale, so one material covers the three walls of the
## room. The stars style additionally needs the breathing clock (sky_time);
## the material is remembered so _physics_process can tick it.
var backdrop_mats: Array[ShaderMaterial] = []


func _build_backdrop() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(board_def.backdrop_shader_path())
	mat.set_shader_parameter("color_a", board_def.backdrop_color_a)
	mat.set_shader_parameter("color_b", board_def.backdrop_color_b)
	mat.set_shader_parameter("color_c", board_def.backdrop_color_c)
	mat.set_shader_parameter("speed", board_def.backdrop_speed)
	mat.set_shader_parameter("pattern_scale", board_def.backdrop_scale)
	backdrop_mats.append(mat)
	return mat


## Cabinet geometry and palette of this board on the scene's nodes: the tilted
## surface and its collider, the skirt, the three walls, the notch grid, the
## deck art, the aim marker/guide and the wall bulbs.
func _apply_board_structure() -> void:
	# Negative X rotation lowers the player-side (-Z) end: marbles always
	# roll back downhill toward the player, so none can rest trapped in the
	# middle of the board without reaching a notch or the forgiving edge.
	board.rotation_degrees.x = -board_def.tilt_deg
	var thickness := board_def.thickness
	var size := Vector3(board_def.width, thickness, board_def.length)
	# Align the collider's top face with the visible surface (y = 0).
	var collider: CollisionShape3D = %SurfaceCollider
	(collider.shape as BoxShape3D).size = size
	collider.position.y = -thickness / 2.0
	var surface: MeshInstance3D = %SurfaceMesh
	(surface.mesh as BoxMesh).size = size
	surface.position.y = -thickness / 2.0
	surface.material_override = _paint_material(board_def.board_color)
	# Closed cabinet (pinball box without legs): the skirt drops from the play
	# surface to the floor, visual only, slightly larger than the board.
	(skirt.mesh as BoxMesh).size = Vector3(
		board_def.width + 2.0 * board_def.wall_thickness,
		board_def.skirt_height,
		board_def.length + 2.0 * board_def.wall_thickness
	)
	skirt.material_override = _paint_material(board_def.frame_color, 0.18)
	skirt.position.y = -board_def.skirt_height / 2.0 - thickness / 2.0
	# Side and back walls are back. They are low, so a marble with enough
	# inertia from a hard bounce can still hop over and leave the board: the
	# off-board rules stay in charge. Only the player-side edge stays open
	# and forgiving (throw returned).
	var half_x := board_def.width / 2.0 + board_def.wall_thickness / 2.0
	var wall_y := board_def.wall_height / 2.0
	var side := Vector3(board_def.wall_thickness, board_def.wall_height, board_def.length)
	var back := Vector3(
		board_def.width + 2.0 * board_def.wall_thickness,
		board_def.wall_height,
		board_def.wall_thickness
	)
	_apply_wall(
		%WallLeft as StaticBody3D,
		%WallLeftCollider as CollisionShape3D,
		%WallLeftMesh as MeshInstance3D,
		Vector3(-half_x, wall_y, 0.0),
		side
	)
	_apply_wall(
		%WallRight as StaticBody3D,
		%WallRightCollider as CollisionShape3D,
		%WallRightMesh as MeshInstance3D,
		Vector3(half_x, wall_y, 0.0),
		side
	)
	_apply_wall(
		%WallBack as StaticBody3D,
		%WallBackCollider as CollisionShape3D,
		%WallBackMesh as MeshInstance3D,
		Vector3(0.0, wall_y, board_def.length / 2.0 + board_def.wall_thickness / 2.0),
		back
	)
	if board_def.canasta_score > 0:
		_build_basquet()
	_add_fair_bulbs()
	_apply_deck_art()
	_place_holes()
	_build_chests()
	_place_aim_guides()


## One hole.tscn per notch at the def's grid position. The unit is the fixed
## structure (carved disc, neon rim, painted number); laying the grid out is
## runtime repetition, exactly like the marble spawns, so a def with more rows
## or columns needs no new scene.
func _place_holes() -> void:
	for row in board_def.rows:
		for col in board_def.cols:
			if not board_def.is_notch_col(col):
				continue # a structure owns this lane (Basquet ramp)
			var pos := Vector3(
				-board_def.spacing_x * (board_def.cols - 1) / 2.0 + col * board_def.spacing_x,
				0.0,
				board_def.first_row_z + row * board_def.spacing_z
			)
			_place_hole(
				pos,
				board_def.hole_value(row, col),
				row * board_def.cols + col,
				board_def.is_trap_hole(row, col)
			)


## The 4-point sparkle texture the belt glow wears: bright core, orthogonal
## thin rays and a soft skirt, cached per tint so the three stars share one
## upload per board.
static var _sparkle_cache: Dictionary = {}


static func _star_sparkle_texture(tint_full: Color) -> Texture2D:
	var key: String = "%s" % [tint_full]
	if _sparkle_cache.has(key):
		return _sparkle_cache[key]
	var size := 128
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := size * 0.5
	for y in size:
		for x in size:
			var q := Vector2(x + 0.5 - center, y + 0.5 - center) / (size * 0.5)
			var d := q.length()
			# Tapered rays (cuneiforme): the ray width shrinks linearly with
			# distance, so each point of the cross ends in a sharp tip instead
			# of the square-cut edge the constant-width ray drew.
			var axis_d: float = min(absf(q.x), absf(q.y)) / (0.075 * maxf(1.0 - d, 0.003))
			var rays: float = maxf(1.0 - axis_d, 0.0) * (1.0 / maxf(d, 0.18)) * 0.36
			var core: float = maxf(1.0 - d / 0.16, 0.0)
			var skirt: float = maxf(1.0 - d, 0.0)
			var value: float = minf(rays + core * core + skirt * skirt * 0.06, 1.0)
			image.set_pixel(
				x,
				y,
				Color(tint_full.r, tint_full.g, tint_full.b, clampf(value, 0.0, 1.0))
			)
	var tex := ImageTexture.create_from_image(image)
	_sparkle_cache[key] = tex
	return tex


func _place_hole(pos: Vector3, score: int, index: int, trap := false) -> void:
	# A trap hole never scores (tiro anulado, D12): the value it paints is
	# the X, not a number.
	if trap:
		score = 0
	var unit := HoleScene.instantiate() as Node3D
	unit.position = pos
	notch_root.add_child(unit)
	var disc: MeshInstance3D = unit.get_node(^"%Disc")
	var ring: MeshInstance3D = unit.get_node(^"%Ring")
	var label: Label3D = unit.get_node(^"%Label")
	var glow: MeshInstance3D = null
	# A notch is carved at marble size: the disc and its rim follow the base
	# marble's radius, so a bigger marble def widens the carve.
	var notch_radius := marble_def.radius + 0.015
	var cyl := disc.mesh as CylinderMesh
	cyl.top_radius = notch_radius
	cyl.bottom_radius = notch_radius
	var torus := ring.mesh as TorusMesh
	torus.inner_radius = notch_radius + 0.01
	torus.outer_radius = notch_radius + 0.05
	# Emissive rim around the notch: the neon ring of the circus look. The
	# material is per notch because the trap rule rewrites one rim's emission.
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = board_def.notch_glow_color.darkened(0.4)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(1.0, 0.2, 0.25) if trap else board_def.notch_glow_color
	ring_mat.emission_energy_multiplier = 2.0
	ring.material_override = ring_mat
	# Belt stars (W4 Orion): identity glow holes get a star-shaped additive
	# halo (4-point sparkle texture, not a plain quad tint) plus a hotter
	# ring. Data-not-a-rule: is_glow_hole.
	var row := index / board_def.cols
	var col := index % board_def.cols
	if board_def.is_glow_hole(row, col):
		ring_mat.emission_energy_multiplier = 4.2
		var halo := MeshInstance3D.new()
		halo.name = "BeltGlow"
		var quad := QuadMesh.new()
		quad.size = Vector2(0.765, 0.765)
		halo.mesh = quad
		var halo_mat := StandardMaterial3D.new()
		halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		halo_mat.albedo_texture = _star_sparkle_texture(board_def.notch_glow_color)
		halo_mat.albedo_color = Color(1, 1, 1, 0.9)
		halo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		halo.material_override = halo_mat
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		halo.position = Vector3(0.0, 0.03, 0.0)
		unit.add_child(halo)
		glow = halo
	# A trap hole (D12) is painted as a red X: the number would lie, the throw
	# it swallows is worth nothing.
	label.text = "X" if trap else str(score)
	label.modulate = board_def.notch_label_color
	# The hole keeps everything the rules need: its board-local position and
	# the one it was carved at (Trapecio sways the grid), the current value
	# (Borracho rewrites it), the rule flags and the visuals to repaint.
	(
		holes
		. append(
			{
				"pos": pos,
				"base": pos,
				"score": score,
				"trap": trap,
				"occupied": false,
				"covered": false,
				"phase_hidden": false,
				"index": index,
				"col": index % board_def.cols,
				"row": index / board_def.cols,
				"disc": disc,
				"ring": ring,
				"label": label,
				"glow": glow,
			}
		)
	)


## Aim marker and tilt guide on the def's launch line. The marker is a slim
## strip that slides sideways while aiming; the guide is a slim line pivoting
## at the launch point that freezes at the locked angle while the power bar
## runs.
func _place_aim_guides() -> void:
	var launch_z := board_def.launch_z()
	launch_marker.position = Vector3(0, 0.012, launch_z)
	shot_guide.position = Vector3(0, 0.014, launch_z)
	var guide_len := board_def.length * 0.37
	var stick: MeshInstance3D = %GuideStick
	(stick.mesh as BoxMesh).size = Vector3(0.05, 0.004, guide_len)
	stick.position = Vector3(0, 0.03, guide_len / 2.0)  # extends forward


## One wall of the cabinet: the def's size and paint plus the physics rule that
## raises its restitution (Cuerda). The scene already groups the wall; adding
## the group again is idempotent and keeps the wall-hit rule alive even if the
## node is rewired in the editor.
func _apply_wall(
	wall: StaticBody3D,
	collider: CollisionShape3D,
	mesh_i: MeshInstance3D,
	pos: Vector3,
	size: Vector3
) -> void:
	wall.position = pos
	wall.add_to_group("walls")
	# Cuerda: a bonificador raises the wall restitution. Without the rule the
	# walls keep the engine default, exactly like M1.
	if board_theme != null and board_theme.wall_bounciness > 0.0:
		var physics := PhysicsMaterial.new()
		physics.bounce = board_theme.wall_bounciness
		physics.friction = 0.4
		wall.physics_material_override = physics
	(collider.shape as BoxShape3D).size = size
	(mesh_i.mesh as BoxMesh).size = size
	mesh_i.material_override = _paint_material(board_def.frame_color)


## Theme art (the board's emblem) on the play surface and on both cabinet side
## faces: it is per-board texture data, so the scene's quads stay hidden on a
## def without art.
func _apply_deck_art() -> void:
	var art := board_def.deck_art_texture()
	var deck: MeshInstance3D = %DeckArt
	var side_left: MeshInstance3D = %SideArtLeft
	var side_right: MeshInstance3D = %SideArtRight
	deck.visible = art != null
	var sides := art != null and board_def.deck_art_side_width > 0.0
	side_left.visible = sides
	side_right.visible = sides
	if art == null:
		return
	# Decal-like: hugging the surface and drawn early, never fighting the guide
	# or notches for the same pixels. The extra 180 around Z after the lay-down
	# makes the art face the player upright (same correction as the numbers).
	(deck.mesh as QuadMesh).size = Vector2(board_def.deck_art_width, board_def.deck_art_width)
	deck.material_override = _deck_art_material(art, -1)
	deck.rotation_degrees = Vector3(-90, 0, 180)
	var band_start := board_def.launch_z() + 0.35
	var band_end := board_def.first_row_z - 0.35
	deck.position = Vector3(0, 0.006, (band_start + band_end) / 2.0)
	if not sides:
		return
	# The same emblem centered on both cabinet side faces, visible when the
	# camera orbits to the sides. Face outward: +X normal on the right side,
	# -X on the left.
	var side_size := board_def.deck_art_side_width
	var side_mat := _deck_art_material(art, 0)
	var skirt_y := -board_def.skirt_height / 2.0 - board_def.thickness / 2.0
	var x := board_def.width / 2.0 + board_def.wall_thickness + 0.005
	for quad in [side_left, side_right]:
		(quad.mesh as QuadMesh).size = Vector2(side_size, side_size)
		quad.material_override = side_mat
	side_left.rotation_degrees = Vector3(0, -90, 0)
	side_left.position = Vector3(-x, skirt_y, 0.0)
	side_right.rotation_degrees = Vector3(0, 90, 0)
	side_right.position = Vector3(x, skirt_y, 0.0)


func _deck_art_material(art: Texture2D, render_priority: int) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = art
	mat.render_priority = render_priority
	return mat


## Basquetbol de Feria (W4/T2): the ramp lane and the back platform with
## the canasta. Children of the tilted board, so the deck's 6-deg pitch is
## their base plane:
## - Ramp: covers the center lanes (closed grid columns 2..4, x -1.15..1.15),
##   from z -0.9 to 2.75, pitched ~7.8 deg past the deck so its top face is
##   deck-level at the base and rises to ~0.5 at the back.
## - Platform: the back ridge two mirrored slopes meet under the basket;
##   tilting perpendicular to the deck (a V) a missed marble slides off
##   either side back into the side channels and can still score.
## - The canasta hole rides the ridge near the back wall, 200 base.
## Basquetbol de Feria (W4/T2). Every structure lives in the board's TILTED
## play space (`board` = PlaySurface, the same space the notches live in), so
## the deck's pitch is their base plane and a hole placed on the platform sits
## ON the platform instead of floating over it.
## The ramp meets the deck AT DECK LEVEL at its front edge (a steeper kicker
## than before, no step for the marble to hit) and a short apron continues
## below the deck so no seam is exposed.
const RAMP_START_Z := 0.35
const RAMP_END_Z := 2.9
const RAMP_TOP_Y := 0.5
const RAMP_APRON := 0.5
const RAMP_HALF_WIDTH := 1.15
const PLATFORM_BACK_Z := 3.9
const PLATFORM_HALF_WIDTH := 1.7
const RAMP_THICKNESS := 0.25
const CANASTA_Z := 3.5
const BACKBOARD_HEIGHT := 1.15


func _build_basquet() -> void:
	# 1) The ramp: a solid wedge whose TOP FACE is the ramp plane.
	var slope: float = RAMP_TOP_Y / (RAMP_END_Z - RAMP_START_Z)
	var z_front: float = RAMP_START_Z - RAMP_APRON
	var y_front: float = -slope * RAMP_APRON
	var run: float = RAMP_END_Z - z_front
	var rise: float = RAMP_TOP_Y - y_front
	var pitch: float = atan(slope)
	var ramp_len: float = sqrt(run * run + rise * rise)
	var top_center_y: float = (y_front + RAMP_TOP_Y) * 0.5
	var mid_z: float = (z_front + RAMP_END_Z) * 0.5
	var ramp := StaticBody3D.new()
	ramp.name = "RampBody"
	var ramp_shape := CollisionShape3D.new()
	var ramp_box := BoxShape3D.new()
	ramp_box.size = Vector3(RAMP_HALF_WIDTH * 2.0, RAMP_THICKNESS, ramp_len)
	ramp_shape.shape = ramp_box
	# The box leans back by -pitch, so its top face IS the plane: place it so
	# that face's center lands on the plane's midpoint.
	ramp.rotation_degrees.x = -rad_to_deg(pitch)
	ramp.position = Vector3(
		0.0,
		top_center_y - (RAMP_THICKNESS * 0.5) * cos(pitch),
		mid_z + (RAMP_THICKNESS * 0.5) * sin(pitch)
	)
	ramp.add_child(ramp_shape)
	var ramp_mesh := MeshInstance3D.new()
	var ramp_visual := BoxMesh.new()
	ramp_visual.size = ramp_box.size
	ramp_mesh.mesh = ramp_visual
	ramp_mesh.material_override = _paint_material(board_def.frame_color)
	ramp.add_child(ramp_mesh)
	board.add_child(ramp)
	# 2) The platform: one solid block, its flat top face at RAMP_TOP_Y. The
	# basket hole rests ON that face.
	var platform := StaticBody3D.new()
	platform.name = "CanastaPlatform"
	var platform_shape := CollisionShape3D.new()
	var platform_length: float = PLATFORM_BACK_Z - RAMP_END_Z
	var platform_box := BoxShape3D.new()
	platform_box.size = Vector3(PLATFORM_HALF_WIDTH * 2.0, RAMP_TOP_Y + 0.3, platform_length)
	platform_shape.shape = platform_box
	platform.add_child(platform_shape)
	var platform_mesh := MeshInstance3D.new()
	var platform_visual := BoxMesh.new()
	platform_visual.size = platform_box.size
	platform_mesh.mesh = platform_visual
	platform_mesh.material_override = _paint_material(board_def.board_color)
	platform.add_child(platform_mesh)
	platform.position = Vector3(
		0.0,
		RAMP_TOP_Y - (RAMP_TOP_Y + 0.3) * 0.5,
		RAMP_END_Z + platform_length * 0.5
	)
	board.add_child(platform)
	# 3) The backboard: a tall wall at the very back so a hard throw cannot
	# fly over the platform and out of the board.
	var board_wall := StaticBody3D.new()
	board_wall.name = "CanastaBackboard"
	var wall_shape := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	wall_box.size = Vector3(PLATFORM_HALF_WIDTH * 2.0 + 0.3, BACKBOARD_HEIGHT, 0.14)
	wall_shape.shape = wall_box
	board_wall.add_child(wall_shape)
	var wall_mesh := MeshInstance3D.new()
	var wall_visual := BoxMesh.new()
	wall_visual.size = wall_box.size
	wall_mesh.mesh = wall_visual
	wall_mesh.material_override = _paint_material(board_def.frame_color)
	board_wall.add_child(wall_mesh)
	board_wall.position = Vector3(0.0, RAMP_TOP_Y + BACKBOARD_HEIGHT * 0.5, PLATFORM_BACK_Z)
	board.add_child(board_wall)
	# 4) The basket: a notch on the platform's top face, worth its 200 base.
	_place_hole(Vector3(0.0, RAMP_TOP_Y, CANASTA_Z), board_def.canasta_score, board_def.rows * board_def.cols)


func _add_fair_bulbs() -> void:
	# Fair bulbs along the top edges of the side and back walls (never the
	# player edge: marbles roll back through it). One unit repeated along the
	# def's edges, so it stays runtime content under the scene's Bulbs
	# container. Visual only, shared mesh.
	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.05
	bulb_mesh.height = 0.1
	bulb_on_mat = StandardMaterial3D.new()
	bulb_on_mat.albedo_color = board_def.bulb_color
	bulb_on_mat.emission_enabled = true
	bulb_on_mat.emission = board_def.bulb_color
	bulb_on_mat.emission_energy_multiplier = 2.2
	bulb_off_mat = StandardMaterial3D.new()
	bulb_off_mat.albedo_color = board_def.bulb_color.darkened(0.75)
	bulb_off_mat.emission_enabled = true
	bulb_off_mat.emission = board_def.bulb_color
	bulb_off_mat.emission_energy_multiplier = 0.08
	var top_y := board_def.wall_height + 0.05
	var x_edge := board_def.width / 2.0 + board_def.wall_thickness / 2.0
	var z_edge := board_def.length / 2.0 + board_def.wall_thickness / 2.0
	for side in [-1.0, 1.0]:
		var z := -board_def.length / 2.0 + 0.25
		while z <= board_def.length / 2.0:
			_place_bulb(Vector3(side * x_edge, top_y, z), bulb_mesh)
			z += 0.5
	var x := -board_def.width / 2.0 + 0.25
	while x <= board_def.width / 2.0 + 0.01:
		_place_bulb(Vector3(x, top_y, z_edge), bulb_mesh)
		x += 0.5


func _place_bulb(pos: Vector3, mesh: SphereMesh) -> void:
	var bulb := MeshInstance3D.new()
	bulb.mesh = mesh
	bulb.material_override = bulb_on_mat
	bulb.position = pos
	bulb_root.add_child(bulb)
	bulbs.append(bulb)


func _on_embed_celebrate(_notch_index: int, _value: int) -> void:
	celebrate_left = 3.0


# --- Chests (D10) ------------------------------------------------------------


## S13: one fixed chest on every board plus, when the BoardDef rolls it, one
## hidden chest elsewhere on the same deck band. Both sit behind the notch
## rows, so a throw still has to travel to find them.
func _build_chests() -> void:
	var chest_z := (
		board_def.first_row_z
		+ (board_def.rows - 1) * board_def.spacing_z
		+ board_def.spacing_z * 0.9
	)
	if board_def.chest_fixed:
		_add_chest(Vector3(0.0, 0.0, chest_z))
	if board_def.chest_hidden_chance <= 0.0 or randf() >= board_def.chest_hidden_chance:
		return
	# The hidden chest rolls its column. A placement that would land on top
	# of the fixed one is not a find: it is rolled again, and if the rolls all
	# collide it takes the far edge of the band, which is always clear.
	for i in CHEST_SPAWN_TRIES:
		var hidden_x := randf_range(-board_def.width * 0.35, board_def.width * 0.35)
		var hidden := Vector3(hidden_x, 0.0, chest_z)
		if _chest_is_clear(hidden):
			_add_chest(hidden)
			return
	for side in [1.0, -1.0]:
		var edge := Vector3(board_def.width * 0.35 * side, 0.0, chest_z)
		if _chest_is_clear(edge):
			_add_chest(edge)
			return


func _chest_is_clear(pos: Vector3) -> bool:
	for chest in chests:
		if Vector2(pos.x - chest.pos.x, pos.z - chest.pos.z).length() < CHEST_CLEARANCE:
			return false
	return true


## One gold box on the deck: a Node3D plus a box mesh, no body of any kind
## (S12). Under the tilted board node, like the notches, so it rests on the
## play surface instead of in the world's horizontal plane.
func _add_chest(pos: Vector3) -> void:
	var chest := Node3D.new()
	chest.name = "Chest"
	var mesh_i := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = CHEST_SIZE
	mesh_i.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = CHEST_COLOR
	mat.roughness = 0.45
	# Emissive so the pickup reads on the dark deck between the neon rows.
	mat.emission_enabled = true
	mat.emission = CHEST_COLOR
	mat.emission_energy_multiplier = 0.7
	mesh_i.material_override = mat
	# Box meshes center on their own middle: lift half the height to rest it
	# on the surface (y = 0).
	mesh_i.position.y = CHEST_SIZE.y / 2.0
	chest.add_child(mesh_i)
	chest.position = pos
	chest_root.add_child(chest)
	chests.append({"pos": pos, "opened": false, "node": chest})


## S12/S17: a marble rolling through a chest opens it, once. Called for every
## marble from the flight loop; it never consumes the marble and never edits
## the score, so the throw carries on untouched.
func _check_chests(local: Vector3) -> void:
	# The band is "rolling on the deck": a body that fell through the board
	# (below) or one still in the air (above) never opens a chest.
	if local.y < -0.05 or local.y > CHEST_TRIGGER_HEIGHT:
		return
	# One reveal at a time: a second wheel would take the pause from the first
	# and unpause the board under it when it closed (the panel owns the fold).
	if chest_choice != null and is_instance_valid(chest_choice):
		return
	for chest in chests:
		if chest.opened:
			continue
		var d := Vector2(local.x - chest.pos.x, local.z - chest.pos.z).length()
		if d <= CHEST_TRIGGER_RADIUS:
			_open_chest(chest)


## S14/S15/S17: one draw, one grant through the shop's seam, one reveal. The
## reveal is the wheel (S17): the board pauses under it and the grant or the
## decision lands when it stops. The cash fallback stays for an empty pool and
## for a def that cannot be resolved; a resolved def whose class shelf is full
## goes to the wheel's decision (S18: drop one, or keep the shelf and take the
## cash).
func _open_chest(chest: Dictionary) -> void:
	chest.opened = true
	_reveal_chest(chest.node)
	var draw := Economy.chest_draw_discovery(
		_owned_prize_ids(), _collected_prize_ids(), _unlocked_prize_ids(), Game.discovery_used, -1
	)
	var def: PrizeDef = null
	if String(draw["def_id"]) != "":
		def = ContentDB.find_prize_def(String(draw["def_id"]))
	if def != null:
		chest["discovered"] = bool(draw.get("discovered", false))
		if bool(chest["discovered"]):
			# S6: the run's single discovery is spent the moment it lands, and
			# the prize joins the profile now so the library and the next run's
			# shops see it even if this run is lost right after.
			Game.discovery_used = true
			SaveGame.discover("prizes", def.id)
			SaveGame.save_profile()
		_open_chest_wheel(chest, def)
		return
	# Nothing to spin to: an empty pool pays its cash right here, no wheel.
	var cash: int = int(draw["cash"])
	if cash <= 0:
		cash = board_def.chest_cash_fallback
	Game.add_money(cash)
	hud.flash("Cofre: +$%d" % cash)
	_retire_chest(chest)


## S17: the reveal is the wheel. The board hands it the drawn prize, the loot
## pool it came from, the owned prizes of its class when that class is full
## (the drop list of S18) and the board's cash fallback for the decline. The
## chest is already marked opened, so no path here can grant twice.
func _open_chest_wheel(chest: Dictionary, def: PrizeDef) -> void:
	var choices: Array[PrizeDef] = []
	if not Game.can_add_prize(def):
		choices = _owned_prizes_of_class(def.prize_class)
	chest_choice = ChestChoiceScript.new()
	chest_choice.name = "ChestChoice"
	add_child(chest_choice)
	chest_choice.revealed.connect(_on_chest_revealed.bind(chest, def))
	chest_choice.picked.connect(_on_chest_choice_picked.bind(chest, def))
	chest_choice.declined.connect(_on_chest_declined.bind(chest, def))
	chest_choice.present(def, choices, _chest_pool_defs(), board_def.chest_cash_fallback)


## The loot pool a chest can still draw from, taken from Economy so the wheel
## cycles exactly what can drop: two filters that could disagree would show a
## prize the draw can never land on.
func _chest_pool_defs() -> Array[PrizeDef]:
	var candidates: Array[PrizeDef] = []
	for def in Economy.chest_pool(
		_owned_prize_ids(), _collected_prize_ids(), _unlocked_prize_ids()
	):
		if def is PrizeDef:
			candidates.append(def)
	return candidates


## S15/S17: the wheel stopped on a prize whose class has room, so the chest
## grants it now, through the shop's seam, with one cue naming the prize and
## its class. The rails refresh and the chest leaves the deck.
func _on_chest_revealed(chest: Dictionary, drawn_prize: PrizeDef) -> void:
	if Game.add_prize(drawn_prize):
		var prefix := "Cofre: "
		if bool(chest.get("discovered", false)):
			prefix = "¡Descubrimiento! "
		hud.flash("%s%s (%s)" % [prefix, drawn_prize.display_name, drawn_prize.class_name_text()])
		_refresh_prizes()
		hud.set_consumables(Game.consumables)
	else:
		# A shelf filled up between the draw and the reveal: pay the fallback
		# (S14: a chest never grants nothing).
		var cash: int = board_def.chest_cash_fallback
		Game.add_money(cash)
		hud.flash("Cofre: +$%d" % cash)
	_retire_chest(chest)


## S11/S18: the player dropped `old_prize` to make room for the drawn
## `drawn_prize`. The drop pays nothing (selling pays rescue value; a chest
## discard must never be a money trick), the drawn prize takes the freed slot,
## both rails refresh and one cue names the trade. The panel closes and
## unpauses itself after the signal, so the board resumes with the new shelf
## already on screen.
func _on_chest_choice_picked(old_prize: PrizeDef, chest: Dictionary, drawn_prize: PrizeDef) -> void:
	Game.discard_prize(old_prize)
	Game.add_prize(drawn_prize)
	_refresh_prizes()
	hud.set_consumables(Game.consumables)
	var dropped: String = old_prize.display_name if old_prize != null else "?"
	var arrived: String = drawn_prize.display_name if drawn_prize != null else "?"
	hud.flash("Cofre: cambiaste %s por %s" % [dropped, arrived])
	_retire_chest(chest)


## S18: the player kept the shelf and took the cash instead. The payment is the
## amount the wheel showed, so the number on screen is the number paid.
func _on_chest_declined(cash: int, chest: Dictionary, drawn_prize: PrizeDef) -> void:
	Game.add_money(cash)
	var kept: String = drawn_prize.display_name if drawn_prize != null else "?"
	hud.flash("Cofre: dejaste %s y cobraste $%d" % [kept, cash])
	_retire_chest(chest)


## S20: an opened chest leaves the deck when its reveal ends. The dict stays in
## `chests` with `opened = true` and no node, so the flight loop over that spot
## can never open it a second time.
func _retire_chest(chest: Dictionary) -> void:
	var node: Node = chest.get("node")
	if node != null and is_instance_valid(node):
		node.queue_free()
	chest["node"] = null


## Owned prizes of one class, in shelf order: the discard choice offers exactly
## these, so the pick always frees a slot the drawn prize can take.
## The prize rail, always telling the truth about the boss: the silenced prize
## keeps its card (crossed out) through every shelf change, chest included.
func _refresh_prizes() -> void:
	# El Diablo: a shelf change (chest grant, discard) may have dropped the
	# silenced prize. The silence then lands on another owned permanent
	# instead of evaporating with it.
	if Game.silenced_prize_id != "" and board_def != null and board_def.modifiers.has(&"diablo"):
		var retargeted: PrizeDef = Game.revalidate_silence()
		if retargeted != null:
			hud.flash("El Diablo silencio: %s" % retargeted.display_name)
	var dead: Array[String] = []
	if Game.silenced_prize_id != "":
		dead.append(Game.silenced_prize_id)
	hud.set_prizes(Game.prizes, dead)


func _owned_prizes_of_class(prize_class: PrizeDef.PrizeClass) -> Array[PrizeDef]:
	var owned: Array[PrizeDef] = []
	var shelf: Array[PrizeDef] = Game.prizes
	match prize_class:
		PrizeDef.PrizeClass.CONSUMABLE:
			shelf = Game.consumables
		PrizeDef.PrizeClass.COSMETIC:
			shelf = Game.cosmetics
	for prize in shelf:
		if prize != null:
			owned.append(prize)
	return owned


## S17: the chest itself pops and spins while the wheel runs, so the find reads
## on the deck too. It processes through the pause (the wheel owns the fold), and
## the node is retired when the reveal ends (S20).
func _reveal_chest(node: Node3D) -> void:
	if node == null or not is_instance_valid(node):
		return
	var start: Vector3 = node.scale
	var tw := node.create_tween()
	# The tree is paused under the wheel: without this the chest would stand
	# still while its own reveal plays.
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_parallel(true)
	tw.tween_property(node, "scale", start * CHEST_POP_SCALE, CHEST_POP)
	tw.tween_property(node, "rotation:y", node.rotation.y + TAU, CHEST_SPIN_TIME).set_trans(
		Tween.TRANS_CUBIC
	)
	tw.chain().tween_property(node, "scale", start, CHEST_SETTLE)


## Prizes this run already owns: the chest skips them so it always gives a
## new toy (S14). Commons live on the consumable shelf, so both count.
func _owned_prize_ids() -> Array[String]:
	var ids: Array[String] = []
	for prize in Game.prizes:
		if prize != null:
			ids.append(prize.id)
	for prize in Game.consumables:
		if prize != null:
			ids.append(prize.id)
	return ids


## Cosmetics collected this run (S8): recorded only, but still skipped by the
## chest draw so a cosmetic never drops twice.
func _collected_prize_ids() -> Array[String]:
	var ids: Array[String] = []
	for prize in Game.cosmetics:
		if prize != null:
			ids.append(prize.id)
	return ids


## Prizes the profile has unlocked (S6): a chest only spins what can drop, so
## a locked prize reaches the player through the discovery roll, never by
## accident through the wheel.
func _unlocked_prize_ids() -> Array[String]:
	var ids: Array[String] = []
	if SaveGame == null:
		return ids
	for id in SaveGame.unlocked_ids("prizes"):
		ids.append(str(id))
	return ids


func _animate_bulbs(delta: float) -> void:
	# Pinball light show, by mode (celebration outranks the throw step):
	# idle/turn start = all off; preparing = slow chase; marble flying =
	# all-bulbs blink; points scored = fast chase for 5 seconds.
	bulb_clock += delta
	if celebrate_left > 0.0:
		celebrate_left -= delta
		_set_chase(board_def.bulb_pattern_speed)
		return
	match state:
		ThrowState.TILT, ThrowState.POWER:
			_set_chase(board_def.bulb_pattern_speed * 0.6)
		ThrowState.FLIGHT:
			var on := fmod(bulb_clock * 2.0, 1.0) < 0.5
			for b in bulbs:
				b.material_override = bulb_on_mat if on else bulb_off_mat
		_:
			_set_all_bulbs(false)


func _set_chase(speed: float) -> void:
	for i in bulbs.size():
		var on := fmod(bulb_clock * speed + float(i) * 0.7, 1.0) < 0.55
		bulbs[i].material_override = bulb_on_mat if on else bulb_off_mat


func _set_all_bulbs(on: bool) -> void:
	for b in bulbs:
		b.material_override = bulb_on_mat if on else bulb_off_mat


func _paint_material(color: Color, emission := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.8
	if emission > 0.0:
		# Subtle self-glow: keeps tall cabinet faces readable in the dark
		# room without flattening the shading.
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = emission
	return mat
