# Chibolón — Design Decision Log v3: Balatro Rework

Records the rework pivot (user brief, 2026-12-11). These decisions amend
and extend `content-plan.md` (D1-D7) and `design-decisions-v2.md`
(D8-D16); where they conflict, this document wins. Work is tracked in
`odd/tasks/rework-balatro-core.md` (S1-S12).

Status: W1 (scoring formula) delivered and verified; W2 (progression +
jackpots) delivered and verified (commits a3ba25b + 24368b8); W3-W5
pending.

## R1 — Score formula: Puntos Base × (+Mult) × (xMult)

`Puntaje = (Puntos Base + flat adds) × (1 + suma de +Mult) × (producto de
xMult)`, redondeo único al final; `+Mult` siempre antes que `xMult`; los
retriggers repiten la matemática de su propia fuente (adds/+Mult se
re-suman, xMult se re-aplica). Implemented in `ScoreBreakdown` (buckets
`adds`, `add_mults`, `mults`, `retriggers`); tests
`tests/rework_scoring.gd`; commits b12c5a3 + ce36788.

## R2 — Rising minimum progression (replaces exact objectives)

Win condition per board: reach the rising minimum score. There is no
defeat by overshoot; losing means running out of marbles below the
minimum. The run is 20 boards in **4 blocks of 5**, closing each block
with a boss board (5, 10, 15, 20 — endless keeps a boss every 5th).
Curve (sawtooth, Balatro-style): inside a block the minimum climbs
(`OBJECTIVE_STEPS = [60, 80, 110, 150]`), the boss closes at
`150 × 2.0 × block factor`, and the next block starts again under the
boss. Block factors: `[1.0, 1.5, 2.2, 3.0, 4.5]` (block 5 = endless).

This **supersedes** the D9 objective kinds as a loss condition and the
M1 boss base (100) / block-factor targets. Exact values and spatial
patterns (pares/impares/rangos/blackjack) return later in the run as
optional bonuses/jackpots (R3), never as a defeat.

## R3 — Exact objectives become optional bonuses

Objective kinds (EXACT, RANGE, LIST, MATH, ANY) stop gating the board:
they become bonus/jackpot checks computed mid-board for extra payouts.
Wave: rework W2 (U2).

## R4 — Discarded mechanics (pending removal)

Time limits to shoot (Cronometrado timer) and gravity holes that
swallow stalled marbles are out of the design (user brief, 2026-12-11).
The stuck-marble UFO rescue **stays** (board.gd `_abduct_marble`).
Cronometrado removal lands with the vertical-slice board wave (W4);
board 18 and 20 carry it today.

## R5 — Editor-first scene architecture (pending)

No fixed UI/scenery built with `.new()` inside `_ready()`; structure
lives in editable `.tscn` files built headless via a temporary
`SceneTree` builder script (`owner = root` everywhere, `PackedScene.pack()`
+ `ResourceSaver.save()`, then the builder is deleted). Script-reachable
nodes get `unique_name_in_owner = true` and `%NodeName` access; tunables
are exposed with `@export`/`@export_group()`. UI rules: global Theme /
StyleBox, focus-first navigation (`FOCUS_ALL`, `grab_focus()` on open,
`mouse_entered` → `grab_focus()`, descriptions on `focus_entered`), 2-step
interaction (focus to inspect, confirm to act), InputMap actions only.
Wave: rework W3 (scenes), W4 (vertical slice boards).
