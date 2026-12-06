class_name BoardModifierDef
extends Resource
## Data definition of one bonificador: the board-scoped rule of a board
## (content-plan §4.3). Every field is a rule edit, never code: the board
## runtime (scripts/board/board_theme.gd) reads the fields of the active
## modifiers and applies them, and ScoreEngine asks the same defs for their
## contributions through the M2 hook contract.
##
## A field left at its neutral value means "this rule is off", so one def
## can combine several rules and a future board can stack two of them.

@export var id: StringName = &"modifier"
@export var display_name: String = "Bonificador"
@export var description: String = ""

@export_group("Wall rules")
## Restitution the side and back walls gain in this board (0 = off).
@export var wall_bounciness: float = 0.0
## Embed multiplier per wall the marble hits this throw (1 = off).
@export var wall_hit_mult: float = 1.0

@export_group("Marble rules")
## Scales the spawned marble's physics friction (1 = off, below 1 = ice).
@export var friction_scale: float = 1.0
## Sideways force in flight (Newtons at mass 1); the side flips per throw.
@export var wind_strength: float = 0.0
## Attraction from an embedded marble to a rolling one within 1 unit.
@export var magnet_strength: float = 0.0

@export_group("Notch rules")
## Reshuffle the painted notch values at every throw start.
@export var value_shuffle: bool = false
## One random notch is covered (unembeddable) for the whole throw.
@export var cover_notch: bool = false
## One random notch phases in and out every 2 seconds.
@export var phase_notch: bool = false
## Sideways sway of the whole notch grid, in radians per second (0 = off).
@export var grid_swing_speed: float = 0.0
## Espejo (new definition): side notches pay their own value plus the base
## value of their symmetric opposite notch; the center stays plain.
@export var mirror_score: bool = false

@export_group("Yoyo rules")
## Yoyo: the xMult a marble earns when it embeds while returning down the
## ramp (it climbed, stalled and comes back toward the player; 1 = off).
@export var return_mult: float = 1.0

@export_group("Mole rules")
## Guac-a-mole: how many holes are traps at any moment (0 = off). The trap
## set re-rolls on a timer; occupied holes never turn into traps.
@export var mole_trap_count: int = 0
## Seconds between mole re-rolls.
@export var mole_trap_interval: float = 2.5
## Re-roll the trap set at the START of every throw instead of on a timer
## (W4 El Diablo: the three null holes hold still for the whole turn).
@export var trap_on_throw_start: bool = false


## M3 hook contract: the trigger half of the shared contract, symmetric
## with PrizeDef.on_event. Modifiers react through the same dispatcher;
## data rules only (edit ctx, never touch autoloads directly).
func on_event(_event: StringName, _ctx: Dictionary) -> void:
	pass


@export_group("Decision rules")
## Seconds the player has per throw step before the board decides for them
## (0 = off).
@export var decision_timer_sec: float = 0.0

@export_group("Event hooks")
## Events this modifier reacts to beyond the scoring moment (M3 grows the
## trigger surface; M2 only scores embeds).
@export var embed_events: Array[StringName] = []


## M2 hook contract, part 1: events this bonificador reacts to.
func interested_in() -> Array[StringName]:
	var events: Array[StringName] = [&"embed"]
	for event in embed_events:
		if not events.has(event):
			events.append(event)
	return events


## M2 hook contract, part 2 (scoring pass). Rules that only change physics
## or the notch layout do not score by themselves. Espejo (new definition):
## the center column keeps its own plain value, and every side notch adds
## the base value of the notch mirrored across the middle of the board. The
## mirrored value is a pure grid lookup (hole_value), so an embedded or
## trapped opposite notch does not change it.
func contribute_embed(base: int, ctx: Dictionary) -> void:
	if mirror_score:
		_contribute_mirror_scope(ctx)
	if not is_equal_approx(return_mult, 1.0):
		var throw_ctx: Dictionary = ctx.get("throw", {})
		if bool(throw_ctx.get("returning", false)):
			var mults: Dictionary = ctx.get("mults", {})
			mults[StringName(display_name)] = return_mult


func _contribute_mirror_scope(ctx: Dictionary) -> void:
	var throw_ctx: Dictionary = ctx.get("throw", {})
	if bool(throw_ctx.get("center", false)):
		return
	var notch: Dictionary = throw_ctx.get("notch", {})
	var board: Node = ctx.get("board")
	if board == null or board.board_def == null:
		return
	var def: BoardDef = board.board_def
	var row := int(notch.get("row", 0))
	var col := int(notch.get("col", 0))
	var mirror_value: int = def.hole_value(row, def.cols - 1 - col)
	if mirror_value <= 0:
		return
	var adds: Dictionary = ctx.get("adds", {})
	adds[StringName(display_name)] = mirror_value
