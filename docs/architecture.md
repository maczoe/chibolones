# Chibolones — Architecture & Implementation Plan

Companion to `docs/gdd/gdd.md`. Goal: a codebase where content (marbles,
prizes, boards, modifiers) is **data**, gameplay rules react through an
**event bus**, and every tuning number has one obvious home — so the
designer can enter the project and tweak variables without touching logic.

## 1. Principles

1. **Data-driven content**: a new marble/prize/board/modifier is a
   resource file, not a code change.
2. **Event-driven rules**: physics emits domain events; scoring and
   modifiers subscribe. No gameplay system reaches into another's state.
3. **One balance surface**: `data/balance/` holds every tunable number.
4. **Headless-testable core**: run loop, economy, scoring and objectives
   are plain GDScript, testable without rendering (existing smoke-test
   pattern scales to all systems).
5. **Scene = view, Game = state**: 3D scenes render; the run state
   (money, marbles, prizes, board index) lives in autoload state objects.

## 2. Project layout (target)

```
autoload/
  game.gd             # run state machine: MENU/RUN/BOARD/SHOP/GAME_OVER
  run_state.gd        # money, marbles owned, prizes owned, board index
  event_bus.gd        # gameplay events (SignalBus)
  content_db.gd       # loads and indexes all Def resources
scripts/
  board/              # board builder from BoardDef, notch logic
  marble/             # marble spawning from MarbleDef, effects
  scoring/            # score engine: events -> add/mult pipeline
  objectives/         # objective + bonus-objective checks
  economy/            # rewards, shop stock generation, pricing
  ui/                 # HUD, shop, library, menus
scenes/
  menu/ board/ shop/ library/
data/
  balance/            # ALL tunable numbers (balance.tres or per-system)
  marbles/*.tres      # MarbleDef resources
  prizes/*.tres       # PrizeDef
  boards/*.tres       # BoardDef
  modifiers/*.tres    # BoardModifierDef
tests/                # headless SceneTree tests (smoke.gd pattern)
```

## 3. Core types

- `MarbleDef` (Resource): id, name, rarity, material id, physics overrides
  (speed mult, mass, bounce), effect hooks (rethrow, homing, glass…),
  break_chance, price, flavor.
- `PrizeDef` (Resource): id, name, rarity, model id, event hooks, score
  edits (add/mult), price, flavor.
- `BoardDef` (Resource): theme id, layout (rows, cols, spacing, values,
  special notches), modifier ids, objective, difficulty factor, bonus
  objective, reward base, and since M2.5 the visual identity: palette,
  backdrop style/colors, checker floor tint and emblem (deck art).
- `BoardModifierDef` (Resource): rule edits (wall bounce, friction, moving
  notches, value shuffle…) + event hooks + HUD cue.

**Modifier hook contract** (shared by prizes and modifiers, delivered in M2):

```gdscript
class_name DefHooks
func interested_in() -> Array[StringName]   # events this def reacts to
func on_event(event: StringName, ctx: Dictionary) -> void  # trigger effects
func contribute_embed(base: int, ctx: Dictionary) -> void  # scoring pass
```

M2 ships the scoring half of it: `PrizeDef` and `BoardModifierDef` declare
the events they react to (`interested_in()`, today `embed`) and edit the
breakdown of one embed (`contribute_embed()`), while `MarbleDef.score_mult`
and the board's wall accumulation enter the same pass as plain mult sources.
`on_event()` (per-event triggers beyond scoring) is M3+ work; the pipeline is
already the single seam it will plug into.

`ScoreEngine.evaluate_embed(base, ctx)` is that pipeline, per scoring
moment: it collects adds, +Mults, xMults and retriggers from every
interested def into a `ScoreBreakdown`, then scores one embed with the
rework formula (order fixed):

```
Puntaje = (base + flat adds, each repeated by its retriggers)
        * (1 + sum of +Mult, each repeated by its retriggers)
        * product of xMult (each raised to 1 + its retriggers)
        -> rounded once at the end
```

Flats and +Mult raise the sum; xMult multiplies the result (+Mult always
before xMult); a retrigger repeats its source's own math. The breakdown
itself renders the HUD "score math" line (`+Mult x1.5 (Fuente)` for the
+Mult bucket) and the debug overlay.
`ctx` keys: `adds`, `add_mults`, `mults`, `retriggers` (the shared
dictionaries), `board` (the board node, which owns the active
bonificadores) and `throw` (the throw's facts: marble, notch,
`wall_hits`, `wall_mult`, `center`).

## 4. Migration from the POC (M0)

`scripts/main.gd` (single file, ~600 lines) splits into:

1. `autoload/game.gd` + `run_state.gd` — state machine + run state.
2. `scripts/board/board_builder.gd` — `_build_board`, `_add_hole`,
   `_add_wall`, layout from `BoardDef`.
3. `scripts/marble/marble_factory.gd` — `_make_marble` from `MarbleDef`
   (material system arrives later; physics params first).
4. `scripts/scoring/score_engine.gd` — capture/embed logic stops mutating
   `total_score` directly and emits `embed` on the bus.
