class_name BoardDef
extends Resource
## Data definition of one board (level): geometry, notch layout, capture
## rules and objective. Boards are content: a new level is a new .tres in
## data/boards/, no code changes.

@export var theme_name: String = "Tablero Clasico"

@export_group("Notch grid")
@export var cols: int = 5
@export var rows: int = 4
@export var spacing_x: float = 0.72
@export var first_row_z: float = -0.5
@export var spacing_z: float = 1.0
## Painted score per row, nearest player row first.
@export var row_scores: Array[int] = [10, 20, 30, 50]

@export_group("Notch matrix (D12)")
## Per-hole values, row-major (rows*cols entries). 0 or a missing entry
## falls back to row_scores[row]. The classic 10/20/30/50 board leaves
## this empty; a themed matrix paints e.g. a single 30 trap-column.
@export var hole_values: Array[int] = []
## Trap holes, row-major, same indexing as hole_values. A marble landing in
## a trap sinks with no score and the throw is voided (tiro anulado); the
## shot budget is untouched.
@export var trap_holes: Array[bool] = []

## Glow holes, row-major, same indexing as hole_values. Not a rule — pure
## identity: the marked holes get an extra soft glow at layout time (W4
## Orion: the three belt stars).
@export var glow_holes: Array[bool] = []

## Columns that place no scoring holes because a structure owns the lane
## (W4 Basquet: the center ramp occupies grid columns 1..3). Empty = the
## classic full grid. Side columns keep their row_scores.
@export var closed_cols: Array[int] = []

## Basquet (W4): the back-of-board basket's base score; 0 = no basket, no
## ramp, no platform (every other board).
@export var canasta_score: int = 0

@export_group("Board geometry")
@export var width: float = 3.9
@export var length: float = 6.4
@export var thickness: float = 0.12
@export var tilt_deg: float = 6.0
@export var wall_height: float = 0.22
@export var wall_thickness: float = 0.1
## Cabinet drop below the play surface: how tall the box stands (a small
## person's height at marble scale).
@export var skirt_height: float = 1.2

@export_group("Aim & capture")
## How far inside the walls the aim marker and tilt guide stay.
@export var aim_limit_margin: float = 0.2
## Launch distance from the forgiving player edge.
@export var launch_depth: float = 0.5
## Max distance between marble center and notch center to embed.
## Tuning 2026-11-08: 0.08 -> 0.10 so bouncing drops land more often.
@export var capture_radius: float = 0.1
## Gentle attraction toward the nearest open notch while the marble rolls
## below skip speed (tuning 2026-11-08): nudges the drop-in without
## steering the throw. 0 disables it; Iman stacks its stronger magnet on
## top of this.
@export var capture_pull: float = 0.4
## Faster than this, the marble skips over notches.
@export var skip_speed: float = 4.5

@export_group("Objective")
## How this board plays (rework R3, design-decisions-v3.md): the win is
## ALWAYS the run's rising minimum (threshold, scaled by the block) — a
## loss means running out of marbles under it, never overshooting. The
## other kinds no longer gate the board: they describe the optional
## in-board jackpot (see the Jackpot group) computed over the score.
enum ObjectiveKind { THRESHOLD, EXACT, RANGE, LIST, MATH, ANY }

@export var objective_kind: ObjectiveKind = ObjectiveKind.THRESHOLD
## THRESHOLD: minimum score to reach (scaled by the run curve). EXACT: the
## exact total that pays the jackpot. RANGE: jackpot pays inside the
## bounds (see objective_range_min/max). LIST/ANY: ignored (see
## objective_goals). MATH: the rule (objective_rule) past the minimum
## (objective_target) pays the jackpot.
## 0 = no numeric objective (POC behavior).
@export var objective_target: int = 0
## RANGE: inclusive bounds of the jackpot band; invalid bounds fall back
## to exact of the target.
@export var objective_range_min: int = 0
@export var objective_range_max: int = 0
## LIST: cumulative totals to hit exactly, in order. ANY: one of
## these totals wins on its own (alternatives, La Escalera).
@export var objective_goals: Array[int] = []
## MATH: rule the score must satisfy once the minimum is reached
## (even/odd/prime).
@export var objective_rule: StringName = &"even"

@export_group("Jackpot (rework R3)")
## Money the optional jackpot pays when the objective pattern holds,
## announced on the HUD. One payout at a time: a pattern break re-arms it,
## so a re-satisfying climb can pay again. 0 disables the jackpot (boards
## whose objective_kind is THRESHOLD pay nothing).
@export var jackpot_reward: int = 0
## How the jackpot reads in the HUD/economy lines ("", for the default
## phrasing of every kind).
@export var jackpot_desc: String = ""

@export_group("Chests (D10)")
## Every board carries one fixed chest on the deck, so loot has a source on
## every level instead of only the newest ones (S5/S13). The defaults are the
## whole reason the 25 existing boards need no edit; a board opts out by
## turning this off.
@export var chest_fixed: bool = true
## Chance the board also hides a second chest, rolled where the board cannot
## be read in advance: loot is a find, not a shop list. 0 disables it.
@export var chest_hidden_chance: float = 0.25
## Cash a chest pays instead of a prize when it cannot hand one over: the
## class shelf has no room or the loot pool has nothing new. Paying beats a
## chest that gives nothing (T8 replaces the full-shelf case with the
## player's discard choice).
@export var chest_cash_fallback: int = 3