5. Board input/controls stay in the board scene; HUD out of board scene.
6. Constants in `main.gd` move to `data/balance/` (physics, economy,
   timings). The POC's semantic (notch embedding, walls, refund edge)
   must not change during M0 — existing smoke + probe tests stay green.

## 5. Milestones

| M | Deliverable | Tests |
| --- | --- | --- |
| **M0** | DELIVERED (commits 5446263, eab1943): POC split into autoloads + board scene + ScoreEngine + HUD; Defs and balance data extracted; cross-device InputMap and scaling set up | smoke + probe green; smoke asserts event/score consistency |
| **M0.5** | DELIVERED: circo-surreal style in engine (cabinet, room, bulbs, neon), orbit camera + cancel QoL, seed juices (thunk + popup + bulb show), sample content (3 marbles, trompo prize, bag selection); style rules in `docs/gdd/style-guide.md` | feel accepted by the user playing; smoke + probe green throughout |
| **M1** | DELIVERED, see git log: run skeleton — menu → board → win/lose → shop placeholder → run summary; 20 boards in 5 blocks of 4 with a boss every 4th and the block objective factor; economy v1 in the `Economy` autoload (rewards, price scale, stock); endless opt-in from the run-won screen | `tests/run_loop.gd`: economy math, progression helpers, phase machine, board win/loss and HUD wiring; smoke + probe still green |
| **M2** | DELIVERED: hook contract live — `PrizeDef.interested_in()` / `contribute_embed()` and `BoardModifierDef` rules flow through `ScoreEngine.evaluate_embed()` into one `ScoreBreakdown` (HUD score-math line, announcements at board start); 10 bonificadores as data with their board runtime (walls, friction, wind, shuffle, covered/phasing notches, magnet, swinging grid, decision timer); glass durability roll wired (`marble_removed`, bag update) with the 20% waiting for the M3 data wave | `tests/hooks.gd`: breakdown math, trompo through the pipeline, 10 defs loaded, Borracho shuffle, Cronometrado timer, glass break, Espejo center, wind/swing wiring, M1 wall math preserved; smoke + run_loop + probe still green |
| **M2.5** | DELIVERED: board identity — 20 `BoardDef`s as data (`data/boards/board_01..board_20.tres`; board N renders def N-1, filename order), per-board palette and backdrop shader variant (`backdrop.gdshader` waves / `backdrop_spiral.gdshader` / `backdrop_rays.gdshader`, picked by `BoardDef.backdrop_style`), one 512px SVG emblem per board as deck art, and the HUD board title plus active-effects line; the modifier assignment moved out of `Game` code into each def (`BoardDef.modifiers`) | `tests/themes.gd`: 20 defs load with unique names, loadable emblems and valid backdrop styles, the modifier mapping matches the content plan and resolves through `ContentDB`, the board scene renders the run board's def with its HUD identity, objective semantics unchanged; smoke + run_loop + hooks still green |
| **M3** | DELIVERED (commits daec8d8, b6f51f3, 77fda1e; PR #10 "feat/chest-discard"): content wave 1 — 10 canicas, 10 premios, 10 board defs; shop v1 with stock/reroll, fair-stall layout, HUD sidebar, sell/rescue and chest wheel with discard | shop stock + pricing tests, content lint (all defs valid, prices in curve) |
| **M4** | DELIVERED (commits 03bea82, 59dd09d, ed19ff3, 5b37257, 9779ff7): library + persistence (per D3 and D11) — `SaveGame` profile (collection, unlocks, stats, settings) with atomic writes and corrupt-file quarantine, starter pool of 6 marbles + 6 prizes, milestone unlocks on boards 4/8/12/16/20 and the won run, one chest discovery per run, shop stock filtered by the pool, and the library screen with silhouettes for locked entries | `tests/save_load.gd` round trip, quarantine and forward-compatible keys; `tests/unlocks.gd` pool, milestones and run-end stats; `tests/chest_discovery.gd`; `tests/library.gd` |
| **M5** | Full 20-board run + difficulty curve + board variety pass; balance harness (scripted-throw sim per board) | balance sim asserts win-rate bands per board |
| **M6** | Juice: marble shaders/materials, prize 3D models, audio, particles, score-math HUD; release prep | visual QA checklist, full-run smoke |

Order is deliberate: architecture before content, content before balance,
balance before juice. Each milestone ends with the GDD updated (content
lists live in the GDD or a content appendix).

## 6. Testing strategy

- Keep the existing headless SceneTree pattern (`tests/smoke.gd`).
- Per system: economy math, scoring pipeline, objective checks, shop
  stock, save/load — all pure-logic tests.
- Physics stays covered by `physics_probe.gd` + scripted-throw sim.
- Balance harness: deterministic seeded sim (fixed aim/tilt/power
  scripts) per board, asserting score bands, run as a test.

## 7. Tuning workflow (S6)

- All numbers in `data/balance/` as `.tres` resources grouped by domain
  (`physics.tres`, `economy.tres`, `difficulty.tres`…), edited in the
  Godot inspector or as text.
- Debug overlay (toggle key): current board def, score breakdown per
  throw, money deltas, active hooks firing — so tuning sessions show
  cause and effect live.
- Content lint test: every Def references valid materials/models, prices
  within curve, objective reachable by the sim.