@export_group("Board rules")
## Bonificadores of this board, by id (content-plan §4.3): each id is
## resolved through ContentDB into a BoardModifierDef. Empty = no rule.
@export var modifiers: Array[StringName] = []

@export_group("Score FX")
## Presentation effect fired when a marble scores. A style id resolved by
## the juice layer ("" disables it): &"fireworks" draws the W4 firework
## from the hole's screen position to where the score appears and
## explodes with a burst sized by the score (rework S13).
## Presentation effect fired when a marble scores: the fireworks show is the
## GAME's juice, so every board opts in by default. A def sets &"" to opt out.
@export var score_fx: StringName = &"fireworks"

@export_group("Theme style")
## Play surface color (the pinball-cabinet interior).
@export var board_color: Color = Color("5b34a6")
## Cabinet frame and walls.
@export var frame_color: Color = Color("2e1b58")
## Emissive rim glow around notches.
@export var notch_glow_color: Color = Color("4deeea")
## Painted score number on each notch. Must contrast with board_color
## (themes.gd checks the luminance difference).
@export var notch_label_color: Color = Color(0.95, 0.9, 0.75)
## Fair bulbs along the cabinet edges.
@export var bulb_color: Color = Color("ffe066")
## Chase speed of the pinball bulb pattern while preparing a throw.
@export var bulb_pattern_speed: float = 8.0
## Tint of the spotlight over the board.
@export var light_color: Color = Color("ff9fd6")
## Ambient brightness of the scene (dark = dramatic).
@export var ambient_energy: float = 0.55

@export_group("Backdrop")
## Moving backdrop: three cycling colors, speed and scale, plus the shader
## variant that paints them (waves, spiral or rays; unknown = waves).
@export var backdrop_color_a: Color = Color("3a1f6e")
@export var backdrop_color_b: Color = Color("ff6fb5")
@export var backdrop_color_c: Color = Color("4deeea")
@export var backdrop_speed: float = 0.6
@export var backdrop_scale: float = 3.0
@export var backdrop_style: StringName = &"waves"

@export_group("Floor")
## Circus checker floor, tinted per theme.
@export var floor_checker_a: Color = Color("f2f2f7")
@export var floor_checker_b: Color = Color("14102a")
@export var floor_checker_size: float = 8.0

@export_group("Deck art")
## Emblem of the board: the decorative art printed on the play surface
## between the launch zone and the notch rows, and on both cabinet sides.
## It is the board's identity card, so every board def carries one.
@export var emblem: Texture2D
## Deprecated alias of `emblem`, kept so older defs still show their art;
## read it through deck_art_texture(), never directly.
@export var deck_art: Texture2D
@export var deck_art_width: float = 1.6
## Same art on both cabinet side faces, centered; 0 disables side art.
@export var deck_art_side_width: float = 0.5

## Shader variants of the moving backdrop, by style id.
const BACKDROP_SHADERS := {
	&"waves": "res://scripts/board/shaders/backdrop.gdshader",
	&"spiral": "res://scripts/board/shaders/backdrop_spiral.gdshader",
	&"rays": "res://scripts/board/shaders/backdrop_rays.gdshader",
	&"stars": "res://scripts/board/shaders/backdrop_stars.gdshader",
	&"fire": "res://scripts/board/shaders/backdrop_fire.gdshader",
	&"rings": "res://scripts/board/shaders/backdrop_rings.gdshader",
}


## Art the board prints on its deck and sides: the emblem, falling back to
## the deprecated deck_art field. Null when the def has neither.
func deck_art_texture() -> Texture2D:
	return emblem if emblem != null else deck_art


## Shader that paints this board's backdrop; an unknown style falls back to
## waves so a typo in a .tres never leaves the board without a void.
func backdrop_shader_path() -> String:
	return BACKDROP_SHADERS.get(backdrop_style, BACKDROP_SHADERS[&"waves"])


## Value painted on one hole, by grid position: the per-hole matrix when
## it defines one, the row default otherwise.
func hole_value(row: int, col: int) -> int:
	var idx := row * cols + col
	if idx >= 0 and idx < hole_values.size() and hole_values[idx] != 0:
		return hole_values[idx]
	return row_scores[row] if row >= 0 and row < row_scores.size() else 0


## True when the hole at this grid position is a trap (D12 loss hole).
func is_trap_hole(row: int, col: int) -> bool:
	return bool_indexed(trap_holes, row, col)


## True when the hole at this grid position carries the identity glow
## (W4 Orion: the belt stars; layout paints a soft halo behind it).
func is_glow_hole(row: int, col: int) -> bool:
	return bool_indexed(glow_holes, row, col)


## True when this grid column places scoring holes (closed_cols filter).
func is_notch_col(col: int) -> bool:
	return not closed_cols.has(col)


## The row-major bool lookup both trap and glow marks share.
func bool_indexed(marks: Array[bool], row: int, col: int) -> bool:
	var idx := row * cols + col
	return idx >= 0 and idx < marks.size() and marks[idx]


func launch_z() -> float:
	return -length / 2.0 + launch_depth
